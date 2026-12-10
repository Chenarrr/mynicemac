import Foundation

/// One ring: a gauge (a live value) or a shortcut into a panel section. The
/// Edge Rail and the notch each pick their own rings from this list. Raw
/// values are stored in comma lists, so cases can be added but never renamed.
enum RingGauge: String, CaseIterable, Identifiable {
    // Limits
    case claude, codex
    // The Mac
    case cpu, gpu, memory, battery, disk, network, cpuTemp, fan
    // Live
    case volume, keepAwake, media, focus
    // Shortcuts into the menu panel
    case display, mixer, utilities, controls, toggles, nexwall
    // Everyday
    case clock, date, nextEvent, weather, devices, uptime, clipboard, shelf, recording

    var id: String { rawValue }

    var title: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .memory: "Memory"
        case .battery: "Battery"
        case .disk: "Disk"
        case .network: "Network"
        case .cpuTemp: "CPU temperature"
        case .fan: "Fan"
        case .volume: "Volume"
        case .keepAwake: "Keep Awake"
        case .media: "Music"
        case .focus: "Focus timer"
        case .display: "Displays"
        case .mixer: "Mixer"
        case .utilities: "Tools"
        case .controls: "Controls"
        case .toggles: "Quick toggles"
        case .nexwall: "Wallpaper"
        case .clock: "Clock"
        case .date: "Date"
        case .nextEvent: "Next event"
        case .weather: "Weather"
        case .devices: "AirPods and devices"
        case .uptime: "Uptime"
        case .clipboard: "Clipboard"
        case .shelf: "Shelf"
        case .recording: "Screen recording"
        }
    }

    var symbol: String {
        switch self {
        case .claude: "sparkle"
        case .codex: "chevron.left.forwardslash.chevron.right"
        case .cpu: "cpu.fill"
        case .gpu: "square.stack.3d.up.fill"
        case .memory: "memorychip.fill"
        case .battery: "battery.100percent"
        case .disk: "internaldrive.fill"
        case .network: "arrow.down.circle.fill"
        case .cpuTemp: "thermometer.medium"
        case .fan: "fanblades.fill"
        case .volume: "speaker.wave.2.fill"
        case .keepAwake: "cup.and.saucer.fill"
        case .media: "music.note"
        case .focus: "timer"
        case .display: "sun.max.fill"
        case .mixer: "dial.medium.fill"
        case .utilities: "square.grid.2x2.fill"
        case .controls: "slider.vertical.3"
        case .toggles: "power.circle.fill"
        case .nexwall: "photo.on.rectangle.angled"
        case .clock: "clock"
        case .date: "calendar"
        case .nextEvent: "calendar.badge.clock"
        case .weather: "cloud.sun.fill"
        case .devices: "airpodspro"
        case .uptime: "power"
        case .clipboard: "doc.on.clipboard"
        case .shelf: "tray.full"
        case .recording: "record.circle"
        }
    }

    /// The section a click opens; nil when the ring acts by itself.
    var panelSection: PanelSectionID? {
        switch self {
        case .display: .brightness
        case .mixer: .mixer
        case .utilities: .utilities
        case .controls: .controls
        case .toggles: .toggles
        case .nexwall: .nexwall
        case .network: .network
        case .gpu, .fan, .cpuTemp: .system
        default: nil
        }
    }

    /// A shortcut has no value; its ring is a plain button.
    var isShortcut: Bool {
        switch self {
        case .display, .mixer, .utilities, .controls, .toggles, .nexwall: true
        default: false
        }
    }

    var needsSystemMonitor: Bool {
        switch self {
        case .cpu, .gpu, .memory, .battery, .network, .cpuTemp, .fan, .devices: true
        default: false
        }
    }

    /// Which end of the reading turns orange, then red.
    var toneRule: NexTone.Rule {
        switch self {
        case .claude, .codex, .cpu, .gpu, .memory, .disk, .cpuTemp, .fan: .high
        case .battery, .devices: .low
        default: .none
        }
    }

    /// Colours for the custom mode, each its own so a glance tells them apart.
    var defaultHex: UInt32 {
        switch self {
        case .claude: 0xE8743B
        case .codex: 0x22C55E
        case .cpu: 0x3B82F6
        case .gpu: 0x06B6D4
        case .memory: 0xA855F7
        case .battery: 0xEAB308
        case .disk: 0x14B8A6
        case .network: 0x0EA5E9
        case .cpuTemp: 0xEF4444
        case .fan: 0x94A3B8
        case .volume: 0xF472B6
        case .keepAwake: 0xF59E0B
        case .media: 0xEC4899
        case .focus: 0x84CC16
        case .display, .mixer, .utilities, .controls, .toggles, .nexwall: 0x7C5CFF
        case .clock, .date, .uptime: 0xE5E7EB
        case .nextEvent: 0xF43F5E
        case .weather: 0x38BDF8
        case .devices: 0x10B981
        case .clipboard, .shelf: 0xA3A3A3
        case .recording: 0xEF4444
        }
    }

    /// A ring shows only while what it reads from is installed; reading it
    /// otherwise would wake a feature someone removed. Lists keep the ring,
    /// so it is back where it was once the feature returns.
    var isAvailable: Bool {
        switch self {
        case .claude: AppFeature.claudeUsage.isAvailable
        case .cpu, .cpuTemp, .fan: AppFeature.monitorCPU.isAvailable
        case .gpu: AppFeature.monitorGPU.isAvailable
        case .memory: AppFeature.monitorMemory.isAvailable
        case .battery: AppFeature.monitorPower.isAvailable
        case .disk: AppFeature.monitorDisk.isAvailable
        case .network: AppFeature.monitorNetwork.isAvailable
        case .keepAwake: AppFeature.keepAwake.isAvailable
        case .media, .focus, .nextEvent: AppFeature.notch.isAvailable
        case .clipboard: AppFeature.clipboardHistory.isAvailable
        case .shelf: AppFeature.shelf.isAvailable
        case .recording: AppFeature.screenRecorder.isAvailable
        case .display, .mixer, .utilities, .controls, .toggles, .nexwall: panelSection?.isAvailable ?? true
        case .codex, .volume, .clock, .date, .weather, .devices, .uptime: true
        }
    }

    /// The saved list as a surface draws it: only the rings that can show.
    static func shown(_ raw: String?, fallback: String) -> [RingGauge] {
        parse(raw, fallback: fallback).filter(\.isAvailable)
    }

    static let railDefault = "claude,codex,cpu,memory,battery"
    static let notchDefault = "claude,cpu,memory,battery,volume"

    static func parse(_ raw: String?, fallback: String) -> [RingGauge] {
        var seen = Set<RingGauge>()
        return (raw ?? fallback).split(separator: ",").compactMap {
            guard let gauge = RingGauge(rawValue: String($0)), seen.insert(gauge).inserted else { return nil }
            return gauge
        }
    }

    static func serialize(_ gauges: [RingGauge]) -> String {
        gauges.map(\.rawValue).joined(separator: ",")
    }

    /// Takes one ring out of a saved list, for Remove in a right-click menu.
    static func remove(_ gauge: RingGauge, from key: String, fallback: String) {
        let defaults = UserDefaults.standard
        defaults.set(serialize(parse(defaults.string(forKey: key), fallback: fallback).filter { $0 != gauge }), forKey: key)
    }
}

