import AppKit

/// A copy of the macOS 26 volume overlay, also used for brightness with sun icons.
///
/// A third-party app can't show the real one: OSDManager's request reaches
/// com.apple.SystemBanner but is ignored. So this copies what can be measured
/// from the real overlay (a Control Center window, from CGWindowList):
/// - the window is 352 × 149 pt including its shadow margin, flush with the top-right
///   corner of the screen that has the active menu bar
/// - it sits at window level 2005, above the menu bar
/// The card itself was measured from a screenshot of the real overlay: about 320 × 70 pt,
/// corner radius about 18, Liquid Glass, white semibold device name, then a speaker icon,
/// a thin track with a white fill and no knob, 17 tick dots under it, and a loud-speaker icon.
final class VolumeHUD {
    private static let windowSize = NSSize(width: 352, height: 149)
    private static let systemHUDLevel = NSWindow.Level(rawValue: 2005)

    private var panel: NSPanel?
    private let titleLabel = NSTextField(labelWithString: "")
    private let lowIcon = NSImageView()
    private let highIcon = NSImageView()
    private let bar = VolumeBar()
    private var hideWork: DispatchWorkItem?
    private var glassView: NSView?

    enum Kind {
        case volume(muted: Bool)
        case brightness

        var symbols: (low: String, high: String) {
            switch self {
            case .volume(let muted): return (muted ? "speaker.slash.fill" : "speaker.fill", "speaker.wave.3.fill")
            case .brightness: return ("sun.min.fill", "sun.max.fill")
            }
        }
    }

    /// Shows the overlay in the top-right corner of `screen`, or of the screen with the
    /// active menu bar when nil (where the system volume overlay goes).
    func show(_ kind: Kind, fraction: Double, title: String, on screen: NSScreen? = nil) {
        let panel = self.panel ?? makePanel()
        self.panel = panel

        if #available(macOS 26.0, *), let glass = glassView as? NSGlassEffectView {
            glass.style = Self.userGlassStyle() // Picks up a change to the setting without a relaunch.
        }
        titleLabel.stringValue = title
        var shown = kind
        if case .volume(let muted) = kind {
            shown = .volume(muted: muted || fraction == 0) // At 0 the speaker shows as muted, like macOS.
        }
        lowIcon.image = symbol(shown.symbols.low)
        highIcon.image = symbol(shown.symbols.high)
        if case .volume(true) = kind { bar.fraction = 0 } else { bar.fraction = fraction }

        // Like the system overlay: in the top-right corner of the screen.
        if let screen = screen ?? Self.activeMenuBarScreen() {
            let frame = screen.frame
            panel.setFrameOrigin(NSPoint(x: frame.maxX - Self.windowSize.width, y: frame.maxY - Self.windowSize.height))
        }

