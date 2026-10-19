// Usage: swift Tools/make-gif.swift out.gif width height seconds-per-frame frame1.png frame2.png ...
// Centers every frame on one dark canvas and writes a looping GIF.
import AppKit
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count > 5, let width = Int(args[2]), let height = Int(args[3]), let delay = Double(args[4]) else {
    print("usage: make-gif out.gif width height seconds frames…"); exit(1)
}
let frames = Array(args.dropFirst(5))
let url = URL(fileURLWithPath: args[1]) as CFURL
guard let destination = CGImageDestinationCreateWithURL(url, UTType.gif.identifier as CFString, frames.count, nil) else { exit(1) }
CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
let space = CGColorSpaceCreateDeviceRGB()
for path in frames {
    guard let image = NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
          let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
    ctx.setFillColor(CGColor(red: 0.07, green: 0.07, blue: 0.08, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let scale = min(Double(width) * 0.9 / Double(image.width), Double(height) * 0.9 / Double(image.height), 1)
    let w = Double(image.width) * scale, h = Double(image.height) * scale
    ctx.interpolationQuality = .high
    ctx.draw(image, in: CGRect(x: (Double(width) - w) / 2, y: (Double(height) - h) / 2, width: w, height: h))
    guard let frame = ctx.makeImage() else { continue }
    CGImageDestinationAddImage(destination, frame,
                               [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
}
print(CGImageDestinationFinalize(destination) ? "wrote \(args[1])" : "failed")
