import Foundation

public enum ToolCatalog {

    public static let statusName = "speech_status"
    public static let listLocalesName = "speech_list_locales"
    public static let getAssetStatusName = "speech_get_asset_status"
    public static let installAssetsName = "speech_install_assets"
    public static let reserveLocaleName = "speech_reserve_locale"
    public static let releaseLocaleName = "speech_release_locale"
    public static let transcribeName = "speech_transcribe"
    public static let transcribeDictationName = "speech_transcribe_dictation"
    public static let listAnalysesName = "speech_list_analyses"
    public static let getResultsName = "speech_get_results"
    public static let cancelAnalysisName = "speech_cancel_analysis"
    public static let prepareCustomLanguageModelName = "speech_prepare_custom_language_model"
    public static let listSupportedPhonemesName = "speech_list_supported_phonemes"

    public static let offsetRange = 0...10_000_000
    public static let localeLimitRange = 1...200
    public static let defaultLocaleLimit = 100
    public static let resultLimitRange = 1...50
    public static let defaultResultLimit = 10
    public static let analysisLimitRange = 1...50
    public static let defaultAnalysisLimit = 20
    public static let phonemeLimitRange = 1...200
    public static let defaultPhonemeLimit = 100

    public static let longestContextualStrings = 100
    public static let longestPhraseCounts = 2_000
    public static let longestPronunciations = 500
    public static let longestPhonemes = 32
    public static let longestTemplates = 100
    public static let longestClasses = 50
    public static let longestClassValues = 500
    public static let phraseCountRange = 1...10_000
    public static let weightRange = 0.0...1.0
    public static let longestIdentifier = 64

    public static let speechPresets = [
        "transcription", "transcriptionWithAlternatives", "timeIndexedTranscriptionWithAlternatives",
    ]
    public static let dictationPresets = [
        "phrase", "shortDictation", "longDictation", "timeIndexedLongDictation",
    ]
    public static let speechTranscriptionOptions = ["etiquetteReplacements"]
    public static let dictationTranscriptionOptions = ["punctuation", "emoji", "etiquetteReplacements"]
    public static let speechReportingOptions = ["alternativeTranscriptions", "fastResults"]
    public static let dictationReportingOptions = ["alternativeTranscriptions", "frequentFinalization"]
    public static let attributeOptions = ["audioTimeRange", "transcriptionConfidence"]
    public static let contentHints = ["shortForm", "farField", "atypicalSpeech"]
    public static let sensitivityLevels = ["low", "medium", "high"]
    public static let modules = ModuleKind.allCases.map(\.rawValue)

    public static func presets(for kind: ModuleKind) -> [String] {
        kind == .speechTranscriber ? speechPresets : dictationPresets
    }

    public static func transcriptionOptions(for kind: ModuleKind) -> [String] {
        kind == .speechTranscriber ? speechTranscriptionOptions : dictationTranscriptionOptions
    }

    public static func reportingOptions(for kind: ModuleKind) -> [String] {
        kind == .speechTranscriber ? speechReportingOptions : dictationReportingOptions
    }

    public static func all() -> [Tool] {
        [
            status, listLocales, getAssetStatus, installAssets, reserveLocale, releaseLocale,
            transcribe, transcribeDictation, listAnalyses, getResults, cancelAnalysis, prepareCustomLanguageModel,
            listSupportedPhonemes,
        ]
    }

    private static func object(properties: [String: Value], required: [String] = []) -> Value {
        var schema: [String: Value] = [
            "type": .string("object"),
            "properties": .object(properties),
        ]
        if !required.isEmpty {
            schema["required"] = .array(required.map { .string($0) })
        }
        schema["additionalProperties"] = .bool(false)
        return .object(schema)
    }

    private static func string(_ description: String) -> Value {
        .object(["type": .string("string"), "description": .string(description)])
    }

    private static func boolean(_ description: String) -> Value {
        .object(["type": .string("boolean"), "description": .string(description)])
    }

    private static func choice(_ description: String, among values: [String]) -> Value {
        .object([
            "type": .string("string"), "description": .string(description),
            "enum": .array(values.map { .string($0) }),
        ])
    }

    private static func choices(_ description: String, among values: [String]) -> Value {
        .object([
            "type": .string("array"), "description": .string(description),
            "items": .object(["type": .string("string"), "enum": .array(values.map { .string($0) })]),
        ])
    }