        hideWork?.cancel()
        if !panel.isVisible || panel.alphaValue < 1 {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                panel.animator().alphaValue = 1
            }
        }

        let work = DispatchWorkItem { [weak panel] in
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.35
                panel?.animator().alphaValue = 0
            }) {
                if panel?.alphaValue == 0 { panel?.orderOut(nil) }
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    /// The screen whose menu bar is active: the one holding the frontmost app's front window.
    /// NSScreen.main doesn't work for this, because a menu bar app has no key window.
    private static func activeMenuBarScreen() -> NSScreen? {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return nil }
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
           let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
           let front = windows.first(where: {
               ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int) == 0
           }),
           let boundsDict = front[kCGWindowBounds as String] as? NSDictionary,
           let bounds = CGRect(dictionaryRepresentation: boundsDict) {
            // CoreGraphics measures from the top-left of the primary screen; AppKit from its bottom-left.
            let center = NSPoint(x: bounds.midX, y: primary.frame.maxY - bounds.midY)
            if let screen = screens.first(where: { NSMouseInRect(center, $0.frame, false) }) { return screen }
        }
        let mouse = NSEvent.mouseLocation
        return screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? primary
    }

    /// System Settings → Appearance → Liquid Glass. Stored per host in the global domain as
    /// NSGlassDiffusionSetting: 0 = Clear (the default), 1 = Tinted. The real overlay follows
    /// it, so this does too: Clear maps to the clear glass style, Tinted to the frosted one.
    @available(macOS 26.0, *)
    private static func userGlassStyle() -> NSGlassEffectView.Style {
        let value = CFPreferencesCopyValue("NSGlassDiffusionSetting" as CFString, kCFPreferencesAnyApplication,
                                           kCFPreferencesCurrentUser, kCFPreferencesCurrentHost) as? Int
        return (value ?? 0) == 0 ? .clear : .regular
    }

    private func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold))
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: Self.windowSize),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.level = Self.systemHUDLevel
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false // The glass draws its own shadow inside the margin.
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        let root = NSView(frame: NSRect(origin: .zero, size: Self.windowSize))

        // The card: a Control Center module's width, just below the menu bar.
        let menuBarHeight = (NSScreen.main.map { $0.frame.maxY - $0.visibleFrame.maxY } ?? 30)
        let cardSize = NSSize(width: 320, height: 70)
        let cardFrame = NSRect(x: (Self.windowSize.width - cardSize.width) / 2,
                               y: Self.windowSize.height - menuBarHeight - 8 - cardSize.height,
                               width: cardSize.width, height: cardSize.height)

        let content = NSView(frame: NSRect(origin: .zero, size: cardSize))
        let card: NSView
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: cardFrame)
            glass.cornerRadius = 18
            glass.style = Self.userGlassStyle()
            glass.contentView = content
            card = glass
            glassView = glass
        } else {
            let blur = NSVisualEffectView(frame: cardFrame)
            blur.material = .hudWindow
            blur.state = .active
            blur.wantsLayer = true
            blur.layer?.cornerRadius = 18
            blur.layer?.masksToBounds = true
            blur.addSubview(content)
            card = blur
        }
        // Liquid Glass only renders fully (refraction, specular edge) inside a glass container.
        // On its own in a borderless window, NSGlassEffectView falls back to a flat blur.
        if #available(macOS 26.0, *) {
            let container = NSGlassEffectContainerView(frame: root.bounds)
            let holder = NSView(frame: root.bounds)
            holder.addSubview(card)
            container.contentView = holder
            root.addSubview(container)
        } else {
            root.addSubview(card)
        }

        // Measured from the reference screenshot, scaled to a 320 pt wide card.
        titleLabel.frame = NSRect(x: 17, y: cardSize.height - 20 - 9, width: cardSize.width - 34, height: 18)
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail

        let rowCenter = cardSize.height - 45.5
        lowIcon.frame = NSRect(x: 14, y: rowCenter - 9, width: 14, height: 18)
        lowIcon.imageAlignment = .alignLeft
        lowIcon.contentTintColor = .labelColor
        highIcon.frame = NSRect(x: cardSize.width - 37, y: rowCenter - 9, width: 22, height: 18)
        highIcon.imageAlignment = .alignRight
        highIcon.contentTintColor = .labelColor

        // The bar view covers the track and the dot row under it.
        bar.frame = NSRect(x: 32.5, y: rowCenter - 10, width: cardSize.width - 32.5 - 42, height: 12)

        [titleLabel, lowIcon, bar, highIcon].forEach(content.addSubview)
        panel.contentView = root
        return panel
    }
}

/// The macOS 26 volume track: a thin capsule with a white fill and no knob,
/// over a row of 17 tick dots (one per step, 0 to 16).
final class VolumeBar: NSView {
    var fraction: Double = 0 { didSet { needsDisplay = true } }

    private let trackHeight: CGFloat = 4
    private let dotCount = 17
    private let dotSize: CGFloat = 1.6

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        // The track sits at the top of the view; its center lines up with the icons.
        let track = NSRect(x: 0, y: 2, width: bounds.width, height: trackHeight)
        NSColor.labelColor.withAlphaComponent(0.18).setFill()
        NSBezierPath(roundedRect: track, xRadius: trackHeight / 2, yRadius: trackHeight / 2).fill()

        let clamped = min(max(fraction, 0), 1)
        if clamped > 0 {
            let fill = NSRect(x: 0, y: track.minY, width: max(track.width * clamped, trackHeight), height: trackHeight)
            NSColor.labelColor.setFill()
            NSBezierPath(roundedRect: fill, xRadius: trackHeight / 2, yRadius: trackHeight / 2).fill()
        }

        // Dots run from just inside one end of the track to just inside the other.
        let inset: CGFloat = 5
        let y = track.maxY + 4.5
        NSColor.labelColor.withAlphaComponent(0.35).setFill()
        for i in 0..<dotCount {
            let x = inset + (bounds.width - inset * 2) * CGFloat(i) / CGFloat(dotCount - 1)
            NSBezierPath(ovalIn: NSRect(x: x - dotSize / 2, y: y, width: dotSize, height: dotSize)).fill()
        }
    }
}
