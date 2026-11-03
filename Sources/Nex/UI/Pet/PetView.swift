import AppKit
import SwiftUI

/// What pet is feeling, which decides its eyes and how it moves.
enum PetMood: String, CaseIterable, Identifiable {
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

    /// Moods that can last minutes and repeat themselves: a small pet in one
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
    /// follow. A small pet (the closed notch, the header) gets half again: at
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

/// Which friend lives in the notch. Raw values are stored, so cases can be
/// added but never renamed.
enum PetCharacter: String, CaseIterable, Identifiable {
    case sprocket, bleep, dotMatrix

    static let fallback = PetCharacter.sprocket
    var id: String { rawValue }

    var title: String {
        switch self {
        case .sprocket: "Sprocket"
        case .bleep: "Bleep"
        case .dotMatrix: "Dot Matrix"
        }
    }

    /// One line about who it is, shown under its name.
    var tagline: String {
        switch self {
        case .sprocket: "Tightens every bolt so you can ship."
        case .bleep: "Beeps when it matters, floats when it doesn't."
        case .dotMatrix: "Prints a smile, one pixel at a time."
        }
    }
}

/// One soft family of colours the three friends share.
enum PetColorway: String, CaseIterable, Identifiable {
    case milk, peach, butter, matcha, sky, lilac, bubblegum, mint, cocoa, midnight

    static let fallback = PetColorway.milk
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

/// A colour as three numbers, so shades can be mixed before they become a
/// SwiftUI colour.
struct PetRGB: Equatable {
    var r: Double, g: Double, b: Double

    init(_ hex: UInt32) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
    }

    private init(r: Double, g: Double, b: Double) { self.r = r; self.g = g; self.b = b }

    static let white = PetRGB(0xFFFFFF)
    static let black = PetRGB(0x000000)

    func mix(_ other: PetRGB, _ k: Double) -> PetRGB {
        PetRGB(r: r + (other.r - r) * k, g: g + (other.g - g) * k, b: b + (other.b - b) * k)
    }

    func light(_ k: Double) -> PetRGB { mix(.white, k) }
    func dark(_ k: Double) -> PetRGB { mix(.black, k) }
    var luma: Double { 0.299 * r + 0.587 * g + 0.114 * b }
    var color: Color { Color(red: r, green: g, blue: b) }
    func color(_ opacity: Double) -> Color { Color(red: r, green: g, blue: b).opacity(opacity) }
}

/// How the pet looks: which friend, in which colourway.
struct PetStyle {
    let character: PetCharacter
    let colorway: PetColorway
    /// The shell, or Bleep's head.
    let primary: PetRGB
    /// Bleep's body; the shell again for the others.
    let secondary: PetRGB
    /// The eyes, or Dot Matrix's dots.
    let led: PetRGB
    /// The antenna ball, or Dot Matrix's record light.
    let accent: PetRGB

    var lit: Bool { primary.luma > 0.5 }
    /// Stored as one string, for the loops drawn ahead.
    var key: String { "\(character.rawValue) \(colorway.rawValue)" }

    static func make(character: String, colorway: String) -> PetStyle {
        make(character: PetCharacter(rawValue: character) ?? .fallback, colorway: PetColorway(rawValue: colorway) ?? .fallback)
    }

    static func make(character: PetCharacter, colorway: PetColorway) -> PetStyle {
        let index = PetColorway.allCases.firstIndex(of: colorway) ?? 0
        let p = palettes[character]![index]
        switch character {
        case .sprocket: return PetStyle(character: character, colorway: colorway, primary: PetRGB(p.0), secondary: PetRGB(p.0),
                                        led: PetRGB(p.1), accent: PetRGB(p.2))
        case .bleep: return PetStyle(character: character, colorway: colorway, primary: PetRGB(p.0), secondary: PetRGB(p.1),
                                     led: PetRGB(p.2), accent: PetRGB(p.2))
        case .dotMatrix: return PetStyle(character: character, colorway: colorway, primary: PetRGB(p.0), secondary: PetRGB(p.0),
                                         led: PetRGB(p.2), accent: PetRGB(p.1))
        }
    }

