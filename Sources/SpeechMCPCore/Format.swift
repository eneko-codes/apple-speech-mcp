import Foundation

public struct Format: Sendable {
    public init() {}

    static func pad(_ text: String, to width: Int) -> String {
        let shortfall = width - text.count
        return shortfall > 0 ? text + String(repeating: " ", count: shortfall) : text
    }

    static func block(_ rows: [(String, String?)]) -> String {
        let present = rows.compactMap { label, value -> (String, String)? in
            guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else { return nil }
            return (label, value)
        }
        guard let width = present.map(\.0.count).max() else { return "" }
        let indent = String(repeating: " ", count: width + 3)
        return present.map { label, value in
            let wrapped = value.split(separator: "\n", omittingEmptySubsequences: false)
                .joined(separator: "\n" + indent)
            return "  \(pad(label, to: width)) \(wrapped)"
        }.joined(separator: "\n")
    }

    static let namingLocale = Locale(identifier: "en_US")

    static func localeName(_ identifier: String) -> String {
        namingLocale.localizedString(forIdentifier: identifier) ?? identifier
    }

    static func localeLabel(_ identifier: String) -> String {
        let name = localeName(identifier)
        return name == identifier ? identifier : "\(identifier) (\(name))"
    }

    static func localeLabels(_ identifiers: [String]) -> String {
        identifiers.isEmpty ? "(none)" : identifiers.map(localeLabel).joined(separator: ", ")
    }

    static func locale(_ identifier: String) -> TouchedObject {
        TouchedObject(name: localeName(identifier), identifier: identifier)
    }

    static func seconds(_ value: Double) -> Double {
        (value * 1000).rounded() / 1000
    }

