import SwiftUI

/// Settings › Notch: where it shows, how it opens, how it looks, and which
/// modules it carries in which order.
///
/// ponytail: English only, like the rest of what this fork adds.
struct NotchSettings: View {
    @AppStorage(DefaultsKey.notchEnabled) private var enabled = true
    @AppStorage(DefaultsKey.notchScreen) private var screenRaw = NotchScreenChoice.builtIn.rawValue
    @AppStorage(DefaultsKey.notchHoverDelay) private var hoverDelay = 0.05
    @AppStorage(DefaultsKey.notchHaptics) private var haptics = true
    @AppStorage(DefaultsKey.notchBackground) private var backgroundRaw = NotchBackground.glass.rawValue
    @AppStorage(DefaultsKey.notchTintStrength) private var tint = 1.0
    @AppStorage(DefaultsKey.notchGradientReach) private var reach = 0.6
    @AppStorage(DefaultsKey.notchClearBottom) private var clearBottom = 0.3
    @AppStorage(DefaultsKey.notchGlassDepth) private var depth = 0.5
    @AppStorage(DefaultsKey.notchMusicActivity) private var musicActivity = true
    @AppStorage(DefaultsKey.notchHideInCaptures) private var hideInCaptures = false
    @AppStorage(DefaultsKey.notchSystemHUD) private var systemHUD = true
    @AppStorage(DefaultsKey.notchModuleOrder) private var orderRaw = ""
    @AppStorage(DefaultsKey.notchHiddenModules) private var hiddenRaw = ""

    var body: some View {
        NexSettingsPage(title: "Notch", subtitle: "Turn the notch into music, calendar, files and timers") {
            NexSettingsGroup("Behavior") {
                NexToggleRow(title: "Show the Nex notch", icon: "rectangle.topthird.inset.filled",
                             subtitle: "Hover over the notch to open it. Works on screens without one too.",
                             isOn: $enabled)
                NexSettingsRow("Display", icon: "display",
                               subtitle: "Which screen carries the notch") {
                    Picker("", selection: $screenRaw) {
                        ForEach(NotchScreenChoice.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                }
                NexSettingsRow("Open delay", icon: "timer",
                               subtitle: "How long the pointer rests on the notch before it opens") {
                    NexSegmented(options: [(0.0, "Instant"), (0.1, "Short"), (0.25, "Medium"), (0.45, "Long")],
                                 selection: $hoverDelay)
                }
                NexToggleRow(title: "Haptic feedback", icon: "hand.tap",
                             subtitle: "A light tap on the trackpad as the notch opens", isOn: $haptics)
                NexToggleRow(title: "Hide in screenshots and recordings", icon: "eye.slash",
                             subtitle: "The notch stays out of captures, screen sharing and calls",
                             isOn: $hideInCaptures)
            }

            NexSettingsGroup("Appearance") {
                NexSettingsRow("Background", icon: "paintbrush.pointed") {
                    NexSegmented(options: NotchBackground.allCases.map { ($0.rawValue, $0.title) },
                                 selection: $backgroundRaw, minWidth: 120)
                }
                if backgroundRaw == NotchBackground.glass.rawValue {
                    NexPercentSliderRow(title: "Tint strength", icon: "circle.lefthalf.filled",
                                        subtitle: "How dark the top of the notch is. Higher reads better.",
                                        value: $tint)
                    NexPercentSliderRow(title: "Dark gradient reach", icon: "square.tophalf.filled",
                                        subtitle: "How far down the dark tint extends", value: $reach)
                    NexPercentSliderRow(title: "Clear bottom edge", icon: "square.bottomhalf.filled",
                                        subtitle: "How much clear glass shows along the bottom", value: $clearBottom)
                    NexPercentSliderRow(title: "Glass depth", icon: "drop.fill",
                                        subtitle: "Extra darkness inside the glass itself", value: $depth)
                }
            }

            NexSettingsGroup("Live activities") {
                NexToggleRow(title: "Music", icon: "waveform",
                             subtitle: "Artwork and a moving waveform beside the camera while music plays",
                             isOn: $musicActivity)
                NexToggleRow(title: "Volume and brightness", icon: "speaker.wave.2.fill",
                             subtitle: "The new level shows beside the camera for a moment",
                             isOn: $systemHUD)
                NexSettingsRow("Focus timer", icon: "timer",
                               subtitle: "The time left shows beside the camera while a session runs") {
                    Text("Always").foregroundStyle(.secondary)
                }
            }

            NexSettingsGroup("Modules") {
                ForEach(Array(order.enumerated()), id: \.element) { index, module in
                    NexSettingsRow(module.title, icon: module.symbol,
                                   subtitle: module.isAvailable ? nil : "Install \(module.title) in Features to use it") {
                        HStack(spacing: 6) {
                            Button { move(index, by: -1) } label: { Image(systemName: "chevron.up") }
                                .buttonStyle(.borderless)
                                .disabled(index == 0)
                            Button { move(index, by: 1) } label: { Image(systemName: "chevron.down") }
                                .buttonStyle(.borderless)
                                .disabled(index == order.count - 1)
                            Toggle("", isOn: visibility(module))
                                .labelsHidden()
                                .toggleStyle(.nexSwitch)
                        }
                    }
                }
            }
        }
        .onChange(of: enabled) { _, _ in sync() }
        .onChange(of: screenRaw) { _, _ in sync() }
        .onChange(of: hideInCaptures) { _, _ in sync() }
        .onChange(of: musicActivity) { _, _ in sync() }
        .onChange(of: systemHUD) { _, _ in sync() }
        .onChange(of: orderRaw) { _, _ in sync() }
        .onChange(of: hiddenRaw) { _, _ in sync() }
        .onChange(of: backgroundRaw) { _, _ in sync() }
    }

    private var order: [NotchModule] { NotchModuleOrder.decode(orderRaw) }

    private func move(_ index: Int, by offset: Int) {
        var modules = order
        let target = index + offset
        guard modules.indices.contains(target) else { return }
        modules.swapAt(index, target)
        withAnimation(AppAppearanceController.shared.motion.spring) {
            orderRaw = NotchModuleOrder.encode(modules)
        }
    }

    private func visibility(_ module: NotchModule) -> Binding<Bool> {
        Binding {
            !NotchModuleOrder.hidden(hiddenRaw).contains(module)
        } set: { visible in
            var hidden = NotchModuleOrder.hidden(hiddenRaw)
            if visible { hidden.remove(module) } else { hidden.insert(module) }
            hiddenRaw = NotchModuleOrder.encode(NotchModule.allCases.filter(hidden.contains))
        }
    }

    private func sync() {
        MainActor.assumeIsolated { NotchService.shared.syncWithPreferences() }
    }
}
