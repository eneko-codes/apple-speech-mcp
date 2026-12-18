import Foundation
import Testing

@testable import SpeechMCPCore

@Suite("Analysis registry")
struct AnalysisRegistryTests {

    private func request(_ name: String = "a.wav") -> TranscriptionRequest {
        TranscriptionRequest(
            specification: ModuleSpecification(kind: .speechTranscriber, locale: "es-ES"),
            source: .inputAudioFile(ScopedPathFactory.make("/invented/\(name)")))
    }

    @Test("A finished analysis holds its results, the locale and the last sample")
    func finishes() async throws {
        let store = FakeSpeechStore()
        store.update { $0.entries = sampleEntries(3) }
        let registry = AnalysisRegistry(store: store)
        let id = try registry.start(request())
        try await registry.wait(for: id, within: .seconds(5))
        let snapshot = try registry.snapshot(of: id, offset: 0, limit: 10)
        #expect(snapshot.state == .finished)
        #expect(snapshot.total == 3)
        #expect(snapshot.selectedLocales == ["es-ES"])
        #expect(snapshot.lastSampleSeconds == 5.0)
        #expect(id.hasSuffix("#1"))
    }

    @Test("A snapshot returns the slice asked for and the second page starts where the first ended")
    func paging() async throws {
        let store = FakeSpeechStore()
        store.update { $0.entries = sampleEntries(7) }
        let registry = AnalysisRegistry(store: store)
        let id = try registry.start(request())
        try await registry.wait(for: id, within: .seconds(5))
        let first = try registry.snapshot(of: id, offset: 0, limit: 4)
        let second = try registry.snapshot(of: id, offset: 4, limit: 4)
        #expect((first.entries + second.entries).map(\.text) == sampleEntries(7).map(\.text))
        #expect(try registry.snapshot(of: id, offset: 50, limit: 4).entries.isEmpty)
    }

    @Test("A failing store marks the analysis failed with its message and keeps what was delivered")
    func failure() async throws {
        let store = FakeSpeechStore()
        store.update {
            $0.entries = sampleEntries(2)
            $0.behaviour = .fail("boom")
        }
        let registry = AnalysisRegistry(store: store)
        let id = try registry.start(request())
        try await registry.wait(for: id, within: .seconds(5))
        let snapshot = try registry.snapshot(of: id, offset: 0, limit: 10)
        guard case .failed(let message) = snapshot.state else {
            Issue.record("expected failed, got \(snapshot.state)")
            return
        }
        #expect(message.contains("boom"))
        #expect(snapshot.total == 2)
    }

    @Test("At most the maximum run at once and the others queue, then start in order as slots free")
    func queueing() async throws {
        let store = FakeSpeechStore()
        store.update { $0.behaviour = .hang }
        let registry = AnalysisRegistry(store: store)
        let ids = try (0..<4).map { try registry.start(request("\($0).wav")) }
        #expect(await waitUntil { store.transcriptionsStarted == AnalysisRegistry.maximumRunning })
        try await Task.sleep(for: .milliseconds(100))
        #expect(store.transcriptionsStarted == AnalysisRegistry.maximumRunning)
        let states = try ids.map { try registry.snapshot(of: $0, offset: 0, limit: 1).state }
        #expect(states == [.running, .running, .queued, .queued])

        _ = try await registry.cancel(ids[0])
        #expect(await waitUntil { store.transcriptionsStarted == 3 })
        #expect(store.requests.last?.source.path == "/invented/2.wav")
        #expect(try registry.snapshot(of: ids[2], offset: 0, limit: 1).state == .running)
        #expect(try registry.snapshot(of: ids[3], offset: 0, limit: 1).state == .queued)
        for id in ids { _ = try await registry.cancel(id) }
    }

    @Test("Cancelling a queued analysis means it never starts and frees nothing it did not hold")
    func cancelQueued() async throws {
        let store = FakeSpeechStore()
        store.update { $0.behaviour = .hang }
        let registry = AnalysisRegistry(store: store)
        let ids = try (0..<3).map { try registry.start(request("\($0).wav")) }
        #expect(await waitUntil { store.transcriptionsStarted == 2 })
        #expect(try await registry.cancel(ids[2]) == .cancelled)
        _ = try await registry.cancel(ids[0])
        _ = try await registry.cancel(ids[1])
        try await Task.sleep(for: .milliseconds(150))
        #expect(store.transcriptionsStarted == 2)
        let fresh = try registry.start(request("fresh.wav"))
        #expect(await waitUntil { store.transcriptionsStarted == 3 })
        _ = try await registry.cancel(fresh)
    }

