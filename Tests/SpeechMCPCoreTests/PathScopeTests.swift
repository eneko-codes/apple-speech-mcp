import Foundation
import Testing

@testable import SpeechMCPCore

@Suite("Path scope")
struct PathScopeTests {

    private func scope(resolutions: [String: String] = [:]) -> PathScope {
        let store = FakeSpeechStore()
        store.update { $0.resolutions = resolutions }
        return PathScope(store: store)
    }

    @Test("A path resolves to where the store says it lands, with no trailing slash")
    func resolves() throws {
        let linked = scope(resolutions: ["/elsewhere/link": "/Users/invented/Documents/a.wav"])
        #expect(try linked.resolve("/elsewhere/link", argument: "asset").path == "/Users/invented/Documents/a.wav")
        #expect(try scope().resolve("/Users/invented/Documents/", argument: "asset").path == "/Users/invented/Documents")
    }

    @Test("An empty path is refused, naming the argument")
    func empty() {
        do {
            _ = try scope().resolve("   ", argument: "inputAudioFile")
            Issue.record("must be refused")
        } catch let error as ToolError {
            #expect(error == .badArgument(name: "inputAudioFile", reason: "it is empty"))
        } catch {
            Issue.record("wrong error")
        }
    }

    @Test("A path outside the chosen folders is not judged here: the sandbox refuses it when it is opened")
    func nothingLimitsAPath() throws {
        #expect(try scope().resolve("/etc/hosts", argument: "asset").path == "/etc/hosts")
    }
}
