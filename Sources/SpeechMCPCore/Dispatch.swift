import Foundation

public struct SpeechTools: ToolHandler {
    private let store: any SpeechStore
    private let scope: PathScope
    private let format: Format
    private let registry: AnalysisRegistry
    private let timeout: Duration
    private let analysisWait: Duration
    private let installWait: Duration

    public static let defaultTimeout = Duration.seconds(190)
    public static let defaultAnalysisWait = Duration.seconds(170)
    public static let defaultInstallWait = Duration.seconds(150)

    struct Reply {
        let text: String
        let objects: [TouchedObject]
        var count: Int?

        init(_ text: String, objects: [TouchedObject], count: Int? = nil) {
            self.text = text
            self.objects = objects
            self.count = count
        }
    }

    public init(
        store: any SpeechStore,
        timeout: Duration = SpeechTools.defaultTimeout,
        analysisWait: Duration = SpeechTools.defaultAnalysisWait,
        installWait: Duration = SpeechTools.defaultInstallWait
    ) {
        self.store = store
        self.format = Format()
        self.scope = PathScope(store: store)
        self.registry = AnalysisRegistry(store: store)
        self.timeout = timeout
        self.analysisWait = analysisWait
        self.installWait = installWait
    }

    public func handle(_ parameters: ToolCall) async -> ToolOutput {
        let started = ContinuousClock.now
        let declared = declaredObjects(in: parameters.arguments)
        let trail = FinderAlias.Trail()
        let outcome = await FinderAlias.$trail.withValue(trail) {
            await ToolStandard.$noticesAddedLater.withValue({ trail.notices }) {
                await Deadline.run(within: timeout) {
                    do {
                        return Result<Reply, any Error>.success(try await run(parameters))
                    } catch {
                        return .failure(error)
                    }
                }
            }
        }
        switch outcome {
        case .success(let reply)?:
            return ToolOutput(
                text: ToolStandard.withNotices(trail.notices, reply.text), objects: reply.objects, count: reply.count)
        case .failure(let error)?:
            return failure(error, tool: parameters.name, since: started, objects: declared, notices: trail.notices)
        case nil:
            return failure(
                ToolError.timedOut(seconds: Int(timeout.components.seconds)),
                tool: parameters.name, since: started, objects: declared, notices: trail.notices)
        }
    }

    private static let fileArguments = ["inputAudioFile", "asset", "languageModel", "vocabulary"]
    private static let localeArguments = ["locale", "reservedLocale"]

    func declaredObjects(in arguments: [String: Value]?) -> [TouchedObject] {
        var found: [TouchedObject] = []
        for name in Self.fileArguments {
            guard let text = arguments?[name]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                !text.isEmpty
            else { continue }
            let path = URL(fileURLWithPath: UserHome.expandingTilde(in: text)).standardizedFileURL.path
            found.append(TouchedObject(name: URL(fileURLWithPath: path).lastPathComponent, identifier: path))
        }
        for name in Self.localeArguments {
            guard let text = arguments?[name]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                !text.isEmpty
            else { continue }
            found.append(Format.locale(ToolStandard.echo(text)))
        }
        if let id = arguments?["id"]?.stringValue, let file = registry.fileName(ofAnalysis: id) {
            found.append(TouchedObject(name: file, identifier: id))
        }
        return found
    }

    private func failure(
        _ error: any Error, tool: String, since started: ContinuousClock.Instant,
        objects: [TouchedObject], notices: [String]
    ) -> ToolOutput {
        Diagnostics.toolFailed(tool, error: error, since: started)
        let reported = error as? ToolError ?? ToolError.storeFailure(error.localizedDescription)
        return ToolOutput(
            failure: Diagnostics.kind(of: reported), text: ToolStandard.withNotices(notices, reported.message),
            objects: objects)
    }

