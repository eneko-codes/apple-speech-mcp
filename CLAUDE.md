# CLAUDE.md

This server exposes Apple's Speech framework with Apple's names: `SpeechAnalyzer`, `SpeechTranscriber`, `DictationTranscriber`, `AssetInventory` and `SFCustomLanguageModelData`. It adds no logic beyond validating arguments, bounding size and time, naming every object, following Finder aliases to their originals (an alias is a file that Apple's APIs would otherwise read as its bookmark data), and holding long analyses by id. No microphone, no `SFSpeechRecognizer`. Minimum macOS 27.0; no symbol that exists only in the 27.3 SDK (Xcode 27.2 must be able to build it).

## Data

Tests run against `FakeSpeechStore` and invented data; never use the owner's recordings. Run real transcriptions only on audio made with `/usr/bin/say -o` from an invented sentence. Never install or download a model.

## Architecture

- `SpeechStore` is the seam: everything above it is tested with a double, `SystemSpeechStore` is the only file that touches Speech and the disk.
- The folders are the sandbox's: `Folders` names the five, `FolderTests` holds them to the entitlements, and no code limits a path. `PathScope` only canonicalises and is the only way to a `ScopedPath`. `requireReadableFile` opens the file to tell which refusal it was (`EPERM` is macOS, `EACCES` the file's own mode).
- The objects of a call are the files and locales its arguments name, found by `SpeechTools.declaredObjects`, plus the analysis an `id` names. An analysis is named by its audio file; its id is that name and a counter (`AnalysisRegistry.start`).
- `ToolError.clipped` bounds the text of `storeFailure` and `analysisFailed`; `ToolStandard.echo` is for echoing arguments only, because it would cut the next step off a translated Speech error.
- `AnalysisRegistry` holds analyses by id, runs at most two at once, keeps at most 16 analyses of at most 20000 results each and evicts the oldest finished one. `cancel` ends a task, whose cancellation handler calls `cancelAndFinishNow()`.
- Constants (ranges, defaults, waits) are in `ToolCatalog` and `SpeechTools`; schemas interpolate them.
- The three version files must agree: `extension/manifest.json`, `SpeechMCPServer.version` in `Server.swift`, `CFBundleShortVersionString` in `Resources/Info.plist`.

## Facts established on this Mac

- A sandboxed program with a new identity sees `AssetInventory.status` `supported` for an installed locale until the locale is reserved for it; `AssetInventory.reserve(locale:)` is enough, nothing is downloaded.
- `AVAudioFile` (`inputAudioFile`) and `AssetInputSequenceProvider` (`asset`) both read WAV, AIFF, M4A and MP4 audio (checked with `afconvert` copies of a `say` recording).
- `SFCustomLanguageModelData.supportedPhonemes(locale:)` returns an empty list for a locale it does not know, without raising.
- `SystemSpeechStore.canonicalise` drops `/private` from `/private/var` and `/private/tmp` (`resolvingSymlinksInPath`).
- `supportedLocale(equivalentTo:)` may return another region, so locales are matched against `supportedLocales` and never substituted.
- Nothing in the code uses `SFSpeechRecognizer`, so no speech recognition usage description is declared.

## Diagnostics

Logs go to stderr through `Diagnostics`; stdout is the JSON-RPC stream, never `print`. Log a fixed event, the tool name, the error kind and a duration, never an argument, a result or a path.
