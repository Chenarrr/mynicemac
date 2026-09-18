import AppKit
import ApplicationServices

/// What is in front when the picker opens: the app, and the page if it is a
/// browser. Enough to put the right logins first.
struct PasswordsFillContext: Equatable {
    let bundleID: String?
    let appName: String
    let url: URL?
    let pid: pid_t
}

enum PasswordsContextReader {
    /// Browsers whose address the reader knows how to ask for.
    static let browserBundleIDs: Set<String> = [
        "com.apple.Safari", "com.apple.SafariTechnologyPreview",
        "com.google.Chrome", "com.google.Chrome.canary", "com.google.Chrome.beta",
        "com.microsoft.edgemac", "com.brave.Browser", "com.vivaldi.Vivaldi",
        "company.thebrowser.Browser", "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition",
        "com.operasoftware.Opera", "org.chromium.Chromium", "app.zen-browser.zen",
    ]

    /// Blocking on Accessibility for at most a third of a second; called on
    /// the main thread right before the panel appears, when the front app is
    /// still the one the person was using.
    static func capture() -> PasswordsFillContext {
        guard let front = NSWorkspace.shared.frontmostApplication else {
            return PasswordsFillContext(bundleID: nil, appName: "", url: nil, pid: 0)
        }
        let bundleID = front.bundleIdentifier
        let name = front.localizedName ?? bundleID ?? ""
        var url: URL?
        if let bundleID, browserBundleIDs.contains(bundleID), AXIsProcessTrusted() {
            url = browserURL(pid: front.processIdentifier)
        }
        return PasswordsFillContext(bundleID: bundleID, appName: name, url: url, pid: front.processIdentifier)
    }

    /// Safari names the page in the window's document attribute; Chromium and
    /// Firefox expose it on the web area; the address field is the last
    /// resort. The timeout is set on the app's own element only: a timeout on
    /// the system-wide element becomes the default for the whole process.
    private static func browserURL(pid: pid_t) -> URL? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.35)
        guard let window = element(app, kAXFocusedWindowAttribute) else { return nil }
        if let document = string(window, kAXDocumentAttribute), let url = webURL(document) {
            return url
        }
        if let area = find(role: "AXWebArea", in: window, depth: 0),
           let text = string(area, kAXURLAttribute as String) ?? urlString(area, kAXURLAttribute as String),
           let url = webURL(text) {
            return url
        }
        if let field = find(role: kAXTextFieldRole as String, in: window, depth: 0, preferringSubrole: "AXSearchField"),
           let value = string(field, kAXValueAttribute as String),
           let url = webURL(value) {
            return url
        }
        return nil
    }

    private static func webURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return nil }
        let candidate = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard let url = URL(string: candidate), let host = url.host, host.contains(".") || host == "localhost",
              ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        return url
    }

    // MARK: Accessibility reading

    private static func find(role: String, in element: AXUIElement, depth: Int,
                             preferringSubrole: String? = nil) -> AXUIElement? {
        guard depth < 12 else { return nil }
        if string(element, kAXRoleAttribute as String) == role {
            if let preferringSubrole {
                if string(element, kAXSubroleAttribute as String) == preferringSubrole { return element }
            } else {
                return element
            }
        }
        var children: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children) == .success,
              let list = children as? [AXUIElement] else { return nil }
        for child in list.prefix(40) {
            if let found = find(role: role, in: child, depth: depth + 1, preferringSubrole: preferringSubrole) {
                return found
            }
        }
        return nil
    }

    private static func element(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == CFStringGetTypeID() else { return nil }
        return value as? String
    }

    private static func urlString(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == CFURLGetTypeID() else { return nil }
        return (value as! CFURL as URL).absoluteString
    }
}
