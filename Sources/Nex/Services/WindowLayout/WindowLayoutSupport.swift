
import CoreGraphics
import Foundation

enum WindowLayoutTargetCapability: Equatable {
    case position
    case frame
    case fullScreen
}

enum WindowLayoutAction: String, CaseIterable, Identifiable {
    case leftHalf, rightHalf, topHalf, bottomHalf, centerHalf
    case leftThird, centerThird, rightThird, leftTwoThirds, rightTwoThirds
    case topLeftSixth, topCenterSixth, topRightSixth
    case bottomLeftSixth, bottomCenterSixth, bottomRightSixth
    case topLeft, topRight, bottomLeft, bottomRight
    case maximize, marginMaximize, fullScreen, center
    case previousDisplay, nextDisplay, restore
    // Rectangle's remaining menu, so that app can go: fourths, the middle
    // two thirds, height only, grow, shrink, and push to an edge.
    case centerTwoThirds
    case firstFourth, secondFourth, thirdFourth, lastFourth, firstThreeFourths, lastThreeFourths
    case maximizeHeight, larger, smaller
    case moveUp, moveDown, moveLeft, moveRight

    var id: String { rawValue }

    static let shortcutActions: [WindowLayoutAction] = [
        .leftHalf, .rightHalf, .topHalf, .bottomHalf, .centerHalf,
        .leftThird, .centerThird, .rightThird, .leftTwoThirds, .rightTwoThirds,
        .topLeftSixth, .topCenterSixth, .topRightSixth,
        .bottomLeftSixth, .bottomCenterSixth, .bottomRightSixth,
        .topLeft, .topRight, .bottomLeft, .bottomRight,
        .maximize, .marginMaximize, .fullScreen, .center, .restore,
        .previousDisplay, .nextDisplay,
        .centerTwoThirds, .firstFourth, .secondFourth, .thirdFourth, .lastFourth, .firstThreeFourths, .lastThreeFourths, .maximizeHeight, .larger, .smaller, .moveUp, .moveDown, .moveLeft, .moveRight,
    ]

    var supportsShortcut: Bool {
        Self.shortcutActions.contains(self)
    }

    var targetCapability: WindowLayoutTargetCapability {
        switch self {
        case .center, .restore:
            return .position
        case .fullScreen:
            return .fullScreen
        default:
            return .frame
        }
    }

    var shortcutID: UInt32 {
        switch self {
        case .leftHalf: return 30
        case .rightHalf: return 31
        case .topHalf: return 32
        case .bottomHalf: return 33
        case .topLeft: return 34
        case .topRight: return 35
        case .bottomLeft: return 36
        case .bottomRight: return 37
        case .maximize: return 38
        case .center: return 39
        case .restore: return 40
        case .leftThird: return 41
        case .centerThird: return 42
        case .rightThird: return 43
        case .leftTwoThirds: return 44
        case .rightTwoThirds: return 45
        case .nextDisplay: return 46
        case .topLeftSixth: return 47
        case .topCenterSixth: return 48
        case .topRightSixth: return 49
        case .bottomLeftSixth: return 50
        case .bottomCenterSixth: return 51
        case .bottomRightSixth: return 52
        case .fullScreen: return 53
        case .previousDisplay: return 54
        case .marginMaximize: return 55
        case .centerHalf: return 57
        case .centerTwoThirds: return 60
        case .firstFourth: return 61
        case .secondFourth: return 62
        case .thirdFourth: return 63
        case .lastFourth: return 64
        case .firstThreeFourths: return 65
        case .lastThreeFourths: return 66
        case .maximizeHeight: return 67
        case .larger: return 68
        case .smaller: return 69
        case .moveUp: return 70
        case .moveDown: return 71
        case .moveLeft: return 72
        case .moveRight: return 73
        }
    }

    init?(shortcutID: UInt32) {
        guard let action = Self.allCases.first(where: { $0.shortcutID == shortcutID }) else { return nil }
        self = action
    }

    var shortcutKey: String {
        switch self {
        case .leftHalf: return DefaultsKey.windowLayoutShortcutLeft
        case .rightHalf: return DefaultsKey.windowLayoutShortcutRight
        case .topHalf: return DefaultsKey.windowLayoutShortcutTop
        case .bottomHalf: return DefaultsKey.windowLayoutShortcutBottom
        case .centerHalf: return DefaultsKey.windowLayoutShortcutCenterHalf
        case .topLeft: return DefaultsKey.windowLayoutShortcutTopLeft
        case .topRight: return DefaultsKey.windowLayoutShortcutTopRight
        case .bottomLeft: return DefaultsKey.windowLayoutShortcutBottomLeft
        case .bottomRight: return DefaultsKey.windowLayoutShortcutBottomRight
        case .maximize: return DefaultsKey.windowLayoutShortcutMaximize
        case .marginMaximize: return DefaultsKey.windowLayoutShortcutMarginMaximize
        case .fullScreen: return DefaultsKey.windowLayoutShortcutFullScreen
        case .center: return DefaultsKey.windowLayoutShortcutCenter
        case .restore: return DefaultsKey.windowLayoutShortcutRestore
        case .leftThird: return DefaultsKey.windowLayoutShortcutLeftThird
        case .centerThird: return DefaultsKey.windowLayoutShortcutCenterThird
        case .rightThird: return DefaultsKey.windowLayoutShortcutRightThird
        case .leftTwoThirds: return DefaultsKey.windowLayoutShortcutLeftTwoThirds
        case .rightTwoThirds: return DefaultsKey.windowLayoutShortcutRightTwoThirds
        case .previousDisplay: return DefaultsKey.windowLayoutShortcutPreviousDisplay
        case .nextDisplay: return DefaultsKey.windowLayoutShortcutNextDisplay
        case .topLeftSixth: return DefaultsKey.windowLayoutShortcutTopLeftSixth
        case .topCenterSixth: return DefaultsKey.windowLayoutShortcutTopCenterSixth
        case .topRightSixth: return DefaultsKey.windowLayoutShortcutTopRightSixth
        case .bottomLeftSixth: return DefaultsKey.windowLayoutShortcutBottomLeftSixth
        case .bottomCenterSixth: return DefaultsKey.windowLayoutShortcutBottomCenterSixth
        case .bottomRightSixth: return DefaultsKey.windowLayoutShortcutBottomRightSixth
        case .centerTwoThirds: return DefaultsKey.windowLayoutShortcutCenterTwoThirds
        case .firstFourth: return DefaultsKey.windowLayoutShortcutFirstFourth
        case .secondFourth: return DefaultsKey.windowLayoutShortcutSecondFourth
        case .thirdFourth: return DefaultsKey.windowLayoutShortcutThirdFourth
        case .lastFourth: return DefaultsKey.windowLayoutShortcutLastFourth
        case .firstThreeFourths: return DefaultsKey.windowLayoutShortcutFirstThreeFourths
        case .lastThreeFourths: return DefaultsKey.windowLayoutShortcutLastThreeFourths
        case .maximizeHeight: return DefaultsKey.windowLayoutShortcutMaximizeHeight
        case .larger: return DefaultsKey.windowLayoutShortcutLarger
        case .smaller: return DefaultsKey.windowLayoutShortcutSmaller
        case .moveUp: return DefaultsKey.windowLayoutShortcutMoveUp
        case .moveDown: return DefaultsKey.windowLayoutShortcutMoveDown
        case .moveLeft: return DefaultsKey.windowLayoutShortcutMoveLeft
        case .moveRight: return DefaultsKey.windowLayoutShortcutMoveRight
        }
    }

