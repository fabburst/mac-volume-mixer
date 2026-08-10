<div align="center">

<img src="docs/icon.png" width="128" alt="Fader">

# Fader

**A volume slider for every app on your Mac, and a way to send each one to a different output.**

macOS gives you exactly one volume. Fader gives you one per app.

</div>

---

## What it does

- **Per-app volume.** Turn Spotify down without touching Discord. Every running app gets its own slider.
- **Per-app output routing.** Send Discord to your headphones while music keeps playing through your speakers. macOS has no built-in way to do this.
- **Auto-duck during calls.** Music drops automatically while Zoom, Discord, Teams or Slack are speaking, and comes back when they stop.
- **Live meters.** Each row shows what that app is actually outputting right now.
- **Mute and solo.** Click an icon to mute; solo silences everything else.
- **Profiles.** Save a whole set of levels ("Gaming", "Meeting") and switch between them.
- **Global hotkey.** ⌥⌘B slides the panel in from the edge of the screen. Configurable.
- **Scroll to adjust.** Scroll over the menu bar icon to change the frontmost app's volume without opening anything.

Volumes, mutes and routing are remembered per app across restarts.

The panel floats above every other window, and closes again when you click back into your work, or on Escape or the hotkey. Turn off "Hide when clicking away" in Settings to keep it open instead.

## Updates

Fader checks GitHub Releases on launch and once a day. When a newer version exists, the menu bar icon picks up a badge and an "Update to x.y" item appears in the menu, linking to the release.

It deliberately does not install updates for you. Fader is not signed with an Apple Developer ID, and macOS ties privacy permissions to the signing identity, so replacing the app in place would drop your audio-capture grant and Fader would go silent with no explanation. Updating by hand keeps you in the loop for the permission prompt that follows.

## Requirements

- macOS 26 or later (Fader uses Core Audio process taps and the system's native Liquid Glass material)
- Apple silicon or Intel

## Install

Download the latest `Fader.app` from [Releases](../../releases) and drag it to `/Applications`.

Fader is not yet signed with an Apple Developer ID, so macOS will refuse to open it and claim the app "is damaged". It isn't. That is what Gatekeeper says about any app downloaded without a paid signing certificate. Clear the quarantine flag once:

```sh
xattr -d com.apple.quarantine /Applications/Fader.app
```

Then open it normally. (If you'd rather not run that, you can [build from source](#building-from-source) instead.)

Fader lives in the menu bar. It has no Dock icon and no main window. Press **⌥⌘B** or click the menu bar icon to open the mixer.

### Granting audio permission

The first time an app plays audio, macOS asks for permission to record system audio. **Fader needs this to work at all**: it is how the app reads each program's audio in order to control it.

If you dismiss or deny that prompt, Fader will show a "can't hear your apps" screen. macOS does not report a denied permission as an error; it silently hands the app digital silence forever, which is why Fader has to detect it and tell you. To fix it, grant permission in **System Settings → Privacy & Security**, then quit and reopen Fader.

Fader never records, stores, or transmits any audio. Captured audio is replayed to your speakers immediately and discarded.

## How it works

Fader uses the Core Audio **process tap** API (macOS 14.2+):

1. It creates a tap on each app's audio process and a private aggregate device to read it.
2. The tap is set to `mutedWhenTapped`, so the app's original output is silenced at the source.
3. Fader replays the captured audio through its own `AVAudioEngine`, applying your volume, so the slider changes what you actually hear.

Each app gets its own engine, which is what makes per-app output routing possible.

Two details that are easy to get wrong, in case you're building something similar:

- **Chromium and Electron apps** (Chrome, Spotify, Discord, Slack) render audio from a helper subprocess. The parent process still registers as an audio client, so tapping it alone yields a perfectly valid, permanently silent tap. Fader taps every process under a bundle ID and lets the tap mix them down.
- **`NSAudioCaptureUsageDescription` must be in a real `Info.plist`.** Xcode's `INFOPLIST_KEY_*` build settings only support a fixed list of known keys and will silently drop this one. Without it, macOS never prompts and feeds you silence.

## Building from source

```sh
git clone https://github.com/thewimpykid/faderonmac.git
cd faderonmac
open Fader.xcodeproj
```

Build and run the `Fader` scheme. No dependencies.

To build a release that runs on both Intel and Apple silicon, pass an explicit
destination. A plain `xcodebuild build` only produces a slice for the machine you
are on, which is how an Apple silicon Mac quietly ships an arm64-only app:

```sh
xcodebuild -project Fader.xcodeproj -scheme Fader -configuration Release \
  -destination 'generic/platform=macOS' build
```

Check the result with `lipo -archs`; it should print `x86_64 arm64`.

Note that Fader **cannot be sandboxed**: process taps are unavailable inside the App Sandbox, which also means it can't ship on the Mac App Store.

If you build it yourself without a Developer ID certificate, macOS re-signs the app on each build and resets its permissions, so you'll be re-granting audio access frequently. That's expected for local development.

## Contributing

Issues and pull requests are welcome. Useful things to know:

- `ProcessTap.swift`: capture, mute, replay, metering for a single app
- `ProcessAudioMixer.swift`: app discovery, volume pipeline (mute × solo × duck), ducking
- `AudioDevices.swift`: Core Audio property wrappers and output device enumeration
- `ContentView.swift`: the panel; each row is itself the slider
- `AppDelegate.swift`: floating panel, menu bar, hotkey, settings window

## License

MIT. See [LICENSE](LICENSE).
