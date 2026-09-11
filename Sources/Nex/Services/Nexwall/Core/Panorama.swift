import Foundation

/// A display as the arrangement sees it: where it sits and how big it is, in pixels.
public struct PanoramaDisplay: Hashable, Sendable {
    public let id: UInt32
    public let originX: Int
    public let originY: Int
    public let pixelWidth: Int
    public let pixelHeight: Int

    public init(id: UInt32, originX: Int, originY: Int, pixelWidth: Int, pixelHeight: Int) {
        self.id = id
        self.originX = originX
        self.originY = originY
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

/// The part of the source one display shows, in 0…1 of the source frame.
public struct PanoramaSlice: Hashable, Sendable, Codable {
    public let originX: Double
    public let width: Double

    public init(originX: Double, width: Double) {
        self.originX = originX
        self.width = width
    }
}

/// Cuts one source across a row of displays.
///
/// Slices are proportional to pixel width and laid out left to right in arrangement
/// order — physical gaps between monitors are desk space, not missing pixels, so the
/// image stays continuous across the bezels rather than jumping.
public enum PanoramaLayout {
    public static func slices(for displays: [PanoramaDisplay]) -> [UInt32: PanoramaSlice] {
        let ordered = displays.sorted { $0.originX < $1.originX }
        let total = ordered.reduce(0) { $0 + $1.pixelWidth }
        guard total > 0 else { return [:] }

        var result: [UInt32: PanoramaSlice] = [:]
        var cursor = 0
        for display in ordered {
            result[display.id] = PanoramaSlice(originX: Double(cursor) / Double(total),
                                               width: Double(display.pixelWidth) / Double(total))
            cursor += display.pixelWidth
        }
        return result
    }
}