    /// Existing actions keep their established shortcuts. New actions start
    /// unassigned so enabling Window Layout never claims extra system-wide
    /// combinations without an explicit choice.
    var defaultShortcut: GlobalShortcut? {
        switch self {
        case .leftHalf: return .windowLayoutLeftDefault
        case .rightHalf: return .windowLayoutRightDefault
        case .topHalf: return .windowLayoutTopDefault
        case .bottomHalf: return .windowLayoutBottomDefault
        case .topLeft: return .windowLayoutTopLeftDefault
        case .topRight: return .windowLayoutTopRightDefault
        case .bottomLeft: return .windowLayoutBottomLeftDefault
        case .bottomRight: return .windowLayoutBottomRightDefault
        case .maximize: return .windowLayoutMaximizeDefault
        case .center: return .windowLayoutCenterDefault
        case .restore: return .windowLayoutRestoreDefault
        case .leftThird: return .windowLayoutLeftThirdDefault
        case .centerThird: return .windowLayoutCenterThirdDefault
        case .rightThird: return .windowLayoutRightThirdDefault
        case .leftTwoThirds: return .windowLayoutLeftTwoThirdsDefault
        case .rightTwoThirds: return .windowLayoutRightTwoThirdsDefault
        case .nextDisplay: return .windowLayoutNextDisplayDefault
        case .topLeftSixth, .topCenterSixth, .topRightSixth,
                .bottomLeftSixth, .bottomCenterSixth, .bottomRightSixth,
                .marginMaximize, .fullScreen, .previousDisplay, .centerHalf,
                .centerTwoThirds, .firstFourth, .secondFourth, .thirdFourth, .lastFourth, .firstThreeFourths, .lastThreeFourths, .maximizeHeight, .larger, .smaller, .moveUp, .moveDown, .moveLeft, .moveRight:
            // New actions must never claim a system-wide combination unasked.
            return nil
        }
    }

    /// Stored value meaning the user removed this action's shortcut
    ///: most people use a handful of layouts, and every registered
    /// hotkey occupies a system-wide key combo other apps then cannot use.
    static let clearedShortcutStorageValue = "none"

    /// Resolves a stored shortcut value: the saved shortcut, the default when
    /// nothing was saved or the value is corrupt, or nil when the user
    /// explicitly cleared it.
    static func resolvedShortcut(storedValue: String?,
                                 defaultShortcut: GlobalShortcut?) -> GlobalShortcut? {
        guard let storedValue else { return defaultShortcut }
        if storedValue == clearedShortcutStorageValue { return nil }
        return GlobalShortcut(storageValue: storedValue) ?? defaultShortcut
    }

    /// The action's effective shortcut; nil when the user removed it.
    var savedShortcut: GlobalShortcut? {
        Self.resolvedShortcut(storedValue: UserDefaults.standard.string(forKey: shortcutKey),
                              defaultShortcut: defaultShortcut)
    }

    /// Which actions the user hid from the layout grid, parsed from the
    /// stored comma-separated list. Unknown names are dropped, so a value
    /// written by a newer version never corrupts the set. Hiding only
    /// declutters the grid; an assigned shortcut keeps working.
    static func hiddenActions(from storedValue: String) -> Set<WindowLayoutAction> {
        Set(storedValue.split(separator: ",")
            .compactMap { WindowLayoutAction(rawValue: $0.trimmingCharacters(in: .whitespaces)) })
    }

    /// The storage value for a hidden set: sorted so equal sets always
    /// serialize identically.
    static func hiddenActionsStorageValue(_ actions: Set<WindowLayoutAction>) -> String {
        actions.map(\.rawValue).sorted().joined(separator: ",")
    }

    func title(_ text: WindowLayoutFeatureStrings) -> String {
        switch self {
        case .leftHalf: return text.leftHalf
        case .rightHalf: return text.rightHalf
        case .topHalf: return text.topHalf
        case .bottomHalf: return text.bottomHalf
        case .centerHalf: return text.centerHalf
        case .topLeft: return text.topLeft
        case .topRight: return text.topRight
        case .bottomLeft: return text.bottomLeft
        case .bottomRight: return text.bottomRight
        case .maximize: return text.maximize
        case .marginMaximize: return text.marginMaximize
        case .fullScreen: return text.fullScreen
        case .center: return text.center
        case .restore: return text.restore
        case .leftThird: return text.leftThird
        case .centerThird: return text.centerThird
        case .rightThird: return text.rightThird
        case .leftTwoThirds: return text.leftTwoThirds
        case .rightTwoThirds: return text.rightTwoThirds
        case .topLeftSixth: return text.topLeftSixth
        case .topCenterSixth: return text.topCenterSixth
        case .topRightSixth: return text.topRightSixth
        case .bottomLeftSixth: return text.bottomLeftSixth
        case .bottomCenterSixth: return text.bottomCenterSixth
        case .bottomRightSixth: return text.bottomRightSixth
        case .previousDisplay: return text.previousDisplay
        case .nextDisplay: return text.nextDisplay
        // ponytail: English only, like the rest of what this fork adds.
        case .centerTwoThirds: return "Center Two Thirds"
        case .firstFourth: return "First Fourth"
        case .secondFourth: return "Second Fourth"
        case .thirdFourth: return "Third Fourth"
        case .lastFourth: return "Last Fourth"
        case .firstThreeFourths: return "First Three Fourths"
        case .lastThreeFourths: return "Last Three Fourths"
        case .maximizeHeight: return "Maximize Height"
        case .larger: return "Larger"
        case .smaller: return "Smaller"
        case .moveUp: return "Move Up"
        case .moveDown: return "Move Down"
        case .moveLeft: return "Move Left"
        case .moveRight: return "Move Right"
        }
    }

