import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import SwiftUI

/// App switching by letter: press the middle mouse button (or tap the
/// right Command key), type a letter or two, and the app is in front. It
/// learns which apps you use and puts them first, and it opens apps that
/// are not running yet.
///
/// The tap only exists while the feature is on, and sits on the pointer
/// thread like every other tap in the app.
final class QuickSwitchService: ObservableObject {
    static let shared = QuickSwitchService()

    struct Candidate: Identifiable, Equatable {
        let id: String
        let name: String
        let bundleID: String?
        let icon: NSImage
        let running: NSRunningApplication?
        let url: URL?

        static func == (lhs: Candidate, rhs: Candidate) -> Bool { lhs.id == rhs.id }
    }

    @Published private(set) var isShown = false
    @Published private(set) var query = ""
    @Published private(set) var candidates: [Candidate] = []
    @Published var selection = 0

    private let lock = NSLock()
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    /// Pointer-thread state for the right Command tap.
    private var rightCommandDown = false
    private var rightCommandSpoiled = false
    private var rightCommandDownAt: TimeInterval = 0
    private var middleDownAt: TimeInterval = 0
    private var doubleTap = DoubleTapDetector()

    private var panel: NSPanel?
    private var keyMonitor: Any?
    private var outsideMonitor: Any?
    private var resignObserver: NSObjectProtocol?
    private var activationObserver: NSObjectProtocol?
    private var usage: [String: QuickSwitchUsage]
    private var installed: [InstalledApps.InstalledApp] = []
    private var saveScheduled = false

    private init() {
        usage = (UserDefaults.standard.data(forKey: DefaultsKey.quickSwitchUsage))
            .flatMap { try? JSONDecoder().decode([String: QuickSwitchUsage].self, from: $0) } ?? [:]
    }

    // MARK: - Preferences

