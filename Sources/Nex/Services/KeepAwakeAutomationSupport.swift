
import Foundation

enum KeepAwakeAutomationCondition: String, CaseIterable, Hashable {
    case externalDisplay
    case power
    case runningApps
    case downloads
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

    /// Whether lid sleep should be disabled right now. One preference, two
    /// reasons to honour it: an external display is attached (so the lid can
    /// close and that display keeps going, on battery as well as on the
    /// charger), or a Keep Awake session is running. The battery floor vetoes
    /// both, so a closed Mac is always allowed to sleep before it runs flat.
    static func clamshellDesired(preference: Bool,
                                 sessionActive: Bool,
                                 sessionPaused: Bool,
                                 externalDisplayConnected: Bool,
                                 batteryBelowLimit: Bool) -> Bool {
        guard preference, !batteryBelowLimit else { return false }
        return externalDisplayConnected || (sessionActive && !sessionPaused)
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