    /// Shared by every place that presents an individual placement action.
    var symbolName: String {
        switch self {
        case .leftHalf: return "rectangle.lefthalf.inset.filled"
        case .rightHalf: return "rectangle.righthalf.inset.filled"
        case .leftThird: return "rectangle.leftthird.inset.filled"
        case .rightThird: return "rectangle.rightthird.inset.filled"
        case .topHalf: return "rectangle.topthird.inset.filled"
        case .bottomHalf: return "rectangle.bottomthird.inset.filled"
        case .centerHalf: return "rectangle.center.inset.filled"
        case .centerThird: return "rectangle.center.inset.filled"
        case .leftTwoThirds: return "rectangle.leadinghalf.filled"
        case .rightTwoThirds: return "rectangle.trailinghalf.filled"
        case .topLeftSixth, .topLeft: return "arrow.up.left"
        case .topCenterSixth: return "arrow.up"
        case .topRightSixth, .topRight: return "arrow.up.right"
        case .bottomLeftSixth, .bottomLeft: return "arrow.down.left"
        case .bottomCenterSixth: return "arrow.down"
        case .bottomRightSixth, .bottomRight: return "arrow.down.right"
        case .maximize: return "arrow.up.left.and.arrow.down.right"
        case .marginMaximize: return "rectangle.inset.filled"
        case .fullScreen: return "rectangle.fill"
        case .center: return "scope"
        case .previousDisplay: return "arrow.left.to.line"
        case .nextDisplay: return "arrow.right.to.line"
        case .restore: return "arrow.uturn.backward"
        case .centerTwoThirds: return "rectangle.center.inset.filled"
        case .firstFourth: return "rectangle.leftthird.inset.filled"
        case .secondFourth: return "rectangle.center.inset.filled"
        case .thirdFourth: return "rectangle.center.inset.filled"
        case .lastFourth: return "rectangle.rightthird.inset.filled"
        case .firstThreeFourths: return "rectangle.leadinghalf.filled"
        case .lastThreeFourths: return "rectangle.trailinghalf.filled"
        case .maximizeHeight: return "arrow.up.and.down"
        case .larger: return "plus.rectangle"
        case .smaller: return "minus.rectangle"
        case .moveUp: return "arrow.up.to.line"
        case .moveDown: return "arrow.down.to.line"
        case .moveLeft: return "arrow.left.to.line.compact"
        case .moveRight: return "arrow.right.to.line.compact"
        }
    }
}

/// The configurable spacing around snapped windows. Values are
/// in pixels, offering standard spacing presets (0 to 128 px).
enum WindowLayoutGaps {
    static let presets: [Int] = [0, 8, 16, 32, 64, 128]

    static var windowGap: CGFloat {
        CGFloat(UserDefaults.standard.integer(forKey: DefaultsKey.windowLayoutWindowGap))
    }

    static var screenGap: CGFloat {
        CGFloat(UserDefaults.standard.integer(forKey: DefaultsKey.windowLayoutScreenGap))
    }
}

/// What a placement shortcut does when it is pressed again with the window
/// already where it put it. Rectangle calls this "subsequent execution".
enum WindowLayoutRepeatBehavior: String, CaseIterable, Identifiable {
    /// A half steps down to a third, then out to two thirds, then back to the
    /// half. Rectangle's own default, and ours.
    case cycleSizes
    /// The window keeps being pushed that way: out through the edge and onto
    /// the display beside it.
    case nextDisplay
    /// Nothing. The second press leaves the window exactly where the first
    /// press put it.
    case stay

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cycleSizes: return "Cycle sizes"
        case .nextDisplay: return "Move to the next display"
        case .stay: return "Do nothing"
        }
    }

    var detail: String {
        switch self {
        case .cycleSizes: return "Left Half again makes a third, then two thirds, then a half again."
        case .nextDisplay: return "Left Half again pushes the window onto the display to the left."
        case .stay: return "The window stays where the first press put it."
        }
    }

    static let fallback = WindowLayoutRepeatBehavior.cycleSizes

    static func stored(_ defaults: UserDefaults = .standard) -> WindowLayoutRepeatBehavior {
        defaults.string(forKey: DefaultsKey.windowLayoutRepeatBehavior)
            .flatMap(WindowLayoutRepeatBehavior.init(rawValue:)) ?? fallback
    }

    static func store(_ behavior: WindowLayoutRepeatBehavior, in defaults: UserDefaults = .standard) {
        defaults.set(behavior.rawValue, forKey: DefaultsKey.windowLayoutRepeatBehavior)
    }
}

/// Apps whose windows Window Layout leaves alone — Rectangle's "Ignore
/// <app>". An ignored app keeps its own window shortcuts and its own idea of
/// what dragging to an edge means; nothing here moves its windows.
///
/// ponytail: a bundle-identifier list in UserDefaults, like every other
/// per-app list in the app. No store, no model object.
enum WindowLayoutIgnoredApps {
    static func list(_ defaults: UserDefaults = .standard) -> [String] {
        defaults.stringArray(forKey: DefaultsKey.windowLayoutIgnoredApps) ?? []
    }

    static func contains(_ bundleID: String?, in list: [String]) -> Bool {
        guard let bundleID, !bundleID.isEmpty else { return false }
        return list.contains { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    static func isIgnored(_ bundleID: String?, defaults: UserDefaults = .standard) -> Bool {
        contains(bundleID, in: list(defaults))
    }
}

/// Which edge the todo app keeps for itself.
enum WindowLayoutTodoSide: String, CaseIterable, Identifiable {
    case left, right
    var id: String { rawValue }
    var title: String { self == .left ? "Left edge" : "Right edge" }
}

/// Todo mode: one app keeps a strip down one side of the screen, and every
/// other window is placed in what is left. Rectangle's own arrangement, for
/// the list or the notes a person wants beside their work all day.
///
/// ponytail: the strip is a fraction of the visible frame, not a remembered
/// pixel width. It then means the same thing on a laptop and on a 34" monitor.
enum WindowLayoutTodo {
    /// Narrower than a tenth is not a window, wider than a half is not a
    /// strip.
    static let minimumFraction = 0.1
    static let maximumFraction = 0.5
    static let defaultFraction = 0.25

    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: DefaultsKey.windowLayoutTodoEnabled)
    }

