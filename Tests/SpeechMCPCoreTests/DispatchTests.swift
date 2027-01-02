import Foundation
import Testing

@testable import SpeechMCPCore

@Suite("Dispatch")
struct DispatchTests {

    private let audio = "/invented/frase.aiff"

    @Test("An unknown tool is an error and so is an argument the tool does not list")
    func unknown() async {
        let tools = scopedTools()
        let missing = await call(tools, "speech_nothing")
        #expect(missing.isError)
        #expect(missing.text.contains("is not a tool of this server"))
        let everyTool = FolderChoosing(
            tools, server: "invented-mcp",
            folders: ChosenFolders(paths: [], canWrite: false), ask: { _ in .cancelled })
        for tool in ToolCatalog.all() {
            let result = await everyTool.handle(ToolCall(name: tool.name, arguments: ["bogus": 1]))
            #expect(result.isError, "\(tool.name)")
            #expect(["this tool has no such argument", "takes no arguments", "Not an argument: 'bogus'"].contains { result.text.contains($0) }, "\(tool.name)")
        }
    }

    @Test("speech_status reports the Speech values and the chosen folders and takes no argument")
    func status() async {
        let result = await call(scopedTools(), "speech_status")
        #expect(!result.isError)
        #expect(result.objects.isEmpty)
        #expect(result.text.contains("No folder is chosen yet") && result.text.contains("speech_choose_folder"))
        #expect(result.text.contains("SpeechTranscriber.isAvailable true"))
        #expect(result.text.contains("maximumReservedLocales        5"))
        #expect(result.text.contains("reservedLocales               es-ES (Spanish (Spain))"))
        #expect(result.text.contains("language models it builds, inside its own container"))
        #expect(await call(scopedTools(), "speech_status", ["limit": 5]).isError)
    }

    @Test("speech_list_locales lists a module's locales sorted, with the installed flag and the equivalent")
    func listLocales() async {
        let result = await call(
            scopedTools(), "speech_list_locales", ["module": "SpeechTranscriber", "equivalentTo": "es"])
        #expect(!result.isError)
        #expect(result.text.contains("supportedLocale(equivalentTo: es) = es-ES"))
        #expect(result.text.contains("SpeechTranscriber supports 2 locales."))
        let en = result.text.range(of: "en-US")
        let es = result.text.range(of: "  es-ES")
        #expect(en != nil && es != nil && en!.lowerBound < es!.lowerBound)
        #expect(result.text.contains("en-US        English (United States)      not installed"))
        #expect(result.objects.map(\.name) == ["English (United States)", "Spanish (Spain)"])
        #expect(result.objects.map(\.identifier) == ["en-US", "es-ES"])

        let none = await call(
            scopedTools(), "speech_list_locales", ["module": "DictationTranscriber", "equivalentTo": "xx"])
        #expect(none.text.contains("= nil: there is no equivalent."))
    }

    @Test("speech_list_locales needs a module from the list")
    func listLocalesModule() async {
        let tools = scopedTools()
        #expect(await call(tools, "speech_list_locales").isError)
        #expect(await call(tools, "speech_list_locales", ["module": "Other"]).isError)
    }

    @Test("speech_get_asset_status reports the state, the locale used and the default preset")
    func assetStatus() async {
        let store = FakeSpeechStore()
        let result = await call(
            scopedTools(store), "speech_get_asset_status",
            ["module": "SpeechTranscriber", "locale": "es_es"])
        #expect(result.text.contains("status           installed"))
        #expect(result.text.contains("locale requested es-ES (Spanish (Spain))"))
        #expect(result.objects == [TouchedObject(name: "Spanish (Spain)", identifier: "es-ES")])
        #expect(store.assetSpecifications.first?.preset == "transcription")

        _ = await call(
            scopedTools(store), "speech_get_asset_status", ["module": "DictationTranscriber", "locale": "es-ES"])
        #expect(store.assetSpecifications.last?.preset == "longDictation")
    }

