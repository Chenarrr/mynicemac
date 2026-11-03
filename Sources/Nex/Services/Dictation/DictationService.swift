import AppKit
import AVFoundation
import Carbon.HIToolbox
import Speech

/// Hold right ⌃ anywhere, speak, let go: the words are typed where the
/// cursor is. Two quick taps keep it listening hands-free until the next
/// tap; Esc throws it away. Recognition runs on this Mac whenever the
/// language allows it, and the clipboard gets back what it held.
@MainActor
final class DictationService: ObservableObject {
    static let shared = DictationService()

    enum Phase: Equatable { case idle, listening, finishing }

    @Published private(set) var phase = Phase.idle
    @Published private(set) var text = ""
    @Published private(set) var level: Double = 0
    @Published private(set) var handsFree = false
    @Published private(set) var problem: String?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var pill: DictationPill?

    // Key state, read and written on the tap's thread through the main queue.
    private var keyDownAt: Date?
    private var otherKeyWhileHeld = false
    private var lastTapAt = Date.distantPast
    private var armWork: DispatchWorkItem?

    private init() {}

    var isEnabled: Bool {
        AppFeature.dictation.isAvailable && UserDefaults.standard.bool(forKey: DefaultsKey.dictationEnabled)
    }

    func syncWithPreferences() {
        let wanted = isEnabled && AXIsProcessTrusted()
        if wanted, tap == nil { startTap() }
        if !wanted, tap != nil { stopTap() }
        if !wanted, phase != .idle { cancel() }
    }

    // MARK: - Key