    /// In PetColorway order. Sprocket: shell, eyes, ball. Bleep: head, body,
    /// eyes. Dot Matrix: shell, record light, dots.
    private static let palettes: [PetCharacter: [(UInt32, UInt32, UInt32)]] = [
        .sprocket: [(0xF7F5F0, 0xFFB23E, 0xFFB23E), (0xFFD9C7, 0xFFF1D6, 0xFF8A65), (0xFFEDB0, 0xFFF6D6, 0xFFB347),
                    (0xD6EBCB, 0xF1FFE6, 0x7DB36A), (0xCFE6FF, 0xE8F6FF, 0x5A9BFF), (0xE3D9FF, 0xF3EEFF, 0x9C84FF),
                    (0xFFD1E3, 0xFFE9F2, 0xFF6FA3), (0xCFF3E6, 0xE9FFF7, 0x3CC4A0), (0x8C6A55, 0xFFE6C2, 0xF2C38B),
                    (0x2E313B, 0xFFB23E, 0xFFB23E)],
        .bleep: [(0x2F3F6B, 0xF7F5F0, 0xFF8FC0), (0xFF9F7A, 0xFFF4EC, 0xFFF1D6), (0xFFC75A, 0xFFFAEB, 0xFFF6D6),
                 (0x7DB36A, 0xF6FAF1, 0xF1FFE6), (0x6FA8FF, 0xF3F8FF, 0xE8F6FF), (0x9C84FF, 0xF6F2FF, 0xFFE3F3),
                 (0xFF7FAE, 0xFFF2F7, 0xFFFFFF), (0x3CC4A0, 0xF0FBF7, 0xE9FFF7), (0x6B4F3E, 0xF5EDE4, 0xFFD7A8),
                 (0x1E2740, 0xEDE8DF, 0xFFD58A)],
        .dotMatrix: [(0xF7F5F0, 0xFF6B5B, 0xFFFFFF), (0xFFD9C7, 0xFF6B5B, 0xFFF1E6), (0xFFEDB0, 0xFF8A3D, 0xFFF6D6),
                     (0xD6EBCB, 0xFF8A65, 0xF1FFE6), (0xCFE6FF, 0xFF6B5B, 0xE8F6FF), (0xE3D9FF, 0xFF6FA3, 0xF7F2FF),
                     (0xFFD1E3, 0xFF4F8B, 0xFFE9F2), (0xCFF3E6, 0xFF6B5B, 0xE9FFF7), (0x8C6A55, 0xF2C38B, 0xFFE6C2),
                     (0x273149, 0xF2C38B, 0xFFE6B0)],
    ]
}

/// The pet, Nex's own little friend, as one of three: Sprocket, Bleep or Dot
/// Matrix, in one of ten colourways. Light-up eyes (or dots) that follow the
/// pointer, a mood for whatever the Mac is doing, and each friend's own way
/// of moving. A new mood eases in rather than snapping.
///
/// Everything is drawn in one Canvas from the clock, so a frame costs a few
/// paths, and nothing runs while the pet is off screen or Reduce Motion is on.
struct PetView: View {
    /// The body's diameter; the antenna and feet add to it.
    var size: CGFloat = 28
    var mood: PetMood = .idle
    /// 0...1, how loud the voice is while listening.
    var level: Double = 0
    /// Draws one fixed moment instead of running, for renders and GIFs.
    var frozenAt: TimeInterval?
    /// The pointer is resting, so a calm pet can draw less often.
    var still = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Shows this friend or colourway instead of the chosen one (Settings' pickers).
    var character: PetCharacter?
    var colorway: PetColorway?

    @AppStorage(DefaultsKey.petCharacter) private var characterRaw = PetCharacter.fallback.rawValue
    @AppStorage(DefaultsKey.petColorway) private var colorwayRaw = PetColorway.fallback.rawValue
    @AppStorage(DefaultsKey.petFollowsPointer) private var followsPointer = true
    @State private var anchor = PetAnchor()
    @State private var previous: PetMood?
    @State private var changedAt: TimeInterval = 0
    /// Calm, still and settled long enough to hand over to a played loop.
    @State private var looping = false

    var body: some View {
        let style = currentStyle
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
                PetLoop(key: loopKey, style: style)
            } else {
                // Calm, with the pointer at rest: a plain timer a few times a
                // second. An animation clock would keep the display link
                // running between those frames, which costs more than they do.
                TimelineView(.periodic(from: .now, by: mood.frameInterval(size: size, still: true))) { context in
                    frame(at: context.date, style: style)
                }
            }
        }
        // Drawn on a larger canvas than the space the pet takes, so the glow and
        // the sparks are never cut off by the frame.
        .frame(width: size * 2, height: size * 2.1)
        .frame(width: size * 1.45, height: size * 1.7, alignment: .bottom)
        .background(PetAnchorReader(anchor: anchor))
        .onChange(of: mood) { old, _ in
            previous = old
            changedAt = Date.timeIntervalSinceReferenceDate
        }
        // The pet in a steady mood with the pointer at rest settles into a loop
        // the window server plays, once a new mood has finished easing in.
        .task(id: "\(mood.rawValue) \(still)") {
            looping = false
            guard frozenAt == nil, mood.loops, still, Self.benchClock != "animation" else { return }
            try? await Task.sleep(for: .milliseconds(450))
            if !Task.isCancelled { looping = true }
        }
        .accessibilityElement()
        .accessibilityLabel("\(currentStyle.character.title), \(mood.rawValue)")
    }

    private var currentStyle: PetStyle {
        PetStyle.make(character: character ?? PetCharacter(rawValue: characterRaw) ?? .fallback,
                      colorway: colorway ?? PetColorway(rawValue: colorwayRaw) ?? .fallback)
    }

    /// Bench only (`--pet-bench`): forces one kind of clock to compare.
    static let benchClock = ProcessInfo.processInfo.environment["NEX_PET_CLOCK"]

    /// What the loop shows: where the eyes rest, rounded so a pointer that
    /// has barely moved reuses the loop already playing.
    private var loopKey: PetLoopKey {
        let gaze = followsPointer
            ? anchor.look(t: Date.timeIntervalSinceReferenceDate, size: size) : (direction: .zero, near: 0)
        func step(_ value: CGFloat) -> CGFloat { (value * 4).rounded() / 4 }
        return PetLoopKey(size: size, mood: mood, look: CGPoint(x: step(gaze.direction.x), y: step(gaze.direction.y)),
                          near: step(gaze.near), style: currentStyle.key)
    }

    private func frame(at date: Date, style: PetStyle) -> some View {
        let t = date.timeIntervalSinceReferenceDate
        let gaze = followsPointer ? anchor.look(t: t, size: size) : (direction: .zero, near: 0)
        return face(t: t, look: gaze.direction, near: gaze.near, style: style)
    }

    private func face(t: TimeInterval, look: CGPoint, near: CGFloat, style: PetStyle) -> some View {
        // A new mood eases in over 0.4 s.
        let x = reduceMotion || frozenAt != nil ? 1 : min(1, max(0, (t - changedAt) / 0.4))
        let blend = x * x * (3 - 2 * x)
        return Canvas { context, canvas in
            PetDrawing(size: size, mood: mood, previous: blend < 1 ? previous : nil, blend: blend, level: level,
                       t: t, look: look, near: near, style: style)
                .draw(in: &context, canvas: canvas)
        }
    }
}

/// One frame of the pet, as plain geometry.
///
/// Each friend is drawn in its own design space, 240 units wide with the
/// body's centre at (120, 134), and scaled so 150 units are `size`. Depth
/// comes from gradients only: a blur or shadow filter would render offscreen
/// every frame and cost many times more.
struct PetDrawing {
    let size: CGFloat
    let mood: PetMood
    /// The mood easing out, and how far the new one has come in.
    var previous: PetMood?
    var blend: Double = 1
    var level: Double = 0
    let t: TimeInterval
    /// Where the pointer is, as a direction of length 0...1.
    var look: CGPoint = .zero
    /// 1 when the pointer is right by the pet.
    var near: CGFloat = 0
    let style: PetStyle

    /// Design units per point.
    private var k: CGFloat { size / 150 }
    /// Small pets (the closed notch, a header) skip details nobody can see.
    private var detailed: Bool { size >= 30 }

