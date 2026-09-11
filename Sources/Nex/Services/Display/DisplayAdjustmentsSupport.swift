import Foundation

/// Per-display picture settings, applied through the display's gamma ramp.
struct DisplayAdjustments: Equatable, Codable {
    /// 0.5 flat to 1.5 punchy; 1 is untouched.
    var contrast: Double = 1
    /// 1 is untouched; below 1 lifts shadows, above 1 deepens them.
    var gamma: Double = 1
    /// Kelvin. 6500 is neutral; lower is warmer.
    var temperature: Double = 6500

    static let neutral = DisplayAdjustments()
    var isNeutral: Bool { self == .neutral }
}

/// The maths behind the picture controls, kept pure so the curve can be
/// checked without a display attached.
enum DisplayAdjustmentsSupport {
    /// Per-channel multipliers for a colour temperature, normalised so the
    /// brightest channel stays at 1 and the picture only ever loses light in
    /// the other two. Neutral is 6500K.
    ///
    /// This is the usual daylight approximation: warm loses blue, cool loses
    /// red, and the curve is clamped so extreme values stay usable.
    static func whitePoint(kelvin: Double) -> (red: Double, green: Double, blue: Double) {
        let temperature = min(max(kelvin, 2000), 10000) / 100
        func clamp(_ value: Double) -> Double { min(max(value, 0), 255) }

        let red: Double = temperature <= 66
            ? 255
            : clamp(329.698727446 * pow(temperature - 60, -0.1332047592))
        let green: Double = temperature <= 66
            ? clamp(99.4708025861 * log(temperature) - 161.1195681661)
            : clamp(288.1221695283 * pow(temperature - 60, -0.0755148492))
        let blue: Double = temperature >= 66
            ? 255
            : (temperature <= 19 ? 0 : clamp(138.5177312231 * log(temperature - 10) - 305.0447927307))

        let peak = max(red, max(green, blue), 1)
        return (red / peak, green / peak, blue / peak)
    }

    /// Turns the settings into the min/max/gamma triple a display's transfer
    /// formula takes, one set per channel.
    ///
    /// Contrast pulls the black and white ends toward the middle (flatter) or
    /// past each other (punchier); the white point scales each channel's top
    /// end; gamma bends the curve between them.
    static func formula(_ adjustments: DisplayAdjustments)
        -> (min: (Double, Double, Double), max: (Double, Double, Double), gamma: Double) {
        let contrast = min(max(adjustments.contrast, 0.5), 1.5)
        // At contrast 1 the range is the full 0...1; below 1 it closes in
        // symmetrically, above 1 it clips the ends.
        let spread = (1 - 1 / max(contrast, 0.01)) / 2
        let low = max(0, -spread)
        let high = min(1, 1 + spread)
        let point = whitePoint(kelvin: adjustments.temperature)
        return (min: (low * point.red, low * point.green, low * point.blue),
                max: (high * point.red, high * point.green, high * point.blue),
                gamma: min(max(adjustments.gamma, 0.5), 2.0))
    }
}
