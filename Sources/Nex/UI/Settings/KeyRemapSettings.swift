import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Key remapping: every connected keyboard drawn as it is, a click on a key
/// to say what it sends, the rules readable on the picture.
struct KeyRemapSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @ObservedObject private var service = KeyRemapService.shared
    @AppStorage(DefaultsKey.keyRemapEnabled) private var enabled = false
    @AppStorage(DefaultsKey.keyRemapRules) private var storedRules = ""
    @AppStorage(DefaultsKey.keyRemapLayouts) private var storedLayouts = ""
    @AppStorage(DefaultsKey.keyRemapBindings) private var storedBindings = ""

    /// The key being edited, per keyboard, so switching sections keeps each
    /// one's selection.
    @State private var selection: [String: UInt64] = [:]
    @State private var collapsed: Set<String> = []
    @State private var pressedUsage: UInt64?
    @State private var pressedDevice: String?
    @State private var lastKey: String?
    @State private var keyMonitor: Any?
    @State private var pressedReset: DispatchWorkItem?
    /// A kind picked for a layer before it has a value (an empty text field,
    /// no app chosen yet), per device, key and layer.
    @State private var pendingKinds: [String: OutputKind] = [:]

    private var strings: KeyRemapStrings { FeatureStrings.keyRemap(l10n.language) }
    private var actionStrings: KeyActionStrings { FeatureStrings.keyAction(l10n.language) }
    private var rules: [KeyRemapRule] { KeyRemapSupport.decodeRules(storedRules) }
    private var bindings: [KeyRemapBinding] { KeyActionSupport.decodeBindings(storedBindings) }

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
                        .toggleStyle(.nexSwitch)
                        .onChange(of: enabled) { _, _ in
                            KeyRemapService.shared.syncWithPreferences()
                        }
                }
                caption(strings.enableCaption)
                if service.actionsWaiting {
                    Text(actionStrings.needsAccessibility)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if service.overflowCount > 0 {
                    Text(actionStrings.overflowWarning)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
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
        let deviceBindings = bindings.filter { $0.deviceID == device.id }
        let changedCount = Set(deviceRules.map(\.source) + deviceBindings.map(\.source)).count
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
                Text(String(format: strings.rulesCountFormat, changedCount))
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
                    bindings: deviceBindings,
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
                    actionEditor(for: selected, device: device)
                } else {
                    caption(strings.selectKeyHint)
                }
                keyboardTools(device, form: form)
            }
        }
    }

    // MARK: - Editor

    /// The kinds a layer can be set to, in picker order.
    private enum OutputKind: String, CaseIterable, Identifiable {
        case unchanged, key, text, shortcut, open, run

        var id: String { rawValue }
    }

    /// One key's three layers: pressed on its own, with Shift, with Alt Gr.
    private func actionEditor(for usage: UInt64, device: KeyRemapDevice) -> some View {
        let isChanged = KeyRemapLayer.allCases.contains { output($0, usage: usage, device: device.id) != nil }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(KeyRemapSupport.keyName(usage) ?? "?")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if isChanged {
                    Button(strings.resetKey) { clear(usage, on: device.id) }
                        .buttonStyle(.borderless)
                }
            }
            ForEach(KeyRemapLayer.allCases) { layer in
                layerRow(layer, usage: usage, device: device.id)
            }
            caption(actionStrings.passwordNote)
        }
    }

    private func layerRow(_ layer: KeyRemapLayer, usage: UInt64, device: String) -> some View {
        let id = draftID(device, usage, layer)
        let current = output(layer, usage: usage, device: device)
        let kind = current.map(kind(of:)) ?? pendingKinds[id] ?? .unchanged
        return HStack(spacing: 8) {
            Text(layerTitle(layer))
                .foregroundStyle(.secondary)
                .frame(width: 92, alignment: .leading)
            Picker("", selection: Binding(
                get: { kind },
                set: { choose($0, layer: layer, usage: usage, device: device, current: current) }
            )) {
                ForEach(OutputKind.allCases) { option in
                    Text(kindTitle(option)).tag(option)
                }
            }
            .labelsHidden()
            .frame(width: 130)
            valueControl(kind, current: current, layer: layer, usage: usage, device: device)
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func valueControl(_ kind: OutputKind, current: KeyRemapOutput?,
                              layer: KeyRemapLayer, usage: UInt64, device: String) -> some View {
        switch kind {
        case .unchanged:
            EmptyView()
        case .key:
            let selected: UInt64? = if case .key(let key)? = current { key } else { nil }
            Picker("", selection: Binding(
                get: { selected },
                set: { key in set(key.map { .key($0) }, layer: layer, usage: usage, device: device) }
            )) {
                Text("…").tag(UInt64?.none)
                if layer == .normal {
                    Text(strings.disabledOption).tag(UInt64?.some(KeyRemapSupport.disabledUsage))
                }
                Divider()
                ForEach(KeyRemapSupport.keys.filter {
                    $0.usage != usage && (layer == .normal || KeyActionSupport.canPost($0.usage))
                }) { key in
                    Text(key.name).tag(UInt64?.some(key.usage))
                }
            }
            .labelsHidden()
            .frame(maxWidth: 200)
        case .text:
            let text: String = if case .text(let value)? = current { value } else { "" }
            TextField(actionStrings.textPlaceholder, text: Binding(
                get: { text },
                set: { value in
                    set(value.isEmpty ? nil : .text(value), layer: layer, usage: usage, device: device)
                    if value.isEmpty { pendingKinds[draftID(device, usage, layer)] = .text }
                }
            ))
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: 220)
        case .shortcut:
            if case .shortcut(let shortcut)? = current {
                shortcutControl(shortcut, layer: layer, usage: usage, device: device)
            }
        case .open:
            let target: String = if case .open(let value)? = current { value } else { "" }
            TextField(actionStrings.openPlaceholder, text: Binding(
                get: { target },
                set: { value in
                    set(value.isEmpty ? nil : .open(value), layer: layer, usage: usage, device: device)
                    if value.isEmpty { pendingKinds[draftID(device, usage, layer)] = .open }
                }
            ))
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: 200)
            Button(actionStrings.chooseButton) {
                chooseFile(layer: layer, usage: usage, device: device)
            }
        case .run:
            let command: KeyRemapCommand = if case .run(let value)? = current { value } else { KeyRemapCommand(mac: "") }
            let update = { (changed: KeyRemapCommand) in
                let empty = changed.mac.isEmpty
                set(empty ? nil : .run(changed), layer: layer, usage: usage, device: device)
                if empty { pendingKinds[draftID(device, usage, layer)] = .run }
            }
            VStack(alignment: .leading, spacing: 4) {
                TextField(actionStrings.macCommandPlaceholder, text: Binding(
                    get: { command.mac },
                    set: { update(KeyRemapCommand(mac: $0, linux: command.linux)) }
                ))
                TextField(actionStrings.linuxCommandPlaceholder, text: Binding(
                    get: { command.linux },
                    set: { update(KeyRemapCommand(mac: command.mac, linux: $0)) }
                ))
                .disabled(command.mac.isEmpty)
            }
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: 320)
        }
    }

    /// ⌃ ⌥ ⇧ ⌘ toggles and the key they go with.
    private func shortcutControl(_ shortcut: KeyRemapShortcut, layer: KeyRemapLayer,
                                 usage: UInt64, device: String) -> some View {
        let update = { (change: (inout KeyRemapShortcut) -> Void) in
            var copy = shortcut
            change(&copy)
            set(.shortcut(copy), layer: layer, usage: usage, device: device)
        }
        let modifiers: [(String, WritableKeyPath<KeyRemapShortcut, Bool>)] =
            [("⌃", \.control), ("⌥", \.option), ("⇧", \.shift), ("⌘", \.command)]
        return HStack(spacing: 4) {
            ForEach(modifiers, id: \.0) { symbol, path in
                Toggle(symbol, isOn: Binding(
                    get: { shortcut[keyPath: path] },
                    set: { value in update { $0[keyPath: path] = value } }
                ))
                .toggleStyle(.button)
            }
            Picker("", selection: Binding(
                get: { shortcut.usage },
                set: { key in update { $0 = KeyRemapShortcut(usage: key, command: $0.command,
                                                              shift: $0.shift, option: $0.option,
                                                              control: $0.control) } }
            )) {
                ForEach(KeyRemapSupport.keys.filter { KeyRemapLayout.keyCode(forUsage: $0.usage) != nil }) { key in
                    Text(key.name).tag(key.usage)
                }
            }
            .labelsHidden()
            .frame(maxWidth: 140)
        }
    }

    /// The preset for ISO boards, the free spare keys, and the Linux export.
    @ViewBuilder
    private func keyboardTools(_ device: KeyRemapDevice, form: KeyRemapLayoutForm) -> some View {
        let used = min(bindings.count, KeyActionSupport.spares.count)
        Text(String(format: actionStrings.spareCountFormat, used, KeyActionSupport.spares.count))
            .font(.caption)
            .foregroundStyle(.secondary)
        if form.isISO {
            VStack(alignment: .leading, spacing: 4) {
                Button(actionStrings.presetUK) { applyUKPreset(device.id) }
                caption(actionStrings.presetCaption)
            }
        }
        VStack(alignment: .leading, spacing: 4) {
            Button(actionStrings.exportButton) { exportForLinux(device) }
            caption(actionStrings.exportCaption)
        }
    }

    private func layerTitle(_ layer: KeyRemapLayer) -> String {
        switch layer {
        case .normal: actionStrings.layerNormal
        case .shift: actionStrings.layerShift
        case .altGr: actionStrings.layerAltGr
        }
    }

    private func kindTitle(_ kind: OutputKind) -> String {
        switch kind {
        case .unchanged: actionStrings.kindUnchanged
        case .key: actionStrings.kindKey
        case .text: actionStrings.kindText
        case .shortcut: actionStrings.kindShortcut
        case .open: actionStrings.kindOpen
        case .run: actionStrings.kindRun
        }
    }

    private func kind(of output: KeyRemapOutput) -> OutputKind {
        switch output {
        case .key: .key
        case .text: .text
        case .shortcut: .shortcut
        case .open: .open
        case .run: .run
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

    private func draftID(_ device: String, _ usage: UInt64, _ layer: KeyRemapLayer) -> String {
        "\(device)|\(usage)|\(layer.rawValue)"
    }

    /// What a layer of a key does now: the binding's, or a plain rule's key
    /// on the normal layer.
    private func output(_ layer: KeyRemapLayer, usage: UInt64, device: String) -> KeyRemapOutput? {
        if let binding = bindings.first(where: { $0.deviceID == device && $0.source == usage }) {
            return binding.output(layer)
        }
        guard layer == .normal,
              let rule = rules.first(where: { $0.deviceID == device && $0.source == usage })
        else { return nil }
        return .key(rule.destination)
    }

    private func set(_ output: KeyRemapOutput?, layer: KeyRemapLayer, usage: UInt64, device: String) {
        let result = KeyActionSupport.applying(output, layer: layer, source: usage, deviceID: device,
                                               rules: rules, bindings: bindings)
        KeyRemapService.shared.setRules(result.rules, bindings: result.bindings)
    }

    /// A new kind clears the old value; kinds that need input wait for it,
    /// and a shortcut starts as ⌘ with the key itself.
    private func choose(_ kind: OutputKind, layer: KeyRemapLayer, usage: UInt64,
                        device: String, current: KeyRemapOutput?) {
        let id = draftID(device, usage, layer)
        if let current, self.kind(of: current) == kind { return }
        pendingKinds[id] = nil
        switch kind {
        case .unchanged:
            set(nil, layer: layer, usage: usage, device: device)
        case .shortcut:
            let key = KeyRemapLayout.keyCode(forUsage: usage) != nil ? usage : KeyRemapSupport.usage(0x04)
            set(.shortcut(KeyRemapShortcut(usage: key, command: true)),
                layer: layer, usage: usage, device: device)
        case .key, .text, .open, .run:
            if current != nil { set(nil, layer: layer, usage: usage, device: device) }
            pendingKinds[id] = kind
        }
    }

    private func chooseFile(layer: KeyRemapLayer, usage: UInt64, device: String) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        set(.open(url.path), layer: layer, usage: usage, device: device)
    }

    private func applyUKPreset(_ device: String) {
        let result = KeyActionSupport.applyingPreset(KeyActionSupport.ukPrintedLegends(deviceID: device),
                                                     deviceID: device, rules: rules, bindings: bindings)
        KeyRemapService.shared.setRules(result.rules, bindings: result.bindings)
    }

    /// Nex's mouse back and forward shortcuts, by keyd's names for the
    /// buttons, so the export carries them along.
    private func mouseShortcuts() -> [String: KeyRemapShortcut] {
        guard UserDefaults.standard.bool(forKey: DefaultsKey.mouseButtonShortcutsEnabled) else { return [:] }
        let mappings = MouseButtonShortcutSupport.decode(
            UserDefaults.standard.dictionary(forKey: DefaultsKey.mouseButtonShortcuts) as? [String: String])
        let names: [Int64: String] = [MouseButtonShortcutSupport.backButtonNumber: "mouseback",
                                      MouseButtonShortcutSupport.forwardButtonNumber: "mouseforward"]
        var result: [String: KeyRemapShortcut] = [:]
        for (button, shortcut) in mappings {
            guard let name = names[button], let usage = KeyRemapLayout.usage(forKeyCode: shortcut.keyCode) else { continue }
            result[name] = KeyRemapShortcut(usage: usage,
                                            command: shortcut.modifiers.contains(.command),
                                            shift: shortcut.modifiers.contains(.shift),
                                            option: shortcut.modifiers.contains(.option),
                                            control: shortcut.modifiers.contains(.control))
        }
        return result
    }

    private func exportForLinux(_ device: KeyRemapDevice) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = KeydExport.scriptFileName(deviceName: device.name)
        panel.allowedContentTypes = [.shellScript]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let script = KeydExport.script(deviceID: device.id, deviceName: device.name,
                                       rules: rules, bindings: bindings, mouse: mouseShortcuts())
        do {
            try script.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        } catch {
            NSSound.beep()
        }
    }

    private func select(_ usage: UInt64, on device: String) {
        selection[device] = selection[device] == usage ? nil : usage
    }

    private func clear(_ usage: UInt64, on device: String) {
        let other = { (id: String, source: UInt64) in !(id == device && source == usage) }
        for layer in KeyRemapLayer.allCases { pendingKinds[draftID(device, usage, layer)] = nil }
        KeyRemapService.shared.setRules(rules.filter { other($0.deviceID, $0.source) },
                                        bindings: bindings.filter { other($0.deviceID, $0.source) })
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
        case .protoArcEKM04: "ProtoArc EKM04"
        }
    }
}
