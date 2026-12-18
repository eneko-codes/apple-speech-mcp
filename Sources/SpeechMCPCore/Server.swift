import Foundation

public enum SpeechMCPServer {

    public static let name = "apple-speech-mcp"
    public static let version = "1.0.0"

    public static let instructions = """
        Transcribes spoken audio on this Mac through Apple's Speech framework: SpeechAnalyzer with \
        SpeechTranscriber or DictationTranscriber, the locale assets they need and custom language \
        models. Audio never leaves this Mac; only speech_install_assets downloads anything, and that is \
        models from Apple. Each tool's description holds what it needs.

        The App Sandbox decides which files can be read: ~/Desktop, ~/Documents, ~/Code, ~/Downloads \
        and ~/Music. A locale must be installed and reserved for this program before it transcribes. \
        A recording too long for one call is held under an id and collected with speech_get_results. \
        A call not finished after \(SpeechTools.defaultTimeout.components.seconds) seconds is abandoned.
        """

    public static func run(
        store: any SpeechStore = SystemSpeechStore()
    ) async {
        Diagnostics.started(version: version)
        await serveStandardStreams(
            handler: handler(tools: SpeechTools(store: store), log: CallLog(server: name).append))
    }

    public static func handler(
        tools: SpeechTools, log: @escaping @Sendable (String) -> Void
    ) -> MCPHandler {
        MCPHandler(
            name: name, version: version, instructions: instructions,
            catalog: ToolCatalog.all(), tools: tools, log: log)
    }
}
