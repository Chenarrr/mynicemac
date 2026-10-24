
import Foundation

enum DisplayAdjustmentsTests {
    static func run(expect: (Bool, String) -> Void) {
        // Neutral must be a no-op, or every display picks up a tint on launch.
        let neutral = DisplayAdjustmentsSupport.formula(.neutral)
        expect(neutral.gamma == 1, "neutral gamma should be 1, got \(neutral.gamma)")
        expect(neutral.min.0 == 0 && neutral.max.0 == 1,
               "neutral should span the whole range, got \(neutral.min.0)...\(neutral.max.0)")

        // 6500K is the neutral white point.
        let daylight = DisplayAdjustmentsSupport.whitePoint(kelvin: 6500)
        expect(abs(daylight.red - 1) < 0.05 && abs(daylight.blue - 1) < 0.12,
               "6500K should be near neutral, got \(daylight)")

        // Warm loses blue, never gains it.
        let warm = DisplayAdjustmentsSupport.whitePoint(kelvin: 2700)
        expect(warm.blue < warm.red, "2700K should be red-dominant, got \(warm)")
        expect(warm.red <= 1 && warm.green <= 1 && warm.blue <= 1,
               "channels should never exceed 1, got \(warm)")

        // Cool loses red.
        let cool = DisplayAdjustmentsSupport.whitePoint(kelvin: 9000)
        expect(cool.red < 1.0001 && cool.red <= cool.blue, "9000K should not be red-dominant, got \(cool)")

        // Out-of-range input is clamped rather than producing a black screen.
        let absurd = DisplayAdjustmentsSupport.whitePoint(kelvin: -5000)
        expect(absurd.red > 0 && absurd.red <= 1, "a nonsense temperature should stay usable, got \(absurd)")

        // Contrast closes the range in, and stays inside 0...1.
        let flat = DisplayAdjustmentsSupport.formula(DisplayAdjustments(contrast: 0.5))
        expect(flat.min.0 > 0 && flat.max.0 < 1, "low contrast should pull both ends in")
        let punchy = DisplayAdjustmentsSupport.formula(DisplayAdjustments(contrast: 1.5))
        expect(punchy.min.0 >= 0 && punchy.max.0 <= 1, "high contrast must stay within 0...1")

        // Dimming scales the curve down but never to black.
        let dimmed = DisplayAdjustmentsSupport.formula(DisplayAdjustments(dim: 0.5))
        expect(abs(dimmed.max.0 - 0.5) < 0.001, "half dimming halves the top, got \(dimmed.max.0)")
        let black = DisplayAdjustmentsSupport.formula(DisplayAdjustments(dim: 0))
        expect(black.max.0 >= DisplayAdjustmentsSupport.minimumDim, "dimming stops short of black")
        // Inverting swaps the ends.
        let inverted = DisplayAdjustmentsSupport.formula(DisplayAdjustments(inverted: true))
        expect(inverted.min.0 == 1 && inverted.max.0 == 0, "inverting swaps black and white")
        // Settings saved before dimming existed still load, untouched.
        let old = Data(#"{"contrast":1.2,"gamma":1,"temperature":6500}"#.utf8)
        let loaded = try? JSONDecoder().decode(DisplayAdjustments.self, from: old)
        expect(loaded?.contrast == 1.2 && loaded?.dim == 1 && loaded?.inverted == false,
               "older saved settings load with the new fields untouched")

        // One slider: the panel's brightness up top, darkening at the bottom.
        let zone = DisplayCombinedBrightness.darkZone
        expect(DisplayCombinedBrightness.position(hardware: 1, dim: 1) == 1, "full brightness sits at the end")
        expect(abs(DisplayCombinedBrightness.position(hardware: 0, dim: 1) - zone) < 1e-9,
               "the panel's lowest sits where darkening begins")
        let dark = DisplayCombinedBrightness.levels(at: zone / 2, hasHardware: true)
        expect(dark.hardware == 0 && dark.dim < 1, "below the hand-off the panel stays at its lowest and the picture dims")
        let bright = DisplayCombinedBrightness.levels(at: 0.6, hasHardware: true)
        expect(bright.dim == 1 && abs((bright.hardware ?? 0) - (0.6 - zone) / (1 - zone)) < 1e-9,
               "above it the panel takes the level and nothing is dimmed")
        for position in stride(from: 0.0, through: 1.0, by: 0.05) {
            let levels = DisplayCombinedBrightness.levels(at: position, hasHardware: true)
            let back = DisplayCombinedBrightness.position(hardware: levels.hardware, dim: levels.dim)
            expect(abs(back - position) < 1e-9, "the slider comes back where it was left, \(position) gave \(back)")
        }
        expect(DisplayCombinedBrightness.levels(at: 1, hasHardware: false).hardware == nil,
               "a display with no brightness of its own only dims")

        // Gamma is clamped so a slider cannot black out the screen.
        let extreme = DisplayAdjustmentsSupport.formula(DisplayAdjustments(gamma: 99))
        expect(extreme.gamma <= 2.0, "gamma should clamp, got \(extreme.gamma)")
    }
}
