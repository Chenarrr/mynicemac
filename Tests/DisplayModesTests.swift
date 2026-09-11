
import Foundation

enum DisplayModesTests {
    static func run(expect: (Bool, String) -> Void) {
        func mode(_ w: Int, _ h: Int, hiDPI: Bool = false, hz: Double = 60) -> DisplayResolution {
            DisplayResolution(width: w, height: h,
                              pixelWidth: hiDPI ? w * 2 : w,
                              pixelHeight: hiDPI ? h * 2 : h,
                              refreshRate: hz)
        }
        let modes = [
            mode(1512, 982, hiDPI: true), mode(1512, 982),
            mode(1710, 1068, hiDPI: true), mode(1024, 640),
            mode(1710, 1068, hiDPI: true, hz: 120),
        ]

        let list = DisplayModesSupport.selectable(modes, hiDPIOnly: false)
        expect(list.count == 3, "one entry per point size, got \(list.count)")
        expect(list.map(\.width) == [1024, 1512, 1710], "sorted small to large, got \(list.map(\.width))")
        expect(list[1].isHiDPI, "the HiDPI variant should win over the same size at 1x")
        expect(list[2].refreshRate == 120, "the faster refresh rate should win, got \(list[2].refreshRate)")

        let hiDPIOnly = DisplayModesSupport.selectable(modes, hiDPIOnly: true)
        expect(hiDPIOnly.count == 2, "filtering to HiDPI should drop the 1x-only sizes, got \(hiDPIOnly.count)")
        expect(hiDPIOnly.allSatisfy(\.isHiDPI), "every remaining mode should be HiDPI")

        // Slider position.
        expect(DisplayModesSupport.index(of: mode(1512, 982), in: list) == 1,
               "the active mode should map to its own index")
        // 1600 is nearer 1512 (88) than 1710 (110).
        expect(DisplayModesSupport.index(of: mode(1600, 1000), in: list) == 1,
               "a mode not in the list should land on the nearest size")
        expect(DisplayModesSupport.index(of: nil, in: list) == 0, "no current mode should sit at the start")
        expect(DisplayModesSupport.index(of: mode(1512, 982), in: []) == 0, "an empty list should not trap")
    }
}
