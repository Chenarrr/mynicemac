import AVFoundation
import Foundation
import Testing
@testable import NexwallCore

@Test(.needsVideoEncoder) func probeReadsGeometryAndDuration() async throws {
    let url = SyntheticVideo.scratchURL("probe")
    try await SyntheticVideo.make(width: 640, height: 360, seconds: 1.0, at: url)
    defer { try? FileManager.default.removeItem(at: url) }

    let asset = try await MediaProbe.probe(url)
    #expect(asset.pixelWidth == 640)
    #expect(asset.pixelHeight == 360)
    #expect(asset.duration > 0.9 && asset.duration < 1.2)
    #expect(abs(asset.aspect - 16.0 / 9.0) < 0.01)
    #expect(asset.codec == "avc1")
}

@Test func probeRejectsFileWithoutVideoTrack() async {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("nexwall-not-a-video-\(UUID().uuidString).mov")
    try? Data("nonsense".utf8).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }

    await #expect(throws: (any Error).self) {
        _ = try await MediaProbe.probe(url)
    }
}

@Test(.needsVideoEncoder) func rendersExactOutputGeometryAsHEVC() async throws {
    let source = SyntheticVideo.scratchURL("src")
    let output = SyntheticVideo.scratchURL("dst")
    try await SyntheticVideo.make(width: 1280, height: 720, seconds: 1.0, at: source)
    defer {
        try? FileManager.default.removeItem(at: source)
        try? FileManager.default.removeItem(at: output)
    }

    let target = DisplayTarget(id: 1, name: "uw", pixelWidth: 688, pixelHeight: 288)
    let probed = try await MediaProbe.probe(source)
    let plan = RenderPlan.plan(asset: probed, for: target)

    try await Transcoder().render(source: source, plan: plan, to: output)

    let rendered = try await MediaProbe.probe(output)
    #expect(rendered.pixelWidth == 688)
    #expect(rendered.pixelHeight == 288)
    #expect(rendered.codec == "hvc1")
}

@Test(.needsVideoEncoder) func renderedOutputIsTenBitBT709() async throws {
    let source = SyntheticVideo.scratchURL("src10")
    let output = SyntheticVideo.scratchURL("dst10")
    try await SyntheticVideo.make(width: 640, height: 360, seconds: 0.5, at: source)
    defer {
        try? FileManager.default.removeItem(at: source)
        try? FileManager.default.removeItem(at: output)
    }

    // Deliberately not the source geometry: an identity plan is copied through without
    // being encoded, and this test is about what the *encoder* tags its output with.
    let target = DisplayTarget(id: 1, name: "t", pixelWidth: 640, pixelHeight: 300)
    let probed = try await MediaProbe.probe(source)
    try await Transcoder().render(source: source,
                                  plan: RenderPlan.plan(asset: probed, for: target),
                                  to: output)

    let track = try await AVURLAsset(url: output).loadTracks(withMediaType: .video).first
    let description = try await track?.load(.formatDescriptions).first
    let extensions = description.flatMap {
        CMFormatDescriptionGetExtensions($0) as? [String: Any]
    }
    let primaries = extensions?[kCMFormatDescriptionExtension_ColorPrimaries as String] as? String
    #expect(primaries == (kCMFormatDescriptionColorPrimaries_ITU_R_709_2 as String))
}

@Test(.needsVideoEncoder) func loopsSourceToReachMinimumDuration() async throws {
    let source = SyntheticVideo.scratchURL("loopsrc")
    let output = SyntheticVideo.scratchURL("loopdst")
    try await SyntheticVideo.make(width: 320, height: 180, seconds: 1.0, at: source)
    defer {
        try? FileManager.default.removeItem(at: source)
        try? FileManager.default.removeItem(at: output)
    }

    let target = DisplayTarget(id: 1, name: "t", pixelWidth: 320, pixelHeight: 180)
    let probed = try await MediaProbe.probe(source)
    let plan = RenderPlan.plan(asset: probed, for: target)

    try await Transcoder().render(source: source, plan: plan, minimumDuration: 3.0, to: output)

    let rendered = try await MediaProbe.probe(output)
    #expect(rendered.duration >= 2.9)
}

@Test(.needsVideoEncoder) func reportsProgressToCompletion() async throws {
    let source = SyntheticVideo.scratchURL("progsrc")
    let output = SyntheticVideo.scratchURL("progdst")
    try await SyntheticVideo.make(width: 320, height: 180, seconds: 0.5, at: source)
    defer {
        try? FileManager.default.removeItem(at: source)
        try? FileManager.default.removeItem(at: output)
    }

    let target = DisplayTarget(id: 1, name: "t", pixelWidth: 320, pixelHeight: 180)
    let probed = try await MediaProbe.probe(source)
    let box = Box()
    try await Transcoder().render(source: source,
                                  plan: RenderPlan.plan(asset: probed, for: target),
                                  minimumDuration: 1.5,
                                  to: output) { value in box.record(value) }

    #expect(box.last == 1.0)
    #expect(box.count >= 2)
}

@Test(.needsVideoEncoder) func generatesThumbnail() async throws {
    let source = SyntheticVideo.scratchURL("thumb")
    try await SyntheticVideo.make(width: 1280, height: 720, seconds: 1.0, at: source)
    defer { try? FileManager.default.removeItem(at: source) }

    let image = try await Transcoder().thumbnail(of: source, maxPixel: 320)
    #expect(image.width <= 320)
    #expect(image.width > 0)
}

/// Collects progress callbacks from the transcoder's executor.
private final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Double] = []

    func record(_ value: Double) {
        lock.lock()
        values.append(value)
        lock.unlock()
    }

    var last: Double? {
        lock.lock()
        defer { lock.unlock() }
        return values.last
    }

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return values.count
    }
}

@Test(.needsVideoEncoder) func identityRenderKeepsTheSourceCodecAndDuration() async throws {
    let source = SyntheticVideo.scratchURL("identity-source")
    try await SyntheticVideo.make(width: 640, height: 360, seconds: 1.0, at: source)
    defer { try? FileManager.default.removeItem(at: source) }
    let output = SyntheticVideo.scratchURL("identity-output")
    defer { try? FileManager.default.removeItem(at: output) }

    let target = DisplayTarget(id: 1, name: "T", pixelWidth: 640, pixelHeight: 360)
    let probed = try await MediaProbe.probe(source)
    let plan = RenderPlan.plan(asset: probed, for: target)
    #expect(plan.isIdentity == true)

    try await Transcoder().render(source: source, plan: plan, to: output)

    let rendered = try await MediaProbe.probe(output)
    #expect(rendered.pixelWidth == 640)
    #expect(rendered.pixelHeight == 360)
    #expect(abs(rendered.duration - probed.duration) < 0.1)
    // Passthrough: the samples were copied, not decoded and re-encoded as HEVC.
    #expect(rendered.codec == "avc1")
}

@Test func loopCountCoversTheRequiredDuration() {
    #expect(Transcoder.loopCount(sourceDuration: 20, minimumDuration: 300) == 15)
    #expect(Transcoder.loopCount(sourceDuration: 20, minimumDuration: 0) == 1)
    #expect(Transcoder.loopCount(sourceDuration: 20, minimumDuration: 20) == 1)
    #expect(Transcoder.loopCount(sourceDuration: 20, minimumDuration: 21) == 2)
    #expect(Transcoder.loopCount(sourceDuration: 0, minimumDuration: 10) >= 1)
}
