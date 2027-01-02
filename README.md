# apple-speech-mcp

A local MCP server, written in Swift on Apple's Speech framework, that exposes to Claude what Speech offers developers on macOS 27.3: `SpeechAnalyzer` with `SpeechTranscriber` and `DictationTranscriber`, the locale assets they need, contextual strings, custom language models and phonemes. It ships as a Claude extension, and each of its 14 tools is a permission switch in Claude. Transcription runs on this Mac. There is no microphone capture, no `SFSpeechRecognizer` and no third-party library.

Not affiliated with or endorsed by Apple Inc.

## Tools

| Tool | Effect | What it does |
|---|---|---|
| `speech_status` | read | Reads `SpeechTranscriber.isAvailable`, `AssetInventory.maximumReservedLocales` and `reservedLocales`, and names the folders you chose. |
| `speech_choose_folder` | update | Opens the macOS folder panel, where you choose the folders the server may use. |
| `speech_list_locales` | read | Lists a module's `supportedLocales` and `installedLocales` with their English names, and `supportedLocale(equivalentTo:)`. |
| `speech_get_asset_status` | read | Reads `AssetInventory.status(forModules:)` for a module configuration. |
| `speech_install_assets` | create | Downloads and installs a module's assets from Apple and reserves the locale. Needs `confirm=true`. |
| `speech_reserve_locale` | update | Reserves an installed locale for this program without downloading. |
| `speech_release_locale` | delete | Releases a reservation. Needs `expected_name` and `confirm=true`. |
| `speech_transcribe` | read | Runs `SpeechAnalyzer` with a `SpeechTranscriber` over an audio file or asset. |
| `speech_transcribe_dictation` | read | The same with a `DictationTranscriber`, contextual strings and a custom language model. |
| `speech_list_analyses` | read | Lists the analyses the server holds: id, audio file, state, locale, start time and number of results. |
| `speech_get_results` | read | Collects the results of a held analysis a page at a time. |
| `speech_cancel_analysis` | update | Calls `cancelAndFinishNow()` on a held analysis. Needs `expected_name`, the audio file's name. |
| `speech_prepare_custom_language_model` | create | Builds and compiles a custom language model into new files in the server's container; a large one may not finish within a call. |
| `speech_list_supported_phonemes` | read | Lists the X-SAMPA phonemes a locale accepts. |

Arguments carry Apple's names. Lists and results are paged with `limit` and `offset`, and the first lines of a result say what it left out and the exact arguments for the rest. A locale is never substituted: one the module does not list is refused, and a result reports the locale the module selected. Every locale is shown as its identifier with its English name.

A long recording is held by the server under an id made of the audio file's name and the number of analyses started so far, such as `meeting.m4a#3`. A call waits about 170 seconds, counted from its start, and returns the results so far; `speech_get_results` collects the rest. Analyses live in the memory of the server process. At most two run at once and the others queue. Only final results are returned, and an analysis keeps at most 20000 of them. Confidence is in no preset: ask for it with `attributeOptions`.

## What it can reach

The server runs inside the macOS App Sandbox and no folder is written into its code or its entitlements. It reaches only the folders you choose, in the macOS folder panel that `speech_choose_folder` opens.

- A chosen folder is open to the server with everything inside it, for reading only. Choose the narrowest folder that holds what you need.
- The choice is kept in the server's own sandbox container as a security-scoped bookmark and holds after a restart. To withdraw every choice, delete `chosen-folders.plist` from `~/Library/Containers/codes.eneko.apple-speech-mcp/Data/Library/Application Support` and restart Claude.
- It writes only the custom language models `speech_prepare_custom_language_model` builds, inside its own sandbox container, and its log. It never deletes or overwrites a model.
- A path that is a Finder alias, or that goes through a folder alias, is followed to the original, and the result says so. An alias whose original is gone or cannot be read fails the call.
- It has no network entitlement and sends no Apple event. `speech_install_assets` asks the system to download models; whether the system can do that for a sandboxed program was not tested.
- It asks for no speech recognition permission: the server never calls `requestAuthorization`, which belongs to `SFSpeechRecognizer`.

A call for a file outside the chosen folders changes nothing and says to call `speech_choose_folder`, which opens the panel at that file's folder. An ordinary permission error (the file's own mode) says so instead.

## Log

Every call is logged to `~/Library/Logs/codes.eneko.mcp/apple-speech-mcp-<date>.jsonl`, one JSON object a line, readable by your account only and kept for 90 days. A line holds the time, the server and its version, the tool, its effect, the kind of object, the name and identifier of each audio file, locale, analysis, model or chosen folder of the call (names cut to 60 characters), how many there were, the outcome, the kind of error and the duration. It never holds text that was heard, a contextual string, a result or the text of an error. An analysis is named by its audio file.

## Install

### Requirements

- macOS 27.3 or later on Apple silicon
- Swift 6.0 or later (Xcode 27.3 or later ships it)
- A code signing identity. Ad hoc works, but every rebuild then asks for permission again.

### Build and install

Releases on GitHub carry the source only, so you build the package yourself. With Xcode or its command line tools installed, run `./scripts/pack.sh` from the repository folder. It builds the release binary for Apple silicon, signs it with the entitlements in `Resources/entitlements.plist`, checks the sandbox and the tools, copies the drawing in `Resources/icon.png` into the package, and writes `dist/apple-speech-mcp.mcpb`. Open that file with Claude Desktop: double-click it, or choose Settings › Extensions › Advanced settings › Install Extension.

To keep permissions across rebuilds, sign with a certificate of your own: set `MCPB_SIGN_IDENTITY` to its name or its hash before running the script.

The icon in `Resources/icon.icon` is drawn for this server with Icon Composer, and `Resources/icon.png` is its render.

### Development

```bash
swift build
swift test
```

The tests run against a double of the Speech framework and invented data, and a few of them against the real file system in a temporary folder. They never transcribe a real recording.

## Known limits

- **Not run:** any transcription, `speech_install_assets`, `speech_reserve_locale`, `speech_release_locale` past its refusals and `speech_prepare_custom_language_model` through the packed server. Whether a model can download inside the sandbox without a network entitlement is untested.
- `SpeechDetector` reports no speech segments: Apple's results currently only carry errors.
- Whether `asset` opens Ogg Opus or Matroska is untested; MP4 and MOV sound tracks are read through `AssetInputSequenceProvider`.
- Analyses end with the server process and cannot be listed afterwards.

## Licence

MIT.
