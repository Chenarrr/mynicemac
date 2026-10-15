import Carbon.HIToolbox
import Foundation

/// One key on the picture of a keyboard, placed in key units: 1 = the width
/// of a letter key. `usage` is the HID usage the mapping table speaks, so a
/// drawn key and a rule refer to the same thing.
struct KeyRemapLayoutKey: Identifiable, Equatable {
    let usage: UInt64
    let legend: String
    let x: Double
    let y: Double
    let width: Double
    let height: Double

    var id: UInt64 { usage }
}

/// The physical shapes a keyboard can be drawn as. Raw values are stored per
/// keyboard, so cases can be added but never renamed.
enum KeyRemapLayoutForm: String, CaseIterable, Identifiable {
    case macBook, ansi60, ansi65, ansi75, ansiTKL, ansiFull, iso60, iso65, iso75, isoTKL, isoFull
    case protoArcEKM04

    var id: String { rawValue }

    /// Whether the picture has the ISO extra keys (the tall Return, the key
    /// beside the left Shift and the one beside Return).
    var isISO: Bool {
        switch self {
        case .iso60, .iso65, .iso75, .isoTKL, .isoFull, .protoArcEKM04: true
        default: false
        }
    }
}

/// The pure geometry of the keyboard pictures. No view code lives here; the
/// canvas multiplies these units by whatever size fits the window.
enum KeyRemapLayout {
    /// Fn and the Touch ID button are drawn so the picture looks like the
    /// keyboard, but the driver's mapping table cannot see either of them.
    static let fnPlaceholder: UInt64 = 0xFF00000003
    static let touchIDPlaceholder: UInt64 = 0xFF00000004
    static let unmappableUsages: Set<UInt64> = [fnPlaceholder, touchIDPlaceholder]

    static func keys(for form: KeyRemapLayoutForm) -> [KeyRemapLayoutKey] {
        switch form {
        case .macBook: return macBook()
        case .ansi60: return mainBlock(iso: false, width: 15, bottomRow: .generic(width: 15))
        case .iso60: return mainBlock(iso: true, width: 15, bottomRow: .generic(width: 15))
        case .ansi65: return sixtyFive(iso: false)
        case .iso65: return sixtyFive(iso: true)
        case .ansi75: return seventyFive(iso: false)
        case .iso75: return seventyFive(iso: true)
        case .ansiTKL: return tenkeyless(iso: false)
        case .isoTKL: return tenkeyless(iso: true)
        case .ansiFull: return tenkeyless(iso: false) + numpad(x: 18.5)
        case .isoFull: return tenkeyless(iso: true) + numpad(x: 18.5)
        case .protoArcEKM04: return protoArcEKM04()
        }
    }

    /// Size of the whole picture in key units, from the keys themselves.
    static func size(for form: KeyRemapLayoutForm) -> (width: Double, height: Double) {
        let keys = keys(for: form)
        let minY = keys.map(\.y).min() ?? 0
        let maxX = keys.map { $0.x + $0.width }.max() ?? 0
        let maxY = keys.map { $0.y + $0.height }.max() ?? 0
        return (maxX, maxY - minY)
    }

    /// Where the picture starts vertically: function rows sit above row 0.
    static func topY(for form: KeyRemapLayoutForm) -> Double {
        keys(for: form).map(\.y).min() ?? 0
    }

    /// The built-in keyboard is a MacBook; anything else starts as a 75%
    /// board, the most common compact external shape, until the person says.
    static func defaultForm(for device: KeyRemapDevice) -> KeyRemapLayoutForm {
        device.isBuiltIn ? .macBook : .ansi75
    }

    // MARK: - Stored choice per keyboard

    static func storedForms(defaults: UserDefaults = .standard) -> [String: KeyRemapLayoutForm] {
        guard let raw = defaults.string(forKey: DefaultsKey.keyRemapLayouts),
              let data = raw.data(using: .utf8),
              let map = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return map.compactMapValues(KeyRemapLayoutForm.init(rawValue:))
    }