    func draw(in context: inout GraphicsContext, canvas: CGSize) {
        let s = size
        let pose = self.pose
        let base = canvas.height - s * 0.62
        drawGround(in: &context, at: CGPoint(x: canvas.width / 2, y: base), lift: pose.lift)

        var body = context
        body.translateBy(x: canvas.width / 2, y: base + pose.lift)
        body.rotate(by: .degrees(pose.tilt))
        body.scaleBy(x: pose.scaleX, y: pose.scaleY)

        var design = body
        design.scaleBy(x: k, y: k)
        design.translateBy(x: -120, y: -134)
        switch style.character {
        case .sprocket: drawSprocket(pose, in: &design)
        case .bleep: drawBleep(pose, in: &design)
        case .dotMatrix: drawDotMatrix(pose, in: &design)
        }

        if mood == .sleepy { drawSleep(in: &body) }
        if mood == .carrying || mood == .tossing { drawParcel(mood, in: &body) }
    }

    /// The face for the mood easing out, then the new one.
    private func faces(_ draw: (PetMood, Double) -> Void) {
        if let previous, previous != mood, blend < 1 { draw(previous, 1 - blend) }
        draw(mood, previous == nil || previous == mood ? 1 : blend)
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
        characterMotion(&pose, mood)
        // The whole body turns a little toward the pointer, the antenna more.
        let turn = Double(look.x) * pose.follow
        pose.tilt += turn * 4
        pose.lean = pose.lean * (1 - 0.4 * Double(near)) + turn * 8
        return pose
    }

