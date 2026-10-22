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
    ///
    /// The change is made by a short-lived copy of Nex, not by Nex itself:
    /// the window server stops the whole process (an assertion, not an error)
    /// on a profile it cannot use for a display, and that must cost a failed
    /// change, never the app.
    func apply(_ profile: DisplayColorProfile, to id: CGDirectDisplayID) {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
              let uuidString = CFUUIDCreateString(nil, uuid) as String?,
              let executable = Bundle.main.executablePath else {
            lastError = "That display has no ColorSync identity."
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = BoundedProcessRunner.run(executable, [Self.childFlag, uuidString, profile.url.path],
                                                  timeout: 8, maxOutputBytes: 4096)
            // ColorSync keeps the choice even when the window server then
            // refuses it, and would offer it again at every login: a failed
            // change goes back to the display's own profile.
            if result.status != 0 || result.timedOut {
                _ = BoundedProcessRunner.run(executable, [Self.resetFlag, uuidString],
                                             timeout: 8, maxOutputBytes: 4096)
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let service = DisplayColorProfileService.shared
                    service.lastError = result.status == 0 && !result.timedOut
                        ? nil : "macOS would not use \(profile.name) for this display."
                    service.refresh()
                }
            }
        }
    }

    private static let childFlag = "--set-display-profile"
    private static let resetFlag = "--reset-display-profile"

    /// The child's side of `apply`: `Nex --set-display-profile <uuid> <path>`
    /// sets the profile, `Nex --reset-display-profile <uuid>` puts the
    /// display's own back; each exits 0 when ColorSync took it.
    nonisolated static func runIfRequestedAndExit() {
        let arguments = CommandLine.arguments
        let setting = arguments.firstIndex(of: childFlag)
        guard let index = setting ?? arguments.firstIndex(of: resetFlag), arguments.count > index + 1 else { return }
        guard let uuid = CFUUIDCreateFromString(nil, arguments[index + 1] as CFString) else { exit(2) }
        // Display colour goes through the window server, which a process
        // only talks to once it has an application object.
        _ = NSApplication.shared
        let display = kColorSyncDisplayDeviceClass.takeUnretainedValue()
        var settings: [CFString: Any] = [kColorSyncProfileUserScope.takeUnretainedValue(): kCFPreferencesCurrentUser as Any]
        if setting != nil, arguments.count > index + 2 {
            settings[kColorSyncDeviceDefaultProfileID.takeUnretainedValue()] = URL(fileURLWithPath: arguments[index + 2]) as CFURL
        } else {
            // Every custom profile set to null: the factory one shows again.
            let info = ColorSyncDeviceCopyDeviceInfo(display, uuid)?.takeRetainedValue() as? [String: Any]
            for key in ((info?["CustomProfiles"] as? [String: Any]) ?? [:]).keys { settings[key as CFString] = kCFNull }
        }
        exit(ColorSyncDeviceSetCustomProfiles(display, uuid, settings as CFDictionary) ? 0 : 1)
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

    /// Every installed profile whose class is "display" and whose colours are
    /// RGB. A printer or camera profile would be offered by no one, and a
    /// display profile in grey is one macOS refuses for a screen outright.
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
                      (info[kColorSyncProfileColorSpace.takeUnretainedValue() as String] as? String)
                        == (kColorSyncSigRgbData.takeUnretainedValue() as String),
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
