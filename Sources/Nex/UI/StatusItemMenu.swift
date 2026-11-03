import AppKit
import SwiftUI

/// The right-click menu every Nex menu bar item shares: its own actions,
/// then its Settings page, Hide, and Quit, in the order the system's own
/// items use.
enum StatusItemMenu {
    struct Action {
        let title: String
        let run: () -> Void
    }

    static func show(from button: NSStatusBarButton,
                     items: [Action],
                     settingsPage: SettingsPage,
                     hide: @escaping () -> Void) {
        let menu = NSMenu()
        let target = MenuTarget(actions: items.map(\.run) + [
            {
                SettingsRouter.shared.page = settingsPage
                appDelegate()?.openSettingsWindow()
            },
            hide,
            { NSApp.terminate(nil) },
        ])
        for (index, action) in items.enumerated() {
            menu.addItem(target.item(action.title, tag: index))
        }
        menu.addItem(.separator())
        menu.addItem(target.item("Settings…", tag: items.count))
        menu.addItem(target.item("Hide from Menu Bar", tag: items.count + 1))
        menu.addItem(.separator())
        menu.addItem(target.item("Quit Nex", tag: items.count + 2))
        // The menu holds its target only weakly; keep it alive while it shows.
        objc_setAssociatedObject(menu, &MenuTarget.key, target, .OBJC_ASSOCIATION_RETAIN)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    private final class MenuTarget: NSObject {
        static var key = 0
        let actions: [() -> Void]

        init(actions: [() -> Void]) { self.actions = actions }

        func item(_ title: String, tag: Int) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: #selector(run(_:)), keyEquivalent: "")
            item.target = self
            item.tag = tag
            return item
        }

        @objc func run(_ sender: NSMenuItem) {
            guard actions.indices.contains(sender.tag) else { return }
            actions[sender.tag]()
        }
    }
}

/// The Claude menu bar item's panel: the same section as in the Nex panel.
/// The popover brings its own material, so the content sits straight on it
/// instead of adding a second layer of glass.
struct ClaudePopoverView: View {
    var body: some View {
        // The popover is the card: the section sits straight on it.
        ClaudeSection(collapsible: false)
            .environment(\.panelGrouped, true)
            .padding(14)
            .frame(width: 340)
            .fixedSize(horizontal: false, vertical: true)
            .nexDesign()
    }
}
