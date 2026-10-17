
import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The "Monitor" settings page: pick what shows next to the menu bar icon, how
/// often it refreshes, which blocks appear in the panel, and which metrics draw
/// a history graph. Everything is opt-in or reversible, so users keep only what
/// they find useful.
struct MonitorSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var features = FeatureRuntime.shared

    @AppStorage(DefaultsKey.menuBarCombineTemperatures) private var combineTemperatures = true
    @AppStorage(DefaultsKey.menuBarSeparateMetrics) private var separateMetrics = false
    @AppStorage(DefaultsKey.menuBarMetricSpacing) private var metricSpacing = "standard"
    @AppStorage(DefaultsKey.menuBarMetricAppearance) private var metricAppearance = "values"
    @AppStorage(DefaultsKey.menuBarIconStyle) private var menuBarIconStyle = "mark"
    @AppStorage(DefaultsKey.menuBarIconTinted) private var menuBarIconTinted = false

    private var brandIconStrings: BrandIconStrings { FeatureStrings.brandIcons(l10n.language) }

    private func menuBarIconName(_ style: String) -> String {
        switch style {
        case "slash": brandIconStrings.slashOnly
        case "outline": brandIconStrings.outline
        case "dot": brandIconStrings.dot
        case "letter": brandIconStrings.letter
        default: brandIconStrings.mark
        }
    }
    @AppStorage(DefaultsKey.menuBarHideIconWithMetrics) private var hideIconWithMetrics = false
    @AppStorage(DefaultsKey.monitorInterval) private var interval = 2
    @AppStorage(DefaultsKey.temperatureUnit) private var temperatureUnit = TemperatureUnit.celsius.rawValue
    @AppStorage(DefaultsKey.monitorMemoryMetric) private var memoryMetric = "used"
    @AppStorage(DefaultsKey.panelShowFanControl) private var showFanControl = true

    @AppStorage(DefaultsKey.monitorGraphCPU) private var graphCPU = true
    @AppStorage(DefaultsKey.monitorGraphGPU) private var graphGPU = true
    @AppStorage(DefaultsKey.monitorGraphMemory) private var graphMemory = true
    @AppStorage(DefaultsKey.monitorGraphNetwork) private var graphNetwork = true
    @AppStorage(DefaultsKey.monitorGraphDisk) private var graphDisk = true
    @AppStorage(DefaultsKey.monitorGraphPower) private var graphPower = true
    @AppStorage(DefaultsKey.monitorGraphBattery) private var graphBattery = true

    var body: some View {
        NexSettingsPage(title: SettingsPageSubtitles.title(.monitor), subtitle: SettingsPageSubtitles.pageSubtitle(.monitor)) {
            NexSettingsGroup(l10n.s.monitorMenuBarSection) {
                let appearanceStrings = FeatureStrings.menuBarAppearance(l10n.language)
                let appearance = MenuBarMetricAppearance(
                    rawValue: Defaults.sanitizedMenuBarMetricAppearance(metricAppearance)
                ) ?? .values
                MenuBarMetricsPreview()
                    .padding(.vertical, 4)
                NexSettingsRow(appearanceStrings.label, icon: "app", subtitle: appearanceStrings.caption) {
                    Picker("", selection: $metricAppearance) {
                        Text(appearanceStrings.values).tag("values")
                        Text(appearanceStrings.bars).tag("bars")
                    }
                        .labelsHidden()
                    .pickerStyle(.segmented)
                }
                if appearance == .bars {
                    MenuBarUsageBarSettings(strings: appearanceStrings)
                } else {
                    NexToggleRow(title: l10n.s.monitorCombineTemperatures, icon: "thermometer.medium", subtitle: l10n.s.monitorCombineTemperaturesCaption, isOn: $combineTemperatures)
                }
                NexSettingsRow(l10n.s.menuBarSpacingLabel, icon: "filemenu.and.selection") {
                    Picker("", selection: $metricSpacing) {
                        Text(l10n.s.menuBarSpacingStandard).tag("standard")
                        Text(l10n.s.menuBarSpacingCompact).tag("compact")
                    }
                        .labelsHidden()
                    .pickerStyle(.segmented)
                }
                NexSettingsRow(brandIconStrings.menuBarIconLabel, icon: "filemenu.and.selection") {
                    Picker("", selection: $menuBarIconStyle) {
                        ForEach(BlackHoleGlyph.idleStyles, id: \.self) { style in
                            HStack(spacing: 6) {
                                if let preview = BlackHoleGlyph.preview(style: style) {
                                    Image(nsImage: preview)
                                }
                                Text(menuBarIconName(style))
                            }
                            .tag(style)
                        }
                    }
                        .labelsHidden()
                        .frame(width: 200)
                }
                NexToggleRow(title: brandIconStrings.tintToggle, icon: "app.badge", isOn: $menuBarIconTinted)
                NexToggleRow(title: l10n.s.menuBarHideIconToggle, icon: "filemenu.and.selection", subtitle: l10n.s.menuBarHideIconCaption, isOn: $hideIconWithMetrics)
                NexToggleRow(title: l10n.s.monitorSeparateMenuBarMetrics, icon: "filemenu.and.selection", isOn: $separateMetrics)
                if appearance.allowsCombinedTemperatures {
                    NexSettingsNote(l10n.s.monitorSeparateMenuBarMetricsCaption)
                }
                MenuBarMetricOrderEditor()
                NexSettingsNote(l10n.s.monitorMenuBarCaption)
            }
            NexSettingsGroup {
                NexSettingsRow(l10n.s.monitorIntervalLabel, icon: "slider.horizontal.3") {
                    Picker("", selection: $interval) {
                        Text(l10n.s.monitorInterval1).tag(1)
                        Text(l10n.s.monitorInterval2).tag(2)
                        Text(l10n.s.monitorInterval5).tag(5)
                    }
                        .labelsHidden()
                        .frame(width: 200)
                }
                NexSettingsRow(l10n.s.temperatures, icon: "thermometer.medium") {
                    Picker("", selection: $temperatureUnit) {
                        Text("°C").tag(TemperatureUnit.celsius.rawValue)
                        Text("°F").tag(TemperatureUnit.fahrenheit.rawValue)
                    }
                        .labelsHidden()
                    .pickerStyle(.segmented)
                }
                if AppFeature.monitorMemory.isAvailable {
                    NexSettingsRow(l10n.s.monitorMemoryMetricLabel, icon: "memorychip") {
                        Picker("", selection: $memoryMetric) {
                            Text(l10n.s.memoryMetricUsed).tag("used")
                            Text(l10n.s.memoryMetricApp).tag("app")
                        }
                            .labelsHidden()
                        .pickerStyle(.segmented)
                    }
                }
            }
            monitorAlertsSection
            NexSettingsGroup(l10n.s.monitorPanelSection) {
                MonitorPanelConfig()
                NexSettingsNote(l10n.s.monitorPanelConfigHint)
            }
            if AppFeature.fanControl.isAvailable {
                let fanStrings = FeatureStrings.fanControl(l10n.language)
                NexSettingsGroup {
                    NexToggleRow(title: fanStrings.showInPanel, icon: "rectangle.on.rectangle", subtitle: fanStrings.settingsCaption, isOn: $showFanControl)
                    NexSettingsNote(l10n.s.betaFeatureWarning)
                } header: {
                    HStack(spacing: 6) {
                        Text(fanStrings.title)
                        Text(l10n.s.betaBadge)
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Theme.accent))
                    }
                }
                .settingsSectionAnchor(.fanControl)
            }
            NexSettingsGroup(l10n.s.monitorGraphsSection) {
                if AppFeature.monitorCPU.isAvailable {
                    NexToggleRow(title: l10n.s.monitorShowCPU, icon: "cpu", isOn: $graphCPU)
                }
                if AppFeature.monitorGPU.isAvailable {
                    NexToggleRow(title: l10n.s.monitorShowGPU, icon: "rectangle.connected.to.line.below", isOn: $graphGPU)
                }
                if AppFeature.monitorMemory.isAvailable {
                    NexToggleRow(title: l10n.s.monitorShowMemory, icon: "memorychip", isOn: $graphMemory)
                }
                if AppFeature.monitorNetwork.isAvailable {
                    NexToggleRow(title: l10n.s.monitorShowNetwork, icon: "network", isOn: $graphNetwork)
                }
                if AppFeature.monitorDisk.isAvailable {
                    NexToggleRow(title: l10n.s.diskSection, icon: "internaldrive", isOn: $graphDisk)
                }
                if AppFeature.monitorPower.isAvailable {
                    NexToggleRow(title: l10n.s.monitorShowPowerLabel, icon: "bolt", isOn: $graphPower)
                    if PowerSampler.hasInternalBattery {
                        NexToggleRow(title: l10n.s.batteryLabel, icon: "battery.75percent", isOn: $graphBattery)
                    }
                }
                NexSettingsNote(l10n.s.monitorGraphsCaption)
            }
        }
        .onAppear {
            interval = Defaults.sanitizedMonitorInterval(interval)
            metricAppearance = Defaults.sanitizedMenuBarMetricAppearance(metricAppearance)
            if TemperatureUnit(rawValue: temperatureUnit) == nil {
                temperatureUnit = TemperatureUnit.celsius.rawValue
            }
            memoryMetric = Defaults.sanitizedMonitorMemoryMetric(memoryMetric)
        }
    }

    private var monitorAlertsSection: some View {
        let text = FeatureStrings.monitorAlerts(l10n.language)
        return Section(text.section) {
            MonitorAlertsControls(compact: false)
        }
    }
}

