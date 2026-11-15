import SwiftUI

/// "When the lid closes" as three rows, each with its own color, icon and one
/// plain sentence, and a line saying what closing the lid would do right now.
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
            ForEach(LidCloseMode.allCases) { mode in
                row(mode)
            }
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
        .animation(.smooth(duration: 0.2), value: awake.lidMode)
    }

    private func row(_ mode: LidCloseMode) -> some View {
        let on = awake.lidMode == mode
        return Button { awake.lidMode = mode } label: {
            HStack(spacing: 10) {
                Image(systemName: mode.symbol)
                    .font(.nex(size: 12, weight: .semibold))
                    .foregroundStyle(on ? Color.white : mode.color)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(on ? mode.color : mode.color.opacity(0.16)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(mode.title)
                        .font(.nex(size: 12, weight: .semibold))
                    Text(mode.detail)
                        .font(.nex(size: 10))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.nex(size: 14))
                    .foregroundStyle(on ? mode.color : Color.secondary.opacity(0.4))
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: NexRadius.scaled(10), style: .continuous)
                .fill(on ? mode.color.opacity(0.12) : Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: NexRadius.scaled(10), style: .continuous)
                .strokeBorder(on ? mode.color.opacity(0.55) : .clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.nexPress)
        .disabled(awake.clamshellSetupInProgress)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var status: String {
        if awake.clamshellSetupInProgress { return l10n.s.configuring }
        if awake.clamshellSetupFailed { return l10n.s.sudoersFailed }
        return awake.lidMode.now(displayAttached: awake.externalDisplayAttached,
                                 closedLidSession: awake.closedLidSession && awake.isActive)
    }
}

private extension LidCloseMode {
    var symbol: String {
        switch self {
        case .sleep: "moon.zzz.fill"
        case .display: "display"
        case .always: "bolt.fill"
        }
    }

    var color: Color {
        switch self {
        case .sleep: .indigo
        case .display: .blue
        case .always: .orange
        }
    }

    var detail: String {
        switch self {
        case .sleep: "The Mac sleeps, as usual"
        case .display: "Keeps running only while a monitor is plugged in"
        case .always: "Keeps running, monitor or not. The screen still goes dark"
        }
    }
}
