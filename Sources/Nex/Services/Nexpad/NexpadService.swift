import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

/// Nexpad: the full screen app grid, in the shape the old Launchpad had.
///
/// It owns its window, its hotkey and the arrangement; the rules for what
/// shows and where live in NexpadLayout so they can be tested on their own.
@MainActor
final class NexpadService: ObservableObject {
    static let shared = NexpadService()

    @Published private(set) var items: [NexpadItem] = []
    /// The arrangement, folders included. `items` stays the flat scan.
    @Published private(set) var elements: [NexpadElement] = []
    /// The folder whose contents are open over the grid, if any.
    @Published var openFolderID: String?
    @Published var draggingID: String?
    @Published var query = ""
    @Published private(set) var isVisible = false
    /// Bumped on every open so the view can replay its entrance rather than
    /// reusing the state of the last time it was up.
    @Published private(set) var presentationID = UUID()
    /// Which page is showing and which tile the keyboard is on. They live
    /// here because the key monitor drives them, and the search field owns
    /// the focus that would otherwise swallow the arrow keys.
    @Published var page = 0
    @Published var selection = 0
    /// Set while a page turn should animate; a drag that follows the finger
    /// sets it false so the page tracks the gesture exactly.
    @Published var pageCount = 1
    /// Set when macOS refused the shortcut because another app holds it.
    @Published private(set) var shortcutRegistrationFailed = false

    private let hotkey = QuickToolHotkey(id: 61)
    private var window: NSWindow?
    private var keyMonitor: Any?
    private var statusItem: NSStatusItem?

    var columns: Int {
        let stored = UserDefaults.standard.integer(forKey: DefaultsKey.nexpadColumns)
        return stored > 0 ? stored : 7
    }

    var rows: Int {
        let stored = UserDefaults.standard.integer(forKey: DefaultsKey.nexpadRows)
        return stored > 0 ? stored : 5
    }

    private init() {
        hotkey.onPress = { [weak self] in self?.toggle() }
    }

    // MARK: Lifecycle

