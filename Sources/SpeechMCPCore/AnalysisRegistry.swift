import Foundation
import Synchronization

public enum AnalysisState: Sendable, Equatable {
    case queued
    case running
    case finished
    case failed(String)
    case cancelled

    public var isTerminal: Bool {
        switch self {
        case .queued, .running: return false
        case .finished, .failed, .cancelled: return true
        }
    }

    public var name: String {
        switch self {
        case .queued: return "queued"
        case .running: return "running"
        case .finished: return "finished"
        case .failed: return "failed"
        case .cancelled: return "cancelled"
        }
    }
}

public struct AnalysisSnapshot: Sendable, Equatable {
    public let id: String
    public let state: AnalysisState
    public let module: ModuleKind
    public let requestedLocale: String
    public let selectedLocales: [String]
    public let source: String
    public let total: Int
    public let entries: [TranscriptionEntry]
    public let lastSampleSeconds: Double?
    public let elapsedSeconds: Int
    public let startedOn: Date
    public let truncated: Bool
}

final class AnalysisRecord: Sendable {

    struct State {
        var state = AnalysisState.queued
        var selectedLocales: [String] = []
        var entries: [TranscriptionEntry] = []
        var lastSampleSeconds: Double?
        var cancelRequested = false
        var truncated = false
        var task: Task<Void, Never>?
        var finishedAt: ContinuousClock.Instant?
    }

    let id: String
    let request: TranscriptionRequest
    let startedAt = ContinuousClock.now
    let startedOn = Date()
    private let storage = Mutex(State())

    init(id: String, request: TranscriptionRequest) {
        self.id = id
        self.request = request
    }

    var state: AnalysisState { storage.withLock { $0.state } }

    func withState<Result>(_ body: (inout State) -> Result) -> Result {
        storage.withLock { body(&$0) }
    }

    func receive(_ event: AnalysisEvent) {
        storage.withLock { state in
            switch event {
            case .selectedLocales(let locales): state.selectedLocales = locales
            case .entry(let entry):
                if state.entries.count < AnalysisRegistry.maximumResults {
                    state.entries.append(entry)
                } else {
                    state.truncated = true
                }
            }
        }
    }

    func settle(_ outcome: AnalysisState, summary: AnalysisSummary? = nil) {
        storage.withLock { state in
            guard !state.state.isTerminal else { return }
            state.state = state.cancelRequested ? .cancelled : outcome
            if let summary { state.lastSampleSeconds = summary.lastSampleSeconds }
            state.finishedAt = .now
        }
    }

    func snapshot(offset: Int, limit: Int) -> AnalysisSnapshot {
        storage.withLock { state in
            AnalysisSnapshot(
                id: id, state: state.state, module: request.specification.kind,
                requestedLocale: request.specification.locale, selectedLocales: state.selectedLocales,
                source: request.source.path, total: state.entries.count,
                entries: Array(state.entries.dropFirst(offset).prefix(limit)),
                lastSampleSeconds: state.lastSampleSeconds,
                elapsedSeconds: Int(((state.finishedAt ?? .now) - startedAt).components.seconds),
                startedOn: startedOn, truncated: state.truncated)
        }
    }
}

public final class AnalysisRegistry: Sendable {

    public static let maximumHeld = 16
    public static let maximumRunning = 2
    public static let maximumResults = 20_000

    private struct Held {
        var records: [String: AnalysisRecord] = [:]
        var order: [String] = []
        var waiting: [String] = []
        var running = 0
    }

    private let store: any SpeechStore
    private let held = Mutex(Held())
    private let sequence = Mutex(0)

    public init(store: any SpeechStore) {
        self.store = store
    }

    public func start(_ request: TranscriptionRequest) throws -> String {
        let number = sequence.withLock { value -> Int in
            value += 1
            return value
        }
        let id = "\(Self.fileName(of: request.source.path))#\(number)"
        let record = AnalysisRecord(id: id, request: request)
        let launchNow: Bool = try held.withLock { held in
            if held.order.count >= Self.maximumHeld {
                guard let evictable = held.order.first(where: { held.records[$0]?.state.isTerminal == true })
                else { throw ToolError.tooManyAnalyses(limit: Self.maximumHeld) }
                held.records[evictable] = nil
                held.order.removeAll { $0 == evictable }
            }
            held.records[id] = record
            held.order.append(id)
            if held.running < Self.maximumRunning {
                held.running += 1
                return true
            }
            held.waiting.append(id)
            return false
        }
        if launchNow { launch(record) }
        return id
    }

    static func fileName(of path: String) -> String {
        URL(fileURLWithPath: path).lastPathComponent
    }

    public func fileName(ofAnalysis id: String) -> String? {
        held.withLock { $0.records[id] }.map { Self.fileName(of: $0.request.source.path) }
    }

    private func launch(_ record: AnalysisRecord) {
        let store = store
        let proceed = record.withState { state -> Bool in
            guard state.state == .queued, !state.cancelRequested else { return false }
            state.state = .running
            return true
        }
        guard proceed else {
            slotFreed()
            return
        }
        let task = Task { [self] in
            do {
                let summary = try await store.transcribe(record.request, deliver: record.receive)
                record.settle(.finished, summary: summary)
            } catch is CancellationError {
                record.settle(.cancelled)
            } catch {
                record.settle(.failed(Self.describe(error)))
            }
            slotFreed()
        }
        let cancelled = record.withState { state -> Bool in
            state.task = task
            return state.cancelRequested
        }
        if cancelled { task.cancel() }
    }

    private func slotFreed() {
        let next: AnalysisRecord? = held.withLock { held in
            while let id = held.waiting.first {
                held.waiting.removeFirst()
                if let record = held.records[id], record.state == .queued { return record }
            }
            held.running -= 1
            return nil
        }
        if let next { launch(next) }
    }

    static func describe(_ error: any Error) -> String {
        if let error = error as? ToolError { return error.message }
        return error.localizedDescription
    }

    private func record(_ id: String) throws -> AnalysisRecord {
        guard let record = held.withLock({ $0.records[id] }) else {
            throw ToolError.unknownAnalysis(id)
        }
        return record
    }

    public func wait(for id: String, within limit: Duration) async throws {
        let record = try record(id)
        let deadline = ContinuousClock.now + limit
        while !record.state.isTerminal, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    public func list() -> [AnalysisSnapshot] {
        let records = held.withLock { held in held.order.compactMap { held.records[$0] } }
        return records.map { $0.snapshot(offset: 0, limit: 0) }
    }

    public func snapshot(of id: String, offset: Int, limit: Int) throws -> AnalysisSnapshot {
        try record(id).snapshot(offset: offset, limit: limit)
    }

    public func cancel(_ id: String) async throws -> AnalysisState {
        let record = try record(id)
        let task: Task<Void, Never>? = record.withState { state in
            guard !state.state.isTerminal else { return nil }
            state.cancelRequested = true
            return state.task
        }
        held.withLock { $0.waiting.removeAll { $0 == id } }
        if let task {
            task.cancel()
            _ = await Deadline.run(within: .seconds(10)) { await task.value }
        }
        record.settle(.cancelled)
        return record.state
    }
}
