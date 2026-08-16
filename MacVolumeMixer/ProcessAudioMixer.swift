//
//  ProcessAudioMixer.swift
//  MacVolumeMixer
//
//  Created by Meer Patel on 8/6/26.
//

import SwiftUI
import Combine

#if os(macOS)
import AppKit
import CoreAudio
@preconcurrency import AVFoundation

nonisolated enum IconColor {
    private static let size = 16

    /// Picks the icon's most *vivid* colour rather than its average — averaging blends an
    /// icon's whole palette into muddy grey-brown (Spotify's green-on-black becomes sludge).
    /// The result is clamped into a saturation/brightness band so it stays legible as a
    /// slider tint against the black panel.
    static func accentColor(of image: NSImage) -> Color? {
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let cgImage = bitmap.cgImage else { return nil }

        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        guard let context = pixels.withUnsafeMutableBytes({ raw -> CGContext? in
            CGContext(
                data: raw.baseAddress, width: size, height: size, bitsPerComponent: 8,
                bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }) else { return nil }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))

        var best: (score: CGFloat, hue: CGFloat, saturation: CGFloat, brightness: CGFloat)?
        for i in stride(from: 0, to: pixels.count, by: 4) {
            guard CGFloat(pixels[i + 3]) / 255 > 0.5 else { continue }

            let color = NSColor(
                red: CGFloat(pixels[i]) / 255,
                green: CGFloat(pixels[i + 1]) / 255,
                blue: CGFloat(pixels[i + 2]) / 255,
                alpha: 1)
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.getHue(&h, saturation: &s, brightness: &b, alpha: &a)

            guard b > 0.2 else { continue }
            let score = s * min(b, 0.95)
            if score > (best?.score ?? 0) { best = (score, h, s, b) }
        }

        guard let best, best.score > 0.05 else { return nil }
        return Color(hue: best.hue,
                     saturation: min(max(best.saturation, 0.55), 0.95),
                     brightness: min(max(best.brightness, 0.62), 0.92))
    }
}

@MainActor
final class ProcessAudioMixer: ObservableObject {
    @Published private(set) var apps: [AudioApp] = []
    @Published private(set) var outputDevices: [AudioDevices.Device] = []
    /// When set, every other app is silenced.
    @Published private(set) var soloedBundleID: String?
    /// True while a comms app is talking and auto-duck is pulling everything else down.
    @Published private(set) var isDucking = false
    /// Set when taps are running but every sample is silent — almost always a denied
    /// audio-capture permission, which macOS reports by handing over silence, not an error.
    @Published private(set) var needsAudioPermission = false

    private let prefs = Preferences.shared
    private var taps: [String: ProcessTap] = [:]
    private var pendingBundleIDs: Set<String> = []
    private var refreshTimer: Timer?
    private var meterTimer: Timer?
    /// Whether the island is on screen, i.e. whether meter levels are worth publishing.
    private var isPanelVisible = false
    private let audioSetupQueue = DispatchQueue(label: "com.fabburst.macvolumemixer.audiosetup")

    /// Bundle IDs currently holding the microphone open. Anything using input is on a
    /// call, which is a far better signal than a hardcoded list of "meeting apps" — it
    /// catches browser calls (Meet, Teams web, Discord web) that no list would cover.
    private var callBundleIDs: Set<String> = []
    private var duckingUntil: Date?

    init() {
        refresh()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { _ in
            Task { @MainActor [weak self] in self?.refresh() }
        }
        refreshTimer?.tolerance = 0.5
        startMeterTimer()
        outputDevices = AudioDevices.outputDevices()
    }

    /// The panel is hidden most of the time. Publishing meter levels while nothing is on
    /// screen still invalidates the view graph and relayouts every row, which costs far
    /// more than the meters are worth — in a debug build it alone saturates a core. So the
    /// poll keeps running for auto-duck, but slower, and stops writing to `apps`.
    func setPanelVisible(_ visible: Bool) {
        guard visible != isPanelVisible else { return }
        isPanelVisible = visible
        startMeterTimer()
    }

