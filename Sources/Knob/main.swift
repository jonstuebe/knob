import AppKit

/// Command-line mode for testing without the menu bar app.
///   Knob list               displays and audio output (no DDC traffic)
///   Knob screens            which display each screen is, for the brightness keys (no DDC traffic)
///   Knob get <display> [volume|brightness|input]  read a value over DDC (default volume)
///   Knob set <display> <n>  set the volume over DDC
/// <display> is an index from `list`, a serial number or a port name (dispext0).
enum CLI {
    static let commands: Set = ["list", "screens", "get", "set", "caps"]

    static func run(_ args: [String]) -> Int32 {
        let displays = DisplayFinder.find()
        switch (args.first, args.count) {
        case ("list", 1):
            for (index, display) in displays.enumerated() {
                print("\(index)  \(display.port)  \(display.title)  EDID \(display.edidUUID ?? "-")")
            }
            if displays.isEmpty { print("No external displays with a DDC channel found.") }
            if let output = AudioOutput.current() {
                let match = displays.first { $0.edidUUID == output.edidUUID }
                print("""

                Audio output: \(output.name)
                  UID \(output.uid)
                  display audio: \(output.isDisplayAudio), macOS can set its volume: \(output.hasVolumeControl)
                  plays through: \(match?.title ?? "-")
                """)
            }
            return 0

        case ("screens", 1):
            for screen in NSScreen.screens {
                let port = ScreenMatcher.port(of: screen)
                let display = displays.first { $0.port == port }
                print("\(screen.localizedName)  \(screen.frame)  →  \(port ?? "-")  \(display?.title ?? "-")")
            }
            return 0

        case ("get", 2), ("get", 3):
            guard let display = pick(args[1], from: displays) else { return fail("No display matches \(args[1]).") }
            let name = args.count == 3 ? args[2] : "volume"
            guard let code = VCP.names[name] else { return fail("Feature must be volume, brightness or input.") }
            guard let result = display.channel.read(code) else { return fail("DDC read failed for \(display.title).") }
            print("\(display.title): \(name) \(result.current) of \(result.max)")
            return 0

        case ("caps", 2):
            guard let display = pick(args[1], from: displays) else { return fail("No display matches \(args[1]).") }
            guard let caps = display.channel.capabilities() else { return fail("DDC capabilities read failed for \(display.title).") }
            print(caps)
            return 0

        case ("set", 3):
            guard let display = pick(args[1], from: displays) else { return fail("No display matches \(args[1]).") }
            guard let value = UInt16(args[2]) else { return fail("Volume must be a number, 0 to the display's maximum (usually 100).") }
            guard display.channel.write(.volume, value: value) else { return fail("DDC write failed for \(display.title).") }
            print("\(display.title): volume set to \(value)")
            return 0

        default:
            return fail("Usage: Knob list | screens | get <display> [volume|brightness|input] | caps <display> | set <display> <volume>")
        }
    }

    private static func pick(_ query: String, from displays: [ExternalDisplay]) -> ExternalDisplay? {
        if let index = Int(query), displays.indices.contains(index) { return displays[index] }
        return displays.first {
            $0.serial?.caseInsensitiveCompare(query) == .orderedSame || $0.port == query
        }
    }

    private static func fail(_ message: String) -> Int32 {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        return 1
    }
}

let arguments = Array(CommandLine.arguments.dropFirst())
if let command = arguments.first, CLI.commands.contains(command) {
    exit(CLI.run(arguments))
}

let app = NSApplication.shared

// Developer aid: `Knob preview-hud [fraction] [brightness]` shows the overlay for 3 s.
if arguments.first == "preview-hud" {
    app.setActivationPolicy(.accessory)
    let hud = VolumeHUD()
    let fraction = arguments.count > 1 ? Double(arguments[1]) ?? 0.4 : 0.4
    let kind: VolumeHUD.Kind = arguments.count > 2 && arguments[2] == "brightness" ? .brightness : .volume(muted: false)
    hud.show(kind, fraction: fraction, title: "External Display")
    RunLoop.main.run(until: Date().addingTimeInterval(3))
    exit(0)
}

// Developer aid: `Knob preview-menubar [seconds]` adds every menu bar icon design
// to the menu bar side by side, in MenuBarIcon order (right to left), then quits.
if arguments.first == "preview-menubar" {
    app.setActivationPolicy(.accessory)
    let items = MenuBarIcon.allCases.map { icon -> NSStatusItem in
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = icon.image()
        item.button?.toolTip = icon.title
        return item
    }
    RunLoop.main.run(until: Date().addingTimeInterval(arguments.count > 1 ? Double(arguments[1]) ?? 8 : 8))
    _ = items
    exit(0)
}

let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
