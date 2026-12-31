# Development

The local loop: set up, build, run, regenerate. Shipping a build is [release.md](release.md);
verifying a change is [testing.md](testing.md).

## Requirements

- A Mac with Apple silicon running macOS 26 or later.
- Cargo and Rust with the aarch64-apple-darwin target for Hex desktop cleanup and TinyASR.
- Xcode 27 — it provides the SwiftUI macro plugin and the SDK.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen), and for linting:
  `brew install swiftlint`.
- Node, for the generators and the local test stub servers `run-tests.sh` drives. It is the only
  scripting runtime here — building the app still needs none of it.

## First-time setup

Create the `Tinycast Self-Signed` code-signing identity once — builds sign with it, which is what keeps
macOS from forgetting the Accessibility grant on every rebuild. Follow **[signing.md](signing.md) §1**,
a few `openssl`/`security` commands.

That is the whole required setup. Editor configuration is personal and the repo does not prescribe it;
the section below is a note for anyone who wants it, not a step.

## Build & run

Build and launch Tinycast Dev from the project folder:

```sh
./Scripts/build-and-run.sh
```

The Codex environment's Run action uses the same script. It builds Tinycast Dev with the project's
signing identity, then hands shared storage over from any running Dev or release build. `DEVELOPER_DIR` defaults to the Xcode installation below.
If another Xcode build locks the shared build database, the script retries for up to two minutes.
The running app stays open until the build succeeds. Use `--build-only` to build without restarting
the app. Other flags are `--debug` for LLDB, `--logs` for process logs, `--telemetry` for subsystem
logs, and `--verify` to check that the app starts.

Or open the project in Xcode:

```sh
open Tinycast.xcodeproj    # then ⌘R
```

Or from the command line:

```sh
xcodebuild -project Tinycast.xcodeproj -scheme Tinycast -configuration Debug build
```

`xcodebuild` uses whatever `xcode-select` points at; if that's the Command Line Tools rather than
Xcode, prefix with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` (the SwiftUI
`@State`/`@FocusState` macros need Xcode's macOS platform).

`Tinycast.xcodeproj` is committed and generated from `project.yml` via XcodeGen — after changing
project settings in `project.yml`, run `xcodegen generate` and commit the result. There is no
`Package.swift`, and `Bundle.module` must never be used.

The app target builds and embeds `ClipboardTextHelper` under `Contents/Helpers`, signing it on copy.
Build the app scheme to include it; copying only the main executable omits OCR support. The helper's
executable name stays fixed even when release builds override the app's product name for a channel.

Dictation similarly embeds its Swift/Core ML helper, named `Tinycast Dev Dictation` in Debug and
`Tinycast Dictation` in Release, in an accessory `.app` bundle without a bundled icon. Model weights
download on demand; none are app resources.

### The dev channel

Debug builds keep the name **`Tinycast Dev.app`** and bundle id `com.tinycast.app.dev`, while Dev
and release read and write the same app data. Changes made in either build are available in the other:

- `~/Library/Preferences/com.tinycast.app.plist` holds shared settings and hotkey bindings.
- `~/Library/Application Support/com.tinycast.app/` holds authored data, including Notes, snippets,
  quicklinks, clipboard and dictation histories, calculator history, and launcher ranking. A chosen
  Notes or snippets folder still takes precedence.
- `~/Library/Caches/com.tinycast.app/` holds downloaded speech and cleanup models, exchange rates,
  update checks, and staged downloads.
- The opt-in settings mirror is `~/.config/tinycast/settings.json` in both builds.
- App secrets use the `com.tinycast.app` Keychain namespace.

`AppPaths` resolves both identities to the shared storage root. `AppCore` injects shared preferences
and directories into stores. Startup takes an exclusive storage lease before opening stores. When
switching builds, the new process asks the running build to quit and waits for its writes and owned
work to finish. If it cannot acquire the lease, it leaves the running app open and exits.

macOS still identifies the two apps separately. Accessibility, Input Monitoring, microphone, and
other permission grants remain app-specific, as do `SMAppService` login registrations. Dev may
therefore need a permission grant even when release already has it. Its fixed build path and the
`Tinycast Self-Signed` identity keep that grant across rebuilds.

Launch at login defaults to on. Both builds read the shared preference and reconcile their own
registration with macOS on startup. If macOS requires approval, Settings offers a button to open
Login Items. Turning off the switch removes the current app's registration, including one waiting
for approval. An unset preference uses the default.

**Caches contain only refetchable data.** Anything the user would notice losing goes in Application
Support. `~/Library/Caches` is excluded from Time Machine and macOS can reclaim it under disk
pressure. Shared storage also means deleting a model or history entry in one build removes it for
the other. Back up authored data before experimenting with a destructive change in Dev.

The startup lease prevents Dev and release from competing for global hotkeys or keyboard remaps.
Beta and custom bundle identities keep their separate storage roots.

## Editor

Xcode works out of the box and needs nothing here. Everything below is optional, and which editor you
use is your business — the repo prescribes none of it.

VS Code gets code intelligence from SourceKit-LSP, which needs a `buildServer.json` because there is no
`Package.swift`. Build once, then hand the log to the sync script — that writes both `buildServer.json`
and the flag database:

```sh
brew install xcode-build-server
xcodebuild -project Tinycast.xcodeproj -scheme Tinycast -configuration Debug \
    -derivedDataPath build/DerivedData build 2>&1 | tee /tmp/tinycast-build.log
