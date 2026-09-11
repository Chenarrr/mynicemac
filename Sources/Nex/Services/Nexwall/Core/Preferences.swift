import Foundation

public struct Preferences: Codable, Equatable, Sendable {
    /// Display id → library asset id.
    public var assignments: [UInt32: UUID]
    public var rules: PlaybackRules
    public var lockScreenEntryID: String?
    public var isEnabled: Bool
    /// Display id → how that display wants its copy cut.
    public var fits: [UInt32: RenderPlan.Fit]
    public var anchors: [UInt32: RenderPlan.Anchor]
    /// The one entry stretched across every display, if any.
    public var spanningEntryID: UUID?
    /// How often the wallpaper changes by itself.
    public var rotation: RotationSettings
    /// Display id → the light and dark halves of a pair, when one is set.
    public var appearancePairs: [UInt32: AppearancePair]
    /// Off by default: a wallpaper app should not contact a server unasked.
    public var checksForUpdates: Bool
    public var lastUpdateCheck: Date?
    public var hasSeenOnboarding: Bool

    public init(assignments: [UInt32: UUID] = [:],
                rules: PlaybackRules = PlaybackRules(),
                lockScreenEntryID: String? = nil,
                isEnabled: Bool = true,
                fits: [UInt32: RenderPlan.Fit] = [:],
                anchors: [UInt32: RenderPlan.Anchor] = [:],
                spanningEntryID: UUID? = nil,
                rotation: RotationSettings = RotationSettings(),
                appearancePairs: [UInt32: AppearancePair] = [:],
                checksForUpdates: Bool = false,
                lastUpdateCheck: Date? = nil,
                hasSeenOnboarding: Bool = false) {
        self.rotation = rotation
        self.appearancePairs = appearancePairs
        self.checksForUpdates = checksForUpdates
        self.lastUpdateCheck = lastUpdateCheck
        self.hasSeenOnboarding = hasSeenOnboarding
        self.assignments = assignments
        self.rules = rules
        self.lockScreenEntryID = lockScreenEntryID
        self.isEnabled = isEnabled
        self.fits = fits
        self.anchors = anchors
        self.spanningEntryID = spanningEntryID
    }

    /// Every field added after 1.0 decodes as optional, so an older preferences file
    /// keeps loading instead of resetting the user's whole setup.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        assignments = try container.decodeIfPresent([UInt32: UUID].self,
                                                    forKey: .assignments) ?? [:]
        rules = try container.decodeIfPresent(PlaybackRules.self, forKey: .rules)
            ?? PlaybackRules()
        lockScreenEntryID = try container.decodeIfPresent(String.self, forKey: .lockScreenEntryID)
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        fits = try container.decodeIfPresent([UInt32: RenderPlan.Fit].self, forKey: .fits) ?? [:]
        anchors = try container.decodeIfPresent([UInt32: RenderPlan.Anchor].self,
                                                forKey: .anchors) ?? [:]
        spanningEntryID = try container.decodeIfPresent(UUID.self, forKey: .spanningEntryID)
        rotation = try container.decodeIfPresent(RotationSettings.self, forKey: .rotation)
            ?? RotationSettings()
        appearancePairs = try container.decodeIfPresent([UInt32: AppearancePair].self,
                                                        forKey: .appearancePairs) ?? [:]
        checksForUpdates = try container.decodeIfPresent(Bool.self,
                                                         forKey: .checksForUpdates) ?? false
        lastUpdateCheck = try container.decodeIfPresent(Date.self, forKey: .lastUpdateCheck)
        hasSeenOnboarding = try container.decodeIfPresent(Bool.self,
                                                          forKey: .hasSeenOnboarding) ?? false
    }
}

public struct PreferencesStore: Sendable {
    public static var supportDirectory: URL {
        URL(fileURLWithPath: NSHomeDirectory())
            // The folder keeps its original name on purpose: it is where the
            // 4 GB library already lives. Renaming it to match the feature
            // would orphan every wallpaper the person already imported.
            .appendingPathComponent("Library/Application Support/krd.nexdev.motionwall")
    }

    public static var defaultURL: URL {
        supportDirectory.appendingPathComponent("preferences.json")
    }

    let url: URL
    let files: FileStore

    public init(url: URL = PreferencesStore.defaultURL, files: FileStore = DiskFileStore()) {
        self.url = url
        self.files = files
    }

    /// Never throws: a missing or unreadable file simply means "first run".
    public func load() -> Preferences {
        guard let data = try? files.read(url),
              let prefs = try? JSONDecoder().decode(Preferences.self, from: data) else {
            return Preferences()
        }
        return prefs
    }

    public func save(_ prefs: Preferences) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try files.write(try encoder.encode(prefs), to: url)
    }
}
