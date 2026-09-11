// swift-tools-version: 6.0
import PackageDescription

// Nexwall's engine keeps the tests it arrived with — 329 assertions over
// transcoding, render planning, colour and persistence. They use swift-testing,
// which the app's own hand-rolled `expect` harness cannot run, so they live in
// this small package instead of being rewritten and thinned in the move.
//
// `Sources/NexwallCore` is a symlink to the real engine inside the app target,
// so these tests run against the shipping source rather than a stale copy.
//
//     swift test --package-path Tests/NexwallCore
let package = Package(
    name: "NexwallCore",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "NexwallCore"),
        .testTarget(name: "NexwallCoreTests", dependencies: ["NexwallCore"])
    ]
)
