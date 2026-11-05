import AppKit
import SwiftUI
import Combine

/// Owns the Claude usage menu bar item and the polling behind it.
///
/// It keeps its own status item rather than joining the metrics pipeline:
/// those values come from the local sampler on a fast timer, this one comes
/// off the network on a slow one, and threading it through the sampler would
/// couple two things that have nothing to say to each other.
@MainActor
final class ClaudeUsageService {
    static let shared = ClaudeUsageService()

    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var cancellables = Set<AnyCancellable>()
    private let store = ClaudeUsageStore.shared

    private init() {}

    func syncWithPreferences() {
        guard !RenderOnly.active else { return }
        guard AppFeature.claudeUsage.isAvailable else {
            store.stop()
            removeStatusItem()
            cancellables.removeAll()
            return
        }

        if cancellables.isEmpty {
            store.$states
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.render() }
                .store(in: &cancellables)
            store.$accounts
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.render() }
                .store(in: &cancellables)
        }
        store.start()
        render()
    }

    /// The menu bar shows the session percentage, the reading that actually
    /// governs whether the next prompt goes through.
    private func render() {
        let enabled = UserDefaults.standard.object(forKey: DefaultsKey.claudeMenuBarEnabled) as? Bool ?? true
        let shown = store.accounts.filter(\.showsInMenuBar)
        guard enabled, !shown.isEmpty else {
            removeStatusItem()
            return
        }

        guard let item = statusItem ?? installStatusItem() else { return }
        let showWeekly = UserDefaults.standard.bool(forKey: DefaultsKey.claudeMenuBarShowsWeekly)
        let now = Date()
        let parts: [String] = shown.compactMap { account in
            guard let snapshot = store.states[account.id]?.snapshot else { return nil }
            let session = Int(snapshot.session.percent(at: now).rounded())
            let prefix = shown.count > 1 ? "\(account.label.prefix(1)) " : "S "
            guard showWeekly else { return "\(prefix)\(session)%" }
            return "\(prefix)\(session)% · W \(Int(snapshot.weekly.percent(at: now).rounded()))%"
        }
        guard let button = item.button else { return }
        guard !parts.isEmpty else {
            button.image = Self.ringImage(fraction: nil)
            button.imagePosition = .imageOnly
            button.title = ""
            return
        }
        // One ring for the first account's session, the way the system shows
        // a level: the shape reads at a glance, the number confirms it.
        let fraction = shown.first.flatMap { store.states[$0.id]?.snapshot?.session.percent(at: now) }
            .map { min(max($0 / 100, 0), 1) }
        let title = " " + parts.joined(separator: "  ").replacingOccurrences(of: "S ", with: "")
        guard button.title != title else { return }
        if let layer = button.layer, AppAppearanceController.shared.motion != .off,
           !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = AppAppearanceController.shared.motion == .fast ? 0.12 : 0.22
            layer.add(fade, forKey: "nex.claude.value")
        }
        button.image = Self.ringImage(fraction: fraction)
        button.imagePosition = .imageLeading
        button.title = title
    }

    /// A 14 pt ring, filled clockwise from the top by the session's share.
    /// A template, so the menu bar tints it for light, dark and wallpaper.
    static func ringImage(fraction: Double?) -> NSImage {
        let size = NSSize(width: 14, height: 14)
        let image = NSImage(size: size, flipped: false) { rect in
            let inset = rect.insetBy(dx: 1.5, dy: 1.5)
            let track = NSBezierPath(ovalIn: inset)
            track.lineWidth = 2
            NSColor.black.withAlphaComponent(0.3).setStroke()
            track.stroke()
            guard let fraction, fraction > 0 else { return true }
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: inset.width / 2,
                          startAngle: 90, endAngle: 90 - 360 * fraction, clockwise: true)
            arc.lineWidth = 2
            arc.lineCapStyle = .round
            NSColor.black.setStroke()
            arc.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Claude usage"
        return image
    }

    private func installStatusItem() -> NSStatusItem? {
        guard let item = NexStatusBar.item(withLength: NSStatusItem.variableLength) else { return nil }
        item.autosaveName = "nex.claude-usage"
        item.behavior = []
        statusItem = item
        item.isVisible = true
        if let button = item.button {
            button.font = MenuBarRenderer.statusFont(stacked: false)
            button.alignment = .left
            button.cell?.usesSingleLineMode = true
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        return item
    }

    private func removeStatusItem() {
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
    }

    /// Click opens the usage panel; right-click (or Control-click) the
    /// item's own menu, the way the system's menu bar items behave.
    @objc private func clicked() {
        guard let button = statusItem?.button else { return }
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            StatusItemMenu.show(from: button, items: [
                .init(title: "Refresh now") { Task { await ClaudeUsageStore.shared.refreshAll() } },
                .init(title: "Open Claude usage on the web") {
                    NSWorkspace.shared.open(URL(string: "https://claude.ai/settings/usage")!)
                },
            ], settingsPage: .monitor, hide: { [weak self] in self?.hideFromMenuBar() })
            return
        }
        togglePopover(from: button)
    }

    private func togglePopover(from button: NSStatusBarButton) {
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        let popover = self.popover ?? {
            let made = NSPopover()
            made.behavior = .transient
            made.animates = true
            let host = NSHostingController(rootView: ClaudePopoverView())
            // The popover follows the content's own height as accounts and
            // rows come and go.
            host.sizingOptions = [.preferredContentSize]
            made.contentViewController = host
            return made
        }()
        self.popover = popover
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// Takes every account's number out of the menu bar; the panel still
    /// shows them, and Settings brings the item back.
    private func hideFromMenuBar() {
        for account in store.accounts where account.showsInMenuBar {
            var changed = account
            changed.showsInMenuBar = false
            store.update(changed)
        }
        render()
    }
}