    @Test("A locale the module does not list is refused, and the near equivalent is offered, never used")
    func unsupportedLocale() async {
        let store = FakeSpeechStore()
        let result = await call(
            scopedTools(store), "speech_get_asset_status", ["module": "SpeechTranscriber", "locale": "es-MX"])
        #expect(result.isError)
        #expect(result.text.contains("not one of the locales SpeechTranscriber supports"))
        #expect(result.text.contains("equivalent es-ES"))
        #expect(store.assetSpecifications.isEmpty)
        let none = await call(
            scopedTools(store), "speech_get_asset_status", ["module": "SpeechTranscriber", "locale": "xx-XX"])
        #expect(!none.text.contains("equivalent"))
    }

    @Test("A preset and option arguments are exclusive, and an option of the other module is refused")
    func options() async {
        let tools = scopedTools()
        let both = await call(
            tools, "speech_get_asset_status",
            ["module": "SpeechTranscriber", "locale": "es-ES", "preset": "transcription",
             "attributeOptions": ["audioTimeRange"]])
        #expect(both.isError)
        #expect(both.text.contains("not both"))
        let wrong = await call(
            tools, "speech_get_asset_status",
            ["module": "SpeechTranscriber", "locale": "es-ES", "reportingOptions": ["frequentFinalization"]])
        #expect(wrong.isError)
        let hints = await call(
            tools, "speech_get_asset_status",
            ["module": "SpeechTranscriber", "locale": "es-ES", "contentHints": ["farField"]])
        #expect(hints.text.contains("only DictationTranscriber has content hints"))
        let preset = await call(
            tools, "speech_get_asset_status",
            ["module": "SpeechTranscriber", "locale": "es-ES", "preset": "phrase"])
        #expect(preset.isError)
    }

    @Test("speech_install_assets reports what the store did, including a download still going")
    func install() async {
        let store = FakeSpeechStore()
        let going = await call(
            scopedTools(store), "speech_install_assets", ["module": "SpeechTranscriber", "locale": "es-ES", "confirm": true])
        #expect(!going.isError)
        #expect(going.text.contains("still going"))
        #expect(going.text.contains("25 of 100 units"))
        #expect(going.text.contains("Check speech_get_asset_status"))

        store.update {
            $0.install = InstallOutcome(
                alreadyInstalled: true, finished: true, state: .installed, reservedLocales: [],
                selectedLocales: ["es-ES"])
        }
        let done = await call(
            scopedTools(store), "speech_install_assets", ["module": "SpeechTranscriber", "locale": "es-ES", "confirm": true])
        #expect(done.text.contains("nothing to download"))
        #expect(done.text.contains("(none)"))
    }

    @Test("speech_install_assets is refused without confirm=true and downloads nothing")
    func installNeedsConfirmation() async {
        let store = FakeSpeechStore()
        for arguments: [String: Value] in [
            ["module": "SpeechTranscriber", "locale": "es-ES"],
            ["module": "SpeechTranscriber", "locale": "es-ES", "confirm": false],
        ] {
            let result = await call(scopedTools(store), "speech_install_assets", arguments)
            #expect(result.isError)
            #expect(result.failure == "ToolError.confirmationRequired")
            #expect(result.text.contains("downloads speech models from Apple's servers"))
            #expect(result.objects == [TouchedObject(name: "Spanish (Spain)", identifier: "es-ES")])
        }
        #expect(store.installDeadlines.isEmpty)
    }

    @Test("speech_install_assets gives the store a deadline at its wait limit")
    func installDeadline() async throws {
        let store = FakeSpeechStore()
        let before = ContinuousClock.now
        _ = await call(
            scopedTools(store, installWait: .seconds(7)), "speech_install_assets",
            ["module": "SpeechTranscriber", "locale": "es-ES", "confirm": true])
        let deadline = try #require(store.installDeadlines.first)
        #expect(deadline - before >= .seconds(7))
        #expect(deadline - before < .seconds(8))
    }

