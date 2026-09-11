/// A display Nexwall can draw on, measured in backing-store pixels.
public struct DisplayTarget: Hashable, Sendable, Identifiable {
    public let id: UInt32
    public let name: String
    public let pixelWidth: Int
    public let pixelHeight: Int
    /// Whether this panel has extended dynamic range headroom. Decides whether an HDR
    /// source keeps its tagging or is tone-mapped on the way in.
    public let supportsHDR: Bool

    public init(id: UInt32, name: String, pixelWidth: Int, pixelHeight: Int,
                supportsHDR: Bool = false) {
        self.id = id
        self.name = name
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.supportsHDR = supportsHDR
    }

    public var aspect: Double {
        pixelHeight > 0 ? Double(pixelWidth) / Double(pixelHeight) : 16.0 / 9.0
    }

    public var pixelCount: Int { pixelWidth * pixelHeight }

    public var geometryKey: String { "\(pixelWidth)x\(pixelHeight)" }

    /// "3440 × 1440" — for display in the UI.
    public var resolutionLabel: String { "\(pixelWidth) × \(pixelHeight)" }
}
