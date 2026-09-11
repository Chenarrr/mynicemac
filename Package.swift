// swift-tools-version:5.9

import PackageDescription

let package = Package(
    name: "Nex",
    platforms: [.macOS(.v14)],
    targets: [
        .systemLibrary(
            name: "HIDEventSystem",
            path: "Sources/HIDEventSystem"
        ),
        .systemLibrary(
            name: "VMStatisticsCompat",
            path: "Sources/VMStatisticsCompat"
        ),
        .executableTarget(
            name: "Nex",
            dependencies: ["VMStatisticsCompat", "HIDEventSystem"],
            path: "Sources/Nex"
        )
    ]
)
