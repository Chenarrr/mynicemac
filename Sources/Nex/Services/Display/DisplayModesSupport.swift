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
    static func selectable(_ modes: [DisplayResolution], hiDPIOnly: Bool) -> [DisplayResolution] {
        var best: [String: DisplayResolution] = [:]
        for mode in modes where !hiDPIOnly || mode.isHiDPI {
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
        return best.values.sorted {
            ($0.width, $0.height) < ($1.width, $1.height)
        }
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
