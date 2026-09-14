import AppKit
import ApplicationServices
import Combine
import CoreGraphics

/// One installed ICC profile a display can be set to.
struct DisplayColorProfile: Identifiable, Equatable {
    /// The profile's file, which is also what identifies it to ColorSync.
    let url: URL
    let name: String

    var id: String { url.path }
}

/// Reads and sets the colour profile of each display, through ColorSync.
///
/// All public API: the installed profiles come from
/// `ColorSyncIterateInstalledProfiles`, the display's own from
/// `ColorSyncDeviceCopyDeviceInfo`, and the change from
/// `ColorSyncDeviceSetCustomProfiles` — the same call System Settings makes
/// when a profile is picked in Displays › Color.
@MainActor
final class DisplayColorProfileService: ObservableObject {
    static let shared = DisplayColorProfileService()

    /// Every display-class profile installed on this Mac, by name.
    @Published private(set) var profiles: [DisplayColorProfile] = []
    /// The profile each display is using now.
    @Published private(set) var current: [CGDirectDisplayID: URL] = [:]
    @Published var lastError: String?

    private init() {}

    func refresh() {
        if profiles.isEmpty { profiles = Self.installedProfiles() }
        var found: [CGDirectDisplayID: URL] = [:]
        for id in Self.onlineDisplays() {
            if let url = Self.currentProfileURL(for: id) { found[id] = url }
        }
        current = found
    }

    /// Sets one display's profile for this user. The profile stays after a
    /// restart, the way the same change in System Settings does.
    @discardableResult
    func apply(_ profile: DisplayColorProfile, to id: CGDirectDisplayID) -> Bool {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else {
            lastError = "That display has no ColorSync identity."
            return false
        }
        let settings: [CFString: Any] = [
            kColorSyncDeviceDefaultProfileID.takeUnretainedValue(): profile.url as CFURL,
            kColorSyncProfileUserScope.takeUnretainedValue(): kCFPreferencesCurrentUser as Any,
        ]
        let applied = ColorSyncDeviceSetCustomProfiles(kColorSyncDisplayDeviceClass.takeUnretainedValue(),
                                                       uuid,
                                                       settings as CFDictionary)
        if applied {
            lastError = nil
            refresh()
        } else {
            lastError = "ColorSync would not take that profile."
        }
        return applied
    }

    // MARK: Reading ColorSync

    /// The profile a display is showing: its own custom one when it has been
    /// given one, and the factory profile otherwise.
    static func currentProfileURL(for id: CGDirectDisplayID) -> URL? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
              let info = ColorSyncDeviceCopyDeviceInfo(
                  kColorSyncDisplayDeviceClass.takeUnretainedValue(), uuid)?
                  .takeRetainedValue() as? [String: Any]
        else { return nil }
        if let custom = info["CustomProfiles"] as? [String: Any],
           let url = custom.values.compactMap({ $0 as? URL }).first {
            return url
        }
        if let factory = info["FactoryProfiles"] as? [String: Any] {
            for value in factory.values {
                if let entry = value as? [String: Any],
                   let url = entry["DeviceProfileURL"] as? URL {
                    return url
                }
            }
        }
        return nil
    }

    /// Every installed profile whose class is "display". A printer or camera
    /// profile would be offered by no one.
    static func installedProfiles() -> [DisplayColorProfile] {
        var found: [DisplayColorProfile] = []
        withUnsafeMutablePointer(to: &found) { pointer in
            ColorSyncIterateInstalledProfiles({ info, context in
                guard let info = info as? [String: Any],
                      let context else { return true }
                // "mntr" — the display class, in the four-character code ICC
                // profiles carry.
                guard (info[kColorSyncProfileClass.takeUnretainedValue() as String] as? String)
                        == (kColorSyncSigDisplayClass.takeUnretainedValue() as String),
                      let url = info[kColorSyncProfileURL.takeUnretainedValue() as String] as? URL
                else { return true }
                let name = (info[kColorSyncProfileDescription.takeUnretainedValue() as String] as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                context.assumingMemoryBound(to: [DisplayColorProfile].self).pointee
                    .append(DisplayColorProfile(url: url, name: name))
                return true
            }, nil, pointer, nil)
        }
        // One entry per file, ordered the way a person reads a list.
        var seen = Set<String>()
        return found.filter { seen.insert($0.id).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func onlineDisplays() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }
}
