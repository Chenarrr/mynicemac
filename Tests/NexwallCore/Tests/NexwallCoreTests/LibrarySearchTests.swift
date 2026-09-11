import Foundation
import Testing
@testable import NexwallCore

private func entry(_ name: String, kind: MediaKind = .video,
                   tags: [String] = []) -> LibraryEntry {
    var made = LibraryEntry(displayName: name,
                            originalURL: URL(fileURLWithPath: "/tmp/\(name)"),
                            kind: kind)
    made.tags = tags
    return made
}

@Test func searchIsCaseAndDiacriticInsensitive() {
    let library = Library(entries: [entry("Café Rain"), entry("Desert")])
    #expect(library.entries(matching: LibraryFilter(query: "cafe")).count == 1)
    #expect(library.entries(matching: LibraryFilter(query: "RAIN")).count == 1)
    #expect(library.entries(matching: LibraryFilter(query: "snow")).isEmpty)
}

@Test func filteringByKindAndTagNarrowsTogether() {
    let library = Library(entries: [
        entry("Rain", kind: .video, tags: ["calm"]),
        entry("Peak", kind: .image, tags: ["calm"]),
    ])
    #expect(library.entries(matching: LibraryFilter(kind: .image)).count == 1)
    #expect(library.entries(matching: LibraryFilter(kind: .video, tag: "calm")).count == 1)
    #expect(library.entries(matching: LibraryFilter(tag: "loud")).isEmpty)
}

@Test func emptyFilterReturnsEverythingInOrder() {
    let library = Library(entries: [entry("A"), entry("B")])
    #expect(library.entries(matching: LibraryFilter()).map(\.displayName) == ["A", "B"])
}

@Test func tagsAreListedOnceAndSorted() {
    let library = Library(entries: [
        entry("A", tags: ["night", "calm"]),
        entry("B", tags: ["calm"]),
    ])
    #expect(library.allTags == ["calm", "night"])
}
