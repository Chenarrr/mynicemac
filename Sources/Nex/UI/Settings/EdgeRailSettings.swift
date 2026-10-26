import SwiftUI

/// Settings › Edge Rail.
///
/// ponytail: English only, like the rest of what this fork adds.
struct EdgeRailSettings: View {
    @AppStorage(DefaultsKey.edgeRailEnabled) private var enabled = false
    @AppStorage(DefaultsKey.edgeRailSide) private var sideRaw = EdgeRailSide.right.rawValue
    @AppStorage(DefaultsKey.edgeRailVisibility) private var visibilityRaw = EdgeRailVisibility.peek.rawValue
    @AppStorage(DefaultsKey.edgeRailBackground) private var lookRaw = NexInkLook.app.rawValue
    @AppStorage(DefaultsKey.edgeRailScreen) private var screenRaw = NotchScreenChoice.main.rawValue
    @AppStorage(DefaultsKey.edgeRailPosition) private var position = 0.5
    @AppStorage(DefaultsKey.edgeRailScale) private var scale = 1.0
    @AppStorage(DefaultsKey.ringThickness) private var thickness = 3.5
    @AppStorage(DefaultsKey.edgeRailShowValues) private var showValues = true
    @AppStorage(DefaultsKey.ringColorMode) private var colorMode = RingColorMode.mono.rawValue
    @AppStorage(DefaultsKey.edgeRailHideInFullScreen) private var hideInFullScreen = true
    @AppStorage(DefaultsKey.edgeRailItems) private var itemsRaw = RingGauge.railDefault

    var body: some View {
        NexSettingsPage(title: "Edge Rail",
                        subtitle: "Rings on the side of the screen for your limits and your Mac, details on hover") {
            NexSettingsGroup("Rail") {
                NexToggleRow(title: "Edge Rail", icon: "sidebar.right",
                             subtitle: "Click a ring to open or toggle what it stands for", isOn: $enabled)
                NexSettingsRow("Side", icon: "arrow.left.and.right") {
                    NexSegmented(options: EdgeRailSide.allCases.map { ($0.rawValue, $0.title) }, selection: $sideRaw)
                }
                NexSettingsRow("Show", icon: "eye", subtitle: "Peek keeps only a thin tab on the edge until you reach it") {
                    NexSegmented(options: EdgeRailVisibility.allCases.map { ($0.rawValue, $0.title) },
                                 selection: $visibilityRaw)
                }
                NexSettingsRow("Screen", icon: "display") {
                    Picker("", selection: $screenRaw) {
                        ForEach(NotchScreenChoice.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                }
                NexSettingsRow("Height on screen", icon: "arrow.up.and.down",
                               subtitle: "Or drag the rail itself up and down its edge") {
                    Slider(value: $position, in: 0...1).frame(width: 200)
                }
                NexToggleRow(title: "Hide in full screen", icon: "arrow.up.left.and.arrow.down.right",
                             subtitle: "Out of the way of a full screen video, game or slide show", isOn: $hideInFullScreen)
                NexSettingsRow("Background", icon: "paintbrush.pointed",
                               subtitle: "The rail and its card. Like the app follows Settings › General") {
                    NexSegmented(options: NexInkLook.allCases.map { ($0.rawValue, $0.title) },
                                 selection: $lookRaw, minWidth: 90)
                }
            }
            NexSettingsGroup("Rings look") {
                NexSettingsRow("Size", icon: "textformat.size") {
                    Slider(value: $scale, in: 0.7...1.5).frame(width: 200)
                }
                NexSettingsRow("Ring thickness", icon: "circle.dashed", subtitle: "The notch's rings follow this too") {
                    Slider(value: $thickness, in: 2...7).frame(width: 200)
                }
                NexToggleRow(title: "Values under the rings", icon: "textformat.123", isOn: $showValues)
                NexSettingsRow("Colour", icon: "paintpalette",
                               subtitle: "Near a limit a ring turns orange, then red") {
                    NexSegmented(options: RingColorMode.allCases.map { ($0.rawValue, $0.title) }, selection: $colorMode)
                }
            }
            NexSettingsGroup("Rings") {
                NexSettingsNote("Drag a ring to move it. Click one for what it does and how it looks.")
                RingListEditor(key: DefaultsKey.edgeRailItems, fallback: RingGauge.railDefault)
            }
        }
        .onChange(of: "\(enabled)\(sideRaw)\(visibilityRaw)\(screenRaw)\(position)\(scale)\(thickness)\(showValues)\(itemsRaw)\(hideInFullScreen)") { _, _ in
            EdgeRailService.shared.syncWithPreferences()
        }
    }
}
