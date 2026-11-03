import AppKit
import Combine
import SwiftUI

/// What the pet feels right now, shared by every pet on screen. A reaction
/// (a hop for a finished focus session, a frown at a Claude limit) wins for
/// a few seconds; otherwise the mood follows what the Mac is doing.
@MainActor
final class PetBrain: ObservableObject {
    static let shared = PetBrain()

    @Published private(set) var mood: PetMood = .idle
    /// The pointer has rested for a moment: a calm pet draws less often.
    @Published private(set) var pointerStill = false

    private var reaction: (mood: PetMood, until: Date)?
    private var pokes: [Date] = []
    private var timer: Timer?
    private var clients = 0
    private var screenshots: NSMetadataQuery?
    private var screenshotObserver: NSObjectProtocol?
    private var shelfWatch: AnyCancellable?
    private var shelfCount = 0

    /// Installed at all. Where the pet shows (the notch, the desktop) is up to
    /// each place's own switch.
    var isEnabled: Bool { AppFeature.pet.isAvailable }

    /// A pet came on screen; the mood is worked out only while one is.
    func appeared() {
        clients += 1
        guard timer == nil else { return }
        // Often enough that typing shows within a moment of the first key,
        // and the eyes wake up soon after the pointer moves.
        let timer = Timer(timeInterval: 0.25, repeats: true) { _ in
            MainActor.assumeIsolated { PetBrain.shared.update() }
        }
        timer.tolerance = 0.1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        watchScreenshots(true)
        watchShelf(true)
        update()
    }

    func disappeared() {
        clients = max(0, clients - 1)
        guard clients == 0 else { return }
        timer?.invalidate()
        timer = nil
        watchScreenshots(false)
        watchShelf(false)
    }

    enum Event { case screenshot, copy, shelfIn, shelfOut }

    /// Something the person just did. Only while a pet is on screen, so a
    /// screenshot taken with the notch shut makes no sound.
    func noticed(_ event: Event) {
        guard clients > 0 else { return }
        switch event {
        case .screenshot:
            guard Self.wants(DefaultsKey.petReactScreenshots) else { return }
            react(.snap, for: 1.6, sound: .snap)
        case .copy:
            // A screenshot also copies; its pose wins over carrying.
            guard Self.wants(DefaultsKey.petReactCopy), reaction == nil || reaction!.until < Date() else { return }
            react(.carrying, for: 1.2)
        case .shelfIn:
            guard Self.wants(DefaultsKey.petReactCopy) else { return }
            react(.carrying, for: 1.6, sound: .happy)
        case .shelfOut:
            guard Self.wants(DefaultsKey.petReactCopy) else { return }
            react(.tossing, for: 1, sound: .poke)
        }
    }

    /// The pet carries what lands on the shelf and tosses what leaves it.
    private func watchShelf(_ on: Bool) {
        guard on, AppFeature.shelf.isAvailable else { shelfWatch = nil; return }
        shelfCount = ShelfService.shared.items.count
        shelfWatch = ShelfService.shared.$items.map(\.count).removeDuplicates().dropFirst()
            .receive(on: RunLoop.main)
            .sink { count in
                MainActor.assumeIsolated {
                    let brain = PetBrain.shared
                    brain.noticed(count > brain.shelfCount ? .shelfIn : .shelfOut)
                    brain.shelfCount = count
                }
            }
    }

    /// Screenshots from anywhere: the system's own, Nex's, any app's. New
    /// ones only, from the moment a pet came on screen.
    private func watchScreenshots(_ on: Bool) {
        if on, screenshots == nil, Self.wants(DefaultsKey.petReactScreenshots) {
            let query = NSMetadataQuery()
            query.predicate = NSPredicate(format: "kMDItemIsScreenCapture == 1 AND kMDItemFSCreationDate >= %@", Date() as NSDate)
            query.searchScopes = [NSMetadataQueryUserHomeScope]
            screenshotObserver = NotificationCenter.default.addObserver(forName: .NSMetadataQueryDidUpdate, object: query,
                                                                        queue: .main) { note in
                guard (note.userInfo?[NSMetadataQueryUpdateAddedItemsKey] as? [Any])?.isEmpty == false else { return }
                MainActor.assumeIsolated { PetBrain.shared.noticed(.screenshot) }
            }
            query.start()
            screenshots = query
        } else if !on, let query = screenshots {
            query.stop()
            screenshotObserver.map(NotificationCenter.default.removeObserver)
            screenshotObserver = nil
            screenshots = nil
        }
    }

    private static func wants(_ key: String) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    /// A moment's reaction, if the person lets the pet react to moments.
    func reactToMoment(_ mood: PetMood, for seconds: TimeInterval, sound: PetSound? = nil) {
        guard Self.wants(DefaultsKey.petReactMoments) else { return }
        react(mood, for: seconds, sound: sound)
    }

    /// Shows a feeling for a moment, with its sound.
    func react(_ mood: PetMood, for seconds: TimeInterval = 2.5, sound: PetSound? = nil) {
        guard isEnabled else { return }
        reaction = (mood, Date().addingTimeInterval(seconds))
        if let sound { PetVoice.shared.play(sound) }
        update()
    }

    private var greetedAt = Date.distantPast

    /// A wave each time the pet comes into view; the hello sound only now and
    /// then, so opening the notch all day stays quiet.
    func greet() {
        let quiet = Date().timeIntervalSince(greetedAt) < 600
        if !quiet { greetedAt = Date() }
        react(.happy, for: 1.2, sound: quiet ? nil : .hello)
    }

    /// A click on the pet. One is a nudge; four in two seconds make it dizzy.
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
        let still = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .mouseMoved) > 1
        if still != pointerStill { pointerStill = still }
        let next: PetMood
        if let reaction, reaction.until > Date() {
            next = reaction.mood
        } else {
            reaction = nil
            next = baseMood
        }
        if next != mood { mood = next }
    }

    /// The mood when nothing just happened.
    /// Reads only what is installed: a feature someone removed is never
    /// brought to life just so the pet can ask it something.
    private var baseMood: PetMood {
        let notch = AppFeature.notch.isAvailable ? NotchService.shared : nil
        let agents = notch != nil && Self.wants(DefaultsKey.petReactAgents) ? AgentBridge.shared.sessions : []
        if agents.contains(where: { $0.state == .needsYou }) { return .alert }
        if AppFeature.screenRecorder.isAvailable, ScreenRecorderService.shared.isRecording { return .alert }
        if Self.wants(DefaultsKey.petReactTyping),
           CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) < 1.2 { return .typing }
        if agents.contains(where: { $0.state == .working }) { return .working }
        if let notch, Self.wants(DefaultsKey.petReactMusic), notch.isPlaying, notch.nowPlaying != nil { return .dancing }
        if let notch, Self.wants(DefaultsKey.petReactFocus), let ends = notch.focus.endsAt, ends > Date() { return .working }
        if Self.wants(DefaultsKey.petSleeps) {
            let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
            if idle > 300 { return .sleepy }
        }
        return .idle
    }
}