    private func run(_ parameters: ToolCall) async throws -> Reply {
        let arguments = Arguments(parameters.arguments)

        switch parameters.name {
        case ToolCatalog.statusName:
            return try await status(arguments)
        case ToolCatalog.listLocalesName:
            return try await listLocales(arguments)
        case ToolCatalog.getAssetStatusName:
            return try await getAssetStatus(arguments)
        case ToolCatalog.installAssetsName:
            return try await installAssets(arguments)
        case ToolCatalog.reserveLocaleName:
            return try await reserveLocale(arguments)
        case ToolCatalog.releaseLocaleName:
            return try await releaseLocale(arguments)
        case ToolCatalog.transcribeName:
            return try await transcribe(arguments, kind: .speechTranscriber)
        case ToolCatalog.transcribeDictationName:
            return try await transcribe(arguments, kind: .dictationTranscriber)
        case ToolCatalog.listAnalysesName:
            return try listAnalyses(arguments)
        case ToolCatalog.getResultsName:
            return try await getResults(arguments)
        case ToolCatalog.cancelAnalysisName:
            return try await cancelAnalysis(arguments)
        case ToolCatalog.prepareCustomLanguageModelName:
            return try await prepareCustomLanguageModel(arguments)
        case ToolCatalog.listSupportedPhonemesName:
            return try listSupportedPhonemes(arguments)
        default:
            throw ToolError.unknownTool(parameters.name)
        }
    }

    static func localeKey(_ identifier: String) -> String {
        Locale(identifier: identifier).identifier(.bcp47).lowercased()
    }

    private func supportedLocale(_ requested: String, in kind: ModuleKind) async throws -> String {
        let key = Self.localeKey(requested)
        if let match = await store.locales(of: kind).first(where: { Self.localeKey($0.identifier) == key }) {
            return match.identifier
        }
        throw ToolError.unsupportedLocale(
            requested: requested, module: kind.rawValue,
            equivalent: await store.equivalentLocale(to: requested, in: kind))
    }

    private func status(_ arguments: Arguments) async throws -> Reply {
        try arguments.allowOnly([])
        let speech = await store.status()
        return Reply(format.status(speech: speech, binaryPath: Self.binaryPath), objects: [])
    }

    private func listLocales(_ arguments: Arguments) async throws -> Reply {
        try arguments.allowOnly(["module", "equivalentTo", "limit", "offset"])
        let kind = try moduleKind(arguments)
        let asked = try arguments.optionalString("equivalentTo")
        let page = try arguments.page(
            defaultLimit: ToolCatalog.defaultLocaleLimit, limits: ToolCatalog.localeLimitRange)
        let rows = await store.locales(of: kind).sorted { $0.identifier < $1.identifier }
        var equivalent: (asked: String, found: String?)?
        if let asked {
            equivalent = (asked, await store.equivalentLocale(to: asked, in: kind))
        }
        let shown = Array(rows.dropFirst(page.offset).prefix(page.limit))
        let text = ToolStandard.page(
            of: rows, limit: page.limit, offset: page.offset, things: "locales",
            notices: arguments.notices
        ) { shown in
            format.locales(module: kind, shown: shown, total: rows.count, equivalentTo: equivalent)
        }
        return Reply(text, objects: shown.map { Format.locale($0.identifier) })
    }

    private func moduleKind(_ arguments: Arguments) throws -> ModuleKind {
        let name = try arguments.requiredChoice("module", among: ToolCatalog.modules)
        return ModuleKind(rawValue: name) ?? .speechTranscriber
    }

