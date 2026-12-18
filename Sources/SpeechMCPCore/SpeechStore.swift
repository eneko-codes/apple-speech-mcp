import Foundation

public protocol SpeechStore: Sendable {

    func canonicalise(_ path: String) throws -> CanonicalPath

    func requireReadableFile(_ path: String) throws

    var languageModelFolder: String { get }

    func status() async -> SpeechStatus

    func locales(of kind: ModuleKind) async -> [LocaleEntry]

    func equivalentLocale(to locale: String, in kind: ModuleKind) async -> String?

    func assetStatus(_ specification: ModuleSpecification) async throws -> AssetStatusReport

    func install(
        _ specification: ModuleSpecification, deadline: ContinuousClock.Instant
    ) async throws -> InstallOutcome

    func reserve(locale: String) async throws -> Bool

    func release(reservedLocale: String) async -> Bool

    func transcribe(
        _ request: TranscriptionRequest, deliver: @escaping @Sendable (AnalysisEvent) -> Void
    ) async throws -> AnalysisSummary

    func prepareCustomLanguageModel(
        _ request: CustomLanguageModelRequest
    ) async throws -> CustomLanguageModelFiles

    func supportedPhonemes(locale: String) -> [String]
}
