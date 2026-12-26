import Foundation

public enum ToolError: Error, Equatable {
    case missingArgument(String)
    case badArgument(name: String, reason: String)
    case notFound(path: String)
    case unreadableAudio(path: String)
    case macOSRefused(path: String)
    case filePermissionRefused(path: String)
    case nameMismatch(kind: String, expected: String, present: String)
    case confirmationRequired(effect: String)
    case unsupportedLocale(requested: String, module: String, equivalent: String?)
    case assetsNotInstalled(locale: String, state: String)
    case unknownAnalysis(String)
    case analysisFailed(String)
    case tooManyAnalyses(limit: Int)
    case storeFailure(String)
    case unknownTool(String)
    case timedOut(seconds: Int)
    case aliasNotFollowed(FinderAlias.Problem)

    static let detailWidth = 2_000

    static func macOSRefusal(path: String, home: String = UserHome.path) -> String {
        let folders = Folders.reachable(home: home)
        let reach = "The App Sandbox, which macOS enforces, decides what this server can reach: it can \(Folders.summary(folders))."
        guard let folder = Folders.containing(path, in: folders) else {
            return "macOS refused access to '\(ToolStandard.echo(path))': it is outside the folders this server can reach. \(reach) Copy the file into one of those folders and pass its new path."
        }
        guard folder.isProtectedByPrivacy else {
            return """
                macOS refused access to '\(ToolStandard.echo(path))' although it is inside \(Folders.shortName(folder)), which the \
                sandbox allows. The file or its folder may carry a system flag such as Locked in Finder's Get Info, or an access \
                control entry that denies this server.
                """
        }
        return """
            macOS refused access to '\(ToolStandard.echo(path))' although it is inside \(Folders.shortName(folder)), which the \
            sandbox allows. That is macOS's privacy permission, not the file's own permissions: open System Settings → Privacy & \
            Security → Files & Folders → apple-speech-mcp and turn on \(folder.name). It takes effect at once.
            """
    }

    static func clipped(_ detail: String) -> String {
        detail.count > detailWidth ? String(detail.prefix(detailWidth - 1)) + "…" : detail
    }

    public var message: String {
        switch self {
        case .aliasNotFollowed(let problem):
            return problem.localizedDescription

        case .missingArgument(let name):
            return "Missing required argument '\(name)'."

        case .badArgument(let name, let reason):
            return "Argument '\(name)' is not valid: \(reason)"

        case .notFound(let path):
            return "Nothing exists at '\(ToolStandard.echo(path))'."

        case .unreadableAudio(let path):
            return """
                '\(ToolStandard.echo(path))' could not be opened as audio. inputAudioFile reads \
                what AVAudioFile opens; asset reads the first audio track of what AVAsset opens \
                (audio and video containers). Try the other argument.
                """

        case .macOSRefused(let path):
            return Self.macOSRefusal(path: path)

        case .filePermissionRefused(let path):
            return """
                The file's own permissions do not let this account read it: '\(ToolStandard.echo(path))'. macOS reported an \
                ordinary permission error, not a sandbox or privacy refusal, so System Settings is not the fix. Change the \
                permissions of the file, for example in Finder's Get Info → Sharing & Permissions.
                """

        case .nameMismatch(let kind, let expected, let present):
            return """
                The \(kind) is named '\(ToolStandard.echo(present))', not '\(ToolStandard.echo(expected))'. Nothing was changed.

                expected_name is compared ignoring letter case and surrounding spaces. If the identifier is the one meant, pass the name shown here; if not, look for the right object again.
                """

        case .confirmationRequired(let effect):
            return "This call \(effect). It is refused without confirm=true, and nothing was changed."

        case .unsupportedLocale(let requested, let module, let equivalent):
            let hint =
                equivalent.map {
                    " \(module) offers the equivalent \($0), a near match that can spell words differently; pass it to use it."
                } ?? ""
            return """
                '\(ToolStandard.echo(requested))' is not one of the locales \(module) supports.\(hint) \
                speech_list_locales lists them.
                """

        case .assetsNotInstalled(let locale, let state):
            return """
                The speech assets for '\(ToolStandard.echo(locale))' are \(state) for this \
                program, not installed. Call speech_get_asset_status for the details. If the \
                locale is already installed on this Mac, speech_reserve_locale gives this \
                program its reservation; otherwise speech_install_assets downloads them.
                """

        case .unknownAnalysis(let id):
            return """
                No analysis has the id '\(ToolStandard.echo(id))'. Analyses are held in the \
                memory of this server process, so they end with it, and the oldest finished \
                ones are dropped when new ones start. speech_list_analyses lists the ids held.
                """

        case .analysisFailed(let detail):
            return "The analysis failed: \(Self.clipped(detail))"

        case .tooManyAnalyses(let limit):
            return """
                \(limit) analyses are already held and none has finished. Cancel one with \
                speech_cancel_analysis or wait for one to finish; finished ones are dropped \
                when a new one starts.
                """

        case .storeFailure(let detail):
            return "The Speech framework failed: \(Self.clipped(detail))"

        case .unknownTool(let name):
            return "'\(ToolStandard.echo(name))' is not a tool of this server."

        case .timedOut(let seconds):
            return """
                The call did not finish within \(seconds) seconds and was abandoned. Work that \
                was already started may still happen in the background. An analysis already \
                started keeps running in this server under an id this call could not return; \
                speech_list_analyses lists it, and it ends with the process. Install requests and \
                reservations are consolidated by the system, so repeating one is safe, and \
                speech_get_asset_status shows where it stands. A custom language model may \
                have been written: a large one may not finish within a call. Each call makes a new \
                numbered folder named after identifier and version inside the language-models folder \
                of this server's container, so repeating it leaves the first one behind. Its files \
                appeared when speech_transcribe_dictation, given languageModel with the path \
                <container>/language-models/<identifier>-<version>/language-model.bin, no longer says \
                that nothing exists there.
                """
        }
    }
}
