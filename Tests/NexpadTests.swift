
import Foundation

enum NexpadTests {
    static func run(expect: (Bool, String) -> Void) {
        func item(_ name: String, id: String? = nil) -> NexpadItem {
            NexpadItem(id: id ?? "com.test.\(name.lowercased())",
                       name: name, path: "/Applications/\(name).app", isSystem: false)
        }
        let apps = [item("Safari"), item("Photoshop"), item("Adobe Photos"), item("Numbers")]

        // Saved arrangement wins; anything new lands after it, alphabetically.
        let ordered = NexpadLayout.ordered(apps, savedOrder: ["com.test.numbers", "com.test.safari"])
        expect(ordered.map(\.name) == ["Numbers", "Safari", "Adobe Photos", "Photoshop"],
               "saved order first, new apps alphabetical, got \(ordered.map(\.name))")

        // An uninstalled app in the saved order leaves no hole.
        let withGhost = NexpadLayout.ordered(apps, savedOrder: ["com.test.gone", "com.test.safari"])
        expect(withGhost.first?.name == "Safari", "a saved id with no app should be skipped")
        expect(withGhost.count == apps.count, "every installed app should still appear")

        // A duplicated id in the saved order must not duplicate the tile.
        let doubled = NexpadLayout.ordered(apps, savedOrder: ["com.test.safari", "com.test.safari"])
        expect(doubled.count == apps.count, "a repeated saved id should not repeat the app")

        // Prefix beats word-start beats mid-word.
        let hits = NexpadLayout.filtered(apps, query: "photo")
        expect(hits.map(\.name) == ["Photoshop", "Adobe Photos"],
               "prefix should outrank a later word, got \(hits.map(\.name))")
        expect(NexpadLayout.filtered(apps, query: "  ").count == apps.count,
               "a blank query should not filter")
        expect(NexpadLayout.filtered(apps, query: "zzz").isEmpty, "no match should return nothing")

        // Paging.
        let pages = NexpadLayout.pages(apps, columns: 2, rows: 1)
        expect(pages.count == 2 && pages[0].count == 2 && pages[1].count == 2,
               "four apps at two per page should make two pages")
        expect(NexpadLayout.pages([], columns: 7, rows: 5).count == 1,
               "an empty grid still needs one page to draw on")
        expect(NexpadLayout.pages(apps, columns: 0, rows: 0).count == apps.count,
               "a degenerate page size should not divide by zero")

        // Dragging a tile.
        let moved = NexpadLayout.reorder(apps, moving: "com.test.safari", to: 2)
        expect(moved.map(\.name) == ["Photoshop", "Adobe Photos", "Safari", "Numbers"],
               "a dragged tile should land at its index, got \(moved.map(\.name))")
        let clamped = NexpadLayout.reorder(apps, moving: "com.test.safari", to: 99)
        expect(clamped.last?.name == "Safari", "a drag past the end should land at the end")
        expect(NexpadLayout.reorder(apps, moving: "nope", to: 0) == apps,
               "dragging an unknown id should change nothing")

        // Folders, ported rules.
        let elements: [NexpadElement] = apps.map { .app($0) }
        let foldered = NexpadArrangement.drop(elements,
                                              dragged: "com.test.numbers",
                                              onto: "com.test.safari")
        expect(foldered.count == 3, "app onto app should consume one cell, got \(foldered.count)")
        if case .folder(let folder) = foldered[0] {
            expect(folder.items.map(\.name) == ["Safari", "Numbers"], "folder keeps target first")
            expect(folder.name == "Safari", "folder takes the target's name")
        } else {
            expect(false, "dropping an app on an app should make a folder")
        }

        expect(NexpadArrangement.drop(elements, dragged: "com.test.safari", onto: "com.test.safari") == elements,
               "dropping a tile on itself should do nothing")

        // Joining an existing folder, and refusing a duplicate.
        let joined = NexpadArrangement.drop(foldered, dragged: "com.test.photoshop", onto: foldered[0].id)
        if case .folder(let folder) = joined[0] {
            expect(folder.items.count == 3, "app onto folder joins it, got \(folder.items.count)")
        } else {
            expect(false, "the folder should still be a folder")
        }

        // Pulling an app back out; a folder of one stops being a folder.
        let twoApp = NexpadArrangement.drop(elements, dragged: "com.test.numbers", onto: "com.test.safari")
        let pulled = NexpadArrangement.removeFromFolder(twoApp,
                                                        folderID: twoApp[0].id,
                                                        appID: "com.test.numbers")
        expect(pulled.count == 4, "pulling from a pair should give back two tiles")
        expect(pulled[0].app?.name == "Safari" && pulled[1].app?.name == "Numbers",
               "a folder of one should collapse back to plain apps")

        // Uninstalled apps drop out of folders; new ones land at the end.
        let merged = NexpadArrangement.merged(saved: twoApp, installed: [apps[0], apps[1]])
        expect(merged.count == 2, "merge should keep only installed apps, got \(merged.count)")
        expect(merged.contains { $0.app?.name == "Photoshop" }, "a new app should be appended")

        // The last page is padded so its rows keep their shape.
        let padded = NexpadArrangement.pages(elements, columns: 3, rows: 1)
        expect(padded.count == 2 && padded[1].count == 3, "the short page should be padded to full")
        if case .empty = padded[1][2] {} else { expect(false, "padding should be empty cells") }

        // Search reaches inside folders.
        let inside = NexpadArrangement.filtered(twoApp, query: "numbers")
        expect(inside.count == 1 && inside[0].app?.name == "Numbers",
               "search should find an app filed in a folder")
    }
}

