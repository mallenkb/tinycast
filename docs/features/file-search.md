# Search Files

Search Files is a palette screen for opening any file or folder on the disk. It searches Tinycast's own
filename index, built by crawling the search scopes and kept current from FSEvents. An optional
Spotlight query also finds text inside indexed files. Open Search Files from the launcher command or
its shortcut after enabling File Search in Settings. With **Show in launcher** on, root search lists
the top hits too. The design follows [fsearch](https://github.com/noahdunnagan/fsearch).

## Invariants

- **The crawl runs in `FileIndexHelper`, never in the app.** On macOS 27 malloc keeps freed small blocks
  dirty, so a crawl inside the app would leave its peak behind for good. The helper writes the index and
  exits; the app only maps the file, whose clean pages never count toward its footprint.
- **Full Disk Access is required, and nothing is indexed without it.** `Permissions.hasFullDiskAccess()`
  probes a TCC-guarded file, which never prompts. The pane and the palette both say how to grant it.
- **Scopes are the crawl roots.** Only what lies under a scope is indexed or searched; a scope inside
  another stays listed but folds into it at crawl time, and a cleared list indexes nothing. The default
  is home (`~`): dotfiles are user files, the rest of the disk is the system's, and apps are the
  launcher's.
- **A matching ignore pattern skips a folder and everything in it at crawl time.** Changing either list
  rebuilds the index, debounced by a second; the old index serves until the new one maps.
- **Hidden files and bundle contents are indexed.** They rank last instead (see Ranking), and the ignore
  list is how a user narrows further. Mount points are never entered, which keeps firmlinked files from
  appearing twice through `/System/Volumes/Data` and keeps other volumes out.
- **A crawl never downloads.** Every listing runs with `IOPOL_MATERIALIZE_DATALESS_FILES_OFF` on its own
  thread, so dataless iCloud and File Provider items are listed as they are.
- **A live update is idempotent.** Every FSEvents event relists one folder and diffs it, so a replay, a
  duplicate or an event that races a rebuild changes nothing twice.
- **File Search is off by default, and off means no index on disk.** Disabling stops the watcher, cancels
  any build and deletes `Application Support/<bundle id>/FileIndex/`.
- **The shipped ignore rules are compiled in and never persisted.** `fileSearchIgnorePatterns` stores
  only what the user added and `fileSearchRemovedDefaultPatterns` only the shipped rules they removed,
  so changing `FileSearchIgnoreList.defaults` reaches installs that already ran. Every row can be
  removed, and **Restore Defaults** clears both lists. Scopes are one stored list that `defaultScopes`
  only seeds.
- **Spotlight text search is opt-in.** A Spotlight hit must also belong to Tinycast's current index and
  pass its current search policy and filters. Repeated paths appear once, with existing matches first.
- **Spotlight gathering runs in a disposable helper.** Finishing, cancellation and timeout all reap the
  child, returning Spotlight's allocations without keeping them in the menu-bar process.
- **Indexed hits in the launcher are on by default when File Search is enabled.** With **Show in launcher** off, a keystroke
  never reaches the index or observes the session. Explicit file favorites still answer by filename
  from their saved paths, while disabling File Search hides them too.
- **A superseded query never publishes.** The session runs one search at a time, keeps only the newest
  pending request, cancels the superseded scan, and checks its revision before publishing.
  Previously displayed results remain visible until the latest query finishes.
- Closing the palette releases typed search results and recomputes them when Search Files reopens.
  The small Recent cache remains available for the blank search screen.
- **Share is the one system popover, and the palette stays up under it.** `AGENTS.md` keeps Tinycast's
  own dialogs because a question or a report is Tinycast's to word. A share sheet is neither: it is
  AirDrop, Mail and Messages, and re-drawing it would mean re-implementing the transports and losing
  whatever the system adds. So this row hands off, and the two rules it does keep are that the palette
  is never hidden and that the row stays visible beside the sheet — which is what anchoring to
  `PaletteWindowController.anchorView` buys. The picker is retained on the coordinator, because it
  dies with its last reference, and `NSItemProvider(contentsOf:)` failing (a file that vanished between
  the query and the keystroke) leaves the palette exactly as it was, which is the only failure this row
  can have.

## Building the index

`FileIndexer` (main actor) owns the lifecycle. With the feature on and access granted it maps
`FileIndex/index.bin` if its fingerprint matches the current `FileSearchPolicy`, and otherwise launches
`Contents/Helpers/FileIndexHelper` with the output path and the policy's `Request` as JSON. The helper
prints its running entry count every 100 ms, which the Settings pane and the palette show.

`FileIndexCrawler.Crawl` lists folders with `getattrlistbulk`: one call returns hundreds of entries with
their type and mtime, so nothing is stat'd. Up to eight workers share one folder stack behind an
`NSCondition` and stop once it is empty and none is busy. The FSEvents id is read before the crawl starts
and stored in the index, so the first replay covers everything that changed while it ran.

`FileIndexSnapshot` writes the result in **block order**: the roots first, then each folder's children as
one run sorted by name bytes, blocks depth first. A lookup is a binary search per path component, and a
folder's whole subtree is the single range `childStart..<subtreeEnd`.

The layout follows fsearch's to stay small, about 9 bytes per entry plus each distinct name once:

- **Interned names.** An entry holds a name id; each distinct name is stored once with its 64-bit
  character mask. Shared names (`index.js`, `Info.plist`) cost 4 bytes per extra entry.
- **Folder-only fields.** A bitset marks directories, and a rank per 64 entries turns an entry into its
  folder number, so the child range and subtree end exist only for folders.
- **No parent column.** Children are contiguous, so a parent is the owner of the block holding the entry:
  a binary search over the block starts, needed only to build the ~200 paths a search shows.

Per entry that leaves the name id, mtime and prior. The sections are 8-byte aligned, the header bounds
every count before the layout is computed, and the file is written beside its final name and renamed
into place.

## Searching

The search field shows a spinner while results are loading, including while Context Search adds
matches to a list already on screen.

Turn on **Context Search** in Settings ▸ File Search to find text indexed by macOS Spotlight.
The switch defaults off. Spotlight results fill the remaining result slots after filename and visual
matches. Those rows show **Content Match**. Spotlight coverage depends on which folders and formats
macOS has indexed. Results can be incomplete if the query reaches its deadline or candidate limit.
Files outside Spotlight's index can still match by filename.

The Index section separates Tinycast's **Rebuild Index** from **Rebuild Spotlight Index…**.
The Spotlight action confirms the startup-disk scope, then asks macOS for administrator authorization
through `osascript` before requesting `/usr/bin/mdutil -E /`. It does not rebuild external volumes,
change indexing exclusions or enable disabled indexing. Cancelling authorization produces no error.
The request is bounded to two minutes and cancelled when its settings view disappears; a request
already accepted by macOS can continue rebuilding in the background. Success means the request was
accepted, not that indexing is complete, and Tinycast does not display estimated Spotlight progress.

The optional **Search image and video content** switch adds matches from saved OCR and on-device image
descriptions after filename matches. It defaults off and covers images and sampled video frames
in the configured file index. Processing and capability limits are in [image-search.md](image-search.md).

`FileSearchQuery.prepare` folds the query (lowercase, no diacritics) into terms and ORs their character
masks. `FileIndex.search` runs in two passes, each split across the cores with `concurrentPerform`. The
first scores every **distinct name** once: it skips a name whose mask lacks a query character, then
requires every term as a case-insensitive substring. ASCII names are compared as bytes; a name with
non-ASCII bytes is folded through Foundation first. The second walks the entries and keeps those whose
name matched, adding the entry's prior and applying the type filter. Each chunk keeps its best 200, only
the overall best 200 have their paths built, and the overlay of live additions is scored the same way.
If that search finds nothing, a single ASCII filename term of 5–32 characters can match the filename
stem with one inserted, omitted, substituted or swapped character. Explicit filters stay exact.

Cancellation is checked between scan phases and every 256 names or entries. The worker waits for
the cancelled scan to finish before starting its replacement, so scratch buffers do not overlap.
Cancellation does not reduce the index, result limit, or ranking quality.

One score orders the results: exact name +4000, name starts with the first term +2000, first term at a
word or camel-case boundary +1000, terms typed in order +1500, first term ending a word +500, the prior
× 1500, minus 4 per name byte. Ties go to the shorter path.

`prior` is set per folder at crawl time and inherited by its files: 2 under home and the cloud drives,
1 elsewhere in plain sight (`/Applications`, `/Users/Shared`), 0 for hidden paths, system folders,
`~/Library` and anything inside a bundle.

An empty query lists **Recent**: the 20 newest files with prior 2, by modification date. The session
keeps those rows across closes and recomputes them in the background whenever the index is swapped in
or a live update reaches a file Recent can list, so the screen opens on current rows at once. That
recompute never touches the published results, so a list on screen holds still. Each run is stamped,
and one that finishes after a newer one is dropped.

Background Recent refreshes are coalesced: one runs at a time, and changes received while it runs
schedule at most one follow-up. This bounds concurrent refresh allocations without dropping the
latest update or delaying typed queries.

Search results follow **Pop to Root Search**: closing with **Immediately** clears the session at once.
With a delay, results stay with the preserved query until the reset fires; reopening before it fires
keeps them. Hiding cancels unfinished searches and resumes them on reopening without discarding the
preserved rows. Live updates never re-run a published query, so a file removed meanwhile still lists and
reports the failure when opened. Icons and previews are still purged on close.

The 2026-10-13 benchmark (`Tests/file-search-performance.swift`, `/System /Applications /Library /usr`,
844,911 entries) crawled in 5.2 s with a 103 MB helper peak and wrote a 16.6 MB index, down from 40 MB
before names were interned and the per-entry folder and parent columns dropped. With whole-module
optimization, queries took 0.3–2.7 ms and single letters 3.4 ms.

## Live updates

`FileSystemWatcher` streams folder-level FSEvents for the roots from the snapshot's event id on a utility
queue, with a one-second latency and `NoDefer`: a lone change lands at once, and a folder that keeps
changing is relisted about once a second instead of once per event. fsearch's 10 ms latency relisted a
5,000-entry folder written 100 times a second about 58 times a second, a sixth of a core (#1599). A batch
that changes the item count, or adds, removes or re-dates a file Recent can list, asks the main actor to
redraw the count and recompute Recent at most once a second; any other batch never leaves the events
queue. `FileIndex.recentRevision` is how a batch tells: it moves only for those files. For each
event `FileIndex.apply(folder:)` acts only if the path is an indexed folder; any other event is in an
ignored subtree, or it belongs to a new folder that its parent's event will find. The folder is relisted
through one reused `FileIndexCrawler.Lister` and merged against its block: both sides are sorted by name
bytes, so an unchanged row costs a `memcmp` and allocates nothing. Only a real difference builds a
String: a removed entry is marked dead (a folder's whole subtree range at once), a new one joins the
overlay (a new folder is walked whole), and a new mtime replaces the base row from the overlay. Dates
are compared only for files Recent can list, so cache and log churn elsewhere costs nothing. This
matters on macOS 27, where malloc keeps freed small blocks dirty: replaying a launch's backlog through
per-row Strings left about 30 MB behind, and the merge keeps a cold start level with Spotlight's.
The diff reads a copy of the state that is released before its result is written, so writing never
copies the overlay: holding that copy across the write cost 1.7 ms per change at 30,000 overlay entries.
`MustScanSubDirs` rescans a folder recursively. History loss at or above a root, a moved root, more
than 100,000 changes or more than 8,192 live additions trigger a background rebuild. The lower limit
on additions bounds the memory used by their paths while the mapped index continues serving searches.

## Type filter

`FileSearchFilter` is the header's **All Types** pop-up: All Types, Folders, Documents, Images, Audio,
Videos, Archives. Each case names the `UTType`s it admits. The index records no type, so
`contentType(extension:isDirectory:)` derives one from the extension: a folder whose extension is a
declared package (`.rtfd`, `.pages`) is that document, and any other folder is a folder.

The filter lives on `PaletteState` beside the clipboard's, is reset on every summon, and is never
persisted. ⌘P and the header button open it through `PaletteFilterAction` and the one `PopoverMenu` path
`RootPaletteView` uses for every in-window menu; changing it resets the selection, snaps the scroll and
re-runs the query.

## Scopes and ignore patterns

Scopes are stored tilde-abbreviated in `fileSearchScopes` so a backup taken on one machine still points
somewhere on another; `/` is shown as the startup volume's name. The helper resolves each root with
`realpath`, since FSEvents reports real paths.

`FileSearchIgnoreList` compiles each pattern once into one of three buckets:

| Pattern shape | Matched against | Example |
| --- | --- | --- |
| no `/`, no metacharacters | the entry name, case-insensitively | `node_modules` |
| no `/`, has `*` `?` `[` | the entry name, via `fnmatch` | `*.tmp` |
| contains `/`, or starts with `~/` | the whole absolute path, via `fnmatch` | `~/Movies`, `**/[Cc]ache/**` |

The defaults skip what a search for one's own files never wants: build output and dependency
folders (`node_modules`, `.git`, `build`, `DerivedData`, `.venv`, …), the Photos library, the Trash,
the `~/.cache` and `~/.npm` caches, and the noisy parts of `~/Library` — `Application Support`,
`Caches`, `Containers`, `Developer`, `Group Containers` and `Mail`. Together they hold most of a home
folder's entries and most of its churn: one browser's cache alone rewrites tens of thousands of files
on every page load. `Preferences`, `LaunchAgents` and the cloud drives stay indexed. `/Library/Caches`
and `/private/var/folders` cover a scope added outside home.

The pane lists `FileSearchIgnoreList.patterns(added:removedDefaults:)`: the defaults the user kept,
then what they added. Adding a removed default takes it off the removed list rather than storing it
twice, and a default repeated in `fileSearchIgnorePatterns` is ignored, so a shipped rule has one
switch.

`fnmatch` runs with `FNM_CASEFOLD` and without `FNM_PATHNAME`, so `*` spans `/`. Name patterns read the
NUL-terminated name straight out of the `getattrlistbulk` buffer. Literal path patterns first check the
entry name, so an unrelated entry builds no path; wildcard and escaped paths keep the full-path match.
**Add Folder…** stores the chosen folder as a `~`-relative path pattern.

## Palette and actions

`FileSearchScreen.rows` is the exact flat selection order rendered by `FileSearchList`. Results sit in a
290pt column beside a preview pane, split by the same `Theme.Colors.separator` hairline the clipboard
draws. The list uses the shared Results header, row metrics, edge dissolve, thin scrollbar and scroll
intent; its header reads **Recent** on the blank screen and **Results** under a query. A row shows
a fitted native file icon and the full filename — a folder prefixed by its parent's name, dimmed, since
half the folder hits on a developer machine are some `src` or `Tinycast`. The path itself is the preview's
`Where` row rather than a second column the narrow list has no width for. A click selects and a double
click opens, both through `onRowClick`, which answers on the press: `.onTapGesture(count: 2)` makes the
single tap wait out the system's double-click interval first, and that wait *is* the second a click used
to take before the preview moved.

Fitted row icons use a separate 8 MB transient cache. Leaving the list or hiding the palette purges it
and invalidates in-flight decodes, so scrolling stays warm within one result set without retaining its
icons after File Search closes. Persistent launcher icons remain in their own cache.

The preview pane is the file itself over an Information block — Name, Where, Type, Size, Created,
Modified. The stage is **16:9 and sized before the block beneath it**, which then scrolls in whatever is
left; without that layout priority the aspect ratio shrinks to the leftover height instead of claiming
it. `FileSearchPreviewKind` picks what draws the file, and `FileSearchSurface` mounts it:

| Kind | Surface | Why not QuickLook |
| --- | --- | --- |
| movies, audio | `FileSearchMediaPlayer` | it draws a movie's first frame but never plays one inside a non-activating panel |
| PDF | `PDFSurface`, PDFKit in process | it draws a PDF in an out-of-process `NSRemoteView` that never scrolls inside the palette |
| text QuickLook shows as an icon | `PlainTextSurface` | it renders only a declared `public.text` type as text |
| everything else | `QuickLookSurface` | — |

The extension decides without touching the disk, except where it cannot: an undeclared extension
(`.jsx`, `.vue`) or `.ts`, which the system declares as MPEG-TS video. Those read their first 256 KB
off the main actor once per selection — no NUL and valid UTF-8 is text, anything else falls back to
what the extension declares. `PlainTextSurface` copies QuickLook's own text preview (fixed-pitch 11pt,
3pt inset, unselectable), so a `.jsx` reads like a `.swift`.
**Nothing autoplays**: arrow-keying a list must not start a movie.
The player view is `KeyboardFocusRefusing`, so clicking its transport leaves the caret in
the search field; see [palette.md](palette.md#the-keyboard-belongs-to-the-search-field).
The player is File Search's own, deliberately: the clipboard's preview is a separate surface with its own
sizing, and copying forty lines of `AVPlayerView` teardown is the cheaper trade.

**The surface outlives the selection**, and there is no timer in front of it. A move hands the same
`QLPreviewView` another item rather than closing one and building the next, which is the whole cost:
measured against the real machinery inside a panel shaped like the palette's — borderless, floating,
non-activating — a swap paints in about 8 ms, and the first load in a process in about 130 ms. Nothing
about that is worth debouncing, and the debounce that was there only made a click feel slow. The surface
is torn down by not being mounted: when the palette is ordered out, or on
a folder, whose preview is its icon. Information rows are the compact variant; their disk reads happen once per selection
in a detached task, never in `body`, and a folder shows no Size — its own record is a few bytes, which is
never what the row means.

Press ⌘Y to open the selected file in the macOS Quick Look panel. Escape, Space, or ⌘Y closes the
preview and returns to the same result. The action is available for supported file types in File
Search and on file results in the launcher. Folders use the inline preview.

| Row | Chord | What it does |
| --- | --- | --- |
| Open File / Open Folder | ↵ | `NSWorkspace`'s asynchronous configuration API; hides the palette without restoring focus, and reports a failure through the dialog controller |
| Show in Finder | ⌘↵ | reveals and dismisses |
| Quick Look | ⌘Y | opens the system preview over the palette |
| Share… | — | `NSSharingServicePicker`, anchored to the palette's trailing edge so the row it was opened from stays visible beside it. Escape or a click elsewhere dismisses it, and the palette is never hidden, so the flow returns to the same row. There is no chord: the destinations are the system's, and it is the only place a system popover is right |
| Copy File | ⇧⌘C | the file itself on the pasteboard through `PasteboardFiles.write`, which declares `.fileURL` and the path as `.string` |
| Copy Name | ⌥⌘C | through `Paster`, palette stays open |
| Copy Path | ⌃⌘C | the standardized path, palette stays open |
| Paste File to … | ⇧⌘V | `Paster.pasteFile` into the app the palette was summoned over, named by `PasteTarget` |
| Add / Remove from Favorites | ⇧⌘F | saves the file or folder in the launcher’s shared Favorites order |
| Move to Trash | ⌃X | `FileManager.trashItem` off the main actor, then the row leaves the session |

None of the copies is marked with `ClipboardManager.internalType`, so a copied file enters clipboard
history like any other copy. Move to Trash rides the clipboard's own ⌃X, asks nothing first — trashing is
undoable, as it is for Uninstall and for an extension's `trash` — and has no ⌃⇧X counterpart, since there
is no "all" to trash. The three ⌘C chords differ only by their second modifier, which
`PaletteShortcut` reads in order — ⇧, then ⌥, then ⌃; bare ⌘C stays with the search field.

The first in-flight query says nothing — the rows it is about to replace would only flash a message — an
empty completed query says what the active filter admits ("No files found", "No images found"), and a
blank screen with no recents says "Type to search files and folders". Without Full Disk Access the screen
says so and ↵ opens the Privacy & Security pane; during the first build it shows the running item count.

### Dragging out

A row drags its file or folder straight into another app — a Finder window, a browser's upload field,
a mail being written — through the same `onRowClick(drag:)` the clipboard uses, so the press, the
**copy-only** operation and the fly-back are the ones [clipboard.md](clipboard.md#dragging-out)
explains. Copy matters more here than there: every result is the user's own file, and on the boot
volume a plain file-URL drag would default to moving it. The image is the row's fitted tile, already
warm by the time a pointer can reach it; a landed drop hides the palette through
`PaletteCoordinator.dragLanded()`. There is no stat first: a result is at most the Pop to Root Search
delay old, since the reset clears its session.

## In the launcher

**Show in launcher** (`fileSearchShowInLauncher`, under the feature switch) adds a **Files** section to
root search, between the ranked results and the `Use "…" with` fallbacks, so ↵ on a typed app name never
opens a file. Every non-empty query searches immediately and lists up to 200 hits, matching the
Search Files screen's limit. Files remain in the scrollable list above the fallback commands.
Clearing the query cancels the search and releases its rows.

The launcher borrows this screen's `FileSearchSession` rather than keeping its own. Only one palette
mode shows at a time, so nothing is held twice. An index swap or a trashed row updates both. And the
Search Files fallback opens on the request the launcher just answered, with its rows already listed.
`FileSearchCoordinator.searchFromLauncher` is the one entry point: `PaletteCoordinator` calls it per
keystroke and when the launcher becomes the mode, and `applyLauncherFiles` re-runs it when the switch
changes. `cancel()` returns early on an idle session, so with the section off a keystroke publishes
nothing.

A Files row is not an `AppEntry`: no `Kind`, ranking, alias or Hide from Search. Files and folders
can be favorited through ⌘K or ⇧⌘F in either screen; their saved paths join the launcher’s Favorites
section, share its reordering and ⌘-digit slots, and survive relaunch and settings backups. Explicit
favorites remain searchable by filename at any query length with **Show in launcher** off. Matching
favorites lead indexed file hits in the Files section, with repeated paths removed and the same
200-row cap. Disabling File Search hides file favorites without deleting them. It is
`LauncherScreen.Row.file`, id-prefixed `file-` because an application's entry id is its bundle path. It
draws `FileSearchRow` with its location — name, dimmed parent path, then File or Folder — and answers
the screen's own row actions: ↵ opens, ⌘↵ reveals, the copy, paste and trash chords run
`FileSearchActionsMenu.perform`, and a row drags out as a copy. Row icons come from the same transient
fitted cache, purged when the palette hides.

## Invocation

Settings ▸ File Search owns the `fileSearchEnabled` switch, which is off when its preference is absent,
the **Show in launcher** switch beneath it, along with the Full Disk Access status, the index status and **Rebuild Index**, the scope list, the
ignore patterns and the Search Files command row. The lists are ordinary settings carried by Tinycast
settings backups; importing them grants no permission.

**Context Search** is also carried in settings backups and mirrored as
`fileSearch.documentContentEnabled` in `settings.json`.

`AppCore` observes the switch and asks `FileSearchCoordinator` to project `CommandID.searchFiles` into
the launcher and to start or stop `FileIndexer`; a second observation hands it the new policy when either
list changes. The coordinator also
guards entry into `.fileSearch`, so neither a stale selected command nor the global shortcut can open
the screen after the feature is disabled. Disabling cancels the session and returns an open File Search
screen to the launcher without changing palette visibility.

Search Files is bindable like every other built-in command — `AppEntry.hotKeyAction` answers
`.command(.searchFiles)`, so its launcher row prints a bound chord as a keycap.

This pane is the command's only one: `SettingsTab.ownedCommands` names it, so Settings ▸ Commands
neither lists it nor gates it behind `Enable Commands`. Launcher visibility is `VisibilityStore`'s,
keyed on the entry's `preferenceKey`. The entry behind it comes from
`CommandCatalog.entry(for:)` rather than `AppIndex`, because the index drops the command entirely while
the feature switch is off — exactly when the pane still has to draw the row. Hiding the command leaves
the shortcut working, as it does for every other feature.

## Search by description

File Search parses structured English queries without Apple Intelligence. `SearchFileQuery` produces
`SearchFileConstraints`, with chips that show the interpreted filters. Click a chip to edit its query
clause, use its remove button to delete it, or choose **Edit Filters…** to edit the entire query.
The type dropdown further narrows results.

| Filter | Supported examples |
| --- | --- |
| Category | `files`, `folders`, `documents`, `spreadsheets`, `presentations`, `images`, `audio`, `videos`, `archives`, `code`, `applications`, `fonts` |
| Extension | `HTML files`, `.html`, `PDF or DOCX files`, `extension .blend`, `.tar.gz files` |
| Folder | `in Downloads`, `in "~/Work/Invoices"`, `in "/Volumes/Work"`, `without subfolders` |
| Modified | `from yesterday`, `from last week Friday`, `modified on 26 May`, `on 26 of last month` |
| Exact dates | `on 26 June 2021`, `on 2021-06-26`, `in June 2021`, `in 2021` |
| Date bounds | `before 26 May`, `after 26 May`, `between 26 May and 2 June` |
| Created | `created on 26 June 2021`, `created between 1 June and 15 June` |
| Downloaded | `downloaded last week`, `downloaded after 2026-11-01` |
| Added to folder | `added last week`, `added after 2026-11-01` |
| Filename | `named "invoice"`, `named exactly "invoice.pdf"`, `named starting with "invoice"`, `named ending with "draft.pdf"` |
| Content | `containing "payment overdue"`, `containing all words invoice overdue`, `containing any words invoice receipt` |
| Size | `larger than 500 MB`, `smaller than 1 MiB`, `between 1 MB and 10 MB`, `empty files` |
| Exclusions | `excluding PDFs`, `excluding folder "Archive"`, `excluding name "draft"`, `excluding tag "Private"` |
| Tags | `tagged "Work"`, `tagged all "Work" "Tax"`, `tagged any "Work" "Tax"` |
| Order | `newest first`, `oldest first`, `newest added first`, `oldest added first`, `largest first`, `smallest first`, `sort by name`, `sort by relevance` |

For example, `CSV files named "sales" modified in June 2021` combines filename, extension and date.
Quoted phrases stay literal; clauses may follow a quoted name or content phrase.
An unquoted filename or content phrase consumes the rest of the query, preserving literal words. Extensions are exact
and case-insensitive, including unknown and compound extensions. Folder scopes stay inside Tinycast's
index and exclusions. Nested folders are included unless `without subfolders` is specified.
Questions such as `What was the latest folder I added to My Movies?` look at direct children,
sorted by Date Added. Multiword paths can use quotes for names that include filter words.

Unqualified dates mean modification dates. Missing years use the current year, displayed explicitly
in the chip. Absolute dates use the Gregorian calendar in the supplied timezone; relative weeks
respect its week-start setting. Date ranges include both endpoint days; `before` excludes the named
day and `after` begins on the following day. Invalid dates show a correction message and no broad
fallback results. Ambiguous slash dates offer both valid ISO interpretations. A standalone filename
year remains literal. Creation dates use filesystem birth time. Download dates use the macOS
quarantine timestamp. Files with no recorded date are excluded, and the filter applies
across the configured search scopes.
Date Added comes from macOS's directory entry metadata. If a volume provides no added date,
the search uses the item's last modification date.

All metadata filters and ordering apply before the result limit, including live additions.
Creation time, logical file size and Finder tags are read on demand after the cheap filters; they
are not additional fields in the mapped index. Broad size or tag searches can take longer than
filename searches. They run off-main, bound the retained matches and honor cancellation. Metadata
reads disable dataless-file materialization. Missing or unreadable required metadata excludes the
candidate. File sizes use decimal KB/MB/GB/TB or explicit binary KiB/MiB/GiB; folder sizes are not
aggregated. Equal sort values use a stable path tie-breaker.

Explicit content clauses require **Context Search**. The filter bar offers to enable it when off.
Spotlight combines content words with AND or OR and applies supported metadata predicates, then
Tinycast checks the resulting paths against its current index and all filters. Content searches
still have Spotlight's coverage, deadline and candidate limits, stated in the filter bar. Gathering
checks the candidate count every 50 ms and stops once it reaches 2,000 or its one-second deadline;
Spotlight may deliver a larger batch before the check, but at most 2,000 paths cross into Tinycast.
The helper sends paths over a bounded pipe and exits before the app publishes them. Cancellation
terminates and reaps it. This does not add visual analysis.
Existing optional image descriptions remain available to ordinary searches.

The same constraints apply to inline launcher results when Show in launcher is enabled. A direct
parse takes precedence over a later model interpretation. `SearchIntentResolver` remains available
for broader descriptions; clipboard descriptions retain their existing grammar.

SVG previews use a bounded native raster fitted to the center of the preview card. They bypass
Quick Look’s document canvas, which can pin small SVG artwork to the upper-left corner.
