import CoreGraphics
import Foundation

/// One selectable resolution for a display.
struct DisplayResolution: Identifiable, Equatable {
    /// Point size, which is what the Mac calls the resolution.
    let width: Int
    let height: Int
    /// Backing pixels. Twice the points on a HiDPI mode.
    let pixelWidth: Int
    let pixelHeight: Int
    let refreshRate: Double
    /// The panel's own timing, as IOKit flags it. Never thinned away and never
    /// hidden by the HiDPI filter: on a 1080p panel it is the sharpest mode
    /// there is, and losing it leaves only supersampled approximations.
    var isNative: Bool = false
    /// The size macOS picks for this display, its "Default".
    var isDefault: Bool = false

    var id: String { "\(width)x\(height)@\(Int(refreshRate))-\(pixelWidth)" }
    var isHiDPI: Bool { pixelWidth >= width * 2 }
    var label: String { "\(width) × \(height)" }
}

/// A notched panel's two heights at one width: the full panel, notch and
/// all, and the one that stops just below the notch.
struct DisplayNotchModes: Equatable {
    let full: DisplayResolution
    let below: DisplayResolution
}

/// Choosing and ordering the resolutions a display offers. Pure, so the
/// filtering can be tested without a monitor attached.
enum DisplayModesSupport {
    /// How large text is at a size next to the display's default, in percent:
    /// above 100 larger, below it smaller and more fits.
    static func textScale(_ size: DisplayResolution, default reference: DisplayResolution) -> Int {
        Int((Double(reference.width) / Double(max(size.width, 1)) * 100).rounded())
    }

    /// The refresh rates a display offers at the size it is running, highest
    /// first, each once.
    static func refreshRates(_ modes: [DisplayResolution], at current: DisplayResolution) -> [Double] {
        let rates = modes.filter {
            $0.width == current.width && $0.height == current.height && $0.pixelWidth == current.pixelWidth
        }.map { ($0.refreshRate * 100).rounded() / 100 }
        return Array(Set(rates + [(current.refreshRate * 100).rounded() / 100])).sorted(by: >)
    }

    /// A notched panel lists each width twice: once 16:10, ending under the
    /// notch, and once a little taller, reaching past it. Nil for any panel
    /// that does not.
    static func notchModes(_ modes: [DisplayResolution], at current: DisplayResolution) -> DisplayNotchModes? {
        let sameWidth = modes.filter { $0.width == current.width && $0.pixelWidth == current.pixelWidth }
        let sameRate = sameWidth.filter { abs($0.refreshRate - current.refreshRate) < 0.5 }
        let pool = sameRate.isEmpty ? sameWidth : sameRate
        let sixteenTen = Double(current.width) * 10 / 16
        guard let below = pool.first(where: { abs(Double($0.height) - sixteenTen) <= 1 }),
              let full = pool.filter({ $0.height > below.height && Double($0.height) <= Double(below.height) * 1.06 })
                  .max(by: { $0.height < $1.height })
        else { return nil }
        return DisplayNotchModes(full: full, below: below)
    }

    /// Narrows a raw mode list to what is worth showing: one entry per point
    /// size, preferring the HiDPI variant and the highest refresh rate,
    /// ordered small to large so a slider runs the natural way.
    static func selectable(_ modes: [DisplayResolution], hiDPIOnly: Bool,
                           keeping current: DisplayResolution? = nil,
                           thins: Bool = true) -> [DisplayResolution] {
        var best: [String: DisplayResolution] = [:]
        // The size in use always stays, HiDPI or not: a list without it has
        // nowhere to show where the display is.
        let inUse = { (mode: DisplayResolution) in
            current.map { $0.width == mode.width && $0.height == mode.height && $0.pixelWidth == mode.pixelWidth } ?? false
        }
        for mode in modes where !hiDPIOnly || mode.isHiDPI || mode.isNative || inUse(mode) {
            let key = "\(mode.width)x\(mode.height)"
            guard let existing = best[key] else {
                best[key] = mode
                continue
            }
            // HiDPI wins; between equals the faster refresh rate wins.
            if (mode.isHiDPI && !existing.isHiDPI)
                || (mode.isHiDPI == existing.isHiDPI && mode.refreshRate > existing.refreshRate) {
                best[key] = mode
            }
        }
        let ordered = best.values.sorted {
            ($0.width, $0.height) < ($1.width, $1.height)
        }
        // Someone who asked to see every mode asked for exactly that: the
        // thinning below is for the ladder of near-identical sizes a monitor
        // synthesizes, not for a list a person went looking for.
        return thins ? thinned(ordered, keeping: current) : ordered
    }

