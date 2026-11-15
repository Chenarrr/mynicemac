import AppKit
import SwiftUI

/// What the Displays menu bar item opens, laid out like Control Center: one
/// card per display with one slider for its light and one for its size, its
/// switches as tiles, and the rest folded away. With a single display the
/// switches for every screen join its card.
///
/// What gets used comes first: the sizes picked lately and the starred ones
/// sit as one-click pills, and the tiles are ordered by how often each is
/// pressed. The order is taken when the menu opens, so nothing moves under
/// the pointer, and the folds stay as they were left.
struct DisplaysMenuView: View {
    var close: () -> Void = {}
    @ObservedObject private var brightness = BrightnessService.shared
    @ObservedObject private var arrangement = DisplayArrangementService.shared
    @ObservedObject private var extra = ExtraBrightnessService.shared
    @ObservedObject private var keepAwake = KeepAwakeManager.shared
    @AppStorage(DefaultsKey.displayBrightnessLinked) private var linked = false
    @AppStorage(DefaultsKey.extraBrightnessEnabled) private var extraOn = false
    @AppStorage(DefaultsKey.displayMenuOpenFolds) private var openFolds = ""

    @State private var contentHeight: CGFloat = 420
    @State private var collapsed = Set<CGDirectDisplayID>()
    @State private var nightShift = false
    @State private var trueTone = false
    @State private var dark = false
    /// How often each tile was pressed, read as the menu opens.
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
            nightShift = DisplayWarmth.nightShiftOn
            trueTone = DisplayWarmth.trueToneOn
            dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            // Normally read already, when displays last changed; read now
            // only if nothing has been.
            if arrangement.displays.isEmpty {
                arrangement.refresh()
                DisplayResolutionService.shared.refresh()
            }
            // Levels can change on the monitor itself; read them after the
            // first frame is up, so opening never waits on a display.
            DispatchQueue.main.async { brightness.refresh() }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if monitors.isEmpty {
                Text("No displays found.").font(.nex(size: 12)).foregroundStyle(.secondary)
            }
            ForEach(monitors) { display in
                DisplayMenuCard(display: display, many: monitors.count > 1, usage: usage,
                                shared: monitors.count > 1 ? [] : systemTiles,
                                folds: $openFolds, close: close,
                                expanded: Binding(get: { !collapsed.contains(display.id) },
                                                  set: { open in
                                                      if open { collapsed.remove(display.id) } else { collapsed.insert(display.id) }
                                                  }))
            }
            if monitors.count > 1 {
                VStack(alignment: .leading, spacing: 8) {
                    Text("All displays").font(.nex(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    MenuTileGrid(tiles: systemTiles, usage: usage)
                }
                MenuFold(title: "Arrange", icon: "rectangle.3.group", open: fold("arrange")) {
                    DisplayArrangementCanvas().frame(height: 150)
                }
            }
            if VirtualDisplayService.isSupported {
                MenuFold(title: "Virtual screens", icon: "rectangle.dashed", open: fold("virtual")) {
                    VirtualDisplaysView()
                }
            }
        }
        .padding(16)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text("Displays").font(.nex(size: 15, weight: .semibold))
            Spacer()
            MenuIconButton(icon: "moon.zzz", help: "Sleep the screens") {
                close()
                DispatchQueue.global(qos: .userInitiated).async { Shell.run("/usr/bin/pmset", ["displaysleepnow"]) }
            }
            MenuIconButton(icon: "gearshape", help: "Displays Settings") {
                SettingsRouter.shared.page = .displays
                appDelegate()?.openSettingsWindow()
                close()
            }
        }
    }

    /// The switches that are about every screen at once.
    private var systemTiles: [MenuTileModel] {
        var tiles: [MenuTileModel] = []
        if brightness.displays.filter({ $0.method != nil }).count > 1 {
            tiles.append(.init(id: "together", title: "Together", icon: "link", on: linked,
                               state: linked ? "One brightness" : "Each its own") { linked.toggle() })
        }
        if DisplayWarmth.nightShiftSupported {
            tiles.append(.init(id: "nightShift", title: "Night Shift", icon: "moon.haze.fill", on: nightShift) {
                nightShift.toggle()
                DisplayWarmth.setNightShift(nightShift)
            })
        }
        if DisplayWarmth.trueToneSupported {
            tiles.append(.init(id: "trueTone", title: "True Tone", icon: "sun.horizon.fill", on: trueTone) {
                trueTone.toggle()
                DisplayWarmth.setTrueTone(trueTone)
            })
        }
        tiles.append(.init(id: "darkMode", title: "Dark Mode", icon: "circle.lefthalf.filled", on: dark) {
            QuickTogglesService.shared.toggleDarkMode()
            dark.toggle()
        })
        if AppFeature.keepAwake.isAvailable {
            tiles.append(.init(id: "keepAwake", title: "Keep Screen On", icon: MenuTileModel.nexMark,
                               on: keepAwake.isActive, state: keepAwakeState,
                               menu: [("For 30 Minutes", { keepAwake.activate(minutes: 30) }),
                                      ("For 1 Hour", { keepAwake.activate(minutes: 60) }),
                                      ("For 2 Hours", { keepAwake.activate(minutes: 120) }),
                                      ("Until Turned Off", { keepAwake.activate(minutes: 0) })]) {
                if keepAwake.isActive { keepAwake.deactivate(reason: .manual) } else { keepAwake.activate(minutes: 0) }
            })
        }
        if AppFeature.extraBrightness.isAvailable, extra.supported || extraOn {
            tiles.append(.init(id: "extraBrightness", title: "Extra Bright", icon: "sun.max.fill", on: extraOn) {
                extraOn.toggle()
                extra.syncWithPreferences()
            })
        }
        return tiles
    }

    private var keepAwakeState: String {
        guard keepAwake.isActive else { return "Off" }
        guard let end = keepAwake.endDate else { return "Until off" }
        return "Until \(end.formatted(date: .omitted, time: .shortened))"
    }

    private func fold(_ name: String) -> Binding<Bool> {
        MenuFolds.binding(name, in: $openFolds)
    }
}

