import CoreGraphics
import Foundation

/// What a key does on one layer: another key, typed text, a shortcut, or
/// something opened. Stored per keyboard, so the cases are part of the saved
/// format and can be added to but never renamed.
enum KeyRemapOutput: Equatable, Codable {
    /// Another key, on any page the catalog knows (letters, media, Mission
    /// Control). `KeyRemapSupport.disabledUsage` means the key does nothing.
    case key(UInt64)
    /// Typed as is, whatever the input source: `"`, `£`, an email address.
    case text(String)
    case shortcut(KeyRemapShortcut)
    /// An app, a file or a URL, opened the way the Finder would.
    case open(String)
    /// A shell command, with its own Linux twin for the keyd export.
    case run(KeyRemapCommand)
}

/// A command for the Mac's shell and, separately, what Linux should do: a
/// command, or keys in keyd's syntax when the desktop already has a shortcut
/// for the job (Super for the overview, Super+Up to maximize).
struct KeyRemapCommand: Equatable, Codable {
    var mac: String
    var linux: String = ""
    /// Optional so settings saved before it existed still decode.
    var linuxKeys: String?
}

/// A key pressed with modifiers, e.g. ⌘⇧4.
struct KeyRemapShortcut: Equatable, Codable {
    let usage: UInt64
    var command = false
    var shift = false
    var option = false
    var control = false
}

/// Which modifier picks the output: none, Shift, or Alt Gr (the right
/// Option key, which is where ISO boards print their third symbol).
enum KeyRemapLayer: String, Codable, CaseIterable, Identifiable {
    case normal, shift, altGr

    var id: String { rawValue }
}

/// Everything one key does on one keyboard beyond a plain swap. A key whose
/// only change is another key on the normal layer is a plain rule instead, so
/// it stays in the system table and holds in password fields.
struct KeyRemapBinding: Equatable, Codable {
    let deviceID: String
    let source: UInt64
    var normal: KeyRemapOutput?
    var shift: KeyRemapOutput?
    var altGr: KeyRemapOutput?

    func output(_ layer: KeyRemapLayer) -> KeyRemapOutput? {
        switch layer {
        case .normal: normal
        case .shift: shift
        case .altGr: altGr
        }
    }

    func setting(_ output: KeyRemapOutput?, for layer: KeyRemapLayer) -> KeyRemapBinding {
        var copy = self
        switch layer {
        case .normal: copy.normal = output
        case .shift: copy.shift = output
        case .altGr: copy.altGr = output
        }
        return copy
    }

    var isEmpty: Bool { normal == nil && shift == nil && altGr == nil }

    /// The destination when this binding is nothing more than a key swap.
    var plainDestination: UInt64? {
        guard shift == nil, altGr == nil, case .key(let usage)? = normal else { return nil }
        return usage
    }
}

/// A binding the event tap carries out: the spare key the keyboard now sends
/// in its place, and the key code of the key it stands in for.
struct KeyActionEntry: Equatable {
    let binding: KeyRemapBinding
    let spare: UInt64
    let originalKeyCode: Int64?
}

/// What the mapping table and the event tap should hold for a set of rules.
struct KeyActionPlan: Equatable {
    var hidRules: [KeyRemapRule] = []
    /// Keyed by the key code the spare key arrives with.
    var actions: [Int64: KeyActionEntry] = [:]
    /// Bindings left out because every spare key is taken.
    var overflow: [KeyRemapBinding] = []
}

/// What one press of a spare key turns into.
enum KeyActionResolution: Equatable {
    case key(keyCode: Int64, flags: CGEventFlags)
    case text(String)
    case aux(Int32)
    case open(String)
    case run(String)
    case none
}

/// The pure half of per-key actions: storage, the spare keys, the plan that
/// splits rules between the system table and the event tap, and what a press
/// resolves to.
///
/// The system table works per keyboard but can only swap keys. Anything more
/// (Shift symbols, text, shortcuts) needs the event tap, and the tap cannot
/// tell keyboards apart. So the table sends such a key as a spare key nothing
/// else uses, on that keyboard only, and the tap turns the spare key into the
/// output. Another keyboard never sends the spare key, so it never triggers.
enum KeyActionSupport {
    /// Spare keys: defined by the HID standard, given a key code by macOS,
    /// absent from Mac and PC keyboards alike. The plain F keys come first,
    /// since every Mac turns them into key codes; the Japanese keys after.
    /// F13 is left out (Print Screen arrives as F13), F14 and F15 are the
    /// brightness keys, F18 is the super key's.
    static let spares: [(usage: UInt64, keyCode: Int64)] = [
        (KeyRemapSupport.usage(0x6F), 0x5A), // F20
        (KeyRemapSupport.usage(0x6E), 0x50), // F19
        (KeyRemapSupport.usage(0x6C), 0x40), // F17
        (KeyRemapSupport.usage(0x6B), 0x6A), // F16
        (KeyRemapSupport.usage(0x67), 0x51), // keypad equals
        (KeyRemapSupport.usage(0x87), 0x5E), // International 1 (JIS underscore)
        (KeyRemapSupport.usage(0x89), 0x5D), // International 3 (JIS yen)
        (KeyRemapSupport.usage(0x85), 0x5F), // keypad comma (JIS)
        (KeyRemapSupport.usage(0x90), 0x68), // LANG1 (kana)
        (KeyRemapSupport.usage(0x91), 0x66), // LANG2 (eisu)
    ]

