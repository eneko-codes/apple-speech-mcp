import AVFoundation
import CoreMedia
import Foundation
import Speech
import Synchronization

public struct SystemSpeechStore: SpeechStore {

    private var fileManager: FileManager { .default }

    public init() {}

    public var languageModelFolder: String {
        URL.applicationSupportDirectory
            .appendingPathComponent("codes.eneko.apple-speech-mcp", isDirectory: true)
            .appendingPathComponent("language-models", isDirectory: true).path
    }

    public func canonicalise(_ path: String) throws -> CanonicalPath {
        let expanded = UserHome.expandingTilde(in: path)
        guard expanded.hasPrefix("/") else {
            throw ToolError.badArgument(
                name: "path",
                reason: "'\(ToolStandard.echo(path))' is not absolute. Give a full path, or one starting with ~")
        }

        let standardised = URL(fileURLWithPath: expanded).standardizedFileURL
        if fileManager.fileExists(atPath: standardised.path) {
            return CanonicalPath(path: standardised.resolvingSymlinksInPath().path)
        }

        var missing: [String] = []
        var ancestor = standardised
        while ancestor.path != "/" {
            missing.append(ancestor.lastPathComponent)
            ancestor = ancestor.deletingLastPathComponent()
            if fileManager.fileExists(atPath: ancestor.path) {
                let resolved = missing.reversed().reduce(ancestor.resolvingSymlinksInPath()) {
                    $0.appendingPathComponent($1)
                }
                return CanonicalPath(path: resolved.path)
            }
        }
        return CanonicalPath(path: standardised.path)
    }

    static func name(of locale: Locale) -> String {
        locale.identifier(.bcp47)
    }

    static func key(of identifier: String) -> String {
        Locale(identifier: identifier).identifier(.bcp47).lowercased()
    }

    public func status() async -> SpeechStatus {
        SpeechStatus(
            isAvailable: SpeechTranscriber.isAvailable,
            maximumReservedLocales: AssetInventory.maximumReservedLocales,
            reservedLocales: await AssetInventory.reservedLocales.map(Self.name(of:)))
    }

    private func supportedLocales(of kind: ModuleKind) async -> [Locale] {
        switch kind {
        case .speechTranscriber: await SpeechTranscriber.supportedLocales
        case .dictationTranscriber: await DictationTranscriber.supportedLocales
        }
    }

    private func installedLocales(of kind: ModuleKind) async -> [Locale] {
        switch kind {
        case .speechTranscriber: await SpeechTranscriber.installedLocales
        case .dictationTranscriber: await DictationTranscriber.installedLocales
        }
    }

    public func locales(of kind: ModuleKind) async -> [LocaleEntry] {
        let installed = Set(await installedLocales(of: kind).map { Self.key(of: $0.identifier) })
        return await supportedLocales(of: kind).map {
            LocaleEntry(
                identifier: Self.name(of: $0), installed: installed.contains(Self.key(of: $0.identifier)))
        }
    }

    public func equivalentLocale(to locale: String, in kind: ModuleKind) async -> String? {
        let asked = Locale(identifier: locale)
        let found: Locale? =
            switch kind {
            case .speechTranscriber: await SpeechTranscriber.supportedLocale(equivalentTo: asked)
            case .dictationTranscriber: await DictationTranscriber.supportedLocale(equivalentTo: asked)
            }
        return found.map(Self.name(of:))
    }

    private func supportedLocale(_ identifier: String, in kind: ModuleKind) async -> Locale {
        let wanted = Self.key(of: identifier)
        return await supportedLocales(of: kind).first { Self.key(of: $0.identifier) == wanted }
            ?? Locale(identifier: identifier)
    }

    private enum Transcriber {
        case speech(SpeechTranscriber)
        case dictation(DictationTranscriber)
    }

    private struct Built {
        let modules: [any SpeechModule]
        let selectedLocales: [String]
        let transcriber: Transcriber
    }

    private static func speechPreset(_ name: String) throws -> SpeechTranscriber.Preset {
        switch name {
        case "transcription": return .transcription
        case "transcriptionWithAlternatives": return .transcriptionWithAlternatives
        case "timeIndexedTranscriptionWithAlternatives": return .timeIndexedTranscriptionWithAlternatives
        default: throw ToolError.badArgument(name: "preset", reason: "'\(ToolStandard.echo(name))' is not a SpeechTranscriber preset")
        }
    }

