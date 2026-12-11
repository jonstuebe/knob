import AppKit
import ApplicationServices
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let controller = VolumeController()
    private let hud = VolumeHUD()
    private var statusItem: NSStatusItem!
    private var keyTap: MediaKeyTap!
    private var sliders: [String: NSSlider] = [:]
    private var inputMenus: [InputMenu] = []
    private var permissionTimer: Timer?
    private var rescanWork: DispatchWorkItem?

    private var keysEnabled: Bool {
        get { !UserDefaults.standard.bool(forKey: "keysDisabled") }
        set { UserDefaults.standard.set(!newValue, forKey: "keysDisabled") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = MenuBarIcon.dial.image()
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        controller.onChange = { [weak self] display in self?.syncSlider(display) }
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

    // MARK: Volume keys

    private func handleKey(_ key: MediaKey, isDown: Bool, isRepeat: Bool, flags: NSEvent.ModifierFlags) -> Bool {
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
            }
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
        hud.show(fraction: fraction, muted: display.isMuted, title: display.name)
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
                menu.addItem(sliderItem(for: display))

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

                // Read the volume again in case it was changed on the monitor's own menu.
                controller.refresh(display)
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

    private func sliderItem(for display: ExternalDisplay) -> NSMenuItem {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 28))
        let icon = NSImageView(frame: NSRect(x: 16, y: 6, width: 16, height: 16))
        icon.image = NSImage(systemSymbolName: "speaker.fill", accessibilityDescription: nil)
        icon.contentTintColor = .secondaryLabelColor

        let slider = NSSlider(value: Double(display.volume ?? 0), minValue: 0, maxValue: Double(display.maxVolume),
                              target: self, action: #selector(sliderMoved(_:)))
        slider.frame = NSRect(x: 38, y: 4, width: 206, height: 20)
        slider.isContinuous = true
        slider.isEnabled = display.volume != nil // Turned on once the first read finishes.
        slider.identifier = NSUserInterfaceItemIdentifier(display.key)

        view.addSubview(icon)
        view.addSubview(slider)
        sliders[display.key] = slider

        let item = NSMenuItem()
        item.view = view
        return item
    }

    private func syncSlider(_ display: ExternalDisplay) {
        guard let slider = sliders[display.key], let volume = display.volume else { return }
        slider.maxValue = Double(display.maxVolume)
        slider.isEnabled = true
        if abs(slider.doubleValue - Double(volume)) >= 1 { slider.doubleValue = Double(volume) }
    }

    private func display(forKey key: String?) -> ExternalDisplay? {
        controller.displays.first { $0.key == key }
    }

    @objc private func sliderMoved(_ slider: NSSlider) {
        guard let display = display(forKey: slider.identifier?.rawValue) else { return }
        controller.setVolume(display, Int(slider.doubleValue.rounded()))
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
