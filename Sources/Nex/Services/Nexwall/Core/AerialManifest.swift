import Foundation

public enum AerialManifestError: Error, Equatable {
    case malformed
}

/// One aerial wallpaper slot as declared by macOS.
public struct AerialEntry: Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let pointsOfInterest: [Double]

    public init(id: String, name: String, pointsOfInterest: [Double]) {
        self.id = id
        self.name = name
        self.pointsOfInterest = pointsOfInterest
    }

    /// The latest timestamp macOS may seek to when it starts this wallpaper.
    ///
    /// A replacement video shorter than this renders **black** on the wakes that
    /// happen to pick that timestamp — the bug that makes hand-rolled aerial swaps
    /// look intermittently broken.
    public var maxPointOfInterest: Double { pointsOfInterest.max() ?? 0 }

    /// Length a replacement video must reach, with headroom past the last seek point.
    public var requiredDuration: Double { max(maxPointOfInterest + 5, 90) }
}

public enum AerialManifest {
    public static func parse(_ data: Data) throws -> [AerialEntry] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let assets = root["assets"] as? [[String: Any]] else {
            throw AerialManifestError.malformed
        }
        return assets.compactMap { asset in
            guard let id = asset["id"] as? String else { return nil }
            let name = (asset["accessibilityLabel"] as? String)
                ?? (asset["shotID"] as? String)
                ?? id
            let poi = asset["pointsOfInterest"] as? [String: Any] ?? [:]
            return AerialEntry(id: id, name: name,
                               pointsOfInterest: Array(poi.keys).compactMap(Double.init).sorted())
        }
    }
}
