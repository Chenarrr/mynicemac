import Foundation
import Testing
@testable import NexwallCore

/// Opt-in: `make bench`. Encoding real video is far too slow for the normal suite, but
/// the numbers are the only way to know the fast lanes are still fast.
private let benchmarking = ProcessInfo.processInfo.environment["MOTIONWALL_BENCH"] == "1"

private func seconds(_ work: () async throws -> Void) async rethrows -> Double {
    let start = Date()
    try await work()
    return Date().timeIntervalSince(start)
}

@Test(.enabled(if: benchmarking))
func benchmarkPassthroughAgainstFullEncode() async throws {
    let source = SyntheticVideo.scratchURL("bench-source")
    try await SyntheticVideo.make(width: 3840, height: 2160, seconds: 5, at: source)
    defer { try? FileManager.default.removeItem(at: source) }

    let probed = try await MediaProbe.probe(source)
    let transcoder = Transcoder()

    let identityOut = SyntheticVideo.scratchURL("bench-identity")
    defer { try? FileManager.default.removeItem(at: identityOut) }
    let identityPlan = RenderPlan.plan(asset: probed,
                                       for: DisplayTarget(id: 1, name: "same",
                                                          pixelWidth: 3840, pixelHeight: 2160))
    #expect(identityPlan.isIdentity)
    let identityTime = try await seconds {
        try await transcoder.render(source: source, plan: identityPlan, to: identityOut)
    }

    let encodeOut = SyntheticVideo.scratchURL("bench-encode")
    defer { try? FileManager.default.removeItem(at: encodeOut) }
    let encodePlan = RenderPlan.plan(asset: probed,
                                     for: DisplayTarget(id: 2, name: "ultrawide",
                                                        pixelWidth: 3440, pixelHeight: 1440))
    let encodeTime = try await seconds {
        try await transcoder.render(source: source, plan: encodePlan, to: encodeOut)
    }

    let speedUp = encodeTime / max(identityTime, 0.001)
    print("""

    ── Nexwall encode benchmark (5 s of 3840×2160) ──
      passthrough (identity plan) : \(String(format: "%.2f", identityTime)) s
      full re-encode to 3440×1440 : \(String(format: "%.2f", encodeTime)) s
      speed-up                    : \(String(format: "%.1f", speedUp))×
    """)

    #expect(identityTime < encodeTime)
}

@Test(.enabled(if: benchmarking))
func benchmarkLoopExtension() async throws {
    let source = SyntheticVideo.scratchURL("bench-loop-source")
    try await SyntheticVideo.make(width: 1280, height: 720, seconds: 2, at: source)
    defer { try? FileManager.default.removeItem(at: source) }

    let probed = try await MediaProbe.probe(source)
    let plan = RenderPlan.plan(asset: probed,
                               for: DisplayTarget(id: 1, name: "t",
                                                  pixelWidth: 1280, pixelHeight: 700))
    let transcoder = Transcoder()

    let onceOut = SyntheticVideo.scratchURL("bench-loop-once")
    defer { try? FileManager.default.removeItem(at: onceOut) }
    let onceTime = try await seconds {
        try await transcoder.render(source: source, plan: plan, to: onceOut)
    }

    let loopedOut = SyntheticVideo.scratchURL("bench-loop-ten")
    defer { try? FileManager.default.removeItem(at: loopedOut) }
    let loopedTime = try await seconds {
        try await transcoder.render(source: source, plan: plan,
                                    minimumDuration: 20, to: loopedOut)
    }

    print("""

    ── Nexwall loop benchmark (2 s source) ──
      single pass        : \(String(format: "%.2f", onceTime)) s
      extended to 20 s   : \(String(format: "%.2f", loopedTime)) s
      cost per extra loop: \(String(format: "%.2f", (loopedTime - onceTime) / 9)) s
    """)

    #expect(try await MediaProbe.probe(loopedOut).duration >= 20)
}
