// Draws the 1024x1024 app icon for Chime. Usage: swift scripts/make-icon.swift <out.png>
import AppKit

let size: CGFloat = 1024
let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
    // macOS icon grid: an 824-point rounded square on a 1024 canvas
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
    shadow.shadowBlurRadius = 24
    shadow.shadowOffset = NSSize(width: 0, height: -10)
    shadow.set()
    NSColor.black.setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Warm crimson-coral gradient inspired by Chatwork
    NSGradient(colors: [
        NSColor(red: 0.98, green: 0.36, blue: 0.32, alpha: 1),
        NSColor(red: 0.80, green: 0.14, blue: 0.22, alpha: 1),
    ])!.draw(in: shape, angle: -90)

    // Subtle top highlight sheen
    NSGraphicsContext.saveGraphicsState()
    shape.addClip()
    let sheen = NSBezierPath(ovalIn: NSRect(x: 140, y: 560, width: 744, height: 480))
    NSColor.white.withAlphaComponent(0.12).setFill()
    sheen.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Bell silhouette
    NSGraphicsContext.saveGraphicsState()
    let bellShadow = NSShadow()
    bellShadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
    bellShadow.shadowBlurRadius = 20
    bellShadow.shadowOffset = NSSize(width: 0, height: -12)
    bellShadow.set()

    let cx: CGFloat = 512

    // Top handle ring
    let ring = NSBezierPath(ovalIn: NSRect(x: cx - 34, y: 716, width: 68, height: 68))
    NSColor.white.setFill()
    ring.fill()

    // Bell dome & flared rim
    let bell = NSBezierPath()
    bell.move(to: NSPoint(x: cx - 220, y: 344))
    bell.curve(
        to: NSPoint(x: cx - 160, y: 540),
        controlPoint1: NSPoint(x: cx - 180, y: 392),
        controlPoint2: NSPoint(x: cx - 160, y: 454)
    )
    bell.curve(
        to: NSPoint(x: cx, y: 744),
        controlPoint1: NSPoint(x: cx - 160, y: 660),
        controlPoint2: NSPoint(x: cx - 88, y: 744)
    )
    bell.curve(
        to: NSPoint(x: cx + 160, y: 540),
        controlPoint1: NSPoint(x: cx + 88, y: 744),
        controlPoint2: NSPoint(x: cx + 160, y: 660)
    )
    bell.curve(
        to: NSPoint(x: cx + 220, y: 344),
        controlPoint1: NSPoint(x: cx + 160, y: 454),
        controlPoint2: NSPoint(x: cx + 180, y: 392)
    )
    bell.curve(
        to: NSPoint(x: cx + 196, y: 306),
        controlPoint1: NSPoint(x: cx + 236, y: 324),
        controlPoint2: NSPoint(x: cx + 222, y: 306)
    )
    bell.line(to: NSPoint(x: cx - 196, y: 306))
    bell.curve(
        to: NSPoint(x: cx - 220, y: 344),
        controlPoint1: NSPoint(x: cx - 222, y: 306),
        controlPoint2: NSPoint(x: cx - 236, y: 324)
    )
    bell.close()
    NSColor.white.setFill()
    bell.fill()

    // Clapper at the bottom
    let clapper = NSBezierPath(ovalIn: NSRect(x: cx - 54, y: 224, width: 108, height: 108))
    NSColor(white: 0.95, alpha: 1).setFill()
    clapper.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Notification badge dot on upper-right of the bell
    let badgeCenter = NSPoint(x: 680, y: 686)
    let badgeRing = NSBezierPath(ovalIn: NSRect(x: badgeCenter.x - 86, y: badgeCenter.y - 86, width: 172, height: 172))
    NSColor(red: 0.90, green: 0.24, blue: 0.26, alpha: 1).setFill()
    badgeRing.fill()

    let badge = NSBezierPath(ovalIn: NSRect(x: badgeCenter.x - 66, y: badgeCenter.y - 66, width: 132, height: 132))
    NSColor(red: 1.0, green: 0.84, blue: 0.24, alpha: 1).setFill()
    badge.fill()

    return true
}

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(size),
    pixelsHigh: Int(size),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
