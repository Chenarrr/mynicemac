import AppKit
import SwiftUI

/// Key remapping: every keyboard gets its own section, with the keys changed
/// on it, plus a tester that shows what actually arrives.
struct KeyRemapSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = KeyRemapService.shared
    @AppStorage(DefaultsKey.keyRemapEnabled) private var enabled = false
    @AppStorage(DefaultsKey.keyRemapRules) private var storedRules = ""

    @State private var draftDevice = ""
    @State private var draftSource = KeyRemapSupport.keys.first?.usage ?? 0
    @State private var draftDestination = KeyRemapSupport.disabledUsage
    @State private var lastKey: String?
    @State private var keyMonitor: Any?

    private var strings: KeyRemapStrings { FeatureStrings.keyRemap(l10n.language) }
    private var rules: [KeyRemapRule] { KeyRemapSupport.decodeRules(storedRules) }

    var body: some View {
        Form {
            Section(strings.pageTitle) {
                Toggle(strings.enable, isOn: $enabled)
                    .onChange(of: enabled) { _, _ in
                        KeyRemapService.shared.syncWithPreferences()
                    }
                caption(strings.enableCaption)
                if let failure = service.failure {
                    Text(failure == .foreignMapping ? strings.foreignFailure : strings.systemFailure)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            if enabled {
                Section(strings.addButton) {
                    if service.devices.isEmpty {
                        caption(strings.noDevices)
                    } else {
                        Picker(strings.deviceLabel, selection: $draftDevice) {
                            ForEach(service.devices) { device in
                                Text(device.name).tag(device.id)
                            }
                        }
                        keyPicker(strings.fromLabel, selection: $draftSource, includeDisabled: false)
                        keyPicker(strings.toLabel, selection: $draftDestination, includeDisabled: true)
                        Button(strings.addButton) { addDraft() }
                            .disabled(draftDevice.isEmpty || draftSource == draftDestination)
                    }
                }
                ForEach(service.devices) { device in
                    Section(device.name) {
                        let deviceRules = KeyRemapSupport.rules(rules, forDevice: device.id)
                        if deviceRules.isEmpty {
                            caption(strings.noRules)
                        } else {
                            ForEach(deviceRules, id: \.identity) { rule in
                                ruleRow(rule)
                            }
                        }
                    }
                }
                Section(strings.testTitle) {
                    caption(strings.testCaption)
                    Text(lastKey ?? strings.testIdle)
                        .font(.system(size: 15, weight: .semibold, design: .monospaced))
                        .foregroundStyle(lastKey == nil ? .secondary : .primary)
                }
            }
        }
        .onAppear {
            KeyRemapService.shared.refreshDevices()
            if draftDevice.isEmpty { draftDevice = service.devices.first?.id ?? "" }
            startTester()
        }
        .onDisappear { stopTester() }
        .onChange(of: service.devices) { _, devices in
            if !devices.contains(where: { $0.id == draftDevice }) {
                draftDevice = devices.first?.id ?? ""
            }
        }
    }

    /// Only this window's own key events, so the tester needs no permission
    /// and stops the moment the page closes.
    private func startTester() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            lastKey = KeyboardDebounceKeyCatalog.label(for: Int64(event.keyCode))
            return event
        }
    }

    private func stopTester() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private func keyPicker(_ label: String,
                           selection: Binding<UInt64>,
                           includeDisabled: Bool) -> some View {
        Picker(label, selection: selection) {
            if includeDisabled {
                Text(strings.disabledOption).tag(KeyRemapSupport.disabledUsage)
            }
            ForEach(KeyRemapSupport.keys) { key in
                Text(key.name).tag(key.usage)
            }
        }
    }

    private func ruleRow(_ rule: KeyRemapRule) -> some View {
        HStack {
            Text(ruleLabel(rule))
            Spacer()
            Button(strings.removeButton) { remove(rule) }
                .buttonStyle(.borderless)
        }
    }

    private func ruleLabel(_ rule: KeyRemapRule) -> String {
        let destination = rule.destination == KeyRemapSupport.disabledUsage
            ? strings.disabledOption
            : KeyRemapSupport.keyName(rule.destination) ?? "?"
        return "\(KeyRemapSupport.keyName(rule.source) ?? "?")  ->  \(destination)"
    }

    private func addDraft() {
        let rule = KeyRemapRule(deviceID: draftDevice,
                                source: draftSource,
                                destination: draftDestination)
        // A second rule for the same key replaces the first: one key, one
        // destination, which is all the mapping table allows anyway.
        var updated = rules.filter { $0.identity != rule.identity }
        updated.append(rule)
        KeyRemapService.shared.setRules(updated)
    }

    private func remove(_ rule: KeyRemapRule) {
        KeyRemapService.shared.setRules(rules.filter { $0.identity != rule.identity })
    }
}

extension KeyRemapRule {
    /// Stable identity of a rule: one destination per key per keyboard.
    var identity: String { "\(deviceID)|\(source)" }
}
