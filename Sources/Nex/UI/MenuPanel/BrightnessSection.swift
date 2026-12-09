
import SwiftUI

/// Panel section with one brightness slider per adjustable display. Values
/// refresh whenever the section appears, so changes made with the keyboard,
/// in System Settings or on the monitor itself are picked up.
struct BrightnessSection: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = BrightnessService.shared
    @ObservedObject private var resolutions = DisplayResolutionService.shared
    @ObservedObject private var sharp = DisplaySharpModeService.shared
    @ObservedObject private var adjustments = DisplayAdjustmentsService.shared
    @ObservedObject private var permissions = Permissions.shared
    @AppStorage(DefaultsKey.brightnessOSDEnabled) private var brightnessOSDEnabled = false
    @State private var hiDPINotice: String?
    var collapsible = true

    private var strings: BrightnessFeatureStrings { FeatureStrings.brightness(l10n.language) }

    var body: some View {
        PanelSection(.brightness, title: strings.pageTitle, collapsible: collapsible) {
            VStack(alignment: .leading, spacing: 10) {
                if service.displays.isEmpty {
                    Text(strings.noDisplays)
                        .font(.nex(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(service.displays) { display in
                        row(display)
                    }
                }
                if let failure = service.displayControlFailure {
                    Text(displayControlFailureText(failure, strings: strings))
                        .font(.nex(size: 11))
                        .foregroundStyle(.red)
                }
                DisplayArrangementView()
                if VirtualDisplayService.isSupported {
                    Divider()
                    VirtualDisplaysView()
                }
                if service.brightnessOSDSupported {
                    Divider()
                    Toggle(strings.osdToggle, isOn: $brightnessOSDEnabled)
                        .font(.nex(size: 11, weight: .medium))
                        .toggleStyle(.nexSwitch)
                        .controlSize(.mini)
                        .help(strings.osdCaption)
                        .onChange(of: brightnessOSDEnabled) { _, isOn in
                            if isOn { permissions.requestAccessibility() }
                            service.syncWithPreferences()
                        }
                }
                if AppFeature.extraBrightness.isAvailable {
                    Divider()
                    ExtraBrightnessPanelToggle()
                }
            }
            .panelCard()
            .onAppear {
                service.refresh()
                resolutions.refresh()
                DisplayArrangementService.shared.refresh()
            }
        }
    }

    private func row(_ display: BrightnessDisplay) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
                    .font(.nex(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                Text(display.name)
                    .font(.nex(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                if display.isActive, display.method != nil {
                    Text("\(Int((display.brightness * 100).rounded()))%")
                        .font(.nex(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                } else if !display.isActive {
                    Text(strings.displayOff)
                        .font(.nex(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                DisplayStreamButton(displayID: display.id, name: display.name)
                DisplayPowerButton(display: display, compact: true)
            }
            if display.isActive, display.method != nil {
                Slider(value: brightnessBinding(display), in: 0...1)
                    .controlSize(.small)
                    .disabled(service.isDisplayPending(display.id))
                    .accessibilityLabel(display.name)
            }
            if display.isActive {
                resolutionRow(display)
                DisplayColorProfilePicker(displayID: display.id)
                adjustmentsRow(display)
            }
            if display.isActive, service.supportsAutoBrightness(display.id) {
                Toggle("Adjust brightness automatically", isOn: Binding(
                    get: { service.autoBrightnessEnabled(display.id) },
                    set: { service.setAutoBrightness($0, for: display.id) }
                ))
                .toggleStyle(.nexSwitch)
                .controlSize(.mini)
                .font(.nex(size: 11))
                .help("The display follows the ambient light sensor, the way System Settings' own switch does.")
            }
            if display.isActive, service.supportsDDCControls(display.id) {
                ddcControls(display)
            }
        }
    }

    /// Resolution, as a slider over the sizes this display actually offers.
    /// The scaled sizes are the ones macOS calls "looks like"; the pixel
    /// count behind them is shown so a soft 1x mode is obvious.
    ///
    /// ponytail: English only, like the rest of what this fork adds.
    @ViewBuilder
    private func resolutionRow(_ display: BrightnessDisplay) -> some View {
        // A sharpened monitor offers its stand-in's sizes, all HiDPI.
        let sharpened = sharp.isSharp(display.id)
        let list = sharpened ? sharp.offers[display.id] ?? [] : resolutions.resolutions[display.id] ?? []
        if list.count > 1 {
            let current = sharpened ? sharp.sizes[display.id] : resolutions.current[display.id]
            let index = DisplayModesSupport.index(of: current, in: list)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.left.and.arrow.up.right")
                        .font(.nex(size: 10))
                        .foregroundStyle(.secondary)
                        .frame(width: 16)
                    Text("Resolution").font(.nex(size: 11))
                    Spacer()
                    Text(list.indices.contains(index) ? list[index].label : "—")
                        .font(.nex(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: Binding(
                    get: { Double(index) },
                    set: { newValue in
                        let target = Int(newValue.rounded())
                        guard list.indices.contains(target), target != index else { return }
                        if sharpened {
                            sharp.setSize(list[target], for: display.id)
                        } else {
                            resolutions.apply(list[target], to: display.id)
                        }
                    }
                ), in: 0...Double(list.count - 1), step: 1)
                .controlSize(.small)
                if list.indices.contains(index), !list[index].isHiDPI {
                    Text("Not HiDPI — text will look soft")
                        .font(.nex(size: 10))
                        .foregroundStyle(.orange)
                }
                hiDPIControls(display)
            }
        }
    }

    /// Reaching past the sizes macOS offers: every mode the display reports,
    /// and — on a monitor that hides its HiDPI sizes — the override that makes
    /// macOS offer them.
    ///
    /// ponytail: English only, like the rest of what this fork adds.
    @ViewBuilder
    private func hiDPIControls(_ display: BrightnessDisplay) -> some View {
        Toggle("Show every mode this display reports", isOn: Binding(
            get: { resolutions.showsEveryMode },
            set: { resolutions.showsEveryMode = $0 }
        ))
        .toggleStyle(.nexSwitch)
        .controlSize(.mini)
        .font(.nex(size: 10))
        .help("Includes the modes macOS marks unusable for the desktop. Some of them are sharp; some show nothing at all.")

        if resolutions.canForceHiDPI(display.id) {
            if resolutions.hasHiDPIOverride(display.id) {
                Text("HiDPI override in place — restart to use it.")
                    .font(.nex(size: 10))
                    .foregroundStyle(.secondary)
            } else {
                Button("Force HiDPI on this display…") {
                    resolutions.forceHiDPI(on: display.id, name: display.name) { written in
                        hiDPINotice = written
                            ? "Written. Restart the Mac for macOS to read it."
                            : "The override was not written."
                    }
                }
                .font(.nex(size: 10))
                .buttonStyle(.nexPress)
                .foregroundStyle(Theme.accent)
                .help("Writes a display override under /Library/Displays. Needs your password, and a restart.")
            }
            if let hiDPINotice {
                Text(hiDPINotice).font(.nex(size: 10)).foregroundStyle(.secondary)
            }
        }
    }

    /// Contrast, gamma and colour temperature, applied to the display's own
    /// gamma ramp. Works on every display, the built-in panel included, and
    /// needs no permission.
    ///
    /// ponytail: English only, like the rest of what this fork adds.
    @ViewBuilder
    private func adjustmentsRow(_ display: BrightnessDisplay) -> some View {
        let current = adjustments.adjustments(for: display.id)
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 6) {
                labelledSlider("Contrast",
                               value: adjustmentBinding(display, \.contrast),
                               range: 0.5...1.5,
                               format: { String(format: "%.2f", locale: .current, $0) })
                labelledSlider("Gamma",
                               value: adjustmentBinding(display, \.gamma),
                               range: 0.5...2.0,
                               format: { String(format: "%.2f", locale: .current, $0) })
                labelledSlider("Warmth",
                               value: adjustmentBinding(display, \.temperature),
                               range: 2700...9000,
                               format: { "\(Int($0))K" })
                if !current.isNeutral {
                    Button("Reset picture") { adjustments.reset(display.id) }
                        .font(.nex(size: 10))
                        .controlSize(.small)
                }
            }
            .padding(.top, 4)
        } label: {
            Text("Image adjustments").font(.nex(size: 11, weight: .medium))
        }
    }

    private func adjustmentBinding(_ display: BrightnessDisplay,
                                   _ keyPath: WritableKeyPath<DisplayAdjustments, Double>) -> Binding<Double> {
        Binding(
            get: { adjustments.adjustments(for: display.id)[keyPath: keyPath] },
            set: { newValue in
                var updated = adjustments.adjustments(for: display.id)
                updated[keyPath: keyPath] = newValue
                adjustments.set(updated, for: display.id)
            }
        )
    }

    /// Contrast, volume and input for monitors that speak DDC. A monitor
    /// answers these on the same channel as brightness, so anything with a
    /// working brightness slider takes them too.
    ///
    /// ponytail: English only, and the values are remembered rather than read
    /// back. Reading them costs a slow round trip per control on every panel
    /// open, and monitors that lie about one of them would show a wrong
    /// number anyway.
    @ViewBuilder
    private func ddcControls(_ display: BrightnessDisplay) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 6) {
                labelledSlider("Contrast",
                               value: ddcBinding(display, code: BrightnessSupport.contrastCode,
                                                 defaultValue: 50))
                labelledSlider("Volume",
                               value: ddcBinding(display, code: BrightnessSupport.audioVolumeCode,
                                                 defaultValue: 25))
                HStack(spacing: 6) {
                    Text("Input").font(.nex(size: 11))
                    Spacer()
                    ForEach(BrightnessSupport.InputSource.allCases, id: \.rawValue) { source in
                        Button(source.label) {
                            service.setDDCControl(BrightnessSupport.inputSourceCode,
                                                  value: source.rawValue,
                                                  for: display.id)
                        }
                        .buttonStyle(.nexPress)
                        .font(.nex(size: 10))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                        .help("Switch this monitor to \(source.label)")
                    }
                }
            }
            .padding(.top, 4)
        } label: {
            Text("Monitor controls").font(.nex(size: 11, weight: .medium))
        }
        .disclosureGroupStyle(.automatic)
    }

    private func labelledSlider(_ title: String,
                                value: Binding<Double>,
                                range: ClosedRange<Double> = 0...100,
                                format: @escaping (Double) -> String = { "\(Int($0.rounded()))" }) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.nex(size: 11)).frame(width: 56, alignment: .leading)
            Slider(value: value, in: range).controlSize(.small)
            Text(format(value.wrappedValue))
                .font(.nex(size: 10).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 38, alignment: .trailing)
        }
    }

    /// Remembers the last value per display and VCP code, so the slider comes
    /// back where it was left instead of jumping to a guess.
    private func ddcBinding(_ display: BrightnessDisplay,
                            code: UInt8,
                            defaultValue: Double) -> Binding<Double> {
        let key = "ddc.\(code).\(display.id)"
        return Binding(
            get: {
                UserDefaults.standard.object(forKey: key) as? Double ?? defaultValue
            },
            set: { newValue in
                UserDefaults.standard.set(newValue, forKey: key)
                service.setDDCControl(code, value: UInt16(newValue.rounded()), for: display.id)
            }
        )
    }

    private func brightnessBinding(_ display: BrightnessDisplay) -> Binding<Double> {
        Binding(get: { display.brightness },
                set: { service.setBrightness($0, for: display.id,
                                             showOSD: brightnessOSDEnabled) })
    }
}

