import AppKit
import Carbon.HIToolbox

/// Types a login into the app that has the caret. The same keyboard dance
/// the snippets use: wait for the summoning chord to leave the keyboard, then
/// synthesize the characters. The clipboard is never touched.
enum PasswordsTyping {
    enum Mode { case both, usernameOnly, passwordOnly }

    enum Outcome { case typed, secureInput, modifiersHeld, wrongApp }

    /// `targetPID` is the app the picker opened over; nothing is typed if
    /// another one has come to the front while the modifiers were held.
    static func type(username: String, password: String, mode: Mode,
                     pressReturn: Bool, targetPID: pid_t? = nil, completion: @escaping (Outcome) -> Void) {
        // A newline would send the typing path through the clipboard, which
        // is exactly what a password must never do.
        let user = username.filter { !$0.isNewline }
        let pass = password.filter { !$0.isNewline }
        waitForModifiers(attempt: 0) { clean in
            guard clean else {
                completion(.modifiersHeld)
                return
            }
            guard !IsSecureEventInputEnabled() else {
                completion(.secureInput)
                return
            }
            if let targetPID, targetPID != 0,
               NSWorkspace.shared.frontmostApplication?.processIdentifier != targetPID {
                completion(.wrongApp)
                return
            }
            switch mode {
            case .usernameOnly:
                TextSnippetService.postExpansion(deleteCount: 0, text: user,
                                                 trailingKeyCode: nil, trailingFlags: [])
            case .passwordOnly:
                TextSnippetService.postExpansion(deleteCount: 0, text: pass,
                                                 trailingKeyCode: pressReturn ? CGKeyCode(kVK_Return) : nil,
                                                 trailingFlags: [])
            case .both where user.isEmpty:
                TextSnippetService.postExpansion(deleteCount: 0, text: pass,
                                                 trailingKeyCode: pressReturn ? CGKeyCode(kVK_Return) : nil,
                                                 trailingFlags: [])
            case .both:
                TextSnippetService.postExpansion(deleteCount: 0, text: user,
                                                 trailingKeyCode: CGKeyCode(kVK_Tab), trailingFlags: [])
                // A beat for the target to move focus to the next field.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    TextSnippetService.postExpansion(deleteCount: 0, text: pass,
                                                     trailingKeyCode: pressReturn ? CGKeyCode(kVK_Return) : nil,
                                                     trailingFlags: [])
                }
            }
            completion(.typed)
        }
    }

    /// Every 15 ms for up to ~1.5 s, then a settle beat, exactly as the
    /// command bar does before it types.
    private static func waitForModifiers(attempt: Int, completion: @escaping (Bool) -> Void) {
        let held = CGEventSource.flagsState(.combinedSessionState)
            .intersection([.maskCommand, .maskAlternate, .maskShift, .maskControl])
        if attempt >= 100 {
            completion(false)
            return
        }
        guard held.isEmpty else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) {
                waitForModifiers(attempt: attempt + 1, completion: completion)
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { completion(true) }
    }
}