    @Test("Cancelling a running analysis stops it, keeps its results and frees its slot")
    func cancelRunning() async throws {
        let store = FakeSpeechStore()
        store.update {
            $0.behaviour = .hang
            $0.entries = sampleEntries(2)
        }
        let registry = AnalysisRegistry(store: store)
        let id = try registry.start(request())
        #expect(await waitUntil { store.transcriptionsStarted == 1 })
        #expect(try await registry.cancel(id) == .cancelled)
        let snapshot = try registry.snapshot(of: id, offset: 0, limit: 10)
        #expect(snapshot.state == .cancelled)
        #expect(snapshot.total == 2)

        let next = (0..<AnalysisRegistry.maximumRunning).map { _ in () }
        let ids = try next.map { _ in try registry.start(request()) }
        #expect(await waitUntil { store.transcriptionsStarted == 1 + AnalysisRegistry.maximumRunning })
        for id in ids { _ = try await registry.cancel(id) }
    }

    @Test("Cancelling a finished analysis changes nothing")
    func cancelFinished() async throws {
        let registry = AnalysisRegistry(store: FakeSpeechStore())
        let id = try registry.start(request())
        try await registry.wait(for: id, within: .seconds(5))
        #expect(try await registry.cancel(id) == .finished)
    }

    @Test("An unknown id is refused everywhere")
    func unknown() async {
        let registry = AnalysisRegistry(store: FakeSpeechStore())
        #expect(throws: ToolError.unknownAnalysis("nope")) { try registry.snapshot(of: "nope", offset: 0, limit: 1) }
        await #expect(throws: ToolError.unknownAnalysis("nope")) { try await registry.cancel("nope") }
        await #expect(throws: ToolError.unknownAnalysis("nope")) {
            try await registry.wait(for: "nope", within: .seconds(1))
        }
    }

    @Test("The oldest finished analysis is dropped when the limit is reached")
    func eviction() async throws {
        let registry = AnalysisRegistry(store: FakeSpeechStore())
        var ids: [String] = []
        for index in 0..<AnalysisRegistry.maximumHeld {
            let id = try registry.start(request("\(index).wav"))
            try await registry.wait(for: id, within: .seconds(5))
            ids.append(id)
        }
        let extra = try registry.start(request("extra.wav"))
        try await registry.wait(for: extra, within: .seconds(5))
        #expect(throws: ToolError.unknownAnalysis(ids[0])) { try registry.snapshot(of: ids[0], offset: 0, limit: 1) }
        _ = try registry.snapshot(of: ids[1], offset: 0, limit: 1)
        _ = try registry.snapshot(of: extra, offset: 0, limit: 1)
    }

    @Test("When none has finished a new analysis is refused instead of dropping a live one")
    func evictionRefused() async throws {
        let store = FakeSpeechStore()
        store.update { $0.behaviour = .hang }
        let registry = AnalysisRegistry(store: store)
        let ids = try (0..<AnalysisRegistry.maximumHeld).map { try registry.start(request("\($0).wav")) }
        #expect(throws: ToolError.tooManyAnalyses(limit: AnalysisRegistry.maximumHeld)) {
            try registry.start(request("one-too-many.wav"))
        }
        _ = try await registry.cancel(ids[0])
        let fits = try registry.start(request("fits-now.wav"))
        for id in ids.dropFirst() + [fits] { _ = try await registry.cancel(id) }
    }

    @Test("One analysis keeps at most the maximum number of results and says it dropped the rest")
    func resultCap() async throws {
        let store = FakeSpeechStore()
        store.update { $0.entries = sampleEntries(AnalysisRegistry.maximumResults + 5, words: 0) }
        let registry = AnalysisRegistry(store: store)
        let id = try registry.start(request())
        try await registry.wait(for: id, within: .seconds(30))
        let snapshot = try registry.snapshot(of: id, offset: 0, limit: 1)
        #expect(snapshot.total == AnalysisRegistry.maximumResults)
        #expect(snapshot.truncated)
        let text = Format().analysis(snapshot, shownCount: 0, first: 0)
        #expect(text.contains("only the first \(AnalysisRegistry.maximumResults) results"))
    }

    @Test("wait returns at its limit while the analysis is still running")
    func waitLimit() async throws {
        let store = FakeSpeechStore()
        store.update { $0.behaviour = .hang }
        let registry = AnalysisRegistry(store: store)
        let id = try registry.start(request())
        let started = ContinuousClock.now
        try await registry.wait(for: id, within: .milliseconds(150))
        #expect(ContinuousClock.now - started < .seconds(2))
        #expect(try registry.snapshot(of: id, offset: 0, limit: 1).state == .running)
        _ = try await registry.cancel(id)
    }
}

enum ScopedPathFactory {
    static func make(_ path: String) -> ScopedPath {
        try! PathScope(store: FakeSpeechStore()).resolve(path, argument: "path")
    }
}
