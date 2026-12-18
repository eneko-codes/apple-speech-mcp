import Foundation
import Testing

@testable import SpeechMCPCore

@Suite("Diagnostics")
struct DiagnosticsTests {

    @Test("A tool name that is not one of ours cannot forge a log line")
    func toolName() {
        #expect(Diagnostics.toolName("speech_status") == "speech_status")
        #expect(Diagnostics.toolName("x\nforged") == "invalid")
        #expect(Diagnostics.toolName("") == "invalid")
        #expect(Diagnostics.toolName("Upper") == "invalid")
        #expect(Diagnostics.toolName(String(repeating: "a", count: 65)) == "invalid")
        #expect(Diagnostics.toolName(String(repeating: "a", count: 64)) != "invalid")
    }

    @Test("An error is reduced to its kind and never carries its payload")
    func kind() {
        #expect(Diagnostics.kind(of: ToolError.notFound(path: "/secret")) == "ToolError.notFound")
        #expect(Diagnostics.kind(of: ToolError.macOSRefused(path: "/secret")) == "ToolError.macOSRefused")
        let bridged = NSError(domain: "Domain", code: 7, userInfo: [NSLocalizedDescriptionKey: "/secret"])
        #expect(Diagnostics.kind(of: bridged) == "Domain#7")
    }

    @Test("A line names the process and ends with a newline")
    func line() {
        let text = Diagnostics.line("info", "event", processID: 42)
        #expect(text.contains("[42] event"))
        #expect(text.hasSuffix("\n"))
        #expect(text.filter { $0 == "\n" }.count == 1)
    }
}