private struct MenuBarUsageBarSettings: View {
    let strings: MenuBarAppearanceStrings

    @AppStorage(DefaultsKey.menuBarUsageBarNormalColor) private var normalColor = MenuBarUsageBarSupport.defaultNormalColor
    @AppStorage(DefaultsKey.menuBarUsageBarElevatedColor) private var elevatedColor = MenuBarUsageBarSupport.defaultElevatedColor
    @AppStorage(DefaultsKey.menuBarUsageBarCriticalColor) private var criticalColor = MenuBarUsageBarSupport.defaultCriticalColor
    @AppStorage(DefaultsKey.menuBarUsageBarMediumThreshold) private var mediumThreshold = MenuBarUsageBarSupport.defaultMediumThreshold
    @AppStorage(DefaultsKey.menuBarUsageBarHighThreshold) private var highThreshold = MenuBarUsageBarSupport.defaultHighThreshold

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(strings.customize)
                .font(.subheadline.weight(.semibold))

            ColorPicker(strings.normalColor,
                        selection: colorBinding($normalColor,
                                                fallback: MenuBarUsageBarSupport.defaultNormalColor),
                        supportsOpacity: false)
            ColorPicker(strings.mediumColor,
                        selection: colorBinding($elevatedColor,
                                                fallback: MenuBarUsageBarSupport.defaultElevatedColor),
                        supportsOpacity: false)
            ColorPicker(strings.highColor,
                        selection: colorBinding($criticalColor,
                                                fallback: MenuBarUsageBarSupport.defaultCriticalColor),
                        supportsOpacity: false)