/// How rings are coloured: plain white (the default), all in the accent, or
/// each in a colour the person picked. Near a limit every mode turns orange,
/// then red.
enum RingColorMode: String, CaseIterable, Identifiable {
    case mono, accent, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .mono: "Plain"
        case .accent: "Accent"
        case .custom: "Each its own"
        }
    }
}

/// Colours the person picked, stored as "cpu:3B82F6,claude:E8743B".
enum RingColors {
    static func decode(_ raw: String?) -> [RingGauge: UInt32] {
        var colors: [RingGauge: UInt32] = [:]
        for pair in (raw ?? "").split(separator: ",") {
            let parts = pair.split(separator: ":")
            guard parts.count == 2, let gauge = RingGauge(rawValue: String(parts[0])),
                  let value = UInt32(parts[1], radix: 16) else { continue }
            colors[gauge] = value
        }
        return colors
    }

    static func encode(_ colors: [RingGauge: UInt32]) -> String {
        RingGauge.allCases.compactMap { gauge in
            colors[gauge].map { "\(gauge.rawValue):\(String(format: "%06X", $0))" }
        }.joined(separator: ",")
    }

    static func hex(for gauge: RingGauge, raw: String?) -> UInt32 {
        decode(raw)[gauge] ?? gauge.defaultHex
    }
}

