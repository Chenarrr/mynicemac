import Foundation

/// How to turn one source video into one display-native variant.
///
/// The output is always exactly the display's pixel size, so nothing scales at
/// playback time. By default the source is scaled to *cover* that size and cropped.
public struct RenderPlan: Equatable, Sendable {
    /// How the source meets the display.
    public enum Fit: String, Codable, Sendable, CaseIterable {
        /// Cover the display and crop the overflow. The default.
        case fill
        /// Fit the whole frame inside and letterbox the rest. Nothing is ever cut off.
        case contain

        public var label: String { self == .fill ? "Fill" : "Fit" }
    }

    /// Which part of the frame survives a crop.
    public enum Anchor: String, Codable, Sendable, CaseIterable {
        case center, top, bottom, leading, trailing

        public var label: String {
            switch self {
            case .center: "Center"
            case .top: "Top"
            case .bottom: "Bottom"
            case .leading: "Left"
            case .trailing: "Right"
            }
        }
    }

    public let outputWidth: Int
    public let outputHeight: Int
    public let scaledWidth: Int
    public let scaledHeight: Int
    public let cropX: Int
    public let cropY: Int
    /// Where the scaled frame sits inside the output when it does not fill it. Zero for
    /// `.fill`; the black bars of a `.contain` render live here.
    public let letterboxX: Int
    public let letterboxY: Int
    public let bitrate: Int
    public let isUpscale: Bool
    public let colorProfile: ColorProfile
    /// True when the output keeps the source's HDR tagging. False tone-maps to bt.709.
    public let preservesHDR: Bool

    /// Bits per pixel per second. 4.5 keeps HEVC clean on flat gradients without
    /// spending 35 Mbps on a wallpaper.
    static let bitsPerPixelPerSecond = 4.5
    static let minBitrate = 6_000_000
    static let maxBitrate = 30_000_000

    public init(outputWidth: Int, outputHeight: Int, scaledWidth: Int, scaledHeight: Int,
                cropX: Int, cropY: Int, bitrate: Int, isUpscale: Bool,
                letterboxX: Int = 0, letterboxY: Int = 0,
                colorProfile: ColorProfile = .sdr709, preservesHDR: Bool = false) {
        self.outputWidth = outputWidth
        self.outputHeight = outputHeight
        self.scaledWidth = scaledWidth
        self.scaledHeight = scaledHeight
        self.cropX = cropX
        self.cropY = cropY
        self.letterboxX = letterboxX
        self.letterboxY = letterboxY
        self.bitrate = bitrate
        self.isUpscale = isUpscale
        self.colorProfile = colorProfile
        self.preservesHDR = preservesHDR
    }

    /// True when the source is already exactly the output: nothing to scale, nothing to
    /// crop, nothing to re-tag. Re-encoding an identity plan spends minutes of hardware
    /// encode to produce a slightly worse copy of the input.
    public var isIdentity: Bool {
        scaledWidth == outputWidth && scaledHeight == outputHeight
            && cropX == 0 && cropY == 0 && letterboxX == 0 && letterboxY == 0
            && !isUpscale && (!colorProfile.isHDR || preservesHDR)
    }

    public static func plan(asset: MediaAsset,
                            for target: DisplayTarget,
                            fit: Fit = .fill,
                            anchor: Anchor = .center,
                            targetSupportsHDR: Bool = false) -> RenderPlan {
        let safeWidth = max(asset.pixelWidth, 1)
        let safeHeight = max(asset.pixelHeight, 1)
        let widthRatio = Double(target.pixelWidth) / Double(safeWidth)
        let heightRatio = Double(target.pixelHeight) / Double(safeHeight)
        let scale = fit == .fill ? max(widthRatio, heightRatio) : min(widthRatio, heightRatio)
        let scaledW = even(Double(safeWidth) * scale)
        let scaledH = even(Double(safeHeight) * scale)

        let overflowX = scaledW - target.pixelWidth
        let overflowY = scaledH - target.pixelHeight

        return RenderPlan(
            outputWidth: target.pixelWidth,
            outputHeight: target.pixelHeight,
            scaledWidth: scaledW,
            scaledHeight: scaledH,
            cropX: offset(overflowX, anchor, isVertical: false),
            cropY: offset(overflowY, anchor, isVertical: true),
            bitrate: bitrate(for: target),
            isUpscale: asset.pixelCount < target.pixelCount,
            letterboxX: max(0, (target.pixelWidth - scaledW) / 2),
            letterboxY: max(0, (target.pixelHeight - scaledH) / 2),
            colorProfile: asset.colorProfile,
            preservesHDR: asset.colorProfile.isHDR && targetSupportsHDR)
    }

    /// One display's share of a source spanning the whole arrangement.
    ///
    /// The source covers the *arrangement*, not this screen, so the image continues
    /// across the bezels instead of restarting on each panel.
    public static func plan(asset: MediaAsset,
                            for target: DisplayTarget,
                            slice: PanoramaSlice,
                            targetSupportsHDR: Bool = false) -> RenderPlan {
        let safeWidth = max(asset.pixelWidth, 1)
        let safeHeight = max(asset.pixelHeight, 1)
        let spanWidth = Int((Double(target.pixelWidth) / max(slice.width, 0.0001)).rounded())
        let spanHeight = target.pixelHeight

        let scale = max(Double(spanWidth) / Double(safeWidth),
                        Double(spanHeight) / Double(safeHeight))
        let scaledW = even(Double(safeWidth) * scale)
        let scaledH = even(Double(safeHeight) * scale)

        // Centre the arrangement in the scaled source, then step to this display's slice.
        let sliceOrigin = Int((slice.originX * Double(spanWidth)).rounded())
        let cropX = max(0, (scaledW - spanWidth) / 2) + sliceOrigin

        return RenderPlan(
            outputWidth: target.pixelWidth,
            outputHeight: target.pixelHeight,
            scaledWidth: scaledW,
            scaledHeight: scaledH,
            cropX: cropX,
            cropY: max(0, (scaledH - spanHeight) / 2),
            bitrate: bitrate(for: target),
            isUpscale: asset.pixelWidth < spanWidth,
            colorProfile: asset.colorProfile,
            preservesHDR: asset.colorProfile.isHDR && targetSupportsHDR)
    }

    private static func bitrate(for target: DisplayTarget) -> Int {
        let raw = Double(target.pixelCount) * bitsPerPixelPerSecond
        return min(max(Int(raw), minBitrate), maxBitrate)
    }

    /// Where the crop window sits inside the overflow. CoreImage's origin is bottom-left,
    /// so "top" means cropping the bottom away — the whole overflow.
    private static func offset(_ overflow: Int, _ anchor: Anchor, isVertical: Bool) -> Int {
        guard overflow > 0 else { return 0 }
        switch (anchor, isVertical) {
        case (.top, true): return overflow
        case (.bottom, true): return 0
        case (.leading, false): return 0
        case (.trailing, false): return overflow
        default: return overflow / 2
        }
    }

    /// Video encoders want even dimensions for 4:2:0 chroma.
    private static func even(_ value: Double) -> Int {
        let rounded = Int(value.rounded())
        return rounded % 2 == 0 ? rounded : rounded + 1
    }

    /// Rough size estimate in bytes for a clip of the given length.
    public func estimatedBytes(forSeconds seconds: Double) -> Int {
        Int(Double(bitrate) / 8.0 * seconds)
    }
}