    @Test("speech_reserve_locale reserves the matched locale and refuses one neither module supports")
    func reserve() async {
        let store = FakeSpeechStore()
        let result = await call(scopedTools(store), "speech_reserve_locale", ["locale": "ca_ES"])
        #expect(result.text.contains("reserved now           true"))
        #expect(store.reserved == ["ca-ES"])
        let already = FakeSpeechStore()
        already.update { $0.reserveResult = false }
        #expect(await call(scopedTools(already), "speech_reserve_locale", ["locale": "es-ES"]).text.contains("reserved now           false"))
        let refused = await call(scopedTools(store), "speech_reserve_locale", ["locale": "xx-XX"])
        #expect(refused.isError)
        #expect(store.reserved == ["ca-ES"])
        #expect(await call(scopedTools(store), "speech_reserve_locale").isError)
    }

    @Test("speech_release_locale reports whether anything was released and names the locale")
    func release() async {
        let store = FakeSpeechStore()
        let done = await call(
            scopedTools(store), "speech_release_locale",
            ["reservedLocale": "es_ES", "expected_name": " spanish (spain) ", "confirm": true])
        #expect(done.text.contains("released now           true"))
        #expect(done.text.contains("locale                 es-ES (Spanish (Spain))"))
        #expect(done.objects == [TouchedObject(name: "Spanish (Spain)", identifier: "es-ES")])
        store.update { $0.releaseResult = false }
        let absent = await call(
            scopedTools(store), "speech_release_locale",
            ["reservedLocale": "fr-FR", "expected_name": "French (France)", "confirm": true])
        #expect(absent.text.contains("released now           false"))
        #expect(await call(scopedTools(store), "speech_release_locale").isError)
    }

    @Test("speech_release_locale refuses a name that differs and a call without confirm, and releases nothing")
    func releaseRefusals() async {
        let store = FakeSpeechStore()
        let wrong = await call(
            scopedTools(store), "speech_release_locale",
            ["reservedLocale": "es-ES", "expected_name": "Catalan (Spain)", "confirm": true])
        #expect(wrong.isError)
        #expect(wrong.failure == "ToolError.nameMismatch")
        #expect(wrong.text.contains("'Spanish (Spain)', not 'Catalan (Spain)'. Nothing was changed."))
        #expect(store.releases.isEmpty)
        let unconfirmed = await call(
            scopedTools(store), "speech_release_locale",
            ["reservedLocale": "es-ES", "expected_name": "Spanish (Spain)"])
        #expect(unconfirmed.failure == "ToolError.confirmationRequired")
        let unnamed = await call(
            scopedTools(store), "speech_release_locale", ["reservedLocale": "es-ES", "confirm": true])
        #expect(unnamed.failure == "ToolError.missingArgument")
        #expect(store.releases.isEmpty)
    }

    @Test("speech_transcribe returns the id, the locale used and results, and the request reaches the store")
    func transcribe() async {
        let store = FakeSpeechStore()
        store.update { $0.entries = sampleEntries(3) }
        let result = await call(
            scopedTools(store), "speech_transcribe",
            ["locale": "es-ES", "inputAudioFile": .string(audio), "attributeOptions": ["audioTimeRange"]])
        #expect(!result.isError)
        #expect(result.text.contains("state            finished"))
        #expect(result.text.contains("locale used      es-ES (Spanish (Spain))"))
        #expect(result.text.contains("audio file       frase.aiff"))
        #expect(result.objects.map(\.name) == ["frase.aiff"])
        #expect(result.objects.first?.identifier == "frase.aiff#1")
        #expect(result.text.contains("audio analysed   5.0 s"))
        #expect(result.text.contains("#1 {"))
        #expect(result.text.contains("\"transcriptionConfidence\":0.9"))
        #expect(!result.text.contains("Showing"))
        let request = store.requests.first
        #expect(request?.source == .inputAudioFile(ScopedPathFactory.make(audio)))
        #expect(request?.specification.attributeOptions == ["audioTimeRange"])
        #expect(request?.specification.preset == nil)
    }