    static func form(for device: KeyRemapDevice, defaults: UserDefaults = .standard) -> KeyRemapLayoutForm {
        storedForms(defaults: defaults)[device.id] ?? defaultForm(for: device)
    }

    static func store(_ form: KeyRemapLayoutForm, deviceID: String, defaults: UserDefaults = .standard) {
        var map = storedForms(defaults: defaults).mapValues(\.rawValue)
        map[deviceID] = form.rawValue
        if let data = try? JSONEncoder().encode(map), let raw = String(data: data, encoding: .utf8) {
            defaults.set(raw, forKey: DefaultsKey.keyRemapLayouts)
        }
    }

    // MARK: - Legends

    /// What is printed on the cap. Symbols where the Mac uses symbols, the
    /// catalog name otherwise.
    static func legend(for usage: UInt64) -> String {
        if let symbol = legends[usage] { return symbol }
        return KeyRemapSupport.keyName(usage) ?? "?"
    }

    private static let legends: [UInt64: String] = {
        var map: [UInt64: String] = [
            u(0x29): "esc", u(0x2B): "⇥", u(0x39): "⇪", u(0x28): "⏎", u(0x2A): "⌫", u(0x4C): "⌦",
            u(0x2C): "", u(0xE0): "⌃", u(0xE1): "⇧", u(0xE2): "⌥", u(0xE3): "⌘",
            u(0xE4): "⌃", u(0xE5): "⇧", u(0xE6): "⌥", u(0xE7): "⌘",
            u(0x52): "↑", u(0x51): "↓", u(0x50): "←", u(0x4F): "→",
            u(0x4A): "home", u(0x4D): "end", u(0x4B): "pgup", u(0x4E): "pgdn", u(0x49): "ins",
            u(0x46): "prt", u(0x47): "scr", u(0x48): "pse", u(0x65): "menu",
            u(0x2D): "-", u(0x2E): "=", u(0x2F): "[", u(0x30): "]", u(0x31): "\\",
            u(0x33): ";", u(0x34): "'", u(0x35): "`", u(0x36): ",", u(0x37): ".", u(0x38): "/",
            u(0x64): "\\", u(0x32): "#",
            u(0x53): "num", u(0x54): "/", u(0x55): "*", u(0x56): "-", u(0x57): "+", u(0x58): "⌅",
            u(0x62): "0", u(0x63): ".", u(0x67): "=",
            fnPlaceholder: "fn", touchIDPlaceholder: "",
        ]
        for index in 0..<9 { map[u(0x59 + UInt64(index))] = "\(index + 1)" }
        return map
    }()

    // MARK: - Virtual key codes

    /// macOS key codes, as key events carry them, to the HID usages the table
    /// speaks. Pressing a key on the real keyboard finds it on the picture.
    static func usage(forKeyCode keyCode: Int64) -> UInt64? {
        usagesByKeyCode[keyCode]
    }

    /// The other way round: the key code an event carries for a usage, so a
    /// key the event tap stands in for can be posted as itself.
    static func keyCode(forUsage usage: UInt64) -> Int64? {
        keyCodesByUsage[usage]
    }

    private static let keyCodesByUsage: [UInt64: Int64] = {
        var map: [UInt64: Int64] = [:]
        for (code, usage) in usagesByKeyCode where !unmappableUsages.contains(usage) {
            map[usage] = code
        }
        return map
    }()

