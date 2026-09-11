import SwiftUI

struct MenuContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Toggle("Play Wallpapers", isOn: Binding(
            get: { model.isEnabled },
            set: { model.setEnabled($0) }
        ))

        Divider()

        Button("Open Nexwall") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        .keyboardShortcut("o", modifiers: .command)

        if model.library.entries.count > 1 {
            Button("Next Wallpaper") { model.rotateNow() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
        }

        // Straight to a wallpaper without opening the window — the reason a menu bar item
        // exists at all.
        if !model.library.entries.isEmpty {
            Menu("Set Wallpaper") {
                ForEach(model.library.entries.prefix(12)) { entry in
                    Button(entry.displayName) {
                        model.assignToAllDisplays(entryID: entry.id)
                    }
                }
            }
        }

        Button("Reload") {
            model.refreshTargets()
            model.controller.rebuild()
        }

        Divider()

        Button("Quit") { NSApplication.shared.terminate(nil) }
            .keyboardShortcut("q", modifiers: .command)
    }
}
