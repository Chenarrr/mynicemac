import AppKit
import SwiftUI

/// Key remapping: every connected keyboard drawn as it is, a click on a key
/// to say what it sends, the rules readable on the picture.
struct KeyRemapSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = KeyRemapService.shared
    @AppStorage(DefaultsKey.keyRemapEnabled) private var enabled = false
    @AppStorage(DefaultsKey.keyRemapRules) private var storedRules = ""
    @AppStorage(DefaultsKey.keyRemapLayouts) private var storedLayouts = ""

    /// The key being edited, per keyboard, so switching sections keeps each
    /// one's selection.
    @State private var selection: [String: UInt64] = [:]
    @State private var collapsed: Set<String> = []
    @State private var pressedUsage: UInt64?
    @State private var pressedDevice: String?
    @State private var lastKey: String?
    @State private var keyMonitor: Any?
    @State private var pressedReset: DispatchWorkItem?

    private var strings: KeyRemapStrings { FeatureStrings.keyRemap(l10n.language) }
    private var rules: [KeyRemapRule] { KeyRemapSupport.decodeRules(storedRules) }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 10) {
                    BrandMark(width: 22, tint: .primary)
                    Text(strings.pageTitle)
                        .font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Toggle("", isOn: $enabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .onChange(of: enabled) { _, _ in
                            KeyRemapService.shared.syncWithPreferences()
                        }
                }
                caption(strings.enableCaption)
                if let failure = service.failure {
                    Text(failure == .foreignMapping ? strings.foreignFailure : strings.systemFailure)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            if enabled {
                if service.devices.isEmpty {
                    Section { caption(strings.noDevices) }
                }
                ForEach(service.devices) { device in
                    keyboardSection(device)
                }
                Section(strings.testTitle) {
                    caption(strings.testCaption)
                    Text(lastKey ?? strings.testIdle)
                        .font(.system(size: 15, weight: .semibold, design: .monospaced))
                        .foregroundStyle(lastKey == nil ? .secondary : .primary)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            KeyRemapService.shared.refreshDevices()
            startTester()
        }
        .onDisappear { stopTester() }
    }

    // MARK: - One keyboard

    @ViewBuilder
    private func keyboardSection(_ device: KeyRemapDevice) -> some View {
        let deviceRules = KeyRemapSupport.rules(rules, forDevice: device.id)
        let form = KeyRemapLayout.form(for: device)
        let isCollapsed = collapsed.contains(device.id)
        Section {
            DisclosureHeaderRow(isExpanded: expandedBinding(device.id)) {
                Image(systemName: device.isBuiltIn ? "laptopcomputer" : "keyboard")
                    .foregroundStyle(.secondary)
                Text(device.name)
                    .font(.system(size: 13, weight: .semibold))
                if device.isBuiltIn {
                    Text(strings.builtInBadge)
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(String(format: strings.rulesCountFormat, deviceRules.count))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !isCollapsed {
                Picker(strings.layoutLabel, selection: layoutBinding(device)) {
                    ForEach(KeyRemapLayoutForm.allCases) { form in
                        Text(form.displayName).tag(form)
                    }
                }
                KeyRemapKeyboardCanvas(
                    form: form,
                    rules: deviceRules,
                    selected: selection[device.id],
                    pressed: pressedDevice == device.id ? pressedUsage : nil,
                    disabledOption: strings.disabledOption,
                    resetLabel: strings.resetKey,
                    notRemappableLabel: strings.keyNotRemappable,
                    onSelect: { usage in select(usage, on: device.id) },
                    onClear: { usage in clear(usage, on: device.id) }
                )
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                if let selected = selection[device.id] {
                    editor(for: selected, device: device, rules: deviceRules)
                } else {
                    caption(strings.selectKeyHint)
                }
            }
        }
    }

    /// "Caps Lock sends -> [picker]": the one row that changes a rule.
    private func editor(for usage: UInt64, device: KeyRemapDevice, rules: [KeyRemapRule]) -> some View {
        let current = rules.first { $0.source == usage }?.destination
        return HStack(spacing: 10) {
            Text(KeyRemapSupport.keyName(usage) ?? "?")
                .font(.system(size: 13, weight: .semibold))
            Text(strings.sendsLabel)
                .foregroundStyle(.secondary)
            Picker("", selection: destinationBinding(usage: usage, device: device.id, current: current)) {
                Text(strings.unchangedOption).tag(UInt64?.none)
                Text(strings.disabledOption).tag(UInt64?.some(KeyRemapSupport.disabledUsage))
                Divider()
                ForEach(KeyRemapSupport.keys) { key in
                    if key.usage != usage {
                        Text(key.name).tag(UInt64?.some(key.usage))
                    }
                }
            }
            .labelsHidden()
            .frame(maxWidth: 220)
            if current != nil {
                Button(strings.resetKey) { clear(usage, on: device.id) }
                    .buttonStyle(.borderless)
            }
        }
    }

    // MARK: - Bindings and edits

    private func expandedBinding(_ deviceID: String) -> Binding<Bool> {
        Binding(
            get: { !collapsed.contains(deviceID) },
            set: { expanded in
                if expanded { collapsed.remove(deviceID) } else { collapsed.insert(deviceID) }
            }
        )
    }

    private func layoutBinding(_ device: KeyRemapDevice) -> Binding<KeyRemapLayoutForm> {
        Binding(
            get: { KeyRemapLayout.form(for: device) },
            set: { form in
                KeyRemapLayout.store(form, deviceID: device.id)
                // The picture changed; a key that is no longer on it should
                // not stay selected.
                if let selected = selection[device.id],
                   !KeyRemapLayout.keys(for: form).contains(where: { $0.usage == selected }) {
                    selection[device.id] = nil
                }
            }
        )
    }

    private func destinationBinding(usage: UInt64, device: String, current: UInt64?) -> Binding<UInt64?> {
        Binding(
            get: { current },
            set: { destination in
                guard let destination else {
                    clear(usage, on: device)
                    return
                }
                var updated = rules.filter { !($0.deviceID == device && $0.source == usage) }
                updated.append(KeyRemapRule(deviceID: device, source: usage, destination: destination))
                KeyRemapService.shared.setRules(updated)
            }
        )
    }

    private func select(_ usage: UInt64, on device: String) {
        selection[device] = selection[device] == usage ? nil : usage
    }

    private func clear(_ usage: UInt64, on device: String) {
        KeyRemapService.shared.setRules(rules.filter { !($0.deviceID == device && $0.source == usage) })
    }

    // MARK: - Tester

    /// Only this window's own key events, so the tester needs no permission
    /// and stops the moment the page closes. A press names the key below and
    /// lights it on every picture that has it.
    private func startTester() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            let code = Int64(event.keyCode)
            if event.type == .keyDown {
                lastKey = KeyboardDebounceKeyCatalog.label(for: code)
            }
            if let usage = KeyRemapLayout.usage(forKeyCode: code) {
                light(usage)
            }
            return event
        }
    }

    private func light(_ usage: UInt64) {
        pressedReset?.cancel()
        pressedUsage = usage
        pressedDevice = nil
        let reset = DispatchWorkItem { pressedUsage = nil }
        pressedReset = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: reset)
    }

    private func stopTester() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        pressedReset?.cancel()
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

extension KeyRemapLayoutForm {
    /// Names of physical shapes, the way keyboard makers write them; the same
    /// in every language.
    var displayName: String {
        switch self {
        case .macBook: "MacBook"
        case .ansi60: "ANSI 60%"
        case .ansi65: "ANSI 65%"
        case .ansi75: "ANSI 75%"
        case .ansiTKL: "ANSI TKL"
        case .ansiFull: "ANSI full size"
        case .iso60: "ISO 60%"
        case .iso65: "ISO 65%"
        case .iso75: "ISO 75%"
        case .isoTKL: "ISO TKL"
        case .isoFull: "ISO full size"
        }
    }
}
