import Foundation
import Testing
@testable import NexwallCore

// MARK: - Manifest

private let sampleManifest = """
{
  "assets": [
    {
      "id": "F439B0A7-D18C-4B14-9681-6520E6A74FE9",
      "accessibilityLabel": "Iran and Afghanistan",
      "shotID": "A083_C002_1130KZ",
      "pointsOfInterest": { "0": "a", "15": "b", "60": "c" }
    },
    {
      "id": "AA5E82B9-289A-480C-A14B-242989107275",
      "shotID": "B012_C003",
      "pointsOfInterest": {}
    }
  ]
}
""".data(using: .utf8)!

@Test func parsesEntriesWithNamesAndPointsOfInterest() throws {
    let entries = try AerialManifest.parse(sampleManifest)
    #expect(entries.count == 2)
    #expect(entries[0].name == "Iran and Afghanistan")
    #expect(entries[0].pointsOfInterest == [0, 15, 60])
    #expect(entries[0].maxPointOfInterest == 60)
    #expect(entries[0].requiredDuration == 90)
}

@Test func fallsBackToShotIDWhenLabelMissing() throws {
    let entries = try AerialManifest.parse(sampleManifest)
    #expect(entries[1].name == "B012_C003")
    #expect(entries[1].maxPointOfInterest == 0)
    #expect(entries[1].requiredDuration == 90)
}

@Test func requiredDurationClearsLatePointsOfInterest() {
    let late = AerialEntry(id: "x", name: "Late", pointsOfInterest: [0, 120])
    #expect(late.requiredDuration == 125)
}

@Test func throwsOnMalformedManifest() {
    #expect(throws: AerialManifestError.malformed) {
        try AerialManifest.parse(Data("not json".utf8))
    }
}

// MARK: - Store

private let entryID = "F439B0A7-D18C-4B14-9681-6520E6A74FE9"

private func makeStore() -> (AerialStore, InMemoryFileStore, URL) {
    let root = URL(fileURLWithPath: "/fake/aerials")
    let backups = URL(fileURLWithPath: "/fake/backups")
    let files = InMemoryFileStore()
    files.files[root.appendingPathComponent("manifest/entries.json")] = sampleManifest
    files.files[root.appendingPathComponent("videos/\(entryID).mov")] =
        Data("APPLE ORIGINAL".utf8)
    return (AerialStore(root: root, backups: backups, files: files), files, root)
}

@Test func listsOnlyEntriesWithDownloadedVideos() throws {
    let (store, _, _) = makeStore()
    let entries = try store.installedEntries()
    #expect(entries.count == 1)
    #expect(entries[0].name == "Iran and Afghanistan")
    #expect(entries[0].maxPointOfInterest == 60)
}

@Test func reportsAvailabilityFromManifestPresence() {
    let (store, _, _) = makeStore()
    #expect(store.isAvailable == true)

    let empty = AerialStore(root: URL(fileURLWithPath: "/nope"),
                            backups: URL(fileURLWithPath: "/nope-backups"),
                            files: InMemoryFileStore())
    #expect(empty.isAvailable == false)
    #expect(throws: AerialStoreError.manifestUnavailable) { try empty.installedEntries() }
}

@Test func installBacksUpOriginalBeforeOverwriting() throws {
    let (store, files, root) = makeStore()
    let replacement = URL(fileURLWithPath: "/fake/new.mov")
    files.files[replacement] = Data("MY VIDEO".utf8)

    try store.install(video: replacement, forEntry: entryID)

    #expect(files.files[root.appendingPathComponent("videos/\(entryID).mov")]
            == Data("MY VIDEO".utf8))
    #expect(files.files[store.backupURL(for: entryID)] == Data("APPLE ORIGINAL".utf8))
    #expect(try store.isReplaced(entryID: entryID) == true)
}

@Test func installDoesNotOverwriteAnExistingBackup() throws {
    let (store, files, _) = makeStore()
    let first = URL(fileURLWithPath: "/fake/one.mov")
    let second = URL(fileURLWithPath: "/fake/two.mov")
    files.files[first] = Data("ONE".utf8)
    files.files[second] = Data("TWO".utf8)

    try store.install(video: first, forEntry: entryID)
    try store.install(video: second, forEntry: entryID)

    #expect(files.files[store.backupURL(for: entryID)] == Data("APPLE ORIGINAL".utf8))
}

@Test func restorePutsAppleFileBackAndClearsBackup() throws {
    let (store, files, root) = makeStore()
    let replacement = URL(fileURLWithPath: "/fake/new.mov")
    files.files[replacement] = Data("MY VIDEO".utf8)

    try store.install(video: replacement, forEntry: entryID)
    try store.restore(entryID: entryID)

    #expect(files.files[root.appendingPathComponent("videos/\(entryID).mov")]
            == Data("APPLE ORIGINAL".utf8))
    #expect(try store.isReplaced(entryID: entryID) == false)
}

@Test func restoreWithoutBackupThrows() {
    let (store, _, _) = makeStore()
    #expect(throws: AerialStoreError.missingBackup("OTHER")) {
        try store.restore(entryID: "OTHER")
    }
}

@Test func installOnEntryWithNoDownloadedVideoThrows() {
    let (store, files, _) = makeStore()
    let source = URL(fileURLWithPath: "/fake/new.mov")
    files.files[source] = Data("X".utf8)
    #expect(throws: AerialStoreError.noDownloadedVideo("OTHER")) {
        try store.install(video: source, forEntry: "OTHER")
    }
}

@Test func listsReplacedEntryIDs() throws {
    let (store, files, _) = makeStore()
    let replacement = URL(fileURLWithPath: "/fake/new.mov")
    files.files[replacement] = Data("MY VIDEO".utf8)
    try store.install(video: replacement, forEntry: entryID)

    #expect(store.replacedEntryIDs() == [entryID])
}