    private static func integer(
        _ description: String, range: ClosedRange<Int>, default def: Int? = nil
    ) -> Value {
        var schema: [String: Value] = [
            "type": .string("integer"), "description": .string(description),
            "minimum": .int(range.lowerBound), "maximum": .int(range.upperBound),
        ]
        if let def { schema["default"] = .int(def) }
        return .object(schema)
    }

    private static func number(_ description: String, range: ClosedRange<Double>) -> Value {
        .object([
            "type": .string("number"), "description": .string(description),
            "minimum": .double(range.lowerBound), "maximum": .double(range.upperBound),
        ])
    }

    private static func stringArray(_ description: String, longest: Int) -> Value {
        .object([
            "type": .string("array"), "description": .string(description),
            "items": .object(["type": .string("string")]), "maxItems": .int(longest),
        ])
    }

    private static func objectArray(
        _ description: String, longest: Int, properties: [String: Value], required: [String]
    ) -> Value {
        .object([
            "type": .string("array"), "description": .string(description),
            "maxItems": .int(longest),
            "items": object(properties: properties, required: required),
        ])
    }

    private static let offset = integer(
        "Number of rows to skip. A result that does not hold every row says the offset for the next page.",
        range: offsetRange, default: 0)

    private static func limit(_ things: String, range: ClosedRange<Int>, default def: Int) -> Value {
        integer("Maximum number of \(things) in one page.", range: range, default: def)
    }

    private static let pathHelp = """
        Absolute path, or one starting with ~, inside ~/Desktop, ~/Documents, ~/Code, ~/Downloads or \
        ~/Music. It is canonicalised (~ expanded, .. removed, symlinks followed) and macOS decides whether it can be read.
        """

    private static let confirm = boolean("Must be true: the call is refused without it.")

    private static func expectedName(_ kind: String, from source: String) -> Value {
        string(
            "The \(kind)'s present name, as \(source) shows it. The call is refused and nothing is changed when the present name differs; letter case and surrounding spaces are ignored.")
    }

    private static let localeHelp = """
        BCP-47 locale such as es-ES. It must be one of the locales the module supports, \
        which speech_list_locales lists; a near match is not substituted.
        """

    private static let readOnly = Tool.Annotations(
        readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)

    private static let moduleHelp = """
        Which Speech module the assets are for: SpeechTranscriber (general speech to text) or \
        DictationTranscriber (the system dictation model).
        """

    private static let sensitivityHelp = """
        Adds a SpeechDetector module that skips stretches without speech, at this sensitivity. \
        It produces no results of its own. Omit to add none.
        """

    private static func speechOptionProperties() -> [String: Value] {
        [
            "preset": choice(
                """
                A SpeechTranscriber.Preset. Give a preset or the three option arguments, not both. \
                With neither, transcription is used. No preset asks for confidence: pass \
                attributeOptions instead.
                """, among: speechPresets),
            "transcriptionOptions": choices(
                "SpeechTranscriber.TranscriptionOption values.", among: speechTranscriptionOptions),
            "reportingOptions": choices(
                "SpeechTranscriber.ReportingOption values.", among: speechReportingOptions),
            "attributeOptions": choices(
                "SpeechTranscriber.ResultAttributeOption values.", among: attributeOptions),
            "sensitivityLevel": choice(sensitivityHelp, among: sensitivityLevels),
        ]
    }

    private static func dictationOptionProperties() -> [String: Value] {
        [
            "preset": choice(
                """
                A DictationTranscriber.Preset. Give a preset or the four option arguments, not both. \
                With neither, longDictation is used. A custom language model may accompany a preset.
                """, among: dictationPresets),
            "contentHints": choices(
                "DictationTranscriber.ContentHint values.", among: contentHints),
            "transcriptionOptions": choices(
                "DictationTranscriber.TranscriptionOption values.", among: dictationTranscriptionOptions),
            "reportingOptions": choices(
                "DictationTranscriber.ReportingOption values.", among: dictationReportingOptions),
            "attributeOptions": choices(
                "DictationTranscriber.ResultAttributeOption values.", among: attributeOptions),
            "sensitivityLevel": choice(sensitivityHelp, among: sensitivityLevels),
        ]
    }

