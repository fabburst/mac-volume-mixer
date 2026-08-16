# Native Settings Window + French/English Localization — Design

## Purpose

Two user-facing gaps, plus one housekeeping item:

1. The Settings window does not look like the user's other macOS apps. Theirs
   use SwiftUI's native `Settings` scene; this one hand-builds an `NSWindow`,
   which loses the standard settings chrome (toolbar tab strip, remembered
   position, system-managed title).
2. The app is English-only, with every string a hardcoded Swift literal. The
   user wants to switch between French and English from inside the app.
3. The roadmap agreed earlier in the session was never written down.

## Current State

- `MacVolumeMixerApp.swift` declares `Settings { EmptyView() }` — the scene
  exists but is empty.
- `AppDelegate.openSettings()` builds an `NSWindow` by hand, holds it in
  `settingsWindow`, and calls `NSApp.activate` + `makeKeyAndOrderFront`.
- `AppDelegate.mixer` and `AppDelegate.registerHotKey()` are `private`.
- `SettingsView` is a `TabView` with two text-only tabs ("General",
  "Profiles"), `.formStyle(.grouped)`, sized `.frame(width: 420, height: 340)`.
- `project.pbxproj`: `knownRegions = (en, Base)`;
  `LOCALIZATION_PREFERS_STRING_CATALOGS = YES` and `SWIFT_EMIT_LOC_STRINGS = YES`
  are already set, so the project is ready for a String Catalog.
- No `Localizable.xcstrings` exists.

## House Style Reference

Taken from the user's other apps in `~/Projects`:

- `MacTorr/MacTorr/MacTorrApp.swift`: `Settings { TabView { … } }` where each
  tab is `.tabItem { Label("Général", systemImage: "gearshape") } ` — SF Symbol
  plus title.
- `MacTorr/MacTorr/Views/SettingsView.swift`: `Form { Section(…) }` with
  `.frame(width: 420)` (width only, height left to the content).
- `meet-app/meet-app/MeetApp.swift`: also `Settings { … }`.

## Decisions Made During Brainstorming

1. **Native `Settings` scene**, not a restyled hand-built window — that is what
   makes it match the other apps structurally, not just visually.
2. **Language choice is System / Français / English**, defaulting to System
   (follow macOS).
3. **Everything is translated**: Settings, menu bar menu, permission screen,
   row context menus.
4. **Language switching uses `AppleLanguages` + an app relaunch**, not live
   in-place switching. Rationale: the alternative (resolving each string
   through a per-language `.lproj` bundle at render time) would route all ~40
   string sites through a custom helper permanently, to save a ~1s relaunch on
   an action users perform rarely. `String(localized:locale:)` was rejected as
   the live-switching mechanism because its `locale:` argument drives
   formatting, not which bundle localization is selected, so it would not
   reliably force a language.

## Component Design

### `MacVolumeMixerApp.swift` — the Settings scene

```swift
Settings {
    SettingsView(mixer: appDelegate.mixer) { appDelegate.registerHotKey() }
}
```

`mixer` and `registerHotKey()` change from `private` to internal so the scene
can reach them through the `@NSApplicationDelegateAdaptor` instance. No new
ownership or singleton is introduced — the delegate stays the owner.

### `AppDelegate.swift` — opening and deleting the manual window

- Delete the `settingsWindow` property and the body of `openSettings()` that
  constructs the window.
- `openSettings()` becomes:

```swift
@objc private func openSettings() {
    NSApp.activate(ignoringOtherApps: true)
    NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
}
```

  This is the standard way to open the `Settings` scene from AppKit on
  macOS 13+ (the selector was `showPreferencesWindow:` on macOS ≤ 12; this app
  requires macOS 26, so only the newer name matters). The DEBUG `SIGUSR2`
  handler keeps calling `openSettings()` and so keeps working.
- The window title is dropped: the `Settings` scene titles itself.

### `SettingsView.swift` — tabs and sizing

