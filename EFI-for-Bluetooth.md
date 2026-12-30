# Intel AX210 Bluetooth in the EFI (OpenCore)

Configuration with which the Bluetooth of an Intel AX210 (USB `8087:0032`) works
and connects an Apple keyboard on this computer:

- Z390 motherboard
- 9900K
- OpenCore 1.0.8
- MacPro7,1 SMBIOS
- macOS Tahoe 26.7.5.

This is a reference, not an EFI to copy as a whole: the USB map, the SMBIOS and
the SSDTs are specific to each computer.

## Summary

Where and What:

`Kernel > Add`
- Lilu
- IntelBluetoothFirmware
- BlueToolFixup
- IntelBTPatcher
- USB map.

`NVRAM > Add`
- `bluetoothInternalControllerInfo`
- `bluetoothExternalDongleFailed`
- `boot-args` → none for Bluetooth.

## Kexts

### Required for Bluetooth

In this order in `config.plist`. Lilu always goes first.

| Kext | Version | What it does |
|---|---|---|
| `Lilu.kext` | 1.7.2 | Base required by BlueToolFixup and IntelBTPatcher. |
| `IntelBluetoothFirmware.kext` | 2.5.3 | Uploads the firmware to the card on every boot. Without it, the AX210 doesn't work as a Bluetooth controller. |
| `BlueToolFixup.kext` | 2.7.2 | Patches `bluetoothd` so that it accepts a non-Apple card. Required since macOS 12. Version 2.7.2 adds the macOS 26 patches. |
| `IntelBTPatcher.kext` | 2.5.3 | Fixes communication between macOS and Intel cards. |

**Sources**:

- [IntelBluetoothFirmware and IntelBTPatcher](https://github.com/lshbluesky/IntelBluetoothFirmware/releases)
- [BlueToolFixup, included in BrcmPatchRAM](https://github.com/acidanthera/BrcmPatchRAM/releases)
- [Lilu](https://github.com/acidanthera/Lilu/releases)

**Notes**:

- Always take `IntelBluetoothFirmware` and `IntelBTPatcher` from the same download.
- From `BrcmPatchRAM`, only `BlueToolFixup` is needed. The others are for Broadcom.
- Don't use `IntelBluetoothInjector.kext`: it is for macOS 11 and earlier.
- Version 2.5.4 is available → It allows the card to be suspended over USB when
  idle. It hasn't been tested here. Since it affects USB power, it is best tested
  separately, not at the same time as AX210PortSleep.

### USB map

| Kext | Notes |
|---|---|
| `USBMap.kext` | Port map of **this** computer. It won't work on another one: make your own. |

The Bluetooth USB port must be in the map and set as **internal (type 255)**. Here
it is HS07, and the card is connected through a USB hub attached to that port.

### WiFi

| Kext | Status | Notes |
|---|---|---|
| `itlwm.kext` 2.4.1 | Enabled | WiFi for the AX210. Not involved in Bluetooth. |
| `AirportItlwm.kext` 2.4.1 | Disabled | Alternative to the previous one. Enable only one of the two. |
| `SimpleBCM.kext` 1.2.2 | Disabled | For the Broadcom card normally used in this computer. Not needed with Intel. |

## NVRAM keys

In `NVRAM > Add > 7C436110-AB2A-4BBB-A880-FE41995C9F82`:

| Key | Type | Value |
|---|---|---|
| `bluetoothInternalControllerInfo` | Data | `00000000 00000000 00000000 0000` (14 bytes) |
| `bluetoothExternalDongleFailed` | Data | `00` (1 byte) |

```xml
<key>bluetoothExternalDongleFailed</key>
<data>AA==</data>
<key>bluetoothInternalControllerInfo</key>
<data>AAAAAAAAAAAAAAAAAAA=</data>
```

BlueToolFixup has required both since version 2.7.0. They keep `bluetoothd` from
relying on data about another controller stored in NVRAM.

Also add both names to `NVRAM > Delete`, under the same identifier. Otherwise,
OpenCore doesn't replace a value that already exists, for example after changing
cards.

To check them on the running system:

`nvram -p | grep -i bluetooth`

## boot-args

None are needed for Bluetooth.

## Sleep

These kexts make Bluetooth work, but on this computer they **don't stop the AX210
from waking the Mac** right after it goes to sleep, not even with Bluetooth off.
AX210PortSleep takes care of that: see [README.md](README.md).

The GPRW patch is not used: it fixes sleep, but prevents waking with the USB
keyboard or mouse (wakes only via power button).

## Check that everything is loaded

```bash
kmutil showloaded | grep -iE 'IntelB|BlueTool|Lilu'
system_profiler SPBluetoothDataType | head -12
```

All four kexts and `State: On` should be listed. It is normal for the chipset to
appear as `THIRD_PARTY_DONGLE`: that is how it looks on this computer when it
works.

After changing kexts, **shut down completely** instead of restarting, so that the
firmware is uploaded to the card from scratch.
