import Foundation
import Testing

@testable import SpeechMCPCore

@Suite("Bounds")
struct BoundsTests {

    private let audio = "/invented/frase.aiff"

    private func transcribed(
        _ entries: [TranscriptionEntry], limit: Int? = nil
    ) async -> (tools: SpeechTools, result: ToolOutput, id: String) {
        let store = FakeSpeechStore()
        store.update { $0.entries = entries }
        let tools = scopedTools(store)
        var arguments: [String: Value] = ["locale": "es-ES", "inputAudioFile": .string(audio)]
        if let limit { arguments["limit"] = .int(limit) }
        let result = await call(tools, "speech_transcribe", arguments)
        let id = result.text.firstMatch(of: /[A-Za-z0-9._-]+#[0-9]+/).map { String($0.0) } ?? ""
        return (tools, result, id)
    }

    @Test("Instructions and every description are within the longest a client keeps")
    func descriptionLengths() {
        #expect(SpeechMCPServer.instructions.utf16.count <= ToolStandard.longestDescription)
        #expect(ToolStandard.overlongTexts(instructions: SpeechMCPServer.instructions, catalog: ToolCatalog.all()).isEmpty)
        for tool in ToolCatalog.all() {
            #expect((tool.description ?? "").utf16.count <= ToolStandard.longestDescription, "\(tool.name)")
            #expect(!(tool.description ?? "").isEmpty)
        }
    }

    @Test("Tool names carry the prefix and are unique")
    func names() {
        let names = ToolCatalog.all().map(\.name)
        #expect(Set(names).count == names.count)
        #expect(names.allSatisfy { $0.hasPrefix("speech_") })
    }

    @Test("Exactly the tools that change something are not read-only, and only release destroys")
    func annotations() {
        let changing: Set = [
            "speech_install_assets", "speech_reserve_locale", "speech_release_locale",
            "speech_cancel_analysis", "speech_prepare_custom_language_model",
        ]
        for tool in ToolCatalog.all() {
            #expect(
                (tool.annotations.readOnlyHint == false) == changing.contains(tool.name), "\(tool.name)")
            #expect(
                (tool.annotations.destructiveHint == true) == (tool.name == "speech_release_locale"),
                "\(tool.name)")
            #expect(
                (tool.annotations.openWorldHint == true) == (tool.name == "speech_install_assets"),
                "\(tool.name)")
        }
    }

    @Test("Every schema refuses unlisted arguments and states the ranges the code enforces")
    func schemas() throws {
        for tool in ToolCatalog.all() {
            let schema = try #require(tool.inputSchema.objectValue)
            #expect(schema["additionalProperties"] == .bool(false), "\(tool.name)")
            let properties = try #require(schema["properties"]?.objectValue)
            for (name, property) in properties {
                #expect(property.objectValue?["description"]?.stringValue?.isEmpty == false, "\(tool.name).\(name)")
                if name == "limit" {
                    let object = try #require(property.objectValue)
                    #expect(object["minimum"] != nil && object["maximum"] != nil && object["default"] != nil)
                }
            }
            for required in schema["required"]?.arrayValue ?? [] {
                #expect(properties[required.stringValue ?? ""] != nil, "\(tool.name)")
            }
        }
        let results = try #require(ToolCatalog.getResults.inputSchema.objectValue?["properties"]?.objectValue?["limit"]?.objectValue)
        #expect(results["maximum"] == .int(ToolCatalog.resultLimitRange.upperBound))
        #expect(results["default"] == .int(ToolCatalog.defaultResultLimit))
    }

    @Test("No schema uses a union type, which Claude Desktop drops")
    func noUnions() {
        for tool in ToolCatalog.all() {
            #expect(!Format.json(tool.inputSchema).contains("\"type\":["), "\(tool.name)")
            #expect(!Format.json(tool.inputSchema).contains("anyOf"), "\(tool.name)")
        }
    }

    @Test("The results of one call are at most the usual page of rows and the notice names the next call")
    func firstPage() async {
        let run = await transcribed(sampleEntries(25))
        #expect(!run.result.isError)
        let numbers = resultNumbers(in: run.result.text)
        #expect(numbers == Array(1...ToolCatalog.defaultResultLimit))
        #expect(run.result.text.hasPrefix(
            "Showing 1–10 of 25 results. Call speech_get_results with id=\(run.id) and offset=10 for the next page."))
    }

    @Test("Following the offset of each notice reads every result once, in order, and ends with That is all")
    func chain() async throws {
        let run = await transcribed(sampleEntries(25))
        var seen: [Int] = []
        var offset = 0
        for _ in 0..<10 {
            let page = await call(run.tools, "speech_get_results", ["id": .string(run.id), "offset": .int(offset), "limit": 10])
            let numbers = resultNumbers(in: page.text)
            seen += numbers
            if page.text.contains("That is all.") { break }
            offset = try #require(numbers.last)
        }
        #expect(seen == Array(1...25))
    }

    @Test("A page that holds everything carries no notice, and the last page says that is all")
    func notices() async {
        let run = await transcribed(sampleEntries(3))
        #expect(!run.result.text.contains("Showing"))
        let last = await call(run.tools, "speech_get_results", ["id": .string(run.id), "offset": 2, "limit": 5])
        #expect(last.text.hasPrefix("Showing 3–3 of 3 results. That is all."))
        let past = await call(run.tools, "speech_get_results", ["id": .string(run.id), "offset": 9])
        #expect(past.text.hasPrefix("Showing 0 of 3 results: offset=9 is past the end. That is all."))
    }

    @Test("limit and offset are moved at each bound and one past it, and the result says so")
    func limitBounds() async {
        let run = await transcribed(sampleEntries(60, words: 0))
        let upper = ToolCatalog.resultLimitRange.upperBound
        let atMaximum = await call(run.tools, "speech_get_results", ["id": .string(run.id), "limit": .int(upper)])
        #expect(!atMaximum.text.contains("is outside"))
        #expect(resultNumbers(in: atMaximum.text).count == upper)
        let past = await call(run.tools, "speech_get_results", ["id": .string(run.id), "limit": .int(upper + 1)])
        #expect(past.text.hasPrefix("limit=\(upper + 1) is outside 1–\(upper); \(upper) was used."))
        let zero = await call(run.tools, "speech_get_results", ["id": .string(run.id), "limit": 0])
        #expect(zero.text.hasPrefix("limit=0 is outside 1–\(upper); 1 was used."))
        #expect(resultNumbers(in: zero.text).count == 1)
        let offsetMaximum = ToolCatalog.offsetRange.upperBound
        let atOffset = await call(run.tools, "speech_get_results", ["id": .string(run.id), "offset": .int(offsetMaximum)])
        #expect(!atOffset.text.contains("is outside"))
        let pastOffset = await call(run.tools, "speech_get_results", ["id": .string(run.id), "offset": .int(offsetMaximum + 1)])
        #expect(pastOffset.text.contains("offset=\(offsetMaximum + 1) is outside 0–\(offsetMaximum); \(offsetMaximum) was used."))
        let negative = await call(run.tools, "speech_get_results", ["id": .string(run.id), "offset": -1])
        #expect(negative.text.contains("offset=-1 is outside 0–\(offsetMaximum); 0 was used."))
    }

    @Test("Results too wide for a page are halved until they fit, and the notice stays true")
    func widest() async throws {
        let wide = (0..<50).map { index in
            TranscriptionEntry(
                start: Double(index), duration: 1, text: String(repeating: "😀", count: 4_000),
                alternatives: [String(repeating: "x", count: 4_000), String(repeating: "y", count: 4_000)],
                runs: [])
        }
        let run = await transcribed(wide, limit: ToolCatalog.resultLimitRange.upperBound)
        #expect(!run.result.isError)
        #expect(run.result.text.utf16.count <= ToolStandard.longestResult)
        #expect(!run.result.text.hasPrefix("Cut at"))
        let shown = resultNumbers(in: run.result.text).count
        #expect(shown > 0 && shown < 50)
        #expect(run.result.text.contains("Showing 1–\(shown) of 50 results."))
        #expect(run.result.text.contains("offset=\(shown) for the next page"))
    }

    @Test("Locales page by limit and offset in a stable order, and the second page starts where the first ended")
    func localePages() async {
        let store = FakeSpeechStore()
        store.update {
            $0.locales[.speechTranscriber] = (0..<12).map { LocaleEntry(identifier: "l\(String(format: "%02d", $0))", installed: false) }
        }
        let tools = scopedTools(store)
        let first = await call(tools, "speech_list_locales", ["module": "SpeechTranscriber", "limit": 5])
        let second = await call(tools, "speech_list_locales", ["module": "SpeechTranscriber", "limit": 5, "offset": 5])
        #expect(first.text.hasPrefix("Showing 1–5 of 12 locales. Pass offset=5 for the next page."))
        #expect(second.text.hasPrefix("Showing 6–10 of 12 locales. Pass offset=10 for the next page."))
        #expect(first.text.contains("l04") && !first.text.contains("l05"))
        #expect(second.text.contains("l05") && !second.text.contains("l04"))
        let lower = ToolCatalog.localeLimitRange
        #expect(await call(tools, "speech_list_locales", ["module": "SpeechTranscriber", "limit": .int(lower.upperBound + 1)]).text.contains("limit=\(lower.upperBound + 1) is outside 1–\(lower.upperBound); \(lower.upperBound) was used."))
    }

    @Test("The phonemes page is bounded like the other pages")
    func otherPages() async {
        let store = FakeSpeechStore()
        store.update { $0.phonemes = (0..<250).map { "p\($0)" } }
        let phonemes = await call(scopedTools(store), "speech_list_supported_phonemes", ["locale": "es-ES"])
        #expect(phonemes.text.contains("Showing 1–\(ToolCatalog.defaultPhonemeLimit) of 250 symbols."))
    }

    @Test("A result a tool forgot to bound is still cut by the guard with its notice first")
    func guardBehind() {
        let output = ToolOutput(text: String(repeating: "line\n", count: 20_000), objects: []).withinTheStandard()
        #expect(output.text.utf16.count <= ToolStandard.longestResult)
        #expect(output.text.hasPrefix("Cut at 40000 of 100000 characters. Narrow the call."))
    }

    @Test("A result renders its runs only when attributes were asked for, and rounds times to milliseconds")
    func rendering() {
        let plain = TranscriptionEntry(start: 0, duration: 1.23456, text: "hola")
        let json = Format.json(Format.value(of: plain))
        #expect(json == "{\"alternatives\":[],\"range\":{\"duration\":1.235,\"start\":0},\"text\":\"hola\"}")
        let annotated = TranscriptionEntry(
            start: 0, duration: 1, text: "hola", alternatives: ["hola", "ola"],
            runs: [TranscriptionRun(text: "hola", start: 0.1, duration: 0.2, confidence: 0.98765)])
        let text = Format.json(Format.value(of: annotated))
        #expect(text.contains("\"transcriptionConfidence\":0.988"))
        #expect(text.contains("\"audioTimeRange\":{\"duration\":0.2,\"start\":0.1}"))
        #expect(text.contains("\"alternatives\":[\"hola\",\"ola\"]"))
    }

    @Test("An empty file and a silent one are told apart")
    func emptyResults() async {
        let silent = FakeSpeechStore()
        let tools = scopedTools(silent)
        let heard = await call(tools, "speech_transcribe", ["locale": "es-ES", "inputAudioFile": .string(audio)])
        #expect(heard.text.contains("found no speech"))
        silent.update { $0.lastSample = nil }
        let empty = await call(tools, "speech_transcribe", ["locale": "es-ES", "inputAudioFile": .string(audio)])
        #expect(empty.text.contains("held no audio samples"))
    }

    @Test("Errors stay within the longest error and clip what they echo")
    func errors() async {
        let long = String(repeating: "x", count: 5_000)
        let result = await call(scopedTools(), "speech_transcribe", ["locale": .string(long), "inputAudioFile": .string(audio)])
        #expect(result.isError)
        #expect(result.text.utf16.count <= ToolStandard.longestError)
        #expect(!result.text.contains(long))
        let cases: [ToolError] = [
            .macOSRefused(path: long), .filePermissionRefused(path: long),
            .nameMismatch(kind: "locale", expected: long, present: long),
            .confirmationRequired(effect: long),
            .missingArgument("a"), .badArgument(name: long, reason: "r"), .notFound(path: long),
            .unreadableAudio(path: long),
            .unsupportedLocale(requested: long, module: "m", equivalent: long),
            .assetsNotInstalled(locale: long, state: "supported"), .unknownAnalysis(long),
            .analysisFailed(long), .tooManyAnalyses(limit: 16), .storeFailure(long), .unknownTool(long),
            .timedOut(seconds: 190),
        ]
        for error in cases { #expect(error.message.utf16.count <= ToolStandard.longestError) }
    }
}
