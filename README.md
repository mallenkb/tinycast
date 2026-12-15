# Tinycast

**A tiny, fully native macOS launcher. One hotkey for your apps, files, clipboard, and everyday tools.
Built with a memory target of under 100 MB of RAM.**

<p align="center">
  <a href="https://github.com/mallenkb/tinycast/releases/latest"><img src="https://img.shields.io/github/v/release/mallenkb/tinycast?label=release" alt="Latest release"></a>
  <a href="https://www.swift.org/"><img src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white" alt="Swift 6.0"></a>
  <a href="https://github.com/mallenkb/tinycast/releases/latest"><img src="https://img.shields.io/badge/macOS-26%2B-black?logo=apple&logoColor=white" alt="macOS 26 or later"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-AGPL--3.0-green" alt="License AGPL-3.0"></a>
  <a href="https://x.com/mallenkb"><img src="https://img.shields.io/badge/X-%40mallenkb-black?logo=x&logoColor=white" alt="Follow mallenkb on X"></a>
</p>

SwiftUI and AppKit, no Electron and no telemetry. Optional S1-mini cleanup uses a bundled llama.cpp runtime. It also
**runs Raycast extensions**, rendered as native SwiftUI. Free and open source.

Maintained by [mallenkb](https://github.com/mallenkb). This is an independent fork of
[Tinycast](https://github.com/abue-ammar/tinycast), created by
[Abue Ammar](https://github.com/abue-ammar). The original author’s copyright, contributor history,
and AGPL-3.0-or-later license are preserved.

[Contact @mallenkb on X](https://x.com/mallenkb) ·
[Report a bug](https://github.com/mallenkb/tinycast/issues) ·
[Download v0.1.14](https://github.com/mallenkb/tinycast/releases/tag/v0.1.14) · [Build from source](#build-from-source) · [Documentation](docs/README.md)

## App preview

<p align="center">
  <img src="docs/screenshot.png" alt="Tinycast command palette" width="720">
</p>

## Settings in dark mode

The full Settings window, captured from Tinycast Dev, with grouped navigation, the updated icons,
and typography controls. This screenshot shows the development build of the features included in v0.1.0.

<p align="center">
  <img src="docs/settings-dark-preview.png" alt="Actual Tinycast Settings window in dark mode, showing the feature sidebar and General preferences" width="720">
</p>

## Fork highlights

- **Compact pronunciation card.** Choose native system speech or recorded audio, with one Sounds like
  guide, accent choices and slow playback. Source credits remain available in the source menu.
- **Deeper Dark mode.** Darker native palette glass and selection fills. Light mode is unchanged.
- **Rich clipboard link previews.** See a copied page’s title, site icon, and preview image without
  opening the browser, with a loading indicator while metadata is fetched.
- **Rendered SVG previews.** View copied SVG markup as an image in the clipboard preview, with an
  SVG-specific row icon and type label. Included in v0.1.0.
- **Live file search.** See matching files in the main launcher as you type when File Search and
  Show in launcher are enabled. No need to open the Search Files command first.
- **Typography choices.** Choose the default system font or Inter Variable in Settings.
- **Palette refinements.** Smoother cursor blinking, appearance-aware caret colors, and refinements
  to the search field and panel styling.
- **Redesigned feature icons.** Consistent sizing, light and dark variants, and grouped settings
  navigation. Included in v0.1.0.
- **Memory improvements.** Smaller preview and icon caches, cancellation of obsolete file searches,
  and resource cleanup when Settings closes. Included in v0.1.0.

Version 0.1.0 includes these changes. See [fork status](docs/fork.md) for distribution details.
Memory use varies with the workload; this fork does not promise to stay below 100 MB during every
operation.

## Download and install

Download the DMG from [Releases](https://github.com/mallenkb/tinycast/releases/latest).
New builds require a Mac with Apple silicon running macOS 26 or later. Open the DMG and drag Tinycast
to Applications.

This release is self-signed and is not notarized by Apple. After installing this download, remove
its quarantine attribute once, then open the app:

```sh
xattr -dr com.apple.quarantine "/Applications/Tinycast.app"
open "/Applications/Tinycast.app"
```

This fork uses the same app identity as upstream stable. Installing it replaces the original
Tinycast app and uses its existing data. Future update checks use `mallenkb/tinycast` releases. Version 0.1.1 also rejects old upstream
update caches and download URLs from other repositories.

## Features

| Area | What you can do |
| --- | --- |
| Launcher | Fuzzy app search, favorites, running-app indicators, global and per-app hotkeys |
| Files | Search filenames and optionally text inside files, with results in the launcher |
| Clipboard | Search text and images, preview links, and paste into the previous app |
| Calculator | Calculate expressions and convert units, currencies, and cryptocurrencies |
| Writing | Use the Mac’s dictionaries, searchable emoji, snippets, and Markdown notes |
| Automation | Run custom shell commands, Apple Shortcuts, quicklinks, deeplinks, and Raycast extensions |
| Mac controls | Manage windows, navigate windows, and run system actions |
| Calendar | View upcoming meetings and join them from the palette |
| Network monitor | See live speeds, active apps and daily data usage from the menu bar |
| AI and dictation | Use configurable AI providers, text Quick Actions, and dictation |
| Backup | Export settings or import a setup from Raycast |

File Search uses Tinycast’s own filename index and can optionally search text indexed by Spotlight.
It requires Full Disk Access and searches the folders configured in Settings. AI features are off by default.

## Build from source

The original project’s Homebrew casks and downloads install the upstream app. Use this repository
or its GitHub releases for this fork.

Requirements: Apple silicon, macOS 26 or later, Xcode 27 as specified in the development guide, and the local
signing identity described in [signing.md](docs/signing.md).

```sh
git clone https://github.com/mallenkb/tinycast.git
cd tinycast
./Scripts/build-and-run.sh
```

This builds **Tinycast Dev**, with its own preferences, data, and permissions, separate from an
installed Tinycast app. Grant the Dev app its own permissions and configure its shortcuts.

To package a local Release build:

```sh
./Scripts/build-dmg.sh
```

The DMG is written under `build/`. Release builds use the same `com.tinycast.app` identity as the
original stable app, so installing one replaces that app and uses its data. Use Tinycast Dev while
trying the fork alongside the original.

The current in-app updater still checks upstream releases. It is not a distribution channel for
this fork. See [fork status](docs/fork.md) before publishing or installing a Release build.

## Feedback and contributions

For this fork, use [GitHub Issues](https://github.com/mallenkb/tinycast/issues) or contact
[@mallenkb on X](https://x.com/mallenkb). Include your macOS version, build or commit, and steps to
reproduce a problem. See [CONTRIBUTING.md](CONTRIBUTING.md) for contribution guidelines and
[SECURITY.md](SECURITY.md) for private vulnerability reports.

For the original project, visit [abue-ammar/tinycast](https://github.com/abue-ammar/tinycast).
You can support its original author through the [upstream support page](https://tinycast.dev/support).

## Credits and license

Tinycast was created by [Abue Ammar](https://github.com/abue-ammar) with contributions from the
[upstream community](https://github.com/abue-ammar/tinycast/graphs/contributors).
This fork is maintained separately by [mallenkb](https://github.com/mallenkb).

The code is licensed under [AGPL-3.0-or-later](LICENSE). Inter Variable includes its own
[font license](Tinycast/Resources/Fonts/LICENSE.txt). Original notices and contributor history remain
in the repository.
