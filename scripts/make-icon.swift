// Draws the app icon into an .iconset folder: make-icon <output.iconset>
import AppKit

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
try FileManager.default.createDirectory(atPath: output, withIntermediateDirectories: true)

func draw(size s: CGFloat) {
    let body = NSRect(x: 0, y: 0, width: s, height: s).insetBy(dx: s * 0.1, dy: s * 0.1)
    let radius = body.width * 0.225
    let shape = NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius)

    NSGradient(colors: [
        NSColor(srgbRed: 0.09, green: 0.33, blue: 0.86, alpha: 1),
        NSColor(srgbRed: 0.10, green: 0.68, blue: 0.93, alpha: 1),
    ])!.draw(in: shape, angle: 60)

    NSGraphicsContext.saveGraphicsState()
    shape.addClip()

    // A window
    let window = NSRect(
        x: body.minX + body.width * 0.17, y: body.minY + body.height * 0.36,
        width: body.width * 0.66, height: body.height * 0.44
    )
    let windowShape = NSBezierPath(roundedRect: window, xRadius: body.width * 0.04, yRadius: body.width * 0.04)
    NSColor.white.withAlphaComponent(0.95).setFill()
    windowShape.fill()
    NSGraphicsContext.saveGraphicsState()
    windowShape.addClip()
    NSColor(srgbRed: 0.80, green: 0.88, blue: 1, alpha: 1).setFill()
    NSRect(x: window.minX, y: window.maxY - window.height * 0.18, width: window.width, height: window.height * 0.18).fill()
    NSGraphicsContext.restoreGraphicsState()

    // The taskbar
    let bar = NSRect(x: body.minX, y: body.minY, width: body.width, height: body.height * 0.2)
    NSColor.black.withAlphaComponent(0.32).setFill()
    bar.fill()
    let icon = bar.height * 0.46
    for index in 0..<4 {
        let rect = NSRect(
            x: body.minX + body.width * 0.12 + CGFloat(index) * icon * 1.7,
            y: bar.midY - icon / 2, width: icon, height: icon
        )
        NSColor.white.withAlphaComponent(index == 0 ? 1 : 0.75).setFill()
        NSBezierPath(roundedRect: rect, xRadius: icon * 0.22, yRadius: icon * 0.22).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
}

let sizes: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256),
    ("icon_256x256@2x", 512), ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, pixels) in sizes {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw(size: CGFloat(pixels))
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: "\(output)/\(name).png"))
}
