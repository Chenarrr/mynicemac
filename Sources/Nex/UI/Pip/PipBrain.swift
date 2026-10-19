import AppKit
import Combine
import SwiftUI

/// What Pip feels right now, shared by every Pip on screen. A reaction
/// (a hop for a finished focus session, a frown at a Claude limit) wins for
/// a few seconds; otherwise the mood follows what the Mac is doing.
@MainActor
final class PipBrain: ObservableObject {
    static let shared = PipBrain()

    @Published private(set) var mood: PipMood = .idle

    private var reaction: (mood: PipMood, until: Date)?
    private var pokes: [Date] = []
    private var timer: Timer?
    private var clients = 0

    var isEnabled: Bool { UserDefaults.standard.object(forKey: DefaultsKey.pipEnabled) as? Bool ?? true }

    /// A Pip came on screen; the mood is worked out only while one is.
    func appeared() {
        clients += 1
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { PipBrain.shared.update() }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        update()
    }

    func disappeared() {
        clients = max(0, clients - 1)
        guard clients == 0 else { return }
        timer?.invalidate()
        timer = nil
    }

    /// Shows a feeling for a moment, with its sound.
    func react(_ mood: PipMood, for seconds: TimeInterval = 2.5, sound: PipSound? = nil) {
        guard isEnabled else { return }
        reaction = (mood, Date().addingTimeInterval(seconds))
        if let sound { PipVoice.shared.play(sound) }
        update()
    }

    private var greetedAt = Date.distantPast

    /// A wave each time Pip comes into view; the hello sound only now and
    /// then, so opening the notch all day stays quiet.
    func greet() {
        let quiet = Date().timeIntervalSince(greetedAt) < 600
        if !quiet { greetedAt = Date() }
        react(.happy, for: 1.2, sound: quiet ? nil : .hello)
    }

    /// A click on Pip. One is a nudge; four in two seconds make it dizzy.
    func poke() {
        let now = Date()
        pokes = pokes.filter { now.timeIntervalSince($0) < 2 } + [now]
        NexHaptic.tap()
        if pokes.count >= 4 {
            pokes = []
            react(.dizzy, for: 2.5, sound: .dizzy)
        } else {
            react(.annoyed, for: 1.2, sound: .poke)
        }
    }

    private func update() {
        let next: PipMood
        if let reaction, reaction.until > Date() {
            next = reaction.mood
        } else {
            reaction = nil
            next = baseMood
        }
        if next != mood { mood = next }
    }

    /// The mood when nothing just happened.
    private var baseMood: PipMood {
        let notch = NotchService.shared
        let agents = AgentBridge.shared.sessions
        if agents.contains(where: { $0.state == .needsYou }) { return .alert }
        if ScreenRecorderService.shared.isRecording { return .alert }
        if agents.contains(where: { $0.state == .working }) { return .working }
        if notch.isPlaying, notch.nowPlaying != nil { return .dancing }
        if let ends = notch.focus.endsAt, ends > Date() { return .working }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        if idle > 300 { return .sleepy }
        return .idle
    }
}
