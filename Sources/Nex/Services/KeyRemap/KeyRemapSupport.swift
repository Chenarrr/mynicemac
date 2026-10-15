import Foundation

/// One keyboard the system reports, identified the way `hidutil --matching`
/// wants it: vendor and product id. The name is for the picker only.
struct KeyRemapDevice: Equatable, Identifiable {
    let vendorID: Int
    let productID: Int
    let name: String
    let isBuiltIn: Bool

    var id: String { KeyRemapSupport.deviceID(vendorID: vendorID, productID: productID) }
}

/// A key that arrives as another key, for one keyboard. `destination` of
/// `KeyRemapSupport.disabledUsage` means the key stops reporting anything.
struct KeyRemapRule: Equatable, Codable {
    let deviceID: String
    let source: UInt64
    let destination: UInt64
}

/// A key offered in the pickers: its HID usage and the name shown for it.
struct KeyRemapKey: Equatable, Identifiable {
    let usage: UInt64
    let name: String

    var id: UInt64 { usage }
}

/// The pure half of key remapping: the key catalog, how rules are stored, and
/// how a device's mapping table is composed before it is written.
///
/// Remapping goes through `hidutil`, which rewrites the key below every app,
/// so it also works where an event tap cannot reach: password fields, the
/// Finder's secure prompts, other apps' own key handling.
enum KeyRemapSupport {
    /// HID usage page 7 (keyboard), in the form the mapping table wants.
    static let keyboardUsagePage: UInt64 = 0x700000000
    /// Usage 0 of the keyboard page: a key that reports nothing.
    static let disabledUsage: UInt64 = 0x700000000

    static func usage(_ value: UInt64) -> UInt64 { keyboardUsagePage | value }

    /// Apple's own keyboard page, where Mission Control and the other keys
    /// with a picture rather than a letter live.
    static let appleKeyboardUsagePage: UInt64 = 0xFF01000000
    /// The consumer page, home of the media and volume keys.
    static let consumerUsagePage: UInt64 = 0xC00000000

    static func appleUsage(_ value: UInt64) -> UInt64 { appleKeyboardUsagePage | value }
    static func consumerUsage(_ value: UInt64) -> UInt64 { consumerUsagePage | value }

    static func deviceID(vendorID: Int, productID: Int) -> String {
        "\(vendorID):\(productID)"
    }

    static func device(fromID id: String) -> (vendorID: Int, productID: Int)? {
        let parts = id.split(separator: ":")
        guard parts.count == 2,
              let vendor = Int(parts[0]),
              let product = Int(parts[1]) else { return nil }
        return (vendor, product)
    }

    // MARK: - Key catalog