    private static func unionOptionProperties() -> [String: Value] {
        let union: (String, [String], [String]) -> Value = { description, first, second in
            choices(description, among: first + second.filter { !first.contains($0) })
        }
        return [
            "preset": choice(
                """
                A preset of the module. SpeechTranscriber: \(speechPresets.joined(separator: ", ")). \
                DictationTranscriber: \(dictationPresets.joined(separator: ", ")). Give a preset or \
                the option arguments, not both. With neither, \(speechPresets[0]) or \
                \(dictationPresets[2]) is used.
                """, among: speechPresets + dictationPresets),
            "contentHints": choices(
                "DictationTranscriber.ContentHint values. DictationTranscriber only.", among: contentHints),
            "transcriptionOptions": union(
                "The module's TranscriptionOption values. punctuation and emoji are DictationTranscriber only.",
                speechTranscriptionOptions, dictationTranscriptionOptions),
            "reportingOptions": union(
                "The module's ReportingOption values. fastResults is SpeechTranscriber only, frequentFinalization DictationTranscriber only.",
                speechReportingOptions, dictationReportingOptions),
            "attributeOptions": choices(
                "The module's ResultAttributeOption values.", among: attributeOptions),
            "sensitivityLevel": choice(sensitivityHelp, among: sensitivityLevels),
        ]
    }

    static let status = Tool(
        name: statusName,
        title: "Speech availability, reservations and folders",
        description: """
            Reads SpeechTranscriber.isAvailable, AssetInventory.maximumReservedLocales and \
            AssetInventory.reservedLocales, and names the folders the App Sandbox lets this \
            server read. It opens no file and shows no permission dialog.

            Returns the scope in one sentence, then the three Speech values (each reserved locale as its \
            identifier with its English name), the path and process id of this server's binary, and \
            the five folders it can read with whether macOS asks for permission on first use, \
            and where in System Settings to grant a folder macOS refuses.
            """,
        inputSchema: object(properties: [:]),
        annotations: readOnly, effect: .read, on: "speech service"
    )

    static let listLocales = Tool(
        name: listLocalesName,
        title: "List the locales a Speech module supports",
        description: """
            Reads the supportedLocales and installedLocales of one Speech module and, when \
            equivalentTo is given, its supportedLocale(equivalentTo:).

            Returns \(defaultLocaleLimit) locales to a page, sorted by BCP-47 identifier, each \
            with its English name and whether its assets are installed on this Mac. With equivalentTo, the first lines \
            give the module's equivalent of that locale, which can differ in region.
            """,
        inputSchema: object(
            properties: [
                "module": choice("The Speech module to list.", among: modules),
                "equivalentTo": string(
                    "A locale, in any spelling Locale accepts, to ask the module for its supported equivalent."),
                "limit": limit("locales", range: localeLimitRange, default: defaultLocaleLimit),
                "offset": offset,
            ],
            required: ["module"]),
        annotations: readOnly, effect: .read, on: "locale"
    )

    static let getAssetStatus = Tool(
        name: getAssetStatusName,
        title: "Speech asset status for a module configuration",
        description: """
            Reads AssetInventory.status(forModules:) for one module configured with the given \
            locale and options.

            Returns unsupported, downloading, supported or installed, with the locale the module \
            selected. installed means this program can transcribe now; supported means the assets \
            are not installed or the locale is not reserved for this program.

            Refuses a locale the module does not support.
            """,
        inputSchema: object(
            properties: [
                "module": choice(moduleHelp, among: modules),
                "locale": string(localeHelp),
            ].merging(unionOptionProperties()) { first, _ in first },
            required: ["module", "locale"]),
        annotations: readOnly, effect: .read, on: "locale asset"
    )

    static let installAssets = Tool(
        name: installAssetsName,
        title: "Download and install Speech assets",
        description: """
            Calls AssetInventory.assetInstallationRequest(supporting:) for one module configured \
            with the given locale and options and, when assets are missing, downloadAndInstall(). \
            The call reserves the locale for this program if it is not reserved, which uses one \
            of the maximumReservedLocales. It downloads machine-learning models from Apple's \
            servers and the system keeps them and shares them with other apps. The call waits \(SpeechTools.defaultInstallWait.components.seconds) \
            seconds for the download.

            Returns the module, the locale requested and the locale the module selected, the asset \
            status, whether nothing needed installing or the download's Progress (fraction and unit \
            counts), and the reserved locales. downloadAndInstall() returns after its first attempt \
            and the system may retry later.

            Refuses a call without confirm=true, a locale the module does not support, and a \
            reservation beyond maximumReservedLocales.
            """,
        inputSchema: object(
            properties: [
                "module": choice(moduleHelp, among: modules),
                "locale": string(localeHelp),
                "confirm": confirm,
            ].merging(unionOptionProperties()) { first, _ in first },
            required: ["module", "locale", "confirm"]),
        annotations: Tool.Annotations(
            readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: true),
        effect: .create, on: "locale asset"
    )

