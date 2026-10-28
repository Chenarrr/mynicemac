import SwiftUI

/// Settings › Pip: Nex's little electric friend, its moods, what it reacts
/// to, where it lives and how it sounds.
///
/// ponytail: English only, like the rest of what this fork adds.
struct PipSettings: View {
    @AppStorage(DefaultsKey.pipEnabled) private var enabled = true
    @AppStorage(DefaultsKey.pipOnDesktop) private var onDesktop = false
    @AppStorage(DefaultsKey.pipDesktopSize) private var desktopSize = 1.0
    @AppStorage(DefaultsKey.pipSounds) private var sounds = true
    @AppStorage(DefaultsKey.pipVolume) private var volume = 0.5
    @AppStorage(DefaultsKey.pipReactMusic) private var reactMusic = true
    @AppStorage(DefaultsKey.pipReactFocus) private var reactFocus = true
    @AppStorage(DefaultsKey.pipReactAgents) private var reactAgents = true
    @AppStorage(DefaultsKey.pipReactMoments) private var reactMoments = true
    @AppStorage(DefaultsKey.pipSleeps) private var sleeps = true
    @AppStorage(DefaultsKey.pipReactTyping) private var reactTyping = true
    @AppStorage(DefaultsKey.pipReactScreenshots) private var reactScreenshots = true
    @AppStorage(DefaultsKey.pipReactCopy) private var reactCopy = true
    @AppStorage(DefaultsKey.pipFollowsPointer) private var followsPointer = true
    @AppStorage(DefaultsKey.pipColor) private var bodyHex = PipStyle.defaultBody
    @AppStorage(DefaultsKey.pipSparkColor) private var sparkHex = ""
    @AppStorage(DefaultsKey.pipElectricity) private var electricity = 2
    @ObservedObject private var brain = PipBrain.shared
    /// The mood shown large at the top; nil follows Pip's real mood.
    @State private var preview: PipMood?