    static let spareUsages: Set<UInt64> = Set(spares.map(\.usage))

    static func isSpare(_ usage: UInt64) -> Bool { spareUsages.contains(usage) }

    // MARK: - Stored bindings

    static func decodeBindings(_ stored: String) -> [KeyRemapBinding] {
        guard let data = stored.data(using: .utf8),
              let bindings = try? JSONDecoder().decode([KeyRemapBinding].self, from: data)
        else { return [] }
        return sanitized(bindings)
    }

    static func encodeBindings(_ bindings: [KeyRemapBinding]) -> String {
        guard let data = try? JSONEncoder().encode(sanitized(bindings)),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }

    /// Drops empty bindings, unknown keys, outputs that cannot be carried out
    /// and repeats of a key on the same keyboard (the first one wins).
    static func sanitized(_ bindings: [KeyRemapBinding]) -> [KeyRemapBinding] {
        var seen = Set<String>()
        var result: [KeyRemapBinding] = []
        for binding in bindings {
            guard KeyRemapSupport.device(fromID: binding.deviceID) != nil,
                  KeyRemapSupport.keyName(binding.source) != nil
            else { continue }
            var clean = binding
            for layer in KeyRemapLayer.allCases {
                if let output = binding.output(layer), !isValid(output, layer: layer) {
                    clean = clean.setting(nil, for: layer)
                }
            }
            // Alongside other layers the normal key goes through the tap too.
            if clean.plainDestination == nil, case .key(let usage)? = clean.normal, !canPost(usage) {
                clean.normal = nil
            }
            guard !clean.isEmpty, seen.insert("\(clean.deviceID)|\(clean.source)").inserted
            else { continue }
            result.append(clean)
        }
        return result
    }

