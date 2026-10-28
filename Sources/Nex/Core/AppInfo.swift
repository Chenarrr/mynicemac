
import Foundation

/// Static identity of the app, shared by UI, notifications and tooling.
enum AppInfo {
    static let name = "Nex"
    static let copyright = "© 2026 Nex"
    static let websiteURL = URL(string: "https://nex.dev")!
    /// Where this copy of Nex comes from: the `NexRepositoryURL` key in its
    /// Info.plist (build.sh sets it from `NEX_REPOSITORY_URL`), so a fork's
    /// updates, issues and links point at the fork. Every other link derives
    /// from this one.
    static let repositoryURL: URL = {
        if let value = Bundle.main.object(forInfoDictionaryKey: "NexRepositoryURL") as? String,
           let url = URL(string: value), url.scheme == "https" { return url }
        return URL(string: "https://github.com/Chenarrr/mynicemac")!
    }()
    /// Where a bug report or feature request goes: an issue on the repository,
    /// prefilled by `FeedbackService`. Nothing is posted to any other server.
    static var newIssueURL: URL { repositoryURL.appendingPathComponent("issues/new") }
    /// The repository as GitHub's API names it: owner/name.
    static var repositoryPath: String {
        repositoryURL.pathComponents.filter { $0 != "/" }.prefix(2).joined(separator: "/")
    }

    /// The bundle version. The fallback only applies to the bare binary
    /// (e.g. `--selftest`), never the shipped app, which reads its Info.plist.
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    /// True for the local "Nex (Developer)" build (bundle id ends in `.dev`).
    /// It is never published and never auto-updates; all work is tested here first.
    static var isDeveloperBuild: Bool {
        (Bundle.main.bundleIdentifier ?? "").hasSuffix(".dev")
    }

    /// True when the current version is a pre-release (e.g. 0.23.4-beta.1 or 0.23.4-rc.1).
    static var isBeta: Bool {
        if isDeveloperBuild && UserDefaults.standard.bool(forKey: DefaultsKey.simulateBetaUI) {
            return true
        }
        let v = version.lowercased()
        return v.contains("-beta") || v.contains("-rc") || v.contains("-alpha")
    }

    /// The git commit a Developer build was compiled from, e.g. "ed2ebba · 2026-06-15 21:30"
    /// (or with a "-dirty" suffix on the SHA for uncommitted changes). build.sh stamps
    /// this into the Developer bundle only, so you can confirm at a glance that the
    /// running dev app matches the source you are about to change. nil in the official app.
    static var buildCommit: String? {
        Bundle.main.object(forInfoDictionaryKey: "NexBuildCommit") as? String
    }
}
