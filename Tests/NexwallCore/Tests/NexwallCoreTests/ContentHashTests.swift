import Foundation
import Testing
@testable import NexwallCore

@Test func hashMatchesTheKnownDigestOfAbc() throws {
    let url = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("nexwall-hash-\(UUID().uuidString)")
    try Data("abc".utf8).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    #expect(try ContentHash.of(url)
            == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
}

@Test func hashSurvivesFilesLargerThanOneChunk() throws {
    let url = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("nexwall-hash-\(UUID().uuidString)")
    try Data(repeating: 0x41, count: 300_000).write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    let once = try ContentHash.of(url)
    #expect(once == (try ContentHash.of(url)))
    #expect(once.count == 64)
}

@Test func libraryFindsAnEntryByItsHash() {
    var entry = LibraryEntry(displayName: "Rain",
                             originalURL: URL(fileURLWithPath: "/tmp/rain.mov"))
    entry.sourceHash = "deadbeef"
    let library = Library(entries: [entry])
    #expect(library.entry(matchingHash: "deadbeef")?.displayName == "Rain")
    #expect(library.entry(matchingHash: "other") == nil)
}
