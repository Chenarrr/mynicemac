
import Foundation

enum KeepAwakeAutomationCondition: String, CaseIterable, Hashable {
    case externalDisplay
    case power
    case runningApps
    case downloads
}

/// What closing the lid does. Picked once; the menu, the panel and
/// Settings all show and set the same choice.
///
/// ponytail: English only, like the rest of what this fork adds.
enum LidCloseMode: String, CaseIterable, Identifiable {
    /// The Mac sleeps, as macOS does on its own.
    case sleep
    /// It stays awake while an external display is attached, on battery too.
    case display
    /// It stays awake, display or not.
    case always

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sleep: "Sleep"
        case .display: "With a display"
        case .always: "Always"
        }
    }

    /// What closing the lid would do right now, in a few words.
    func now(displayAttached: Bool, closedLidSession: Bool) -> String {
        if closedLidSession { return "Lid closed: stays awake" }
        switch self {
        case .sleep: return "Lid closed: sleeps"
        case .display: return displayAttached ? "Lid closed: stays awake" : "Lid closed: sleeps until a display is attached"
        case .always: return "Lid closed: stays awake"
        }
    }
}

enum KeepAwakeAutomationAction: Equatable {
    case none
    case activate
    case deactivate
}

enum KeepAwakeAutomationSupport {
    private static let screenLockedKey = "CGSSessionScreenIsLocked"

    static func hasExternalDisplay(builtInFlags: [Bool]) -> Bool {
        builtInFlags.contains(false)
    }

    /// Whether lid sleep should be disabled right now: the lid choice says
    /// so, or a closed-lid session (fn+F4) is running. The battery floor
    /// vetoes all of it, so a closed Mac is always allowed to sleep before it
    /// runs flat.
    static func clamshellDesired(mode: LidCloseMode,
                                 closedLidSession: Bool,
                                 externalDisplayConnected: Bool,
                                 batteryBelowLimit: Bool) -> Bool {
        guard !batteryBelowLimit else { return false }
        if closedLidSession { return true }
        switch mode {
        case .sleep: return false
        case .display: return externalDisplayConnected
        case .always: return true
        }
    }

    static func isScreenLocked(sessionDictionary: [String: Any]?) -> Bool {
        guard let value = sessionDictionary?[screenLockedKey] else { return false }
        if let locked = value as? Bool { return locked }
        return (value as? NSNumber)?.boolValue ?? false
    }

    /// A browser writes a download to a temporary file beside the finished
    /// one: Safari's ".download" bundle, Chrome's ".crdownload", Firefox's
    /// ".part". Any of those in the folder means one is still running.
    static func hasDownloadInProgress(fileNames: [String]) -> Bool {
        fileNames.contains { name in
            let lower = name.lowercased()
            return lower.hasSuffix(".download") || lower.hasSuffix(".crdownload") || lower.hasSuffix(".part")
        }
    }

    static func selectedAppsAreRunning(selectedBundleIDs: [String],
                                       runningBundleIDs: [String]) -> Bool {
        guard !selectedBundleIDs.isEmpty else { return false }
        let selected = Set(selectedBundleIDs)
        return runningBundleIDs.contains(where: selected.contains)
    }

    static func matchingConditions(externalDisplayEnabled: Bool,
                                   externalDisplayConnected: Bool,
                                   powerEnabled: Bool,
                                   connectedToPower: Bool,
                                   runningAppsEnabled: Bool,
                                   selectedAppsRunning: Bool,
                                   downloadsEnabled: Bool = false,
                                   downloading: Bool = false) -> Set<KeepAwakeAutomationCondition> {
        var matches = Set<KeepAwakeAutomationCondition>()
        if externalDisplayEnabled, externalDisplayConnected {
            matches.insert(.externalDisplay)
        }
        if powerEnabled, connectedToPower {
            matches.insert(.power)
        }
        if runningAppsEnabled, selectedAppsRunning {
            matches.insert(.runningApps)
        }
        if downloadsEnabled, downloading {
            matches.insert(.downloads)
        }
        return matches
    }

    static func action(featureAvailable: Bool,
                       matchingConditions: Set<KeepAwakeAutomationCondition>,
                       sessionActive: Bool,
                       automaticSessionActive: Bool) -> KeepAwakeAutomationAction {
        guard featureAvailable, !matchingConditions.isEmpty else {
            return automaticSessionActive ? .deactivate : .none
        }
        return sessionActive ? .none : .activate
    }
}