/// Which folds are open, kept as one comma-separated list.
enum MenuFolds {
    static func binding(_ name: String, in folds: Binding<String>) -> Binding<Bool> {
        Binding(
            get: { folds.wrappedValue.split(separator: ",").contains { $0 == name } },
            set: { open in
                var names = folds.wrappedValue.split(separator: ",").map(String.init).filter { $0 != name }
                if open { names.append(name) }
                folds.wrappedValue = names.joined(separator: ",")
            }
        )
    }
}

private struct MenuHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// One display: its light and its size up top, its switches as tiles, the
/// full list of sizes, color and the rarer controls folded away.
private struct DisplayMenuCard: View {
    let display: DisplayArrangement
    let many: Bool
    let usage: [String: Int]
    /// The switches for every screen, shown here when this is the only one.
    let shared: [MenuTileModel]
    @Binding var folds: String
    let close: () -> Void
    @Binding var expanded: Bool
    @ObservedObject private var brightness = BrightnessService.shared
    @ObservedObject private var resolutions = DisplayResolutionService.shared
    @ObservedObject private var adjustments = DisplayAdjustmentsService.shared
    @ObservedObject private var arrangement = DisplayArrangementService.shared
    @ObservedObject private var sharp = DisplaySharpModeService.shared
    @ObservedObject private var streams = DisplayStreamService.shared
    /// Remembered values and stars live in defaults, which nothing observes.
    @State private var writes = 0
    /// The size asked for, until the display has switched to it.
    @State private var asked: DisplayResolution?

    private var id: CGDirectDisplayID { display.id }
    private var source: CGDirectDisplayID { sharp.resolutionSource(for: id) }
    private var isMain: Bool { source == CGMainDisplayID() }
    private var level: BrightnessDisplay? {
        brightness.displays.first { $0.id == id && $0.isActive && $0.method != nil }
    }
    private var ddc: Bool { brightness.supportsDDCControls(id) }
    private var current: DisplayAdjustments { adjustments.adjustments(for: id) }
    private var identity: String { DisplaySharpModeSupport.identity(of: id) }

