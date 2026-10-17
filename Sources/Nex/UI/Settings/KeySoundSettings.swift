import SwiftUI

/// Settings › Typing Sounds.
///
/// ponytail: English only, like the rest of what this fork adds.
struct KeySoundSettings: View {
    @ObservedObject private var permissions = Permissions.shared
    @AppStorage(DefaultsKey.keySoundsEnabled) private var enabled = false
    @AppStorage(DefaultsKey.keySoundsPack) private var packRaw = KeySoundPack.cream.rawValue
    @AppStorage(DefaultsKey.keySoundsVolume) private var volume = 0.6
    @AppStorage(DefaultsKey.keySoundsVariation) private var variation = 0.5
    @AppStorage(DefaultsKey.keySoundsRelease) private var release = false
    @AppStorage(DefaultsKey.keySoundsModifiers) private var modifiers = false

    var body: some View {
        NexSettingsPage(title: "Typing Sounds", subtitle: "A mechanical keyboard's sound on every key you press") {
            if !permissions.accessibility {
                NexSettingsGroup {
                    NexSettingsRow("Accessibility needed", icon: "exclamationmark.triangle.fill",
                                   subtitle: "Typing Sounds hears key presses through Accessibility. It never sees what you type.") {
                        Button("Open Settings") { Permissions.shared.openAccessibilitySettings() }
                    }
                }
            }
            NexSettingsGroup("Sound") {
                NexToggleRow(title: "Typing sounds", icon: "keyboard.fill",
                             subtitle: "Plays on any keyboard, built in or plugged in", isOn: $enabled)
                NexSettingsRow("Switch", icon: "waveform") {
                    Picker("", selection: $packRaw) {
                        ForEach(KeySoundPack.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .labelsHidden()
                    .frame(width: 200)
                }
                NexSettingsRow("Try it", icon: "play.circle", subtitle: "Hear a key, the space bar and return") {
                    HStack(spacing: 6) {
                        Button("Key") { KeySoundService.shared.preview(.key) }
                        Button("Space") { KeySoundService.shared.preview(.space) }
                        Button("Return") { KeySoundService.shared.preview(.enter) }
                    }
                }
                NexPercentSliderRow(title: "Volume", icon: "speaker.wave.2.fill", value: $volume)
                NexPercentSliderRow(title: "Variation", icon: "dial.medium",
                                    subtitle: "How much each press differs from the last, like a real board",
                                    value: $variation)
            }
            NexSettingsGroup("Keys") {
                NexToggleRow(title: "Release sound", icon: "arrow.up.circle",
                             subtitle: "A softer sound as each key comes back up", isOn: $release)
                NexToggleRow(title: "Modifier keys", icon: "command",
                             subtitle: "Shift, Control, Option and Command make a sound too", isOn: $modifiers)
            }
        }
        .onChange(of: enabled) { _, _ in KeySoundService.shared.syncWithPreferences() }
        .onChange(of: volume) { _, _ in KeySoundService.shared.syncWithPreferences() }
        .onChange(of: packRaw) { _, _ in KeySoundService.shared.preview() }
    }
}
