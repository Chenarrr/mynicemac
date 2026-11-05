import AppKit
import SwiftUI

/// Battery Care's own menu bar item: the charge and what the
/// charger is doing, with the full controls a click away.
final class BatteryCareStatusItem: NSObject {
    static let shared = BatteryCareStatusItem()

    private var item: NSStatusItem?
    private var popover: NSPopover?

    private var wanted: Bool {
        AppFeature.batteryCare.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.batteryCareMenuBar)
            && BatteryCareService.readBattery() != nil
    }

    func sync() {
        if wanted, item == nil {
            guard let item = NexStatusBar.item(withLength: NSStatusItem.variableLength) else { return }
            // A name, so macOS keeps its place, and the menu bar divider finds it.
            item.autosaveName = "nex.battery-care"
            item.button?.target = self
            item.button?.action = #selector(clicked(_:))
            item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            item.button?.imagePosition = .imageLeading
            self.item = item
            refresh()
        } else if !wanted, let item {
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
            popover?.close()
        }
    }

    func refresh() {
        guard let button = item?.button, let reading = BatteryCareService.shared.reading else { return }
        let command = BatteryCareService.shared.command
        let symbol: String
        if !command.adapterEnabled {
            symbol = "battery.75percent"
        } else if reading.isCharging {
            symbol = "battery.100percent.bolt"
        } else if reading.pluggedIn {
            symbol = "powerplug.fill"
        } else {
            symbol = "battery.75percent"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Battery")
        image?.isTemplate = true
        button.image = image
        button.title = " \(reading.percent)%"
        button.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            StatusItemMenu.show(from: sender, items: [
                .init(title: "Top Up to 100%") { BatteryCareService.shared.topUpNow() },
            ], settingsPage: .batteryCare, hide: {
                UserDefaults.standard.set(false, forKey: DefaultsKey.batteryCareMenuBar)
                BatteryCareStatusItem.shared.sync()
            })
            return
        }
        if let popover, popover.isShown {
            popover.performClose(nil)
            return
        }
        let popover = NSPopover()
        popover.behavior = .transient
        let host = NSHostingController(rootView: BatteryCareView().padding(16).frame(width: 380).nexDesign())
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        self.popover = popover
    }
}