    /// Some monitors answer with a synthesized ladder of scaled sizes — one
    /// every sixteen points, four dozen of them — and a slider with forty-seven
    /// stops sixteen points apart is a hunt, not a choice. Keep sizes far
    /// enough apart to tell one from the next, preferring round numbers over
    /// the filler between them, and never drop the panel's own mode or the one
    /// in use. A list that is already short is left exactly as it is.
    static let denseListThreshold = 12
    static let minimumWidthRatio = 1.12

    static func thinned(_ list: [DisplayResolution],
                        keeping current: DisplayResolution?) -> [DisplayResolution] {
        guard list.count > denseListThreshold else { return list }

        func pinned(_ mode: DisplayResolution) -> Bool {
            mode.isNative || (current.map { $0.width == mode.width && $0.height == mode.height } ?? false)
        }

        // The shape of the screen, so a 4:3 size never wins a slot from the
        // 16:9 one next to it just by sorting later.
        let shape = (current ?? list.first(where: \.isNative)).map {
            Double($0.width) / Double($0.height)
        }

        var kept: [DisplayResolution] = []
        for mode in list {
            guard let last = kept.last else {
                kept.append(mode)
                continue
            }
            if Double(mode.width) >= Double(last.width) * minimumWidthRatio {
                kept.append(mode)
            } else if !pinned(last), pinned(mode) || preferred(mode, over: last, shape: shape) {
                // Same rung of the ladder: keep the better of the two.
                kept[kept.count - 1] = mode
            }
        }

        // Whatever the spacing decided, these two are never missing.
        for mode in list where pinned(mode) {
            if !kept.contains(where: { $0.width == mode.width && $0.height == mode.height }) {
                kept.append(mode)
            }
        }
        return kept.sorted { ($0.width, $0.height) < ($1.width, $1.height) }
    }

    /// Between two sizes competing for the same slot: the rounder one wins, and
    /// when they are equally round the one shaped like the screen does.
    private static func preferred(_ mode: DisplayResolution,
                                  over other: DisplayResolution,
                                  shape: Double?) -> Bool {
        let mine = roundness(mode.width), theirs = roundness(other.width)
        if mine != theirs { return mine > theirs }
        guard let shape else { return true }
        func distance(_ value: DisplayResolution) -> Double {
            abs(Double(value.width) / Double(value.height) - shape)
        }
        return distance(mode) <= distance(other)
    }

    /// How round a size reads to a person. 1600 beats 1616 for the same slot.
    private static func roundness(_ width: Int) -> Int {
        if width % 160 == 0 { return 3 }
        if width % 80 == 0 { return 2 }
        if width % 32 == 0 { return 1 }
        return 0
    }

    /// The HiDPI mode a display itself offers at one point size, fastest
    /// refresh rate first. With one there, a stand-in is not needed for it.
    static func hiDPIMode(_ modes: [DisplayResolution], width: Int, height: Int) -> DisplayResolution? {
        modes.filter { $0.isHiDPI && $0.width == width && $0.height == height }
            .max { $0.refreshRate < $1.refreshRate }
    }

    /// Whether a display's own HiDPI sizes reach a size worth working at, so a
    /// stand-in would only add a layer between the desktop and the panel.
    /// Almost every monitor offers its panel halved as HiDPI, which is too
    /// large to work at, so the sizes have to reach past that.
    static func hasRoomyHiDPI(_ modes: [DisplayResolution]) -> Bool {
        guard let native = modes.first(where: \.isNative)?.pixelWidth
                ?? modes.filter({ !$0.isHiDPI }).map(\.pixelWidth).max() else { return false }
        return modes.contains { $0.isHiDPI && Double($0.width) >= Double(native) * 0.6 }
    }

