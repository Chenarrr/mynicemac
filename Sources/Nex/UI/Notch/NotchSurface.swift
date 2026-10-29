import AppKit
import QuartzCore
import SwiftUI

/// The notch's outline at one size: square top flush with the screen,
/// concave shoulders, round bottom corners, centred at the top of whatever
/// it is drawn in. Every value animates, so a clip that wears it follows
/// the notch without the content inside ever being laid out again.
struct NotchOutline: Shape, Equatable {
    var width: CGFloat
    var height: CGFloat
    var bottomRadius: CGFloat
    var shoulder: CGFloat
    /// An island's gap under the screen's edge, and its top corners.
    var top: CGFloat = 0
    var topRadius: CGFloat = 0

    var animatableData: AnimatablePair<AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>>,
                                       AnimatablePair<CGFloat, CGFloat>> {
        get {
            AnimatablePair(AnimatablePair(AnimatablePair(width, height), AnimatablePair(bottomRadius, shoulder)),
                           AnimatablePair(top, topRadius))
        }
        set {
            width = newValue.first.first.first
            height = newValue.first.first.second
            bottomRadius = newValue.first.second.first
            shoulder = newValue.first.second.second
            top = newValue.second.first
            topRadius = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        NotchShape(bottomRadius: bottomRadius, shoulder: shoulder, topRadius: topRadius)
            .path(in: CGRect(x: rect.midX - width / 2, y: rect.minY + top, width: max(0, width), height: max(0, height)))
    }

    fileprivate var vector: [Double] { [width, height, bottomRadius, shoulder, top, topRadius].map(Double.init) }
}

private extension NotchOutline {
    init(_ vector: [Double]) {
        self.init(width: vector[0], height: vector[1], bottomRadius: vector[2], shoulder: vector[3],
                  top: vector[4], topRadius: vector[5])
    }
}

/// The notch's black body and its shadow, drawn by Core Animation. The
/// window server runs the morph from one size to the next, so the shape
/// keeps its pace even while the app is busy building the open notch.
struct NotchSurface: NSViewRepresentable {
    var outline: NotchOutline
    /// Black, or see-through where glass covers it.
    var filled: Bool
    var shadowOpacity: Double
    var spring: (response: Double, dampingFraction: Double)?

    func makeNSView(context: Context) -> NotchSurfaceView { NotchSurfaceView() }

    func updateNSView(_ view: NotchSurfaceView, context: Context) {
        view.apply(outline, filled: filled, shadowOpacity: shadowOpacity,
                   spring: context.transaction.disablesAnimations ? nil : spring)
    }
}

final class NotchSurfaceView: NSView {
    private let body = CAShapeLayer()
    /// The same outline, plus the band the tab bar floats in, as a mask for
    /// the content above: the window server clips it as the shape moves, so
    /// opening and closing ask nothing of the app frame by frame.
    let maskLayer = CAShapeLayer()
    private var target: NotchOutline?
    private var band = CGRect.zero
    /// The move under way, kept to carry its speed into the next one.
    private var motion: (from: [Double], to: [Double], start: CFTimeInterval, spring: Spring, velocity: Double)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        body.actions = ["path": NSNull(), "shadowPath": NSNull(), "fillColor": NSNull(),
                        "shadowOpacity": NSNull(), "bounds": NSNull(), "position": NSNull(), "frame": NSNull()]
        body.fillColor = NSColor.black.cgColor
        body.shadowColor = NSColor.black.cgColor
        body.shadowRadius = 18
        body.shadowOpacity = 0
        layer?.addSublayer(body)
        maskLayer.actions = ["path": NSNull(), "bounds": NSNull(), "position": NSNull(), "frame": NSNull()]
        maskLayer.fillColor = NSColor.black.cgColor
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body.frame = bounds
        maskLayer.frame = bounds
        body.shadowOffset = CGSize(width: 0, height: body.contentsAreFlipped() ? 8 : -8)
        if let target {
            let path = cgPath(target)
            body.path = path
            body.shadowPath = path
            maskLayer.path = maskPath(target, band: band)
        }
        CATransaction.commit()
    }

