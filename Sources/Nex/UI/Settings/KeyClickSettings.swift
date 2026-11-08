import SwiftUI

/// Settings › Keyboard Clicking.
///
/// ponytail: English only, like the rest of what this fork adds.
struct KeyClickSettings: View {
    @AppStorage(DefaultsKey.keyClickEnabled) private var enabled = true

    var body: some View {
        NexSettingsPage(title: "Keyboard Clicking",
                        subtitle: "Click without the mouse") {
            NexSettingsGroup("Clicking") {
                NexToggleRow(title: "Keyboard Clicking", icon: "keyboard.badge.eye",
                             isOn: $enabled)
                ShortcutPreferenceRow(role: .keyClick, isEnabled: enabled) { KeyClickService.shared.sync() }
                NexSettingsRow("While labels show", icon: "info.circle") {
                    EmptyView()
                }
            }
        }
        .onChange(of: enabled) { _, _ in KeyClickService.shared.sync() }
    }
}
