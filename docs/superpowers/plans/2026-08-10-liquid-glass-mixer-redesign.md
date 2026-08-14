# Liquid Glass Mixer Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the mixer panel's custom black/colored-capsule look with a native-feeling design: a real `NSGlassEffectView` glass background and thin monochrome slider tracks matching the system volume HUD, plus a new "monochrome icons" preference.

**Architecture:** A new `GlassEffectView` (`NSViewRepresentable` wrapping AppKit's `NSGlassEffectView`) becomes the panel's background. `VolumeRow` is rebuilt around a small `VolumeTrack` subview (a thin native-style slider, the only draggable region) instead of the current full-row drag capsule. A new `Preferences.monochromeIconsEnabled` flag, wired into `VolumeRow`'s icon rendering and a `SettingsView` toggle, lets the user force icons to a white silhouette.

**Tech Stack:** Swift 5, SwiftUI, AppKit (`NSGlassEffectView`, macOS 26.0+), the project's existing `Preferences`/`UserDefaults` pattern.

## Global Constraints

- Deployment target: macOS 26.0 minimum (raised from 14.4) — both Debug and Release configs of the `Fader` target.
- No test target exists in this project (confirmed, separately tracked gap). Verification per task is `xcodebuild build` success plus a manual visual check via the app's existing DEBUG `SIGUSR1` toggle-panel signal handler (`AppDelegate.swift`), not fabricated unit tests.
- This project uses Xcode's file-system-synchronized group (`PBXFileSystemSynchronizedRootGroup` in `Fader.xcodeproj/project.pbxproj`) — any `.swift` file placed inside `Fader/` is auto-discovered and compiled. **No manual `project.pbxproj` editing is needed to add new source files.**
- Follow the codebase's existing patterns exactly: `#if os(macOS)` guards on AppKit-only code, `Preferences.shared` accessed directly (not injected) the same way `SettingsView` already does, doc comments only where they explain a non-obvious *why*.
- Spec: `docs/superpowers/specs/2026-08-10-liquid-glass-mixer-redesign-design.md`.

---

### Task 1: Raise the deployment target to macOS 26.0

**Files:**
- Modify: `Fader.xcodeproj/project.pbxproj:257`, `Fader.xcodeproj/project.pbxproj:288`

**Interfaces:**
- Produces: a project that can call macOS 26.0+-only APIs (`NSGlassEffectView`) unconditionally in later tasks, with no `#available` checks needed.

- [ ] **Step 1: Change both `MACOSX_DEPLOYMENT_TARGET` lines**

Both the Debug config (line 257) and Release config (line 288) currently read:

```
				MACOSX_DEPLOYMENT_TARGET = 14.4;
```

Change both occurrences to:

```
				MACOSX_DEPLOYMENT_TARGET = 26.0;
```

- [ ] **Step 2: Verify the build picks up the new target**

Run: `cd /Users/fab/Projects/mac-volume-mixer && xcodebuild -project Fader.xcodeproj -scheme Fader -configuration Debug build 2>&1 | tail -20`
Expected: `** BUILD SUCCEEDED **` (nothing in the code depends on macOS 26 APIs yet, so this just confirms the target bump alone doesn't break anything).

- [ ] **Step 3: Commit**

```bash
cd /Users/fab/Projects/mac-volume-mixer
git add Fader.xcodeproj/project.pbxproj
git commit -m "Raise deployment target to macOS 26.0 for NSGlassEffectView"
```

---

### Task 2: Add the `GlassEffectView` AppKit bridge

**Files:**
- Create: `Fader/GlassEffectView.swift`

**Interfaces:**
- Consumes: nothing from other tasks.
- Produces: `struct GlassEffectView: NSViewRepresentable` with `init(cornerRadius: CGFloat = 0, style: NSGlassEffectView.Style = .regular)` (via SwiftUI's implicit memberwise init on the two `var` properties) — used by Task 3 as `.background(GlassEffectView(cornerRadius: 24))`.

- [ ] **Step 1: Write the file**

```swift
//
//  GlassEffectView.swift
//  Fader
//

#if os(macOS)
import SwiftUI
import AppKit

/// Bridges AppKit's real system glass material into SwiftUI. Used as the mixer panel's
/// `.background()` so it reads as an actual macOS surface instead of a painted rectangle.
struct GlassEffectView: NSViewRepresentable {
    var cornerRadius: CGFloat = 0
    var style: NSGlassEffectView.Style = .regular

    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.cornerRadius = cornerRadius
        view.style = style
        return view
    }

    func updateNSView(_ nsView: NSGlassEffectView, context: Context) {
        nsView.cornerRadius = cornerRadius
        nsView.style = style
    }
}
#endif
```

- [ ] **Step 2: Verify it compiles**

Run: `cd /Users/fab/Projects/mac-volume-mixer && xcodebuild -project Fader.xcodeproj -scheme Fader -configuration Debug build 2>&1 | tail -20`
Expected: `** BUILD SUCCEEDED **`. (The file compiles but nothing references `GlassEffectView` yet, so this only proves it type-checks in isolation — the file-system-synchronized group means no project-file edit is needed for Xcode to pick it up.)

- [ ] **Step 3: Commit**

```bash
cd /Users/fab/Projects/mac-volume-mixer
git add Fader/GlassEffectView.swift
git commit -m "Add GlassEffectView, an NSViewRepresentable wrapper around NSGlassEffectView"
```

---

### Task 3: Use the glass background for the mixer panel

**Files:**
- Modify: `Fader/ContentView.swift:44-47`

**Interfaces:**
- Consumes: `GlassEffectView` (Task 2).
- Produces: no new symbols — this changes the `island` view's background only.

- [ ] **Step 1: Replace the black background with the glass background**

In `ContentView.swift`, the `island` computed property currently ends with:

```swift
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(alignment: .top) { duckingBanner }
```

Change the `.background(...)` line to:

```swift
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            #if os(macOS)
            GlassEffectView(cornerRadius: 24)
            #else
            Color.black
            #endif
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(alignment: .top) { duckingBanner }
```

- [ ] **Step 2: Build and visually verify the glass panel**

Run: `cd /Users/fab/Projects/mac-volume-mixer && xcodebuild -project Fader.xcodeproj -scheme Fader -configuration Debug build 2>&1 | tail -20`
Expected: `** BUILD SUCCEEDED **`.

Then launch and show the panel:
```bash
APP=$(find /Users/fab/Library/Developer/Xcode/DerivedData -maxdepth 2 -iname "Fader-*" -type d | head -1)/Build/Products/Debug/Fader.app
pkill -f "Fader.app/Contents/MacOS/Fader" 2>/dev/null
open "$APP"
sleep 2
PID=$(pgrep -f "Fader.app/Contents/MacOS/Fader")
kill -USR1 "$PID"
sleep 1
screencapture -x /tmp/glass-panel-check.png
```
Expected: `/tmp/glass-panel-check.png` shows the panel with a translucent, blurred-desktop-behind-it glass background instead of solid black (read the image back to confirm — don't just trust the command succeeded).

- [ ] **Step 3: Commit**

```bash
cd /Users/fab/Projects/mac-volume-mixer
git add Fader/ContentView.swift
git commit -m "Use the real glass material for the mixer panel background"
```

---

### Task 4: Add the monochrome-icons preference

**Files:**
- Modify: `Fader/Preferences.swift:42-52` (the `Key` enum), `Fader/Preferences.swift:87-90` (the `hideFinderEnabled` published property), `Fader/Preferences.swift:107` (init default loading)
- Modify: `Fader/SettingsView.swift:51-52` (the General tab's display toggles)

**Interfaces:**
- Produces: `Preferences.shared.monochromeIconsEnabled: Bool` (published, `UserDefaults`-backed, default `false`) — consumed by Task 5's `VolumeRow`.

- [ ] **Step 1: Add the storage key**

In `Preferences.swift`, the `Key` enum currently ends with:

```swift
        static let hideFinder = "hideFinder"
    }
```

Change it to:

```swift
        static let hideFinder = "hideFinder"
        static let monochromeIcons = "monochromeIcons"
    }
```

- [ ] **Step 2: Add the published property**

Immediately after this block in `Preferences.swift`:

```swift
    /// Finder is always running, so it always shows up in the mixer unless hidden.
    @Published var hideFinderEnabled: Bool {
        didSet { defaults.set(hideFinderEnabled, forKey: Key.hideFinder) }
    }
```

Add:

```swift

    /// Renders every app icon as a plain white silhouette instead of its real colors,
    /// for users who want the whole panel colorless like the system volume HUD.
    @Published var monochromeIconsEnabled: Bool {
        didSet { defaults.set(monochromeIconsEnabled, forKey: Key.monochromeIcons) }
    }
```

- [ ] **Step 3: Load the default in `init()`**

In `Preferences.swift`, `init()` currently ends with:

```swift
        hideFinderEnabled = defaults.object(forKey: Key.hideFinder) as? Bool ?? false
    }
```

Change it to:

```swift
        hideFinderEnabled = defaults.object(forKey: Key.hideFinder) as? Bool ?? false
        monochromeIconsEnabled = defaults.object(forKey: Key.monochromeIcons) as? Bool ?? false
    }
```

- [ ] **Step 4: Add the Settings toggle**

In `SettingsView.swift`, the General tab's first `Section` currently includes:

```swift
                Toggle("Hide when clicking away", isOn: $prefs.hideOnClickAway)
                Toggle("Hide Finder", isOn: $prefs.hideFinderEnabled)
```

Change it to:

```swift
                Toggle("Hide when clicking away", isOn: $prefs.hideOnClickAway)
                Toggle("Hide Finder", isOn: $prefs.hideFinderEnabled)
                Toggle("Monochrome icons", isOn: $prefs.monochromeIconsEnabled)
```

- [ ] **Step 5: Build and verify the toggle persists**

Run: `cd /Users/fab/Projects/mac-volume-mixer && xcodebuild -project Fader.xcodeproj -scheme Fader -configuration Debug build 2>&1 | tail -20`
Expected: `** BUILD SUCCEEDED **`.

Then launch, open Settings (DEBUG `SIGUSR2` opens Settings directly), and confirm the new toggle is present:
```bash
APP=$(find /Users/fab/Library/Developer/Xcode/DerivedData -maxdepth 2 -iname "Fader-*" -type d | head -1)/Build/Products/Debug/Fader.app
pkill -f "Fader.app/Contents/MacOS/Fader" 2>/dev/null
open "$APP"
sleep 2
PID=$(pgrep -f "Fader.app/Contents/MacOS/Fader")
kill -USR2 "$PID"
sleep 1
screencapture -x /tmp/settings-toggle-check.png
```
Expected: `/tmp/settings-toggle-check.png` shows a "Monochrome icons" toggle in the General tab, below "Hide Finder" (read the image back to confirm).

- [ ] **Step 6: Commit**

```bash
cd /Users/fab/Projects/mac-volume-mixer
git add Fader/Preferences.swift Fader/SettingsView.swift
git commit -m "Add a monochrome-icons preference"
```

---

### Task 5: Rebuild VolumeRow around a thin native-style track

**Files:**
- Modify: `Fader/ContentView.swift:128-304` (the entire `VolumeRow` struct, replaced in full)

**Interfaces:**
- Consumes: `Preferences.shared.monochromeIconsEnabled` (Task 4).
- Produces: no new public symbols — `VolumeRow`'s public interface (`app: AudioApp`, `mixer: ProcessAudioMixer`, `volume: Binding<Double>`) is unchanged, so `ContentView`'s `ForEach(mixer.apps) { app in VolumeRow(app: app, mixer: mixer, volume: mixer.volumeBinding(for: app)) }` call site does not need to change.

- [ ] **Step 1: Replace the entire `VolumeRow` struct**

Replace everything from the doc comment above `struct VolumeRow: View {` (`ContentView.swift:128`) through the closing brace of `contextMenu` (`ContentView.swift:304`, the line right before `#Preview`) with:

```swift
/// A compact row: app icon, name, and a thin native-style slider track — the only
/// draggable region, matching the hit area of a real system slider instead of the whole
/// row. Works whether or not the app is currently making sound — the value is remembered
/// and applied the moment that app starts playing.
struct VolumeRow: View {
    let app: AudioApp
    @ObservedObject var mixer: ProcessAudioMixer
    @Binding var volume: Double

    @ObservedObject private var prefs = Preferences.shared
    @State private var isHovering = false

    private var isSoloed: Bool { mixer.soloedBundleID == app.bundleID }
    private var isSilenced: Bool {
        app.isMuted || (mixer.soloedBundleID != nil && !isSoloed)
    }

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 12) {
                Button {
                    mixer.toggleMute(app)
                } label: {
                    icon
                }
                .buttonStyle(.plain)
                .help(app.isMuted ? "Unmute" : "Mute")

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(app.name)
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(app.isActive ? 0.95 : 0.55))
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if isSoloed {
                            Text("SOLO")
                                .font(.system(size: 8, weight: .bold, design: .rounded))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(.white.opacity(0.9)))
                        }
                    }

                    VolumeTrack(volume: $volume, isSilenced: isSilenced)
                }

                Text("\(Int(volume * 100))")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: volume * 100))
                    .foregroundStyle(.white.opacity(app.isActive ? 0.55 : 0.35))
                    .frame(width: 24, alignment: .trailing)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .center)
            .background(isHovering ? Color.white.opacity(0.08) : Color.clear)
            .overlay(alignment: .bottom) { meter(width: geo.size.width) }
        }
        .frame(height: 52)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .animation(.smooth(duration: 0.15), value: isHovering)
        .animation(.smooth(duration: 0.3), value: app.isActive)
        .animation(.smooth(duration: 0.2), value: isSilenced)
        .contextMenu { contextMenu }
    }

    /// Live output level, drawn as a hairline along the bottom edge so it never competes
    /// with the volume track above it.
    @ViewBuilder
    private func meter(width: CGFloat) -> some View {
        if app.isActive && !isSilenced {
            Capsule()
                .fill(.white.opacity(0.5))
                .frame(width: max(0, width * min(app.level * 1.6, 1)), height: 1.5)
                .padding(.horizontal, 10)
                .padding(.bottom, 2)
                .animation(.linear(duration: 1.0 / 24.0), value: app.level)
        }
    }

    private var icon: some View {
        ZStack {
            Group {
                if let icon = app.icon {
                    if prefs.monochromeIconsEnabled {
                        icon.resizable()
                            .renderingMode(.template)
                            .foregroundStyle(.white.opacity(0.85))
                    } else {
                        icon.resizable()
                    }
                } else {
                    Image(systemName: "app.dashed")
                        .resizable()
                        .foregroundStyle(.white.opacity(0.3))
                }
            }
            .aspectRatio(contentMode: .fit)
            .frame(width: 22, height: 22)
            .saturation(app.isActive && !isSilenced ? 1 : 0.15)
            .opacity(isSilenced ? 0.3 : (app.isActive ? 1 : 0.5))

            if app.isMuted {
                Image(systemName: "speaker.slash.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .shadow(radius: 2)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var contextMenu: some View {
        Button(app.isMuted ? "Unmute" : "Mute") { mixer.toggleMute(app) }
        Button(isSoloed ? "Unsolo" : "Solo") { mixer.toggleSolo(app) }

        Divider()

        Menu("Output Device") {
            Button {
                mixer.setOutputDevice(nil, for: app)
            } label: {
                Label("System Default", systemImage: app.outputDeviceUID == nil ? "checkmark" : "")
            }
            ForEach(mixer.outputDevices) { device in
                Button {
                    mixer.setOutputDevice(device.uid, for: app)
                } label: {
                    Label(device.name, systemImage: app.outputDeviceUID == device.uid ? "checkmark" : "")
                }
            }
        }

        Divider()

        Button("Set to 100%") { volume = 1 }
        Button("Set to 50%") { volume = 0.5 }
    }
}

/// The thin native-style slider track — the only draggable region within a `VolumeRow`.
/// Self-contained: owns its own geometry so its drag math never depends on the row's
/// overall layout.
private struct VolumeTrack: View {
    @Binding var volume: Double
    let isSilenced: Bool

    private let trackHeight: CGFloat = 4
    private let knobSize: CGFloat = 12
    private let hitHeight: CGFloat = 20

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.25))
                    .frame(height: trackHeight)

                Capsule()
                    .fill(.white.opacity(isSilenced ? 0.3 : 0.95))
                    .frame(width: max(knobSize, geo.size.width * volume), height: trackHeight)

                Circle()
                    .fill(.white)
                    .frame(width: knobSize, height: knobSize)
                    .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
                    .offset(x: min(max(0, geo.size.width * volume - knobSize / 2), geo.size.width - knobSize))
            }
            .frame(maxHeight: .infinity, alignment: .center)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        volume = min(max(0, value.location.x / geo.size.width), 1)
                    }
            )
        }
        .frame(height: hitHeight)
        .opacity(isSilenced ? 0.5 : 1)
    }
}
```

Note the divider between active/inactive app groups (spec item) belongs in `ContentView`'s `ForEach`, not inside `VolumeRow` itself — that's Step 2 below.

- [ ] **Step 2: Add the active/inactive divider in `ContentView`**

In `ContentView.swift`, the `island` view's `ForEach` currently reads:

```swift
                        ForEach(mixer.apps) { app in
                            VolumeRow(app: app, mixer: mixer, volume: mixer.volumeBinding(for: app))
                                .transition(.asymmetric(
                                    insertion: .opacity.combined(with: .scale(scale: 0.94, anchor: .top)),
                                    removal: .opacity.combined(with: .scale(scale: 0.96, anchor: .top))))
                        }
```

Change it to insert a divider right before the first inactive app (rows are already sorted active-first by `ProcessAudioMixer.refresh()`, so this is a pure lookup, no new state):

```swift
                        ForEach(Array(mixer.apps.enumerated()), id: \.element.id) { index, app in
                            if index > 0, mixer.apps[index - 1].isActive, !app.isActive {
                                Rectangle()
                                    .fill(Color.white.opacity(0.12))
                                    .frame(height: 1)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                            }
                            VolumeRow(app: app, mixer: mixer, volume: mixer.volumeBinding(for: app))
                                .transition(.asymmetric(
                                    insertion: .opacity.combined(with: .scale(scale: 0.94, anchor: .top)),
                                    removal: .opacity.combined(with: .scale(scale: 0.96, anchor: .top))))
                        }
```

- [ ] **Step 3: Build and visually verify**

Run: `cd /Users/fab/Projects/mac-volume-mixer && xcodebuild -project Fader.xcodeproj -scheme Fader -configuration Debug build 2>&1 | tail -20`
Expected: `** BUILD SUCCEEDED **`.

Then launch with a real audio source active (so at least one row is active) and screenshot:
```bash
open -a "QuickTime Player" ~/Downloads/Chers.Parents.2026.French.Ad.WEBRIP.mp4 2>&1
sleep 2
osascript -e 'tell application "QuickTime Player" to play document 1'
APP=$(find /Users/fab/Library/Developer/Xcode/DerivedData -maxdepth 2 -iname "Fader-*" -type d | head -1)/Build/Products/Debug/Fader.app
pkill -f "Fader.app/Contents/MacOS/Fader" 2>/dev/null
open "$APP"
sleep 3
PID=$(pgrep -f "Fader.app/Contents/MacOS/Fader")
kill -USR1 "$PID"
sleep 1
screencapture -x /tmp/volumerow-check.png
osascript -e 'tell application "QuickTime Player" to quit'
```
Expected: `/tmp/volumerow-check.png` (read it back — don't just trust the command) shows compact rows with a thin white track (not a thick colored capsule), a divider between the active QuickTime Player row and the inactive apps below it, and dragging the thin track (manually, if following up interactively) moves only the knob/fill, not the whole row.

- [ ] **Step 4: Commit**

```bash
cd /Users/fab/Projects/mac-volume-mixer
git add Fader/ContentView.swift
git commit -m "Rebuild VolumeRow around a thin native-style slider track"
```

---

### Task 6: Update the README's stated OS requirement

**Files:**
- Modify: `README.md:38`

**Interfaces:**
- Consumes: nothing.
- Produces: nothing consumed by other tasks — purely documentation.

- [ ] **Step 1: Update the requirement line**

`README.md` currently reads at line 38:

```
- macOS 14.4 or later (Fader uses Core Audio process taps, added in macOS 14.2)
```

Change it to:

```
- macOS 26 or later (Fader uses Core Audio process taps and the system's native Liquid Glass material)
```

- [ ] **Step 2: Commit**

```bash
cd /Users/fab/Projects/mac-volume-mixer
git add README.md
git commit -m "Update README's stated minimum macOS version to 26"
```

---

## Self-Review

**Spec coverage:**
- Reference model / monochrome track / interaction (thin track only) → Task 5. ✓
- Material: real `NSGlassEffectView`, panel-level only, no `NSGlassEffectContainerView` → Tasks 2–3. ✓
- Deployment target raised to macOS 26.0 → Task 1. ✓
- New monochrome-icons preference → Task 4 (storage + toggle), Task 5 (usage in `icon`). ✓
- Row hover highlight, divider between active/inactive groups → Task 5. ✓
- README OS requirement update → Task 6. ✓
- Out-of-scope items (permission/empty state visuals, context menu styling, rebrand work) → correctly excluded, no task touches them.

**Placeholder scan:** no TBD/TODO; every step has literal code, not a description of code.

**Type consistency:** `GlassEffectView(cornerRadius: CGFloat, style: NSGlassEffectView.Style)` (Task 2) matches its call site `GlassEffectView(cornerRadius: 24)` (Task 3, using the `style` default). `Preferences.monochromeIconsEnabled: Bool` (Task 4) matches `prefs.monochromeIconsEnabled` read in `VolumeRow.icon` (Task 5) and `$prefs.monochromeIconsEnabled` in `SettingsView` (Task 4 Step 4) — same name throughout.
