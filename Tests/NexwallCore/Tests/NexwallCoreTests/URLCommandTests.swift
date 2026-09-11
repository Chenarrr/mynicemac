import Foundation
import Testing
@testable import NexwallCore

@Test func parsesTheSupportedCommands() {
    #expect(URLCommand.parse(URL(string: "nexwall://pause")!) == .pause)
    #expect(URLCommand.parse(URL(string: "nexwall://play")!) == .play)
    #expect(URLCommand.parse(URL(string: "nexwall://next")!) == .next)
    #expect(URLCommand.parse(URL(string: "nexwall://set?name=Rain%20Loop")!)
            == .set(name: "Rain Loop"))
}

@Test func rejectsAnythingElse() {
    #expect(URLCommand.parse(URL(string: "nexwall://delete-everything")!) == nil)
    #expect(URLCommand.parse(URL(string: "https://example.com/pause")!) == nil)
    #expect(URLCommand.parse(URL(string: "nexwall://set")!) == nil)
    #expect(URLCommand.parse(URL(string: "nexwall://set?name=")!) == nil)
    #expect(URLCommand.parse(URL(string: "nexwall://set?path=/etc/passwd")!) == nil)
}
