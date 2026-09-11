import AppIntents

/// Shortcuts actions. The three things automation ever wants from a wallpaper app:
/// set this one, stop while I present, move on.
struct SetWallpaperIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Wallpaper"
    static let description = IntentDescription(
        "Put a wallpaper from your Nexwall library on every display.")

    @Parameter(title: "Name") var name: String

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let model = AppModel.shared else { return .result() }
        guard let entry = model.library.entries.first(where: {
            $0.displayName.compare(name, options: .caseInsensitive) == .orderedSame
        }) else {
            throw $name.needsValueError("No wallpaper called \(name)")
        }
        model.assignToAllDisplays(entryID: entry.id)
        return .result()
    }
}

struct SetPlaybackIntent: AppIntent {
    static let title: LocalizedStringResource = "Play or Pause Wallpapers"
    static let description = IntentDescription("Start or stop Nexwall's playback.")

    @Parameter(title: "Playing") var isPlaying: Bool

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.shared?.setEnabled(isPlaying)
        return .result()
    }
}

struct NextWallpaperIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Wallpaper"
    static let description = IntentDescription("Move every display to the next wallpaper.")

    @MainActor
    func perform() async throws -> some IntentResult {
        AppModel.shared?.rotateNow()
        return .result()
    }
}

struct NexwallShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: NextWallpaperIntent(),
                    phrases: ["Next wallpaper in \(.applicationName)"],
                    shortTitle: "Next Wallpaper",
                    systemImageName: "forward.end.fill")
    }
}
