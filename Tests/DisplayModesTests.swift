
import CoreGraphics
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

        // One-click sizes: five spread over fourteen, plus the current and
        // the default when they fall between.
        let sizeLadder = (0..<14).map { mode(1024 + $0 * 64, 640 + $0 * 40, hiDPI: true) }
        let picks = DisplayModesSupport.quickPicks(sizeLadder, current: sizeLadder[4], default: sizeLadder[6])
        expect(picks.first == sizeLadder[0] && picks.last == sizeLadder[13] && picks.contains(sizeLadder[4])
                && picks.contains(sizeLadder[6]) && picks.count <= 7
                && picks.map(\.width) == picks.map(\.width).sorted(),
               "quick sizes span the ladder, keep the current and default, smallest first")
        expect(DisplayModesSupport.quickPicks(Array(sizeLadder.prefix(4)), current: nil, default: nil).count == 4,
               "a short ladder is offered whole")

        // A real monitor (P27FBB, 1080p at 165Hz) answers with a synthesized
        // ladder: one scaled size every sixteen points, forty-seven of them.
        // A slider with forty-seven stops is a hunt, not a choice.
        func scaled(_ w: Int, _ h: Int, native: Bool = false) -> DisplayResolution {
            DisplayResolution(width: w, height: h, pixelWidth: w * 2, pixelHeight: h * 2,
                              refreshRate: 165, isNative: native)
        }
        var ladder = [scaled(800, 600), scaled(840, 525), scaled(936, 527),
                      scaled(944, 531), scaled(952, 536), scaled(960, 540, native: true),
                      scaled(1024, 576), scaled(1280, 720)]
        ladder += stride(from: 1296, through: 1904, by: 16).map { scaled($0, $0 * 9 / 16) }
        ladder.append(DisplayResolution(width: 1920, height: 1080, pixelWidth: 1920,
                                        pixelHeight: 1080, refreshRate: 165, isNative: true))
        let live = scaled(1504, 846)

        let trimmed = DisplayModesSupport.selectable(ladder, hiDPIOnly: true, keeping: live)
        expect(trimmed.count <= 8,
               "a forty-seven step ladder should thin to a usable list, got \(trimmed.count)")
        expect(trimmed.contains { $0.width == 1504 },
               "the mode in use must survive thinning")
        expect(trimmed.filter(\.isNative).count == 2,
               "both native modes must survive thinning")
        expect(trimmed.contains { $0.width == 1920 && $0.pixelWidth == 1920 },
               "the panel's own 1x mode is sharp, not soft, so hiDPIOnly must not hide it")
        expect(trimmed.contains { $0.width == 1280 },
               "a round size should win its slot over the filler beside it")
        expect(!trimmed.contains { $0.width == 1296 || $0.width == 1312 },
               "the sixteen-point filler should be gone")
        expect(trimmed.map(\.width) == trimmed.map(\.width).sorted(),
               "the thinned list stays in order")

        // A list that is already short is somebody's real set of choices.
        let short = [scaled(960, 600), scaled(1280, 800), scaled(1470, 918), scaled(1710, 1068)]
        expect(DisplayModesSupport.selectable(short, hiDPIOnly: true).count == 4,
               "a short list must be left exactly as it is")

        // Same width, two shapes: the one shaped like the screen wins.
        var shapes = [scaled(1280, 720), scaled(1280, 1024), scaled(960, 540, native: true)]
        shapes += stride(from: 1296, through: 1904, by: 16).map { scaled($0, $0 * 9 / 16) }
        let picked = DisplayModesSupport.selectable(shapes, hiDPIOnly: true, keeping: scaled(1280, 720))
        expect(picked.contains { $0.width == 1280 && $0.height == 720 },
               "a 4:3 size should not take the slot from the 16:9 one on a 16:9 screen")

        // Rotation: kIOFBSetTransform in the low half, the angle's own index
        // in the high half. Anything but the four right angles is refused.
        expect(DisplayRotationSupport.option(for: 0) == 0x0000_0400, "standard is transform zero")
        expect(DisplayRotationSupport.option(for: 90) == 0x0001_0400, "90° is selector one")
        expect(DisplayRotationSupport.option(for: 180) == 0x0002_0400, "180° is selector two")
        expect(DisplayRotationSupport.option(for: 270) == 0x0003_0400, "270° is selector three")
        expect(DisplayRotationSupport.option(for: -90) == 0x0003_0400, "-90° is the same as 270°")
        expect(DisplayRotationSupport.option(for: 450) == 0x0001_0400, "angles wrap at a full turn")
        expect(DisplayRotationSupport.option(for: 45) == nil, "a display takes right angles only")

        // The HiDPI override: the file macOS reads at startup, named after the
        // display's own ids, holding pixel sizes with the HiDPI flag words.
        expect(DisplayHiDPIOverride.path(vendorID: 0x610, productID: 0xa050)
               == "/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-610/DisplayProductID-a050",
               "the override is named after the display in lowercase hex")
        let entry = DisplayHiDPIOverride.scaleResolution(pixelWidth: 2560, pixelHeight: 1440)
        expect(entry.count == 16, "one entry is four big-endian words")
        expect(Array(entry.prefix(8)) == [0, 0, 0x0A, 0, 0, 0, 0x05, 0xA0],
               "the first two words are the pixel size, big endian")
        expect(Array(entry.suffix(8)) == [0, 0, 0, 1, 0, 0x20, 0, 0],
               "the last two are the flags that mark it HiDPI")
        let sizes = DisplayHiDPIOverride.suggestedSizes(nativeWidth: 3840, nativeHeight: 2160)
        expect(sizes.first.map { $0 == (1920, 1080) } == true,
               "the first suggestion is the panel's native size halved")
        expect(sizes.last.map { $0 == (3840, 2160) } == true,
               "the last suggestion is the native size itself, drawn at twice the pixels")
        expect(sizes.allSatisfy { $0.width >= 800 && $0.height >= 600 },
               "a size nobody could work at is not suggested")
        expect(sizes.allSatisfy { $0.width % 2 == 0 && $0.height % 2 == 0 }, "point sizes stay even")
        let wide = DisplayHiDPIOverride.suggestedSizes(nativeWidth: 3440, nativeHeight: 1440)
        expect(wide.contains { $0 == (2580, 1080) }, "an ultrawide is offered the 1080-tall size, got \(wide)")
        expect(DisplayHiDPIOverride.suggestedSizes(nativeWidth: 5120, nativeHeight: 2880)
                .allSatisfy { $0.width * 2 <= DisplayHiDPIOverride.maxPixels },
               "no size asks for more pixels than a GPU drives")
        let small = DisplayHiDPIOverride.suggestedSizes(nativeWidth: 1280, nativeHeight: 800)
        expect(!small.isEmpty && small.allSatisfy { $0.width >= 960 },
               "a small panel still gets its larger sizes, never one too small to halve")
        // A 1x size in use stays in a HiDPI-only list, so the slider can show it.
        let laptop = [mode(1470, 956, hiDPI: true), mode(1710, 1112, hiDPI: true), mode(2560, 1664)]
        let kept = DisplayModesSupport.selectable(laptop, hiDPIOnly: true, keeping: mode(2560, 1664))
        expect(kept.contains { $0.width == 2560 && !$0.isHiDPI }, "the 1x size in use stays, got \(kept.map(\.label))")
        expect(!DisplayModesSupport.selectable(laptop, hiDPIOnly: true).contains { $0.width == 2560 },
               "a 1x size not in use is still left out")

        // Text size next to the default: smaller points, larger text.
        expect(DisplayModesSupport.textScale(mode(1280, 832, hiDPI: true), default: mode(1470, 956, hiDPI: true)) == 115,
               "a smaller size reads larger than the default")
        expect(DisplayModesSupport.textScale(mode(2560, 1664), default: mode(1470, 956, hiDPI: true)) == 57,
               "the panel at 1x reads at a little over half the default's size")

        // Refresh rates are the ones at the size in use, highest first.
        let rates = DisplayModesSupport.refreshRates(
            [mode(1920, 1080, hz: 60), mode(1920, 1080, hz: 144), mode(1920, 1080, hz: 100),
             mode(2560, 1440, hz: 165)], at: mode(1920, 1080, hz: 60))
        expect(rates == [144, 100, 60], "rates at the current size, highest first, got \(rates)")

        // A notched panel lists each width at 16:10 and a little taller.
        let notched = [mode(1470, 956, hiDPI: true), mode(1470, 919, hiDPI: true), mode(1710, 1112, hiDPI: true)]
        let pair = DisplayModesSupport.notchModes(notched, at: mode(1470, 956, hiDPI: true))
        expect(pair?.full.height == 956 && pair?.below.height == 919, "the notch pair is found, got \(String(describing: pair))")
        expect(DisplayModesSupport.notchModes([mode(1920, 1080, hiDPI: true)], at: mode(1920, 1080, hiDPI: true)) == nil,
               "a panel without the notch heights has no pair")

        // Spec-sheet words for a display.
        expect(DisplayInfoSupport.aspect(width: 3440, height: 1440) == "21:9", "an ultrawide reads 21:9")
        expect(DisplayInfoSupport.aspect(width: 2560, height: 1600) == "16:10", "a laptop reads 16:10")
        expect(DisplayInfoSupport.aspect(width: 1000, height: 100).hasPrefix("10"), "an odd shape reads as a ratio")
        let inches = DisplayInfoSupport.diagonalInches(millimeters: CGSize(width: 797, height: 333)) ?? 0
        expect(abs(inches - 34) < 0.2, "a 34-inch panel measures 34 inches, got \(inches)")
        expect(DisplayInfoSupport.diagonalInches(millimeters: .zero) == nil, "no size reported, no diagonal")
        expect(DisplayInfoSupport.pixelsPerInch(pixelWidth: 3440, millimeterWidth: 797) == 110, "density in pixels per inch")

        // A sharp-mode stand-in is made at exactly one HiDPI size.
        let standIn = DisplayHiDPIOverride.standInModes(points: (2048, 858))
        expect(standIn.count == 2 && standIn[0] == (4096, 1716) && standIn[1] == (2048, 858),
               "a stand-in lists its HiDPI pixels and the point size, got \(standIn)")
        let millimeters = DisplayHiDPIOverride.standInMillimeters(pixelWidth: 4096, pixelHeight: 1716)
        expect(abs(4096 / (millimeters.width / 25.4) - 220) < 1, "a stand-in reports a Retina density")
        let offered = DisplayHiDPIOverride.standInSizes(nativeWidth: 3440, nativeHeight: 1440, keeping: (2048, 858))
        expect(offered.contains { $0 == (2048, 858) }, "the size a monitor is at stays on offer, got \(offered)")
        expect(offered.first.map { $0 == (1720, 720) } == true && offered.last.map { $0 == (3440, 1440) } == true,
               "sizes run from half native to native, got \(offered)")
        // The Displays menu puts what gets used first.
        let suite = "nex.tests.displayMenu.\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: suite) {
            struct Chip: Identifiable { let id: String }
            DisplayMenuUsage.pressed("night", defaults)
            DisplayMenuUsage.pressed("night", defaults)
            DisplayMenuUsage.pressed("dark", defaults)
            let order = DisplayMenuUsage.ordered([Chip(id: "sharp"), Chip(id: "dark"), Chip(id: "invert"), Chip(id: "night")],
                                                 by: DisplayMenuUsage.counts(defaults)).map(\.id)
            expect(order == ["night", "dark", "sharp", "invert"], "most pressed first, ties as given, got \(order)")
            let offered = [mode(1280, 720, hiDPI: true), mode(1720, 720, hiDPI: true), mode(2048, 858, hiDPI: true),
                           mode(2560, 1080), mode(3440, 1440), mode(1920, 1080), mode(1600, 670)]
            for size in offered { DisplayMenuUsage.picked(size, for: "m", defaults) }
            DisplayMenuUsage.toggleStar(mode(1280, 720, hiDPI: true), for: "m", defaults)
            let quick = DisplayMenuUsage.quickSizes(for: "m", from: offered, current: mode(2048, 858, hiDPI: true), defaults)
            expect(quick.count == DisplayMenuUsage.quickLimit, "the quick row is capped, got \(quick.count)")
            expect(quick.contains { $0.width == 1280 }, "a starred size stays though it was picked long ago")
            expect(quick.contains { $0.width == 2048 }, "the size in use is always there")
            expect(!quick.contains { $0.width == 1720 }, "only the latest picks are kept")
            let areas = quick.map { $0.width * $0.height }
            expect(areas == areas.sorted(by: >), "the quick row runs largest first, got \(quick.map(\.label))")
            expect(DisplayMenuUsage.quickSizes(for: "m", from: [mode(800, 600)], current: nil, defaults).isEmpty,
                   "a size the display no longer offers is left out")
            let fresh = DisplayMenuUsage.quickSizes(for: "new", from: offered, current: mode(2048, 858, hiDPI: true), defaults)
            expect(fresh.count == 3 && fresh.contains { $0.width == 2048 },
                   "with nothing picked yet, the sizes either side of the one in use, got \(fresh.map(\.label))")
            let notched = [mode(1710, 1112, hiDPI: true), mode(1710, 1068, hiDPI: true), mode(1470, 956, hiDPI: true),
                           mode(1470, 919, hiDPI: true), mode(2048, 1330, hiDPI: true), mode(2048, 1280, hiDPI: true)]
            let below = DisplayMenuUsage.quickSizes(for: "laptop", from: notched, current: mode(1710, 1068, hiDPI: true), defaults)
            expect(Set(below.map(\.width)).count == below.count,
                   "a notched panel's two heights of one width are one quick size, got \(below.map(\.label))")
            expect(below.allSatisfy { $0.width != 1470 || $0.height == 919 },
                   "the neighbors follow the notch choice in use, got \(below.map(\.label))")
            UserDefaults().removePersistentDomain(forName: suite)
        }

        let text = DisplayHiDPIOverride.plist(name: "Monitor", vendorID: 0x610,
                                              productID: 0xa050, sizes: [(1920, 1080)])
        expect(text.contains("<key>scale-resolutions</key>"), "the plist carries the resolution list")
        expect(text.contains("<integer>1552</integer>"), "the vendor id is written as a number")
        expect(text.contains(DisplayHiDPIOverride.scaleResolution(pixelWidth: 3840, pixelHeight: 2160)
                             .base64EncodedString()),
               "a point size is written as its pixel size")

        do {
            // A 4K monitor offers sharp sizes of its own; a 1440p one only its
            // panel halved, which is too large to work at.
            var fourK = [mode(3840, 2160), mode(1920, 1080, hiDPI: true), mode(2560, 1440, hiDPI: true),
                         mode(2560, 1440, hiDPI: true, hz: 30)]
            fourK[0].isNative = true
            expect(DisplayModesSupport.hasRoomyHiDPI(fourK), "a 4K monitor's own HiDPI sizes need no stand-in")
            expect(!DisplayModesSupport.hasRoomyHiDPI([mode(2560, 1440), mode(1280, 720, hiDPI: true)]),
                   "a monitor offering only its panel halved still needs one")
            expect(DisplayModesSupport.hiDPIMode(fourK, width: 2560, height: 1440)?.refreshRate == 60,
                   "the native HiDPI mode at a size, fastest rate first")
            expect(DisplayModesSupport.hiDPIMode(fourK, width: 3008, height: 1692) == nil,
                   "a size the monitor does not offer as HiDPI has no native mode")

            // Keeping sizes: a reconnect puts a changed size back; a change with
            // the same displays connected was a person's pick and is kept.
            let chosen = mode(1470, 956, hiDPI: true), roomier = mode(1710, 1112, hiDPI: true)
            let kept = DisplaySizeKeeper.key(chosen)
            expect(DisplaySizeKeeper.action(kept: nil, live: chosen, displaysChanged: true) == .remember,
                   "a display seen for the first time is remembered")
            expect(DisplaySizeKeeper.action(kept: kept, live: chosen, displaysChanged: true) == .leave,
                   "a display still at its size is left alone")
            expect(DisplaySizeKeeper.action(kept: kept, live: roomier, displaysChanged: true) == .restore,
                   "a size macOS changed on a reconnect is put back")
            expect(DisplaySizeKeeper.action(kept: kept, live: roomier, displaysChanged: false) == .remember,
                   "a size changed with the same displays connected is the new one to keep")
            expect(DisplaySizeKeeper.mode(for: kept, in: [roomier, chosen]) == chosen, "the kept mode is found again")
            expect(DisplaySizeKeeper.mode(for: DisplaySizeKeeper.key(mode(1470, 956, hiDPI: true, hz: 120)),
                                          in: [roomier, chosen]) == chosen,
                   "a kept size whose rate is gone comes back at another rate")
            expect(DisplaySizeKeeper.mode(for: kept, in: [roomier]) == nil, "a size no longer offered is not guessed")
            expect(DisplaySizeKeeper.signature(["b", "a"]) == DisplaySizeKeeper.signature(["a", "b"]),
                   "the same displays in another order are the same set")
        }
    }
}
