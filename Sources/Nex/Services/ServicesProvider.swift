import AppKit

/// The macOS Services menu entry ("Clean URL with Nex"): select a link in any
/// app, right-click › Services, and the link comes back without trackers.
/// Declared under NSServices in Info.plist; registered at launch.
final class NexServicesProvider: NSObject {
    static let shared = NexServicesProvider()

    @objc func cleanURL(_ pasteboard: NSPasteboard,
                        userData: String,
                        error: AutoreleasingUnsafeMutablePointer<NSString>) {
        guard AppFeature.urlCleaner.isAvailable else {
            error.pointee = "Install URL Cleaner in Nex first." as NSString
            return
        }
        guard let text = pasteboard.string(forType: .string) else {
            error.pointee = "No text was selected." as NSString
            return
        }
        // Text without a link passes through unchanged rather than failing.
        let cleaned = URLCleanerService.shared.clean(text)?.url ?? text
        pasteboard.clearContents()
        pasteboard.setString(cleaned, forType: .string)
    }
}