            Divider()

            Stepper(value: mediumBinding, in: 1...99) {
                HStack {
                    Text(strings.mediumFrom)
                    Spacer()
                    Text("\(mediumThreshold)%")
                        .monospacedDigit()
                }
            }
            Stepper(value: highBinding, in: 2...100) {
                HStack {
                    Text(strings.highFrom)
                    Spacer()
                    Text("\(highThreshold)%")
                        .monospacedDigit()
                }
            }
        }
        .padding(.leading, 12)
        .onAppear(perform: sanitize)
    }

    private var mediumBinding: Binding<Int> {
        Binding(get: { mediumThreshold },
                set: { mediumThreshold = min(max(1, $0), max(1, highThreshold - 1)) })
    }

    private var highBinding: Binding<Int> {
        Binding(get: { highThreshold },
                set: { highThreshold = min(100, max(mediumThreshold + 1, $0)) })
    }

    private func colorBinding(_ storage: Binding<String>, fallback: String) -> Binding<Color> {
        Binding {
            let rgb = MenuBarUsageBarSupport.rgb(for: storage.wrappedValue, fallback: fallback)
            return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
        } set: { color in
            guard let converted = NSColor(color).usingColorSpace(.sRGB) else { return }
            storage.wrappedValue = MenuBarUsageBarSupport.hex(red: Double(converted.redComponent),
                                                              green: Double(converted.greenComponent),
                                                              blue: Double(converted.blueComponent))
        }
    }

    private func sanitize() {
        normalColor = MenuBarUsageBarSupport.sanitizedColorHex(normalColor,
                                                               fallback: MenuBarUsageBarSupport.defaultNormalColor)
        elevatedColor = MenuBarUsageBarSupport.sanitizedColorHex(elevatedColor,
                                                                 fallback: MenuBarUsageBarSupport.defaultElevatedColor)
        criticalColor = MenuBarUsageBarSupport.sanitizedColorHex(criticalColor,
                                                                 fallback: MenuBarUsageBarSupport.defaultCriticalColor)
        let thresholds = MenuBarUsageBarSupport.thresholds(medium: mediumThreshold,
                                                           high: highThreshold)
        mediumThreshold = thresholds.medium
        highThreshold = thresholds.high
    }
}

