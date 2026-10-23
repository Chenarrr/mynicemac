import AppKit
import SwiftUI

/// What the Displays menu bar item opens: every display with all of its
/// controls, the switches that apply to every screen, and virtual screens.
///
/// What gets used comes first: the sizes picked lately and the starred ones
/// sit as one-click pills above the full list, and the switches are ordered
/// by how often each is pressed. The order is taken when the menu opens, so
/// nothing moves under the pointer. It scrolls once it would pass the screen.
struct DisplaysMenuView: View {
    var close: () -> Void = {}
    @ObservedObject private var brightness = BrightnessService.shared
    @ObservedObject private var arrangement = DisplayArrangementService.shared
    @ObservedObject private var extra = ExtraBrightnessService.shared
    @ObservedObject private var keepAwake = KeepAwakeManager.shared
    @AppStorage(DefaultsKey.displayBrightnessLinked) private var linked = false
    @AppStorage(DefaultsKey.extraBrightnessEnabled) private var extraOn = false

    @State private var contentHeight: CGFloat = 420
    @State private var collapsed = Set<CGDirectDisplayID>()
    @State private var nightShift = false
    @State private var trueTone = false
    @State private var dark = false
    @State private var arrangeOpen = false
    @State private var virtualOpen = false
    /// How often each switch was pressed, read as the menu opens.
    @State private var usage: [String: Int] = [:]

    private var monitors: [DisplayArrangement] {
        arrangement.displays.filter { !DisplaySharpModeSupport.isTwin($0.id) }
    }

    private var maxHeight: CGFloat { (NSScreen.main?.visibleFrame.height ?? 800) - 60 }

