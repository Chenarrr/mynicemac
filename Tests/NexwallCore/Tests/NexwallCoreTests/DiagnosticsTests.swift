import Foundation
import Testing
@testable import NexwallCore

private let report = DiagnosticsReport(
    version: "1.1.0",
    systemVersion: "26.5.2",
    displays: [DisplayTarget(id: 1, name: "Chenar's Studio Display",
                             pixelWidth: 5120, pixelHeight: 2880, supportsHDR: true)],
    entryCount: 12,
    variantCount: 31,
    variantBytes: 2_400_000_000,
    rules: PlaybackRules(),
    lockScreenReplacements: 1)

@Test func reportNamesTheGeometryNotTheFiles() {
    let text = Diagnostics.text(for: report)
    #expect(text.contains("5120 × 2880"))
    #expect(text.contains("12 entries"))
    #expect(text.contains("31 variants"))
    #expect(text.contains("1.1.0"))
    #expect(text.contains("HDR"))
}

@Test func reportNeverContainsAPathOrADisplayName() {
    let text = Diagnostics.text(for: report)
    #expect(!text.contains("/Users/"))
    #expect(!text.contains(NSHomeDirectory()))
    // A display name is a person's name often enough to leave it out entirely.
    #expect(!text.contains("Chenar"))
}