    static func isValid(_ output: KeyRemapOutput, layer: KeyRemapLayer) -> Bool {
        switch output {
        case .key(let usage):
            if usage == KeyRemapSupport.disabledUsage { return true }
            guard KeyRemapSupport.keyName(usage) != nil else { return false }
            // The normal layer can stay in the system table, where any key
            // works; the other layers go through the tap.
            return layer == .normal || canPost(usage)
        case .text(let text):
            return !text.isEmpty
        case .shortcut(let shortcut):
            return KeyRemapLayout.keyCode(forUsage: shortcut.usage) != nil
        case .open(let target):
            return !target.trimmingCharacters(in: .whitespaces).isEmpty
        case .run(let command):
            return !command.mac.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }

    // MARK: - Editing

    /// Sets one layer of one key and stores the result in the right place: a
    /// plain swap as a rule, anything more as a binding, nothing at all as
    /// neither. An existing plain rule is carried over as the normal layer.
    static func applying(_ output: KeyRemapOutput?,
                         layer: KeyRemapLayer,
                         source: UInt64,
                         deviceID: String,
                         rules: [KeyRemapRule],
                         bindings: [KeyRemapBinding]) -> (rules: [KeyRemapRule], bindings: [KeyRemapBinding]) {
        let matches = { (id: String, key: UInt64) in id == deviceID && key == source }
        let existingRule = rules.first { matches($0.deviceID, $0.source) }
        var binding = bindings.first { matches($0.deviceID, $0.source) }
            ?? KeyRemapBinding(deviceID: deviceID, source: source,
                               normal: existingRule.map { .key($0.destination) })
        binding = binding.setting(output, for: layer)

        var newRules = rules.filter { !matches($0.deviceID, $0.source) }
        var newBindings = bindings.filter { !matches($0.deviceID, $0.source) }
        if let destination = binding.plainDestination {
            if destination != source {
                newRules.append(KeyRemapRule(deviceID: deviceID, source: source, destination: destination))
            }
        } else if !binding.isEmpty {
            newBindings.append(binding)
        }
        return (newRules, newBindings)
    }

    // MARK: - Plan

    /// Splits rules and bindings between the system table and the tap. Without
    /// a running tap a binding falls back to its normal-layer key, or to the
    /// key itself, so no key is ever left sending a spare nobody handles.
    static func plan(rules: [KeyRemapRule],
                     bindings: [KeyRemapBinding],
                     tapAvailable: Bool,
                     twins: [String: [UInt64: UInt64]] = [:]) -> KeyActionPlan {
        let bound = Set(bindings.map { "\($0.deviceID)|\($0.source)" })
        var plan = KeyActionPlan()
        plan.hidRules = rules.filter { !bound.contains("\($0.deviceID)|\($0.source)") }

        // Stable order, so a spare key keeps its job across launches.
        let ordered = bindings.sorted {
            ($0.deviceID, $0.source) < ($1.deviceID, $1.source)
        }
        var free = spares[...]
        for binding in ordered {
            guard tapAvailable, let spare = free.popFirst() else {
                if tapAvailable { plan.overflow.append(binding) }
                if case .key(let usage)? = binding.normal, usage != binding.source {
                    plan.hidRules.append(KeyRemapRule(deviceID: binding.deviceID,
                                                      source: binding.source,
                                                      destination: usage))
                }
                continue
            }
            plan.hidRules.append(KeyRemapRule(deviceID: binding.deviceID,
                                              source: binding.source,
                                              destination: spare.usage))
            plan.actions[spare.keyCode] = KeyActionEntry(
                binding: binding,
                spare: spare.usage,
                originalKeyCode: KeyRemapLayout.keyCode(forUsage: binding.source))
        }
        // A key that sends a media code with its Fn lock off gets the same
        // destination for that code, so it works the same in both modes.
        let written = Set(plan.hidRules.map { "\($0.deviceID)|\($0.source)" })
        for rule in plan.hidRules {
            guard let twin = twins[rule.deviceID]?[rule.source],
                  !written.contains("\(rule.deviceID)|\(twin)") else { continue }
            plan.hidRules.append(KeyRemapRule(deviceID: rule.deviceID, source: twin, destination: rule.destination))
        }
        return plan
    }

    // MARK: - Resolving a press

    /// Right Option, as the device-dependent bit in the event flags.
    static let rightOptionBit: UInt64 = 0x40
    static let modifierMask: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskCommand]

    /// What a press of the spare key does with these modifiers held. Command
    /// or Control means a shortcut, so the key acts as itself (⌘2 stays ⌘2);
    /// otherwise Alt Gr and Shift pick their layer when it is set, and the
    /// normal layer, or the key itself, answers the rest with the modifiers
    /// still held.
    static func resolve(_ entry: KeyActionEntry, flags: CGEventFlags) -> KeyActionResolution {
        let binding = entry.binding
        let held = flags.intersection(modifierMask)
        let shortcutHeld = !held.intersection([.maskCommand, .maskControl]).isEmpty
        let altGrHeld = flags.rawValue & rightOptionBit != 0
        if !shortcutHeld {
            if altGrHeld, let output = binding.altGr {
                return render(output, flags: held.subtracting(.maskAlternate))
            }
            if !altGrHeld, held.contains(.maskShift), let output = binding.shift {
                return render(output, flags: held.subtracting(.maskShift))
            }
        }
        if let output = binding.normal {
            return render(output, flags: held)
        }
        guard let original = entry.originalKeyCode else { return .none }
        return .key(keyCode: original, flags: held)
    }

    private static func render(_ output: KeyRemapOutput, flags: CGEventFlags) -> KeyActionResolution {
        switch output {
        case .key(let usage):
            return post(usage, flags: flags)
        case .text(let text):
            return .text(text)
        case .shortcut(let shortcut):
            guard let code = KeyRemapLayout.keyCode(forUsage: shortcut.usage) else { return .none }
            var shortcutFlags: CGEventFlags = []
            if shortcut.command { shortcutFlags.insert(.maskCommand) }
            if shortcut.shift { shortcutFlags.insert(.maskShift) }
            if shortcut.option { shortcutFlags.insert(.maskAlternate) }
            if shortcut.control { shortcutFlags.insert(.maskControl) }
            return .key(keyCode: code, flags: shortcutFlags)
        case .open(let target):
            return .open(target)
        case .run(let command):
            return .run(command.mac)
        }
    }

    // MARK: - Keys the tap can post

