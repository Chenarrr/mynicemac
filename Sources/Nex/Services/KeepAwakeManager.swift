
import AppKit
import Carbon.HIToolbox
import Combine
import IOKit.ps
import IOKit.pwr_mgt

/// Core of the energy feature: manages "keep awake" sessions through IOKit power
/// assertions, the closed-lid mode (pmset disablesleep, administrator password)
/// and the battery protection watchdog.
final class KeepAwakeManager: ObservableObject {
    static let shared = KeepAwakeManager()

    enum EndReason { case manual, timer, battery, quit }
    enum SessionTrigger { case manual, automation }

    @Published private(set) var isActive = false
    @Published private(set) var endDate: Date? // nil = indefinite
    @Published private(set) var sessionTrigger: SessionTrigger?
    @Published private(set) var runningAppBundleIDs: [String] = []
    @Published private(set) var activeAutomationConditions = Set<KeepAwakeAutomationCondition>()
    @Published private(set) var clamshellActive = false
    @Published private(set) var passwordlessClamshell = false
    @Published private(set) var clamshellSetupInProgress = false
    @Published private(set) var clamshellSetupFailed = false

    /// What closing the lid does: sleep, stay awake with a display attached,
    /// or always stay awake.
    @Published var lidMode: LidCloseMode {
        didSet {
            guard lidMode != oldValue else { return }
            UserDefaults.standard.set(lidMode.rawValue, forKey: DefaultsKey.lidCloseMode)
            clamshellSetupFailed = false
            if lidMode == .sleep { clamshellSetupInProgress = false }
            syncAutomationMonitoring()
            syncBatteryWatch()
            applyClamshellPreference()
        }
    }

    /// Any choice but sleep needs the lid rule, and the watches that go with it.
    var clamshellPreferred: Bool { lidMode != .sleep || closedLidSession }

    /// fn+F4's session: awake with the lid closed until it is stopped,
    /// whatever the lid choice.
    @Published private(set) var closedLidSession = false

    /// The display reading the lid status uses.
    var externalDisplayAttached: Bool { externalDisplayConnectedNow() }

    /// Says so when a session ends on its own: its time ran out, or the
    /// battery ran low.
    var onSessionEnded: ((EndReason) -> Void)? = { reason in
        let strings = L10n.shared.s
        switch reason {
        case .timer:
            Notifier.post(title: strings.notifySessionEndedTitle, body: strings.notifySessionEndedBody)
        case .battery:
            Notifier.post(title: strings.notifyBatteryTitle, body: strings.notifyBatteryBody)
        default:
            break
        }
    }

    /// fn+F4 reaches apps as a plain F4 press; this hotkey makes it start
    /// and stop the closed-lid session.
    private let closedLidHotkey = QuickToolHotkey(id: 72)
    /// What was dimmed for the closed-lid session, to put back when it ends.
    private var closedLidDimmed: (display: CGDirectDisplayID?, brightness: Float, keyboardLightWasOn: Bool)?
    private var systemAssertion = IOPMAssertionID(0)
    private var displayAssertion = IOPMAssertionID(0)
    private var hasSystemAssertion = false
    private var hasDisplayAssertion = false
    private var endTimer: Timer?
    private var batteryTimer: Timer?
    private var mouseJiggleTimer: Timer?
    private var pendingMouseReturn: DispatchWorkItem?
    private var defaultsObserver: AnyCancellable?
    private var screenParametersObserver: NSObjectProtocol?
    private var screenLockObservers: [NSObjectProtocol] = []
    private var powerSourceRunLoopSource: CFRunLoopSource?
    private var runningAppsObservers: [NSObjectProtocol] = []
    private var automationEvaluationWorkItem: DispatchWorkItem?
    private var lastExternalDisplayConnected: Bool?
    private var screenLocked = false
    private var sessionPausedForScreenLock = false
    private var automationSuppressedUntilConditionsClear = false
    private var recoveryCompleted = false
    private var recoveryStarted = false
    private static let screenLockNotification = Notification.Name("com.apple.screenIsLocked")
    private static let screenUnlockNotification = Notification.Name("com.apple.screenIsUnlocked")
    /// Guards the closed-lid setup against an infinite retry loop: if `pmset
    /// disablesleep` keeps failing while the sudoers rule still checks out as
    /// installed, re-preparing would bounce here forever (and flicker the
    /// caption). One automatic re-acquire per user attempt, then we give up.
    private var clamshellSetupRetried = false
    /// A `pmset disablesleep 1` call already on its way. `clamshellActive`
    /// only flips in the completion handler, so without this a timer tick
    /// landing mid-call would fire a second one.
    private var clamshellRequestInFlight = false
    /// A reply to a settings change already waiting for the next run loop turn.
    private var preferenceSyncScheduled = false