    func syncWithPreferences() {
        guard AppFeature.nexpad.isAvailable else {
            hotkey.unregister()
            hide()
            removeStatusItem()
            return
        }
        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: DefaultsKey.nexpadShortcutEnabled) as? Bool ?? true
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.nexpadShortcut, fallback: .nexpadDefault)
        shortcutRegistrationFailed = !hotkey.sync(enabled: enabled, shortcut: shortcut)
        syncStatusItem()
    }

    func suspend() {
        hotkey.unregister()
        hide()
    }

    // MARK: The one button

    /// The menu bar button is the point of the thing: one icon, the whole Mac
    /// behind it.
    private func syncStatusItem() {
        let wanted = UserDefaults.standard.object(forKey: DefaultsKey.nexpadMenuBarButton) as? Bool ?? false
        guard wanted else { return removeStatusItem() }
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = "nex.nexpad"
        item.behavior = []
        item.isVisible = true
        item.button?.image = NSImage(systemSymbolName: "square.grid.3x3.fill",
                                     accessibilityDescription: "Nexpad")
        item.button?.target = self
        item.button?.action = #selector(statusItemClicked)
        statusItem = item
    }

    private func removeStatusItem() {
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
    }

    @objc private func statusItemClicked() { toggle() }

    // MARK: Showing

    func toggle() { isVisible ? hide() : show() }

    func show() {
        reload()
        query = ""
        let window = ensureWindow()
        // The grid opens on the screen the pointer is on, like every other
        // surface in the app.
        window.setFrame(NSScreen.pointerFullFrame, display: true)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        installMonitor()
        page = 0
        selection = 0
        presentationID = UUID()
        isVisible = true
    }

    func hide() {
        removeMonitor()
        window?.orderOut(nil)
        isVisible = false
    }

    private final class NexpadWindow: NSWindow {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { true }
    }

    private func ensureWindow() -> NSWindow {
        if let window { return window }
        let window = NexpadWindow(contentRect: NSScreen.pointerFullFrame,
                                  styleMask: [.borderless],
                                  backing: .buffered,
                                  defer: false)
        window.title = "Nexpad"
        window.isReleasedWhenClosed = false
        window.level = .popUpMenu
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.contentViewController = NSHostingController(rootView: NexpadView())
        self.window = window
        return window
    }

    /// The search field keeps focus the whole time, so the arrow keys have to
    /// be taken before they reach it and move the caret instead of the
    /// selection.
    private func installMonitor() {
        removeMonitor()
        // Scroll events are deliberately NOT taken here. They belong to the
        // grid's own paging scroll view: a monitor that swallowed the large
        // flicks and let the small ones through gave the page two masters,
        // and the grid ended up resting between them.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self, self.isVisible else { return event }
            switch Int(event.keyCode) {
            case kVK_Escape:
                // An open folder closes first, then the grid.
                if self.openFolderID != nil { self.openFolderID = nil } else { self.hide() }
            case kVK_LeftArrow:
                self.moveSelection(by: -1)
            case kVK_RightArrow:
                self.moveSelection(by: 1)
            case kVK_UpArrow:
                self.moveSelection(by: -self.columns)
            case kVK_DownArrow:
                self.moveSelection(by: self.columns)
            case kVK_Return, kVK_ANSI_KeypadEnter:
                self.launchSelection()
            default:
                return event
            }
            return nil
        }
    }

    private func removeMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    // MARK: Keyboard navigation

    /// Walks the selection across the page, carrying it onto the next or
    /// previous page at the edges rather than stopping dead.
    func moveSelection(by delta: Int) {
        let perPage = max(1, columns * rows)
        let visible = NexpadArrangement.filtered(elements, query: query)
        guard !visible.isEmpty else { return }
        let absolute = page * perPage + selection + delta
        let clamped = max(0, min(absolute, visible.count - 1))
        page = clamped / perPage
        selection = clamped % perPage
    }

    func launchSelection() {
        let perPage = max(1, columns * rows)
        let visible = NexpadArrangement.filtered(elements, query: query)
        let index = page * perPage + selection
        let element = visible.indices.contains(index) ? visible[index] : visible.first
        switch element {
        case .app(let app): launch(app)
        case .folder(let folder): openFolderID = folder.id
        case .empty, .none: break
        }
    }

    // MARK: Contents

    /// Rescans on every open rather than watching the disk: opening is rare,
    /// the scan is milliseconds, and a watcher would be one more thing kept
    /// alive for a grid nobody is looking at.
    /// The last scan is shown at once; the disk is walked in the background
    /// and the grid updates if anything changed. Opening used to wait on the
    /// walk — three folders and a Spotlight query — every single time.
    func reload() {
        let includeSystem = UserDefaults.standard.object(forKey: DefaultsKey.nexpadIncludeSystemApps) as? Bool ?? true
        if !items.isEmpty {
            elements = NexpadArrangement.merged(saved: savedArrangement, installed: items)
        }
        Task.detached(priority: .userInitiated) { [weak self] in
            let scanned = InstalledApps.installedApplications(includeSystemApplications: includeSystem)
                .map { NexpadItem(id: $0.bundleID ?? $0.url.path,
                                  name: $0.name,
                                  path: $0.url.path,
                                  isSystem: $0.isSystem) }
            await self?.apply(scan: scanned)
        }
    }

    private func apply(scan scanned: [NexpadItem]) {
        // An app that was installed, removed or updated since the last open
        // may have a different icon; the cache is only trusted while the set
        // of paths is the one it was filled from.
        if Set(scanned.map(\.path)) != Set(items.map(\.path)) {
            AppIconCache.invalidate()
        }
        items = scanned
        elements = NexpadArrangement.merged(saved: savedArrangement, installed: scanned)
    }

    private var savedArrangement: [NexpadElement] {
        guard let data = UserDefaults.standard.data(forKey: DefaultsKey.nexpadOrder),
              let decoded = try? JSONDecoder().decode([NexpadElement].self, from: data) else { return [] }
        return decoded
    }

    private func persistArrangement() {
        guard let data = try? JSONEncoder().encode(elements) else { return }
        UserDefaults.standard.set(data, forKey: DefaultsKey.nexpadOrder)
    }

    /// One tile dropped onto another: makes a folder, joins one, or moves.
    func drop(_ dragged: String, onto target: String) {
        elements = NexpadArrangement.drop(elements, dragged: dragged, onto: target)
        draggingID = nil
        persistArrangement()
    }

    func removeFromFolder(_ appID: String, folderID: String) {
        elements = NexpadArrangement.removeFromFolder(elements, folderID: folderID, appID: appID)
        openFolderID = nil
        persistArrangement()
    }

    func renameFolder(_ folderID: String, to name: String) {
        guard let index = elements.firstIndex(where: { $0.id == folderID }),
              case .folder(var folder) = elements[index] else { return }
        folder.name = name
        elements[index] = .folder(folder)
        persistArrangement()
    }

    func folder(_ id: String) -> NexpadFolder? {
        for element in elements {
            if case .folder(let folder) = element, folder.id == id { return folder }
        }
        return nil
    }

    /// Forgets folders and arrangement, back to plain alphabetical.
    func resetArrangement() {
        UserDefaults.standard.removeObject(forKey: DefaultsKey.nexpadOrder)
        openFolderID = nil
        reload()
    }

    func launch(_ item: NexpadItem) {
        hide()
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: item.path),
                                           configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if error != nil { DispatchQueue.main.async { NSSound.beep() } }
        }
    }

    func reveal(_ item: NexpadItem) {
        hide()
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
    }
}