    private func specification(
        _ arguments: Arguments, kind: ModuleKind, locale: String
    ) throws -> ModuleSpecification {
        var specification = ModuleSpecification(kind: kind, locale: locale)
        specification.preset = try arguments.choice("preset", among: ToolCatalog.presets(for: kind))
        if kind == .dictationTranscriber {
            specification.contentHints = try arguments.choices("contentHints", among: ToolCatalog.contentHints)
        } else if arguments.has("contentHints") {
            throw ToolError.badArgument(name: "contentHints", reason: "only DictationTranscriber has content hints")
        }
        specification.transcriptionOptions = try arguments.choices(
            "transcriptionOptions", among: ToolCatalog.transcriptionOptions(for: kind))
        specification.reportingOptions = try arguments.choices(
            "reportingOptions", among: ToolCatalog.reportingOptions(for: kind))
        specification.attributeOptions = try arguments.choices(
            "attributeOptions", among: ToolCatalog.attributeOptions)
        specification.sensitivityLevel = try arguments.choice(
            "sensitivityLevel", among: ToolCatalog.sensitivityLevels)

        let hasOptions =
            !specification.contentHints.isEmpty || !specification.transcriptionOptions.isEmpty
            || !specification.reportingOptions.isEmpty || !specification.attributeOptions.isEmpty
        if specification.preset != nil, hasOptions {
            throw ToolError.badArgument(
                name: "preset", reason: "give a preset or the option arguments, not both")
        }
        if specification.preset == nil, !hasOptions {
            specification.preset = kind == .speechTranscriber ? "transcription" : "longDictation"
        }
        return specification
    }

    private func getAssetStatus(_ arguments: Arguments) async throws -> Reply {
        try arguments.allowOnly(Self.assetArguments)
        let kind = try moduleKind(arguments)
        let locale = try await supportedLocale(try arguments.requiredString("locale"), in: kind)
        let specification = try specification(arguments, kind: kind, locale: locale)
        let report = try await store.assetStatus(specification)
        return Reply(
            format.assetStatus(specification: specification, report: report),
            objects: [Format.locale(locale)])
    }

    private static let assetArguments = [
        "module", "locale", "preset", "contentHints", "transcriptionOptions", "reportingOptions",
        "attributeOptions", "sensitivityLevel",
    ]

    private func installAssets(_ arguments: Arguments) async throws -> Reply {
        try arguments.allowOnly(Self.assetArguments + ["confirm"])
        try arguments.requireConfirmation(
            effect: "downloads speech models from Apple's servers and reserves a locale for this program")
        let kind = try moduleKind(arguments)
        let locale = try await supportedLocale(try arguments.requiredString("locale"), in: kind)
        let specification = try specification(arguments, kind: kind, locale: locale)
        let outcome = try await store.install(specification, deadline: .now + installWait)
        return Reply(
            format.install(specification: specification, outcome: outcome),
            objects: [Format.locale(locale)])
    }

    private func reserveLocale(_ arguments: Arguments) async throws -> Reply {
        try arguments.allowOnly(["locale"])
        let requested = try arguments.requiredString("locale")
        var matched: String?
        for kind in ModuleKind.allCases where matched == nil {
            matched = try? await supportedLocale(requested, in: kind)
        }
        guard let matched else {
            throw ToolError.unsupportedLocale(
                requested: requested, module: "SpeechTranscriber or DictationTranscriber",
                equivalent: await store.equivalentLocale(to: requested, in: .speechTranscriber))
        }
        let reserved = try await store.reserve(locale: matched)
        return Reply(
            format.reservation(
                verb: "reserved now", locale: matched, changed: reserved, status: await store.status()),
            objects: [Format.locale(matched)])
    }

    private func releaseLocale(_ arguments: Arguments) async throws -> Reply {
        try arguments.allowOnly(["reservedLocale", "expected_name", "confirm"])
        let requested = try arguments.requiredString("reservedLocale")
        let expected = try arguments.expectedName()
        try arguments.requireConfirmation(
            effect: "releases a locale reservation, after which the system may remove its assets and a new download may be needed")
        let key = Self.localeKey(requested)
        let reserved = await store.status().reservedLocales.first { Self.localeKey($0) == key }
        let present = Format.localeName(reserved ?? requested)
        try Self.requireName(expected, present: present, kind: "locale")
        let released = await store.release(reservedLocale: requested)
        return Reply(
            format.reservation(
                verb: "released now", locale: reserved ?? requested, changed: released, status: await store.status()),
            objects: [Format.locale(reserved ?? requested)])
    }

