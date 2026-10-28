import SwiftUI

/// A display mockup: hardware frame with the wallpaper staged inside it.
///
/// Per DESIGN.md §6, product proof always sits inside a hardware frame rather than being
/// a bare cropped rectangle, and §9 permits gradients here because this *is* the hardware.
struct DisplayFrame: View {
    var entry: LibraryEntry?
    var aspect: Double
    var width: CGFloat = 168
    var showStand = true

    /// Loaded once per thumbnail file instead of in `body`, which re-read and
    /// decoded it on the main thread on every render.
    @State private var still: NSImage?

    private var height: CGFloat { width / CGFloat(max(aspect, 0.4)) }

    var body: some View {
        VStack(spacing: 0) {
            screen
                .padding(5)
                .background(
                    LinearGradient(colors: [Color(hex: 0x3A3D45), Color(hex: 0x181A1F)],
                                   startPoint: .top, endPoint: .bottom)
                )
                .clipShape(.rect(cornerRadius: NexRadius.scaled(10)))

            if showStand {
                Rectangle()
                    .fill(LinearGradient(colors: [Color(hex: 0x2A2D33), Color(hex: 0x1A1C21)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: width * 0.11, height: width * 0.05)
                Capsule()
                    .fill(LinearGradient(colors: [Color(hex: 0x32353C), Color(hex: 0x191B20)],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: width * 0.3, height: width * 0.02)
            }
        }
        .shadow(color: .black.opacity(0.22), radius: 12, y: 6)
        .task(id: entry?.thumbnailURL) {
            guard let url = entry?.thumbnailURL else { still = nil; return }
            still = await Task.detached { NSImage(contentsOf: url) }.value
        }
    }

    private var screen: some View {
        ZStack {
            NexwallStyle.screen
            if let still {
                Image(nsImage: still)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: width * 0.16, weight: .regular))
                    .foregroundStyle(Color(hex: 0x52525B))
            }
        }
        .frame(width: width, height: height)
        .clipShape(.rect(cornerRadius: NexRadius.scaled(4)))
    }
}
