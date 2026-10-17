import AppKit
import Combine

/// The runtime around the vault: the hotkey that opens the picker, the
/// auto-lock, and copying a secret so that it leaves the clipboard again.
@MainActor
final class PasswordsService: ObservableObject {
    static let shared = PasswordsService()

    @Published private(set) var shortcutRegistrationFailed = false
    /// Set for a moment after a copy, so the panel can say so.
    @Published private(set) var copiedLabel: String?

    // 25 and up belong to the screen capture tools, which hand out ids from
    // that number; 70 sits clear of every hand-assigned and generated range.
    private let hotkey = QuickToolHotkey(id: 70)
    private var lockTimer: Timer?
    private var lastActivity = Date()
    private var observers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []
    private var stateSink: AnyCancellable?
    private var clearWork: DispatchWorkItem?
    private static let screenLockNotification = Notification.Name("com.apple.screenIsLocked")

    private init() {
        hotkey.onPress = { [weak self] in self?.togglePanel() }
        stateSink = PasswordsStore.shared.$state.sink { [weak self] state in
            self?.syncLockTimer(state: state)
        }
    }

    var isAvailable: Bool {
        AppFeature.passwords.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.passwordsEnabled)
    }

    func syncWithPreferences() {
        let enabled = isAvailable
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.passwordsShortcut, fallback: .passwordsDefault)
        shortcutRegistrationFailed = !hotkey.sync(enabled: enabled, shortcut: shortcut)
        if enabled {
            installObservers()
        } else {
            removeObservers()
            PasswordsPanelService.shared.hide()
            PasswordsStore.shared.lock()
        }
        syncLockTimer(state: PasswordsStore.shared.state)
    }

    func suspend() {
        hotkey.unregister()
        removeObservers()
        PasswordsPanelService.shared.hide()
        PasswordsStore.shared.lock()
    }

    /// Every fill, copy or unlock resets the idle clock.
    func noteActivity() {
        lastActivity = Date()
    }

    private func togglePanel() {
        guard isAvailable else { return }
        noteActivity()
        // Apple's Passwords app cannot be read by other apps; the shortcut
        // brings it up instead, and its own AutoFill does the rest.
        if PasswordsSource.current() == .apple {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Passwords.app"))
            return
        }
        PasswordsPanelService.shared.toggle()
    }

    // MARK: - Auto-lock

    private func syncLockTimer(state: VaultState) {
        lockTimer?.invalidate()
        lockTimer = nil
        guard state == .unlocked else { return }
        noteActivity()
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkIdle() }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        lockTimer = timer
    }

    private func checkIdle() {
        let minutes = UserDefaults.standard.integer(forKey: DefaultsKey.passwordsLockTimeoutMinutes)
        let panelVisible = PasswordsPanelService.shared.isVisible
        if panelVisible { noteActivity() }
        if PasswordsLockPolicy.shouldLock(lastActivity: lastActivity, now: Date(), timeoutMinutes: minutes,
                                          panelVisible: panelVisible) {
            lockNow()
        }
    }

    private func lockNow() {
        PasswordsPanelService.shared.hide()
        PasswordsStore.shared.lock()
    }

    private func installObservers() {
        guard observers.isEmpty else { return }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.handle(.willSleep) }
        })
        distributedObservers.append(DistributedNotificationCenter.default().addObserver(
            forName: Self.screenLockNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.handle(.screenLocked) }
        })
    }

    private func removeObservers() {
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        for observer in distributedObservers { DistributedNotificationCenter.default().removeObserver(observer) }
        observers.removeAll()
        distributedObservers.removeAll()
    }

    private func handle(_ event: PasswordsLockPolicy.Event) {
        let defaults = UserDefaults.standard
        if PasswordsLockPolicy.locks(on: event,
                                     lockOnSleep: defaults.bool(forKey: DefaultsKey.passwordsLockOnSleep),
                                     lockOnScreenLock: defaults.bool(forKey: DefaultsKey.passwordsLockOnScreenLock)) {
            lockNow()
        }
    }

    // MARK: - Copying

    /// Puts a secret on the clipboard, keeps it out of the history, and takes
    /// it back after `PasswordsClipboardPolicy.clearAfter` unless something
    /// else was copied since.
    func copy(_ value: String, label: String) {
        noteActivity()
        clearWork?.cancel()
        GeneralPasteboardAccess.shared.async { () -> Int in
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(value, forType: .string)
            return pasteboard.changeCount
        } then: { [weak self] changeCount in
            ClipboardHistoryService.shared.ignoreNextChange(upTo: changeCount)
            self?.copiedLabel = label
            let work = DispatchWorkItem { [weak self] in
                GeneralPasteboardAccess.shared.async { () -> Int? in
                    let pasteboard = NSPasteboard.general
                    guard pasteboard.changeCount == changeCount else { return nil }
                    pasteboard.clearContents()
                    return pasteboard.changeCount
                } then: { cleared in
                    if let cleared { ClipboardHistoryService.shared.ignoreNextChange(upTo: cleared) }
                    self?.copiedLabel = nil
                }
            }
            self?.clearWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + PasswordsClipboardPolicy.clearAfter, execute: work)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                if self?.copiedLabel == label { self?.copiedLabel = nil }
            }
        }
    }
}