    /// The index a slider should sit at for the mode currently in use, or the
    /// nearest one when the active mode was filtered out of the list.
    /// The sizes offered as one click each: five spread from the largest
    /// text to the most space, plus the current size and the default when
    /// they fall between. Smallest first, like `list`.
    static func quickPicks(_ list: [DisplayResolution], current: DisplayResolution?,
                           default reference: DisplayResolution?, spread: Int = 5) -> [DisplayResolution] {
        guard list.count > spread else { return list }
        var picked = Set((0..<spread).map { Int((Double($0) * Double(list.count - 1) / Double(spread - 1)).rounded()) })
        for kept in [current, reference].compactMap({ $0 }) { picked.insert(index(of: kept, in: list)) }
        return picked.sorted().map { list[$0] }
    }

    static func index(of current: DisplayResolution?, in list: [DisplayResolution]) -> Int {
        guard let current, !list.isEmpty else { return 0 }
        if let exact = list.firstIndex(where: { $0.width == current.width && $0.height == current.height }) {
            return exact
        }
        let distances = list.enumerated().map { ($0.offset, abs($0.element.width - current.width)) }
        return distances.min { $0.1 < $1.1 }?.0 ?? 0
    }
}

/// Putting a display back at the size it was set to when macOS changes it on
/// its own. macOS saves one arrangement per set of connected displays, and
/// when the set changes (a monitor comes or goes, a stand-in is made) it can
/// bring back an old size for a display nobody touched. A size that changes
/// while the set stays the same was picked by a person, wherever they picked
/// it, and becomes the one to keep. Pure, so it can be checked without a
/// display attached.
enum DisplaySizeKeeper {
    enum Action: Equatable { case leave, restore, remember }

    /// "1470x956/2940@60": one mode at one refresh rate.
    static func key(_ mode: DisplayResolution) -> String {
        "\(sizeKey(mode))@\(Int(mode.refreshRate.rounded()))"
    }

    static func action(kept: String?, live: DisplayResolution, displaysChanged: Bool) -> Action {
        guard let kept else { return .remember }
        if kept == key(live) { return .leave }
        return displaysChanged ? .restore : .remember
    }

    /// The offered mode a kept key names: at its refresh rate when that is
    /// still there, else the same size at any rate.
    static func mode(for kept: String, in modes: [DisplayResolution]) -> DisplayResolution? {
        let size = kept.split(separator: "@").first.map(String.init)
        return modes.first { key($0) == kept } ?? modes.first { sizeKey($0) == size }
    }

    /// Who is connected, as one value that changes when any display comes or goes.
    static func signature(_ identities: [String]) -> String {
        identities.sorted().joined(separator: ",")
    }

    private static func sizeKey(_ mode: DisplayResolution) -> String {
        "\(mode.width)x\(mode.height)/\(mode.pixelWidth)"
    }
}

/// The rotation request IOKit takes, worked out on its own so it can be
/// checked without a display attached.
///
/// `kIOFBSetTransform` in the low half of the options word, the rotation
/// selector in the high half — IOGraphicsTypes.h's own arrangement, and the
/// only interface there has ever been for this.
enum DisplayRotationSupport {
    static let setTransform: UInt32 = 0x00000400
    static let angles = [0, 90, 180, 270]

    static func option(for degrees: Int) -> UInt32? {
        let normalized = ((degrees % 360) + 360) % 360
        guard let index = angles.firstIndex(of: normalized) else { return nil }
        return setTransform | (UInt32(index) << 16)
    }
}

/// Forcing HiDPI on a monitor that hides it.
///
/// macOS reads per-display override files under
/// `/Library/Displays/Contents/Resources/Overrides`, named by the display's
/// vendor and product ids. An override that lists scaled resolutions makes
/// macOS offer them as HiDPI sizes, which is the whole trick behind every
/// "enable HiDPI" script there has ever been. The file's contents are built
/// here, pure, so the bytes can be checked without a monitor attached.
enum DisplayHiDPIOverride {
    static let overridesDirectory = "/Library/Displays/Contents/Resources/Overrides"

