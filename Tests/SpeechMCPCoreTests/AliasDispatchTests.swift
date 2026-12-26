import Foundation
import Testing

@testable import SpeechMCPCore

@Suite("Finder aliases through a tool call")
struct AliasDispatchTests {

    private let folder: URL
    private let audio: URL
    private let alias: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "speech-alias-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        audio = folder.appending(path: "invented.aiff")
        alias = folder.appending(path: "shortcut.aiff")
        try Data("x".utf8).write(to: audio)
        try URL.writeBookmarkData(try audio.bookmarkData(options: .suitableForBookmarkFile), to: alias)
    }

    private func transcribe(_ store: FakeSpeechStore) async -> ToolOutput {
        await call(
            scopedTools(store), "speech_transcribe", ["locale": "es-ES", "inputAudioFile": .string(alias.path)])
    }

    @Test("An alias is transcribed as its original, and the result says so")
    func followed() async {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FakeSpeechStore()
        let output = await transcribe(store)
        #expect(!output.isError)
        #expect(output.text.contains("is a Finder alias of"))
        let used = store.requests.first.map { URL(fileURLWithPath: $0.source.path).resolvingSymlinksInPath().path }
        #expect(used == audio.resolvingSymlinksInPath().path)
    }

    @Test("An alias whose original is gone fails with the reason, and nothing runs")
    func originalGone() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.removeItem(at: audio)
        let store = FakeSpeechStore()
        let output = await transcribe(store)
        #expect(output.isError)
        #expect(output.text.contains("is a Finder alias whose original cannot be found"))
        #expect(store.requests.isEmpty)
    }
}
