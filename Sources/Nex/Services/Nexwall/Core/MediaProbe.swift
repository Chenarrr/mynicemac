import AVFoundation
import CoreGraphics
import Foundation
import ImageIO

public enum MediaProbeError: Error, Equatable {
    case noVideoTrack
    case unreadableImage
    case unsupportedFile
}

/// Reads geometry from a video or a still, without decoding more than a header.
public enum MediaProbe {
    public static func probe(_ url: URL) async throws -> MediaAsset {
        switch MediaKind.of(url) {
        case .video: try await probeVideo(url)
        case .image: try probeImage(url)
        case nil: throw MediaProbeError.unsupportedFile
        }
    }

    static func probeVideo(_ url: URL) async throws -> MediaAsset {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw MediaProbeError.noVideoTrack
        }
        let natural = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let oriented = natural.applying(transform)
        let duration = try await asset.load(.duration).seconds
        let descriptions = try await track.load(.formatDescriptions)

        // The transfer function is what separates an HDR file from an SDR one; without it
        // an HLG source is silently flattened by the transcode.
        let transfer = descriptions.first.flatMap {
            CMFormatDescriptionGetExtension(
                $0, extensionKey: kCMFormatDescriptionExtension_TransferFunction) as? String
        }

        return MediaAsset(url: url,
                          kind: .video,
                          pixelWidth: Int(abs(oriented.width).rounded()),
                          pixelHeight: Int(abs(oriented.height).rounded()),
                          duration: duration.isFinite ? duration : 0,
                          codec: codecName(descriptions.first),
                          colorProfile: ColorProfile(transferFunction: transfer))
    }

    /// Reads pixel dimensions from the image header only — no full decode.
    static func probeImage(_ url: URL) throws -> MediaAsset {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
                  as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else {
            throw MediaProbeError.unreadableImage
        }

        // Orientation 5–8 mean the stored pixels are rotated 90°, so swap the axes.
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        let rotated = orientation >= 5
        let type = CGImageSourceGetType(source) as String? ?? "image"

        return MediaAsset(url: url,
                          kind: .image,
                          pixelWidth: rotated ? height : width,
                          pixelHeight: rotated ? width : height,
                          duration: 0,
                          codec: type.split(separator: ".").last.map(String.init) ?? "image")
    }

    /// True when AVFoundation can actually open and play the file.
    ///
    /// `FileManager.fileExists` is not enough: a truncated movie missing its moov atom is
    /// present on disk, has a plausible size, and fails only when something tries to play
    /// it — which is far too late for a wallpaper.
    public static func isPlayable(_ url: URL) async throws -> Bool {
        switch MediaKind.of(url) {
        case .image:
            return CGImageSourceCreateWithURL(url as CFURL, nil) != nil
        case .video:
            let asset = AVURLAsset(url: url)
            guard let playable = try? await asset.load(.isPlayable), playable else { return false }
            guard let duration = try? await asset.load(.duration), duration.seconds > 0 else {
                return false
            }
            return !((try? await asset.loadTracks(withMediaType: .video))?.isEmpty ?? true)
        case nil:
            return false
        }
    }

    /// Turns a CMFormatDescription's four-character subtype into "hvc1", "avc1", …
    static func codecName(_ description: CMFormatDescription?) -> String {
        guard let description else { return "unknown" }
        let raw = CMFormatDescriptionGetMediaSubType(description)
        let bytes = [
            UInt8(truncatingIfNeeded: raw >> 24),
            UInt8(truncatingIfNeeded: raw >> 16),
            UInt8(truncatingIfNeeded: raw >> 8),
            UInt8(truncatingIfNeeded: raw),
        ]
        return (String(bytes: bytes, encoding: .ascii) ?? "unknown")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
