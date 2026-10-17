import SwiftUI

/// Small additions to NexSettingsKit for the pages converted onto it: room
/// for content that is not a row (lists, editors, permission banners) and a
/// lone grey note inside a group.
extension View {
    /// Full-width content inside a `NexSettingsGroup`, inset like a row.
    func nexGroupInset() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .nexRowMarked()
    }
}

/// A one-off line of explanation or status inside a group.
struct NexSettingsNote: View {
    let text: String
    var color: Color = .secondary

    init(_ text: String, color: Color = .secondary) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .nexGroupInset()
    }
}

extension SettingsPageSubtitles {
    /// The subtitle a converted page passes to `NexSettingsPage`.
    static func pageSubtitle(_ page: SettingsPage) -> String {
        subtitle(for: page) ?? ""
    }
}