    static func bundleID(_ defaults: UserDefaults = .standard) -> String? {
        let stored = defaults.string(forKey: DefaultsKey.windowLayoutTodoApp) ?? ""
        return stored.isEmpty ? nil : stored
    }

    static func side(_ defaults: UserDefaults = .standard) -> WindowLayoutTodoSide {
        defaults.string(forKey: DefaultsKey.windowLayoutTodoSide)
            .flatMap(WindowLayoutTodoSide.init(rawValue:)) ?? .right
    }

    static func fraction(_ defaults: UserDefaults = .standard) -> Double {
        let stored = defaults.double(forKey: DefaultsKey.windowLayoutTodoWidth)
        guard stored > 0 else { return defaultFraction }
        return min(max(stored, minimumFraction), maximumFraction)
    }

    /// True when the mode is on and has an app to keep the strip for. Without
    /// one, nothing reserves anything — an empty strip helps no one.
    static func isActive(_ defaults: UserDefaults = .standard) -> Bool {
        isEnabled(defaults) && bundleID(defaults) != nil
    }

    /// The strip itself.
    static func reservedFrame(in visibleFrame: CGRect,
                              side: WindowLayoutTodoSide,
                              fraction: Double) -> CGRect {
        let clamped = min(max(fraction, minimumFraction), maximumFraction)
        let width = (visibleFrame.width * clamped).rounded()
        let x = side == .left ? visibleFrame.minX : visibleFrame.maxX - width
        return CGRect(x: x, y: visibleFrame.minY, width: width, height: visibleFrame.height)
    }

    /// What every other window is placed inside.
    static func workArea(in visibleFrame: CGRect,
                         side: WindowLayoutTodoSide,
                         fraction: Double) -> CGRect {
        let reserved = reservedFrame(in: visibleFrame, side: side, fraction: fraction)
        let width = visibleFrame.width - reserved.width
        let x = side == .left ? reserved.maxX : visibleFrame.minX
        return CGRect(x: x, y: visibleFrame.minY, width: width, height: visibleFrame.height)
    }
}

enum WindowLayoutGeometry {
    /// Points the settle path allows a window to miss its target by. Display
    /// transfer uses the same value to treat a window as filling the source
    /// or flush with an edge, so tuning settle cannot split those checks.
    static let frameTolerance: CGFloat = 8

    static func effectiveAction(for action: WindowLayoutAction,
                                current _: CGRect,
                                visibleFrame _: CGRect,
                                previousAction: WindowLayoutAction? = nil,
                                behavior: WindowLayoutRepeatBehavior = .fallback) -> WindowLayoutAction {
        if behavior == .stay { return action }
        if action == .topHalf, previousAction == .topHalf {
            return .maximize
        }
        if behavior == .cycleSizes, let next = cycled(action, previousAction: previousAction) {
            return next
        }
        return action
    }

    /// Where a repeated side or centre half goes while cycling: half, third,
    /// two thirds, and round again. The previous action is the one that was
    /// actually applied, so the cycle needs no counter of its own — asking for
    /// a half while sitting on that side's third is step two by definition.
    ///
    /// Only the horizontal family cycles. There are no vertical thirds to step
    /// through, so top and bottom keep the promotion to maximize above.
    static func cycled(_ action: WindowLayoutAction,
                       previousAction: WindowLayoutAction?) -> WindowLayoutAction? {
        guard let previousAction else { return nil }
        switch action {
        case .leftHalf:
            switch previousAction {
            case .leftHalf: return .leftThird
            case .leftThird: return .leftTwoThirds
            case .leftTwoThirds: return .leftHalf
            default: return nil
            }
        case .rightHalf:
            switch previousAction {
            case .rightHalf: return .rightThird
            case .rightThird: return .rightTwoThirds
            case .rightTwoThirds: return .rightHalf
            default: return nil
            }
        case .centerHalf:
            switch previousAction {
            case .centerHalf: return .centerThird
            case .centerThird: return .centerTwoThirds
            case .centerTwoThirds: return .centerHalf
            default: return nil
            }
        default: return nil
        }
    }

    /// Where a repeated side action goes: asking for the same side again keeps
    /// pushing that way, so the window leaves through that edge and lands
    /// against the opposite one on the display beside it. Top and bottom keep
    /// promoting to maximize instead.
    static func displayCrossing(
        for action: WindowLayoutAction,
        previousAction: WindowLayoutAction?
    ) -> (action: WindowLayoutAction, movingRight: Bool)? {
        guard action == previousAction else { return nil }
        switch action {
        case .leftHalf: return (.rightHalf, false)
        case .rightHalf: return (.leftHalf, true)
        default: return nil
        }
    }

    /// The display sitting on one side of this one. Only a display that starts
    /// further along that side counts, so one stacked above or below never
    /// answers a sideways push, and the nearest one wins when several share an
    /// edge. Next and previous display keep their own order, which cycles
    /// through every screen.
    static func horizontalNeighbourIndex(currentIndex: Int,
                                         frames: [CGRect],
                                         movingRight: Bool) -> Int? {
        guard frames.indices.contains(currentIndex) else { return nil }
        let current = frames[currentIndex]
        return frames.indices
            .filter { movingRight ? frames[$0].minX > current.minX : frames[$0].minX < current.minX }
            .min { lhs, rhs in
                let lhsFrame = frames[lhs]
                let rhsFrame = frames[rhs]
                if lhsFrame.minX != rhsFrame.minX {
                    return movingRight ? lhsFrame.minX < rhsFrame.minX : lhsFrame.minX > rhsFrame.minX
                }
                let lhsDistance = abs(lhsFrame.midY - current.midY)
                let rhsDistance = abs(rhsFrame.midY - current.midY)
                if lhsDistance != rhsDistance { return lhsDistance < rhsDistance }
                return lhs < rhs
            }
    }

    static func rect(for action: WindowLayoutAction,
                     current: CGRect,
                     visibleFrame: CGRect,
                     windowGap: CGFloat = 0,
                     screenGap: CGFloat = 0) -> CGRect {
        // Only placements that tile against the screen edge take the screen
        // gap. The exempt actions keep their own geometry: margin maximize's
        // percentage margin, center's size clamp, and the pass-through
        // actions that return the current frame.
        let frame: CGRect
        switch action {
        case .marginMaximize, .center, .restore, .previousDisplay, .nextDisplay, .fullScreen,
                .maximizeHeight, .larger, .smaller, .moveUp, .moveDown, .moveLeft, .moveRight:
            frame = visibleFrame
        default:
            frame = screenGapFrame(visibleFrame, screenGap: screenGap)
        }
        let rect = ungappedRect(for: action, current: current, visibleFrame: frame)
        return windowGapped(rect, for: action, in: frame, windowGap: windowGap)
    }

