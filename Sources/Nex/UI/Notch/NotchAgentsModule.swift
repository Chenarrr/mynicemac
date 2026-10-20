import SwiftUI

/// Notch › Claude Code: a permission waiting for you on the left, every
/// session and what it is doing on the right.
struct NotchAgentsModule: View {
    @ObservedObject private var bridge = AgentBridge.shared

    var body: some View {
        HStack(spacing: 10) {
            if let approval = bridge.approvals.first {
                approvalCard(approval)
            }
            sessionsCard
        }
    }

    private func approvalCard(_ approval: AgentBridge.Approval) -> some View {
        NotchCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    NotchPip(size: 24, greets: false)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(approval.project) wants to")
                            .font(.nex(size: 11)).foregroundStyle(.white.opacity(0.6))
                        Text(approval.tool)
                            .font(.nex(size: 13, weight: .semibold))
                    }
                    Spacer(minLength: 0)
                    if bridge.approvals.count > 1 {
                        Text("+\(bridge.approvals.count - 1)")
                            .font(.nex(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
                // The whole command or path, scrolling if it is long: what
                // is allowed is exactly what is read here.
                ScrollView(.vertical) {
                    Text(approval.detail)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.9))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.06)))
                if !approval.rules.isEmpty {
                    Text("Always adds: " + approval.rules.joined(separator: ", "))
                        .font(.nex(size: 9))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(2)
                }
                HStack(spacing: 6) {
                    NotchChip(title: "Deny") { bridge.answer(approval, allow: false) }
                    NotchChip(title: "Terminal", symbol: "terminal") { bridge.answerInTerminal(approval) }
                    Spacer(minLength: 0)
                    if !approval.rules.isEmpty {
                        NotchChip(title: "Always") { bridge.answer(approval, allow: true, always: true) }
                            .help("Allow, and add: " + approval.rules.joined(separator: ", "))
                    }
                    NotchChip(title: "Allow", prominent: true) { bridge.answer(approval, allow: true) }
                }
            }
        }
        .frame(width: 330)
        .transition(.move(edge: .leading).combined(with: .opacity))
    }

    private var sessionsCard: some View {
        NotchCard {
            if bridge.sessions.isEmpty {
                NexEmptyState(symbol: "terminal",
                              message: bridge.listening ? "Start Claude Code in a terminal and it shows up here"
                                                        : "Connect Claude Code in Settings › Notch")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(bridge.sessions) { session in row(session) }
                    }
                }
            }
        }
    }

    private func row(_ session: AgentBridge.Session) -> some View {
        HStack(spacing: 8) {
            stateMark(session.state)
                .frame(width: 14)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.project).font(.nex(size: 12, weight: .semibold)).lineLimit(1)
                Text(session.activity)
                    .font(.nex(size: 10))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 4)
            Text(session.updated, style: .relative)
                .font(.nex(size: 9).monospacedDigit())
                .foregroundStyle(.white.opacity(0.4))
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private func stateMark(_ state: AgentBridge.Session.State) -> some View {
        switch state {
        case .working:
            ProgressView().controlSize(.mini).tint(.white)
        case .needsYou:
            Image(systemName: "hand.raised.fill").font(.nex(size: 10)).foregroundStyle(.orange)
        case .done:
            Image(systemName: "checkmark.circle.fill").font(.nex(size: 11)).foregroundStyle(.white.opacity(0.8))
        case .idle:
            Circle().fill(.white.opacity(0.3)).frame(width: 6, height: 6)
        }
    }
}
