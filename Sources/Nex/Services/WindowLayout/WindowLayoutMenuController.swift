import AppKit

/// The layout menu in the menu bar, in the shape Rectangle's has: every
/// placement with its shortcut beside it, the person's own layouts, and a way
/// to save the front window as a new one. One click applies.
///
/// ponytail: English only, like the rest of what this fork adds.
///
/// Not main-actor annotated: the service that owns it is not, and every call
/// arrives on the main thread already (preferences sync and menu delegate).
final class WindowLayoutMenuController: NSObject, NSMenuDelegate {
    private var item: NSStatusItem?

    func sync(shown: Bool) {
        guard shown else { return remove() }
        guard item == nil else { return }
        guard let status = NexStatusBar.item(withLength: NSStatusItem.squareLength) else { return }
        status.autosaveName = "nex.windowlayout"
        status.button?.image = NSImage(systemSymbolName: "rectangle.split.2x1",
                                       accessibilityDescription: "Window layout")
        let menu = NSMenu()
        menu.delegate = self
        // The rows say for themselves whether they are available; without this
        // AppKit would re-enable the todo row simply because we answer its
        // selector.
        menu.autoenablesItems = false
        status.menu = menu
        item = status
    }

    private func remove() {
        if let item { NSStatusBar.system.removeStatusItem(item) }
        item = nil
    }

    /// Rebuilt on every open, so a shortcut changed in Settings or a layout
    /// saved a moment ago shows without any bookkeeping.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let text = FeatureStrings.windowLayout(L10n.shared.language)
        let groups: [[WindowLayoutAction]] = [
            [.leftHalf, .rightHalf, .centerHalf, .topHalf, .bottomHalf],
            [.topLeft, .topRight, .bottomLeft, .bottomRight],
            [.leftThird, .centerThird, .rightThird, .leftTwoThirds, .centerTwoThirds, .rightTwoThirds],
            [.firstFourth, .secondFourth, .thirdFourth, .lastFourth, .firstThreeFourths, .lastThreeFourths],
            [.topLeftSixth, .topCenterSixth, .topRightSixth, .bottomLeftSixth, .bottomCenterSixth, .bottomRightSixth],
            [.maximize, .marginMaximize, .maximizeHeight, .larger, .smaller, .center, .restore],
            [.moveUp, .moveDown, .moveLeft, .moveRight],
            [.previousDisplay, .nextDisplay, .fullScreen],
        ]
        for (index, group) in groups.enumerated() {
            if index > 0 { menu.addItem(.separator()) }
            for action in group {
                let entry = NSMenuItem(title: action.title(text), action: #selector(apply(_:)), keyEquivalent: "")
                entry.target = self
                entry.representedObject = action.rawValue
                entry.image = NSImage(systemSymbolName: action.symbolName, accessibilityDescription: nil)
                Self.decorate(entry, with: action.savedShortcut)
                menu.addItem(entry)
            }
        }
        menu.addItem(.separator())
        let layouts = WindowLayoutService.shared.customLayouts
        for layout in layouts {
            let entry = NSMenuItem(title: layout.name, action: #selector(applyCustom(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = layout.id.uuidString
            entry.image = NSImage(systemSymbolName: "star", accessibilityDescription: nil)
            Self.decorate(entry, with: layout.savedShortcut)
            menu.addItem(entry)
        }
        let save = NSMenuItem(title: "Save Current Window as Layout…", action: #selector(saveCurrent), keyEquivalent: "")
        save.target = self
        menu.addItem(save)

        // Todo mode is a thing a person switches on and off through the day,
        // so it belongs here and not only in Settings. Without an app chosen
        // there is nothing to reserve a strip for, so the row says so.
        menu.addItem(.separator())
        let todo = NSMenuItem(title: "Todo Mode", action: #selector(toggleTodo), keyEquivalent: "")
        todo.target = self
        todo.state = WindowLayoutTodo.isEnabled() ? .on : .off
        todo.isEnabled = WindowLayoutTodo.bundleID() != nil
        todo.toolTip = todo.isEnabled ? nil : "Choose the todo app in Settings first."
        menu.addItem(todo)
    }

    /// The shortcut shown the way the menu bar shows shortcuts. A key with no
    /// single-character name (an arrow, a function key) is left blank rather
    /// than shown wrong; the Settings page still lists it.
    private static func decorate(_ entry: NSMenuItem, with shortcut: GlobalShortcut?) {
        guard let shortcut else { return }
        let label = shortcut.displayString
        guard let last = label.last, last.isLetter || last.isNumber else { return }
        entry.keyEquivalent = String(last).lowercased()
        var mask: NSEvent.ModifierFlags = []
        if shortcut.modifiers.contains(.command) { mask.insert(.command) }
        if shortcut.modifiers.contains(.option) { mask.insert(.option) }
        if shortcut.modifiers.contains(.control) { mask.insert(.control) }
        if shortcut.modifiers.contains(.shift) { mask.insert(.shift) }
        entry.keyEquivalentModifierMask = mask
    }

    @objc private func apply(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let action = WindowLayoutAction(rawValue: raw) else { return }
        WindowLayoutService.shared.apply(action)
    }

    @objc private func applyCustom(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let layout = WindowLayoutService.shared.customLayouts.first(where: { $0.id.uuidString == raw }) else { return }
        WindowLayoutService.shared.applyCustom(layout)
    }

    @objc private func toggleTodo() {
        let defaults = UserDefaults.standard
        defaults.set(!WindowLayoutTodo.isEnabled(), forKey: DefaultsKey.windowLayoutTodoEnabled)
        WindowLayoutService.shared.applyTodoPlacement()
    }

    @objc private func saveCurrent() {
        let alert = NSAlert()
        alert.messageText = "Save the front window as a layout"
        alert.informativeText = "Its position and size, relative to the screen, so it can come back with one click or a shortcut."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "Name"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        WindowLayoutService.shared.saveCurrentWindow(named: field.stringValue)
    }
}
