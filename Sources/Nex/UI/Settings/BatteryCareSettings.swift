import SwiftUI

/// Settings › Battery Care.
///
/// ponytail: English only, like the rest of what this fork adds.
struct BatteryCareSettings: View {
    @ObservedObject private var care = BatteryCareService.shared

    var body: some View {
        NexSettingsPage(title: "Battery Care", subtitle: "Stop charging at a limit so the battery lasts for years") {
            BatteryCareView()
            if let error = care.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
            }
            if !care.isSupported {
                Label("This Mac's charger does not accept a limit.", systemImage: "xmark.octagon.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            if care.isInstalled {
                NexSettingsGroup("Setup") {
                    NexSettingsRow("Remove Battery Care's charger access", icon: "trash",
                                   subtitle: "Charging goes back to the system right away") {
                        Button("Remove") { care.uninstall { _ in } }
                    }
                }
            }
        }
        .onAppear { care.refreshSupport() }
    }
}