    private func startTap() {
        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue) | CGEventMask(1 << CGEventType.keyDown.rawValue)
        guard let tap = NexEventTap.create(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, _ in
                // Esc while listening is ours; everything else passes.
                if type == .keyDown, event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_Escape),
                   DictationService.listeningFlag.value {
                    DispatchQueue.main.async { MainActor.assumeIsolated { DictationService.shared.cancel() } }
                    return nil
                }
                let code = event.getIntegerValueField(.keyboardEventKeycode)
                let control = event.flags.contains(.maskControl)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { DictationService.shared.key(type: type, code: code, controlDown: control) }
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: nil) else { return }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)!
        self.tap = tap
        self.source = source
        PointerTapRunLoop.add(source)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func stopTap() {
        guard let tap, let source else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        PointerTapRunLoop.remove(source, invalidating: tap)
        self.tap = nil
        self.source = nil
    }

    /// Whether Esc should be taken, readable from the tap's thread.
    nonisolated static let listeningFlag = AtomicFlag()

    private func key(type: CGEventType, code: Int64, controlDown: Bool) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .keyDown:
            // ⌃ with another key is a shortcut, not dictation.
            if keyDownAt != nil { otherKeyWhileHeld = true; armWork?.cancel() }
        case .flagsChanged where code == Int64(kVK_RightControl):
            controlDown ? rightControlDown() : rightControlUp()
        default:
            break
        }
    }

    private func rightControlDown() {
        keyDownAt = Date()
        otherKeyWhileHeld = false
        if handsFree {
            // The tap that ends hands-free listening.
            finish()
            return
        }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.keyDownAt != nil, !self.otherKeyWhileHeld, self.phase == .idle else { return }
                self.begin()
            }
        }
        armWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: work)
    }

    private func rightControlUp() {
        defer { keyDownAt = nil }
        armWork?.cancel()
        guard let downAt = keyDownAt, !otherKeyWhileHeld else { return }
        let short = Date().timeIntervalSince(downAt) < 0.22
        if short {
            // Two quick taps: listen until the next tap.
            if Date().timeIntervalSince(lastTapAt) < 0.4, phase == .idle {
                handsFree = true
                begin()
            }
            lastTapAt = Date()
            return
        }
        if phase == .listening, !handsFree { finish() }
    }

    // MARK: - Listening

    private func begin() {
        guard phase == .idle else { return }
        Task { @MainActor in
            guard await Self.authorized() else {
                problem = "Allow Microphone and Speech Recognition for Nex in System Settings › Privacy & Security."
                handsFree = false
                return
            }
            startListening()
        }
    }

    private static func authorized() async -> Bool {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await AVCaptureDevice.requestAccess(for: .audio)
    }

    private func startListening() {
        let language = UserDefaults.standard.string(forKey: DefaultsKey.dictationLanguage) ?? ""
        let locale = language.isEmpty ? Locale.current : Locale(identifier: language)
        guard let recognizer = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer(), recognizer.isAvailable else {
            problem = "Speech recognition is not available for this language right now."
            handsFree = false
            return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
        self.request = request

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
            let level = Self.level(of: buffer)
            DispatchQueue.main.async { MainActor.assumeIsolated { DictationService.shared.level = level } }
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            problem = "The microphone could not start: \(error.localizedDescription)"
            input.removeTap(onBus: 0)
            handsFree = false
            return
        }
        text = ""
        problem = nil
        phase = .listening
        Self.listeningFlag.value = true
        NexHaptic.tap()
        PetBrain.shared.react(.listening, for: 600)
        showPill()
        task = recognizer.recognitionTask(with: request) { result, error in
            let words = result?.bestTranscription.formattedString
            let done = result?.isFinal == true || error != nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    let service = DictationService.shared
                    if let words { service.text = words }
                    if done, service.phase == .finishing { service.deliver() }
                }
            }
        }
    }

    /// Stops listening and types what was heard, once the last words are in.
    func finish() {
        guard phase == .listening else { return }
        phase = .finishing
        handsFree = false
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        // The final result normally lands within a moment; never wait long.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            MainActor.assumeIsolated { if self?.phase == .finishing { self?.deliver() } }
        }
    }

    func cancel() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        task?.cancel()
        reset()
    }

    private func deliver() {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        task?.cancel()
        reset()
        guard !words.isEmpty else { return }
        UserDefaults.standard.set(words, forKey: DefaultsKey.dictationLast)
        Self.type(words)
        DictationStats.record(words: words)
        PetBrain.shared.react(.happy, for: 1)
    }

    private func reset() {
        task = nil
        request = nil
        phase = .idle
        handsFree = false
        level = 0
        Self.listeningFlag.value = false
        PetBrain.shared.react(.idle, for: 0)
        hidePill()
    }

    /// Puts the words where the cursor is through the pasteboard, then
    /// gives the pasteboard back what it held. The words are marked as
    /// passing through, so clipboard histories leave them out.
    static func type(_ words: String) {
        let pasteboard = NSPasteboard.general
        let saved = pasteboard.pasteboardItems?.map { item -> NSPasteboardItem in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        } ?? []
        pasteboard.clearContents()
        pasteboard.setString(words, forType: .string)
        pasteboard.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
        let source = CGEventSource(stateID: .combinedSessionState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard !saved.isEmpty else { return }
            pasteboard.clearContents()
            pasteboard.writeObjects(saved)
        }
    }

    /// Pastes the last dictation again.
    func pasteLast() {
        guard let words = UserDefaults.standard.string(forKey: DefaultsKey.dictationLast), !words.isEmpty else { return }
        Self.type(words)
    }

    nonisolated private static func level(of buffer: AVAudioPCMBuffer) -> Double {
        guard let data = buffer.floatChannelData?[0] else { return 0 }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<count { sum += data[i] * data[i] }
        let rms = sqrt(sum / Float(count))
        // About -50 dB is silence, -10 dB a loud voice.
        let db = 20 * log10(max(rms, 0.000_01))
        return Double(min(1, max(0, (db + 50) / 40)))
    }

    // MARK: - Pill

    private func showPill() {
        if pill == nil { pill = DictationPill() }
        pill?.show()
    }

    private func hidePill() {
        pill?.hide()
    }
}

/// A Bool shared with the event tap's thread.
final class AtomicFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = false
    var value: Bool {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }
}

/// Words dictated, counted on this Mac only: per day, for the settings.
enum DictationStats {
    static func record(words: String) {
        let count = words.split(whereSeparator: \.isWhitespace).count
        let defaults = UserDefaults.standard
        defaults.set(defaults.integer(forKey: DefaultsKey.dictationWords) + count, forKey: DefaultsKey.dictationWords)
        let today = Date().formatted(.iso8601.year().month().day())
        if defaults.string(forKey: DefaultsKey.dictationDay) != today {
            defaults.set(today, forKey: DefaultsKey.dictationDay)
            defaults.set(0, forKey: DefaultsKey.dictationWordsToday)
        }
        defaults.set(defaults.integer(forKey: DefaultsKey.dictationWordsToday) + count, forKey: DefaultsKey.dictationWordsToday)
    }
}
