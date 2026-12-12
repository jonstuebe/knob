import Foundation

/// Display volume and brightness state and DDC traffic. Call from the main thread only.
/// All I2C runs on one serial queue. Writes are coalesced, so a fast slider drag
/// sends only the newest value.
final class VolumeController {
    private(set) var displays: [ExternalDisplay] = []
    /// Called on the main thread when a display's state changes.
    var onChange: ((ExternalDisplay) -> Void)?

    private let queue = DispatchQueue(label: "com.jonstuebe.knob.ddc", qos: .userInitiated)
    private let lock = NSLock()
    /// Keyed by display and VCP code, e.g. "<EDID UUID>/16".
    private var pendingWrites: [String: UInt16] = [:]
    private var readsInFlight: [String: [(Bool) -> Void]] = [:]

    private let defaults = UserDefaults.standard
    private let disabledKey = "disabledDisplays"
    private let inputsKey = "inputSources"

    // MARK: Displays

    func rescan() {
        let previous = Dictionary(displays.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        displays = DisplayFinder.find()
        // Keep the mute state across rescans. Volume is read again when next needed.
        for display in displays {
            display.savedVolume = previous[display.key]?.savedVolume
        }
    }

    func isEnabled(_ display: ExternalDisplay) -> Bool {
        !(defaults.stringArray(forKey: disabledKey) ?? []).contains(display.key)
    }

    func setEnabled(_ display: ExternalDisplay, _ enabled: Bool) {
        var disabled = Set(defaults.stringArray(forKey: disabledKey) ?? [])
        if enabled { disabled.remove(display.key) } else { disabled.insert(display.key) }
        defaults.set(Array(disabled).sorted(), forKey: disabledKey)
    }

    /// Forget cached values, e.g. after wake or a change on the monitor's own menu.
    func invalidate() {
        for display in displays {
            display.volume = nil
            display.brightness = nil
        }
    }

    // MARK: DDC

    /// Reads the current volume from the display. Completion runs on the main thread.
    func refresh(_ display: ExternalDisplay, completion: ((Bool) -> Void)? = nil) {
        read(display, .volume, completion: completion)
    }

    /// Reads the current brightness from the display. Completion runs on the main thread.
    func refreshBrightness(_ display: ExternalDisplay, completion: ((Bool) -> Void)? = nil) {
        read(display, .brightness, completion: completion)
    }

    /// One read at a time per display and code; callers that ask meanwhile share its result.
    private func read(_ display: ExternalDisplay, _ code: VCP, completion: ((Bool) -> Void)?) {
        guard isEnabled(display) else { completion?(false); return }
        let key = "\(display.key)/\(code.rawValue)"
        if readsInFlight[key] != nil {
            if let completion { readsInFlight[key]?.append(completion) }
            return
        }
        readsInFlight[key] = completion.map { [$0] } ?? []
        queue.async {
            let result = display.channel.read(code)
            DispatchQueue.main.async {
                if let result {
                    switch code {
                    case .volume:
                        display.maxVolume = max(Int(result.max), 1)
                        display.volume = Int(result.current)
                        // Turned up on the monitor itself: no longer muted.
                        if result.current > 0 { display.savedVolume = nil }
                    case .brightness:
                        display.maxBrightness = max(Int(result.max), 1)
                        display.brightness = Int(result.current)
                    case .inputSource:
                        break
                    }
                    self.onChange?(display)
                }
                let waiting = self.readsInFlight.removeValue(forKey: key) ?? []
                waiting.forEach { $0(result != nil) }
            }
        }
    }

    func setVolume(_ display: ExternalDisplay, _ value: Int) {
        let clamped = min(max(value, 0), display.maxVolume)
        display.savedVolume = nil
        apply(display, clamped)
    }

    /// One volume-key step: 1/16 of the range, or 1/64 with Shift-Option (like macOS).
    func step(_ display: ExternalDisplay, up: Bool, fine: Bool, completion: @escaping () -> Void) {
        withVolume(display) {
            let size = Double(display.maxVolume) / (fine ? 64 : 16)
            let base = display.savedVolume ?? display.volume ?? 0
            let next = Int((Double(base) + (up ? size : -size)).rounded())
            let clamped = min(max(next, 0), display.maxVolume)
            if display.isMuted && !up {
                // Like macOS: volume down while muted changes the level but stays muted.
                display.savedVolume = clamped
                self.onChange?(display)
            } else {
                display.savedVolume = nil
                self.apply(display, clamped)
            }
            completion()
        }
    }

    /// Mute sets the volume to 0 and remembers the old level. Many monitors ignore
    /// the MCCS mute code (0x8D), but every monitor with speakers supports 0x62.
    func toggleMute(_ display: ExternalDisplay, completion: (() -> Void)? = nil) {
        withVolume(display) {
            if let saved = display.savedVolume {
                display.savedVolume = nil
                self.apply(display, saved)
            } else {
                display.savedVolume = display.volume ?? 0
                self.apply(display, 0)
            }
            completion?()
        }
    }

    // MARK: Brightness

    func setBrightness(_ display: ExternalDisplay, _ value: Int) {
        guard isEnabled(display) else { return }
        let clamped = min(max(value, 0), display.maxBrightness)
        display.brightness = clamped
        onChange?(display)
        write(display, .brightness, UInt16(clamped))
    }

    /// One brightness-key step: 1/16 of the range, or 1/64 with Shift-Option (like macOS).
    func stepBrightness(_ display: ExternalDisplay, up: Bool, fine: Bool, completion: @escaping () -> Void) {
        guard isEnabled(display) else { return }
        let body = {
            let size = Double(display.maxBrightness) / (fine ? 64 : 16)
            let next = Int((Double(display.brightness ?? 0) + (up ? size : -size)).rounded())
            self.setBrightness(display, next)
            completion()
        }
        if display.brightness != nil { body(); return }
        refreshBrightness(display) { ok in if ok { body() } }
    }

    // MARK: Input source

    /// Input codes from the display's DDC capabilities string, cached per display because
    /// reading it takes about a second. Completion runs on the main thread.
    func inputSources(_ display: ExternalDisplay, completion: @escaping ([UInt8]) -> Void) {
        var cache = defaults.dictionary(forKey: inputsKey) as? [String: [Int]] ?? [:]
        if let cached = cache[display.key], !cached.isEmpty {
            completion(cached.map { UInt8($0) })
            return
        }
        queue.async {
            let codes = display.channel.capabilities().map(InputSource.parse) ?? []
            DispatchQueue.main.async {
                if !codes.isEmpty {
                    cache[display.key] = codes.map(Int.init)
                    self.defaults.set(cache, forKey: self.inputsKey)
                }
                completion(codes.isEmpty ? InputSource.fallback : codes)
            }
        }
    }

    /// Reads the current input code. Completion runs on the main thread, with nil on failure.
    func currentInput(_ display: ExternalDisplay, completion: @escaping (UInt8?) -> Void) {
        guard isEnabled(display) else { completion(nil); return }
        queue.async {
            let result = display.channel.read(.inputSource)
            DispatchQueue.main.async { completion(result.map { UInt8($0.current & 0xFF) }) }
        }
    }

    /// Switches the display to another input. If that input isn't this Mac,
    /// the display usually stops answering DDC until it's switched back.
    func setInput(_ display: ExternalDisplay, _ code: UInt8) {
        guard isEnabled(display) else { return }
        queue.async { display.channel.write(.inputSource, value: UInt16(code)) }
    }

    private func withVolume(_ display: ExternalDisplay, _ body: @escaping () -> Void) {
        guard isEnabled(display) else { return }
        if display.volume != nil { body(); return }
        refresh(display) { ok in if ok { body() } }
    }

    private func apply(_ display: ExternalDisplay, _ value: Int) {
        display.volume = value
        onChange?(display)
        write(display, .volume, UInt16(value))
    }

    /// Coalesced: if several writes queue up before the first runs, only the newest is sent.
    private func write(_ display: ExternalDisplay, _ code: VCP, _ value: UInt16) {
        let key = "\(display.key)/\(code.rawValue)"
        lock.withLock { pendingWrites[key] = value }
        queue.async {
            guard let value = self.lock.withLock({ self.pendingWrites.removeValue(forKey: key) }) else { return }
            display.channel.write(code, value: value)
        }
    }
}