    /// Every key that can be picked, in the order the pickers show them.
    /// Names stay in English on purpose: they name the legend printed on the
    /// key, which no keyboard translates.
    static let keys: [KeyRemapKey] = {
        var keys: [KeyRemapKey] = [
            KeyRemapKey(usage: usage(0x39), name: "Caps Lock"),
            KeyRemapKey(usage: usage(0x29), name: "Escape"),
            KeyRemapKey(usage: usage(0x2B), name: "Tab"),
            KeyRemapKey(usage: usage(0x28), name: "Return"),
            KeyRemapKey(usage: usage(0x2A), name: "Delete"),
            KeyRemapKey(usage: usage(0x4C), name: "Forward Delete"),
            KeyRemapKey(usage: usage(0x2C), name: "Space"),
            KeyRemapKey(usage: usage(0xE0), name: "Left Control"),
            KeyRemapKey(usage: usage(0xE1), name: "Left Shift"),
            KeyRemapKey(usage: usage(0xE2), name: "Left Option"),
            KeyRemapKey(usage: usage(0xE3), name: "Left Command"),
            KeyRemapKey(usage: usage(0xE4), name: "Right Control"),
            KeyRemapKey(usage: usage(0xE5), name: "Right Shift"),
            KeyRemapKey(usage: usage(0xE6), name: "Right Option"),
            KeyRemapKey(usage: usage(0xE7), name: "Right Command"),
            KeyRemapKey(usage: usage(0x52), name: "Up Arrow"),
            KeyRemapKey(usage: usage(0x51), name: "Down Arrow"),
            KeyRemapKey(usage: usage(0x50), name: "Left Arrow"),
            KeyRemapKey(usage: usage(0x4F), name: "Right Arrow"),
            KeyRemapKey(usage: usage(0x4A), name: "Home"),
            KeyRemapKey(usage: usage(0x4D), name: "End"),
            KeyRemapKey(usage: usage(0x4B), name: "Page Up"),
            KeyRemapKey(usage: usage(0x4E), name: "Page Down"),
            KeyRemapKey(usage: usage(0x49), name: "Insert"),
            KeyRemapKey(usage: usage(0x46), name: "Print Screen"),
            KeyRemapKey(usage: usage(0x47), name: "Scroll Lock"),
            KeyRemapKey(usage: usage(0x48), name: "Pause"),
            KeyRemapKey(usage: usage(0x65), name: "Menu"),
        ]
        // F1 to F12 sit together in the usage table, F13 to F19 follow later.
        for index in 0..<12 {
            keys.append(KeyRemapKey(usage: usage(0x3A + UInt64(index)), name: "F\(index + 1)"))
        }
        for index in 0..<7 {
            keys.append(KeyRemapKey(usage: usage(0x68 + UInt64(index)), name: "F\(index + 13)"))
        }
        for (index, letter) in "ABCDEFGHIJKLMNOPQRSTUVWXYZ".enumerated() {
            keys.append(KeyRemapKey(usage: usage(0x04 + UInt64(index)), name: String(letter)))
        }
        for (index, digit) in "123456789".enumerated() {
            keys.append(KeyRemapKey(usage: usage(0x1E + UInt64(index)), name: String(digit)))
        }
        keys.append(KeyRemapKey(usage: usage(0x27), name: "0"))
        // The keys with a picture on them: Apple's own usage page for the
        // system ones, the consumer page for media and volume. A key mapped to
        // Mission Control opens the same view F3 does.
        keys.append(contentsOf: [
            KeyRemapKey(usage: appleUsage(0x0010), name: "Mission Control"),
            KeyRemapKey(usage: appleUsage(0x0011), name: "Show Desktop"),
            KeyRemapKey(usage: appleUsage(0x0004), name: "Launchpad"),
            KeyRemapKey(usage: appleUsage(0x0001), name: "Spotlight"),
            KeyRemapKey(usage: appleUsage(0x0020), name: "Brightness Up"),
            KeyRemapKey(usage: appleUsage(0x0021), name: "Brightness Down"),
            KeyRemapKey(usage: consumerUsage(0x00CD), name: "Play / Pause"),
            KeyRemapKey(usage: consumerUsage(0x00B5), name: "Next Track"),
            KeyRemapKey(usage: consumerUsage(0x00B6), name: "Previous Track"),
            KeyRemapKey(usage: consumerUsage(0x00E2), name: "Mute"),
            KeyRemapKey(usage: consumerUsage(0x00E9), name: "Volume Up"),
            KeyRemapKey(usage: consumerUsage(0x00EA), name: "Volume Down"),
        ])
        keys.append(contentsOf: [
            KeyRemapKey(usage: usage(0x2D), name: "Minus"),
            KeyRemapKey(usage: usage(0x2E), name: "Equal"),
            KeyRemapKey(usage: usage(0x2F), name: "Left Bracket"),
            KeyRemapKey(usage: usage(0x30), name: "Right Bracket"),
            KeyRemapKey(usage: usage(0x31), name: "Backslash"),
            KeyRemapKey(usage: usage(0x33), name: "Semicolon"),
            KeyRemapKey(usage: usage(0x34), name: "Quote"),
            KeyRemapKey(usage: usage(0x35), name: "Grave"),
            KeyRemapKey(usage: usage(0x36), name: "Comma"),
            KeyRemapKey(usage: usage(0x37), name: "Period"),
            KeyRemapKey(usage: usage(0x38), name: "Slash"),
            KeyRemapKey(usage: usage(0x64), name: "Non-US Backslash"),
            KeyRemapKey(usage: usage(0x32), name: "Non-US #"),
        ])
        // The number pad, for the boards that have one.
        keys.append(KeyRemapKey(usage: usage(0x53), name: "Num Lock"))
        keys.append(KeyRemapKey(usage: usage(0x54), name: "Keypad /"))
        keys.append(KeyRemapKey(usage: usage(0x55), name: "Keypad *"))
        keys.append(KeyRemapKey(usage: usage(0x56), name: "Keypad -"))
        keys.append(KeyRemapKey(usage: usage(0x57), name: "Keypad +"))
        keys.append(KeyRemapKey(usage: usage(0x58), name: "Keypad Enter"))
        for index in 0..<9 {
            keys.append(KeyRemapKey(usage: usage(0x59 + UInt64(index)), name: "Keypad \(index + 1)"))
        }
        keys.append(KeyRemapKey(usage: usage(0x62), name: "Keypad 0"))
        keys.append(KeyRemapKey(usage: usage(0x63), name: "Keypad ."))
        keys.append(KeyRemapKey(usage: usage(0x67), name: "Keypad ="))
        return keys
    }()

