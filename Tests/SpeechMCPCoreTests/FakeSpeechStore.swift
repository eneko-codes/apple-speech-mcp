import Foundation
import Synchronization

@testable import SpeechMCPCore

final class FakeSpeechStore: SpeechStore {

    enum Behaviour {
        case finish
        case hang
        case fail(String)
    }

    struct Script {
        var status = SpeechStatus(isAvailable: true, maximumReservedLocales: 5, reservedLocales: ["es-ES"])
        var locales: [ModuleKind: [LocaleEntry]] = [
            .speechTranscriber: [
                LocaleEntry(identifier: "es-ES", installed: true),
                LocaleEntry(identifier: "en-US", installed: false),
            ],
            .dictationTranscriber: [
                LocaleEntry(identifier: "es-ES", installed: true),
                LocaleEntry(identifier: "ca-ES", installed: true),
            ],
        ]
        var equivalents: [String: String] = ["es": "es-ES", "es-MX": "es-ES"]
        var assetState = AssetState.installed
        var install = InstallOutcome(
            alreadyInstalled: false, finished: false, state: .downloading, fractionCompleted: 0.25,
            completedUnitCount: 25, totalUnitCount: 100, reservedLocales: ["es-ES"],
            selectedLocales: ["es-ES"])
        var reserveResult = true
        var releaseResult = true
        var entries: [TranscriptionEntry] = []
        var behaviour = Behaviour.finish
        var lastSample: Double? = 5.0
        var phonemes = ["a", "b", "e", "o"]
        var modelFolder = "/invented/models"
        var resolutions: [String: String] = [:]
        var missingFiles: Set<String> = []
        var assetDelay = Duration.zero
    }

    private let script: Mutex<Script>
    private let recorded = Mutex<[TranscriptionRequest]>([])
    private let customRequests = Mutex<[CustomLanguageModelRequest]>([])
    private let specifications = Mutex<[ModuleSpecification]>([])
    private let reservations = Mutex<[String]>([])
    private let released = Mutex<[String]>([])
    private let started = Mutex(0)
    private let deadlines = Mutex<[ContinuousClock.Instant]>([])

    init(_ script: Script = Script()) {
        self.script = Mutex(script)
    }

    func update(_ change: (inout Script) -> Void) { script.withLock { change(&$0) } }

    var requests: [TranscriptionRequest] { recorded.withLock { $0 } }
    var customLanguageModelRequests: [CustomLanguageModelRequest] { customRequests.withLock { $0 } }
    var assetSpecifications: [ModuleSpecification] { specifications.withLock { $0 } }
    var reserved: [String] { reservations.withLock { $0 } }
    var releases: [String] { released.withLock { $0 } }
    var transcriptionsStarted: Int { started.withLock { $0 } }
    var installDeadlines: [ContinuousClock.Instant] { deadlines.withLock { $0 } }

    func canonicalise(_ path: String) throws -> CanonicalPath {
        guard path.hasPrefix("/") else {
            throw ToolError.badArgument(name: "path", reason: "it is not absolute")
        }
        let standard = (path as NSString).standardizingPath
        return CanonicalPath(path: script.withLock { $0.resolutions[standard] } ?? standard)
    }

    func requireReadableFile(_ path: String) throws {
        if script.withLock({ $0.missingFiles.contains(path) }) { throw ToolError.notFound(path: path) }
    }

    var languageModelFolder: String { script.withLock { $0.modelFolder } }

    func status() async -> SpeechStatus { script.withLock { $0.status } }

    func locales(of kind: ModuleKind) async -> [LocaleEntry] { script.withLock { $0.locales[kind] ?? [] } }

    func equivalentLocale(to locale: String, in kind: ModuleKind) async -> String? {
        script.withLock { $0.equivalents[locale] }
    }

    func assetStatus(_ specification: ModuleSpecification) async throws -> AssetStatusReport {
        specifications.withLock { $0.append(specification) }
        let delay = script.withLock { $0.assetDelay }
        if delay > .zero { try await Task.sleep(for: delay) }
        return AssetStatusReport(
            state: script.withLock { $0.assetState }, selectedLocales: [specification.locale])
    }

    func install(
        _ specification: ModuleSpecification, deadline: ContinuousClock.Instant
    ) async throws -> InstallOutcome {
        specifications.withLock { $0.append(specification) }
        deadlines.withLock { $0.append(deadline) }
        return script.withLock { $0.install }
    }

    func reserve(locale: String) async throws -> Bool {
        reservations.withLock { $0.append(locale) }
        return script.withLock { $0.reserveResult }
    }

    func release(reservedLocale: String) async -> Bool {
        released.withLock { $0.append(reservedLocale) }
        return script.withLock { $0.releaseResult }
    }

    func transcribe(
        _ request: TranscriptionRequest, deliver: @escaping @Sendable (AnalysisEvent) -> Void
    ) async throws -> AnalysisSummary {
        recorded.withLock { $0.append(request) }
        started.withLock { $0 += 1 }
        let current = script.withLock { $0 }
        deliver(.selectedLocales([request.specification.locale]))
        for entry in current.entries { deliver(.entry(entry)) }
        switch current.behaviour {
        case .finish:
            return AnalysisSummary(lastSampleSeconds: current.lastSample)
        case .hang:
            while true {
                try Task.checkCancellation()
                try await Task.sleep(for: .milliseconds(10))
            }
        case .fail(let message):
            throw ToolError.storeFailure(message)
        }
    }

    func prepareCustomLanguageModel(
        _ request: CustomLanguageModelRequest
    ) async throws -> CustomLanguageModelFiles {
        customRequests.withLock { $0.append(request) }
        let folder = "\(languageModelFolder)/\(request.identifier)-\(request.version)"
        return CustomLanguageModelFiles(
            trainingData: folder + "/training-data.bin", languageModel: folder + "/language-model.bin",
            vocabulary: folder + "/vocabulary.bin")
    }

    func supportedPhonemes(locale: String) -> [String] { script.withLock { $0.phonemes } }
}

func scopedTools(
    _ store: FakeSpeechStore = FakeSpeechStore(),
    timeout: Duration = SpeechTools.defaultTimeout, analysisWait: Duration = .seconds(5),
    installWait: Duration = .seconds(1)
) -> SpeechTools {
    SpeechTools(store: store, timeout: timeout, analysisWait: analysisWait, installWait: installWait)
}

func call(
    _ tools: SpeechTools, _ name: String, _ arguments: [String: Value] = [:]
) async -> ToolOutput {
    await tools.handle(ToolCall(name: name, arguments: arguments))
}

func sampleEntries(_ count: Int, words: Int = 3) -> [TranscriptionEntry] {
    (0..<count).map { index in
        TranscriptionEntry(
            start: Double(index), duration: 1, text: "sentence \(index)",
            alternatives: [],
            runs: (0..<words).map {
                TranscriptionRun(text: "w\($0)", start: Double(index), duration: 0.3, confidence: 0.9)
            })
    }
}

func waitUntil(timeout: Duration = .seconds(5), _ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        if ContinuousClock.now > deadline { return false }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return true
}

func resultNumbers(in text: String) -> [Int] {
    text.split(separator: "\n").compactMap { line in
        guard line.hasPrefix("#"), let space = line.firstIndex(of: " ") else { return nil }
        return Int(line[line.index(after: line.startIndex)..<space])
    }
}
