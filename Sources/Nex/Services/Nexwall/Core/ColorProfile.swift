import AVFoundation
import CoreVideo
import Foundation

/// How a video's light is encoded. Nexwall keeps this end to end: a wallpaper next to
/// Apple's own HDR aerials must not be the one flat rectangle on the screen.
public enum ColorProfile: String, Codable, Sendable, CaseIterable {
    case sdr709
    case hlg2020
    case pq2020

    public var isHDR: Bool { self != .sdr709 }

    /// From the transfer function stored in the track's format description.
    public init(transferFunction: String?) {
        switch transferFunction {
        case let value? where value.contains("2100_HLG"): self = .hlg2020
        case let value? where value.contains("2084"): self = .pq2020
        default: self = .sdr709
        }
    }

    /// 10-bit only where it buys something — an SDR wallpaper gains nothing from it and
    /// costs bandwidth on every frame.
    public var pixelFormat: OSType {
        isHDR ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_32BGRA
    }

    /// `AVVideoColorPropertiesKey` for the writer. With `preservingHDR: false` an HDR
    /// source is tagged bt.709 so it tone-maps on the way out instead of looking washed
    /// out on an SDR panel.
    public func encoderProperties(preservingHDR: Bool) -> [String: Any] {
        guard isHDR, preservingHDR else {
            return [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ]
        }
        return [
            AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
            AVVideoTransferFunctionKey: self == .hlg2020
                ? AVVideoTransferFunction_ITU_R_2100_HLG
                : AVVideoTransferFunction_SMPTE_ST_2084_PQ,
            AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020,
        ]
    }

    /// The colour space CoreImage should work in while scaling and cropping.
    public var workingColorSpace: CGColorSpace? {
        switch self {
        case .sdr709: return CGColorSpace(name: CGColorSpace.itur_709)
        case .hlg2020: return CGColorSpace(name: CGColorSpace.itur_2100_HLG)
        case .pq2020: return CGColorSpace(name: CGColorSpace.itur_2100_PQ)
        }
    }
}
