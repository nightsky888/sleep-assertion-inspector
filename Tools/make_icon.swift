import AppKit

let outputPath = CommandLine.arguments.dropFirst().first ?? "AppIcon.iconset"
let outputURL = URL(fileURLWithPath: outputPath)
try? FileManager.default.removeItem(at: outputURL)
try FileManager.default.createDirectory(at: outputURL, withIntermediateDirectories: true)

func drawIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()

    let bounds = NSRect(x: 0, y: 0, width: size, height: size)
    let radius = size * 0.22
    let background = NSBezierPath(roundedRect: bounds.insetBy(dx: size * 0.035, dy: size * 0.035), xRadius: radius, yRadius: radius)
    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.08, green: 0.13, blue: 0.18, alpha: 1),
        NSColor(calibratedRed: 0.10, green: 0.30, blue: 0.36, alpha: 1),
        NSColor(calibratedRed: 0.76, green: 0.30, blue: 0.17, alpha: 1)
    ])!
    gradient.draw(in: background, angle: -38)

    NSColor(calibratedWhite: 1, alpha: 0.18).setStroke()
    background.lineWidth = size * 0.018
    background.stroke()

    let screenRect = NSRect(x: size * 0.20, y: size * 0.30, width: size * 0.60, height: size * 0.42)
    let screenPath = NSBezierPath(roundedRect: screenRect, xRadius: size * 0.035, yRadius: size * 0.035)
    NSColor(calibratedWhite: 1, alpha: 0.92).setFill()
    screenPath.fill()

    let inner = screenRect.insetBy(dx: size * 0.035, dy: size * 0.035)
    let innerPath = NSBezierPath(roundedRect: inner, xRadius: size * 0.018, yRadius: size * 0.018)
    NSColor(calibratedRed: 0.10, green: 0.15, blue: 0.19, alpha: 1).setFill()
    innerPath.fill()

    NSColor(calibratedWhite: 1, alpha: 0.92).setFill()
    NSBezierPath(rect: NSRect(x: size * 0.46, y: size * 0.22, width: size * 0.08, height: size * 0.10)).fill()
    NSBezierPath(roundedRect: NSRect(x: size * 0.34, y: size * 0.18, width: size * 0.32, height: size * 0.055), xRadius: size * 0.026, yRadius: size * 0.026).fill()

    let moonCenter = NSPoint(x: size * 0.58, y: size * 0.51)
    let moonRadius = size * 0.115
    let moonRect = NSRect(x: moonCenter.x - moonRadius, y: moonCenter.y - moonRadius, width: moonRadius * 2, height: moonRadius * 2)
    NSColor(calibratedRed: 0.96, green: 0.82, blue: 0.36, alpha: 1).setFill()
    NSBezierPath(ovalIn: moonRect).fill()

    let cutoutRect = moonRect.offsetBy(dx: size * 0.055, dy: size * 0.035)
    NSColor(calibratedRed: 0.10, green: 0.15, blue: 0.19, alpha: 1).setFill()
    NSBezierPath(ovalIn: cutoutRect).fill()

    NSColor(calibratedRed: 0.45, green: 0.83, blue: 0.88, alpha: 1).setStroke()
    let pulse = NSBezierPath()
    pulse.lineWidth = max(2, size * 0.018)
    pulse.lineCapStyle = .round
    pulse.move(to: NSPoint(x: size * 0.30, y: size * 0.48))
    pulse.line(to: NSPoint(x: size * 0.39, y: size * 0.48))
    pulse.line(to: NSPoint(x: size * 0.44, y: size * 0.57))
    pulse.line(to: NSPoint(x: size * 0.50, y: size * 0.42))
    pulse.line(to: NSPoint(x: size * 0.55, y: size * 0.48))
    pulse.line(to: NSPoint(x: size * 0.70, y: size * 0.48))
    pulse.stroke()

    image.unlockFocus()
    return image
}

func writePNG(size: Int, scale: Int, name: String) throws {
    let pixelSize = size * scale
    let image = drawIcon(size: CGFloat(pixelSize))
    guard
        let tiff = image.tiffRepresentation,
        let bitmap = NSBitmapImageRep(data: tiff),
        let png = bitmap.representation(using: .png, properties: [:])
    else {
        throw NSError(domain: "Icon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not create PNG"])
    }
    try png.write(to: outputURL.appendingPathComponent(name))
}

let entries: [(Int, Int, String)] = [
    (16, 1, "icon_16x16.png"),
    (16, 2, "icon_16x16@2x.png"),
    (32, 1, "icon_32x32.png"),
    (32, 2, "icon_32x32@2x.png"),
    (128, 1, "icon_128x128.png"),
    (128, 2, "icon_128x128@2x.png"),
    (256, 1, "icon_256x256.png"),
    (256, 2, "icon_256x256@2x.png"),
    (512, 1, "icon_512x512.png"),
    (512, 2, "icon_512x512@2x.png")
]

for entry in entries {
    try writePNG(size: entry.0, scale: entry.1, name: entry.2)
}