./Scripts/sync-lsp.sh /tmp/tinycast-build.log
```

Both files are git-ignored because they embed absolute paths, and `sourcekit-lsp` looks for
`buildServer.json` at the workspace root by name, so it cannot live in a subfolder. After this the
**Build Tinycast.app (debug)** task (⌘⇧B) and **F5** re-run the script on every build, so new and
renamed files keep resolving.

**Do not run `xcode-build-server config`.** It writes `kind: xcode`, and in that mode the server ignores
`.compile` entirely — it serves flags from a cache it scrapes out of `.xcactivitylog` instead. That
cache is only refreshed when `LogStoreManifest.plist` advances, and when the manifest stops updating
(it does) the editor silently pins itself to the source list from some older build: every reference to a
file added since reads *cannot find type X in scope*, in every file, until you restart the server. It
also mixes Release entries in with Debug and lets them win. `Scripts/sync-lsp.sh` keeps the mode
`manual`, where `.compile` is the single source of truth.

### Symbols in `Tests/`

`xcodebuild` never compiles the harnesses — they are not in the Xcode project — so nothing emits a
compile command for them, and without one an open harness reports every shipped type it uses as *cannot
find in scope*. Measured on `fuzz-test.swift`: 60 errors with no entry, 0 with one.

```sh
./Scripts/run-tests.sh --index    # merge the harness compile commands into .compile
```

It reads the source lists from `run-tests.sh` itself, so they cannot drift from what the suite actually
compiles. `Scripts/sync-lsp.sh` runs it too. Three things it has to get right, all of which fail
silently otherwise: every path is absolute, because `sourcekit-lsp` resolves the command itself and does
not apply `directory` to relative arguments; the command carries an explicit `-sdk`; and each entry
claims **only files under `Tests/`** — its harness plus any helper compiled beside it. The command
still lists every shipped source it compiles, so symbols resolve inside the harness, but claiming a
shipped source too would hand it this three-file command instead of the app's, and `.compile` is
last-wins.

A benchmark that stays out of the suite still needs flags, so `run-tests.sh` registers it as
`run index <name> <source...>`: `--index` emits its compile command and the runner never queues it.

Re-run it after adding a harness, then **Swift: Restart LSP Server** from the Command Palette — an
already-running server does not re-read `.compile`.

## Linting

```sh
./Scripts/lint.sh          # lint the whole project
./Scripts/lint.sh --fix    # auto-correct the mechanical subset first
```

[SwiftLint](https://github.com/realm/SwiftLint) is the only code-quality tool here. `.swiftlint.yml` at
the repo root excludes the generated files and the two off-limits files in `DesignSystem/Scrolling/`.
The comment policy in [standards.md](standards.md#comments) is deliberately not among its rules.

`lint.sh` also runs `check-localizations.js`, which fails on a string missing from any language, a
missing plural form, a stale entry, or a translation whose format specifiers differ from the source.

## Localization

```sh
./Scripts/sync-strings.sh   # build, merge new UI strings into Localizable.xcstrings, then check it
```

`xcodebuild` extracts strings but never writes them back to the catalog — only a build in Xcode's IDE
does — so run this after changing UI text, then translate what it added (Xcode's catalog editor, or
the JSON directly). A string whose source changed leaves its old entry stale; delete it. The rules for
writing localizable code are in [standards.md](standards.md#localization).

To see a language without changing the setting, launch the Debug build with
`-AppleLanguages '(de)'`; add `-NSDoubleLocalizedStrings YES` to find labels that truncate.

## Formatting

```sh
./Scripts/format.sh            # format Tinycast/ and Tests/ in place
./Scripts/format.sh --check    # report what would change, write nothing (exit 1 if any)
```

`swift-format` from the Xcode toolchain — the same binary sourcekit-lsp formats with, so ⌘S in VS Code
and this script cannot disagree. `.swift-format` at the repo root tunes it to this tree; without it the
stock config defaults to 2-space indent and rewrites all 200 files.

Every `*.generated.swift` file is excluded: formatting one is hand-editing it, and the next
`node Scripts/gen-emoji.js` would revert it. swift-format also refuses any file that does not parse, so
a failure from either command is a syntax error rather than a tooling problem — and it is why ⌘S looks
like it does nothing while a file is mid-edit with unbalanced braces.
The two protected scrolling primitives, `EdgeDissolve.swift` and `ThinScrollbar.swift`, are also excluded.

**Think twice before leaning on this.** A formatter was rejected here on measured evidence, and that
stands: running it over the tree touched 68 files, and 67 of those changed more than whitespace.

The config sticks to rules that catch defects and stays quiet about style, because **there is no
formatter**, on measured evidence. Formatting is
Xcode's re-indent (⌃I), as it always has been. Two consequences worth knowing:

- `empty_count` is **disabled**, and `isEmpty`-style rewrites are unsafe here generally:
  `LauncherRankingRecord` and `PaletteRowIndex` have a `count` that is a hit count, not a collection
  count. A rule that rewrites `count > 0` to `!isEmpty` on them does not compile.
- `force_try` is an error; `force_cast` only warns, because the AX and AppKit bridges have four
  legitimate ones.

Errors block, warnings do not. No CI runs this script; CodeRabbit runs SwiftLint on each PR but not
the settings-search check, so run it locally before you open one.

## Generated data

Three Swift files are emitted by scripts and must never be hand-edited. Each downloads its source, so
run them online, then commit the result:

```sh
node Scripts/gen-emoji.js            # -> Tinycast/Features/Emoji/Model/EmojiData.generated.swift
                                     #    + Tinycast/Resources/EmojiKeywords/<language>.txt
