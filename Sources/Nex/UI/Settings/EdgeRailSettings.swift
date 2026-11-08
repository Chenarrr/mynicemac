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

    var body: some View {
        NexSettingsPage(title: "Edge Rail",
                        subtitle: "Rings on the screen edge") {
            NexSettingsGroup("Rail") {
                NexToggleRow(title: "Edge Rail", icon: "sidebar.right", isOn: $enabled)
                NexSettingsRow("Side", icon: "arrow.left.and.right") {
                    NexSegmented(options: EdgeRailSide.allCases.map { ($0.rawValue, $0.title) }, selection: $sideRaw)
                }
                NexSettingsRow("Show", icon: "eye") {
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
                NexSettingsRow("Height on screen", icon: "arrow.up.and.down") {
                    Slider(value: $position, in: 0...1).frame(width: 200)
                }
                NexToggleRow(title: "Hide in full screen", icon: "arrow.up.left.and.arrow.down.right", isOn: $hideInFullScreen)
                NexSettingsRow("Background", icon: "paintbrush.pointed") {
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
                NexSettingsRow("Color", icon: "paintpalette") {
                    NexSegmented(options: RingColorMode.allCases.map { ($0.rawValue, $0.title) }, selection: $colorMode)
                }
            }
            NexSettingsGroup {
                Button("Choose rings…") {
                    UserDefaults.standard.set(LayoutSettings.Surface.rail.rawValue, forKey: "layoutSettingsSurface")
                    SettingsRouter.shared.page = .layout
                }
                .padding(14)
            }
        }
        .onChange(of: "\(enabled)\(sideRaw)\(visibilityRaw)\(screenRaw)\(position)\(scale)\(thickness)\(showValues)\(hideInFullScreen)") { _, _ in
            EdgeRailService.shared.syncWithPreferences()
        }
    }
}
