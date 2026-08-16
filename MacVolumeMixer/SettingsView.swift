//
//  SettingsView.swift
//  MacVolumeMixer
//
//  Created by Meer Patel on 8/6/26.
//

#if os(macOS)
import SwiftUI
import ServiceManagement
import Carbon.HIToolbox

struct SettingsView: View {
    @ObservedObject var prefs = Preferences.shared
    @ObservedObject var mixer: ProcessAudioMixer

    @State private var isRecordingHotKey = false
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var newProfileName = ""

    var onHotKeyChange: () -> Void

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

    // MARK: - General

    private var general: some View {
        Form {
            Section {
                HStack {
                    Text("Shortcut")
                    Spacer()
                    HotKeyRecorder(isRecording: $isRecordingHotKey,
                                   keyCode: $prefs.hotKeyCode,
                                   modifiers: $prefs.hotKeyModifiers,
                                   onChange: onHotKeyChange)
                }

                Picker("Slide in from", selection: $prefs.panelEdge) {
                    ForEach(PanelEdge.allCases) { edge in
                        Text(edge.label).tag(edge)
                    }
                }

                Toggle("Hide when clicking away", isOn: $prefs.hideOnClickAway)
                Toggle("Hide Finder", isOn: $prefs.hideFinderEnabled)
                Toggle("Monochrome icons", isOn: $prefs.monochromeIconsEnabled)

                Picker("Language", selection: $prefs.language) {
                    Text("System").tag(AppLanguage.system)
                    Text("Français").tag(AppLanguage.french)
                    Text("English").tag(AppLanguage.english)
                }
                .onChange(of: prefs.language) { _, newValue in
                    LanguageSwitcher.apply(newValue)
                }
            } footer: {
                Text("Changing the language relaunches Mac Volume Mixer.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Duck other apps during calls", isOn: $prefs.autoDuckEnabled)
                if prefs.autoDuckEnabled {
                    HStack {
                        Text("Duck to")
                        Slider(value: $prefs.duckLevel, in: 0.05...0.8)
                        Text("\(Int(prefs.duckLevel * 100))%")
                            .monospacedDigit()
                            .frame(width: 40, alignment: .trailing)
                    }
                }
            } footer: {
                Text("Lowers music and other audio while Zoom, Discord, Teams or Slack are speaking.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        setLaunchAtLogin(enabled)
                    }
            }
        }
        .formStyle(.grouped)
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            MixerLog.write("launch at login \(enabled ? "register" : "unregister") failed: \(error)")
            // Reflect what actually happened rather than what was requested.
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    // MARK: - Profiles

    private var profilesTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Profiles save every app's current volume so you can switch setups in one click.")
                .font(.caption)
                .foregroundStyle(.secondary)

            List {
                ForEach(prefs.profiles) { profile in
                    HStack {
                        Text(profile.name)
                        Spacer()
                        Button("Apply") { mixer.applyProfile(profile) }
                            .buttonStyle(.borderless)
                        Button {
                            prefs.profiles.removeAll { $0.id == profile.id }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            .frame(minHeight: 160)

            HStack {
                TextField("New profile name", text: $newProfileName)
                    .textFieldStyle(.roundedBorder)
                Button("Save Current") {
                    let typed = newProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
                    // Fall back to an auto-name so the button is never a dead end.
                    let name = typed.isEmpty ? String(localized: "Profile \(prefs.profiles.count + 1)") : typed
                    prefs.profiles.removeAll { $0.name == name }
                    prefs.profiles.append(Profile(name: name, volumes: mixer.currentVolumesForProfile()))
                    newProfileName = ""
                }
            }
        }
        .padding()
    }
}

/// Click, then press a combination — captured with a local monitor so the keystroke is
/// swallowed instead of triggering menu shortcuts while recording.
struct HotKeyRecorder: View {
    @Binding var isRecording: Bool
    @Binding var keyCode: UInt32
    @Binding var modifiers: UInt32
    var onChange: () -> Void

    @State private var monitor: Any?

    var body: some View {
        Button(isRecording ? "Press keys… (esc to cancel)" : HotKeyFormatter.describe(keyCode: keyCode, modifiers: modifiers)) {
            isRecording ? stop() : start()
        }
        .frame(minWidth: 150)
        .onDisappear(perform: stop)
    }

    private func start() {
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Escape leaves the existing shortcut alone. Without a way out, an armed
            // recorder silently rebinds itself to whatever the user happens to press next.
            if event.keyCode == UInt16(kVK_Escape) {
                stop()
                return nil
            }

            let carbonModifiers = HotKeyFormatter.carbonModifiers(from: event.modifierFlags)
            // Require at least one modifier, otherwise the shortcut would fire while typing.
            guard carbonModifiers != 0 else { return nil }
            keyCode = UInt32(event.keyCode)
            modifiers = carbonModifiers
            stop()
            onChange()
            return nil
        }
    }

    private func stop() {
        isRecording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

enum HotKeyFormatter {
    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }

    static func describe(keyCode: UInt32, modifiers: UInt32) -> String {
        var result = ""
        if modifiers & UInt32(controlKey) != 0 { result += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { result += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { result += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { result += "⌘" }
        return result + keyName(for: keyCode)
    }

    private static func keyName(for keyCode: UInt32) -> String {
        // Ask the current keyboard layout what this key produces, so the label is right
        // on non-QWERTY layouts too.
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              let layoutData = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return "?"
        }
        let data = Unmanaged<CFData>.fromOpaque(layoutData).takeUnretainedValue() as Data
        var deadKeyState: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)

        let status = data.withUnsafeBytes { raw -> OSStatus in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return -1 }
            return UCKeyTranslate(layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0,
                                  UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit),
                                  &deadKeyState, characters.count, &length, &characters)
        }
        guard status == noErr, length > 0 else { return "?" }
        return String(utf16CodeUnits: characters, count: length).uppercased()
    }
}
#endif