    /// Where one display's override lives. Both ids are lowercase hex, the way
    /// macOS writes and reads them.
    static func path(vendorID: UInt32, productID: UInt32) -> String {
        let folder = String(format: "DisplayVendorID-%x", vendorID)
        let file = String(format: "DisplayProductID-%x", productID)
        return "\(overridesDirectory)/\(folder)/\(file)"
    }

    /// One `scale-resolutions` entry: the pixel size, then the two flag words
    /// that mark it as a HiDPI mode. Sixteen bytes, big endian, as the
    /// framebuffer reads them.
    static func scaleResolution(pixelWidth: Int, pixelHeight: Int) -> Data {
        var data = Data()
        for value in [UInt32(pixelWidth), UInt32(pixelHeight), 1, 0x0020_0000] {
            data.append(contentsOf: [UInt8(value >> 24 & 0xFF), UInt8(value >> 16 & 0xFF),
                                     UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)])
        }
        return data
    }

    /// The widest or tallest pixel size worth asking a GPU for.
    static let maxPixels = 8192

    /// The point sizes worth offering as HiDPI on a panel of this size: from
    /// the native size halved (the sharpest, everything large) up to the
    /// native size itself (the most room, drawn at twice the pixels and
    /// scaled down to the panel). Each is doubled again when it is written,
    /// since an entry is in pixels, so a size whose pixels pass what a GPU
    /// drives is left out. Point sizes stay even, so the pixels are exact.
    static func suggestedSizes(nativeWidth: Int, nativeHeight: Int) -> [(width: Int, height: Int)] {
        let ratios = [0.5, 0.6, 0.625, 0.667, 0.75, 0.8, 0.833, 0.875, 0.9, 1.0]
        var seen = Set<String>()
        return ratios.compactMap { ratio in
            let width = Int((Double(nativeWidth) * ratio / 2).rounded()) * 2
            let height = Int((Double(nativeHeight) * ratio / 2).rounded()) * 2
            guard width >= 800, height >= 600 else { return nil }
            guard width * 2 <= maxPixels, height * 2 <= maxPixels else { return nil }
            guard seen.insert("\(width)x\(height)").inserted else { return nil }
            return (width, height)
        }
    }

    /// The modes a sharp-mode stand-in is made with to run at one point
    /// size in HiDPI. WindowServer only treats a virtual display's HiDPI mode
    /// as usable at its largest pixel size, and only lists that mode when the
    /// point size is listed too; so the stand-in is made at exactly the size
    /// wanted, and made again for another.
    static func standInModes(points: (width: Int, height: Int)) -> [(width: Int, height: Int)] {
        [(points.width * 2, points.height * 2), points]
    }

    /// The physical size a stand-in reports: a Retina panel's density. A
    /// virtual display claiming the monitor's own, lower density never comes
    /// up as HiDPI.
    static func standInMillimeters(pixelWidth: Int, pixelHeight: Int) -> CGSize {
        CGSize(width: Double(pixelWidth) / 220 * 25.4, height: Double(pixelHeight) / 220 * 25.4)
    }

    /// The sizes a sharpened monitor offers, with the one it is at kept even
    /// when it is not one of the usual steps.
    static func standInSizes(nativeWidth: Int, nativeHeight: Int,
                             keeping current: (width: Int, height: Int)?) -> [(width: Int, height: Int)] {
        var sizes = suggestedSizes(nativeWidth: nativeWidth, nativeHeight: nativeHeight)
        if let current, current.width * 2 <= maxPixels, current.height * 2 <= maxPixels,
           !sizes.contains(where: { $0 == current }) {
            sizes.append(current)
            sizes.sort { $0.width < $1.width }
        }
        return sizes
    }

    /// The override file itself, as a plist. `DisplayProductName` is what
    /// System Settings shows, so it is kept as the display's own name.
    static func plist(name: String, vendorID: UInt32, productID: UInt32,
                      sizes: [(width: Int, height: Int)]) -> String {
        let entries = sizes.map { size in
            "\t\t<data>\(scaleResolution(pixelWidth: size.width * 2, pixelHeight: size.height * 2).base64EncodedString())</data>"
        }.joined(separator: "\n")
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
        \t<key>DisplayProductName</key>
        \t<string>\(name)</string>
        \t<key>DisplayVendorID</key>
        \t<integer>\(vendorID)</integer>
        \t<key>DisplayProductID</key>
        \t<integer>\(productID)</integer>
        \t<key>scale-resolutions</key>
        \t<array>
        \(entries)
        \t</array>
        </dict>
        </plist>
        """
    }
}

/// What a display is, in the words a spec sheet uses: its diagonal, pixel
/// density and shape. Pure, from the sizes CoreGraphics reports.
enum DisplayInfoSupport {
    /// The diagonal in inches, or nil when the display reports no size.
    static func diagonalInches(millimeters: CGSize) -> Double? {
        guard millimeters.width > 0, millimeters.height > 0 else { return nil }
        return (millimeters.width * millimeters.width + millimeters.height * millimeters.height).squareRoot() / 25.4
    }

    /// Pixels per inch across the panel.
    static func pixelsPerInch(pixelWidth: Double, millimeterWidth: Double) -> Int? {
        guard pixelWidth > 0, millimeterWidth > 0 else { return nil }
        return Int((pixelWidth / (millimeterWidth / 25.4)).rounded())
    }

    /// The shape as people name it: 16:9, 21:9 and so on, or the plain ratio
    /// when it is none of the usual ones.
    static func aspect(width: Double, height: Double) -> String {
        guard width > 0, height > 0 else { return "" }
        let ratio = max(width, height) / min(width, height)
        let named: [(String, Double)] = [("5:4", 1.25), ("4:3", 1.333), ("3:2", 1.5), ("16:10", 1.6),
                                         ("16:9", 1.778), ("21:9", 2.37), ("32:9", 3.556)]
        if let match = named.min(by: { abs($0.1 - ratio) < abs($1.1 - ratio) }), abs(match.1 - ratio) < 0.04 {
            return match.0
        }
        return String(format: "%.2f:1", locale: .current, ratio)
    }
}

/// What gets used in the Displays menu, so it can come first: how often
/// each switch is pressed, and per monitor the sizes picked lately and the
/// starred ones. Small and bounded, kept in defaults.
enum DisplayMenuUsage {
    static let recentLimit = 4
    static let quickLimit = 5

    static func counts(_ defaults: UserDefaults = .standard) -> [String: Int] {
        defaults.dictionary(forKey: DefaultsKey.displayMenuUsage) as? [String: Int] ?? [:]
    }

    static func pressed(_ id: String, _ defaults: UserDefaults = .standard) {
        var counts = counts(defaults)
        counts[id, default: 0] += 1
        defaults.set(counts, forKey: DefaultsKey.displayMenuUsage)
    }

    /// Most pressed first; ties keep the order they were given in.
    static func ordered<T: Identifiable>(_ items: [T], by counts: [String: Int]) -> [T] where T.ID == String {
        items.enumerated().sorted { a, b in
            let left = counts[a.element.id] ?? 0, right = counts[b.element.id] ?? 0
            return left != right ? left > right : a.offset < b.offset
        }.map(\.element)
    }

    /// A size by its shape, the same at any refresh rate.
    static func key(_ size: DisplayResolution) -> String { "\(size.width)x\(size.height)" }

    static func isStarred(_ size: DisplayResolution, for display: String,
                          _ defaults: UserDefaults = .standard) -> Bool {
        list(DefaultsKey.displayStarredSizes, display, defaults).contains(key(size))
    }

    static func toggleStar(_ size: DisplayResolution, for display: String, _ defaults: UserDefaults = .standard) {
        var starred = list(DefaultsKey.displayStarredSizes, display, defaults)
        if let index = starred.firstIndex(of: key(size)) {
            starred.remove(at: index)
        } else {
            starred.append(key(size))
        }
        store(starred, DefaultsKey.displayStarredSizes, display, defaults)
    }

    static func picked(_ size: DisplayResolution, for display: String, _ defaults: UserDefaults = .standard) {
        var recent = list(DefaultsKey.displayRecentSizes, display, defaults).filter { $0 != key(size) }
        recent.insert(key(size), at: 0)
        store(Array(recent.prefix(recentLimit)), DefaultsKey.displayRecentSizes, display, defaults)
    }

    /// The starred sizes, the recent ones and the one in use, each once and
    /// only if the display still offers it, largest first so they keep
    /// their places as the recent ones change.
    static func quickSizes(for display: String, from offered: [DisplayResolution], current: DisplayResolution?,
                           _ defaults: UserDefaults = .standard) -> [DisplayResolution] {
        // One size per width: a notched panel's two heights of one width are
        // the same size with and without the notch, a switch of its own.
        let sizes = onePerWidth(offered, like: current)
        let inUse = current.flatMap { current in sizes.first { key($0) == key(current) } ?? current }
        let wanted = list(DefaultsKey.displayStarredSizes, display, defaults) + list(DefaultsKey.displayRecentSizes, display, defaults)
        var seen = Set(inUse.map { [key($0)] } ?? [])
        let picks = wanted.compactMap { wanted -> DisplayResolution? in
            guard seen.insert(wanted).inserted else { return nil }
            return sizes.first { key($0) == wanted }
        }
        let room = quickLimit - (inUse == nil ? 0 : 1)
        var quick = Array(picks.prefix(room)) + (inUse.map { [$0] } ?? [])
        // Nothing picked yet: the sizes either side of the one in use, so
        // one step bigger or smaller is a click from the first open.
        if quick.count < 3, let inUse {
            // Same shape first: an ultrawide's neighbors are ultrawide.
            let shape = Double(inUse.width) / Double(max(inUse.height, 1))
            let alike = sizes.filter { abs(Double($0.width) / Double(max($0.height, 1)) - shape) < shape * 0.05 }
            let ordered = (alike.count > 1 ? alike : sizes).sorted { $0.width * $0.height < $1.width * $1.height }
            if let index = ordered.firstIndex(where: { key($0) == key(inUse) }) {
                for neighbor in [index - 1, index + 1] where ordered.indices.contains(neighbor) {
                    if !quick.contains(where: { key($0) == key(ordered[neighbor]) }) { quick.append(ordered[neighbor]) }
                }
            }
        }
        return quick.sorted { $0.width * $0.height > $1.width * $1.height }
    }

    /// Keeps, of sizes sharing a width, the one shaped most like `current`.
    static func onePerWidth(_ sizes: [DisplayResolution], like current: DisplayResolution?) -> [DisplayResolution] {
        guard let current else { return sizes }
        let shape = Double(current.width) / Double(max(current.height, 1))
        var best: [Int: DisplayResolution] = [:]
        for size in sizes {
            if size.width == current.width && size.height == current.height {
                best[size.width] = size
                continue
            }
            if let kept = best[size.width], kept.width == current.width && kept.height == current.height { continue }
            let difference = abs(Double(size.width) / Double(max(size.height, 1)) - shape)
            if let kept = best[size.width],
               abs(Double(kept.width) / Double(max(kept.height, 1)) - shape) <= difference { continue }
            best[size.width] = size
        }
        return sizes.filter { size in best[size.width].map { $0.height == size.height } ?? false }
    }

    private static func list(_ name: String, _ display: String, _ defaults: UserDefaults) -> [String] {
        (defaults.dictionary(forKey: name) as? [String: [String]])?[display] ?? []
    }

    private static func store(_ values: [String], _ name: String, _ display: String, _ defaults: UserDefaults) {
        var all = defaults.dictionary(forKey: name) as? [String: [String]] ?? [:]
        all[display] = values.isEmpty ? nil : values
        defaults.set(all, forKey: name)
    }
}
