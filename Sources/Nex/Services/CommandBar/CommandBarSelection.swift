
import AppKit
import ApplicationServices

/// What the person had selected in the app in front when the bar opened.
///
/// This is what turns the bar from a place you go to into something that acts
/// on what you are already doing: select a link and the bar offers to clean
/// it, select a paragraph and it offers to change its case, count it or keep
/// it. Nothing is read while the bar is closed, and the text never leaves the
/// Mac or reaches disk.
enum CommandBarSelectionReader {
    /// A selection longer than this is a document, not a phrase; offering to
    /// retype it would be slower than doing it by hand.
    static let maximumLength = 20_000

    /// The selected text of whatever is in front, read through Accessibility.
    /// Blocking, so callers run it off the main thread. Empty when nothing is
    /// selected, when the app does not tell Accessibility what is selected, or
    /// when the front app is us (the field's own text is not a selection).
    static func readSelectedText() -> String {
        guard AXIsProcessTrusted() else { return "" }
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.bundleIdentifier != Bundle.main.bundleIdentifier else { return "" }
        // Asked of the app in front, not of the system-wide element: a timeout
        // set on the system-wide element is the DEFAULT FOR THE WHOLE PROCESS,
        // and every other Accessibility call in the app would inherit this
        // short leash for the rest of the session. The app in front is the one
        // holding the selection anyway; the bar's panel takes keys without
        // activating, so focus never left it.
        let app = AXUIElementCreateApplication(front.processIdentifier)
        // A hung app must not hold the opening of the bar.
        AXUIElementSetMessagingTimeout(app, 0.35)
        guard let focused = copyElement(app, kAXFocusedUIElementAttribute),
              let text = copyString(focused, kAXSelectedTextAttribute) else { return "" }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count <= maximumLength ? trimmed : ""
    }

    /// The selected text and where it sits on screen, in the window server's
    /// top-left coordinates, for a bar that appears just above it. Same rules
    /// and same leash as `readSelectedText`; the place is nil when the app
    /// does not say.
    static func readSelectionWithBounds() -> (text: String, bounds: CGRect?) {
        guard AXIsProcessTrusted() else { return ("", nil) }
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.bundleIdentifier != Bundle.main.bundleIdentifier else { return ("", nil) }
        let app = AXUIElementCreateApplication(front.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.35)
        guard let focused = copyElement(app, kAXFocusedUIElementAttribute),
              let text = copyString(focused, kAXSelectedTextAttribute) else { return ("", nil) }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maximumLength else { return ("", nil) }
        var bounds: CGRect?
        if let range = copyValue(focused, kAXSelectedTextRangeAttribute) {
            var value: CFTypeRef?
            if AXUIElementCopyParameterizedAttributeValue(focused, kAXBoundsForRangeParameterizedAttribute as CFString,
                                                          range, &value) == .success,
               let value, CFGetTypeID(value) == AXValueGetTypeID() {
                var rect = CGRect.zero
                if AXValueGetValue(value as! AXValue, .cgRect, &rect), rect.width > 0 || rect.height > 0 {
                    bounds = rect
                }
            }
        }
        return (trimmed, bounds)
    }

    // MARK: - Accessibility reading

    private static func copyElement(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        guard let raw = copyValue(element, attribute),
              CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return (raw as! AXUIElement)
    }

    private static func copyString(_ element: AXUIElement, _ attribute: String) -> String? {
        guard let raw = copyValue(element, attribute),
              CFGetTypeID(raw) == CFStringGetTypeID() else { return nil }
        return raw as? String
    }

    private static func copyValue(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success
        else { return nil }
        return value
    }
}
