import AppKit
import ScreenCaptureKit
import os

/// One still of the built-in display, captured the moment the fold triggers.
@MainActor
final class NexfoldScreenCaptureService {

    private(set) var image: CGImage?
    private var filter: SCContentFilter?
    private var filterDisplay: CGDirectDisplayID?
    private var inFlight: Task<CGImage?, Never>?

    func discard() {
        image = nil
    }

    func invalidateFilter() {
        filter = nil
        filterDisplay = nil
    }

    /// Builds the capture filter ahead of time; enumerating windows takes ~70 ms.
    func warm() async {
        guard let id = NSScreen.builtIn?.displayID, id != 0, filter == nil || filterDisplay != id else { return }
        await rebuildFilter(display: id)
    }

    /// Captures once. Concurrent callers share the same in-flight capture.
    @discardableResult
    func capture() async -> CGImage? {
        if let inFlight { return await inFlight.value }
        let task = Task<CGImage?, Never> { [weak self] in
            guard let self else { return nil }
            let image = await self.performCapture()
            self.inFlight = nil
            return image
        }
        inFlight = task
        return await task.value
    }

    private func performCapture() async -> CGImage? {
        guard let screen = NSScreen.builtIn else { return nil }
        let id = screen.displayID
        guard id != 0 else { return nil }
        if filter == nil || filterDisplay != id {
            await rebuildFilter(display: id)
        }
        guard let filter else { return nil }
        let configuration = SCStreamConfiguration()
        configuration.width = Int(filter.contentRect.width * CGFloat(filter.pointPixelScale))
        configuration.height = Int(filter.contentRect.height * CGFloat(filter.pointPixelScale))
        configuration.showsCursor = false
        configuration.captureResolution = .best
        configuration.scalesToFit = false
        configuration.colorSpaceName = FoldRenderer.colourSpace
        do {
            let captured = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
            image = captured
            return captured
        } catch {
            NexfoldLog.capture.error("snapshot failed: \(String(describing: error), privacy: .public)")
            invalidateFilter()
            return nil
        }
    }

    private func rebuildFilter(display id: CGDirectDisplayID) async {
        filter = await NexfoldCaptureFilterFactory.make(display: id)
        filterDisplay = filter == nil ? nil : id
    }
}

/// Builds a display filter that excludes this app's own windows, so the
/// overlay can never capture itself.
enum NexfoldCaptureFilterFactory {
    @MainActor
    static func make(display id: CGDirectDisplayID) async -> SCContentFilter? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == id }) else { return nil }
            // Every window of this process, by pid rather than bundle id: the
            // developer build carries another id, and the panel, Settings and
            // the overlay itself must never end up inside the picture.
            let pid = ProcessInfo.processInfo.processIdentifier
            let own = content.applications.filter { $0.processID == pid }
            return SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        } catch {
            NexfoldLog.capture.error("shareable content failed: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}

extension NSScreen {
    /// The MacBook's own display, or `nil` in clamshell mode with only
    /// external displays attached.
    static var builtIn: NSScreen? {
        screens.first { CGDisplayIsBuiltin($0.displayID) != 0 }
    }
}

enum NexfoldLog {
    static let capture = Logger(subsystem: Bundle.main.bundleIdentifier ?? "nex", category: "nexfold")
}
