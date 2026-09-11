import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum StillRenderError: Error {
    case unreadableImage
    case encodeFailed
}

/// Cuts a still image to a display's exact pixel size, using the same cover-and-crop
/// geometry as video variants.
///
/// Images cost nothing to display once sized — the window just holds them in a layer —
/// so this runs in well under a second and there is no per-frame decode afterwards.
public struct StillRenderer: Sendable {
    private let context: CIContext

    public init() {
        context = CIContext(options: [
            .useSoftwareRenderer: false,
            .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB) as Any,
        ])
    }

    public func render(source: URL, plan: RenderPlan, to output: URL) throws {
        guard let image = CIImage(contentsOf: source, options: [.applyOrientationProperty: true])
        else {
            throw StillRenderError.unreadableImage
        }

        let extent = image.extent
        guard extent.width > 0, extent.height > 0 else { throw StillRenderError.unreadableImage }

        let fitted = Transcoder.fit(image, to: plan)

        try FileManager.default.createDirectory(at: output.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: output)

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw StillRenderError.encodeFailed
        }
        // HEIF would be smaller, but PNG decodes everywhere and a wallpaper is written once.
        try context.writePNGRepresentation(of: fitted,
                                          to: output,
                                          format: .RGBA8,
                                          colorSpace: colorSpace)
    }
}
