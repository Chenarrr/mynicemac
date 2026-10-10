
import AppKit
import UniformTypeIdentifiers

/// Settings backup: writes the exportable preferences to a plist and brings
/// one back in. Importing replaces the current preferences and relaunches, so
/// every service, panel and status item comes back from a clean state instead
/// of chasing 25 live re-syncs.
enum SettingsBackup {
    /// Shows the save panel and writes the file. nil = user cancelled.
    @discardableResult
    static func runExportPanel() -> Bool? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Nex Settings.plist"
        panel.allowedContentTypes = [.propertyList]
        panel.canCreateDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        ScratchpadService.shared.prepareForSettingsBackup()
        let defaults = UserDefaults.standard
        // object(forKey:) sees through to registered defaults, so the file is
        // a complete snapshot: importing it reproduces this exact setup even
        // where the user never touched a control.
        let payload = SettingsBackupSupport.payload(appVersion: AppInfo.version) {
            defaults.object(forKey: $0)
        }
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: payload,
                                                          format: .xml,
                                                          options: 0)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// Saves the current settings under a name, replacing a profile of the
    /// same name. Returns false when the file could not be written.
    @discardableResult
    static func saveProfile(named name: String) -> Bool {
        guard let fileName = SettingsProfileSupport.fileName(for: name),
              let directory = profilesDirectory else { return false }
        PrivateFileStore.createDirectory(at: directory)
        ScratchpadService.shared.prepareForSettingsBackup()
        let defaults = UserDefaults.standard
        let payload = SettingsBackupSupport.payload(appVersion: AppInfo.version) {
            defaults.object(forKey: $0)
        }
        guard let data = try? PropertyListSerialization.data(fromPropertyList: payload,
                                                             format: .xml,
                                                             options: 0) else { return false }
        return PrivateFileStore.write(data, to: directory.appendingPathComponent(fileName))
    }

    /// Every saved profile, by name, in the order a person reads them.
    static func profiles() -> [String] {
        guard let directory = profilesDirectory,
              let files = try? FileManager.default.contentsOfDirectory(atPath: directory.path)
        else { return [] }
        return files.compactMap(SettingsProfileSupport.name(fromFileName:))
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// iCloud Drive's folder, nil when the Mac is not signed in to iCloud Drive.
    /// A plain file in that folder syncs to every Mac on the account with no
    /// entitlement, so a second Mac is one click from this setup.
    static var iCloudFile: URL? {
        let drive = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        guard FileManager.default.fileExists(atPath: drive.path) else { return nil }
        return drive.appendingPathComponent("Nex", isDirectory: true)
            .appendingPathComponent("Nex Settings.plist")
    }

    /// Writes the current settings to iCloud Drive. False when iCloud Drive is
    /// off or the write failed.
    @discardableResult
    static func saveToICloud() -> Bool {
        guard let url = iCloudFile else { return false }
        ScratchpadService.shared.prepareForSettingsBackup()
        let defaults = UserDefaults.standard
        let payload = SettingsBackupSupport.payload(appVersion: AppInfo.version) {
            defaults.object(forKey: $0)
        }
        guard let data = try? PropertyListSerialization.data(fromPropertyList: payload,
                                                             format: .xml,
                                                             options: 0) else { return false }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// The settings another Mac saved to iCloud Drive; nil when there are none
    /// (or the file is still downloading).
    static func settingsFromICloud() -> [String: Any]? {
        guard let url = iCloudFile, FileManager.default.fileExists(atPath: url.path)
        else { return nil }
        return readSettings(at: url)
    }

    /// Switches to a profile: the same replace-and-relaunch an import does.
    @discardableResult
    static func applyProfile(named name: String) -> Bool {
        guard let url = profileURL(named: name),
              let settings = readSettings(at: url) else { return false }
        applyAndRelaunch(settings: settings)
        return true
    }

    @discardableResult
    static func deleteProfile(named name: String) -> Bool {
        guard let url = profileURL(named: name) else { return false }
        return (try? FileManager.default.removeItem(at: url)) != nil
    }

    static func profileURL(named name: String) -> URL? {
        guard let fileName = SettingsProfileSupport.fileName(for: name),
              let directory = profilesDirectory else { return nil }
        return directory.appendingPathComponent(fileName)
    }

    /// Profiles hold every preference, so they live with the app's own private
    /// files rather than anywhere a person browses by accident.
    private static var profilesDirectory: URL? {
        PrivateFileStore.containerURL?.appendingPathComponent("Profiles", isDirectory: true)
    }

    /// Shows the open panel; nil = user cancelled.
    static func runImportPanel() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.propertyList, .xml]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    /// Reads and validates a backup; nil when the file is not one of ours.
    static func readSettings(at url: URL) -> [String: Any]? {
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                url.stopAccessingSecurityScopedResource()
            }
        }
        var coordinatedData: Data?
        let coordinator = NSFileCoordinator()
        var error: NSError?
        coordinator.coordinate(readingItemAt: url, options: .withoutChanges, error: &error) { readURL in
            coordinatedData = try? Data(contentsOf: readURL)
        }
        guard let data = coordinatedData ?? (try? Data(contentsOf: url)),
              let payload = try? PropertyListSerialization.propertyList(from: data,
                                                                        options: [],
                                                                        format: nil) as? [String: Any]
        else { return nil }
        return SettingsBackupSupport.sanitizedSettings(from: payload)
    }

    /// Clears the exportable keys (unset ones fall back to their registered
    /// defaults), writes the file's values and relaunches.
    static func applyAndRelaunch(settings: [String: Any]) {
        ScratchpadService.shared.prepareForSettingsRestore()
        let defaults = UserDefaults.standard
        let localRecorderPresets = defaults.data(forKey: DefaultsKey.recorderEditorPresets)
        // A backup carries only the portable half of an exception list: the
        // path of a program that is not an app is authority on one Mac and is
        // filtered out on export. The clear below covers every
        // exported key, so without carrying that half across by hand, applying
        // a backup would delete those entries outright -- including on the Mac
        // the file was written on, where nothing about them was ever wrong.
        let carried = MouseExceptionScope.allCases.reduce(into: [String: [String]]()) { out, scope in
            out[scope.defaultsKey] = SettingsBackupSupport.pathIdentities(
                in: defaults.stringArray(forKey: scope.defaultsKey) ?? [])
        }
        for key in SettingsBackupSupport.exportKeys() {
            defaults.removeObject(forKey: key)
        }
        for (key, value) in settings {
            defaults.set(value, forKey: key)
        }
        if let restored = settings[DefaultsKey.recorderEditorPresets] as? Data {
            defaults.set(SettingsBackupSupport.preservingLocalPresetImages(
                restored: restored, local: localRecorderPresets), forKey: DefaultsKey.recorderEditorPresets)
        }
        for (key, paths) in carried where !paths.isEmpty {
            defaults.set(SettingsBackupSupport.restoredExceptionList(
                restored: defaults.stringArray(forKey: key) ?? [],
                carried: paths), forKey: key)
        }
        FeatureRuntime.shared.relaunchApp()
    }
}
