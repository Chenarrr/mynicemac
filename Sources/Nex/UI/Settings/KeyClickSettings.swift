import SwiftUI

/// Settings › Keyboard Clicking.
///
/// ponytail: English only, like the rest of what this fork adds.
struct KeyClickSettings: View {
    @AppStorage(DefaultsKey.keyClickEnabled) private var enabled = true

    var body: some View {
        NexSettingsPage(title: "Keyboard Clicking",
                        subtitle: "Click anything in the window in front without the mouse") {
            NexSettingsGroup("Clicking") {
                NexToggleRow(title: "Keyboard Clicking", icon: "keyboard.badge.eye",
                             subtitle: "The shortcut puts a label on every button, link and field; type one to click it",
                             isOn: $enabled)
                ShortcutPreferenceRow(role: .keyClick, isEnabled: enabled) { KeyClickService.shared.sync() }
                NexSettingsRow("While labels show", icon: "info.circle",
                               subtitle: "⇧ with the last letter right-clicks · ⌥ only moves the pointer · ⌫ takes a letter back · Esc lets go") {
                    EmptyView()
                }
            }
        }
        .onChange(of: enabled) { _, _ in KeyClickService.shared.sync() }
    }
}
