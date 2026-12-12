import AppKit
import ApplicationServices
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let controller = VolumeController()
    private let hud = VolumeHUD()
    private var statusItem: NSStatusItem!
    private var keyTap: MediaKeyTap!
    /// Keyed by display and VCP code, like the controller's writes.
    private var sliders: [String: NSSlider] = [:]
    private var inputMenus: [InputMenu] = []
    private var permissionTimer: Timer?
    private var rescanWork: DispatchWorkItem?

    private var keysEnabled: Bool {
        get { !UserDefaults.standard.bool(forKey: "keysDisabled") }
        set { UserDefaults.standard.set(!newValue, forKey: "keysDisabled") }
    }

    private var brightnessKeysEnabled: Bool {
        get { !UserDefaults.standard.bool(forKey: "brightnessKeysDisabled") }
        set { UserDefaults.standard.set(!newValue, forKey: "brightnessKeysDisabled") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = MenuBarIcon.dial.image()
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        controller.onChange = { [weak self] display in self?.syncSliders(display) }
        controller.rescan()

        keyTap = MediaKeyTap { [weak self] key, isDown, isRepeat, flags in
            self?.handleKey(key, isDown: isDown, isRepeat: isRepeat, flags: flags) ?? false
        }
        startKeyTapWhenTrusted(prompt: true)

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in self?.scheduleRescan() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in self?.scheduleRescan() }
    }

    // MARK: Volume and brightness keys

    private func handleKey(_ key: MediaKey, isDown: Bool, isRepeat: Bool, flags: NSEvent.ModifierFlags) -> Bool {
        if key == .brightnessUp || key == .brightnessDown {
            return handleBrightnessKey(up: key == .brightnessUp, isDown: isDown, flags: flags)
        }
        guard keysEnabled else { return false }
        let targets = keyTargets()
        guard !targets.isEmpty else { return false } // Not display audio: let macOS handle it.
        guard isDown else { return true } // Consume the key-up too.

        let fine = flags.contains(.shift) && flags.contains(.option)
        for display in targets {
            switch key {
            case .volumeUp, .volumeDown:
                controller.step(display, up: key == .volumeUp, fine: fine) { [weak self] in self?.showHUD(display) }
            case .mute:
                if !isRepeat { controller.toggleMute(display) { [weak self] in self?.showHUD(display) } }
            case .brightnessUp, .brightnessDown:
                break // Handled above.
            }
        }
        return true
    }

    /// Brightness keys change the external display under the pointer. On the built-in screen,
    /// or a display with DDC turned off, the key goes to macOS as usual.
    private func handleBrightnessKey(up: Bool, isDown: Bool, flags: NSEvent.ModifierFlags) -> Bool {
        guard brightnessKeysEnabled,
              let screen = ScreenMatcher.screenUnderPointer(),
              let port = ScreenMatcher.port(of: screen),
              let display = controller.displays.first(where: { $0.port == port }),
              controller.isEnabled(display) else { return false }
        guard isDown else { return true } // Consume the key-up too.

        let fine = flags.contains(.shift) && flags.contains(.option)
        controller.stepBrightness(display, up: up, fine: fine) { [weak self] in
            let fraction = Double(display.brightness ?? 0) / Double(display.maxBrightness)
            self?.hud.show(.brightness, fraction: fraction, title: display.name, on: screen)
        }
        return true
    }

    /// The displays the volume keys should control: the ones the default audio output plays through,
    /// but only when macOS can't set that device's volume itself.
    private func keyTargets() -> [ExternalDisplay] {
        guard let output = AudioOutput.current(), output.isDisplayAudio, !output.hasVolumeControl else { return [] }
        return displays(playing: output).filter(controller.isEnabled)
    }

    /// Matches by EDID UUID, which tells apart two monitors of the same model.
    /// Falls back to matching by product name.
    private func displays(playing output: AudioOutput) -> [ExternalDisplay] {
        guard output.isDisplayAudio else { return [] }
        let exact = controller.displays.filter { $0.edidUUID == output.edidUUID }
        return exact.isEmpty ? controller.displays.filter { $0.name == output.name } : exact
    }

    private func showHUD(_ display: ExternalDisplay) {
        let fraction = Double(display.volume ?? 0) / Double(display.maxVolume)
        hud.show(.volume(muted: display.isMuted), fraction: fraction, title: display.name)
    }

    private func startKeyTapWhenTrusted(prompt: Bool) {
        let options = ["AXTrustedCheckOptionPrompt": prompt] as CFDictionary
        if AXIsProcessTrustedWithOptions(options), keyTap.start() {
            permissionTimer?.invalidate()
            permissionTimer = nil
            return
        }
        if permissionTimer == nil {
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                self?.startKeyTapWhenTrusted(prompt: false)
            }
        }
    }

    private func scheduleRescan() {
        rescanWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.controller.rescan() }
        rescanWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        sliders.removeAll()
        inputMenus.removeAll()

        let playing = AudioOutput.current().map(displays(playing:)) ?? []

        if controller.displays.isEmpty {
            let item = NSMenuItem(title: "No external displays found", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }

        for display in controller.displays {
            let isPlaying = playing.contains { $0 === display }
            menu.addItem(.sectionHeader(title: display.title + (isPlaying ? "  (audio output)" : "")))

            if controller.isEnabled(display) {
                menu.addItem(sliderItem(for: display, .volume))
                menu.addItem(sliderItem(for: display, .brightness))

                let mute = NSMenuItem(title: "Mute", action: #selector(toggleMute(_:)), keyEquivalent: "")
                mute.target = self
                mute.representedObject = display
                mute.state = display.isMuted ? .on : .off
                menu.addItem(mute)

                let inputs = InputMenu(display: display, controller: controller)
                inputMenus.append(inputs)
                let input = NSMenuItem(title: "Input", action: nil, keyEquivalent: "")
                input.submenu = inputs.menu
                menu.addItem(input)

                // Read again in case they were changed on the monitor's own menu.
                controller.refresh(display)
                controller.refreshBrightness(display)
            }

            let ddc = NSMenuItem(title: "Control over DDC", action: #selector(toggleDDC(_:)), keyEquivalent: "")
            ddc.target = self
            ddc.representedObject = display
            ddc.state = controller.isEnabled(display) ? .on : .off
            menu.addItem(ddc)
            menu.addItem(.separator())
        }

        let keys = NSMenuItem(title: "Volume Keys Control Display Audio", action: #selector(toggleKeys), keyEquivalent: "")
        keys.target = self
        keys.state = keysEnabled ? .on : .off
        menu.addItem(keys)

        let brightnessKeys = NSMenuItem(title: "Brightness Keys Control Display Under Pointer",
                                        action: #selector(toggleBrightnessKeys), keyEquivalent: "")
        brightnessKeys.target = self
        brightnessKeys.state = brightnessKeysEnabled ? .on : .off
        menu.addItem(brightnessKeys)

        if !keyTap.isRunning {
            let grant = NSMenuItem(title: "Allow Accessibility Access…", action: #selector(openAccessibility), keyEquivalent: "")
            grant.target = self
            menu.addItem(grant)
        }

        if Bundle.main.bundleIdentifier != nil {
            let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
            login.target = self
            login.state = SMAppService.mainApp.status == .enabled ? .on : .off
            menu.addItem(login)
        }

        let rescan = NSMenuItem(title: "Rescan Displays", action: #selector(rescanNow), keyEquivalent: "")
        rescan.target = self
        menu.addItem(rescan)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Knob", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    /// The current value and maximum a slider shows, nil until the first read finishes.
    private func sliderValue(_ display: ExternalDisplay, _ code: VCP) -> (value: Int?, max: Int) {
        code == .brightness ? (display.brightness, display.maxBrightness) : (display.volume, display.maxVolume)
    }

    private func sliderItem(for display: ExternalDisplay, _ code: VCP) -> NSMenuItem {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 28))
        let icon = NSImageView(frame: NSRect(x: 16, y: 6, width: 16, height: 16))
        icon.image = NSImage(systemSymbolName: code == .brightness ? "sun.max.fill" : "speaker.fill",
                             accessibilityDescription: code == .brightness ? "Brightness" : "Volume")
        icon.contentTintColor = .secondaryLabelColor

        let (value, max) = sliderValue(display, code)
        let slider = NSSlider(value: Double(value ?? 0), minValue: 0, maxValue: Double(max),
                              target: self, action: #selector(sliderMoved(_:)))
        slider.frame = NSRect(x: 38, y: 4, width: 206, height: 20)
        slider.isContinuous = true
        slider.isEnabled = value != nil // Turned on once the first read finishes.
        slider.identifier = NSUserInterfaceItemIdentifier(display.key)
        slider.tag = Int(code.rawValue)

        view.addSubview(icon)
        view.addSubview(slider)
        sliders["\(display.key)/\(code.rawValue)"] = slider

        let item = NSMenuItem()
        item.view = view
        return item
    }

    private func syncSliders(_ display: ExternalDisplay) {
        for code in [VCP.volume, .brightness] {
            let (value, max) = sliderValue(display, code)
            guard let slider = sliders["\(display.key)/\(code.rawValue)"], let value else { continue }
            slider.maxValue = Double(max)
            slider.isEnabled = true
            if abs(slider.doubleValue - Double(value)) >= 1 { slider.doubleValue = Double(value) }
        }
    }

    private func display(forKey key: String?) -> ExternalDisplay? {
        controller.displays.first { $0.key == key }
    }

    @objc private func sliderMoved(_ slider: NSSlider) {
        guard let display = display(forKey: slider.identifier?.rawValue) else { return }
        let value = Int(slider.doubleValue.rounded())
        if slider.tag == Int(VCP.brightness.rawValue) {
            controller.setBrightness(display, value)
        } else {
            controller.setVolume(display, value)
        }
    }

    @objc private func toggleMute(_ item: NSMenuItem) {
        guard let display = item.representedObject as? ExternalDisplay else { return }
        controller.toggleMute(display)
    }

    @objc private func toggleDDC(_ item: NSMenuItem) {
        guard let display = item.representedObject as? ExternalDisplay else { return }
        controller.setEnabled(display, !controller.isEnabled(display))
    }

    @objc private func toggleKeys() { keysEnabled.toggle() }

    @objc private func toggleBrightnessKeys() { brightnessKeysEnabled.toggle() }

    @objc private func rescanNow() { controller.rescan() }

    @objc private func openAccessibility() {
        startKeyTapWhenTrusted(prompt: true)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
        }
    }
}
