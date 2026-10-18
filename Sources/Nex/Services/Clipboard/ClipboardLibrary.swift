import AppKit
import Carbon.HIToolbox
#if canImport(FoundationModels)
import FoundationModels
#endif
import Vision

/// Reads the text in a copied image with the system's own recognizer. All
/// on device; nothing leaves the Mac.
enum ClipboardTextRecognizer {
    private static let queue = DispatchQueue(label: "com.nex.clipboard-ocr", qos: .utility)

    static func recognize(_ data: Data, completion: @escaping (String?) -> Void) {
        queue.async {
            guard let image = NSImage(data: data)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                completion(nil)
                return
            }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            do {
                try VNImageRequestHandler(cgImage: image).perform([request])
            } catch {
                completion(nil)
                return
            }
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            completion(lines.isEmpty ? nil : lines.joined(separator: "\n"))
        }
    }
}

/// ⌃⌘1 to ⌃⌘9 paste the matching clip straight into the app in front,
/// without opening a window.
final class ClipboardQuickPasteHotkeys {
    static let shared = ClipboardQuickPasteHotkeys()

    private static let signature: OSType = 0x4E58_4350 // 'NXCP'
    private var refs: [EventHotKeyRef] = []
    private var handler: EventHandlerRef?

    private init() {}

    func syncWithPreferences() {
        let wanted = AppFeature.clipboardHistory.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.clipboardHistoryEnabled)
            && UserDefaults.standard.bool(forKey: DefaultsKey.clipboardQuickPasteKeys)
        wanted ? register() : unregister()
    }

    private func register() {
        guard refs.isEmpty else { return }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ -> OSStatus in
                var hotKeyID = EventHotKeyID()
                if let event {
                    GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                      nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
                }
                guard hotKeyID.signature == ClipboardQuickPasteHotkeys.signature else {
                    return OSStatus(eventNotHandledErr)
                }
                let id = Int(hotKeyID.id)
                DispatchQueue.main.async {
                    if id == 100 { ClipboardQuickPasteHotkeys.pasteNext() } else { ClipboardQuickPasteHotkeys.paste(at: id - 1) }
                }
                return noErr
            }, 1, &spec, nil, &handler)
        }
        // ⌃⌘↓ pastes the clips one after another, newest first.
        var nextRef: EventHotKeyRef?
        if RegisterEventHotKey(UInt32(kVK_DownArrow), UInt32(controlKey | cmdKey),
                               EventHotKeyID(signature: Self.signature, id: 100),
                               GetEventDispatcherTarget(), 0, &nextRef) == noErr, let nextRef {
            refs.append(nextRef)
        }
        let keys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5,
                    kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        for (offset, key) in keys.enumerated() {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.signature, id: UInt32(offset + 1))
            if RegisterEventHotKey(UInt32(key), UInt32(controlKey | cmdKey), id,
                                   GetEventDispatcherTarget(), 0, &ref) == noErr, let ref {
                refs.append(ref)
            }
        }
    }

    private func unregister() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs = []
    }

    private static var sequenceIndex = 0
    private static var sequenceTouched = Date.distantPast

    /// Each press pastes the next older clip; a pause of a few seconds
    /// starts over from the newest.
    private static func pasteNext() {
        if Date().timeIntervalSince(sequenceTouched) > 4 { sequenceIndex = 0 }
        sequenceTouched = Date()
        let recent = ClipboardHistoryService.shared.entries.filter { !$0.isPinned }
        guard recent.indices.contains(sequenceIndex) else {
            NSSound.beep()
            return
        }
        let entry = recent[sequenceIndex]
        sequenceIndex += 1
        ClipboardHistoryService.shared.ignoreNextChange(upTo: NSPasteboard.general.changeCount + 1)
        ClipboardHistoryService.shared.copy(entry) { copied in
            guard copied else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                ClipboardHistoryService.postPasteShortcut()
            }
        }
    }

    private static func paste(at index: Int) {
        let entries = ClipboardHistoryService.shared.entries
        guard entries.indices.contains(index) else {
            NSSound.beep()
            return
        }
        ClipboardHistoryService.shared.copy(entries[index]) { copied in
            guard copied else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                ClipboardHistoryService.postPasteShortcut()
            }
        }
    }
}