    static func requireName(_ expected: String, present: String, kind: String) throws {
        func normalised(_ text: String) -> String {
            text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        guard normalised(expected) == normalised(present) else {
            throw ToolError.nameMismatch(kind: kind, expected: expected, present: present)
        }
    }

    private func transcribe(_ arguments: Arguments, kind: ModuleKind) async throws -> Reply {
        let started = ContinuousClock.now
        var allowed = ["locale", "preset", "transcriptionOptions", "reportingOptions", "attributeOptions",
            "sensitivityLevel", "inputAudioFile", "asset", "limit"]
        if kind == .dictationTranscriber {
            allowed += ["contentHints", "contextualStrings", "languageModel", "vocabulary", "weight"]
        }
        try arguments.allowOnly(allowed)

        let inputAudioFile = try arguments.optionalString("inputAudioFile")
        let asset = try arguments.optionalString("asset")
        let source: AudioSource
        switch (inputAudioFile, asset) {
        case (let path?, nil): source = .inputAudioFile(try scope.resolve(path, argument: "inputAudioFile"))
        case (nil, let path?): source = .asset(try scope.resolve(path, argument: "asset"))
        default:
            throw ToolError.badArgument(
                name: "inputAudioFile", reason: "give exactly one of inputAudioFile and asset")
        }
        let limit = try arguments.int(
            "limit", default: ToolCatalog.defaultResultLimit, in: ToolCatalog.resultLimitRange)

        let locale = try await supportedLocale(try arguments.requiredString("locale"), in: kind)
        var specification = try specification(arguments, kind: kind, locale: locale)
        var contextualStrings: [String] = []
        if kind == .dictationTranscriber {
            contextualStrings = try arguments.stringArray(
                "contextualStrings", longest: ToolCatalog.longestContextualStrings)
            if let model = try arguments.optionalString("languageModel") {
                specification.languageModel = try scope.resolve(model, argument: "languageModel")
                if let vocabulary = try arguments.optionalString("vocabulary") {
                    specification.vocabulary = try scope.resolve(vocabulary, argument: "vocabulary")
                }
                specification.weight = try arguments.double("weight", in: ToolCatalog.weightRange)
            } else if arguments.has("vocabulary") || arguments.has("weight") {
                throw ToolError.badArgument(
                    name: arguments.has("vocabulary") ? "vocabulary" : "weight",
                    reason: "it needs languageModel")
            }
        }

        try store.requireReadableFile(source.path)
        if let model = specification.languageModel { try store.requireReadableFile(model.path) }
        if let vocabulary = specification.vocabulary { try store.requireReadableFile(vocabulary.path) }

        let report = try await store.assetStatus(specification)
        guard report.state == .installed else {
            throw ToolError.assetsNotInstalled(locale: locale, state: report.state.rawValue)
        }

        let id = try registry.start(
            TranscriptionRequest(
                specification: specification, source: source, contextualStrings: contextualStrings))
        try await registry.wait(for: id, within: analysisWait - (ContinuousClock.now - started))
        if case .failed(let detail) = try registry.snapshot(of: id, offset: 0, limit: 1).state {
            throw ToolError.analysisFailed(detail)
        }
        return try render(
            id: id, offset: 0, limit: limit, notices: arguments.notices, timeLimitReached: true,
            continueWithGetResults: true)
    }

    private func analysisObject(_ id: String) -> TouchedObject {
        TouchedObject(name: registry.fileName(ofAnalysis: id) ?? id, identifier: id)
    }

    private func render(
        id: String, offset: Int, limit: Int, notices: [String], timeLimitReached: Bool,
        continueWithGetResults: Bool = false
    ) throws -> Reply {
        let snapshot = try registry.snapshot(of: id, offset: offset, limit: limit)
        let text = ToolStandard.fitting(limit) { size in
            let shown = Swift.min(size, snapshot.entries.count)
            var found = notices
            if continueWithGetResults {
                if shown < snapshot.total {
                    found.append(
                        "Showing 1–\(shown) of \(snapshot.total) results. Call speech_get_results with id=\(id) and offset=\(shown) for the next page."
                    )
                }
            } else if let position = Notice.page(
                offset: offset, count: shown, total: snapshot.total, things: "results")
            {
                found.append(position)
            }
            if snapshot.truncated {
                found.append(
                    "Only the first \(AnalysisRegistry.maximumResults) results of this analysis are held; later ones were dropped and cannot be read.")
            }
            if snapshot.state == .queued {
                found.append(
                    "Queued: \(AnalysisRegistry.maximumRunning) analyses are already running, the most this server runs at once, so this one has not started. It starts when one of them finishes or is cancelled with speech_cancel_analysis.")
            }
            if !snapshot.state.isTerminal {
                found.append(
                    timeLimitReached
                        ? "Partial: the time limit was reached after \(snapshot.total) results. The analysis is \(snapshot.state.name) and keeps going; collect more with speech_get_results id=\(id)."
                        : "The analysis is \(snapshot.state.name), so \(snapshot.total) results exist so far. Call speech_get_results id=\(id) again for more.")
            }
            return ToolStandard.withNotices(
                found, format.analysis(snapshot, shownCount: shown, first: offset))
        }
        return Reply(text, objects: [analysisObject(id)])
    }

    private func listAnalyses(_ arguments: Arguments) throws -> Reply {
        try arguments.allowOnly(["limit", "offset"])
        let page = try arguments.page(
            defaultLimit: ToolCatalog.defaultAnalysisLimit, limits: ToolCatalog.analysisLimitRange)
        let rows = registry.list()
        let text = ToolStandard.page(
            of: rows, limit: page.limit, offset: page.offset, things: "analyses",
            notices: arguments.notices
        ) { shown in format.analyses(shown) }
        return Reply(
            text,
            objects: rows.dropFirst(page.offset).prefix(page.limit).map {
                TouchedObject(name: AnalysisRegistry.fileName(of: $0.source), identifier: $0.id)
            })
    }

    private func getResults(_ arguments: Arguments) async throws -> Reply {
        try arguments.allowOnly(["id", "limit", "offset"])
        let id = try arguments.requiredString("id")
        let page = try arguments.page(
            defaultLimit: ToolCatalog.defaultResultLimit, limits: ToolCatalog.resultLimitRange)
        return try render(
            id: id, offset: page.offset, limit: page.limit, notices: arguments.notices,
            timeLimitReached: false)
    }

    private func cancelAnalysis(_ arguments: Arguments) async throws -> Reply {
        try arguments.allowOnly(["id", "expected_name"])
        let id = try arguments.requiredString("id")
        let expected = try arguments.expectedName()
        guard let present = registry.fileName(ofAnalysis: id) else { throw ToolError.unknownAnalysis(id) }
        try Self.requireName(expected, present: present, kind: "audio file of the analysis")
        let state = try await registry.cancel(id)
        return Reply(
            format.cancellation(id: id, audioFile: present, state: state),
            objects: [analysisObject(id)])
    }

    private static func validName(_ text: String, argument: String) throws -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        guard text.count <= ToolCatalog.longestIdentifier,
            text.unicodeScalars.allSatisfy({ allowed.contains($0) }), text != ".", text != ".."
        else {
            throw ToolError.badArgument(
                name: argument,
                reason: "use letters, digits, . _ - only, at most \(ToolCatalog.longestIdentifier) characters")
        }
        return text
    }