node Scripts/gen-currencies.js       # -> Tinycast/Features/Calculator/Model/CurrencyData.generated.swift
node Scripts/gen-countries.js        # -> Tinycast/Features/Calculator/Model/CountryZoneData.generated.swift
```

`gen-emoji.js` also writes one CLDR keyword pack per language in its `KEYWORD_LOCALES`; adding a
language is one line there. Pass a directory to keep the downloads between runs:
`node Scripts/gen-emoji.js /tmp/emoji-sources`.

`gen-countries.js` joins IANA's `zone.tab` with CLDR's `en` territory names on the ISO 3166 code. Re-run
it when IANA adds or moves a country's zone; see [calculator.md](features/calculator.md#time-zones).

To refresh the offline weather city index, download `cities1000.zip`, `countryInfo.txt` and
`admin1CodesASCII.txt` from the [GeoNames dump](https://download.geonames.org/export/dump/) into a
single folder. Run `python3 Scripts/gen-weather-places.py <folder> Tinycast/Resources/WeatherPlaces.sqlite`
and commit the generated index. Tinycast reads that copy until the next app update.

`gen-currencies.js` joins three sources on the ISO code: the **fiat rate feed**'s own quote list — the
same feed `CurrencyRateStore` fetches rates from, so the table and the rate source cannot drift apart
— **Unicode CLDR**'s `en` currency data, which supplies display names, signs and the singular/plural
noun, and **CLDR's supplemental currency data**, which says which codes are still spent anywhere. That
last one is not optional: the feed carries no retirement metadata and quotes codes their countries
abandoned years ago. Both CLDR files are read from the pinned `cldr-json` checkout rather than the
host's `Intl`, whose output shifts with the local ICU version and would make the file unreproducible.

Only unambiguous data is emitted. Anything two currencies claim — `dollars`, `pounds`, `krona` — is
left out and decided by hand in `CalcCurrency.contested`. The crypto tickers aren't generated at all:
they have no external source of truth, so `CalcCurrency.crypto` is hand-written, and that same list is
the set of symbols the fetch asks for. Re-run the script when a currency is added or retired; nothing
breaks in the meantime, since an unquoted code just reports "no exchange rate".

### Nano speech recognition

The DictationHelper target runs `Scripts/build-nano-runtime.sh`. The first build requires CMake
and network access to fetch the pinned CrispASR and ggml sources. The script checks both SHA-256
digests, builds the Cohere V2 backend with embedded Metal shaders and links it into the helper.
Xcode caches the sources and per-architecture builds in the target's intermediates directory.
The Nano Q8 weights are a separate download in Dictation settings.

### tstt speech recognition

`Scripts/build-tstt-runtime.sh` verifies a pinned SPE Labs source archive and uses the upstream
Makefile to compile the static C library for each target architecture. The first build needs
network access. `DictationBridge.h` exposes the tstt and Nano headers to DictationHelper.
Only the helper links the libraries. The app downloads each set of weights separately.

### TinyASR and whisper.blood

The first build needs network access. The DictationHelper target runs two scripts.

- `Scripts/build-tinyasr-runtime.sh` checks out the C header and Rust source at a pinned
  commit, skipping the model packs. Cargo builds the static library offline. The helper uses
  the macOS zlib library to decompress the downloaded files in memory.
- `Scripts/build-whisper-blood.sh` checks the SHA-256 digests of the pinned whisper.blood
  source and Blood 0.0.22 compiler archives. Both stay in Xcode's build intermediates.
  The build applies `Scripts/whisper-blood-pcm.patch` and embeds the resulting
  `TinycastWhisper` executable in the dictation helper. Signing builds sign the nested
  executable with the active identity and hardened runtime.

### Local text-cleanup runtime

S1-mini, S1-ASR-Cleanup, and Emberon-2 Q4 share a native llama.cpp runtime built by `Scripts/build-cleanup-runtime.sh`
from a pinned source archive with a checked SHA-256 digest. CMake is required (`brew install cmake`).
The first build needs network access for the source archive; subsequent builds reuse the compiled
runtime under `build/cleanup-runtime`. The app build copies and signs the static ARM64 server into
its Helpers directory. No Homebrew runtime is required on an end user's Mac. The models are
separate optional downloads in Dictation settings. Model and runtime notices ship in Resources/Licenses.

Basic and Advanced use `Scripts/build-dictation-formatting.sh` to bundle a signed native library
from FluidInference's pinned `text-processing-rs` release. The first build verifies the release
archive against its SHA-256 digest. Later builds reuse the library under `build/dictation-formatting`.
The app loads the library on its first eligible formatting request. Building does not require Rust.
Both build scripts stage and sign their binaries before replacing the bundled files. A rebuild
therefore leaves the old file intact for any running process that has it mapped.
