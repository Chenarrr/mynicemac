import Foundation

/// Per-display picture settings, applied through the display's gamma ramp.
struct DisplayAdjustments: Equatable, Codable {
    /// 0.5 flat to 1.5 punchy; 1 is untouched.
    var contrast: Double = 1
    /// 1 is untouched; below 1 lifts shadows, above 1 deepens them.
    var gamma: Double = 1
    /// Kelvin. 6500 is neutral; lower is warmer.
    var temperature: Double = 6500
    /// 1 is untouched; lower darkens past the monitor's own minimum.
    var dim: Double = 1
    /// Light for dark, every colour turned to its opposite.
    var inverted = false

    static let neutral = DisplayAdjustments()
    var isNeutral: Bool { self == .neutral }

    init(contrast: Double = 1, gamma: Double = 1, temperature: Double = 6500,
         dim: Double = 1, inverted: Bool = false) {
        self.contrast = contrast
        self.gamma = gamma
        self.temperature = temperature
        self.dim = dim
        self.inverted = inverted
    }

    /// Settings saved before a field existed read that field as untouched.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        contrast = try values.decodeIfPresent(Double.self, forKey: .contrast) ?? 1
        gamma = try values.decodeIfPresent(Double.self, forKey: .gamma) ?? 1
        temperature = try values.decodeIfPresent(Double.self, forKey: .temperature) ?? 6500
        dim = try values.decodeIfPresent(Double.self, forKey: .dim) ?? 1
        inverted = try values.decodeIfPresent(Bool.self, forKey: .inverted) ?? false
    }
}

/// The maths behind the picture controls, kept pure so the curve can be
/// checked without a display attached.
enum DisplayAdjustmentsSupport {
    /// The darkest the dimming goes.
    static let minimumDim = 0.1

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
        // Dimming scales the whole curve down; never to black, so the
        // picture always stays readable enough to undo it.
        let dim = min(max(adjustments.dim, minimumDim), 1)
        let bottom = (low * point.red * dim, low * point.green * dim, low * point.blue * dim)
        let top = (high * point.red * dim, high * point.green * dim, high * point.blue * dim)
        // Inverting swaps each channel's ends.
        return (min: adjustments.inverted ? top : bottom,
                max: adjustments.inverted ? bottom : top,
                gamma: min(max(adjustments.gamma, 0.5), 2.0))
    }
}

/// One slider for a display's light. The top of its travel is the panel's
/// own brightness; the stretch at the bottom darkens the picture past the
/// panel's lowest. A display with no brightness of its own dims along the
/// whole slider. Pure, so the hand-off can be checked.
enum DisplayCombinedBrightness {
    /// How much of the slider, from the left, is the darkening stretch.
    static let darkZone = 0.15

    /// Where the slider sits for a panel level (nil: the panel has none) and
    /// a dimming factor.
    static func position(hardware: Double?, dim: Double) -> Double {
        let floor = DisplayAdjustmentsSupport.minimumDim
        let dimmed = (min(max(dim, floor), 1) - floor) / (1 - floor)
        guard let hardware else { return dimmed }
        if dim < 0.999 { return darkZone * dimmed }
        return darkZone + (1 - darkZone) * min(max(hardware, 0), 1)
    }

    /// The panel level (nil: no panel level to set) and dimming factor a
    /// slider position stands for.
    static func levels(at position: Double, hasHardware: Bool) -> (hardware: Double?, dim: Double) {
        let position = min(max(position, 0), 1)
        let floor = DisplayAdjustmentsSupport.minimumDim
        guard hasHardware else { return (nil, floor + (1 - floor) * position) }
        if position >= darkZone { return ((position - darkZone) / (1 - darkZone), 1) }
        return (0, floor + (1 - floor) * position / darkZone)
    }
}
