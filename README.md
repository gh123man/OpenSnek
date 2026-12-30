<p align="center">
  <img src="OpenSnek/App/Resources/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png" alt="open-snek app icon" width="200">
</p>

<h1 align="center">OpenSnek</h1>

<p align="center">
  Configure supported Razer devices on macOS without Synapse, Windows, or vendor lock-in.
</p>

<h2 align="center"><a href="https://github.com/gh123man/OpenSnek/releases">Download</a></h2>

![OpenSnek window and menu bar DPI controls on a macOS desktop](docs/media/screenshots/desktop.webp)

OpenSnek is an open source native macOS app for configuring supported Razer devices over USB or Bluetooth. It supports a range of mice and offers early lighting-only support for select keyboards, keypads, and charging accessories.

## Highlights

- Lightweight native macOS app bundle with no unnecessary runtime bloat
- Very low idle and background overhead, so it stays out of the way when you are not using it
- Customize DPI stages and lighting on supported devices
- Optional menu bar control for quick, on-the-fly DPI adjustments
- Manage onboard profiles on supported devices
- Rebind supported buttons and save their mappings to onboard storage

## Supported Devices

![Wired USB][usb] Wired USB · ![2.4 GHz dongle][dongle] 2.4 GHz dongle · ![Bluetooth][bt] Bluetooth

† Mapped connection, awaiting hardware validation. [How to validate](docs/development/VALIDATE_MAPPED_CONNECTION.md)

[usb]: docs/media/protocols/usb-symbol.svg "Wired USB"
[dongle]: docs/media/protocols/usb-drive.svg "2.4 GHz dongle"
[bt]: docs/media/protocols/bluetooth.svg "Bluetooth"

### Mice

| Device | Protocol&nbsp;support | Limitations |
|---|:---:|---|
| Basilisk V4 HyperSpeed | ![Wired USB][usb] ![2.4 GHz dongle][dongle] ![Bluetooth][bt] | Bluetooth has no lighting effects or polling rate adjustment. |
| Basilisk V3 X HyperSpeed | ![2.4 GHz dongle][dongle] ![Bluetooth][bt] | Bluetooth lighting is limited to static colors. |
| Basilisk V3 | ![Wired USB][usb]† | |
| Basilisk V3 Pro | ![Wired USB][usb] ![2.4 GHz dongle][dongle] ![Bluetooth][bt] | Bluetooth lighting is limited to static colors. |
| Basilisk V3 35K | ![Wired USB][usb] | |
| Basilisk Mobile | ![Wired USB][usb] ![2.4 GHz dongle][dongle] ![Bluetooth][bt] | Bluetooth brightness resets when the mouse turns on. |
| Basilisk V3 Pro 35K Phantom Green Edition | ![Wired USB][usb]† ![2.4 GHz dongle][dongle]† ![Bluetooth][bt] | No onboard profile management or USB software lighting. |
| Orochi V2 | ![Bluetooth][bt] | No dongle support. |
| Naga Pro | ![Wired USB][usb] ![2.4 GHz dongle][dongle] ![Bluetooth][bt] | No scroll-wheel settings |
| Naga V2 Pro | ![Wired USB][usb] ![2.4 GHz dongle][dongle] ![Bluetooth][bt] | No scroll-wheel settings. The two top DPI buttons can’t be remapped. |
| Naga V2 HyperSpeed | ![2.4 GHz dongle][dongle] ![Bluetooth][bt] | No lighting, scroll-wheel settings or onboard profile management. |
| Naga V3 Pro | ![Wired USB][usb] ![2.4 GHz dongle][dongle] ![Bluetooth][bt] | No scroll-wheel settings or onboard profile management |
| Basilisk (2017) | ![Wired USB][usb] | No button remapping |
| Basilisk X HyperSpeed | ![2.4 GHz dongle][dongle] | No Bluetooth support. No lighting or scroll-wheel settings. |
| Lancehead Tournament Edition | ![Wired USB][usb] | No button remapping |

OpenSnek 1.6.0 is the first stable release with wired USB support for the Basilisk V4 HyperSpeed.

### Lighting-only devices

| Device | Protocol&nbsp;support |
|---|:---:|
| Huntsman Mini | ![Wired USB][usb] |
| Ornata V2 | ![Wired USB][usb] |
| Tartarus Pro | ![Wired USB][usb] |
| Mouse Dock | ![Wired USB][usb] |
| Mouse Dock Pro | ![Wired USB][usb] |

[Add support for a new device](docs/development/ADDING_DEVICE_SUPPORT.md)

The table tracks the current source. For the same device, OpenSnek shares controls between
the cable and dongle by default. The [full feature matrix](docs/DEVICE_SUPPORT.md) lists exceptions and identifies
which connections maintainers and contributors tested.

## Motivation

Razer does not support the Basilisk V3 X HyperSpeed on macOS at all, so this project started by reverse engineering the BLE protocol from Windows traffic between the mouse and Synapse.

The goal is to make supported Razer devices configurable on macOS without needing Synapse, Windows, or a second machine just to change settings.

More device support is welcome, whether that comes from new hardware captures or pull requests. For USB protocol reference work, this project also builds on the excellent documentation and reverse-engineering effort from [OpenRazer](https://github.com/openrazer/openrazer).

## Download and Install

1. Download the latest DMG from [GitHub Releases](https://github.com/gh123man/OpenSnek/releases).
2. Open the DMG.
3. Drag `OpenSnek.app` into `Applications`.
4. Launch `OpenSnek`.

Requires macOS 14 or later.

If macOS asks for permissions:

- For USB control, grant `Input Monitoring` to `OpenSnek` in `System Settings > Privacy & Security`.
- For Bluetooth control, allow Bluetooth access when prompted.

## Documentation

[Build from source](OpenSnek/README.md#build--run) · [Project docs](docs/README.md) · [Apache 2.0 license](LICENSE)
