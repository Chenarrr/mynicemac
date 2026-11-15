import SwiftUI

/// "When the lid closes" with its three choices, and one line saying what
/// closing the lid would do right now. The panel, the launcher's options and
/// Settings all use this one.
///
/// ponytail: English only, like the rest of what this fork adds.
struct LidCloseModeControl: View {
    @ObservedObject private var awake = KeepAwakeManager.shared
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Label("When the lid closes", systemImage: "laptopcomputer")
                .font(.nex(size: 12, weight: .medium))
            NexSegmented(options: LidCloseMode.allCases.map { ($0, $0.title) }, selection: $awake.lidMode)
                .disabled(awake.clamshellSetupInProgress)
            Text(status)
                .font(.nex(size: 11))
                .foregroundStyle(awake.clamshellSetupFailed ? Color.red : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var status: String {
        if awake.clamshellSetupInProgress { return l10n.s.configuring }
        if awake.clamshellSetupFailed { return l10n.s.sudoersFailed }
        return awake.lidMode.now(displayAttached: awake.externalDisplayAttached,
                                 closedLidSession: awake.closedLidSession && awake.isActive)
    }
}
