import AppKit
import ApplicationServices

enum MediaKey: Int {
    case volumeUp = 0 // NX_KEYTYPE_SOUND_UP
    case volumeDown = 1 // NX_KEYTYPE_SOUND_DOWN
    case brightnessUp = 2 // NX_KEYTYPE_BRIGHTNESS_UP
    case brightnessDown = 3 // NX_KEYTYPE_BRIGHTNESS_DOWN
    case mute = 7 // NX_KEYTYPE_MUTE
}

/// Catches the keyboard volume and brightness keys with a CGEvent tap. Needs Accessibility permission.
///
/// Media keys arrive as NX_SYSDEFINED events (type 14) with subtype 8. data1 holds
/// the key code in the high 16 bits and the key state in the low 16 bits.
final class MediaKeyTap {
    /// Return true to consume the event (macOS won't see it).
    typealias Handler = (_ key: MediaKey, _ isDown: Bool, _ isRepeat: Bool, _ flags: NSEvent.ModifierFlags) -> Bool

    private let handler: Handler
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    var isRunning: Bool { tap != nil }

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = CGEventMask(1 << 14) // NX_SYSDEFINED
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: mediaKeyCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    fileprivate func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    fileprivate func handle(_ event: CGEvent) -> Bool {
        guard let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else { return false }
        let data1 = ns.data1
        let keyCode = (data1 & 0xFFFF_0000) >> 16
        let keyFlags = data1 & 0xFFFF
        let state = (keyFlags & 0xFF00) >> 8 // 0xA = down, 0xB = up
        let isRepeat = keyFlags & 0x1 == 1
        guard let key = MediaKey(rawValue: keyCode), state == 0xA || state == 0xB else { return false }
        return handler(key, state == 0xA, isRepeat, ns.modifierFlags)
    }
}

private func mediaKeyCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                              refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let tap = Unmanaged<MediaKeyTap>.fromOpaque(refcon).takeUnretainedValue()

    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        tap.reenable()
        return Unmanaged.passUnretained(event)
    }
    guard type.rawValue == 14 else { return Unmanaged.passUnretained(event) }
    return tap.handle(event) ? nil : Unmanaged.passUnretained(event)
}
