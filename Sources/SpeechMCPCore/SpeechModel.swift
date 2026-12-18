import Foundation

public struct CanonicalPath: Sendable, Equatable {
    public let path: String

    public init(path: String) {
        self.path = path
    }
}

public enum ModuleKind: String, Sendable, CaseIterable, Equatable {
    case speechTranscriber = "SpeechTranscriber"
    case dictationTranscriber = "DictationTranscriber"
}

public struct ModuleSpecification: Sendable, Equatable {
    public var kind: ModuleKind
    public var locale: String
    public var preset: String?
    public var contentHints: [String] = []
    public var transcriptionOptions: [String] = []
    public var reportingOptions: [String] = []
    public var attributeOptions: [String] = []
    public var sensitivityLevel: String?
    public var languageModel: ScopedPath?
    public var vocabulary: ScopedPath?
    public var weight: Double?

    public init(kind: ModuleKind, locale: String) {
        self.kind = kind
        self.locale = locale
    }
}

public struct LocaleEntry: Sendable, Equatable {
    public let identifier: String
    public let installed: Bool

    public init(identifier: String, installed: Bool) {
        self.identifier = identifier
        self.installed = installed
    }
}

public enum AssetState: String, Sendable, Equatable {
    case unsupported
    case downloading
    case supported
    case installed
}

public struct SpeechStatus: Sendable, Equatable {
    public let isAvailable: Bool
    public let maximumReservedLocales: Int
    public let reservedLocales: [String]

    public init(isAvailable: Bool, maximumReservedLocales: Int, reservedLocales: [String]) {
        self.isAvailable = isAvailable
        self.maximumReservedLocales = maximumReservedLocales
        self.reservedLocales = reservedLocales
    }
}

public struct AssetStatusReport: Sendable, Equatable {
    public let state: AssetState
    public let selectedLocales: [String]

    public init(state: AssetState, selectedLocales: [String]) {
        self.state = state
        self.selectedLocales = selectedLocales
    }
}

public struct InstallOutcome: Sendable, Equatable {
    public let alreadyInstalled: Bool
    public let finished: Bool
    public let state: AssetState
    public let fractionCompleted: Double?
    public let completedUnitCount: Int64?
    public let totalUnitCount: Int64?
    public let reservedLocales: [String]
    public let selectedLocales: [String]

    public init(
        alreadyInstalled: Bool, finished: Bool, state: AssetState, fractionCompleted: Double? = nil,
        completedUnitCount: Int64? = nil, totalUnitCount: Int64? = nil, reservedLocales: [String] = [],
        selectedLocales: [String] = []
    ) {
        self.selectedLocales = selectedLocales
        self.alreadyInstalled = alreadyInstalled
        self.finished = finished
        self.state = state
        self.fractionCompleted = fractionCompleted
        self.completedUnitCount = completedUnitCount
        self.totalUnitCount = totalUnitCount
        self.reservedLocales = reservedLocales
    }
}

public enum AudioSource: Sendable, Equatable {
    case inputAudioFile(ScopedPath)
    case asset(ScopedPath)

    public var path: String {
        switch self {
        case .inputAudioFile(let path), .asset(let path): return path.path
        }
    }
}

public struct TranscriptionRequest: Sendable, Equatable {
    public var specification: ModuleSpecification
    public var source: AudioSource
    public var contextualStrings: [String]

    public init(
        specification: ModuleSpecification, source: AudioSource, contextualStrings: [String] = []
    ) {
        self.specification = specification
        self.source = source
        self.contextualStrings = contextualStrings
    }
}

public struct TranscriptionRun: Sendable, Equatable {
    public let text: String
    public let start: Double?
    public let duration: Double?
    public let confidence: Double?

    public init(text: String, start: Double? = nil, duration: Double? = nil, confidence: Double? = nil) {
        self.text = text
        self.start = start
        self.duration = duration
        self.confidence = confidence
    }
}

public struct TranscriptionEntry: Sendable, Equatable {
    public let start: Double
    public let duration: Double
    public let text: String
    public let alternatives: [String]
    public let runs: [TranscriptionRun]

    public init(
        start: Double, duration: Double, text: String, alternatives: [String] = [],
        runs: [TranscriptionRun] = []
    ) {
        self.start = start
        self.duration = duration
        self.text = text
        self.alternatives = alternatives
        self.runs = runs
    }
}

public enum AnalysisEvent: Sendable, Equatable {
    case selectedLocales([String])
    case entry(TranscriptionEntry)
}

public struct AnalysisSummary: Sendable, Equatable {
    public let lastSampleSeconds: Double?

    public init(lastSampleSeconds: Double?) {
        self.lastSampleSeconds = lastSampleSeconds
    }
}

public struct PhraseCountInput: Sendable, Equatable {
    public let phrase: String
    public let count: Int

    public init(phrase: String, count: Int) {
        self.phrase = phrase
        self.count = count
    }
}

public struct CustomPronunciationInput: Sendable, Equatable {
    public let grapheme: String
    public let phonemes: [String]

    public init(grapheme: String, phonemes: [String]) {
        self.grapheme = grapheme
        self.phonemes = phonemes
    }
}

public struct CustomLanguageModelRequest: Sendable, Equatable {
    public var locale: String
    public var identifier: String
    public var version: String
    public var phraseCounts: [PhraseCountInput] = []
    public var customPronunciations: [CustomPronunciationInput] = []
    public var templates: [PhraseCountInput] = []
    public var classes: [String: [String]] = [:]
    public var ignoresCache = false

    public init(locale: String, identifier: String, version: String) {
        self.locale = locale
        self.identifier = identifier
        self.version = version
    }
}

public struct CustomLanguageModelFiles: Sendable, Equatable {
    public let trainingData: String
    public let languageModel: String
    public let vocabulary: String

    public init(trainingData: String, languageModel: String, vocabulary: String) {
        self.trainingData = trainingData
        self.languageModel = languageModel
        self.vocabulary = vocabulary
    }
}
