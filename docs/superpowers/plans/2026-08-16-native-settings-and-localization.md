# Native Settings + Localization Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Move Settings to SwiftUI's native `Settings` scene so it matches the author's other apps, and make the whole interface switchable between French and English.

**Architecture:** The empty `Settings { EmptyView() }` scene already declared in `MacVolumeMixerApp.swift` gains the real `SettingsView`, and the hand-built `NSWindow` in `AppDelegate` is deleted. Localization uses a String Catalog with English source keys; the chosen language is persisted and applied by overriding `AppleLanguages` and relaunching, which is what makes macOS re-resolve the localization for SwiftUI and AppKit alike.

**Tech Stack:** SwiftUI (`Settings` scene, `Form`, `TabView`), AppKit (`NSWorkspace.openApplication`), String Catalog (`.xcstrings`).

## Global Constraints

- Spec: `docs/superpowers/specs/2026-08-16-native-settings-and-localization-design.md`.
- Language options are exactly **System / Français / English**, defaulting to System.
- Everything user-visible is translated: Settings, menu bar menu, permission screen, row context menus. Out of scope: `docs/superpowers/**` and `README.md` (already bilingual).
- "Mac Volume Mixer" is a product name and is never translated, only the text around it.
- New files in `MacVolumeMixer/` are auto-discovered (`PBXFileSystemSynchronizedRootGroup`) — no project-file edit needed to add sources or resources. `knownRegions` **does** need editing.
- No test target exists (known tracked gap). Verification is `xcodebuild build` plus a manual run; the DEBUG `SIGUSR1` signal toggles the panel and `SIGUSR2` opens Settings.
- Follow existing patterns: `#if os(macOS)` guards on AppKit-only files, preferences as `@Published` + `didSet` + `defaults.set`, comments only where they explain a non-obvious *why*.

---

### Task 1: Move Settings to the native scene

**Files:**
- Modify: `MacVolumeMixer/MacVolumeMixerApp.swift`
- Modify: `MacVolumeMixer/AppDelegate.swift` (`settingsWindow` property, `openSettings()`, access level of `mixer` and `registerHotKey()`)
- Modify: `MacVolumeMixer/SettingsView.swift` (tab items, sizing)

**Interfaces:**
- Produces: `AppDelegate.mixer` and `AppDelegate.registerHotKey()` become internal (were private), consumed by the `Settings` scene.

- [ ] **Step 1: Expose what the scene needs**

In `AppDelegate.swift`, change:

```swift
    private let mixer = ProcessAudioMixer()
```
to
```swift
    let mixer = ProcessAudioMixer()
```

and:

```swift
    private func registerHotKey() {
```
to
```swift
    func registerHotKey() {
```

- [ ] **Step 2: Delete the hand-built settings window**

In `AppDelegate.swift`, delete the property:

```swift
    private var settingsWindow: NSWindow?
```

and replace the whole body of `openSettings()` with:

```swift
    @objc private func openSettings() {
        NSApp.activate(ignoringOtherApps: true)
        // Opens the SwiftUI `Settings` scene. AppKit has no public API for this;
        // this selector is how a menu bar app reaches it on macOS 13+.
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
    }
```

- [ ] **Step 3: Put the real content in the scene**

In `MacVolumeMixerApp.swift`, replace:

```swift
        Settings {
            EmptyView()
        }
```
with
```swift
        Settings {
            SettingsView(mixer: appDelegate.mixer) { appDelegate.registerHotKey() }
        }
```

- [ ] **Step 4: Match the house tab style and sizing**

In `SettingsView.swift`, replace the `body`:

```swift
    var body: some View {
        TabView {
            general.tabItem { Label("General", systemImage: "gearshape") }
            profilesTab.tabItem { Label("Profiles", systemImage: "square.stack") }
        }
        .frame(width: 420, height: 340)
    }
```
with
```swift
    var body: some View {
        TabView {
            general
                .frame(width: 420)
                .tabItem { Label("General", systemImage: "gearshape") }
            profilesTab
                .frame(width: 420)
                .tabItem { Label("Profiles", systemImage: "square.stack") }
        }
    }
```

- [ ] **Step 5: Build**