    private init() {
        // The older on/off rule meant a display, or a running session.
        let stored = UserDefaults.standard.string(forKey: DefaultsKey.lidCloseMode).flatMap(LidCloseMode.init)
        lidMode = stored ?? (UserDefaults.standard.bool(forKey: DefaultsKey.clamshellPreferred) ? .display : .sleep)
        closedLidHotkey.onPress = { [weak self] in self?.toggleClosedLidSession() }
        refreshPasswordlessStatus()
        // Every settings write announces itself, including the ones made from
        // inside this class, so a burst folds into a single reply on the next
        // turn of the run loop rather than one full pass per write.
        defaultsObserver = NotificationCenter.default
            .publisher(for: UserDefaults.didChangeNotification)
            .sink { [weak self] _ in
                guard let self, !self.preferenceSyncScheduled else { return }
                self.preferenceSyncScheduled = true
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.preferenceSyncScheduled = false
                    self.syncWithPreferences()
                }
            }
    }

    /// Refreshes (in the background) whether the closed-lid sudoers rule is installed.
    func refreshPasswordlessStatus() {
        DispatchQueue.global(qos: .utility).async {
            let configured = Sudoers.isConfigured()
            DispatchQueue.main.async {
                self.passwordlessClamshell = configured
            }
        }
    }

    // MARK: - Session

    func toggle() {
        if isActive {
            if sessionTrigger == .automation || !currentMatchingAutomationConditions().isEmpty {
                automationSuppressedUntilConditionsClear = true
            }
            deactivate(reason: .manual)
        } else {
            activate(minutes: Defaults.sanitizedDefaultDuration(UserDefaults.standard.integer(forKey: DefaultsKey.defaultDuration)))
        }
    }

    /// Keep Awake leaving the hub ends any running session; everything else
    /// (saved duration, tint, shortcut setting) stays for its return.
    func syncWithFeatures() {
        guard AppFeature.keepAwake.isAvailable else {
            closedLidHotkey.unregister()
            stopAutomationMonitoring()
            if isActive { deactivate(reason: .manual) }
            if clamshellActive { disableClamshell(synchronous: false) }
            stopBatteryWatch()
            return
        }
        // Installed after a launch that never woke the manager: recovery
        // runs first and syncs once it is done.
        guard recoveryStarted else {
            recoverIfNeeded()
            return
        }
        syncWithPreferences()
    }

    func syncWithPreferences() {
        let hotkeyWanted = UserDefaults.standard.object(forKey: DefaultsKey.keepAwakeClosedLidHotkey) as? Bool ?? true
        closedLidHotkey.sync(enabled: hotkeyWanted,
                             shortcut: GlobalShortcut(keyCode: Int64(kVK_F4), modifiers: []))
        syncAutomationMonitoring()
        if isActive, !sessionPausedForScreenLock { applyAssertions() }
        syncMouseJiggleTimer()
        syncBatteryWatch()
        syncClamshell()
    }

    /// Called by automation controls so a deliberate preference change can
    /// resume evaluation after a manually stopped automatic session.
    func automationPreferencesDidChange() {
        automationSuppressedUntilConditionsClear = false
        syncWithPreferences()
    }

    /// `minutes <= 0` activates indefinitely.
    func activate(minutes: Int) {
        automationSuppressedUntilConditionsClear = false
        activate(minutes: minutes, trigger: .manual)
    }

    private func activate(minutes: Int, trigger: SessionTrigger) {
        guard AppFeature.keepAwake.isAvailable else { return }
        let minutes = Defaults.sanitizedDefaultDuration(minutes)
        endTimer?.invalidate()
        endTimer = nil
        syncScreenLockMonitoring()
        sessionPausedForScreenLock = screenLocked
            && UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakePauseWhenLocked)
        if !sessionPausedForScreenLock { applyAssertions() }
        sessionTrigger = trigger
        if trigger == .manual {
            activeAutomationConditions.removeAll()
        }
        isActive = true
        if minutes > 0 {
            let end = Date().addingTimeInterval(TimeInterval(minutes) * 60)
            endDate = end
            scheduleEnd(at: end)
        } else {
            endDate = nil
        }
        syncBatteryWatch()
        syncMouseJiggleTimer()
        applyClamshellPreference()
    }

    /// fn+F4: an indefinite session that keeps the Mac awake with the lid
    /// closed whatever the lid choice. Stopping it restores the choice.
    func startClosedLidSession() {
        closedLidSession = true
        activate(minutes: 0)
        dimForClosedLid()
    }

    /// fn+F4: a running session stops, otherwise the closed-lid one starts.
    func toggleClosedLidSession() {
        if isActive { deactivate(reason: .manual) } else { startClosedLidSession() }
    }

    /// A shut Mac needs no light: the built-in display goes to zero and the
    /// keyboard backlight off, so the battery lasts the job. Both come back
    /// when the session ends. Needs the Display feature for the panel; the
    /// keyboard light is skipped on a Mac that reports none.
    private func dimForClosedLid() {
        guard closedLidDimmed == nil else { return }
        let brightness = BrightnessService.shared
        // Both are read now, not from the last panel visit: the keyboard
        // light state is only refreshed when its own controls open.
        brightness.refreshKeyboardLight()
        let builtIn = BrightnessService.builtInBrightness()
        let keyboardWasOn = brightness.keyboardLightEnabled == true
        closedLidDimmed = (builtIn?.id, builtIn?.level ?? 1, keyboardWasOn)
        if let builtIn { BrightnessService.setBuiltInBrightness(0, for: builtIn.id) }
        if keyboardWasOn { brightness.setKeyboardLightEnabled(false) }
    }

    private func restoreAfterClosedLid() {
        guard let dimmed = closedLidDimmed else { return }
        closedLidDimmed = nil
        let brightness = BrightnessService.shared
        if let display = dimmed.display { BrightnessService.setBuiltInBrightness(dimmed.brightness, for: display) }
        if dimmed.keyboardLightWasOn { brightness.setKeyboardLightEnabled(true) }
    }

    func activateOnLaunchIfNeeded() {
        guard AppFeature.keepAwake.isAvailable,
              UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeAutoStart),
              !isActive else { return }
        activate(minutes: Defaults.sanitizedDefaultDuration(
            UserDefaults.standard.integer(forKey: DefaultsKey.defaultDuration)))
    }

    func extend(minutes: Int) {
        guard isActive, let current = endDate else { return }
        let newEnd = max(current, Date()).addingTimeInterval(TimeInterval(minutes) * 60)
        endDate = newEnd
        scheduleEnd(at: newEnd)
    }

    func deactivate(reason: EndReason) {
        let hadSession = isActive
        closedLidSession = false
        restoreAfterClosedLid()
        if reason == .quit {
            stopAutomationMonitoring()
        }
        endTimer?.invalidate()
        endTimer = nil
        endDate = nil
        releaseAssertions()
        sessionTrigger = nil
        activeAutomationConditions.removeAll()
        isActive = false
        sessionPausedForScreenLock = false
        if reason == .quit {
            if clamshellActive { disableClamshell(synchronous: true) }
            stopBatteryWatch()
        } else {
            // An attached external display outlives the session, so the sync
            // decides whether sleep really comes back on.
            syncClamshell()
            syncBatteryWatch()
        }
        stopMouseJiggleTimer()
        if hadSession, reason != .quit, reason != .manual {
            onSessionEnded?(reason)
        }
    }

    // MARK: - Automatic sessions

    private func syncAutomationMonitoring() {
        let available = AppFeature.keepAwake.isAvailable
        let selectedApps = Defaults.sanitizedBundleIdentifierList(
            UserDefaults.standard.stringArray(forKey: DefaultsKey.keepAwakeRunningAppBundleIDs) ?? [])
        if runningAppBundleIDs != selectedApps { runningAppBundleIDs = selectedApps }
        syncScreenLockMonitoring()
        let observeScreens = available
            && (UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeExternalDisplay)
                || clamshellPreferred)
        let observePower = available
            && UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeConnectedToPower)
        let observeRunningApps = available
            && UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeRunningApps)
            && !runningAppBundleIDs.isEmpty

        setScreenMonitoringEnabled(observeScreens)
        setPowerMonitoringEnabled(observePower)
        setRunningAppsMonitoringEnabled(observeRunningApps)
        setDownloadsMonitoringEnabled(available && UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeDownloads))
        evaluateAutomation()
    }

    private func syncScreenLockMonitoring() {
        let enabled = AppFeature.keepAwake.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakePauseWhenLocked)
        let center = DistributedNotificationCenter.default()

        if enabled {
            guard screenLockObservers.isEmpty else { return }
            screenLockObservers = [
                center.addObserver(forName: Self.screenLockNotification,
                                   object: nil, queue: .main) { [weak self] _ in
                    self?.screenLockStateDidChange(locked: true)
                },
                center.addObserver(forName: Self.screenUnlockNotification,
                                   object: nil, queue: .main) { [weak self] _ in
                    self?.screenLockStateDidChange(locked: false)
                },
            ]
            screenLocked = KeepAwakeAutomationSupport.isScreenLocked(
                sessionDictionary: CGSessionCopyCurrentDictionary() as? [String: Any]
            )
            syncSessionWithScreenLock()
        } else {
            guard !screenLockObservers.isEmpty else { return }
            for observer in screenLockObservers { center.removeObserver(observer) }
            screenLockObservers.removeAll()
            screenLocked = false
            syncSessionWithScreenLock()
        }
    }

    private func screenLockStateDidChange(locked: Bool) {
        guard screenLocked != locked else { return }
        screenLocked = locked
        syncSessionWithScreenLock()
        evaluateAutomation()
    }

    private func syncSessionWithScreenLock() {
        guard isActive else {
            sessionPausedForScreenLock = false
            return
        }
        let shouldPause = screenLocked
            && UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakePauseWhenLocked)
        guard shouldPause != sessionPausedForScreenLock else { return }

        if shouldPause {
            sessionPausedForScreenLock = true
            releaseAssertions()
            syncClamshell()
            syncBatteryWatch()
            stopMouseJiggleTimer()
            return
        }

        sessionPausedForScreenLock = false
        if let endDate, endDate <= Date() {
            if !continueAutomaticallyAfterTimerIfNeeded() { deactivate(reason: .timer) }
            return
        }
        if sessionTrigger == .automation, currentMatchingAutomationConditions().isEmpty {
            deactivate(reason: .manual)
            return
        }
        syncBatteryWatch()
        guard isActive else { return }
        applyAssertions()
        syncMouseJiggleTimer()
        applyClamshellPreference()
    }

    private func setScreenMonitoringEnabled(_ enabled: Bool) {
        if enabled {
            guard screenParametersObserver == nil else { return }
            screenParametersObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.scheduleAutomationEvaluation(after: 0.35)
            }
        } else if let screenParametersObserver {
            NotificationCenter.default.removeObserver(screenParametersObserver)
            self.screenParametersObserver = nil
            lastExternalDisplayConnected = nil
        }
    }

    private func setPowerMonitoringEnabled(_ enabled: Bool) {
        if enabled {
            guard powerSourceRunLoopSource == nil else { return }
            let context = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
            powerSourceRunLoopSource = IOPSNotificationCreateRunLoopSource({ context in
                guard let context else { return }
                let manager = Unmanaged<KeepAwakeManager>.fromOpaque(context).takeUnretainedValue()
                DispatchQueue.main.async {
                    manager.scheduleAutomationEvaluation(after: 0.1)
                }
            }, context)?.takeRetainedValue()
            if let powerSourceRunLoopSource {
                CFRunLoopAddSource(CFRunLoopGetMain(), powerSourceRunLoopSource, .defaultMode)
            }
        } else if let powerSourceRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSourceRunLoopSource, .defaultMode)
            self.powerSourceRunLoopSource = nil
        }
    }

    private func setRunningAppsMonitoringEnabled(_ enabled: Bool) {
        let center = NSWorkspace.shared.notificationCenter
        if enabled {
            guard runningAppsObservers.isEmpty else { return }
            let handler: (Notification) -> Void = { [weak self] _ in
                self?.scheduleAutomationEvaluation(after: 0.1)
            }
            runningAppsObservers = [
                center.addObserver(forName: NSWorkspace.didLaunchApplicationNotification,
                                   object: nil, queue: .main, using: handler),
                center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
                                   object: nil, queue: .main, using: handler),
            ]
        } else {
            guard !runningAppsObservers.isEmpty else { return }
            for observer in runningAppsObservers { center.removeObserver(observer) }
            runningAppsObservers.removeAll()
        }
    }

    private var downloadsTimer: Timer?

    /// Downloads leave no notification behind, so the folder is looked at
    /// every 20 seconds while the condition is on, and never otherwise.
    private func setDownloadsMonitoringEnabled(_ enabled: Bool) {
        if enabled {
            guard downloadsTimer == nil else { return }
            let timer = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
                self?.scheduleAutomationEvaluation(after: 0)
            }
            timer.tolerance = 5
            RunLoop.main.add(timer, forMode: .common)
            downloadsTimer = timer
        } else {
            downloadsTimer?.invalidate()
            downloadsTimer = nil
        }
    }

    private static func downloadInProgress() -> Bool {
        let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        let names = folder.flatMap { try? FileManager.default.contentsOfDirectory(atPath: $0.path) } ?? []
        return KeepAwakeAutomationSupport.hasDownloadInProgress(fileNames: names)
    }

    private func scheduleAutomationEvaluation(after delay: TimeInterval) {
        automationEvaluationWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.automationEvaluationWorkItem = nil
            self?.evaluateAutomation()
            self?.syncClamshell()
        }
        automationEvaluationWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func stopAutomationMonitoring() {
        automationEvaluationWorkItem?.cancel()
        automationEvaluationWorkItem = nil
        setScreenMonitoringEnabled(false)
        setPowerMonitoringEnabled(false)
        setRunningAppsMonitoringEnabled(false)
        setDownloadsMonitoringEnabled(false)
        let center = DistributedNotificationCenter.default()
        for observer in screenLockObservers { center.removeObserver(observer) }
        screenLockObservers.removeAll()
        screenLocked = false
        sessionPausedForScreenLock = false
        activeAutomationConditions.removeAll()
    }

    private func evaluateAutomation() {
        guard recoveryCompleted else { return }
        let matches = currentMatchingAutomationConditions()

        if automationSuppressedUntilConditionsClear {
            if matches.isEmpty {
                automationSuppressedUntilConditionsClear = false
            }
            if sessionTrigger == .automation {
                deactivate(reason: .manual)
            }
            return
        }

        if screenLocked,
           UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakePauseWhenLocked) {
            if sessionTrigger == .automation { activeAutomationConditions = matches }
            return
        }

        if sessionTrigger == .automation {
            activeAutomationConditions = matches
        }
        let action = KeepAwakeAutomationSupport.action(
            featureAvailable: AppFeature.keepAwake.isAvailable,
            matchingConditions: matches,
            sessionActive: isActive,
            automaticSessionActive: isActive && sessionTrigger == .automation
        )
        switch action {
        case .none:
            break
        case .activate:
            guard automaticSessionAllowedByBatteryProtection() else { return }
            activeAutomationConditions = matches
            activate(minutes: 0, trigger: .automation)
        case .deactivate:
            deactivate(reason: .manual)
        }
    }

    private func currentMatchingAutomationConditions() -> Set<KeepAwakeAutomationCondition> {
        let externalDisplayEnabled = UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeExternalDisplay)
        let externalDisplayConnected: Bool
        if externalDisplayEnabled {
            if let current = Self.hasExternalDisplay() {
                lastExternalDisplayConnected = current
            }
            externalDisplayConnected = lastExternalDisplayConnected ?? false
        } else {
            externalDisplayConnected = false
        }

        let powerEnabled = UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeConnectedToPower)
        let connectedToPower = powerEnabled
            && (SystemInfo.batterySnapshot().map { !$0.isOnBattery } ?? false)

        let downloadsEnabled = UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeDownloads)
        let runningAppsEnabled = UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeRunningApps)
        let selectedAppsRunning: Bool
        if runningAppsEnabled, !runningAppBundleIDs.isEmpty {
            let running = NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
            selectedAppsRunning = KeepAwakeAutomationSupport.selectedAppsAreRunning(
                selectedBundleIDs: runningAppBundleIDs,
                runningBundleIDs: running
            )
        } else {
            selectedAppsRunning = false
        }

        return KeepAwakeAutomationSupport.matchingConditions(
            externalDisplayEnabled: externalDisplayEnabled,
            externalDisplayConnected: externalDisplayConnected,
            powerEnabled: powerEnabled,
            connectedToPower: connectedToPower,
            runningAppsEnabled: runningAppsEnabled,
            selectedAppsRunning: selectedAppsRunning,
            downloadsEnabled: downloadsEnabled,
            downloading: downloadsEnabled && Self.downloadInProgress()
        )
    }

    private static func hasExternalDisplay() -> Bool? {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success else { return nil }
        guard count > 0 else { return false }

        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &displays, &count) == .success else { return nil }
        let builtInFlags = displays.prefix(Int(count)).map { CGDisplayIsBuiltin($0) != 0 }
        return KeepAwakeAutomationSupport.hasExternalDisplay(builtInFlags: builtInFlags)
    }

    private func automaticSessionAllowedByBatteryProtection() -> Bool {
        let limit = Defaults.sanitizedBatteryLimit(
            UserDefaults.standard.integer(forKey: DefaultsKey.batteryLimit)
        )
        guard limit > 0,
              let battery = SystemInfo.batterySnapshot(),
              battery.isOnBattery else { return true }
        return battery.percent > limit
    }

    private func continueAutomaticallyAfterTimerIfNeeded() -> Bool {
        guard sessionTrigger == .manual,
              AppFeature.keepAwake.isAvailable,
              !automationSuppressedUntilConditionsClear,
              automaticSessionAllowedByBatteryProtection() else { return false }
        let matches = currentMatchingAutomationConditions()
        guard !matches.isEmpty else { return false }
        activeAutomationConditions = matches
        activate(minutes: 0, trigger: .automation)
        return true
    }

    private func scheduleEnd(at date: Date) {
        endTimer?.invalidate()
        let t = Timer(fire: date, interval: 0, repeats: false) { [weak self] _ in
            guard let self else { return }
            if !self.continueAutomaticallyAfterTimerIfNeeded() {
                self.deactivate(reason: .timer)
            }
        }
        RunLoop.main.add(t, forMode: .common)
        endTimer = t
    }

    // MARK: - IOKit assertions

    private func applyAssertions() {
        if !hasSystemAssertion {
            var id = IOPMAssertionID(0)
            let ok = IOPMAssertionCreateWithName("PreventUserIdleSystemSleep" as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "Nex: keep the Mac awake" as CFString,
                                                 &id)
            if ok == kIOReturnSuccess {
                systemAssertion = id
                hasSystemAssertion = true
            }
        }
        let allowDisplaySleep = UserDefaults.standard.bool(
            forKey: DefaultsKey.keepAwakeAllowDisplaySleep
        )
        if allowDisplaySleep, hasDisplayAssertion {
            IOPMAssertionRelease(displayAssertion)
            hasDisplayAssertion = false
        } else if !allowDisplaySleep, !hasDisplayAssertion {
            var id = IOPMAssertionID(0)
            let ok = IOPMAssertionCreateWithName("PreventUserIdleDisplaySleep" as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 "Nex: keep the display on" as CFString,
                                                 &id)
            if ok == kIOReturnSuccess {
                displayAssertion = id
                hasDisplayAssertion = true
            }
        }
    }

    private func releaseAssertions() {
        if hasSystemAssertion {
            IOPMAssertionRelease(systemAssertion)
            hasSystemAssertion = false
        }
        if hasDisplayAssertion {
            IOPMAssertionRelease(displayAssertion)
            hasDisplayAssertion = false
        }
    }

    // MARK: - Closed lid (pmset disablesleep)

    /// True while lid sleep should stay off: the lid choice asks for it, or a
    /// closed-lid session runs. That session ignores "pause when locked":
    /// closing the lid locks the screen, and pausing then would put the Mac
    /// to sleep the moment the session is needed.
    private func clamshellDesired() -> Bool {
        guard AppFeature.keepAwake.isAvailable, recoveryCompleted else { return false }
        return KeepAwakeAutomationSupport.clamshellDesired(
            mode: lidMode,
            closedLidSession: closedLidSession && isActive,
            externalDisplayConnected: externalDisplayConnectedNow(),
            batteryBelowLimit: Self.batteryBelowLimit()
        )
    }

    /// Fresh display reading, falling back to the last known one when the
    /// window server cannot be asked right now (it goes quiet around sleep).
    private func externalDisplayConnectedNow() -> Bool {
        if let current = Self.hasExternalDisplay() {
            lastExternalDisplayConnected = current
        }
        return lastExternalDisplayConnected ?? false
    }

    private static func batteryBelowLimit() -> Bool {
        let limit = Defaults.sanitizedBatteryLimit(
            UserDefaults.standard.integer(forKey: DefaultsKey.batteryLimit))
        guard limit > 0,
              let battery = SystemInfo.batterySnapshot(),
              battery.isOnBattery else { return false }
        return battery.percent <= limit
    }

    /// The one place that brings the real `pmset` state in line with what the
    /// preferences and the current display/battery situation ask for.
    private func syncClamshell() {
        guard clamshellDesired() else {
            if clamshellActive { disableClamshell(synchronous: false) }
            return
        }
        if passwordlessClamshell {
            enableClamshell()
        } else {
            prepareClamshellPreference()
        }
    }

    private func applyClamshellPreference() {
        // A fresh user-driven attempt (toggle on, or a new session) gets one
        // automatic setup retry again.
        clamshellSetupRetried = false
        syncClamshell()
    }

    private func prepareClamshellPreference() {
        guard clamshellDesired(), !clamshellSetupInProgress else { return }
        clamshellSetupInProgress = true
        clamshellSetupFailed = false

        DispatchQueue.global(qos: .userInitiated).async {
            if Sudoers.isConfigured() {
                DispatchQueue.main.async {
                    self.finishClamshellSetup(ok: true)
                }
                return
            }

            Sudoers.install { ok in
                DispatchQueue.main.async {
                    self.finishClamshellSetup(ok: ok)
                }
            }
        }
    }

    private func finishClamshellSetup(ok: Bool) {
        clamshellSetupInProgress = false
        passwordlessClamshell = ok

        guard ok else {
            markClamshellSetupFailed()
            return
        }

        syncClamshell()
    }

    /// Turns the preference back off and surfaces the error, ending any retry
    /// loop. Setting `lidMode` to sleep runs its `didSet`, which clears the
    /// in-progress/failed flags, so the failure flag is raised afterwards.
    private func markClamshellSetupFailed() {
        clamshellSetupInProgress = false
        guard clamshellPreferred else { return }
        closedLidSession = false
        lidMode = .sleep
        clamshellSetupFailed = true
    }

    private func enableClamshell() {
        guard clamshellDesired(), !clamshellActive, !clamshellRequestInFlight else { return }
        clamshellRequestInFlight = true
        Sudoers.pmsetDisableSleep(true) { ok in
            DispatchQueue.main.async {
                self.clamshellRequestInFlight = false
                guard ok else {
                    // The rule was reported as working but the real call failed.
                    // Never fall back to a password prompt here: prompting per
                    // toggle is exactly the grind of this report. Repair the rule
                    // once through the regular setup; if that does not restore
                    // the passwordless path, stop and report the failure.
                    self.passwordlessClamshell = false
                    guard self.clamshellPreferred else { return }
                    if self.clamshellSetupRetried {
                        self.markClamshellSetupFailed()
                    } else {
                        self.clamshellSetupRetried = true
                        self.prepareClamshellPreference()
                    }
                    return
                }
                self.passwordlessClamshell = true
                UserDefaults.standard.set(true, forKey: DefaultsKey.sleepDisabledFlag)
                if self.clamshellDesired() {
                    self.clamshellActive = true
                } else {
                    // The session ended, the display was unplugged or the
                    // preference flipped while the setup was still running —
                    // restore normal sleep.
                    self.disableClamshell(synchronous: false)
                }
            }
        }
    }

    private func disableClamshell(synchronous: Bool) {
        clamshellActive = false
        let finish: (Bool) -> Void = { [synchronous] usedPasswordless in
            // Quitting is the one moment where asking for a password is not
            // an option: the dialog would hold the app open until somebody
            // answers it, and nobody is watching an app that is closing. The
            // next start repairs a revert that was missed.
            let ok = usedPasswordless
                || (!synchronous
                    && AdminShell.runSync("pmset disablesleep 0",
                                          prompt: L10n.shared.s.adminPromptClamshellOff))
            if ok {
                DispatchQueue.main.async {
                    if !usedPasswordless {
                        self.passwordlessClamshell = false
                    }
                    UserDefaults.standard.set(false, forKey: DefaultsKey.sleepDisabledFlag)
                }
            }
        }
        if synchronous {
            finish(Sudoers.pmsetDisableSleep(false))
        } else {
            Sudoers.pmsetDisableSleep(false, completion: finish)
        }
    }

    /// If the app died unexpectedly while sleep was disabled, restores normal
    /// behavior on the next launch.
    func recoverIfNeeded(completion: (() -> Void)? = nil) {
        recoveryStarted = true
        guard UserDefaults.standard.bool(forKey: DefaultsKey.sleepDisabledFlag) else {
            finishRecovery(completion)
            return
        }
        DispatchQueue.global(qos: .utility).async {
            let out = Shell.run("/usr/bin/pmset", ["-g"]).output
            let stillDisabled = SudoersSupport.sleepDisabled(inPmsetOutput: out)
            if stillDisabled, Sudoers.pmsetDisableSleep(false) {
                // Silent recovery through the password-free path.
                DispatchQueue.main.async {
                    UserDefaults.standard.set(false, forKey: DefaultsKey.sleepDisabledFlag)
                    self.finishRecovery(completion)
                }
                return
            }
            DispatchQueue.main.async {
                if stillDisabled {
                    AdminShell.run("pmset disablesleep 0", prompt: L10n.shared.s.adminPromptRecover) { ok in
                        DispatchQueue.main.async {
                            if ok {
                                UserDefaults.standard.set(false, forKey: DefaultsKey.sleepDisabledFlag)
                            }
                            self.finishRecovery(completion)
                        }
                    }
                } else {
                    UserDefaults.standard.set(false, forKey: DefaultsKey.sleepDisabledFlag)
                    self.finishRecovery(completion)
                }
            }
        }
    }

    private func finishRecovery(_ completion: (() -> Void)?) {
        recoveryCompleted = true
        completion?()
        syncWithPreferences()
    }

    // MARK: - Battery protection

    /// The watchdog runs for a live session and for the closed-lid rule,
    /// which needs the same floor: a closed Mac on battery must be allowed to
    /// sleep before it runs flat.
    private func syncBatteryWatch() {
        let needed = (isActive && !sessionPausedForScreenLock) || clamshellPreferred
        guard needed else {
            stopBatteryWatch()
            return
        }
        guard batteryTimer == nil else { return }
        startBatteryWatch()
    }

    private func startBatteryWatch() {
        stopBatteryWatch()
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            self?.checkBattery()
        }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        batteryTimer = t
        checkBattery()
    }

    private func stopBatteryWatch() {
        batteryTimer?.invalidate()
        batteryTimer = nil
    }

    private func checkBattery() {
        guard Self.batteryBelowLimit() else {
            // Back above the floor (charger plugged in, say): the lid rule
            // may be allowed again.
            if clamshellPreferred, !clamshellActive { syncClamshell() }
            return
        }
        if isActive {
            deactivate(reason: .battery)
            return
        }
        syncClamshell()
    }

    // MARK: - Optional pointer activity

    private func syncMouseJiggleTimer() {
        guard isActive,
              !sessionPausedForScreenLock,
              UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeMouseJiggleEnabled)
        else {
            stopMouseJiggleTimer()
            return
        }

        let minutes = Defaults.sanitizedKeepAwakeMouseJiggleInterval(
            UserDefaults.standard.integer(forKey: DefaultsKey.keepAwakeMouseJiggleInterval)
        )
        let interval = TimeInterval(minutes * 60)
        if mouseJiggleTimer?.timeInterval == interval { return }

        stopMouseJiggleTimer()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.jiggleMousePointer()
        }
        timer.tolerance = min(10, interval * 0.1)
        RunLoop.main.add(timer, forMode: .common)
        mouseJiggleTimer = timer
    }

    private func stopMouseJiggleTimer() {
        mouseJiggleTimer?.invalidate()
        mouseJiggleTimer = nil
        pendingMouseReturn?.cancel()
        pendingMouseReturn = nil
    }

    private func jiggleMousePointer() {
        guard isActive,
              UserDefaults.standard.bool(forKey: DefaultsKey.keepAwakeMouseJiggleEnabled),
              let original = Self.currentMouseLocation(),
              let target = Self.mouseJiggleTarget(from: original)
        else {
            syncMouseJiggleTimer()
            return
        }

        guard Self.postMouseMove(to: target) else { return }

        pendingMouseReturn?.cancel()
        let returnMove = DispatchWorkItem { [weak self] in
            self?.pendingMouseReturn = nil
            guard let current = Self.currentMouseLocation() else { return }
            guard abs(current.x - target.x) <= 2,
                  abs(current.y - target.y) <= 2 else { return }
            _ = Self.postMouseMove(to: original)
        }
        pendingMouseReturn = returnMove
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: returnMove)
    }

    private static func currentMouseLocation() -> CGPoint? {
        CGEvent(source: nil)?.location
    }

    private static func mouseJiggleTarget(from original: CGPoint) -> CGPoint? {
        guard let bounds = displayBounds(containing: original) else { return nil }
        let safeFrame = bounds.insetBy(dx: 2, dy: 2)
        let x = min(max(original.x, safeFrame.minX), safeFrame.maxX)
        let y = min(max(original.y, safeFrame.minY), safeFrame.maxY)

        if x + 1 <= safeFrame.maxX {
            return CGPoint(x: x + 1, y: y)
        }
        if x - 1 >= safeFrame.minX {
            return CGPoint(x: x - 1, y: y)
        }
        if y + 1 <= safeFrame.maxY {
            return CGPoint(x: x, y: y + 1)
        }
        if y - 1 >= safeFrame.minY {
            return CGPoint(x: x, y: y - 1)
        }
        return nil
    }

    private static func displayBounds(containing point: CGPoint) -> CGRect? {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else {
            return nil
        }

        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else {
            return nil
        }

        for display in displays.prefix(Int(count)) {
            let bounds = CGDisplayBounds(display)
            if point.x >= bounds.minX, point.x <= bounds.maxX,
               point.y >= bounds.minY, point.y <= bounds.maxY {
                return bounds
            }
        }
        return nil
    }

    private static func postMouseMove(to point: CGPoint) -> Bool {
        let source = CGEventSource(stateID: .hidSystemState)
        guard let event = CGEvent(mouseEventSource: source,
                                  mouseType: .mouseMoved,
                                  mouseCursorPosition: point,
                                  mouseButton: .left) else { return false }
        event.post(tap: .cghidEventTap)
        return true
    }
}