    private static let usagesByKeyCode: [Int64: UInt64] = {
        let pairs: [(Int, UInt64)] = [
            (kVK_ANSI_A, 0x04), (kVK_ANSI_S, 0x16), (kVK_ANSI_D, 0x07), (kVK_ANSI_F, 0x09),
            (kVK_ANSI_H, 0x0B), (kVK_ANSI_G, 0x0A), (kVK_ANSI_Z, 0x1D), (kVK_ANSI_X, 0x1B),
            (kVK_ANSI_C, 0x06), (kVK_ANSI_V, 0x19), (kVK_ISO_Section, 0x64), (kVK_ANSI_B, 0x05),
            (kVK_ANSI_Q, 0x14), (kVK_ANSI_W, 0x1A), (kVK_ANSI_E, 0x08), (kVK_ANSI_R, 0x15),
            (kVK_ANSI_Y, 0x1C), (kVK_ANSI_T, 0x17), (kVK_ANSI_1, 0x1E), (kVK_ANSI_2, 0x1F),
            (kVK_ANSI_3, 0x20), (kVK_ANSI_4, 0x21), (kVK_ANSI_6, 0x23), (kVK_ANSI_5, 0x22),
            (kVK_ANSI_Equal, 0x2E), (kVK_ANSI_9, 0x26), (kVK_ANSI_7, 0x24), (kVK_ANSI_Minus, 0x2D),
            (kVK_ANSI_8, 0x25), (kVK_ANSI_0, 0x27), (kVK_ANSI_RightBracket, 0x30), (kVK_ANSI_O, 0x12),
            (kVK_ANSI_U, 0x18), (kVK_ANSI_LeftBracket, 0x2F), (kVK_ANSI_I, 0x0C), (kVK_ANSI_P, 0x13),
            (kVK_Return, 0x28), (kVK_ANSI_L, 0x0F), (kVK_ANSI_J, 0x0D), (kVK_ANSI_Quote, 0x34),
            (kVK_ANSI_K, 0x0E), (kVK_ANSI_Semicolon, 0x33), (kVK_ANSI_Backslash, 0x31),
            (kVK_ANSI_Comma, 0x36), (kVK_ANSI_Slash, 0x38), (kVK_ANSI_N, 0x11), (kVK_ANSI_M, 0x10),
            (kVK_ANSI_Period, 0x37), (kVK_Tab, 0x2B), (kVK_Space, 0x2C), (kVK_ANSI_Grave, 0x35),
            (kVK_Delete, 0x2A), (kVK_Escape, 0x29), (kVK_RightCommand, 0xE7), (kVK_Command, 0xE3),
            (kVK_Shift, 0xE1), (kVK_CapsLock, 0x39), (kVK_Option, 0xE2), (kVK_Control, 0xE0),
            (kVK_RightShift, 0xE5), (kVK_RightOption, 0xE6), (kVK_RightControl, 0xE4),
            (kVK_F17, 0x6C), (kVK_ANSI_KeypadDecimal, 0x63), (kVK_ANSI_KeypadMultiply, 0x55),
            (kVK_ANSI_KeypadPlus, 0x57), (kVK_ANSI_KeypadClear, 0x53), (kVK_ANSI_KeypadDivide, 0x54),
            (kVK_ANSI_KeypadEnter, 0x58), (kVK_ANSI_KeypadMinus, 0x56), (kVK_F18, 0x6D), (kVK_F19, 0x6E),
            (kVK_ANSI_KeypadEquals, 0x67), (kVK_ANSI_Keypad0, 0x62), (kVK_ANSI_Keypad1, 0x59),
            (kVK_ANSI_Keypad2, 0x5A), (kVK_ANSI_Keypad3, 0x5B), (kVK_ANSI_Keypad4, 0x5C),
            (kVK_ANSI_Keypad5, 0x5D), (kVK_ANSI_Keypad6, 0x5E), (kVK_ANSI_Keypad7, 0x5F),
            (kVK_ANSI_Keypad8, 0x60), (kVK_ANSI_Keypad9, 0x61), (kVK_F5, 0x3E), (kVK_F6, 0x3F),
            (kVK_F7, 0x40), (kVK_F3, 0x3C), (kVK_F8, 0x41), (kVK_F9, 0x42), (kVK_F11, 0x44),
            (kVK_F13, 0x68), (kVK_F16, 0x6B), (kVK_F14, 0x69), (kVK_F10, 0x43), (kVK_F12, 0x45),
            (kVK_F15, 0x6A), (kVK_Help, 0x49), (kVK_Home, 0x4A), (kVK_PageUp, 0x4B),
            (kVK_ForwardDelete, 0x4C), (kVK_F4, 0x3D), (kVK_End, 0x4D), (kVK_F2, 0x3B),
            (kVK_PageDown, 0x4E), (kVK_F1, 0x3A), (kVK_LeftArrow, 0x50), (kVK_RightArrow, 0x4F),
            (kVK_DownArrow, 0x51), (kVK_UpArrow, 0x52),
        ]
        var map: [Int64: UInt64] = [Int64(kVK_Function): fnPlaceholder]
        for (code, usage) in pairs { map[Int64(code)] = u(usage) }
        return map
    }()

