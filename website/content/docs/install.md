---
title: Install
description: Homebrew, release channels, updates, and the extra step a direct download needs.
---

Tinycast needs **macOS 26 or later** on a Mac with Apple silicon.

## Homebrew

Homebrew is the easiest way to install Tinycast. It clears the macOS quarantine flag for you, so the
app opens without a warning.

```bash
brew trust --tap abue-ammar/tinycast
brew install --cask abue-ammar/tinycast/tinycast
```

You only run `brew trust` once. Homebrew won't install from a third-party tap until you trust it.

### Channels

Each channel is a **separate app** with its own settings, permissions and login item. They can run
side by side, so you can keep the stable version and try a beta at the same time.

| Channel | Cask                 | App                 |
| ------- | -------------------- | ------------------- |
| Stable  | `tinycast`           | `Tinycast.app`      |
| Beta    | `tinycast@beta`      | `Tinycast Beta.app` |

```bash
brew install --cask abue-ammar/tinycast/tinycast@beta
```

The beta doesn't share settings with the stable version. To move your setup over, use
[Backup](/docs/reference/backup).

## Downloading directly

Builds are also on the [Releases page](https://github.com/abue-ammar/tinycast/releases).

Tinycast is **self-signed** because it doesn't have a paid Apple Developer ID yet. As a result, macOS
quarantines a copy you download yourself and won't open it. After you drag the app to Applications,
clear the flag once:

```bash
xattr -dr com.apple.quarantine "/Applications/Tinycast.app"
```

You **don't** need this step if you installed with Homebrew.

## Updating

Tinycast updates itself. Once a day it checks for a new release on its own channel. When there is
one, a window shows what changed, and one click downloads it, installs it and relaunches the app. You
can also check at any time with **Check for Updates** in the launcher, the menu bar or
**Settings → About**.

Because the app manages its own updates, `brew upgrade` skips Tinycast. This is expected. See
[Updates](/docs/reference/updates) for details.

Every release is signed with the same certificate, so your Accessibility permission keeps working
after an update.

## Uninstalling

```bash
brew uninstall --cask abue-ammar/tinycast/tinycast
```

To remove the files Tinycast created, delete its Application Support and Caches folders:

```bash
rm -rf ~/Library/Application\ Support/com.tinycast.app
rm -rf ~/Library/Caches/com.tinycast.app
```

The Application Support folder holds your snippets, notes, quicklinks, clipboard history and AI
chats, so copy out anything you want to keep first. The beta uses `com.tinycast.app.beta` instead.

API keys you saved for AI providers or MCP servers, and extension sign-ins, are stored in your login
Keychain. Remove them in Keychain Access if you want them gone too.

To remove a _different_ app and the files it left behind, use Tinycast's
[built-in uninstaller](/docs/launcher/uninstall).
