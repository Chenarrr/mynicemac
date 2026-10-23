import AppKit
import SwiftUI

/// Wallpaper: living wallpapers, as a feature of Nex rather than an app of its own.
///
/// It began as a standalone app with its own `@main`, menu bar item and updater.
/// Inside Nex the app already owns all three, so this keeps only the part that is
/// actually the feature: one `AppModel` (which starts playback the moment it exists,
/// if the person left it enabled), managed from Settings › Wallpaper.
@MainActor
final class NexwallService: ObservableObject {
    static let shared = NexwallService()

    /// Built on demand. Creating it starts playback, so it is deliberately not
    /// made until the feature is switched on — a person who never turns
    /// Wallpaper on never pays for a video decoder.
    @Published private(set) var model: AppModel?
    /// Why playback is being held back, when it is. Shown in the panel.
    @Published private(set) var blockedReason: String?

    /// The standalone app this feature came from. Both write the same
    /// library on disk, and two writers on one `library.json` corrupt it, so
    /// Wallpaper asks it to quit and takes over once it has.
    static let standaloneBundleID = "krd.nexdev.motionwall"
    static var standaloneApps: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: standaloneBundleID)
    }

    private let hotkey = QuickToolHotkey(id: 62)
    private var takeoverObserver: NSObjectProtocol?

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
        let standalone = Self.standaloneApps
        if !standalone.isEmpty {
            // One app: the standalone one is asked to quit, and Wallpaper
            // starts the moment it has, on the same library.
            blockedReason = "Taking over from the standalone wallpaper app…"
            suspend()
            watchTakeover()
            standalone.forEach { $0.terminate() }
            return
        }
        blockedReason = nil
        if model == nil { model = AppModel() }
        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: DefaultsKey.nexwallShortcutEnabled) as? Bool ?? true
        _ = hotkey.sync(enabled: enabled,
                        shortcut: GlobalShortcut.saved(for: DefaultsKey.nexwallShortcut, fallback: .nexwallDefault))
    }

    private func watchTakeover() {
        guard takeoverObserver == nil else { return }
        takeoverObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.bundleIdentifier == Self.standaloneBundleID else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                if let observer = self.takeoverObserver {
                    NSWorkspace.shared.notificationCenter.removeObserver(observer)
                }
                self.takeoverObserver = nil
                self.syncWithPreferences()
            }
        }
    }

    /// Stops playback, leaving the library and the person's own play or
    /// pause choice untouched: installed again, it carries on as it was.
    func suspend() {
        hotkey.unregister()
        model?.controller.stop()
        model = nil
    }

    // MARK: Settings

    /// Wallpaper lives in Settings, with everything else Nex does.
    func show() {
        syncWithPreferences()
        SettingsRouter.shared.page = .wallpaper
        appDelegate()?.openSettingsWindow()
    }
}
