import SwiftUI

/// Battery Care at a glance: the charge and what the charger
/// is doing on top, one big limit slider, then the modes as tiles.
struct BatteryCareView: View {
    @ObservedObject private var care = BatteryCareService.shared
    @ObservedObject private var appearance = AppAppearanceController.shared
    @AppStorage(DefaultsKey.batteryCareEnabled) private var enabled = false
    @AppStorage(DefaultsKey.batteryCareLimit) private var limit = 80
    @AppStorage(DefaultsKey.batteryCareSailing) private var sailing = 5
    @AppStorage(DefaultsKey.batteryCareDischarge) private var discharge = false
    @AppStorage(DefaultsKey.batteryCareTopUp) private var topUp = false
    @AppStorage(DefaultsKey.batteryCareHeatProtection) private var heatProtection = true
    @AppStorage(DefaultsKey.batteryCareHeatLimit) private var heatLimit = 35.0
    @State private var installing = false
    @AppStorage(DefaultsKey.batteryCareLED) private var led = "system"
    @AppStorage(DefaultsKey.batteryCareStopWhenSleeping) private var stopWhenSleeping = false
    @AppStorage(DefaultsKey.batteryCareMenuBar) private var menuBar = false
    @AppStorage(DefaultsKey.batteryCareHistory) private var historyRaw = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if !care.isInstalled || care.needsSetupUpdate {
                setup
            }
            limitCard
            modes
            calibrationCard
            moreOptions
            details
            history
        }
        .animation(appearance.motion.spring, value: care.reading)
        .animation(appearance.motion.spring, value: care.isInstalled)
        .onChange(of: enabled) { _, _ in care.evaluate() }
        .onChange(of: limit) { _, _ in care.evaluate() }
        .onChange(of: sailing) { _, _ in care.evaluate() }
        .onChange(of: discharge) { _, _ in care.evaluate() }
        .onChange(of: topUp) { _, _ in care.evaluate() }
        .onChange(of: heatProtection) { _, _ in care.evaluate() }
        .onAppear { care.syncWithPreferences() }
    }

    private var percent: Int { care.reading?.percent ?? 0 }

    private var header: some View {
        HStack(spacing: 16) {
            BatteryGlyph(percent: percent, limit: enabled ? limit : 100,
                         charging: care.reading?.isCharging ?? false)
                .frame(width: 74, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(percent)%")
                    .font(.nex(size: 30, weight: .bold).monospacedDigit())
                    .contentTransition(.numericText())
                Text(care.stateLine)
                    .font(.nex(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
            }
            Spacer()
            Toggle("", isOn: $enabled)
                .labelsHidden()
                .toggleStyle(.nexSwitch)
                .disabled(!care.isInstalled)
        }
    }

    private var setup: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield.fill")
                .font(.nex(size: 20))
                .foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(care.needsSetupUpdate ? "Update setup" : "One-time setup").font(.nex(size: 13, weight: .semibold))
                Text(care.needsSetupUpdate
                     ? "Allow the new MagSafe light control. One password prompt."
                     : "Battery Care needs your password once to control the charger.")
                    .font(.nex(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(installing ? "Setting up…" : "Set Up") {
                installing = true
                care.install { _ in installing = false }
            }
            .buttonStyle(.borderedProminent)
            .disabled(installing)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: NexRadius.scaled(14), style: .continuous)
            .fill(Theme.accent.opacity(0.1)))
    }

    private var limitCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Charge limit").font(.nex(size: 13, weight: .semibold))
                Spacer()
                Text("\(limit)%")
                    .font(.nex(size: 13, weight: .bold).monospacedDigit())
                    .foregroundStyle(Theme.accent)
                    .contentTransition(.numericText())
            }
            Slider(value: Binding(get: { Double(limit) }, set: { limit = Int($0.rounded()) }), in: 20...100, step: 1)
            HStack(spacing: 6) {
                ForEach([60, 70, 80, 90, 100], id: \.self) { preset in
                    Button("\(preset)%") {
                        withAnimation(appearance.motion.spring) { limit = preset }
                    }
                    .buttonStyle(.bordered)
                    .tint(limit == preset ? Theme.accent : .gray)
                    .controlSize(.small)
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: NexRadius.scaled(14), style: .continuous)
            .fill(Color.primary.opacity(0.045)))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
    }

    private var modes: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ModeTile(title: "Discharge", detail: "Run on battery down to the limit",
                     symbol: "bolt.slash.fill", isOn: $discharge)
            ModeTile(title: "Top Up", detail: "Charge to 100% once, then back",
                     symbol: "arrow.up.to.line", isOn: $topUp)
            ModeTile(title: "Heat Protection", detail: "Pause charging above \(Int(heatLimit))°C",
                     symbol: "thermometer.sun.fill", isOn: $heatProtection)
            VStack(alignment: .leading, spacing: 6) {
                Label("Sailing", systemImage: "sailboat.fill")
                    .font(.nex(size: 12, weight: .semibold))
                Stepper("Start again \(sailing)% below", value: $sailing, in: 0...20)
                    .font(.nex(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: NexRadius.scaled(14), style: .continuous)
                .fill(Color.primary.opacity(0.045)))
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
    }

    private var calibrationCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.nex(size: 18, weight: .semibold))
                .foregroundStyle(Theme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("Calibration").font(.nex(size: 13, weight: .semibold))
                Text(care.calibration?.title
                     ?? "Full, down to 10%, full again, an hour at 100%. Keeps the percentage honest. Once a month.")
                    .font(.nex(size: 11))
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
            }
            Spacer()
            if care.calibration != nil {
                Button("Stop") { care.stopCalibration() }.buttonStyle(.bordered)
            } else {
                Button("Start") { care.startCalibration() }.buttonStyle(.bordered)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: NexRadius.scaled(14), style: .continuous)
            .fill(Color.primary.opacity(0.045)))
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
    }

    private var moreOptions: some View {
        VStack(spacing: 0) {
            optionRow("MagSafe light", "lightbulb", "Green at the limit, orange on the way") {
                Picker("", selection: $led) {
                    Text("System").tag("system")
                    Text("Show the limit").tag("limit")
                    Text("Off").tag("off")
                }
                .labelsHidden()
                .frame(width: 150)
                .onChange(of: led) { _, _ in care.evaluate() }
            }
            Divider().padding(.leading, 44)
            optionRow("Stop charging while asleep", "moon.zzz", "Plugged in overnight, the charge stays put") {
                Toggle("", isOn: $stopWhenSleeping).labelsHidden().toggleStyle(.nexSwitch)
            }
            Divider().padding(.leading, 44)
            optionRow("Menu bar icon", "menubar.rectangle", "The charge and the charger's state at a glance") {
                Toggle("", isOn: $menuBar).labelsHidden().toggleStyle(.nexSwitch)
                    .onChange(of: menuBar) { _, _ in BatteryCareStatusItem.shared.sync() }
            }
        }
        .background(RoundedRectangle(cornerRadius: NexRadius.scaled(14), style: .continuous)
            .fill(Color.primary.opacity(0.045)))
    }

    private func optionRow<Control: View>(_ title: String, _ symbol: String, _ detail: String,
                                          @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.nex(size: 14)).foregroundStyle(.secondary).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.nex(size: 13, weight: .medium))
                Text(detail).font(.nex(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            control()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var details: some View {
        HStack(spacing: 10) {
            detail("Health", care.reading?.health.map { "\($0)%" } ?? "–", "heart.fill")
            detail("Cycles", care.reading?.cycles.map(String.init) ?? "–", "arrow.triangle.2.circlepath")
            detail("Temperature", care.reading?.temperature.map { "\(Int($0.rounded()))°C" } ?? "–", "thermometer.medium")
            detail("Power", care.reading?.watts.map { "\(Int($0.rounded())) W" } ?? "–", "bolt.fill")
        }
    }

    /// The charge over the last week, with the limit as a faint line, so
    /// it shows how the limit is being kept.
    @ViewBuilder
    private var history: some View {
        let samples = BatteryHistory.decode(historyRaw)
        if samples.count >= 2 {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Last 7 days").font(.nex(size: 12, weight: .semibold))
                    Spacer()
                    Text("\(samples.map(\.percent).min() ?? 0)–\(samples.map(\.percent).max() ?? 0)%")
                        .font(.nex(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                ZStack(alignment: .top) {
                    Sparkline(values: samples.map { Double($0.percent) }, color: .primary, maxValue: 100, fillOpacity: 0.08)
                    if enabled {
                        GeometryReader { proxy in
                            Rectangle()
                                .fill(Color.primary.opacity(0.25))
                                .frame(height: 1)
                                .offset(y: proxy.size.height * (1 - CGFloat(limit) / 100))
                        }
                    }
                }
                .frame(height: 54)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: NexRadius.scaled(12), style: .continuous)
                .fill(Color.primary.opacity(0.045)))
        }
    }

    private func detail(_ title: String, _ value: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: symbol).font(.nex(size: 11)).foregroundStyle(.secondary)
            Text(value).font(.nex(size: 14, weight: .semibold).monospacedDigit())
                .contentTransition(.numericText())
            Text(title).font(.nex(size: 10)).foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: NexRadius.scaled(12), style: .continuous)
            .fill(Color.primary.opacity(0.045)))
    }
}

