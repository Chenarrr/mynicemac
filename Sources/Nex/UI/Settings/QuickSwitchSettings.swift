import SwiftUI

/// Settings › Quick Switch.
///
/// ponytail: English only, like the rest of what this fork adds.
struct QuickSwitchSettings: View {
    @ObservedObject private var permissions = Permissions.shared
    @AppStorage(DefaultsKey.quickSwitchEnabled) private var enabled = true
    @AppStorage(DefaultsKey.quickSwitchTrigger) private var triggerRaw = QuickSwitchTrigger.middleAndOption.rawValue
    @AppStorage(DefaultsKey.quickSwitchLayout) private var layoutRaw = QuickSwitchLayout.wheel.rawValue
    @AppStorage(DefaultsKey.quickSwitchPlacement) private var placementRaw = QuickSwitchPlacement.pointer.rawValue
    @AppStorage(DefaultsKey.quickSwitchInstant) private var instant = true
    @AppStorage(DefaultsKey.quickSwitchLaunchApps) private var launchApps = true
    @AppStorage(DefaultsKey.quickSwitchReopen) private var reopen = true
    @State private var lettersDraft: [String: String] = [:]
    @AppStorage(DefaultsKey.quickSwitchDoubleTap) private var doubleTapRaw = QuickSwitchDoubleTap.none.rawValue

    var body: some View {
        NexSettingsPage(title: "Quick Switch",
                        subtitle: "Press the middle mouse button or tap right ⌥, type a letter, and you are there") {
            if !permissions.accessibility {
                NexSettingsGroup {
                    NexSettingsRow("Accessibility needed", icon: "exclamationmark.triangle.fill",
                                   subtitle: "Quick Switch listens for its trigger through Accessibility") {
                        Button("Open Settings") { Permissions.shared.openAccessibilitySettings() }
                    }
                }
            }
            NexSettingsGroup("Trigger") {
                NexToggleRow(title: "Quick Switch", icon: "bolt.horizontal.fill",
                             subtitle: "Learns which apps you use most and puts them first", isOn: $enabled)
                NexSettingsRow("Open with", icon: "computermouse") {
                    Picker("", selection: $triggerRaw) {
                        ForEach(QuickSwitchTrigger.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                }
                NexSettingsRow("Double tap", icon: "hand.tap",
                               subtitle: "Also opens with two quick taps of a modifier") {
                    NexSegmented(options: QuickSwitchDoubleTap.allCases.map { ($0.rawValue, $0.title) },
                                 selection: $doubleTapRaw)
                }
                NexSettingsRow("Show", icon: "scope") {
                    Picker("", selection: $placementRaw) {
                        ForEach(QuickSwitchPlacement.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                }
            }
            NexSettingsGroup("Look") {
                NexSettingsRow("Layout", icon: "square.grid.2x2") {
                    Picker("", selection: $layoutRaw) {
                        ForEach(QuickSwitchLayout.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 220)
                }
            }
            NexSettingsGroup("Behavior") {
                NexToggleRow(title: "Switch on a unique letter", icon: "hare.fill",
                             subtitle: "When only one running app starts with the letter, go straight to it",
                             isOn: $instant)
                NexToggleRow(title: "Open apps that are not running", icon: "app.badge",
                             subtitle: "Typing also finds installed apps", isOn: $launchApps)
                NexToggleRow(title: "New window when none is open", icon: "macwindow.badge.plus",
                             subtitle: "Like clicking the app in the Dock", isOn: $reopen)
                NexSettingsRow("Forget what Quick Switch learned", icon: "arrow.counterclockwise") {
                    Button("Reset") { QuickSwitchService.shared.forgetUsage() }
                }
            }
            NexSettingsGroup("Letters") {
                NexSettingsRow("Your own letters", icon: "character",
                               subtitle: "Give an app a letter of its own, for example T for Ghostty") {
                    EmptyView()
                }
                ForEach(runningApps, id: \.bundleIdentifier) { app in
                    NexSettingsRow(app.localizedName ?? "App", image: app.icon ?? NSImage()) {
                        TextField("", text: letterBinding(app.bundleIdentifier ?? ""))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 44)
                            .multilineTextAlignment(.center)
                    }
                }
            }
        }
        .onChange(of: enabled) { _, _ in QuickSwitchService.shared.syncWithPreferences() }
        .onChange(of: triggerRaw) { _, _ in QuickSwitchService.shared.syncWithPreferences() }
    }

    private var runningApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    private func letterBinding(_ bundleID: String) -> Binding<String> {
        Binding {
            (UserDefaults.standard.dictionary(forKey: DefaultsKey.quickSwitchLetters) as? [String: String])?[bundleID] ?? ""
        } set: { value in
            var letters = UserDefaults.standard.dictionary(forKey: DefaultsKey.quickSwitchLetters) as? [String: String] ?? [:]
            let letter = String(value.lowercased().filter { $0.isLetter || $0.isNumber }.prefix(1))
            letters[bundleID] = letter.isEmpty ? nil : letter
            UserDefaults.standard.set(letters, forKey: DefaultsKey.quickSwitchLetters)
        }
    }
}
