import AppKit

/// Force Touch trackpad taps, one place for all of them, off with one
/// setting. A Mac without a Force Touch trackpad simply feels nothing.
enum NexHaptic {
    static var enabled: Bool {
        UserDefaults.standard.object(forKey: DefaultsKey.designHaptics) as? Bool ?? true
    }

    /// A choice landed: a tab, a chip, a ring click.
    static func tap() { perform(.generic) }
    /// Something snapped into place: a toggle, a selection moving.
    static func align() { perform(.alignment) }
    /// A value crossed a step: a slider detent, a level.
    static func level() { perform(.levelChange) }

    private static func perform(_ pattern: NSHapticFeedbackManager.FeedbackPattern) {
        guard enabled else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}