    @Test("speech_transcribe takes an asset and exactly one of the two sources")
    func sources() async {
        let store = FakeSpeechStore()
        let tools = scopedTools(store)
        let asset = await call(tools, "speech_transcribe", ["locale": "es-ES", "asset": "/invented/v.mp4"])
        #expect(!asset.isError)
        #expect(store.requests.first?.source == .asset(ScopedPathFactory.make("/invented/v.mp4")))
        #expect(await call(tools, "speech_transcribe", ["locale": "es-ES"]).isError)
        let both = await call(
            tools, "speech_transcribe",
            ["locale": "es-ES", "asset": "/invented/v.mp4", "inputAudioFile": .string(audio)])
        #expect(both.text.contains("exactly one of inputAudioFile and asset"))
        #expect(store.requests.count == 1)
    }

    @Test("A locale whose assets are not installed is refused before anything is analysed")
    func notInstalled() async {
        let store = FakeSpeechStore()
        store.update { $0.assetState = .supported }
        let result = await call(
            scopedTools(store), "speech_transcribe", ["locale": "es-ES", "inputAudioFile": .string(audio)])
        #expect(result.isError)
        #expect(result.text.contains("are supported for this program, not installed"))
        #expect(result.text.contains("speech_reserve_locale"))
        #expect(store.requests.isEmpty)
    }

    @Test("A file that does not exist is refused before any analysis is started")
    func missingFile() async {
        let store = FakeSpeechStore()
        store.update { $0.missingFiles = [audio, "/invented/models/x-1/language-model.bin"] }
        let tools = scopedTools(store)
        let missingAudio = await call(
            tools, "speech_transcribe", ["locale": "es-ES", "inputAudioFile": .string(audio)])
        #expect(missingAudio.isError)
        #expect(missingAudio.text.contains("Nothing exists at '\(audio)'"))
        let missingModel = await call(
            tools, "speech_transcribe_dictation",
            ["locale": "es-ES", "inputAudioFile": "/invented/other.wav",
             "languageModel": "/invented/models/x-1/language-model.bin"])
        #expect(missingModel.isError)
        #expect(missingModel.text.contains("Nothing exists at"))
        #expect(store.requests.isEmpty)
        #expect(store.transcriptionsStarted == 0)
    }

    @Test("A failed analysis is an error that carries the reason")
    func failed() async {
        let store = FakeSpeechStore()
        store.update { $0.behaviour = .fail("the audio could not be read") }
        let result = await call(
            scopedTools(store), "speech_transcribe", ["locale": "es-ES", "inputAudioFile": .string(audio)])
        #expect(result.isError)
        #expect(result.text.contains("The analysis failed"))
        #expect(result.text.contains("the audio could not be read"))
    }

