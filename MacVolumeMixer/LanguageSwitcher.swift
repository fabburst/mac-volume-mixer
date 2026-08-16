//
//  LanguageSwitcher.swift
//  MacVolumeMixer
//

#if os(macOS)
import AppKit

/// Applies a language choice by overriding `AppleLanguages` and relaunching.
///
/// macOS resolves which localization a bundle uses once, at launch, so a restart is what
/// makes a new language reach SwiftUI views and AppKit menus alike. Switching in place
/// would instead mean routing every string through a per-language bundle lookup for the
/// lifetime of the app, to save one restart on an action users perform rarely.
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

    /// Starts the replacement instance before terminating this one, so the menu bar item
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
