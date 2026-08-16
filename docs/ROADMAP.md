# Roadmap

Where this fork is going, and what is deliberately not done yet.

## Done

### 1. Rebrand — *Fader → Mac Volume Mixer*

Target, product, source folder and app entry point renamed; bundle ID moved to
`com.fabburst.MacVolumeMixer`; new generated icon (`docs/makeicon.swift`);
bilingual README.

### 2. Liquid Glass redesign

The panel now uses the system's real `NSGlassEffectView` material and the thin
monochrome slider track of the macOS volume HUD, with an optional monochrome
icons setting. Raised the minimum to macOS 26. See
[the design spec](superpowers/specs/2026-08-10-liquid-glass-mixer-redesign-design.md).

### 3. Settings window + French/English

Settings restyled toward the system look, and the whole interface is now
switchable between System / Français / English from the General tab. See
[the design spec](superpowers/specs/2026-08-16-native-settings-and-localization-design.md).

## Next

Each of these needs its own design pass before it can be planned — the open
question is listed with it, because it is what makes the feature ambiguous
today.

### 4. Multi-Mac sync of profiles and settings

Share volume profiles and preferences across several Macs.

> **Open question:** iCloud key-value store (zero setup, ties the app to an
> Apple ID and to entitlements this unsandboxed app may not get) versus a
> plain exported file the user syncs themselves (works anywhere, manual)?

### 5. Per-app mute/solo hotkeys

A dedicated global shortcut to mute or solo one specific app, rather than only
the shortcut that opens the panel.

> **Open question:** how is a shortcut bound to an app that is not currently
> running — by bundle ID picked from a list, and what happens when that app is
> absent?

### 6. Usage stats

Which app was loudest, or most often active, over time.

> **Open question:** what is this actually *for*? Without a decision on the
> question it answers, this risks being a chart nobody reads. Worth deciding
> whether it earns its place at all before designing storage.

## Known gaps

Tracked deliberately, not forgotten:

- **No test target and no CI.** Nothing guards against regressions; every
  verification in this repo so far has been a manual run. The testable pieces
  are the pure logic: `UpdateChecker.isNewer`, the volume pipeline
  (`effectiveVolume`, ducking state machine), and `HotKeyFormatter`.
- **No diagnostics in Release.** `MixerLog` compiles away entirely outside
  `DEBUG`, so a bug reported by a user arrives with no log to inspect.
- **Not signed with an Apple Developer ID.** Releases need the quarantine flag
  cleared by hand, and cannot be notarized or shipped on the App Store — the
  latter is also blocked by process taps being unavailable in the App Sandbox.
