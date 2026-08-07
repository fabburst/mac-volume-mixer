//
//  Preferences.swift
//  Fader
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
    var label: String { self == .left ? "Left" : "Right" }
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

    /// Off by default: the panel stays put until it is explicitly dismissed, rather than
    /// vanishing the moment focus moves to another window.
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

    private init() {
        appSettings = Preferences.load([String: AppSettings].self, forKey: Key.apps) ?? [:]
        profiles = Preferences.load([Profile].self, forKey: Key.profiles) ?? []

        let storedCode = defaults.integer(forKey: Key.hotKeyCode)
        hotKeyCode = storedCode == 0 ? UInt32(kVK_ANSI_B) : UInt32(storedCode)

        let storedModifiers = defaults.integer(forKey: Key.hotKeyModifiers)
        hotKeyModifiers = storedModifiers == 0 ? UInt32(optionKey | cmdKey) : UInt32(storedModifiers)

        panelEdge = PanelEdge(rawValue: defaults.string(forKey: Key.panelEdge) ?? "") ?? .right
        hideOnClickAway = defaults.bool(forKey: Key.hideOnClickAway)
        autoDuckEnabled = defaults.object(forKey: Key.autoDuck) as? Bool ?? false
        duckLevel = defaults.object(forKey: Key.duckLevel) as? Double ?? 0.25
        hideFinderEnabled = defaults.object(forKey: Key.hideFinder) as? Bool ?? false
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
