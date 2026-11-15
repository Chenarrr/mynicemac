import SwiftUI

/// "When the lid closes" as three colored rows, and a line saying what
/// closing the lid would do right now.
/// The panel and Settings both use this one.
///
/// ponytail: English only, like the rest of what this fork adds.
struct LidCloseModeControl: View {
    @ObservedObject private var awake = KeepAwakeManager.shared
    @ObservedObject private var l10n = L10n.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("When the lid closes")
                .font(.nex(size: 12, weight: .semibold))
            NexChoicePicker(choices: NexChoices.lid, selection: $awake.lidMode)
                .disabled(awake.clamshellSetupInProgress)
            HStack(spacing: 6) {
                Circle()
                    .fill(awake.clamshellSetupFailed ? Color.red : awake.lidMode.color)
                    .frame(width: 6, height: 6)
                Text(status)
                    .font(.nex(size: 11))
                    .foregroundStyle(awake.clamshellSetupFailed ? Color.red : Color.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 2)
        }
    }

    private var status: String {
        if awake.clamshellSetupInProgress { return l10n.s.configuring }
        if awake.clamshellSetupFailed { return l10n.s.sudoersFailed }
        return awake.lidMode.now(displayAttached: awake.externalDisplayAttached,
                                 closedLidSession: awake.closedLidSession && awake.isActive)
    }
}

private extension LidCloseMode {
    var color: Color { NexChoices.lid.first { $0.value == self }?.color ?? .secondary }
}
