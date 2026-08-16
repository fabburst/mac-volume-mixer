//
//  Preferences.swift
//  MacVolumeMixer
//
//  Created by Meer Patel on 8/6/26.
//

import Foundation
import Combine
import Carbon.HIToolbox

/// Which screen edge the panel slides in from.
enum PanelEdge: String, CaseIterable, Identifiable {
    case left, right
    var id: String { rawValue }
    var label: String { self == .left ? String(localized: "Left") : String(localized: "Right") }
}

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

/// Per-app state that should survive relaunches.
struct AppSettings: Codable {
    var volume: Double = 0.75
    var isMuted: Bool = false
    /// Output device UID, or nil for the system default.
    var outputDeviceUID: String?
}

/// A named set of volumes that can be applied in one go.
struct Profile: Codable, Identifiable, Hashable {
    var id: String { name }
    var name: String
    var volumes: [String: Double]
}

/// Small `UserDefaults`-backed store. Deliberately plain: every setting is read/written
/// through here so persistence stays in one place.
@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()

    private let defaults = UserDefaults.standard

    private enum Key {
        static let apps = "apps"
        static let profiles = "profiles"
        static let hotKeyCode = "hotKeyCode"
        static let hotKeyModifiers = "hotKeyModifiers"
        static let panelEdge = "panelEdge"
        static let hideOnClickAway = "hideOnClickAway"
        static let autoDuck = "autoDuck"
        static let duckLevel = "duckLevel"
        static let hideFinder = "hideFinder"
        static let monochromeIcons = "monochromeIcons"
        static let language = "language"
    }

    @Published var appSettings: [String: AppSettings] {
        didSet { save(appSettings, forKey: Key.apps) }
    }

    @Published var profiles: [Profile] {
        didSet { save(profiles, forKey: Key.profiles) }
    }

    @Published var hotKeyCode: UInt32 {
        didSet { defaults.set(Int(hotKeyCode), forKey: Key.hotKeyCode) }
    }

    @Published var hotKeyModifiers: UInt32 {
        didSet { defaults.set(Int(hotKeyModifiers), forKey: Key.hotKeyModifiers) }
    }

    @Published var panelEdge: PanelEdge {
        didSet { defaults.set(panelEdge.rawValue, forKey: Key.panelEdge) }
    }

    @Published var hideOnClickAway: Bool {
        didSet { defaults.set(hideOnClickAway, forKey: Key.hideOnClickAway) }
    }

    @Published var autoDuckEnabled: Bool {
        didSet { defaults.set(autoDuckEnabled, forKey: Key.autoDuck) }
    }

    /// Multiplier applied to other apps while a comms app is talking.
    @Published var duckLevel: Double {
        didSet { defaults.set(duckLevel, forKey: Key.duckLevel) }
    }

    /// Finder is always running, so it always shows up in the mixer unless hidden.
    @Published var hideFinderEnabled: Bool {
        didSet { defaults.set(hideFinderEnabled, forKey: Key.hideFinder) }
    }

    /// Renders every app icon as a plain white silhouette instead of its real colors,
    /// for users who want the whole panel colorless like the system volume HUD.
    @Published var monochromeIconsEnabled: Bool {
        didSet { defaults.set(monochromeIconsEnabled, forKey: Key.monochromeIcons) }
    }

    /// Overrides the app's localization. Applying it relaunches the app, so this only
    /// stores the choice — `LanguageSwitcher` performs the switch.
    @Published var language: AppLanguage {
        didSet { defaults.set(language.rawValue, forKey: Key.language) }
    }

    private init() {
        appSettings = Preferences.load([String: AppSettings].self, forKey: Key.apps) ?? [:]
        profiles = Preferences.load([Profile].self, forKey: Key.profiles) ?? []

        let storedCode = defaults.integer(forKey: Key.hotKeyCode)
        hotKeyCode = storedCode == 0 ? UInt32(kVK_ANSI_B) : UInt32(storedCode)

        let storedModifiers = defaults.integer(forKey: Key.hotKeyModifiers)
        hotKeyModifiers = storedModifiers == 0 ? UInt32(optionKey | cmdKey) : UInt32(storedModifiers)

        panelEdge = PanelEdge(rawValue: defaults.string(forKey: Key.panelEdge) ?? "") ?? .right
        // On by default: the panel gets out of the way once you click back into your work.
        hideOnClickAway = defaults.object(forKey: Key.hideOnClickAway) as? Bool ?? true
        autoDuckEnabled = defaults.object(forKey: Key.autoDuck) as? Bool ?? false
        duckLevel = defaults.object(forKey: Key.duckLevel) as? Double ?? 0.25
        hideFinderEnabled = defaults.object(forKey: Key.hideFinder) as? Bool ?? false
        monochromeIconsEnabled = defaults.object(forKey: Key.monochromeIcons) as? Bool ?? false
        language = AppLanguage(rawValue: defaults.string(forKey: Key.language) ?? "") ?? .system
    }

    func settings(for bundleID: String) -> AppSettings {
        appSettings[bundleID] ?? AppSettings()
    }

    func update(_ bundleID: String, _ mutate: (inout AppSettings) -> Void) {
        var settings = appSettings[bundleID] ?? AppSettings()
        mutate(&settings)
        appSettings[bundleID] = settings
    }

    // MARK: - Coding helpers

    private func save<T: Encodable>(_ value: T, forKey key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }

    private static func load<T: Decodable>(_ type: T.Type, forKey key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
