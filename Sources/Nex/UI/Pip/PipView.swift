import AppKit
import SwiftUI

/// What Pip is feeling, which decides its eyes and how it moves.
enum PipMood: String, CaseIterable, Identifiable {
    case idle, happy, sleepy, alert, dizzy, listening, dancing, working, annoyed, charging, typing, snap, carrying, tossing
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
        case .carrying: "Carrying"
        case .tossing: "Tossing"
        }
    }

    var isLively: Bool {
        switch self {
        case .happy, .dancing, .dizzy, .alert, .annoyed, .listening, .charging, .typing, .snap, .carrying, .tossing: true
        case .idle, .sleepy, .working: false
        }
    }

    /// Moods that can last minutes and repeat themselves: a small Pip in one
    /// of them, with the pointer at rest, plays a loop instead of drawing.
    /// Reactions are over in a moment, and listening follows the voice.
    var loops: Bool {
        switch self {
        case .idle, .sleepy, .working, .dancing, .alert, .typing: true
        default: false
        }
    }

    /// Seconds between frames. A lively mood gets every frame. A calm one
    /// breathes, blinks and sways, which a handful of frames a second carry
    /// just as well once the pointer rests and the eyes have nothing to
    /// follow. A small Pip (the closed notch, the header) gets half again: at
    /// that size more frames are not seen, only paid for.
    func frameInterval(size: CGFloat, still: Bool) -> TimeInterval {
        let fps: Double
        if isLively {
            fps = size < 30 ? 24 : 60
        } else if still {
            fps = self == .sleepy ? (size < 30 ? 3 : 5) : (size < 30 ? 6 : 12)
        } else {
            fps = size < 30 ? 12 : 30
        }
        return 1 / fps
    }

    /// How much the eyes follow the pointer: not at all asleep or dizzy,
    /// half while busy with something else.
    fileprivate var follows: Double {
        switch self {
        case .sleepy, .dizzy: 0
        case .working, .typing, .snap, .carrying, .tossing: 0.4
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

/// Pip, Nex's own little friend: a small electric creature drawn from the
/// mark "/.", a round dot of a body with the slash for an antenna and the
/// accent dot at its charged tip. Dot eyes, a mouth, stubby arms and feet.
/// It breathes, blinks, glances around, follows the pointer, waves, and
/// crackles with sparks when it is excited or charging. A new mood eases in
/// rather than snapping.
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
    /// The pointer is resting, so a calm Pip can draw less often.
    var still = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(DefaultsKey.pipColor) private var bodyHex = PipStyle.defaultBody
    @AppStorage(DefaultsKey.pipSparkColor) private var sparkHex = ""
    @AppStorage(DefaultsKey.pipElectricity) private var electricity = 2
    @AppStorage(DefaultsKey.pipFollowsPointer) private var followsPointer = true
    @State private var anchor = PipAnchor()
    @State private var previous: PipMood?
    @State private var changedAt: TimeInterval = 0
    /// Calm, still and settled long enough to hand over to a played loop.
    @State private var looping = false

    var body: some View {
        let style = PipStyle.make(body: bodyHex, spark: sparkHex, electricity: electricity, accent: Theme.accent)
        Group {
            if let frozenAt {
                face(t: frozenAt, look: .zero, near: 0, style: style)
            } else if reduceMotion {
                face(t: 0, look: .zero, near: 0, style: style)
            } else if !still || !mood.loops || Self.benchClock == "animation" {
                TimelineView(.animation(minimumInterval: mood.frameInterval(size: size, still: still))) { context in
                    frame(at: context.date, style: style)
                }
            } else if looping {
                PipLoop(key: loopKey, style: style)
            } else {
                // Calm, with the pointer at rest: a plain timer a few times a
                // second. An animation clock would keep the display link
                // running between those frames, which costs more than they do.
                TimelineView(.periodic(from: .now, by: mood.frameInterval(size: size, still: true))) { context in
                    frame(at: context.date, style: style)
                }
            }
        }
        // Drawn on a larger canvas than the space Pip takes, so the glow and
        // the sparks are never cut off by the frame.
        .frame(width: size * 2, height: size * 2.1)
        .frame(width: size * 1.45, height: size * 1.7, alignment: .bottom)
        .background(PipAnchorReader(anchor: anchor))
        .onChange(of: mood) { old, _ in
            previous = old
            changedAt = Date.timeIntervalSinceReferenceDate
        }
        // Pip in a steady mood with the pointer at rest settles into a loop
        // the window server plays, once a new mood has finished easing in.
        .task(id: "\(mood.rawValue) \(still)") {
            looping = false
            guard frozenAt == nil, mood.loops, still, Self.benchClock != "animation" else { return }
            try? await Task.sleep(for: .milliseconds(450))
            if !Task.isCancelled { looping = true }
        }
        .accessibilityElement()
        .accessibilityLabel("Pip, \(mood.rawValue)")
    }

    /// Bench only (`--pip-bench`): forces one kind of clock to compare.
    static let benchClock = ProcessInfo.processInfo.environment["NEX_PIP_CLOCK"]

    /// What the loop shows: where the eyes rest, rounded so a pointer that
    /// has barely moved reuses the loop already playing.
    private var loopKey: PipLoopKey {
        let gaze = followsPointer
            ? anchor.look(t: Date.timeIntervalSinceReferenceDate, size: size) : (direction: .zero, near: 0)
        func step(_ value: CGFloat) -> CGFloat { (value * 4).rounded() / 4 }
        return PipLoopKey(size: size, mood: mood, look: CGPoint(x: step(gaze.direction.x), y: step(gaze.direction.y)),
                          near: step(gaze.near), style: "\(bodyHex) \(sparkHex) \(electricity) \(Theme.accent)")
    }

    private func frame(at date: Date, style: PipStyle) -> some View {
        let t = date.timeIntervalSinceReferenceDate
        let gaze = followsPointer ? anchor.look(t: t, size: size) : (direction: .zero, near: 0)
        return face(t: t, look: gaze.direction, near: gaze.near, style: style)
    }

    private func face(t: TimeInterval, look: CGPoint, near: CGFloat, style: PipStyle) -> some View {
        // A new mood eases in over 0.4 s.
        let x = reduceMotion || frozenAt != nil ? 1 : min(1, max(0, (t - changedAt) / 0.4))
        let blend = x * x * (3 - 2 * x)
        return Canvas { context, canvas in
            PipDrawing(size: size, mood: mood, previous: blend < 1 ? previous : nil, blend: blend, level: level,
                       t: t, look: look, near: near, style: style)
                .draw(in: &context, canvas: canvas)
        }
    }
}

/// One frame of Pip, as plain geometry.
struct PipDrawing {
    let size: CGFloat
    let mood: PipMood
    /// The mood easing out, and how far the new one has come in.
    var previous: PipMood?
    var blend: Double = 1
    var level: Double = 0
    let t: TimeInterval
    /// Where the pointer is, as a direction of length 0...1.
    var look: CGPoint = .zero
    /// 1 when the pointer is right by Pip.
    var near: CGFloat = 0
    let style: PipStyle

    func draw(in context: inout GraphicsContext, canvas: CGSize) {
        let s = size
        let pose = self.pose
        let base = canvas.height - s * 0.62
        drawGround(in: &context, at: CGPoint(x: canvas.width / 2, y: base), lift: pose.lift)

        var context = context
        context.translateBy(x: canvas.width / 2, y: base + pose.lift)
        context.rotate(by: .degrees(pose.tilt))
        context.scaleBy(x: pose.scaleX, y: pose.scaleY)

        // Depth comes from gradients only: a blur or shadow filter would
        // render offscreen every frame and cost many times more.
        drawFeet(pose, in: &context)
        // The arms grow out from behind the body, so they read as part of it.
        drawArms(pose, in: &context)
        drawAntenna(pose, in: &context)
        let circle = Path(ellipseIn: CGRect(x: -s / 2, y: -s / 2, width: s, height: s))
        context.fill(circle, with: .color(style.body))
        drawShading(circle, in: &context)
        drawSparks(pose, in: &context)
        drawTip(pose, in: &context)

        if let previous, previous != mood {
            var fading = context
            fading.opacity = 1 - blend
            drawFace(previous, in: &fading)
            context.opacity = blend
        }
        drawFace(mood, in: &context)
    }

    // MARK: Pose, blended between the old mood and the new

    private struct Pose {
        var lift: CGFloat = 0
        var tilt = 0.0
        var scaleX: CGFloat = 1
        var scaleY: CGFloat = 1
        /// The antenna's lean in degrees from upright, rightwards.
        var lean = 22.0
        /// Degrees from hanging straight down; more is further out and up.
        var left = 26.0
        var right = 26.0
        var leftFoot: CGFloat = 0
        var rightFoot: CGFloat = 0
        var follow = 1.0

        func mixed(into other: Pose, _ f: Double) -> Pose {
            func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * f }
            func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * CGFloat(f) }
            return Pose(lift: mix(lift, other.lift), tilt: mix(tilt, other.tilt), scaleX: mix(scaleX, other.scaleX),
                        scaleY: mix(scaleY, other.scaleY), lean: mix(lean, other.lean), left: mix(left, other.left),
                        right: mix(right, other.right), leftFoot: mix(leftFoot, other.leftFoot),
                        rightFoot: mix(rightFoot, other.rightFoot), follow: mix(follow, other.follow))
        }
    }

    private var pose: Pose {
        var pose = previous.map { posture($0).mixed(into: posture(mood), blend) } ?? posture(mood)
        // The whole body turns a little toward the pointer, the antenna more.
        let turn = Double(look.x) * pose.follow
        pose.tilt += turn * 4
        pose.lean = pose.lean * (1 - 0.4 * Double(near)) + turn * 8
        return pose
    }

    private func posture(_ mood: PipMood) -> Pose {
        let s = size
        var p = Pose()
        p.follow = mood.follows
        let breathe = sin(t * 2 * .pi / (mood == .sleepy ? 4.5 : 3))
        p.scaleY = 1 + 0.03 * breathe
        p.scaleX = 1 - 0.015 * breathe
        p.lean = 22 + sin(t * 1.4) * 5
        p.left = 34 + sin(t * 1.4 - 1) * 4
        p.right = 34 + sin(t * 1.4 + 1) * 4
        switch mood {
        case .happy:
            // Little hops, squashing as it lands, one arm waving.
            let hop = abs(sin(t * .pi * 2.2))
            p.lift = -hop * s * 0.16
            p.scaleY *= 0.93 + 0.07 * hop
            p.scaleX *= 1.05 - 0.05 * hop
            p.lean = 20 + sin(t * .pi * 4.4) * 14
            p.right = 135 + sin(t * 14) * 28
            p.left = 40
        case .dancing:
            p.lift = -abs(sin(t * .pi * 2)) * s * 0.07
            p.tilt = sin(t * .pi * 2) * 8
            p.lean = 22 + sin(t * .pi * 2) * 18
            p.left = 85 + sin(t * .pi * 2 - .pi / 2) * 50
            p.right = 85 + sin(t * .pi * 2 + .pi / 2) * 50
            p.leftFoot = max(0, CGFloat(sin(t * .pi * 4))) * s * 0.06
            p.rightFoot = max(0, CGFloat(sin(t * .pi * 4 + .pi))) * s * 0.06
        case .dizzy:
            p.tilt = sin(t * 7) * 12
            p.lean = sin(t * 5) * 40
            p.left = 70 + sin(t * 8 - 1.7) * 55
            p.right = 70 + sin(t * 8 + 1.7) * 55
        case .alert:
            p.lift = -abs(sin(t * .pi * 3)) * s * 0.05
            p.lean = 8 + sin(t * 9) * 3
            p.left = 125 + sin(t * 9) * 6
            p.right = 125 + sin(t * 9 + 0.5) * 6
        case .listening:
            let pulse = 1 + 0.06 * level
            p.scaleX *= pulse
            p.scaleY *= pulse
            p.lean = 14 + level * 10
            p.right = 150
            p.left = 28
        case .annoyed:
            p.lift = sin(t * 40) * s * 0.012
            p.left = 28
            p.right = 28
        case .charging:
            // A fine buzz, the current running through it.
            p.lift = sin(t * 55) * s * 0.008
            p.scaleX *= 1 + 0.02 * abs(sin(t * 3))
            p.lean = 4 + sin(t * 30) * 2
            p.left = 70 + sin(t * 24 - 1) * 5
            p.right = 70 + sin(t * 24 + 1) * 5
        case .sleepy:
            p.lean = 58 + sin(t * 0.9) * 3
            p.left = 24
            p.right = 24
        case .working:
            // A small Pip tinkers slower: it is drawn a few times a second,
            // and quick hands would only flicker at that rate.
            let hands = s < 30 ? 7.0 : 16.0
            p.lean = 22 + sin(t * 2.6) * 8
            p.left = 55 + sin(t * hands) * 12
            p.right = 55 + sin(t * hands + .pi) * 12
        case .typing:
            // Quick taps, hands taking turns, a small nod with each.
            p.lift = -abs(sin(t * 22)) * s * 0.012
            p.tilt = -2
            p.lean = 18 + sin(t * 22) * 4
            p.left = 60 + max(0, sin(t * 22)) * 20
            p.right = 60 + max(0, sin(t * 22 + .pi)) * 20
        case .snap:
            // Both arms up for the camera, a pop and a crackle.
            let pop = abs(sin(t * 9))
            p.scaleX *= 1 + 0.04 * pop
            p.scaleY *= 1 + 0.04 * pop
            p.lean = 10 + sin(t * 12) * 10
            p.left = 150 + sin(t * 10) * 8
            p.right = 150 + sin(t * 10 + 1) * 8
        case .carrying:
            // Hugging what it was handed, bobbing along with it.
            p.lift = -abs(sin(t * 6)) * s * 0.03
            p.lean = 16 + sin(t * 6) * 6
            p.left = 55
            p.right = 55
        case .tossing:
            // A swing of the right arm and a little hop as it lets go.
            let swing = min(1, toss * 3)
            p.lift = -sin(min(1, toss * 2) * .pi) * s * 0.06
            p.right = 50 + swing * 100
            p.left = 40
            p.lean = 22 + swing * 14
        case .idle:
            break
        }
        return p
    }

    // MARK: Ground and body

    /// A soft shadow on the ground that shrinks as Pip hops away from it.
    private func drawGround(in context: inout GraphicsContext, at point: CGPoint, lift: CGFloat) {
        let s = size
        let height = min(1, max(0, -lift / (s * 0.2)))
        let radius = s * 0.45 * (1 - 0.35 * height)
        // A round soft spot, squashed flat.
        var ground = context
        ground.translateBy(x: point.x, y: point.y + s * 0.55)
        ground.scaleBy(x: 1, y: 0.14)
        ground.fill(Path(ellipseIn: CGRect(x: -radius, y: -radius, width: radius * 2, height: radius * 2)),
                    with: .radialGradient(Gradient(colors: [.black.opacity(0.32 * (1 - 0.5 * height)), .black.opacity(0)]),
                                          center: .zero, startRadius: 0, endRadius: radius))
    }

    /// The round body, lit from the top left: a soft highlight, a shaded
    /// lower side and a small shine, so it reads as a ball and not a disc.
    private func drawShading(_ circle: Path, in context: inout GraphicsContext) {
        let s = size
        context.fill(circle, with: .radialGradient(
            Gradient(stops: [
                .init(color: .white.opacity(style.dark ? 0.16 : 0.45), location: 0),
                .init(color: .white.opacity(0), location: 0.42),
                .init(color: .black.opacity(style.dark ? 0.3 : 0.19), location: 1),
            ]),
            center: CGPoint(x: -s * 0.16, y: -s * 0.2), startRadius: 0, endRadius: s * 0.78))
        // A thin rim of the spark's colour on the lower right, as if lit from
        // behind by its own charge.
        if style.electricity > 0 {
            context.stroke(Path(ellipseIn: CGRect(x: -s * 0.48, y: -s * 0.48, width: s * 0.96, height: s * 0.96)),
                           with: .linearGradient(Gradient(colors: [style.spark.opacity(0), style.spark.opacity(0.45)]),
                                                 startPoint: CGPoint(x: -s * 0.1, y: -s * 0.1), endPoint: CGPoint(x: s * 0.4, y: s * 0.4)),
                           lineWidth: s * 0.035)
        }
        var shine = context
        shine.translateBy(x: -s * 0.215, y: -s * 0.31)
        shine.scaleBy(x: 1, y: 0.6)
        let r = s * 0.1
        shine.fill(Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)),
                   with: .radialGradient(Gradient(colors: [.white.opacity(style.dark ? 0.3 : 0.8), .white.opacity(0)]),
                                         center: .zero, startRadius: 0, endRadius: r))
    }

    // MARK: Antenna, the slash of the mark

    /// Where the antenna's tip is: leaning right like the mark's slash,
    /// swaying with Pip's mood.
    private func tip(_ pose: Pose) -> CGPoint {
        let s = size
        let angle = (pose.lean - 90) * .pi / 180
        let base = CGPoint(x: s * 0.06, y: -s * 0.44)
        let length = s * 0.42
        return CGPoint(x: base.x + CGFloat(cos(angle)) * length, y: base.y + CGFloat(sin(angle)) * length)
    }

    private func drawAntenna(_ pose: Pose, in context: inout GraphicsContext) {
        let s = size
        let tip = self.tip(pose)
        var stalk = Path()
        stalk.move(to: CGPoint(x: s * 0.06, y: -s * 0.3))
        // A slight bend, so it sways like a stalk and not a stick.
        stalk.addQuadCurve(to: tip, control: CGPoint(x: s * 0.06 + (tip.x - s * 0.06) * 0.35, y: (tip.y - s * 0.3) * 0.55))
        context.stroke(stalk, with: .color(style.body), style: StrokeStyle(lineWidth: s * 0.11, lineCap: .round))
    }

    private func drawTip(_ pose: Pose, in context: inout GraphicsContext) {
        let s = size
        var radius = s * 0.1
        if mood == .listening { radius *= 1 + 0.5 * level }
        if mood == .alert { radius *= 1 + 0.25 * abs(sin(t * 6)) }
        if mood == .working, Int(t * 2) % 2 == 0 { radius *= 0.8 }
        if mood == .charging { radius *= 1.15 + 0.2 * abs(sin(t * 8)) }
        if mood == .typing { radius *= 1 + 0.12 * abs(sin(t * 22)) }
        let tip = self.tip(pose)
        // The charge glows around the tip, more the livelier it is set.
        if style.electricity > 0 {
            let halo = radius * (2.4 + 0.4 * Double(style.electricity))
            // The charge flickers rather than pulsing evenly.
            let strength = 0.3 + 0.1 * Double(style.electricity) + 0.14 * noise(Int(t * 24), 7)
            context.fill(Path(ellipseIn: CGRect(x: tip.x - halo, y: tip.y - halo, width: halo * 2, height: halo * 2)),
                         with: .radialGradient(Gradient(colors: [style.spark.opacity(strength), style.spark.opacity(0)]),
                                               center: tip, startRadius: radius * 0.6, endRadius: halo))
        }
        let ball = Path(ellipseIn: CGRect(x: tip.x - radius, y: tip.y - radius, width: radius * 2, height: radius * 2))
        context.fill(ball, with: .color(style.spark))
        context.fill(ball, with: .radialGradient(
            Gradient(colors: [.white.opacity(0.55), .white.opacity(0)]),
            center: CGPoint(x: tip.x - radius * 0.35, y: tip.y - radius * 0.35), startRadius: 0, endRadius: radius * 1.1))
    }

    // MARK: Electricity

    /// Arcs of electricity off the antenna's tip, drawn like the real thing:
    /// thin jagged paths that fork, a white-hot core inside a coloured glow,
    /// each one alive for a twelfth of a second and gone. A steady crackle
    /// while charging, bursts when excited, now and then one when calm.
    private func drawSparks(_ pose: Pose, in context: inout GraphicsContext) {
        let s = size
        let electricity = style.electricity
        guard electricity > 0, mood != .sleepy else { return }
        var slots: Int
        var chance: Double
        switch mood {
        case .charging, .snap: (slots, chance) = (4, 0.75)
        case .happy, .dancing, .alert: (slots, chance) = (3, 0.55)
        case .dizzy, .annoyed, .typing: (slots, chance) = (2, 0.45)
        default:
            // Calm: a short burst every few seconds, rarer when set calm.
            let every = [0, 9.0, 5.3, 2.4][electricity]
            (slots, chance) = t.truncatingRemainder(dividingBy: every) < 0.3 ? (2, 0.7) : (0, 0)
        }
        chance *= [0, 0.55, 1, 1.25][electricity]
        if electricity == 3 { slots += 2 }
        guard slots > 0 else { return }
        let tip = self.tip(pose)
        // A new shape 24 times a second; each arc lives two of them.
        let tick = Int(t * 24)
        let life = tick / 2
        let bright = tick % 2 == 0 ? 1.0 : 0.65
        let reach: CGFloat = electricity == 3 ? 1.25 : 1
        for slot in 0..<slots where noise(life, slot) < chance {
            // Mostly upward and outward, never back into the body.
            let angle = -Double.pi / 2 + (noise(life, slot + 100) - 0.5) * 2.8
            let direction = CGPoint(x: CGFloat(cos(angle)), y: CGFloat(sin(angle)))
            let length = s * CGFloat(0.16 + 0.22 * noise(life, slot + 200)) * reach
            let start = CGPoint(x: tip.x + direction.x * s * 0.08, y: tip.y + direction.y * s * 0.08)
            let end = CGPoint(x: tip.x + direction.x * length, y: tip.y + direction.y * length)
            let points = arc(from: start, to: end, seed: life &* 7 &+ slot, roughness: 0.34)
            strokeArc(points, width: 1, opacity: bright, in: &context)
            // Now and then the arc forks a third of the way along.
            if noise(life, slot + 300) < 0.6 {
                let fork = points[points.count / 3]
                let turn = angle + (noise(life, slot + 400) < 0.5 ? -0.7 : 0.7)
                let forkEnd = CGPoint(x: fork.x + CGFloat(cos(turn)) * length * 0.45, y: fork.y + CGFloat(sin(turn)) * length * 0.45)
                strokeArc(arc(from: fork, to: forkEnd, seed: life &* 13 &+ slot, roughness: 0.3), width: 0.6, opacity: bright * 0.8,
                          in: &context)
            }
        }
        // Charging, or set wild: once in a while a discharge runs down the stalk.
        if mood == .charging || electricity == 3, noise(life, 999) < 0.22 {
            strokeArc(arc(from: tip, to: CGPoint(x: s * 0.06, y: -s * 0.32), seed: life &* 17, roughness: 0.16),
                      width: 0.7, opacity: bright, in: &context)
        }
    }

    /// A glow, the colour and a white-hot core, from widest to thinnest.
    private func strokeArc(_ points: [CGPoint], width: CGFloat, opacity: Double, in context: inout GraphicsContext) {
        let s = size
        var path = Path()
        path.addLines(points)
        let round = { (w: CGFloat) in StrokeStyle(lineWidth: s * w * width, lineCap: .round, lineJoin: .round) }
        context.stroke(path, with: .color(style.spark.opacity(0.22 * opacity)), style: round(0.075))
        context.stroke(path, with: .color(style.spark.opacity(0.9 * opacity)), style: round(0.028))
        context.stroke(path, with: .color(.white.opacity(0.95 * opacity)), style: round(0.011))
    }

    /// A jagged line from one point to another: each middle pushed sideways
    /// by a random amount that halves with every split, as a real arc wanders.
    private func arc(from a: CGPoint, to b: CGPoint, seed: Int, roughness: CGFloat) -> [CGPoint] {
        var points = [a, b]
        var spread = hypot(b.x - a.x, b.y - a.y) * roughness
        for level in 0..<4 {
            var next = [points[0]]
            for index in 1..<points.count {
                let p = points[index - 1], q = points[index]
                let dx = q.x - p.x, dy = q.y - p.y
                let length = max(0.001, hypot(dx, dy))
                let offset = CGFloat(noise(seed &+ level &* 31, index) - 0.5) * 2 * spread
                next.append(CGPoint(x: (p.x + q.x) / 2 - dy / length * offset, y: (p.y + q.y) / 2 + dx / length * offset))
                next.append(q)
            }
            points = next
            spread *= 0.5
        }
        return points
    }

    /// A repeatable random number in 0..<1 for two integers, so a frame
    /// drawn twice looks the same.
    private func noise(_ a: Int, _ b: Int) -> Double {
        var x = UInt64(bitPattern: Int64(a &* 73_856_093 ^ b &* 19_349_663))
        x ^= x >> 33
        x &*= 0xFF51_AFD7_ED55_8CCD
        x ^= x >> 33
        x &*= 0xC4CE_B9FE_1A85_EC53
        x ^= x >> 33
        return Double(x % 10_000) / 10_000
    }

    /// A lightning bolt on the belly while charging.
    private func drawBolt(in context: inout GraphicsContext) {
        let s = size
        var bolt = Path()
        let points: [CGPoint] = [(0.03, 0.27), (-0.04, 0.37), (0.0, 0.37), (-0.03, 0.46), (0.05, 0.34), (0.01, 0.34), (0.04, 0.27)]
            .map { CGPoint(x: s * $0.0, y: s * $0.1) }
        bolt.addLines(points)
        bolt.closeSubpath()
        let flicker = 0.75 + 0.25 * abs(sin(t * 10))
        context.fill(bolt, with: .color(style.spark.opacity(flicker)))
    }

    // MARK: Arms and feet

    private func drawArms(_ pose: Pose, in context: inout GraphicsContext) {
        let s = size
        for (side, angle) in [(-1.0, pose.left), (1.0, pose.right)] {
            let radians = angle * .pi / 180
            let root = CGPoint(x: CGFloat(side) * s * 0.34, y: s * 0.1)
            let length = s * 0.32
            let hand = CGPoint(x: root.x + CGFloat(side * sin(radians)) * length, y: root.y + CGFloat(cos(radians)) * length)
            var arm = Path()
            arm.move(to: root)
            arm.addLine(to: hand)
            let width = StrokeStyle(lineWidth: s * 0.14, lineCap: .round)
            context.stroke(arm, with: .color(style.body), style: width)
            // A shade darker than the body, lit from above: it sits behind.
            context.stroke(arm, with: .linearGradient(Gradient(colors: [.white.opacity(style.dark ? 0.05 : 0.2), .black.opacity(0.14)]),
                                                      startPoint: CGPoint(x: hand.x, y: hand.y - s * 0.08),
                                                      endPoint: CGPoint(x: hand.x, y: hand.y + s * 0.08)),
                           style: width)
        }
    }

    private func drawFeet(_ pose: Pose, in context: inout GraphicsContext) {
        let s = size
        for (side, lift) in [(-1.0, pose.leftFoot), (1.0, pose.rightFoot)] {
            let rect = CGRect(x: CGFloat(side) * s * 0.2 - s * 0.12, y: s * 0.38 - lift, width: s * 0.24, height: s * 0.15)
            context.fill(Path(ellipseIn: rect), with: .color(style.body))
            context.fill(Path(ellipseIn: rect), with: .color(.black.opacity(style.dark ? 0.2 : 0.08)))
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

    /// Where the eyes look: the pointer, eased in and out of a glance
    /// somewhere else every few seconds, or what the mood is busy with.
    private func gaze(_ mood: PipMood) -> CGPoint {
        let s = size
        let follow = CGFloat(mood.follows)
        var pointer = CGPoint(x: look.x * s * 0.1 * follow, y: look.y * s * 0.075 * follow)
        switch mood {
        case .working: pointer = CGPoint(x: pointer.x * 0.5 + CGFloat(sin(t * 0.9)) * s * 0.035, y: s * 0.02)
        case .typing: pointer = CGPoint(x: pointer.x + CGFloat(sin(t * 3)) * s * 0.04, y: s * 0.025)
        case .listening: pointer.y = -s * 0.05
        case .charging: pointer.y = -s * 0.06
        case .carrying: pointer = CGPoint(x: pointer.x * 0.3, y: s * 0.035)
        case .idle, .alert, .annoyed:
            let period = 4.7
            let cycle = floor(t / period)
            let phase = t - cycle * period
            if phase < 0.9 {
                let seed = Int(cycle) &* 2_654_435_761
                let angle = Double(seed & 0xFFFF) / 65_535 * 2 * .pi
                let weight = CGFloat(sin(phase / 0.9 * .pi))
                let glance = CGPoint(x: CGFloat(cos(angle)) * s * 0.08, y: CGFloat(sin(angle)) * s * 0.05)
                pointer = CGPoint(x: pointer.x + (glance.x - pointer.x) * weight, y: pointer.y + (glance.y - pointer.y) * weight)
            }
        default: break
        }
        return pointer
    }

    private func drawFace(_ mood: PipMood, in context: inout GraphicsContext) {
        let gaze = self.gaze(mood)
        drawEyes(mood, gaze: gaze, in: &context)
        drawMouth(mood, gaze: gaze, in: &context)
        if mood == .charging { drawBolt(in: &context) }
        if mood == .sleepy { drawSleep(in: &context) }
        if mood == .carrying || mood == .tossing { drawParcel(mood, in: &context) }
    }

    /// Where a toss is, 0 to 1, over each second it lasts.
    private var toss: Double { t.truncatingRemainder(dividingBy: 1) }

    /// What Pip carries: a little page held to its belly in both hands,
    /// or, tossed, flying up and away as it spins and fades.
    private func drawParcel(_ mood: PipMood, in context: inout GraphicsContext) {
        let s = size
        var page = context
        if mood == .tossing {
            let p = CGFloat(toss)
            page.translateBy(x: s * 0.65 * p, y: s * 0.36 - s * 1.2 * p + s * 0.9 * p * p)
            page.rotate(by: .degrees(Double(p) * 160))
            page.opacity = Double(1 - p)
        } else {
            page.translateBy(x: 0, y: s * 0.37 + CGFloat(sin(t * 6)) * s * 0.01)
            page.rotate(by: .degrees(-6))
        }
        let w = s * 0.27, h = s * 0.27, fold = s * 0.075
        var sheet = Path()
        sheet.move(to: CGPoint(x: -w / 2, y: -h / 2))
        sheet.addLine(to: CGPoint(x: w / 2 - fold, y: -h / 2))
        sheet.addLine(to: CGPoint(x: w / 2, y: -h / 2 + fold))
        sheet.addLine(to: CGPoint(x: w / 2, y: h / 2))
        sheet.addLine(to: CGPoint(x: -w / 2, y: h / 2))
        sheet.closeSubpath()
        page.fill(sheet, with: .color(.black.opacity(0.18)))
        page.fill(sheet.offsetBy(dx: 0, dy: -s * 0.012), with: .color(Color(white: 0.99)))
        var corner = Path()
        corner.move(to: CGPoint(x: w / 2 - fold, y: -h / 2 - s * 0.012))
        corner.addLine(to: CGPoint(x: w / 2 - fold, y: -h / 2 + fold - s * 0.012))
        corner.addLine(to: CGPoint(x: w / 2, y: -h / 2 + fold - s * 0.012))
        corner.closeSubpath()
        page.fill(corner, with: .color(Color(white: 0.82)))
        for line in 0..<2 {
            var row = Path()
            let y = -h / 2 + fold + s * 0.035 + CGFloat(line) * s * 0.065
            row.move(to: CGPoint(x: -w / 2 + s * 0.05, y: y))
            row.addLine(to: CGPoint(x: w / 2 - s * (line == 1 ? 0.1 : 0.05), y: y))
            page.stroke(row, with: .color(Color(white: 0.75)), style: StrokeStyle(lineWidth: s * 0.022, lineCap: .round))
        }
        guard mood == .carrying else { return }
        // Two little hands holding it from the sides.
        for side in [-1.0, 1.0] {
            let hand = Path(ellipseIn: CGRect(x: CGFloat(side) * w / 2 - s * 0.06, y: -s * 0.04, width: s * 0.12, height: s * 0.1))
            page.stroke(hand, with: .color(.black.opacity(style.dark ? 0.4 : 0.14)), lineWidth: s * 0.018)
            page.fill(hand, with: .color(style.body))
        }
    }

    private func drawEyes(_ mood: PipMood, gaze: CGPoint, in context: inout GraphicsContext) {
        let s = size
        let ink = style.ink
        let line = StrokeStyle(lineWidth: s * 0.055, lineCap: .round)
        for side in [-1.0, 1.0] {
            let x = CGFloat(side) * s * 0.17 + gaze.x
            let y = s * 0.04 + gaze.y
            switch mood {
            case .happy, .dancing, .charging, .tossing:
                var arc = Path()
                arc.move(to: CGPoint(x: x - s * 0.07, y: y + s * 0.02))
                arc.addQuadCurve(to: CGPoint(x: x + s * 0.07, y: y + s * 0.02), control: CGPoint(x: x, y: y - s * 0.08))
                context.stroke(arc, with: .color(ink), style: line)
            case .snap:
                // Squeezed shut for the flash: > <
                var squint = Path()
                let w = s * 0.065
                squint.move(to: CGPoint(x: x - w * CGFloat(side), y: y - w))
                squint.addLine(to: CGPoint(x: x + w * CGFloat(side), y: y))
                squint.addLine(to: CGPoint(x: x - w * CGFloat(side), y: y + w))
                context.stroke(squint, with: .color(ink), style: StrokeStyle(lineWidth: s * 0.05, lineCap: .round, lineJoin: .round))
            case .sleepy:
                var lid = Path()
                lid.move(to: CGPoint(x: x - s * 0.07, y: y))
                lid.addLine(to: CGPoint(x: x + s * 0.07, y: y))
                context.stroke(lid, with: .color(ink), style: line)
            case .dizzy:
                var spiral = Path()
                for step in 0...28 {
                    let a = Double(step) / 28 * 1.7 * 2 * .pi + t * 6 * side
                    let r = s * 0.07 * CGFloat(step) / 28
                    let point = CGPoint(x: x + r * CGFloat(cos(a)), y: y + r * CGFloat(sin(a)))
                    step == 0 ? spiral.move(to: point) : spiral.addLine(to: point)
                }
                context.stroke(spiral, with: .color(ink), style: StrokeStyle(lineWidth: s * 0.035, lineCap: .round))
            case .annoyed:
                // Half lids: a dot cut flat across the top.
                let r = s * 0.065
                var eye = Path()
                eye.addArc(center: CGPoint(x: x, y: y), radius: r, startAngle: .degrees(0), endAngle: .degrees(180), clockwise: false)
                eye.closeSubpath()
                context.fill(eye, with: .color(ink))
            default:
                // Big round eyes, a touch taller than wide; wider still when
                // the pointer comes close, as if curious.
                let r = s * (mood == .alert ? 0.09 : 0.078) * (1 + 0.18 * near)
                let height = r * 2.2 * max(0.1, 1 - blink)
                let rect = CGRect(x: x - r, y: y - height / 2, width: r * 2, height: height)
                context.fill(Path(ellipseIn: rect), with: .color(ink))
                if blink < 0.5 {
                    // Two shines inside the eye, moving with it, so it always
                    // looks bright and never like a lid.
                    let glint = r * 0.62
                    context.fill(Path(ellipseIn: CGRect(x: x - r * 0.62, y: y - r * 0.82, width: glint, height: glint)),
                                 with: .color(.white.opacity(0.95)))
                    context.fill(Path(ellipseIn: CGRect(x: x + r * 0.2, y: y + r * 0.3, width: glint * 0.42, height: glint * 0.42)),
                                 with: .color(.white.opacity(0.7)))
                    // A faint spark of its charge low in each eye.
                    var spark = Path()
                    spark.addArc(center: CGPoint(x: x, y: y), radius: r * 0.72, startAngle: .degrees(110), endAngle: .degrees(160), clockwise: false)
                    context.stroke(spark, with: .color(style.spark.opacity(0.55)), style: StrokeStyle(lineWidth: r * 0.16, lineCap: .round))
                }
            }
        }
    }

    private func drawMouth(_ mood: PipMood, gaze: CGPoint, in context: inout GraphicsContext) {
        let s = size
        let ink = style.ink
        let y = s * 0.2 + gaze.y * 0.6
        let x = gaze.x * 0.6
        let line = StrokeStyle(lineWidth: s * 0.045, lineCap: .round, lineJoin: .round)
        var mouth = Path()
        switch mood {
        case .happy, .dancing, .snap, .tossing:
            // An open smile.
            mouth.move(to: CGPoint(x: x - s * 0.09, y: y - s * 0.02))
            mouth.addQuadCurve(to: CGPoint(x: x + s * 0.09, y: y - s * 0.02), control: CGPoint(x: x, y: y + s * 0.13))
            mouth.closeSubpath()
            context.fill(mouth, with: .color(ink))
            return
        case .alert, .listening:
            let r = s * (mood == .alert ? 0.045 : 0.03 + 0.03 * level)
            context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2.2)), with: .color(ink))
            return
        case .sleepy:
            // A slow breath, and a big yawn now and then.
            let yawnPhase = t.truncatingRemainder(dividingBy: 7)
            let yawn = yawnPhase < 1.4 ? sin(yawnPhase / 1.4 * .pi) : 0
            let r = s * (0.025 + 0.012 * sin(t * 2 * .pi / 4.5) + 0.04 * yawn)
            context.stroke(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2.2)), with: .color(ink),
                           style: StrokeStyle(lineWidth: s * 0.03))
            return
        case .typing:
            // Concentrating, the tip of the tongue out of a small smile.
            mouth.move(to: CGPoint(x: x - s * 0.05, y: y - s * 0.005))
            mouth.addQuadCurve(to: CGPoint(x: x + s * 0.05, y: y - s * 0.005), control: CGPoint(x: x, y: y + s * 0.045))
            let r = s * 0.026
            context.fill(Path(ellipseIn: CGRect(x: x + s * 0.008, y: y + s * 0.005, width: r * 1.6, height: r * 1.5)),
                         with: .color(Color(red: 1, green: 0.5, blue: 0.58)))
            context.stroke(mouth, with: .color(ink), style: line)
            return
        case .charging:
            mouth.move(to: CGPoint(x: x - s * 0.06, y: y - s * 0.01))
            mouth.addQuadCurve(to: CGPoint(x: x + s * 0.06, y: y - s * 0.01), control: CGPoint(x: x, y: y + s * 0.06))
        case .dizzy:
            mouth.move(to: CGPoint(x: x - s * 0.08, y: y))
            for step in 1...8 {
                let px = x - s * 0.08 + s * 0.16 * CGFloat(step) / 8
                mouth.addLine(to: CGPoint(x: px, y: y + CGFloat(sin(Double(step) * .pi / 2)) * s * 0.025))
            }
        case .annoyed:
            mouth.move(to: CGPoint(x: x - s * 0.05, y: y))
            mouth.addLine(to: CGPoint(x: x + s * 0.05, y: y))
        case .working, .carrying:
            // Busy, but content.
            mouth.move(to: CGPoint(x: x - s * 0.045, y: y - s * 0.005))
            mouth.addQuadCurve(to: CGPoint(x: x + s * 0.045, y: y - s * 0.005), control: CGPoint(x: x, y: y + s * 0.04))
        case .idle:
            // A soft smile that opens a little when the pointer comes close.
            let open = s * (0.065 + 0.035 * near)
            mouth.move(to: CGPoint(x: x - s * 0.065, y: y - s * 0.015))
            mouth.addQuadCurve(to: CGPoint(x: x + s * 0.065, y: y - s * 0.015), control: CGPoint(x: x, y: y + open))
        }
        context.stroke(mouth, with: .color(ink), style: line)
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
/// from the hosting view each frame and eased, so the eyes glide after the
/// pointer instead of jumping; nothing is stored in SwiftUI state.
final class PipAnchor {
    weak var view: NSView?
    private var direction = CGPoint.zero
    private var near: CGFloat = 0
    private var lastT: TimeInterval = 0