    @Test("An analysis still running at the wait limit returns what it has, announced as partial, with its id")
    func partial() async {
        let store = FakeSpeechStore()
        store.update {
            $0.entries = sampleEntries(2)
            $0.behaviour = .hang
        }
        let tools = scopedTools(store, analysisWait: .milliseconds(200))
        let result = await call(tools, "speech_transcribe", ["locale": "es-ES", "inputAudioFile": .string(audio)])
        #expect(!result.isError)
        #expect(result.text.contains("Partial: the time limit was reached after 2 results."))
        #expect(result.text.contains("state            running"))
        let id = result.text.firstMatch(of: /[A-Za-z0-9._-]+#[0-9]+/).map { String($0.0) }
        #expect(id != nil)
        #expect(result.text.contains("speech_get_results id=\(id ?? "")"))

        let later = await call(tools, "speech_get_results", ["id": .string(id ?? "")])
        #expect(later.text.contains("The analysis is running, so 2 results exist so far."))
        let wrong = await call(tools, "speech_cancel_analysis", ["id": .string(id ?? ""), "expected_name": "other.wav"])
        #expect(wrong.isError)
        #expect(wrong.failure == "ToolError.nameMismatch")
        #expect(wrong.text.contains("'frase.aiff', not 'other.wav'. Nothing was changed."))
        #expect(await call(tools, "speech_get_results", ["id": .string(id ?? "")]).text.contains("state            running"))
        let cancelled = await call(tools, "speech_cancel_analysis", ["id": .string(id ?? ""), "expected_name": "FRASE.aiff "])
        #expect(cancelled.text.contains("state      cancelled"))
        #expect(cancelled.objects == [TouchedObject(name: "frase.aiff", identifier: id ?? "")])
        let after = await call(tools, "speech_get_results", ["id": .string(id ?? "")])
        #expect(after.text.contains("state            cancelled"))
        #expect(after.text.contains("#2 {"))
    }

    @Test("speech_list_analyses lists what is held in the order it started, paged, and names the file")
    func listAnalyses() async {
        let store = FakeSpeechStore()
        let tools = scopedTools(store)
        let empty = await call(tools, "speech_list_analyses")
        #expect(empty.text.hasPrefix("No analysis is held."))
        for name in ["a.wav", "b.wav", "c.wav"] {
            _ = await call(tools, "speech_transcribe", ["locale": "es-ES", "inputAudioFile": .string("/invented/\(name)")])
        }
        let all = await call(tools, "speech_list_analyses", ["limit": 2])
        #expect(all.text.hasPrefix("Showing 1–2 of 3 analyses. Pass offset=2 for the next page."))
        #expect(all.text.contains("id               a.wav#1"))
        #expect(all.text.contains("path             /invented/b.wav"))
        #expect(all.text.contains("locale requested es-ES (Spanish (Spain))"))
        #expect(all.text.contains("state            finished"))
        #expect(all.text.contains("results          0"))
        #expect(!all.text.contains("c.wav#3"))
        #expect(all.text.contains(try! Regex("started +20[0-9]{2}-[0-9]{2}-[0-9]{2}T[0-9:]+(Z|[+-][0-9]{2}:?[0-9]{2})")))
        #expect(all.objects == [TouchedObject(name: "a.wav", identifier: "a.wav#1"), TouchedObject(name: "b.wav", identifier: "b.wav#2")])
        let second = await call(tools, "speech_list_analyses", ["limit": 2, "offset": 2])
        #expect(second.text.hasPrefix("Showing 3–3 of 3 analyses. That is all."))
        #expect(second.text.contains("c.wav#3"))
        #expect(await call(tools, "speech_list_analyses", ["bogus": 1]).isError)
    }

    @Test("The timeout errors of a transcription and of a model name how to see what happened")
    func timeoutTexts() {
        let message = ToolError.timedOut(seconds: 190).message
        #expect(message.contains("speech_list_analyses lists it"))
        #expect(message.contains("a large one may not finish within a call"))
        #expect(message.contains("language-models/<identifier>-<version>/language-model.bin"))
    }

    @Test("An analysis queued behind the running ones says why it has not started and what frees a slot")
    func queued() async {
        let store = FakeSpeechStore()
        store.update { $0.behaviour = .hang }
        let tools = scopedTools(store, analysisWait: .milliseconds(100))
        var ids: [String] = []
        var last = ToolOutput(text: "", objects: [])
        for name in ["a.wav", "b.wav", "c.wav"] {
            last = await call(tools, "speech_transcribe", ["locale": "es-ES", "inputAudioFile": .string("/invented/\(name)")])
            ids.append(last.objects.first?.identifier ?? "")
        }
        #expect(ids == ["a.wav#1", "b.wav#2", "c.wav#3"])
        #expect(last.text.contains("state            queued"))
        #expect(last.text.contains("Queued: 2 analyses are already running, the most this server runs at once"))
        #expect(last.text.contains("cancelled with speech_cancel_analysis"))
        for (id, name) in zip(ids, ["a.wav", "b.wav", "c.wav"]) {
            _ = await call(tools, "speech_cancel_analysis", ["id": .string(id), "expected_name": .string(name)])
        }
    }

    @Test("Only the tool's own call stops at the hard timeout, with an error that says work may continue")
    func timeout() async {
        let store = FakeSpeechStore()
        store.update { $0.behaviour = .hang }
        let tools = scopedTools(store, timeout: .milliseconds(150), analysisWait: .seconds(30))
        let result = await call(tools, "speech_transcribe", ["locale": "es-ES", "inputAudioFile": .string(audio)])
        #expect(result.isError)
        #expect(result.text.hasPrefix("The call did not finish within 0 seconds and was abandoned."))
        #expect(result.text.contains("may still happen"))
        #expect(result.text.contains("keeps running in this server under an id this call could not return"))
    }

    @Test("The wait for an analysis is counted from the start of the call, steps before it included")
    func waitCountsTheWholeCall() async {
        let store = FakeSpeechStore()
        store.update {
            $0.behaviour = .hang
            $0.assetDelay = .milliseconds(400)
        }
        let tools = scopedTools(store, analysisWait: .milliseconds(700))
        let started = ContinuousClock.now
        let result = await call(tools, "speech_transcribe", ["locale": "es-ES", "inputAudioFile": .string(audio)])
        let elapsed = ContinuousClock.now - started
        #expect(!result.isError, Comment(rawValue: result.text))
        #expect(result.text.contains("Partial: the time limit was reached"))
        #expect(elapsed >= .milliseconds(650))
        #expect(elapsed < .milliseconds(1000))
        if let id = result.text.firstMatch(of: /[A-Za-z0-9._-]+#[0-9]+/).map({ String($0.0) }) {
            _ = await call(tools, "speech_cancel_analysis", ["id": .string(id), "expected_name": "frase.aiff"])
        }
    }

    @Test("Results beyond the most one analysis holds are said to be dropped")
    func droppedResults() async {
        let store = FakeSpeechStore()
        store.update { $0.entries = sampleEntries(AnalysisRegistry.maximumResults + 3, words: 0) }
        let result = await call(
            scopedTools(store, analysisWait: .seconds(30)), "speech_transcribe",
            ["locale": "es-ES", "inputAudioFile": .string(audio), "limit": 1])
        #expect(!result.isError)
        #expect(result.text.contains("Only the first \(AnalysisRegistry.maximumResults) results of this analysis are held; later ones were dropped"))
    }

    @Test("speech_transcribe_dictation passes contextual strings and a custom model from the models folder")
    func dictation() async {
        let store = FakeSpeechStore()
        let open = scopedTools(store)
        let ok = await call(
            open, "speech_transcribe_dictation",
            ["locale": "es-ES", "inputAudioFile": "/invented/frase.aiff", "contextualStrings": ["faro", "isla"],
             "languageModel": "/invented/models/x-1/language-model.bin",
             "vocabulary": "/invented/models/x-1/vocabulary.bin", "weight": 2.0,
             "contentHints": ["farField"], "transcriptionOptions": ["punctuation"]])
        #expect(!ok.isError)
        #expect(ok.text.contains("weight=2.0 is outside 0.0–1.0; 1.0 was used."))
        let request = store.requests.first
        #expect(request?.contextualStrings == ["faro", "isla"])
        #expect(request?.specification.kind == .dictationTranscriber)
        #expect(request?.specification.weight == 1.0)
        #expect(request?.specification.languageModel?.path == "/invented/models/x-1/language-model.bin")
        #expect(request?.specification.contentHints == ["farField"])
    }

    @Test("A preset may accompany a custom model")
    func dictationPresetWithModel() async {
        let store = FakeSpeechStore()
        let tools = scopedTools(store)
        let result = await call(
            tools, "speech_transcribe_dictation",
            ["locale": "es-ES", "inputAudioFile": "/invented/audio/a.wav", "preset": "shortDictation",
             "languageModel": "/invented/models/x-1/language-model.bin"])
        #expect(!result.isError, Comment(rawValue: result.text))
        #expect(store.requests.first?.specification.preset == "shortDictation")
        #expect(store.requests.first?.specification.languageModel?.path == "/invented/models/x-1/language-model.bin")
        #expect(store.requests.count == 1)
    }

    @Test("A vocabulary or a weight without a language model is refused, and so are too many contextual strings")
    func dictationRefusals() async {
        let tools = scopedTools()
        let base: [String: Value] = ["locale": "es-ES", "inputAudioFile": "/invented/a.wav"]
        #expect(await call(tools, "speech_transcribe_dictation", base.merging(["vocabulary": "/invented/v.bin"]) { $1 }).text.contains("needs languageModel"))
        #expect(await call(tools, "speech_transcribe_dictation", base.merging(["weight": 0.5]) { $1 }).text.contains("needs languageModel"))
        let many = Value.array((0...ToolCatalog.longestContextualStrings).map { .string("w\($0)") })
        #expect(await call(tools, "speech_transcribe_dictation", base.merging(["contextualStrings": many]) { $1 }).isError)
        let atLimit = Value.array((1..<ToolCatalog.longestContextualStrings + 1).map { .string("w\($0)") })
        #expect(!(await call(tools, "speech_transcribe_dictation", base.merging(["contextualStrings": atLimit]) { $1 })).isError)
        let tooDictation = await call(tools, "speech_transcribe", base.merging(["contextualStrings": ["x"]]) { $1 })
        #expect(tooDictation.isError)
    }

    @Test("speech_get_results and speech_cancel_analysis refuse an id nobody holds")
    func unknownIdentifier() async {
        let tools = scopedTools()
        for name in ["speech_get_results", "speech_cancel_analysis"] {
            var arguments: [String: Value] = ["id": "frase.aiff#99"]
            if name == "speech_cancel_analysis" { arguments["expected_name"] = "frase.aiff" }
            let result = await call(tools, name, arguments)
            #expect(result.isError)
            #expect(result.text.contains("No analysis has the id"))
            #expect(result.text.contains("speech_list_analyses lists the ids held"))
            #expect(await call(tools, name).isError)
        }
    }

    @Test("speech_prepare_custom_language_model passes what it was given and returns the paths")
    func prepare() async {
        let store = FakeSpeechStore()
        let result = await call(
            scopedTools(store), "speech_prepare_custom_language_model",
            ["locale": "es-ES", "identifier": "faro", "version": "1.0",
             "phraseCounts": [["phrase": "el faro", "count": 20_000]],
             "customPronunciations": [["grapheme": "Zorbax", "phonemes": ["s o r"]]],
             "templates": [["body": "mueve <pieza>", "count": 5]],
             "classes": ["pieza": ["torre", "alfil"]], "ignoresCache": true])
        #expect(!result.isError)
        #expect(result.text.contains("phraseCounts.count=20000 is outside 1–10000; 10000 was used."))
        #expect(result.text.contains("languageModel /invented/models/faro-1.0/language-model.bin"))
        let request = store.customLanguageModelRequests.first
        #expect(request?.phraseCounts == [PhraseCountInput(phrase: "el faro", count: 10_000)])
        #expect(request?.templates.first?.phrase == "mueve <pieza>")
        #expect(request?.classes == ["pieza": ["torre", "alfil"]])
        #expect(request?.ignoresCache == true)
    }

    @Test("Thousands of counts moved into their range are one notice, and the receipt is still there")
    func manyMovedCounts() async {
        let store = FakeSpeechStore()
        let phrases = (0..<ToolCatalog.longestPhraseCounts).map { index -> Value in
            ["phrase": .string("frase \(index)"), "count": 20_000]
        }
        let templates = (0..<ToolCatalog.longestTemplates).map { index -> Value in
            ["body": .string("plantilla \(index)"), "count": 0]
        }
        let result = await call(
            scopedTools(store), "speech_prepare_custom_language_model",
            ["locale": "es-ES", "identifier": "faro", "version": "1", "phraseCounts": .array(phrases),
             "templates": .array(templates)])
        #expect(!result.isError, Comment(rawValue: String(result.text.prefix(300))))
        #expect(result.text.contains("phraseCounts.count=20000 is outside 1–10000; 10000 was used. \(phrases.count - 1) more were moved the same way."))
        #expect(result.text.contains("templates.count=0 is outside 1–10000; 1 was used. \(templates.count - 1) more were moved the same way."))
        #expect(result.text.contains("languageModel /invented/models/faro-1/language-model.bin"))
        #expect(result.text.utf16.count < 2_000)
    }

    @Test("speech_prepare_custom_language_model refuses names that could leave the folder and empty or undefined content")
    func prepareRefusals() async {
        let tools = scopedTools()
        let good: [String: Value] = [
            "locale": "es-ES", "identifier": "faro", "version": "1",
            "phraseCounts": [["phrase": "a b", "count": 1]],
        ]
        func with(_ changes: [String: Value]) -> [String: Value] { good.merging(changes) { $1 } }
        for name in ["../x", "a/b", ".", "..", "", "a b", String(repeating: "x", count: ToolCatalog.longestIdentifier + 1)] {
            #expect(await call(tools, "speech_prepare_custom_language_model", with(["identifier": .string(name)])).isError, "\(name)")
            #expect(await call(tools, "speech_prepare_custom_language_model", with(["version": .string(name)])).isError, "\(name)")
        }
        let longest = String(repeating: "x", count: ToolCatalog.longestIdentifier)
        #expect(!(await call(tools, "speech_prepare_custom_language_model", with(["identifier": .string(longest)]))).isError)

        var empty = good
        empty["phraseCounts"] = nil
        #expect((await call(tools, "speech_prepare_custom_language_model", empty)).text.contains("at least one of"))
        #expect(await call(tools, "speech_prepare_custom_language_model", with(["phraseCounts": [["phrase": "x"]]])).isError)
        #expect(await call(tools, "speech_prepare_custom_language_model", with(["phraseCounts": [["phrase": " ", "count": 1]]])).isError)
        #expect(await call(tools, "speech_prepare_custom_language_model", with(["locale": "xx-XX"])).isError)
        let undefined = await call(
            tools, "speech_prepare_custom_language_model",
            with(["templates": [["body": "a <missing>", "count": 1]]]))
        #expect(undefined.text.contains("<missing>, which is not defined"))
        #expect(await call(tools, "speech_prepare_custom_language_model", with(["customPronunciations": [["grapheme": "x", "phonemes": [1]]]])).isError)
    }

    @Test("speech_list_supported_phonemes pages the symbols the store lists")
    func phonemes() async {
        let store = FakeSpeechStore()
        store.update { $0.phonemes = (0..<5).map { "p\($0)" } }
        let result = await call(scopedTools(store), "speech_list_supported_phonemes", ["locale": "es-ES", "limit": 2, "offset": 2])
        #expect(result.text.contains("Showing 3–4 of 5 symbols. Pass offset=4 for the next page."))
        #expect(result.text.contains("p2 p3"))
        #expect(await call(scopedTools(store), "speech_list_supported_phonemes").isError)
    }

    @Test("A locale for which Speech lists no phonemes is said so, not reported as accepting zero")
    func noPhonemes() async {
        let store = FakeSpeechStore()
        store.update { $0.phonemes = [] }
        let result = await call(scopedTools(store), "speech_list_supported_phonemes", ["locale": "xx-XX"])
        #expect(!result.isError)
        #expect(result.text.contains("Speech lists no X-SAMPA symbols for xx-XX"))
        #expect(!result.text.contains("accepts 0"))
    }
}