private struct ModeTile: View {
    let title: String
    let detail: String
    let symbol: String
    @Binding var isOn: Bool

    var body: some View {
        Button {
            withAnimation(AppAppearanceController.shared.motion.spring) { isOn.toggle() }
            NexHaptic.level()
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: symbol)
                    .font(.nex(size: 15, weight: .semibold))
                    .foregroundStyle(isOn ? .white : Theme.accent)
                    .symbolEffect(.bounce, value: isOn)
                Text(title).font(.nex(size: 12, weight: .semibold))
                    .foregroundStyle(isOn ? .white : .primary)
                Text(detail).font(.nex(size: 10))
                    .foregroundStyle(isOn ? .white.opacity(0.8) : .secondary)
                    .lineLimit(2)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 74, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: NexRadius.scaled(14), style: .continuous)
                .fill(isOn ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Color.primary.opacity(0.045))))
        }
        .buttonStyle(.nexPress)
    }
}

/// A battery outline whose fill follows the charge, with a tick at the limit.
private struct BatteryGlyph: View {
    let percent: Int
    let limit: Int
    let charging: Bool

    var body: some View {
        GeometryReader { geometry in
            let body = CGSize(width: geometry.size.width - 6, height: geometry.size.height)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: NexRadius.scaled(10), style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.35), lineWidth: 2)
                    .frame(width: body.width, height: body.height)
                RoundedRectangle(cornerRadius: NexRadius.scaled(6), style: .continuous)
                    .fill(fill)
                    .frame(width: max(4, (body.width - 8) * CGFloat(percent) / 100), height: body.height - 8)
                    .padding(.leading, 4)
                if limit < 100 {
                    Rectangle()
                        .fill(Color.primary.opacity(0.6))
                        .frame(width: 2, height: body.height - 4)
                        .offset(x: 4 + (body.width - 8) * CGFloat(limit) / 100)
                }
                if charging {
                    Image(systemName: "bolt.fill")
                        .font(.nex(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .shadow(radius: 2)
                        .frame(width: body.width)
                        .transition(.scale.combined(with: .opacity))
                }
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.primary.opacity(0.35))
                    .frame(width: 4, height: body.height * 0.4)
                    .offset(x: body.width + 1)
            }
        }
    }

    private var fill: Color {
        if percent <= 15 { return .red }
        if charging { return .green }
        return Theme.accent
    }
}
