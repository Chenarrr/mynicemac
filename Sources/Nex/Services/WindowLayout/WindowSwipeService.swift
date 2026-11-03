import AppKit
import ApplicationServices

/// Two fingers across a window's title bar place it: sideways for a half,
/// up to maximize, down to minimize, each way changeable. The tap only
/// listens, on the input thread, so scrolling is never held or eaten; a
/// gesture that does not start on a title bar is ignored whole.
@MainActor
final class WindowSwipeService {
    static let shared = WindowSwipeService()

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    /// Touched only on the input thread, by the tap callback.
    nonisolated(unsafe) private static var gesture: (window: AXUIElement, pid: pid_t, dx: CGFloat, dy: CGFloat)?

    func sync() {
        let wanted = AppFeature.windowLayout.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.windowSwipeEnabled) && AXIsProcessTrusted()
        if wanted, tap == nil {
            let callback: CGEventTapCallBack = { _, type, event, _ in
                WindowSwipeService.observe(type: type, event: event)
                return Unmanaged.passUnretained(event)
            }
            guard let created = NexEventTap.create(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                                  eventsOfInterest: CGEventMask(1 << CGEventType.scrollWheel.rawValue),
                                                  callback: callback, userInfo: nil) else { return }
            tap = created
            source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, created, 0)
            if let source { PointerTapRunLoop.add(source) }
            CGEvent.tapEnable(tap: created, enable: true)
        } else if !wanted, let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            if let source { PointerTapRunLoop.remove(source, invalidating: tap) }
            self.tap = nil
            source = nil
        }
    }

    nonisolated private static func observe(type: CGEventType, event: CGEvent) {
        guard type == .scrollWheel, event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0,
              event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0,
              let nsEvent = NSEvent(cgEvent: event) else { return }
        switch nsEvent.phase {
        case .began:
            gesture = window(at: event.location).map { ($0.window, $0.pid, 0, 0) }
        case .changed:
            guard var current = gesture else { return }
            // The fingers' own travel, whatever the scrolling direction is set to.
            let sign: CGFloat = nsEvent.isDirectionInvertedFromDevice ? 1 : -1
            current.dx += nsEvent.scrollingDeltaX * sign
            current.dy += nsEvent.scrollingDeltaY * sign
            gesture = current
        case .ended, .cancelled:
            guard let finished = gesture else { return }
            gesture = nil
            guard let direction = WindowSwipeSupport.direction(dx: finished.dx, dy: finished.dy) else { return }
            let window = finished.window, pid = finished.pid
            DispatchQueue.main.async {
                MainActor.assumeIsolated { WindowSwipeService.shared.act(direction, on: window, pid: pid) }
            }
        default:
            break
        }
    }

    /// The window whose title bar is under the point, if any.
    nonisolated private static func window(at point: CGPoint) -> (window: AXUIElement, pid: pid_t)? {
        let system = AXUIElementCreateSystemWide()
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success, let hit else { return nil }
        var value: CFTypeRef?
        let window: AXUIElement
        if AXUIElementCopyAttributeValue(hit, kAXWindowAttribute as CFString, &value) == .success, let value,
           CFGetTypeID(value) == AXUIElementGetTypeID() {
            window = value as! AXUIElement
        } else {
            window = hit
        }
        var position: CFTypeRef?, size: CFTypeRef?, pid: pid_t = 0
        AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &position)
        AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &size)
        AXUIElementGetPid(window, &pid)
        var origin = CGPoint.zero, extent = CGSize.zero
        guard let position, let size, pid != getpid(),
              AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &extent),
              WindowSwipeSupport.onTitleBar(point, window: CGRect(origin: origin, size: extent)) else { return nil }
        return (window, pid)
    }

    private func act(_ direction: WindowSwipeDirection, on window: AXUIElement, pid: pid_t) {
        let choice = WindowSwipeSupport.action(for: direction)
        if choice == WindowSwipeSupport.nothing { return }
        if choice == WindowSwipeSupport.minimize {
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
            return
        }
        guard let action = WindowLayoutAction(rawValue: choice) else { return }
        // The swiped window comes forward first: the layouts act on the window in front.
        NSRunningApplication(processIdentifier: pid)?.activate()
        AXUIElementPerformAction(window, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            _ = WindowLayoutService.shared.apply(action)
        }
    }
}
