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

    private var window: NSWindow?

    private init() {}

    // MARK: Lifecycle

    func syncWithPreferences() {
        guard AppFeature.nexwall.isAvailable else { return suspend() }
        if model == nil { model = AppModel() }
    }

    /// Stops playback and puts the window away, leaving the library untouched.
    func suspend() {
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
