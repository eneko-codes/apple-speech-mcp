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

    @Test("The entitlements hold the sandbox, Downloads and Music read only, three read-only folders and the log folder")
    func entitlements() throws {
        let entitlements = try property("Resources/entitlements.plist")
        #expect(
            Set(entitlements.keys) == [
                "com.apple.security.app-sandbox",
                "com.apple.security.files.downloads.read-only",
                "com.apple.security.assets.music.read-only",
                "com.apple.security.temporary-exception.files.home-relative-path.read-only",
                "com.apple.security.temporary-exception.files.home-relative-path.read-write",
            ])
        #expect(entitlements["com.apple.security.files.downloads.read-only"] as? Bool == true)
        #expect(entitlements["com.apple.security.assets.music.read-only"] as? Bool == true)
        #expect(
            entitlements["com.apple.security.temporary-exception.files.home-relative-path.read-only"] as? [String]
                == ["/Desktop/", "/Documents/", "/Code/"])
        #expect(
            entitlements["com.apple.security.temporary-exception.files.home-relative-path.read-write"] as? [String]
                == ["/Library/Logs/codes.eneko.mcp/"])
    }

    @Test("The folders the status tool names are the five the entitlements open, all read only")
    func entitlementsMatchStatus() throws {
        let named = Folders.reachable(home: "").map(\.name)
        #expect(named == ["Desktop", "Documents", "Code", "Downloads", "Music"])
        let entitlements = try property("Resources/entitlements.plist")
        let readOnly = try #require(
            entitlements["com.apple.security.temporary-exception.files.home-relative-path.read-only"] as? [String])
        #expect(readOnly == Folders.reachable(home: "").filter { ["Desktop", "Documents", "Code"].contains($0.name) }.map { $0.path + "/" })
    }

    @Test("Info.plist asks for Desktop, Documents and Downloads, for no volume and for no speech recognition")
    func usageDescriptions() throws {
        let info = try property("Resources/Info.plist")
        let keys = info.keys.filter { $0.hasSuffix("UsageDescription") }
        #expect(
            Set(keys) == ["NSDesktopFolderUsageDescription", "NSDocumentsFolderUsageDescription", "NSDownloadsFolderUsageDescription"])
        for key in keys { #expect((info[key] as? String)?.contains("write") == false, "\(key)") }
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

    @Test("Nothing in the code, scripts or texts names a folder list or a root")
    func noRoots() throws {
        let enumerator = FileManager.default.enumerator(at: Self.root.appending(path: "Sources"), includingPropertiesForKeys: nil)
        let code = (enumerator?.allObjects as? [URL] ?? []).filter { $0.pathExtension == "swift" }
        let texts = ["README.md", "CLAUDE.md", "extension/manifest.json", "scripts/pack.sh"].map { Self.root.appending(path: $0) }
        for file in code + texts {
            let text = try String(contentsOf: file, encoding: .utf8)
            for word in ["read_roots", "readRoots", "--read-roots", "Folders Claude may", "NSSpeechRecognitionUsageDescription"] {
                #expect(!text.contains(word), "\(file.lastPathComponent): \(word)")
            }
        }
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

    @Test("A refusal by the sandbox is told from one by the file's own mode, and names the folder to allow")
    func refusalKinds() {
        let inside = ToolError.macOSRefused(path: UserHome.path + "/Documents/a.m4a").message
        #expect(inside.contains("Files & Folders → apple-speech-mcp and turn on Documents"))
        let outside = ToolError.macOSRefused(path: "/etc/hosts").message
        #expect(outside.contains("outside the folders this server can reach"))
        #expect(outside.contains("write only the custom language models it builds, inside its own container"))
        let unprotected = ToolError.macOSRefused(path: UserHome.path + "/Code/a.m4a").message
        #expect(unprotected.contains("system flag"))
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
