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

    var id: String { "\(width)x\(height)@\(Int(refreshRate))-\(pixelWidth)" }
    var isHiDPI: Bool { pixelWidth >= width * 2 }
    var label: String { "\(width) × \(height)" }
}

/// Choosing and ordering the resolutions a display offers. Pure, so the
/// filtering can be tested without a monitor attached.
enum DisplayModesSupport {
    /// Narrows a raw mode list to what is worth showing: one entry per point
    /// size, preferring the HiDPI variant and the highest refresh rate,
    /// ordered small to large so a slider runs the natural way.
    static func selectable(_ modes: [DisplayResolution], hiDPIOnly: Bool,
                           keeping current: DisplayResolution? = nil) -> [DisplayResolution] {
        var best: [String: DisplayResolution] = [:]
        for mode in modes where !hiDPIOnly || mode.isHiDPI || mode.isNative {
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
        return thinned(ordered, keeping: current)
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

    /// The index a slider should sit at for the mode currently in use, or the
    /// nearest one when the active mode was filtered out of the list.
    static func index(of current: DisplayResolution?, in list: [DisplayResolution]) -> Int {
        guard let current, !list.isEmpty else { return 0 }
        if let exact = list.firstIndex(where: { $0.width == current.width && $0.height == current.height }) {
            return exact
        }
        let distances = list.enumerated().map { ($0.offset, abs($0.element.width - current.width)) }
        return distances.min { $0.1 < $1.1 }?.0 ?? 0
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