    private func startMeterTimer() {
        meterTimer?.invalidate()
        // Visible: 24fps, smooth enough to read as a live meter. Hidden: a slow tick that
        // only feeds auto-duck, whose 1.5s hold needs nothing faster.
        let interval = isPanelVisible ? 1.0 / 24.0 : 1.0 / 10.0
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
            Task { @MainActor [weak self] in self?.updateMeters() }
        }
        // Let the OS coalesce these wakeups instead of forcing a precise wake for each.
        timer.tolerance = interval * 0.25
        meterTimer = timer
    }

    deinit {
        refreshTimer?.invalidate()
        meterTimer?.invalidate()
    }

    // MARK: - Controls

    func volumeBinding(for app: AudioApp) -> Binding<Double> {
        Binding(
            get: { [weak self] in
                self?.apps.first { $0.id == app.id }?.volume ?? app.volume
            },
            set: { [weak self] newValue in
                guard let self else { return }
                if let index = self.apps.firstIndex(where: { $0.id == app.id }) {
                    self.apps[index].volume = newValue
                }
                self.prefs.update(app.bundleID) { $0.volume = newValue }
                self.applyVolumes()
            }
        )
    }

    func toggleMute(_ app: AudioApp) {
        guard let index = apps.firstIndex(where: { $0.id == app.id }) else { return }
        apps[index].isMuted.toggle()
        prefs.update(app.bundleID) { $0.isMuted = self.apps[index].isMuted }
        applyVolumes()
    }

    func toggleSolo(_ app: AudioApp) {
        soloedBundleID = soloedBundleID == app.bundleID ? nil : app.bundleID
        applyVolumes()
    }

    func setOutputDevice(_ uid: String?, for app: AudioApp) {
        guard let index = apps.firstIndex(where: { $0.id == app.id }) else { return }
        apps[index].outputDeviceUID = uid
        prefs.update(app.bundleID) { $0.outputDeviceUID = uid }
        // Routing is fixed when the engine starts, so the tap has to be rebuilt.
        taps.removeValue(forKey: app.bundleID)?.stop()
        apps[index].isActive = false
    }

    func applyProfile(_ profile: Profile) {
        for (bundleID, volume) in profile.volumes {
            if let index = apps.firstIndex(where: { $0.bundleID == bundleID }) {
                apps[index].volume = volume
            }
            prefs.update(bundleID) { $0.volume = volume }
        }
        applyVolumes()
    }

    func currentVolumesForProfile() -> [String: Double] {
        Dictionary(uniqueKeysWithValues: apps.map { ($0.bundleID, $0.volume) })
    }

    /// Nudges the given app, or the frontmost one, by a delta — used by menu-bar scrolling.
    func adjustVolume(bundleID: String?, by delta: Double) {
        let targetID = bundleID
            ?? NSWorkspace.shared.frontmostApplication?.bundleIdentifier
            ?? apps.first(where: \.isActive)?.bundleID
        guard let targetID, let index = apps.firstIndex(where: { $0.bundleID == targetID }) else { return }
        apps[index].volume = min(max(apps[index].volume + delta, 0), 1)
        prefs.update(targetID) { $0.volume = self.apps[index].volume }
        applyVolumes()
    }

    // MARK: - Volume pipeline

    /// The single place where user intent (level, mute, solo, ducking) becomes tap gain.
    private func applyVolumes() {
        for app in apps {
            guard let tap = taps[app.bundleID] else { continue }
            tap.volume = Float(effectiveVolume(for: app))
        }
    }

    private func effectiveVolume(for app: AudioApp) -> Double {
        if app.isMuted { return 0 }
        if let soloedBundleID, soloedBundleID != app.bundleID { return 0 }
        // Never duck the app you're actually talking on.
        if isDucking, !callBundleIDs.contains(app.bundleID) {
            return app.volume * prefs.duckLevel
        }
        return app.volume
    }

    // MARK: - Metering + ducking

    private func updateMeters() {
        guard !taps.isEmpty else {
            if apps.contains(where: { $0.level > 0.001 }) {
                for index in apps.indices { apps[index].level = 0 }
            }
            return
        }

        var someoneIsTalking = false
        for index in apps.indices {
            let level = Double(taps[apps[index].bundleID]?.level ?? 0)
            // `apps` is @Published and holds structs, so *any* write republishes the whole
            // array and relayouts every row — even writing an identical value. Only write
            // when the level visibly moved, and only when there is a panel to show it on.
            if isPanelVisible, abs(level - apps[index].level) > 0.004 {
                apps[index].level = level
            }
            if level > 0.02, callBundleIDs.contains(apps[index].bundleID) {
                someoneIsTalking = true
            }
        }

        // Every running tap silent for a sustained stretch means we are being fed silence
        // rather than audio — flag it so the UI can explain instead of just looking broken.
        let denied = !taps.isEmpty && taps.values.allSatisfy(\.looksPermissionDenied)
        if denied != needsAudioPermission { needsAudioPermission = denied }

        updateDucking(someoneIsTalking: someoneIsTalking)
    }

    /// Ducks while an app that holds the microphone is also producing sound. The state is
    /// held briefly afterwards so pauses between words don't make music pump up and down.
    private func updateDucking(someoneIsTalking: Bool) {
        guard prefs.autoDuckEnabled else {
            if isDucking {
                isDucking = false
                applyVolumes()
            }
            return
        }

        if someoneIsTalking {
            duckingUntil = Date().addingTimeInterval(1.5)
            if !isDucking {
                isDucking = true
                applyVolumes()
            }
        } else if isDucking, let until = duckingUntil, Date() >= until {
            isDucking = false
            applyVolumes()
        }
    }

    // MARK: - Discovery

    /// Rebuilds the app list from every regular (Dock-visible) running app, and lazily taps
    /// whichever of them are actually producing audio right now.
    private func refresh() {
        let runningApps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular
                && $0.bundleIdentifier != nil
                && $0.bundleIdentifier != Bundle.main.bundleIdentifier
                && !(prefs.hideFinderEnabled && $0.bundleIdentifier == "com.apple.finder")
        }
        let audioProcesses = CoreAudioProcess.runningAudioProcesses()

        // A tap whose replay engine has died still mutes its app at the source, so the app
        // would go silent with no clue why. Drop those and let the pass below rebuild them.
        for (bundleID, tap) in taps where tap.needsRebuild || !tap.isRunning {
            MixerLog.write("rebuilding stalled tap for \(bundleID)")
            taps.removeValue(forKey: bundleID)?.stop()
            if let index = apps.firstIndex(where: { $0.bundleID == bundleID }) {
                apps[index].isActive = false
            }
        }

        // Apps holding the microphone open are the call apps — a live signal that covers
        // browser calls (Meet, Teams web) no hardcoded list could. It is only *used*
        // together with that app's output level, because apps like Zoom keep the mic open
        // outside of meetings and would otherwise duck everything forever.
        // Mac Volume Mixer's own taps read from an aggregate input device, so it shows up as a
        // microphone user itself — exclude it or it looks like a permanent call.
        let ownBundleID = Bundle.main.bundleIdentifier
        let previousCallBundleIDs = callBundleIDs
        callBundleIDs = Set(audioProcesses.lazy
            .filter { $0.isRunningInput && $0.bundleID != ownBundleID }
            .map { process in
                runningApps.compactMap(\.bundleIdentifier)
                    .first { process.bundleID == $0 || process.bundleID.hasPrefix($0 + ".") }
                    ?? process.bundleID
            })
        if callBundleIDs != previousCallBundleIDs {
            MixerLog.write("mic active in: \(callBundleIDs.sorted())")
        }

        var updated: [AudioApp] = []
        var seenBundleIDs = Set<String>()

        for runningApp in runningApps {
            guard let bundleID = runningApp.bundleIdentifier, seenBundleIDs.insert(bundleID).inserted else { continue }

            let existing = apps.first { $0.bundleID == bundleID }
            let stored = prefs.settings(for: bundleID)
            let nsIcon = runningApp.icon

            updated.append(AudioApp(
                name: runningApp.localizedName ?? bundleID,
                bundleID: bundleID,
                color: existing?.color ?? nsIcon.flatMap(IconColor.accentColor) ?? .accentColor,
                icon: existing?.icon ?? nsIcon.map { Image(nsImage: $0) },
                volume: existing?.volume ?? stored.volume,
                isMuted: existing?.isMuted ?? stored.isMuted,
                isActive: taps[bundleID] != nil,
                level: existing?.level ?? 0,
                outputDeviceUID: existing?.outputDeviceUID ?? stored.outputDeviceUID))

            guard taps[bundleID] == nil, !pendingBundleIDs.contains(bundleID) else { continue }
            // Chromium/Electron apps (Chrome, Spotify, Discord, Slack) render audio from a
            // helper subprocess whose bundle ID is a dotted suffix of the main app's. The
            // parent still registers as an audio client, so tapping it alone gives a silent
            // tap — capture every process under the bundle and let the tap mix them down.
            let appProcesses = audioProcesses.filter {
                $0.bundleID == bundleID || $0.bundleID.hasPrefix(bundleID + ".")
            }
            guard appProcesses.contains(where: \.isRunningOutput) else { continue }

            pendingBundleIDs.insert(bundleID)
            let objectIDs = appProcesses.map(\.objectID)
            let name = runningApp.localizedName ?? bundleID
            let deviceUID = updated[updated.count - 1].outputDeviceUID
            let startingVolume = Float(effectiveVolume(for: updated[updated.count - 1]))

            audioSetupQueue.async { [weak self] in
                do {
                    let tap = try ProcessTap(processObjectIDs: objectIDs, name: name, outputDeviceUID: deviceUID)
                    tap.volume = startingVolume
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.taps[bundleID] = tap
                        self.pendingBundleIDs.remove(bundleID)
                        if let index = self.apps.firstIndex(where: { $0.bundleID == bundleID }) {
                            self.apps[index].isActive = true
                        }
                        self.applyVolumes()
                    }
                } catch {
                    MixerLog.write("tap failed for \(name) [\(bundleID)]: \(error)")
                    Task { @MainActor [weak self] in
                        self?.pendingBundleIDs.remove(bundleID)
                    }
                }
            }
        }

        // Apps currently making sound float to the top; the rest stay alphabetical.
        updated.sort {
            if $0.isActive != $1.isActive { return $0.isActive }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        // Discovery runs every 2s and usually finds exactly what it found last time.
        // Assigning regardless would republish and relayout the whole list for nothing.
        if updated != apps { apps = updated }

        let stillRunning = Set(updated.map(\.bundleID))
        for bundleID in taps.keys where !stillRunning.contains(bundleID) {
            taps.removeValue(forKey: bundleID)?.stop()
        }
        if let soloedBundleID, !stillRunning.contains(soloedBundleID) {
            self.soloedBundleID = nil
        }


    }
}

#else

@MainActor
final class ProcessAudioMixer: ObservableObject {
    @Published private(set) var apps: [AudioApp] = []

    func volumeBinding(for app: AudioApp) -> Binding<Double> {
        Binding(
            get: { [weak self] in self?.apps.first { $0.id == app.id }?.volume ?? app.volume },
            set: { [weak self] newValue in
                guard let self, let index = self.apps.firstIndex(where: { $0.id == app.id }) else { return }
                self.apps[index].volume = newValue
            }
        )
    }

    func toggleMute(_ app: AudioApp) {}
    func toggleSolo(_ app: AudioApp) {}
}

#endif