    func apply(_ outline: NotchOutline, band newBand: CGRect = .zero, filled: Bool, shadowOpacity: Double,
               spring parameters: (response: Double, dampingFraction: Double)?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let fill = NSColor.black.withAlphaComponent(filled ? 1 : 0).cgColor
        if body.fillColor != fill {
            fade(body, "fillColor", from: body.presentation()?.fillColor ?? body.fillColor, animated: parameters != nil)
            body.fillColor = fill
        }
        let opacity = Float(shadowOpacity)
        if body.shadowOpacity != opacity {
            fade(body, "shadowOpacity", from: body.presentation()?.shadowOpacity ?? body.shadowOpacity,
                 animated: parameters != nil)
            body.shadowOpacity = opacity
        }
        guard outline != target || newBand != band else { return }
        let previous = target
        let previousBand = band
        target = outline
        band = newBand
        let path = cgPath(outline)
        let masked = maskPath(outline, band: newBand)
        guard let parameters, let previous, bounds.width > 0 else {
            motion = nil
            body.removeAnimation(forKey: "morph.path")
            body.removeAnimation(forKey: "morph.shadow")
            maskLayer.removeAnimation(forKey: "morph.mask")
            body.path = path
            body.shadowPath = path
            maskLayer.path = masked
            return
        }
        let spring = Spring(response: parameters.response, dampingRatio: parameters.dampingFraction)
        let now = CACurrentMediaTime()
        // Where the shape is now and how fast it moves there, so a notch
        // that turns back mid-way swings round instead of stopping dead.
        var current = previous.vector + [previousBand.minY, previousBand.height]
        var speed = [Double](repeating: 0, count: current.count)
        if let motion {
            let elapsed = now - motion.start
            let progress = motion.spring.value(target: 1.0, initialVelocity: motion.velocity, time: elapsed)
            let rate = motion.spring.velocity(target: 1.0, initialVelocity: motion.velocity, time: elapsed)
            if elapsed < motion.spring.settlingDuration {
                current = zip(motion.from, motion.to).map { $0 + progress * ($1 - $0) }
                speed = zip(motion.from, motion.to).map { rate * ($1 - $0) }
            }
        }
        let next = outline.vector + [newBand.minY, newBand.height]
        // A notch and an island are drawn from different pieces, which a
        // path animation cannot blend: a change of style lands at once.
        guard (previous.topRadius > 0) == (outline.topRadius > 0) else {
            motion = nil
            body.removeAnimation(forKey: "morph.path")
            body.removeAnimation(forKey: "morph.shadow")
            body.path = path
            body.shadowPath = path
            maskLayer.path = masked
            return
        }
        let distance = zip(next, current).map { $0 - $1 }
        let length = distance.reduce(0) { $0 + $1 * $1 }
        let velocity = length > 0.0001 ? zip(speed, distance).reduce(0) { $0 + $1.0 * $1.1 } / length : 0
        motion = (current, next, now, spring, min(40, max(-40, velocity)))

        let from = cgPath(NotchOutline(current))
        let fromBand = CGRect(x: band.minX, y: current[6], width: band.width, height: max(0, current[7]))
        let fromMask = maskPath(NotchOutline(current), band: fromBand)
        body.path = path
        body.shadowPath = path
        maskLayer.path = masked
        for (layer, keyPath, key, start, end) in [(body, "path", "morph.path", from, path),
                                                   (body, "shadowPath", "morph.shadow", from, path),
                                                   (maskLayer, "path", "morph.mask", fromMask, masked)] {
            let animation = CASpringAnimation(keyPath: keyPath)
            animation.mass = 1
            animation.stiffness = spring.stiffness
            animation.damping = spring.damping
            animation.initialVelocity = motion?.velocity ?? 0
            animation.duration = animation.settlingDuration
            animation.fromValue = start
            animation.toValue = end
            layer.add(animation, forKey: key)
        }
    }

    /// The outline and the band below it, made of the same pieces at every
    /// size so one can morph into the next.
    private func maskPath(_ outline: NotchOutline, band: CGRect) -> CGPath {
        let path = CGMutablePath()
        path.addPath(cgPath(outline))
        var rect = CGRect(x: band.minX, y: band.minY, width: band.width, height: max(0, band.height))
        if !maskLayer.contentsAreFlipped() { rect.origin.y = bounds.height - rect.maxY }
        path.addRect(rect)
        return path
    }

    private func fade(_ layer: CALayer, _ keyPath: String, from: Any?, animated: Bool) {
        guard animated, let from else {
            layer.removeAnimation(forKey: keyPath)
            return
        }
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.fromValue = from
        animation.duration = 0.22
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(animation, forKey: keyPath)
    }

    /// The outline in the layer's own coordinates, top-down or not.
    private func cgPath(_ outline: NotchOutline) -> CGPath {
        let path = outline.path(in: bounds).cgPath
        guard !body.contentsAreFlipped() else { return path }
        var flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: bounds.height)
        return path.copy(using: &flip) ?? path
    }
}
