
import SwiftUI

/// Advanced page: a clean way to reset every permission the app holds, and a
/// full self-uninstall. Both actions are confirmation-gated and scoped entirely
/// to this app (see `SelfUninstall`).
struct AdvancedSettings: View {
    @ObservedObject private var l10n = L10n.shared
    @State private var showClearConfirm = false
    @State private var showUninstallConfirm = false
    @State private var uninstallFailed = false
    @State private var working = false
    @State private var cleared = false
    @State private var exported = false
    @State private var importFailed = false
    @State private var iCloudMessage: String?
    @State private var pendingImport: [String: Any]?
    @State private var showImportConfirm = false
    @State private var profiles = SettingsBackup.profiles()
    @State private var newProfileName = ""
    @State private var pendingProfile: String?
    @State private var showProfileConfirm = false

    private var backup: BackupFeatureStrings {
        FeatureStrings.backup(l10n.language)
    }

    var body: some View {
        Form {
            Section(backup.title) {
                Text(backup.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    Button {
                        importFailed = false
                        exported = SettingsBackup.runExportPanel() == true
                    } label: {
                        Label(backup.exportButton, systemImage: "square.and.arrow.up")
                    }
                    Button {
                        exported = false
                        importFailed = false
                        guard let url = SettingsBackup.runImportPanel() else { return }
                        if let settings = SettingsBackup.readSettings(at: url) {
                            pendingImport = settings
                            showImportConfirm = true
                        } else {
                            importFailed = true
                        }
                    } label: {
                        Label(backup.importButton, systemImage: "square.and.arrow.down")
                    }
                }
                if exported {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        Text(backup.exported).font(.caption).foregroundStyle(.green)
                    }
                }
                if importFailed {
                    Text(backup.invalidFile)
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }

            // ponytail: English only, like the rest of what this fork adds.
            Section("iCloud Drive") {
                Text("Keep your setup in iCloud Drive and bring it to another Mac in one click. Restoring replaces every setting and relaunches Nex.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if SettingsBackup.iCloudFile == nil {
                    Text("iCloud Drive is off on this Mac.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else {
                    HStack(spacing: 10) {
                        Button {
                            iCloudMessage = SettingsBackup.saveToICloud()
                                ? "Saved to iCloud Drive › Nex." : "Could not save to iCloud Drive."
                        } label: {
                            Label("Save to iCloud", systemImage: "icloud.and.arrow.up")
                        }
                        Button {
                            if let settings = SettingsBackup.settingsFromICloud() {
                                iCloudMessage = nil
                                pendingImport = settings
                                showImportConfirm = true
                            } else {
                                iCloudMessage = "No Nex settings found in iCloud Drive yet."
                            }
                        } label: {
                            Label("Restore from iCloud", systemImage: "icloud.and.arrow.down")
                        }
                    }
                    if let iCloudMessage {
                        Text(iCloudMessage).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            // ponytail: English only, like the rest of what this fork adds.
            Section("Profiles") {
                Text("A whole set of settings, saved under a name. Switching to one replaces every setting and relaunches Nex — the same thing importing a backup does.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(profiles, id: \.self) { profile in
                    HStack {
                        Text(profile)
                        Spacer()
                        Button("Switch to it") {
                            pendingProfile = profile
                            showProfileConfirm = true
                        }
                        Button {
                            SettingsBackup.deleteProfile(named: profile)
                            profiles = SettingsBackup.profiles()
                        } label: {
                            Image(systemName: "trash")
                        }
                        .help("Delete this profile")
                    }
                }
                HStack {
                    TextField("Name this set of settings", text: $newProfileName)
                    Button("Save current") {
                        guard SettingsBackup.saveProfile(named: newProfileName) else { return }
                        newProfileName = ""
                        profiles = SettingsBackup.profiles()
                    }
                    .disabled(newProfileName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }

            Section(l10n.s.advancedResetSection) {
                Text(l10n.s.advancedResetDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(role: .destructive) {
                    showClearConfirm = true
                } label: {
                    Label(l10n.s.advancedClearButton, systemImage: "lock.slash")
                }
                .disabled(working)
                if cleared {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        Text(l10n.s.advancedCleared).font(.caption).foregroundStyle(.green)
                    }
                }
            }

            Section(l10n.s.advancedUninstallSection) {
                Text(l10n.s.advancedUninstallDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(role: .destructive) {
                    showUninstallConfirm = true
                } label: {
                    Label(l10n.s.advancedUninstallButton, systemImage: "trash")
                }
                .disabled(working)
            }
        }
        .formStyle(.grouped)
        .alert(l10n.s.advancedClearConfirmTitle, isPresented: $showClearConfirm) {
            Button(l10n.s.uninstallerCancel, role: .cancel) {}
            Button(l10n.s.advancedClearButton, role: .destructive) {
                working = true
                cleared = false
                SelfUninstall.clearPermissions {
                    working = false
                    cleared = true
                }
            }
        } message: {
            Text(l10n.s.advancedClearConfirmBody)
        }
        .alert(l10n.s.advancedUninstallConfirmTitle, isPresented: $showUninstallConfirm) {
            Button(l10n.s.uninstallerCancel, role: .cancel) {}
            Button(l10n.s.advancedUninstallButton, role: .destructive) {
                working = true
                SelfUninstall.uninstallCompletely {
                    working = false
                    // Stopping leaves the Mac exactly as it was, so the only
                    // thing left to do is say so: the button going quiet on
                    // its own reads as the app ignoring the request.
                    uninstallFailed = true
                }
            }
        } message: {
            Text(l10n.s.advancedUninstallConfirmBody)
        }
        .alert(l10n.s.advancedUninstallFailedTitle, isPresented: $uninstallFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(l10n.s.advancedUninstallFailedBody)
        }
        .alert("Switch to \(pendingProfile ?? "")?", isPresented: $showProfileConfirm) {
            Button("Cancel", role: .cancel) { pendingProfile = nil }
            Button("Switch") {
                guard let pendingProfile else { return }
                SettingsBackup.applyProfile(named: pendingProfile)
            }
        } message: {
            Text("Every current setting is replaced by the ones in that profile, and Nex relaunches. Save the current set first if you want it back.")
        }
        .onAppear { profiles = SettingsBackup.profiles() }
        .alert(backup.importConfirmTitle, isPresented: $showImportConfirm) {
            Button(l10n.s.uninstallerCancel, role: .cancel) { pendingImport = nil }
            Button(backup.importAction) {
                if let pendingImport {
                    SettingsBackup.applyAndRelaunch(settings: pendingImport)
                }
            }
        } message: {
            Text(backup.importConfirmBody)
        }
    }
}
