import SwiftUI

/// Settings › Typing Sounds: on or off, how loud, and which switch. Tap a
/// switch to hear it typed.
///
/// ponytail: English only, like the rest of what this fork adds.
struct KeySoundSettings: View {
    @ObservedObject private var permissions = Permissions.shared
    @AppStorage(DefaultsKey.keySoundsEnabled) private var enabled = false
    @AppStorage(DefaultsKey.keySoundsPack) private var packRaw = KeySoundPack.cream.rawValue
    @AppStorage(DefaultsKey.keySoundsVolume) private var volume = 0.6
    @AppStorage(DefaultsKey.keySoundsCustomFolder) private var customFolder = ""
    @AppStorage(DefaultsKey.keySoundsQuietInCalls) private var quietInCalls = true

    private var pack: KeySoundPack { KeySoundPack(stored: packRaw) }

    var body: some View {
        NexSettingsPage(title: "Typing Sounds", subtitle: "Real mechanical keyboards, recorded, as you type") {
            if !permissions.accessibility {
                NexSettingsGroup {
                    NexSettingsRow("Accessibility needed", icon: "exclamationmark.triangle.fill",
                                   subtitle: "Typing Sounds hears key presses through Accessibility. It never sees what you type.") {
                        Button("Open Settings") { Permissions.shared.openAccessibilitySettings() }
                    }
                }
            }
            NexSettingsGroup {
                NexToggleRow(title: "Typing sounds", icon: "keyboard.fill",
                             subtitle: "Plays on any keyboard, built in or plugged in", isOn: $enabled)
                NexPercentSliderRow(title: "Volume", icon: "speaker.wave.2.fill", value: $volume)
            }
            NexSettingsGroup("Switch") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(KeySoundPack.allCases) { choice in
                        tile(choice)
                    }
                }
                .nexGroupInset()
                if pack == .custom {
                    NexSettingsRow("Sound folder", icon: "folder",
                                   subtitle: customFolder.isEmpty
                                       ? "key, space, enter, backspace and modifier as .wav, .aif, .mp3 or .m4a"
                                       : (customFolder as NSString).abbreviatingWithTildeInPath) {
                        Button("Choose…") { chooseFolder() }
                    }
                }
            }
            NexSettingsGroup {
                NexToggleRow(title: "Quiet during calls", icon: "phone.down",
                             subtitle: "Silent while any app uses the microphone", isOn: $quietInCalls)
            }
        }
        .onChange(of: enabled) { _, _ in KeySoundService.shared.syncWithPreferences() }
        .onChange(of: volume) { _, _ in KeySoundService.shared.syncWithPreferences() }
    }

    /// One switch: its name and how it feels. Tapping picks it and types a
    /// line with it.
    private func tile(_ choice: KeySoundPack) -> some View {
        let selected = choice == pack
        return Button {
            packRaw = choice.rawValue
            if choice == .custom, customFolder.isEmpty {
                chooseFolder()
            } else {
                KeySoundService.shared.previewTyping()
            }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(choice.title).font(.nex(size: 13, weight: .semibold))
                    Spacer(minLength: 0)
                    if selected {
                        Image(systemName: "speaker.wave.2.fill")
                            .font(.nex(size: 11))
                            .foregroundStyle(Theme.accent)
                    }
                }
                Text(choice.detail).font(.nex(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: NexRadius.scaled(10), style: .continuous)
                .fill(selected ? Theme.accent.opacity(0.16) : Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: NexRadius.scaled(10), style: .continuous)
                .strokeBorder(selected ? Theme.accent : .clear, lineWidth: 1.5))
            .contentShape(RoundedRectangle(cornerRadius: NexRadius.scaled(10), style: .continuous))
        }
        .buttonStyle(.nexPress)
        .help(selected ? "Hear it again" : "Use \(choice.title)")
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Use These Sounds"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        customFolder = url.path
        KeySoundService.shared.previewTyping()
    }
}
