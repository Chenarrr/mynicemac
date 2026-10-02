// Renders the Nex brand assets the icon pipeline consumes, straight from the
// vector geometry in Resources/Brand/AppIcon.icon/Assets/nex-brandmark.svg
// (the Nex.dev mark with rounded corners; the control points are listed in
// Sources/Nex/UI/Theme.swift, NexSlash). Drawing the shapes rather than
// rasterising the file keeps the edges exact at every size and keeps the
// palette in one place.
//
//   swift Tools/MakeBrandAssets.swift Resources/Brand
//
// Writes AppIcon-Default.png (the finished icon) and logo.png (the bare mark,
// on transparency, which MakeIcon.swift turns into the menu bar template).

import AppKit

let outDir = CommandLine.arguments.count > 1
    ? URL(fileURLWithPath: CommandLine.arguments[1])
    : URL(fileURLWithPath: "Resources/Brand")

let side = 1024.0
/// The squircle radius from the source file.
let corner = 224.0
/// #0A0A0A to #18181F, top-left to bottom-right.
let backgroundTop = NSColor(srgbRed: 0x0A / 255, green: 0x0A / 255, blue: 0x0A / 255, alpha: 1)
let backgroundBottom = NSColor(srgbRed: 0x18 / 255, green: 0x18 / 255, blue: 0x1F / 255, alpha: 1)
/// #F4F4F5 — the slash on the bare mark.
let markColor = NSColor(srgbRed: 0xF4 / 255, green: 0xF4 / 255, blue: 0xF5 / 255, alpha: 1)
/// On the icon the slash runs #FFFFFF at the top to #E6E6EA at the bottom, a
/// barely-there gradient so it reads less flat at large sizes. It averages to
/// #F4F4F5, so the icon still twins the SVG's flat fill.
let markTop = NSColor.white
let markBottom = NSColor(srgbRed: 0xE6 / 255, green: 0xE6 / 255, blue: 0xEA / 255, alpha: 1)
/// #7C5CFF — the one accent, the same value the site and the wallpaper engine use.
let accentColor = NSColor(srgbRed: 0x7C / 255, green: 0x5C / 255, blue: 0xFF / 255, alpha: 1)

/// The source draws the mark inside `translate(212 212) scale(6)`, with y
/// running downward. AppKit's y runs upward, so every point is flipped once
/// here rather than by wrapping the whole context.
func point(_ x: Double, _ y: Double) -> NSPoint {
    NSPoint(x: 212 + x * 6, y: side - (212 + y * 6))
}

/// The slash: corners (56,10) (84,10) (44,90) (16,90), each rounded by a
/// tangent-continuous arc of radius 4.5 source units (27 px). Same control
/// points as the SVG and NexSlash.
let slash: NSBezierPath = {
    let corners = [point(56, 10), point(84, 10), point(44, 90), point(16, 90)]
    let path = NSBezierPath()
    // Start mid-way along the last edge so every corner is an arc.
    path.move(to: NSPoint(x: (corners[3].x + corners[0].x) / 2, y: (corners[3].y + corners[0].y) / 2))
    for index in corners.indices {
        path.appendArc(from: corners[index], to: corners[(index + 1) % corners.count], radius: 4.5 * 6)
    }
    path.close()
    return path
}()

let dot = NSBezierPath(ovalIn: NSRect(x: point(86, 86).x - 42,
                                      y: point(86, 86).y - 42,
                                      width: 84, height: 84))

func canvas() -> NSBitmapImageRep? {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                               pixelsWide: Int(side), pixelsHigh: Int(side),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                               isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)
    rep?.size = NSSize(width: side, height: side)
    return rep
}

func render(background: Bool) -> Data? {
    guard let rep = canvas(), let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    defer { NSGraphicsContext.restoreGraphicsState() }

    if background {
        let squircle = NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: side, height: side),
                                    xRadius: corner, yRadius: corner)
        squircle.addClip()
        NSGradient(starting: backgroundTop, ending: backgroundBottom)?
            .draw(in: NSRect(x: 0, y: 0, width: side, height: side), angle: -45)
    }
    if background {
        NSGradient(starting: markTop, ending: markBottom)?.draw(in: slash, angle: -90)
    } else {
        markColor.setFill()
        slash.fill()
    }
    accentColor.setFill()
    dot.fill()
    return rep.representation(using: .png, properties: [:])
}

for (name, background) in [("AppIcon-Default.png", true), ("logo.png", false)] {
    guard let data = render(background: background) else {
        FileHandle.standardError.write(Data("could not render \(name)\n".utf8))
        exit(1)
    }
    let url = outDir.appendingPathComponent(name)
    try data.write(to: url)
    print("wrote \(url.path) (\(data.count) bytes)")
}
