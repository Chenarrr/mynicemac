import AVFoundation
import ImageIO
import Cocoa

/// Holds either a looping video layer or a still image, always filling its bounds.
///
/// `AVPlayerLayer` does not follow a window resize on its own — that is what makes a
/// naive implementation show offset, half-sized copies of the frame the moment a second
/// display is attached.
final class PlayerView: NSView {
    let playerLayer = AVPlayerLayer()
    private let stillLayer = CALayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor

        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.frame = bounds
        layer?.addSublayer(playerLayer)

        stillLayer.contentsGravity = .resizeAspectFill
        stillLayer.frame = bounds
        stillLayer.isHidden = true
        layer?.addSublayer(stillLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        playerLayer.frame = bounds
        stillLayer.frame = bounds
    }

    /// Shows a still. No player, no decoding after this point — the layer holds a bitmap.
    ///
    /// Decoded straight to a `CGImage` rather than via `NSImage`, which would keep the
    /// compressed representation resident alongside the decoded one and roughly double
    /// the footprint of a 30-megapixel wallpaper.
    func showStill(_ url: URL) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, [
                  kCGImageSourceShouldCache: false,
              ] as CFDictionary) else { return }
        stillLayer.contents = image
        stillLayer.isHidden = false
        playerLayer.isHidden = true
    }

    func showVideo(_ player: AVQueuePlayer) {
        playerLayer.player = player
        playerLayer.isHidden = false
        stillLayer.isHidden = true
        stillLayer.contents = nil
    }

    func clear() {
        playerLayer.player?.pause()
        playerLayer.player = nil
        stillLayer.contents = nil
    }
}

/// A window that sits directly below the desktop icons and never takes input.
final class PlayerWindow: NSWindow {
    let playerView: PlayerView
    let displayID: UInt32

    init(screen: NSScreen, displayID: UInt32, hdr: Bool = false) {
        self.displayID = displayID
        playerView = PlayerView(frame: NSRect(origin: .zero, size: screen.frame.size))
        // Drawn at the panel's own pixel density, and in its full range on a
        // display that can show HDR, so a fitted 10-bit copy looks as it should.
        playerView.playerLayer.contentsScale = screen.backingScaleFactor
        if #available(macOS 14.0, *) { playerView.playerLayer.wantsExtendedDynamicRangeContent = hdr }

        super.init(contentRect: screen.frame,
                   styleMask: .borderless,
                   backing: .buffered,
                   defer: false)

        contentView = playerView
        // One level below the desktop icons: above the desktop picture, behind everything else.
        level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        isExcludedFromWindowsMenu = true
        setFrame(screen.frame, display: true)
    }

    /// Keeps these out of the app's window list, so opening Settings never targets one.
    override var canBecomeMain: Bool { false }
    override var canBecomeKey: Bool { false }
}
