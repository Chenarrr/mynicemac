import AppKit
import Combine
import CoreGraphics

/// Applies contrast, gamma and colour temperature to each display.
///
/// The route is the display's gamma ramp via `CGSetDisplayTransferByFormula`,
/// which is public and needs no permission. macOS restores the ramps itself
/// when the process dies, so a crash cannot leave a screen tinted.
@MainActor
final class DisplayAdjustmentsService: ObservableObject {
    static let shared = DisplayAdjustmentsService()

    @Published private(set) var settings: [CGDirectDisplayID: DisplayAdjustments] = [:]

    private init() { settings = Self.load() }

    func adjustments(for id: CGDirectDisplayID) -> DisplayAdjustments {
        settings[id] ?? .neutral
    }

    /// Applies at once; saves a moment after the last change, so a slider
    /// being dragged writes to disk once, not on every step.
    func set(_ adjustments: DisplayAdjustments, for id: CGDirectDisplayID) {
        guard settings[id] != adjustments || adjustments.isNeutral else { return }
        settings[id] = adjustments
        apply(adjustments, to: id)
        pendingSave?.cancel()
        let save = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.persist() }
        }
        pendingSave = save
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: save)
    }

    private var pendingSave: DispatchWorkItem?

    func reset(_ id: CGDirectDisplayID) {
        settings[id] = nil
        CGDisplayRestoreColorSyncSettings()
        persist()
        // Restoring is global, so anything else still adjusted is reapplied.
        for (other, adjustments) in settings where other != id {
            apply(adjustments, to: other)
        }
    }

    /// Reapplies everything, e.g. after a display comes back or the app
    /// relaunches.
    func syncWithPreferences() {
        guard AppFeature.brightness.isAvailable else { return }
        for (id, adjustments) in settings { apply(adjustments, to: id) }
    }

    private func apply(_ adjustments: DisplayAdjustments, to id: CGDirectDisplayID) {
        guard !adjustments.isNeutral else {
            CGDisplayRestoreColorSyncSettings()
            for (other, other_adjustments) in settings where other != id && !other_adjustments.isNeutral {
                applyFormula(other_adjustments, to: other)
            }
            return
        }
        applyFormula(adjustments, to: id)
    }

    private func applyFormula(_ adjustments: DisplayAdjustments, to id: CGDirectDisplayID) {
        let formula = DisplayAdjustmentsSupport.formula(adjustments)
        CGSetDisplayTransferByFormula(
            id,
            CGGammaValue(formula.min.0), CGGammaValue(formula.max.0), CGGammaValue(formula.gamma),
            CGGammaValue(formula.min.1), CGGammaValue(formula.max.1), CGGammaValue(formula.gamma),
            CGGammaValue(formula.min.2), CGGammaValue(formula.max.2), CGGammaValue(formula.gamma)
        )
    }

    // MARK: Persistence

    private static func load() -> [CGDirectDisplayID: DisplayAdjustments] {
        guard let data = UserDefaults.standard.data(forKey: DefaultsKey.displayAdjustments),
              let stored = try? JSONDecoder().decode([String: DisplayAdjustments].self, from: data) else {
            return [:]
        }
        return stored.reduce(into: [:]) { result, pair in
            if let id = UInt32(pair.key) { result[id] = pair.value }
        }
    }

    private func persist() {
        let stored = settings.reduce(into: [String: DisplayAdjustments]()) { result, pair in
            result[String(pair.key)] = pair.value
        }
        guard let data = try? JSONEncoder().encode(stored) else { return }
        UserDefaults.standard.set(data, forKey: DefaultsKey.displayAdjustments)
    }
}
