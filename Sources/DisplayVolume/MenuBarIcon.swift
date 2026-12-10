import AppKit

/// Menu bar icon designs. Each is a template image, so macOS tints it for light
/// and dark menu bars like the system icons.
enum MenuBarIcon: String, CaseIterable {
    /// The SF Symbol speaker the app used first.
    case speaker
    /// The app icon in small: a monitor with rising level bars on its screen.
    case monitorLevels
    /// A monitor outline with sound waves coming off its right side.
    case monitorWaves
    /// Rising level bars on their own.
    case levelBars

    var title: String {
        switch self {
        case .speaker: "Speaker"
        case .monitorLevels: "Monitor + levels"
        case .monitorWaves: "Monitor + waves"
        case .levelBars: "Level bars"
        }
    }

    func image() -> NSImage {
        if self == .speaker {
            let image = NSImage(systemSymbolName: "speaker.wave.2.fill", accessibilityDescription: "Display Volume")!
            image.isTemplate = true
            return image
        }
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setFill()
            NSColor.black.setStroke()
            switch self {
            case .monitorLevels: Self.drawMonitorLevels()
            case .monitorWaves: Self.drawMonitorWaves()
            case .levelBars: Self.drawLevelBars()
            case .speaker: break
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Display Volume"
        return image
    }

    private static func stand(centerX x: CGFloat, top: CGFloat) {
        NSBezierPath(rect: NSRect(x: x - 0.75, y: top - 2.5, width: 1.5, height: 2.5)).fill()
        NSBezierPath(roundedRect: NSRect(x: x - 3.5, y: top - 3.5, width: 7, height: 1.5), xRadius: 0.75, yRadius: 0.75).fill()
    }

    /// A filled monitor with the level bars cut out of its screen.
    private static func drawMonitorLevels() {
        let screen = NSRect(x: 0.75, y: 4.5, width: 16.5, height: 11.5)
        let path = NSBezierPath(roundedRect: screen, xRadius: 2.2, yRadius: 2.2)
        // Bars as holes (even-odd), so they show the menu bar through the screen.
        let heights: [CGFloat] = [2.2, 3.6, 5.0, 6.4]
        let barWidth: CGFloat = 1.8, gap: CGFloat = 1.3
        let total = CGFloat(heights.count) * barWidth + CGFloat(heights.count - 1) * gap
        var x = screen.midX - total / 2
        let base = screen.minY + 2.4
        for h in heights {
            path.append(NSBezierPath(roundedRect: NSRect(x: x, y: base, width: barWidth, height: h), xRadius: 0.9, yRadius: 0.9))
            x += barWidth + gap
        }
        path.windingRule = .evenOdd
        path.fill()
        stand(centerX: screen.midX, top: screen.minY)
    }

    private static func drawMonitorWaves() {
        let screen = NSRect(x: 1, y: 5, width: 11.5, height: 9.5)
        let outline = NSBezierPath(roundedRect: screen, xRadius: 1.8, yRadius: 1.8)
        outline.lineWidth = 1.5
        outline.stroke()
        stand(centerX: screen.midX, top: screen.minY)
        for (i, radius) in [CGFloat(2.6), 5.0].enumerated() {
            let arc = NSBezierPath()
            arc.appendArc(withCenter: NSPoint(x: screen.maxX + 0.2, y: screen.midY), radius: radius,
                          startAngle: -50, endAngle: 50)
            arc.lineWidth = i == 0 ? 1.5 : 1.4
            arc.lineCapStyle = .round
            arc.stroke()
        }
    }

    private static func drawLevelBars() {
        let heights: [CGFloat] = [4, 7, 10, 13]
        let barWidth: CGFloat = 2.6, gap: CGFloat = 1.6
        let total = CGFloat(heights.count) * barWidth + CGFloat(heights.count - 1) * gap
        var x = 9 - total / 2
        for h in heights {
            NSBezierPath(roundedRect: NSRect(x: x, y: 2.5, width: barWidth, height: h), xRadius: 1.3, yRadius: 1.3).fill()
            x += barWidth + gap
        }
    }
}