    // MARK: - Building blocks

    private static func u(_ value: UInt64) -> UInt64 { KeyRemapSupport.usage(value) }

    /// Lays a run of keys left to right on one row.
    private static func row(y: Double, x start: Double = 0,
                            _ keys: [(usage: UInt64, width: Double)]) -> [KeyRemapLayoutKey] {
        var x = start
        var result: [KeyRemapLayoutKey] = []
        for entry in keys {
            result.append(key(entry.usage, x: x, y: y, width: entry.width))
            x += entry.width
        }
        return result
    }

    private static func key(_ usage: UInt64, x: Double, y: Double,
                            width: Double = 1, height: Double = 1) -> KeyRemapLayoutKey {
        KeyRemapLayoutKey(usage: usage, legend: legend(for: usage),
                          x: x, y: y, width: width, height: height)
    }

    private static let letters: [String: UInt64] = {
        var map: [String: UInt64] = [:]
        for (index, letter) in "ABCDEFGHIJKLMNOPQRSTUVWXYZ".enumerated() {
            map[String(letter)] = u(0x04 + UInt64(index))
        }
        return map
    }()

    private static func run(_ text: String) -> [(usage: UInt64, width: Double)] {
        text.map { character in
            let name = String(character)
            if let letter = letters[name] { return (letter, 1) }
            let digits: [Character: UInt64] = ["1": 0x1E, "2": 0x1F, "3": 0x20, "4": 0x21, "5": 0x22,
                                               "6": 0x23, "7": 0x24, "8": 0x25, "9": 0x26, "0": 0x27]
            return (u(digits[character] ?? 0), 1)
        }
    }

    private static let numberRow: [(usage: UInt64, width: Double)] =
        [(u(0x35), 1)] + run("1234567890") + [(u(0x2D), 1), (u(0x2E), 1)]
    private static let qwertyRow = run("QWERTYUIOP") + [(u(0x2F), 1), (u(0x30), 1)]
    private static let homeRow = run("ASDFGHJKL") + [(u(0x33), 1), (u(0x34), 1)]
    private static let bottomLetters = run("ZXCVBNM") + [(u(0x36), 1), (u(0x37), 1), (u(0x38), 1)]

    private enum BottomRow {
        case generic(width: Double)
        case mac(width: Double, arrows: Bool)
    }