/// Drag-to-reorder and show/hide list for the menu bar metrics. The order stays
/// independent from which metrics are visible, so toggles do not reshuffle it.
private struct MenuBarMetricOrderEditor: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @AppStorage(DefaultsKey.menuBarMetricOrder) private var metricOrder = ""
    @State private var order: [MenuBarMetric] = MenuBarMetric.order(in: .standard)
    @State private var dragging: MenuBarMetric?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(visibleOrder) { metric in
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "line.3.horizontal")
                                .font(.system(size: 12))
                                .foregroundStyle(.tertiary)
                            Image(systemName: metric.symbolName)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .frame(width: 18)
                            Text(metric.title(l10n.s))
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .opacity(dragging == metric ? 0.45 : 1)
                        .onDrag {
                            dragging = metric
                            return NSItemProvider(object: metric.rawValue as NSString)
                        }
                        .onDrop(of: [UTType.text],
                                delegate: MenuBarMetricOrderDropDelegate(target: metric,
                                                                         order: $order,
                                                                         dragging: $dragging))

                        MenuBarMetricVisibilityToggle(metric: metric)
                    }
                    .frame(height: 32)

                    if metric == .memory {
                        MemoryMenuBarOrderOption()
                    }

                    if metric == .network {
                        NetworkMenuBarOrderOption()
                    }

                    if metric != visibleOrder.last {
                        Divider()
                    }
                }
            }
        }
        .padding(.vertical, 2)
        .onAppear { order = MenuBarMetric.order(in: .standard) }
        .onChange(of: metricOrder) { _, _ in order = MenuBarMetric.order(in: .standard) }
    }

    /// Metrics whose family left the hub keep their saved slot but stay out
    /// of the editor until they return.
    private var visibleOrder: [MenuBarMetric] {
        order.filter { $0.feature.isAvailable && $0.isAvailableOnCurrentHardware }
    }
}