    /// The visible frame pulled in by the screen gap on every side. The inset
    /// keeps at least 80pt of layout space per axis, so an oversized gap on a
    /// small display degrades instead of inverting the frame.
    static func screenGapFrame(_ visibleFrame: CGRect, screenGap: CGFloat) -> CGRect {
        guard screenGap > 0 else { return visibleFrame }
        let dx = min(screenGap, max(0, (visibleFrame.width - 80) / 2))
        let dy = min(screenGap, max(0, (visibleFrame.height - 80) / 2))
        return visibleFrame.insetBy(dx: dx, dy: dy)
    }

    /// Shaves half the window gap off every edge a placement shares with a
    /// neighbouring one, so two adjacent windows end up exactly `windowGap`
    /// apart — the gap is the total distance, not applied by both sides. An
    /// edge is shared exactly when it does not lie on the (screen-gapped)
    /// visible frame. Actions that do not tile the screen have no neighbours
    /// and keep their frames.
    private static func windowGapped(_ rect: CGRect,
                                     for action: WindowLayoutAction,
                                     in frame: CGRect,
                                     windowGap: CGFloat) -> CGRect {
        guard windowGap > 0 else { return rect }
        switch action {
        case .maximize, .marginMaximize, .fullScreen, .center, .restore,
                .previousDisplay, .nextDisplay,
                .maximizeHeight, .larger, .smaller, .moveUp, .moveDown, .moveLeft, .moveRight:
            return rect
        default:
            break
        }
        let half = windowGap / 2
        var result = rect
        if result.minX - frame.minX > 1 {
            result.origin.x += half
            result.size.width -= half
        }
        if frame.maxX - result.maxX > 1 {
            result.size.width -= half
        }
        if result.minY - frame.minY > 1 {
            result.origin.y += half
            result.size.height -= half
        }
        if frame.maxY - result.maxY > 1 {
            result.size.height -= half
        }
        result.size.width = max(1, result.size.width)
        result.size.height = max(1, result.size.height)
        return result.integral
    }

