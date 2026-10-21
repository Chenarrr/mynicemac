import AppKit
import SwiftUI

/// What Pip is feeling, which decides its eyes and how it moves.
enum PipMood: String, CaseIterable, Identifiable {
    case idle, happy, sleepy, alert, dizzy, listening, dancing, working, annoyed, charging, typing, snap
    var id: String { rawValue }

    var title: String {
        switch self {
        case .idle: "Idle"
        case .happy: "Happy"
        case .sleepy: "Sleepy"
        case .alert: "Alert"
        case .dizzy: "Dizzy"
        case .listening: "Listening"
        case .dancing: "Dancing"
        case .working: "Working"
        case .annoyed: "Annoyed"
        case .charging: "Charging"
        case .typing: "Typing"
        case .snap: "Snap"
        }
    }

    var isLively: Bool {
        switch self {
        case .happy, .dancing, .dizzy, .alert, .annoyed, .listening, .charging, .typing, .snap: true
        case .idle, .sleepy, .working: false
        }
    }

    /// How much the eyes follow the pointer: not at all asleep or dizzy,
    /// half while busy with something else.
    fileprivate var follows: Double {
        switch self {
        case .sleepy, .dizzy: 0
        case .working, .typing, .snap: 0.4
        default: 1
        }
    }
}

/// How Pip looks: the person's colours and how much it crackles.
struct PipStyle {
    var body: Color
    var ink: Color
    var spark: Color
    /// 0 none, 1 calm, 2 lively, 3 wild.
    var electricity: Int
    /// A dark body gets a softer highlight.
    var dark = false

    static let defaultBody = "F4F4F6"
    /// Only colours Pip looks good in; anything else stored falls back.
    static let bodies: [(name: String, hex: String)] = [
        ("White", "F4F4F6"), ("Mint", "C9F2DF"), ("Sky", "CBE4FF"), ("Peach", "FFDCC8"), ("Lilac", "E2D7FF"),
    ]
    /// Empty means the accent.
    static let sparks: [(name: String, hex: String)] = [
        ("Accent", ""), ("Volt", "FFD60A"), ("Cyan", "5CE1FF"), ("Pink", "FF6FB5"),
    ]

    static func make(body bodyHex: String, spark sparkHex: String, electricity: Int, accent: Color) -> PipStyle {
        let bodyHex = bodies.contains { $0.hex == bodyHex.uppercased() } ? bodyHex : defaultBody
        let sparkHex = sparks.contains { $0.hex == sparkHex.uppercased() } ? sparkHex : ""
        let value = UInt32(bodyHex, radix: 16) ?? 0xF4F4F6
        let luma = (0.299 * Double((value >> 16) & 0xFF) + 0.587 * Double((value >> 8) & 0xFF)
            + 0.114 * Double(value & 0xFF)) / 255
        let dark = luma < 0.5
        return PipStyle(body: Color(hex: value), ink: dark ? Color(white: 0.96) : Color(white: 0.08),
                        spark: UInt32(sparkHex, radix: 16).map { Color(hex: $0) } ?? accent,
                        electricity: min(3, max(0, electricity)), dark: dark)
    }
}

/// Pip, Nex's own little friend, drawn from the mark "/.": a round dot of
/// a body with the slash for an antenna and the accent dot at its tip. Dot
/// eyes, a small mouth and two feet. It breathes, blinks, its eyes follow
/// the pointer and its antenna sways; each mood changes the face, the
/// antenna and how it moves.
///
/// Everything is drawn in one Canvas from the clock, so a frame costs a few
/// paths, and nothing runs while Pip is off screen or Reduce Motion is on.
struct PipView: View {
    /// The body's diameter; the antenna and feet add to it.
    var size: CGFloat = 28
    var mood: PipMood = .idle
    /// 0...1, how loud the voice is while listening.
    var level: Double = 0
    /// Draws one fixed moment instead of running, for renders and GIFs.
    var frozenAt: TimeInterval?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var anchor = PipAnchor()
    @AppStorage(DefaultsKey.pipColor) private var bodyHex = PipStyle.defaultBody
    @AppStorage(DefaultsKey.pipSparkColor) private var sparkHex = ""
    @AppStorage(DefaultsKey.pipElectricity) private var electricity = 2
    @AppStorage(DefaultsKey.pipFollowsPointer) private var followsPointer = true

