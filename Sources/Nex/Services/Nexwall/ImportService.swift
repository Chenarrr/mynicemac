import AppKit
import Foundation
import UniformTypeIdentifiers

/// Turns one source file into the display-native variants Nexwall shows.
struct ImportService: Sendable {
    let transcoder = Transcoder()
    let stills = StillRenderer()

    static var variantsDirectory: URL {
        PreferencesStore.supportDirectory.appendingPathComponent("variants")
    }

    static var thumbnailsDirectory: URL {
        PreferencesStore.supportDirectory.appendingPathComponent("thumbnails")
    }

    /// Renders one variant per *distinct* display geometry — two identical monitors share
    /// a file rather than encoding the same pixels twice.
    func makeVariants(for asset: MediaAsset,
                      targets: [DisplayTarget],
                      styles: [UInt32: VariantStyle] = [:],
                      progress: @Sendable @escaping (Double) -> Void) async throws
        -> [(target: DisplayTarget, style: VariantStyle, url: URL)] {
        let directory = Self.variantsDirectory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        func style(_ target: DisplayTarget) -> VariantStyle { styles[target.id] ?? VariantStyle() }
        func key(_ target: DisplayTarget) -> String {
            Library.key(target.pixelWidth, target.pixelHeight, style: style(target))
        }

        // One render per distinct output, not per display: two identical monitors cut the
        // same way share a file, but two cut differently do not.
        var distinct: [DisplayTarget] = []
        for target in targets where !distinct.contains(where: { key($0) == key(target) }) {
            distinct.append(target)
        }

        let count = distinct.count
        var rendered: [String: URL] = [:]

        for (index, target) in distinct.enumerated() {
            let variant = style(target)
            let plan = variant.span.map {
                RenderPlan.plan(asset: asset, for: target, slice: $0,
                                targetSupportsHDR: target.supportsHDR)
            } ?? RenderPlan.plan(asset: asset, for: target,
                                 fit: variant.fit, anchor: variant.anchor,
                                 targetSupportsHDR: target.supportsHDR)
            let name = "\(asset.id.uuidString)-\(key(target))"

            switch asset.kind {
            case .video:
                let output = directory.appendingPathComponent("\(name).mov")
                try await transcoder.render(source: asset.url, plan: plan, to: output) { inner in
                    progress((Double(index) + inner) / Double(count))
                }
                rendered[key(target)] = output
            case .image:
                let output = directory.appendingPathComponent("\(name).png")
                try stills.render(source: asset.url, plan: plan, to: output)
                rendered[key(target)] = output
                progress(Double(index + 1) / Double(count))
            }
        }

        progress(1.0)
        return targets.compactMap { target in
            rendered[key(target)].map { (target, style(target), $0) }
        }
    }

    /// Thumbnail for the library list. Failure is not fatal.
    func makeThumbnail(for asset: MediaAsset) async -> URL? {
        do {
            let directory = Self.thumbnailsDirectory
            try FileManager.default.createDirectory(at: directory,
                                                    withIntermediateDirectories: true)
            let url = directory.appendingPathComponent("\(asset.id.uuidString).png")

            switch asset.kind {
            case .video:
                let image = try await transcoder.thumbnail(of: asset.url, maxPixel: 900)
                guard let data = NSBitmapImageRep(cgImage: image)
                    .representation(using: .png, properties: [:]) else { return nil }
                try data.write(to: url, options: .atomic)
            case .image:
                // Downscale the still itself rather than copying a possibly huge original.
                let thumbTarget = DisplayTarget(id: 0, name: "thumb",
                                                pixelWidth: 900,
                                                pixelHeight: max(1, Int(900 / asset.aspect)))
                try stills.render(source: asset.url,
                                  plan: RenderPlan.plan(asset: asset, for: thumbTarget),
                                  to: url)
            }
            return url
        } catch {
            return nil
        }
    }

    static var acceptedTypes: [UTType] { MediaKind.acceptedTypes }
}
