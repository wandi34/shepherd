# Shepherd – Default App Manager for macOS

A lightweight, easy-to-use macOS app to configure which applications open which file types, organised in
file groups (e.g. Images, Video, Source code) with optional per-extension overrides. Shows the current
configuration and re-applies it at login.

## Licensing

- **duti** is public domain (Homebrew: `LicenseRef-Homebrew-public-domain`) – it may be called, bundled or
  embedded without obligations. A credit in About/Acknowledgements is still a nice touch.
- Calling a CLI tool as a separate process does not link it into our code, so it would not impose its license on us.
- **Decision:** use native Apple APIs (`NSWorkspace`) instead of depending on duti. Support duti's file format
  for import/export as a compatibility feature.
- The project's own license is freely selectable. Default suggestion: **MIT**. Alternatives: GPL-3.0 (keep forks
  open) or proprietary (if sold).

## Tech stack

| Area | Choice |
|---|---|
| Language/UI | Swift 6 + SwiftUI, minimum macOS 13 (required for `SMAppService`) |
| Type system | `UniformTypeIdentifiers` (`UTType`) |
| Reading/writing defaults | `NSWorkspace`: `urlForApplication(toOpen:)`, `urlsForApplications(toOpen:)`, `setDefaultApplication(at:toOpen:)`, `setDefaultApplication(at:toOpenURLsWithScheme:)` |
| Autostart | `SMAppService.mainApp` (login item) |
| Persistence | JSON in `~/Library/Application Support/Shepherd/` |
| Distribution | Developer ID signed and notarized, DMG plus Homebrew Cask. Not the Mac App Store, because the sandbox may block changing system-wide defaults. |

## Data model

```swift
struct FileGroup: Codable, Identifiable {   // e.g. "Images", "Source code", "Video"
    var id: UUID
    var name: String
    var icon: String            // SF Symbol name
    var utis: [String]          // "public.image" (conformance), "public.jpeg", …
    var extensions: [String]    // fallback: "md", "toml", …
    var assignedApp: String?    // bundle id, e.g. "com.apple.Preview"
}

struct Override: Codable {      // finer-grained, per extension
    var ext: String
    var appBundleID: String
}

struct Profile: Codable {
    var groups: [FileGroup]
    var overrides: [Override]
    var schemes: [String: String]   // URL schemes: "http", "mailto", … → bundle id
}
```

**Resolution rule:** an extension override beats a group assignment. When a group lists a parent UTI
(e.g. `public.image`), every type that conforms to it is covered.

## Features

### MVP
1. **Current status view.** A table of extension/UTI → current default app (icon and name) → status
   (✅ matches config / ⚠️ differs / — not configured). The data comes from `urlForApplication(toOpen:)`.
2. **Groups.** Predefined groups (Images, Audio, Video, Text/Code, Documents, Archives, Web/URL schemes).
   The user can create, edit and delete their own.
3. **App picker.** For each group or extension, list only the apps that can open that type
   (`urlsForApplications(toOpen:)`), plus an "Other…" option that opens an NSOpenPanel.
4. **Fine-grained overrides.** Expand a group to see its individual extensions and set a different app per extension.
5. **Apply with preview.** Show a diff sheet (current → new) before applying.
6. **Enforce at login.** The login item starts headless, compares the actual defaults with the config,
   re-applies any differences, and quits.
7. **Import/export.** JSON profiles and the duti format (`bundleid uti role` / `bundleid .ext all`).

### Later (v1.x)
- Menu-bar mode with an indicator when the actual defaults differ from the config.
- Watch for changes while running (poll or FSEvents on `~/Library/Preferences/com.apple.LaunchServices/`)
  and offer to restore defaults when an app takes them over.
- A CLI (`shepherd apply profile.json`, `shepherd status`) for dotfiles setups.
- "Reset to system default" per group or extension.

## Known pitfalls

- **Browser and mail (`http`/`https`/`mailto`):** macOS shows a confirmation dialog for these, so they can't
  be set silently. Handle this in the UI and skip it during login enforcement, or ask once only.
- **Dynamic UTIs (`dyn.…`):** extensions with no registered type get dynamic UTIs. Use
  `UTType(filenameExtension:)` and test edge cases.
- **Delays:** Finder may cache the old default for a while, so document this and possibly offer to relaunch Finder.
- **Uninstalled apps:** a configured app may be removed. Detect this, mark it in the UI and skip it on apply.
- **No root needed:** defaults are per user, so applying them at login works without root.

## Project structure

```
Shepherd/
  App/            ShepherdApp.swift, LoginItem.swift, HeadlessApplyMode.swift
  Core/           LaunchServicesClient.swift   (protocol + NSWorkspace implementation, mockable)
                  ConfigStore.swift            (load/save profile JSON)
                  Resolver.swift               (group → UTIs/extensions → effective assignment)
                  DutiFormat.swift             (import/export)
  UI/             StatusView, GroupsView, GroupDetailView, AppPicker, DiffSheet, SettingsView
  Resources/      DefaultGroups.json
Tests/            ResolverTests, DutiFormatTests, ConfigStoreTests
```

## Milestones

1. **Spike (1–2 days):** a Swift CLI prototype that reads and sets defaults for a few types and a URL scheme,
   to verify the API behaviour on the current macOS (dialogs, dynamic UTIs, delays).
2. **Core:** the model, Resolver and ConfigStore, plus unit tests (LaunchServices mocked).
3. **UI:** the status view, then the group editor, then the app picker and overrides.
4. **Apply:** the diff preview and apply flow, with error reporting per item.
5. **Login enforcement:** `SMAppService` registration, headless re-apply and a settings toggle.
6. **Import/export:** the duti format and JSON profiles.
7. **Release:** app icon, signing, notarization, DMG, Homebrew Cask, README, LICENSE.

## Implementation status (2026-11-12)

Milestones 1–6 are done, including the v1.x items (menu bar, change watching, CLI). Only milestone 7 (Release) is open.
Build with `make run`; see README.md.

Deviations from the plan, and findings:
- **Login enforcement uses a plain LaunchAgent** (`~/Library/LaunchAgents/dev.shepherd.apply.plist`) instead of
  `SMAppService`, so it also works for unsigned local builds. Switch to `SMAppService.agent` once the app is signed.
- **Group items:** `utis` and `extensions` are a single `items` list in duti notation (`.ext` or UTI).
  Groups list concrete types; there is no automatic expansion of UTI conformance, because macOS has no API to list every type.
- **Confirmation dialogs are not limited to the browser:** on macOS 27, replacing an existing *file-type* default
  also made macOS ask for confirmation. Declining makes the API fail ("The file couldn't be opened"), which Shepherd
  reports as a failed change. Consequence: login enforcement and auto-restore may show one dialog per changed type.
- **"Reset to system default"** was not built: there is no public API to remove a default.
  Removing an item only stops managing it.
- **SwiftUI pitfall:** the `App` body must not observe `AppModel`. Doing so re-evaluated every scene on each change
  and overflowed the stack. Only a small `MenuBarState` is observed there.
- **No `@EnvironmentObject`:** SwiftUI re-renders `Table`/`List` rows that are being removed without their
  environment object, which crashed the app after applying (or when switching the status filter). Views use
  `AppModel.shared` directly; app names and icons come from `AppCatalog.shared`.

## Open decisions

- Final project license (MIT suggested).
- Whether to keep an optional duti backend (e.g. for users who already maintain `.duti` files) or rely on import/export only.
- Whether menu-bar mode is part of v1.0 or comes later.