    var body: some View {
        Group {
            if let frozenAt {
                face(t: frozenAt, look: .zero)
            } else {
                // Quick moods get every frame; calm ones half, which looks the
                // same and costs half.
                TimelineView(.animation(minimumInterval: mood.isLively ? 1 / 60 : 1 / 30,
                                        paused: reduceMotion)) { context in
                    let t = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
                    let gaze = followsPointer ? anchor.look(t: t, size: size) : (direction: .zero, near: 0)
                    face(t: t, look: gaze.direction, near: gaze.near, style: style)
                }
            }
        }
        .frame(width: size * 1.45, height: size * 1.7)
        .background(PipAnchorReader(anchor: anchor))
        .accessibilityElement()
        .accessibilityLabel("Pip, \(mood.rawValue)")
    }

    private func face(t: TimeInterval, look: CGPoint) -> some View {
        Canvas { context, canvas in
            PipDrawing(size: size, mood: mood, level: level, t: t, look: look, accent: Theme.accent)
                .draw(in: &context, canvas: canvas)
        }
    }
}

/// One frame of Pip, as plain geometry.
struct PipDrawing {
    let size: CGFloat
    let mood: PipMood
    let level: Double
    let t: TimeInterval
    /// Where the pointer is, as a direction of length 0...1.
    let look: CGPoint
    let accent: Color

    static let body = Color(white: 0.97)
    static let ink = Color(white: 0.08)

    func draw(in context: inout GraphicsContext, canvas: CGSize) {
        let s = size
        let motion = self.motion
        var context = context
        // The body's centre, leaving the top for the antenna and the bottom for the feet.
        context.translateBy(x: canvas.width / 2, y: canvas.height - s * 0.62 + motion.lift)
        context.rotate(by: .degrees(motion.tilt))
        context.scaleBy(x: motion.scaleX, y: motion.scaleY)

        var shadowed = context
        shadowed.addFilter(.shadow(color: .black.opacity(0.3), radius: s * 0.06, y: s * 0.03))

        drawFeet(in: &shadowed)
        drawAntenna(in: &shadowed)
        shadowed.fill(Path(ellipseIn: CGRect(x: -s / 2, y: -s / 2, width: s, height: s)), with: .color(Self.body))
        drawTip(in: &context)
        drawEyes(in: &context)
        drawMouth(in: &context)
        if mood == .sleepy { drawSleep(in: &context) }
    }

    // MARK: Motion

    private struct Motion { var lift: CGFloat = 0; var tilt: Double = 0; var scaleX: CGFloat = 1; var scaleY: CGFloat = 1 }

    private var motion: Motion {
        let s = size
        var p = Pose()
        p.follow = mood.follows
        let breathe = sin(t * 2 * .pi / (mood == .sleepy ? 4.5 : 3))
        m.scaleY = 1 + 0.03 * breathe
        m.scaleX = 1 - 0.015 * breathe
        switch mood {
        case .happy:
            // Little hops, squashing as it lands.
            let hop = abs(sin(t * .pi * 2.2))
            m.lift = -hop * s * 0.16
            m.scaleY *= 0.93 + 0.07 * hop
            m.scaleX *= 1.05 - 0.05 * hop
        case .dancing:
            m.lift = -abs(sin(t * .pi * 2)) * s * 0.07
            m.tilt = sin(t * .pi * 2) * 8
        case .dizzy:
            m.tilt = sin(t * 7) * 12
        case .alert:
            m.lift = -abs(sin(t * .pi * 3)) * s * 0.05
        case .listening:
            let pulse = 1 + 0.06 * level
            m.scaleX *= pulse
            m.scaleY *= pulse
        case .annoyed:
            m.lift = sin(t * 40) * s * 0.012
        case .idle, .sleepy, .working:
            break
        }
        return m
    }

    // MARK: Antenna, the slash of the mark

    /// Where the antenna's tip is: leaning right like the mark's slash,
    /// swaying with Pip's mood.
    private var tip: CGPoint {
        let s = size
        var lean = 22.0 + sin(t * 1.4) * 5
        switch mood {
        case .sleepy: lean = 58 + sin(t * 0.9) * 3
        case .alert: lean = 8 + sin(t * 9) * 3
        case .happy: lean = 20 + sin(t * .pi * 4.4) * 14
        case .dancing: lean = 22 + sin(t * .pi * 2) * 18
        case .dizzy: lean = sin(t * 5) * 40
        case .listening: lean = 14 + level * 10
        case .working: lean = 22 + sin(t * 2.6) * 8
        default: break
        }
        let angle = (lean - 90) * .pi / 180
        let base = CGPoint(x: s * 0.06, y: -s * 0.44)
        let length = s * 0.42
        return CGPoint(x: base.x + CGFloat(cos(angle)) * length, y: base.y + CGFloat(sin(angle)) * length)
    }

