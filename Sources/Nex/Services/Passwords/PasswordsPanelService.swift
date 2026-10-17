import AppKit
import Carbon.HIToolbox
import SwiftUI

/// The password picker: a floating panel summoned by its shortcut, filtered
/// to the app or site in front, Enter types the login into the field that
/// kept focus. The panel never activates Nex. Same shell as the snippet
/// library.
@MainActor
final class PasswordsPanelService: ObservableObject {
    static let shared = PasswordsPanelService()

    @Published var query = "" {
        didSet { resetSelectionForQueryChange() }
    }
    @Published private(set) var selectedID: String?
    @Published private(set) var presentationID = UUID()
    @Published private(set) var context: PasswordsFillContext?
    /// The item waiting on the master password, when it asks for one.
    @Published var repromptItem: PasswordItem? {
        didSet { if repromptItem == nil { repromptContinuation = nil } }
    }
    @Published private(set) var notice: String?
    /// What asked for the master password: a fill or a copy.
    private var repromptContinuation: ((PasswordItem) -> Void)?

    private var panel: NSPanel?
    private var keyMonitor: Any?
    private var localClickMonitor: Any?
    private var outsideClickMonitor: Any?
    private var activationObserver: NSObjectProtocol?
    private var promptedForAccessibility = false
    private var noticeWork: DispatchWorkItem?

    private init() {}

    var isVisible: Bool { panel?.isVisible == true }

    // MARK: - Content

    struct Section: Identifiable {
        let id: String
        let title: String?
        let items: [PasswordItem]
    }

    /// Matches for the app or site first, everything else under its own
    /// heading. With a query, both halves are filtered by it.
    func sections(matchesTitle: String, allTitle: String) -> [Section] {
        let store = PasswordsStore.shared
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        let visible = store.items.filter { item in
            guard !needle.isEmpty else { return true }
            return item.name.lowercased().contains(needle)
                || item.username.lowercased().contains(needle)
                || item.hosts.contains { $0.contains(needle) }
        }
        guard let context else {
            return [Section(id: "all", title: nil, items: visible)]
        }
        let scored = visible.map { item in
            (item, PasswordsURIMatcher.score(name: item.name,
                                             uris: item.uris.map { ($0.uri, $0.match) },
                                             appName: context.appName,
                                             url: context.url))
        }
        let matched = scored.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.map(\.0)
        let rest = scored.filter { $0.1 == 0 }.map(\.0)
        var result: [Section] = []
        if !matched.isEmpty {
            let subject = context.url?.host ?? context.appName
            result.append(Section(id: "matches", title: String(format: matchesTitle, subject), items: matched))
        }
        if !rest.isEmpty {
            result.append(Section(id: "all", title: matched.isEmpty ? nil : allTitle, items: rest))
        }
        return result
    }

    var rows: [PasswordItem] {
        sections(matchesTitle: "%@", allTitle: "").flatMap(\.items)
    }

    // MARK: - Presentation

    func toggle() {
        if isVisible { hide() } else { show() }
    }

