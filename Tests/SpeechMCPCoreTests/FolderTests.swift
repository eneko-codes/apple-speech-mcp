import Foundation
import Testing

@testable import SpeechMCPCore

@Suite("What the repository's files grant and say")
struct FolderTests {

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func property(_ path: String) throws -> [String: Any] {
        let data = try Data(contentsOf: Self.root.appending(path: path))
        return try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    @Test("The entitlements hold the sandbox, the folders the person chooses and the log folder")
    func entitlements() throws {
        let entitlements = try property("Resources/entitlements.plist")
        #expect(
            Set(entitlements.keys) == [
                "com.apple.security.app-sandbox",
                "com.apple.security.files.user-selected.read-only",
                "com.apple.security.files.bookmarks.app-scope",
                "com.apple.security.temporary-exception.files.home-relative-path.read-write",
            ])
        #expect(
            entitlements["com.apple.security.temporary-exception.files.home-relative-path.read-write"] as? [String]
                == ["/Library/Logs/codes.eneko.mcp/"])
    }

    @Test("Info.plist declares no speech recognition and no other permission")
    func usageDescriptions() throws {
        let info = try property("Resources/Info.plist")
        #expect(info.keys.filter { $0.hasSuffix("UsageDescription") }.isEmpty)
    }

    @Test("The manifest has no folder setting and passes the program no arguments")
    func manifestHasNoFolderSettings() throws {
        let data = try Data(contentsOf: Self.root.appending(path: "extension/manifest.json"))
        let manifest = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(manifest["user_config"] == nil)
        let server = try #require(manifest["server"] as? [String: Any])
        let configuration = try #require(server["mcp_config"] as? [String: Any])
        #expect(configuration["args"] == nil)
    }

    @Test("A call names the files and locales in its arguments, never its heard text or its strings")
    func objectsOfACall() {
        let tools = scopedTools()
        let objects = tools.declaredObjects(in: [
            "inputAudioFile": "/Users/user/Documents/meeting.m4a", "languageModel": "~/Downloads/model.bin",
            "locale": "es-ES", "contextualStrings": ["secret-word"],
        ])
        #expect(objects.contains(TouchedObject(name: "meeting.m4a", identifier: "/Users/user/Documents/meeting.m4a")))
        #expect(objects.contains(TouchedObject(name: "model.bin", identifier: UserHome.path + "/Downloads/model.bin")))
        #expect(objects.contains(TouchedObject(name: "Spanish (Spain)", identifier: "es-ES")))
        #expect(!objects.map { "\($0.name) \($0.identifier ?? "")" }.joined().contains("secret-word"))
    }

    @Test("A failure names the audio file it was about and the kind of error, never the text of the error")
    func failuresNameTheirObject() async {
        let store = FakeSpeechStore()
        store.update { $0.missingFiles = ["/invented/frase.aiff"] }
        let result = await call(
            scopedTools(store), "speech_transcribe", ["locale": "es-ES", "inputAudioFile": "/invented/frase.aiff"])
        #expect(result.isError)
        #expect(result.failure == "ToolError.notFound")
        #expect(result.objects == [
            TouchedObject(name: "frase.aiff", identifier: "/invented/frase.aiff"),
            Format.locale("es-ES"),
        ])
    }

    @Test("A refusal by the sandbox is told from one by the file's own mode, and names the tool that lets the person choose the folder")
    func refusalKinds() {
        let folders = ChosenFolders(paths: ["/Users/user/Work"], canWrite: false)
        let outside = ToolError.macOSRefusal(path: "/etc/hosts", folders: folders)
        #expect(outside.contains("outside the folders the person chose") && outside.contains("/Users/user/Work"))
        #expect(outside.contains("speech_choose_folder"))
        let inside = ToolError.macOSRefusal(path: "/Users/user/Work/a.m4a", folders: folders)
        #expect(inside.contains("although the person chose its folder") && !inside.contains("speech_choose_folder"))
        #expect(ToolError.filePermissionRefused(path: "/p").message.contains("not a sandbox or privacy refusal"))
    }

    @Test("No tool takes a folder, a root or a path to write")
    func noFolderArguments() {
        for tool in ToolCatalog.all() {
            let names = Set((tool.inputSchema.objectValue?["properties"]?.objectValue ?? [:]).keys)
            #expect(names.isDisjoint(with: ["readRoots", "read_roots", "outputURL", "outputFolder"]), "\(tool.name)")
        }
    }
}