    private func drawAntenna(in context: inout GraphicsContext) {
        let s = size
        var stalk = Path()
        stalk.move(to: CGPoint(x: s * 0.06, y: -s * 0.3))
        stalk.addLine(to: tip)
        context.stroke(stalk, with: .color(Self.body), style: StrokeStyle(lineWidth: s * 0.11, lineCap: .round))
    }

    private func drawTip(in context: inout GraphicsContext) {
        let s = size
        var radius = s * 0.1
        if mood == .listening { radius *= 1 + 0.5 * level }
        if mood == .alert { radius *= 1 + 0.25 * abs(sin(t * 6)) }
        if mood == .working, Int(t * 2) % 2 == 0 { radius *= 0.8 }
        let tip = self.tip
        context.fill(Path(ellipseIn: CGRect(x: tip.x - radius, y: tip.y - radius, width: radius * 2, height: radius * 2)),
                     with: .color(accent))
    }

    // MARK: Feet

    private func drawFeet(in context: inout GraphicsContext) {
        let s = size
        for side in [-1.0, 1.0] {
            var lift: CGFloat = 0
            if mood == .dancing { lift = max(0, CGFloat(sin(t * .pi * 4 + (side < 0 ? 0 : .pi)))) * s * 0.06 }
            let rect = CGRect(x: CGFloat(side) * s * 0.2 - s * 0.12, y: s * 0.38 - lift, width: s * 0.24, height: s * 0.15)
            context.fill(Path(ellipseIn: rect), with: .color(Self.body))
        }
    }

    // MARK: Face

    private var blink: CGFloat {
        // A blink every few seconds, now and then a double one.
        let period = 4.3
        let cycle = floor(t / period)
        let phase = t - cycle * period
        let double = Int(cycle) % 3 == 0
        func closed(_ start: Double) -> CGFloat {
            let x = (phase - start) / 0.14
            guard x >= 0, x <= 1 else { return 0 }
            return CGFloat(sin(x * .pi))
        }
        return max(closed(0), double ? closed(0.24) : 0)
    }

    private var gaze: CGPoint {
        let s = size
        switch mood {
        case .working: return CGPoint(x: sin(t * 1.6) * s * 0.07, y: 0)
        case .listening: return CGPoint(x: 0, y: -s * 0.05)
        case .dizzy, .sleepy, .happy, .dancing: return .zero
        default: return CGPoint(x: look.x * s * 0.08, y: look.y * s * 0.06)
        }
    }

