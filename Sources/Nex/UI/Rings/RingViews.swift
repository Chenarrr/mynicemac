import SwiftUI

/// One ring: a coloured arc around the gauge's symbol, its value under it.
/// The Edge Rail and the notch draw the same one.
struct RingView: View {
    let gauge: RingGauge
    var diameter: CGFloat = 36
    var thickness: CGFloat = 3.5
    var showsValue = true
    var highlighted = false
    @ObservedObject private var store = RingStore.shared

    var body: some View {
        let reading = store.readings[gauge]
        let tint = store.color(gauge)
        let fraction = reading?.fraction ?? 0
        let style = gauge.isShortcut ? .ring : store.style(gauge)
        VStack(spacing: diameter * 0.11) {
            ZStack {
                if gauge.isShortcut {
                    Circle().fill(tint.opacity(highlighted ? 0.35 : 0.2))
                    Circle().stroke(tint.opacity(0.6), lineWidth: thickness * 0.5)
                } else if style == .ring {
                    Circle().stroke(Color.primary.opacity(0.12), lineWidth: thickness)
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(tint, style: StrokeStyle(lineWidth: thickness, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                } else {
                    Circle().fill(Color.primary.opacity(highlighted ? 0.16 : 0.08))
                }
                if style == .value {
                    Text(reading?.shortText ?? "–")
                        .font(.nex(size: diameter * 0.3, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(tint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding(diameter * 0.1)
                        .contentTransition(.numericText())
                } else {
                    Image(systemName: gauge.symbol)
                        .font(.nex(size: diameter * 0.36, weight: .semibold))
                        .foregroundStyle(style == .icon ? tint : .primary)
                }
            }
            .frame(width: diameter, height: diameter)
            .scaleEffect(highlighted ? 1.08 : 1)
            if showsValue, !gauge.isShortcut, style != .value {
                Text(reading?.shortText ?? "–")
                    .font(.nex(size: diameter * 0.3, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.primary.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: highlighted)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(gauge.title) \(reading?.shortText ?? "")")
        .accessibilityAddTraits(.isButton)
    }
}

/// The detail card for one ring: headline, then label, value and bar rows.
struct RingCard: View {
    let gauge: RingGauge
    @ObservedObject private var store = RingStore.shared

    var body: some View {
        let reading = store.readings[gauge]
        let tint = store.color(gauge)
        VStack(alignment: .leading, spacing: 7) {
            Label(reading?.headline ?? gauge.title, systemImage: gauge.symbol)
                .font(.nex(size: 13, weight: .semibold))
            ForEach(Array((reading?.rows ?? []).enumerated()), id: \.offset) { _, row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(row.label).lineLimit(1)
                        Spacer(minLength: 12)
                        Text(row.value).foregroundStyle(.white.opacity(0.55))
                    }
                    .font(.nex(size: 11))
                    if let fraction = row.fraction {
                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.12))
                                Capsule().fill(tint)
                                    .frame(width: proxy.size.width * RingReading.clamp(fraction))
                            }
                        }
                        .frame(height: 4)
                    }
                }
            }
        }
        .foregroundStyle(.white)
    }
}

/// Settings: which rings a surface shows and in what order, with a live
/// look at them; click a ring for what it does, its look and its colour.
struct RingListEditor: View {
    let key: String
    let fallback: String
    var limit: Int?
    @AppStorage private var raw: String
    @AppStorage(DefaultsKey.ringColors) private var colorsRaw = ""
    @AppStorage(DefaultsKey.ringColorMode) private var colorMode = RingColorMode.mono.rawValue
    @AppStorage(DefaultsKey.ringPrefs) private var prefsRaw = ""
    @ObservedObject private var l10n = L10n.shared
    @State private var editing: ActionEdit?

    /// The action being picked in the sheet: which ring, which click.
    private struct ActionEdit: Identifiable {
        let gauge: RingGauge
        let alternate: Bool
        var item: RadialMenuItem
        var id: String { gauge.rawValue + (alternate ? ".alt" : "") }
    }

    init(key: String, fallback: String, limit: Int? = nil) {
        self.key = key
        self.fallback = fallback
        self.limit = limit
        _raw = AppStorage(wrappedValue: fallback, key)
    }

    /// Rings of features that are not installed stay out of the editor but
    /// keep their place at the end of the list, for when they return.
    private var chosen: Binding<[RingGauge]> {
        Binding {
            RingGauge.shown(raw, fallback: fallback)
        } set: { list in
            let resting = RingGauge.parse(raw, fallback: fallback).filter { !$0.isAvailable && !list.contains($0) }
            raw = RingGauge.serialize(list + resting)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            preview
            NexChipEditor(shown: chosen, all: RingGauge.allCases.filter(\.isAvailable), limit: limit,
                          title: \.title, symbol: \.symbol) { gauge in
                options(gauge)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .onAppear { RingStore.shared.setClient("settings.\(key)", gauges: Set(chosen.wrappedValue)) }
        .onDisappear { RingStore.shared.setClient("settings.\(key)", gauges: []) }
        .onChange(of: raw) { _, _ in
            RingStore.shared.setClient("settings.\(key)", gauges: Set(chosen.wrappedValue))
        }
        .sheet(item: $editing) { edit in
            RadialItemEditor(text: FeatureStrings.radialMenu(l10n.language), item: edit.item, isNew: false,
                             allowsSubmenu: false,
                             save: { item in update(edit.gauge) { pref in
                                 if edit.alternate { pref.altClick = item } else { pref.click = item }
                             } },
                             delete: nil)
        }
    }

    /// The rings as they look on screen, live.
    private var preview: some View {
        HStack(spacing: 10) {
            ForEach(chosen.wrappedValue) { gauge in
                RingView(gauge: gauge, diameter: 30)
            }
            if chosen.wrappedValue.isEmpty {
                Text("No rings yet; add one below")
                    .font(.nex(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(height: 44)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        // The rail's own material, so the preview looks like the real thing.
        .background(NexInk(shape: RoundedRectangle(cornerRadius: NexRadius.scaled(14), style: .continuous),
                           elevation: .flat,
                           look: NexInkLook(rawValue: UserDefaults.standard.string(forKey: DefaultsKey.edgeRailBackground)
                                            ?? "") ?? .app))
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private func options(_ gauge: RingGauge) -> some View {
        let pref = RingPrefs.decode(prefsRaw)[gauge] ?? RingPref()
        if !gauge.isShortcut {
            Picker("Look", selection: Binding(get: { pref.style ?? .ring },
                                              set: { style in update(gauge) { $0.style = style == .ring ? nil : style } })) {
                ForEach(RingStyle.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        }
        actionMenu("Click", gauge: gauge, item: pref.click, alternate: false)
        actionMenu("⌥-click", gauge: gauge, item: pref.altClick, alternate: true)
        if colorMode == RingColorMode.custom.rawValue {
            ColorPicker("Colour", selection: color(gauge), supportsOpacity: false)
        }
    }

    private func actionMenu(_ label: String, gauge: RingGauge, item: RadialMenuItem?, alternate: Bool) -> some View {
        LabeledContent(label) {
            Menu(item.map { $0.displayName(FeatureStrings.radialMenu(l10n.language)) }
                 ?? (alternate ? "Same as click" : "What it stands for")) {
                Button(alternate ? "Same as click" : "What it stands for") {
                    update(gauge) { if alternate { $0.altClick = nil } else { $0.click = nil } }
                }
                Divider()
                ForEach(NexCommand.allCases) { command in
                    Button {
                        let picked = RadialMenuItem(command: command)
                        update(gauge) { if alternate { $0.altClick = picked } else { $0.click = picked } }
                    } label: {
                        Label(command.title, systemImage: command.symbolName)
                    }
                }
                Divider()
                Button("App, file, link or shortcut…") {
                    editing = ActionEdit(gauge: gauge, alternate: alternate, item: item ?? RadialMenuItem(kind: .app))
                }
            }
            .fixedSize()
        }
    }

    private func update(_ gauge: RingGauge, _ change: (inout RingPref) -> Void) {
        var prefs = RingPrefs.decode(prefsRaw)
        var pref = prefs[gauge] ?? RingPref()
        change(&pref)
        prefs[gauge] = pref
        prefsRaw = RingPrefs.encode(prefs)
    }

    private func color(_ gauge: RingGauge) -> Binding<Color> {
        Binding {
            Color(hex: RingColors.hex(for: gauge, raw: colorsRaw))
        } set: { color in
            guard let hex = AppAppearanceController.hex(from: color), let value = UInt32(hex, radix: 16) else { return }
            var colors = RingColors.decode(colorsRaw)
            colors[gauge] = value
            colorsRaw = RingColors.encode(colors)
        }
    }
}
