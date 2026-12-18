import CoreMedia
import Foundation
import Speech
import Testing

@testable import SpeechMCPCore

@Suite("System store: the parts that need no model")
struct SystemSpeechStoreTests {

    private struct Folder {
        let root: URL
        init() throws {
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("speech-store-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        }
        func remove() {
            chmod(root.appendingPathComponent("closed").path, 0o700)
            try? FileManager.default.removeItem(at: root)
        }
        func folder(_ name: String) throws -> URL {
            let url = root.appendingPathComponent(name, isDirectory: true)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
    }

    @Test("A link is resolved to where it lands, and a path through a link names the real file")
    func links() throws {
        let folder = try Folder()
        defer { folder.remove() }
        let real = try folder.folder("real")
        try Data("x".utf8).write(to: real.appendingPathComponent("a.wav"))
        let alias = folder.root.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: real)
        let scope = PathScope(store: SystemSpeechStore())
        let resolved = try scope.resolve(alias.appendingPathComponent("a.wav").path, argument: "inputAudioFile")
        #expect(resolved.path == real.resolvingSymlinksInPath().appendingPathComponent("a.wav").path)
        let climbing = try scope.resolve(real.path + "/../real/a.wav", argument: "inputAudioFile")
        #expect(climbing.path == resolved.path)
    }

    @Test("A file, a missing file and a folder are told apart before any analysis")
    func requireReadableFile() throws {
        let folder = try Folder()
        defer { folder.remove() }
        let store = SystemSpeechStore()
        let file = folder.root.appendingPathComponent("a.wav")
        try Data("x".utf8).write(to: file)
        try store.requireReadableFile(file.path)
        #expect(throws: ToolError.notFound(path: folder.root.appendingPathComponent("b.wav").path)) {
            try store.requireReadableFile(folder.root.appendingPathComponent("b.wav").path)
        }
        do {
            try store.requireReadableFile(folder.root.path)
            Issue.record("a folder must be refused")
        } catch let error as ToolError {
            #expect(error.message.contains("is a folder; give an audio file"))
        } catch {
            Issue.record("wrong error")
        }
        chmod(file.path, 0o000)
        defer { chmod(file.path, 0o600) }
        #expect(throws: ToolError.filePermissionRefused(path: file.path)) {
            try store.requireReadableFile(file.path)
        }
    }

    @Test("A path that is not absolute is refused, and a leading tilde is the user's home")
    func canonicalise() throws {
        let store = SystemSpeechStore()
        #expect(throws: ToolError.self) { try store.canonicalise("relative/a.wav") }
        let home = try store.canonicalise("~/").path
        #expect(home == URL(fileURLWithPath: UserHome.path).resolvingSymlinksInPath().path)
        let nonexistent = try store.canonicalise("/var/speech-audit-absent/a.wav").path
        #expect(nonexistent == "/var/speech-audit-absent/a.wav")
    }

    @Test("A model folder that exists is never reused: the next one gets a number")
    func newFolderNeverReuses() throws {
        let folder = try Folder()
        defer { folder.remove() }
        let parent = folder.root.appendingPathComponent("models", isDirectory: true)
        let first = try SystemSpeechStore.newFolder(named: "faro-1", in: parent)
        try Data("kept".utf8).write(to: first.appendingPathComponent("language-model.bin"))
        let second = try SystemSpeechStore.newFolder(named: "faro-1", in: parent)
        let third = try SystemSpeechStore.newFolder(named: "faro-1", in: parent)
        #expect([first, second, third].map(\.lastPathComponent) == ["faro-1", "faro-1 2", "faro-1 3"])
        #expect(try Data(contentsOf: first.appendingPathComponent("language-model.bin")) == Data("kept".utf8))
    }

    @Test("Locale spellings that mean one locale share a key")
    func localeKeys() {
        #expect(SystemSpeechStore.key(of: "es_ES") == SystemSpeechStore.key(of: "es-ES"))
        #expect(SystemSpeechStore.key(of: "es-ES") != SystemSpeechStore.key(of: "es-MX"))
        #expect(SpeechTools.localeKey("ES_es") == SpeechTools.localeKey("es-ES"))
    }

    @Test("A Speech error that has a next step names the tool for it, and an unknown code is still reported")
    func translation() {
        func message(_ code: SFSpeechError.Code) -> String {
            let error = SystemSpeechStore.translate(NSError(domain: SFSpeechError.errorDomain, code: code.rawValue))
            return (error as? ToolError)?.message ?? "\(error)"
        }
        #expect(message(.tooManyAssetLocalesAllocated).contains("speech_release_locale"))
        #expect(message(.assetLocaleNotAllocated).contains("speech_reserve_locale"))
        #expect(message(.insufficientResources).contains("too many simultaneous analyses"))
        let unknown = SystemSpeechStore.translate(NSError(domain: SFSpeechError.errorDomain, code: 9_999))
        #expect((unknown as? ToolError)?.message.contains("Speech error 9999") == true)
        let other = NSError(domain: "Other", code: 1)
        #expect(SystemSpeechStore.translate(other) as NSError == other)
        #expect(SystemSpeechStore.translate(CancellationError()) is CancellationError)
        #expect(SystemSpeechStore.translate(ToolError.notFound(path: "/x")) as? ToolError == .notFound(path: "/x"))
    }

    @Test("A result keeps its runs only when Speech attached times or confidence to them")
    func entryRuns() {
        let range = CMTimeRange(start: CMTime(seconds: 1, preferredTimescale: 600), duration: CMTime(seconds: 2, preferredTimescale: 600))
        let plain = SystemSpeechStore.entry(range: range, text: AttributedString("hola mundo"), alternatives: [])
        #expect(plain.runs.isEmpty)
        #expect(plain.text == "hola mundo")
        #expect(plain.start == 1 && plain.duration == 2)

        var annotated = AttributedString("hola")
        annotated.audioTimeRange = CMTimeRange(
            start: CMTime(seconds: 1.5, preferredTimescale: 600), duration: CMTime(seconds: 0.5, preferredTimescale: 600))
        annotated.transcriptionConfidence = 0.75
        let entry = SystemSpeechStore.entry(
            range: range, text: annotated, alternatives: [annotated, AttributedString("ola")])
        #expect(entry.runs.count == 1)
        #expect(entry.runs.first?.start == 1.5)
        #expect(entry.runs.first?.duration == 0.5)
        #expect(entry.runs.first?.confidence == 0.75)
        #expect(entry.alternatives == ["hola", "ola"])

        let single = SystemSpeechStore.entry(range: range, text: annotated, alternatives: [annotated])
        #expect(single.alternatives.isEmpty)
    }
}