    /// The aux-button codes the media keys post (NX_KEYTYPE_*).
    private static let auxTypes: [UInt64: Int32] = [
        KeyRemapSupport.consumerUsage(0x00E9): 0,  // volume up
        KeyRemapSupport.consumerUsage(0x00EA): 1,  // volume down
        KeyRemapSupport.appleUsage(0x0020): 2,     // brightness up
        KeyRemapSupport.appleUsage(0x0021): 3,     // brightness down
        KeyRemapSupport.consumerUsage(0x00E2): 7,  // mute
        KeyRemapSupport.consumerUsage(0x00CD): 16, // play / pause
        KeyRemapSupport.consumerUsage(0x00B5): 17, // next
        KeyRemapSupport.consumerUsage(0x00B6): 18, // previous
    ]

    /// System keys that only exist as key codes on Apple keyboards.
    private static let systemKeyCodes: [UInt64: Int64] = [
        KeyRemapSupport.appleUsage(0x0010): 160, // Mission Control
        KeyRemapSupport.appleUsage(0x0004): 131, // Launchpad
    ]

    /// Whether the tap can post this key itself. Spotlight and Show Desktop
    /// have no event of their own, so they only work on the normal layer.
    static func canPost(_ usage: UInt64) -> Bool {
        usage == KeyRemapSupport.disabledUsage
            || KeyRemapLayout.keyCode(forUsage: usage) != nil
            || auxTypes[usage] != nil
            || systemKeyCodes[usage] != nil
    }

    private static func post(_ usage: UInt64, flags: CGEventFlags) -> KeyActionResolution {
        if let code = KeyRemapLayout.keyCode(forUsage: usage) { return .key(keyCode: code, flags: flags) }
        if let aux = auxTypes[usage] { return .aux(aux) }
        if let code = systemKeyCodes[usage] { return .key(keyCode: code, flags: []) }
        return .none
    }

    // MARK: - Presets

    /// The symbols printed on a UK ISO board (the ProtoArc EKM04 among
    /// them), typed as printed whatever the Mac's input source. Keys whose
    /// legends already match the Mac are left alone.
    static func ukPrintedLegends(deviceID: String) -> (rules: [KeyRemapRule], bindings: [KeyRemapBinding]) {
        let u = KeyRemapSupport.usage
        let bindings = [
            KeyRemapBinding(deviceID: deviceID, source: u(0x35), shift: .text("¬"), altGr: .text("¦")),
            KeyRemapBinding(deviceID: deviceID, source: u(0x1F), shift: .text("\"")),
            KeyRemapBinding(deviceID: deviceID, source: u(0x20), shift: .text("£")),
            KeyRemapBinding(deviceID: deviceID, source: u(0x21), altGr: .text("€")),
            KeyRemapBinding(deviceID: deviceID, source: u(0x34), shift: .text("@")),
            KeyRemapBinding(deviceID: deviceID, source: u(0x32), normal: .text("#"), shift: .text("~")),
        ]
        // The key beside the left Shift only has to be backslash; Shift then
        // gives the bar, and it stays in the system table.
        let rules = [KeyRemapRule(deviceID: deviceID, source: u(0x64), destination: u(0x31))]
        return (rules, bindings)
    }

    /// Replaces this keyboard's entries for the preset's keys with the preset.
    static func applyingPreset(_ preset: (rules: [KeyRemapRule], bindings: [KeyRemapBinding]),
                               deviceID: String,
                               rules: [KeyRemapRule],
                               bindings: [KeyRemapBinding]) -> (rules: [KeyRemapRule], bindings: [KeyRemapBinding]) {
        let keys = Set(preset.rules.map(\.source) + preset.bindings.map(\.source))
        let keep = { (id: String, source: UInt64) in id != deviceID || !keys.contains(source) }
        return (rules.filter { keep($0.deviceID, $0.source) } + preset.rules,
                bindings.filter { keep($0.deviceID, $0.source) } + preset.bindings)
    }

    // MARK: - Labels

    /// The short text drawn on a cap for an output.
    static func capLabel(_ output: KeyRemapOutput) -> String {
        switch output {
        case .key(let usage):
            usage == KeyRemapSupport.disabledUsage ? "×" : KeyRemapLayout.legend(for: usage)
        case .text(let text):
            text.count <= 2 ? text : "\u{201C}\(text.prefix(1))…"
        case .shortcut(let shortcut):
            shortcutLabel(shortcut)
        case .open:
            "↗"
        case .run:
            ">_"
        }
    }

    static func shortcutLabel(_ shortcut: KeyRemapShortcut) -> String {
        (shortcut.control ? "⌃" : "") + (shortcut.option ? "⌥" : "")
            + (shortcut.shift ? "⇧" : "") + (shortcut.command ? "⌘" : "")
            + KeyRemapLayout.legend(for: shortcut.usage).uppercased()
    }
}
