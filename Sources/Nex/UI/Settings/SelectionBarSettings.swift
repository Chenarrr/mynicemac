import SwiftUI

/// Settings › Selection Bar.
///
/// ponytail: English only, like the rest of what this fork adds.
struct SelectionBarSettings: View {
    @AppStorage(DefaultsKey.selectionBarEnabled) private var enabled = true
    @AppStorage(DefaultsKey.selectionBarOnDoubleClick) private var onDoubleClick = true
    @AppStorage(DefaultsKey.selectionBarMaxActions) private var maxActions = 7
    @AppStorage(DefaultsKey.selectionBarExcludedApps) private var excludedRaw = ""

    var body: some View {
        NexSettingsPage(title: "Selection Bar",
                        subtitle: "Select text in any app and what you can do with it appears right above it") {
            NexSettingsGroup("Bar") {
                NexToggleRow(title: "Selection Bar", icon: "text.cursor",
                             subtitle: "Copy, search, look up, open or clean a link, change case, keep on the Shelf",
                             isOn: $enabled)
                NexToggleRow(title: "After a double-click", icon: "cursorarrow.click.2",
                             subtitle: "Also when a word or line is selected with a double or triple click",
                             isOn: $onDoubleClick)
                NexSettingsRow("Actions shown", icon: "square.grid.3x1.below.line.grid.1x2") {
                    NexSegmented(options: [(4, "4"), (5, "5"), (7, "7"), (9, "9")], selection: $maxActions)
                }
            }
            NexSettingsGroup("Not in these apps") {
                AppBundleList(title: "Apps", caption: "The bar never appears over text selected in these apps",
                              addTitle: "Add App…", removeLabel: "Remove",
                              bundleIDs: excluded, onAdd: { add($0) }, onRemove: { remove($0) })
            }
        }
        .onChange(of: enabled) { _, _ in SelectionBarService.shared.sync() }
    }

    private var excluded: [String] {
        excludedRaw.split(separator: ",").map(String.init)
    }

    private func add(_ id: String) {
        guard !excluded.contains(id) else { return }
        excludedRaw = (excluded + [id]).joined(separator: ",")
    }

    private func remove(_ id: String) {
        excludedRaw = excluded.filter { $0 != id }.joined(separator: ",")
    }
}