    private static func ungappedRect(for action: WindowLayoutAction,
                                     current: CGRect,
                                     visibleFrame: CGRect) -> CGRect {
        let halfWidth = visibleFrame.width / 2
        let halfHeight = visibleFrame.height / 2
        let thirdWidth = visibleFrame.width / 3
        let twoThirdsWidth = thirdWidth * 2
        switch action {
        case .leftHalf:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY,
                          width: halfWidth, height: visibleFrame.height).integral
        case .rightHalf:
            return CGRect(x: visibleFrame.midX, y: visibleFrame.minY,
                          width: halfWidth, height: visibleFrame.height).integral
        case .topHalf:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.midY,
                          width: visibleFrame.width, height: halfHeight).integral
        case .bottomHalf:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY,
                          width: visibleFrame.width, height: halfHeight).integral
        case .centerHalf:
            return CGRect(x: visibleFrame.midX - halfWidth / 2, y: visibleFrame.minY,
                          width: halfWidth, height: visibleFrame.height).integral
        case .leftThird:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY,
                          width: thirdWidth, height: visibleFrame.height).integral
        case .centerThird:
            return CGRect(x: visibleFrame.minX + thirdWidth, y: visibleFrame.minY,
                          width: thirdWidth, height: visibleFrame.height).integral
        case .rightThird:
            return CGRect(x: visibleFrame.maxX - thirdWidth, y: visibleFrame.minY,
                          width: thirdWidth, height: visibleFrame.height).integral
        case .leftTwoThirds:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY,
                          width: twoThirdsWidth, height: visibleFrame.height).integral
        case .rightTwoThirds:
            return CGRect(x: visibleFrame.maxX - twoThirdsWidth, y: visibleFrame.minY,
                          width: twoThirdsWidth, height: visibleFrame.height).integral
        case .topLeftSixth:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.midY,
                          width: thirdWidth, height: halfHeight).integral
        case .topCenterSixth:
            return CGRect(x: visibleFrame.minX + thirdWidth, y: visibleFrame.midY,
                          width: thirdWidth, height: halfHeight).integral
        case .topRightSixth:
            return CGRect(x: visibleFrame.maxX - thirdWidth, y: visibleFrame.midY,
                          width: thirdWidth, height: halfHeight).integral
        case .bottomLeftSixth:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY,
                          width: thirdWidth, height: halfHeight).integral
        case .bottomCenterSixth:
            return CGRect(x: visibleFrame.minX + thirdWidth, y: visibleFrame.minY,
                          width: thirdWidth, height: halfHeight).integral
        case .bottomRightSixth:
            return CGRect(x: visibleFrame.maxX - thirdWidth, y: visibleFrame.minY,
                          width: thirdWidth, height: halfHeight).integral
        case .topLeft:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.midY,
                          width: halfWidth, height: halfHeight).integral
        case .topRight:
            return CGRect(x: visibleFrame.midX, y: visibleFrame.midY,
                          width: halfWidth, height: halfHeight).integral
        case .bottomLeft:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY,
                          width: halfWidth, height: halfHeight).integral
        case .bottomRight:
            return CGRect(x: visibleFrame.midX, y: visibleFrame.minY,
                          width: halfWidth, height: halfHeight).integral
        case .centerTwoThirds:
            return CGRect(x: visibleFrame.minX + thirdWidth / 2, y: visibleFrame.minY,
                          width: twoThirdsWidth, height: visibleFrame.height).integral
        case .firstFourth, .secondFourth, .thirdFourth, .lastFourth:
            let quarter = visibleFrame.width / 4
            let index: CGFloat = action == .firstFourth ? 0 : action == .secondFourth ? 1 : action == .thirdFourth ? 2 : 3
            return CGRect(x: visibleFrame.minX + quarter * index, y: visibleFrame.minY,
                          width: quarter, height: visibleFrame.height).integral
        case .firstThreeFourths:
            return CGRect(x: visibleFrame.minX, y: visibleFrame.minY,
                          width: visibleFrame.width * 0.75, height: visibleFrame.height).integral
        case .lastThreeFourths:
            return CGRect(x: visibleFrame.maxX - visibleFrame.width * 0.75, y: visibleFrame.minY,
                          width: visibleFrame.width * 0.75, height: visibleFrame.height).integral
        case .maximizeHeight:
            let width = min(current.width, visibleFrame.width)
            let x = min(max(current.minX, visibleFrame.minX), visibleFrame.maxX - width)
            return CGRect(x: x, y: visibleFrame.minY, width: width, height: visibleFrame.height).integral
        case .larger, .smaller:
            // A tenth of the screen per press, around the window's own centre,
            // never past the screen and never below a usable size.
            let step: CGFloat = action == .larger ? 1 : -1
            let width = min(visibleFrame.width, max(200, current.width + visibleFrame.width * 0.1 * step))
            let height = min(visibleFrame.height, max(150, current.height + visibleFrame.height * 0.1 * step))
            var rect = CGRect(x: current.midX - width / 2, y: current.midY - height / 2, width: width, height: height)
            rect.origin.x = min(max(rect.minX, visibleFrame.minX), visibleFrame.maxX - width)
            rect.origin.y = min(max(rect.minY, visibleFrame.minY), visibleFrame.maxY - height)
            return rect.integral
        case .moveUp, .moveDown, .moveLeft, .moveRight:
            let width = min(current.width, visibleFrame.width)
            let height = min(current.height, visibleFrame.height)
            var rect = CGRect(origin: current.origin, size: CGSize(width: width, height: height))
            switch action {
            case .moveUp: rect.origin.y = visibleFrame.maxY - height
            case .moveDown: rect.origin.y = visibleFrame.minY
            case .moveLeft: rect.origin.x = visibleFrame.minX
            default: rect.origin.x = visibleFrame.maxX - width
            }
            rect.origin.x = min(max(rect.minX, visibleFrame.minX), visibleFrame.maxX - width)
            rect.origin.y = min(max(rect.minY, visibleFrame.minY), visibleFrame.maxY - height)
            return rect.integral
        case .maximize:
            return visibleFrame.integral
        case .marginMaximize:
            return visibleFrame.insetBy(dx: visibleFrame.width * 0.05,
                                        dy: visibleFrame.height * 0.05).integral
        case .center:
            let width = min(current.width, visibleFrame.width)
            let height = min(current.height, visibleFrame.height)
            return CGRect(x: visibleFrame.midX - width / 2,
                          y: visibleFrame.midY - height / 2,
                          width: width,
                          height: height).integral
        case .previousDisplay, .nextDisplay:
            return current.integral
        case .restore:
            return current.integral
        case .fullScreen:
            // Handled by the system, not by a frame.
            return current.integral
        }
    }

    static func anchoredRect(for action: WindowLayoutAction,
                             targetRect: CGRect,
                             actualSize: CGSize,
                             visibleFrame: CGRect) -> CGRect {
        guard action != .maximize, action != .restore,
              action != .previousDisplay, action != .nextDisplay,
              action != .fullScreen else { return targetRect.integral }

        let size = CGSize(width: max(1, actualSize.width),
                          height: max(1, actualSize.height))
        var origin = targetRect.origin

        switch action {
        case .leftHalf:
            origin.x = targetRect.minX
            origin.y = targetRect.minY
        case .rightHalf:
            origin.x = targetRect.maxX - size.width
            origin.y = targetRect.minY
        case .topHalf, .moveUp:
            origin.x = targetRect.minX
            origin.y = targetRect.maxY - size.height
        case .bottomHalf, .moveDown, .maximizeHeight, .larger, .smaller:
            origin.x = targetRect.minX
            origin.y = targetRect.minY
        case .leftThird, .leftTwoThirds, .firstFourth, .secondFourth, .thirdFourth, .firstThreeFourths, .moveLeft:
            origin.x = targetRect.minX
            origin.y = targetRect.minY
        case .centerThird, .centerHalf, .centerTwoThirds:
            origin.x = targetRect.midX - size.width / 2
            origin.y = targetRect.minY
        case .rightThird, .rightTwoThirds, .lastFourth, .lastThreeFourths, .moveRight:
            origin.x = targetRect.maxX - size.width
            origin.y = targetRect.minY
        case .topLeftSixth:
            origin.x = targetRect.minX
            origin.y = targetRect.maxY - size.height
        case .topCenterSixth:
            origin.x = targetRect.midX - size.width / 2
            origin.y = targetRect.maxY - size.height
        case .topRightSixth:
            origin.x = targetRect.maxX - size.width
            origin.y = targetRect.maxY - size.height
        case .bottomLeftSixth:
            origin.x = targetRect.minX
            origin.y = targetRect.minY
        case .bottomCenterSixth:
            origin.x = targetRect.midX - size.width / 2
            origin.y = targetRect.minY
        case .bottomRightSixth:
            origin.x = targetRect.maxX - size.width
            origin.y = targetRect.minY
        case .topLeft:
            origin.x = targetRect.minX
            origin.y = targetRect.maxY - size.height
        case .topRight:
            origin.x = targetRect.maxX - size.width
            origin.y = targetRect.maxY - size.height
        case .bottomLeft:
            origin.x = targetRect.minX
            origin.y = targetRect.minY
        case .bottomRight:
            origin.x = targetRect.maxX - size.width
            origin.y = targetRect.minY
        case .marginMaximize, .center:
            origin.x = targetRect.midX - size.width / 2
            origin.y = targetRect.midY - size.height / 2
        case .maximize, .previousDisplay, .nextDisplay, .restore, .fullScreen:
            break
        }

        if size.width <= visibleFrame.width {
            origin.x = min(max(origin.x, visibleFrame.minX), visibleFrame.maxX - size.width)
        } else {
            origin.x = visibleFrame.minX
        }
        if size.height <= visibleFrame.height {
            origin.y = min(max(origin.y, visibleFrame.minY), visibleFrame.maxY - size.height)
        } else {
            origin.y = visibleFrame.minY
        }
        return CGRect(origin: origin, size: size).integral
    }

    static func accepts(actualRect: CGRect,
                        targetRect: CGRect,
                        action: WindowLayoutAction,
                        anchorTolerance: CGFloat) -> Bool {
        guard actualRect.width > 80, actualRect.height > 80 else { return false }
        let intersection = actualRect.intersection(targetRect)
        let overlap = area(intersection) / max(1, area(targetRect))
        let fullWidth = actualRect.width >= targetRect.width * 0.82
            || (abs(actualRect.minX - targetRect.minX) <= anchorTolerance
                && abs(actualRect.maxX - targetRect.maxX) <= anchorTolerance)
        let fullHeight = actualRect.height >= targetRect.height * 0.82
            || (abs(actualRect.minY - targetRect.minY) <= anchorTolerance
                && abs(actualRect.maxY - targetRect.maxY) <= anchorTolerance)

        switch action {
        case .leftHalf:
            return abs(actualRect.minX - targetRect.minX) <= anchorTolerance
                && fullHeight
                && overlap > 0.45
        case .rightHalf:
            return abs(actualRect.maxX - targetRect.maxX) <= anchorTolerance
                && fullHeight
                && overlap > 0.45
        case .topHalf, .moveUp:
            return abs(actualRect.maxY - targetRect.maxY) <= anchorTolerance
                && fullWidth
                && overlap > 0.45
        case .bottomHalf, .moveDown:
            return abs(actualRect.minY - targetRect.minY) <= anchorTolerance
                && fullWidth
                && overlap > 0.45
        case .leftThird, .leftTwoThirds, .firstFourth, .secondFourth, .thirdFourth, .firstThreeFourths,
                .moveLeft, .maximizeHeight:
            return abs(actualRect.minX - targetRect.minX) <= anchorTolerance
                && fullHeight
                && overlap > 0.45
        case .centerThird, .centerHalf, .centerTwoThirds:
            return abs(actualRect.midX - targetRect.midX) <= anchorTolerance
                && fullHeight
                && overlap > 0.45
        case .rightThird, .rightTwoThirds, .lastFourth, .lastThreeFourths, .moveRight:
            return abs(actualRect.maxX - targetRect.maxX) <= anchorTolerance
                && fullHeight
                && overlap > 0.45
        case .larger, .smaller:
            // A resize has no edge to anchor on; landing mostly where asked is enough.
            return overlap > 0.45
        case .topLeftSixth:
            return abs(actualRect.minX - targetRect.minX) <= anchorTolerance
                && abs(actualRect.maxY - targetRect.maxY) <= anchorTolerance
                && overlap > 0.35
        case .topCenterSixth:
            return abs(actualRect.midX - targetRect.midX) <= anchorTolerance
                && abs(actualRect.maxY - targetRect.maxY) <= anchorTolerance
                && overlap > 0.35
        case .topRightSixth:
            return abs(actualRect.maxX - targetRect.maxX) <= anchorTolerance
                && abs(actualRect.maxY - targetRect.maxY) <= anchorTolerance
                && overlap > 0.35
        case .bottomLeftSixth:
            return abs(actualRect.minX - targetRect.minX) <= anchorTolerance
                && abs(actualRect.minY - targetRect.minY) <= anchorTolerance
                && overlap > 0.35
        case .bottomCenterSixth:
            return abs(actualRect.midX - targetRect.midX) <= anchorTolerance
                && abs(actualRect.minY - targetRect.minY) <= anchorTolerance
                && overlap > 0.35
        case .bottomRightSixth:
            return abs(actualRect.maxX - targetRect.maxX) <= anchorTolerance
                && abs(actualRect.minY - targetRect.minY) <= anchorTolerance
                && overlap > 0.35
        case .topLeft:
            return abs(actualRect.minX - targetRect.minX) <= anchorTolerance
                && abs(actualRect.maxY - targetRect.maxY) <= anchorTolerance
                && overlap > 0.35
        case .topRight:
            return abs(actualRect.maxX - targetRect.maxX) <= anchorTolerance
                && abs(actualRect.maxY - targetRect.maxY) <= anchorTolerance
                && overlap > 0.35
        case .bottomLeft:
            return abs(actualRect.minX - targetRect.minX) <= anchorTolerance
                && abs(actualRect.minY - targetRect.minY) <= anchorTolerance
                && overlap > 0.35
        case .bottomRight:
            return abs(actualRect.maxX - targetRect.maxX) <= anchorTolerance
                && abs(actualRect.minY - targetRect.minY) <= anchorTolerance
                && overlap > 0.35
        case .maximize:
            return overlap > 0.90
        case .marginMaximize:
            return abs(actualRect.midX - targetRect.midX) <= anchorTolerance
                && abs(actualRect.midY - targetRect.midY) <= anchorTolerance
                && overlap > 0.82
        case .center:
            return abs(actualRect.midX - targetRect.midX) <= anchorTolerance
                && abs(actualRect.midY - targetRect.midY) <= anchorTolerance
        case .previousDisplay, .nextDisplay:
            return overlap > 0.72
        case .restore:
            return false
        case .fullScreen:
            return false
        }
    }

    static func rectForDisplay(current: CGRect,
                               sourceVisibleFrame: CGRect,
                               destinationVisibleFrame: CGRect) -> CGRect {
        guard sourceVisibleFrame.width > 0,
              sourceVisibleFrame.height > 0,
              destinationVisibleFrame.width > 0,
              destinationVisibleFrame.height > 0
        else { return current.integral }

        // Scaling by each screen's size stretches a laptop window across an
        // ultrawide and squashes it onto a portrait panel. Keep the current
        // size, only shrinking to fit, and keep the same edge insets rather
        // than spreading leftover space. A window that already fills the
        // source still fills the destination, so Maximize stays Maximize.
        if current.width >= sourceVisibleFrame.width - frameTolerance,
           current.height >= sourceVisibleFrame.height - frameTolerance {
            return destinationVisibleFrame.integral
        }

        let width = min(destinationVisibleFrame.width, max(1, current.width))
        let height = min(destinationVisibleFrame.height, max(1, current.height))
        let x = unscaledOrigin(sourceMin: sourceVisibleFrame.minX,
                               sourceMax: sourceVisibleFrame.maxX,
                               currentMin: current.minX,
                               currentMax: current.maxX,
                               destinationMin: destinationVisibleFrame.minX,
                               destinationMax: destinationVisibleFrame.maxX,
                               size: width,
                               preferMax: false)
        let y = unscaledOrigin(sourceMin: sourceVisibleFrame.minY,
                               sourceMax: sourceVisibleFrame.maxY,
                               currentMin: current.minY,
                               currentMax: current.maxY,
                               destinationMin: destinationVisibleFrame.minY,
                               destinationMax: destinationVisibleFrame.maxY,
                               size: height,
                               preferMax: true)
        let clampedX = min(max(x, destinationVisibleFrame.minX),
                           destinationVisibleFrame.maxX - width)
        let clampedY = min(max(y, destinationVisibleFrame.minY),
                           destinationVisibleFrame.maxY - height)
        return CGRect(x: clampedX, y: clampedY, width: width, height: height).integral
    }

    /// Keeps the inset from the leading edge of an axis, unless the window is
    /// already flush with the trailing one. Horizontal placement prefers the
    /// left so a window in the middle of a laptop does not fly to the middle
    /// of an ultrawide; a right-half stays on the right. Vertical placement
    /// prefers the top (AppKit maxY, under the menu bar) so a full-height
    /// window is not dropped onto the dock of a taller display.
    private static func unscaledOrigin(sourceMin: CGFloat,
                                       sourceMax: CGFloat,
                                       currentMin: CGFloat,
                                       currentMax: CGFloat,
                                       destinationMin: CGFloat,
                                       destinationMax: CGFloat,
                                       size: CGFloat,
                                       preferMax: Bool) -> CGFloat {
        let minInset = currentMin - sourceMin
        let maxInset = sourceMax - currentMax
        let sourceSlack = (sourceMax - sourceMin) - (currentMax - currentMin)
        // Near-zero leftover space makes flush-edge detection a coin flip:
        // a 1pt jitter picks left vs right and becomes a thousand-point
        // jump on an ultrawide. Keep the preferred-edge inset instead;
        // the caller already clamps.
        if sourceSlack <= frameTolerance {
            if preferMax {
                return destinationMax - maxInset - size
            }
            return destinationMin + minInset
        }
        if preferMax {
            if minInset <= frameTolerance, minInset < maxInset {
                return destinationMin + minInset
            }
            return destinationMax - maxInset - size
        }
        if maxInset <= frameTolerance, maxInset < minInset {
            return destinationMax - maxInset - size
        }
        return destinationMin + minInset
    }

    static func adjacentDisplayIndex(currentIndex: Int,
                                     frames: [CGRect],
                                     movingForward: Bool) -> Int? {
        guard frames.count > 1, frames.indices.contains(currentIndex) else { return nil }
        let ordered = frames.indices.sorted { lhsIndex, rhsIndex in
            let lhs = frames[lhsIndex]
            let rhs = frames[rhsIndex]
            if lhs.minX != rhs.minX { return lhs.minX < rhs.minX }
            if lhs.minY != rhs.minY { return lhs.minY < rhs.minY }
            if lhs.width != rhs.width { return lhs.width < rhs.width }
            if lhs.height != rhs.height { return lhs.height < rhs.height }
            return lhsIndex < rhsIndex
        }
        guard let position = ordered.firstIndex(of: currentIndex) else { return nil }
        let destination = (position + (movingForward ? 1 : ordered.count - 1)) % ordered.count
        return ordered[destination]
    }

    private static func area(_ rect: CGRect) -> CGFloat {
        guard !rect.isNull, !rect.isEmpty else { return 0 }
        return rect.width * rect.height
    }

}