Run: `cd /Users/fab/Projects/mac-volume-mixer && xcodebuild -project MacVolumeMixer.xcodeproj -scheme MacVolumeMixer -configuration Debug build 2>&1 | tail -5`
Expected: `** BUILD SUCCEEDED **`

- [ ] **Step 6: Verify Settings actually opens (the plan's main risk)**

```bash
pkill -f "Mac Volume Mixer.app/Contents/MacOS" 2>/dev/null
APP="/Users/fab/Library/Developer/Xcode/DerivedData/MacVolumeMixer-fnofccksszntsnantlsglpfoozex/Build/Products/Debug/Mac Volume Mixer.app"
open "$APP"; sleep 3
PID=$(pgrep -f "Mac Volume Mixer.app/Contents/MacOS"); kill -USR2 "$PID"; sleep 2
osascript -e 'tell application "System Events" to tell process "Mac Volume Mixer" to get title of window 1'
screencapture -x /tmp/settings-native.png
```
Expected: a window title is returned (not an error), and `/tmp/settings-native.png` — **read the image back** — shows a settings window with a native tab strip carrying gear and stack icons.

If `showSettingsWindow:` does nothing, fall back to capturing SwiftUI's `@Environment(\.openSettings)` from the already-hosted panel view into a shared holder the delegate calls, as noted in the spec's Risks section.

- [ ] **Step 7: Commit**

```bash
cd /Users/fab/Projects/mac-volume-mixer
git add MacVolumeMixer/MacVolumeMixerApp.swift MacVolumeMixer/AppDelegate.swift MacVolumeMixer/SettingsView.swift
git commit -m "Move Settings to SwiftUI's native Settings scene"
```

---

### Task 2: Language preference and the relaunch switcher

**Files:**
- Modify: `MacVolumeMixer/Preferences.swift`
- Create: `MacVolumeMixer/LanguageSwitcher.swift`
- Modify: `MacVolumeMixer/SettingsView.swift` (General tab picker)

**Interfaces:**
- Produces: `AppLanguage` enum; `Preferences.shared.language: AppLanguage`; `LanguageSwitcher.apply(_ language: AppLanguage)`.

- [ ] **Step 1: Add the `AppLanguage` type**

In `Preferences.swift`, immediately after the `PanelEdge` enum, add:

```swift
/// Which localization the app runs in. `.system` defers to macOS.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, french, english

    var id: String { rawValue }

    /// nil means "let macOS decide".
    var localeIdentifier: String? {
        switch self {
        case .system: return nil
        case .french: return "fr"
        case .english: return "en"
        }
    }
}
```

- [ ] **Step 2: Persist it**

In `Preferences.swift`, add to the `Key` enum:

```swift
        static let language = "language"
```

Add the published property after `monochromeIconsEnabled`:

```swift

    /// Overrides the app's localization. Applying it relaunches the app, so this
    /// only stores the choice — `LanguageSwitcher` performs the switch.
    @Published var language: AppLanguage {
        didSet { defaults.set(language.rawValue, forKey: Key.language) }
    }
```

And load it at the end of `init()`:

```swift
        language = AppLanguage(rawValue: defaults.string(forKey: Key.language) ?? "") ?? .system
```

- [ ] **Step 3: Write the switcher**

Create `MacVolumeMixer/LanguageSwitcher.swift`:

```swift
//
//  MacVolumeMixer
//

#if os(macOS)
import AppKit

/// Applies a language choice by overriding `AppleLanguages` and relaunching.
///
/// macOS resolves which localization a bundle uses once, at launch, so a restart is
/// what makes a new language reach SwiftUI views and AppKit menus alike. Switching
/// in place would mean routing every string through a custom per-language bundle
/// lookup for the lifetime of the app, to save one restart on a rare action.
enum LanguageSwitcher {
    static func apply(_ language: AppLanguage) {
        let defaults = UserDefaults.standard
        if let identifier = language.localeIdentifier {
            defaults.set([identifier], forKey: "AppleLanguages")
        } else {
            defaults.removeObject(forKey: "AppleLanguages")
        }
        relaunch()
    }

    /// Starts a second instance before terminating this one, so the menu bar item
    /// does not visibly disappear and come back.
    private static func relaunch() {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL,
                                           configuration: configuration) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
#endif
```

- [ ] **Step 4: Add the picker**

In `SettingsView.swift`, in the `general` form's first `Section`, after the `Monochrome icons` toggle, add:

```swift
                Picker("Language", selection: $prefs.language) {
                    Text("System").tag(AppLanguage.system)
                    Text("Français").tag(AppLanguage.french)
                    Text("English").tag(AppLanguage.english)
                }
                .onChange(of: prefs.language) { _, newValue in
                    LanguageSwitcher.apply(newValue)
                }
```

- [ ] **Step 5: Build**

Run: `cd /Users/fab/Projects/mac-volume-mixer && xcodebuild -project MacVolumeMixer.xcodeproj -scheme MacVolumeMixer -configuration Debug build 2>&1 | tail -5`
Expected: `** BUILD SUCCEEDED **`

- [ ] **Step 6: Verify the relaunch happens exactly once**

```bash
pkill -f "Mac Volume Mixer.app/Contents/MacOS" 2>/dev/null
APP="/Users/fab/Library/Developer/Xcode/DerivedData/MacVolumeMixer-fnofccksszntsnantlsglpfoozex/Build/Products/Debug/Mac Volume Mixer.app"
open "$APP"; sleep 3
pgrep -f "Mac Volume Mixer.app/Contents/MacOS"   # note the PID
```
Then open Settings (`kill -USR2 <pid>`), pick **Français** in the Language picker by hand, and re-run `pgrep`. Expected: exactly one process, with a *different* PID than before. Wait 10s and `pgrep` again — still exactly one PID, unchanged. A PID that keeps changing means a relaunch loop; stop and fix before continuing.

Then confirm the choice stuck:
```bash
defaults read com.fabburst.MacVolumeMixer language
defaults read -g AppleLanguages
```
Expected: `french`, and `AppleLanguages` containing `fr`.

- [ ] **Step 7: Commit**

```bash
cd /Users/fab/Projects/mac-volume-mixer
git add MacVolumeMixer/Preferences.swift MacVolumeMixer/LanguageSwitcher.swift MacVolumeMixer/SettingsView.swift
git commit -m "Add a Language preference that relaunches into the chosen localization"
```

---

### Task 3: String Catalog and French translations

**Files:**
- Create: `MacVolumeMixer/Localizable.xcstrings`
- Modify: `MacVolumeMixer.xcodeproj/project.pbxproj` (`knownRegions`)
- Modify: `MacVolumeMixer/AppDelegate.swift`, `SettingsView.swift`, `Preferences.swift` (AppKit and non-`Text` strings wrapped in `String(localized:)`)

**Interfaces:**
- Consumes: `AppLanguage` / `LanguageSwitcher` from Task 2 (they are what makes the French build reachable).
- Produces: nothing new in code — SwiftUI `Text("…")` sites are unchanged; only AppKit strings gain `String(localized:)`.

- [ ] **Step 1: Register French with the project**

In `MacVolumeMixer.xcodeproj/project.pbxproj`, change:

```
			knownRegions = (
				en,
				Base,
			);
```
to
```
			knownRegions = (
				en,
				Base,
				fr,
			);
```

- [ ] **Step 2: Make AppKit strings extractable**

Plain literals passed to AppKit initialisers are never collected into a catalog. In `AppDelegate.swift`, wrap each user-visible literal in `String(localized:)` — the menu item titles (`"Show Mixer"`, `"Hide When Clicking Away"`, `"Duck During Calls"`, `"Profiles"`, `"No profiles yet"`, `"Save Current as Profile…"`, `"Settings…"`, `"Quit Mac Volume Mixer"`), the alert (`"Save Profile"`, its informative text, `"Save"`, `"Cancel"`, `"Profile name"`, `"Profile \(prefs.profiles.count + 1)"`), the update strings (`"Mac Volume Mixer, update available"`, `"Mac Volume Mixer \($0.version) is available"`, `"Update to \(update.version)…"`), and the status item's `accessibilityDescription`.

For example:

```swift
        let toggleItem = NSMenuItem(title: String(localized: "Show Mixer"), action: #selector(toggleFromMenu), keyEquivalent: "")
```

and, for an interpolated one:

```swift
                updateItem.title = String(localized: "Update to \(update.version)…")
```

Do the same in `SettingsView.swift` for `"Profile \(prefs.profiles.count + 1)"`, and in `Preferences.swift` for `PanelEdge.label`:

```swift
    var label: String { self == .left ? String(localized: "Left") : String(localized: "Right") }
```

- [ ] **Step 3: Author the catalog**

Create `MacVolumeMixer/Localizable.xcstrings` as a String Catalog with `"sourceLanguage" : "en"` and `"version" : "1.0"`. Each entry has this shape:

```json
    "Hide Finder" : {
      "localizations" : {
        "fr" : {
          "stringUnit" : { "state" : "translated", "value" : "Masquer le Finder" }
        }
      }
    }
```

Include every key below. Interpolated keys use the format specifier Swift generates (`%@` for strings, `%lld` for `Int`):

| English key | French |
|---|---|
| General | Général |
| Profiles | Profils |
| Shortcut | Raccourci |
| Slide in from | Apparaît depuis |
| Left | Gauche |
| Right | Droite |
| Hide when clicking away | Masquer au clic extérieur |
| Hide Finder | Masquer le Finder |
| Monochrome icons | Icônes monochromes |
| Language | Langue |
| System | Système |
| Duck other apps during calls | Atténuer les autres apps pendant les appels |
| Duck to | Atténuer à |
| Lowers music and other audio while Zoom, Discord, Teams or Slack are speaking. | Baisse la musique et les autres sons quand Zoom, Discord, Teams ou Slack parlent. |
| Launch at login | Ouvrir à la connexion |
| Profiles save every app's current volume so you can switch setups in one click. | Les profils enregistrent le volume actuel de chaque app pour changer de configuration en un clic. |
| Apply | Appliquer |
| Save Current | Enregistrer l'actuel |
| New profile name | Nom du nouveau profil |
| Profile %lld | Profil %lld |
| Press keys… (esc to cancel) | Appuyez sur les touches… (échap pour annuler) |
| Mac Volume Mixer can't hear your apps | Mac Volume Mixer n'entend pas vos apps |
| macOS needs permission to record system audio before Mac Volume Mixer can control each app's volume. | macOS doit autoriser l'enregistrement de l'audio du système pour que Mac Volume Mixer puisse contrôler le volume de chaque app. |
| Open Settings | Ouvrir les Réglages |
| Then quit and reopen Mac Volume Mixer. | Quittez puis rouvrez Mac Volume Mixer. |
| Nothing running | Aucune app active |
| Ducking | Atténuation |
| Mute | Couper le son |
| Unmute | Rétablir le son |
| Solo | Solo |
| Unsolo | Annuler le solo |
| Output Device | Périphérique de sortie |
| System Default | Réglage système |
| Set to 100%% | Régler à 100 %% |
| Set to 50%% | Régler à 50 %% |
| Show Mixer | Afficher le mixeur |
| Hide When Clicking Away | Masquer au clic extérieur |
| Duck During Calls | Atténuer pendant les appels |
| No profiles yet | Aucun profil |
| Save Current as Profile… | Enregistrer comme profil… |
| Settings… | Réglages… |
| Quit Mac Volume Mixer | Quitter Mac Volume Mixer |
| Save Profile | Enregistrer le profil |
| Stores the current volume of every app so you can restore it later. | Enregistre le volume actuel de chaque app pour le restaurer plus tard. |
| Save | Enregistrer |
| Cancel | Annuler |
| Profile name | Nom du profil |
| Mac Volume Mixer, update available | Mac Volume Mixer, mise à jour disponible |
| Mac Volume Mixer %@ is available | Mac Volume Mixer %@ est disponible |
| Update to %@… | Mettre à jour vers %@… |
| Changing the language relaunches Mac Volume Mixer. | Changer de langue relance Mac Volume Mixer. |

The `SOLO` badge stays untranslated (it is the same word in both languages).

- [ ] **Step 4: Add the picker's footer note**

In `SettingsView.swift`, give the section containing the Language picker a footer:

```swift
            } footer: {
                Text("Changing the language relaunches Mac Volume Mixer.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
```

- [ ] **Step 5: Build and confirm French is in the bundle**

```bash
cd /Users/fab/Projects/mac-volume-mixer
xcodebuild -project MacVolumeMixer.xcodeproj -scheme MacVolumeMixer -configuration Debug build 2>&1 | tail -5
APP="/Users/fab/Library/Developer/Xcode/DerivedData/MacVolumeMixer-fnofccksszntsnantlsglpfoozex/Build/Products/Debug/Mac Volume Mixer.app"
ls "$APP/Contents/Resources/" | grep lproj
```
Expected: `** BUILD SUCCEEDED **` and both `en.lproj` and `fr.lproj` present. A missing `fr.lproj` means Step 1 or the catalog did not take effect.

- [ ] **Step 6: Verify the app actually comes back in French**

```bash
pkill -f "Mac Volume Mixer.app/Contents/MacOS" 2>/dev/null
defaults write com.fabburst.MacVolumeMixer language -string french
defaults write -g AppleLanguages -array fr
APP="/Users/fab/Library/Developer/Xcode/DerivedData/MacVolumeMixer-fnofccksszntsnantlsglpfoozex/Build/Products/Debug/Mac Volume Mixer.app"
open "$APP"; sleep 3
PID=$(pgrep -f "Mac Volume Mixer.app/Contents/MacOS"); kill -USR2 "$PID"; sleep 2
osascript -e 'tell application "System Events" to tell process "Mac Volume Mixer" to get name of menu items of menu 1 of menu bar item 2 of menu bar 2'
```
Expected: the status menu items come back as `Afficher le mixeur`, `Masquer au clic extérieur`, `Atténuer pendant les appels`, … If they are still English, the catalog keys do not match the source strings — compare them exactly, including the trailing `…` characters.

Restore afterwards: `defaults delete -g AppleLanguages; defaults write com.fabburst.MacVolumeMixer language -string system`

- [ ] **Step 7: Commit**

```bash
cd /Users/fab/Projects/mac-volume-mixer
git add MacVolumeMixer/Localizable.xcstrings MacVolumeMixer.xcodeproj/project.pbxproj MacVolumeMixer/AppDelegate.swift MacVolumeMixer/SettingsView.swift MacVolumeMixer/Preferences.swift
git commit -m "Localize the interface into French via a String Catalog"
```

---

### Task 4: Write the roadmap

**Files:**
- Create: `docs/ROADMAP.md`

**Interfaces:** none — documentation only.

- [ ] **Step 1: Write the file**

Create `docs/ROADMAP.md` recording, in order: the completed rebrand; this settings + localization pass; then the three agreed features — multi-Mac sync of profiles and settings, per-app mute/solo hotkeys, and usage stats — each with a one-line statement of the open design question that must be brainstormed before it can be planned. Add a "Known gaps" section covering the absent test target and CI, and `MixerLog` compiling away outside DEBUG so user-reported bugs arrive with no diagnostics.

- [ ] **Step 2: Commit and push everything**

```bash
cd /Users/fab/Projects/mac-volume-mixer
git add docs/ROADMAP.md
git commit -m "Add the project roadmap"
git push origin main
```

---

## Self-Review

**Spec coverage:** native `Settings` scene → Task 1; language choice System/FR/EN → Task 2; everything translated → Task 3; relaunch mechanism → Task 2 Step 3; `knownRegions` → Task 3 Step 1; roadmap → Task 4. The spec's two Risks are both covered by explicit verification steps (Task 1 Step 6 for the selector, Task 2 Step 6 for the relaunch-loop check).

**Placeholder scan:** none — every step carries the literal code or the literal translation table.

**Type consistency:** `AppLanguage` (Task 2 Step 1) is used unchanged by `Preferences.language` (Step 2), `LanguageSwitcher.apply(_:)` (Step 3) and the picker tags (Step 4). `AppDelegate.mixer` / `registerHotKey()` are made internal in Task 1 Step 1 and consumed in Step 3 with matching names.