    private func posture(_ mood: PetMood) -> Pose {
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
            // A small pet tinkers slower: it is drawn a few times a second,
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


    /// Each friend's own idle motion, under whatever the mood adds.
    private func characterMotion(_ p: inout Pose, _ mood: PetMood) {
        let s = size
        let calm: Bool = switch mood {
        case .idle, .working, .typing, .listening, .carrying: true
        default: false
        }
        switch style.character {
        case .sprocket:
            // A little machine: a clunk every couple of seconds, antenna swinging.
            let phase = t.truncatingRemainder(dividingBy: 2.4)
            if calm, phase < 0.36 {
                let x = CGFloat(sin(phase / 0.36 * .pi))
                p.lift -= s * 0.028 * x
                p.scaleY *= 1 + 0.02 * x
                p.scaleX *= 1 - 0.012 * x
            }
            p.lean += 6 * sin(t * 2 * .pi / 2.4)
        case .bleep:
            // Hovers: a slow bob, gentler while it dozes.
            let bob = CGFloat(0.5 + 0.5 * sin(t * 2 * .pi / 3.2))
            p.lift -= s * (mood == .sleepy ? 0.012 : 0.03) * bob
        case .dotMatrix:
            // Hops in single pixel steps now and then.
            let phase = t.truncatingRemainder(dividingBy: 3)
            if calm, phase > 2.5, phase < 2.7 { p.lift -= s * 0.025 }
        }
    }

    /// A soft shadow on the ground that shrinks as the pet hops away from it.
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


    // MARK: Shared parts

    private func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: min(r, min(w, h) / 2), style: .circular)
    }

    private func oval(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2))
    }

    private func vertical(_ stops: [(PetRGB, Double, CGFloat)], _ y0: CGFloat, _ y1: CGFloat) -> GraphicsContext.Shading {
        .linearGradient(Gradient(stops: stops.map { .init(color: $0.0.color($0.1), location: $0.2) }),
                        startPoint: CGPoint(x: 0, y: y0), endPoint: CGPoint(x: 0, y: y1))
    }

    /// Soft plastic, lit from above.
    private func plastic(_ base: PetRGB, _ y0: CGFloat, _ y1: CGFloat) -> GraphicsContext.Shading {
        vertical([(base.light(0.65), 1, 0), (base, 1, 0.5), (base.dark(0.12), 1, 1)], y0, y1)
    }

    /// Dark glass, a little recessed at the top.
    private func glass(_ y0: CGFloat, _ y1: CGFloat) -> GraphicsContext.Shading {
        vertical([(PetRGB(0x08090B), 1, 0), (PetRGB(0x24272E), 1, 0.14), (PetRGB(0x14151A), 1, 0.5), (PetRGB(0x040405), 1, 1)], y0, y1)
    }

    /// The broad soft highlight from the top left.
    private func glow(_ base: PetRGB, _ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> GraphicsContext.Shading {
        guard detailed else { return .color(.clear) }
        let a = base.luma > 0.6 ? 0.9 : base.luma > 0.35 ? 0.45 : 0.22
        return .radialGradient(Gradient(colors: [.white.opacity(a), .white.opacity(0)]), center: CGPoint(x: cx, y: cy),
                               startRadius: 0, endRadius: r)
    }

    /// A crisp edge, strongest bottom right: a dark line on a light shell, a light rim on a dark one.
    private func edge(_ path: Path, _ base: PetRGB, in ctx: inout GraphicsContext) {
        guard detailed else { return }
        let c: Color = base.luma > 0.5 ? base.dark(0.35).color : .white
        let peak = base.luma > 0.5 ? 0.5 : 0.38
        ctx.stroke(path, with: .linearGradient(Gradient(stops: [.init(color: c.opacity(0), location: 0), .init(color: c.opacity(0), location: 0.5),
                                                                .init(color: c.opacity(peak), location: 1)]),
                                               startPoint: CGPoint(x: 60, y: 60), endPoint: CGPoint(x: 190, y: 210)),
                   lineWidth: 2.2)
    }

    /// Nex's "/." pressed lightly into the shell.
    private func mark(_ base: PetRGB, _ x: CGFloat, _ y: CGFloat, in ctx: inout GraphicsContext) {
        guard detailed else { return }
        let c = base.luma > 0.5 ? base.dark(0.13).color : base.light(0.16).color
        var slash = Path()
        slash.move(to: CGPoint(x: x, y: y + 9))
        slash.addLine(to: CGPoint(x: x + 5, y: y))
        ctx.stroke(slash, with: .color(c), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        ctx.fill(oval(x + 9, y + 7.5, 1.6, 1.6), with: .color(c))
    }

    /// A glossy ball: colour, a sharp highlight and a little bounce light.
    private func ball(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ color: PetRGB, dim: Bool, in ctx: inout GraphicsContext) {
        let c = dim ? PetRGB(0x77777F) : color
        guard detailed else {
            ctx.fill(oval(cx, cy, r, r), with: .color(c.color))
            return
        }
        ctx.fill(oval(cx, cy, r, r), with: .radialGradient(
            Gradient(stops: [.init(color: c.light(0.45).color, location: 0), .init(color: c.color, location: 0.55),
                             .init(color: c.dark(0.2).color, location: 1)]),
            center: CGPoint(x: cx - r * 0.3, y: cy - r * 0.35), startRadius: 0, endRadius: r * 1.25))
        ctx.fill(oval(cx - r * 0.32, cy - r * 0.42, r * 0.38, r * 0.24), with: .color(.white.opacity(0.85)))
        ctx.fill(oval(cx + r * 0.2, cy + r * 0.6, r * 0.45, r * 0.15), with: .color(.white.opacity(0.18)))
    }

    /// A curved reflection along the top of a glass face.
    private func shine(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, in ctx: inout GraphicsContext) {
        guard detailed else { return }
        var top = Path()
        top.move(to: CGPoint(x: x + h * 0.5, y: y + 6))
        top.addQuadCurve(to: CGPoint(x: x + w - h * 0.5, y: y + 6), control: CGPoint(x: x + w / 2, y: y + 2.5))
        ctx.stroke(top, with: .color(.white.opacity(0.26)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
    }

    /// The antenna's tip for a stalk of a length, leaning like the mark's slash.
    private func tip(from base: CGPoint, length: CGFloat, _ pose: Pose) -> CGPoint {
        let a = pose.lean * .pi / 180
        return CGPoint(x: base.x + CGFloat(sin(a)) * length, y: base.y - CGFloat(cos(a)) * length)
    }

    /// A stubby arm swinging from its shoulder: degrees from hanging straight down.
    private func arm(_ root: CGPoint, side: CGFloat, angle: Double, _ base: PetRGB, in ctx: inout GraphicsContext) {
        let a = angle * .pi / 180
        let hand = CGPoint(x: root.x + side * CGFloat(sin(a)) * 14, y: root.y + CGFloat(cos(a)) * 14)
        var path = Path()
        path.move(to: root)
        path.addLine(to: hand)
        ctx.stroke(path, with: .color(base.dark(0.14).color), style: StrokeStyle(lineWidth: 18.5, lineCap: .round))
        ctx.stroke(path, with: plastic(base, min(root.y, hand.y) - 9, max(root.y, hand.y) + 9), style: StrokeStyle(lineWidth: 16, lineCap: .round))
    }

    // MARK: Light-up eyes

    /// Two light-up eyes behind glass, shaped by the mood.
    private func ledEyes(_ mood: PetMood, at c: CGPoint, dx: CGFloat, ew: CGFloat, eh: CGFloat, opacity: Double,
                         in context: inout GraphicsContext) {
        var ctx = context
        ctx.opacity = opacity
        let led = style.led
        let g = gaze(mood)
        let gx = max(-14, min(14, g.x / k)), gy = max(-10, min(10, g.y / k))
        let shade = vertical([(led.light(0.7), 1, 0), (led, 1, 1)], c.y + gy - eh / 2, c.y + gy + eh / 2)
        for side: CGFloat in [-1, 1] {
            let x = c.x + side * dx + gx, y = c.y + gy
            if mood != .sleepy, detailed {
                ctx.fill(oval(x, y, eh * 0.95, eh * 0.95), with: .radialGradient(
                    Gradient(stops: [.init(color: led.color(0.5), location: 0), .init(color: led.color(0.18), location: 0.45),
                                     .init(color: led.color(0), location: 1)]),
                    center: CGPoint(x: x, y: y), startRadius: 0, endRadius: eh * 0.95))
            }
            switch mood {
            case .happy, .dancing, .tossing, .charging:
                var arc = Path()
                arc.move(to: CGPoint(x: x - ew * 0.85, y: y + ew * 0.42))
                arc.addQuadCurve(to: CGPoint(x: x + ew * 0.85, y: y + ew * 0.42), control: CGPoint(x: x, y: y - ew * 0.75))
                ctx.stroke(arc, with: .color(led.color), style: StrokeStyle(lineWidth: ew * 0.5, lineCap: .round))
            case .sleepy:
                ctx.fill(box(x - ew * 0.9, y - ew * 0.2, ew * 1.8, ew * 0.4, ew * 0.2), with: .color(led.color(0.75)))
            case .alert:
                ctx.fill(oval(x, y, ew * 0.88, ew * 0.88), with: shade)
                if detailed { ctx.fill(oval(x - ew * 0.25, y - ew * 0.3, ew * 0.22, ew * 0.22), with: .color(.white.opacity(0.75))) }
            case .snap:
                var squint = Path()
                let w = ew * 0.6
                squint.move(to: CGPoint(x: x - w * side, y: y - w))
                squint.addLine(to: CGPoint(x: x + w * side, y: y))
                squint.addLine(to: CGPoint(x: x - w * side, y: y + w))
                ctx.stroke(squint, with: .color(led.color), style: StrokeStyle(lineWidth: ew * 0.42, lineCap: .round, lineJoin: .round))
            case .dizzy:
                var spiral = Path()
                for step in 0...24 {
                    let a = Double(step) / 24 * 1.7 * 2 * .pi + t * 6 * Double(side)
                    let r = ew * 0.75 * CGFloat(step) / 24
                    let point = CGPoint(x: x + r * CGFloat(cos(a)), y: y + r * CGFloat(sin(a)))
                    step == 0 ? spiral.move(to: point) : spiral.addLine(to: point)
                }
                ctx.stroke(spiral, with: .color(led.color), style: StrokeStyle(lineWidth: ew * 0.28, lineCap: .round))
            default:
                // A capsule: shorter while busy, taller while it listens, flat-topped when annoyed.
                var h = eh
                var oy: CGFloat = 0
                if mood == .working { h = eh * 0.62; oy = eh * 0.15 }
                if mood == .typing { h = eh * 0.8; oy = eh * 0.08 }
                if mood == .listening { h = eh * CGFloat(1 + 0.3 * level) }
                h *= max(0.08, 1 - blink)
                var eye = ctx
                if mood == .annoyed { eye.clip(to: Path(CGRect(x: x - ew, y: y - eh * 0.06, width: ew * 2, height: eh))) }
                eye.fill(box(x - ew / 2, y + oy - h / 2, ew, h, ew / 2), with: shade)
                if blink < 0.5, mood != .annoyed, detailed {
                    eye.fill(oval(x - ew * 0.12, y + oy - h * 0.22, ew * 0.2, h * 0.14), with: .color(.white.opacity(0.7)))
                }
            }
        }
    }

    // MARK: Sprocket

    nonisolated(unsafe) private static let sprocketBody = superellipse(cx: 120, cy: 134, a: 78, b: 64)
    nonisolated(unsafe) private static let sprocketLip = superellipse(cx: 120, cy: 140, a: 78, b: 64)

    private static func superellipse(cx: CGFloat, cy: CGFloat, a: CGFloat, b: CGFloat, n: Double = 4.6) -> Path {
        var path = Path()
        for i in 0..<120 {
            let t = 2 * Double.pi * Double(i) / 120
            let c = cos(t), s = sin(t)
            let point = CGPoint(x: cx + a * CGFloat(copysign(pow(abs(c), 2 / n), c)), y: cy + b * CGFloat(copysign(pow(abs(s), 2 / n), s)))
            i == 0 ? path.move(to: point) : path.addLine(to: point)
        }
        path.closeSubpath()
        return path
    }

    private func drawSprocket(_ pose: Pose, in ctx: inout GraphicsContext) {
        let sh = style.primary
        let lip = sh.dark(0.22)
        ctx.fill(box(80, 190 - pose.leftFoot / k, 28, 14, 7), with: .color(lip.color))
        ctx.fill(box(132, 190 - pose.rightFoot / k, 28, 14, 7), with: .color(lip.color))
        let base = CGPoint(x: 140, y: 76)
        let end = tip(from: base, length: 36, pose)
        var stalk = Path()
        stalk.move(to: base)
        stalk.addLine(to: end)
        ctx.stroke(stalk, with: .color(style.lit ? sh.dark(0.14).color : sh.light(0.22).color), style: StrokeStyle(lineWidth: 7, lineCap: .round))
        let reach: CGFloat = 1 + 6.0 / 36
        ball(base.x + (end.x - base.x) * reach, base.y + (end.y - base.y) * reach, 10, style.accent, dim: mood == .sleepy, in: &ctx)

        let body = Self.sprocketBody
        ctx.fill(Self.sprocketLip, with: .color(lip.color))
        ctx.fill(body, with: plastic(sh, 70, 198))
        if detailed { ctx.fill(body, with: glow(sh, 82, 84, 76)) }
        if detailed {
            var crown = Path()
            crown.move(to: CGPoint(x: 60, y: 100))
            crown.addCurve(to: CGPoint(x: 118, y: 71), control1: CGPoint(x: 66, y: 82), control2: CGPoint(x: 84, y: 72))
            crown.addCurve(to: CGPoint(x: 68, y: 104), control1: CGPoint(x: 92, y: 76), control2: CGPoint(x: 74, y: 86))
            crown.closeSubpath()
            ctx.fill(crown, with: vertical([(.white, style.lit ? 0.7 : 0.22, 0), (.white, 0, 1)], 71, 104))
        }
        ctx.fill(oval(140, 76, 7, 3), with: .color(sh.dark(0.2).color))
        edge(body, sh, in: &ctx)
        mark(sh, 114, 176, in: &ctx)
        if detailed {
            for (x, y) in [(62.0, 100.0), (178.0, 100.0), (62.0, 168.0), (178.0, 168.0)] as [(CGFloat, CGFloat)] {
                ctx.fill(oval(x, y + 0.8, 5.4, 5.4), with: .color(sh.dark(0.2).color(0.5)))
                ctx.fill(oval(x, y, 4.4, 4.4), with: .radialGradient(Gradient(colors: [.white, Color(white: 0.8), Color(white: 0.57)]),
                                                                     center: CGPoint(x: x - 1.4, y: y - 1.6), startRadius: 0, endRadius: 5.4))
                var slot = Path()
                slot.move(to: CGPoint(x: x - 2.4, y: y + 1.6))
                slot.addLine(to: CGPoint(x: x + 2.4, y: y - 1.6))
                ctx.stroke(slot, with: .color(Color(white: 0.5)), lineWidth: 1.3)
            }
        }
        ctx.fill(box(69, 99, 102, 70, 29), with: vertical([(sh.dark(0.24), 1, 0), (sh.light(0.35), 1, 1)], 99, 169))
        let plate = box(72, 102, 96, 64, 26)
        ctx.fill(plate, with: glass(102, 166))
        var screen = ctx
        screen.clip(to: plate)
        faces { face, opacity in
            ledEyes(face, at: CGPoint(x: 120, y: 132), dx: 24, ew: 12, eh: 26, opacity: opacity, in: &screen)
            if face != .sleepy {
                var cheeks = screen
                cheeks.opacity = opacity * 0.45
                cheeks.fill(box(82, 150, 10, 3.4, 1.7), with: .color(style.led.color))
                cheeks.fill(box(148, 150, 10, 3.4, 1.7), with: .color(style.led.color))
            }
        }
        shine(72, 102, 96, 64, in: &screen)
        if mood == .charging { bolt(at: CGPoint(x: 120, y: 182), in: &ctx) }
    }

    // MARK: Bleep

    nonisolated(unsafe) private static let bleepBody: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 80, y: 198))
        p.addCurve(to: CGPoint(x: 88, y: 206), control1: CGPoint(x: 80, y: 203), control2: CGPoint(x: 83, y: 206))
        p.addLine(to: CGPoint(x: 152, y: 206))
        p.addCurve(to: CGPoint(x: 160, y: 198), control1: CGPoint(x: 157, y: 206), control2: CGPoint(x: 160, y: 203))
        p.addLine(to: CGPoint(x: 160, y: 174))
        p.addCurve(to: CGPoint(x: 120, y: 134), control1: CGPoint(x: 160, y: 150), control2: CGPoint(x: 142, y: 134))
        p.addCurve(to: CGPoint(x: 80, y: 174), control1: CGPoint(x: 98, y: 134), control2: CGPoint(x: 80, y: 150))
        p.closeSubpath()
        return p
    }()

    nonisolated(unsafe) private static let heart: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 120, y: 186))
        p.addCurve(to: CGPoint(x: 108, y: 171), control1: CGPoint(x: 112, y: 180), control2: CGPoint(x: 108, y: 176))
        p.addCurve(to: CGPoint(x: 114, y: 165), control1: CGPoint(x: 108, y: 167), control2: CGPoint(x: 111, y: 165))
        p.addCurve(to: CGPoint(x: 120, y: 169), control1: CGPoint(x: 117, y: 165), control2: CGPoint(x: 119, y: 167))
        p.addCurve(to: CGPoint(x: 126, y: 165), control1: CGPoint(x: 121, y: 167), control2: CGPoint(x: 123, y: 165))
        p.addCurve(to: CGPoint(x: 132, y: 171), control1: CGPoint(x: 129, y: 165), control2: CGPoint(x: 132, y: 167))
        p.addCurve(to: CGPoint(x: 120, y: 186), control1: CGPoint(x: 132, y: 176), control2: CGPoint(x: 128, y: 180))
        p.closeSubpath()
        return p
    }()

    private func drawBleep(_ pose: Pose, in ctx: inout GraphicsContext) {
        let hd = style.primary, bd = style.secondary, led = style.led
        arm(CGPoint(x: 82, y: 170), side: -1, angle: pose.left, bd, in: &ctx)
        arm(CGPoint(x: 158, y: 170), side: 1, angle: pose.right, bd, in: &ctx)
        var lip = ctx
        lip.translateBy(x: 0, y: 4)
        lip.fill(Self.bleepBody, with: .color(bd.dark(0.22).color))
        ctx.fill(Self.bleepBody, with: plastic(bd, 134, 206))
        if detailed { ctx.fill(Self.bleepBody, with: glow(bd, 100, 150, 50)) }
        ctx.fill(oval(120, 141, 38, 6), with: .radialGradient(Gradient(colors: [hd.dark(0.4).color(0.35), hd.dark(0.4).color(0)]),
                                                              center: CGPoint(x: 120, y: 141), startRadius: 0, endRadius: 38))
        mark(bd, 141, 190, in: &ctx)
        if mood == .charging {
            bolt(at: CGPoint(x: 120, y: 176), in: &ctx)
        } else {
            // The heart beats twice a second and a bit, like a real one.
            let hc = led.luma < 0.88 ? led : (hd.luma > 0.25 && hd.luma < 0.8 ? hd : PetRGB(0xFF8FC0))
            let phase = t.truncatingRemainder(dividingBy: 1.2)
            func bump(_ c: Double, _ w: Double) -> Double { max(0, 1 - abs(phase - c) / w) }
            let beat = mood == .sleepy ? 1 : CGFloat(1 + 0.22 * bump(0.12, 0.12) + 0.14 * bump(0.36, 0.1))
            var heart = ctx
            heart.translateBy(x: 120, y: 175)
            heart.scaleBy(x: beat, y: beat)
            heart.translateBy(x: -120, y: -175)
            if mood != .sleepy, detailed {
                heart.fill(oval(120, 175, 16, 16), with: .radialGradient(Gradient(colors: [hc.color(0.45), hc.color(0)]),
                                                                         center: CGPoint(x: 120, y: 175), startRadius: 0, endRadius: 16))
            }
            heart.opacity = mood == .sleepy ? 0.55 : 1
            heart.fill(Self.heart, with: vertical([(hc.light(0.45), 1, 0), (hc, 1, 1)], 165, 186))
        }
        let base = CGPoint(x: 150, y: 60)
        let end = tip(from: base, length: 37, pose)
        var stalk = Path()
        stalk.move(to: base)
        stalk.addLine(to: end)
        ctx.stroke(stalk, with: .color(hd.light(0.2).color), style: StrokeStyle(lineWidth: 6, lineCap: .round))
        ball(end.x, end.y, 9, led, dim: mood == .sleepy, in: &ctx)
        let knobGlow = mood == .sleepy ? 0.4 : 0.675 + 0.325 * cos(t * 2 * .pi / 1.2)
        for x: CGFloat in [34, 192] {
            ctx.fill(box(x, 84, 14, 30, 7), with: vertical([(hd.light(0.2), 1, 0), (hd.dark(0.3), 1, 1)], 84, 114))
            ctx.fill(oval(x + 7, 99, 2.4, 2.4), with: .color(led.color(knobGlow)))
        }
        ctx.fill(box(44, 62, 152, 88, 44), with: .color(hd.dark(0.4).color))
        let head = box(44, 56, 152, 88, 44)
        ctx.fill(head, with: vertical([(hd.light(0.22), 1, 0), (hd, 1, 0.6), (hd.dark(0.25), 1, 1)], 56, 144))
        if detailed {
            ctx.fill(head, with: .radialGradient(Gradient(colors: [.white.opacity(hd.luma < 0.5 ? 0.22 : 0.6), .white.opacity(0)]),
                                                 center: CGPoint(x: 78, y: 66), startRadius: 0, endRadius: 70))
        }
        var rim = Path()
        rim.move(to: CGPoint(x: 66, y: 60))
        rim.addLine(to: CGPoint(x: 174, y: 60))
        ctx.stroke(rim, with: .color(.white.opacity(hd.luma < 0.5 ? 0.3 : 0.8)), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        edge(head, hd, in: &ctx)
        if detailed {
            var seam = Path()
            seam.move(to: CGPoint(x: 60, y: 136))
            seam.addQuadCurve(to: CGPoint(x: 180, y: 136), control: CGPoint(x: 120, y: 143))
            ctx.stroke(seam, with: .color(hd.dark(0.3).color(0.55)), lineWidth: 1.2)
        }
        ctx.fill(box(56, 66, 128, 68, 34), with: .color(hd.dark(0.4).color))
        let glassFace = box(60, 70, 120, 60, 30)
        ctx.fill(glassFace, with: glass(70, 130))
        var screen = ctx
        screen.clip(to: glassFace)
        faces { face, opacity in
            ledEyes(face, at: CGPoint(x: 120, y: 100), dx: 26, ew: 12, eh: 24, opacity: opacity, in: &screen)
        }
        shine(60, 70, 120, 60, in: &screen)
    }

    // MARK: Dot Matrix

    /// Lit dots per mood on an 11 by 7 grid, as column * 10 + row.
    private static let glyphs: [PetMood: [Int]] = {
        func cells(_ pairs: [(Int, Int)]) -> [Int] { pairs.map { $0.0 * 10 + $0.1 } }
        let idleEyes = [2, 3, 7, 8].flatMap { c in (1...3).map { (c, $0) } }
        let smile = [(3, 4), (4, 5), (5, 5), (6, 5), (7, 4)]
        let happy = [(1, 3), (2, 2), (3, 2), (4, 3), (6, 3), (7, 2), (8, 2), (9, 3), (3, 5), (4, 6), (5, 6), (6, 6), (7, 5)]
        return [
            .idle: cells(idleEyes + smile),
            .happy: cells(happy), .dancing: cells(happy), .tossing: cells(happy),
            .carrying: cells(idleEyes + [(4, 5), (5, 5), (6, 5)]),
            .sleepy: cells([1, 2, 3, 4, 6, 7, 8, 9].map { ($0, 3) } + [(5, 5)]),
            .alert: cells([1, 2, 3, 7, 8, 9].flatMap { c in (1...3).map { (c, $0) } } + [(5, 4), (4, 5), (6, 5), (5, 6)]),
            .dizzy: cells([(1, 1), (3, 1), (2, 2), (1, 3), (3, 3), (7, 1), (9, 1), (8, 2), (7, 3), (9, 3),
                           (3, 5), (4, 4), (5, 5), (6, 4), (7, 5)]),
            .listening: cells(idleEyes + [(5, 5)]),
            .working: cells([2, 3, 7, 8].flatMap { c in [(c, 2), (c, 3)] } + [(4, 5), (5, 5), (6, 5)]),
            .annoyed: cells([1, 2, 3, 7, 8, 9].map { ($0, 2) } + [(2, 3), (3, 3), (7, 3), (8, 3), (4, 5), (5, 5), (6, 5)]),
            .typing: cells([2, 3, 7, 8].flatMap { c in (2...4).map { (c, $0) } } + [(4, 6), (5, 6), (6, 6)]),
            .snap: cells([(1, 1), (2, 2), (1, 3), (9, 1), (8, 2), (9, 3), (4, 5), (5, 5), (6, 5), (5, 6)]),
            .charging: cells([(6, 0), (5, 1), (4, 2), (5, 2), (6, 2), (7, 2), (6, 3), (5, 4), (4, 5)]),
        ]
    }()

    private func dotFace(_ mood: PetMood, opacity: Double, in context: inout GraphicsContext) {
        var ctx = context
        ctx.opacity = opacity
        var lit = Set(Self.glyphs[mood] ?? Self.glyphs[.idle]!)
        let blinks: Bool = switch mood {
        case .idle, .listening, .carrying, .working, .typing, .alert: true
        default: false
        }
        // The eyes are the upper rows; the mouth below never moves with them.
        let lowestEyeRow = mood == .typing ? 4 : 3
        let isEye = { (cell: Int) in cell % 10 <= lowestEyeRow }
        if blinks, blink > 0.5 {
            // Eyes shut: each eye becomes one row of dots.
            let eyes = lit.filter(isEye)
            lit.subtract(eyes)
            for c in Set(eyes.map { $0 / 10 }) { lit.insert(c * 10 + lowestEyeRow) }
        }
        // The eyes shift a whole dot towards the pointer.
        let g = gaze(mood)
        let sx = Int(max(-1, min(1, (g.x / k / 9.4).rounded()))), sy = Int(max(-1, min(1, (g.y / k / 9.4).rounded())))
        if mood != .charging, sx != 0 || sy != 0 {
            lit = Set(lit.map { cell in
                guard isEye(cell) else { return cell }
                return max(0, min(10, cell / 10 + sx)) * 10 + max(0, min(lowestEyeRow, cell % 10 + sy))
            })
        }
        if mood == .listening, level > 0.35 { lit.formUnion([45, 65, 54, 56]) }
        let on = style.led.light(0.35)
        var dots = Path(), off = Path()
        for c in 0..<11 {
            for r in 0..<7 {
                let rect = CGRect(x: 73 + CGFloat(c) * 9.4 - 2.8, y: 84.8 + CGFloat(r) * 9.4 - 2.8, width: 5.6, height: 5.6)
                if lit.contains(c * 10 + r) { dots.addEllipse(in: rect) } else if detailed { off.addEllipse(in: rect) }
            }
        }
        if detailed {
            ctx.fill(off, with: .color(Color(red: 0.14, green: 0.145, blue: 0.165)))
            // The glow flickers a little, the way a cheap display does.
            let flicker = t.truncatingRemainder(dividingBy: 2.2) < 1.1 ? 1.0 : 0.7
            for cell in lit {
                let x = 73 + CGFloat(cell / 10) * 9.4, y = 84.8 + CGFloat(cell % 10) * 9.4
                ctx.fill(oval(x, y, 6.5, 6.5), with: .radialGradient(Gradient(colors: [style.led.color(0.4 * flicker), style.led.color(0)]),
                                                                     center: CGPoint(x: x, y: y), startRadius: 0, endRadius: 6.5))
            }
        }
        ctx.fill(dots, with: .color(on.color))
    }

    private func drawDotMatrix(_ pose: Pose, in ctx: inout GraphicsContext) {
        let sh = style.primary
        let lip = sh.dark(0.22)
        arm(CGPoint(x: 90, y: 176), side: -1, angle: pose.left, sh, in: &ctx)
        arm(CGPoint(x: 150, y: 176), side: 1, angle: pose.right, sh, in: &ctx)
        ctx.fill(box(88, 176, 64, 32, 12), with: .color(lip.color))
        ctx.fill(box(88, 170, 64, 32, 12), with: plastic(sh, 170, 202))
        if detailed {
            for i in 0..<3 { ctx.fill(oval(104 + CGFloat(i) * 9, 186, 2.2, 2.2), with: .color(sh.dark(0.14).color)) }
        }
        mark(sh, 133, 181, in: &ctx)
        let ear = vertical([(sh.light(0.4), 1, 0), (sh.dark(0.16), 1, 1)], 100, 130)
        ctx.fill(box(36, 100, 14, 30, 7), with: ear)
        ctx.fill(box(190, 100, 14, 30, 7), with: ear)
        ctx.fill(box(48, 62, 144, 118, 46), with: .color(lip.color))
        let head = box(48, 56, 144, 118, 46)
        ctx.fill(head, with: plastic(sh, 56, 174))
        if detailed { ctx.fill(head, with: glow(sh, 80, 76, 80)) }
        var rim = Path()
        rim.move(to: CGPoint(x: 78, y: 59))
        rim.addLine(to: CGPoint(x: 162, y: 59))
        ctx.stroke(rim, with: .color(.white.opacity(style.lit ? 0.95 : 0.4)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        edge(head, sh, in: &ctx)
        if detailed {
            var seam = Path()
            seam.move(to: CGPoint(x: 70, y: 167))
            seam.addQuadCurve(to: CGPoint(x: 170, y: 167), control: CGPoint(x: 120, y: 172))
            ctx.stroke(seam, with: .color(sh.dark(0.16).color(0.6)), lineWidth: 1.2)
        }
        ctx.fill(box(58, 66, 124, 94, 34), with: vertical([(sh.dark(0.2), 1, 0), (sh.light(0.4), 1, 1)], 66, 160))
        let glassFace = box(62, 70, 116, 86, 30)
        ctx.fill(glassFace, with: glass(70, 156))
        var screen = ctx
        screen.clip(to: glassFace)
        faces { face, opacity in dotFace(face, opacity: opacity, in: &screen) }
        shine(62, 70, 116, 86, in: &screen)
        // The record light blinks while awake.
        let on = mood != .sleepy && t.truncatingRemainder(dividingBy: 1.4) < 0.84
        if on {
            ctx.fill(oval(168, 63, 9, 9), with: .radialGradient(Gradient(colors: [style.accent.color(0.5), style.accent.color(0)]),
                                                                center: CGPoint(x: 168, y: 63), startRadius: 0, endRadius: 9))
        }
        ball(168, 63, 3.8, style.accent, dim: !on, in: &ctx)
    }

    /// A lightning bolt while charging, in the friend's accent.
    private func bolt(at c: CGPoint, in ctx: inout GraphicsContext) {
        let points: [CGPoint] = [(3, -10), (-6, 2), (0, 2), (-3, 12), (7, -1), (1, -1), (4, -10)].map { CGPoint(x: c.x + $0.0, y: c.y + $0.1) }
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        let flicker = 0.75 + 0.25 * abs(sin(t * 10))
        ctx.fill(oval(c.x, c.y, 15, 15), with: .radialGradient(Gradient(colors: [style.accent.color(0.4 * flicker), style.accent.color(0)]),
                                                               center: c, startRadius: 0, endRadius: 15))
        ctx.fill(path, with: .color(style.accent.light(0.2).color(flicker)))
    }

    // MARK: Face timing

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
    private func gaze(_ mood: PetMood) -> CGPoint {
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


    /// Where a toss is, 0 to 1, over each second it lasts.
    private var toss: Double { t.truncatingRemainder(dividingBy: 1) }

    /// What pet carries: a little page held to its belly in both hands,
    /// or, tossed, flying up and away as it spins and fades.
    private func drawParcel(_ mood: PetMood, in context: inout GraphicsContext) {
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
            page.stroke(hand, with: .color(.black.opacity(!style.lit ? 0.4 : 0.14)), lineWidth: s * 0.018)
            page.fill(hand, with: .color(style.secondary.color))
        }
    }


    private func drawSleep(in context: inout GraphicsContext) {
        let s = size
        let rise = CGFloat((t * 0.5).truncatingRemainder(dividingBy: 1))
        let text = Text("z").font(.system(size: s * 0.3, weight: .bold, design: .rounded))
            .foregroundColor(Color(white: 0.55).opacity(Double(1 - rise)))
        context.draw(text, at: CGPoint(x: -s * 0.55, y: -s * 0.55 - rise * s * 0.3))
    }

}

/// Where the pet is on screen, so its eyes can find the pointer. Read straight
/// from the hosting view each frame and eased, so the eyes glide after the
/// pointer instead of jumping; nothing is stored in SwiftUI state.
final class PetAnchor {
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

struct PetAnchorReader: NSViewRepresentable {
    let anchor: PetAnchor
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) { anchor.view = nsView }
}

// MARK: - A loop the window server plays

struct PetLoopKey: Equatable {
    var size: CGFloat
    var mood: PetMood
    var look: CGPoint
    var near: CGFloat
    /// The friend and colourway, as stored.
    var style: String
}

/// The pet, calm and with the pointer at rest, as a few seconds of frames drawn
/// once and then played forward and back by the window server: between
/// frames nothing runs in the app at all. A livelier mood or a moving pointer
/// hands the pet back to live drawing.
struct PetLoop: NSViewRepresentable {
    let key: PetLoopKey
    let style: PetStyle

    func makeNSView(context: Context) -> PetLoopView { PetLoopView() }

    func updateNSView(_ view: PetLoopView, context: Context) { view.play(key, style: style) }
}

final class PetLoopView: NSView {
    /// Forward then back, so the loop has no seam to jump at.
    private static let seconds: TimeInterval = 3

    /// Loops already drawn, newest last: the pet goes back and forth between a
    /// few moods (idle, typing, working), and each comes back without being
    /// drawn again. A small pet's loop is about half a megabyte.
    @MainActor private static var drawn: [(key: PetLoopKey, scale: CGFloat, frames: [CGImage])] = []

    private let sprite = CALayer()
    private var playing: (key: PetLoopKey, scale: CGFloat)?
    private var drawing: Task<Void, Never>?
    private var style: PetStyle?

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

    func play(_ key: PetLoopKey, style: PetStyle) {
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
        // pet fewer than a small one, each frame being that much larger.
        let framesPerSecond: Double = key.size < 30 ? (key.mood.isLively ? 12 : 8) : (key.mood.isLively ? 8 : 6)
        let count = Int(Self.seconds * framesPerSecond)
        // The first frame at once, so the pet never blinks out; the rest a few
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

    @MainActor private static func image(_ key: PetLoopKey, style: PetStyle, scale: CGFloat,
                                         t: TimeInterval) -> CGImage? {
        let renderer = ImageRenderer(content: Canvas { context, canvas in
            PetDrawing(size: key.size, mood: key.mood, t: t, look: key.look, near: key.near, style: style)
                .draw(in: &context, canvas: canvas)
        }
        .frame(width: key.size * 2, height: key.size * 2.1))
        renderer.scale = scale
        return renderer.cgImage
    }
}

/// The pet for the app icon: the chosen friend, happy, eyes front.
struct PetIconFace: View {
    let tile: CGFloat
    let style: PetStyle

    var body: some View {
        Canvas { context, canvas in
            PetDrawing(size: tile * 0.5, mood: .happy, t: 2.001, style: style)
                .draw(in: &context, canvas: canvas)
        }
        .frame(width: tile, height: tile)
    }
}