    /// The five main rows, ANSI or ISO. `width` is the row width in units;
    /// the rows stretch their last key to reach it.
    private static func mainBlock(iso: Bool, width: Double, bottomRow: BottomRow) -> [KeyRemapLayoutKey] {
        var keys: [KeyRemapLayoutKey] = []
        keys += row(y: 0, numberRow + [(u(0x2A), width - 13)])
        if iso {
            keys += row(y: 1, [(u(0x2B), 1.5)] + qwertyRow)
            keys.append(key(u(0x28), x: width - 1.25, y: 1, width: 1.25, height: 2))
            keys += row(y: 2, [(u(0x39), 1.75)] + homeRow + [(u(0x32), 1)])
            keys += row(y: 3, [(u(0xE1), 1.25), (u(0x64), 1)] + bottomLetters + [(u(0xE5), width - 12.25)])
        } else {
            keys += row(y: 1, [(u(0x2B), 1.5)] + qwertyRow + [(u(0x31), width - 13.5)])
            keys += row(y: 2, [(u(0x39), 1.75)] + homeRow + [(u(0x28), width - 12.75)])
            keys += row(y: 3, [(u(0xE1), 2.25)] + bottomLetters + [(u(0xE5), width - 12.25)])
        }
        switch bottomRow {
        case .generic(let rowWidth):
            let spaceWidth = rowWidth - 8.75
            keys += row(y: 4, [(u(0xE0), 1.25), (u(0xE2), 1.25), (u(0xE3), 1.25), (u(0x2C), spaceWidth),
                               (u(0xE7), 1.25), (u(0xE6), 1.25), (u(0x65), 1.25), (u(0xE4), 1.25)])
        case .mac(let rowWidth, let arrows):
            let tail = arrows ? 3.0 : 0.0
            let spaceWidth = rowWidth - 6.5 - tail
            keys += row(y: 4, [(fnPlaceholder, 1), (u(0xE0), 1), (u(0xE2), 1), (u(0xE3), 1.25),
                               (u(0x2C), spaceWidth), (u(0xE7), 1.25), (u(0xE6), 1)])
            if arrows { keys += arrowCluster(x: rowWidth - 3, y: 4, stacked: true) }
        }
        return keys
    }

    /// ← ↑↓ → in the bottom-right corner. Stacked halves are the laptop
    /// shape; an inverted T puts the up arrow a row above.
    private static func arrowCluster(x: Double, y: Double, stacked: Bool) -> [KeyRemapLayoutKey] {
        if stacked {
            return [
                key(u(0x50), x: x, y: y),
                key(u(0x52), x: x + 1, y: y, height: 0.5),
                key(u(0x51), x: x + 1, y: y + 0.5, height: 0.5),
                key(u(0x4F), x: x + 2, y: y),
            ]
        }
        return [
            key(u(0x52), x: x + 1, y: y - 1),
            key(u(0x50), x: x, y: y),
            key(u(0x51), x: x + 1, y: y),
            key(u(0x4F), x: x + 2, y: y),
        ]
    }

    private static func functionRow(y: Double, compact: Bool, trailing: [UInt64]) -> [KeyRemapLayoutKey] {
        let functions = (0..<12).map { u(0x3A + UInt64($0)) }
        if compact {
            return row(y: y, [(u(0x29), 1)] + functions.map { ($0, 1.0) } + trailing.map { ($0, 1.0) })
        }
        var keys = [key(u(0x29), x: 0, y: y)]
        for (group, start) in [(functions[0..<4], 2.0), (functions[4..<8], 6.5), (functions[8..<12], 11.0)] {
            keys += row(y: y, x: start, group.map { ($0, 1.0) })
        }
        keys += row(y: y, x: 15.25, trailing.map { ($0, 1.0) })
        return keys
    }

    private static func macBook() -> [KeyRemapLayoutKey] {
        var keys = row(y: -1, [(u(0x29), 1.5)] + (0..<12).map { (u(0x3A + UInt64($0)), 1.0) }
                                + [(touchIDPlaceholder, 1)])
        keys += mainBlock(iso: false, width: 14.5, bottomRow: .mac(width: 14.5, arrows: true))
        return keys
    }

    private static func sixtyFive(iso: Bool) -> [KeyRemapLayoutKey] {
        var keys = mainBlock(iso: iso, width: 15, bottomRow: .generic(width: 15))
        // The right Shift gives way to the up arrow; the bottom row loses a
        // key on each side for the other arrows.
        keys.removeAll { $0.y == 3 && $0.usage == u(0xE5) }
        keys.append(key(u(0xE5), x: iso ? 12.25 : 12.25, y: 3, width: 1.75))
        keys.removeAll { $0.y == 4 }
        keys += row(y: 4, [(u(0xE0), 1.25), (u(0xE2), 1.25), (u(0xE3), 1.25), (u(0x2C), 6.25),
                           (u(0xE7), 1), (u(0xE6), 1)])
        keys += arrowCluster(x: 13, y: 4, stacked: false)
        keys += [key(u(0x4C), x: 15.25, y: 0), key(u(0x4B), x: 15.25, y: 1), key(u(0x4E), x: 15.25, y: 2)]
        return keys
    }