    static let reserveLocale = Tool(
        name: reserveLocaleName,
        title: "Reserve a locale for this program",
        description: """
            Calls AssetInventory.reserve(locale:), which adds the locale to this program's asset \
            reservations without downloading anything. A locale whose assets are already installed \
            on this Mac becomes usable by this program.

            Returns true if the locale was reserved now, false if it already was, and the \
            reservations with their maximum.

            Refuses a locale that neither module supports, and a reservation beyond \
            maximumReservedLocales.
            """,
        inputSchema: object(
            properties: ["locale": string(localeHelp)], required: ["locale"]),
        annotations: Tool.Annotations(
            readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false),
        effect: .update, on: "locale"
    )

    static let releaseLocale = Tool(
        name: releaseLocaleName,
        title: "Release a reserved locale",
        description: """
            Calls AssetInventory.release(reservedLocale:), which removes the reservation and \
            unsubscribes this program from the assets that depended on it. The system deletes the \
            assets later, unless another program uses them. Reserve the locale again to undo it.

            Returns the locale with its English name, true if the locale was reserved and is released, \
            false if it was not reserved, and the remaining reservations.

            Refuses a call without confirm=true, and a call whose expected_name differs from the \
            locale's English name.
            """,
        inputSchema: object(
            properties: [
                "reservedLocale": string(
                    "BCP-47 locale to release, as speech_status lists it among the reserved locales."),
                "expected_name": expectedName("locale", from: "speech_status or speech_list_locales, in English, for example Spanish (Spain)"),
                "confirm": confirm,
            ],
            required: ["reservedLocale", "expected_name", "confirm"]),
        annotations: Tool.Annotations(
            readOnlyHint: false, destructiveHint: true, idempotentHint: true, openWorldHint: false),
        effect: .delete, on: "locale reservation"
    )

    private static let analysisDescription = """
        The analysis runs in the background and is held by this server under an id, the audio file's name \
        and the number of analyses this server has started so far, such as meeting.m4a#3, in memory, until the process ends. The call waits up to \(SpeechTools.defaultAnalysisWait.components.seconds) \
        seconds for it. At most \(AnalysisRegistry.maximumRunning) analyses run at once and the \
        others queue. Only final results are produced, not volatile ones. The audio is analysed on this Mac. \
        Starting an analysis when \(AnalysisRegistry.maximumHeld) are held drops the oldest finished one this server holds, \
        and its results can no longer be collected.
        """

    private static let resultsDescription = """
        the id, the state (queued, running, finished, failed with its error, or cancelled), the \
        module, the locale requested and the locale the module selected, each with its English name, the audio file's name and path, the \
        number of results held, the seconds elapsed and the audio time analysed, then \
        \(defaultResultLimit) results to a page in audio order. At most \(AnalysisRegistry.maximumResults) \
        results are held for one analysis. A result holds its range (start \
        and duration in seconds), text, alternatives when the module gave more than one, and runs, \
        each with its audioTimeRange and transcriptionConfidence (0–1) when attributeOptions asked for them.
        """

    private static let sourceProperties: [String: Value] = [
        "inputAudioFile": string(
            "Audio file opened with AVAudioFile and analysed with analyzeSequence(from:). Give this or asset. \(pathHelp)"),
        "asset": string(
            "File opened as an AVAsset whose first audio track is read by AssetInputSequenceProvider, so audio and video containers work. Give this or inputAudioFile. \(pathHelp)"),
        "limit": limit("results", range: resultLimitRange, default: defaultResultLimit),
    ]

