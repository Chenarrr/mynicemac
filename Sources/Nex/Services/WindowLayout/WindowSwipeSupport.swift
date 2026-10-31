import CoreGraphics
import Foundation

/// The pure half of title bar swipes: which way a two-finger swipe went, and
/// what each way does.
enum WindowSwipeDirection: String, CaseIterable {
    case left, right, up, down

    var key: String {
        switch self {
        case .left: DefaultsKey.windowSwipeLeft
        case .right: DefaultsKey.windowSwipeRight
        case .up: DefaultsKey.windowSwipeUp
        case .down: DefaultsKey.windowSwipeDown
        }
    }

    var title: String {
        switch self {
        case .left: "Swipe left"
        case .right: "Swipe right"
        case .up: "Swipe up"
        case .down: "Swipe down"
        }
    }

    var defaultAction: String {
        switch self {
        case .left: WindowLayoutAction.leftHalf.rawValue
        case .right: WindowLayoutAction.rightHalf.rawValue
        case .up: WindowLayoutAction.maximize.rawValue
        case .down: WindowSwipeSupport.minimize
        }
    }
}

enum WindowSwipeSupport {
    static let minimize = "minimize"
    static let nothing = "none"
    /// Points of finger travel before a swipe counts.
    static let threshold: CGFloat = 60
    /// How deep the band under a window's top edge is that counts as its
    /// title bar.
    static let titleBarDepth: CGFloat = 40

    /// The choices offered for each way, in the order the picker lists them.
    static let choices: [(String, String)] = [
        (WindowLayoutAction.leftHalf.rawValue, "Left half"),
        (WindowLayoutAction.rightHalf.rawValue, "Right half"),
        (WindowLayoutAction.maximize.rawValue, "Maximize"),
        (WindowLayoutAction.center.rawValue, "Center"),
        (WindowLayoutAction.restore.rawValue, "Restore"),
        (WindowLayoutAction.nextDisplay.rawValue, "Next display"),
        (minimize, "Minimize"),
        (nothing, "Nothing"),
    ]

    /// One way for one gesture: clearly sideways or clearly up or down, far
    /// enough, or none at all. Travel is the fingers' own (down is positive).
    static func direction(dx: CGFloat, dy: CGFloat, threshold: CGFloat = threshold) -> WindowSwipeDirection? {
        if abs(dx) >= threshold, abs(dx) > abs(dy) * 2 { return dx > 0 ? .right : .left }
        if abs(dy) >= threshold, abs(dy) > abs(dx) * 2 { return dy > 0 ? .down : .up }
        return nil
    }

    /// Whether a point (top-left coordinates) is on a window's title bar.
    static func onTitleBar(_ point: CGPoint, window: CGRect) -> Bool {
        point.x >= window.minX && point.x <= window.maxX
            && point.y >= window.minY && point.y <= window.minY + titleBarDepth
    }

    static func action(for direction: WindowSwipeDirection, _ defaults: UserDefaults = .standard) -> String {
        defaults.string(forKey: direction.key) ?? direction.defaultAction
    }
}
