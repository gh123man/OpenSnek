# Razer USB HID Protocol Documentation

This document describes the USB HID protocol used by Razer mice, based on reverse engineering from the [OpenRazer](https://github.com/openrazer/openrazer) project and our own testing.

## Table of Contents

- [Overview](#overview)
- [Report Structure](#report-structure)
- [Command Classes](#command-classes)
- [Implemented Commands](#implemented-commands)
- [Unimplemented Commands](#unimplemented-commands)
- [Device-Specific Notes](#device-specific-notes)
- [References](#references)

---

## Overview

Razer devices communicate via USB HID Feature Reports. The protocol uses 90-byte reports for both requests and responses.

### Connection Types

| Connection | Vendor ID | Protocol Support |
|------------|-----------|------------------|
| USB Cable | `0x1532` | Full |
| 2.4GHz Dongle | `0x1532` | Full |
| Bluetooth | `0x068e` (some devices) | Partial / transport-dependent |

**Important**: Bluetooth behavior varies by device/firmware/OS HID stack. Some devices expose configuration over Bluetooth HID, but transport method and transaction ID may differ from USB.

### DeathAdder Essential (2021)

The wired `1532:0098` profile follows the [OpenRazer driver](https://github.com/openrazer/openrazer/blob/master/driver/razermouse_driver.c)
and [device definition](https://github.com/openrazer/openrazer/blob/master/daemon/openrazer_daemon/hardware/mouse.py).
Use transaction `0xFF` for scalar DPI (`04:85/05`) and standard polling (`00:85/05`).
OpenSnek maps its standard stage table (`04:86/06`) with the same transaction ID.
The [contributor firmware 1.0 check](../../captures/usb/2026-12-16-deathadder-essential-2021/README.md)
returned two stages, live DPI, 1,000 Hz and brightness 255. Writes and independent-axis
behavior still need hardware verification.

Class `0x0F` uses transaction `0x3F`. Brightness (`0F:84/04`) addresses storage `01`,
logo `04`. Generic wheel address `01` produced incomplete telemetry. The app checks polling
and brightness writes against their respective reads. RGB and effect writes are disabled.

The firmware inventory (`02:84`) lists `01 02 03 04 05 09 0A`. These are left, right,
middle, back, forward, scroll up and scroll down. Use transaction `FF` for `02:8C/0C`.
Each ten-byte payload starts with the target (`01` stored, `00` live), slot and flag,
followed by a seven-byte action. Read with flag zero. The response carries a stored flag,
so decoding at byte 10 can misidentify a native right click as a left click. Decode
bytes 11–17 and verify both the flag and the action after each write. Use byte 2
`00` for all primary button writes, including Default and profile reset. The
`01` seen on unmodified buttons is not a reset command. On slot 5, Forward with
`01` left the previous keyboard action in place. The identical action with `00`
replaced it on both targets. Default denotes the button's original action, which
can read back with a different flag from the factory configuration.

### Devices without a standard control interface

For the standard Razer USB path, at least one enumerated HID interface must advertise a maximum feature-report size of 90 bytes or more. If interfaces exist but none meets that requirement, availability is `noControlInterface`; state reads return a distinct unsupported-interface error and fast DPI reads return no snapshot, without issuing HID commands. This differs from a removed receiver or a receiver whose mouse is asleep.

The app and background-service snapshots present this state as Unsupported, block controls, and stop repeated full telemetry reads. Physical discovery/reconnect can reset the classification so a newly available control interface is not permanently excluded. The error is recognized both directly and after IPC message serialization.

The motivating Kraken Kitty V2 case was reported on [johnhenry's hardware in PR #119](https://github.com/gh123man/OpenSnek/pull/119). Maintainer hardware validation remains pending: connect the headset alongside a supported mouse, confirm Unsupported without repeated refresh errors, unplug/replug it, and verify the supported mouse still disconnects and recovers normally. Ordinary headset audio and media-key input should remain functional.

---

## Report Structure

All reports are exactly **90 bytes**.

```
Offset  Size  Field              Description
------  ----  -----              -----------
0       1     Status             Request: 0x00 (new command)
                                 Response: 0x01 (busy), 0x02 (success),
                                          0x03 (failure), 0x04 (timeout),
                                          0x05 (not supported)
1       1     Transaction ID     Device-specific, groups request/response
2       2     Remaining Packets  Big-endian, usually 0x0000
4       1     Protocol Type      Always 0x00
5       1     Data Size          Size of arguments (max 80)
6       1     Command Class      Category of command
7       1     Command ID         Specific command (bit 7: 0=set, 1=get)
8-87    80    Arguments          Command parameters
88      1     CRC                XOR of bytes 2-87
89      1     Reserved           Always 0x00
```

Client implementations should use the validated transaction ID for the resolved
device profile when one is known. For devices without a validated profile
transaction ID, use one deterministic fallback candidate. A command-level
`0x03` response is a firmware rejection for that command and state; do not
treat it as a signal to retry the same command with another transaction ID.

On the Naga V2 HyperSpeed receiver, side-panel writes (`02:0C`, slots 64–75) use the per-slot
transaction IDs for immediate application. Other button slots and reads use `0x1F`.
See the [receiver capture](../../captures/usb/2026-12-07-naga-v2-hyperspeed/README.md#live-apply-command-slot-transaction-ids).

Multi-command flows must also be serialized per physical device, not merely per
HID handle or process. This includes full state sweeps, read-modify-write
helpers, and onboard profile create/rename/update/delete/select transactions.
macOS can expose more than one HID handle for the same mouse, and OpenSnek can
have both the UI app and background service alive. Interleaving a polling read
sweep with a profile metadata write can produce valid-looking command rejections
even when each command is correct in isolation.

### CRC Calculation

```python
def calculate_crc(report: bytes) -> int:
    crc = 0
    for i in range(2, 88):
        crc ^= report[i]
    return crc
```

### Command ID Convention

- **Bit 7 = 0**: SET command (write to device)
- **Bit 7 = 1**: GET command (read from device)
- Example: `0x05` = SET, `0x85` = GET (same command, different direction)

---

## Command Classes

| Class | Name | Description |
|-------|------|-------------|
| `0x00` | Standard | Device mode, serial, firmware, poll rate |
| `0x02` | Configuration | Scroll wheel, button mapping, profiles |
| `0x03` | LED | Legacy LED control |
| `0x04` | DPI | DPI and sensitivity settings |
| `0x07` | Misc | Battery, idle time, dock settings |
| `0x0F` | Matrix | RGB lighting effects |

---

## Implemented Commands

### Class 0x00 - Standard

#### Get Serial Number
```
Command:  Class 0x00, ID 0x82, Size 0x16
Args:     (none)
Response: args[0-21] = ASCII serial string
TxnID:    0xFF
```

#### Get Firmware Version
```
Command:  Class 0x00, ID 0x81, Size 0x02
Args:     (none)
Response: args[0] = major, args[1] = minor
TxnID:    0xFF
```

#### Get Poll Rate
```
Command:  Class 0x00, ID 0x85, Size 0x01
Args:     (none)
Response: args[0] = rate byte
TxnID:    0x1F (modern mice) or 0xFF (older mice)

Rate byte mapping:
  0x01 = 1000 Hz
  0x02 = 500 Hz
  0x08 = 125 Hz
```

#### Set Poll Rate
```
Command:  Class 0x00, ID 0x05, Size 0x01
Args:     [0] = rate byte (see above)
TxnID:    0x1F (modern mice) or 0xFF (older mice)
```

#### Get/Set Device Mode
```
Command:  Class 0x00, ID 0x84 (get) / 0x04 (set), Size 0x02
Args:     [0] = mode, [1] = param

Modes:
  0x00, 0x00 = Normal Mode (onboard memory active)
  0x03, 0x00 = Driver Mode (software control)
```

---

### Class 0x02 - Configuration

#### Get Scroll Mode
```
Command:  Class 0x02, ID 0x94, Size 0x02
Args:     [0] = storage/profile ID
Response: args[1] = mode (0x00=tactile, 0x01=freespin)
TxnID:    0x1F
```

#### Set Scroll Mode
```
Command:  Class 0x02, ID 0x14, Size 0x02
Args:     [0] = storage/profile ID, [1] = mode
TxnID:    0x1F
```

#### Get/Set Scroll Acceleration
```
Command:  Class 0x02, ID 0x96 (get) / 0x16 (set), Size 0x02
Args:     [0] = storage/profile ID, [1] = enabled (0x00/0x01)
TxnID:    0x1F
```

#### Get/Set Scroll Smart Reel
```
Command:  Class 0x02, ID 0x97 (get) / 0x17 (set), Size 0x02
Args:     [0] = storage/profile ID, [1] = enabled (0x00/0x01)
TxnID:    0x1F
```

#### Get/Set Button Function
```
Get:      Class 0x02, ID 0x8C, Size 0x0A
Set:      Class 0x02, ID 0x0C, Size 0x0A
Args:     [0] = profile (`0x00` direct/effective layer, `0x01` persistent slot 1;
                        Basilisk V3 35K also validates persistent slots `0x02..0x05`)
          [1] = button slot
          [2] = hypershift flag (0x00 normal, 0x01 hypershift layer)
          [3] = function class
          [4] = function-data length (0..5)
          [5..9] = function data bytes
TxnID:    0x1F
```

Validated slot ids on Basilisk V3 X HyperSpeed (`0x00B9`): `0x01..0x05`, `0x09`, `0x0A`, `0x39`, `0x60`.
- `0x39` (57): Hypershift / Sniper side button. The firmware's `0x02:0x84` inventory lists it (`1,2,3,4,5,96,57,9,10`). Factory block `0C 01 39 00 00 00 00`; keyboard, mouse, and factory blocks round-trip `0x02:0x0C` writes on profiles `0x00` and `0x01`. See `captures/usb/2026-11-30-basilisk-v3x-slot57/`.
Known rejection on Basilisk V3 X HyperSpeed (`0x00B9`):
- `0x06`: not a button on this device; it returns status `0x03` on `0x02:0x8C` reads. The Hypershift / Sniper control is `0x39`.

Validated slot ids on Basilisk V3 Pro (`0x00AB`): `0x01..0x05`, `0x09`, `0x0A`, `0x0F`, `0x34`, `0x35`, `0x6A`.
Observed control labels on `0x00AB`:
- `0x0F`: sensitivity clutch / DPI clutch
- `0x34`: wheel tilt left
- `0x35`: wheel tilt right
- `0x60`: top DPI button
- `0x6A`: profile button
- shipped family-parity slot: `0x60` does not read back like the Basilisk V3 35K top DPI-button block, so OpenSnek restores it with the standard DPI-cycle block while exposing it as part of the shared non-HyperSpeed V3 button map
- observed write behavior: slot `0x0F` accepts remap writes and restores cleanly to its default block; slot `0x6A` accepted remap writes during probe, but repeated write/readback cycles became unstable enough that OpenSnek keeps it hidden for now

Validated slot ids on Basilisk V3 35K (`0x00CB`): `0x01..0x05`, `0x09`, `0x0A`, `0x0E`, `0x0F`, `0x34`, `0x35`, `0x60`, `0x6A`.
Observed control labels on `0x00CB`:
- `0x0E`: scroll-mode toggle
- `0x0F`: sensitivity clutch / DPI clutch
- `0x34`: wheel tilt left
- `0x35`: wheel tilt right
- `0x60`: top DPI button
- `0x6A`: profile button

Contributor-validated Naga Pro slots (`0x008F` wired / `0x0090` receiver): body and 2-button-panel slots `0x01..0x05`, `0x09`, `0x0A`, `0x34`, `0x35`; 12-button-panel slots `0x40..0x4B`; and 6-button-panel slots `0x50..0x55`.
- native factory blocks for `0x40..0x4B` and `0x50..0x55` were captured from the firmware's unassigned onboard banks (2.4 GHz receiver, firmware `0x00112100`; see `captures/usb/2026-10-05-naga-pro-native-default-banks/`); the 12-button panel defaults to keyboard `1..9`, `0`, `-`, `=` and the 6-button panel to keyboard `1..6`
- native default blocks declare function-data length `0x01` while keeping the HID key in byte 3 (`02 01 00 <key>`); OpenSnek's keyboard writer still emits length `0x02` for explicit remaps
- physical press validation confirmed labels map straight to slots for both panels: 12-button `0x40..0x4B` emits keyboard `1..9`, `0`, `-`, `=` and 6-button `0x50..0x55` emits keyboard `1..6`; slots `0x53..0x55` are writable, and the class-`0x03` block seen on another unit was not reproduced (see `captures/usb/2026-10-06-naga-pro-side-panel-validation/`)
- wheel tilt uses class-`0x0E` button IDs `0x09` / `0x0A`; the shipped default is `0e 03 09 00 8e` (turbo), while the captured native bank holds `0e 01 09 00 14` (no turbo)
- full-profile reset now resolves every native block for the writable slot set before sending its first write
- a controlled HID capture (`captures/usb/2026-10-05-naga-pro-button-encoding-hid/`) shows a Synapse-written `01 01 01 04 e4` block emits mouse Button 1, while the native `01 01 04` block emits Button 4

Contributor-validated Razer Mouse Dock (`0x007E`): lighting-only accessory on the extended-matrix family.
- single logo LED `0x00`; static color `0f 02` args `01 00 01 00 00 01 rr gg bb`, off `01 00 00 00 00 00`, spectrum `01 00 03 00 00 00`, pulse single `01 00 02 01 00 01 rr gg bb`
- brightness `0f 04` args `01 00 <value>`; the dock does not answer the `0f 82` effect-state or `0f 84` brightness reads
- writes validated with transaction `0x1F`; OpenRazer sets `0x3F` for this device
- OpenSnek treats the unreadable `0f 82` / `0f 84` state as expected and keeps the dock connected instead of entering USB telemetry-unavailable backoff

Contributor-validated Naga V2 Pro slots (`0x00A8` receiver): the same `0x01..0x05`, `0x09`, `0x0A`, `0x34`, `0x35`, `0x40..0x4B`, and `0x50..0x55` table, plus preserved top buttons `0x0E`, `0x60`, and `0x6D`. See [Device-Specific Notes](#razer-naga-v2-pro-0x00a8-24-ghz-receiver).

Validated function block examples:
- Naga Pro native default keyboard `1`: `02 01 00 1e 00 00 00`
- Naga Pro native default scroll left: `0e 01 09 00 14 00 00`
- right click: `01 01 02 00 00 00 00`
- back button (default for slot `0x04`): `01 01 04 00 00 00 00`
- keyboard key `A` (HID `0x04`): `02 02 00 04 00 00 00`
- keyboard key with modifier, for example `Command + [` (modifier `0x08`, HID `0x2F`): `02 02 08 2f 00 00 00`
- disable: `00 00 00 00 00 00 00`
- DPI cycle action: `06 01 06 00 00 00 00`
- Basilisk V3-family observed/inferred working scroll left action: `0e 03 68 00 14 00 00`
- Basilisk V3-family observed/inferred working scroll right action: `0e 03 69 00 14 00 00`
- Basilisk V3 Pro DPI clutch action: `06 05 05 01 90 01 90`
- Basilisk V3 Pro DPI clutch action at 800 DPI: `06 05 05 03 20 03 20`
- Basilisk V3 Pro sensitivity-clutch default (`0x0F`): `06 05 05 01 90 01 90`
- Basilisk V3 Pro wheel-tilt defaults (`0x34`, `0x35`) observed on 2026-04-03 after Synapse rebind: `0e 03 68 00 14 00 00` / `0e 03 69 00 14 00 00`
- OpenSnek now applies that same wheel-tilt block across the Basilisk V3 / V3 Pro / 35K USB family as the best current inference from their shared slot model; only the V3 Pro form has been directly read back in-session so far
- Basilisk V3 Pro top DPI-button default (`0x60`): `06 01 06 00 00 00 00`
- Basilisk V3 35K sensitivity-clutch default (`0x0F`): `06 01 05 01 90 01 90`
- Basilisk V3 Pro / 35K profile-button default (`0x6A`): `12 01 01 00 00 00 00`
- Basilisk V3 35K observed alternate DPI-button block (`0x60`): `04 02 0F 7B 00 00 00`

Client note:
- USB function blocks are not BLE `p0/p1/p2` payloads. Use `class,len,data[]` encoding directly.
- Legacy non-analog write command `0x02:0x0D` is still observed in ecosystem notes but is fallback-only on this device.
- On Basilisk V3 X HyperSpeed (`0x00B9`), a `0x02:0x8C` response with data size `0x0A` carries the stored layer flag at byte 10 and the function block at `response[11..<18]`. A size `0x09` response carries the block at `response[10..<17]`. Preserve all seven bytes even for unrecognized actions. Including the stored flag can turn an unknown binding into Left Click.
- On Basilisk V3 X HyperSpeed (`0x00B9`), the Hypershift / Sniper control is slot `0x39`, not `0x06`. Slot `0x06` rejects `0x02:0x8C` reads with status `0x03`.
- Basilisk V3 Pro (`0x00AB`) and Basilisk V3 35K (`0x00CB`) `0x02:0x8C` reads do not use the simpler Basilisk V3 X payload shape. Observed extended-layout slots decode from `response[11..<18]`; treating `response[10...]` as the block causes false positives and mislabels on extra controls.
- Always validate the echoed `profile` and `slot` bytes before decoding a `0x02:0x8C` read. This device will otherwise yield stale-looking success frames that can be mistaken for additional slots.
- On Naga Pro, the `0x02:0x8C` response's byte 10 is the stored binding's hypershift/layer flag, not the requested-layer echo. The 7-byte function block always starts at `response[11]`; do not shift the window when that flag differs from the requested hypershift value. Synapse-configured Naga Pro profiles store flag `1` on body buttons, and the shifted window mislabels right-click, middle-click, and scroll buttons as left click. Other non-extended profiles retain the existing layer-echo check before trying this window, preserving older responses with a function block at `response[10]`.
- Treat layered button writes as all-or-nothing at the client boundary: if a persistent-layer write is requested and fails, do not continue on to a direct/live write and do not surface the operation as success.
- OpenSnek normalizes both `06 01 06 00 00 00 00` and the observed `0x60` variant `04 02 0F 7B 00 00 00` as the user-facing `DPI Cycle` action.
- On the observed V3 Pro clutch slot (`0x0F`), the default block is not a simple mouse/keyboard payload; preserve `06 05 05 01 90 01 90` when restoring the native clutch behavior.
- For the observed V3 Pro / 35K DPI payloads, the trailing four bytes are configurable X/Y DPI values. OpenSnek now preserves and writes independent X/Y values on the Basilisk V3 Pro and Basilisk V3 35K instead of collapsing them to a single scalar.
- The same `DPI Clutch` block was also written/read back successfully on other writable Basilisk USB slots (`0x04` on both the V3 Pro and 35K), so OpenSnek exposes `DPI Clutch` as a remap action on both supported Basilisk USB profiles.
- On the attached Basilisk V3 35K (`0x00CB`) on March 24, 2026, the native clutch slot `0x0F` accepted both a right-click remap and the same `06 05 05 03 20 03 20` 800-DPI clutch payload on persistent profile `0x01`, and slot `0x04` also accepted the `DPI Clutch` payload on direct/live profile `0x00`.
- Preserve the observed 35K native clutch restore block `06 01 05 01 90 01 90` when restoring slot `0x0F`; the 35K default differs from the V3 Pro default even though both devices accept the same `DPI Clutch` action payload.
- On the observed V3 Pro profile-button slot (`0x6A`), remap writes can land, but repeated `0x02:0x0C` / `0x02:0x8C` cycles eventually returned timeout/no-response frames during probing. Keep this slot out of shipped UI until that write/readback path is stable.
- Keyboard category function data is `modifier byte, HID key`. The modifier byte follows the Razer/Basilisk convention documented from Synapse captures: `0x01` left Ctrl, `0x02` left Shift, `0x04` left Alt/Option, `0x08` left GUI/Command, `0x10` right Ctrl, `0x20` right Shift, `0x40` right Alt/Option, `0x80` right GUI/Command.
- A modifier key bound on its own (HID usage `0xE0`-`0xE7`, for example Left Option `0xE2`) is written as its modifier bit with an empty key: `02 02 04 00 00 00 00`, not `02 02 00 e2 00 00 00`. On the Naga V3 Pro over Bluetooth, the bare-usage form makes the mouse report `0xE2` only in the input report's key array with an empty modifier byte, which macOS does not apply as a held modifier; the modifier-bit form reports the modifier byte (`06 04 00 e2 ...`) and works as a held Option. Readback decodes an empty key with modifier bits back to the lowest modifier as the key, so the binding round-trips.
- Treat button access as three separate categories during new-device bring-up:
  - `editable`: validated over `0x02:0x0C`
  - `protocol-read-only`: readable from `0x02:0x8C`, but no validated writable path
  - `software-read-only`: fixed control exposed to software through auxiliary HID input/report paths rather than button-function writes
- On Basilisk V3 35K, OpenRazer documents keyboard-interface report-4 codes `0x50 = profile` and `0x51 = sensitivity clutch`. The profile button remains protocol-read-only in OpenSnek because remap ACK/readback is not stable enough to expose, but the native clutch slot has a validated USB button-function write path, so do not blanket-mark `0x0F` as read-only on this device.

#### Get Onboard Profile Summary
```
Command:  Class 0x00, ID 0x87, Size 0x00
Response: args[0] = reported profile/state byte candidate
          args[1] = unknown; observed as both 0x00 and 0x32
          args[2] = onboard profile count candidate
TxnID:    0x1F
```

Observed on Basilisk V3 35K (`0x00CB`):
- response payload `01 00 05` on USB, indicating active profile `1` and `5` onboard profiles
- tested write candidates `0x00:0x07` with payloads `02`, `02 00`, `02 00 05`, and `02 00 00` all returned status `0x05` (`not supported`) on the attached device
- the hardware active-profile write path therefore remains unresolved
- confirmed profile-model behavior from live write/readback on slot `0x04`:
  - writing persistent profile `0x05` is isolated storage: profile `0x05` reads back the new block while persistent profile `0x01` and direct/live profile `0x00` stay unchanged
  - writing persistent profile `0x01` while the device reports active profile `1` also changes direct/live profile `0x00`
  - writing direct/live profile `0x00` afterward does not write back into persistent profile `0x01`
- practical interpretation:
  - profile `1` is the hardware-default active backing store
  - profiles `2...5` behave like dumb persistent storage slots
  - profile `0` (`NOSTORE` / direct) is a writable live layer
  - software can project a stored slot into the live layer, but that is not the same thing as changing a hardware-selected active profile number
  - this slot-addressed model is currently validated only for button mappings; DPI and lighting use separate storage keys below and should not be assumed to participate in profiles `2...5`

Observed on Basilisk V3 Pro (`0x00AB`):
- observed payloads `01 00 03` and `02 00 03` on USB during different sessions
- on the attached V3 Pro on March 25, 2026, the bottom profile LED changed while `0x00:0x87` continued to report `02 00 03`, so this register is not yet validated as the hardware-selected live profile on that device
- on the attached V3 Pro on June 16, 2026, the same register returned `02 32 03`; the middle byte is therefore not reserved-zero and should remain unknown until decoded
- in that same pass, USB direct/live storage `0` and persistent/base storage `1` did not match stored storage `2`, so `args[0] = 0x02` is not enough evidence to treat `0x00:0x87` as the active effective profile
- later on June 16, 2026, direct active-profile reads were mapped through `0x05:0x84`; this summary register stayed `02 32 03` while `0x05:0x84` changed between `03` and `01` with the physical profile-cycle button
- a follow-up V3 Pro pass found `0x05:0x84` can return `data_size = 00` while still carrying the active profile in `args[0]`; clients should parse the success/class/cmd echo and `args[0]`, not require a non-zero size byte
- nearby profile-management reads remain summary-only: `0x05:0x80` returned `03`, `0x05:0x8A` returned `05`, and `0x05:0x81` returned `05 01 03 05`, but `0x05:0x04 05` still rejected, so none is a trusted cycleable inventory list
- the corresponding low-bit write candidate (`0x00:0x07`) is not yet validated for active-profile switching

Client note:
- See [USB Profile CRUD Draft](./USB_PROFILE_CRUD_SPEC.md) for the current USB profile-bank model.
- Per-slot button-function storage via `0x02:0x8C` / `0x02:0x0C` is still validated and remains the canonical source for button-slot inspection and write/readback testing.
- OpenSnek should use `0x05:0x84` for V3 Pro USB active-profile hydration and treat `0x00:0x87` as summary/count telemetry. Full onboard profile controls still need safe inventory and metadata-write/create semantics before the UI can reflect the mouse honestly.

Bring-up checklist for future devices:
- read `0x00:0x87` before and after changing profiles in vendor software; if the reported active slot never changes, do not assume the device has a writable hardware active-profile register
- if physical profile indicators or button behavior change while `0x00:0x87` does not, treat the register as a profile summary hint only and do not surface it as authoritative UI state
- test `0x02:0x0C` / `0x02:0x8C` on one non-active stored slot and confirm whether the write is isolated or leaks into direct/live state
- test persistent profile `0x01` and direct/live profile `0x00` separately; some devices alias or mirror those paths when profile `1` is the hardware-default active store
- test a direct/live write after a persistent profile `0x01` write to learn whether the mirroring is one-way or fully aliased
- only claim true hardware profile switching after validating both the reported active-profile state and the effective live behavior across reconnects / vendor-software exit

---

### Class 0x04 - DPI

#### Get DPI
```
Command:  Class 0x04, ID 0x85, Size 0x07
Args:     [0] = storage (NOSTORE=0x00 or VARSTORE=0x01)
Response: args[0] = storage
          args[1-2] = DPI X (big-endian)
          args[3-4] = DPI Y (big-endian)
TxnID:    0x1F (Basilisk V3 X), 0x3F or 0xFF (others)
```

Observed on Basilisk V3 35K (`0x00CB`):
- both `0x00` and `0x01` read back successfully
- writing `0x01` updates the persisted DPI state and also mirrors into `0x00` live state
- writing `0x00` updates only the live state and does not write back into `0x01`
- no slot-indexed DPI storage path is currently known beyond this `0x00`/`0x01` live-vs-persisted split

Observed on Basilisk V3 Pro (`0x00AB`) on June 16, 2026:
- storage/profile IDs `0..5` all read back successfully through `0x04:0x85`
- IDs `2` and `3` matched the stored profiles previously created over Bluetooth, confirming that USB and BLE address the same stored DPI banks on this device
- see `USB_PROFILE_CRUD_SPEC.md` for the full storage table and write-safety notes

#### Set DPI
```
Command:  Class 0x04, ID 0x05, Size 0x07
Args:     [0] = storage
          [1-2] = DPI X (big-endian, 100-30000)
          [3-4] = DPI Y (big-endian, 100-30000)
          [5-6] = 0x00, 0x00
TxnID:    0x1F
```

#### Get DPI Stages
```
Command:  Class 0x04, ID 0x86, Size 0x26
Args:     [0] = storage/profile ID
Response: args[0] = storage
          args[1] = active stage ID (on Basilisk V3 X this is 1-indexed)
          args[2] = number of stages (1-5)
          args[3+n*7] = stage data for each stage

Stage data (7 bytes each):
  [0] = stage ID (commonly 1-indexed on Basilisk V3 X)
  [1-2] = DPI X (big-endian)
  [3-4] = DPI Y (big-endian)
  [5-6] = reserved (0x00)
TxnID:    0x1F
```

#### Set DPI Stages
```
Command:  Class 0x04, ID 0x06, Size 0x26
Args:     [0] = storage/profile ID
          [1] = active stage ID (must match a stage entry ID)
          [2] = count (1-5)
          [3+n*7] = stage data (same format as above)
TxnID:    0x1F
```

Client note: treat `active` as a stage-ID token and map it against entry `[0]` stage IDs. Do not assume a fixed zero-based index.

On the Basilisk V3 X HyperSpeed receiver (`0x00B9`), immediate stage-table readback can be stale. OpenSnek uses the requested stages for the returned state after a successful DPI write. A combined profile restore must still send the wheel effect (`0x0F:0x02`) and complete all other requested writes before reporting success.

Observed on Basilisk V3 Pro (`0x00AB`) on June 16, 2026:
- `0x04:0x86` accepted storage/profile IDs `0..5` when queried serially
- storage `2` returned the Bluetooth-created target-`2` table `400,800,1600,3200,6400`
- storage `3` returned the Bluetooth-recreated target-`3` table `760,960,1160,1360,1560`
- stored-bank writes are not yet enabled in production; changed-value `0x04:0x05` / `0x04:0x06` write/readback with restore is validated on profile `5`, and those values persisted across USB reconnect. Cross-transport readback and power-cycle persistence still need guarded validation before shipping.
- profile picker hardware validation on June 23, 2026 showed mapped stored-slot writes reject a reduced declared count such as `3` even when the fixed `0x26` payload is padded to five rows. The same validation also showed the V3 Pro USB stored-slot writer can reject a reduced-profile rewrite that resets the slot's active stage token. For V3 Pro USB stored slots, OpenSnek reads the firmware-created slot table, preserves its active token and stage IDs, writes all five rows, declares count `5`, and pads hidden rows with the last logical DPI stage so stale stored values cannot reappear. When that reduced profile is active or later activated in the same bridge session, OpenSnek also projects the logical stage table to direct/live profile `0`; live/single-slot writes may still use the logical count where supported.

A V3 Pro receiver trace on December 1, 2026 showed one live stage at 1200 DPI while stored slot 1 returned five identical rows. During the bridge session, profile reads use the last requested stage count for that slot when all five X/Y pairs match the padded write. Without a known count, five identical rows can also represent five intentional stages.

#### Passive USB DPI Input Report (Observed on Basilisk V3 X HyperSpeed `0x00B9`, Basilisk V3 Pro `0x00AB`; matching interface tuple present on Basilisk V3 35K `0x00CB`)

The 90-byte USB configuration protocol above remains a host-initiated HID `Feature` report exchange. It does not expose a generic subscription channel for device state.

Separately, the observed Basilisk V3 X HyperSpeed and Basilisk V3 Pro USB stacks emit a spontaneous HID `Input` report on an auxiliary keyboard-style interface when the mouse DPI changes on-device. A locally attached Basilisk V3 35K exposes the same auxiliary HID interface tuple, so OpenSnek now arms the same passive listener there and keeps fast-poll fallback enabled until a live callback is actually observed on the current host:

```
Interface: usage page 0x01, usage 0x06, max input report size 16, max feature report size 1
Report ID: 0x05
Payload:   0x02 <dpi_x_hi> <dpi_x_lo> <dpi_y_hi> <dpi_y_lo> ...
```

Observed examples:
- `05 02 03 20 03 20 ...` -> `800 x 800`
- `05 02 07 d0 07 d0 ...` -> `2000 x 2000`
- `05 02 04 4c 04 4c ...` -> `1100 x 1100`

Client notes:
- OpenSnek now enables this passive HID listener on the Basilisk V3 X HyperSpeed USB (`0x00B9`), Basilisk V3 Pro USB (`0x00AB`), and Basilisk V3 35K USB (`0x00CB`) profiles
- accept both callback buffer shapes seen on macOS HID stacks:
  - leading report id present: `05 02 ...`
  - report id already stripped: `02 ...`
- use this report only for live DPI refresh
- battery, poll rate, lighting, profile, and other USB configuration state still require normal feature-report polling/readback
- host/API caveat from local macOS probing on 2026-03-12:
  - `OpenSnekProbe usb-input-listen --pid 0x00ab` armed all five exposed USB HID interfaces (`0x01:0x02`, two `0x59:0x01`, and two `0x01:0x06`) and observed zero `IOHIDDeviceRegisterInputReportCallback` deliveries during live DPI-cycle attempts
  - `OpenSnekProbe usb-input-values --pid 0x00ab` likewise observed zero `IOHIDManagerRegisterInputValueCallback` deliveries during the same DPI-cycle probing window
  - `OpenSnekProbe usb-input-listen --pid 0x00cb` on an attached Basilisk V3 35K exposed four HID interfaces, including the same two `0x01:0x06` candidates (`input=16/8`, `feature=1/0`) used for passive DPI listener matching
  - treat passive USB DPI callbacks as host-stack-dependent until a live callback is observed on the current machine; keep USB fast-DPI polling as the recovery path

#### Passive USB Profile-Cycle Input Report (Observed on Basilisk V3 Pro `0x00AB`)

The physical profile-cycle button emits a passive HID hint on the same
keyboard-style `0x01:0x06` interface family used for USB passive DPI reports.
On the attached V3 Pro on June 16, 2026, two profile-button presses produced
the same pair on the `input=16`, `feature=1` interface:

```text
04 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00
05 39 00 00 00 00 00 00 00 00 00 00 00 00 00 00
```

The reports were separated by about 200 ms. Treat the `05 39 ...` report as
the debounce trigger, then refresh effective storage/profile `0`. In the same
pass, storage `0` moved first to the stored profile `2` DPI table and then to
the stored profile `3` DPI/brightness state. `0x00:0x87` stayed `02 32 03`, so
do not use the summary register as the active profile ID on this device.

---

### Class 0x07 - Misc

#### Get Battery Level
```
Command:  Class 0x07, ID 0x80, Size 0x02
Args:     (none)
Response: args[0] = unused/reserved
          args[1] = level (0-255, map to 0-100%)
TxnID:    0x1F
```

#### Get Charging Status
```
Command:  Class 0x07, ID 0x84, Size 0x02
Args:     (none)
Response: args[1] = charging (0x00=no, 0x01=yes)
TxnID:    0x1F
```

Charging is a separate command from the battery level. Reading the battery-level response's first
argument as a charging flag always returns `0x00` on modern mice, including the Naga V2 Pro; use
`0x07:0x84` and its second argument instead. OpenRazer splits the same way
(`razer_chroma_misc_get_battery_level` vs `razer_chroma_misc_get_charging_status`).

#### Get/Set Idle Time
```
Command:  Class 0x07, ID 0x83 (get) / 0x03 (set), Size 0x02
Args:     [0-1] = idle time in seconds (big-endian)
TxnID:    0x1F

OpenRazer bounds:
  60..900 seconds
```

#### Get/Set Low Battery Threshold
```
Command:  Class 0x07, ID 0x81 (get) / 0x01 (set), Size 0x01
Args:     [0] = threshold percentage
TxnID:    0x1F

OpenRazer raw threshold clamp:
  0x0C..0x3F
Examples:
  0x0C ~= 5%
  0x26 ~= 15%
  0x3F ~= 25%
```

### Class 0x02 - Scroll Wheel Controls

#### Get/Set Scroll Mode
```
Command:  Class 0x02, ID 0x94 (get) / 0x14 (set), Size 0x02
Args:     [0] = storage/profile ID, [1] = mode
Modes:    0x00=tactile, 0x01=freespin
```

#### Get/Set Scroll Acceleration
```
Command:  Class 0x02, ID 0x96 (get) / 0x16 (set), Size 0x02
Args:     [0] = storage/profile ID, [1] = enabled (0x00/0x01)
```

#### Get/Set Scroll Smart Reel
```
Command:  Class 0x02, ID 0x97 (get) / 0x17 (set), Size 0x02
Args:     [0] = storage/profile ID, [1] = enabled (0x00/0x01)
```

### Class 0x0F - Scroll LED Brightness and Effects

Validated on Basilisk V3 X HyperSpeed (`0x00B9`), Basilisk V3 Pro (`0x00AB`), and Basilisk V3 35K (`0x00CB`) over USB. The Naga V2 Pro, Naga V3 Pro, Tartarus Pro, Mouse Dock, and Mouse Dock Pro also use this class with device-specific read addressing; see the client notes below.

#### Get/Set Scroll LED Brightness
```
Get:      Class 0x0F, ID 0x84, Size 0x03
Set:      Class 0x0F, ID 0x04, Size 0x03
Args:     [0] = storage (`0x00` direct/live observed on `0x00CB`, `0x01` persisted/VARSTORE), [1] = LED ID, [2] = brightness (0..255)
```

Validated LED IDs on `0x00B9`:
- `0x01`: supported for brightness read/write
- other tested IDs (`0x00`, `0x02..0x08`): failure status on brightness get

Validated LED IDs on `0x00CB`:
- `0x01`: scroll wheel
- `0x04`: logo
- `0x0A`: underglow

Validated LED IDs on `0x00AB`:
- `0x01`: scroll wheel
- `0x04`: logo
- `0x0A`: underglow

Client note:
- For whole-device USB lighting on Basilisk V3 Pro and Basilisk V3 35K, apply brightness/effect writes to all validated LED IDs (`0x01`, `0x04`, and `0x0A`).
- On the attached Basilisk V3 35K, brightness reads on `0x0F:0x84` succeed for both storage `0x00` and `0x01`. OpenSnek now treats the 35K as part of the shared Basilisk V3 USB mapped profile family, so profile-scoped lighting should use the same guarded `0x0F` storage/profile IDs as the V3 Pro path unless hardware validation proves a device-specific exception.
- On the attached Basilisk V3 Pro on June 16, 2026, brightness reads on `0x0F:0x84` succeeded for storage/profile IDs `0..5` and all validated LED IDs. Storage `3` returned `0x60`, matching the Bluetooth-recreated target-`3` profile, while the other banks returned `0x54`. Treat brightness as profile-scoped on this device. Changed-value `0x0F:0x04` stored-bank write/readback with restore is validated on profile `5`, and those values persisted across USB reconnect. Cross-transport readback and power-cycle persistence still need guarded validation before shipping.

Client note (read vs write addressing):
- The whole-device write address is not always readable. The Naga V2 Pro addresses brightness writes at LED `0x00`, but `0F:84` reads at `0x00` return status `0x03` while logo LED `0x04` returns status `0x02` (brightness `0x58`). Never assume a write target can be reused as a read target.
- Other profiles that override the brightness write target are safe as-is: the Tartarus Pro keeps LED `0x00` for both because `0x00` and `0x05` alias the same register, and the Mouse Dock does not answer `0F:84` at all but sets `supportsLightingStateReads: false` so the missing value is expected.
- The Mouse Dock Pro answers `0F:84` with status `0x02` at both LED `0x00` and LED `0x0F`, but only LED `0x0F` reports the stored value; LED `0x00` always reports `00` and would make a fully lit dock look dark. Writes still target LED `0x00`, so its profile splits `usbBrightnessLEDIDs` from `usbBrightnessReadLEDIDs`. Its effect-state read (`0F:82`) echoes LED `0x0F` regardless of the requested LED, so associate the response with the requested LED rather than the echo.
- Transaction IDs are per-device, not per-family. Every Basilisk and Naga profile answers `0x1F`, but the Mouse Dock Pro answers only `0xFF` and treats `0x1F`/`0x3F` as timeouts (status `0x04`). Keep the ID on the device profile rather than assuming a shared value.
- OpenSnek splits the addresses per profile in `OpenSnekCore/DeviceSupport.swift`: `usbBrightnessLEDIDs` is the write target, and the optional `usbBrightnessReadLEDIDs` overrides the read target (defaulting to the write target). Missing brightness telemetry on an otherwise responsive USB device is treated as incomplete telemetry, not a disconnect. If a device cycles Connected/Reconnecting while DPI reads succeed, probe which LED answers `0F:84` before changing recovery logic; `docs/development/VALIDATION.md` has the log greps and probe command.

#### Get/Set Scroll LED Effects
```
Get:      Class 0x0F, ID 0x82, Size 0x0C
Set:      Class 0x0F, ID 0x02, Size varies
Common:   [0] = storage/profile ID, [1] = LED ID, [2] = effect id
```

Observed-working payload families:
- none: `01 01 00 00 00 00`
- spectrum: `01 01 03 00 00 00`
- wave: `01 01 04 <dir> 28 00` (`dir` tested `0x01`/`0x02`)
- static: `01 01 01 00 00 01 <R> <G> <B>`
- reactive: `01 01 05 00 <speed 1..4> 01 <R> <G> <B>`
- breath random: `01 01 02 00 00 00`
- breath single: `01 01 02 01 00 01 <R> <G> <B>`
- breath dual: `01 01 02 02 00 02 <R1> <G1> <B1> <R2> <G2> <B2>`

On December 1, 2026, a read-only check after wake on the Basilisk V3 X HyperSpeed receiver (`0x00B9`) used `0x0F:0x82` with profile `0x00` and wheel LED `0x01`. The response began `00 01 03` (Spectrum), matching the visible animation while the saved profile requested static white.

Validated on Basilisk V3 Pro (`0x00AB`) on June 16, 2026:
- `0x0F:0x82`, size `0x0C`, args `<profile> <led> 00 00 00 00 00 00 00 00 00 00` returns a 12-byte effect-state payload for profile IDs `0..5` and LED IDs `0x01`, `0x04`, and `0x0A`.
- static-color readback shape: `00 <led> 01 00 00 01 <R> <G> <B> 00 00 00`. The first response byte stayed `00` even for stored profile reads; use the requested profile plus the LED echo, not that storage echo, to associate the response.
- assigned stored profile `2` accepted per-zone static-color writes through `0x0F:0x02`, size `0x09`, payload `<profile> <led> 01 00 00 01 <R> <G> <B>`.
- after selecting profile `2` with `0x05:0x04`, effective profile `0` returned the same per-zone static colors through `0x0F:0x82`; selecting profile `1` restored effective profile `0` to profile `1`'s static red state.
- non-static payloads are readable raw effect state. OpenSnek currently decodes/writes static colors in onboard profile snapshots and leaves non-static effect editing outside the v1 profile CRUD model.

---

## Unimplemented Commands

These commands are documented but not yet implemented in this tool.

### Advanced Button Action Catalog

`0x02:0x8C/0x0C` is now validated for base function-block transport, but the full action taxonomy
(macro families, media/consumer, analog variants) is still incomplete per device/firmware.

Open questions:
- exact behavior of advanced function classes (`0x03..0x05`, `0x07`, `0x09`, `0x0A`, `0x0F`, `0x12`)
- interoperability of legacy non-analog command `0x02:0x0D`
- per-device slot map differences beyond the validated Basilisk V3 X set

### Profile Management

**Status**: Partially documented in [USB Profile CRUD Draft](./USB_PROFILE_CRUD_SPEC.md).

Current known USB profile support is setting-bank oriented:
- DPI scalar/stages: `0x04:0x85/0x05` and `0x04:0x86/0x06` with storage/profile IDs
- button bindings: `0x02:0x8C/0x0C` with profile IDs
- scroll mode / acceleration / smart reel: `0x02:0x94/0x14`, `0x02:0x96/0x16`, `0x02:0x97/0x17` with storage/profile IDs
- lighting brightness: `0x0F:0x84/0x04` with storage/profile IDs
- active profile ID read: `0x05:0x84`, size `0x00`
- active profile selector: `0x05:0x04` with a profile ID
- assigned profile inventory: `0x05:0x81`, with count hint `0x05:0x80`
- metadata reads/writes: `0x05:0x88` / `0x05:0x08` chunks with slot IDs `0x02..0x05`
- metadata create/assign prelude: `0x05:0x02 <profile>` before full `0x05:0x08` chunks
- delete/unassign from the hardware cycle ring: `0x05:0x03` with a stored profile ID

#### Get Active Onboard Profile
```
Command:  Class 0x05, ID 0x84, Size 0x00
Response: args[0] = active profile ID
```

Observed on Basilisk V3 Pro (`0x00AB`) on June 16, 2026:
- `0x05:0x84` returned `03` while effective profile `0` matched stored profile `3`.
- after a physical profile-cycle button press, `0x05:0x84` returned `01` and effective profile `0` matched base/profile `1`.
- after another physical profile-cycle button press, `0x05:0x84` returned `03` and effective profile `0` again matched stored profile `3`.
- `0x00:0x87` stayed `02 32 03` throughout those transitions.

#### Set Active Onboard Profile
```
Command:  Class 0x05, ID 0x04, Size 0x01
Args:     [0] = active profile ID
Response: success echoes the requested profile ID
```

Observed on Basilisk V3 Pro (`0x00AB`) on June 16, 2026:
- `0x05:0x04`, args `01`, ACKed and left/reported active profile `1`.
- `0x05:0x04`, args `03`, ACKed, `0x05:0x84` changed to `03`, and effective profile `0` matched stored profile `3`.
- `0x05:0x04`, args `02`, `04`, and `05`, returned status `0x03` when those profiles were unassigned or had invalid metadata, even though those banks remained readable.
- after `0x05:0x02 04` plus four full `0x05:0x08` chunks, `0x05:0x04 04` ACKed; after `0x05:0x03 04`, it rejected again.

Client note:
- Treat `0x05:0x04` as the active selector for assigned/cycleable USB profiles. Prefer `0x05:0x81` for inventory and `0x05:0x84` for passive active-profile refresh.

#### Get Assigned Onboard Profiles
```
Count:    Class 0x05, ID 0x80, Size 0x00
Response: args[0] = assigned profile count

List:     Class 0x05, ID 0x81, Size 0x00
Response: args[0] = max profile ID
          args[1...] = assigned profile IDs
```

Observed on Basilisk V3 Pro (`0x00AB`) on June 16, 2026:
- after cleanup, `0x05:0x80` returned `02` and `0x05:0x81` returned `05 01 03`.
- after `0x05:0x02 04` plus full `0x05:0x08` metadata chunks, `0x05:0x80` returned `04` and `0x05:0x81` returned `05 01 03 04 05`.
- after `0x05:0x03 04` and `0x05:0x03 05`, `0x05:0x80` returned `02` and `0x05:0x81` returned `05 01 03`.
- `0x05:0x8A` returned `05` and is treated as a max-bank hint, not the assigned list.

#### Onboard Profile Metadata Bulk Object
```
Read:     Class 0x05, ID 0x88, Size 0x50
Write:    Class 0x05, ID 0x08, Size 0x50
Args:     [0] = slot/profile ID
          [1-2] = offset bytes as used by Synapse/OpenRazer chunks
          [3] = 0x00
          [4] = 0xFA marker
          [5...] = metadata bytes for writes
Response: args[0-4] echo the chunk header
          args[5...] = metadata bytes
```

The object length is `0x00FA` bytes. Reads use four full `0x50` chunks with
offsets `0x0000`, `0x004B`, `0x0096`, and `0x00E1`.

Product metadata writes must write the full `0x00FA` object using offsets
`0x0000`, `0x004B`, `0x0096`, and `0x00E1`. The `0x00E1` chunk is padding-only
for the mapped UUID/name/owner fields, but Basilisk V3 Pro USB firmware can
leave the metadata object invalid after partial known-field writes. Treat strict
metadata readback as required for create/rename success.

The padding-tail write at offset `0x00E1` can return no status even when the
firmware has accepted the full metadata object. Treat a missing tail response as
indeterminate, not as a final failure: do not issue a second metadata write
unless readback proves the object did not land. Require strict `05:88` readback
of the UUID/name/owner fields before reporting success.

Rename transactions are metadata-object-only. Check assignment from raw
inventory, read the existing UUID/name/owner chunks completely, then write the
full renamed metadata object while preserving the existing UUID and owner. Do
not perform a full profile snapshot read before the metadata write, and do not
synthesize a fallback UUID for a rename write when metadata readback is
incomplete.

The OpenSnek profile picker uses onboard renames for assigned slots 2–5. Slot 1 is the base profile. On a Basilisk V3 Pro USB connection, three rename attempts returned no usable metadata chunks for slot 1. With Restore Last Profile enabled, OpenSnek names its local restore copy and applies settings to slot 1 without sending a metadata write.

The owner field at offset `0x0074` is not freeform text. Synapse-created
profiles use a full 64-character lowercase hex owner hash. A short marker such
as `OpenSnek` can read back cleanly and still leave the profile selectable on
the mouse, but Synapse treats that profile as broken: it appears in the profile
UI but cannot be selected, renamed, or edited. Product writes must preserve an
existing 64-character owner hash from the target profile or another assigned
onboard profile on the same mouse; if none is readable, write OpenSnek's
built-in 64-character fallback owner hash.

All-zero or all-`0xFF` UUID bytes are invalid metadata, not real UUIDs. If an
assigned USB profile has complete known metadata chunks but an all-`0xFF` UUID,
repair the metadata object before applying the requested rename: generate a new
UUID, preserve any readable owner if present, write the full `0x00FA` metadata
object, then require strict metadata readback. This repair path is only for
assigned profiles with corrupt metadata; ordinary create/rename transactions
also use full metadata object writes.

Observed on Basilisk V3 Pro (`0x00AB`) on June 16, 2026:
- slot `0x02`, offset `00 00`: UUID `3a35ec93-bee1-4b29-9d3d-0d2b88f9edef`, name `OPENSNEK_MAC_SLOT_1`
- slot `0x03`, offset `00 00`: UUID `c7aae39e-43b0-41ae-bf46-b4ae556a4a02`, name `OPENSNEK_RECREATE_SLOT_2`
- slot `0x03`, offsets `00 40` and `00 80`: owner-hash chunks matching the Bluetooth metadata structure
- slot `0x04`, offset `00 00`: UUID `27530668-c3e2-4e0a-a06e-a4854383c4e9`, name `OS_P4_RENAMED`
- slot `0x05`, offset `00 00`: UUID `18f2a4cc-ecb8-4765-b532-9df401a686d6`, name `OS_P5`
- later USB readback found profile `5` still Synapse-editable with owner hash
  `5ed8944a85a9763fd315852f448cb7de36c5e928e13b3be427f98f7dc455f141`, while
  OpenSnek-created profiles with owner `OpenSnek` were usable on-device but
  broken in Synapse.
- after an unsafe partial `0x05:0x08` probe, slot `0x05` metadata read back as UUID `ffffffff-ffff-ffff-ffff-ffffffffffff`, name `nil`.
- a later full-object `0x05:0x08` repair restored slot `0x05` to UUID `18f2a4cc-ecb8-4765-b532-9df401a686d6`, name `OS_P5_BULK_MAP`, without changing mapped DPI/brightness/button settings.
- a full-object `0x05:0x08` repair also restored assigned slot `0x04` from all-`0xFF` metadata to UUID `27530668-c3e2-4e0a-a06e-a4854383c4e9`, name `Profile 4`, without changing mapped DPI/brightness/button settings.
- direct `0x05:0x08` on unassigned slot `0x04` returned status `0x03`; `0x05:0x02 04` followed by four full `0x05:0x08` chunks assigned it and made `0x05:0x04 04` ACK.
- the `0x05:0x02` assignment path disturbed profile `4` DPI/brightness and required profile-addressed content restore. Treat create as metadata assignment followed by explicit content writes/readback.

#### Delete / Unassign Onboard Profile
```
Command:  Class 0x05, ID 0x03, Size 0x01
Args:     [0] = stored profile ID
Response: echoes the stored profile ID
```

Observed on Basilisk V3 Pro (`0x00AB`) on June 16, 2026:
- `0x05:0x03`, args `05`, ACKed and did not erase profile `5`'s readable settings/metadata bank.
- `0x05:0x03`, args `02`, ACKed; profile `2` remained readable, but the next physical profile-cycle press skipped profile `2` and moved effective profile `0` to stored profile `3`.
- `0x05:0x03`, args `04` and `05`, ACKed after temporary create/repair probes; `0x05:0x81` returned to `05 01 03`, and selectors for `04`/`05` rejected again.

Delete note:
- Treat this as cycle-ring unassign, not storage erase. It matches the USB role of Bluetooth `03 06 <target> 00` closely enough for guarded research tooling, but production UI should avoid promising destructive erase semantics.

Client note:
- `0x05:0x88` / `0x05:0x08` map the UUID/name/owner metadata object, not a whole settings blob. Use only full-object chunks.
- `0x05:0x02` + full `0x05:0x08` can create/assign a named profile, but the profile content must be rewritten and verified after assignment.
- `OpenSnekProbe usb-profile-read` is the current read-only diagnostic path for collecting `00:87`, profile metadata chunks, DPI scalar/stages, brightness zones, and selected button slots in one serial USB pass.
- `OpenSnekProbe usb-profile-active-read` reads the direct active-profile ID via `0x05:0x84`.
- `OpenSnekProbe usb-profile-active-set --profile 3 --yes` wraps the validated `0x05:0x04` selector for assigned profiles.
- `OpenSnekProbe usb-profile-verify-writes --profile 5 --yes` is the current guarded same-value write verifier for stored-profile DPI scalar, DPI stages, and brightness. It validates echoed profile/LED bytes on readback to reject stale USB feature-report replies.
- `OpenSnekProbe usb-profile-verify-changed-writes --profile 5 --yes` is the guarded changed-value verifier. It snapshots profile `5`, writes temporary DPI scalar/stage/brightness changes, validates readback, and restores the original values before exit.
- `OpenSnekProbe usb-profile-clone --source-profile 5 --target-profile 4 --metadata repair --yes` is the guarded clone/repair path for stored profiles. It requires Synapse-compatible source metadata, writes a full `0x00fa` metadata object with a target-specific UUID/name and the source owner hash by default, and optionally clones mapped DPI, brightness, and selected button slots with strict readback. Use `--metadata exact` only when a byte-for-byte metadata clone is needed for research.
- `OpenSnekProbe usb-profile-delete --profile 2 --yes` is the guarded delete/unassign probe path. Confirm the physical profile-cycle behavior after running it, because the profile bank remains readable.
- In the reconnect persistence pass, profile `5` retained temporary scalar `900x900`, first stage `500x500`, and `0x55` brightness on all three zones after USB unplug/replug, then restored to the original `800x800`, `400/800/1600/3200/6400`, and `0x54` brightness values.

Unresolved:
- power-cycle and cross-transport persistence for full create/rename/delete flows
- non-static effect payload editing, macro, and any other Synapse-only per-profile surfaces

### RGB Lighting (Class 0x0F)

**Status**: Partially implemented. Scroll wheel LED brightness and the zone-effect families below are implemented and hardware-validated. The per-LED Custom Frame command (`Cmd 0x03`) is decoded and hardware-validated as a 14-cell frame on the Basilisk V3 Pro (see [docs/research/BASILISK_V3_PRO_PERLED_UNDERGLOW.md](../research/BASILISK_V3_PRO_PERLED_UNDERGLOW.md)); OpenSnek applies that same 14-cell layout to the V3 USB family software-effects surface. Observed Custom Frame state is volatile across mouse restart, so treat it as a software-owned frame buffer, not a persistable onboard lighting setting.

Basilisk V3 USB family assumption: wired Basilisk V3, V3 Pro, and V3 35K
lighting work should default to the shared three-zone `0x0F` model
(`0x01` scroll wheel, `0x04` logo, `0x0A` underglow) and the same USB effect
set unless hardware validation proves an exception. The V3 X HyperSpeed is a
separate simpler profile and is not included in this assumption.

```
Set Zone Effect:
  Command: Class 0x0F, ID 0x02, Size varies
  Args: [0]=VARSTORE, [1]=LED_ID, [2]=effect, [3+]=params

Effects:
  0x00 = Off
  0x01 = Static
  0x02 = Breathing
  0x03 = Spectrum
  0x04 = Wave
  0x05 = Reactive
```

```
Set Custom Frame (per-LED RGB):
  Command: Class 0x0F, ID 0x03, Size = 0x05 + 3 × cells
  Args:
    [0]   = storage byte; 0x01 accepted on V3 Pro but the frame still does not survive mouse restart
    [1]   = ROW (ignored by V3 Pro firmware; use 0x00)
    [2]   = START_COL
    [3]   = END_COL (inclusive; valid 0x00..0x0D on V3 USB family = 14 cells max)
    [4]   = reserved/pad byte; write 0x00
    [5..] = cells; byte order per cell is [R, G, B]

Writing a Custom Frame implicitly activates "custom" as the current effect on
all addressed LEDs — no separate switch-effect step is required.

Hardware-validated on Basilisk V3 Pro USB (PID 0x00AB, firmware 0x01140000)
and used as the shared V3-family USB software-lighting layout:
14 cells covering 1 logo + 1 scroll wheel + 12 underglow/tail cells. Razer
Synapse exposes fewer underglow zones than the Custom Frame path. Earlier
PID `0x00AA` firmware `0x02120000` probing only confirmed visible response
through `0x0B`; sending `0x0C..0x0D` remains accepted by the command echo.
The reserved byte after `END_COL` is required: omitting it shifts the color
stream by one byte, causing dim white cells to split into adjacent yellow/blue
LEDs.
With that reserved byte present, color triplets are conventional RGB; earlier
unpadded probes falsely suggested a rotated byte order.

Persistence note: unlike the normal zone-effect path (`Cmd 0x02`) and profile
setting banks, Custom Frame state has been observed to clear on mouse restart.
OpenSnek should not present this as saved device state unless a separate
commit/readback path is decoded later.

OpenSnek app behavior: the background service can stream Custom Frame data for
the 14-cell Basilisk V3-family USB layout while OpenSnek is running. The wired
Basilisk V3 and Basilisk V3 35K use the same 14-cell shared-layout assumption
as V3 Pro until separately validated. The shipped presets are `flame`,
`scrollingRainbow`, `cometChase`, `nightRider`, `aurora`, `jellybeans`, and the
V3 Pro-only `batteryMeter`. `nightRider` sweeps one selected scanner color
across the underglow light bar while slowly pulsing the logo and scroll wheel
with the same color; its default palette is red and its palette is limited to
one color.
`batteryMeter` keeps logo and scroll wheel white, colors the underglow strip by
charge threshold, brightness-scales the boundary LED with the same threshold
color by fractional progress within the current cell step, visually calibrates
50% charge to four-and-a-half of the 12 underglow cells, and flashes the red
low-battery bar below 15%.
Normal zone-effect/static-color writes stop the active software stream;
unrelated DPI, button, poll-rate, scroll, and power-setting writes do not.
Preset palettes and animation speed are app/service renderer inputs only; they
do not change the underlying `Cmd 0x03` frame payload shape.
```

Probe support:

```bash
OpenSnekProbe usb-lighting-frame \
  --colors ff0000,00ff00,0000ff \
  --start-col 0 \
  --pid 0x00aa

OpenSnekProbe usb-lighting-concurrency \
  --mode both \
  --frames 90 \
  --commands 30 \
  --interval-ms 33 \
  --response-delay-us 1000 \
  --pid 0x00ab
```

The probe accepts conventional RGB hex values and emits the `Cmd 0x03` payload
with the reserved pad byte and RGB triplets. The concurrency probe stress-tests
software frame writes against same-value poll-rate reads/writes; `--mode locked`
uses OpenSnek's serialized HID path, while `--mode unlocked` intentionally
bypasses that lock to test whether overlapping feature-report exchanges are
reliable on the local USB stack.

---

## USB/BLE Parity Matrix

| Feature (User-Level) | USB (this spec) | BLE Vendor Spec | Script Status (`razer_usb.py` / `razer_ble.py`) | Gap |
|---|---|---|---|---|
| Serial read | `00:82` | Observed key `01 83 00 00` (read only) | Implemented in both scripts via HID path | Need stable BLE vendor mapping support across stacks |
| Firmware read | `00:81` | Not mapped in BLE vendor keys | Implemented in both scripts via HID path | Need BLE vendor command mapping |
| Device mode | `00:84/04` | Not mapped | Implemented in both scripts via HID path | Need BLE vendor command mapping |
| DPI XY | `04:85/05` | HID fallback + staged vendor path | Implemented in both scripts | BLE direct set still stack-dependent outside vendor staged path |
| DPI stages | `04:86/06` | `0B84` / `0B04` + op `0x26` | Implemented in both scripts | Mostly covered |
| Poll rate | `00:85/05` | No stable vendor mapping yet | Implemented in both scripts via HID path | Need BLE vendor mapping for reliable parity |
| Battery | `07:80` level + `07:84` charging | Battery Service + observed vendor read key | Implemented in both scripts | Need unified source preference and charging semantics on BLE |
| Idle time | `07:83/03` | Not mapped | Implemented in both scripts via HID path | Need BLE vendor mapping |
| Low battery threshold | `07:81/01` | Not mapped | Implemented in both scripts via HID path | Need BLE vendor mapping |
| Scroll mode | `02:94/14` | Not mapped | Implemented in both scripts via HID path | Need BLE vendor mapping |
| Scroll acceleration | `02:96/16` | Not mapped | Implemented in both scripts via HID path | Need BLE vendor mapping |
| Scroll smart reel | `02:97/17` | Not mapped | Implemented in both scripts via HID path | Need BLE vendor mapping |
| Scroll LED brightness/effects | `0F:84/04`, `0F:02` | Not mapped | Implemented in both scripts via HID path | Need BLE vendor mapping for non-HID parity |
| Button remap | `0x02:0x8C/0x0C` validated for base function blocks | Vendor write path documented and implemented | BLE implemented, USB read/write validated for base categories | Need advanced action taxonomy validation (macro/media/analog) |
| RGB / matrix effects | OpenRazer-documented classes | Partial BLE raw lighting scalar only | Not implemented end-to-end in scripts | Need cross-transport effect model and commands |

---

## Device-Specific Notes

### Basilisk V4 HyperSpeed receiver and wired cable

`1532:00EA` (receiver) uses `00:8E/0E` polling (125/500/1000 Hz), LED `0A` brightness reads,
and LED `00` for brightness and the six earlier effects. Wave writes and readback use LED `0A`.
`1532:00EB` (wired cable, contributor validated) uses extended `00:C0/40` polling (`125=0x40`,
`250=0x20`, `500=0x10`, `1000=0x08` Hz) and LED `0A` brightness/effect addressing.
Both USB profiles expose the same 12 button and wheel actions, use the same native Default
bindings, and verify a write by reading back the function block. The wired hardware pass
covered nine actions. Slots `14`, `57` and `128` inherit the receiver mapping on cable.
DPI reads zero-fill hidden rows. Edits require a retained five-stage baseline from the current handle.
See the [scoped mapping and limits](../research/BASILISK_V4_HYPERSPEED_USB.md) and
[contributor cable/wave captures](../../captures/usb/2026-10-18-basilisk-v4-hyperspeed/README.md).


### Razer Basilisk V3 X HyperSpeed (0x00B9)

| Setting | Value |
|---------|-------|
| USB VID:PID | `1532:00B9` |
| Bluetooth VID:PID | `068e:00BA` |
| Transaction ID | `0x1F` |
| Max DPI | 18000 |
| DPI Stages | 5 |
| Poll Rates | 125, 500, 1000 Hz |

**Known Issues**:
- DPI button stops working when OpenRazer daemon is active ([#2701](https://github.com/openrazer/openrazer/issues/2701))
- Bluetooth configuration support is device/transport dependent

### Razer Basilisk V3 35K (0x00CB)

| Setting | Value |
|---------|-------|
| USB VID:PID | `1532:00CB` |
| Transaction ID | `0x1F` |
| Max DPI | 35000 |
| DPI Stages | 5 |
| Onboard Profiles | 5 |
| Poll Rates | 125, 500, 1000 Hz |
| Validated matrix LEDs | `0x01` scroll wheel, `0x04` logo, `0x0A` underglow |
| Extra validated button slots | `0x0E` scroll mode (protocol-read-only), `0x0F` sensitivity clutch / DPI clutch (editable; default `06 01 05 01 90 01 90`), `0x34` wheel tilt left, `0x35` wheel tilt right, `0x60` DPI button, `0x6A` profile button (protocol-read-only; report-4 `0x50`) |

### Razer Basilisk V3 Pro 35K Phantom Green Edition (0x00D6 / 0x00D7)

**Mapped only; awaiting hardware validation on both cable and receiver.** IDs and
control families are based on [OpenRazer](https://github.com/openrazer/openrazer/blob/master/daemon/openrazer_daemon/hardware/mouse.py).
OpenSnek reuses the Basilisk USB transaction ID `0x1F`, DPI stage/scalar commands
with a 35,000 ceiling and independent X/Y, poll rate, power controls, button map,
scroll mode/acceleration/smart-reel, and built-in off/static/spectrum/wave effects.
Brightness and effects target only scroll wheel `0x01` and underglow `0x0A`.
The factory button blocks captured over Bluetooth are reused as a mapping, not
USB validation. The regular Pro 35K IDs `0x00CC`/`0x00CD` remain unclaimed.

Custom frames stay disabled: OpenRazer lists a 1x12 matrix with no logo LED, and
we have no Phantom cell-order capture. The normal Basilisk 14-cell layout must
not be used. Onboard profile CRUD stays disabled until USB metadata and guarded
write/readback/restore are verified; Bluetooth's metadata rejection alone says
nothing about USB. No USB persistence, physical response, disconnect/reconnect,
or sleep/wake behavior has been validated. Follow the hardware journal and
restore workflow before promoting either transport identity from mapped status.

### Razer Basilisk V3 Pro (0x00AA / 0x00AB)

| Setting | Value |
|---------|-------|
| USB VID:PID | `1532:00AA`, `1532:00AB` |
| Transaction ID | `0x1F` |
| DPI Stages | 5 |
| Onboard Profiles | 3 |
| Validated matrix LEDs | `0x01` scroll wheel, `0x04` logo, `0x0A` underglow |
| Extra validated button slots | `0x0F` sensitivity clutch / DPI clutch (editable; default `06 05 05 01 90 01 90`), `0x34` wheel tilt left, `0x35` wheel tilt right, `0x6A` profile button (default `12 01 01 00 00 00 00`, remap path observed but not yet reliable enough to ship) |
| Button-read layout note | `0x02:0x8C` extended slots decode from `response[11..<18]`, matching the 35K-style offset rather than the Basilisk V3 X shape |
| Discovery note | Observed on 2026-03-25: the directly cabled macOS USB path reports `1532:00AA`; OpenSnek aliases it to the same shipped V3 Pro USB profile as `1532:00AB` |

### Razer Basilisk (0x0064)

| Setting | Value |
|---------|-------|
| USB VID:PID | `1532:0064` |
| Transaction ID | `0x1F` shipped (contributor validated); hardware also answers OpenRazer's `0x3F` |
| Max DPI | 16000 |
| DPI Stages | 5-stage table read/active tracking contributor validated via `04:86` (observed `800/1800/4500/9000/16000`), even though OpenRazer never exposed stages for this PID |
| Onboard Profiles | 1 |
| Validated matrix LEDs | `0x01` scroll wheel, `0x04` logo (brightness + effect write/readback/restore) |
| Validated lighting effects | none/static/spectrum/reactive/breathing (`pulse_*`) via extended matrix `0x0F 0x02`; effect readback via `0x0F 0x82`; no wave (per OpenRazer) |

**Discovery note**: The 2017 original Basilisk. Contributor hardware (2026-08) validated scalar DPI, independent X/Y DPI (`04:85/05`, NOSTORE writes read back exactly), poll-rate reads (`00:85`, 500 Hz observed), serial/firmware reads, and the lighting suite above with restores. Control interface is the usage-page `0x01` / usage `0x02` interface with a 90-byte feature report.

### Razer Lancehead Tournament Edition (0x0060)

| Setting | Value |
|---------|-------|
| USB VID:PID | `1532:0060` |
| Transaction ID | `0x1F` shipped (contributor validated); hardware also answers OpenRazer's `0x3F` |
| Max DPI | 16000 |
| DPI Stages | 5-stage table read contributor validated via `04:86` under `0x1F` (observed `800/1800/4500/9000/16000`) |
| Onboard Profiles | 1 (no mapped CRUD surface) |
| Validated matrix LEDs | `0x01` scroll wheel, `0x04` logo, `0x11` left side, `0x10` right side (per-zone brightness + effect write/readback/restore) |
| Validated lighting effects | none/static/spectrum/wave/reactive/breathing via extended matrix `0x0F 0x02` |

**Known Issues**:
- OpenRazer deliberately mismatches transaction IDs on this device (`0x3F` for scalar DPI, `0xFF` for DPI stages). Contributor hardware validation showed the `0xFF` stage quirk is unnecessary: stage reads succeed under the shipped `0x1F`, so no per-command transaction override is needed. Independent X/Y DPI writes were also validated (NOSTORE writes read back exactly).

### Razer Huntsman Mini (0x0257)

| Setting | Value |
|---------|-------|
| USB VID:PID | `1532:0257` (JP variant `1532:0269` not registered; Analog `1532:0282` uses `0x1F` in OpenRazer and is not registered) |
| Transaction ID | `0x1F` shipped (contributor validated); OpenRazer uses `0x3F` (`razerkbd_driver.c`) |
| Max DPI | n/a (keyboard) |
| DPI Stages | n/a |
| Onboard Profiles | 1 |
| Validated matrix LEDs | `0x05` backlight (brightness + effect write/readback/restore); matrix dims 5x15 for per-key custom frames (not shipped) |
| Validated lighting effects | none/static/spectrum/wave/reactive/breathing via extended matrix `0x0F 0x02`; brightness via `0x0F 0x84/0x04` on LED `0x05`; starlight not shipped |

**Known Issues**:
- OpenRazer routes reports for this keyboard through HID report index `0x02` (`razer_get_report_params`). Contributor hardware validation confirmed OpenSnek's feature-report-size scoring selects a working control interface on macOS: the usage-page `0x01` / usage `0x02` interface carries the 90-byte feature report and answers serial, lighting, and brightness commands.
- Poll-rate reads (`00:85`) return `status 0x05` (command not supported) on contributor hardware; `supportsPollRateControls` stays false.
- Game-mode LED (`0x08`) uses legacy class `0x03` commands in OpenRazer; OpenSnek does not implement class `0x03` and does not ship that control.

### Razer Tartarus Pro (0x0244)

| Setting | Value |
|---------|-------|
| USB VID:PID | `1532:0244` |
| Transaction ID | `0x1F` (contributor validated, including breathing effects; OpenRazer's `0x3F` breath quirk is unnecessary) |
| Max DPI | n/a (keypad) |
| DPI Stages | n/a |
| Onboard Profiles | 1 |
| Validated matrix LEDs | `0x05` backlight for effects (write/readback/restore). Brightness: contributor hardware showed LED `0x00` and `0x05` alias the same register (a write to either updates both readbacks); OpenSnek keeps OpenRazer's `0x00` addressing via the profile brightness override |
| Validated lighting effects | none/static/spectrum/wave/reactive/breathing via extended matrix `0x0F 0x02`; starlight not shipped |

**Known Issues**:
- Do not write device mode `0x03` (driver mode) to this device. OpenRazer sets `DRIVER_MODE = False` for the Tartarus Pro because its analog optical switch input handling misbehaves in driver mode. OpenSnek only reads device mode.
- Poll-rate reads (`00:85`) return `status 0x05` (command not supported) on contributor hardware.
- Analog actuation (per-key actuation depth) has no public protocol; OpenRazer exposes lighting and macros only.

### Razer Naga V2 Pro (0x00A7 wired / 0x00A8 2.4 GHz receiver)

| Setting | Value |
|---------|-------|
| USB VID:PID | `1532:00A7` (wired) / `1532:00A8` (wireless receiver); receiver firmware `0x02142000`, wired firmware read shape `01 03 00 00`, serial `632511H24600722` |
| Transaction ID | `0x1F` |
| Max DPI | 30000 |
| DPI Stages | live table via `04:86` (observed `1100/2200` with active token `2`); `04:85/05` write/readback validated |
| Onboard Profiles | `05:80` -> `02`, `05:81` -> `05 01 02` (max `5`, assigned `1`, `2`), `05:84` -> active `01` |
| Poll rate | `00:85` -> `01` (1000 Hz); `00:05` write/readback validated |
| Battery | level via `07:80` (observed `00 7b` and `00 45` = 27%); charging via `07:84` |
| Idle time | `07:83` -> `01 2c` (300 s); `07:03` write/readback validated |
| Low battery threshold | `07:81` -> `0d` |
| Scroll mode | `02:94` returns status `0x05` (not supported); scroll acceleration `02:96` reads `01 00` |
| Lighting zones | palm logo LED `0x04` and 12-button side-panel LED `0x05`; whole-device brightness **writes** use LED `0x00`, but brightness **reads** use logo LED `0x04`. The 6- and 2-button plates have no lighting, and the device has no scroll-wheel zone |
| Validated lighting effects | off/static/spectrum/wave/reactive/breathing via extended matrix `0x0F 0x02`. Off, static, spectrum, and pulse single were visually confirmed; wave, reactive, and the remaining pulse modes were ACK-verified only |
| Custom frames | `0x0F 0x03` renders a single logo cell (visually confirmed) and the device also ACKs a 3-cell row |
| Lighting reads | `0x0F 0x82` effect and `0x0F 0x84` brightness reads succeed per LED while the wireless link is awake (observed effect `00`/`01` and brightness `ff`), but return `0x03` (failure) or `0x04` (timeout) once the device idles, so clients should treat those as transient |

Read-only maintainer receiver validation of the rc.3 startup/recovery loop confirmed that `0F:84` args `01 00 00` returns status `0x03` even while DPI, stages, and poll rate read successfully. The same command with args `01 04 00` succeeds (status `0x02`, brightness `0x58`). Do not use the whole-device write target as a read target or interpret its rejection as a wireless disconnect. The USB profile has separate brightness read targets, defaulting to the existing write targets on other devices. Naga reads the always-present logo, independent of the installed side panel; brightness writes remain `0F:04` args `01 00 <value>`. Genuine missing telemetry still enters recovery; no command retries are added.

Maintainer validation on the fixed branch build (2026-10-10, receiver `0x00A8`): the read-only `NagaUSBBrightnessRecoveryTests/testHardwareNagaStateIncludesBrightness` gate passed with live brightness, DPI stages, poll rate, and Connected service presentation. With the main window closed, the maintainer confirmed stable menu-bar Connected status without flashing, unavailable/Connected transitions after receiver unplug/replug, and recovery after switching the mouse off and back to 2.4 GHz. Recovery was quick; the receiver-replug case completed as soon as the mouse moved. No precise recovery latency was measured.

For future full-app checks, repeat those steps and also test a fresh service-only launch before opening the main window. Physical wired USB recovery and natural idle-sleep wake were not tested in this session; automated captured-response tests cover startup, unplug/replug, and telemetry-loss recovery for the shared USB profile.

**Button table**: body and 2-button-panel slots `0x01..0x05`, `0x09`, `0x0A`; wheel tilt `0x34`/`0x35` (native `0e 01 68 00 14` / `0e 01 69 00 14`, keeping the Basilisk-family button IDs `0x68`/`0x69` rather than the Naga Pro's `0x09`/`0x0A`); 12-button-panel slots `0x40..0x4B`; 6-button-panel slots `0x50..0x55`. The byte-identical unassigned banks (profiles `03`/`04`/`05`) store both panels as length-`0x01` keyboard blocks (`02 01 00 1e` .. `02 01 00 2e` for the 12-button panel, `02 01 00 1e` .. `02 01 00 23` for the 6-button panel), so the HID key sits in byte 3. Write/readback with restore was validated on slots `0x04`, `0x40`, `0x53`, and `0x55`, and both the native `0e 01 ..` and turbo `0e 03 ..` wheel-tilt forms round-trip on `0x34`. Physical press validation confirmed 12-button labels `1-12` map straight to slots `0x40..0x4B` (keyboard `1..9`, `0`, `-`, `=`) and 6-button labels `1-6` to slots `0x50..0x55` (keyboard `1..6`) on both the receiver and Bluetooth. Slot `0x0E` is the remappable bottom button; its factory block is the class-`0x07` `07 01 04`, which cycles onboard profiles, and Synapse rewrites `06 01 06` when the button is remapped to DPI-stage cycling.

**Preserved slots**: `0x60` (rear top button, native `06 01 06`) and `0x6D` (forward top button, native `12 01 04`) implement DPI-stage cycling and accept writes, but OpenSnek keeps them read-only until a dedicated DPI-stage binding kind ships. Slot `0x0E` is the bottom button and is editable with `Default` restore to the profile-cycle block `07 01 04`.

### USB profile capability enforcement

Before executing a USB apply, OpenSnek removes DPI (including active-stage-only changes), poll-rate, power-management, and button-remap/profile-action fields disabled by the resolved profile. The filtered patch is also used for state projection. Saved-settings restore uses the same filter so unsupported mouse fields do not prevent lighting from applying on keyboards/keypads. Unknown profiles retain the existing command behavior.

The app's initial-read and reconnect telemetry check requires DPI and poll-rate values only when the profile supports those controls. Missing brightness still indicates incomplete lighting telemetry for these lighting-only devices.

### Transaction ID by Device

| Device Type | Transaction ID |
|-------------|---------------|
| Modern wireless (2022+) | `0x1F` |
| Modern wired (2020+) | `0x3F` |
| Older devices | `0xFF` |

Shipped per-profile IDs (`DeviceProfile.usbTransactionID`): Mouse Dock Pro (`0x00A4`) requires `0xFF`; all other current USB profiles use `0x1F`. The dock rejects `0x1F` and `0x3F`, so do not treat its transaction ID as interchangeable. Contributor hardware validation on the Basilisk (2017), Lancehead Tournament Edition, Huntsman Mini, and Tartarus Pro showed `0x1F` works for every validated command on all four devices, including the commands where OpenRazer uses other IDs (Lancehead TE DPI stages `0xFF`, Tartarus Pro breathing `0x3F`, Huntsman Mini device mode `0xFF`) - the transaction byte appears to be an echo tag rather than a routing requirement on these devices. The mice also answered `0x3F` in ad-hoc testing.

---

## Storage Modes

| Value | Name | Description |
|-------|------|-------------|
| `0x00` | NOSTORE | Apply immediately, don't persist |
| `0x01` | VARSTORE | Apply and save to device memory |

---


## References


- [OpenRazer Project](https://github.com/openrazer/openrazer)
- [OpenRazer Protocol Wiki](https://github.com/openrazer/openrazer/wiki/Reverse-Engineering-USB-Protocol)
- [OpenRazer Issue #2031 - Button Remapping](https://github.com/openrazer/openrazer/issues/2031)
- [OpenRazer Issue #2701 - Basilisk V3 X HyperSpeed](https://github.com/openrazer/openrazer/issues/2701)
- [razer-macos Project](https://github.com/1kc/razer-macos) (macOS IOKit reference)

---

### Battery telemetry during software lighting

The Basilisk V3 Pro receiver (`1532:00AB`) also emits a 16-byte input report
on usage page `0x01`, usage `0x06`. The observed prefix was `05 0C 01` on
docking and `05 0C 00` on lifting the mouse. Both reports had 13 trailing
zero bytes. The charging register (`07:84`) agreed even at 100% battery.
All registered rechargeable mice can update the charging flag in the main window and menu bar when they emit this report on the matching interface. Other models await physical verification of the report. Devices without this report use the normal `07:84` read.
The report carries no battery percentage, so the UI keeps the last measured level.
OpenSnek leaves the LEDs to the firmware while charging and sends the current
software frame on lift, including when its colors match the last frame sent.
This was verified on the receiver with Battery Meter at 100%. If the Mac
misses the lift report during sleep, a fresh charging-register read after
wake can clear a previously observed dock state and restore the frame.

On USB reconnect, the bridge withholds vendor control reports for two seconds. Three appearances of the same mouse within 15 seconds extend that quiet period to 30 seconds from its last appearance. Software lighting sends frames only through an interface that supports 90-byte feature reports and has answered the device's reachability read (DPI, or serial/firmware for devices without DPI). A disconnect, replacement interface, or failed frame requires fresh verification. This ordering is covered by simulated reconnect tests. Physical sleep/wake recovery on the Basilisk V3 35K still needs confirmation.

Software effects retain cached settings to avoid a full settings sweep competing with frame writes. Battery telemetry is read independently with serialized `07:80` and `07:84` commands every 30 seconds while a battery-capable USB device runs an effect. A USB availability transition or physical reconnect makes the next scheduled sample due immediately. Battery reads preserve the latest DPI and lighting state and publish the resulting battery state to service clients. Failed commands are not retried; a later scheduled sample or reconnect provides the next opportunity. Maintainer hardware validation of natural mouse sleep/wake with effects running remains pending.

### Razer Naga V3 Pro (0x00E7 wired, 0x00E8 receiver)

| Setting | Value |
|---------|-------|
| USB VID:PID | `1532:00E7` (wired), `1532:00E8` (2.4 GHz receiver); wired firmware response bytes `01 01 00 00` |
| Transaction ID | `0x1F` |
| Max DPI | 50000 (Focus Pro 50K Optical Sensor Gen-3). The firmware echoes any stored value without clamping, so the published ceiling is the authoritative limit |
| DPI stages | `04:86` -> active token `0x03`, count `5`, stages `400/800/1600/3200/6400`; `04:05`/`04:85` scalar and stage writes round-trip, including independent X/Y (`800x1600` reads back as `03 20 06 40`) |
| Onboard Profiles | `05:80` -> `01`, `05:81` -> `05 01` (max `5`, assigned `1`), `05:84` -> active `01`. Metadata reads `05:88` answer status `0x03` at every offset, so mapped profile CRUD is not exposed. Stored-bank DPI, stage, and brightness writes do round-trip |
| Active profile select | `05:04` accepts only assigned profile IDs; targeting an unassigned bank is rejected |
| Poll rate | `00:85` -> `01` (1000 Hz); `00:05` write/readback validated |
| Battery | level via `07:80` (observed `00 a4`); charging via `07:84` |
| Idle time | `07:83` -> `01 2c` (300 s); `07:03` write/readback validated |
| Scroll mode | `02:94` returns status `0x05` (not supported); scroll acceleration `02:96` and smart reel `02:97` answer `00`. These are wire observations only: OpenSnek ships no scroll-wheel adjustment for this profile (`supportsScrollModeControls` is false), and the wheel mode has no readout, so only slot `6A`'s factory action changes it |
| Lighting zones | scroll wheel `0x01`, palm logo `0x04`, and side panel `0x05`, matching Razer's "Logo, Scroll Wheel and 12 button side plate". LEDs `0x00` and `0x06`-`0xFF` are rejected. Brightness reads and writes (`0F:84`/`0F:04`) succeed per zone; no separate whole-device write address is needed |
| Validated lighting effects | off/static/spectrum/wave/reactive/breathing via extended matrix `0F:02`. Off, static, spectrum, wave, reactive, and pulse single were visually confirmed; the remaining pulse modes were ACK-verified |
| Button slots | `01`-`05`, `09`, `0A`, `0B` (front index), `0C` (rear index), `0E` (profile), `34`/`35` (wheel tilt), `39` (pinky), `40`-`4B` (12-button plate), `50`-`55` (6-button plate), `6A` (front scroll-wheel button), `80` (rear scroll-wheel button). Every slot round-tripped a same-value write on both the live (`00`) and persistent (`01`) layers |
| Button inventory | `02:84` returns a count byte followed by one slot ID per mappable button. The Naga V3 Pro reports `33` slots: `1,2,11,12,14,3,52,53,106,57,128,66,65,64,69,68,67,72,71,70,75,74,73,80,81,82,83,84,85,5,4,9,10`. Prefer this over a read sweep when building a profile, because a slot can answer writes while a read sweep misses it |
| Scroll-wheel buttons | Slot `6A`/`106` (front) ships the class-`12` action `12 01 01`, which cycles the wheel between tactile, free-spin, and smart-reel modes. Slot `80`/`128` (rear) ships the class-`00` no-action form `00 01 00` and does nothing by default. Both are mappable; writing `12 01 01` or `00 01 00` back restores the respective factory behavior. The wheel mode is not readable or writable through the scroll-mode pair: `02:94` returns status `0x05` |
| 2-button plate | Press validation: the forward button is slot `05` and the rear button is slot `04`, matching the Naga Pro family's reversed mapping. The plate has no printed labels. Neither the 2- nor the 6-button plate has lighting |

Button reads return the layer flag at byte 10 and the 7-byte function block at bytes `11..17`, matching the shared non-Basilisk read layout.

The [wired follow-up](../../captures/usb/2026-10-18-naga-v3-pro-wired/README.md) confirmed the
same 33-slot inventory and body-button defaults, three-zone lighting reads, charging telemetry,
and changed-value poll-rate, X/Y DPI, sleep-timeout, and brightness write/readback/restore.
A same-value stage write preserved the complete table and stage IDs. Wired metadata `05:88`
(slot 1, offset 0) also returned `0x03`; scroll mode `02:94` returned `0x05`. Receiver-only
observations above (such as the exhaustive stored-bank checks) are not repeated wired claims.

### Razer Mouse Dock Pro (0x00A4)

| Setting | Value |
|---------|-------|
| USB VID:PID | `1532:00A4`; firmware `0x02010201`, serial `632616U44201307` |
| Transaction ID | `0xFF` only. `0x1F` and `0x3F` are treated as timeouts (status `0x04`) |
| Role | Charging dock and 2.4 GHz receiver; exposure is limited to its own lighting surface |
| Lighting zones | logo LED `0x00` only; LEDs `0x01`-`0x08` return status `0x03` |
| Brightness | `0F:04` args `01 00 <value>` is accepted with visual confirmation. `0F:84` reads answer at LED `0x0F` (`200` -> `c8`, `64` -> `40`, `255` -> `ff`, `0` -> `00`); the same read at LED `0x00` always returns `00` |
| Effect state | `0F:82` round-trips (static color reads back as `01 00 00 01 <R G B>`), but the LED echo always returns `0x0f` regardless of the requested LED |
| Effects | off, static, spectrum, wave (both directions), reactive, and breath random/single/dual answer `status 0x02`. Static, wave, and breathing were visually confirmed; `reactive` is not in OpenRazer's method list for this device |
| Matrix | OpenRazer declares `MATRIX_DIMS = [1, 8]`; `0F:03` ACKs 1-, 4-, and 8-cell row writes. Per-cell rendering is not yet mapped, so no software-lighting frame layout is exposed |
| Target addressing | OpenRazer uses `ZERO_LED` for every mouse-dock-pro request, matching the observed LED `0x00` |

Wire-level note: after unplug/replug the dock answers normally, but a stale HID session can make `IOHIDDeviceSetReport` fail with `kIOReturnTimeout` (`0xE00002D6`) on every report ID while `IOHIDDeviceOpen` and `IOHIDDeviceGetReport` still succeed. Removing Razer Synapse alone did not clear that state; the replug did. Treat it as a stale session rather than a protocol difference.
