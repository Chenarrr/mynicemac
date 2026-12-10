import AVFoundation
import CoreVideo
import Foundation
import Testing
@testable import NexwallCore

@Test func transferFunctionDecidesTheProfile() {
    #expect(ColorProfile(transferFunction: "ITU_R_2100_HLG") == .hlg2020)
    #expect(ColorProfile(transferFunction: "SMPTE_ST_2084_PQ") == .pq2020)
    #expect(ColorProfile(transferFunction: "ITU_R_709_2") == .sdr709)
    #expect(ColorProfile(transferFunction: nil) == .sdr709)
}

@Test func hdrEncodesWithMatchingTags() {
    let properties = ColorProfile.hlg2020.encoderProperties(preservingHDR: true)
    #expect(properties[AVVideoColorPrimariesKey] as? String
            == AVVideoColorPrimaries_ITU_R_2020)
    #expect(properties[AVVideoTransferFunctionKey] as? String
            == AVVideoTransferFunction_ITU_R_2100_HLG)
    #expect(ColorProfile.pq2020.encoderProperties(preservingHDR: true)[
        AVVideoTransferFunctionKey] as? String == AVVideoTransferFunction_SMPTE_ST_2084_PQ)
}

@Test func hdrToneMapsDownWhenPreservationIsOff() {
    let properties = ColorProfile.pq2020.encoderProperties(preservingHDR: false)
    #expect(properties[AVVideoTransferFunctionKey] as? String
            == AVVideoTransferFunction_ITU_R_709_2)
    #expect(properties[AVVideoColorPrimariesKey] as? String
            == AVVideoColorPrimaries_ITU_R_709_2)
}

@Test func tenBitPixelFormatOnlyForHDR() {
    #expect(ColorProfile.sdr709.pixelFormat == kCVPixelFormatType_32BGRA)
    #expect(ColorProfile.hlg2020.pixelFormat
            == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
    #expect(ColorProfile.sdr709.isHDR == false)
    #expect(ColorProfile.pq2020.isHDR == true)
}

@Test func planCarriesTheSourceProfileAndOnlyKeepsHDRWhenTheDisplayCan() {
    let hdr = MediaAsset(url: URL(fileURLWithPath: "/tmp/a.mov"),
                         pixelWidth: 3840, pixelHeight: 2160, duration: 30, codec: "hvc1",
                         colorProfile: .hlg2020)
    let target = DisplayTarget(id: 1, name: "T", pixelWidth: 3840, pixelHeight: 2160)
    #expect(RenderPlan.plan(asset: hdr, for: target, targetSupportsHDR: true).preservesHDR)
    #expect(!RenderPlan.plan(asset: hdr, for: target, targetSupportsHDR: false).preservesHDR)
    #expect(RenderPlan.plan(asset: hdr, for: target).colorProfile == .hlg2020)
}

@Test(.needsVideoEncoder) func hdrSourceStaysHDRThroughTheRender() async throws {
    let source = SyntheticVideo.scratchURL("hlg-source")
    try await SyntheticVideo.make(width: 640, height: 360, seconds: 0.5, at: source, hdr: true)
    defer { try? FileManager.default.removeItem(at: source) }

    let probed = try await MediaProbe.probe(source)
    #expect(probed.colorProfile == .hlg2020)

    let output = SyntheticVideo.scratchURL("hlg-output")
    defer { try? FileManager.default.removeItem(at: output) }
    // Not the source geometry, so this is a real encode rather than a passthrough copy.
    let target = DisplayTarget(id: 1, name: "T", pixelWidth: 640, pixelHeight: 300)
    let plan = RenderPlan.plan(asset: probed, for: target, targetSupportsHDR: true)
    #expect(plan.preservesHDR)

    try await Transcoder().render(source: source, plan: plan, to: output)
    #expect(try await MediaProbe.probe(output).colorProfile == .hlg2020)
}

@Test(.needsVideoEncoder) func hdrSourceIsToneMappedForAnSDRDisplay() async throws {
    let source = SyntheticVideo.scratchURL("hlg-sdr-source")
    try await SyntheticVideo.make(width: 640, height: 360, seconds: 0.5, at: source, hdr: true)
    defer { try? FileManager.default.removeItem(at: source) }
    let output = SyntheticVideo.scratchURL("hlg-sdr-output")
    defer { try? FileManager.default.removeItem(at: output) }

    let probed = try await MediaProbe.probe(source)
    let target = DisplayTarget(id: 1, name: "T", pixelWidth: 640, pixelHeight: 300)
    let plan = RenderPlan.plan(asset: probed, for: target, targetSupportsHDR: false)
    #expect(!plan.preservesHDR)

    try await Transcoder().render(source: source, plan: plan, to: output)
    #expect(try await MediaProbe.probe(output).colorProfile == .sdr709)
}
