import AppKit

/// Hides other apps' menu bar icons: ⌘-drag any of them left of the divider
/// and it goes out of sight; a click on the arrow brings them back for a
/// moment. The divider is a status item that grows wide enough to push
/// everything on its left off the bar, which is all the system lets an app
/// do with icons it does not own.
@MainActor
final class MenuBarHider: NSObject {
    static let shared = MenuBarHider()

    static let arrowName = "nex.hider.arrow"
    static let dividerName = "nex.hider.divider"

    private var arrow: NSStatusItem?
    private var divider: NSStatusItem?
    private var collapseWork: DispatchWorkItem?
    /// The icons left of the divider are on show.
    private(set) var isRevealed = false

    /// Wide enough to push every icon on its left past any screen's edge.
    private static let hidingLength: CGFloat = 10_000
    private static let revealedFor: TimeInterval = 10

    /// The line and the arrow are in the menu bar.
    var isInstalled: Bool { divider != nil }

    /// Moves an icon behind the line, or out from behind it: the line opens,
    /// the icon is ⌘-dragged across, the line closes. The arrow appears with
    /// the first hidden icon and leaves with the last.
    func move(_ entry: MenuBarEntry, hidden: Bool, then done: @escaping () -> Void) {
        guard !entry.isFixed else { return done() }
        if hidden, !isInstalled {
            UserDefaults.standard.set(true, forKey: DefaultsKey.menuBarHiderEnabled)
            install()
        }
        guard isInstalled else { return done() }
        isRevealed = true
        collapseWork?.cancel()
        apply()
        // A moment for the bar to lay the opened line out before reading it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            MainActor.assumeIsolated {
                let layout = MenuBarItems.read(withImages: false)
                guard let self,
                      let item = (layout.shown + layout.hidden).first(where: { $0.id == entry.id }),
                      let target = hidden ? layout.divider.map({ CGPoint(x: $0.minX - 3, y: $0.midY) })
                                          : layout.arrow.map({ CGPoint(x: $0.maxX + 3, y: $0.midY) })
                else {
                    self?.collapse()
                    return done()
                }
                let start = CGPoint(x: item.frame.midX, y: item.frame.midY)
                DispatchQueue.global(qos: .userInitiated).async {
                    MenuBarItems.drag(from: start, to: target)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        MainActor.assumeIsolated {
                            self.collapse()
                            // Nothing left behind the line: the arrow goes too.
                            if !hidden, MenuBarItems.read(withImages: false).hidden.isEmpty {
                                UserDefaults.standard.set(false, forKey: DefaultsKey.menuBarHiderEnabled)
                                self.remove()
                            }
                            done()
                        }
                    }
                }
            }
        }
    }

    /// Takes an icon out of the menu bar: one of Nex's by its own setting,
    /// any other by ⌘-dragging it off the bar, as by hand. Reports false when
    /// its app keeps it there. Taken-out icons are kept to bring back.
    func remove(_ entry: MenuBarEntry, then done: @escaping (Bool) -> Void) {
        if let own = NexMenuBarIcon(rawValue: entry.name) {
            own.set(false)
            return done(true)
        }
        guard !entry.isFixed, !entry.isNexMain else { return done(false) }
        // An icon behind the line comes out first, so there is something to drag.
        let behindLine = isInstalled && !isRevealed && entry.frame.maxX < 0
        if behindLine { reveal(untilCollapsed: true) }
        DispatchQueue.main.asyncAfter(deadline: .now() + (behindLine ? 0.45 : 0.05)) { [weak self] in
            MainActor.assumeIsolated {
                let layout = MenuBarItems.read(withImages: false)
                guard let self, let item = (layout.shown + layout.hidden).first(where: { $0.id == entry.id }),
                      item.frame.minX >= 0 else {
                    if behindLine { self?.collapse() }
                    return done(false)
                }
                let start = CGPoint(x: item.frame.midX, y: item.frame.midY)
                DispatchQueue.global(qos: .userInitiated).async {
                    MenuBarItems.dragOff(from: start)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                        MainActor.assumeIsolated {
                            let still = MenuBarItems.read(withImages: false).shown.contains { $0.id == entry.id }
                            if behindLine { self.collapse() }
                            if !still, let bundleID = entry.bundleID {
                                var removed = RemovedMenuBarIcon.load().filter { !($0.bundleID == bundleID && $0.name == entry.name) }
                                removed.append(RemovedMenuBarIcon(bundleID: bundleID, name: entry.name, title: entry.title,
                                                                  png: entry.image.flatMap(Self.png)))
                                RemovedMenuBarIcon.save(removed)
                            }
                            done(!still)
                        }
                    }
                }
            }
        }
    }

    /// Brings back an icon taken out from Nex.
    func restore(_ icon: RemovedMenuBarIcon) {
        RemovedMenuBarIcon.save(RemovedMenuBarIcon.load().filter { $0 != icon })
        DispatchQueue.global(qos: .userInitiated).async { MenuBarItems.restore(icon) }
    }

    private static func png(_ image: NSImage) -> Data? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:])
    }

    func syncWithPreferences() {
        if UserDefaults.standard.bool(forKey: DefaultsKey.menuBarHiderEnabled) { install() } else { remove() }
    }

    /// The arrow goes when nothing is left behind the line, however the
    /// last icon left: dragged out, switched off or its app quit. Never at
    /// launch: the apps whose icons hide may not have started yet.
    func tidy() {
        guard isInstalled, !isRevealed, MenuBarItems.read(withImages: false).hidden.isEmpty else { return }
        UserDefaults.standard.set(false, forKey: DefaultsKey.menuBarHiderEnabled)
        remove()
    }

    /// Shows the hidden icons for a moment, then hides them again; or, for
    /// the panel of an icon behind the line, until the panel closes.
    func reveal(untilCollapsed: Bool = false) {
        guard divider != nil else { return }
        isRevealed = true
        apply()
        collapseWork?.cancel()
        guard !untilCollapsed else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.collapse() }
        }
        collapseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.revealedFor, execute: work)
    }

    func collapse() {
        collapseWork?.cancel()
        isRevealed = false
        apply()
    }

    private func install() {
        guard !RenderOnly.active, arrow == nil else { return }
        placeOnFirstUse()
        guard let arrow = NexStatusBar.item(withLength: NSStatusItem.variableLength) else { return }
        arrow.autosaveName = Self.arrowName
        arrow.behavior = []
        arrow.button?.target = self
        arrow.button?.action = #selector(arrowClicked)
        arrow.button?.setAccessibilityLabel("Hidden menu bar icons")
        guard let divider = NexStatusBar.item(withLength: NSStatusItem.variableLength) else { return }
        divider.autosaveName = Self.dividerName
        divider.behavior = []
        divider.button?.image = Self.dividerImage
        divider.button?.toolTip = "⌘-drag icons to the left of this line to hide them"
        divider.button?.setAccessibilityLabel("Hidden icons divider")
        self.arrow = arrow
        self.divider = divider
        collapse()
    }

    /// macOS orders the icons by a remembered distance from the right edge,
    /// and puts an icon with none on the far left. The first time, Nex's own
    /// icons get theirs written down where they stand, and the line goes just
    /// past the leftmost icon, so nothing is hidden until one is dragged
    /// past it. After that macOS keeps wherever the person moves them.
    private func placeOnFirstUse() {
        let defaults = UserDefaults.standard
        let dividerKey = Self.positionKey(Self.dividerName)
        guard defaults.object(forKey: dividerKey) == nil, let screen = NSScreen.screens.first,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
        else { return }
        let right = screen.frame.maxX
        let statusLevel = Int(CGWindowLevelForKey(.statusWindow))
        var farthest: CGFloat = 0
        var places: [String: CGFloat] = [:]
        for window in windows where window[kCGWindowLayer as String] as? Int == statusLevel {
            guard let bounds = window[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = bounds["X"], let y = bounds["Y"], let width = bounds["Width"],
                  y < 40, x >= 0, x < right else { continue }
            farthest = max(farthest, right - x)
            if let name = window[kCGWindowName as String] as? String,
               name.hasPrefix(StatusItemPlacementSupport.mainAutosaveName) || name.hasPrefix("nex.") {
                places[name] = right - x - width
            }
        }
        defaults.set(farthest + 20, forKey: dividerKey)
        defaults.set(farthest + 10, forKey: Self.positionKey(Self.arrowName))
        rebuildNexIcons(at: places)
    }

    /// Nex's icons are made again, each at the place it stands now: an icon
    /// made before its place was written has none, and macOS would put it on
    /// the far left, behind the line. AppKit forgets an icon's place as it is
    /// taken away, so the place is written between the two.
    private func rebuildNexIcons(at places: [String: CGFloat]) {
        let defaults = UserDefaults.standard
        func keep(_ name: String) {
            if let place = places[name] { defaults.set(place, forKey: Self.positionKey(name)) }
        }
        let icons: [(name: String, key: String, fallback: Bool, sync: () -> Void)] = [
            ("nex.nexpad", DefaultsKey.nexpadMenuBarButton, false, { NexpadService.shared.syncWithPreferences() }),
            ("nex.claude-usage", DefaultsKey.claudeMenuBarEnabled, true, { ClaudeUsageService.shared.syncWithPreferences() }),
            ("nex.displays", DefaultsKey.displayMenuBar, true, { DisplaysStatusItem.shared.sync() }),
            ("nex.windowlayout", DefaultsKey.windowLayoutMenuBarItem, true, { WindowLayoutService.shared.syncWithPreferences() }),
            ("nex.battery-care", DefaultsKey.batteryCareMenuBar, false, { BatteryCareStatusItem.shared.sync() }),
        ]
        for icon in icons where places[icon.name] != nil && defaults.object(forKey: icon.key) as? Bool ?? icon.fallback {
            defaults.set(false, forKey: icon.key)
            icon.sync()
            keep(icon.name)
            defaults.set(true, forKey: icon.key)
            icon.sync()
        }
        let main = StatusItemPlacementSupport.mainAutosaveName(in: defaults)
        if places[main] != nil {
            appDelegate()?.rebuildStatusItem { keep(main) }
        }
    }

    private static func positionKey(_ name: String) -> String { "NSStatusItem Preferred Position \(name)" }

    private func remove() {
        collapseWork?.cancel()
        if let arrow { NSStatusBar.system.removeStatusItem(arrow) }
        if let divider { NSStatusBar.system.removeStatusItem(divider) }
        arrow = nil
        divider = nil
        isRevealed = false
    }

    private func apply() {
        divider?.length = isRevealed ? NSStatusItem.variableLength : Self.hidingLength
        arrow?.button?.image = NSImage(systemSymbolName: isRevealed ? "chevron.compact.right" : "chevron.compact.left",
                                       accessibilityDescription: nil)
        arrow?.button?.toolTip = isRevealed ? "Hide the icons left of the line" : "Show hidden icons"
    }

    @objc private func arrowClicked() {
        isRevealed ? collapse() : reveal()
    }

    /// A short upright line, so the divider is easy to find while revealed.
    private static let dividerImage: NSImage = {
        let image = NSImage(size: NSSize(width: 8, height: 16), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: rect.midX - 0.75, y: 2, width: 1.5, height: rect.height - 4),
                         xRadius: 0.75, yRadius: 0.75).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()
}