    private static func seventyFive(iso: Bool) -> [KeyRemapLayoutKey] {
        sixtyFive(iso: iso) + functionRow(y: -1, compact: true, trailing: [u(0x4A), u(0x4D)])
    }

    private static func tenkeyless(iso: Bool) -> [KeyRemapLayoutKey] {
        var keys = mainBlock(iso: iso, width: 15, bottomRow: .generic(width: 15))
        keys += functionRow(y: -1.25, compact: false, trailing: [u(0x46), u(0x47), u(0x48)])
        keys += row(y: 0, x: 15.25, [(u(0x49), 1), (u(0x4A), 1), (u(0x4B), 1)])
        keys += row(y: 1, x: 15.25, [(u(0x4C), 1), (u(0x4D), 1), (u(0x4E), 1)])
        keys += arrowCluster(x: 15.25, y: 4, stacked: false)
        return keys
    }

    /// ProtoArc EKM04: a split ergonomic ISO board. The right half sits one
    /// unit apart; the two space bars send the same key, so one bar spans the
    /// gap. Small stacked arrows sit right of the right Ctrl, and the top row
    /// ends in print screen and forward delete.
    private static func protoArcEKM04() -> [KeyRemapLayoutKey] {
        let gap = 1.0
        let rightHalf: Set<UInt64> = Set([0x24, 0x25, 0x26, 0x27, 0x2D, 0x2E, 0x2A,
                                          0x1C, 0x18, 0x0C, 0x12, 0x13, 0x2F, 0x30, 0x28,
                                          0x0B, 0x0D, 0x0E, 0x0F, 0x33, 0x34, 0x32,
                                          0x11, 0x10, 0x36, 0x37, 0x38, 0xE5].map(u))
        var keys = mainBlock(iso: true, width: 15, bottomRow: .generic(width: 15))
            .filter { $0.y < 4 }
            .map { rightHalf.contains($0.usage) ? key($0.usage, x: $0.x + gap, y: $0.y,
                                                      width: $0.width, height: $0.height) : $0 }
        keys += row(y: -1, [(u(0x29), 1)] + (0..<6).map { (u(0x3A + UInt64($0)), 1.0) })
        keys += row(y: -1, x: 7 + gap, (6..<12).map { (u(0x3A + UInt64($0)), 1.0) }
                                       + [(u(0x46), 1), (u(0x4C), 1)])
        keys += row(y: 4, [(u(0xE0), 1.25), (fnPlaceholder, 1), (u(0xE3), 1.25), (u(0xE2), 1.25),
                           (u(0x2C), 5.75), (u(0xE6), 1.25), (u(0xE4), 1.25)])
        keys += arrowCluster(x: 13, y: 4, stacked: true)
        return keys
    }

    private static func numpad(x: Double) -> [KeyRemapLayoutKey] {
        var keys = row(y: 0, x: x, [(u(0x53), 1), (u(0x54), 1), (u(0x55), 1), (u(0x56), 1)])
        keys += row(y: 1, x: x, [(u(0x5F), 1), (u(0x60), 1), (u(0x61), 1)])
        keys.append(key(u(0x57), x: x + 3, y: 1, height: 2))
        keys += row(y: 2, x: x, [(u(0x5C), 1), (u(0x5D), 1), (u(0x5E), 1)])
        keys += row(y: 3, x: x, [(u(0x59), 1), (u(0x5A), 1), (u(0x5B), 1)])
        keys.append(key(u(0x58), x: x + 3, y: 3, height: 2))
        keys += row(y: 4, x: x, [(u(0x62), 2), (u(0x63), 1)])
        return keys
    }
}
