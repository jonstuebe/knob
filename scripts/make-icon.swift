// Draws the app icon. Run: swift scripts/make-icon.swift Resources/icon-1024.png
import AppKit

let S: CGFloat = 1024
let tile = NSRect(x: 100, y: 100, width: 824, height: 824)   // macOS icon grid
let radius: CGFloat = 185

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func render(_ name: String, _ draw: (NSRect) -> Void) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    // Drop shadow under the tile, like macOS icons.
    let shadow = NSShadow(); shadow.shadowBlurRadius = 28; shadow.shadowOffset = NSSize(width: 0, height: -12); shadow.shadowColor = .black.withAlphaComponent(0.35)
    NSGraphicsContext.saveGraphicsState(); shadow.set()
    NSColor.black.setFill(); NSBezierPath(roundedRect: tile, xRadius: radius, yRadius: radius).fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: tile, xRadius: radius, yRadius: radius).addClip()
    draw(tile)
    // Top sheen + hairline edge, the macOS 26 glassy tile look.
    NSGradient(colors: [.white.withAlphaComponent(0.22), .white.withAlphaComponent(0)])!.draw(in: NSRect(x: tile.minX, y: tile.midY, width: tile.width, height: tile.height / 2), angle: -90)
    NSGraphicsContext.restoreGraphicsState()
    let edge = NSBezierPath(roundedRect: tile.insetBy(dx: 2, dy: 2), xRadius: radius - 2, yRadius: radius - 2)
    edge.lineWidth = 4; NSColor.white.withAlphaComponent(0.28).setStroke(); edge.stroke()
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: name))
}

/// Point on a circle; angle in degrees, 0 = right, counter-clockwise.
func pt(_ c: NSPoint, _ r: CGFloat, _ deg: CGFloat) -> NSPoint {
    NSPoint(x: c.x + r * cos(deg * .pi / 180), y: c.y + r * sin(deg * .pi / 180))
}

// Dial: a silver hi-fi knob on a dark tile, with a tick ring lit orange up to the pointer.
// The sweep is 270°, from lower left (225°) clockwise to lower right (-45°).
let level: CGFloat = 0.62
let accent = color(0xFF9F43)

render(CommandLine.arguments[1]) { r in
    NSGradient(colors: [color(0x2A2D34), color(0x0F1115)])!.draw(in: r, angle: -90)
    let c = NSPoint(x: r.midX, y: r.midY - 6)

    let count = 21
    for i in 0..<count {
        let f = CGFloat(i) / CGFloat(count - 1)
        let a = 225 - 270 * f
        let tick = NSBezierPath(); tick.move(to: pt(c, 300, a)); tick.line(to: pt(c, 340, a))
        tick.lineWidth = 14; tick.lineCapStyle = .round
        (f <= level + 0.001 ? accent : NSColor.white.withAlphaComponent(0.22)).setStroke(); tick.stroke()
    }

    // Knob: an outer skirt with a drop shadow, then a lighter face.
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow(); shadow.shadowBlurRadius = 40; shadow.shadowOffset = NSSize(width: 0, height: -22); shadow.shadowColor = .black.withAlphaComponent(0.6)
    shadow.set()
    NSGradient(colors: [color(0xE9ECEF), color(0xA7ADB5)])!.draw(in: NSBezierPath(ovalIn: NSRect(x: c.x - 235, y: c.y - 235, width: 470, height: 470)), angle: -90)
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [color(0xC9CED4), color(0xF4F6F8)])!.draw(in: NSBezierPath(ovalIn: NSRect(x: c.x - 200, y: c.y - 200, width: 400, height: 400)), angle: -90)

    let a = 225 - 270 * level
    let pointer = NSBezierPath(); pointer.move(to: pt(c, 70, a)); pointer.line(to: pt(c, 175, a))
    pointer.lineWidth = 34; pointer.lineCapStyle = .round; accent.setStroke(); pointer.stroke()
}
