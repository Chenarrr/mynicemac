import Foundation

/// One gauge on the Edge Rail. Raw values are stored in a comma list, so
/// cases can be added but never renamed.
enum EdgeRailItem: String, CaseIterable, Identifiable {
    case claude, codex, cpu, memory, battery, disk

    var id: String { rawValue }

    var title: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .cpu: "CPU"
        case .memory: "Memory"
        case .battery: "Battery"
        case .disk: "Disk"
        }
    }

    var symbol: String {
        switch self {
        case .claude: "sparkle"
        case .codex: "chevron.left.forwardslash.chevron.right"
        case .cpu: "cpu.fill"
        case .memory: "memorychip.fill"
        case .battery: "battery.100percent"
        case .disk: "internaldrive.fill"
        }
    }

    /// Ring colours, each its own so a glance tells them apart.
    var hex: UInt32 {
        switch self {
        case .claude: 0xE8743B
        case .codex: 0x22C55E
        case .cpu: 0x3B82F6
        case .memory: 0xA855F7
        case .battery: 0xEAB308
        case .disk: 0x14B8A6
        }
    }

    static let defaultList = "claude,codex,cpu,memory,battery"

    static func parse(_ raw: String?) -> [EdgeRailItem] {
        var seen = Set<EdgeRailItem>()
        return (raw ?? defaultList).split(separator: ",").compactMap {
            guard let item = EdgeRailItem(rawValue: String($0)), seen.insert(item).inserted else { return nil }
            return item
        }
    }

    static func serialize(_ items: [EdgeRailItem]) -> String {
        items.map(\.rawValue).joined(separator: ",")
    }
}

enum EdgeRailSide: String, CaseIterable, Identifiable {
    case right, left
    var id: String { rawValue }
    var title: String { self == .right ? "Right" : "Left" }
}

enum EdgeRailVisibility: String, CaseIterable, Identifiable {
    /// A thin tab until the pointer reaches it.
    case peek
    case always
    var id: String { rawValue }
    var title: String { self == .peek ? "Peek on hover" : "Always shown" }
}

/// One gauge's reading: the ring's fill and what the callout says.
struct EdgeRailReading: Equatable {
    var fraction: Double?
    var headline: String
    /// Rows for the callout: a label, a value, an optional bar.
    var rows: [Row] = []

    struct Row: Equatable {
        var label: String
        var value: String
        var fraction: Double?
    }

    var percentText: String {
        fraction.map { "\(Int(($0 * 100).rounded()))%" } ?? "–"
    }

    static func clamp(_ value: Double) -> Double { min(1, max(0, value)) }
}
