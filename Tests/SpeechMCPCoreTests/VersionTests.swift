import Foundation
import Testing

@testable import SpeechMCPCore

@Suite("Version")
struct VersionTests {

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private static func plist() throws -> [String: Any] {
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/Info.plist"))
        return try #require(
            try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    private static func manifest() throws -> [String: Any] {
        let data = try Data(contentsOf: root.appendingPathComponent("extension/manifest.json"))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test("The manifest, the Info.plist and the source agree on the version")
    func agree() throws {
        #expect(try Self.manifest()["version"] as? String == SpeechMCPServer.version)
        #expect(try Self.plist()["CFBundleShortVersionString"] as? String == SpeechMCPServer.version)
    }

    @Test("The bundle identifier is the one the binary is signed with")
    func identifier() throws {
        #expect(try Self.plist()["CFBundleIdentifier"] as? String == "codes.eneko.apple-speech-mcp")
        let pack = try String(contentsOf: Self.root.appendingPathComponent("scripts/pack.sh"), encoding: .utf8)
        #expect(pack.contains("--identifier \"codes.eneko.$NAME\""))
        #expect(pack.contains("NAME=\"apple-speech-mcp\""))
    }

    @Test("The manifest lists exactly the tools of the catalogue, in order, each described")
    func manifestTools() throws {
        let tools = try #require(try Self.manifest()["tools"] as? [[String: Any]])
        #expect(tools.compactMap { $0["name"] as? String } == ToolCatalog.all().map(\.name))
        for tool in tools {
            #expect((tool["description"] as? String ?? "").isEmpty == false)
        }
    }

    @Test("The README names every tool of the catalogue and no tool that does not exist")
    func readmeTools() throws {
        let readme = try String(contentsOf: Self.root.appendingPathComponent("README.md"), encoding: .utf8)
        let names = Set(ToolCatalog.all().map(\.name))
        for name in names { #expect(readme.contains("`\(name)`"), "\(name)") }
        let mentioned = Set(readme.matches(of: /`(speech_[a-z_]+)`/).map { String($0.1) })
        #expect(mentioned.subtracting(names).isEmpty, "\(mentioned.subtracting(names))")
    }

    @Test("The server name matches the manifest")
    func name() throws {
        #expect(try Self.manifest()["name"] as? String == SpeechMCPServer.name)
    }
}