    private static func dictationPreset(_ name: String) throws -> DictationTranscriber.Preset {
        switch name {
        case "phrase": return .phrase
        case "shortDictation": return .shortDictation
        case "longDictation": return .longDictation
        case "timeIndexedLongDictation": return .timeIndexedLongDictation
        default: throw ToolError.badArgument(name: "preset", reason: "'\(ToolStandard.echo(name))' is not a DictationTranscriber preset")
        }
    }

    private static func options<Option: Hashable>(
        _ names: [String], argument: String, lookup: [String: Option]
    ) throws -> Set<Option> {
        Set(
            try names.map { name in
                guard let option = lookup[name] else {
                    throw ToolError.badArgument(name: argument, reason: "'\(ToolStandard.echo(name))' is not an option")
                }
                return option
            })
    }

    private func speechTranscriber(_ specification: ModuleSpecification, locale: Locale) throws -> SpeechTranscriber {
        if let preset = specification.preset {
            return SpeechTranscriber(locale: locale, preset: try Self.speechPreset(preset))
        }
        return SpeechTranscriber(
            locale: locale,
            transcriptionOptions: try Self.options(
                specification.transcriptionOptions, argument: "transcriptionOptions",
                lookup: ["etiquetteReplacements": .etiquetteReplacements]),
            reportingOptions: try Self.options(
                specification.reportingOptions, argument: "reportingOptions",
                lookup: [
                    "alternativeTranscriptions": .alternativeTranscriptions, "fastResults": .fastResults,
                ]),
            attributeOptions: try Self.options(
                specification.attributeOptions, argument: "attributeOptions",
                lookup: ["audioTimeRange": .audioTimeRange, "transcriptionConfidence": .transcriptionConfidence]))
    }

    private func dictationTranscriber(_ specification: ModuleSpecification, locale: Locale) throws -> DictationTranscriber {
        var hints: Set<DictationTranscriber.ContentHint>
        var transcriptionOptions: Set<DictationTranscriber.TranscriptionOption>
        var reportingOptions: Set<DictationTranscriber.ReportingOption>
        var attributeOptions: Set<DictationTranscriber.ResultAttributeOption>
        if let preset = specification.preset {
            let resolved = try Self.dictationPreset(preset)
            hints = resolved.contentHints
            transcriptionOptions = resolved.transcriptionOptions
            reportingOptions = resolved.reportingOptions
            attributeOptions = resolved.attributeOptions
        } else {
            hints = try Self.options(
                specification.contentHints, argument: "contentHints",
                lookup: ["shortForm": .shortForm, "farField": .farField, "atypicalSpeech": .atypicalSpeech])
            transcriptionOptions = try Self.options(
                specification.transcriptionOptions, argument: "transcriptionOptions",
                lookup: [
                    "punctuation": .punctuation, "emoji": .emoji,
                    "etiquetteReplacements": .etiquetteReplacements,
                ])
            reportingOptions = try Self.options(
                specification.reportingOptions, argument: "reportingOptions",
                lookup: [
                    "alternativeTranscriptions": .alternativeTranscriptions,
                    "frequentFinalization": .frequentFinalization,
                ])
            attributeOptions = try Self.options(
                specification.attributeOptions, argument: "attributeOptions",
                lookup: ["audioTimeRange": .audioTimeRange, "transcriptionConfidence": .transcriptionConfidence])
        }
        if let model = specification.languageModel {
            let configuration = SFSpeechLanguageModel.Configuration(
                languageModel: URL(fileURLWithPath: model.path),
                vocabulary: specification.vocabulary.map { URL(fileURLWithPath: $0.path) },
                weight: specification.weight.map { NSNumber(value: $0) })
            hints.insert(.customizedLanguage(modelConfiguration: configuration))
        }
        return DictationTranscriber(
            locale: locale, contentHints: hints, transcriptionOptions: transcriptionOptions,
            reportingOptions: reportingOptions, attributeOptions: attributeOptions)
    }

    private func detector(_ specification: ModuleSpecification) -> SpeechDetector? {
        guard let level = specification.sensitivityLevel else { return nil }
        let sensitivity: SpeechDetector.SensitivityLevel =
            switch level {
            case "low": .low
            case "high": .high
            default: .medium
            }
        return SpeechDetector(
            detectionOptions: SpeechDetector.DetectionOptions(sensitivityLevel: sensitivity),
            reportResults: false)
    }