    var body: some View {
        NexSettingsPage(title: "Pip", subtitle: "Nex's little electric friend") {
            stage
            NexSettingsGroup("Pip") {
                NexToggleRow(title: "In the notch", icon: "rectangle.topthird.inset.filled",
                             subtitle: "Waves as the notch opens and reacts to what your Mac is doing",
                             isOn: $enabled)
                NexToggleRow(title: "Eyes follow the pointer", icon: "eyes",
                             subtitle: "Pip watches the pointer and perks up when it comes close", isOn: $followsPointer)
                NexToggleRow(title: "On the desktop", icon: "macwindow",
                             subtitle: "Floats over your desktop; drag it anywhere, or pull it down out of the notch",
                             isOn: $onDesktop)
                if onDesktop {
                    NexSettingsRow("Size on the desktop", icon: "arrow.up.left.and.arrow.down.right") {
                        NexSegmented(options: [(0.75, "Small"), (1.0, "Medium"), (1.35, "Large")], selection: $desktopSize)
                    }
                }
            }
            NexSettingsGroup("Look") {
                NexSettingsRow("Colour", icon: "paintpalette") {
                    swatches(PipStyle.bodies, selection: $bodyHex)
                }
                NexSettingsRow("Sparks", icon: "bolt") {
                    swatches(PipStyle.sparks, selection: $sparkHex)
                }
                NexSettingsRow("Electricity", icon: "bolt.horizontal",
                               subtitle: "How much Pip crackles: the glow, the sparks and how often they jump") {
                    NexSegmented(options: [(0, "Off"), (1, "Calm"), (2, "Lively"), (3, "Wild")], selection: $electricity)
                }
            }
            NexSettingsGroup("What Pip reacts to") {
                NexToggleRow(title: "Music", icon: "music.note", subtitle: "Dances while something plays", isOn: $reactMusic)
                NexToggleRow(title: "Focus", icon: "timer", subtitle: "Works along with a focus session", isOn: $reactFocus)
                NexToggleRow(title: "Claude Code", icon: "terminal",
                             subtitle: "Works while a session runs, perks up when it asks for permission", isOn: $reactAgents)
                NexToggleRow(title: "Moments", icon: "sparkles",
                             subtitle: "Charges up on power, hops when focus ends, frowns at a Claude limit", isOn: $reactMoments)
                NexToggleRow(title: "Typing", icon: "keyboard",
                             subtitle: "Types along with you, eyes on the keys", isOn: $reactTyping)
                NexToggleRow(title: "Screenshots", icon: "camera.viewfinder",
                             subtitle: "Poses for the camera when you take one", isOn: $reactScreenshots)
                NexToggleRow(title: "Copying and the shelf", icon: "doc.on.doc",
                             subtitle: "Carries what you copy or drop on the shelf, tosses what you take off", isOn: $reactCopy)
                NexToggleRow(title: "Sleeps when you're away", icon: "moon.zzz",
                             subtitle: "Dozes off after five quiet minutes", isOn: $sleeps)
            }
            NexSettingsGroup("Sounds") {
                NexToggleRow(title: "Sounds", icon: "speaker.wave.2",
                             subtitle: "Small chirps and zaps, made in code", isOn: $sounds)
                NexPercentSliderRow(title: "Volume", icon: "speaker.wave.1", value: $volume)
                NexSettingsRow("Hear them", icon: "play.circle") {
                    HStack(spacing: 6) {
                        ForEach(PipSound.allCases) { sound in
                            Button(sound.rawValue.capitalized) { PipVoice.shared.play(sound) }
                        }
                    }
                }
                NexSettingsRow("Your own sounds", icon: "folder",
                               subtitle: "A file named after a sound (hello.wav, zap.m4a…) plays instead") {
                    Button("Open folder") {
                        try? FileManager.default.createDirectory(at: PipVoice.folder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(PipVoice.folder)
                    }
                }
            }
        }
        .onChange(of: "\(enabled)\(onDesktop)\(desktopSize)") { _, _ in
            PipDesktop.shared.syncWithPreferences()
            if AppFeature.notch.isAvailable { NotchService.shared.syncWithPreferences() }
        }
        .onAppear { brain.appeared() }
        .onDisappear { brain.disappeared() }
    }

    /// Pip large on a dark stage, with every mood to try.
    private var stage: some View {
        NexSettingsGroup {
            VStack(spacing: 14) {
                PipView(size: 96, mood: preview ?? brain.mood, level: 0.6)
                    .accessibilityAddTraits(.isButton)
                    .onTapGesture { preview == nil ? brain.poke() : nil }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                Text(preview.map { "\($0.title)" } ?? "Live: \(brain.mood.title)")
                    .font(.nex(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                FlowLayoutLite(spacing: 6) {
                    moodChip(nil, title: "Live")
                    ForEach(PipMood.allCases) { mood in moodChip(mood, title: mood.title) }
                }
                .padding(.bottom, 12)
            }
            .padding(.horizontal, 14)
            .background(RoundedRectangle(cornerRadius: NexRadius.scaled(14), style: .continuous).fill(Color.black))
            .environment(\.colorScheme, .dark)
            .padding(10)
        }
    }

    /// A row of colour dots. An empty value is the accent.
    private func swatches(_ options: [(name: String, hex: String)], selection: Binding<String>) -> some View {
        HStack(spacing: 8) {
            ForEach(options, id: \.hex) { option in
                // A colour no longer offered shows as the first, which is what Pip falls back to.
                let stored = selection.wrappedValue.uppercased()
                let selected = (options.contains { $0.hex == stored } ? stored : options[0].hex) == option.hex
                Button {
                    NexHaptic.tap()
                    selection.wrappedValue = option.hex
                } label: {
                    Circle()
                        .fill(UInt32(option.hex, radix: 16).map { Color(hex: $0) } ?? Theme.accent)
                        .frame(width: 22, height: 22)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
                        .padding(3)
                        .overlay(Circle().strokeBorder(selected ? Color.primary : .clear, lineWidth: 2))
                }
                .buttonStyle(.nexPress)
                .help(option.name)
                .accessibilityLabel(option.name)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func moodChip(_ mood: PipMood?, title: String) -> some View {
        let selected = preview == mood
        return Button {
            NexHaptic.tap()
            withAnimation(AppAppearanceController.shared.motion.spring) { preview = mood }
        } label: {
            Text(title)
                .font(.nex(size: 11, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .foregroundStyle(selected ? Color.black : Color.white.opacity(0.8))
                .background(Capsule().fill(selected ? Color.white : Color.white.opacity(0.1)))
        }
        .buttonStyle(.nexPress)
    }
}
