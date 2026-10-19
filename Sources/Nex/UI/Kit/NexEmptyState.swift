import SwiftUI

/// Nothing to show yet: a symbol, one line saying why, and the one thing
/// that fixes it. Replaces bare "unavailable" text.
struct NexEmptyState: View {
    let symbol: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .symbolRenderingMode(.hierarchical)
                .font(.nex(size: 22, weight: .medium))
                .foregroundStyle(.secondary)
            Text(message)
                .font(.nex(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
            if let actionTitle, let action {
                Button(actionTitle) {
                    NexHaptic.tap()
                    action()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(8)
    }
}
