import AppKit
import SwiftUI

/// Nexwall: living wallpaper, as a feature of Nex rather than an app of its own.
///
/// Motionwall shipped as a standalone app with its own `@main`, its own menu bar
/// item and its own updater. Inside Nex the app already owns all three, so this
/// keeps only the part that is actually the feature: one `AppModel` (which starts
/// playback the moment it exists, if the person left it enabled) and one window to
/// manage it from.
@MainActor
final class NexwallService: ObservableObject {
    static let shared = NexwallService()

    /// Built on demand. Creating it starts playback, so it is deliberately not
    /// made until the feature is switched on — a person who never turns Nexwall
    /// on never pays for a video decoder.
    @Published private(set) var model: AppModel?
    @Published private(set) var isWindowOpen = false
    /// Why playback is being held back, when it is. Shown in the panel.
    @Published private(set) var blockedReason: String?

    /// The standalone app this feature came from. Both write the same
    /// library on disk, and two writers on one `library.json` corrupt it, so
    /// Nexwall stands down while that app is running rather than racing it.
    static let standaloneBundleID = "krd.nexdev.motionwall"
    static var standaloneIsRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: standaloneBundleID).isEmpty
    }

    private var window: NSWindow?
    private let hotkey = QuickToolHotkey(id: 62)

    private init() {
        hotkey.onPress = { [weak self] in self?.togglePlayback() }
    }

    /// The shortcut's job: flip playback without opening anything.
    func togglePlayback() {
        guard let model else { return }
        model.setEnabled(!model.isEnabled)
    }

    // MARK: Lifecycle

    func syncWithPreferences() {
        // A design render draws the panel offscreen; it must not put real
        // wallpaper windows on the person's desktop while it does.
        guard !UISnapshot.isRunning else { return }
        guard AppFeature.nexwall.isAvailable else { return suspend() }
        if Self.standaloneIsRunning {
            blockedReason = "Motionwall is open. Quit it to let Nexwall use the library — they share it, and two writers would corrupt it."
            suspend()
            return
        }
        blockedReason = nil
        if model == nil { model = AppModel() }
        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: DefaultsKey.nexwallShortcutEnabled) as? Bool ?? true
        _ = hotkey.sync(enabled: enabled,
                        shortcut: GlobalShortcut.saved(for: DefaultsKey.nexwallShortcut, fallback: .nexwallDefault))
    }

    /// Stops playback and puts the window away, leaving the library untouched.
    func suspend() {
        hotkey.unregister()
        model?.setEnabled(false)
        hide()
        model = nil
    }

    // MARK: The window

    func toggle() { isWindowOpen ? hide() : show() }

    func show() {
        syncWithPreferences()
        guard let model else { return }
        let window = ensureWindow(model: model)
        NSApp.activate(ignoringOtherApps: true)
        // A frame saved while a second display was attached can sit entirely
        // off-screen once that display is gone: the window exists and nothing is
        // visible. Recentre rather than trust the restored frame.
        if !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(window.frame) }) {
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
        isWindowOpen = true
    }

    func hide() {
        window?.orderOut(nil)
        isWindowOpen = false
    }

    private func ensureWindow(model: AppModel) -> NSWindow {
        if let window { return window }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0,
                                                  width: NexwallStyle.windowWidth,
                                                  height: NexwallStyle.windowHeight),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered,
                              defer: false)
        window.title = "Nexwall"
        window.isReleasedWhenClosed = false
        window.center()
        window.contentViewController = NSHostingController(
            rootView: MainWindow().environment(model)
        )
        self.window = window
        return window
    }
}
