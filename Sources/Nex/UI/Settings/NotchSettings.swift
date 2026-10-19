import SwiftUI

/// Settings › Notch: where it shows, how it opens, how it looks, and which
/// modules it carries in which order.
///
/// ponytail: English only, like the rest of what this fork adds.
struct NotchSettings: View {
    @AppStorage(DefaultsKey.notchFocusLeft) private var focusLeft = NotchFocusLeft.ring.rawValue
    @AppStorage(DefaultsKey.notchFocusRight) private var focusRight = NotchFocusRight.time.rawValue
    @AppStorage(DefaultsKey.notchMusicLeft) private var musicLeft = NotchMusicLeft.artwork.rawValue
    @AppStorage(DefaultsKey.notchMusicRight) private var musicRight = NotchMusicRight.waveform.rawValue
    @AppStorage(DefaultsKey.notchActivityFirst) private var activityFirst = NotchActivityFirst.focus.rawValue
    @AppStorage(DefaultsKey.notchClosedClick) private var closedClick = NotchClosedClick.open.rawValue
    @AppStorage(DefaultsKey.notchEnabled) private var enabled = true
    @AppStorage(DefaultsKey.notchScreen) private var screenRaw = NotchScreenChoice.builtIn.rawValue
    @AppStorage(DefaultsKey.notchHoverDelay) private var hoverDelay = 0.05
    @AppStorage(DefaultsKey.notchHaptics) private var haptics = true
    @AppStorage(DefaultsKey.notchBackground) private var backgroundRaw = NotchBackground.solid.rawValue
    @AppStorage(DefaultsKey.notchTintStrength) private var tint = 1.0
    @AppStorage(DefaultsKey.notchGradientReach) private var reach = 0.6
    @AppStorage(DefaultsKey.notchClearBottom) private var clearBottom = 0.3
    @AppStorage(DefaultsKey.notchGlassDepth) private var depth = 0.5
    @AppStorage(DefaultsKey.notchMusicActivity) private var musicActivity = true
    @AppStorage(DefaultsKey.notchHideInCaptures) private var hideInCaptures = false
    @AppStorage(DefaultsKey.notchSystemHUD) private var systemHUD = true
    @AppStorage(DefaultsKey.notchLyrics) private var lyrics = true
    @AppStorage(DefaultsKey.notchAllScreens) private var allScreens = false
    @AppStorage(DefaultsKey.notchWidth) private var width = 640.0
    @AppStorage(DefaultsKey.notchHeight) private var height = 196.0
    @AppStorage(DefaultsKey.notchCornerRadius) private var cornerRadius = 26.0
    @AppStorage(DefaultsKey.notchOpenTrigger) private var openTriggerRaw = NotchOpenTrigger.hover.rawValue
    @AppStorage(DefaultsKey.notchCloseDelay) private var closeDelay = 0.15
    @AppStorage(DefaultsKey.notchHomeCards) private var homeCardsRaw = NotchHomeCard.encode(NotchHomeCard.standard)
    @AppStorage(DefaultsKey.notchShowBattery) private var showBattery = true
    @AppStorage(DefaultsKey.notchShowSearch) private var showSearch = true
    @AppStorage(DefaultsKey.notchShowGear) private var showGear = true
    @AppStorage(DefaultsKey.notchShadow) private var shadow = true
    @AppStorage(DefaultsKey.notchFocusActivity) private var focusActivity = true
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
            behaviorGroup
            sizeAndShapeGroup
            homeGroup
            ringsGroup
            headerGroup
            appearanceGroup
            liveActivitiesGroup
            weatherGroup
            healthGroup
            developerGroup
            modulesGroup
        }
        // One signature for everything the running notch reads, so any
        // change re-syncs it once.
        .onChange(of: syncSignature) { _, _ in sync() }
        .onChange(of: fahrenheit) { _, _ in MainActor.assumeIsolated { NotchWeather.shared.refresh() } }
    }

    private var syncSignature: String {
        let flags = [enabled, hideInCaptures, musicActivity, systemHUD, allScreens, focusActivity,
                     eyeBreak, xcodeActivity, devXcode].map { $0 ? "1" : "0" }.joined()
        let values: [String] = [screenRaw, "\(width)", "\(height)", "\(eyeBreakMinutes)", orderRaw, hiddenRaw, backgroundRaw]
        return flags + "|" + values.joined(separator: "|")
    }

    private var behaviorGroup: some View {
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
            NexSettingsRow("Opens on", icon: "cursorarrow.click") {
                NexSegmented(options: NotchOpenTrigger.allCases.map { ($0.rawValue, $0.title) },
                             selection: $openTriggerRaw)
            }
            NexSettingsRow("Close delay", icon: "timer",
                           subtitle: "How long it waits after the pointer leaves") {
                valueSlider($closeDelay, in: 0.05...1.0, step: 0.05) { String(format: "%.2f s", locale: Locale(identifier: "en_US_POSIX"), $0) }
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
    }

    private var sizeAndShapeGroup: some View {
        NexSettingsGroup("Size and shape") {
            NexSettingsRow("Width", icon: "arrow.left.and.right") {
                valueSlider($width, in: 520...900, step: 10) { "\(Int($0)) pt" }
            }
            NexSettingsRow("Height", icon: "arrow.up.and.down") {
                valueSlider($height, in: 160...300, step: 4) { "\(Int($0)) pt" }
            }
            NexSettingsRow("Corner roundness", icon: "square.on.circle") {
                valueSlider($cornerRadius, in: 8...48, step: 1) { "\(Int($0))" }
            }
            NexToggleRow(title: "Shadow", icon: "shadow", subtitle: "A soft shadow under the open notch", isOn: $shadow)
        }
    }

    private var ringsGroup: some View {
        NexSettingsGroup("Rings card") {
            NexSettingsNote("Add Rings to Home above, then choose up to six rings for it. Colours are shared with the Edge Rail.")
            RingListEditor(key: DefaultsKey.notchRingItems, fallback: RingGauge.notchDefault, limit: 6)
        }
    }

    private var homeGroup: some View {
        NexSettingsGroup("Home") {
            NexSettingsNote("Pick up to four cards for Home, in the order you want them.")
            ForEach(NotchHomeCard.allCases) { card in
                let cards = NotchHomeCard.decode(homeCardsRaw)
                let index = cards.firstIndex(of: card)
                NexSettingsRow(card.title, icon: index.map { "\($0 + 1).circle.fill" } ?? "circle") {
                    HStack(spacing: 6) {
                        if let index {
                            Button { moveHome(card, by: -1) } label: { Image(systemName: "chevron.up") }
                                .buttonStyle(.borderless).disabled(index == 0)
                            Button { moveHome(card, by: 1) } label: { Image(systemName: "chevron.down") }
                                .buttonStyle(.borderless).disabled(index == cards.count - 1)
                        }
                        Toggle("", isOn: Binding(get: { index != nil }, set: { toggleHome(card, on: $0) }))
                            .labelsHidden()
                            .toggleStyle(.nexSwitch)
                            .disabled(index == nil && cards.count >= 4)
                    }
                }
            }
        }
    }

    private var headerGroup: some View {
        NexSettingsGroup("Header") {
            NexToggleRow(title: "Battery", icon: "battery.75percent", isOn: $showBattery)
            NexToggleRow(title: "Circle to Search button", icon: "magnifyingglass", isOn: $showSearch)
            NexToggleRow(title: "Settings button", icon: "gearshape", isOn: $showGear)
        }
    }

    private var appearanceGroup: some View {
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
    }

    @ViewBuilder
    private var liveActivitiesGroup: some View {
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
            NexToggleRow(title: "Focus timer", icon: "timer",
                         subtitle: "The time left shows beside the camera while a session runs",
                         isOn: $focusActivity)
        }
        NexSettingsGroup("Closed notch") {
            NexSettingsNote("What sits left and right of the camera while the notch is closed.")
            NexSettingsRow("Focus, left", icon: "timer") {
                NexSegmented(options: NotchFocusLeft.allCases.map { ($0.rawValue, $0.title) }, selection: $focusLeft)
            }
            NexSettingsRow("Focus, right", icon: "timer") {
                NexSegmented(options: NotchFocusRight.allCases.map { ($0.rawValue, $0.title) }, selection: $focusRight)
            }
            NexSettingsRow("Music, left", icon: "music.note") {
                NexSegmented(options: NotchMusicLeft.allCases.map { ($0.rawValue, $0.title) }, selection: $musicLeft)
            }
            NexSettingsRow("Music, right", icon: "music.note") {
                NexSegmented(options: NotchMusicRight.allCases.map { ($0.rawValue, $0.title) }, selection: $musicRight)
            }
            NexSettingsRow("When both run", icon: "square.stack", subtitle: "Volume and brightness always show first") {
                NexSegmented(options: NotchActivityFirst.allCases.map { ($0.rawValue, $0.title) }, selection: $activityFirst)
            }
            NexSettingsRow("Click", icon: "cursorarrow.click", subtitle: "What a click on the closed notch does") {
                Picker("", selection: $closedClick) {
                    ForEach(NotchClosedClick.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .labelsHidden()
                .frame(width: 190)
            }
        }
    }

    private var weatherGroup: some View {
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
    }

    private var healthGroup: some View {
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
    }

    private var developerGroup: some View {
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
    }

    private var modulesGroup: some View {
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

    private var order: [NotchModule] { NotchModuleOrder.decode(orderRaw) }

    private func valueSlider(_ value: Binding<Double>, in range: ClosedRange<Double>, step: Double,
                             label: @escaping (Double) -> String) -> some View {
        HStack(spacing: 12) {
            Slider(value: value, in: range, step: step).frame(width: 200)
            Text(label(value.wrappedValue))
                .font(.nex(size: 13, weight: .medium).monospacedDigit())
                .frame(width: 56, alignment: .trailing)
        }
    }

    private func toggleHome(_ card: NotchHomeCard, on: Bool) {
        var cards = NotchHomeCard.decode(homeCardsRaw)
        if on, !cards.contains(card), cards.count < 4 { cards.append(card) }
        if !on { cards.removeAll { $0 == card } }
        withAnimation(AppAppearanceController.shared.motion.spring) { homeCardsRaw = NotchHomeCard.encode(cards) }
    }

    private func moveHome(_ card: NotchHomeCard, by offset: Int) {
        var cards = NotchHomeCard.decode(homeCardsRaw)
        guard let index = cards.firstIndex(of: card), cards.indices.contains(index + offset) else { return }
        cards.swapAt(index, index + offset)
        withAnimation(AppAppearanceController.shared.motion.spring) { homeCardsRaw = NotchHomeCard.encode(cards) }
    }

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
