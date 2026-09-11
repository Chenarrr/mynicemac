import AppKit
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
    private var cancellables = Set<AnyCancellable>()
    private let store = ClaudeUsageStore.shared

    private init() {}

    func syncWithPreferences() {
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

        let item = statusItem ?? installStatusItem()
        let showWeekly = UserDefaults.standard.bool(forKey: DefaultsKey.claudeMenuBarShowsWeekly)
        let now = Date()
        let parts: [String] = shown.compactMap { account in
            guard let snapshot = store.states[account.id]?.snapshot else { return nil }
            let session = Int(snapshot.session.percent(at: now).rounded())
            let prefix = shown.count > 1 ? "\(account.label.prefix(1)) " : "S "
            guard showWeekly else { return "\(prefix)\(session)%" }
            return "\(prefix)\(session)% · W \(Int(snapshot.weekly.percent(at: now).rounded()))%"
        }
        guard !parts.isEmpty else {
            item.button?.title = "Claude …"
            return
        }
        item.button?.title = parts.joined(separator: "  ")
    }

    private func installStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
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
        }
        return item
    }

    private func removeStatusItem() {
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
    }

    @objc private func clicked() {
        Task { await store.refreshAll() }
    }
}