    private var sharpened: Bool { sharp.isSharp(id) }
    /// Every size, for the full list.
    private var sizes: [DisplayResolution] {
        sharpened ? sharp.offers[id] ?? [] : resolutions.everySize[id] ?? []
    }
    /// The sizes worth sliding through: the sharp ones, smallest first.
    private var steps: [DisplayResolution] {
        sharpened ? sharp.offers[id] ?? [] : resolutions.resolutions[id] ?? []
    }
    private var size: DisplayResolution? { sharpened ? sharp.sizes[id] : resolutions.current[id] }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if expanded {
                light
                if ddc { monitorSliders }
                sizeSlider
                rates
                MenuTileGrid(tiles: tiles + shared, usage: usage)
                trial
                Divider().opacity(0.5)
                MenuFold(title: "All sizes", icon: "list.bullet", detail: "\(sizes.count)", open: fold("sizes")) {
                    sizeList
                }
                MenuFold(title: "Color", icon: "paintpalette", open: fold("color")) { color }
                MenuFold(title: "More", icon: "ellipsis.circle", open: fold("more")) { more }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: NexRadius.scaled(14), style: .continuous).fill(Color.primary.opacity(0.05)))
        .onChange(of: size) { _, now in
            if now.map({ $0.width == asked?.width && $0.height == asked?.height }) ?? false { asked = nil }
        }
    }

    private func fold(_ name: String) -> Binding<Bool> {
        MenuFolds.binding(name, in: $folds)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                .font(.nex(size: 17))
                .foregroundStyle(.secondary)
                .frame(width: 24)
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
            if let level = brightness.displays.first(where: { $0.id == id }) {
                DisplayPowerButton(display: level, compact: true)
            }
            if many {
                MenuIconButton(icon: "chevron.right", help: expanded ? "Fold" : "Unfold",
                               rotation: expanded ? 90 : 0) {
                    withAnimation(AppAppearanceController.shared.motion.spring) { expanded.toggle() }
                }
            }
        }
    }

    private var summary: String {
        guard let size else { return "" }
        let kind = sharpened ? "Sharp text" : size.isHiDPI ? "HiDPI" : "Not HiDPI"
        return [size.label, "\(Int(size.refreshRate.rounded())) Hz", kind].joined(separator: " · ")
    }

    // MARK: Light

    /// One slider for the display's light: its own brightness along most of
    /// the travel, the picture dimmed past its lowest at the left end.
    private var light: some View {
        let hardware = level?.brightness
        let position = DisplayCombinedBrightness.position(hardware: hardware, dim: current.dim)
        return MenuBigSlider(
            value: Binding(get: { position }, set: { moved in
                let levels = DisplayCombinedBrightness.levels(at: moved, hasHardware: level != nil)
                if let target = levels.hardware, abs(target - (hardware ?? -1)) > 0.001 {
                    brightness.setBrightness(target, for: id)
                }
                if abs(levels.dim - current.dim) > 0.001 {
                    var updated = adjustments.adjustments(for: id)
                    updated.dim = levels.dim
                    adjustments.set(updated, for: id)
                }
            }),
            leading: "sun.min.fill", trailing: "sun.max.fill",
            marker: level == nil ? nil : DisplayCombinedBrightness.darkZone,
            readout: "\(Int((position * 100).rounded()))%")
            .help(level == nil ? "Dims the picture itself"
                               : "Its own brightness; the far left darkens it past its lowest")
    }

    private var monitorSliders: some View {
        VStack(spacing: 6) {
            MenuSlider(icon: "circle.righthalf.filled", title: "Contrast",
                       value: ddcBinding(BrightnessSupport.contrastCode, defaultValue: 50),
                       range: 0...100, format: { "\(Int($0.rounded()))" })
            MenuSlider(icon: "speaker.wave.2", title: "Volume",
                       value: ddcBinding(BrightnessSupport.audioVolumeCode, defaultValue: 25),
                       range: 0...100, format: { "\(Int($0.rounded()))" })
        }
    }

    // MARK: Size

    /// The size in points, said plainly: whether it is HiDPI, the pixels
    /// behind it and how large text reads next to the default. Below it a few
    /// sizes, one click each, from larger text to more space; every other
    /// size is in the full list.
    @ViewBuilder
    private var sizeSlider: some View {
        let reference = sharpened ? nil : resolutions.defaultSizes[id]
        let target = asked ?? size
        let picks = DisplayModesSupport.quickPicks(steps, current: size, default: reference)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Resolution").font(.nex(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                if asked != nil { ProgressView().controlSize(.mini) }
                if let reference, let size, size.width != reference.width || size.height != reference.height {
                    Button("Default") { choose(reference) }
                        .buttonStyle(MenuPillStyle(on: false))
                        .help("Back to \(reference.label), the size macOS picks")
                }
            }
            if let target {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(verbatim: target.label)
                        .font(.nex(size: 15, weight: .semibold).monospacedDigit())
                        .contentTransition(.numericText())
                    sizeBadge(target)
                    Spacer(minLength: 4)
                    Text(sizeDetail(target, reference: reference))
                        .font(.nex(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            if picks.count > 1 {
                HStack(spacing: 5) {
                    ForEach(Array(picks.enumerated()), id: \.element.id) { offset, pick in
                        sizeChip(pick, glyph: 17 - CGFloat(offset) * 7 / CGFloat(picks.count - 1),
                                 on: same(pick, target), isDefault: reference.map { same(pick, $0) } ?? false)
                    }
                }
                HStack {
                    Text("Larger text")
                    Spacer()
                    Text("More space")
                }
                .font(.nex(size: 10))
                .foregroundStyle(.secondary)
            }
        }
    }

    /// One size: an "A" as large as text would read there, and its width.
    private func sizeChip(_ pick: DisplayResolution, glyph: CGFloat, on: Bool, isDefault: Bool) -> some View {
        Button { if !on { choose(pick) } } label: {
            VStack(spacing: 2) {
                Text(verbatim: "A")
                    .font(.nex(size: glyph, weight: .semibold))
                    .frame(height: 20)
                Text(verbatim: "\(pick.width)")
                    .font(.nex(size: 10, weight: on ? .semibold : .regular).monospacedDigit())
                    .foregroundStyle(on ? .primary : .secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: NexRadius.scaled(8), style: .continuous)
                .fill(on ? Theme.accent.opacity(0.16) : Color.primary.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: NexRadius.scaled(8), style: .continuous)
                .strokeBorder(on ? Theme.accent : .clear, lineWidth: 1.5))
            .overlay(alignment: .topTrailing) {
                if isDefault {
                    Circle().fill(Color.secondary).frame(width: 4, height: 4).padding(5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.nexPress)
        .help(isDefault ? "\(pick.label) · Default" : pick.label)
        .accessibilityLabel(isDefault ? "\(pick.label), default" : pick.label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func same(_ a: DisplayResolution, _ b: DisplayResolution?) -> Bool {
        a.width == b?.width && a.height == b?.height
    }

    /// HiDPI, 1x or the sharp-text stand-in, as a small tag.
    private func sizeBadge(_ size: DisplayResolution) -> some View {
        let sharp = sharpened || size.isHiDPI
        return Text(sharpened ? "Sharp text" : sharp ? "HiDPI" : "1x")
            .font(.nex(size: 10, weight: .bold))
            .foregroundStyle(sharp ? Theme.accent : Color.orange)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill((sharp ? Theme.accent : Color.orange).opacity(0.14)))
            .help(sharp ? "Drawn at twice the pixels: crisp text"
                        : "One pixel per point: text is small or soft. HiDPI sizes are sharper.")
    }

    /// The pixels behind a size and how large text reads next to the default.
    private func sizeDetail(_ size: DisplayResolution, reference: DisplayResolution?) -> String {
        var parts = ["\(size.pixelWidth) × \(size.pixelHeight) px"]
        if let reference {
            parts.append(reference.width == size.width && reference.height == size.height
                         ? "Default"
                         : "Text \(DisplayModesSupport.textScale(size, default: reference))%")
        }
        return parts.joined(separator: " · ")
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
                    if let reference = resolutions.defaultSizes[id], !sharpened,
                       reference.width == resolution.width, reference.height == resolution.height {
                        tag("Default")
                    }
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
        .background(RoundedRectangle(cornerRadius: NexRadius.scaled(6), style: .continuous)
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
        asked = resolution
        if sharpened {
            sharp.setSize(resolution, for: id)
        } else {
            resolutions.apply(resolution, to: id)
        }
        // A size the display turns down leaves nothing to wait for.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { asked = nil }
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .font(.nex(size: 10, weight: .semibold))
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

    private var tiles: [MenuTileModel] {
        var tiles: [MenuTileModel] = []
        if sharp.canSharpen(id) || sharpened {
            tiles.append(.init(id: "sharp", title: "Sharp Text", icon: "textformat.size", on: sharpened,
                               state: sharpened ? "HiDPI" : "Off") {
                sharp.setSharp(!sharpened, for: id)
            })
        }
        if resolutions.notchModes[id] != nil {
            let hidden = resolutions.isNotchHidden(id)
            tiles.append(.init(id: "notch", title: "Hide Notch", icon: "rectangle.topthird.inset.filled", on: hidden,
                               state: hidden ? "Below the notch" : "Off") {
                resolutions.setNotchHidden(!hidden, for: id)
            })
        }
        if many {
            tiles.append(.init(id: "main", title: "Main Display", icon: "menubar.rectangle", on: isMain,
                               state: isMain ? "Menu bar here" : "Move here") {
                if !isMain { arrangement.makeMain(source) }
            })
            if isMain {
                tiles.append(.init(id: "keepMain", title: "Keep Main", icon: "pin", on: arrangement.keepsMain(id)) {
                    arrangement.setKeepsMain(!arrangement.keepsMain(id), for: id)
                })
            } else {
                let mirroring = display.mirrorsDisplay.map { !DisplaySharpModeSupport.isTwin($0) } ?? false
                tiles.append(.init(id: "mirror", title: "Mirror Main", icon: "rectangle.on.rectangle", on: mirroring) {
                    arrangement.mirror(id, onto: mirroring ? nil : CGMainDisplayID())
                })
            }
        }
        if brightness.supportsAutoBrightness(id) {
            tiles.append(.init(id: "autoBrightness", title: "Auto Brightness", icon: "sun.max.circle",
                               on: brightness.autoBrightnessEnabled(id)) {
                brightness.setAutoBrightness(!brightness.autoBrightnessEnabled(id), for: id)
            })
        }
        return tiles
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
        MenuSlider(icon: "circle.righthalf.filled", title: ddc ? "Picture" : "Contrast",
                   value: adjust(\.contrast), range: 0.5...1.5,
                   format: { String(format: "%.2f", locale: .current, $0) })
        row("Invert colors") {
            Toggle("", isOn: Binding(get: { current.inverted }, set: { on in
                var updated = current
                updated.inverted = on
                adjustments.set(updated, for: id)
            }))
            .labelsHidden()
            .toggleStyle(.nexSwitch)
            .controlSize(.small)
        }
        DisplayColorProfilePicker(displayID: id)
            .onAppear { DisplayColorProfileService.shared.refresh() }
        if !current.isNeutral {
            Button("Back to Neutral") { adjustments.reset(id) }.controlSize(.small)
        }
    }

    @ViewBuilder
    private var more: some View {
        row("Live window") {
            Button(streams.isShowing(source) ? "Close" : "Show") {
                streams.toggle(source, name: display.name)
                close()
            }
            .controlSize(.small)
        }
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

// MARK: - Pieces

/// A thick slider like Control Center's: the filled part is the level, an
/// icon at each end, the value read out beside it.
private struct MenuBigSlider: View {
    @Binding var value: Double
    var leading: String?
    var trailing: String?
    var marker: Double?
    var readout: String?

    var body: some View {
        HStack(spacing: 10) {
            GeometryReader { geometry in
                let width = geometry.size.width, height = geometry.size.height
                let filled = height + (width - height) * min(max(value, 0), 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.12))
                    Capsule().fill(Color.white.opacity(0.94)).frame(width: filled)
                        .shadow(color: .black.opacity(0.12), radius: 1.5, y: 0.5)
                    if let marker {
                        // Dark on the fill, light on the track, so it shows on both.
                        Capsule().fill(value > marker ? Color.black.opacity(0.2) : Color.primary.opacity(0.3))
                            .frame(width: 2, height: height * 0.42)
                            .offset(x: height / 2 + (width - height) * marker - 1)
                    }
                    HStack {
                        if let leading {
                            Image(systemName: leading)
                                .font(.nex(size: 12, weight: .semibold))
                                .foregroundStyle(Color.black.opacity(0.55))
                        }
                        Spacer()
                        if let trailing {
                            Image(systemName: trailing)
                                .font(.nex(size: 12, weight: .semibold))
                                .foregroundStyle(value > 0.92 ? AnyShapeStyle(Color.black.opacity(0.55)) : AnyShapeStyle(.secondary))
                        }
                    }
                    .padding(.horizontal, 9)
                    .allowsHitTesting(false)
                }
                .contentShape(Capsule())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let moved = min(max((drag.location.x - height / 2) / max(width - height, 1), 0), 1)
                        if abs(moved - value) > 0.0005 { value = moved }
                    })
            }
            .frame(height: 28)
            if let readout {
                Text(readout)
                    .font(.nex(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 36, alignment: .trailing)
            }
        }
    }
}

/// A small round icon button for the headers.
private struct MenuIconButton: View {
    let icon: String
    let help: String
    var rotation: Double = 0
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.nex(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(rotation))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.primary.opacity(hovering ? 0.10 : 0.05)))
                .contentShape(Circle())
        }
        .buttonStyle(.nexPress)
        .onHover { hovering = $0 }
        .help(help)
    }
}

/// A heading that opens to show what is folded under it.
private struct MenuFold<Body: View>: View {
    let title: String
    let icon: String
    var detail: String?
    @Binding var open: Bool
    @ViewBuilder var body_: () -> Body
    @State private var hovering = false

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
                withAnimation(AppAppearanceController.shared.motion.spring) { open.toggle() }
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
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: NexRadius.scaled(8), style: .continuous)
                    .fill(Color.primary.opacity(hovering ? 0.06 : 0)))
                .contentShape(Rectangle())
            }
            .buttonStyle(.nexPress)
            .onHover { hovering = $0 }
            if open {
                VStack(alignment: .leading, spacing: 8) { body_() }
                    .padding(.horizontal, 6)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

/// A labelled slider with its value read out, for the finer controls.
private struct MenuSlider: View {
    let icon: String
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: (Double) -> String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.nex(size: 11)).foregroundStyle(.secondary).frame(width: 16)
            Text(title).font(.nex(size: 12)).frame(width: 66, alignment: .leading).lineLimit(1)
            Slider(value: $value, in: range).controlSize(.small)
            Text(format(value))
                .font(.nex(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 42, alignment: .trailing)
        }
    }
}