    var body: some View {
        ScrollView {
            content
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: MenuHeightKey.self, value: proxy.size.height)
                })
        }
        .scrollIndicators(.automatic)
        .frame(height: min(contentHeight, maxHeight))
        .onPreferenceChange(MenuHeightKey.self) { contentHeight = $0 }
        .onAppear {
            usage = DisplayMenuUsage.counts()
            // Normally read already, when displays last changed; read now
            // only if nothing has been.
            if arrangement.displays.isEmpty {
                arrangement.refresh()
                DisplayResolutionService.shared.refresh()
            }
            nightShift = DisplayWarmth.nightShiftOn
            trueTone = DisplayWarmth.trueToneOn
            dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            // Levels can change on the monitor itself; read them after the
            // first frame is up, so opening never waits on a display.
            DispatchQueue.main.async { brightness.refresh() }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Displays").font(.nex(size: 15, weight: .semibold))
            if monitors.isEmpty {
                Text("No displays found.").font(.nex(size: 12)).foregroundStyle(.secondary)
            }
            ForEach(monitors) { display in
                DisplayMenuCard(display: display, many: monitors.count > 1, usage: usage, close: close,
                                expanded: Binding(get: { !collapsed.contains(display.id) },
                                                  set: { open in
                                                      if open { collapsed.remove(display.id) } else { collapsed.insert(display.id) }
                                                  }))
            }
            system
            if monitors.count > 1 {
                MenuFold(title: "Arrange", icon: "rectangle.3.group", open: $arrangeOpen) {
                    DisplayArrangementCanvas().frame(height: 150)
                }
            }
            if VirtualDisplayService.isSupported {
                MenuFold(title: "Virtual screens", icon: "rectangle.dashed", open: $virtualOpen) {
                    VirtualDisplaysView()
                }
            }
            Divider()
            Button {
                SettingsRouter.shared.page = .displays
                appDelegate()?.openSettingsWindow()
                close()
            } label: {
                Label("Displays Settings…", systemImage: "gearshape").font(.nex(size: 12, weight: .medium))
            }
            .buttonStyle(.nexPress)
        }
        .padding(16)
    }

    /// The switches that are about every screen at once.
    private var system: some View {
        var chips: [MenuChipModel] = []
        if brightness.displays.filter({ $0.method != nil }).count > 1 {
            chips.append(.init(id: "together", title: "Brightness together", icon: "link", on: linked) { linked.toggle() })
        }
        if DisplayWarmth.nightShiftSupported {
            chips.append(.init(id: "nightShift", title: "Night Shift", icon: "moon.haze", on: nightShift) {
                nightShift.toggle()
                DisplayWarmth.setNightShift(nightShift)
            })
        }
        if DisplayWarmth.trueToneSupported {
            chips.append(.init(id: "trueTone", title: "True Tone", icon: "sun.horizon", on: trueTone) {
                trueTone.toggle()
                DisplayWarmth.setTrueTone(trueTone)
            })
        }
        chips.append(.init(id: "darkMode", title: "Dark Mode", icon: "circle.lefthalf.filled", on: dark) {
            QuickTogglesService.shared.toggleDarkMode()
            dark.toggle()
        })
        if AppFeature.keepAwake.isAvailable {
            chips.append(.init(id: "keepAwake", title: "Keep screen on", icon: "cup.and.saucer", on: keepAwake.isActive) {
                if keepAwake.isActive { keepAwake.deactivate(reason: .manual) } else { keepAwake.activate(minutes: 0) }
            })
        }
        chips.append(.init(id: "sleepScreens", title: "Sleep screens", icon: "moon.zzz", on: false) {
            close()
            DispatchQueue.global(qos: .userInitiated).async { Shell.run("/usr/bin/pmset", ["displaysleepnow"]) }
        })
        if AppFeature.extraBrightness.isAvailable, extra.supported || extraOn {
            chips.append(.init(id: "extraBrightness", title: "Extra brightness", icon: "sun.max.fill", on: extraOn) {
                extraOn.toggle()
                extra.syncWithPreferences()
            })
        }
        return VStack(alignment: .leading, spacing: 8) {
            Text("All displays").font(.nex(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            MenuChipGrid(chips: chips, usage: usage)
        }
    }
}

private struct MenuHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// One display, most used first: brightness, the sizes picked lately, its
/// switches, then the full list of sizes, color and the rarer controls
/// folded away.
private struct DisplayMenuCard: View {
    let display: DisplayArrangement
    let many: Bool
    let usage: [String: Int]
    let close: () -> Void
    @Binding var expanded: Bool
    @ObservedObject private var brightness = BrightnessService.shared
    @ObservedObject private var resolutions = DisplayResolutionService.shared
    @ObservedObject private var adjustments = DisplayAdjustmentsService.shared
    @ObservedObject private var arrangement = DisplayArrangementService.shared
    @ObservedObject private var sharp = DisplaySharpModeService.shared
    @ObservedObject private var streams = DisplayStreamService.shared
    @State private var sizesOpen = false
    @State private var colorOpen = false
    @State private var moreOpen = false
    /// Remembered values and stars live in defaults, which nothing observes.
    @State private var writes = 0

    private var id: CGDirectDisplayID { display.id }
    private var source: CGDirectDisplayID { sharp.resolutionSource(for: id) }
    private var isMain: Bool { source == CGMainDisplayID() }
    private var level: BrightnessDisplay? { brightness.displays.first { $0.id == id } }
    private var ddc: Bool { brightness.supportsDDCControls(id) }
    private var current: DisplayAdjustments { adjustments.adjustments(for: id) }
    private var identity: String { DisplaySharpModeSupport.identity(of: id) }

    private var sharpened: Bool { sharp.isSharp(id) }
    private var sizes: [DisplayResolution] {
        sharpened ? sharp.offers[id] ?? [] : resolutions.everySize[id] ?? []
    }
    private var size: DisplayResolution? { sharpened ? sharp.sizes[id] : resolutions.current[id] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if expanded {
                sliders
                quickSizes
                MenuChipGrid(chips: chips, usage: usage)
                trial
                rates
                Divider().opacity(0.5)
                MenuFold(title: "All sizes", icon: "list.bullet", detail: "\(sizes.count)", open: $sizesOpen) {
                    sizeList
                }
                MenuFold(title: "Color", icon: "paintpalette", open: $colorOpen) { color }
                    .onChange(of: colorOpen) { _, open in
                        if open { DisplayColorProfileService.shared.refresh() }
                    }
                MenuFold(title: "More", icon: "ellipsis.circle", open: $moreOpen) { more }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                .font(.nex(size: 16))
                .foregroundStyle(.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(display.name).font(.nex(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                    if isMain {
                        Text("Main")
                            .font(.nex(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.primary.opacity(0.08)))
                    }
                }
                Text(summary).font(.nex(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if let level { DisplayPowerButton(display: level, compact: true) }
            if many {
                Button {
                    withAnimation(.snappy(duration: 0.2)) { expanded.toggle() }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.nex(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.nexPress)
            }
        }
    }

    private var summary: String {
        guard let size else { return "" }
        let kind = sharpened ? "Sharp text" : size.isHiDPI ? "HiDPI" : "Not HiDPI"
        return [size.label, "\(Int(size.refreshRate.rounded())) Hz", kind].joined(separator: " · ")
    }

    // MARK: Sliders

    private var sliders: some View {
        VStack(spacing: 6) {
            if let level, level.isActive, level.method != nil {
                MenuSlider(icon: "sun.max", title: "Brightness",
                           value: Binding(get: { level.brightness }, set: { brightness.setBrightness($0, for: id) }),
                           range: 0...1, format: percent)
            }
            if ddc {
                MenuSlider(icon: "circle.righthalf.filled", title: "Contrast",
                           value: ddcBinding(BrightnessSupport.contrastCode, defaultValue: 50),
                           range: 0...100, format: { "\(Int($0.rounded()))" })
                MenuSlider(icon: "speaker.wave.2", title: "Volume",
                           value: ddcBinding(BrightnessSupport.audioVolumeCode, defaultValue: 25),
                           range: 0...100, format: { "\(Int($0.rounded()))" })
            }
            MenuSlider(icon: "moon", title: "Darker", value: adjust(\.dim),
                       range: DisplayAdjustmentsSupport.minimumDim...1, format: percent)
        }
    }

    private var percent: (Double) -> String { { "\(Int(($0 * 100).rounded()))%" } }

    // MARK: Sizes

    /// The starred sizes, then the ones picked lately, then the one in use:
    /// a click away without opening the list.
    @ViewBuilder
    private var quickSizes: some View {
        let _ = writes
        let picks = DisplayMenuUsage.quickSizes(for: identity, from: sizes, current: size)
        if picks.count > 1 {
            HStack(spacing: 6) {
                ForEach(picks) { resolution in
                    let on = size.map { $0.width == resolution.width && $0.height == resolution.height } ?? false
                    Button {
                        choose(resolution)
                    } label: {
                        HStack(spacing: 3) {
                            if DisplayMenuUsage.isStarred(resolution, for: identity) {
                                Image(systemName: "star.fill").font(.nex(size: 8))
                            }
                            Text(verbatim: "\(resolution.width)×\(resolution.height)")
                        }
                    }
                    .buttonStyle(MenuPillStyle(on: on))
                    .contextMenu { starButton(resolution) }
                }
            }
        }
    }

    private var sizeList: some View {
        let _ = writes
        let list = Array(sizes.reversed())
        return ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 1) {
                    ForEach(list) { resolution in
                        sizeRow(resolution).id(resolution.id)
                    }
                }
            }
            .frame(height: min(CGFloat(list.count) * 25, 230))
            .onAppear {
                if let size { reader.scrollTo(size.id, anchor: .center) }
            }
        }
    }

    private func sizeRow(_ resolution: DisplayResolution) -> some View {
        let on = size.map { $0.width == resolution.width && $0.height == resolution.height } ?? false
        let starred = DisplayMenuUsage.isStarred(resolution, for: identity)
        return HStack(spacing: 8) {
            Button {
                choose(resolution)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark")
                        .font(.nex(size: 10, weight: .bold))
                        .opacity(on ? 1 : 0)
                        .frame(width: 12)
                    Text(resolution.label)
                        .font(.nex(size: 12, weight: on ? .semibold : .regular).monospacedDigit())
                    Spacer()
                    if resolution.isNative { tag("Native") }
                    tag(sharpened || resolution.isHiDPI ? "HiDPI" : "1x")
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.nexPress)
            Button {
                DisplayMenuUsage.toggleStar(resolution, for: identity)
                writes &+= 1
            } label: {
                Image(systemName: starred ? "star.fill" : "star")
                    .font(.nex(size: 10))
                    .foregroundStyle(starred ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.tertiary))
            }
            .buttonStyle(.nexPress)
            .help(starred ? "Remove from the quick sizes" : "Keep in the quick sizes")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(on ? Color.primary.opacity(0.10) : .clear))
    }

    private func starButton(_ resolution: DisplayResolution) -> some View {
        let starred = DisplayMenuUsage.isStarred(resolution, for: identity)
        return Button(starred ? "Remove Star" : "Star") {
            DisplayMenuUsage.toggleStar(resolution, for: identity)
            writes &+= 1
        }
    }

    private func choose(_ resolution: DisplayResolution) {
        DisplayMenuUsage.picked(resolution, for: identity)
        writes &+= 1
        if sharpened {
            sharp.setSize(resolution, for: id)
        } else {
            resolutions.apply(resolution, to: id)
        }
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .font(.nex(size: 9, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(Color.primary.opacity(0.07)))
    }

    @ViewBuilder
    private var rates: some View {
        if !sharpened, let list = resolutions.refreshRates[id], list.count > 1, let live = resolutions.current[id] {
            HStack(spacing: 6) {
                Image(systemName: "speedometer").font(.nex(size: 11)).foregroundStyle(.secondary).frame(width: 16)
                ForEach(list, id: \.self) { rate in
                    Button("\(Int(rate.rounded())) Hz") { resolutions.setRefreshRate(rate, for: id) }
                        .buttonStyle(MenuPillStyle(on: abs(rate - live.refreshRate) < 0.05))
                }
            }
        }
    }

    // MARK: Switches

    private var chips: [MenuChipModel] {
        var chips: [MenuChipModel] = []
        if sharp.canSharpen(id) {
            chips.append(.init(id: "sharp", title: "Sharp text", icon: "textformat.size", on: sharpened) {
                sharp.setSharp(!sharpened, for: id)
            })
        }
        if resolutions.notchModes[id] != nil {
            chips.append(.init(id: "notch", title: "Hide notch", icon: "rectangle.topthird.inset.filled",
                               on: resolutions.isNotchHidden(id)) {
                resolutions.setNotchHidden(!resolutions.isNotchHidden(id), for: id)
            })
        }
        if many {
            chips.append(.init(id: "main", title: "Main display", icon: "menubar.rectangle", on: isMain) {
                if !isMain { arrangement.makeMain(source) }
            })
            if isMain {
                chips.append(.init(id: "keepMain", title: "Keep main", icon: "pin", on: arrangement.keepsMain(id)) {
                    arrangement.setKeepsMain(!arrangement.keepsMain(id), for: id)
                })
            } else {
                let mirroring = display.mirrorsDisplay.map { !DisplaySharpModeSupport.isTwin($0) } ?? false
                chips.append(.init(id: "mirror", title: "Mirror main", icon: "rectangle.on.rectangle", on: mirroring) {
                    arrangement.mirror(id, onto: mirroring ? nil : CGMainDisplayID())
                })
            }
        }
        if brightness.supportsAutoBrightness(id) {
            chips.append(.init(id: "autoBrightness", title: "Auto brightness", icon: "sun.max.circle",
                               on: brightness.autoBrightnessEnabled(id)) {
                brightness.setAutoBrightness(!brightness.autoBrightnessEnabled(id), for: id)
            })
        }
        chips.append(.init(id: "invert", title: "Invert colors",
                           icon: "circle.lefthalf.filled.righthalf.striped.horizontal.inverse", on: current.inverted) {
            var updated = current
            updated.inverted.toggle()
            adjustments.set(updated, for: id)
        })
        chips.append(.init(id: "liveWindow", title: "Live window", icon: "pip", on: streams.isShowing(source)) {
            streams.toggle(source, name: display.name)
            close()
        })
        return chips
    }

    @ViewBuilder
    private var trial: some View {
        if let trial = sharp.trial, trial.id == id {
            HStack(spacing: 8) {
                Text("Keep sharp text? Going back in \(trial.secondsLeft) s")
                    .font(.nex(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Go Back") { sharp.revert() }.controlSize(.small)
                Button("Keep") { sharp.keep() }.controlSize(.small).buttonStyle(.borderedProminent)
            }
        }
    }

    // MARK: Folded away

    @ViewBuilder
    private var color: some View {
        MenuSlider(icon: "thermometer.medium", title: "Warmth", value: adjust(\.temperature),
                   range: 2000...10000, format: { "\(Int($0.rounded()))K" })
        MenuSlider(icon: "slider.horizontal.below.square.filled.and.square", title: "Gamma",
                   value: adjust(\.gamma), range: 0.5...2,
                   format: { String(format: "%.2f", locale: .current, $0) })
        MenuSlider(icon: "circle.righthalf.filled", title: ddc ? "Picture contrast" : "Contrast",
                   value: adjust(\.contrast), range: 0.5...1.5,
                   format: { String(format: "%.2f", locale: .current, $0) })
        DisplayColorProfilePicker(displayID: id)
        if !current.isNeutral {
            Button("Back to Neutral") { adjustments.reset(id) }.controlSize(.small)
        }
    }

    @ViewBuilder
    private var more: some View {
        if arrangement.canRotate(id) {
            row("Rotation") {
                Picker("", selection: Binding(get: { display.rotation },
                                              set: { arrangement.rotate(id, to: $0) })) {
                    ForEach(DisplayRotationSupport.angles, id: \.self) { angle in
                        Text(angle == 0 ? "Standard" : "\(angle)°").tag(angle)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
        }
        if ddc {
            row("Input") {
                Menu("Switch To") {
                    ForEach(BrightnessSupport.InputSource.allCases, id: \.rawValue) { input in
                        Button(input.label) {
                            brightness.setDDCControl(BrightnessSupport.inputSourceCode, value: input.rawValue, for: id)
                        }
                    }
                }
                .fixedSize()
            }
        }
        if let native = resolutions.nativeSizes[id] {
            row("Panel") {
                Text(verbatim: "\(Int(native.width)) × \(Int(native.height))")
                    .font(.nex(size: 11).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        if resolutions.canForceHiDPI(id) {
            row("HiDPI after a restart") {
                Text(resolutions.hasHiDPIOverride(id) ? "Added" : "Not added")
                    .font(.nex(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func row<Control: View>(_ title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack {
            Text(title).font(.nex(size: 12))
            Spacer()
            control()
        }
    }

    // MARK: Bindings

    private func adjust(_ keyPath: WritableKeyPath<DisplayAdjustments, Double>) -> Binding<Double> {
        Binding(get: { current[keyPath: keyPath] },
                set: { value in
                    var updated = adjustments.adjustments(for: id)
                    updated[keyPath: keyPath] = value
                    adjustments.set(updated, for: id)
                })
    }

    /// The same remembered value the panel and Settings use.
    private func ddcBinding(_ code: UInt8, defaultValue: Double) -> Binding<Double> {
        let key = "ddc.\(code).\(id)"
        return Binding(
            get: { _ = writes; return UserDefaults.standard.object(forKey: key) as? Double ?? defaultValue },
            set: { value in
                UserDefaults.standard.set(value, forKey: key)
                writes &+= 1
                brightness.setDDCControl(code, value: UInt16(value.rounded()), for: id)
            }
        )
    }
}

/// A heading that opens to show what is folded under it.
private struct MenuFold<Body: View>: View {
    let title: String
    let icon: String
    var detail: String?
    @Binding var open: Bool
    @ViewBuilder var body_: () -> Body

    init(title: String, icon: String, detail: String? = nil, open: Binding<Bool>, @ViewBuilder _ body: @escaping () -> Body) {
        self.title = title
        self.icon = icon
        self.detail = detail
        self._open = open
        self.body_ = body
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.snappy(duration: 0.2)) { open.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: icon).font(.nex(size: 11)).frame(width: 16).foregroundStyle(.secondary)
                    Text(title).font(.nex(size: 12))
                    Spacer()
                    if let detail {
                        Text(detail).font(.nex(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(.nex(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(open ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.nexPress)
            if open {
                VStack(alignment: .leading, spacing: 8) { body_() }
            }
        }
    }
}

/// A labelled slider with its value read out.
private struct MenuSlider: View {
    let icon: String
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: (Double) -> String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.nex(size: 11)).foregroundStyle(.secondary).frame(width: 16)
            Text(title).font(.nex(size: 12)).frame(width: 74, alignment: .leading).lineLimit(1)
            Slider(value: $value, in: range).controlSize(.small)
            Text(format(value))
                .font(.nex(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .trailing)
        }
    }
}

private struct MenuChipModel: Identifiable {
    let id: String
    let title: String
    let icon: String
    let on: Bool
    let action: () -> Void
}

/// Switches two to a row, the most pressed first.
private struct MenuChipGrid: View {
    let chips: [MenuChipModel]
    let usage: [String: Int]

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
            ForEach(DisplayMenuUsage.ordered(chips, by: usage)) { chip in
                MenuChip(title: chip.title, icon: chip.icon, on: chip.on) {
                    DisplayMenuUsage.pressed(chip.id)
                    chip.action()
                }
            }
        }
    }
}

/// A switch drawn as a button: filled when on, the way the system's own
/// Control Center tiles read.
private struct MenuChip: View {
    let title: String
    let icon: String
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.nex(size: 12)).frame(width: 16)
                Text(title).font(.nex(size: 11, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .foregroundStyle(on ? Color.white : Color.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.primary.opacity(0.07))))
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.nexPress)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

private struct MenuPillStyle: ButtonStyle {
    let on: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.nex(size: 11, weight: on ? .semibold : .medium).monospacedDigit())
            .foregroundStyle(on ? Color.white : Color.primary)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Capsule().fill(on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.primary.opacity(0.07))))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// The size a display runs at, as a menu: a sharpened monitor's HiDPI
/// stand-in sizes, else every size the display offers.
struct DisplayResolutionMenu: View {
    let displayID: CGDirectDisplayID
    @ObservedObject private var resolutions = DisplayResolutionService.shared
    @ObservedObject private var sharp = DisplaySharpModeService.shared

    var body: some View {
        let sharpened = sharp.isSharp(displayID)
        let list = sharpened ? sharp.offers[displayID] ?? [] : resolutions.resolutions[displayID] ?? []
        let current = sharpened ? sharp.sizes[displayID] : resolutions.current[displayID]
        Picker("", selection: Binding(
            get: { current?.id ?? "" },
            set: { choice in
                guard let pick = list.first(where: { $0.id == choice }) else { return }
                if sharpened {
                    sharp.setSize(pick, for: displayID)
                } else {
                    resolutions.apply(pick, to: displayID)
                }
            }
        )) {
            ForEach(list) { resolution in
                Text(sharpened || resolution.isHiDPI ? resolution.label : "\(resolution.label) (not HiDPI)")
                    .tag(resolution.id)
            }
        }
        .labelsHidden()
        .fixedSize()
        .disabled(list.count < 2)
    }
}