/// One ring's reading: the fill, the short text under the ring, and the
/// rows of the card beside it.
struct RingReading: Equatable {
    var fraction: Double?
    var headline: String
    /// Under the ring; nil shows the fraction as a percentage.
    var short: String?
    var rows: [Row] = []

    struct Row: Equatable {
        var label: String
        var value: String
        var fraction: Double?
    }

    var shortText: String {
        short ?? fraction.map { "\(Int(($0 * 100).rounded()))%" } ?? "–"
    }

    static func clamp(_ value: Double) -> Double { min(1, max(0, value)) }

    /// Network speed on a log scale: 1 KB/s is empty, 100 MB/s is full.
    static func speedFraction(_ bytesPerSecond: Double) -> Double {
        guard bytesPerSecond > 1000 else { return 0 }
        return clamp((log10(bytesPerSecond) - 3) / 5)
    }

    static func compactSpeed(_ bytesPerSecond: Double) -> String {
        switch bytesPerSecond {
        case ..<1000: "0K"
        case ..<1_000_000: "\(Int(bytesPerSecond / 1000))K"
        case ..<10_000_000: String(format: "%.1fM", locale: .current, bytesPerSecond / 1_000_000)
        default: "\(Int(bytesPerSecond / 1_000_000))M"
        }
    }
}

/// How one ring is drawn.
enum RingStyle: String, Codable, CaseIterable, Identifiable {
    /// An arc filling around the symbol.
    case ring
    /// The value itself, large, in a plain circle.
    case value
    /// Only the symbol.
    case icon
    var id: String { rawValue }
    var title: String {
        switch self {
        case .ring: "Ring"
        case .value: "Number"
        case .icon: "Icon"
        }
    }
}

/// What one ring does and looks like past its defaults: a click and an
/// ⌥-click picked from every action Nex has, and its style. A ring with no
/// entry keeps what it stands for.
struct RingPref: Codable, Equatable {
    var click: RadialMenuItem?
    var altClick: RadialMenuItem?
    var style: RingStyle?

    var isEmpty: Bool { click == nil && altClick == nil && style == nil }
}

/// The prefs, stored as JSON keyed by ring. Entries are read one by one, so
/// one that no longer decodes drops alone instead of taking the rest along.
enum RingPrefs {
    static func decode(_ raw: String?) -> [RingGauge: RingPref] {
        guard let data = raw?.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        var prefs: [RingGauge: RingPref] = [:]
        for (key, value) in object {
            guard let gauge = RingGauge(rawValue: key),
                  let entry = try? JSONSerialization.data(withJSONObject: value),
                  let pref = try? JSONDecoder().decode(RingPref.self, from: entry) else { continue }
            prefs[gauge] = pref
        }
        return prefs
    }

    static func encode(_ prefs: [RingGauge: RingPref]) -> String {
        let kept = Dictionary(uniqueKeysWithValues: prefs.filter { !$0.value.isEmpty }.map { ($0.key.rawValue, $0.value) })
        guard let data = try? JSONEncoder().encode(kept) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}
