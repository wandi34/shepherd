# Shepherd

A lightweight macOS app for choosing which applications open which files. You can set this
for a whole group (Images, Video, Source Code, …) or per file extension, and for URL schemes
such as `mailto:`. Shepherd shows what is in effect right now, restores your choices when
another app takes them over, and can re-apply them at every login.

Shepherd uses the native `NSWorkspace` API. It does not need [duti](https://github.com/moretension/duti),
but it reads and writes duti's settings format.

## Requirements

- macOS 13 or later
- Xcode command-line tools / Swift 6 (for building)

## Build & run

```sh
make run        # builds build/Shepherd.app (release) and opens it
make install    # copies the app to ~/Applications
make cli        # links /usr/local/bin/shepherd → the installed app's binary
make test       # unit tests
```

`scripts/build-app.sh [debug|release]` builds the app bundle and signs it ad hoc. It is meant for
local use: there is no Developer ID signing or notarization yet.

## Using the app

- **Status:** every configured type, with its current and configured app and a state
  (Matches / Differs / App missing / Unknown type). You can filter and search.
- **Groups:** choose "Open with" for the whole group. The picker ranks apps by how many of the
  group's types they can open (e.g. `12/15`). Each row in a group can override the app for that
  one extension. Add types as `.ext` or as a UTI (`public.jpeg`).
- **Overrides:** per-type assignments. They win over groups, and can cover types that are in no group.
- **URL Schemes:** `http`/`https` are kept in sync. macOS asks before changing the browser.
- **Apply (⌘↩):** review the changes before applying them. Browser schemes are unchecked by default.
- **Menu bar icon:** shows ✓ or ⚠ and offers "Restore Now". With the icon on, Shepherd keeps running when the window is closed.
- **Settings (⌘,):** re-apply at login, watch for changes, restore automatically, import/export, and restore the default groups.

## Command line

The app binary is also the CLI:

```sh
shepherd status [--all] [--json]
shepherd apply [--dry-run] [--include-browsers]
shepherd import my.duti          # duti lines become overrides
shepherd import profile.json     # replaces the configuration
shepherd export [--json] [-o file]
shepherd login enable|disable|status
```

## How it works

| Piece | Where |
|---|---|
| Configuration | `~/Library/Application Support/Shepherd/profile.json` + `settings.json` (`$SHEPHERD_CONFIG_DIR` overrides the folder) |
| Login enforcement | `~/Library/LaunchAgents/dev.shepherd.apply.plist` runs `Shepherd apply --headless` at login |
| Login log | `~/Library/Logs/Shepherd/login-apply.log` |
| Change detection | Watches `~/Library/Preferences/com.apple.LaunchServices/`, plus a 60 s poll |

Resolution rules: an override beats a group, and a group with an app beats one without.
Types that share a UTI (`.jpg`/`.jpeg` → `public.jpeg`) can only have one app. Shepherd warns
about such conflicts.

## Limitations

- macOS has no public API to *remove* a default. Removing an item from Shepherd stops managing
  it, but the last applied app stays in effect.
- **Confirmation dialogs:** on current macOS versions, replacing an existing default can make macOS
  ask the user to confirm. That always happens for the browser (`http`/`https`), and has been seen for
  file types as well. Declining keeps the old app, and Shepherd reports the change as failed.
  Login enforcement and auto-restore may therefore show one dialog per changed type.
- An app can only become the default for types it declares in its Info.plist. Otherwise macOS
  refuses, and Shepherd reports the error.
- Finder may show the old default for a moment. Use *Defaults → Relaunch Finder* if needed.

## Project layout

```
Sources/ShepherdCore/   model, resolver, LaunchServices client, status/apply, duti format, CLI, login agent
Sources/Shepherd/       SwiftUI app (window, menu bar, settings) + entry point that dispatches to the CLI
Tests/ShepherdCoreTests/
scripts/build-app.sh    wraps the SwiftPM binary into Shepherd.app
```

## License

Not chosen yet (MIT suggested, see PLAN.md). duti, whose file format is supported, is in the public domain.
