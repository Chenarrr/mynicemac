import CoreGraphics
import Foundation

/// The pure half of keyboard clicking: the letters each target wears, and
/// which targets are still in play as letters are typed.
enum KeyClickSupport {
    /// Home row first, where the fingers already rest, then the rows above
    /// and below.
    static let alphabet = Array("asdfghjklqwertyuiopzxcvbnm")

    /// One label per target, all the same length so none is the start of
    /// another: single letters up to the alphabet, pairs past it.
    static func labels(count: Int) -> [String] {
        guard count > 0 else { return [] }
        if count <= alphabet.count { return alphabet.prefix(count).map { String($0) } }
        var labels: [String] = []
        outer: for first in alphabet {
            for second in alphabet {
                labels.append(String([first, second]))
                if labels.count == count { break outer }
            }
        }
        return labels
    }

    /// The targets whose labels start with what has been typed.
    static func remaining(_ labels: [String], typed: String) -> [Int] {
        labels.indices.filter { labels[$0].hasPrefix(typed) }
    }

    /// Roles worth a label: what can be pressed, ticked, chosen or typed into.
    static let pressableRoles: Set<String> = [
        "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton",
        "AXMenuBarItem", "AXMenuItem", "AXTab", "AXTextField", "AXTextArea", "AXSearchField",
        "AXComboBox", "AXCell", "AXDisclosureTriangle", "AXIncrementor", "AXSlider", "AXSwitch",
    ]

    /// Fields get a real click, which focuses them; the rest are pressed.
    static func needsClick(_ role: String) -> Bool {
        ["AXTextField", "AXTextArea", "AXSearchField", "AXComboBox", "AXCell"].contains(role)
    }

    /// A target is kept when it has room to be seen and is inside the
    /// window; overlapping duplicates keep only the first.
    static func keep(_ frames: [CGRect], within window: CGRect) -> [Int] {
        var kept: [Int] = []
        for (index, frame) in frames.enumerated()
        where frame.width >= 4 && frame.height >= 4 && window.insetBy(dx: -2, dy: -2).intersects(frame) {
            let centre = CGPoint(x: frame.midX, y: frame.midY)
            if kept.contains(where: { frames[$0].contains(centre) && abs(frames[$0].width - frame.width) < 6 }) { continue }
            kept.append(index)
        }
        return kept
    }
}
