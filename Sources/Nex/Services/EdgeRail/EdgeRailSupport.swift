import Foundation

enum EdgeRailSide: String, CaseIterable, Identifiable {
    case right, left
    var id: String { rawValue }
    var title: String { self == .right ? "Right" : "Left" }
}

enum EdgeRailVisibility: String, CaseIterable, Identifiable {
    /// A thin tab until the pointer reaches it.
    case peek
    case always
    var id: String { rawValue }
    var title: String { self == .peek ? "Peek on hover" : "Always shown" }
}
