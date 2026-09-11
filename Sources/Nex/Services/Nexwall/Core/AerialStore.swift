import Foundation

public enum AerialStoreError: Error, Equatable {
    case noDownloadedVideo(String)
    case missingBackup(String)
    case manifestUnavailable
}

/// Reads and — carefully — writes macOS's aerial wallpaper store.
///
/// Apple provides no API for custom lock screen video. The only working route is
/// replacing the video file of an aerial the user has already downloaded. Every
/// write here is preceded by a backup of Apple's original, and `restore` must
/// always be able to undo it.
public struct AerialStore: Sendable {
    /// macOS 26 keeps aerials in the user's own Application Support, no sudo needed.
    /// Older systems used /Library/Application Support/com.apple.idleassetsd.
    public static var defaultRoot: URL {
        URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support/com.apple.wallpaper/aerials")
    }

    public static var backupRoot: URL {
        URL(fileURLWithPath: NSHomeDirectory())
            // The folder keeps its original name on purpose: it is where the
            // 4 GB library already lives. Renaming it to match the feature
            // would orphan every wallpaper the person already imported.
            .appendingPathComponent("Library/Application Support/krd.nexdev.motionwall")
            .appendingPathComponent("aerial-backups")
    }

    let root: URL
    let backups: URL
    let files: FileStore

    public init(root: URL = AerialStore.defaultRoot,
                backups: URL = AerialStore.backupRoot,
                files: FileStore = DiskFileStore()) {
        self.root = root
        self.backups = backups
        self.files = files
    }

    public var manifestURL: URL { root.appendingPathComponent("manifest/entries.json") }

    public func videoURL(for id: String) -> URL {
        root.appendingPathComponent("videos/\(id).mov")
    }

    public func backupURL(for id: String) -> URL {
        backups.appendingPathComponent("\(id).mov")
    }

    /// True when macOS has an aerials manifest at all.
    public var isAvailable: Bool { files.exists(manifestURL) }

    /// Aerials the user has actually downloaded — the only ones we can replace.
    public func installedEntries() throws -> [AerialEntry] {
        guard files.exists(manifestURL) else { throw AerialStoreError.manifestUnavailable }
        let data = try files.read(manifestURL)
        return try AerialManifest.parse(data)
            .filter { files.exists(videoURL(for: $0.id)) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func isReplaced(entryID id: String) throws -> Bool {
        files.exists(backupURL(for: id))
    }

    public func install(video: URL, forEntry id: String) throws {
        let target = videoURL(for: id)
        guard files.exists(target) else { throw AerialStoreError.noDownloadedVideo(id) }

        // Back up Apple's original exactly once, before the first overwrite. A second
        // install must not clobber the backup with our own previous replacement.
        let backup = backupURL(for: id)
        if !files.exists(backup) {
            try files.copy(from: target, to: backup)
        }
        try files.copy(from: video, to: target)
    }

    public func restore(entryID id: String) throws {
        let backup = backupURL(for: id)
        guard files.exists(backup) else { throw AerialStoreError.missingBackup(id) }
        try files.copy(from: backup, to: videoURL(for: id))
        try files.remove(backup)
    }

    /// Every entry ID Nexwall currently has a backup for.
    public func replacedEntryIDs() -> [String] {
        (try? files.contentsOfDirectory(backups))?
            .filter { $0.pathExtension == "mov" }
            .map { $0.deletingPathExtension().lastPathComponent } ?? []
    }
}