// Contributed in this change: the memory pressure-dot option lives under the
// Memory row, matching the Network row's inline option.
/// Inline per-metric option row: caption on the left, a switch on the right,
/// indented under its metric. The switch is a hand-rolled capsule Button on
/// purpose: a native Toggle inside the reorderable metric list never receives
/// the click (the row's drag handling swallows it), while a plain Button does.
private struct MetricRowOptionToggle: View {
    let label: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            Button {
                isOn.toggle()
            } label: {
                ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(isOn ? Theme.accent : Color.secondary.opacity(0.28))
                        .frame(width: 28, height: 16)
                    Circle()
                        .fill(Color.white)
                        .frame(width: 12, height: 12)
                        .padding(2)
                }
                .frame(width: 30, height: 20)
                .contentShape(Rectangle())
            }
            .buttonStyle(.nexPress)
            .help(label)
            .accessibilityLabel(label)
            .accessibilityValue(isOn ? "1" : "0")
        }
        .padding(.leading, 58)
        .padding(.trailing, 4)
        .padding(.bottom, 7)
    }
}

private struct MemoryMenuBarOrderOption: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.menuBarMemory) private var menuBarMemory = false
    @AppStorage(DefaultsKey.menuBarMemoryStyle) private var memoryStyle = "percent"

    var body: some View {
        if menuBarMemory {
            MetricRowOptionToggle(label: l10n.s.monitorMemoryPressureDot,
                                  isOn: Binding(
                                      get: { Defaults.sanitizedMenuBarMemoryStyle(memoryStyle) != "percent" },
                                      set: { memoryStyle = $0 ? "both" : "percent" }))
                .onAppear {
                    memoryStyle = Defaults.sanitizedMenuBarMemoryStyle(memoryStyle)
                }
        }
    }
}

private struct NetworkMenuBarOrderOption: View {
    @ObservedObject private var l10n = L10n.shared
    @AppStorage(DefaultsKey.menuBarNetwork) private var menuBarNetwork = false
    @AppStorage(DefaultsKey.menuBarNetworkUploadFirst) private var uploadFirst = false

    var body: some View {
        if menuBarNetwork {
            MetricRowOptionToggle(label: l10n.s.monitorNetworkUploadFirst, isOn: $uploadFirst)
        }
    }
}

private struct MenuBarMetricVisibilityToggle: View {
    @ObservedObject private var l10n = L10n.shared
    let metric: MenuBarMetric
    @AppStorage private var shown: Bool

    init(metric: MenuBarMetric) {
        self.metric = metric
        _shown = AppStorage(wrappedValue: false, metric.defaultsKey)
    }

