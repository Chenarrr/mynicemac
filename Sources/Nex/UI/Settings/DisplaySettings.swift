import SwiftUI

/// Everything about the displays attached to this Mac, one display at a time:
/// what it is, what it runs at, how it looks, then how they are arranged and
/// the ones that exist only in software.
///
/// The menu bar panel keeps the same controls for quick reach; this page is
/// where every setting lives.
///
/// ponytail: English only, like the rest of what this fork adds.
struct DisplaySettings: View {
    @ObservedObject private var brightness = BrightnessService.shared
    @ObservedObject private var resolutions = DisplayResolutionService.shared
    @ObservedObject private var profiles = DisplayColorProfileService.shared
    @ObservedObject private var adjustments = DisplayAdjustmentsService.shared
    @ObservedObject private var arrangement = DisplayArrangementService.shared
    @ObservedObject private var sharp = DisplaySharpModeService.shared
    @ObservedObject private var streams = DisplayStreamService.shared
    @AppStorage(DefaultsKey.displayBrightnessLinked) private var linked = false

    @State private var selected: CGDirectDisplayID?
    @State private var hiDPINotice: String?
    /// Monitor controls are remembered in defaults, which nothing observes;
    /// bumped on each write so the sliders follow the drag.
    @State private var ddcWrites = 0

    /// The real monitors, each once: a sharpened monitor's stand-in is the
    /// monitor itself here.
    private var monitors: [DisplayArrangement] {
        arrangement.displays.filter { !DisplaySharpModeSupport.isTwin($0.id) }
    }

    private var display: DisplayArrangement? {
        monitors.first { $0.id == selected } ?? monitors.first { isMain($0) } ?? monitors.first
    }