    private func build(_ specification: ModuleSpecification) async throws -> Built {
        let locale = await supportedLocale(specification.locale, in: specification.kind)
        let detectorModule: [any SpeechModule] = detector(specification).map { [$0] } ?? []
        switch specification.kind {
        case .speechTranscriber:
            let transcriber = try speechTranscriber(specification, locale: locale)
            return Built(
                modules: detectorModule + [transcriber],
                selectedLocales: transcriber.selectedLocales.map(Self.name(of:)),
                transcriber: .speech(transcriber))
        case .dictationTranscriber:
            let transcriber = try dictationTranscriber(specification, locale: locale)
            return Built(
                modules: detectorModule + [transcriber],
                selectedLocales: transcriber.selectedLocales.map(Self.name(of:)),
                transcriber: .dictation(transcriber))
        }
    }

    private static func state(_ status: AssetInventory.Status) -> AssetState {
        switch status {
        case .unsupported: .unsupported
        case .downloading: .downloading
        case .supported: .supported
        case .installed: .installed
        @unknown default: .unsupported
        }
    }

    public func assetStatus(_ specification: ModuleSpecification) async throws -> AssetStatusReport {
        let built = try await build(specification)
        return AssetStatusReport(
            state: Self.state(await AssetInventory.status(forModules: built.modules)),
            selectedLocales: built.selectedLocales)
    }

    private final class Finish: Sendable {
        private let outcome = Mutex<Result<Void, any Error>?>(nil)
        func set(_ value: Result<Void, any Error>) { outcome.withLock { $0 = value } }
        var value: Result<Void, any Error>? { outcome.withLock { $0 } }
    }

