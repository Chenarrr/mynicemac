import Foundation
import UniformTypeIdentifiers

/// What kind of wallpaper a file is. Images cost nothing to display, videos decode.
public enum MediaKind: String, Codable, Sendable, CaseIterable {
    case video
    case image

    /// Decided by the file's UTI, not its extension spelling.
    public static func of(_ url: URL) -> MediaKind? {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else {
            return nil
        }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        if type.conforms(to: .image) { return .image }
        return nil
    }

    public var label: String { self == .video ? "Video" : "Image" }

    /// Everything the open panel and drop target accept.
    public static var acceptedTypes: [UTType] {
        [.movie, .video, .mpeg4Movie, .quickTimeMovie, .image, .png, .jpeg, .heic, .webP]
    }
}

/// A wallpaper source — video or still — with the geometry Nexwall needs to place it.
public struct MediaAsset: Hashable, Sendable, Identifiable {
    public let id: UUID
    public let url: URL
    public let kind: MediaKind
    public let pixelWidth: Int
    public let pixelHeight: Int
    /// Zero for images.
    public let duration: Double
    public let codec: String
    /// How the source encodes light. Carried through the render so an HDR wallpaper stays
    /// HDR next to Apple's own aerials.
    public let colorProfile: ColorProfile

    public init(id: UUID = UUID(), url: URL, kind: MediaKind = .video,
                pixelWidth: Int, pixelHeight: Int, duration: Double, codec: String,
                colorProfile: ColorProfile = .sdr709) {
        self.id = id
        self.url = url
        self.kind = kind
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.duration = duration
        self.codec = codec
        self.colorProfile = colorProfile
    }

    public var aspect: Double {
        pixelHeight > 0 ? Double(pixelWidth) / Double(pixelHeight) : 16.0 / 9.0
    }

    public var pixelCount: Int { pixelWidth * pixelHeight }

    public var resolutionLabel: String { "\(pixelWidth) × \(pixelHeight)" }
}