struct WindowLayoutFrame: Equatable {
    var origin: CGPoint
    var size: CGSize

    func isClose(to other: WindowLayoutFrame, tolerance: CGFloat) -> Bool {
        abs(origin.x - other.origin.x) <= tolerance
            && abs(origin.y - other.origin.y) <= tolerance
            && abs(size.width - other.size.width) <= tolerance
            && abs(size.height - other.size.height) <= tolerance
    }
}

struct WindowLayoutWindowKey: Hashable {
    let processID: pid_t
    let processLaunchTime: TimeInterval
    let windowID: CGWindowID
}

/// Recent placements for each window. It stays in memory for this app session
/// and is bounded so repeated layout shortcuts cannot grow it indefinitely.
struct WindowLayoutHistory {
    static let perWindowLimit = 20

    private var framesByWindow: [WindowLayoutWindowKey: [WindowLayoutFrame]] = [:]

    mutating func record(_ frame: WindowLayoutFrame, for window: WindowLayoutWindowKey) {
        var frames = framesByWindow[window] ?? []
        frames.append(frame)
        if frames.count > Self.perWindowLimit {
            frames.removeFirst(frames.count - Self.perWindowLimit)
        }
        framesByWindow[window] = frames
    }

    mutating func popPrevious(for window: WindowLayoutWindowKey,
                              current: WindowLayoutFrame) -> WindowLayoutFrame? {
        guard var frames = framesByWindow[window] else { return nil }
        defer {
            if frames.isEmpty {
                framesByWindow.removeValue(forKey: window)
            } else {
                framesByWindow[window] = frames
            }
        }
        while let previous = frames.popLast() {
            if !previous.isClose(to: current, tolerance: 1) {
                return previous
            }
        }
        return nil
    }

