import CryptoKit
import Foundation

/// SHA-256 of a file's bytes, read in chunks.
///
/// Identity by content, not by path: the same clip dragged in from Downloads and again
/// from Movies is one library entry and one encode, not two of each. CryptoKit ships with
/// the system, so this costs no dependency.
public enum ContentHash {
    static let chunkSize = 1 << 16

    public static func of(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