    var body: some View {
        NexSettingsPage(title: SettingsPageSubtitles.title(.displays), subtitle: SettingsPageSubtitles.pageSubtitle(.displays)) {
            if monitors.isEmpty {
                NexSettingsGroup {
                    NexSettingsNote("No displays found.")
                }
            } else {
                if monitors.count > 1 {
                    NexSegmented(options: monitors.map { ($0.id, $0.name) },
                                 selection: Binding(get: { display?.id ?? 0 }, set: { selected = $0 }))
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                if let display {
                    picture(display)
                    color(display)
                    if brightness.supportsDDCControls(display.id) { hardwareControls(display) }
                    if resolutions.canForceHiDPI(display.id) { override(display) }
                }
                arrangementGroup
                allDisplays
            }

            if VirtualDisplayService.isSupported {
                NexSettingsGroup("Virtual displays") {
                    VirtualDisplaysView().nexGroupInset()
                    NexSettingsNote("Displays that exist only in software: somewhere to park windows, a desktop for a Mac with no screen, or a surface to show in a window.")
                }
            }

            if let error = sharp.lastError ?? arrangement.lastError ?? profiles.lastError ?? streams.lastError {
                NexSettingsGroup {
                    NexSettingsNote(error, color: .orange)
                }
            }
        }
        .onAppear {
            brightness.refresh()
            resolutions.refresh()
            profiles.refresh()
            arrangement.refresh()
        }
    }

    // MARK: One display

    /// What the display is and what it runs at.
    @ViewBuilder
    private func picture(_ display: DisplayArrangement) -> some View {
        let source = sharp.resolutionSource(for: display.id)
        NexSettingsGroup {
            NexSettingsRow(display.name, icon: display.isBuiltIn ? "laptopcomputer" : "display",
                           subtitle: summary(display, source: source)) {
                if isMain(display) {
                    Text("Main")
                        .font(.nex(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(SettingsShellStyle.track))
                }
            }
            if sharp.isSharp(display.id) {
                sharpSizeRow(display.id)
            } else {
                resolutionRow(source)
                refreshRow(source)
            }
            if sharp.canSharpen(display.id) || sharp.isSharp(display.id) {
                NexToggleRow(title: "Sharp text", icon: "textformat.size",
                             subtitle: "HiDPI on this monitor right now, with no restart. Sizes then run from its native resolution halved to the full one.",
                             isOn: Binding(get: { sharp.isSharp(display.id) },
                                           set: { sharp.setSharp($0, for: display.id) }))
                if let trial = sharp.trial, trial.id == display.id {
                    NexSettingsRow("Keep sharp text?", icon: "timer",
                                   subtitle: "Going back in \(trial.secondsLeft) s unless kept.") {
                        HStack(spacing: 8) {
                            Button("Go Back") { sharp.revert() }
                            Button("Keep") { sharp.keep() }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                }
            }
            if resolutions.notchModes[display.id] != nil {
                NexToggleRow(title: "Hide the notch", icon: "rectangle.topthird.inset.filled",
                             subtitle: "The desktop stops just below the camera, and the strip beside it turns black.",
                             isOn: Binding(get: { resolutions.isNotchHidden(display.id) },
                                           set: { resolutions.setNotchHidden($0, for: display.id) }))
            }
            if arrangement.canRotate(display.id) {
                NexSettingsRow("Rotation", icon: "rotate.right") {
                    Picker("", selection: Binding(get: { display.rotation },
                                                  set: { arrangement.rotate(display.id, to: $0) })) {
                        ForEach(DisplayRotationSupport.angles, id: \.self) { angle in
                            Text(angle == 0 ? "Standard" : "\(angle)°").tag(angle)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            NexSettingsRow("Live window", icon: "pip",
                           subtitle: "A floating picture of this display as it is now, for one you cannot see.") {
                Button(streams.isShowing(source) ? "Close" : "Show") {
                    streams.toggle(source, name: display.name)
                }
            }
        }
    }

    /// One line a spec sheet would print: diagonal, panel, density, shape, rate.
    private func summary(_ display: DisplayArrangement, source: CGDirectDisplayID) -> String {
        var parts: [String] = []
        let millimeters = CGDisplayScreenSize(display.id)
        if let inches = DisplayInfoSupport.diagonalInches(millimeters: millimeters) {
            parts.append("\(Int(inches.rounded()))″")
        }
        if let native = resolutions.nativeSizes[display.id] {
            parts.append("\(Int(native.width)) × \(Int(native.height))")
            if let ppi = DisplayInfoSupport.pixelsPerInch(pixelWidth: native.width, millimeterWidth: millimeters.width) {
                parts.append("\(ppi) ppi")
            }
            parts.append(DisplayInfoSupport.aspect(width: native.width, height: native.height))
        }
        if let rate = resolutions.current[source]?.refreshRate {
            parts.append("\(Int(rate.rounded())) Hz")
        }
        if display.isBuiltIn { parts.append("Built-in") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    @ViewBuilder
    private func resolutionRow(_ id: CGDirectDisplayID) -> some View {
        let list = resolutions.resolutions[id] ?? []
        if list.count > 1 {
            NexSettingsRow("Resolution", icon: "arrow.up.left.and.arrow.down.right",
                           subtitle: resolutions.current[id].map { $0.isHiDPI ? "HiDPI" : "Not HiDPI: text is softer" }) {
                Picker("", selection: Binding(
                    get: { resolutions.current[id]?.id ?? "" },
                    set: { choice in
                        guard let resolution = list.first(where: { $0.id == choice }) else { return }
                        resolutions.apply(resolution, to: id)
                    }
                )) {
                    ForEach(list) { resolution in
                        Text(resolution.isHiDPI ? resolution.label : "\(resolution.label) (not HiDPI)")
                            .tag(resolution.id)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
        }
    }

    /// A sharpened monitor's sizes, every one of them HiDPI.
    @ViewBuilder
    private func sharpSizeRow(_ id: CGDirectDisplayID) -> some View {
        let list = sharp.offers[id] ?? []
        if list.count > 1 {
            NexSettingsRow("Resolution", icon: "arrow.up.left.and.arrow.down.right", subtitle: "HiDPI") {
                Picker("", selection: Binding(
                    get: { sharp.sizes[id]?.id ?? "" },
                    set: { choice in
                        guard let size = list.first(where: { $0.id == choice }) else { return }
                        sharp.setSize(size, for: id)
                    }
                )) {
                    ForEach(list) { size in
                        Text(size.label).tag(size.id)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
        }
    }

    @ViewBuilder
    private func refreshRow(_ id: CGDirectDisplayID) -> some View {
        let rates = resolutions.refreshRates[id] ?? []
        if rates.count > 1, let live = resolutions.current[id] {
            NexSettingsRow("Refresh rate", icon: "speedometer") {
                Picker("", selection: Binding(
                    get: { (live.refreshRate * 100).rounded() / 100 },
                    set: { resolutions.setRefreshRate($0, for: id) }
                )) {
                    ForEach(rates, id: \.self) { rate in
                        Text(rate == rate.rounded() ? "\(Int(rate)) Hz" : String(format: "%.2f Hz", locale: .current, rate)).tag(rate)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
        }
    }

    /// Brightness, then the picture controls drawn through the gamma ramp.
    @ViewBuilder
    private func color(_ display: DisplayArrangement) -> some View {
        let current = adjustments.adjustments(for: display.id)
        NexSettingsGroup("Brightness and color") {
            if let level = brightness.displays.first(where: { $0.id == display.id && $0.method != nil }) {
                NexPercentSliderRow(title: "Brightness", icon: "sun.max",
                                    value: Binding(get: { level.brightness },
                                                   set: { brightness.setBrightness($0, for: display.id) }))
            }
            if brightness.supportsAutoBrightness(display.id) {
                NexToggleRow(title: "Adjust brightness automatically", icon: "sun.max.circle",
                             subtitle: "The display follows its ambient light sensor.",
                             isOn: Binding(get: { brightness.autoBrightnessEnabled(display.id) },
                                           set: { brightness.setAutoBrightness($0, for: display.id) }))
            }
            slider("Darker", icon: "moon", subtitle: "Past the lowest the monitor goes on its own.",
                   value: binding(display.id, current, \.dim),
                   range: DisplayAdjustmentsSupport.minimumDim...1) { "\(Int(($0 * 100).rounded()))%" }
            slider("Contrast", icon: "circle.righthalf.filled", value: binding(display.id, current, \.contrast),
                   range: 0.5...1.5) { String(format: "%.2f", locale: .current, $0) }
            slider("Gamma", icon: "slider.horizontal.below.square.filled.and.square",
                   value: binding(display.id, current, \.gamma), range: 0.5...2) { String(format: "%.2f", locale: .current, $0) }
            slider("Warmth", icon: "thermometer.medium", value: binding(display.id, current, \.temperature),
                   range: 2000...10000) { "\(Int($0.rounded()))K" }
            NexToggleRow(title: "Invert colors", icon: "circle.lefthalf.filled.righthalf.striped.horizontal.inverse",
                         isOn: Binding(get: { current.inverted },
                                       set: { on in
                                           var updated = adjustments.adjustments(for: display.id)
                                           updated.inverted = on
                                           adjustments.set(updated, for: display.id)
                                       }))
            profileRow(display)
            if !current.isNeutral {
                NexSettingsRow("Picture adjusted", icon: "arrow.uturn.backward") {
                    Button("Back to Neutral") { adjustments.reset(display.id) }
                }
            }
        }
    }

    @ViewBuilder
    private func profileRow(_ display: DisplayArrangement) -> some View {
        if !profiles.profiles.isEmpty {
            NexSettingsRow("Color profile", icon: "paintpalette") {
                Picker("", selection: Binding(
                    get: { profiles.current[display.id]?.path ?? "" },
                    set: { path in
                        guard let profile = profiles.profiles.first(where: { $0.id == path }) else { return }
                        profiles.apply(profile, to: display.id)
                    }
                )) {
                    if let current = profiles.current[display.id],
                       !profiles.profiles.contains(where: { $0.url == current }) {
                        Text(current.deletingPathExtension().lastPathComponent).tag(current.path)
                    }
                    ForEach(profiles.profiles) { profile in
                        Text(profile.name).tag(profile.id)
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 260)
            }
        }
    }

    /// The monitor's own settings, sent over DDC/CI like its buttons would.
    private func hardwareControls(_ display: DisplayArrangement) -> some View {
        NexSettingsGroup("Monitor") {
            slider("Hardware contrast", icon: "circle.righthalf.filled",
                   value: ddcBinding(display.id, code: BrightnessSupport.contrastCode, defaultValue: 50),
                   range: 0...100) { "\(Int($0.rounded()))" }
            slider("Volume", icon: "speaker.wave.2",
                   value: ddcBinding(display.id, code: BrightnessSupport.audioVolumeCode, defaultValue: 25),
                   range: 0...100) { "\(Int($0.rounded()))" }
            NexSettingsRow("Input", icon: "cable.connector",
                           subtitle: "Switches the monitor to another computer or port.") {
                Menu("Switch To") {
                    ForEach(BrightnessSupport.InputSource.allCases, id: \.rawValue) { source in
                        Button(source.label) {
                            brightness.setDDCControl(BrightnessSupport.inputSourceCode, value: source.rawValue,
                                                     for: display.id)
                        }
                    }
                }
                .fixedSize()
            }
        }
    }

    /// The restart-time route to HiDPI: an override file macOS reads at startup.
    private func override(_ display: DisplayArrangement) -> some View {
        NexSettingsGroup("HiDPI after a restart") {
            if resolutions.hasHiDPIOverride(display.id) {
                NexSettingsRow("HiDPI sizes added", icon: "checkmark.seal",
                               subtitle: "An override under /Library/Displays gives this monitor its HiDPI sizes.") {
                    Button("Remove…") {
                        hiDPINotice = resolutions.removeHiDPIOverride(from: display.id, name: display.name)
                            ? "Removed. Restart the Mac to go back to the monitor's own sizes."
                            : "The override was not removed."
                    }
                }
            } else {
                NexSettingsRow("Add HiDPI sizes", icon: "plus.magnifyingglass",
                               subtitle: "Writes an override macOS reads at startup: no stand-in display, but it needs your password and a restart.") {
                    Button("Add…") {
                        hiDPINotice = resolutions.forceHiDPI(on: display.id, name: display.name)
                            ? "Written. Restart the Mac for macOS to read it."
                            : "The override was not written."
                    }
                }
            }
            if let hiDPINotice {
                NexSettingsNote(hiDPINotice)
            }
        }
    }

    // MARK: Every display

    private var arrangementGroup: some View {
        NexSettingsGroup("Arrangement") {
            DisplayArrangementCanvas().nexGroupInset()
            NexSettingsNote(monitors.count > 1
                            ? "Drag a display to where it sits on your desk. The bar marks the main display, with the menu bar."
                            : "Connect another display and drag them into place here.")
            if monitors.count > 1 {
                NexToggleRow(title: "Mirror displays", icon: "rectangle.on.rectangle",
                             isOn: Binding(get: { monitors.contains { $0.mirrorsDisplay.map { !DisplaySharpModeSupport.isTwin($0) } ?? false } },
                                           set: { on in _ = on ? arrangement.mirrorAll() : arrangement.extendAll() }))
                NexSettingsRow("Main display", icon: "menubar.rectangle", subtitle: "The menu bar lives here.") {
                    Picker("", selection: Binding(
                        get: { monitors.first { isMain($0) }?.id ?? 0 },
                        set: { arrangement.makeMain(sharp.resolutionSource(for: $0)) }
                    )) {
                        ForEach(monitors) { display in
                            Text(display.name).tag(display.id)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                if let main = monitors.first(where: { isMain($0) }) {
                    NexToggleRow(title: "Keep it the main display", icon: "pin",
                                 subtitle: "macOS often hands the menu bar to another display when one reconnects; this hands it back.",
                                 isOn: Binding(get: { arrangement.keepsMain(main.id) },
                                               set: { arrangement.setKeepsMain($0, for: main.id) }))
                }
            }
        }
    }

    private var allDisplays: some View {
        NexSettingsGroup("All displays") {
            if brightness.displays.filter({ $0.method != nil }).count > 1 {
                NexToggleRow(title: "Move brightness together", icon: "sun.max",
                             subtitle: "One slider or key press sets every display.", isOn: $linked)
            }
            NexToggleRow(title: "Only HiDPI sizes", icon: "textformat.size",
                         subtitle: "Hide the sizes that would run at 1x and look soft.",
                         isOn: Binding(get: { resolutions.hiDPIOnly }, set: { resolutions.hiDPIOnly = $0 }))
                .disabled(resolutions.showsEveryMode)
            NexToggleRow(title: "Every mode the display reports", icon: "list.bullet",
                         subtitle: "Includes the ones macOS marks unusable. Some are sharp; some show nothing, so switch back from the same list.",
                         isOn: Binding(get: { resolutions.showsEveryMode }, set: { resolutions.showsEveryMode = $0 }))
        }
    }

    // MARK: Helpers

    /// The main display, or the monitor whose stand-in is.
    private func isMain(_ display: DisplayArrangement) -> Bool {
        sharp.resolutionSource(for: display.id) == CGMainDisplayID()
    }

    private func slider(_ title: String, icon: String, subtitle: String? = nil, value: Binding<Double>,
                        range: ClosedRange<Double>, format: @escaping (Double) -> String) -> some View {
        NexSettingsRow(title, icon: icon, subtitle: subtitle) {
            HStack(spacing: 12) {
                Slider(value: value, in: range).frame(width: 200)
                Text(format(value.wrappedValue))
                    .font(.nex(size: 13, weight: .medium).monospacedDigit())
                    .frame(width: 52, alignment: .trailing)
            }
        }
    }

    private func binding(_ id: CGDirectDisplayID,
                         _ current: DisplayAdjustments,
                         _ keyPath: WritableKeyPath<DisplayAdjustments, Double>) -> Binding<Double> {
        Binding(
            get: { current[keyPath: keyPath] },
            set: { value in
                var updated = adjustments.adjustments(for: id)
                updated[keyPath: keyPath] = value
                adjustments.set(updated, for: id)
            }
        )
    }

    /// The same remembered value the panel's monitor controls use.
    private func ddcBinding(_ id: CGDirectDisplayID, code: UInt8, defaultValue: Double) -> Binding<Double> {
        let key = "ddc.\(code).\(id)"
        return Binding(
            get: { _ = ddcWrites; return UserDefaults.standard.object(forKey: key) as? Double ?? defaultValue },
            set: { value in
                UserDefaults.standard.set(value, forKey: key)
                ddcWrites &+= 1
                brightness.setDDCControl(code, value: UInt16(value.rounded()), for: id)
            }
        )
    }
}
