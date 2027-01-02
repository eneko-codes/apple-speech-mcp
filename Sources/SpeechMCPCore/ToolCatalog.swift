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
            ChosenFolders.tool(prefix: "speech"),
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

    private static let offset = integer("Number of rows to skip.", range: offsetRange, default: 0)

    private static func limit(_ things: String, range: ClosedRange<Int>, default def: Int) -> Value {
        integer("Number of \(things) to return.", range: range, default: def)
    }

    private static let pathHelp = "Path of the file to read."

    private static let confirm = boolean("Must be true to proceed.")

    private static func expectedName(_ kind: String) -> Value {
        string("The \(kind)'s present name, which the call checks before changing anything.")
    }

    private static let localeHelp = "BCP-47 locale identifier."

    private static let readOnly = Tool.Annotations(
        readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false)

    private static let moduleHelp = "Speech module the assets are for."

    private static let sensitivityHelp = "Skips stretches without speech at this sensitivity."

    private static func speechOptionProperties() -> [String: Value] {
        [
            "preset": choice("Preset of the module, instead of the option arguments.", among: speechPresets),
            "transcriptionOptions": choices(
                "Transcription options.", among: speechTranscriptionOptions),
            "reportingOptions": choices(
                "Reporting options.", among: speechReportingOptions),
            "attributeOptions": choices(
                "Result attributes to include.", among: attributeOptions),
            "sensitivityLevel": choice(sensitivityHelp, among: sensitivityLevels),
        ]
    }

    private static func dictationOptionProperties() -> [String: Value] {
        [
            "preset": choice("Preset of the module, instead of the option arguments.", among: dictationPresets),
            "contentHints": choices(
                "Content hints.", among: contentHints),
            "transcriptionOptions": choices(
                "Transcription options.", among: dictationTranscriptionOptions),
            "reportingOptions": choices(
                "Reporting options.", among: dictationReportingOptions),
            "attributeOptions": choices(
                "Result attributes to include.", among: attributeOptions),
            "sensitivityLevel": choice(sensitivityHelp, among: sensitivityLevels),
        ]
    }

    private static func unionOptionProperties() -> [String: Value] {
        let union: (String, [String], [String]) -> Value = { description, first, second in
            choices(description, among: first + second.filter { !first.contains($0) })
        }
        return [
            "preset": choice("Preset of the module, instead of the option arguments.", among: speechPresets + dictationPresets),
            "contentHints": choices(
                "Content hints.", among: contentHints),
            "transcriptionOptions": union(
                "Transcription options.",
                speechTranscriptionOptions, dictationTranscriptionOptions),
            "reportingOptions": union(
                "Reporting options.",
                speechReportingOptions, dictationReportingOptions),
            "attributeOptions": choices(
                "Result attributes to include.", among: attributeOptions),
            "sensitivityLevel": choice(sensitivityHelp, among: sensitivityLevels),
        ]
    }

    static let status = Tool(
        name: statusName,
        title: "Speech availability, reservations and folders",
        description: "Reports whether Speech is available, the reserved locales and the folders the person chose for this server.",
        inputSchema: object(properties: [:]),
        annotations: readOnly, effect: .read, on: "speech service"
    )

    static let listLocales = Tool(
        name: listLocalesName,
        title: "List the locales a Speech module supports",
        description: "Lists the locales a Speech module supports and whether their assets are installed.",
        inputSchema: object(
            properties: [
                "module": choice("Speech module to list.", among: modules),
                "equivalentTo": string(
                    "Locale whose supported equivalent is asked for."),
                "limit": limit("locales", range: localeLimitRange, default: defaultLocaleLimit),
                "offset": offset,
            ],
            required: ["module"]),
        annotations: readOnly, effect: .read, on: "locale"
    )

    static let getAssetStatus = Tool(
        name: getAssetStatusName,
        title: "Speech asset status for a module configuration",
        description: "Reports whether the assets for a module and locale are installed on this Mac.",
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
        description: "Downloads and installs the Speech assets for a module and locale, reserving the locale.",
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
        description: "Reserves a locale for this program without downloading anything.",
        inputSchema: object(
            properties: ["locale": string(localeHelp)], required: ["locale"]),
        annotations: Tool.Annotations(
            readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false),
        effect: .update, on: "locale"
    )

    static let releaseLocale = Tool(
        name: releaseLocaleName,
        title: "Release a reserved locale",
        description: "Releases a reserved locale so its assets can be removed.",
        inputSchema: object(
            properties: [
                "reservedLocale": string(
                    "BCP-47 identifier of the reserved locale to release."),
                "expected_name": expectedName("locale"),
                "confirm": confirm,
            ],
            required: ["reservedLocale", "expected_name", "confirm"]),
        annotations: Tool.Annotations(
            readOnlyHint: false, destructiveHint: true, idempotentHint: true, openWorldHint: false),
        effect: .delete, on: "locale reservation"
    )

    private static let sourceProperties: [String: Value] = [
        "inputAudioFile": string(
            "Audio file to transcribe, instead of asset. \(pathHelp)"),
        "asset": string(
            "Audio or video file whose first audio track is transcribed, instead of inputAudioFile. \(pathHelp)"),
        "limit": limit("results", range: resultLimitRange, default: defaultResultLimit),
    ]

    static let transcribe = Tool(
        name: transcribeName,
        title: "Transcribe an audio file with SpeechTranscriber",
        description: "Transcribes an audio file with SpeechTranscriber and holds the analysis under an id.",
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
        description: "Transcribes an audio file with DictationTranscriber, optionally with a custom language model, and holds the analysis under an id.",
        inputSchema: object(
            properties: [
                "locale": string(localeHelp),
                "contextualStrings": stringArray(
                    "Words or phrases to recognise.", longest: longestContextualStrings),
                "languageModel": string("Compiled language model file."),
                "vocabulary": string(
                    "Compiled vocabulary file of the language model."),
                "weight": number(
                    "Relative weight of the custom model.", range: weightRange),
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
        description: "Lists the transcriptions this server holds.",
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
        description: "Reads the transcript of a held transcription.",
        inputSchema: object(
            properties: [
                "id": string("Id of the held transcription."),
                "limit": limit("results", range: resultLimitRange, default: defaultResultLimit),
                "offset": offset,
            ],
            required: ["id"]),
        annotations: readOnly, effect: .read, on: "analysis"
    )

    static let cancelAnalysis = Tool(
        name: cancelAnalysisName,
        title: "Cancel a held analysis",
        description: "Cancels a held transcription.",
        inputSchema: object(
            properties: [
                "id": string("Id of the held transcription."),
                "expected_name": expectedName("audio file"),
            ],
            required: ["id", "expected_name"]),
        annotations: Tool.Annotations(
            readOnlyHint: false, destructiveHint: false, idempotentHint: true, openWorldHint: false),
        effect: .update, on: "analysis"
    )

    static let prepareCustomLanguageModel = Tool(
        name: prepareCustomLanguageModelName,
        title: "Build a custom language model",
        description: "Builds and compiles a custom language model from phrases, pronunciations and templates.",
        inputSchema: object(
            properties: [
                "locale": string(
                    "BCP-47 locale of the training data."),
                "identifier": .object([
                    "type": .string("string"),
                    "description": .string(
                        "Name of the model."),
                ]),
                "version": string(
                    "Version of the model."),
                "phraseCounts": objectArray(
                    "Phrases the model should favour.",
                    longest: longestPhraseCounts,
                    properties: [
                        "phrase": string("The phrase."),
                        "count": integer("Its weight.", range: phraseCountRange),
                    ], required: ["phrase", "count"]),
                "customPronunciations": objectArray(
                    "Terms with their pronunciations.",
                    longest: longestPronunciations,
                    properties: [
                        "grapheme": string("The written form of the term."),
                        "phonemes": stringArray(
                            "X-SAMPA pronunciations of the term.", longest: longestPhonemes),
                    ], required: ["grapheme", "phonemes"]),
                "templates": objectArray(
                    "Template phrases referring to classes.",
                    longest: longestTemplates,
                    properties: [
                        "body": string("The template text."),
                        "count": integer(
                            "How many samples the template expands to.", range: phraseCountRange),
                    ], required: ["body", "count"]),
                "classes": .object([
                    "type": .string("object"),
                    "description": .string(
                        "Class names with the strings that may replace each."),
                    "additionalProperties": .object([
                        "type": .string("array"), "items": .object(["type": .string("string")]),
                    ]),
                ]),
                "ignoresCache": boolean(
                    "Recompile even when the training data is unchanged."),
            ],
            required: ["locale", "identifier", "version"]),
        annotations: Tool.Annotations(
            readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false),
        effect: .create, on: "language model"
    )

    static let listSupportedPhonemes = Tool(
        name: listSupportedPhonemesName,
        title: "List the X-SAMPA phonemes a locale supports",
        description: "Lists the X-SAMPA phonemes a locale accepts in custom pronunciations.",
        inputSchema: object(
            properties: [
                "locale": string("BCP-47 locale whose phonemes are listed."),
                "limit": limit("symbols", range: phonemeLimitRange, default: defaultPhonemeLimit),
                "offset": offset,
            ],
            required: ["locale"]),
        annotations: readOnly, effect: .read, on: "locale"
    )
}
