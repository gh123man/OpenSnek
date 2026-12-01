<p align="center">
  <img src="OpenSnek/App/Resources/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png" alt="open-snek app icon" width="200">
</p>

<h1 align="center">OpenSnek</h1>

<p align="center">
  Configure supported Razer devices on macOS without Synapse, Windows, or vendor lock-in.
</p>

<h2 align="center"><a href="https://github.com/gh123man/OpenSnek/releases">Download</a></h2>

![OpenSnek window and menu bar DPI controls on a macOS desktop](docs/media/screenshots/desktop.png)

OpenSnek is an open source native macOS app for configuring supported Razer devices over USB or Bluetooth. It supports a range of mice and offers early lighting-only support for select keyboards, keypads, and charging accessories.

## Highlights

- Lightweight native macOS app bundle with no unnecessary runtime bloat
- Very low idle and background overhead, so it stays out of the way when you are not using it
- Optional menu bar control for quick, on-the-fly DPI adjustments
- Manage onboard profiles on supported devices
- Rebind supported buttons and save their mappings to onboard storage

## Supported Devices

![Wired USB][usb] Wired USB · ![2.4 GHz dongle][dongle] 2.4 GHz dongle · ![Bluetooth][bt] Bluetooth

† Mapped connection, awaiting hardware validation.

[usb]: docs/media/protocols/usb-symbol.svg "Wired USB"
[dongle]: docs/media/protocols/usb-drive.svg "2.4 GHz dongle"
[bt]: docs/media/protocols/bluetooth.svg "Bluetooth"

### Mice

| Device | Protocol&nbsp;support | Main limitations |
|---|:---:|---|
| Basilisk V4 HyperSpeed | ![Wired USB][usb] ![2.4 GHz dongle][dongle] ![Bluetooth][bt] | All 12 button and wheel actions are mapped. Three still need testing over the cable. Use the cable or dongle to change lighting effects and polling rate. |
| Basilisk V3 X HyperSpeed | ![2.4 GHz dongle][dongle] ![Bluetooth][bt] | Bluetooth lighting: static only |
| Basilisk V3 | ![Wired USB][usb]† | Awaiting hardware validation |
| Basilisk V3 Pro | ![Wired USB][usb] ![2.4 GHz dongle][dongle] ![Bluetooth][bt] | Bluetooth lighting: static only |
| Basilisk V3 35K | ![Wired USB][usb] |  |
| Basilisk Mobile | ![Wired USB][usb] ![2.4 GHz dongle][dongle] ![Bluetooth][bt] | Bluetooth brightness resets at power-on |
| Basilisk V3 Pro 35K Phantom Green Edition | ![Wired USB][usb]† ![2.4 GHz dongle][dongle]† ![Bluetooth][bt] | No onboard profiles or USB software lighting; Bluetooth: restore-on-connect |
| Orochi V2 | ![Bluetooth][bt] | OpenSnek does not yet support the dongle. Button remapping awaits validation; no RGB hardware |
| Naga Pro | ![Wired USB][usb] ![2.4 GHz dongle][dongle] ![Bluetooth][bt] | No scroll-wheel settings |
| Naga V2 Pro | ![Wired USB][usb] ![2.4 GHz dongle][dongle] ![Bluetooth][bt] | No scroll-wheel settings; top DPI buttons read-only |
| Naga V3 Pro | ![Wired USB][usb] ![2.4 GHz dongle][dongle] ![Bluetooth][bt] | No scroll-wheel settings or onboard profile management |
| Basilisk (2017) | ![Wired USB][usb] | No button remapping |
| Lancehead Tournament Edition | ![Wired USB][usb] | No button remapping |

Wired USB support for the Basilisk V4 HyperSpeed is available in nightly builds after 1.5.1.

### Lighting-only devices

| Device | Protocol&nbsp;support |
|---|:---:|
| Huntsman Mini | ![Wired USB][usb] |
| Tartarus Pro | ![Wired USB][usb] |
| Mouse Dock | ![Wired USB][usb] |
| Mouse Dock Pro | ![Wired USB][usb] |

The table tracks the current source. For the same device, OpenSnek shares controls between
the cable and dongle by default. The full feature matrix lists exceptions and identifies
which connections maintainers and contributors tested.

