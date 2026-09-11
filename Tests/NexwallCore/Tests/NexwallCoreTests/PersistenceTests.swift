import Foundation
import Testing
@testable import NexwallCore

@Test func loadReturnsDefaultsWhenFileMissing() {
    let store = PreferencesStore(url: URL(fileURLWithPath: "/fake/prefs.json"),
                                 files: InMemoryFileStore())
    let prefs = store.load()
    #expect(prefs.assignments.isEmpty)
    #expect(prefs.rules == PlaybackRules())
    #expect(prefs.lockScreenEntryID == nil)
    #expect(prefs.isEnabled == true)
}

@Test func loadReturnsDefaultsWhenFileCorrupt() {
    let files = InMemoryFileStore()
    let url = URL(fileURLWithPath: "/fake/prefs.json")
    files.files[url] = Data("{{{ not json".utf8)
    #expect(PreferencesStore(url: url, files: files).load() == Preferences())
}

@Test func savedPreferencesRoundTrip() throws {
    let files = InMemoryFileStore()
    let url = URL(fileURLWithPath: "/fake/prefs.json")
    let store = PreferencesStore(url: url, files: files)

    var prefs = Preferences()
    prefs.assignments[42] = UUID()
    prefs.rules.pauseOnBattery = true
    prefs.lockScreenEntryID = "ENTRY-1"
    prefs.isEnabled = false
    try store.save(prefs)

    #expect(store.load() == prefs)
}

@Test func libraryStoresAndFindsVariantsByGeometry() {
    let id = UUID()
    var library = Library(entries: [
        LibraryEntry(id: id, displayName: "Mr Robot",
                     originalURL: URL(fileURLWithPath: "/v/orig.mov"))
    ])
    library.addVariant(URL(fileURLWithPath: "/v/uw.mov"), to: id, width: 3440, height: 1440)

    #expect(library.variant(of: id, forWidth: 3440, height: 1440)
            == URL(fileURLWithPath: "/v/uw.mov"))
    #expect(library.variant(of: id, forWidth: 2560, height: 1664) == nil)
}

@Test func libraryExposesVariantsAsMatchableAssets() {
    let id = UUID()
    var library = Library(entries: [
        LibraryEntry(id: id, displayName: "Clip",
                     originalURL: URL(fileURLWithPath: "/v/orig.mov"),
                     sourceWidth: 3840, sourceHeight: 2160, sourceDuration: 90)
    ])
    library.addVariant(URL(fileURLWithPath: "/v/uw.mov"), to: id, width: 3440, height: 1440)
    library.addVariant(URL(fileURLWithPath: "/v/mb.mov"), to: id, width: 2560, height: 1664)

    let assets = library.assets(of: id)
    #expect(assets.count == 2)

    let macbook = DisplayTarget(id: 9, name: "Built-in", pixelWidth: 2560, pixelHeight: 1664)
    #expect(AssetMatcher.best(for: macbook, from: assets)?.url
            == URL(fileURLWithPath: "/v/mb.mov"))
}

@Test func libraryRemovesEntries() {
    let id = UUID()
    var library = Library(entries: [
        LibraryEntry(id: id, displayName: "Gone", originalURL: URL(fileURLWithPath: "/v/x.mov"))
    ])
    library.remove(id)
    #expect(library.entries.isEmpty)
    #expect(library.entry(id) == nil)
}

@Test func libraryStoreRoundTrips() throws {
    let files = InMemoryFileStore()
    let url = URL(fileURLWithPath: "/fake/library.json")
    let store = LibraryStore(url: url, files: files)
    let entry = LibraryEntry(displayName: "Clip",
                             originalURL: URL(fileURLWithPath: "/v/clip.mov"),
                             variants: ["3440x1440": URL(fileURLWithPath: "/v/uw.mov")],
                             sourceWidth: 3840, sourceHeight: 2160, sourceDuration: 12.3)

    try store.save(Library(entries: [entry]))
    #expect(store.load().entries == [entry])
}

