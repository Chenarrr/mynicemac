import AppKit
import SwiftUI

/// What Pip is feeling, which decides its eyes and how it moves.
enum PipMood: String, CaseIterable, Identifiable {
    case idle, happy, sleepy, alert, dizzy, listening, dancing, working, annoyed
    var id: String { rawValue }
}

/// Pip: the dot from Nex's mark, come alive. A soft white squircle with two
/// big eyes and the mark's accent dot at its foot. It breathes, blinks, and
/// its eyes follow the pointer; each mood changes the eyes and the motion.
///
/// Everything is drawn in one Canvas from the clock, so a frame costs a few
/// paths, and nothing runs while Pip is off screen or Reduce Motion is on.
struct PipView: View {
    var size: CGFloat = 28
    var mood: PipMood = .idle
    /// 0...1, how loud the voice is while listening.
    var level: Double = 0
    /// Draws one fixed moment instead of running, for renders and GIFs.
    var frozenAt: TimeInterval?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var anchor = PipAnchor()

    var body: some View {
        Group {
            if let frozenAt {
                face(t: frozenAt, look: .zero)
            } else {
                TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion)) { context in
                    face(t: reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate, look: anchor.look())
                }
            }
        }
        .frame(width: size * 1.25, height: size * 1.25)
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

    static let body = Color(white: 0.965)
    static let ink = Color(white: 0.07)

    func draw(in context: inout GraphicsContext, canvas: CGSize) {
        let s = size
        let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2 + s * 0.04)
        let motion = self.motion
        var context = context
        context.translateBy(x: center.x, y: center.y + motion.lift)
        context.rotate(by: .degrees(motion.tilt))
        context.scaleBy(x: motion.scaleX, y: motion.scaleY)

        // The body, with a soft shadow so it reads on any background.
        let body = Path(roundedRect: CGRect(x: -s / 2, y: -s / 2, width: s, height: s),
                        cornerRadius: s * 0.42, style: .continuous)
        var shadowed = context
        shadowed.addFilter(.shadow(color: .black.opacity(0.28), radius: s * 0.06, y: s * 0.03))
        shadowed.fill(body, with: .color(Self.body))

        // The mark's accent dot, at Pip's foot like the dot after the slash.
        let dot = s * 0.15
        context.fill(Path(ellipseIn: CGRect(x: s * 0.36, y: s * 0.34, width: dot, height: dot)),
                     with: .color(accent))

        drawEyes(in: &context)
        if mood == .sleepy { drawSleep(in: &context) }
    }

    // MARK: Motion

    private struct Motion { var lift: CGFloat = 0; var tilt: Double = 0; var scaleX: CGFloat = 1; var scaleY: CGFloat = 1 }

    private var motion: Motion {
        let s = size
        var m = Motion()
        let breathe = sin(t * 2 * .pi / (mood == .sleepy ? 4.5 : 3))
        m.scaleY = 1 + 0.025 * breathe
        m.scaleX = 1 - 0.012 * breathe
        switch mood {
        case .happy:
            // Little hops, squashing as it lands.
            let hop = abs(sin(t * .pi * 2.2))
            m.lift = -hop * s * 0.14
            m.scaleY *= 0.94 + 0.06 * hop
            m.scaleX *= 1.04 - 0.04 * hop
        case .dancing:
            m.lift = -abs(sin(t * .pi * 2)) * s * 0.06
            m.tilt = sin(t * .pi * 2) * 7
        case .dizzy:
            m.tilt = sin(t * 7) * 12
        case .alert:
            m.lift = -abs(sin(t * .pi * 3)) * s * 0.05
        case .listening:
            let pulse = 1 + 0.08 * level
            m.scaleX *= pulse
            m.scaleY *= pulse
        case .annoyed:
            m.lift = sin(t * 40) * s * 0.01
        case .idle, .sleepy, .working:
            break
        }
        return m
    }

    // MARK: Eyes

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
        case .working:
            return CGPoint(x: sin(t * 1.6) * s * 0.07, y: s * 0.02)
        case .listening:
            return CGPoint(x: 0, y: -s * 0.05)
        case .dizzy, .sleepy, .happy, .dancing:
            return .zero
        default:
            return CGPoint(x: look.x * s * 0.07, y: look.y * s * 0.06)
        }
    }

    private func drawEyes(in context: inout GraphicsContext) {
        let s = size
        let gaze = self.gaze
        for side in [-1.0, 1.0] {
            let x = CGFloat(side) * s * 0.18 + gaze.x
            let y = -s * 0.02 + gaze.y
            switch mood {
            case .happy, .dancing:
                // ^ ^
                var arc = Path()
                arc.move(to: CGPoint(x: x - s * 0.08, y: y + s * 0.03))
                arc.addQuadCurve(to: CGPoint(x: x + s * 0.08, y: y + s * 0.03), control: CGPoint(x: x, y: y - s * 0.09))
                context.stroke(arc, with: .color(Self.ink), style: StrokeStyle(lineWidth: s * 0.055, lineCap: .round))
            case .sleepy:
                var lid = Path()
                lid.move(to: CGPoint(x: x - s * 0.075, y: y))
                lid.addQuadCurve(to: CGPoint(x: x + s * 0.075, y: y), control: CGPoint(x: x, y: y + s * 0.05))
                context.stroke(lid, with: .color(Self.ink), style: StrokeStyle(lineWidth: s * 0.045, lineCap: .round))
            case .dizzy:
                // Little spirals, turning.
                var spiral = Path()
                let turns = 1.7
                for step in 0...28 {
                    let a = Double(step) / 28 * turns * 2 * .pi + t * 6 * side
                    let r = s * 0.075 * CGFloat(step) / 28
                    let point = CGPoint(x: x + r * CGFloat(cos(a)), y: y + r * CGFloat(sin(a)))
                    step == 0 ? spiral.move(to: point) : spiral.addLine(to: point)
                }
                context.stroke(spiral, with: .color(Self.ink), style: StrokeStyle(lineWidth: s * 0.035, lineCap: .round))
            case .annoyed:
                // Flat-topped, half closed, looking aside.
                let rect = CGRect(x: x - s * 0.065, y: y - s * 0.02, width: s * 0.13, height: s * 0.11)
                context.fill(Path(roundedRect: rect, cornerRadius: s * 0.04, style: .continuous), with: .color(Self.ink))
                var brow = Path()
                brow.move(to: CGPoint(x: x - s * 0.09, y: y - s * (side < 0 ? 0.07 : 0.04)))
                brow.addLine(to: CGPoint(x: x + s * 0.09, y: y - s * (side < 0 ? 0.04 : 0.07)))
                context.stroke(brow, with: .color(Self.ink), style: StrokeStyle(lineWidth: s * 0.035, lineCap: .round))
            default:
                let wide: CGFloat = mood == .alert ? 1.2 : 1
                let width = s * 0.15 * wide
                let height = s * 0.25 * wide * max(0.08, 1 - blink)
                let rect = CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height)
                context.fill(Path(roundedRect: rect, cornerRadius: width / 2, style: .continuous), with: .color(Self.ink))
                if blink < 0.5 {
                    // A glint, so the eyes read as round and wet.
                    let glint = s * 0.05
                    context.fill(Path(ellipseIn: CGRect(x: x - width * 0.18, y: y - height * 0.32, width: glint, height: glint)),
                                 with: .color(.white.opacity(0.9)))
                }
            }
        }
    }

    private func drawSleep(in context: inout GraphicsContext) {
        let s = size
        let rise = CGFloat((t * 0.5).truncatingRemainder(dividingBy: 1))
        let text = Text("z").font(.system(size: s * 0.3, weight: .bold, design: .rounded))
            .foregroundColor(Color(white: 0.55).opacity(Double(1 - rise)))
        context.draw(text, at: CGPoint(x: s * 0.5, y: -s * 0.55 - rise * s * 0.3))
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
