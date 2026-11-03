import SwiftUI

/// Settings › Pet: your new robot friend. Choose Sprocket, Bleep or Dot
/// Matrix (or no pet at all), its colour, where it lives, what it reacts to
/// and how it sounds.
///
/// ponytail: English only, like the rest of what this fork adds.
struct PetSettings: View {
    @AppStorage(DefaultsKey.petEnabled) private var enabled = true
    @AppStorage(DefaultsKey.petOnDesktop) private var onDesktop = false
    @AppStorage(DefaultsKey.petDesktopSize) private var desktopSize = 1.0
    @AppStorage(DefaultsKey.petSounds) private var sounds = true
    @AppStorage(DefaultsKey.petVolume) private var volume = 0.5
    @AppStorage(DefaultsKey.petReactMusic) private var reactMusic = true
    @AppStorage(DefaultsKey.petReactFocus) private var reactFocus = true
    @AppStorage(DefaultsKey.petReactAgents) private var reactAgents = true
    @AppStorage(DefaultsKey.petReactMoments) private var reactMoments = true
    @AppStorage(DefaultsKey.petSleeps) private var sleeps = true
    @AppStorage(DefaultsKey.petReactTyping) private var reactTyping = true
    @AppStorage(DefaultsKey.petReactScreenshots) private var reactScreenshots = true
    @AppStorage(DefaultsKey.petReactCopy) private var reactCopy = true
    @AppStorage(DefaultsKey.petFollowsPointer) private var followsPointer = true
    @AppStorage(DefaultsKey.petCharacter) private var characterRaw = PetCharacter.fallback.rawValue
    @AppStorage(DefaultsKey.petColorway) private var colorwayRaw = PetColorway.fallback.rawValue
    @ObservedObject private var brain = PetBrain.shared
    /// The mood shown large at the top; nil follows the pet's real mood.
    @State private var preview: PetMood?