struct MenuTileModel: Identifiable {
    /// Stands for the Nex mark, drawn instead of a system symbol.
    static let nexMark = "nex.mark"
    let id: String
    let title: String
    let icon: String
    let on: Bool
    var state: String?
    /// More choices, on a right click.
    var menu: [(String, () -> Void)] = []
    let action: () -> Void
}

/// Tiles two to a row, the most pressed first.
private struct MenuTileGrid: View {
    let tiles: [MenuTileModel]
    let usage: [String: Int]

    var body: some View {
        if !tiles.isEmpty {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(DisplayMenuUsage.ordered(tiles, by: usage)) { tile in
                    MenuTile(tile: tile)
                }
            }
        }
    }
}

/// A Control Center tile: the icon in a circle that fills when on, its
/// name, and what it is doing now.
private struct MenuTile: View {
    let tile: MenuTileModel
    @State private var hovering = false

    var body: some View {
        Button {
            DisplayMenuUsage.pressed(tile.id)
            NexHaptic.tap()
            withAnimation(AppAppearanceController.shared.motion.spring) { tile.action() }
        } label: {
            HStack(spacing: 9) {
                Group {
                    if tile.icon == MenuTileModel.nexMark {
                        BrandMark(width: 11, tint: tile.on ? .white : .primary, dot: tile.on ? .white : nil)
                    } else {
                        Image(systemName: tile.icon)
                            .font(.nex(size: 12, weight: .semibold))
                            .foregroundStyle(tile.on ? Color.white : Color.primary)
                    }
                }
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(tile.on ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.primary.opacity(0.10))))
                VStack(alignment: .leading, spacing: 0) {
                    Text(tile.title).font(.nex(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                    Text(tile.state ?? (tile.on ? "On" : "Off"))
                        .font(.nex(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: NexRadius.scaled(12), style: .continuous)
                .fill(Color.primary.opacity(hovering ? 0.10 : 0.06)))
            .contentShape(RoundedRectangle(cornerRadius: NexRadius.scaled(12), style: .continuous))
        }
        .buttonStyle(.nexPress)
        .onHover { hovering = $0 }
        .contextMenu {
            ForEach(Array(tile.menu.enumerated()), id: \.offset) { _, item in
                Button(item.0, action: item.1)
            }
        }
        .accessibilityAddTraits(tile.on ? .isSelected : [])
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
