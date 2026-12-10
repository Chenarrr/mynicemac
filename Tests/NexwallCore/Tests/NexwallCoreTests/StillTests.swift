import AppKit
import Foundation
import Testing
@testable import NexwallCore

/// Writes a PNG of an exact pixel size.
///
/// Drawn through CGContext rather than `NSImage.lockFocus`, which renders at the main
/// screen's backing scale and would silently produce a 2x file on a Retina Mac.
private func makePNG(width: Int, height: Int, at url: URL) throws {
    guard let context = CGContext(data: nil, width: width, height: height,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw StillRenderError.encodeFailed }

    context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    // A lighter band, so a crop can be told apart from a squash.
    context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: max(1, height / 4)))

    guard let image = context.makeImage(),
          let data = NSBitmapImageRep(cgImage: image)
              .representation(using: .png, properties: [:]) else {
        throw StillRenderError.encodeFailed
    }
    try data.write(to: url)
}

private func scratch(_ label: String, _ ext: String) -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("nexwall-\(label)-\(UUID().uuidString).\(ext)")
}

@Test func mediaKindIsDetectedFromFileType() {
    #expect(MediaKind.of(URL(fileURLWithPath: "/a/b.mov")) == .video)
    #expect(MediaKind.of(URL(fileURLWithPath: "/a/b.MP4")) == .video)
    #expect(MediaKind.of(URL(fileURLWithPath: "/a/b.png")) == .image)
    #expect(MediaKind.of(URL(fileURLWithPath: "/a/b.jpeg")) == .image)
    #expect(MediaKind.of(URL(fileURLWithPath: "/a/b.heic")) == .image)
    #expect(MediaKind.of(URL(fileURLWithPath: "/a/b.txt")) == nil)
}

@Test func probeReadsImageGeometryWithoutDecoding() async throws {
    let url = scratch("probe", "png")
    try makePNG(width: 1200, height: 800, at: url)
    defer { try? FileManager.default.removeItem(at: url) }

    let asset = try await MediaProbe.probe(url)
    #expect(asset.kind == .image)
    #expect(asset.pixelWidth == 1200)
    #expect(asset.pixelHeight == 800)
    #expect(asset.duration == 0)
    #expect(abs(asset.aspect - 1.5) < 0.001)
}

@Test func probeRejectsUnsupportedFile() async {
    let url = scratch("junk", "txt")
    try? Data("hello".utf8).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }

    await #expect(throws: MediaProbeError.unsupportedFile) {
        _ = try await MediaProbe.probe(url)
    }
}

@Test func stillRendererProducesExactDisplayGeometry() async throws {
    let source = scratch("src", "png")
    let output = scratch("out", "png")
    try makePNG(width: 1200, height: 800, at: source)
    defer {
        try? FileManager.default.removeItem(at: source)
        try? FileManager.default.removeItem(at: output)
    }

    // 3:2 source onto a 21:9 display — must cover and crop, never letterbox.
    let target = DisplayTarget(id: 1, name: "uw", pixelWidth: 860, pixelHeight: 360)
    let asset = try await MediaProbe.probe(source)
    let plan = RenderPlan.plan(asset: asset, for: target)

    try StillRenderer().render(source: source, plan: plan, to: output)

    let rendered = try await MediaProbe.probe(output)
    #expect(rendered.pixelWidth == 860)
    #expect(rendered.pixelHeight == 360)
    #expect(rendered.kind == .image)
}

@Test func stillRendererFailsLoudlyOnUnreadableSource() {
    let source = scratch("bad", "png")
    try? Data("not a png".utf8).write(to: source)
    defer { try? FileManager.default.removeItem(at: source) }

    let target = DisplayTarget(id: 1, name: "t", pixelWidth: 100, pixelHeight: 100)
    let asset = MediaAsset(url: source, kind: .image,
                           pixelWidth: 100, pixelHeight: 100, duration: 0, codec: "png")
    #expect(throws: (any Error).self) {
        try StillRenderer().render(source: source,
                                   plan: RenderPlan.plan(asset: asset, for: target),
                                   to: scratch("out", "png"))
    }
}

@Test func libraryTracksKindPerEntry() {
    let videoID = UUID()
    let imageID = UUID()
    let library = Library(entries: [
        LibraryEntry(id: videoID, displayName: "Clip",
                     originalURL: URL(fileURLWithPath: "/v/a.mov"), kind: .video),
        LibraryEntry(id: imageID, displayName: "Shot",
                     originalURL: URL(fileURLWithPath: "/v/b.png"), kind: .image),
    ])
    #expect(library.entry(videoID)?.kind == .video)
    #expect(library.entry(imageID)?.kind == .image)
}

@Test func libraryEntriesWithoutKindDecodeAsVideo() throws {
    // Files written before image support existed must still load.
    let json = """
    {"entries":[{"id":"\(UUID().uuidString)","displayName":"Old",
    "originalURL":"file:///v/old.mov","variants":{},"sourceWidth":1920,
    "sourceHeight":1080,"sourceDuration":10}]}
    """.data(using: .utf8)!
    let library = try JSONDecoder().decode(Library.self, from: json)
    #expect(library.entries.first?.kind == .video)
}

@Test func truncatedMovieIsNotPlayable() async throws {
    // A partial encode: plausible size, no moov atom. This is exactly what a mid-render
    // quit used to leave behind, and what silently became a black wallpaper.
    let url = scratch("truncated", "mov")
    try Data(repeating: 0x00, count: 64 * 1024).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }

    #expect(try await MediaProbe.isPlayable(url) == false)
}

@Test(.needsVideoEncoder) func renderedVariantIsPlayable() async throws {
    let source = SyntheticVideo.scratchURL("playable-src")
    let output = SyntheticVideo.scratchURL("playable-out")
    try await SyntheticVideo.make(width: 640, height: 360, seconds: 0.6, at: source)
    defer {
        try? FileManager.default.removeItem(at: source)
        try? FileManager.default.removeItem(at: output)
    }

    let target = DisplayTarget(id: 1, name: "t", pixelWidth: 480, pixelHeight: 270)
    let asset = try await MediaProbe.probe(source)
    try await Transcoder().render(source: source,
                                  plan: RenderPlan.plan(asset: asset, for: target),
                                  to: output)

    #expect(try await MediaProbe.isPlayable(output) == true)
    // And no scratch file is left next to it.
    let leftovers = try FileManager.default
        .contentsOfDirectory(atPath: output.deletingLastPathComponent().path)
        .filter { $0.hasSuffix(".partial") }
    #expect(leftovers.isEmpty)
}

@Test func aPlayableImageIsRecognised() async throws {
    let url = scratch("ok", "png")
    try makePNG(width: 64, height: 64, at: url)
    defer { try? FileManager.default.removeItem(at: url) }
    #expect(try await MediaProbe.isPlayable(url) == true)
}
