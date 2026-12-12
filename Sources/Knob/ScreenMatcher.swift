import AppKit

/// Finds the external display behind an NSScreen.
///
/// Two monitors of the same model report the same CoreGraphics serial number, and the
/// CoreGraphics display UUID isn't the EDID UUID. But CoreDisplay's info dictionary for a
/// screen has "IODisplayLocation", the IORegistry path of its framebuffer, e.g.
/// IOService:/AppleARMPE/arm-io@10F00000/AppleH16GFamilyIO/dispext1@0/IOMobileFramebufferShim.
/// Its dispextN part is the port DisplayFinder records for each display. MonitorControl
/// matches screens the same way.
enum ScreenMatcher {
    private typealias InfoFunction = @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?

    private static let createInfo: InfoFunction? = {
        guard let handle = dlopen("/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LAZY),
              let symbol = dlsym(handle, "CoreDisplay_DisplayCreateInfoDictionary") else { return nil }
        return unsafeBitCast(symbol, to: InfoFunction.self)
    }()

    /// The IORegistry port (e.g. "dispext0") of a screen, or nil for the built-in screen or on failure.
    static func port(of screen: NSScreen) -> String? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        let id = CGDirectDisplayID(number.uint32Value)
        guard CGDisplayIsBuiltin(id) == 0,
              let info = createInfo?(id)?.takeRetainedValue() as? [String: Any],
              let location = info["IODisplayLocation"] as? String else { return nil }
        return location.split(separator: "/")
            .map { String($0.split(separator: "@").first ?? $0) }
            .first { $0.hasPrefix("dispext") }
    }

    /// The screen under the mouse pointer.
    static func screenUnderPointer() -> NSScreen? {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
    }

    static func screen(for display: ExternalDisplay) -> NSScreen? {
        NSScreen.screens.first { port(of: $0) == display.port }
    }
}
