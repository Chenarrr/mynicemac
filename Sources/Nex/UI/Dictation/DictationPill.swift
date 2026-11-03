import AppKit
import SwiftUI

/// The pill at the bottom of the screen while dictation listens: the pet
/// listening, the words as they come, and how to stop.
@MainActor
final class DictationPill {
    private let panel: NSPanel

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 64),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.contentView = NSHostingView(rootView: DictationPillView())
    }

    func show() {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        panel.setFrameOrigin(NSPoint(x: visible.midX - 210, y: visible.minY + 24))
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }
}

private struct DictationPillView: View {
    @ObservedObject private var dictation = DictationService.shared

    var body: some View {
        HStack(spacing: 10) {
            if AppFeature.pet.isAvailable {
                PetView(size: 28, mood: .listening, level: dictation.level)
            } else {
                Image(systemName: "waveform")
                    .font(.nex(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(dictation.text.isEmpty ? "Listening…" : tail(dictation.text))
                    .font(.nex(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(dictation.text.isEmpty ? 0.6 : 1))
                    .lineLimit(1)
                    .truncationMode(.head)
                    .contentTransition(.opacity)
                Text(dictation.handsFree ? "Tap right ⌃ to finish · Esc to cancel" : "Let go to type · Esc to cancel")
                    .font(.nex(size: 10))
                    .foregroundStyle(.white.opacity(0.6))
            }
            Spacer(minLength: 0)
            levelBars
        }
        .padding(.horizontal, 14)
        .frame(width: 400, height: 52)
        .nexHUD(Capsule())
        .frame(width: 420, height: 64)
        .environment(\.colorScheme, .dark)
    }

    /// The end of what was said, which is the part being spoken now.
    private func tail(_ text: String) -> String {
        text.count > 60 ? "…" + text.suffix(60) : text
    }

    private var levelBars: some View {
        HStack(spacing: 2) {
            ForEach(0..<5, id: \.self) { index in
                let weight = [0.5, 0.8, 1, 0.8, 0.5][index]
                Capsule()
                    .fill(.white.opacity(0.85))
                    .frame(width: 3, height: 4 + 16 * dictation.level * weight)
            }
        }
        .animation(.easeOut(duration: 0.08), value: dictation.level)
    }
}
