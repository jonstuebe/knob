# Display Volume

A menu bar app that makes the keyboard volume keys control an external monitor's
speakers over **DDC/CI**. It works when audio goes over DisplayPort, USB-C or
Thunderbolt and macOS greys out the volume slider. Apple Silicon only.

## How it works

1. **Volume keys:** a `CGEvent` tap watches `NX_SYSDEFINED` events (subtype 8)
   for volume up, volume down and mute. It needs Accessibility permission. A key
   is handled only when the default audio output is a display audio device whose
   volume macOS can't set. Otherwise the key goes to macOS as usual.
2. **Choosing the monitor:** a display audio device's CoreAudio UID starts with the
   monitor's EDID UUID (`10AC1234-…-2A1F-…_00000010`). The app matches that
   against the `EDID UUID` of each `IOMobileFramebufferShim` in the IORegistry,
   so two monitors of the same model are told apart.
3. **DDC:** each external port has a `DCPAVServiceProxy`. The private IOKit calls
   `IOAVServiceCreateWithService`, `IOAVServiceWriteI2C` and `IOAVServiceReadI2C`
   send MCCS commands to I2C address `0x37` over the DP AUX channel.
   VCP `0x62` is speaker volume. Mute sets the volume to 0 and restores it later,
   because many monitors ignore MCCS mute (`0x8D`).
4. **Overlay:** a third-party app can't show the real macOS 26 volume overlay.
   `OSDManager` requests reach `com.apple.SystemBanner` and are ignored. So the
   app draws a copy that matches the real window's size (352 × 149 pt), level
   (2005) and position (top-right of the screen with the active menu bar). It uses
   the system's Liquid Glass (`NSGlassEffectView`) and a real `NSSlider`.
   `DisplayVolume preview-hud 0.5` shows it for 3 seconds. Shift-Option with the
   volume keys changes the volume in quarter steps, like macOS.

## Build and run

```sh
./build.sh            # builds "build/Display Volume.app"
./build.sh install    # also copies it to ~/Applications and opens it
```

The first time it runs, allow it in **System Settings → Privacy & Security →
Accessibility**. The build signs with your Apple Development identity, so the
permission stays across rebuilds. With an ad-hoc signature you'd have to allow it
again after every build.

## Menu

- One section per monitor, with a volume slider, Mute and **Control over DDC**.
  When DDC control is off, the app sends nothing to that monitor.
- **Volume Keys Control Display Audio:** turns the key handling on or off.
- **Launch at Login**, **Rescan Displays** (also runs on its own after a display
  change or wake), **Quit**.

Opening the menu reads each enabled monitor's volume once, so the sliders show
changes made on the monitor's own menu.

## Command line

```sh
B="build/Display Volume.app/Contents/MacOS/DisplayVolume"
"$B" list                    # monitors and the audio output; no DDC traffic
"$B" get ABC123456789        # read the volume (index, serial or dispextN)
"$B" set ABC123456789 40     # set the volume
```

## Logging

Every DDC read and write is logged, so you can line them up with monitor events:

```sh
/usr/bin/log show --last 1h --predicate 'subsystem == "com.jonstuebe.displayvolume"'
```

## Notes

- Turn on DDC/CI in the monitor's own menu.
- DDC doesn't get through DisplayLink adapters or some docks and KVMs.
- If BetterDisplay or MonitorControl also handles the volume keys, turn that off
  in one of them, so the keys aren't handled twice.
