import SwiftUI

/// Apps Window Layout leaves alone — Rectangle's "Ignore <app>", as a list.
///
/// ponytail: English only, like the rest of what this fork adds.
struct WindowLayoutIgnoredAppsList: View {
    @State private var apps: [String] = WindowLayoutIgnoredApps.list()

    var body: some View {
        AppBundleList(title: "Ignore these apps",
                      caption: "Shortcuts, the layout menu and edge snapping skip these apps. Their own window management keeps working.",
                      addTitle: "Add an app…",
                      removeLabel: "Remove",
                      bundleIDs: apps,
                      onAdd: { save(apps + [$0]) },
                      onRemove: { bundleID in save(apps.filter { $0 != bundleID }) })
    }

    private func save(_ bundleIDs: [String]) {
        let sanitized = Defaults.sanitizedBundleIdentifierList(bundleIDs)
        UserDefaults.standard.set(sanitized, forKey: DefaultsKey.windowLayoutIgnoredApps)
        apps = sanitized
    }
}
