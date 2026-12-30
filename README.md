# AX210PortSleep

> Tested on a single computer so far (Z390, AX210, macOS 26.7.5). Use at your own risk.

Stops a hackintosh with an Intel AX210 from waking up right after going to sleep,
without the GPRW patch, so that waking with a USB keyboard or mouse still works.
Before sleep it turns off Bluetooth and then the ports of its USB hub; after wake
it turns the ports back on and then Bluetooth, if it was on before.

**The order matters.** Cutting the port while Bluetooth is on can hang the card
until you shut the computer down and unplug it from power for several seconds. If
Bluetooth can't be turned off, the program doesn't cut anything.

Based on BTPortSleep, by *jzrodriguez98*:
https://github.com/laguillo/IntelBTUnified/issues/5

There are two ways to use it. **Use only one of them**:

- **The scripts**, described below: a background service installed from Terminal.
- **The app**, a menu bar app in SwiftUI: see [The app](#the-app). It hasn't been
  tested yet with real sleep cycles.

## Requirements

- Bluetooth must be connected through a USB hub that `uhubctl` can control.
- Developer tools: `xcode-select --install`
- MacPorts and uhubctl: `sudo port install uhubctl` (on macOS 26, libusb 1.0.30 or later)
- No GPRW patch in OpenCore
- Bluetooth must already work
- Kexts, NVRAM and boot-args: see [EFI-for-Bluetooth.md](EFI-for-Bluetooth.md).

## 1. Find the hub

    sudo /opt/local/sbin/uhubctl -f

Look for the hub that has `[8087:0032]` on one of its ports and note its number,
for example `20-11`. It will be different on each computer. If it isn't listed,
this tool won't work for you.

**All ports of that hub are turned off.** Nothing else should be connected to it,
least of all your keyboard or mouse.

## 2. Test by hand before installing

**Turn Bluetooth off first** in Control Center and wait 5 seconds.
Replace `20-11` with your number:

    sudo /opt/local/sbin/uhubctl -e -f -l 20-11 -a off

Put the Mac to sleep, wait two minutes and wake it with the USB keyboard or mouse.
Then:

    sudo /opt/local/sbin/uhubctl -e -f -l 20-11 -a on

Wait 5 seconds, turn Bluetooth on and check that your devices connect.

If the Mac woke up by itself, don't install this: the cause is something else on
your computer.

## 3. Install

From this folder, with Bluetooth on and **without sudo**:

    sh install.sh 20-11

macOS will ask for Bluetooth permission for AX210PortSleep: click Allow. The
installer then turns Bluetooth off and on once, and should report
`self-test passed`. Keep a USB keyboard or mouse at hand.

If your Bluetooth device isn't `8087:0032`, add its ID: `sh install.sh 20-11 8087:0033`

Log: `~/Library/Logs/AX210PortSleep.log`

## Uninstall

    sh uninstall.sh

## The app

Requires macOS 15 or later, Xcode 26 to build it, and `uhubctl`, as above.

1. If you installed the service, remove it first: `sh uninstall.sh`. The app
   does nothing while the service is installed.
2. Open `AX210PortSleep.xcodeproj` and run it, or build it and copy
   `AX210PortSleep.app` to `/Applications`. Don't use `~/Applications`: the
   scripts install there with the same name.
3. Choose the Bluetooth device. The AX210 is selected if it is found.
4. Turn on *Turn off before sleep* and allow the Bluetooth permission.
5. Click *Test*, and turn on *Open at login*: the app must be open to work.

Before cutting anything, the app checks that the device is still on the chosen
hub. Log: `~/Library/Logs/AX210PortSleep-App.log`

It is signed ad hoc by default. To use your own certificate, see
`Config/Signing.xcconfig`.

| Folder | Contents |
|---|---|
| `App` | Interface and translations (English and Spanish) |
| `Core` | Sleep sequence, USB, Bluetooth and log |
| `Design` | Source of the app icon (HTML/SVG, exported to PNG at 1024×1024) |
| `Tests` | Tests with simulated hardware: they never touch the ports |

## Limitations

- The Mac can't be woken over Bluetooth, only over USB or with the power button.
- It only works while a user is logged in, not at the login screen.
- After wake, Bluetooth takes a few seconds to come back.
- If you install it again, macOS may ask for the permission again.

## License

- GPL-3.0, see [LICENSE](LICENSE). Based on `BTPortSleep`, by *jzrodriguez98*.
- `uhubctl` is a separate tool, under its own license: [LICENSE-uhubctl](LICENSE-uhubctl).