private struct ExtraBrightnessPanelToggle: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = ExtraBrightnessService.shared
    @AppStorage(DefaultsKey.extraBrightnessEnabled) private var enabled = false

    var body: some View {
        Toggle(l10n.s.extraBrightnessName, isOn: $enabled)
            .font(.nex(size: 11, weight: .medium))
            .toggleStyle(.nexSwitch)
            .controlSize(.mini)
            .disabled(!service.supported && !enabled)
            .help(service.supported ? l10n.s.extraBrightnessCaption : l10n.s.extraBrightnessUnsupported)
            .onChange(of: enabled) { _, _ in service.syncWithPreferences() }
            .onAppear { service.syncWithPreferences() }
    }
}

/// Shared power affordance used by Settings and the menu bar panel. It stays
/// icon-only in the row, with a localized tooltip and accessibility label.
struct DisplayPowerButton: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = BrightnessService.shared
    let display: BrightnessDisplay
    var compact = false

    private var strings: BrightnessFeatureStrings { FeatureStrings.brightness(l10n.language) }
    private var pending: Bool { service.isDisplayPending(display.id) }
    private var enabled: Bool { service.canToggleDisplay(display) }

    private var label: String {
        if !service.displaySwitchingAvailable { return strings.switchUnavailable }
        if display.isActive, !enabled { return strings.lastDisplayCaption }
        return display.isActive ? strings.turnOffDisplay : strings.turnOnDisplay
    }

    var body: some View {
        Group {
            if pending {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: compact ? 16 : 20, height: 18)
                    .accessibilityLabel(label)
            } else {
                Button {
                    service.toggleDisplay(display)
                } label: {
                    Image(systemName: display.isActive ? "power" : "power.circle.fill")
                        .font(.nex(size: compact ? 10.5 : 12, weight: .semibold))
                        .foregroundStyle(display.isActive ? AnyShapeStyle(.secondary)
                                                         : AnyShapeStyle(.green))
                        .frame(width: compact ? 16 : 20, height: 18)
                }
                .buttonStyle(.nexPress)
                .disabled(!enabled)
                .help(label)
                .accessibilityLabel(label)
            }
        }
    }
}

func displayControlFailureText(_ failure: BrightnessService.DisplayControlFailure,
                               strings: BrightnessFeatureStrings) -> String {
    switch failure {
    case .unavailable: return strings.switchUnavailable
    case .lastActive: return strings.lastDisplayCaption
    case .failed: return strings.switchFailed
    }
}