    var body: some View {
        NexSettingsPage(title: "Pet", subtitle: "Your new robot friend") {
            stage
            NexSettingsGroup("Choose your pet") {
                ForEach(PetCharacter.allCases) { petRow($0) }
                noPetRow
            }
            NexSettingsGroup("Color") {
                NexSettingsRow(chosenColorway.title, icon: "paintpalette", subtitle: "Ten soft colors, shared by all three") {
                    colorwaySwatches
                }
            }
            NexSettingsGroup("Where it lives") {
                NexToggleRow(title: "In the notch", icon: "rectangle.topthird.inset.filled",
                             subtitle: "Waves as the notch opens and reacts to what your Mac is doing",
                             isOn: $enabled)
                NexToggleRow(title: "Eyes follow the pointer", icon: "eyes",
                             subtitle: "Watches the pointer and perks up when it comes close", isOn: $followsPointer)
                NexToggleRow(title: "On the desktop", icon: "macwindow",
                             subtitle: "Floats over your desktop; drag it anywhere, or pull it down out of the notch",
                             isOn: $onDesktop)
                if onDesktop {
                    NexSettingsRow("Size on the desktop", icon: "arrow.up.left.and.arrow.down.right") {
                        NexSegmented(options: [(0.75, "Small"), (1.0, "Medium"), (1.35, "Large")], selection: $desktopSize)
                    }
                }
            }
            NexSettingsGroup("What your pet reacts to") {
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
                             subtitle: "Each pet has its own voice, made in code", isOn: $sounds)
                NexPercentSliderRow(title: "Volume", icon: "speaker.wave.1", value: $volume)
                NexSettingsRow("Hear them", icon: "play.circle") {
                    HStack(spacing: 6) {
                        ForEach(PetSound.allCases) { sound in
                            Button(sound.rawValue.capitalized) { PetVoice.shared.play(sound) }
                        }
                    }
                }
                NexSettingsRow("Your own sounds", icon: "folder",
                               subtitle: "A file named after a sound (hello.wav, zap.m4a…) plays instead") {
                    Button("Open folder") {
                        try? FileManager.default.createDirectory(at: PetVoice.folder, withIntermediateDirectories: true)
                        NSWorkspace.shared.open(PetVoice.folder)
                    }
                }
            }
        }
        .onChange(of: "\(enabled)\(onDesktop)\(desktopSize)") { _, _ in
            PetDesktop.shared.syncWithPreferences()
            if AppFeature.notch.isAvailable { NotchService.shared.syncWithPreferences() }
        }
        .onAppear { brain.appeared() }
        .onDisappear { brain.disappeared() }
    }

    /// The pet large on a dark stage, with every mood to try.
    /// The stage is its own card on the page, not a card inside a group.
    private var stage: some View {
        VStack(spacing: 14) {
            PetView(size: 96, mood: preview ?? brain.mood, level: 0.6)
                .accessibilityAddTraits(.isButton)
                .onTapGesture { preview == nil ? brain.poke() : nil }
                .frame(maxWidth: .infinity)
                .padding(.top, 10)
            Text(preview.map { "\($0.title)" } ?? "Live: \(brain.mood.title)")
                .font(.nex(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
            FlowLayoutLite(spacing: 6) {
                moodChip(nil, title: "Live")
                ForEach(PetMood.allCases) { mood in moodChip(mood, title: mood.title) }
            }
            .padding(.bottom, 12)
        }
            .padding(.horizontal, 14)
            .background(RoundedRectangle(cornerRadius: NexRadius.scaled(14), style: .continuous).fill(Color.black))
            .environment(\.colorScheme, .dark)
    }

    private var chosenCharacter: PetCharacter { PetCharacter(rawValue: characterRaw) ?? .fallback }
    private var chosenColorway: PetColorway { PetColorway(rawValue: colorwayRaw) ?? .fallback }

    /// No pet anywhere: not in the notch, not on the desktop.
    private var hidden: Bool { !enabled && !onDesktop }

    /// One pet per row, like a list of apps: the pet in the chosen colour,
    /// its name, one line about it, and a check on the chosen one. Choosing
    /// a pet brings it back if it was hidden, and it says hello.
    private func petRow(_ character: PetCharacter) -> some View {
        let selected = !hidden && character == chosenCharacter
        return Button {
            NexHaptic.tap()
            characterRaw = character.rawValue
            if hidden { enabled = true }
            PetVoice.shared.play(.hello, as: character)
        } label: {
            HStack(spacing: 14) {
                PetView(size: 30, mood: selected ? .happy : .idle, frozenAt: 1.0, character: character)
                    .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(character.title).font(.nex(size: 14, weight: .semibold))
                    Text(character.tagline).font(.nex(size: 12)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .opacity(selected ? 1 : 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.nexPress)
        .accessibilityLabel("\(character.title). \(character.tagline)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var noPetRow: some View {
        Button {
            NexHaptic.tap()
            enabled = false
            onDesktop = false
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "eye.slash")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 52, height: 36)
                Text("Don't show a pet").font(.nex(size: 14, weight: .semibold))
                Spacer(minLength: 8)
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .opacity(hidden ? 1 : 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.nexPress)
        .accessibilityAddTraits(hidden ? .isSelected : [])
    }

    /// One dot per colourway, in the chosen friend's shell colour with its accent inside.
    private var colorwaySwatches: some View {
        HStack(spacing: 6) {
            ForEach(PetColorway.allCases) { colorway in
                let style = PetStyle.make(character: chosenCharacter, colorway: colorway)
                let selected = colorway == chosenColorway
                Button {
                    NexHaptic.tap()
                    colorwayRaw = colorway.rawValue
                } label: {
                    Circle()
                        .fill(style.primary.color)
                        .overlay(Circle().fill(style.accent.color).padding(7))
                        .frame(width: 22, height: 22)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
                        .padding(3)
                        .overlay(Circle().strokeBorder(selected ? Color.primary : .clear, lineWidth: 2))
                }
                .buttonStyle(.nexPress)
                .help(colorway.title)
                .accessibilityLabel(colorway.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func moodChip(_ mood: PetMood?, title: String) -> some View {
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
