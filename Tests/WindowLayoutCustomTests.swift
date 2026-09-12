import Foundation

enum WindowLayoutCustomTests {
    static func run(expect: (Bool, String) -> Void) {
        let screen = CGRect(x: 0, y: 25, width: 1600, height: 900)
        let current = CGRect(x: 100, y: 100, width: 800, height: 500)
        func rect(_ action: WindowLayoutAction) -> CGRect {
            WindowLayoutGeometry.rect(for: action, current: current, visibleFrame: screen)
        }

        // Fourths tile the width exactly, in order, with nothing left over.
        let fourths: [WindowLayoutAction] = [.firstFourth, .secondFourth, .thirdFourth, .lastFourth]
        expect(fourths.map { rect($0).width }.reduce(0, +) == screen.width, "four fourths make the width")
        expect(rect(.secondFourth).minX == rect(.firstFourth).maxX && rect(.lastFourth).maxX == screen.maxX,
               "fourths sit side by side against the edges")
        expect(rect(.firstThreeFourths).width == rect(.lastThreeFourths).width
                && rect(.firstThreeFourths).width == screen.width * 0.75,
               "three fourths is three of them")
        // .integral widens a fractional rect to whole points, so a point of slack.
        expect(abs(rect(.centerTwoThirds).midX - screen.midX) <= 1
                && abs(rect(.centerTwoThirds).width - screen.width / 3 * 2) <= 2,
               "the middle two thirds is centred")

        // Height only: the window keeps its width and column, and fills the height.
        let tall = rect(.maximizeHeight)
        expect(tall.width == current.width && tall.minX == current.minX && tall.height == screen.height,
               "maximize height keeps the column and fills the height")

        // Larger and smaller step a tenth of the screen and never leave it.
        let bigger = rect(.larger), smallerRect = rect(.smaller)
        expect(bigger.width > current.width && smallerRect.width < current.width, "larger grows, smaller shrinks")
        expect(screen.contains(bigger) && screen.contains(smallerRect), "resizing stays on screen")
        let huge = WindowLayoutGeometry.rect(for: .larger, current: screen.insetBy(dx: 1, dy: 1), visibleFrame: screen)
        expect(huge.width <= screen.width && huge.height <= screen.height, "larger never exceeds the screen")

        // Moves keep the size and land on the named edge.
        expect(rect(.moveUp).maxY == screen.maxY && rect(.moveUp).size == current.size, "move up lands on the top edge")
        expect(rect(.moveDown).minY == screen.minY, "move down lands on the bottom edge")
        expect(rect(.moveLeft).minX == screen.minX && rect(.moveRight).maxX == screen.maxX, "left and right land on their edges")

        // A custom layout round-trips through fractions of the screen.
        let custom = WindowLayoutCustom.capturing(current, in: screen, named: "Editor")
        expect(custom.rect(in: screen) == current, "a captured layout comes back where it was")
        let wider = CGRect(x: 0, y: 25, width: 3200, height: 1800)
        expect(custom.rect(in: wider) == CGRect(x: 200, y: 175, width: 1600, height: 1000),
               "on a bigger screen the layout scales with it")
        expect(WindowLayoutCustom.capturing(CGRect(x: -500, y: 0, width: 9000, height: 9000), in: screen, named: "x").width == 1,
               "fractions are clamped to the screen")

        // Every new action has a stable id no other action answers to.
        let ids = WindowLayoutAction.allCases.map(\.shortcutID)
        expect(Set(ids).count == ids.count, "shortcut ids stay unique")
        expect(WindowLayoutAction(shortcutID: WindowLayoutAction.firstFourth.shortcutID) == .firstFourth,
               "a new action answers to its own id")
    }
}
