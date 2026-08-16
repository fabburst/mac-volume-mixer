//
//  AppDelegate.swift
//  MacVolumeMixer
//
//  Created by Meer Patel on 8/6/26.
//

#if os(macOS)
import AppKit
import SwiftUI
import Combine
import Carbon.HIToolbox

/// A nonactivating panel that can still become key, so SwiftUI controls
/// (like the drag-to-set rows) can track mouse drags without the app stealing focus.
final class FloatingPanel: NSPanel {
    /// Called on Escape. The panel no longer dismisses itself when focus moves elsewhere,
    /// so it needs a deliberate way out besides the hotkey.
    var onCancel: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

/// Owns the floating "island" panel: no Dock icon, summoned from a screen edge with a
/// global hotkey, and persists in the background as a menu bar agent.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: FloatingPanel?
    private var settingsWindow: NSWindow?
    private var hotKey: HotKey?
    private var statusItem: NSStatusItem?
    private var scrollMonitor: Any?
    private var cancellables = Set<AnyCancellable>()

    let mixer = ProcessAudioMixer()
    private let prefs = Preferences.shared
    private let updates = UpdateChecker()
    private var isVisible = false

    private let panelWidth: CGFloat = 344
    private let panelHeight: CGFloat = 520
    private let edgeMargin: CGFloat = 14

    /// Weak back-reference used by the DEBUG-only signal handlers below.
    private static weak var current: AppDelegate?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.current = self
        #if DEBUG
        // Lets a development build be driven without clicking: `kill -USR1 <pid>` toggles
        // the panel, `-USR2` opens settings.
        signal(SIGUSR1) { _ in
            DispatchQueue.main.async { AppDelegate.current?.toggle() }
        }
        signal(SIGUSR2) { _ in
            DispatchQueue.main.async { AppDelegate.current?.openSettings() }
        }
        #endif

        NSApp.setActivationPolicy(.accessory)
        setupPanel()
        setupStatusItem()
        setupScrollToAdjust()
        registerHotKey()

        // Mark the menu bar icon when an update lands, so it's noticeable without the
        // user opening the menu to look.
        updates.$availableUpdate
            .receive(on: RunLoop.main)
            .sink { [weak self] update in
                guard let button = self?.statusItem?.button else { return }
                button.image = NSImage(
                    systemSymbolName: update == nil ? "slider.horizontal.3" : "slider.horizontal.3.badge.exclamationmark",
                    accessibilityDescription: update == nil ? "Mac Volume Mixer" : String(localized: "Mac Volume Mixer, update available"))
                button.toolTip = update.map { String(localized: "Mac Volume Mixer \($0.version) is available") }
            }
            .store(in: &cancellables)

