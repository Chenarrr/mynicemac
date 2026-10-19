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
        VStack(spacing: diameter * 0.11) {
            ZStack {
                if gauge.isShortcut {
                    Circle().fill(tint.opacity(highlighted ? 0.35 : 0.2))
                    Circle().stroke(tint.opacity(0.6), lineWidth: thickness * 0.5)
                } else {
                    Circle().stroke(Color.white.opacity(0.12), lineWidth: thickness)
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(tint, style: StrokeStyle(lineWidth: thickness, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                Image(systemName: gauge.symbol)
                    .font(.system(size: diameter * 0.36, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: diameter, height: diameter)
            .scaleEffect(highlighted ? 1.08 : 1)
            if showsValue, !gauge.isShortcut {
                Text(reading?.shortText ?? "–")
                    .font(.system(size: diameter * 0.3, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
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

/// Settings: which rings a surface shows, in what order, in what colour.
/// The colours are shared, so a ring looks the same wherever it is.
struct RingListEditor: View {
    let key: String
    let fallback: String
    var limit: Int?
    @AppStorage private var raw: String
    @AppStorage(DefaultsKey.ringColors) private var colorsRaw = ""
    @AppStorage(DefaultsKey.ringColorMode) private var colorMode = RingColorMode.mono.rawValue

    init(key: String, fallback: String, limit: Int? = nil) {
        self.key = key
        self.fallback = fallback
        self.limit = limit
        _raw = AppStorage(wrappedValue: fallback, key)
    }

    private var chosen: [RingGauge] { RingGauge.parse(raw, fallback: fallback) }

    var body: some View {
        let chosen = chosen
        let rest = RingGauge.allCases.filter { !chosen.contains($0) }
        ForEach(chosen + rest) { gauge in
            let index = chosen.firstIndex(of: gauge)
            NexSettingsRow(gauge.title, icon: gauge.symbol,
                           subtitle: gauge.isShortcut ? "Opens its part of the menu panel" : nil) {
                HStack(spacing: 8) {
                    if let index {
                        Button { move(gauge, by: -1) } label: { Image(systemName: "chevron.up") }
                            .buttonStyle(.borderless).disabled(index == 0)
                        Button { move(gauge, by: 1) } label: { Image(systemName: "chevron.down") }
                            .buttonStyle(.borderless).disabled(index == chosen.count - 1)
                    }
                    if colorMode == RingColorMode.custom.rawValue {
                        ColorPicker("", selection: color(gauge), supportsOpacity: false)
                            .labelsHidden()
                            .frame(width: 34)
                    }
                    Toggle("", isOn: Binding(get: { index != nil }, set: { toggle(gauge, on: $0) }))
                        .labelsHidden()
                        .toggleStyle(.nexSwitch)
                        .disabled(index == nil && limit.map { chosen.count >= $0 } == true)
                }
            }
        }
    }

    private func toggle(_ gauge: RingGauge, on: Bool) {
        var list = chosen
        if on { list.append(gauge) } else { list.removeAll { $0 == gauge } }
        withAnimation(AppAppearanceController.shared.motion.spring) { raw = RingGauge.serialize(list) }
    }

    private func move(_ gauge: RingGauge, by offset: Int) {
        var list = chosen
        guard let index = list.firstIndex(of: gauge), list.indices.contains(index + offset) else { return }
        list.swapAt(index, index + offset)
        withAnimation(AppAppearanceController.shared.motion.spring) { raw = RingGauge.serialize(list) }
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
