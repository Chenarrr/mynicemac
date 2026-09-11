import Foundation

/// Executes a `nexwall://` command.
///
/// The parsing — and the allow-list of what is even expressible — lives in
/// `URLCommand`. This only maps a parsed command onto the model, so an unknown or
/// malformed URL cannot reach anything here.
@MainActor
enum URLScheme {
    static func handle(_ url: URL, model: AppModel) {
        guard let command = URLCommand.parse(url) else { return }
        switch command {
        case .play:
            model.setEnabled(true)
        case .pause:
            model.setEnabled(false)
        case .next:
            model.rotateNow()
        case let .set(name):
            guard let entry = model.library.entries.first(where: {
                $0.displayName.compare(name, options: .caseInsensitive) == .orderedSame
            }) else { return }
            model.assignToAllDisplays(entryID: entry.id)
        }
    }
}
