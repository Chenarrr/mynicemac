import SwiftUI

/// Three things worth saying once: what to do, what it costs, and the one caveat.
struct OnboardingSheet: View {
    @Environment(AppModel.self) private var model
    @Binding var isPresented: Bool
    @State private var page = 0

    private struct Page {
        let symbol: String
        let title: String
        let body: String
    }

    private let pages = [
        Page(symbol: "photo.badge.plus",
             title: "Drop a video or photo",
             body: "Nexwall cuts a separate copy for every display, at that display's "
                 + "exact resolution — so nothing is scaled or softened at playback."),
        Page(symbol: "battery.50",
             title: "It gets out of the way",
             body: "Playback pauses when the desktop is covered, in Low Power Mode, and "
                 + "when the machine is hot. Fitted copies live in Application Support; "
                 + "Settings shows how much room they take."),
        Page(symbol: "lock.display",
             title: "The lock screen is opt-in",
             body: "Apple has no API for custom lock screen video, so Nexwall replaces "
                 + "an Aerial you already downloaded and keeps a backup. A macOS update "
                 + "can revert it — reapply from the same pane."),
    ]

    var body: some View {
        VStack(spacing: NexwallStyle.space3) {
            Image(systemName: pages[page].symbol)
                .font(.system(size: 44, weight: .ultraLight))
                .foregroundStyle(NexwallStyle.accent)
                .padding(.top, NexwallStyle.space3)

            Text(pages[page].title)
                .font(.nexSans(19, weight: .semibold))

            Text(pages[page].body)
                .font(.nexSans(13))
                .foregroundStyle(NexwallStyle.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 6) {
                ForEach(pages.indices, id: \.self) { index in
                    Circle()
                        .fill(index == page ? NexwallStyle.accent : NexwallStyle.line)
                        .frame(width: 6, height: 6)
                }
            }
            .accessibilityHidden(true)

            HStack {
                Button("Skip") { finish() }
                    .buttonStyle(.nexPress)
                    .foregroundStyle(NexwallStyle.muted)
                Spacer()
                Button(page == pages.count - 1 ? "Start" : "Next") {
                    if page == pages.count - 1 { finish() } else { page += 1 }
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.top, NexwallStyle.space1)
        }
        .padding(NexwallStyle.space3)
        .frame(width: 440)
        .background(NexwallStyle.bg)
    }

    private func finish() {
        model.markOnboardingSeen()
        isPresented = false
    }
}