    static let transcribe = Tool(
        name: transcribeName,
        title: "Transcribe an audio file with SpeechTranscriber",
        description: """
            Runs a SpeechAnalyzer with a SpeechTranscriber module, and a SpeechDetector when \
            sensitivityLevel is given, over one audio file or asset. \(analysisDescription)

            Returns \(resultsDescription)

            Refuses a file macOS does not let this server read (the error names the folder and where \
            to allow it), a file that does not exist, a locale that is not supported, one whose assets \
            are not installed and reserved for this program, and a new analysis when \
            \(AnalysisRegistry.maximumHeld) are held and none has finished.
            """,
        inputSchema: object(
            properties: [
                "locale": string(localeHelp)
            ].merging(speechOptionProperties()) { first, _ in first }
                .merging(sourceProperties) { first, _ in first },
            required: ["locale"]),
        annotations: Tool.Annotations(
            readOnlyHint: true, destructiveHint: false, idempotentHint: false, openWorldHint: false),
        effect: .read, on: "audio file"
    )

    static let transcribeDictation = Tool(
        name: transcribeDictationName,
        title: "Transcribe an audio file with DictationTranscriber",
        description: """
            Runs a SpeechAnalyzer with a DictationTranscriber module, the system dictation \
            model, and a SpeechDetector when sensitivityLevel is given, over one audio file or \
            asset. contextualStrings go to the analyzer's AnalysisContext under the general tag; \
            languageModel, vocabulary and weight become a customizedLanguage content hint. \
            \(analysisDescription)

            Returns \(resultsDescription)

            Refuses a file macOS does not let this server read (the error names the folder and where \
            to allow it), a file that does not exist, a locale that is not supported, one whose assets \
            are not installed and reserved for this program, and a new analysis when \
            \(AnalysisRegistry.maximumHeld) are held and none has finished.
            """,
        inputSchema: object(
            properties: [
                "locale": string(localeHelp),
                "contextualStrings": stringArray(
                    """
                    Words or phrases to recognise even when outside the system vocabulary. Keep them \
                    to one or two words each.
                    """, longest: longestContextualStrings),
                "languageModel": string(
                    """
                    Compiled language model file, as speech_prepare_custom_language_model returned it \
                    in languageModel.
                    """),
                "vocabulary": string(
                    "Compiled vocabulary file that came with the language model, as speech_prepare_custom_language_model returned it in vocabulary. Needs languageModel."),
                "weight": number(
                    "Relative weight of the custom model, 0 to 1. Needs languageModel.", range: weightRange),
            ].merging(dictationOptionProperties()) { first, _ in first }
                .merging(sourceProperties) { first, _ in first },
            required: ["locale"]),
        annotations: Tool.Annotations(
            readOnlyHint: true, destructiveHint: false, idempotentHint: false, openWorldHint: false),
        effect: .read, on: "audio file"
    )

    static let listAnalyses = Tool(
        name: listAnalysesName,
        title: "List the held analyses",
        description: """
            Reads the analyses this server holds in memory, started by speech_transcribe or \
            speech_transcribe_dictation in this process, whether queued, running or finished.

            Returns \(defaultAnalysisLimit) analyses to a page, in the order they started: id, \
            audio file name and path, state (queued, running, finished, failed or cancelled), \
            locale requested with its English name, start time in ISO 8601 with this Mac's time zone \
            offset, and number of results held.
            """,
        inputSchema: object(
            properties: [
                "limit": limit("analyses", range: analysisLimitRange, default: defaultAnalysisLimit),
                "offset": offset,
            ]),
        annotations: readOnly, effect: .read, on: "analysis"
    )

    static let getResults = Tool(
        name: getResultsName,
        title: "Collect the results of a held analysis",
        description: """
            Reads the results the server holds for one analysis started by speech_transcribe or \
            speech_transcribe_dictation, whether it is queued, running or finished. Analyses are \
            held in this server's memory and end with it.

            Returns \(resultsDescription)

            Refuses an id that no held analysis has.
            """,
        inputSchema: object(
            properties: [
                "id": string("The id speech_transcribe or speech_transcribe_dictation returned."),
                "limit": limit("results", range: resultLimitRange, default: defaultResultLimit),
                "offset": offset,
            ],
            required: ["id"]),
        annotations: readOnly, effect: .read, on: "analysis"
    )

    static let cancelAnalysis = Tool(
        name: cancelAnalysisName,
        title: "Cancel a held analysis",
        description: """
            Calls cancelAndFinishNow() on the analysis, which cancels its pending work and \
            finishes it. A queued analysis never starts. Results already produced stay held.

            Returns the id, the audio file's name and the state the analysis is in.

            Refuses an id that no held analysis has, and a call whose expected_name differs from the \
            analysis's audio file name.
            """,
        inputSchema: object(
            properties: [
                "id": string("The id of the analysis to cancel, as speech_transcribe or speech_transcribe_dictation returned it."),
                "expected_name": expectedName("audio file", from: "speech_get_results"),
            ],
            required: ["id", "expected_name"]),
        annotations: Tool.Annotations(
            readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false),
        effect: .update, on: "analysis"
    )

