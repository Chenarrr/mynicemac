import SwiftUI

struct GeneralPane: View {
    @Environment(AppModel.self) private var model


    var body: some View {
        Form {
            Section {
                Toggle("Play wallpapers", isOn: Binding(
                    get: { model.isEnabled },
                    set: { model.setEnabled($0) }
                ))
            }

            Section("Battery") {
                Toggle("Pause when covered", isOn: rule(\.pauseWhenCovered))
                Toggle("Pause when the machine is hot", isOn: rule(\.pauseWhenHot))
                Toggle("Pause in Low Power Mode", isOn: rule(\.pauseInLowPowerMode))
                Toggle("Pause on battery", isOn: rule(\.pauseOnBattery))
            }

            Section("Rotation") {
                Picker("Change wallpaper", selection: Binding(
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
                Toggle("Shuffle", isOn: Binding(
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

            Section("Storage") {
                LabeledContent("Fitted copies", value: byteText)
                Button("Show in Finder") {
                    NSWorkspace.shared.selectFile(
                        nil, inFileViewerRootedAtPath: PreferencesStore.supportDirectory.path)
                }
            }

            Section {
                LabeledContent("Version", value: version)
                LabeledContent("Displays", value: "\(model.targets.count)")
                Button("Copy Diagnostics") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Diagnostics.text(for: model.diagnostics()),
                                                   forType: .string)
                }
                .help("Copies a redacted summary for a bug report — no file names, no paths.")
            }
        }
        .formStyle(.grouped)
        .background(NexwallStyle.bg)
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
