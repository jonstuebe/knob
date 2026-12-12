<p align="center">
  <img src="Resources/icon-1024.png" width="128" alt="Knob icon">
</p>

# Knob

Your keyboard's volume and brightness keys, for your external monitors.

When a Mac sends audio over DisplayPort, USB-C or Thunderbolt, macOS can't change
the volume: the slider is greyed out and the volume keys do nothing. Knob
fixes that. It sends the volume to the monitor over **DDC/CI**, the same control
channel the monitor's own buttons use, and shows a macOS-style volume overlay.
The brightness keys work the same way for the monitor your pointer is on.

- Volume up, down and mute work as usual. Shift-Option with the volume keys gives quarter steps.
- Brightness keys change the monitor under the pointer, with the same overlay on that
  screen. On the built-in screen they work as usual.
- A Liquid Glass volume overlay in the macOS 26 style. It follows your Liquid Glass
  setting (Clear or Tinted).
- Picks the right monitor, even with two of the same model.
- Leaves the keys alone for any other audio output, such as built-in speakers or AirPods.
- Menu bar menu with volume and brightness sliders and mute for each monitor, an Input submenu to
  switch the monitor's video input, and a switch to turn DDC off for a monitor.
- Small. It doesn't poll the monitors: it talks to one only when you press a key or
  open the menu.

## Requirements

- A Mac with Apple silicon (M1 or later). Intel Macs aren't supported.
- macOS 14 Sonoma or later. The Liquid Glass overlay needs macOS 26; earlier
  versions get a blurred one.
- A monitor with built-in speakers or an audio-out jack that supports DDC/CI.
  On many monitors you have to turn on DDC/CI in the monitor's own menu.

DDC doesn't get through DisplayLink adapters or some docks and KVM switches.

## Install

1. Download `Knob-<version>.zip` from the
   [latest release](https://github.com/jonstuebe/knob/releases/latest).
2. Unzip it and move **Knob** to your Applications folder.
3. Open it. When macOS asks, allow it under **System Settings → Privacy & Security →
   Accessibility**. It needs this to see the volume and brightness keys.
4. Optional: turn on **Launch at Login** in its menu.

The release is signed with a Developer ID and notarized by Apple.

## How it works

1. **Volume keys:** a `CGEvent` tap watches the system-defined key events for volume
   up, down and mute. It acts only when the default audio output is a monitor whose
   volume macOS can't set. Every other key, and every other output, is left to macOS.
2. **Finding the monitor:** a display's CoreAudio device UID starts with the monitor's
   EDID UUID (for example `10AC1234-…-2A1F-…_00000010`). The app matches it against
   the `EDID UUID` of each display framebuffer in the IORegistry, which tells two
   identical monitors apart.
3. **DDC:** each external display port has a `DCPAVServiceProxy` in the IORegistry.
   The private IOKit functions `IOAVServiceWriteI2C` and `IOAVServiceReadI2C` send
   MCCS commands to I²C address `0x37` over the DisplayPort AUX channel.
   VCP `0x62` is speaker volume and `0x60` the input source. Mute sets the volume to 0 and restores it later,
   because many monitors ignore the MCCS mute code (`0x8D`).
4. **Brightness keys:** the same tap watches brightness up and down, and finds the screen
   under the pointer. Two monitors of the same model can report the same CoreGraphics
   serial number, so the screen is matched through CoreDisplay's `IODisplayLocation`,
   whose `dispextN` is the IORegistry port of the display's DDC channel. VCP `0x10` is
   brightness. On the built-in screen, or a monitor with DDC turned off, the key goes to macOS.
5. **Overlay:** macOS 26 doesn't let other apps show the system volume overlay,
   so Knob draws a copy. It has the same size and position as the system
   one and uses `NSGlassEffectView`.

### Private APIs

DDC on Apple silicon needs private IOKit functions, and matching a screen to its monitor
uses the private `CoreDisplay_DisplayCreateInfoDictionary`. That means Knob can't be
in the Mac App Store, and a future macOS update could break it. MonitorControl,
BetterDisplay and m1ddc depend on the same functions.

## Build from source

You need Xcode 26 or later (the macOS 26 SDK).

```sh
git clone https://github.com/jonstuebe/knob.git
cd knob
./build.sh            # builds "build/Knob.app"
./build.sh install    # also copies it to ~/Applications and opens it
```

`build.sh` signs with `$SIGN_IDENTITY` if it's set, otherwise with your first
"Apple Development" identity, otherwise ad-hoc. macOS ties the Accessibility
permission to the signature, and an ad-hoc signature changes on every build, so with
ad-hoc signing you'd have to allow it again after each rebuild.

`scripts/release.sh` makes a signed, notarized zip. See the comments at the top of it.

### Command line

The app binary also works as a small DDC tool:

```sh
B="build/Knob.app/Contents/MacOS/Knob"
"$B" list                    # monitors and the audio output; sends nothing to the monitors
"$B" screens                 # which monitor each screen is; sends nothing
"$B" get 0                   # read the volume (index from list, serial or dispextN)
"$B" get 0 brightness        # or brightness, or input (the current input code)
"$B" caps 0                  # the monitor's DDC capabilities string (takes about a second)
"$B" set 0 40                # set the volume
"$B" preview-hud 0.5         # show the overlay for 3 seconds (add "brightness" for sun icons)
```

### Logging

Every DDC read and write is logged:

```sh
/usr/bin/log show --last 1h --predicate 'subsystem == "com.jonstuebe.knob"'
```

## Using it with other display apps

If BetterDisplay, MonitorControl or Lunar also handles the volume or brightness keys, turn
that off in one of them, so a key press doesn't change things twice.

## Credits

The DDC/CI message format and the `IOAVService` approach on Apple silicon come from
the work of [m1ddc](https://github.com/waydabber/m1ddc) and
[MonitorControl](https://github.com/MonitorControl/MonitorControl).

## License

[MIT](LICENSE)