    var isEnabled: Bool {
        AppFeature.quickSwitch.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.quickSwitchEnabled)
    }

    var trigger: QuickSwitchTrigger {
        QuickSwitchTrigger(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.quickSwitchTrigger) ?? "") ?? .middleAndOption
    }

    var layout: QuickSwitchLayout {
        QuickSwitchLayout(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.quickSwitchLayout) ?? "") ?? .wheel
    }

    private var letters: [String: String] {
        UserDefaults.standard.dictionary(forKey: DefaultsKey.quickSwitchLetters) as? [String: String] ?? [:]
    }

    /// Pins a letter to an app, or clears its pin with nil.
    func pin(_ candidate: Candidate, letter: String?) {
        guard let id = candidate.bundleID else { return }
        var pins = letters
        pins[id] = letter?.lowercased()
        UserDefaults.standard.set(pins, forKey: DefaultsKey.quickSwitchLetters)
        objectWillChange.send()
    }

    func isPinned(_ candidate: Candidate) -> Bool {
        candidate.bundleID.map { letters[$0] != nil } ?? false
    }

    /// The letter on an app's badge: the one pinned to it, else its first.
    func badge(for candidate: Candidate) -> String {
        (candidate.bundleID.flatMap { letters[$0] } ?? String(candidate.name.prefix(1))).uppercased()
    }

    func syncWithPreferences() {
        let wanted = isEnabled && AXIsProcessTrusted()
        if wanted {
            // Ready before the first press: the panel built and the apps
            // scanned, so it opens instantly every time.
            _ = ensurePanel()
            if installed.isEmpty {
                DispatchQueue.global(qos: .utility).async { [weak self] in
                    let apps = InstalledApps.installedApplications(includeSystemApplications: true) + Self.webApps()
                    DispatchQueue.main.async { self?.installed = apps }
                }
            }
        }
        lock.lock()
        let running = tap != nil
        lock.unlock()
        if running { stopTap() }
        if wanted { startTap() }
        if isEnabled, activationObserver == nil {
            // Learns from every switch, not only the ones made here.
            activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      let id = app.bundleIdentifier, id != Bundle.main.bundleIdentifier else { return }
                self?.recordUse(id)
            }
        } else if !isEnabled, let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
            self.activationObserver = nil
            hide()
        }
    }

    // MARK: - Tap

    private func startTap() {
        var mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue) | CGEventMask(1 << CGEventType.keyDown.rawValue)
        if trigger.usesMouse {
            mask |= CGEventMask(1 << CGEventType.otherMouseDown.rawValue) | CGEventMask(1 << CGEventType.otherMouseUp.rawValue)
        }
        guard let tap = NexEventTap.create(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let service = Unmanaged<QuickSwitchService>.fromOpaque(userInfo).takeUnretainedValue()
                return service.handle(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)!
        lock.lock()
        self.tap = tap
        self.source = source
        lock.unlock()
        PointerTapRunLoop.add(source)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func stopTap() {
        lock.lock()
        let tap = self.tap
        let source = self.source
        self.tap = nil
        self.source = nil
        lock.unlock()
        guard let tap, let source else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        PointerTapRunLoop.remove(source, invalidating: tap)
    }

    /// Pointer thread. The middle button is kept from the app under the
    /// pointer; the right Command key is only listened to.
    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            lock.lock()
            let tap = self.tap
            lock.unlock()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .otherMouseDown where event.getIntegerValueField(.mouseEventButtonNumber) == 2:
            middleDownAt = ProcessInfo.processInfo.systemUptime
            DispatchQueue.main.async { [weak self] in self?.toggle(fromMouse: true) }
            return nil
        case .otherMouseUp where event.getIntegerValueField(.mouseEventButtonNumber) == 2:
            // Held and released over an app: switch to it, hover mode.
            if ProcessInfo.processInfo.systemUptime - middleDownAt > 0.35 {
                DispatchQueue.main.async { [weak self] in self?.activateHovered() }
            }
            return nil
        case .flagsChanged:
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let tapKey = QuickSwitchDoubleTap(
                rawValue: UserDefaults.standard.string(forKey: DefaultsKey.quickSwitchDoubleTap) ?? "") ?? .none
            if tapKey.keyCodes.contains(keyCode) {
                let flag: CGEventFlags = tapKey == .option ? .maskAlternate : tapKey == .control ? .maskControl : .maskShift
                if doubleTap.modifier(down: event.flags.contains(flag), at: ProcessInfo.processInfo.systemUptime) {
                    DispatchQueue.main.async { [weak self] in self?.toggle(fromMouse: false) }
                }
            } else {
                doubleTap.otherKey()
            }
            let trigger = self.trigger
            let triggerKey: Int64? = trigger.usesRightCommand ? Int64(kVK_RightCommand)
                : trigger.usesRightOption ? Int64(kVK_RightOption) : nil
            guard let triggerKey else { break }
            if keyCode == triggerKey {
                let down = event.flags.contains(triggerKey == Int64(kVK_RightOption) ? .maskAlternate : .maskCommand)
                if down {
                    rightCommandDown = true
                    rightCommandSpoiled = false
                    rightCommandDownAt = ProcessInfo.processInfo.systemUptime
                } else if rightCommandDown {
                    rightCommandDown = false
                    let quick = ProcessInfo.processInfo.systemUptime - rightCommandDownAt < 0.4
                    if quick, !rightCommandSpoiled {
                        DispatchQueue.main.async { [weak self] in self?.toggle(fromMouse: false) }
                    }
                }
            } else if rightCommandDown {
                rightCommandSpoiled = true
            }
        case .keyDown:
            if rightCommandDown { rightCommandSpoiled = true }
            doubleTap.otherKey()
        default:
            break
        }
        return Unmanaged.passUnretained(event)
    }

    // MARK: - Panel

    private final class KeyablePanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    func toggle(fromMouse: Bool) {
        isShown ? hide() : show()
    }

    func show() {
        guard !isShown else { return }
        NexSpeed.measure("quick switch", budgetMS: 50)
        query = ""
        selection = 0
        if installed.isEmpty {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let apps = InstalledApps.installedApplications(includeSystemApplications: true)
                    + Self.webApps()
                DispatchQueue.main.async { self?.installed = apps }
            }
        }
        rebuild()
        let panel = ensurePanel()
        place(panel)
        isShown = true
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = AppAppearanceController.shared.motion == .off ? 0 : 0.12
            panel.animator().alphaValue = 1
        }
        installMonitors()
    }

    func hide() {
        guard isShown else { return }
        isShown = false
        removeMonitors()
        panel?.orderOut(nil)
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = KeyablePanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 420),
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .popUpMenu
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        let host = NSHostingController(rootView: QuickSwitchView().environmentObject(self))
        host.sizingOptions = .preferredContentSize
        panel.contentViewController = host
        self.panel = panel
        return panel
    }

    private func place(_ panel: NSPanel) {
        panel.layoutIfNeeded()
        let size = panel.contentViewController?.preferredContentSize ?? panel.frame.size
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let placement = QuickSwitchPlacement(
            rawValue: UserDefaults.standard.string(forKey: DefaultsKey.quickSwitchPlacement) ?? "") ?? .pointer
        var origin: CGPoint
        if placement == .center {
            origin = CGPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2 + visible.height * 0.1)
        } else {
            origin = CGPoint(x: mouse.x - size.width / 2, y: mouse.y - size.height / 2)
        }
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
        panel.setFrame(CGRect(origin: origin, size: size), display: true)
    }

    private func installMonitors() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isShown else { return event }
            return self.handleKey(event) ? nil : event
        }
        outsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.hide()
        }
        resignObserver = NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification,
                                                                object: panel, queue: .main) { [weak self] _ in
            self?.hide()
        }
    }

    private func removeMonitors() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let outsideMonitor { NSEvent.removeMonitor(outsideMonitor) }
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        keyMonitor = nil
        outsideMonitor = nil
        resignObserver = nil
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        switch Int(event.keyCode) {
        case kVK_Escape:
            hide()
        case kVK_Return, kVK_ANSI_KeypadEnter:
            activate(at: selection)
        case kVK_DownArrow, kVK_RightArrow:
            moveSelection(1)
        case kVK_UpArrow, kVK_LeftArrow:
            moveSelection(-1)
        case kVK_Tab:
            moveSelection(event.modifierFlags.contains(.shift) ? -1 : 1)
        case kVK_Delete:
            guard !query.isEmpty else { return true }
            query.removeLast()
            rebuild()
        default:
            guard let characters = event.charactersIgnoringModifiers, !characters.isEmpty,
                  event.modifierFlags.intersection([.command, .control]).isEmpty,
                  characters.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || $0 == " " })
            else { return false }
            query += characters.lowercased()
            rebuild()
            if UserDefaults.standard.bool(forKey: DefaultsKey.quickSwitchInstant),
               candidates.count == 1 || (MatchCount.lastExact == 1 && !candidates.isEmpty) {
                activate(at: selection)
            }
        }
        return true
    }

    private func moveSelection(_ delta: Int) {
        guard !candidates.isEmpty else { return }
        withAnimation(AppAppearanceController.shared.motion.spring) {
            selection = (selection + delta + candidates.count) % candidates.count
        }
    }

    /// How many apps the last query matched by name start, so a unique
    /// first letter can switch at once even when looser matches exist.
    private enum MatchCount {
        static var lastExact = 0
    }

    private func rebuild() {
        let now = Date()
        let letters = self.letters
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier && !$0.isTerminated
        }
        let runningIDs = Set(running.compactMap(\.bundleIdentifier))
        var pool: [Candidate] = running.map { app in
            Candidate(id: app.bundleIdentifier ?? "pid:\(app.processIdentifier)",
                      name: app.localizedName ?? app.bundleIdentifier ?? "App",
                      bundleID: app.bundleIdentifier, icon: app.icon ?? NSImage(), running: app, url: app.bundleURL)
        }

        var effective = query
        var step = 0
        if let cycle = QuickSwitchMatcher.cycle(query),
           !pool.contains(where: { $0.name.lowercased().hasPrefix(query) }) {
            effective = cycle.letter
            step = cycle.step
        }

        if !effective.isEmpty, UserDefaults.standard.bool(forKey: DefaultsKey.quickSwitchLaunchApps) {
            pool += installed.compactMap { app in
                guard let id = app.bundleID, !runningIDs.contains(id) else { return nil }
                return Candidate(id: id, name: app.name, bundleID: id, icon: app.icon, running: nil, url: app.url)
            }
        }

        let scored: [(Candidate, Double)] = pool.compactMap { candidate in
            let frecency = candidate.bundleID.flatMap { usage[$0]?.score(at: now) } ?? 0
            guard let match = QuickSwitchMatcher.score(name: candidate.name, query: effective,
                                                       letter: candidate.bundleID.flatMap { letters[$0] })
            else { return nil }
            // Running apps beat ones that would have to launch.
            return (candidate, match + frecency + (candidate.running == nil ? -400 : 0))
        }
        let ordered = scored.sorted { $0.1 > $1.1 }.map(\.0)
        MatchCount.lastExact = effective.isEmpty ? 0 : ordered.filter {
            $0.running != nil && $0.name.lowercased().hasPrefix(effective)
        }.count
        let limit = layout == .fan ? 9 : layout == .wheel ? 10 : 12
        candidates = Array(ordered.prefix(limit))
        selection = candidates.isEmpty ? 0 : step % candidates.count
    }

    /// Web apps installed from Chrome, Brave, Edge or Arc live in folders
    /// of their own under ~/Applications.
    static func webApps() -> [InstalledApps.InstalledApp] {
        let fm = FileManager.default
        let root = fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        let folders = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil))?
            .filter { $0.lastPathComponent.contains("Apps") && $0.hasDirectoryPath } ?? []
        return folders.flatMap { folder -> [InstalledApps.InstalledApp] in
            ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension == "app" }
                .compactMap { url in
                    guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return nil }
                    let name = fm.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
                    return InstalledApps.InstalledApp(id: id, name: name, bundleID: id, url: url, isSystem: false)
                }
        }
    }

    // MARK: - Switching

    func activate(at index: Int) {
        guard candidates.indices.contains(index) else { return }
        let candidate = candidates[index]
        hide()
        if let id = candidate.bundleID { recordUse(id) }
        if let app = candidate.running {
            // Picking the app already in front brings up its next window,
            // the way ⌘` does.
            if app.isActive, Self.raiseNextWindow(of: app) { return }
            if app.isHidden { app.unhide() }
            app.activate(options: [.activateAllWindows])
            if UserDefaults.standard.bool(forKey: DefaultsKey.quickSwitchReopen) {
                // A running app with no window open gets a new one, as a
                // Dock click would.
                if let url = app.bundleURL {
                    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                }
            }
        } else if let url = candidate.url {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// Raises the window at the back of the app's stack; repeating it walks
    /// through every window. False when there is no second window.
    private static func raiseNextWindow(of app: NSRunningApplication) -> Bool {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return false }
        let normal = windows.filter { window in
            var minimized: CFTypeRef?
            AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &minimized)
            return (minimized as? Bool) != true
        }
        guard normal.count > 1, let back = normal.last else { return false }
        AXUIElementPerformAction(back, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(back, kAXMainAttribute as CFString, kCFBooleanTrue)
        return true
    }

    @Published var hovered: Int?

    private func activateHovered() {
        guard isShown, let hovered else { return }
        activate(at: hovered)
    }

    private func recordUse(_ bundleID: String) {
        var entry = usage[bundleID] ?? QuickSwitchUsage(count: 0, lastUsed: .distantPast)
        entry.count += 1
        entry.lastUsed = Date()
        usage[bundleID] = entry
        guard !saveScheduled else { return }
        saveScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self else { return }
            self.saveScheduled = false
            if let data = try? JSONEncoder().encode(self.usage) {
                UserDefaults.standard.set(data, forKey: DefaultsKey.quickSwitchUsage)
            }
        }
    }

    /// Fills the picker with the running apps and a typed letter, for
    /// `--snapshot` renders only.
    func loadSnapshotPreview() {
        query = "s"
        rebuild()
        isShown = true
    }

    func forgetUsage() {
        usage = [:]
        UserDefaults.standard.removeObject(forKey: DefaultsKey.quickSwitchUsage)
    }
}
