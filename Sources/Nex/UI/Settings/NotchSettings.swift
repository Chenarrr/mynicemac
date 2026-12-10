import SwiftUI

/// Settings › Notch: where it shows, how it opens, how it looks, and which
/// modules it carries in which order.
///
/// ponytail: English only, like the rest of the newest features.
struct NotchSettings: View {
    @AppStorage(DefaultsKey.notchFocusLeft) private var focusLeft = NotchFocusLeft.ring.rawValue
    @AppStorage(DefaultsKey.notchFocusRight) private var focusRight = NotchFocusRight.time.rawValue
    @AppStorage(DefaultsKey.notchMusicLeft) private var musicLeft = NotchMusicLeft.artwork.rawValue
    @AppStorage(DefaultsKey.notchMusicRight) private var musicRight = NotchMusicRight.waveform.rawValue
    @AppStorage(DefaultsKey.notchEnabled) private var enabled = true
    @AppStorage(DefaultsKey.notchScreen) private var screenRaw = NotchScreenChoice.builtIn.rawValue
    @AppStorage(DefaultsKey.notchHoverDelay) private var hoverDelay = 0.05
    @AppStorage(DefaultsKey.notchHaptics) private var haptics = true
    @AppStorage(DefaultsKey.notchGestures) private var gestures = true
    @AppStorage(DefaultsKey.agentBridgeOpensNotch) private var agentsOpenNotch = true
    @AppStorage(DefaultsKey.notchMomentAgents) private var agentsDoneMoment = true
    @ObservedObject private var agents = AgentBridge.shared
    @AppStorage(DefaultsKey.notchBackground) private var backgroundRaw = NotchBackground.auto.rawValue
    @AppStorage(DefaultsKey.notchTintStrength) private var tint = 1.0
    @AppStorage(DefaultsKey.notchGradientReach) private var reach = 0.6
    @AppStorage(DefaultsKey.notchClearBottom) private var clearBottom = 0.3
    @AppStorage(DefaultsKey.notchGlassDepth) private var depth = 0.5
    @AppStorage(DefaultsKey.notchHideInCaptures) private var hideInCaptures = false
    @AppStorage(DefaultsKey.notchSystemHUD) private var systemHUD = true
    @AppStorage(DefaultsKey.notchLyrics) private var lyrics = true
    @AppStorage(DefaultsKey.notchAllScreens) private var allScreens = false
    @AppStorage(DefaultsKey.notchStyle) private var styleRaw = NotchStyle.automatic.rawValue
    @AppStorage(DefaultsKey.notchWidth) private var width = 640.0
    @AppStorage(DefaultsKey.notchHeight) private var height = 196.0
    @AppStorage(DefaultsKey.notchCornerRadius) private var cornerRadius = 26.0
    @AppStorage(DefaultsKey.notchOpenTrigger) private var openTriggerRaw = NotchOpenTrigger.hover.rawValue
    @AppStorage(DefaultsKey.notchCloseDelay) private var closeDelay = 0.15
    @AppStorage(DefaultsKey.notchShowBattery) private var showBattery = true
    @AppStorage(DefaultsKey.notchShowSearch) private var showSearch = true
    @AppStorage(DefaultsKey.notchShowGear) private var showGear = true
    @AppStorage(DefaultsKey.notchFloatingTabs) private var floatingTabs = true
    @AppStorage(DefaultsKey.notchFitPages) private var fitPages = true
    @AppStorage(DefaultsKey.notchShadow) private var shadow = true
    @AppStorage(DefaultsKey.notchWeatherCity) private var weatherCity = ""
    @AppStorage(DefaultsKey.notchWeatherFahrenheit) private var fahrenheit = false
    @AppStorage(DefaultsKey.notchEyeBreak) private var eyeBreak = false
    @AppStorage(DefaultsKey.notchEyeBreakMinutes) private var eyeBreakMinutes = 20
    @AppStorage(DefaultsKey.notchWaterReminder) private var waterReminder = false
    @AppStorage(DefaultsKey.notchWaterMinutes) private var waterMinutes = 60
    @AppStorage(DefaultsKey.notchWaterGoal) private var waterGoal = 8
    @AppStorage(DefaultsKey.notchCountdownTitle) private var countdownTitle = ""
    @AppStorage(DefaultsKey.notchCountdownDate) private var countdownDate = 0.0
    @AppStorage(DefaultsKey.notchAskShortcutEnabled) private var askShortcut = true
    @ObservedObject private var ask = NotchAsk.shared
    @State private var askKey = ""
    @AppStorage(DefaultsKey.notchDevXcode) private var devXcode = true
    @AppStorage(DefaultsKey.notchXcodeActivity) private var xcodeActivity = true
    @AppStorage(DefaultsKey.notchDevCodex) private var devCodex = true
    @AppStorage(DefaultsKey.notchDevDocker) private var devDocker = true
    @AppStorage(DefaultsKey.notchDevGitHub) private var devGitHub = true
    /// Bumped when a moment's switch flips, so its row redraws.
    @State private var momentsRevision = 0

