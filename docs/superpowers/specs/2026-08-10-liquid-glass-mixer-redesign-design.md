# Liquid Glass Mixer Redesign — Design

## Purpose

The current mixer panel (`Fader/ContentView.swift`) uses a custom look: opaque
black rounded panel, each app row a thick 60pt-tall capsule that is itself the
drag target, filled left-to-right with a color extracted from the app's icon.
The user's reaction: "horrible" — it reads as a custom-built widget, not
something Apple would ship. The goal is a redesign that could pass for a
native macOS system panel (their reference: the system's own output-volume
HUD — a frosted glass pill with a thin slider track and tick dots).

## Current State

- `ContentView.swift` — `VolumeRow`: full-row `DragGesture`, `LinearGradient`
  fill masked to volume, live meter as a bottom hairline, black background.
- `ProcessAudioMixer.swift` — `IconColor.accentColor(of:)` extracts each
  app's most vivid color from its icon; stored per `AudioApp.color`.
- `AppDelegate.swift` — `FloatingPanel` (`NSPanel`, `.screenSaver` level,
  `.borderless`/`.nonactivatingPanel`), opaque black background.
- Deployment target: macOS 14.4 (set by the Core Audio process-tap
  requirement, unrelated to this redesign).

## Decisions Made During Brainstorming

1. **Reference model:** the system's per-device volume HUD / Control Center
   sliders — thin native-looking track, not a thick colored capsule.
2. **Color:** monochrome track (white fill/knob on a translucent track),
   matching the system HUD exactly — no per-app gradient fill on the track.
   App **icons** stay in color by default (fast visual scan across rows);
   see Preference below for an opt-out.
3. **Interaction:** the draggable/clickable target shrinks from the full row
   to the thin track itself, matching a real native slider's hit area. This
   is a deliberate trade (smaller target, fully native feel) — accepted.
4. **Material:** real `NSGlassEffectView` (AppKit, macOS 26.0+), confirmed
   present in the installed SDK (Xcode 26.6 / SDK MacOSX26.5) — not a
   hand-rolled blur/shadow recreation. Both individual rows' hover state and
   the panel container itself use glass.
5. **Deployment target:** raised to **macOS 26.0** minimum. This is a
   conscious drop of support for macOS 14.4–25.x to get the real system
   material instead of a `#available`-gated fallback path. Confirmed by user
   over the alternative (dual-path with `.ultraThinMaterial` fallback).
6. **New preference:** a Settings toggle ("Icônes monochromes" / "Monochrome
   icons") that renders every app icon as a white template image instead of
   full color, for users who want the whole panel colorless, matching the
   system HUD even more literally. Default: OFF (colored icons).

## Component Design

### `GlassMixerPanel` (replaces the `island` computed view in `ContentView`)

- Root container becomes an `NSGlassEffectView`-backed background instead of
  `Color.black` — wrapped via `NSViewRepresentable` since SwiftUI has no
  direct `.glassEffect()`-equivalent view modifier confirmed in this SDK's
  public Swift interface for macOS (only `GlassButtonStyle` /
  `GlassProminentButtonStyle` were found there); the container view itself
  is the AppKit primitive.
- `cornerRadius` matches the existing panel corner radius (24pt).
- `style = .regular`.
- Only the panel root gets a glass view. Rows do not get their own nested
  `NSGlassEffectView` — `NSGlassEffectContainerView` (Apple's tool for
  merging *multiple adjacent* glass views into one render pass) does not
  apply here, since there is exactly one glass surface, not several. Row
  hover stays a plain SwiftUI `Color.white.opacity(...)` overlay on top of
  the shared glass background — cheap, and visually correct since it's
  drawn above the already-glass panel.

### `VolumeRow` changes

- Drag target: replace the full-row `DragGesture` with a `Slider`-equivalent
  thin track component (`height: 4`, `cornerRadius: 2`), positioned within
  the row alongside icon/name/percentage exactly as in the approved mockup.
- Track fill: `Color.white` (opacity 0.95) over `Color.white.opacity(0.25)`
  background — no more `app.color` gradient on the track.
- Knob: small white circle at the fill's leading edge (matches system HUD).
- Icon: stays `app.color`-tinted background chip by default; reads
  `prefs.monochromeIconsEnabled` (new) to render as a white template image
  instead (`.renderingMode(.template)`, `.foregroundStyle(.white)`).
- Row hover: light `Color.white.opacity(0.08)` background highlight,
  `cornerRadius: 14`, matching the mockup (replaces the current
  scale/opacity-only hover treatment).
- Divider: a thin `Color.white.opacity(0.12)` separator between the
  "active" (currently making sound) and "inactive" groups of apps, since
  rows are already sorted active-first — this is purely a visual separator
  at the sort boundary, no new state.

### `Preferences.swift`

- New `@Published var monochromeIconsEnabled: Bool`, `UserDefaults`-backed
  (`Key.monochromeIcons = "monochromeIcons"`), default `false`, following
  the exact pattern of the other boolean prefs (`hideFinderEnabled`, etc.).

### `SettingsView.swift`

- New `Toggle("Monochrome icons", isOn: $prefs.monochromeIconsEnabled)` in
  the General tab, grouped with the other display-related toggles
  (`Hide Finder`, `Slide in from`).

### Deployment target bump

- `Fader.xcodeproj/project.pbxproj`: `MACOSX_DEPLOYMENT_TARGET` 14.4 → 26.0,
  both Debug and Release configs.
- README: update the stated OS requirement.
- No `#available` branches needed anywhere — `NSGlassEffectView` becomes an
  unconditional dependency.

## Out of Scope

- The permission-denied screen (`permissionPrompt`) and empty state
  (`emptyState`) visuals are not touched by this spec — only `VolumeRow` and
  the panel's root background. A follow-up pass could apply the same glass
  treatment there, but it wasn't part of what the user flagged as "horrible."
- Context menu (mute/solo/output device) styling is system-provided
  (`NSMenu` via SwiftUI's `.contextMenu`) and already native — untouched.
- This spec does not include the separate rebrand work (app name, bundle ID,
  icon, bilingual README) discussed earlier in the session — that remains a
  distinct, already-scoped piece of work to resume afterward.

## Testing

The project has no test target (confirmed during an earlier full code
review — a known, separately tracked gap, not addressed by this spec).
Verification for this change is: `xcodebuild build` succeeds, and a manual
run (per the `run` skill / DEBUG `SIGUSR1` toggle) visually confirms glass
rendering, slider drag behavior on the thin track, and the new preference
toggle.