    static let prepareCustomLanguageModel = Tool(
        name: prepareCustomLanguageModelName,
        title: "Build a custom language model",
        description: """
            Builds an SFCustomLanguageModelData from the phrase counts, pronunciations and \
            templates given, writes it with export(to:), and compiles it with \
            SFSpeechLanguageModel.prepareCustomLanguageModel. It creates a new folder named after \
            identifier and version inside this server's own container, and writes three files \
            there. It never overwrites: when the folder exists, a number is added to its name. The \
            files are not deleted by this server.

            Returns the paths of the training data, the compiled languageModel and the compiled \
            vocabulary.

            A large model may not finish within one call: the call is then abandoned, and a folder \
            for the model, named after identifier and version, may still appear in the container's \
            language-models folder. Passing languageModel with the path \
            language-models/<identifier>-<version>/language-model.bin to speech_transcribe_dictation \
            says that nothing exists until its files do.

            Refuses a call with none of phraseCounts, customPronunciations and templates, and a \
            template that names a class not defined in classes.
            """,
        inputSchema: object(
            properties: [
                "locale": string(
                    "BCP-47 locale of the training data. It must match the locale used to transcribe later."),
                "identifier": .object([
                    "type": .string("string"),
                    "description": .string(
                        "A name you choose for the model, not one a tool gives. Letters, digits, . _ - only, at most \(longestIdentifier) characters."),
                    "examples": .array([.string("chess-moves")]),
                ]),
                "version": string(
                    "Tells versions of the model apart. Same characters as identifier."),
                "phraseCounts": objectArray(
                    "PhraseCount samples that bias the model toward phrases.",
                    longest: longestPhraseCounts,
                    properties: [
                        "phrase": string("The phrase."),
                        "count": integer("Its weight.", range: phraseCountRange),
                    ], required: ["phrase", "count"]),
                "customPronunciations": objectArray(
                    "CustomPronunciation terms the model should know. speech_list_supported_phonemes lists the symbols a locale accepts.",
                    longest: longestPronunciations,
                    properties: [
                        "grapheme": string("The written form of the term."),
                        "phonemes": stringArray(
                            "X-SAMPA pronunciations of the term.", longest: longestPhonemes),
                    ], required: ["grapheme", "phonemes"]),
                "templates": objectArray(
                    "Template phrases, in which <name> refers to a class defined in classes.",
                    longest: longestTemplates,
                    properties: [
                        "body": string("The template, such as: Move my <piece> to <square>."),
                        "count": integer(
                            "How many samples the template expands to.", range: phraseCountRange),
                    ], required: ["body", "count"]),
                "classes": .object([
                    "type": .string("object"),
                    "description": .string(
                        "Template classes: each key is a class name and its value the strings that may replace it. At most \(longestClasses) classes of \(longestClassValues) values."),
                    "additionalProperties": .object([
                        "type": .string("array"), "items": .object(["type": .string("string")]),
                    ]),
                ]),
                "ignoresCache": boolean(
                    "Recompile even when the training data is unchanged. Default false."),
            ],
            required: ["locale", "identifier", "version"]),
        annotations: Tool.Annotations(
            readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false),
        effect: .create, on: "language model"
    )

    static let listSupportedPhonemes = Tool(
        name: listSupportedPhonemesName,
        title: "List the X-SAMPA phonemes a locale supports",
        description: """
            Reads SFCustomLanguageModelData.supportedPhonemes(locale:), the subset of X-SAMPA \
            symbols the Speech framework accepts in custom pronunciations for a locale.

            Returns \(defaultPhonemeLimit) symbols to a page in the order Speech lists them.
            """,
        inputSchema: object(
            properties: [
                "locale": string("BCP-47 locale whose phonemes are listed, such as es-ES."),
                "limit": limit("symbols", range: phonemeLimitRange, default: defaultPhonemeLimit),
                "offset": offset,
            ],
            required: ["locale"]),
        annotations: readOnly, effect: .read, on: "locale"
    )
}