    var body: some View {
        NexSettingsPage(title: "Notch", subtitle: "Look and behavior") {
            behaviorGroup
            sizeAndShapeGroup
            headerGroup
            appearanceGroup
            petGroup
            claudeCodeGroup
            liveActivitiesGroup
            momentsGroup
            weatherGroup
            askGroup
            healthGroup
            countdownGroup
            developerGroup
            NexSettingsGroup {
                // Tabs, Home cards, rings, live activities and idle content live in Layout.
                Button("Arrange tabs and cards…") {
                    UserDefaults.standard.set(LayoutSettings.Surface.notch.rawValue, forKey: "layoutSettingsSurface")
                    SettingsRouter.shared.page = .layout
                }
                .padding(14)
            }
        }
        // One signature for everything the running notch reads, so any
        // change re-syncs it once.
        .onChange(of: syncSignature) { _, _ in sync() }
        .onChange(of: fahrenheit) { _, _ in MainActor.assumeIsolated { NotchWeather.shared.refresh() } }
    }

    private var syncSignature: String {
        let flags = [enabled, hideInCaptures, systemHUD, allScreens,
                     eyeBreak, xcodeActivity, devXcode, floatingTabs, fitPages,
                     waterReminder, askShortcut].map { $0 ? "1" : "0" }.joined()
        let values: [String] = [screenRaw, styleRaw, "\(width)", "\(height)", "\(eyeBreakMinutes)", backgroundRaw,
                                "\(waterMinutes)"]
        return flags + "|" + values.joined(separator: "|")
    }

