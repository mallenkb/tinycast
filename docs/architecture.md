# Architecture

How Tinycast is wired together. Per-feature internals live in [features/](README.md#features);
conventions for writing new code live in [standards.md](standards.md).

## The layering

Independently of the folder tree, every mature subsystem has converged on the same four layers, and the
`Tests/` harnesses are what hold them apart.

```
┌─ PURE ─────────────────────────────────────────────────────────────────────┐
│ Foundation only. No AppKit, no clock, no network, no filesystem. Every     │
│ environment fact is an injected parameter.                                 │
│ ⇒ Compiled verbatim by a harness, so it cannot drift.                      │
│                                                                            │
│ SearchRelevance · LauncherMatch · EntryNaming · ScriptRomanization ·       │
│ LauncherOrder · LauncherSuggestions · LauncherRankingStore · SearchScopes · │
│ SearchDescription · FileSearch{Query,Result,Scope} ·                        │
│ Calculator/* · EmojiCatalog · EmojiGridGeometry · SystemAction ·            │
│ VolumeLevel ·                                                              │
│ WindowCommand · WindowPlacementEngine · WindowActionMemory · WindowLayout/* ·      │
│ CustomWindowSize{,Store} · Room/* ·                                        │
│ PaletteRowIndex ·                                                          │
│ Uninstall{Target,SearchRoot,Rules,Protection,Plan} ·                       │
│ Quicklink{,Destination,Store,Archive} · AppleShortcut · Notes/Model/* ·    │
│ Snippets/Model/* ·                                                         │
│ ShellCommandRunner · DoubleTap{Modifier,Detector} · ClipboardItem ·        │
│ RaycastDecoder · Scrypt · AppSettingsKey · SettingsBackupCoverage          │
│ SettingsFile{JSON,Key,Value,Format,Binding,Issue,Identity} ·               │
│ HotKeySpelling · WindowManagementFileFormat ·                              │
│ MeetingLink · MeetingEvent · UpcomingWindow · MeetingDay · MenuBarSummary  │
│ AutoJoinPolicy · EventDraft · SupportReminderSchedule ·                    │
│ MenuSearch{Item,Shortcut,Query,TreeNode,SnapshotPolicy,Target} ·           │
│ WindowSwitch{Entry,Order,Query}                                            │
└──────────────────────────────────┬─────────────────────────────────────────┘
                                   │ consumed by
┌─ EFFECT ─────────────────────────▼─────────────────────────────────────────┐
│ All platform I/O, one folder per feature.                                  │
│ AppIndex · FileIndexer · SettingsPaneScanner ·                             │
│ AXWindowAccess · AXScreens · WindowInventory · WindowLayoutRunner ·        │
│ RoomWindowSweep · RoomRunner ·                                             │
│ IconCache · WindowMover · UninstallScanner · UninstallRunner ·             │
│ SystemActionRunner · QuicklinkLauncher · TextInjector ·                    │
│ ClipboardDatabase ·                                                        │
│ SnippetKeywordListener · NotesRepository · CurrencyRateStore · Paster ·    │
│ HotKeyCenter · HyperKeyTap · KeyboardRemapper · ModifierTapMonitor ·       │
│ SecureInputMonitor · RunningAppsMonitor ·                                  │
│ CalendarStore · MeetingLauncher · MeetingClock · CameraSession ·           │
│ SupportReminderStore · AXMenuAccess · WindowZOrder · WindowSwitchSweep ·   │
│ AppleShortcutRunner · SettingsFileRepository · SettingsFileMonitor ·       │
│ WindowManagementSettingsFile                                               │
└──────────────────────────────────┬─────────────────────────────────────────┘
                                   │ published through
┌─ OBSERVABLE STATE ───────────────▼─────────────────────────────────────────┐
│ 39 @MainActor @Observable stores, sessions, indices and State types        │
└──────────────────────────────────┬─────────────────────────────────────────┘
                                   │ rendered by
┌─ VIEW ───────────────────────────▼─────────────────────────────────────────┐
│ SwiftUI screens, views and each feature's coordinator — declarative, thin  │
└────────────────────────────────────────────────────────────────────────────┘
```

In the folder tree those become `Model/`, `Service/`, and `UI/` plus `Settings/` — observable state lives
in whichever of the two owns it.

- **`Model/` — pure.** Foundation only, plus SQLite3 or CoreGraphics where the data demands it.
  Everything from the environment is **injected**: `CalcEngine` takes `now` / `calendar` / `rates`,
  `LauncherRankingStore` takes `now` and its file URL, `WindowActionMemory` takes `now` as a parameter,
  `UninstallRules` is handed directory *names* rather than URLs, and `QuicklinkStore` is handed the home
  directory. This is the layer that **decides** things.
- **`Service/` — effects.** Stores, monitors, runners, scanners and AppKit glue. Every `AXUIElement`
  call, `CGEventTap`, `NSWorkspace.open`, `URLSession` request, `FileManager` walk and CoreAudio read
  lives here. This is the layer that **does** things.
- **`UI/` and `Settings/` — views**, plus the feature's coordinator. Declarative, thin, holding no policy.

The rule is checkable, which is the point: **a file under `Model/` may not import AppKit or SwiftUI,
or reach `AppCore` or a coordinator** (`Scripts/check-model-purity.sh`), because the harnesses compile the shipped sources rather than a copy. A harness that stops compiling is
the signal that a decision leaked into the effect layer, or an effect into the decision layer.

The boundary keeps effects out of decisions: `CalcEngine.evaluate` is handed a finished
`CurrencyRates?` rather than reaching for one, which is what keeps it Foundation-only and testable.
Confirmation gates live in the coordinator, never in the runner — which is why `ShellCommandRunner`
and `SystemActionRunner` stay harness-compilable while the "are you sure?" step still cannot be bypassed.

Shared pure values live directly under `Features/`: `PaletteRowIndex.swift` describes the palette's
flat selection index, and `SearchDescription.swift` parses file and clipboard descriptions using an
injected clock and calendar. `Features/IntelligentSearch/` owns the on-device intent resolver,
validation policy and AppCore-owned coordinator; it passes plain constraints into existing search
stores. `Features/ImageSearch/` owns image-description extraction and the file image content cache.
AppCore owns the file background indexer and the on-demand clipboard indexer. They share the
disposable OCR helper and coordinate so only one indexed image extraction runs at a time.
`DesignSystem/` and `Platform/` hold shared visual components and system
helpers. They may not depend on a feature.

## Single-owner core

`AppCore.shared` (`App/AppCore.swift`) is a `@MainActor` singleton owning every long-lived thing in the
app: the stores (`AppIndex`, `ClipboardStore`, `SnippetsStore`, `QuicklinkStore`, `CustomCommandStore`,
`FavoritesStore`, `VisibilityStore`, `AliasStore`, `LauncherRankingStore`, `CalculatorHistoryStore`,
`CurrencyRateStore`, `FrequentEmojiStore`, `CalendarStore`), the managers, monitors and clocks
(`ClipboardManager`, the opt-in `ClipboardTextIndexer`, the opt-in `SettingsFileRepository`,
`HotKeyManager`, `HyperKeyManager`, `DictationKeyManager`, `RunningAppsMonitor`,
`SnippetKeywordListener`), the shared state
(`AppSettings`, `PaletteState`, `FileSearchSession`, `MenuSearchSession`, `UninstallSession`,
`MeetingClock`), `NotesStore`, the twenty-one feature coordinators, and the
window controllers.

Before any stores open, `TinycastLaunch` takes an exclusive lease on the shared storage. Dev and
release use the same `AppPaths` roots and preference domain. Switching builds waits for the previous
process to finish its writes and quit, so two copies cannot overwrite shared state.

`AppDelegate.applicationDidFinishLaunching` calls `AppCore.shared.start(launchedByUser:)` and nothing
else; the delegate only reads the launch Apple Event to tell a plain open from a login-item or URL
launch. That is the one wiring point, and `start` reads as the app's whole boot sequence in one screen.

**Feature actions live on that feature's coordinator, and a view must never reach past a coordinator
into a store to mutate it.** That is the rule; `AppCore` holds only the closure wiring that connects a
hotkey to a coordinator: `start()` builds one `HotKeyRoutes` and hands it to `HotKeyManager.start`. Views inject `AppCore` through `@Environment` and use it as the *locator* for
those coordinators — `core.quicklinkCoordinator.deleteQuicklink(…)` is the shape, and the alternative
is injecting fifteen coordinators separately for no gain. Reading a store off `AppCore` to render it is
fine too; deciding something with one is what the rule forbids. `showNotice`, `confirm`,
`reportFailure`, `showMessage` and `pickVolume` are forwarders on `AppCore` itself, so
`DialogController` and `MessageHUDController` stay single-owned.

New long-lived state belongs on `AppCore`, wired in `start()`. Do not create a competing singleton: this is a singleton, not a container.

Clipboard text recognition runs outside the process. `AppCore` owns the indexer and starts it for
eligible searches in the visible Clipboard History. Clearing the search or leaving history cancels it.
the stateless `ClipboardTextWorker` runs one bundled `ClipboardTextHelper` per item, from
`Contents/Helpers`, and reaps it before returning. Vision's and PDFKit's allocations therefore belong
to a process that exits, and the helper — which has no database, clipboard or settings access — is
handed an input path and answers with bounded text down a pipe. Its `thumbnail` mode writes the
clipboard's downscaled image copies, so a full-size decode stays out of the app unless that fails.

Dictation similarly runs its model adapters in a bundled helper, with bounded in-memory audio and
text over pipes. The coordinator keeps microphone capture, UI and insertion in Tinycast; the model
store starts the helper on demand and reaps it after the selected idle delay or a model switch.

`AppCore` owns `MemoryReclaimer`. Two seconds after input or feature activity settles, it can
detach a hidden search view. When Tinycast is idle, it measures the physical footprint of the main
process and its running bundled helpers off the main thread. A visible palette, key window, dictation
session, extension sign-in, streaming reply or active indexing defers cache cleanup.

Above 60 MB combined, the idle pass releases decoded icons, thumbnails, extension artwork and
link banners. It rechecks the main footprint and asks the allocator for the remaining excess.
Helpers follow their feature's own release policy. Cache generations keep earlier decodes from
refilling a purged cache. Further trims wait ten minutes unless the main process grows by at least
10 MB above its lowest idle footprint since cleanup or macOS signals memory pressure.
This accounts for a job that releases its working memory after the first cleanup.
A warning or critical pressure event allows
a full idle trim, including below 60 MB.

Between events, a utility task checks again after ten minutes, or one minute when the combined
footprint reaches 100 MB. The scheduler allows 20 percent timing tolerance. Teardown removes the
event monitor and cancels the timer, pressure source, sampler and allocator worker.

Spotlight content queries also run in a disposable helper. The file-search session owns cancellation;
the helper is reaped before its bounded paths are matched against the current index. Once the search
worker has drained, its coordinator schedules the same idle cache and allocator cleanup.

## Entry points and windows

`TinycastLaunch` (`@main`) pins the interface language, then runs `TinycastApp`, which declares
only two `MenuBarExtra` scenes — Tinycast's own item and the
calendar's, each inserted by one preference and independent of the other; everything else visible is
driven imperatively from AppKit. Extension menu extras are dynamic `NSStatusItem`s owned entirely by
`Features/Extensions/`, through `ExtensionManager`, with no scene or lifecycle wiring in the core.

- **Command palette** — a borderless floating `NSPanel` (`Palette/PalettePanel.swift`) hosting SwiftUI
  via `NSHostingView`, managed by `PaletteWindowController`. It toggles between a compact bar and the
  full launcher by resizing the window. The controller **solely** owns the frame, resolved once per show
  to a top-left anchor so it grows downward, and the hosting view sets `sizingOptions = []` so SwiftUI
  never drives the window size — without that the hosting view resizes the panel to fit content and the
  top edge drifts on the compact↔expanded swap. The panel auto-dismisses on `windowDidResignKey`,
  unless a modal panel holds key.
  See [features/palette.md](features/palette.md).
- **Settings** runs the same executable with `--role=settings`. The main app holds the storage
  lease and owns the clipboard database, global shortcuts, extensions and dictation engines.
  Its `SettingsProcessController` sends navigation and live status over private pipes.
  `SettingsApp` creates a window on demand and exits when it closes or the parent disconnects.
  `MainAppLink` forwards actions to the main app and flushes pending preferences before closing.
  `SharedStateMirror` watches the shared preferences domain and reloads file-backed stores
  when their owner reports changes. New preferences need a matching case in `AppSettings.reload()`.
- **Onboarding** stays in the main process. Its `AppWindowController` keeps the app in accessory
  mode so it can open the palette without changing the activation policy.
- **Notes** — a persistent, titled, non-activating `NotesPanel` managed by `NotesWindowController`.
  Its height fits the note up to 860pt and AppKit autosaves the frame; its TextKit 2 editor renders
  Markdown over the literal source, switches among local Markdown files and stays visible on focus
  loss. The displayed string is the canonical file source; there is no source/display mapping.
  See [features/notes.md](features/notes.md).
- **AI Chat** — a titled `AppWindowController` window owned by `AIChatCoordinator`: an
  `NSSplitViewController` with a collapsible sidebar of saved chats beside the open conversation, as
  Settings is built. The conversation lives on `AppCore.aiChats`, not the window, so closing it cancels
  nothing. Quick AI is the same feature's palette screen. See [features/ai.md](features/ai.md).
- **Menus** belong to each process. In the main app ⌘Q closes the active AI Chat window.
  In Settings it closes the Settings window and ends its process.
- **Dialogs** — borderless `DialogPanel`s driven by `DialogController`, the app's only presenter for
  confirmations, failure reports and value prompts. Presentation is `async`, so nothing blocks the main
  actor, and the presenter refuses a second dialog while one is up — that, not a flag, is what stops a
  held hotkey stacking dialogs.
- **Support** — a titled `AppWindowController` window owned by `SupportCoordinator`, sized to the
  height its content measured. Every route into it — the palette's menu circle, Settings → About, the
  menu bar, the launcher, and the 30-day reminder — lands on `showSupport()`, which is what moves the
  reminder's anchor. See [features/support.md](features/support.md).
- **The camera surfaces** — a borderless, non-activating `CameraPanel` at `.floating`, in two
  shapes over one `CameraSession`: `CameraPreviewController`, owned by `CalendarCoordinator`, gates a
  join and doubles as auto join's confirmation; `CameraCoordinator`, owned by `AppCore`, is the
  standalone `Open Camera` command. See [features/camera.md](features/camera.md) and
  [features/calendar.md](features/calendar.md).
- **HUDs** are separate, because a dialog asks and a HUD reports: `MessageHUDController` (the pill) and
  `VolumeHUDController` (the level box), both over a shared `HUDPresenter` that owns the
  one-at-a-time, auto-dismiss and fade policy. See [ui.md](ui.md#dialogs--hud).

`NSAlert` is never used, and that is load-bearing. Appearance is a setting: `AppCore.applyAppearance()`
assigns `NSApp.appearance` from `AppSettings.appearance`, and `.system` assigns `nil` so AppKit follows
macOS by itself. Nothing else in the app sets an appearance. Animations take the same shape:
`AppCore.applyMotion()` projects `AppSettings.animationsEnabled` into `Motion.isEnabled` and re-points
every live `AnimatedPanel` (see [ui.md](ui.md#non-negotiable-invariants)).

## Observation

39 types are `@MainActor @Observable`. Nothing uses `ObservableObject` or `@Published`, and views read
state through `@Environment` rather than `@EnvironmentObject`.

Three things about this model are easy to get wrong:

- **`@ObservationIgnored` on memo caches** and lazily-built collaborators. Without it, reading a memo
  registers a dependency and the view re-renders on its own cache fill. `AppCore`'s coordinators are all
  `@ObservationIgnored private(set) lazy` for this reason.
- **Never annotate `@Environment` with a type** for an `@Observable` value. The macro resolves the
  keyless overload by type, and an explicit annotation changes which overload is chosen.
- **The compiler cannot see a missed injection site.** A view reading `@Environment(AppSettings.self)`
  from a hierarchy nobody injected into compiles fine and traps at runtime, so check the injection when
  adding a hosting view.

`AppCore.track` is the pattern for reacting to a settings change outside a view.
`withObservationTracking`'s `onChange` is a **willSet** hook — it fires before the write lands and is
one-shot — so the closure defers the re-read into a `Task` and re-arms the tracking there. Both halves
are required; removing the `Task` reads the old value.

## Concurrency

The target builds in **Swift 6 language mode**, so data-race violations are hard errors. Almost
everything is `@MainActor`; cross-actor model types are `Sendable`. Heavy and IO-bound work — the app
scan, image decode, the settings-pane scan, shell execution, the FX rate fetch — is pushed off-main as
`nonisolated static` functions driven by `Task.detached`. There is exactly one actor, deliberately.

House idioms for the sharp edges:

- Block-observer lifetimes go through the RAII `NotificationToken` (`Platform/NotificationToken.swift`)
  rather than removal in a `deinit`.
- `ClipboardDatabase` uses `isolated deinit` for its SQLite teardown.
- Raw Carbon and C pointers are decoded to plain values before crossing into actor code (see
  `hotKeyCarbonEventHandler`).
- `HealthTicker` (`Platform/HealthTicker.swift`) is the one shared timer for periodic health checks, so
  the event taps do not each own one. It checks every second while a subscriber is waiting or has
  just repaired a tap, and every five seconds once ten checks in a row come back clean.

## The tree

The folder layout is the layering above, made navigable — one folder per feature, each holding
everything that feature owns.

```
Tinycast/
  App/              @main, AppDelegate, AppCore — the composition root
  DesignSystem/     Theme (the token source), KeyCapChip, Tooltip, SymbolImage,
                    GlassEffectView, PopoverMenu, SettingsComponents, Scrolling/, Interaction/
  Platform/         system shims: Permissions, LaunchAtLogin, InputSourceSwitcher, ScreenTarget,
                    AppDisplayName,
                    NotificationToken, AppPaths, Signposts, HealthTicker, Memo, ActivationPolicy,
                    Images/, Compression/
  Resources/        RaycastRuntime.generated.js, the embedded extension runtime
  Palette/          the palette shell: PalettePanel, PaletteWindowController, RootPaletteView,
                    the PaletteScreen protocol, PaletteCoordinator, PaletteState, PaletteMode,
                    PaletteMenuState, PaletteRouting
  Windows/          the non-palette AppKit surfaces: AppWindowController, Dialog/, HUD/, About/
  Assets.xcassets/  the app icon and the bundled image sets some catalog symbols resolve to
  Migrations/       one-shot repairs, each deleted after one stable release (migrations.md)
  Features/
    PaletteRowIndex.swift   the flat selection index — palette-owned, so it sits at the top
    Launcher/ Clipboard/ Calculator/ Calendar/ Emoji/ FileSearch/ MenuSearch/ Notes/
    Quicklinks/ Snippets/ Uninstall/ SystemActions/ CustomCommands/ HotKeys/ Backup/
    WindowManagement/ Onboarding/ Updates/ Support/ AI/ Settings/
    Extensions/
        Model/      pure — the harness inputs
        Service/    effects — stores, monitors, runners, AppKit glue
        UI/         screens, views, and the feature's coordinator
        Settings/   the feature's own panes
    Settings/       the Settings shell only: SettingsCoordinator, the root/sidebar/detail views, the chrome,
                    navigation types, SettingsTab, AppSettings, AppSettingsKey, the settings file
                    (Model/, Service/, SettingsFileSchema), and Panes/ for the two panes no feature
                    owns
Tests/              the standalone harnesses, one Swift file each
Scripts/            run-tests.sh, the two data generators, packaging, formatting, editor setup
```

A larger feature splits into all four sub-folders; a small one stays flat, as `Onboarding/` does. `HotKeys/` has no `Settings/` because its Shortcuts pane is part of the Settings
shell rather than the feature.

Every `SettingsTab` maps to one `…SettingsView`, and each is a stock `Form` with
`.formStyle(.grouped)` — see [ui.md](ui.md#settings). A pane lives with its feature; only a pane no
feature owns (General, Permissions) lives in `Settings/Panes/`. The four launcher-category panes —
Applications, System Settings, System Actions, Commands — are thin wrappers over the shared
`LauncherItemsSection`; Apple Shortcuts pairs its feature switch with the same `LauncherItemsList`.

`SettingsTab` and `SettingsSection` both identify by the case itself, never by an index. A selectable
`List` flattens section and row IDs into one namespace, so overlapping `Int` IDs make SwiftUI drop
whole sidebar groups; `Tests/settings-history-test.swift` pins the two namespaces apart.
