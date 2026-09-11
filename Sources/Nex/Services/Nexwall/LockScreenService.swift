import Foundation
import Observation

/// Drives the opt-in lock screen mode: render at aerial resolution, back up Apple's
/// file, install, restart the wallpaper agents.
@MainActor
@Observable
final class LockScreenService {
    /// Aerial resolution macOS ships its own assets at.
    static let aerialTarget = DisplayTarget(id: 0, name: "Aerial",
                                           pixelWidth: 3840, pixelHeight: 2160)

    private let store = AerialStore()
    private let transcoder = Transcoder()

    var entries: [AerialEntry] = []
    var replacedIDs: Set<String> = []
    var isAvailable = false

    func refresh() {
        isAvailable = store.isAvailable
        entries = (try? store.installedEntries()) ?? []
        replacedIDs = Set(store.replacedEntryIDs())
    }

    func isReplaced(_ entry: AerialEntry) -> Bool {
        replacedIDs.contains(entry.id)
    }

    func backupURL(for entry: AerialEntry) -> URL {
        store.backupURL(for: entry.id)
    }

    /// Renders `source` to 4K, loops it past the slot's last point of interest, then
    /// installs it over that aerial's video file.
    func install(source: URL,
                 into entry: AerialEntry,
                 progress: @Sendable @escaping (Double) -> Void) async throws {
        let probed = try await MediaProbe.probe(source)
        let plan = RenderPlan.plan(asset: probed, for: Self.aerialTarget)

        let staging = PreferencesStore.supportDirectory
            .appendingPathComponent("lockscreen/\(entry.id).mov")
        try FileManager.default.createDirectory(at: staging.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)

        // macOS seeks to the manifest's points of interest when it starts a wallpaper.
        // A video shorter than the last one renders black on those wakes.
        try await transcoder.render(source: source,
                                   plan: plan,
                                   minimumDuration: entry.requiredDuration,
                                   to: staging,
                                   progress: progress)

        try store.install(video: staging, forEntry: entry.id)
        try? FileManager.default.removeItem(at: staging)
        Self.restartWallpaperAgents()
        refresh()
    }

    func restore(_ entry: AerialEntry) throws {
        try store.restore(entryID: entry.id)
        Self.restartWallpaperAgents()
        refresh()
    }

    /// The agents cache the decoded asset; they must be restarted to pick up new bytes.
    static func restartWallpaperAgents() {
        for name in ["idleassetsd", "WallpaperAgent"] {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
            process.arguments = [name]
            process.standardError = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            try? process.run()
        }
    }
}