/// Puts every screenshot the system saves into the clipboard history,
/// next to the copies. Watches the screenshot
/// folder only; costs nothing until a file lands there.
final class ScreenshotHistoryWatcher {
    static let shared = ScreenshotHistoryWatcher()

    private var source: DispatchSourceFileSystemObject?
    private var seen = Set<String>()
    private let queue = DispatchQueue(label: "com.nex.screenshot-history", qos: .utility)

    private init() {}

    static var folder: URL {
        let custom = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")
        if let custom, !custom.isEmpty {
            return URL(fileURLWithPath: (custom as NSString).expandingTildeInPath, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    }

    func syncWithPreferences() {
        let wanted = AppFeature.clipboardHistory.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.clipboardHistoryEnabled)
            && UserDefaults.standard.bool(forKey: DefaultsKey.clipboardSaveScreenshots)
        if !wanted {
            source?.cancel()
            source = nil
            return
        }
        guard source == nil else { return }
        let folder = Self.folder
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        seen = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: queue)
        source.setEventHandler { [weak self] in self?.scan(folder) }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
    }

    /// macOS tags its own screenshots, whatever language names them; any
    /// other image saved to the folder is left alone.
    static func isScreenCapture(_ url: URL) -> Bool {
        let attribute = "com.apple.metadata:kMDItemIsScreenCapture"
        return url.withUnsafeFileSystemRepresentation { path in
            guard let path else { return false }
            return getxattr(path, attribute, nil, 0, 0, 0) > 0
        }
    }

    private func scan(_ folder: URL) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where !seen.contains(name) {
            seen.insert(name)
            let lower = name.lowercased()
            // The system names them "Screenshot …" (localized) and writes a
            // hidden temporary file first, which is skipped.
            guard !name.hasPrefix("."), lower.hasSuffix(".png") || lower.hasSuffix(".jpg") || lower.hasSuffix(".heic") else { continue }
            let url = folder.appendingPathComponent(name)
            let created = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
            guard Date().timeIntervalSince(created) < 30, Self.isScreenCapture(url) else { continue }
            // Let the system finish writing the file.
            queue.asyncAfter(deadline: .now() + 0.6) {
                DispatchQueue.main.async { ClipboardHistoryService.shared.importScreenshot(at: url) }
            }
        }
    }
}

/// Rewrites a clip with Apple's on-device model (macOS 26, Apple
/// Intelligence on). The result lands as a new clip, ready to paste; the
/// original stays. Nothing leaves the Mac.
enum ClipboardRewrite: String, CaseIterable, Identifiable {
    case fix, shorter, friendlier, formal, summarize, bullets

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fix: "Fix spelling and grammar"
        case .shorter: "Make it shorter"
        case .friendlier: "Make it friendlier"
        case .formal: "Make it more formal"
        case .summarize: "Summarize"
        case .bullets: "Turn into bullet points"
        }
    }

    var instruction: String {
        switch self {
        case .fix: "Fix the spelling and grammar of the text. Keep its meaning, tone and language."
        case .shorter: "Rewrite the text to be shorter and clearer. Keep its language."
        case .friendlier: "Rewrite the text in a warmer, friendlier tone. Keep its language."
        case .formal: "Rewrite the text in a more formal, professional tone. Keep its language."
        case .summarize: "Summarize the text in two or three sentences, in its language."
        case .bullets: "Turn the text into a short list of bullet points, in its language."
        }
    }

    static var isAvailable: Bool {
#if canImport(FoundationModels)
        if #available(macOS 26.0, *) { return ModelBridge.available }
#endif
        return false
    }

    @MainActor
    func run(on text: String) {
#if canImport(FoundationModels)
        guard #available(macOS 26.0, *) else { return }
        Task {
            do {
                let result = try await ModelBridge.respond(instruction: instruction, text: text)
                ClipboardHistoryService.shared.addRewrite(result)
                Notifier.post(title: title, body: "The new text is on the clipboard.")
            } catch {
                Notifier.post(title: "Could not rewrite", body: error.localizedDescription)
            }
        }
#endif
    }
}

#if canImport(FoundationModels)
@available(macOS 26.0, *)
private enum ModelBridge {
    static var available: Bool {
        if case .available = SystemLanguageModel.default.availability { return true }
        return false
    }

    static func respond(instruction: String, text: String) async throws -> String {
        let session = LanguageModelSession(instructions: instruction + " Reply with the result only, no preface.")
        return try await session.respond(to: text).content.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
#endif