- Tabs gain SF Symbols: `Label("General", systemImage: "gearshape")` and
  `Label("Profiles", systemImage: "square.stack")`.
- The outer `.frame(width: 420, height: 340)` on the `TabView` is removed; each
  tab's content carries `.frame(width: 420)` instead, letting the settings
  window size itself to its content the way MacTorr's does.
- A new "Language" picker is added to the General tab, bound to the new
  preference, with a footer explaining that changing it relaunches the app.

### `Preferences.swift` — the language preference

```swift
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, french, english
    var id: String { rawValue }
    /// nil means "let macOS decide".
    var localeIdentifier: String? { … }   // nil / "fr" / "en"
}
```

Stored under `Key.language = "language"`, default `.system`, following the same
`@Published` + `didSet` + `defaults.set` pattern as every other preference.

### `LanguageSwitcher.swift` (new) — applying the choice

One small file with a single responsibility: turn a chosen `AppLanguage` into a
persisted `AppleLanguages` override and relaunch the app.

```swift
enum LanguageSwitcher {
    static func apply(_ language: AppLanguage)   // writes AppleLanguages, then relaunches
}
```

- `.system` removes the `AppleLanguages` key so macOS resumes deciding.
- `.french` / `.english` set `["fr"]` / `["en"]`.
- Relaunch: `NSWorkspace.shared.openApplication(at:configuration:)` with
  `createsNewApplicationInstance = true`, terminating the current instance in
  the completion handler so the new one is already starting before this one
  exits.

### `Localizable.xcstrings` (new) — the String Catalog

- English is the source language; French is the added translation.
- Keys are the English source strings themselves, so existing call sites like
  `Text("Hide Finder")` keep working untouched and simply gain a translation.
- AppKit menu titles switch from bare literals to `String(localized:)` so the
  catalog picks them up (`String(localized:)` is what makes a string
  extractable; a plain `String` literal in an `NSMenuItem(title:)` is not).
- `fr` is added to `knownRegions` in `project.pbxproj`, otherwise the French
  localization is not built into the bundle.
- The catalog lives in `MacVolumeMixer/`, which is a
  `PBXFileSystemSynchronizedRootGroup`, so it is picked up without editing the
  project file's file list.

### Strings in scope

Every user-visible string in `ContentView.swift` (permission screen, empty
state, ducking banner, row context menu), `SettingsView.swift` (all labels,
section footers, buttons), and `AppDelegate.swift` (status item menu titles,
the "Save Profile" alert, accessibility descriptions and tooltips).

Explicitly out of scope: `docs/superpowers/**` (historical working documents)
and `README.md` (already bilingual by hand).

### `docs/ROADMAP.md` (new)

Sequences the work agreed during the session: rebrand (done), this
settings + localization pass, then the three remaining features — multi-Mac
sync of profiles/settings, per-app mute/solo hotkeys, usage stats. Records the
known backlog too: no test target and no CI, and `MixerLog` compiling away
entirely outside DEBUG so user-reported bugs arrive with no diagnostics.

## Risks

- **`showSettingsWindow:` is an undocumented selector.** If it fails to open
  the window on this macOS version, the fallback is to capture SwiftUI's
  `@Environment(\.openSettings)` action from the already-hosted panel view into
  a shared holder the delegate can call. This must be verified by actually
  opening Settings from the menu bar during implementation, not assumed.
- **A relaunch loop** would be the damaging failure mode if the relaunch ran on
  every launch rather than only on an explicit change. `LanguageSwitcher.apply`
  is therefore called only from the picker's `onChange`, never from `init`.

## Testing

The project has no test target — a known, separately tracked gap that this
change does not address. Verification is:

1. `xcodebuild -project MacVolumeMixer.xcodeproj -scheme MacVolumeMixer -configuration Debug build` succeeds.
2. Settings opens from the menu bar item and shows the native settings chrome
   with two SF Symbol tabs.
3. Switching Language to Français relaunches the app, and the menu bar menu and
   Settings both come back in French.
4. Switching back to System restores the macOS-chosen language.
