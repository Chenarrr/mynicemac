import SwiftUI

/// Notch › Claude Code: the pet, large, with the session that matters most and
/// its last steps on the left; a permission waiting for you, or every
/// session, on the right.
struct NotchAgentsModule: View {
    @ObservedObject private var bridge = AgentBridge.shared

    /// The one session to show large: waiting for you, else working, else
    /// the latest.
    /// A short notch shows fewer steps and a smaller pet, so nothing spills
    /// past its edges.
    private var short: Bool { NotchService.shared.contentHeight < 130 }

    private var focus: AgentBridge.Session? {
        bridge.sessions.first { $0.state == .needsYou }
            ?? bridge.sessions.first { $0.state == .working }
            ?? bridge.sessions.first
    }

    var body: some View {
        HStack(spacing: 10) {
            if let focus {
                focusCard(focus)
                if let approval = bridge.approvals.first {
                    approvalCard(approval)
                } else {
                    sessionsCard
                }
            } else {
                emptyCard
            }
        }
    }

    // MARK: - Focus

    private func focusCard(_ session: AgentBridge.Session) -> some View {
        NotchCard {
            HStack(alignment: .top, spacing: 12) {
                NotchPet(size: short ? 34 : 46, greets: false)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.project)
                        .font(.nex(size: 15, weight: .bold))
                        .lineLimit(1)
                    Text("Claude Code")
                        .font(.nex(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(session.steps.suffix(short ? 2 : 4).enumerated()), id: \.offset) { _, step in
                            stepRow(step.tool, done: step.done, running: session.state == .working)
                        }
                        if session.state == .done {
                            stepRow("Done", done: true, running: false)
                        }
                    }
                    .padding(.top, short ? 4 : 8)
                }
                Spacer(minLength: 0)
            }
        }
        // Narrower when the notch is, so the permission beside it keeps
        // its buttons and nothing is pushed past the edges.
        .frame(minWidth: 150, idealWidth: 230, maxWidth: 230)
    }

    private func stepRow(_ tool: String, done: Bool, running: Bool) -> some View {
        HStack(spacing: 7) {
            Group {
                if done {
                    Image(systemName: "checkmark.circle.fill").font(.nex(size: 12)).foregroundStyle(.white.opacity(0.85))
                } else if running {
                    ProgressView().controlSize(.mini).tint(.white)
                } else {
                    Image(systemName: "circle.dashed").font(.nex(size: 12)).foregroundStyle(.white.opacity(0.4))
                }
            }
            .frame(width: 14)
            Text(tool)
                .font(.nex(size: 12, weight: done ? .regular : .semibold))
                .foregroundStyle(.white.opacity(done ? 0.6 : 1))
                .lineLimit(1)
        }
    }

    private var emptyCard: some View {
        NotchCard {
            HStack(spacing: 16) {
                NotchPet(size: 46, greets: false)
                VStack(alignment: .leading, spacing: 4) {
                    Text("No sessions yet").font(.nex(size: 15, weight: .bold))
                    Text(bridge.listening ? "Start Claude Code in a terminal and it shows up here"
                                          : "Connect Claude Code in Settings › Notch")
                        .font(.nex(size: 12))
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
        }
    }

    // MARK: - Approval

    private func approvalCard(_ approval: AgentBridge.Approval) -> some View {
        NotchCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    (Text("\(approval.project) wants to run ").foregroundStyle(.white.opacity(0.6))
                        + Text(approval.tool).fontWeight(.semibold))
                        .font(.nex(size: 12))
                        .lineLimit(1)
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
                        .font(.nex(size: 11, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.9))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(8)
                .frame(maxWidth: .infinity, minHeight: 24, maxHeight: .infinity, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: NexRadius.scaled(8), style: .continuous).fill(.white.opacity(0.06)))
                if !approval.rules.isEmpty, !short {
                    Text("Always adds: " + approval.rules.joined(separator: ", "))
                        .font(.nex(size: 10))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(2)
                }
                HStack(spacing: 6) {
                    NotchChip(title: "Deny") { bridge.answer(approval, allow: false) }
                    NotchChip(title: "", symbol: "terminal") { bridge.answerInTerminal(approval) }
                        .help("Answer in the terminal instead")
                    Spacer(minLength: 0)
                    if !approval.rules.isEmpty {
                        NotchChip(title: "Always") { bridge.answer(approval, allow: true, always: true) }
                            .help("Allow, and add: " + approval.rules.joined(separator: ", "))
                    }
                    NotchChip(title: "Allow", prominent: true) { bridge.answer(approval, allow: true) }
                }
            }
        }
        .transition(.move(edge: .trailing).combined(with: .opacity))
    }

    // MARK: - Sessions

    private var sessionsCard: some View {
        NotchCard {
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(bridge.sessions) { session in row(session) }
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
            TimelineView(.periodic(from: .now, by: 10)) { context in
                Text(Self.ago(session.updated, now: context.date))
            }
                .font(.nex(size: 10).monospacedDigit())
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
        }
    }

    /// "now", "40s", "10m", "2h": how long since a session last did something.
    static func ago(_ date: Date, now: Date) -> String {
        let seconds = Int(now.timeIntervalSince(date))
        switch seconds {
        case ..<10: return "now"
        case ..<60: return "\(seconds)s"
        case ..<3600: return "\(seconds / 60)m"
        default: return "\(seconds / 3600)h"
        }
    }

    @ViewBuilder
    private func stateMark(_ state: AgentBridge.Session.State) -> some View {
        switch state {
        case .working:
            ProgressView().controlSize(.mini).tint(.white)
        case .needsYou:
            Image(systemName: "hand.raised.fill").font(.nex(size: 10)).foregroundStyle(.white.opacity(0.8))
        case .done:
            Image(systemName: "checkmark.circle.fill").font(.nex(size: 11)).foregroundStyle(.white.opacity(0.8))
        case .idle:
            Circle().fill(.white.opacity(0.3)).frame(width: 6, height: 6)
        }
    }
}
