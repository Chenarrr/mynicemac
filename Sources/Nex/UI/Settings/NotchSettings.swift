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
    @AppStorage(DefaultsKey.notchLyrics) private var lyrics = true
    @AppStorage(DefaultsKey.notchAllScreens) private var allScreens = false
    @AppStorage(DefaultsKey.notchWeatherCity) private var weatherCity = ""
    @AppStorage(DefaultsKey.notchWeatherFahrenheit) private var fahrenheit = false
    @AppStorage(DefaultsKey.notchEyeBreak) private var eyeBreak = false
    @AppStorage(DefaultsKey.notchEyeBreakMinutes) private var eyeBreakMinutes = 20
    @AppStorage(DefaultsKey.notchDevXcode) private var devXcode = true
    @AppStorage(DefaultsKey.notchXcodeActivity) private var xcodeActivity = true
    @AppStorage(DefaultsKey.notchDevCodex) private var devCodex = true
    @AppStorage(DefaultsKey.notchDevDocker) private var devDocker = true
    @AppStorage(DefaultsKey.notchDevGitHub) private var devGitHub = true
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
                NexToggleRow(title: "On every display", icon: "rectangle.on.rectangle",
                             subtitle: "Hover the top middle of any screen to open the notch there",
                             isOn: $allScreens)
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
                NexToggleRow(title: "Synced lyrics", icon: "quote.bubble",
                             subtitle: "The line being sung under the track, from the open LRCLIB database",
                             isOn: $lyrics)
                NexToggleRow(title: "Volume and brightness", icon: "speaker.wave.2.fill",
                             subtitle: "The new level shows beside the camera for a moment",
                             isOn: $systemHUD)
                NexSettingsRow("Focus timer", icon: "timer",
                               subtitle: "The time left shows beside the camera while a session runs") {
                    Text("Always").foregroundStyle(.secondary)
                }
            }

            NexSettingsGroup("Weather") {
                NexSettingsRow("City", icon: "mappin.and.ellipse",
                               subtitle: "Leave empty to use where this Mac is") {
                    TextField("Automatic", text: $weatherCity)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 200)
                        .onSubmit { MainActor.assumeIsolated { NotchWeather.shared.refresh() } }
                }
                NexSettingsRow("Units", icon: "thermometer.medium") {
                    NexSegmented(options: [(false, "°C"), (true, "°F")], selection: $fahrenheit)
                }
            }

            NexSettingsGroup("Health") {
                NexToggleRow(title: "Eye break reminder", icon: "eye",
                             subtitle: "Look 20 feet away for 20 seconds, counted down in the notch",
                             isOn: $eyeBreak)
                if eyeBreak {
                    NexSettingsRow("Every", icon: "timer") {
                        NexSegmented(options: [(20, "20 min"), (30, "30 min"), (45, "45 min"), (60, "1 h")],
                                     selection: $eyeBreakMinutes)
                    }
                }
            }

            NexSettingsGroup("Developer") {
                NexToggleRow(title: "Xcode builds", icon: "hammer",
                             subtitle: "The last build's result, from Xcode's own build index", isOn: $devXcode)
                NexToggleRow(title: "Build result in the closed notch", icon: "checkmark.seal",
                             subtitle: "Built or failed shows beside the camera when a build ends", isOn: $xcodeActivity)
                NexToggleRow(title: "Codex limits", icon: "terminal",
                             subtitle: "Five hour and weekly use, read from Codex's own session logs", isOn: $devCodex)
                NexToggleRow(title: "Docker containers", icon: "shippingbox",
                             subtitle: "What is running, through the docker command", isOn: $devDocker)
                NexToggleRow(title: "Pull requests", icon: "arrow.triangle.pull",
                             subtitle: "Your open pull requests, through the GitHub CLI", isOn: $devGitHub)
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
        .onChange(of: allScreens) { _, _ in sync() }
        .onChange(of: eyeBreak) { _, _ in sync() }
        .onChange(of: eyeBreakMinutes) { _, _ in sync() }
        .onChange(of: xcodeActivity) { _, _ in sync() }
        .onChange(of: devXcode) { _, _ in sync() }
        .onChange(of: fahrenheit) { _, _ in MainActor.assumeIsolated { NotchWeather.shared.refresh() } }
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