    static func json(_ value: Value) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
    }

    static func timeRange(start: Double, duration: Double) -> Value {
        .object(["start": .double(seconds(start)), "duration": .double(seconds(duration))])
    }

    static func value(of entry: TranscriptionEntry) -> Value {
        var fields: [String: Value] = [
            "range": timeRange(start: entry.start, duration: entry.duration),
            "text": .string(entry.text),
            "alternatives": .array(entry.alternatives.map { .string($0) }),
        ]
        if !entry.runs.isEmpty {
            fields["runs"] = .array(
                entry.runs.map { run in
                    var runFields: [String: Value] = ["text": .string(run.text)]
                    if let start = run.start, let duration = run.duration {
                        runFields["audioTimeRange"] = timeRange(start: start, duration: duration)
                    }
                    if let confidence = run.confidence {
                        runFields["transcriptionConfidence"] = .double(seconds(confidence))
                    }
                    return .object(runFields)
                })
        }
        return .object(fields)
    }

    public func status(
        speech: SpeechStatus, binaryPath: String, folders: [ReachableFolder] = Folders.reachable()
    ) -> String {
        var text = "Speech scope: this server can \(Folders.summary(folders)), fixed by the App Sandbox, and nothing else.\n\n"
        text += Self.block([
            ("SpeechTranscriber.isAvailable", "\(speech.isAvailable)"),
            ("maximumReservedLocales", "\(speech.maximumReservedLocales)"),
            ("reservedLocales", Self.localeLabels(speech.reservedLocales)),
            ("binary", binaryPath),
            ("process", "pid \(ProcessInfo.processInfo.processIdentifier)"),
        ])
        text += "\n\nFolders:\n"
        text += folders.map { folder in
            let privacy = folder.isProtectedByPrivacy ? "macOS asks for permission on first use" : "macOS asks for no permission"
            return "  \(folder.path) — read only, \(privacy)"
        }.joined(separator: "\n")
        text += """


            Nothing was opened to produce this text, so it shows no permission dialog and cannot say whether \
            macOS lets this server into a folder. A tool that opens an audio file reports a refusal with the folder \
            named; then open System Settings → Privacy & Security → Files & Folders → apple-speech-mcp and turn \
            the folder on (add the server with + first if it is not listed). It takes effect at once. Before \
            macOS 27.3 that list cannot be edited, and the only way is Full Disk Access, which is the whole disk.
            """
        return text
    }

    public func locales(
        module: ModuleKind, shown: [LocaleEntry], total: Int, equivalentTo: (asked: String, found: String?)?
    ) -> String {
        var lines: [String] = []
        if let equivalentTo {
            lines.append(
                equivalentTo.found.map {
                    "\(module.rawValue).supportedLocale(equivalentTo: \(ToolStandard.echo(equivalentTo.asked))) = \($0). A near match can differ in region and so in spelling."
                } ?? "\(module.rawValue).supportedLocale(equivalentTo: \(ToolStandard.echo(equivalentTo.asked))) = nil: there is no equivalent."
            )
            lines.append("")
        }
        lines.append("\(module.rawValue) supports \(total) locales.")
        lines += shown.map {
            "  \(Self.pad($0.identifier, to: 12)) \(Self.pad(Self.localeName($0.identifier), to: 28)) \($0.installed ? "installed" : "not installed")"
        }
        return lines.joined(separator: "\n")
    }

    public func assetStatus(
        specification: ModuleSpecification, report: AssetStatusReport
    ) -> String {
        Self.block([
            ("module", specification.kind.rawValue),
            ("locale requested", Self.localeLabel(specification.locale)),
            ("locale used", Self.localeLabels(report.selectedLocales)),
            ("status", report.state.rawValue),
        ])
    }

    public func install(
        specification: ModuleSpecification, outcome: InstallOutcome
    ) -> String {
        var rows: [(String, String?)] = [
            ("module", specification.kind.rawValue),
            ("locale requested", Self.localeLabel(specification.locale)),
            ("locale used", Self.localeLabels(outcome.selectedLocales)),
            ("status", outcome.state.rawValue),
        ]
        if outcome.alreadyInstalled {
            rows.append(("result", "the assets were already installed; there was nothing to download"))
        } else {
            rows.append(("download", outcome.finished ? "finished" : "still going"))
            if let fraction = outcome.fractionCompleted {
                rows.append(("fractionCompleted", "\(Self.seconds(fraction))"))
            }
            if let completed = outcome.completedUnitCount, let total = outcome.totalUnitCount {
                rows.append(("progress", "\(completed) of \(total) units"))
            }
        }
        rows.append(("reservedLocales", Self.localeLabels(outcome.reservedLocales)))
        var text = Self.block(rows)
        if !outcome.alreadyInstalled && !outcome.finished {
            text += "\n\nThe system keeps downloading and may retry later. Check speech_get_asset_status."
        }
        return text
    }

    public func reservation(
        verb: String, locale: String, changed: Bool, status: SpeechStatus
    ) -> String {
        Self.block([
            ("locale", Self.localeLabel(ToolStandard.echo(locale))),
            (verb, "\(changed)"),
            ("reservedLocales", Self.localeLabels(status.reservedLocales)),
            ("maximumReservedLocales", "\(status.maximumReservedLocales)"),
        ])
    }

    public func analysis(_ snapshot: AnalysisSnapshot, shownCount: Int, first: Int) -> String {
        var rows: [(String, String?)] = [
            ("id", snapshot.id),
            ("state", snapshot.state.name),
            ("module", snapshot.module.rawValue),
            ("locale requested", Self.localeLabel(snapshot.requestedLocale)),
            (
                "locale used",
                snapshot.selectedLocales.isEmpty
                    ? "(not selected yet)" : Self.localeLabels(snapshot.selectedLocales)
            ),
            ("audio file", AnalysisRegistry.fileName(of: snapshot.source)),
            ("source", snapshot.source),
            ("results", "\(snapshot.total)"),
            ("elapsed", "\(snapshot.elapsedSeconds) s"),
        ]
        if let last = snapshot.lastSampleSeconds {
            rows.append(("audio analysed", "\(Self.seconds(last)) s"))
        }
        if snapshot.truncated {
            rows.append(("held", "only the first \(AnalysisRegistry.maximumResults) results; later ones were dropped"))
        }
        if case .failed(let message) = snapshot.state {
            rows.append(("error", ToolError.clipped(message)))
        }
        var text = Self.block(rows)
        if snapshot.state == .finished, snapshot.lastSampleSeconds == nil, snapshot.total == 0 {
            text += "\n\nThe file held no audio samples, so there is nothing to transcribe."
        } else if snapshot.state == .finished, snapshot.total == 0 {
            text += "\n\nThe module found no speech in the audio. That is a real answer for silence or non-speech sound."
        }
        let shown = snapshot.entries.prefix(shownCount)
        if !shown.isEmpty {
            text += "\n\n" + shown.enumerated().map { index, entry in
                "#\(first + index + 1) \(Self.json(Self.value(of: entry)))"
            }.joined(separator: "\n")
        }
        return text
    }

    public func analyses(_ shown: [AnalysisSnapshot]) -> String {
        guard !shown.isEmpty else {
            return "No analysis is held. Analyses live in the memory of this server process and end with it."
        }
        return shown.map { snapshot in
            Self.block([
                ("id", snapshot.id),
                ("audio file", AnalysisRegistry.fileName(of: snapshot.source)),
                ("path", snapshot.source),
                ("state", snapshot.state.name),
                ("locale requested", Self.localeLabel(snapshot.requestedLocale)),
                ("started", snapshot.startedOn.formatted(Date.ISO8601FormatStyle(timeZone: .current))),
                ("results", "\(snapshot.total)"),
            ])
        }.joined(separator: "\n\n")
    }

    public func cancellation(id: String, audioFile: String, state: AnalysisState) -> String {
        Self.block([("id", id), ("audio file", audioFile), ("state", state.name)])
    }

    public func customLanguageModel(
        request: CustomLanguageModelRequest, files: CustomLanguageModelFiles
    ) -> String {
        Self.block([
            ("locale", Self.localeLabel(request.locale)),
            ("identifier", request.identifier),
            ("version", request.version),
            ("trainingData", files.trainingData),
            ("languageModel", files.languageModel),
            ("vocabulary", files.vocabulary),
        ])
    }

    public func phonemes(locale: String, shown: [String], total: Int) -> String {
        guard total > 0 else {
            return "Speech lists no X-SAMPA symbols for \(ToolStandard.echo(locale)): custom pronunciations are not available for it, or Speech does not know the locale."
        }
        return "\(Self.localeLabel(ToolStandard.echo(locale))) accepts \(total) X-SAMPA symbols.\n" + shown.joined(separator: " ")
    }
}