    public func install(
        _ specification: ModuleSpecification, deadline: ContinuousClock.Instant
    ) async throws -> InstallOutcome {
        let built = try await build(specification)
        do {
            guard let request = try await AssetInventory.assetInstallationRequest(supporting: built.modules)
            else {
                return InstallOutcome(
                    alreadyInstalled: true, finished: true,
                    state: Self.state(await AssetInventory.status(forModules: built.modules)),
                    reservedLocales: await AssetInventory.reservedLocales.map(Self.name(of:)),
                    selectedLocales: built.selectedLocales)
            }
            let finish = Finish()
            Task {
                do {
                    try await request.downloadAndInstall()
                    finish.set(.success(()))
                } catch {
                    finish.set(.failure(error))
                }
            }
            while finish.value == nil, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(250))
            }
            if case .failure(let error)? = finish.value { throw error }
            let progress = request.progress
            return InstallOutcome(
                alreadyInstalled: false, finished: finish.value != nil,
                state: Self.state(await AssetInventory.status(forModules: built.modules)),
                fractionCompleted: progress.fractionCompleted,
                completedUnitCount: progress.completedUnitCount, totalUnitCount: progress.totalUnitCount,
                reservedLocales: await AssetInventory.reservedLocales.map(Self.name(of:)),
                selectedLocales: built.selectedLocales)
        } catch {
            throw Self.translate(error)
        }
    }

    public func reserve(locale: String) async throws -> Bool {
        var resolved = Locale(identifier: locale)
        for kind in ModuleKind.allCases {
            let wanted = Self.key(of: locale)
            if let match = await supportedLocales(of: kind).first(where: { Self.key(of: $0.identifier) == wanted }) {
                resolved = match
                break
            }
        }
        do {
            return try await AssetInventory.reserve(locale: resolved)
        } catch {
            throw Self.translate(error)
        }
    }

    public func release(reservedLocale: String) async -> Bool {
        let wanted = Self.key(of: reservedLocale)
        let reserved = await AssetInventory.reservedLocales
        let target = reserved.first { Self.key(of: $0.identifier) == wanted } ?? Locale(identifier: reservedLocale)
        return await AssetInventory.release(reservedLocale: target)
    }

    public func requireReadableFile(_ path: String) throws {
        let descriptor = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            switch errno {
            case ENOENT, ENOTDIR: throw ToolError.notFound(path: path)
            case EACCES: throw ToolError.filePermissionRefused(path: path)
            default: throw ToolError.macOSRefused(path: path)
            }
        }
        defer { close(descriptor) }
        var status = stat()
        guard fstat(descriptor, &status) == 0, (status.st_mode & S_IFMT) != S_IFDIR else {
            throw ToolError.badArgument(
                name: "path", reason: "'\(ToolStandard.echo(path))' is a folder; give an audio file")
        }
    }

    static func seconds(_ time: CMTime) -> Double {
        let value = time.seconds
        return value.isFinite ? value : 0
    }

    static func entry(
        range: CMTimeRange, text: AttributedString, alternatives: [AttributedString]
    ) -> TranscriptionEntry {
        let runs = text.runs.map { run in
            TranscriptionRun(
                text: String(text[run.range].characters),
                start: run.audioTimeRange.map { seconds($0.start) },
                duration: run.audioTimeRange.map { seconds($0.duration) },
                confidence: run.transcriptionConfidence)
        }
        let annotated = runs.contains { $0.start != nil || $0.confidence != nil }
        return TranscriptionEntry(
            start: seconds(range.start), duration: seconds(range.duration),
            text: String(text.characters),
            alternatives: alternatives.count > 1 ? alternatives.map { String($0.characters) } : [],
            runs: annotated ? runs : [])
    }

    public func transcribe(
        _ request: TranscriptionRequest, deliver: @escaping @Sendable (AnalysisEvent) -> Void
    ) async throws -> AnalysisSummary {
        let specification = request.specification
        try requireReadableFile(request.source.path)
        if let model = specification.languageModel { try requireReadableFile(model.path) }
        if let vocabulary = specification.vocabulary { try requireReadableFile(vocabulary.path) }

        let built = try await build(specification)
        deliver(.selectedLocales(built.selectedLocales))

        do {
            switch built.transcriber {
            case .speech(let transcriber):
                return try await analyse(modules: built.modules, request: request) {
                    for try await result in transcriber.results {
                        deliver(
                            .entry(
                                Self.entry(
                                    range: result.range, text: result.text, alternatives: result.alternatives)))
                    }
                }
            case .dictation(let transcriber):
                return try await analyse(modules: built.modules, request: request) {
                    for try await result in transcriber.results {
                        deliver(
                            .entry(
                                Self.entry(
                                    range: result.range, text: result.text, alternatives: result.alternatives)))
                    }
                }
            }
        } catch {
            throw Self.translate(error)
        }
    }

    private func analyse(
        modules: [any SpeechModule], request: TranscriptionRequest,
        collect: @escaping @Sendable () async throws -> Void
    ) async throws -> AnalysisSummary {
        let analyzer = SpeechAnalyzer(modules: modules)
        return try await withTaskCancellationHandler {
            if !request.contextualStrings.isEmpty {
                let context = AnalysisContext()
                context.contextualStrings[.general] = request.contextualStrings
                try await analyzer.setContext(context)
            }
            let collector = Task { try await collect() }
            do {
                let last: CMTime?
                switch request.source {
                case .inputAudioFile(let path):
                    let file: AVAudioFile
                    do {
                        file = try AVAudioFile(forReading: URL(fileURLWithPath: path.path))
                    } catch {
                        throw ToolError.unreadableAudio(path: path.path)
                    }
                    last = try await analyzer.analyzeSequence(from: file)
                case .asset(let path):
                    let asset = AVURLAsset(url: URL(fileURLWithPath: path.path))
                    let provider: AssetInputSequenceProvider
                    do {
                        provider = try await AssetInputSequenceProvider.provider(
                            from: asset, compatibleWith: modules)
                    } catch {
                        throw ToolError.unreadableAudio(path: path.path)
                    }
                    last = try await analyzer.analyzeSequence(provider.analyzerInputs)
                }
                try Task.checkCancellation()
                if let last {
                    try await analyzer.finalizeAndFinish(through: last)
                } else {
                    await analyzer.cancelAndFinishNow()
                }
                try await collector.value
                return AnalysisSummary(lastSampleSeconds: last.map(Self.seconds))
            } catch {
                collector.cancel()
                await analyzer.cancelAndFinishNow()
                throw error
            }
        } onCancel: {
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    public func prepareCustomLanguageModel(
        _ request: CustomLanguageModelRequest
    ) async throws -> CustomLanguageModelFiles {
        let data = SFCustomLanguageModelData(
            locale: Locale(identifier: request.locale), identifier: request.identifier,
            version: request.version)
        for phrase in request.phraseCounts {
            data.insert(phraseCount: .init(phrase: phrase.phrase, count: phrase.count))
        }
        for term in request.customPronunciations {
            data.insert(term: .init(grapheme: term.grapheme, phonemes: term.phonemes))
        }
        if !request.templates.isEmpty {
            let generator = SFCustomLanguageModelData.TemplatePhraseCountGenerator()
            for (name, values) in request.classes.sorted(by: { $0.key < $1.key }) {
                generator.define(className: name, values: values)
            }
            for template in request.templates {
                generator.insert(template: template.phrase, count: template.count)
            }
            data.insert(phraseCountGenerator: generator)
        }

        let folder = try Self.newFolder(
            named: "\(request.identifier)-\(request.version)",
            in: URL(fileURLWithPath: languageModelFolder, isDirectory: true))
        let training = folder.appendingPathComponent("training-data.bin")
        let languageModel = folder.appendingPathComponent("language-model.bin")
        let vocabulary = folder.appendingPathComponent("vocabulary.bin")
        do {
            try await data.export(to: training)
            try await SFSpeechLanguageModel.prepareCustomLanguageModel(
                for: training,
                configuration: SFSpeechLanguageModel.Configuration(
                    languageModel: languageModel, vocabulary: vocabulary),
                ignoresCache: request.ignoresCache)
        } catch {
            throw Self.translate(error)
        }
        for file in [training, languageModel, vocabulary]
        where !fileManager.fileExists(atPath: file.path) {
            throw ToolError.storeFailure("Speech reported success but did not write \(file.lastPathComponent)")
        }
        return CustomLanguageModelFiles(
            trainingData: training.path, languageModel: languageModel.path, vocabulary: vocabulary.path)
    }

    static func newFolder(named name: String, in parent: URL) throws -> URL {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        var number = 1
        while true {
            let candidate = parent.appendingPathComponent(
                number == 1 ? name : "\(name) \(number)", isDirectory: true)
            do {
                try fileManager.createDirectory(at: candidate, withIntermediateDirectories: false)
                return candidate
            } catch let error as NSError
                where error.domain == NSCocoaErrorDomain && error.code == NSFileWriteFileExistsError
            {
                number += 1
            }
        }
    }

    public func supportedPhonemes(locale: String) -> [String] {
        SFCustomLanguageModelData.supportedPhonemes(locale: Locale(identifier: locale))
    }

    static func translate(_ error: any Error) -> any Error {
        if error is ToolError || error is CancellationError { return error }
        let nsError = error as NSError
        guard nsError.domain == SFSpeechError.errorDomain,
            let code = SFSpeechError.Code(rawValue: nsError.code)
        else { return error }
        let names: [(SFSpeechError.Code, String)] = [
            (.audioDisordered, "audioDisordered: the audio time-codes overlap or precede earlier audio"),
            (.audioReadFailed, "audioReadFailed: the audio source could not be read"),
            (.incompatibleAudioFormats, "incompatibleAudioFormats: the modules share no audio format"),
            (.unexpectedAudioFormat, "unexpectedAudioFormat: the audio is in an unexpected format"),
            (.assetLocaleNotAllocated, "assetLocaleNotAllocated: the locale is not reserved for this program; call speech_reserve_locale"),
            (.cannotAllocateUnsupportedLocale, "cannotAllocateUnsupportedLocale: Speech does not support the locale"),
            (.noModel, "noModel: no model is available or downloadable for this locale and options"),
            (.timeout, "timeout: the operation timed out"),
            (.tooManyAssetLocalesAllocated, "tooManyAssetLocalesAllocated: the maximum of reserved locales is reached; call speech_release_locale"),
            (.malformedSupplementalModel, "malformedSupplementalModel: the custom language model file is malformed"),
            (.missingParameter, "missingParameter: a required parameter is missing"),
            (.undefinedTemplateClassName, "undefinedTemplateClassName: a template refers to a class that is not defined"),
            (.insufficientResources, "insufficientResources: too many simultaneous analyses; try again when one finishes"),
            (.internalServiceError, "internalServiceError: Speech reported an internal error"),
            (.moduleOutputFailed, "moduleOutputFailed: the module's result task failed"),
            (.cannotConfigureAudioSystem, "cannotConfigureAudioSystem: the audio system could not be configured"),
        ]
        if let known = names.first(where: { $0.0 == code }) {
            return ToolError.storeFailure(known.1)
        }
        return ToolError.storeFailure("Speech error \(nsError.code)")
    }
}