    func look(t: TimeInterval, size: CGFloat) -> (direction: CGPoint, near: CGFloat) {
        guard let view, let window = view.window else { return (.zero, 0) }
        let frame = window.convertToScreen(view.convert(view.bounds, to: nil))
        let mouse = NSEvent.mouseLocation
        // The body's centre sits low in the frame, under the antenna.
        let dx = mouse.x - frame.midX, dy = (frame.minY + size * 0.62) - mouse.y
        let length = max(1, hypot(dx, dy))
        // Full turn of the eyes once the pointer is 300 points away.
        let reach = min(1, length / 300)
        let target = CGPoint(x: dx / length * reach, y: dy / length * reach)
        let targetNear = min(1, max(0, (size * 2.2 - length) / (size * 1.4)))
        // About a tenth of a second to catch up, whatever the frame rate.
        let step = lastT == 0 ? 1 : CGFloat(1 - exp(-min(0.25, max(0, t - lastT)) * 11))
        lastT = t
        direction.x += (target.x - direction.x) * step
        direction.y += (target.y - direction.y) * step
        near += (targetNear - near) * step
        return (direction, near)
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

// MARK: - A loop the window server plays

struct PipLoopKey: Equatable {
    var size: CGFloat
    var mood: PipMood
    var look: CGPoint
    var near: CGFloat
    /// The colours and electricity, as stored.
    var style: String
}

/// Pip, calm and with the pointer at rest, as a few seconds of frames drawn
/// once and then played forward and back by the window server: between
/// frames nothing runs in the app at all. A livelier mood or a moving pointer
/// hands Pip back to live drawing.
struct PipLoop: NSViewRepresentable {
    let key: PipLoopKey
    let style: PipStyle

    func makeNSView(context: Context) -> PipLoopView { PipLoopView() }

    func updateNSView(_ view: PipLoopView, context: Context) { view.play(key, style: style) }
}

final class PipLoopView: NSView {
    /// Forward then back, so the loop has no seam to jump at.
    private static let seconds: TimeInterval = 3

    /// Loops already drawn, newest last: Pip goes back and forth between a
    /// few moods (idle, typing, working), and each comes back without being
    /// drawn again. A small Pip's loop is about half a megabyte.
    @MainActor private static var drawn: [(key: PipLoopKey, scale: CGFloat, frames: [CGImage])] = []

    private let sprite = CALayer()
    private var playing: (key: PipLoopKey, scale: CGFloat)?
    private var drawing: Task<Void, Never>?
    private var style: PipStyle?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        sprite.contentsGravity = .resize
        layer?.addSublayer(sprite)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Gone from the screen: stop drawing frames nobody will see.
        if window == nil { drawing?.cancel() }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sprite.frame = bounds
        CATransaction.commit()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        if let playing, let style { play(playing.key, style: style) }
    }

    func play(_ key: PipLoopKey, style: PipStyle) {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        guard playing?.key != key || playing?.scale != scale else { return }
        playing = (key, scale)
        self.style = style
        drawing?.cancel()
        if let found = Self.drawn.first(where: { $0.key == key && $0.scale == scale }) {
            show(first: found.frames.first)
            loop(found.frames)
            return
        }
        let start = Date.timeIntervalSinceReferenceDate
        // A dance needs more frames than a breath to read as motion; a big
        // Pip fewer than a small one, each frame being that much larger.
        let framesPerSecond: Double = key.size < 30 ? (key.mood.isLively ? 12 : 8) : (key.mood.isLively ? 8 : 6)
        let count = Int(Self.seconds * framesPerSecond)
        // The first frame at once, so Pip never blinks out; the rest a few
        // at a time, so drawing them never holds up the surface around it.
        let first = Self.image(key, style: style, scale: scale, t: start)
        show(first: first)
        drawing = Task { @MainActor [weak self] in
            var frames = first.map { [$0] } ?? []
            for index in 1..<count {
                await Task.yield()
                guard !Task.isCancelled, self != nil else { return }
                let t = start + Double(index) / framesPerSecond
                if let image = Self.image(key, style: style, scale: scale, t: t) { frames.append(image) }
            }
            Self.drawn.removeAll { $0.key == key && $0.scale == scale }
            Self.drawn.append((key, scale, frames))
            // Six small loops, or the one big one being shown.
            Self.drawn = Array(Self.drawn.suffix(key.size < 30 ? 6 : 1))
            self?.loop(frames)
        }
    }

    private func show(first: CGImage?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sprite.removeAllAnimations()
        sprite.contents = first
        CATransaction.commit()
    }

    private func loop(_ frames: [CGImage]) {
        guard frames.count > 1 else { return }
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = frames
        animation.calculationMode = .discrete
        animation.duration = Self.seconds
        animation.autoreverses = true
        animation.repeatCount = .infinity
        sprite.add(animation, forKey: "loop")
    }

    @MainActor private static func image(_ key: PipLoopKey, style: PipStyle, scale: CGFloat,
                                         t: TimeInterval) -> CGImage? {
        let renderer = ImageRenderer(content: Canvas { context, canvas in
            PipDrawing(size: key.size, mood: key.mood, t: t, look: key.look, near: key.near, style: style)
                .draw(in: &context, canvas: canvas)
        }
        .frame(width: key.size * 2, height: key.size * 2.1))
        renderer.scale = scale
        return renderer.cgImage
    }
}

/// Pip for the app icon: all of it, charged up and happy, arms out and
/// antenna up like the mark's slash, two arcs forking off its tip. The
/// moment is picked for that: one pair of arcs, no discharge down the stalk.
struct PipIconFace: View {
    let tile: CGFloat
    let style: PipStyle

    var body: some View {
        Canvas { context, canvas in
            PipDrawing(size: tile * 0.5, mood: .charging, t: 2.001, style: style)
                .draw(in: &context, canvas: canvas)
        }
        .frame(width: tile, height: tile)
    }
}
