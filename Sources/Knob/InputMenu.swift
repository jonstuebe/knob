import AppKit

/// One monitor's Input submenu. Reads the input list and the current input only when it opens,
/// so opening the main menu sends no extra DDC traffic.
final class InputMenu: NSObject, NSMenuDelegate {
    let menu = NSMenu(title: "Input")
    private let display: ExternalDisplay
    private let controller: VolumeController
    private var current: UInt8?

    init(display: ExternalDisplay, controller: VolumeController) {
        self.display = display
        self.controller = controller
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        showStatus("Reading inputs…")
    }

    func menuWillOpen(_ menu: NSMenu) {
        controller.inputSources(display) { [weak self] codes in
            guard let self else { return }
            self.fill(codes)
            self.controller.currentInput(self.display) { [weak self] code in
                self?.current = code
                self?.updateChecks()
            }
        }
    }

    private func showStatus(_ text: String) {
        menu.removeAllItems()
        let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
        item.isEnabled = false
        menu.addItem(item)
    }

    private func fill(_ codes: [UInt8]) {
        menu.removeAllItems()
        for code in codes {
            let item = NSMenuItem(title: InputSource.name(code), action: #selector(pick(_:)), keyEquivalent: "")
            item.target = self
            item.tag = Int(code)
            menu.addItem(item)
        }
        updateChecks()
    }

    private func updateChecks() {
        for item in menu.items where item.action != nil {
            item.state = current.map { Int($0) == item.tag } == true ? .on : .off
        }
    }

    @objc private func pick(_ item: NSMenuItem) {
        let code = UInt8(item.tag)
        guard code != current else { return }
        controller.setInput(display, code)
        current = code
    }
}
