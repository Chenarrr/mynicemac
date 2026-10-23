import SwiftUI

struct GeneralPane: View {
    @Environment(AppModel.self) private var model


    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            NexSettingsGroup("Rest") {
                NexToggleRow(title: "Pause when covered", icon: "macwindow.on.rectangle",
                             subtitle: "Nothing plays behind full windows", isOn: rule(\.pauseWhenCovered))
                NexToggleRow(title: "Pause when the Mac is hot", icon: "thermometer.medium",
                             isOn: rule(\.pauseWhenHot))
                NexToggleRow(title: "Pause in Low Power Mode", icon: "leaf", isOn: rule(\.pauseInLowPowerMode))
                NexToggleRow(title: "Pause on battery", icon: "battery.50percent", isOn: rule(\.pauseOnBattery))
            }

            NexSettingsGroup("Rotation") {
                NexSettingsRow("Change wallpaper", icon: "arrow.triangle.2.circlepath") {
                    Picker("", selection: Binding(
                        get: { model.preferences.rotation.interval },
                        set: { interval in
                            var rotation = model.preferences.rotation
                            rotation.interval = interval
                            model.updateRotation(rotation)
                        }
                    )) {
                        Text("Never").tag(0.0)
                        Text("Every 15 minutes").tag(900.0)
                        Text("Every hour").tag(3600.0)
                        Text("Every day").tag(86_400.0)
                    }
                    .labelsHidden()
                    .frame(width: 180)
                }
                NexToggleRow(title: "Shuffle", icon: "shuffle", isOn: Binding(
                    get: { model.preferences.rotation.isShuffled },
                    set: { shuffled in
                        var rotation = model.preferences.rotation
                        rotation.isShuffled = shuffled
                        // A fresh seed each time the switch goes on, so "shuffle again"
                        // is a real reshuffle rather than the same order twice.
                        if shuffled { rotation.seed = UInt64.random(in: 1...UInt64.max) }
                        model.updateRotation(rotation)
                    }
                ))
                .disabled(!model.preferences.rotation.isActive)
            }

            NexSettingsGroup("Storage") {
                NexSettingsRow("Fitted copies", icon: "internaldrive",
                               subtitle: "Each wallpaper cut to every display's exact size, \(byteText) in all") {
                    Button("Show in Finder") {
                        NSWorkspace.shared.selectFile(
                            nil, inFileViewerRootedAtPath: PreferencesStore.supportDirectory.path)
                    }
                }
                NexSettingsRow("Diagnostics", icon: "stethoscope",
                               subtitle: "\(model.targets.count) display\(model.targets.count == 1 ? "" : "s") · "
                                   + "version \(version). A redacted summary for a bug report") {
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(Diagnostics.text(for: model.diagnostics()),
                                                       forType: .string)
                    }
                }
            }
        }
    }

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    private var byteText: String {
        ByteCountFormatter.string(fromByteCount: Int64(model.totalVariantBytes()),
                                  countStyle: .file)
    }

    private func rule(_ key: WritableKeyPath<PlaybackRules, Bool>) -> Binding<Bool> {
        Binding(
            get: { model.preferences.rules[keyPath: key] },
            set: { newValue in
                var rules = model.preferences.rules
                rules[keyPath: key] = newValue
                model.updateRules(rules)
            }
        )
    }
}