[Full feature matrix](docs/DEVICE_SUPPORT.md) · [Help add device support](docs/development/ADDING_DEVICE_SUPPORT.md)

## Motivation

Razer does not support the Basilisk V3 X HyperSpeed on macOS at all, so this project started by reverse engineering the BLE protocol from Windows traffic between the mouse and Synapse.

The goal is to make supported Razer devices configurable on macOS without needing Synapse, Windows, or a second machine just to change settings.

More device support is welcome, whether that comes from new hardware captures or pull requests. For USB protocol reference work, this project also builds on the excellent documentation and reverse-engineering effort from [OpenRazer](https://github.com/openrazer/openrazer).

## Features

- Change DPI, stage count, and active stage
- Adjusts supported lighting settings
- Remaps supported buttons
- Works over USB and Bluetooth where the device protocol allows it
- Avoids the need for Synapse or a separate Windows machine

## Download and Install

1. Download the latest DMG from [GitHub Releases](https://github.com/gh123man/OpenSnek/releases).
2. Open the DMG.
3. Drag `OpenSnek.app` into `Applications`.
4. Launch `OpenSnek`.

Official builds use the latest Xcode/macOS SDK. Local source builds can use
either full Xcode or Command Line Tools. Minimum supported macOS version:
macOS 14.

If macOS asks for permissions:

- For USB control, grant `Input Monitoring` to `OpenSnek` in `System Settings > Privacy & Security`.
- For Bluetooth control, allow Bluetooth access when prompted.

## Build From Source

From the repo root:

```bash
./run.sh
```

With full Xcode, that rebuilds the canonical `OpenSnek.app` target. On a
Command Line Tools-only Mac, it builds with SwiftPM and assembles the same
stable `.dist` app bundle before launching it through
`OpenSnek/scripts/run_macos_app.sh`. If Command Line Tools provides an older
Swift than the package requires, install the current toolchain with
`brew install swift`; the script detects it without changing `xcode-select` or
`PATH`.

If you want to reuse the current app bundle without rebuilding:

```bash
./run.sh --no-build
```

## Build

```bash
swift build --package-path OpenSnek
```

Direct SwiftPM commands require Swift 6.2 or newer. After `brew install swift`,
either call `/opt/homebrew/opt/swift/bin/swift` directly on Apple silicon or
prepend the Homebrew Swift directory to `PATH`.

## Test

```bash
swift test --package-path OpenSnek
```

Running tests with the above command as-is still requires a full Xcode installation
due to XCTest, but if desired, it is possible to run the test suite on a machine with
only Xcode CLT installed, by extracting XCTest from an Xcode .xip for standalone
usage and pointing swift test to it, but due to the non-reproducible nature of
that procedure, caused by the need to match the Xcode version XCTest is extracted
from to the user's installed Xcode CLT version, which differs by macOS version,
that process will not be documented in detail here, other than noting it can be achieved.

## Xcode

```bash
./OpenSnek/scripts/generate_xcodeproj.sh --open
```

`OpenSnek/OpenSnek.xcodeproj` is generated from `OpenSnek/project.yml` on demand and is not checked into git.

## Project Docs

- App build, run, probe, and validation details: [OpenSnek/README.md](OpenSnek/README.md)
- Device support and reverse-engineering workflow: [CONTRIBUTING.md](CONTRIBUTING.md)
- Getting started with new device support: [docs/development/ADDING_DEVICE_SUPPORT.md](docs/development/ADDING_DEVICE_SUPPORT.md)
- Device support matrix by feature and transport: [docs/DEVICE_SUPPORT.md](docs/DEVICE_SUPPORT.md)
- DMG release and notarization setup: [docs/release/DMG_RELEASE.md](docs/release/DMG_RELEASE.md)
- Protocol documentation: [docs/protocol/PROTOCOL.md](docs/protocol/PROTOCOL.md)
- Kraken Kitty V2 research (unsupported on macOS): [protocol and transport findings](docs/research/KRAKEN_KITTY_V2_MACOS_TRANSPORT_FINDINGS.md)
- Supported Python tooling: [tools/python/README.md](tools/python/README.md)
- BLE capture corpus: [captures/README.md](captures/README.md)

## License

This repository is licensed under the Apache License 2.0. See [LICENSE](LICENSE).
