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

func monitor(_ screen: NSRect, color col: NSColor, line: CGFloat, filled: Bool) {
    let body = NSBezierPath(roundedRect: screen, xRadius: 34, yRadius: 34)
    col.setStroke(); col.setFill()
    if filled { body.fill() } else { body.lineWidth = line; body.stroke() }
    // Stand
    let neck = NSBezierPath(roundedRect: NSRect(x: screen.midX - 34, y: screen.minY - 86, width: 68, height: 90), xRadius: 8, yRadius: 8)
    neck.fill()
    let foot = NSBezierPath(roundedRect: NSRect(x: screen.midX - 130, y: screen.minY - 104, width: 260, height: 28), xRadius: 14, yRadius: 14)
    foot.fill()
}

// Display levels: teal tile, filled white monitor, volume bars on its screen.
// The monitor plus its stand is centred in the tile, both ways.
let screenSize = NSSize(width: 544, height: 390)
let standDepth: CGFloat = 104          // from the screen's bottom edge to the bottom of the foot
let groupHeight = screenSize.height + standDepth

render(CommandLine.arguments[1]) { r in
    NSGradient(colors: [color(0x2DD4BF), color(0x0E7490)])!.draw(in: r, angle: -90)
    let screen = NSRect(x: r.midX - screenSize.width / 2,
                        y: r.midY - groupHeight / 2 + standDepth,
                        width: screenSize.width, height: screenSize.height)
    monitor(screen, color: .white, line: 0, filled: true)

    // Bars: centred in the screen both ways, rising left to right.
    let bars = 7, gap: CGFloat = 26
    let area = NSRect(x: screen.midX - 192, y: screen.midY - 125, width: 384, height: 250)
    let w = (area.width - gap * CGFloat(bars - 1)) / CGFloat(bars)
    for i in 0..<bars {
        let h = area.height * (0.22 + 0.78 * CGFloat(i) / CGFloat(bars - 1))
        (i < 5 ? color(0x0E7490) : color(0x0E7490, 0.25)).setFill()
        NSBezierPath(roundedRect: NSRect(x: area.minX + CGFloat(i) * (w + gap), y: area.minY, width: w, height: h),
                     xRadius: w / 2.4, yRadius: w / 2.4).fill()
    }
}