    private func prepareCustomLanguageModel(_ arguments: Arguments) async throws -> Reply {
        try arguments.allowOnly([
            "locale", "identifier", "version", "phraseCounts", "customPronunciations", "templates",
            "classes", "ignoresCache",
        ])
        let locale = try await supportedLocale(
            try arguments.requiredString("locale"), in: .dictationTranscriber)
        var request = CustomLanguageModelRequest(
            locale: locale,
            identifier: try Self.validName(try arguments.requiredString("identifier"), argument: "identifier"),
            version: try Self.validName(try arguments.requiredString("version"), argument: "version"))
        request.ignoresCache = try arguments.bool("ignoresCache", default: false)

        request.phraseCounts = try Self.phraseCounts(
            try arguments.objectArray("phraseCounts", longest: ToolCatalog.longestPhraseCounts),
            argument: "phraseCounts", textField: "phrase", arguments: arguments)
        request.templates = try Self.phraseCounts(
            try arguments.objectArray("templates", longest: ToolCatalog.longestTemplates),
            argument: "templates", textField: "body", arguments: arguments)
        request.customPronunciations = try arguments.objectArray(
            "customPronunciations", longest: ToolCatalog.longestPronunciations
        ).map { entry in
            guard let grapheme = entry["grapheme"]?.stringValue, !grapheme.isEmpty,
                let phonemes = entry["phonemes"]?.arrayValue,
                phonemes.count <= ToolCatalog.longestPhonemes,
                phonemes.allSatisfy({ $0.stringValue != nil })
            else {
                throw ToolError.badArgument(
                    name: "customPronunciations",
                    reason: "each entry needs a grapheme and at most \(ToolCatalog.longestPhonemes) phonemes")
            }
            return CustomPronunciationInput(grapheme: grapheme, phonemes: phonemes.compactMap(\.stringValue))
        }
        request.classes = try arguments.stringArrayMap(
            "classes", longest: ToolCatalog.longestClasses, longestList: ToolCatalog.longestClassValues)

        guard
            !(request.phraseCounts.isEmpty && request.customPronunciations.isEmpty
                && request.templates.isEmpty)
        else {
            throw ToolError.badArgument(
                name: "phraseCounts",
                reason: "give at least one of phraseCounts, customPronunciations and templates")
        }
        let referenced = Set(request.templates.flatMap { Self.classNames(in: $0.phrase) })
        if let missing = referenced.subtracting(request.classes.keys).sorted().first {
            throw ToolError.badArgument(
                name: "classes", reason: "a template refers to <\(ToolStandard.echo(missing))>, which is not defined")
        }

        let files = try await store.prepareCustomLanguageModel(request)
        return Reply(
            ToolStandard.withNotices(
                arguments.notices, format.customLanguageModel(request: request, files: files)),
            objects: [
                TouchedObject(
                    name: "\(request.identifier) \(request.version)",
                    identifier: URL(fileURLWithPath: files.languageModel).deletingLastPathComponent().path)
            ])
    }

