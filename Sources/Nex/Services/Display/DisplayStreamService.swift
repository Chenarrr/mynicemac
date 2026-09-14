import AppKit
import Combine
import CoreGraphics
import ScreenCaptureKit

/// A live picture of one display, in a floating window — Picture in Picture
/// for a screen rather than a video. Useful for a display that is not in front
/// of you: a virtual one, a Mac mini's headless desktop, a second monitor
/// turned away.
///
/// All public ScreenCaptureKit, and so it needs Screen Recording permission.
/// One stream and one window per display; closing the window stops the stream,
/// so nothing is captured while nothing is shown.
@MainActor
final class DisplayStreamService: NSObject, ObservableObject {
    static let shared = DisplayStreamService()

    /// The displays being shown right now.
    @Published private(set) var showing: Set<CGDirectDisplayID> = []
    @Published var lastError: String?

    private var windows: [CGDirectDisplayID: DisplayStreamWindowController] = [:]

    private override init() { super.init() }

    func isShowing(_ id: CGDirectDisplayID) -> Bool { showing.contains(id) }

    func toggle(_ id: CGDirectDisplayID, name: String) {
        if isShowing(id) {
            close(id)
        } else {
            show(id, name: name)
        }
    }

    func show(_ id: CGDirectDisplayID, name: String) {
        guard windows[id] == nil else { return }
        guard Permissions.shared.screenRecording else {
            Permissions.shared.requestScreenRecording()
            return
        }
        let controller = DisplayStreamWindowController(displayID: id, name: name) { [weak self] in
            self?.close(id)
        }
        windows[id] = controller
        showing.insert(id)
        Task {
            if let failure = await controller.start() {
                lastError = failure
                close(id)
            } else {
                lastError = nil
            }
        }
    }

    func close(_ id: CGDirectDisplayID) {
        guard let controller = windows.removeValue(forKey: id) else { return }
        showing.remove(id)
        controller.stop()
    }

    /// Closes every window, for quitting and for the feature being switched
    /// off.
    func closeAll() {
        for id in windows.keys { close(id) }
    }
}

/// The window itself and the stream feeding it.
@MainActor
final class DisplayStreamWindowController: NSObject, SCStreamOutput, SCStreamDelegate {
    private let displayID: CGDirectDisplayID
    private let name: String
    private let onClose: () -> Void
    private let panel: NSPanel
    private let pictureLayer = CALayer()
    private var stream: SCStream?
    private let queue = DispatchQueue(label: "com.nex.display.stream", qos: .userInitiated)

    init(displayID: CGDirectDisplayID, name: String, onClose: @escaping () -> Void) {
        self.displayID = displayID
        self.name = name
        self.onClose = onClose
        let bounds = CGDisplayBounds(displayID)
        let aspect = bounds.height > 0 ? bounds.width / bounds.height : 16.0 / 9
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 480 / aspect),
                        styleMask: [.titled, .closable, .resizable, .utilityWindow, .nonactivatingPanel],
                        backing: .buffered,
                        defer: false)
        super.init()
        panel.title = name
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.setFrameAutosaveName("nex.displaystream.\(displayID)")
        // The window keeps the display's shape, so the picture is never
        // stretched however it is dragged.
        panel.contentAspectRatio = NSSize(width: bounds.width, height: bounds.height)
        panel.isReleasedWhenClosed = false
        panel.delegate = self

        let host = NSView(frame: panel.contentLayoutRect)
        host.wantsLayer = true
        host.layer?.backgroundColor = NSColor.black.cgColor
        pictureLayer.frame = host.bounds
        pictureLayer.contentsGravity = .resizeAspect
        pictureLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        host.layer?.addSublayer(pictureLayer)
        panel.contentView = host
        panel.center()
        panel.orderFrontRegardless()
    }

    /// Starts the capture. Returns a message when it could not start.
    func start() async -> String? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false,
                                                                              onScreenWindowsOnly: false)
            guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
                return "That display is not available to capture."
            }
            // Our own window must not be in the picture: on the display it is
            // sitting on, that is a hall of mirrors.
            let ownWindows = content.windows.filter { $0.owningApplication?.processID
                == ProcessInfo.processInfo.processIdentifier }
            let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
            let configuration = SCStreamConfiguration()
            configuration.width = display.width
            configuration.height = display.height
            configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
            configuration.queueDepth = 3
            configuration.showsCursor = true
            let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            try await stream.startCapture()
            self.stream = stream
            return nil
        } catch {
            return "The display could not be captured: \(error.localizedDescription)"
        }
    }

    func stop() {
        let stream = self.stream
        self.stream = nil
        panel.delegate = nil
        panel.close()
        guard let stream else { return }
        Task { try? await stream.stopCapture() }
    }

    // MARK: Frames

    nonisolated func stream(_ stream: SCStream,
                            didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                            of type: SCStreamOutputType) {
        guard type == .screen,
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let surface = CVPixelBufferGetIOSurface(buffer)?.takeUnretainedValue()
        else { return }
        Task { @MainActor [weak self] in
            // An IOSurface is what a layer takes directly; no copy, no
            // CIContext, no per-frame allocation.
            self?.pictureLayer.contents = surface
        }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor [weak self] in self?.onClose() }
    }
}

extension DisplayStreamWindowController: NSWindowDelegate {
    nonisolated func windowWillClose(_ notification: Notification) {
        Task { @MainActor [weak self] in self?.onClose() }
    }
}