    private var behaviorGroup: some View {
        NexSettingsGroup("Behavior") {
            NexToggleRow(title: "Show the Nex notch", icon: "rectangle.topthird.inset.filled",
                         isOn: $enabled)
            NexSettingsRow("Display", icon: "display",
                           subtitle: "Which screen carries the notch") {
                Picker("", selection: $screenRaw) {
                    ForEach(NotchScreenChoice.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .labelsHidden()
                .frame(width: 210)
            }
            NexSettingsChoiceRow("Shape", choices: NexChoices.notchShape, selection: $styleRaw)
            NexToggleRow(title: "On every display", icon: "rectangle.on.rectangle",
                         isOn: $allScreens)
            NexSettingsChoiceRow("Opens on", choices: NexChoices.notchOpens, selection: $openTriggerRaw)
            NexSettingsRow("Close delay", icon: "timer") {
                valueSlider($closeDelay, in: 0.05...1.0, step: 0.05) { String(format: "%.2f s", locale: Locale(identifier: "en_US_POSIX"), $0) }
            }
            NexSettingsRow("Open delay", icon: "timer") {
                NexSegmented(options: [(0.0, "Instant"), (0.1, "Short"), (0.25, "Medium"), (0.45, "Long")],
                             selection: $hoverDelay)
            }
            NexToggleRow(title: "Swipe gestures", icon: "hand.draw",
                         isOn: $gestures)
            NexToggleRow(title: "Haptic feedback", icon: "hand.tap", isOn: $haptics)
            NexToggleRow(title: "Hide in screenshots and recordings", icon: "eye.slash",
                         isOn: $hideInCaptures)
        }
    }

    private var sizeAndShapeGroup: some View {
        NexSettingsGroup("Size and shape") {
            NexToggleRow(title: "Each page at its own size", icon: "rectangle.3.group",
                         isOn: $fitPages)
            NexSettingsRow(fitPages ? "Largest width" : "Width", icon: "arrow.left.and.right") {
                valueSlider($width, in: 520...900, step: 10) { "\(Int($0)) pt" }
            }
            NexSettingsRow(fitPages ? "Largest height" : "Height", icon: "arrow.up.and.down") {
                valueSlider($height, in: 160...300, step: 4) { "\(Int($0)) pt" }
            }
            NexSettingsRow("Corner roundness", icon: "square.on.circle") {
                valueSlider($cornerRadius, in: 8...48, step: 1) { "\(Int($0))" }
            }
            NexToggleRow(title: "Shadow", icon: "shadow", subtitle: "A soft shadow under the open notch", isOn: $shadow)
        }
    }

    private var headerGroup: some View {
        NexSettingsGroup("Header") {
            NexToggleRow(title: "Tabs in a bar below the notch", icon: "dock.rectangle", isOn: $floatingTabs)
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
            if backgroundRaw != NotchBackground.solid.rawValue {
                NexPercentSliderRow(title: "Tint strength", icon: "circle.lefthalf.filled",
                                    value: $tint)
                NexPercentSliderRow(title: "Dark gradient reach", icon: "square.tophalf.filled",
                                    subtitle: "How far down the dark tint extends", value: $reach)
                NexPercentSliderRow(title: "Clear bottom edge", icon: "square.bottomhalf.filled", value: $clearBottom)
                NexPercentSliderRow(title: "Glass depth", icon: "drop.fill",
                                    subtitle: "Extra darkness inside the glass itself", value: $depth)
            }
        }
    }

    private var petGroup: some View {
        NexSettingsGroup("Pet") {
            NexSettingsRow("Your pet has its own page", icon: "face.smiling") {
                Button("Open") { SettingsRouter.shared.page = .pet }
            }
        }
    }

    private var claudeCodeGroup: some View {
        NexSettingsGroup("Claude Code") {
            NexSettingsRow(agents.isConnected ? "Connected" : "Claude Code in the notch", icon: "terminal",
                           subtitle: agents.problem ?? (agents.isConnected
                               ? (agents.listening ? "Sessions and permission requests come to the notch" : "Starting…")
                               : "See every session, and Allow or Deny its requests from the notch. Adds hooks to ~/.claude/settings.json, keeping a copy of it beside it.")) {
                if agents.isConnected {
                    Button("Disconnect") { agents.disconnect(); sync() }
                } else {
                    Button("Connect") { agents.connect(); sync() }
                        .buttonStyle(.borderedProminent)
                }
            }
            if agents.isConnected {
                NexToggleRow(title: "Open the notch for a request", icon: "hand.raised",
                             subtitle: "Otherwise it flashes beside the camera", isOn: $agentsOpenNotch)
                NexToggleRow(title: "Flash when a session finishes", icon: "checkmark.circle", isOn: $agentsDoneMoment)
            }
        }
    }

    private var momentsGroup: some View {
        NexSettingsGroup("Moments") {
            ForEach(NotchMoments.Moment.allCases) { moment in
                NexToggleRow(title: moment.title, icon: moment.symbol, isOn: momentBinding(moment))
                if moment == .devices, moment.isOn, !BluetoothPermission.isAllowed {
                    bluetoothRow
                }
            }
        }
    }

    /// Devices connecting needs Bluetooth, asked for here rather than at launch.
    @ViewBuilder
    private var bluetoothRow: some View {
        if BluetoothPermission.isUndecided {
            NexSettingsRow("Bluetooth", icon: "dot.radiowaves.left.and.right") {
                Button("Allow Bluetooth") {
                    NotchMoments.shared.askForBluetooth()
                    momentsRevision &+= 1
                }
            }
        } else {
            NexSettingsNote("Bluetooth is off for Nex. Turn it on in System Settings › Privacy & Security › Bluetooth.")
        }
    }

    private func momentBinding(_ moment: NotchMoments.Moment) -> Binding<Bool> {
        Binding {
            _ = momentsRevision
            return moment.isOn
        } set: { on in
            UserDefaults.standard.set(on, forKey: moment.key)
            momentsRevision &+= 1
            sync()
        }
    }

    @ViewBuilder
    private var liveActivitiesGroup: some View {
        NexSettingsGroup("Live activities") {
            NexToggleRow(title: "Synced lyrics", icon: "quote.bubble",
                         isOn: $lyrics)
            NexToggleRow(title: "Volume and brightness", icon: "speaker.wave.2.fill",
                         isOn: $systemHUD)
        }
        NexSettingsGroup("Closed notch") {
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
                         isOn: $eyeBreak)
            if eyeBreak {
                NexSettingsRow("Every", icon: "timer") {
                    NexSegmented(options: [(20, "20 min"), (30, "30 min"), (45, "45 min"), (60, "1 h")],
                                 selection: $eyeBreakMinutes)
                }
            }
            NexToggleRow(title: "Water reminder", icon: "drop",
                         subtitle: "Between 8:00 and 22:00, until the day's goal is met", isOn: $waterReminder)
            if waterReminder {
                NexSettingsRow("Every", icon: "timer") {
                    NexSegmented(options: [(30, "30 min"), (60, "1 h"), (90, "1.5 h"), (120, "2 h")],
                                 selection: $waterMinutes)
                }
            }
            NexSettingsRow("Daily goal", icon: "drop.fill", subtitle: "Glasses, for the Water card on Home") {
                Stepper("\(waterGoal)", value: $waterGoal, in: 1...20)
            }
        }
    }

    private var askGroup: some View {
        NexSettingsGroup("Ask Claude") {
            NexSettingsRow("API key", icon: "key",
                           subtitle: ask.hasKey ? "Saved in this Mac's keychain" : "From console.anthropic.com › API keys") {
                if ask.hasKey {
                    Button("Remove") { ask.saveKey(nil) }
                } else {
                    HStack {
                        SecureField("sk-ant-…", text: $askKey)
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 200)
                            .onSubmit { ask.saveKey(askKey); askKey = "" }
                        Button("Save") { ask.saveKey(askKey); askKey = "" }
                            .disabled(askKey.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            NexToggleRow(title: "Shortcut opens Ask Claude", icon: "keyboard", isOn: $askShortcut)
            if askShortcut {
                ShortcutPreferenceRow(role: .askClaude, isEnabled: askShortcut) {
                    MainActor.assumeIsolated { NotchService.shared.syncWithPreferences() }
                }
                if ask.shortcutRegistrationFailed {
                    NexSettingsNote("That shortcut is taken by another app. Pick another one.", color: .orange)
                }
            }
            NexSettingsNote("Questions go to Anthropic's Claude API (Claude Opus 5.5) with your key and are billed to it. "
                + "If Claude declines one, the API may hand it to a fallback model.")
        }
    }

    private var countdownGroup: some View {
        NexSettingsGroup("Countdown") {
            NexSettingsRow("Name", icon: "hourglass", subtitle: "For the Countdown card on Home") {
                TextField("New Year", text: $countdownTitle)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 200)
            }
            NexSettingsRow("Date", icon: "calendar") {
                HStack {
                    DatePicker("", selection: countdownBinding, displayedComponents: .date)
                        .labelsHidden()
                    if countdownDate > 0 {
                        Button("Reset") { countdownDate = 0; countdownTitle = "" }
                    }
                }
            }
        }
    }

    /// The chosen day, or the next New Year shown while none is chosen.
    private var countdownBinding: Binding<Date> {
        Binding(
            get: {
                NotchCountdown.target(title: countdownTitle, timestamp: countdownDate,
                                      now: Date(), calendar: .current).date
            },
            set: { countdownDate = Calendar.current.startOfDay(for: $0).timeIntervalSince1970 })
    }

    private var developerGroup: some View {
        NexSettingsGroup("Developer") {
            NexToggleRow(title: "Xcode builds", icon: "hammer", isOn: $devXcode)
            NexToggleRow(title: "Build result in the closed notch", icon: "checkmark.seal", isOn: $xcodeActivity)
            NexToggleRow(title: "Codex limits", icon: "terminal", isOn: $devCodex)
            NexToggleRow(title: "Docker containers", icon: "shippingbox", isOn: $devDocker)
            NexToggleRow(title: "Pull requests", icon: "arrow.triangle.pull", isOn: $devGitHub)
        }
    }

    private func valueSlider(_ value: Binding<Double>, in range: ClosedRange<Double>, step: Double,
                             label: @escaping (Double) -> String) -> some View {
        HStack(spacing: 12) {
            Slider(value: value, in: range, step: step).frame(width: 200)
            Text(label(value.wrappedValue))
                .font(.nex(size: 13, weight: .medium).monospacedDigit())
                .frame(width: 56, alignment: .trailing)
        }
    }

    private func sync() {
        MainActor.assumeIsolated { NotchService.shared.syncWithPreferences() }
    }
}