    private func drawEyes(in context: inout GraphicsContext) {
        let s = size
        let gaze = self.gaze
        let line = StrokeStyle(lineWidth: s * 0.055, lineCap: .round)
        for side in [-1.0, 1.0] {
            let x = CGFloat(side) * s * 0.18 + gaze.x
            let y = s * 0.02 + gaze.y
            switch mood {
            case .happy, .dancing:
                var arc = Path()
                arc.move(to: CGPoint(x: x - s * 0.07, y: y + s * 0.02))
                arc.addQuadCurve(to: CGPoint(x: x + s * 0.07, y: y + s * 0.02), control: CGPoint(x: x, y: y - s * 0.08))
                context.stroke(arc, with: .color(Self.ink), style: line)
            case .sleepy:
                var lid = Path()
                lid.move(to: CGPoint(x: x - s * 0.07, y: y))
                lid.addLine(to: CGPoint(x: x + s * 0.07, y: y))
                context.stroke(lid, with: .color(Self.ink), style: line)
            case .dizzy:
                var spiral = Path()
                for step in 0...28 {
                    let a = Double(step) / 28 * 1.7 * 2 * .pi + t * 6 * side
                    let r = s * 0.07 * CGFloat(step) / 28
                    let point = CGPoint(x: x + r * CGFloat(cos(a)), y: y + r * CGFloat(sin(a)))
                    step == 0 ? spiral.move(to: point) : spiral.addLine(to: point)
                }
                context.stroke(spiral, with: .color(Self.ink), style: StrokeStyle(lineWidth: s * 0.035, lineCap: .round))
            case .annoyed:
                // Half lids: a dot cut flat across the top.
                let r = s * 0.065
                var eye = Path()
                eye.addArc(center: CGPoint(x: x, y: y), radius: r, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
                eye.closeSubpath()
                context.fill(eye, with: .color(Self.ink))
            default:
                let r = s * (mood == .alert ? 0.08 : 0.065)
                let height = r * 2 * max(0.12, 1 - blink)
                let rect = CGRect(x: x - r, y: y - height / 2, width: r * 2, height: height)
                context.fill(Path(ellipseIn: rect), with: .color(Self.ink))
                if blink < 0.5 {
                    let glint = r * 0.7
                    context.fill(Path(ellipseIn: CGRect(x: x - r * 0.5, y: y - r * 0.75, width: glint, height: glint)),
                                 with: .color(.white.opacity(0.9)))
                }
            }
        }
    }

    private func drawMouth(in context: inout GraphicsContext) {
        let s = size
        let y = s * 0.2 + gaze.y * 0.5
        let x = gaze.x * 0.5
        let line = StrokeStyle(lineWidth: s * 0.045, lineCap: .round, lineJoin: .round)
        var mouth = Path()
        switch mood {
        case .happy, .dancing:
            // An open smile.
            mouth.move(to: CGPoint(x: x - s * 0.09, y: y - s * 0.02))
            mouth.addQuadCurve(to: CGPoint(x: x + s * 0.09, y: y - s * 0.02), control: CGPoint(x: x, y: y + s * 0.13))
            mouth.closeSubpath()
            context.fill(mouth, with: .color(Self.ink))
            return
        case .alert, .listening:
            let r = s * (mood == .alert ? 0.045 : 0.03 + 0.03 * level)
            context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2.2)), with: .color(Self.ink))
            return
        case .sleepy:
            let r = s * (0.025 + 0.012 * sin(t * 2 * .pi / 4.5))
            context.stroke(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)), with: .color(Self.ink),
                           style: StrokeStyle(lineWidth: s * 0.03))
            return
        case .dizzy:
            mouth.move(to: CGPoint(x: x - s * 0.08, y: y))
            for step in 1...8 {
                let px = x - s * 0.08 + s * 0.16 * CGFloat(step) / 8
                mouth.addLine(to: CGPoint(x: px, y: y + CGFloat(sin(Double(step) * .pi / 2)) * s * 0.025))
            }
        case .annoyed, .working:
            mouth.move(to: CGPoint(x: x - s * 0.05, y: y))
            mouth.addLine(to: CGPoint(x: x + s * 0.05, y: y))
        case .idle:
            mouth.move(to: CGPoint(x: x - s * 0.05, y: y - s * 0.01))
            mouth.addQuadCurve(to: CGPoint(x: x + s * 0.05, y: y - s * 0.01), control: CGPoint(x: x, y: y + s * 0.05))
        }
        context.stroke(mouth, with: .color(Self.ink), style: line)
    }

    private func drawSleep(in context: inout GraphicsContext) {
        let s = size
        let rise = CGFloat((t * 0.5).truncatingRemainder(dividingBy: 1))
        let text = Text("z").font(.system(size: s * 0.3, weight: .bold, design: .rounded))
            .foregroundColor(Color(white: 0.55).opacity(Double(1 - rise)))
        context.draw(text, at: CGPoint(x: -s * 0.55, y: -s * 0.55 - rise * s * 0.3))
    }
}

/// Where Pip is on screen, so its eyes can find the pointer. Read straight
/// from the hosting view each frame; nothing is stored in SwiftUI state.
final class PipAnchor {
    weak var view: NSView?

    func look() -> CGPoint {
        guard let view, let window = view.window else { return .zero }
        let frame = window.convertToScreen(view.convert(view.bounds, to: nil))
        let mouse = NSEvent.mouseLocation
        let dx = mouse.x - frame.midX, dy = frame.midY - mouse.y
        let length = max(1, hypot(dx, dy))
        // Full turn of the eyes once the pointer is 300 points away.
        let reach = min(1, length / 300)
        return CGPoint(x: dx / length * reach, y: dy / length * reach)
    }
}

struct PipAnchorReader: NSViewRepresentable {
    let anchor: PipAnchor
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) { anchor.view = nsView }
}
        let follow = CGFloat(mood.follows)
        var pointer = CGPoint(x: look.x * s * 0.1 * follow, y: look.y * s * 0.075 * follow)
