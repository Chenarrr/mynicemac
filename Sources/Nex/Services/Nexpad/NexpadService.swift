import AppKit
import Combine

/// Nexpad: the app grid, built from Sources/Nexpad and bundled as
/// Contents/Helpers/Nexpad.app. Nex owns the shortcut and the optional menu
/// bar button and asks it to show. Opening the helper while it runs is a
/// reopen, which Nexpad treats as a toggle, so one call both shows and hides.
@MainActor
final class NexpadService: ObservableObject {
    static let shared = NexpadService()

    /// Set when macOS refused the shortcut because another app holds it.
    @Published private(set) var shortcutRegistrationFailed = false

    private let hotkey = QuickToolHotkey(id: 61)
    private var statusItem: NSStatusItem?

    /// The bundled grid, or nil on a build made without Xcode.
    static var helperURL: URL? {
        let url = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Nexpad.app")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private init() {
        hotkey.onPress = { [weak self] in self?.toggle() }
    }

    /// Started in the background at launch, so the first press shows the
    /// grid at once instead of waiting for the helper to come up.
    private func prewarm() {
        guard let url = Self.helperURL, runningHelper == nil else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.arguments = ["--background"]
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    // MARK: Lifecycle

    func syncWithPreferences() {
        guard AppFeature.nexpad.isAvailable else {
            suspend()
            return
        }
        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: DefaultsKey.nexpadShortcutEnabled) as? Bool ?? true
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.nexpadShortcut, fallback: .nexpadDefault)
        shortcutRegistrationFailed = !hotkey.sync(enabled: enabled, shortcut: shortcut)
        syncStatusItem()
        prewarm()
    }

    /// Feature off or app quitting: the helper has no reason to outlive us.
    func suspend() {
        hotkey.unregister()
        removeStatusItem()
        runningHelper?.terminate()
    }

    // MARK: Showing

    func toggle() { show() }

    func show() {
        guard let url = Self.helperURL else {
            NSSound.beep()
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            if error != nil { DispatchQueue.main.async { NSSound.beep() } }
        }
    }

    private var runningHelper: NSRunningApplication? {
        guard let url = Self.helperURL else { return nil }
        return NSWorkspace.shared.runningApplications.first { $0.bundleURL == url }
    }

    // MARK: Menu bar button

    private func syncStatusItem() {
        let wanted = UserDefaults.standard.object(forKey: DefaultsKey.nexpadMenuBarButton) as? Bool ?? false
        guard wanted else { return removeStatusItem() }
        guard statusItem == nil else { return }
        guard let item = NexStatusBar.item(withLength: NSStatusItem.squareLength) else { return }
        item.autosaveName = "nex.nexpad"
        item.behavior = []
        item.isVisible = true
        item.button?.image = NSImage(systemSymbolName: "square.grid.3x3.fill",
                                     accessibilityDescription: "Nexpad")
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem = item
    }

    private func removeStatusItem() {
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
    }

    @objc private func statusItemClicked() {
        let event = NSApp.currentEvent
        guard event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true,
              let button = statusItem?.button else { return toggle() }
        StatusItemMenu.show(from: button, items: [
            .init(title: "Open Nexpad") { [weak self] in self?.toggle() },
        ], settingsPage: .desktop, hide: {
            UserDefaults.standard.set(false, forKey: DefaultsKey.nexpadMenuBarButton)
            NexpadService.shared.syncWithPreferences()
        })
    }
}