    func show() {
        // Read the front app before the panel exists: it is still the one the
        // person was using.
        context = PasswordsContextReader.capture()
        let panel = ensurePanel()
        presentationID = UUID()
        query = ""
        repromptItem = nil
        selectedID = rows.first?.id
        position(panel)
        installMonitors(for: panel)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.makeKey()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.13
            panel.animator().alphaValue = 1
        }
    }

    func hide() {
        removeMonitors()
        panel?.orderOut(nil)
        repromptItem = nil
    }

    // MARK: - Selection

    func select(_ id: String) { selectedID = id }

    func moveSelection(by offset: Int) {
        let rows = rows
        guard !rows.isEmpty else { return }
        let current = rows.firstIndex { $0.id == selectedID } ?? 0
        selectedID = rows[min(max(current + offset, 0), rows.count - 1)].id
    }

    private func resetSelectionForQueryChange() {
        selectedID = rows.first?.id
    }

    var selectedItem: PasswordItem? {
        rows.first { $0.id == selectedID }
    }

    /// The rows appear after an unlock or a sync, under a selection made when
    /// there were none; Enter must have something to act on.
    func ensureSelection() {
        if selectedItem == nil { selectedID = rows.first?.id }
    }

    // MARK: - Filling and copying

    func fillSelection(mode: PasswordsTyping.Mode) {
        guard let item = selectedItem else { return }
        fill(item, mode: mode)
    }

    func fill(_ item: PasswordItem, mode: PasswordsTyping.Mode, repromptChecked: Bool = false) {
        guard !item.isOrganization else { return }
        if item.reprompt, !repromptChecked {
            repromptContinuation = { [weak self] in self?.fill($0, mode: mode, repromptChecked: true) }
            repromptItem = item
            return
        }
        let targetPID = context?.pid
        hide()
        PasswordsService.shared.noteActivity()
        // Nex in front means the typing would land in our own fields.
        if NSWorkspace.shared.frontmostApplication?.processIdentifier
            == ProcessInfo.processInfo.processIdentifier {
            NSSound.beep()
            return
        }
        guard AXIsProcessTrusted() else {
            if promptedForAccessibility {
                NSSound.beep()
            } else {
                promptedForAccessibility = true
                Permissions.shared.requestAccessibility()
            }
            return
        }
        let pressReturn = UserDefaults.standard.bool(forKey: DefaultsKey.passwordsPressReturnAfterFill)
        guard !item.external else {
            // 1Password hands the password over only now, after its approval.
            Task { @MainActor in
                guard let password = await PasswordsStore.shared.password(for: item) else {
                    NSSound.beep()
                    return
                }
                self.type(item, password: password, mode: mode, pressReturn: pressReturn, targetPID: targetPID)
            }
            return
        }
        type(item, password: item.password, mode: mode, pressReturn: pressReturn, targetPID: targetPID)
    }

    private func type(_ item: PasswordItem, password: String, mode: PasswordsTyping.Mode,
                      pressReturn: Bool, targetPID: pid_t?) {
        // A beat for the panel to leave the screen; the target kept focus.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            PasswordsTyping.type(username: item.username, password: password,
                                 mode: mode, pressReturn: pressReturn, targetPID: targetPID) { outcome in
                switch outcome {
                case .typed:
                    break
                case .modifiersHeld, .wrongApp:
                    NSSound.beep()
                case .secureInput:
                    // Nothing may be typed into a secure field. The password
                    // goes to the clipboard instead, briefly.
                    PasswordsService.shared.copy(password, label: "password")
                    QuickToolHUD.show(icon: "lock.fill",
                                      message: FeatureStrings.passwords(L10n.shared.language).secureInputBlocked)
                }
            }
        }
    }

    func copySelected(_ field: CopyField) {
        guard let item = selectedItem else { return }
        copy(item, field)
    }

    enum CopyField { case username, password, code }

    func copy(_ item: PasswordItem, _ field: CopyField, repromptChecked: Bool = false) {
        // The master password guards the secrets, not the username.
        if item.reprompt, field != .username, !repromptChecked {
            repromptContinuation = { [weak self] in self?.copy($0, field, repromptChecked: true) }
            repromptItem = item
            return
        }
        let strings = FeatureStrings.passwords(L10n.shared.language)
        switch field {
        case .username:
            PasswordsService.shared.copy(item.username, label: strings.usernameLabel)
            flash(String(format: strings.copiedFormat, strings.usernameLabel))
        case .password, .code:
            Task { @MainActor in
                let value = field == .password
                    ? await PasswordsStore.shared.password(for: item)
                    : await PasswordsStore.shared.oneTimeCode(for: item)
                guard let value, !value.isEmpty else {
                    if item.external { NSSound.beep() }
                    return
                }
                let label = field == .password ? strings.passwordLabel : strings.copyCode
                PasswordsService.shared.copy(value, label: label)
                self.flash(String(format: strings.copiedFormat, label))
            }
        }
    }

    /// The master password checked out: run whatever asked for it.
    func completeReprompt(_ item: PasswordItem) {
        let continuation = repromptContinuation
        repromptItem = nil
        continuation?(item)
    }

    private func flash(_ text: String) {
        noticeWork?.cancel()
        notice = text
        let work = DispatchWorkItem { [weak self] in self?.notice = nil }
        noticeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    // MARK: - Panel

    private final class KeyablePanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let panel = KeyablePanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 420),
                                 styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.title = "Nex"
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingController(rootView: PasswordsPanelView())
        host.sizingOptions = .preferredContentSize
        panel.contentViewController = host
        self.panel = panel
        return panel
    }

    private func position(_ panel: NSPanel) {
        panel.contentViewController?.view.layoutSubtreeIfNeeded()
        let size = panel.contentViewController?.view.fittingSize ?? NSSize(width: 460, height: 420)
        let screen = NSScreen.pointerVisibleFrame
        let x = screen.midX - size.width / 2
        let y = screen.minY + (screen.height - size.height) * 0.62
        panel.setFrame(NSRect(x: max(screen.minX + 16, min(x, screen.maxX - size.width - 16)),
                              y: max(screen.minY + 16, y),
                              width: size.width, height: size.height),
                       display: true, animate: false)
    }

    func refreshPanelLayout() {
        guard let panel, panel.isVisible else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let panel = self.panel, panel.isVisible else { return }
            panel.contentViewController?.view.layoutSubtreeIfNeeded()
            let size = panel.contentViewController?.view.fittingSize ?? panel.frame.size
            var frame = panel.frame
            frame.origin.y = frame.maxY - size.height
            frame.size = size
            panel.setFrame(frame, display: true, animate: false)
        }
    }

    // MARK: - Monitors

    private func installMonitors(for panel: NSPanel) {
        removeMonitors()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak panel] event in
            guard let self, let panel, event.window === panel else { return event }
            if let editor = panel.firstResponder as? NSTextView, editor.hasMarkedText() { return event }
            // The unlock and reprompt forms own their keys.
            if PasswordsStore.shared.state != .unlocked || self.repromptItem != nil {
                if Int(event.keyCode) == kVK_Escape {
                    if self.repromptItem != nil { self.repromptItem = nil } else { self.hide() }
                    return nil
                }
                return event
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            switch Int(event.keyCode) {
            case kVK_Escape:
                self.hide()
                return nil
            case kVK_Return, kVK_ANSI_KeypadEnter:
                self.fillSelection(mode: flags.contains(.option) ? .passwordOnly : .both)
                return nil
            case kVK_UpArrow:
                self.moveSelection(by: -1)
                return nil
            case kVK_DownArrow:
                self.moveSelection(by: 1)
                return nil
            case kVK_ANSI_C where flags.contains(.command):
                self.copySelected(flags.contains(.shift) ? .username : .password)
                return nil
            case kVK_ANSI_T where flags.contains(.command):
                self.copySelected(.code)
                return nil
            default:
                return event
            }
        }
        let mouseEvents: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        localClickMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseEvents) { [weak self, weak panel] event in
            guard let self, let panel, panel.isVisible else { return event }
            if event.window !== panel, !Self.mouseIsInside(panel) { self.hide() }
            return event
        }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: mouseEvents) { [weak self, weak panel] event in
            Task { @MainActor in
                guard let self, let panel, panel.isVisible else { return }
                if event.windowNumber != panel.windowNumber, !Self.mouseIsInside(panel) { self.hide() }
            }
        }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
            Task { @MainActor in self?.hide() }
        }
    }

    private func removeMonitors() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor); self.keyMonitor = nil }
        if let localClickMonitor { NSEvent.removeMonitor(localClickMonitor); self.localClickMonitor = nil }
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor); self.outsideClickMonitor = nil }
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
            self.activationObserver = nil
        }
    }

    private static func mouseIsInside(_ panel: NSPanel) -> Bool {
        panel.frame.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
    }
}
