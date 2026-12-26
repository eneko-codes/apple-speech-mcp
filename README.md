# apple-speech-mcp

A local MCP server, written in Swift on Apple's Speech framework, that exposes to Claude what Speech offers developers on macOS 27: `SpeechAnalyzer` with `SpeechTranscriber` and `DictationTranscriber`, the locale assets they need, contextual strings, custom language models and phonemes. It ships as a Claude extension, and each of its 13 tools is a permission switch in Claude. Transcription runs on this Mac. There is no microphone capture, no `SFSpeechRecognizer` and no third-party library.

Not affiliated with or endorsed by Apple Inc.

## Tools

| Tool | Effect | What it does |
|---|---|---|
| `speech_status` | read | Reads `SpeechTranscriber.isAvailable`, `AssetInventory.maximumReservedLocales` and `reservedLocales`, and names the folders the server can read. Opens no file. |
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

The server runs inside the macOS App Sandbox, and the sandbox, not the server's own code, decides which files it can reach. It has no setting for folders.

- It can read `~/Desktop`, `~/Documents`, `~/Code`, `~/Downloads` and `~/Music`. Downloads and Music come from the standard entitlements `com.apple.security.files.downloads.read-only` and `com.apple.security.assets.music.read-only`; Desktop, Documents and Code are read-only home-relative exceptions.
- It writes only the custom language models `speech_prepare_custom_language_model` builds, inside its own sandbox container, which needs no entitlement, and its log. It never deletes or overwrites a model.
- A path that is a Finder alias, or that goes through a folder alias, is followed to the original, and the result says so. An alias whose original is gone or cannot be read fails the call.
- It has no network entitlement and sends no Apple event. `speech_install_assets` asks the system to download models; whether the system can do that for a sandboxed program was not tested.

The permission macOS asks for is the Files & Folders one, the first time a call reaches `~/Desktop`, `~/Documents` or `~/Downloads`. `~/Code` is not protected by macOS and asks for nothing. If the answer was no, turn the folder on under System Settings → Privacy & Security → Files & Folders → `apple-speech-mcp` (add the server with + first if it is not listed); it takes effect at once. Before macOS 27.3 that list cannot be edited, and the only way is Full Disk Access, which is the whole disk. No speech recognition permission is asked for: the server never calls `requestAuthorization`, which belongs to `SFSpeechRecognizer`.

An error says which of two things refused a path. A refusal by macOS names the folders above and says what to do. An ordinary permission error (the file's own mode) says so, and System Settings is not the fix. `speech_status` opens no folder, so it never shows a permission dialog, and the server shows none at launch either.

## Log

Every call is logged to `~/Library/Logs/codes.eneko.mcp/apple-speech-mcp-<date>.jsonl`, one JSON object a line, readable by your account only and kept for 90 days. A line holds the time, the server and its version, the tool, its effect, the kind of object, the name and identifier of each audio file, locale, analysis or model named in the call (names cut to 60 characters), how many there were, the outcome, the kind of error and the duration. It never holds text that was heard, a contextual string, a result or the text of an error. An analysis is named by its audio file.

## Install

### Requirements

- macOS 27 or later on Apple silicon
- Swift 6.0 or later (Xcode 27 ships it)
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

- **Run against the packed server, which was signed with a Developer ID and sandboxed:** `initialize`, `tools/list`, a call with an argument the tool does not list, the refusals of `speech_install_assets` and `speech_release_locale` without `confirm`, an unknown analysis id, a file outside the five folders (refused by macOS with the folders named) and a file that does not exist in `~/Code` (reported as missing, which shows the folder is reachable).
- **Not run:** any transcription, `speech_install_assets`, `speech_reserve_locale`, `speech_release_locale` past its refusals, `speech_prepare_custom_language_model`, a read in `~/Desktop`, `~/Documents`, `~/Downloads` or `~/Music`, the macOS permission dialog, and whether `com.apple.security.assets.music.read-only` opens `~/Music` to this server. Whether a model can download inside the sandbox without a network entitlement is untested.
- `SpeechDetector` reports no speech segments: Apple's results currently only carry errors.
- Whether `asset` opens Ogg Opus or Matroska is untested; MP4 and MOV sound tracks are read through `AssetInputSequenceProvider`.
- Analyses end with the server process and cannot be listed afterwards.

## Licence

MIT.
