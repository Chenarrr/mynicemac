import AppKit
import Carbon.HIToolbox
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
                let index = Int(hotKeyID.id) - 1
                DispatchQueue.main.async { ClipboardQuickPasteHotkeys.paste(at: index) }
                return noErr
            }, 1, &spec, nil, &handler)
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
