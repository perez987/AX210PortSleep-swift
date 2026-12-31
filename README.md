# AX210PortSleep

> The method it uses has been
> tested on a single computer so far (Z390, AX210, macOS 26.7.5). Use at your own risk.

Menu bar app in SwiftUI that stops a hackintosh with an Intel AX210 from waking up
right after going to sleep, without the GPRW patch, so that waking with a USB
keyboard or mouse still works. Before sleep it turns off Bluetooth and then the
ports of its USB hub; after wake it turns the ports back on and then Bluetooth, if
it was on before.

|  |
|:----|
| ![Main window](Images/Window.png) | 

**The order matters.** Cutting the port while Bluetooth is on can hang the card
until you shut the computer down and unplug it from power for several seconds. If
Bluetooth can't be turned off, the program doesn't cut anything.

Based on [BTPortSleep](https://github.com/laguillo/IntelBTUnified/issues/5), by *jzrodriguez98*.

There is also a version without interface, a background service installed from
Terminal:
[AX210PortSleep-fix-instant-wake-on-AX210-Bluetooth](https://github.com/perez987/AX210PortSleep-fix-instant-wake-on-AX210-Bluetooth).
**Use only one of them.**

## Requirements

- macOS 15 or later, and Xcode 26 to build the app
- Bluetooth must be connected through a USB hub that `uhubctl` can control
- MacPorts and uhubctl: `sudo port install uhubctl` (this also installs `libusb` automatically; macOS 26 needs libusb 1.0.30 or later, so run `sudo port selfupdate && sudo port upgrade libusb` if yours is older)
- No GPRW patch in OpenCore
- Bluetooth must already work
- Kexts, NVRAM and boot-args: see [EFI-for-Bluetooth.md](EFI-for-Bluetooth.md).

**Note**: Why install uhubctl using MacPorts instead of Homebrew? Homebrew has stopped providing support for Intel-based Macs; while it can still be used, installation requires compiling the source code from scratch, which is a slow process.

## 1. Find the hub

`sudo /opt/local/sbin/uhubctl -f`

Look for the hub that has `[8087:0032]` on one of its ports and note its number,
for example `20-11`. It will be different on each computer. If your Bluetooth
device isn't listed, this tool won't work for you.

**By default, all ports of that hub are turned off.** Nothing else should be
connected to it, least of all your keyboard or mouse.

## 2. Test by hand before using the app

**Turn Bluetooth off first** in Control Center and wait 5 seconds.
Replace `20-11` with your number:

`sudo /opt/local/sbin/uhubctl -e -f -l 20-11 -a off`

Put the Mac to sleep, wait two minutes and wake it with the USB keyboard or mouse.
Then:

`sudo /opt/local/sbin/uhubctl -e -f -l 20-11 -a on`

Wait 5 seconds, turn Bluetooth on and check that your devices connect.

If the Mac woke up by itself, don't use this app: the cause is something else on
your computer.

## 3. Build and set up the app

1. If you installed the scripts version, remove it first: run `sh uninstall.sh` from
   [its repository](https://github.com/perez987/AX210PortSleep-fix-instant-wake-on-AX210-Bluetooth).
   The app does nothing while that service is installed.
2. Open `Xcode-project/AX210PortSleep.xcodeproj` and run it, or build it and copy
   `AX210PortSleep.app` to `/Applications`. Don't use `~/Applications`: the
   scripts version installs there with the same name.
3. Choose the Bluetooth device. The AX210 is selected if it is found.
4. Turn on *Turn off before sleep* and allow the Bluetooth permission.
5. Click *Test*, with a USB keyboard or mouse at hand: Bluetooth turns off and on
   once, and the port is not touched.
6. Turn on *Open at login*: the app must be open to work.

Before cutting anything, the app checks that the device is still on the chosen
hub. Log: `~/Library/Logs/AX210PortSleep-App.log`

It is signed ad hoc by default. To use your own certificate, see
[Signing.xcconfig](Xcode-project/Config/Signing.xcconfig).

## Uninstall

Turn off *Open at login*, quit the app from its menu and delete it.

## Source code

| Folder in `Xcode-project` | Contents |
|---|---|
| `App` | Interface and translations (English and Spanish) |
| `Config` | Code signing settings |
| `Core` | Sleep sequence, USB, Bluetooth and log |
| `Design` | Source of the app icon (HTML/SVG, exported to PNG at 1024×1024) |
| `Tests` | Tests with simulated hardware: they never touch the ports |

## Limitations

- The Mac can't be woken over Bluetooth, only over USB or with the power button.
- It only works while a user is logged in, not at the login screen.
- After wake, Bluetooth takes a few seconds to come back.
- With ad hoc signing, macOS may ask for the Bluetooth permission again after each build.

## License

- GPL-3.0, see [LICENSE](LICENSE). Based on `BTPortSleep`, by *jzrodriguez98*
- `uhubctl` is a separate tool, under its own license: [LICENSE-uhubctl](LICENSE-uhubctl.txt)
