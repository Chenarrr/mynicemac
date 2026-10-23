import Foundation

/// Everything worth knowing about an installation, and nothing that identifies its owner.
///
/// It takes geometry, counts and flags — never a URL, never a display name — so
/// redaction is structural: there is no field a file name could arrive in.
public struct DiagnosticsReport: Sendable {
    public let version: String
    public let systemVersion: String
    public let displays: [DisplayTarget]
    public let entryCount: Int
    public let variantCount: Int
    public let variantBytes: Int64
    public let rules: PlaybackRules
    public let lockScreenReplacements: Int

    public init(version: String, systemVersion: String, displays: [DisplayTarget],
                entryCount: Int, variantCount: Int, variantBytes: Int64,
                rules: PlaybackRules, lockScreenReplacements: Int) {
        self.version = version
        self.systemVersion = systemVersion
        self.displays = displays
        self.entryCount = entryCount
        self.variantCount = variantCount
        self.variantBytes = variantBytes
        self.rules = rules
        self.lockScreenReplacements = lockScreenReplacements
    }
}

/// Turns a report into something a user can paste into an issue.
public enum Diagnostics {
    public static func text(for report: DiagnosticsReport) -> String {
        var lines = [
            "Wallpaper \(report.version) on macOS \(report.systemVersion)",
            "Displays (\(report.displays.count)):",
        ]
        for display in report.displays {
            lines.append("  • \(display.resolutionLabel)"
                         + (display.supportsHDR ? " — HDR" : " — SDR"))
        }
        lines.append("Library: \(report.entryCount) entries, "
                     + "\(report.variantCount) variants, "
                     + ByteCountFormatter.string(fromByteCount: report.variantBytes,
                                                 countStyle: .file))
        lines.append("Rules: covered=\(report.rules.pauseWhenCovered) "
                     + "lowPower=\(report.rules.pauseInLowPowerMode) "
                     + "battery=\(report.rules.pauseOnBattery) "
                     + "hot=\(report.rules.pauseWhenHot)")
        lines.append("Lock screen replacements: \(report.lockScreenReplacements)")
        return lines.joined(separator: "\n")
    }
}
