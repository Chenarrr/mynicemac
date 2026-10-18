import SwiftUI

/// Settings › Edge Rail.
///
/// ponytail: English only, like the rest of what this fork adds.
struct EdgeRailSettings: View {
    @AppStorage(DefaultsKey.edgeRailEnabled) private var enabled = false
    @AppStorage(DefaultsKey.edgeRailSide) private var sideRaw = EdgeRailSide.right.rawValue
    @AppStorage(DefaultsKey.edgeRailVisibility) private var visibilityRaw = EdgeRailVisibility.peek.rawValue
    @AppStorage(DefaultsKey.edgeRailPosition) private var position = 0.5
    @AppStorage(DefaultsKey.edgeRailScale) private var scale = 1.0
    @AppStorage(DefaultsKey.edgeRailItems) private var itemsRaw = EdgeRailItem.defaultList

    private var items: [EdgeRailItem] { EdgeRailItem.parse(itemsRaw) }

    var body: some View {
        NexSettingsPage(title: "Edge Rail",
                        subtitle: "Rings on the side of the screen for your limits and your Mac, details on hover") {
            NexSettingsGroup("Rail") {
                NexToggleRow(title: "Edge Rail", icon: "sidebar.right",
                             subtitle: "Click a ring to open what it measures", isOn: $enabled)
                NexSettingsRow("Side", icon: "arrow.left.and.right") {
                    NexSegmented(options: EdgeRailSide.allCases.map { ($0.rawValue, $0.title) }, selection: $sideRaw)
                }
                NexSettingsRow("Show", icon: "eye", subtitle: "Peek keeps only a thin tab on the edge until you reach it") {
                    NexSegmented(options: EdgeRailVisibility.allCases.map { ($0.rawValue, $0.title) },
                                 selection: $visibilityRaw)
                }
                NexSettingsRow("Height on screen", icon: "arrow.up.and.down") {
                    Slider(value: $position, in: 0...1).frame(width: 200)
                }
                NexSettingsRow("Size", icon: "textformat.size") {
                    Slider(value: $scale, in: 0.7...1.5).frame(width: 200)
                }
            }
            NexSettingsGroup("Rings") {
                ForEach(EdgeRailItem.allCases) { item in
                    NexToggleRow(title: item.title, icon: item.symbol, isOn: binding(item))
                }
            }
        }
        .onChange(of: "\(enabled)\(sideRaw)\(visibilityRaw)\(position)\(scale)\(itemsRaw)") { _, _ in
            EdgeRailService.shared.syncWithPreferences()
        }
    }

    /// Ticking a ring adds it in the rail's own order.
    private func binding(_ item: EdgeRailItem) -> Binding<Bool> {
        Binding {
            items.contains(item)
        } set: { on in
            let chosen = Set(items).union(on ? [item] : []).subtracting(on ? [] : [item])
            itemsRaw = EdgeRailItem.serialize(EdgeRailItem.allCases.filter(chosen.contains))
        }
    }
}
