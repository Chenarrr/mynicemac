import AppKit

/// The world clock's own menu bar item: a city or two and their times, kept
/// to the minute; a click lists every city.
@MainActor
final class WorldClockStatusItem: NSObject {
    static let shared = WorldClockStatusItem()

    private var item: NSStatusItem?
    private var timer: Timer?

    private var wanted: Bool {
        AppFeature.worldClock.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.worldClockMenuBar)
            && !WorldClock.load().isEmpty
    }

    func sync() {
        if wanted {
            if item == nil {
                guard let item = NexStatusBar.item(withLength: NSStatusItem.variableLength) else { return }
                item.autosaveName = "nex.world-clock"
                item.button?.target = self
                item.button?.action = #selector(clicked)
                self.item = item
            }
            refresh()
            schedule()
        } else if let item {
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
            timer?.invalidate()
            timer = nil
        }
    }

    /// Ticks on the minute, not every second: the item says nothing finer.
    private func schedule() {
        timer?.invalidate()
        let now = Date()
        let next = Calendar.current.nextDate(after: now, matching: DateComponents(second: 0),
                                             matchingPolicy: .nextTime) ?? now.addingTimeInterval(60)
        let timer = Timer(fire: next, interval: 60, repeats: true) { _ in
            MainActor.assumeIsolated { WorldClockStatusItem.shared.refresh() }
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func refresh() {
        let count = max(1, min(3, UserDefaults.standard.integer(forKey: DefaultsKey.worldClockMenuBarCount)))
        let now = Date()
        let text = WorldClock.load().prefix(count)
            .map { "\($0.short) \(WorldClock.time(now, in: $0.timeZone))" }
            .joined(separator: "   ")
        item?.button?.attributedTitle = NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular),
        ])
    }

    @objc private func clicked() {
        let menu = NSMenu()
        let now = Date()
        for city in WorldClock.load() {
            var line = "\(city.name)   \(WorldClock.time(now, in: city.timeZone))   \(WorldClock.offset(of: city.timeZone, at: now))"
            if let day = WorldClock.dayWord(WorldClock.dayShift(of: city.timeZone, at: now)) { line += "   \(day)" }
            let row = NSMenuItem(title: line, action: nil, keyEquivalent: "")
            row.isEnabled = false
            menu.addItem(row)
        }
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("World Clock Settings…") {
            SettingsRouter.shared.page = .worldClock
            appDelegate()?.openSettingsWindow()
        })
        item?.menu = menu
        item?.button?.performClick(nil)
        item?.menu = nil
    }
}
