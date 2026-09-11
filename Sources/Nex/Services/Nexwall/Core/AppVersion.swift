import Foundation

/// Semantic version comparison.
///
/// String comparison gets "1.10.0" < "1.9.0" wrong, which is exactly the release where
/// an update check silently stops telling anyone about updates.
public enum AppVersion {
    static func components(_ version: String) -> [Int]? {
        let trimmed = version.hasPrefix("v") ? String(version.dropFirst()) : version
        let parts = trimmed.split(separator: ".").map { Int($0) }
        guard !parts.isEmpty, !parts.contains(where: { $0 == nil }) else { return nil }
        var numbers = parts.compactMap { $0 }
        while numbers.count < 3 { numbers.append(0) }
        return numbers
    }

    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard let lhs = components(candidate), let rhs = components(current) else { return false }
        for (left, right) in zip(lhs, rhs) where left != right { return left > right }
        return false
    }
}
