import AppKit

/// One Nex at a time. A second one doubles every menu bar icon and fights the
/// first over event taps. The copy in /Applications always stays; a staged
/// build or the Developer variant opened beside it quits at once. Otherwise
/// the newest launch wins, so an update that relaunches before the old copy
/// has quit still takes over.
enum SingleInstance {
    static let bundleIDs = ["com.nex.app", "com.nex.app.dev"]

    static func claim() {
        let me = ProcessInfo.processInfo.processIdentifier
        let others = bundleIDs
            .flatMap(NSRunningApplication.runningApplications(withBundleIdentifier:))
            .filter { $0.processIdentifier != me }
        guard !others.isEmpty else { return }
        if !isInstalled(Bundle.main.bundleURL), others.contains(where: { isInstalled($0.bundleURL) }) {
            exit(EXIT_SUCCESS)
        }
        others.forEach { $0.terminate() }
        // A copy that ignores the polite request (hung, mid-launch) goes anyway.
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            others.filter { !$0.isTerminated }.forEach { $0.forceTerminate() }
        }
    }

    static func isInstalled(_ url: URL?) -> Bool {
        url?.resolvingSymlinksInPath().path.hasPrefix("/Applications/") == true
    }
}
