import SwiftUI

/// The colored choices Nex offers, one list per setting, kept together so
/// the same mode always wears the same icon and color.
///
/// ponytail: English only, like the rest of the newest features.
enum NexChoices {
    static let lid: [NexChoice<LidCloseMode>] = [
        .init(value: .sleep, title: "Sleep", detail: "The Mac sleeps, as usual", symbol: "moon.zzz.fill", color: .indigo),
        .init(value: .display, title: "With a display", detail: "Keeps running only while a monitor is plugged in",
              symbol: "display", color: .blue),
        .init(value: .always, title: "Always", detail: "Keeps running, monitor or not. The screen still goes dark",
              symbol: "bolt.fill", color: .orange),
    ]

    static let notchShape: [NexChoice<String>] = [
        .init(value: NotchStyle.automatic.rawValue, title: "Auto", detail: "Fits this Mac", symbol: "sparkles", color: .teal),
        .init(value: NotchStyle.notch.rawValue, title: "Notch", detail: "Hugs the top edge",
              symbol: "rectangle.topthird.inset.filled", color: .purple),
        .init(value: NotchStyle.island.rawValue, title: "Island", detail: "A floating pill", symbol: "capsule.fill", color: .blue),
    ]

    static let notchOpens: [NexChoice<String>] = [
        .init(value: NotchOpenTrigger.hover.rawValue, title: "Hover", detail: "Point at it", symbol: "cursorarrow", color: .teal),
        .init(value: NotchOpenTrigger.click.rawValue, title: "Click", detail: "Click it", symbol: "cursorarrow.click", color: .blue),
        .init(value: NotchOpenTrigger.both.rawValue, title: "Either", detail: "Hover or click",
              symbol: "cursorarrow.click.2", color: .purple),
    ]

    static let railShows: [NexChoice<String>] = [
        .init(value: EdgeRailVisibility.peek.rawValue, title: "Peek", detail: "A tab until you reach it",
              symbol: "sidebar.right", color: .teal),
        .init(value: EdgeRailVisibility.always.rawValue, title: "Always", detail: "Stays on screen", symbol: "eye.fill", color: .green),
    ]

    static func theme(_ strings: AppearanceStrings) -> [NexChoice<AppAppearance>] {
        [.init(value: .system, title: strings.system, detail: "Follows macOS", symbol: "circle.lefthalf.filled", color: .gray),
         .init(value: .light, title: strings.light, symbol: "sun.max.fill", color: .orange),
         .init(value: .dark, title: strings.dark, symbol: "moon.fill", color: .indigo)]
    }

    static let motion: [NexChoice<NexMotion>] = [
        .init(value: .off, title: "Off", detail: "No movement", symbol: "pause.fill", color: .gray),
        .init(value: .fast, title: "Fast", detail: "Quicker", symbol: "hare.fill", color: .orange),
        .init(value: .standard, title: "Standard", detail: "Apple's pace", symbol: "wand.and.stars", color: .blue),
    ]

    static let touch: [NexChoice<NexTouchMode>] = [
        .init(value: .automatic, title: "Auto", detail: "With a touchscreen", symbol: "hand.point.up.left", color: .teal),
        .init(value: .on, title: "On", detail: "Always bigger", symbol: "hand.point.up.left.fill", color: .blue),
        .init(value: .off, title: "Off", symbol: "xmark", color: .gray),
    ]

    static let oledCare: [NexChoice<String>] = [
        .init(value: OLEDCare.Mode.automatic.rawValue, title: "Auto", detail: "On OLED screens", symbol: "sparkles.tv", color: .teal),
        .init(value: OLEDCare.Mode.on.rawValue, title: "On", detail: "Every screen", symbol: "sparkles", color: .blue),
        .init(value: OLEDCare.Mode.off.rawValue, title: "Off", symbol: "xmark", color: .gray),
    ]
}
