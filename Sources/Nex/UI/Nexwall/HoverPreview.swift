import AVKit
import SwiftUI

/// A tile preview that shows a still normally and plays the video on hover.
///
/// One player exists only while the pointer is over the tile, and it is torn down on exit —
/// so browsing a library of twenty videos never has twenty decoders running.
struct HoverPreview: View {
    let entry: LibraryEntry
    var height: CGFloat
    var isHovering: Bool

    @State private var player: AVQueuePlayer?
    @State private var looper: AVPlayerLooper?
    /// Read once per thumbnail file rather than in `body`: a hover change
    /// re-renders the tile, and each render used to open and decode the file
    /// again on the main thread.
    @State private var still: NSImage?

    var body: some View {
        ZStack {
            NexwallStyle.screen

            if let still {
                Image(nsImage: still)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: entry.kind == .video ? "film" : "photo")
                    .font(.system(size: height * 0.22, weight: .ultraLight))
                    .foregroundStyle(NexwallStyle.dim)
            }

            if let player {
                VideoLayerView(player: player)
                    .transition(.opacity)
                    // The preview is decoration; clicks must reach the tile underneath.
                    .allowsHitTesting(false)
            }
        }
        .frame(height: height)
        .frame(maxWidth: .infinity)
        .clipped()
        // Decoration: the tile around it carries the label.
        .accessibilityHidden(true)
        .onChange(of: isHovering) { _, hovering in
            if hovering { startPreview() } else { stopPreview() }
        }
        .task(id: entry.thumbnailURL) {
            guard let url = entry.thumbnailURL else { still = nil; return }
            still = await Task.detached { NSImage(contentsOf: url) }.value
        }
        .onDisappear { stopPreview() }
    }

    private func startPreview() {
        guard entry.kind == .video, player == nil else { return }
        // Preview the original file: it is already on disk and needs no variant.
        let item = AVPlayerItem(url: entry.originalURL)
        let queue = AVQueuePlayer(items: [item])
        queue.isMuted = true
        queue.automaticallyWaitsToMinimizeStalling = false
        looper = AVPlayerLooper(player: queue, templateItem: item)
        player = queue
        queue.play()
    }

    private func stopPreview() {
        player?.pause()
        player = nil
        looper = nil
    }
}

/// Minimal AVPlayerLayer host — `VideoPlayer` would add transport controls we don't want.
private struct VideoLayerView: NSViewRepresentable {
    let player: AVQueuePlayer

    func makeNSView(context: Context) -> NSView {
        let view = LayerView()
        view.playerLayer.player = player
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? LayerView)?.playerLayer.player = player
    }

    final class LayerView: NSView {
        let playerLayer = AVPlayerLayer()

        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            playerLayer.videoGravity = .resizeAspectFill
            playerLayer.frame = bounds
            layer?.addSublayer(playerLayer)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("not used") }

        override func layout() {
            super.layout()
            playerLayer.frame = bounds
        }

        /// An AppKit view hosted in SwiftUI eats clicks by default, which made hovering a
        /// tile — the moment this view appears — swallow the tap that selects it.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