    private static func phraseCounts(
        _ entries: [[String: Value]], argument: String, textField: String, arguments: Arguments
    ) throws -> [PhraseCountInput] {
        let parsed = try entries.map { entry -> (text: String, count: Int) in
            guard let text = entry[textField]?.stringValue,
                !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                let count = entry["count"]?.intValue
            else {
                throw ToolError.badArgument(
                    name: argument, reason: "each entry needs \(textField) and a whole number count")
            }
            return (text, count)
        }
        let counts = arguments.clampedEach(
            parsed.map(\.count), to: ToolCatalog.phraseCountRange, argument: "\(argument).count")
        return zip(parsed, counts).map { PhraseCountInput(phrase: $0.text, count: $1) }
    }

    static func classNames(in template: String) -> [String] {
        template.matches(of: /<([^<>]+)>/).map { String($0.1) }
    }

    private func listSupportedPhonemes(_ arguments: Arguments) throws -> Reply {
        try arguments.allowOnly(["locale", "limit", "offset"])
        let locale = try arguments.requiredString("locale")
        let page = try arguments.page(
            defaultLimit: ToolCatalog.defaultPhonemeLimit, limits: ToolCatalog.phonemeLimitRange)
        let symbols = store.supportedPhonemes(locale: locale)
        let text = ToolStandard.page(
            of: symbols, limit: page.limit, offset: page.offset, things: "symbols",
            notices: arguments.notices
        ) { shown in
            format.phonemes(locale: locale, shown: shown, total: symbols.count)
        }
        return Reply(text, objects: [Format.locale(locale)], count: 1)
    }

    static var binaryPath: String {
        CommandLine.arguments.first.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
            ?? "(unknown)"
    }
}