        // Activating another app, or switching Space, can order its windows above ours,
        // so re-assert the panel's position on both.
        for name in [NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.activeSpaceDidChangeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: name, object: nil, queue: .main
            ) { _ in
                Task { @MainActor [weak self] in
                    guard let self, self.isVisible else { return }
                    self.panel?.orderFrontRegardless()
                }
            }
        }
    }

    // MARK: - Panel

    private func setupPanel() {
        guard let screen = NSScreen.main else { return }
        let frame = frames(on: screen).hidden

        let panel = FloatingPanel(contentRect: frame,
                                  styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // `.floating` only clears ordinary windows; other apps' own floating panels (video
        // picture-in-picture, overlays, other menu bar utilities) sit at the same level and
        // could cover the mixer. `.screenSaver` sits above all of them, including the menu
        // bar and Dock, which is what "always on top" has to mean to be useful.
        panel.level = .screenSaver
        // `.transient` rather than `.stationary`: a stationary window stays on screen during
        // Mission Control, where it draws above the thumbnails but never receives the mouse,
        // so dragging a slider silently rearranges windows instead. Transient hides the
        // panel for the duration, which is both correct and what you'd expect.
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // Always dark, regardless of the system light/dark setting.
        panel.appearance = NSAppearance(named: .darkAqua)

        panel.onCancel = { [weak self] in self?.hide() }

        NotificationCenter.default.addObserver(
            self, selector: #selector(panelDidResignKey),
            name: NSWindow.didResignKeyNotification, object: panel)

        let hosting = NSHostingView(rootView: ContentView(mixer: mixer))
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting

        self.panel = panel
    }

    // MARK: - Menu bar

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: "Mac Volume Mixer")

        let menu = NSMenu()
        menu.delegate = self

        let toggleItem = NSMenuItem(title: String(localized: "Show Mixer"), action: #selector(toggleFromMenu), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let pinItem = NSMenuItem(title: String(localized: "Hide When Clicking Away"), action: #selector(togglePin), keyEquivalent: "")
        pinItem.target = self
        pinItem.tag = MenuTag.pin.rawValue
        menu.addItem(pinItem)

        let duckItem = NSMenuItem(title: String(localized: "Duck During Calls"), action: #selector(toggleDuck), keyEquivalent: "")
        duckItem.target = self
        duckItem.tag = MenuTag.duck.rawValue
        menu.addItem(duckItem)

        menu.addItem(.separator())

        let profilesItem = NSMenuItem(title: String(localized: "Profiles"), action: nil, keyEquivalent: "")
        profilesItem.tag = MenuTag.profiles.rawValue
        profilesItem.submenu = NSMenu()
        menu.addItem(profilesItem)

        let saveProfileItem = NSMenuItem(title: String(localized: "Save Current as Profile…"), action: #selector(saveProfile), keyEquivalent: "")
        saveProfileItem.target = self
        menu.addItem(saveProfileItem)

        let settingsItem = NSMenuItem(title: String(localized: "Settings…"), action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        // Only shown once an update actually exists; hidden the rest of the time.
        let updateItem = NSMenuItem(title: "", action: #selector(openReleasePage), keyEquivalent: "")
        updateItem.target = self
        updateItem.tag = MenuTag.update.rawValue
        updateItem.isHidden = true
        menu.addItem(updateItem)

        let quitItem = NSMenuItem(title: String(localized: "Quit Mac Volume Mixer"), action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        self.statusItem = item
    }

    private enum MenuTag: Int {
        case pin = 1, duck = 2, profiles = 3, update = 4
    }

    /// Scrolling over the menu bar icon nudges the frontmost app's volume without
    /// opening the panel at all.
    private func setupScrollToAdjust() {
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, let button = self.statusItem?.button, event.window == button.window else {
                return event
            }
            let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 400 : event.scrollingDeltaY / 40
            guard delta != 0 else { return nil }
            self.mixer.adjustVolume(bundleID: nil, by: Double(delta))
            return nil
        }
    }

    @objc private func toggleFromMenu() { toggle() }
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func openReleasePage() { updates.openReleasePage() }

    @objc private func togglePin() {
        prefs.hideOnClickAway.toggle()
    }

    @objc private func toggleDuck() {
        prefs.autoDuckEnabled.toggle()
    }

    @objc private func applyProfile(_ sender: NSMenuItem) {
        guard let profile = prefs.profiles.first(where: { $0.name == sender.title }) else { return }
        mixer.applyProfile(profile)
    }

    /// Prompts for a name and snapshots every app's current volume.
    @objc private func saveProfile() {
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.messageText = String(localized: "Save Profile")
        alert.informativeText = String(localized: "Stores the current volume of every app so you can restore it later.")
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Cancel"))

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.placeholderString = String(localized: "Profile name")
        field.stringValue = String(localized: "Profile \(prefs.profiles.count + 1)")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }

        prefs.profiles.removeAll { $0.name == name }
        prefs.profiles.append(Profile(name: name, volumes: mixer.currentVolumesForProfile()))
    }

    /// Hosts `SettingsView` in a window built here rather than in SwiftUI's `Settings`
    /// scene: that scene never materialises a window in an `.accessory` app, so the menu
    /// item would silently do nothing. The window is styled to match the scene's output.
    @objc private func openSettings() {
        if let settingsWindow {
            NSApp.activate(ignoringOtherApps: true)
            settingsWindow.makeKeyAndOrderFront(nil)
            return
        }

        let view = SettingsView(mixer: mixer) { [weak self] in self?.registerHotKey() }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 340),
                              styleMask: [.titled, .closable],
                              backing: .buffered, defer: false)
        window.title = String(localized: "Settings")
        window.contentView = NSHostingView(rootView: view)
        window.center()
        window.isReleasedWhenClosed = false
        settingsWindow = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func panelDidResignKey() {
        guard isVisible, prefs.hideOnClickAway else { return }
        hide()
    }

    // MARK: - Hotkey

    func registerHotKey() {
        // Carbon consumes the keystroke, so it never reaches the focused app — and unlike
        // an NSEvent global monitor it needs no Accessibility permission.
        hotKey = nil
        hotKey = HotKey(keyCode: prefs.hotKeyCode, modifiers: prefs.hotKeyModifiers) { [weak self] in
            self?.toggle()
        }
    }

    // MARK: - Show / hide

    /// Panel geometry: a floating island, vertically centred and inset from the
    /// configured screen edge.
    private func frames(on screen: NSScreen) -> (hidden: NSRect, visible: NSRect) {
        let area = screen.visibleFrame
        let originY = area.midY - panelHeight / 2
        switch prefs.panelEdge {
        case .right:
            // Start fully offscreen so the slide reads as coming from beyond the edge.
            return (NSRect(x: area.maxX + 8, y: originY, width: panelWidth, height: panelHeight),
                    NSRect(x: area.maxX - panelWidth - edgeMargin, y: originY, width: panelWidth, height: panelHeight))
        case .left:
            return (NSRect(x: area.minX - panelWidth - 8, y: originY, width: panelWidth, height: panelHeight),
                    NSRect(x: area.minX + edgeMargin, y: originY, width: panelWidth, height: panelHeight))
        }
    }

    private func toggle() {
        isVisible ? hide() : show()
    }

    private func show() {
        // Prefer the screen the cursor is on, so it appears where the user is looking.
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
            ?? NSScreen.main
        guard let panel, let screen else { return }
        let (hidden, visible) = frames(on: screen)

        panel.setFrame(hidden, display: false)
        panel.alphaValue = 0
        // Re-assert on every show: AppKit lowers the level back to the pop-up-menu range
        // when the collection behaviour is applied, so setting it once at construction
        // does not stick.
        panel.level = .screenSaver
        panel.makeKeyAndOrderFront(nil)
        // `makeKeyAndOrderFront` only orders within the active app; as a background agent
        // we're usually not it, so force the panel in front of everything regardless.
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.42
            // Control point y > 1 overshoots slightly, so the panel glides a touch past its
            // resting position and settles — a spring feel plain ease-out can't give.
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 1.35, 0.35, 1)
            panel.animator().setFrame(visible, display: true)
            panel.animator().alphaValue = 1
        }
        isVisible = true
        mixer.setPanelVisible(true)
    }

    private func hide() {
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        let (hidden, _) = frames(on: screen)
        isVisible = false

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0, 0.9, 0.5)
            panel.animator().setFrame(hidden, display: true)
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self, weak panel] in
            panel?.orderOut(nil)
            // AppKit runs this on the main thread, but the closure is nonisolated, so state
            // the isolation rather than hopping — a Task would land after a later show().
            MainActor.assumeIsolated {
                // Only once it is actually off screen, so meters stay live through the
                // slide-out, and not at all if a show() raced in while it was running.
                guard let self, !self.isVisible else { return }
                self.mixer.setPanelVisible(false)
            }
        })
    }
}

extension AppDelegate: NSMenuDelegate {
    /// Rebuild the dynamic bits right before the menu is shown, so state is never stale.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.item(withTag: MenuTag.pin.rawValue)?.state = prefs.hideOnClickAway ? .on : .off
        menu.item(withTag: MenuTag.duck.rawValue)?.state = prefs.autoDuckEnabled ? .on : .off

        if let updateItem = menu.item(withTag: MenuTag.update.rawValue) {
            if let update = updates.availableUpdate {
                updateItem.title = String(localized: "Update to \(update.version)…")
                updateItem.isHidden = false
            } else {
                updateItem.isHidden = true
            }
        }

        guard let profilesItem = menu.item(withTag: MenuTag.profiles.rawValue) else { return }
        let submenu = NSMenu()
        if prefs.profiles.isEmpty {
            let empty = NSMenuItem(title: String(localized: "No profiles yet"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            submenu.addItem(empty)
        } else {
            for profile in prefs.profiles {
                let item = NSMenuItem(title: profile.name, action: #selector(applyProfile(_:)), keyEquivalent: "")
                item.target = self
                submenu.addItem(item)
            }
        }
        profilesItem.submenu = submenu
    }
}
#endif
