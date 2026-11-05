import AppKit
import SwiftUI

/// The Displays feature's own menu bar item: every display's controls one
/// click away, the rest in Settings.
///
/// Opening is instant: the popover and its view are made once and kept,
/// and sizes and arrangement are read when displays change, never on the
/// click itself.
@MainActor
final class DisplaysStatusItem: NSObject {
    static let shared = DisplaysStatusItem()

    private var item: NSStatusItem?
    private var screenObserver: NSObjectProtocol?
    private var pendingRead: DispatchWorkItem?

    private lazy var popover: NSPopover = {
        let popover = NSPopover()
        popover.behavior = .transient
        let host = NSHostingController(rootView: DisplaysMenuView(close: { [weak self] in
            self?.popover.performClose(nil)
        }).frame(width: 380).nexDesign())
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        return popover
    }()

    private var wanted: Bool {
        AppFeature.brightness.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.displayMenuBar)
    }

    func sync() {
        if wanted, item == nil {
            guard let item = NexStatusBar.item(withLength: NSStatusItem.squareLength) else { return }
            // A name, so macOS keeps its place, and the menu bar divider finds it.
            item.autosaveName = "nex.displays"
            let image = NSImage(systemSymbolName: "display", accessibilityDescription: "Displays")
            image?.isTemplate = true
            item.button?.image = image
            item.button?.target = self
            item.button?.action = #selector(clicked(_:))
            item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            self.item = item
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.readDisplays() }
            }
            readDisplays()
            // Built a moment after launch rather than on the first click,
            // which would otherwise pay for making the whole view.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                MainActor.assumeIsolated { self?.popover.contentViewController?.view.layoutSubtreeIfNeeded() }
            }
        } else if !wanted, let item {
            NSStatusBar.system.removeStatusItem(item)
            self.item = nil
            if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
            screenObserver = nil
            popover.close()
        }
    }

    /// Sizes and arrangement, read a beat after displays settle so a burst of
    /// changes costs one read.
    private func readDisplays() {
        pendingRead?.cancel()
        let work = DispatchWorkItem {
            MainActor.assumeIsolated {
                DisplayResolutionService.shared.refresh()
                DisplayArrangementService.shared.refresh()
            }
        }
        pendingRead = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            StatusItemMenu.show(from: sender, items: [], settingsPage: .displays, hide: {
                UserDefaults.standard.set(false, forKey: DefaultsKey.displayMenuBar)
                MainActor.assumeIsolated { DisplaysStatusItem.shared.sync() }
            })
            return
        }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        NexSpeed.measure("displays menu", budgetMS: 50)
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
    }
}