    private static let namesByUsage: [UInt64: String] =
        Dictionary(uniqueKeysWithValues: keys.map { ($0.usage, $0.name) })

    static func keyName(_ usage: UInt64) -> String? {
        namesByUsage[usage]
    }

    // MARK: - Stored rules

    static func decodeRules(_ stored: String) -> [KeyRemapRule] {
        guard let data = stored.data(using: .utf8),
              let rules = try? JSONDecoder().decode([KeyRemapRule].self, from: data)
        else { return [] }
        return sanitized(rules)
    }

    static func encodeRules(_ rules: [KeyRemapRule]) -> String {
        guard let data = try? JSONEncoder().encode(sanitized(rules)),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }

    /// Drops rules that name an unknown key or repeat a source key on the same
    /// keyboard: one source can only have one destination, and the first one
    /// written wins so an edit never silently keeps the older rule.
    static func sanitized(_ rules: [KeyRemapRule]) -> [KeyRemapRule] {
        var seen = Set<String>()
        var result: [KeyRemapRule] = []
        for rule in rules {
            guard device(fromID: rule.deviceID) != nil,
                  keyName(rule.source) != nil || isMediaSource(rule.source),
                  rule.destination == disabledUsage || keyName(rule.destination) != nil
                      || KeyActionSupport.isSpare(rule.destination),
                  rule.source != rule.destination
            else { continue }
            let key = "\(rule.deviceID)|\(rule.source)"
            guard seen.insert(key).inserted else { continue }
            result.append(rule)
        }
        return result
    }

    /// A key on the consumer or Apple page: what a PC keyboard's F row sends
    /// in its media mode, written as a twin of the F key.
    static func isMediaSource(_ usage: UInt64) -> Bool {
        let page = usage & 0xFFFFFFFF00000000
        return page == consumerUsagePage || page == appleKeyboardUsagePage & 0xFFFFFFFF00000000
    }

    // MARK: - Twins

    /// Per keyboard, the media code each F key sends when its Fn lock is off.
    static func decodeTwins(_ stored: String) -> [String: [UInt64: UInt64]] {
        guard let data = stored.data(using: .utf8),
              let raw = try? JSONDecoder().decode([String: [String: UInt64]].self, from: data)
        else { return [:] }
        return raw.mapValues { pairs in
            Dictionary(pairs.compactMap { key, twin in UInt64(key).map { ($0, twin) } },
                       uniquingKeysWith: { first, _ in first })
        }
    }

    static func rules(_ rules: [KeyRemapRule], forDevice deviceID: String) -> [KeyRemapRule] {
        rules.filter { $0.deviceID == deviceID }
    }

    /// Source keys this feature owns, in whatever shape they were written.
    /// The super key reads these so it can tell a key Nex remapped from one
    /// another app claimed.
    static func ownedSources(_ rules: [KeyRemapRule]) -> Set<UInt64> {
        Set(rules.map(\.source))
    }

    /// The sources currently written to the keyboards, from the applied
    /// marker. Reading the marker rather than the live rules keeps a rule that
    /// was only just edited from hiding an entry that is still in place.
    static func appliedSources(defaults: UserDefaults = .standard) -> Set<UInt64> {
        ownedSources(decodeRules(defaults.string(forKey: DefaultsKey.keyRemapAppliedRules) ?? ""))
    }

    // MARK: - Table composition

    /// The table to write for one keyboard: this feature's rules for it, plus
    /// any entry another part of Nex owns on every keyboard (the super key's),
    /// plus whatever a rule does not touch. A foreign entry on the same source
    /// key is left alone and the rule for it is dropped, so no other app's
    /// mapping is ever overwritten.
    static func entries(rules: [KeyRemapRule],
                        deviceID: String,
                        sharedEntries: [SuperKeyMapping],
                        foreignEntries: [SuperKeyMapping]) -> [SuperKeyMapping] {
        let taken = Set(foreignEntries.map(\.source) + sharedEntries.map(\.source))
        let own = KeyRemapSupport.rules(rules, forDevice: deviceID)
            .filter { !taken.contains($0.source) }
            .map { SuperKeyMapping(source: $0.source, destination: $0.destination) }
        return sharedEntries + own + foreignEntries
    }

    // MARK: - hidutil arguments

    static func matchingArgument(vendorID: Int, productID: Int) -> String {
        "{\"VendorID\":\(vendorID),\"ProductID\":\(productID)}"
    }

}