    var body: some View {
        Button {
            shown.toggle()
        } label: {
            Image(systemName: shown ? "eye.fill" : "eye.slash.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(shown ? Theme.accent : Color.secondary)
                .frame(width: 30, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.nexPress)
        .help(shown ? l10n.s.panelHideItem : l10n.s.panelShowItem)
        .accessibilityLabel(shown ? l10n.s.panelHideItem : l10n.s.panelShowItem)
        .accessibilityValue(metric.title(l10n.s))
    }
}

private struct MenuBarMetricOrderDropDelegate: DropDelegate {
    let target: MenuBarMetric
    @Binding var order: [MenuBarMetric]
    @Binding var dragging: MenuBarMetric?

    func dropEntered(info: DropInfo) {
        guard let dragging,
              dragging != target,
              let from = order.firstIndex(of: dragging),
              let to = order.firstIndex(of: target) else { return }

        withAnimation(.easeInOut(duration: 0.12)) {
            order.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
        MenuBarMetric.setOrder(order)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        MenuBarMetric.setOrder(order)
        return true
    }
}

/// Drag-to-reorder and show/hide list for the panel's major sections. Writes the
/// order to `PanelLayout` and each section's visibility to its own key, both of
/// which the live panel observes. A bounded, non-scrolling list so it sits inside
/// the grouped Form without its own scroll area.
/// Lives on the General page (the panel hosts more than monitoring); also
/// consulted by the Monitor page for the Fan Control toggle placement.
struct PanelOrderEditor: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var features = FeatureRuntime.shared
    @AppStorage(DefaultsKey.panelShowFanControl) private var showFanControl = true
    @State private var order: [PanelSectionID] = PanelLayout.order
    @State private var dragging: PanelSectionID?
    /// Bumped whenever a section is shown/hidden so the dimmed titles and the
    /// "can't hide the last one" guard recompute.
    @State private var visibilityChanges = 0

    var body: some View {
        VStack(spacing: 0) {
            ForEach(editableOrder) { id in
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        HStack(spacing: 8) {
                            Image(systemName: "line.3.horizontal")
                                .font(.system(size: 12))
                                .foregroundStyle(.tertiary)
                            Text(id.title(l10n.s))
                                .foregroundStyle(isShown(id) ? .primary : .secondary)
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .opacity(dragging == id ? 0.45 : 1)
                        .onDrag {
                            dragging = id
                            return NSItemProvider(object: id.rawValue as NSString)
                        }
                        .onDrop(of: [UTType.text],
                                delegate: PanelOrderDropDelegate(target: id,
                                                                 order: $order,
                                                                 dragging: $dragging))

                        // Fan Control is governed by its own toggle on Monitor, so
                        // it has no separate show/hide here.
                        if id != .fanControl {
                            SectionVisibilityEye(id: id,
                                                 canHide: visibleCount > 1,
                                                 onChange: { visibilityChanges += 1 })
                        }
                    }
                    .frame(height: 32)

                    if id != editableOrder.last {
                        Divider()
                    }
                }
            }
        }
        .padding(.vertical, 2)
        .onAppear { order = PanelLayout.order }
        .onChange(of: showFanControl) { _, _ in order = PanelLayout.order }
    }

    private var editableOrder: [PanelSectionID] {
        order.filter { ($0 != .fanControl || showFanControl) && $0.isAvailable }
    }

    private func isShown(_ id: PanelSectionID) -> Bool {
        _ = visibilityChanges
        return PanelLayout.isShown(id)
    }

    /// How many sections are currently visible in the panel, so the last one
    /// can't be hidden (which would leave an empty panel).
    private var visibleCount: Int {
        _ = visibilityChanges
        return editableOrder.reduce(0) { $0 + (PanelLayout.isShown($1) ? 1 : 0) }
    }
}

/// An eye button that shows/hides one panel section, backed by that section's
/// own visibility key so the live panel updates immediately.
private struct SectionVisibilityEye: View {
    @ObservedObject private var l10n = L10n.shared
    let id: PanelSectionID
    let canHide: Bool
    let onChange: () -> Void
    @AppStorage private var shown: Bool

    init(id: PanelSectionID, canHide: Bool, onChange: @escaping () -> Void) {
        self.id = id
        self.canHide = canHide
        self.onChange = onChange
        _shown = AppStorage(wrappedValue: id.shownByDefault, id.visibilityKey)
    }

    var body: some View {
        Button {
            shown.toggle()
            onChange()
        } label: {
            Image(systemName: shown ? "eye.fill" : "eye.slash.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(shown ? Theme.accent : Color.secondary)
                .frame(width: 30, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.nexPress)
        // Keep at least one section visible.
        .disabled(shown && !canHide)
        .help(shown ? l10n.s.panelHideItem : l10n.s.panelShowItem)
    }
}

private struct PanelOrderDropDelegate: DropDelegate {
    let target: PanelSectionID
    @Binding var order: [PanelSectionID]
    @Binding var dragging: PanelSectionID?

    func dropEntered(info: DropInfo) {
        guard let dragging,
              dragging != target,
              let from = order.firstIndex(of: dragging),
              let to = order.firstIndex(of: target) else { return }

        withAnimation(.easeInOut(duration: 0.12)) {
            order.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        }
        PanelLayout.setOrder(order)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        dragging = nil
        PanelLayout.setOrder(order)
        return true
    }
}