    mutating func discardLatest(for window: WindowLayoutWindowKey) {
        guard var frames = framesByWindow[window] else { return }
        frames.removeLast()
        if frames.isEmpty {
            framesByWindow.removeValue(forKey: window)
        } else {
            framesByWindow[window] = frames
        }
    }

    mutating func removeStaleWindows(keeping activeWindows: Set<WindowLayoutWindowKey>) {
        framesByWindow = framesByWindow.filter { activeWindows.contains($0.key) }
    }
}

/// A layout the person made from a window they had already placed by hand:
/// the window's frame as fractions of its screen's visible area, so it lands
/// in the same place on any display, with an optional shortcut of its own.
struct WindowLayoutCustom: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    /// `GlobalShortcut.storageValue`, or nil for none.
    var shortcut: String?

    static func capturing(_ frame: CGRect, in visible: CGRect, named name: String) -> WindowLayoutCustom {
        let w = max(visible.width, 1), h = max(visible.height, 1)
        func clamp(_ v: Double) -> Double { min(1, max(0, v)) }
        return WindowLayoutCustom(name: name,
                                  x: clamp((frame.minX - visible.minX) / w),
                                  y: clamp((frame.minY - visible.minY) / h),
                                  width: clamp(frame.width / w),
                                  height: clamp(frame.height / h))
    }

    func rect(in visible: CGRect) -> CGRect {
        CGRect(x: visible.minX + x * visible.width,
               y: visible.minY + y * visible.height,
               width: max(1, width * visible.width),
               height: max(1, height * visible.height)).integral
    }

    var savedShortcut: GlobalShortcut? {
        shortcut.flatMap(GlobalShortcut.init(storageValue:))
    }
}

enum WindowLayoutCustomStore {
    static func load(from defaults: UserDefaults = .standard) -> [WindowLayoutCustom] {
        guard let data = defaults.data(forKey: DefaultsKey.windowLayoutCustomLayouts),
              let layouts = try? JSONDecoder().decode([WindowLayoutCustom].self, from: data) else { return [] }
        return layouts
    }

    static func save(_ layouts: [WindowLayoutCustom], to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(layouts) else { return }
        defaults.set(data, forKey: DefaultsKey.windowLayoutCustomLayouts)
    }

    /// Carbon hot key ids for custom layouts sit well above the actions'.
    static let hotKeyBase: UInt32 = 2000
}