@Test func libraryStoreReturnsEmptyWhenMissing() {
    let store = LibraryStore(url: URL(fileURLWithPath: "/fake/none.json"),
                             files: InMemoryFileStore())
    #expect(store.load() == Library())
}

@Test func onlyVariantsForAttachedDisplaysAreCheckedAtLaunch() {
    let used = UUID(), unused = UUID()
    var library = Library(entries: [
        LibraryEntry(id: used, displayName: "used",
                     originalURL: URL(fileURLWithPath: "/tmp/u.mov")),
        LibraryEntry(id: unused, displayName: "unused",
                     originalURL: URL(fileURLWithPath: "/tmp/x.mov")),
    ])
    library.addVariant(URL(fileURLWithPath: "/tmp/used-3440.mov"),
                       to: used, width: 3440, height: 1440)
    library.addVariant(URL(fileURLWithPath: "/tmp/used-1920.mov"),
                       to: used, width: 1920, height: 1080)
    library.addVariant(URL(fileURLWithPath: "/tmp/unused.mov"),
                       to: unused, width: 3440, height: 1440)

    let checked = library.variantsInUse(assignments: [1: used], geometryKeys: ["3440x1440"])
    #expect(checked == [URL(fileURLWithPath: "/tmp/used-3440.mov")])
}

@Test func onboardingFlagDefaultsToUnseenAndRoundTrips() throws {
    #expect(Preferences().hasSeenOnboarding == false)
    var prefs = Preferences()
    prefs.hasSeenOnboarding = true
    let data = try JSONEncoder().encode(prefs)
    #expect(try JSONDecoder().decode(Preferences.self, from: data).hasSeenOnboarding == true)
}

/// Every field added after 1.0 must decode as optional. If this fails, something was
/// added to `Preferences` or `PlaybackRules` without `decodeIfPresent`, and shipping it
/// would reset a user's whole setup on upgrade.
@Test func aOnePointZeroPreferencesFileStillLoads() throws {
    // UInt32 keys are not String or Int, so JSONEncoder writes these dictionaries as flat
    // arrays — that is what a real 1.0 preferences.json looks like on disk.
    let legacy = Data("""
    {"assignments":[42,"1B4E28BA-2FA1-11D2-883F-0016D3CCA427"],"isEnabled":true,\
    "rules":{"pauseWhenCovered":true,"pauseOnBattery":false,\
    "pauseInLowPowerMode":true,"pauseBelowBatteryFraction":0.2}}
    """.utf8)
    let prefs = try JSONDecoder().decode(Preferences.self, from: legacy)
    #expect(prefs.isEnabled == true)
    #expect(prefs.assignments.count == 1)
    #expect(prefs.hasSeenOnboarding == false)
    #expect(prefs.rules.pauseWhenHot == true)
    #expect(prefs.rotation.isActive == false)
    #expect(prefs.fits.isEmpty)
    #expect(prefs.checksForUpdates == false)
}

/// A 1.0 library file predates hashes, tags and styled variants.
@Test func aOnePointZeroLibraryFileStillLoads() throws {
    let legacy = Data("""
    {"entries":[{"id":"1B4E28BA-2FA1-11D2-883F-0016D3CCA427","displayName":"Rain",\
    "originalURL":"file:///tmp/rain.mov","variants":{"1920x1080":"file:///tmp/v.mov"},\
    "sourceWidth":3840,"sourceHeight":2160,"sourceDuration":30}]}
    """.utf8)
    let library = try JSONDecoder().decode(Library.self, from: legacy)
    #expect(library.entries.count == 1)
    #expect(library.entries[0].kind == .video)
    #expect(library.entries[0].sourceHash == nil)
    #expect(library.entries[0].tags.isEmpty)
    #expect(library.variant(of: library.entries[0].id, forWidth: 1920, height: 1080) != nil)
}
