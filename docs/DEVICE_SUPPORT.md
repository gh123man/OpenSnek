# Device Support Matrix

This page is the shipped OpenSnek support matrix by device and transport.

This pass is derived from the implementation, not just protocol notes:
- device/profile metadata: [`OpenSnek/Sources/OpenSnekCore/DeviceSupport.swift`](../OpenSnek/Sources/OpenSnekCore/DeviceSupport.swift)
- USB state + writes: [`OpenSnek/Sources/OpenSnek/Bridge/BridgeClient+USB.swift`](../OpenSnek/Sources/OpenSnek/Bridge/BridgeClient+USB.swift)
- Bluetooth state + writes: [`OpenSnek/Sources/OpenSnek/Bridge/BridgeClient+Bluetooth.swift`](../OpenSnek/Sources/OpenSnek/Bridge/BridgeClient+Bluetooth.swift)
- UI exposure and feature gating: [`OpenSnek/Sources/OpenSnek/UI/DeviceDetailView.swift`](../OpenSnek/Sources/OpenSnek/UI/DeviceDetailView.swift) and [`OpenSnek/Sources/OpenSnek/Services/EditorStore.swift`](../OpenSnek/Sources/OpenSnek/Services/EditorStore.swift)

This matrix tracks shipped hardware-facing support. Internal editor/workspace plumbing does not count as shipped device support unless the hardware behavior is actually exposed and supported in the app.

Use [docs/protocol/PARITY.md](./protocol/PARITY.md) for lower-level reverse-engineering notes and capture-backed protocol gaps.

## Status Key

Overall transport status:
- `Validated`: the shipped profile is locally validated in `DeviceSupport.swift`
- `Contributor validated`: the shipped profile is based on external contributor hardware validation and has not been locally validated by OpenSnek maintainers
- `Mapped`: the shipped profile exists, but the profile metadata is still marked unvalidated
- `Not shipped`: the hardware transport may exist, but OpenSnek does not claim support for it yet
- `No transport`: that device does not offer that transport

For the same model and edition, OpenSnek shares established controls between wired USB and
the receiver by default. A shared control is recorded as `Mapped` on the connection awaiting
a hardware check, even if other controls on that connection have been validated.

Feature rows:
- `Shipped`: implemented in the backend and surfaced by the current app for that device/transport
- `Contributor validated`: implemented based on contributor-validated hardware behavior, but not locally validated by OpenSnek maintainers
- `Limited`: shipped, but with reduced scope such as static-only lighting or documented read-only button slots
- `Mapped`: comes from a shipped but still unvalidated mapped profile
- `Not shipped`: the app intentionally does not claim or expose this hardware feature as supported yet
- `Hidden`: the current bridge/UI does not surface that feature on this transport
- `Scalar only`: the profile does not ship independent X/Y DPI editing
- `Single slot`: no multi-slot onboard button-profile workflow exists for that device/transport

Button remap keyboard actions support modifier chords on shipped USB and Bluetooth profiles through the shared `modifier byte + HID key` function block.

## Quick Summary

| Device | USB | BT | Support notes |
|---|---|---|---|
| Basilisk V4 HyperSpeed | `Validated` receiver, `Contributor validated` cable (`00EB`) | `Validated` (scoped) | All 12 button and wheel actions are mapped on all three connections. Nine were tested over cable. Use the receiver or cable for polling and lighting effects. Bluetooth lighting is brightness only. |
| Basilisk V3 X HyperSpeed | `Validated` | `Validated` | Bluetooth keeps lighting to static color, hides poll-rate and threshold controls, and remaps the Hypershift / Sniper button as slot `57` on both transports |
| Basilisk V3 | `Mapped` | `No transport` | A contributor confirmed changing and restoring stage 3 DPI over USB. Other controls remain mapped. |
| Basilisk V3 Pro | `Validated` | `Validated` | Ships mapped onboard profile CRUD on USB and Bluetooth; Bluetooth keeps lighting static-only, hides poll-rate and threshold controls, and does not ship clutch/profile-button remap |
| Basilisk V3 35K | `Validated` | `No transport` | Shares the Basilisk V3 USB family configuration with mapped onboard profile CRUD; no Bluetooth transport |
| Basilisk Mobile | `Contributor validated` (cable, receiver) | `Contributor validated` (scoped) | Ten-slot button remap, DPI (independent X/Y, 18K), sleep, battery and charging, logo lighting with seven effects (no wave) and brightness on both connections; USB adds poll rate. Bluetooth brightness is live-only. Onboard profile management is not exposed |
| Basilisk V3 Pro 35K Phantom Green Edition | `Mapped` | `Contributor validated` | USB cable and receiver await hardware validation; USB software lighting and onboard profile management stay hidden. Bluetooth live changes reset on power cycle |
| Orochi V2 | `Not shipped` | `Contributor validated` | Contributor validated Bluetooth DPI stages, battery, and no-RGB behavior; button remap is profile-mapped pending hardware readback validation |
| Naga Pro | `Contributor validated` | `Contributor validated` | Core controls and known-safe side-panel slots ship with captured native defaults; all three side panels have been physically press-validated (12- and 6-button in PR #121, 2-button in the 2026-10-17 capture addendum), and the shipped slot table was cross-checked against the device's own mappable-button inventory |
| Naga V2 Pro | `Contributor validated` | `Contributor validated` | Wired `0x00A7`, 2.4 GHz receiver `0x00A8`, and Bluetooth `0x00A9` share DPI stages, battery, side-panel remapping, and logo + 12-button side-panel lighting; side-panel label order is press-validated, the bottom button is remappable, and the two top DPI buttons stay preserved read-only |
| Naga V2 HyperSpeed | `Contributor validated` (receiver) | `Mapped` | 2.4 GHz receiver `0x00B4` and Bluetooth `0x00B5` (AA battery, no lighting). Receiver checks covered DPI stages, poll rate, sleep, all 12 side-panel remaps, and both top buttons’ stage actions. The front top button also passed a remap and restore check. Side-panel writes need each slot's own transaction ID to apply live. Bluetooth reads were captured; app writes there are mapped |
| Naga V3 Pro | `Contributor validated` | `Contributor validated` | Wired USB `0x00E7`, 2.4 GHz receiver `0x00E8`, and Bluetooth `0x00E9`; ships DPI up to the published `50,000` ceiling with independent X/Y, three lighting zones (scroll wheel, logo, side panel), the full 2/6/12-button plate slot table, and press-validated body buttons including both scroll-wheel buttons. Onboard profile CRUD stays hidden because the device rejects metadata reads, and the wheel's tactile/free-spin/smart-reel mode has no readout, so it is only changeable with the front scroll button's factory action |
| Basilisk (2017) | `Contributor validated` | `No transport` | Contributor validated DPI (scalar, independent X/Y, live 5-stage table), poll-rate reads, and logo/scroll lighting with restore-verified writes; button remap and onboard profiles are not mapped |
| Basilisk X HyperSpeed | `Contributor validated` (receiver) | `Not shipped` | 2.4 GHz receiver `0x0083` (AA battery, no lighting). DPI stages, poll rate, sleep, low-battery threshold and remaps of the thumb and DPI buttons were written, read back and restored. Uses transaction ID `0xFF` |
| Lancehead Tournament Edition | `Contributor validated` | `No transport` | Contributor validated DPI (scalar, independent X/Y, live 5-stage table read without OpenRazer's `0xFF` stage transaction), poll-rate reads, and all four lighting zones; button remap is not mapped |
| Huntsman Mini | `Contributor validated` | `No transport` | Keyboard: contributor validated backlight lighting, brightness, and that poll-rate reads return `status 0x05` (unsupported). No DPI hardware; key remap is not mapped |
| Ornata V2 | `Contributor validated` | `No transport` | Keyboard: backlight brightness and all shipped effects were written and read back. No DPI hardware; key remap is not mapped |
| Tartarus Pro | `Contributor validated` | `No transport` | Keypad: contributor validated backlight lighting and brightness (LED `0x00` and `0x05` alias the same register). Analog actuation and key remap have no public protocol; OpenSnek never switches this device into driver mode |
| Mouse Dock | `Contributor validated` | `No transport` | Accessory: contributor validated single logo-LED static color, brightness, and spectrum/pulse writes over USB. No DPI, buttons, battery, or onboard profiles |
| Mouse Dock Pro | `Contributor validated` | `No transport` | Accessory: contributor validated logo-LED brightness, static color, wave, spectrum, and breathing writes over USB, with working brightness telemetry. Answers only transaction ID `0xFF` and reads brightness at LED `0x0F` instead of the `0x00` write address; per-cell custom-frame mapping is still unmapped |

## Rechargeable mouse batteries

The Basilisk V3 Pro, Basilisk V3 Pro 35K Phantom Green Edition, Basilisk V4 HyperSpeed,
Naga Pro, Naga V2 Pro, and Naga V3 Pro share charging telemetry on their registered transports.
USB reads battery level and charging separately. Bluetooth reads both at startup and on
subsequent battery polls. A recognized HID charging report updates the window and menu bar
between polls. A mouse can report a percentage even when its charging status is unknown.

Both the Bluetooth cable transitions and USB receiver dock transitions were physically
verified on the original Basilisk V3 Pro. The other five models use the shared mapping and
await physical charging checks. The V4 HyperSpeed is covered over Bluetooth, receiver (`00EA`),
and wired USB cable (`00EB`). The Basilisk V3 X HyperSpeed and Orochi V2
use replaceable batteries.

On rechargeable devices, the battery icon cycles from empty to full while charging below 100%.
At 100%, it shows a steady lightning bolt while the device reports external power. Hover over the
battery level to see the estimated time remaining on the current charge. OpenSnek learns
from the time it takes that device to lose at least three percentage points over at least
15 minutes. It saves a smoothed rate locally for each device and transport. Charging, a rise
in level, a disconnect, or a gap of more than ten minutes starts a new observation interval.
Replaceable-battery devices show the reported percentage only.

## Basilisk V4 HyperSpeed USB receiver and cable

`1532:00EA` (receiver) is locally validated for DPI X/Y and stages up to 33K, 125/500/1000 Hz,
battery reads, sleep and brightness, built-in lighting effects (off, static,
spectrum, wave, and random/single/dual breathing — Wave contributor-validated with physical confirmation), and all 12 advertised button/wheel actions.
The brightness read LED is `0A`. Wave writes and readback use `0A`; brightness writes and the six other effects use `00`. Writes verify changed
register state. Original settings were journaled and restored byte-for-byte.

Primary clicks and all three extra controls are editable on receiver `00EA`. Guided receiver press
checks identified Front Side Button (slot 128), Thumb Paddle (57), and Underside
Button (14), using three press/release pairs per control and exact binding restore.
The front side button was previously labeled AI Prompt Master after Razer's default
software assignment; OpenSnek uses its physical position instead. Default restores
the native vendor action. Power-cycle persistence, sleep/wake and unplug/replug
remain untested. Profile CRUD, wheel-mode settings, Reactive, and software lighting remain hidden.

Direct cable PID `1532:00EB` (`basilisk_v4_hyperspeed_wired`) is `Contributor validated`
(Jack Adamson, [evidence](../captures/usb/2026-10-18-basilisk-v4-hyperspeed/README.md)) for
extended `00:C0/40` polling at `125/250/500/1000 Hz`,
sleep timeout, low-battery threshold, underglow brightness and all seven lighting effects
(off, static, spectrum, wave, pulse random/single/dual via LED `0x0A`), and the nine standard
and wheel-tilt button slots. The underside button (`14`), thumb paddle (`57`) and front side
button (`128`) are `Mapped` over cable using the receiver's slots and native Default bindings.
Their cable behavior, independent X/Y editing, high-DPI ceiling writes and persistence
remain untested over cable. Like Bluetooth, a newly
started app needs to observe all five DPI stages before it can safely preserve hidden rows
during edits. See the [USB report](research/BASILISK_V4_HYPERSPEED_USB.md).

## Basilisk V4 HyperSpeed Bluetooth

Bluetooth `068E:00EC`, advertised as `BSK V4 HS`. The local probe evidence is in
[the V4 bring-up report](research/BASILISK_V4_HYPERSPEED_BT.md) and contributor parity evidence is in
[`captures/ble/2026-10-18-basilisk-v4-hyperspeed/parity-followup.md`](../captures/ble/2026-10-18-basilisk-v4-hyperspeed/parity-followup.md).
Receiver and cable support use the separately validated USB profiles above.

- Validated protocol operations: DPI X/Y, stage count and active stage; sleep
  timeout; low-battery threshold (`05 82`/`05 02`, contributor validated by Jack Adamson); underglow brightness; all 12 button/wheel actions, including primary
  clicks, middle, back/forward, tilt, vertical scroll, front side button, thumb paddle, and underside button.
- Shipped DPI edits preserve the raw stage IDs, hidden slots, and opaque trailing
  bytes. Both merge and encoding use the published 33,000-DPI ceiling. A session
  must first observe the five-stage table; starting with fewer stages refuses DPI
  writes because the firmware omits hidden-stage bytes.
- Battery uses the 0–255 vendor scale. Charging uses the shared rechargeable mapping. Lighting exposes
  brightness only because effect writes did not produce changed readback.
- All advertised button slots are editable with native Default restoration. Both
  read targets are validated after changed/default writes in the app hardware gate.
  The three extra controls use position-based labels established by receiver press
  checks. Their physical correlation has not been repeated over Bluetooth.
- Profile CRUD, polling, scroll-mode controls, effects and software lighting are
  unavailable. No physical sleep/wake, power-cycle persistence, or button-press
  validation is claimed by the finite protocol probes.

## Basilisk Mobile Bluetooth

Bluetooth `068E:00D5`; Razer's guide names it `BSK MOBILE`. Contributor-validated probe evidence is in
[captures/ble/2026-11-22-basilisk-mobile/](../captures/ble/2026-11-22-basilisk-mobile/).

- Lighting: one zone, the logo (LED `0x04`), through the V3 Pro zone-state keys. All eight
  effects (off, static, spectrum, wave, reactive, random/single/dual breathing) use the
  Naga V3 Pro effect bodies; each was written, read back exactly, and seen on hardware.
  Wave shows as a fast colour cycle on the single LED and its direction does nothing, so it
  duplicates Spectrum and is not offered.
- Persistence: live lighting writes reset on power cycle. The profile mirrors every colour
  and effect write to onboard target 1, which the firmware loads at boot; static red and
  breathing green were visually confirmed after a power cycle.
- DPI: shared 36-byte read / 38-byte write stage table, independent X/Y. A stage changed to
  1700 x 1800, read back (including the scalar `0B 81 01 00`), and was restored exactly.
  Stage 5 written as 18,000 x 18,000 read back exactly and was restored.
- Sleep timeout: little-endian at `05 84 00 00` / `05 04 00 00`; 300 s read, 600 s written
  and read back, then restored. 600 s survived a power cycle.
- Buttons: slot inventory `08 80 00 00` lists 1-5, 9, 10, 52, 53 and 128; there is no
  scroll-mode toggle slot (Synapse cannot remap that button either). Reads use the V4
  interleaved layout (current lane, factory lane); writes are `[01, slot, 00]` plus a
  seven-byte block and are verified by reading target 1. Factory blocks come from the factory
  lane; slot 128 (AI Prompt Master) is `00 01 00`. Slot identities were confirmed from the
  owner's Synapse remaps; every slot was remapped to right click in the app and press-checked,
  and reversed scroll direction worked. The editor can read and restore the owner's captured
  500-DPI clutch binding on slot 5.
- Brightness: `10 05 01 04` / `10 85 01 04` dims the logo live, but resets at power-on;
  `10 85 00 04` also returned to `ff` and `02`/`03` read `00`, so no stored brightness
  target was found. The existing restore-on-connect behaviour can reapply it.
- Brightness 0 (cable): the logo stays off after brightness is raised again, although the
  firmware reports the effect and brightness unchanged; re-sending the effect relights it.
  Bluetooth was not tested for this. OpenSnek writes a minimum of 1 on both connections
  (barely visible); use the Off effect for a dark logo.
- Battery: byte-scaled vendor battery `05 81 00 01`; OpenSnek and macOS agreed at 77%.
  After a charge it reports `ff` (100%) for a while, as does macOS; both later read 90%. A
  transient `00` after power-on is treated as unknown. Charging `05 85 00 01` reads `00` on battery and
  `01` on the cable.
- Hidden: onboard profile management (one slot, metadata unprobed).
- Power-on: two red flashes appeared on several boots, including one with no preceding write.
  The guide documents blinking red as critically low battery; the cause here is not
  established.
- App path: static colour, pulse (dual), spectrum, DPI stage edits, sleep timeout, button
  remaps and brightness applied through OpenSnek. An app-set effect and a changed DPI stage
  both survived a power cycle.
- A fast off/on can leave the mouse unconnected to the Mac; a slower power cycle reconnected
  normally. The cause is not established.
- USB cable (`1532:00D3`): standard transaction `0x1F` commands for logo LED `0x04` lighting and
  brightness, DPI (shared table with Bluetooth), poll rate, sleep, battery and the same ten
  button slots; evidence in [captures/usb/2026-11-23-basilisk-mobile/](../captures/usb/2026-11-23-basilisk-mobile/).
  Only static colour was tested among the USB effects.
- HyperSpeed receiver (`1532:00D4`): forwards the same transaction `0x1F` commands and shares the
  cable profile. Brightness read, static colour, poll rate (1000 Hz), battery and the ten-slot
  inventory answered; the colour change landed after a short delay. While the mouse sleeps,
  mouse-side requests time out with status `0x04`. Battery read `ff` (100%) after a cable
  charge, a genuine full charge: macOS showed 100% over Bluetooth at the same time.

## Basilisk V3 USB Family Assumptions

For future USB feature work, treat the wired Basilisk V3 (`0x0099`), Basilisk V3 Pro (`0x00AA`/`0x00AB`), and Basilisk V3 35K (`0x00CB`) as one shared Basilisk V3 USB family unless hardware validation proves a device-specific exception.

- USB lighting effect work should start from the assumption that all three share the same `0x0F` zone-effect set and the same three public zones: scroll wheel `0x01`, logo `0x04`, and underglow `0x0A`.
- USB onboard-profile work uses the same mapped core profile API shape documented in [USB_PROFILE_CRUD_SPEC.md](./protocol/USB_PROFILE_CRUD_SPEC.md) across the family; keep device-specific exceptions out of the implementation unless hardware validation proves one.
- The Phantom Green Edition (`0x00D6`/`0x00D7`) reuses the basic USB commands as an unvalidated mapping, but has no logo LED. Its custom-frame layout and onboard profile CRUD remain disabled pending evidence.
- The Basilisk V3 X HyperSpeed is not part of this family assumption; it has its own simpler USB/Bluetooth profile shape.

## Basilisk V3 X HyperSpeed

USB PID `0x00B9`, Bluetooth PID `0x00BA`

| Feature Area | USB | BT | Notes |
|---|---|---|---|
| Overall transport status | `Validated` | `Validated` | Both transports ship today |
| DPI stages + active stage | `Shipped` | `Shipped` | Bluetooth state comes from `readBluetoothState()` plus the passive DPI tracker |
| Independent X/Y DPI | `Scalar only` | `Scalar only` | This profile ships scalar DPI only because `supportsIndependentXYDPI` is false on both transports |
| Poll rate | `Shipped` | `Hidden` | USB uses the shared `getPollRate` / `setPollRate` path; Bluetooth state hard-codes `poll_rate: nil` and `capabilities.poll_rate: false` |
| Sleep timeout | `Shipped` | `Shipped` | USB reads `getIdleTime`; Bluetooth reads `powerTimeoutGet` and exposes the power-management card |
| Low battery threshold | `Shipped` | `Hidden` | USB reads `getLowBatteryThreshold`; Bluetooth never puts a threshold value into `MouseState`, so the UI never renders the threshold card |
| Battery telemetry | `Shipped` | `Shipped` | Bluetooth uses vendor battery reads; the AA-powered BT path intentionally reports `charging = false` |
| Lighting: brightness + static color | `Shipped` | `Shipped` | The profile ships one lighting zone (`0x01`) on both transports |
| Lighting: extra effects | `Shipped` | `Limited` | USB exposes `off`, `static`, `spectrum`, `wave`, `reactive`, `pulseSingle`, `pulseDual`, and `pulseRandom`; Bluetooth is static-only because the BT profile advertises only `.staticColor` |
| Button remap: shipped editable slots | `Shipped` | `Shipped` | USB and BT writable slots are `1-5`, `9`, `10`, `57` (Hypershift / Sniper), and `96`. BT slot `57` writes are contributor press-validated; BT has no button readback on this device |
| Button remap: unsupported slots | `Shipped` | `Shipped` | None. Hypershift / Sniper is editable slot `57` with factory block `0C 01 39` on both transports |
| Scroll controls | `Shipped` | `Hidden` | USB has shared `get/setScrollMode`, `get/setScrollAcceleration`, and `get/setScrollSmartReel`; Bluetooth never populates those state fields and the UI excludes BT scroll controls |
| Onboard hardware profiles | `Single slot` | `Single slot` | Both transports ship with `onboardProfileCount = 1`, so there is no hardware multi-profile surface to expose here |

## Basilisk V3

USB PID `0x0099`, no Bluetooth transport

| Feature Area | USB | BT | Notes |
|---|---|---|---|
| Overall transport status | `Mapped` | `No transport` | The shipped USB profile is derived from OpenRazer plus the 35K layout, not yet locally validated in OpenSnek |
| DPI stages + active stage | `Contributor validated` (stage 3 only) | `No transport` | [KokaneeYYZ](../captures/usb/2026-12-14-razer-basilisk-v3-26k-dpi-optical/README.md) captured USB reports at 1300 DPI and again at the original 1500 DPI with stage 3 active. The profile caps DPI at `26,000`. |
| Independent X/Y DPI | `Mapped` | `No transport` | The mapped V3 USB profile inherits the shared Basilisk V3 USB family independent X/Y DPI configuration |
| Poll rate | `Mapped` | `No transport` | Uses the shared USB poll-rate read/write path through the mapped profile |
| Sleep timeout | `Mapped` | `No transport` | Uses the shared USB idle-time path through the mapped profile |
| Low battery threshold | `Mapped` | `No transport` | Uses the shared USB threshold path through the mapped profile |
| Battery telemetry | `Mapped` | `No transport` | Uses the shared USB battery path through the mapped profile |
| Lighting: brightness + static color | `Mapped` | `No transport` | The mapped profile ships the shared Basilisk V3 USB family zones: `0x01`, `0x04`, and `0x0A` |
| Lighting: extra effects | `Mapped` | `No transport` | The mapped USB profile advertises the shared Basilisk V3 USB family set: `off`, `static`, `spectrum`, and `wave` |
| Button remap: shipped editable slots | `Mapped` | `No transport` | The mapped USB profile exposes writable slots `1-5`, `9`, `10`, `15`, `52`, `53`, and `96` |
| Button remap: unsupported slots | `Hidden` | `No transport` | The mapped profile documents slot `14` and slot `106` as unsupported footnote entries rather than editable controls |
| Scroll controls | `Mapped` | `No transport` | The mapped profile rides the same shared USB scroll-control implementation as the other USB Basilisk profiles |
| Onboard hardware profiles | `Mapped` | `No transport` | The mapped V3 USB profile exposes the shared inventory-backed core profile CRUD surface: list, read, create, rename, update, delete/unassign, activate, and passive profile-cycle refresh |

## Basilisk V3 Pro

USB PIDs `0x00AA` / `0x00AB`, Bluetooth PID `0x00AC`

| Feature Area | USB | BT | Notes |
|---|---|---|---|
| Overall transport status | `Validated` | `Validated` | Both transports ship today |
| DPI stages + active stage | `Shipped` | `Shipped` | USB and BT both ship stage editing; the BT path also feeds passive HID DPI updates into app state |
| Independent X/Y DPI | `Shipped` | `Shipped` | `supportsIndependentXYDPI` is true on both transports |
| Poll rate | `Shipped` | `Hidden` | USB uses the shared `getPollRate` / `setPollRate` path; BT hard-codes `poll_rate: nil` and `capabilities.poll_rate: false` |
| Sleep timeout | `Shipped` | `Shipped` | USB reads idle time; BT reads `powerTimeoutGet` and exposes the same power-management card |
| Low battery threshold | `Shipped` | `Hidden` | USB reads and writes threshold values; BT does not populate `low_battery_threshold_raw`, so the current app never shows the threshold card there |
| Battery telemetry | `Shipped` | `Shipped` | Bluetooth reads battery percentage and cable charging state at startup. Plugging or unplugging the cable updates the charging indicator immediately. |
| Lighting: brightness + static color | `Shipped` | `Shipped` | USB ships three onboard zones; BT ships per-zone brightness and per-zone static color on `0x01`, `0x04`, and `0x0A`. The V3 USB family is modeled with 14 individually addressable Custom Frame cells (1 logo + 1 scroll wheel + 12 underglow/tail cells) via `Class 0x0F Cmd 0x03`, which OpenSnek uses for volatile USB Advanced software lighting while the app/service is running; see [docs/research/BASILISK_V3_PRO_PERLED_UNDERGLOW.md](./research/BASILISK_V3_PRO_PERLED_UNDERGLOW.md). OpenSnek's onboard model remains the shipped three-zone subset. |
| Lighting: extra effects | `Shipped` | `Limited` | USB advertises the shared onboard Basilisk V3 USB family set: `off`, `static`, `spectrum`, and `wave`. V3 Pro USB also exposes Advanced software presets, including the Battery Meter underglow progress bar gated to this profile because it is the shipped device with both the light strip and battery telemetry. BT is static-only because the BT profile advertises only `.staticColor` |
| Button remap: shipped editable slots | `Shipped` | `Shipped` | USB writable slots are `1-5`, `9`, `10`, `15`, `52`, `53`, and `96`; BT writable slots are `1-5`, `9`, `10`, `52`, `53` |
| Button remap: unsupported slots | `Hidden` | `Hidden` | USB slot `14` and profile button `106` are kept out of the editable layout; BT clutch `15` and profile button `106` are also kept out of the editable layout and only appear as unsupported footnotes |
| Scroll controls | `Shipped` | `Hidden` | V3 Pro USB uses profile-scoped `get/setScrollMode`, `get/setScrollAcceleration`, and `get/setScrollSmartReel`; BT never publishes those fields and the UI excludes BT scroll controls |
| Onboard hardware profiles | `Shipped` | `Shipped` | V3 Pro USB and BT expose inventory-backed mapped core profile CRUD: list, read, create, rename, update, delete/unassign, activate, and passive profile-cycle refresh. Profile snapshots include metadata, DPI, mapped button bindings, brightness, USB scroll controls, USB/BT static color where mapped, and leave global settings plus advanced profile surfaces outside the v1 profile snapshot. |

## Basilisk V3 35K

USB PID `0x00CB`, no Bluetooth transport

| Feature Area | USB | BT | Notes |
|---|---|---|---|
| Overall transport status | `Validated` | `No transport` | USB profile is locally validated |
| DPI stages + active stage | `Shipped` | `No transport` | Real-time passive HID updates are shipped on the USB path |
| Independent X/Y DPI | `Shipped` | `No transport` | `supportsIndependentXYDPI` is true |
| Poll rate | `Shipped` | `No transport` | Uses the shared USB poll-rate path |
| Sleep timeout | `Shipped` | `No transport` | Uses the shared USB idle-time path |
| Low battery threshold | `Shipped` | `No transport` | Uses the shared USB threshold path |
| Battery telemetry | `Shipped` | `No transport` | Uses the shared USB battery path |
| Lighting: brightness + static color | `Shipped` | `No transport` | The USB profile ships three zones: `scroll_wheel`, `logo`, and `underglow` |
| Lighting: extra effects | `Shipped` | `No transport` | The 35K USB profile advertises the shared Basilisk V3 USB family set: `off`, `static`, `spectrum`, and `wave` |
| Button remap: shipped editable slots | `Shipped` | `No transport` | Writable slots are `1-5`, `9`, `10`, `15`, `52`, `53`, and `96` |
| Button remap: unsupported slots | `Hidden` | `No transport` | Slot `14` and slot `106` are documented as unsupported footnote entries rather than editable controls |
| Scroll controls | `Shipped` | `No transport` | The 35K USB profile uses the shared `get/setScrollMode`, `get/setScrollAcceleration`, and `get/setScrollSmartReel` implementation |
| Onboard hardware profiles | `Shipped` | `No transport` | The 35K USB profile exposes the shared inventory-backed core profile CRUD surface: list, read, create, rename, update, delete/unassign, activate, and passive profile-cycle refresh |

## Basilisk V3 Pro 35K Phantom Green Edition

USB vendor `0x1532`, wired PID `0x00D6` and receiver PID `0x00D7`, are **mapped, awaiting hardware validation**. The identities and basic control surface come from [OpenRazer's device definitions](https://github.com/openrazer/openrazer/blob/master/daemon/openrazer_daemon/hardware/mouse.py); commands reuse the Basilisk USB backend. No Phantom USB reads, writes, restore, physical behavior, reconnect, or persistence have been verified.

Bluetooth vendor `0x068E` / PID `0x00D8` (advertised as `BSKV3P 35K`) remains contributor validated by [PLus123456](https://github.com/PLus123456); evidence lives in [captures/ble/2026-10-13-basilisk-v3-pro-35k](../captures/ble/2026-10-13-basilisk-v3-pro-35k/README.md). This evidence does not validate USB.

| Feature Area | USB | BT | Notes |
|---|---|---|---|
| Overall transport status | `Mapped` | `Contributor validated` | Both cable and receiver need hardware validation |
| DPI stages + active stage | `Mapped` | `Contributor validated` | Ceiling `35,000`; USB uses the shared stage encoding and passive HID parser. Bluetooth live table and passive reports were exercised |
| Independent X/Y DPI | `Mapped` | `Mapped` | Shared transport-specific pair encodings |
| Poll rate | `Mapped` | `Hidden` | Shared USB poll-rate path |
| Sleep timeout | `Mapped` | `Contributor validated` | Bluetooth `05 84 00 00` read `300 s`; USB uses the shared power path |
| Low battery threshold | `Mapped` | `Hidden` | Shared USB threshold path |
| Battery telemetry | `Mapped` | `Contributor validated` | USB uses the shared battery path; Bluetooth raw `0x7B` = 48% on the 0-255 scale, and Bluetooth charging uses the shared mapping pending a physical check |
| Lighting: brightness + static color | `Mapped` | `Contributor validated` | Scroll wheel `0x01` and underglow `0x0A` only; no physical logo LED |
| Lighting: extra effects | `Mapped` | `Limited` | USB exposes off, static, spectrum, and wave; Bluetooth static only |
| Software lighting frames | `Hidden` | `Hidden` | OpenRazer lists a 1x12 Phantom matrix; cell ordering has not been mapped. Do not reuse the normal Basilisk 14-cell frame |
| Button remap: editable slots | `Mapped` | `Contributor validated` | Family slots `1-5`, `9`, `10`, `15`, `52`, `53`, `96`; Bluetooth keyboard/turbo writes on `4`/`5` were acknowledged and slot `15` default `06 01 05 01 90 01 90` was read from factory banks. USB reuses these defaults, pending readback/press validation |
| Button remap: unsupported slots | `Hidden` | `Hidden` | Slots `14` and `106` remain read-only footnotes |
| Scroll controls | `Mapped` | `Hidden` | Shared USB mode, acceleration, and smart-reel commands |
| Onboard hardware profiles | `Hidden` | `Single slot` | USB metadata/CRUD is unverified. Bluetooth rejects `03 84` metadata reads with status `0x03`; this is not evidence of USB rejection |
| Persistence | `Not tested` | `Limited` | USB persistence is unknown. Bluetooth resets on power cycle; use a local profile with restore-on-connect |

## Orochi V2

Bluetooth PID `0x0095`; 2.4 GHz HyperSpeed dongle path not yet shipped.

| Feature Area | USB | BT | Notes |
|---|---|---|---|
| Overall transport status | `Not shipped` | `Contributor validated` | Bluetooth profile is based on contributor-validated DPI stages, battery, and no-RGB capability behavior |
| DPI stages + active stage | `Not shipped` | `Contributor validated` | Contributor validated Bluetooth stage readback with five stages up to `18,000` DPI |
| Independent X/Y DPI | `Not shipped` | `Scalar only` | The profile ships scalar DPI only because `supportsIndependentXYDPI` is false |
| Poll rate | `Not shipped` | `Hidden` | Bluetooth state hard-codes `poll_rate: nil` and `capabilities.poll_rate: false` |
| Sleep timeout | `Not shipped` | `Mapped` | Rides the shared Bluetooth `powerTimeoutGet` / `powerTimeoutSet` path; Orochi-specific read/write validation is still pending |
| Low battery threshold | `Not shipped` | `Hidden` | Bluetooth does not populate `low_battery_threshold_raw`, so the app never renders the threshold card |
| Battery telemetry | `Not shipped` | `Contributor validated` | Contributor validated Bluetooth battery reads; OpenSnek reports `charging = false` for this AAA-powered profile |
| Lighting: brightness + static color | `Not shipped` | `Hidden` | The profile declares no lighting effects, zones, or LED IDs; Bluetooth state reports `capabilities.lighting = false` |
| Lighting: extra effects | `Not shipped` | `Hidden` | Orochi V2 has no RGB lighting |
| Button remap: shipped editable slots | `Not shipped` | `Mapped` | Profile metadata maps slots `1-5`, `9`, `10`, and `96`, but hardware read/write/readback validation is still pending |
| Button remap: unsupported slots | `Not shipped` | `Hidden` | No extra unsupported Orochi-specific slots are documented yet |
| Scroll controls | `Not shipped` | `Hidden` | Bluetooth never publishes scroll-control state fields and the UI excludes BT scroll controls |
| Onboard hardware profiles | `Not shipped` | `Single slot` | Profile ships with `onboardProfileCount = 1` |

## Naga Pro

USB PIDs `0x008F` (wired) / `0x0090` (2.4 GHz receiver), Bluetooth PID `0x0092`.

Support is based on hardware validation reported by [varunyellina in PR #106](https://github.com/gh123man/OpenSnek/pull/106), with side-panel defaults and physical press validation contributed by [jpagh in PR #121](https://github.com/gh123man/OpenSnek/pull/121); OpenSnek maintainers do not currently possess this device. A later contributor session on a `0x0090` receiver added 2-button-panel press validation, an inventory cross-check, and the underside profile button's factory block, which made slot `14` editable; see the [2026-10-17 addendum](../captures/usb/2026-10-06-naga-pro-side-panel-validation/README.md).

| Feature Area | USB | BT | Notes |
|---|---|---|---|
| Overall transport status | `Contributor validated` | `Contributor validated` | The contributor exercised wired, receiver, and Bluetooth paths on physical hardware |
| DPI stages + active stage | `Contributor validated` | `Contributor validated` | Scalar DPI is capped at `20,000` |
| Battery telemetry | `Mapped` | `Mapped` | Device-wide battery reads run independently of onboard profile reads. Physical charging checks are pending. |
| Independent X/Y DPI | `Scalar only` | `Scalar only` | The Naga Pro profile intentionally does not advertise independent X/Y editing |
| Lighting: brightness + static color | `Contributor validated` | `Contributor validated` | OpenSnek exposes scroll-wheel `0x01` and logo `0x04` zones; advanced effects are not claimed |
| Button remap: shipped editable slots | `Limited` | `Limited` | Body/2-button-panel slots `1-5`, `9`, `10`, `11`, `12`, `14`, `52`, `53`; 12-button panel slots `64-75`; and 6-button panel slots `80-85` are editable with captured native `Default` blocks. Slots `11`/`12` are the DPI buttons and slot `14` the underside profile button. The 2-button panel is press-validated: forward = slot `5` (mouse button 5), rear = slot `4` (mouse button 4) |
| Button remap: preserved slots | None | None | Every mappable slot is editable. The underside profile button (slot `14`) cycles the saved onboard profiles; its unassigned banks hold the factory `07 01 04` block, which `Default` restores, and the slot round-trips remaps |
| Onboard hardware profiles | `Limited` | `Limited` | Five-slot mapped core profile workflows ship, and full button-profile reset now uses captured native side-panel defaults. The 12- and 6-button panels were physically press-validated in [PR #121](https://github.com/gh123man/OpenSnek/pull/121), and the 2-button panel on 2026-10-17 |
| Button inventory cross-check | `Contributor validated` | `No transport` | `02:84` reports 30 mappable slots, exactly matching the shipped `nagaProUSBButtonSlots` table, so the profile has no missing slots |

The remaining device-dependent work is tracked in [issue #56](https://github.com/gh123man/OpenSnek/issues/56).

## Naga V2 Pro

USB PIDs `0x00A7` (wired) / `0x00A8` (2.4 GHz receiver), Bluetooth vendor `0x068E` / PID `0x00A9`. Support is based on hardware validation by [jpagh](https://github.com/jpagh) with all three side panels and the bottom button.

| Feature Area | USB | BT | Notes |
|---|---|---|---|
| Overall transport status | `Contributor validated` | `Contributor validated` | Wired, receiver, and Bluetooth were exercised on physical hardware |
| DPI stages + active stage | `Contributor validated` | `Contributor validated` | Scalar DPI is capped at `30,000`; the live table and scalar write/readback were validated |
| Independent X/Y DPI | `Scalar only` | `Scalar only` | The profile does not advertise independent X/Y editing |
| Poll rate | `Contributor validated` | `Not exposed` | `1,000 Hz` read; a `500 Hz` write/readback with restore was validated over USB. No Bluetooth vendor key is mapped yet |
| Battery + power | `Contributor validated` | `Contributor validated` | USB and Bluetooth battery reads both report `0x45` = 27%, matching Synapse. Bluetooth charging uses the shared mapping pending a physical check |
| Lighting: brightness + effects | `Contributor validated` | `Contributor validated` | Two zones: palm logo `0x04` and the 12-button side panel `0x05`, with whole-device brightness on LED `0x00`. The 6- and 2-button plates have no lighting. Bluetooth exposes static color only |
| Lighting: software presets | `Contributor validated` | `Not exposed` | Custom frames (`0F:03`) render the animated OpenSnek presets to the logo over USB |
| Button remap: shipped editable slots | `Contributor validated` | `Contributor validated` | Body slots `1-5`, `9`, `10`, `14`, `52`, `53` and side-panel slots `64-75` (12-button) and `80-85` (6-button) are editable; writes round-trip on the receiver, wired, and Bluetooth |
| Button remap: preserved slots | `Contributor validated` | `Contributor validated` | Top buttons `0x60` (DPI stage down) and `0x6D` (DPI stage up) answer reads and accept writes but stay read-only until a dedicated DPI-stage binding kind ships |
| Onboard hardware profiles | `Limited` | `Not exposed` | Five-slot mapped core profile workflows ship over USB; the full-reset path covers every writable slot. Bluetooth profile CRUD stays hidden because create/delete writes are not validated yet |
| Scroll controls (wheel mode / acceleration / smart reel) | `Not shipped` | `Not shipped` | `supportsScrollModeControls` is false, so OpenSnek never reads or writes wheel mode, scroll acceleration, or smart reel on this device and hides those controls. The device rejects the scroll-mode pair (`02:94` returns `0x05`), and the mouse has no free-spin wheel, so there is nothing for the app to adjust |
| Side-panel physical labels | `Contributor validated` | `Contributor validated` | Press validation confirmed 12-button labels `1-12` → slots `64-75` and 6-button labels `1-6` → slots `80-85` on the receiver and Bluetooth |
## Naga V2 HyperSpeed

USB receiver PID `0x00B4`, Bluetooth vendor `0x068E` / PID `0x00B5`. Support is based on hardware validation by [Xeeroh](https://github.com/Xeeroh) on the receiver and Bluetooth. The mouse runs on one AA cell and
has no lighting. Evidence: `captures/usb/2026-12-07-naga-v2-hyperspeed/` and
`captures/ble/2026-12-07-naga-v2-hyperspeed/`.

| Feature Area | USB | BT | Notes |
|---|---|---|---|
| Overall transport status | `Contributor validated` (receiver) | `Mapped` | Receiver writes were checked on hardware. Bluetooth was checked with read-only probes and an app smoke test |
| DPI stages + active stage | `Contributor validated` | `Mapped` | Scalar, `30,000` ceiling. The receiver and Bluetooth keep separate stage tables |
| Independent X/Y DPI | `Scalar only` | `Scalar only` | |
| Poll rate | `Contributor validated` | `Not exposed` | `00:05` write, readback and restore |
| Battery + power | `Contributor validated` | `Mapped` | Battery reads `0xFF` = 100% on both. Charging is never reported: USB rejects `07:84` and Bluetooth's status key reads `01` on an AA cell. Idle time write, readback and restore over USB |
| Lighting | `Not exposed` | `Not exposed` | No lighting hardware; the lighting reads return nothing |
| Button remap: side panel | `Contributor validated` | `Mapped` | Labels `1-12` → slots `64-75`, press-validated live. Each slot only applies live when written with its own transaction ID (`0x07, 0x1C, 0x1D, 0x1E, 0x00, 0x01, 0x02, 0x03, 0x08, 0x04, 0x05, 0x06`); `0x1F` writes are stored and take effect only after a power cycle. Keyboard chords and turbo were checked in the app |
| Button remap: top DPI buttons | `Contributor validated` (front), `Mapped` (rear) | `Mapped` | Both factory stage actions were press-checked. Remap and restore were checked on slot `11` (front, `06 01 01` stage up). Slot `12` (rear, `06 01 02` stage down) uses its captured factory block and awaits a remap check |
| Button remap: body and wheel | `Mapped` | `Mapped` | Slots `1-3`, `9`, `10`, `52`, `53` read back the shared Naga defaults; remaps were not press-checked |
| Shared button memory | `Contributor validated` | `Contributor validated` | A side-panel binding written over the receiver reads back on Bluetooth target `0` (`08 84 00 <slot>`); target `1` returns nothing. The Bluetooth editor reads target `0` on connection and keeps cached bindings for unanswered slots |
| Onboard hardware profiles | `Not exposed` | `Not exposed` | |

## Naga V3 Pro

USB PIDs `0x00E7` (wired) and `0x00E8` (2.4 GHz receiver); Bluetooth `068E:00E9`.
Support is based on hardware validation by
[jpagh](https://github.com/jpagh); the profile carries `isLocallyValidated: false` because it has not
been validated on maintainer hardware. The wired follow-up confirmed the same transaction ID,
button inventory/defaults, and three lighting zones, with reversible poll-rate, X/Y DPI,
sleep-timeout, and per-zone brightness writes; see
[the wired capture](../captures/usb/2026-10-18-naga-v3-pro-wired/README.md).
The [Bluetooth capture](../captures/ble/2026-10-18-naga-v3-pro/README.md) records
stage/power/lighting read-write-restore, button remap/Default, eight visually checked effects,
and off/on plus finite idle/wake recovery. The [gap follow-up](../captures/ble/2026-10-18-naga-v3-pro/follow-up/README.md)
adds all 33 slots on both BLE targets, direct six-button label validation, and one isolated power-cycle
check: DPI/sleep timeout/brightness persisted; live static color reverted. Bluetooth poll rate and profile CRUD remain hidden.

| Feature Area | USB | BT | Notes |
|---|---|---|---|
| Overall transport status | `Contributor validated` | `Contributor validated` | USB uses transaction ID `0x1F`; BLE `00E9` uses the vendor GATT service and eight-byte notify headers |
| DPI stages + active stage | `Contributor validated` | `Contributor validated` | Five stages, preserving stage IDs and active token. The latest wired/BLE baseline includes a 50,000-DPI fifth stage; BLE hardware multi/single-stage stability sequence passed with baseline restored |
| Independent X/Y DPI | `Contributor validated` | `Contributor validated` | USB `800x1600` and BLE `1700x1800` changed writes read back and restore; both profile paths enable independent X/Y |
| DPI ceiling | `Contributor validated` | `Contributor validated` | Published Focus Pro 50K ceiling `50,000`; BLE merge/write paths use the profile ceiling rather than a hard-coded 30,000 clamp |
| Poll rate | `Contributor validated` | `Not shipped` | USB 1000 → 500 → 1000 Hz read/write/restore. No Bluetooth poll-rate command is claimed |
| Battery + power | `Contributor validated` | `Contributor validated` | USB level/charging and sleep-timeout writes; BLE byte-scaled vendor battery and sleep timeout. Bluetooth charging uses the shared mapping pending a physical check |
| Lighting: brightness + effects | `Contributor validated` | `Contributor validated` | Scroll wheel `01`, logo `04`, side panel `05`; per-zone brightness and static writes restored. All eight effects visually checked over BLE. The 6-/2-button plates have no lighting |
| Button remap: shipped editable slots | `Contributor validated` | `Contributor validated` | Shared 33-slot layout. USB every slot same-value write/readback; BLE all 33 shipped slots changed-write/readback/restore on both live and persistent targets, with all 66 originals verified afterward; UI rear-scroll key/Default physically checked |
| Button remap: physical labels | `Contributor validated` | `Contributor validated` | Shared physical front/rear labels and IDs: index `11/12`, scroll `106/128`, underside profile `14`, pinky `57`; six-button printed labels `1...6` directly press-validated over BLE as slots `80...85` |
| Button inventory cross-check | `Contributor validated` | `Inherited layout` | USB `02:84` reports 33 slots. No independent BLE inventory sweep is claimed |
| Scroll wheel mode button | `Contributor validated` | `Profile mapped` | Front scroll button `106` factory block `12 01 01` cycles wheel mode; rear `128` factory block `00 01 00` does nothing. Both defaults read over BLE; rear changed remap/Default physically checked over BLE; front cycle restore physically checked over USB |
| Scroll controls (wheel mode / acceleration / smart reel) | `Not shipped` | `Not shipped` | No identified setting readout/control; USB scroll-mode query rejects with status `05`. Use the front button's factory action or Synapse |
| Onboard hardware profiles | `Hidden` | `Hidden` | USB metadata reads reject; BLE profile CRUD not validated. Stored-bank USB findings are not claims about BLE profile support |

Plate note: the owner has all three plates. Press validation on the 2-button plate confirmed the same
reversed mapping the Naga Pro family uses — the forward button is slot `5` and the rear button is slot
`4` — and the same test on a Naga Pro (`0x0090`) receiver produced the identical result, so the family
agrees. The plate has no printed labels, so the app uses "Panel Button (front/rear)" names following physical
position. The 6-button plate's printed labels `1...6` were directly press-validated on this V3 Pro
(output `123456` in label order), confirming slots `80...85` and the same physical wrapping as the
Naga V2 Pro. **Neither the 6- nor the 2-button
plate has any lighting**, so LED `0x05` only lights the 12-button plate. The firmware does not report
which plate is fitted.

Bring-up note: prefer `OpenSnekProbe usb-button-inventory` over a hand-built slot table when adding a
new device. The inventory is what caught slot `128` here.

## Basilisk (2017)

Support for this device and the Lancehead Tournament Edition below is based on hardware validation reported by [johnhenry in PR #114](https://github.com/gh123man/OpenSnek/pull/114).

USB PID `0x0064`, no Bluetooth transport. This is the original 2017 Basilisk; it is not part of the Basilisk V3 USB family assumptions. Ships transaction ID `0x1F` (contributor validated; hardware also answers OpenRazer's `0x3F`).

| Feature Area | USB | BT | Notes |
|---|---|---|---|
| Overall transport status | `Contributor validated` | `No transport` | OpenRazer-derived profile with contributor hardware validation of DPI, poll-rate reads, and lighting (write + readback + restore) |
| DPI stages + active stage | `Contributor validated` | `No transport` | Clamped to `16,000`. Contributor hardware returned a live 5-stage table (`04:86`) with active-stage tracking even though OpenRazer never exposed stages for this device |
| Independent X/Y DPI | `Contributor validated` | `No transport` | Distinct X/Y writes read back exactly on contributor hardware |
| Poll rate | `Contributor validated` | `No transport` | Poll-rate reads validated (500 Hz observed); writes ride the shared USB path |
| Sleep timeout | `Not shipped` | `No transport` | Wired mouse; `supportsPowerManagementControls` is false |
| Low battery threshold | `Not shipped` | `No transport` | Wired mouse; no battery |
| Battery telemetry | `Not shipped` | `No transport` | Wired mouse; no battery |
| Lighting: brightness + static color | `Contributor validated` | `No transport` | Two zones: scroll wheel `0x01` and logo `0x04`; brightness and static color validated with write + readback + restore |
| Lighting: extra effects | `Contributor validated` | `No transport` | `off`, `static`, `spectrum`, `reactive`, and the pulse set validated on contributor hardware; OpenRazer does not expose wave on this device |
| Button remap: shipped editable slots | `Not shipped` | `No transport` | `supportsButtonRemapControls` is false; no capture-backed function-block layout exists yet |
| Button remap: unsupported slots | `Hidden` | `No transport` | The standard mouse slots are visible read-only in the profile metadata |
| Scroll controls | `Not shipped` | `No transport` | `supportsScrollModeControls` is false |
| Onboard hardware profiles | `Single slot` | `No transport` | Profile ships with `onboardProfileCount = 1` |

## Basilisk X HyperSpeed

USB receiver PID `0x0083`. Support is based on hardware validation by [hubertciebiada](https://github.com/hubertciebiada). The mouse runs on one AA cell and has no lighting. Its Bluetooth mode is not registered. Evidence: `captures/usb/2026-12-29-basilisk-x-hyperspeed/`.

| Feature Area | USB | BT | Notes |
|---|---|---|---|
| Overall transport status | `Contributor validated` (receiver) | `Not shipped` | Transaction ID `0xFF` |
| DPI stages + active stage | `Contributor validated` | `Not shipped` | Scalar, `16,000` ceiling; stage write, readback and restore |
| Independent X/Y DPI | `Scalar only` | `Not shipped` | |
| Poll rate | `Contributor validated` | `Not shipped` | `00:05` write, readback and restore |
| Battery + power | `Contributor validated` | `Not shipped` | Battery level reads; idle time and low-battery threshold write, readback and restore. AA cell, so charging is never reported |
| Lighting | `Not shipped` | `Not shipped` | No lighting hardware; state reads skip the lighting commands |
| Button remap | `Contributor validated` | `Not shipped` | Slots `1-5`, `9`, `10`, `96` match the firmware inventory. Slots `4`, `5` and `96` passed remap and restore checks; the others passed same-value writes |
| Onboard hardware profiles | `Single slot` | `Not shipped` | |

## Lancehead Tournament Edition

USB PID `0x0060` (wired), no Bluetooth transport. Ships transaction ID `0x1F` (contributor validated; hardware also answers OpenRazer's `0x3F`).

| Feature Area | USB | BT | Notes |
|---|---|---|---|
| Overall transport status | `Contributor validated` | `No transport` | OpenRazer-derived profile with contributor hardware validation of DPI, poll-rate reads, and all four lighting zones (write + readback + restore) |
| DPI stages + active stage | `Contributor validated` | `No transport` | Clamped to `16,000`. Contributor hardware returned a live 5-stage table under transaction `0x1F`; OpenRazer's `0xFF` stage-transaction quirk was not needed |
| Independent X/Y DPI | `Contributor validated` | `No transport` | Distinct X/Y writes read back exactly on contributor hardware |
| Poll rate | `Contributor validated` | `No transport` | Poll-rate reads validated (500 Hz observed); writes ride the shared USB path |
| Sleep timeout | `Not shipped` | `No transport` | Wired mouse; `supportsPowerManagementControls` is false |
| Low battery threshold | `Not shipped` | `No transport` | Wired mouse; no battery |
| Battery telemetry | `Not shipped` | `No transport` | Wired mouse; no battery |
| Lighting: brightness + static color | `Contributor validated` | `No transport` | Four zones: scroll wheel `0x01`, logo `0x04`, left side `0x11`, right side `0x10`; per-zone brightness and static color validated with write + readback + restore |
| Lighting: extra effects | `Contributor validated` | `No transport` | `off`, `static`, `spectrum`, `wave`, `reactive`, and the pulse set validated on contributor hardware |
| Button remap: shipped editable slots | `Not shipped` | `No transport` | `supportsButtonRemapControls` is false; no capture-backed function-block layout exists yet |
| Button remap: unsupported slots | `Hidden` | `No transport` | The standard mouse slots are visible read-only in the profile metadata |
| Scroll controls | `Not shipped` | `No transport` | `supportsScrollModeControls` is false |
| Onboard hardware profiles | `Single slot` | `No transport` | Profile ships with `onboardProfileCount = 1`; OpenRazer exposes VARSTORE DPI stages but OpenSnek has not mapped a profile CRUD surface for this device |

### Saved-settings reconnect validation

Automatic restore omits sleep timeout and battery-threshold writes for both wired profiles, including snapshots saved with mouse-editor defaults. Unit coverage checks initial restore, disconnect without further writes, and reconnect restoring DPI, poll rate, and lighting while preserving the live active DPI stage.

Maintainer hardware validation remains pending: select a saved local profile with restore-on-connect enabled, change the mouse's active DPI stage, unplug it, and reconnect. Confirm lighting and the saved DPI table return, the live active stage remains selected, and the event log contains no power-setting writes or restore failures.

## Huntsman Mini

Support for this keyboard and the Tartarus Pro below is based on hardware validation reported by [johnhenry in PR #115](https://github.com/gh123man/OpenSnek/pull/115).

USB PID `0x0257`, no Bluetooth transport. Keyboard (`formFactor = .keyboard`); the first non-mouse device profile in OpenSnek. Ships transaction ID `0x1F` (contributor validated; OpenRazer uses `0x3F`). The JP variant (`0x0269`) and the Analog variant (`0x0282`) are not registered.

| Feature Area | USB | BT | Notes |
|---|---|---|---|
| Overall transport status | `Contributor validated` | `No transport` | Lighting-only profile; contributor hardware validated serial/effects/brightness over the 90-byte feature-report interface |
| DPI stages + active stage | `Not shipped` | `No transport` | The keyboard has no DPI hardware; `supportsDPIControls` is false and USB state reads skip DPI commands, using serial/firmware reads for reachability |
| Independent X/Y DPI | `Not shipped` | `No transport` | No DPI hardware |
| Poll rate | `Not shipped` | `No transport` | Contributor hardware returns `status 0x05` (unsupported) for poll-rate reads, confirming `supportsPollRateControls = false` |
| Sleep timeout | `Not shipped` | `No transport` | Wired keyboard; no power management |
| Low battery threshold | `Not shipped` | `No transport` | Wired keyboard; no battery |
| Battery telemetry | `Not shipped` | `No transport` | Wired keyboard; no battery |
| Lighting: brightness + static color | `Contributor validated` | `No transport` | One zone: backlight LED `0x05`; brightness and static color validated with write + readback + restore |
| Lighting: extra effects | `Contributor validated` | `No transport` | `off`, `static`, `spectrum`, `wave`, `reactive`, and the pulse set validated on contributor hardware; OpenRazer's starlight and per-key custom-frame effects (5x15 matrix) are not shipped |
| Button remap: shipped editable slots | `Not shipped` | `No transport` | Key remap is not mapped; the profile ships an empty button layout |
| Button remap: unsupported slots | `Hidden` | `No transport` | No slots are documented |
| Scroll controls | `Not shipped` | `No transport` | Not applicable to a keyboard |
| Onboard hardware profiles | `Single slot` | `No transport` | Profile ships with `onboardProfileCount = 1`; USB state reads skip the mouse onboard-profile commands for non-mouse form factors |

## Ornata V2

USB PID `0x025D`, no Bluetooth transport. Keyboard (`formFactor = .keyboard`). Support is based on hardware validation by [hubertciebiada](https://github.com/hubertciebiada). Evidence: `captures/usb/2026-12-29-ornata-v2/`.

| Feature Area | USB | BT | Notes |
|---|---|---|---|
| Overall transport status | `Contributor validated` | `No transport` | Lighting-only profile, transaction ID `0x1F` |
| Lighting: brightness | `Contributor validated` | `No transport` | One zone: backlight LED `0x05`; write, readback and restore |
| Lighting: effects | `Contributor validated` | `No transport` | `off`, `static`, `spectrum`, `wave`, `reactive` and the pulse set, each confirmed with an effect-state read. Starlight and per-key frames are not shipped |
| DPI, poll rate, power | `Not shipped` | `No transport` | Wired keyboard with no DPI hardware |
| Key remap | `Not shipped` | `No transport` | Not mapped; the profile ships an empty button layout |

## Tartarus Pro

USB PID `0x0244`, no Bluetooth transport. Keypad (`formFactor = .keypad`). Uses USB transaction ID `0x1F`; contributor hardware validated breathing/pulse effects under `0x1F` too, so OpenRazer's `0x3F` breath quirk needs no per-effect override.

| Feature Area | USB | BT | Notes |
|---|---|---|---|
| Overall transport status | `Contributor validated` | `No transport` | Lighting-only profile; contributor hardware validated serial/effects/brightness over the 90-byte feature-report interface |
| DPI stages + active stage | `Not shipped` | `No transport` | No DPI hardware; `supportsDPIControls` is false and USB state reads skip DPI commands, using serial/firmware reads for reachability |
| Independent X/Y DPI | `Not shipped` | `No transport` | No DPI hardware |
| Poll rate | `Not shipped` | `No transport` | Contributor hardware returns `status 0x05` (unsupported) for poll-rate reads; OpenRazer does not register poll-rate controls either |
| Sleep timeout | `Not shipped` | `No transport` | Wired keypad; no power management |
| Low battery threshold | `Not shipped` | `No transport` | Wired keypad; no battery |
| Battery telemetry | `Not shipped` | `No transport` | Wired keypad; no battery |
| Lighting: brightness + static color | `Contributor validated` | `No transport` | Effects target backlight LED `0x05`; brightness keeps OpenRazer's LED `0x00` addressing via `usbBrightnessLEDIDs`. Contributor hardware showed LED `0x00` and `0x05` alias the same brightness register (writes to either update both readbacks) |
| Lighting: extra effects | `Contributor validated` | `No transport` | `off`, `static`, `spectrum`, `wave`, `reactive`, and the pulse set validated on contributor hardware; starlight and per-key custom frames are not shipped |
| Button remap: shipped editable slots | `Not shipped` | `No transport` | Key remap and analog actuation have no public protocol (OpenRazer exposes neither); the profile ships an empty button layout |
| Button remap: unsupported slots | `Hidden` | `No transport` | No slots are documented |
| Scroll controls | `Not shipped` | `No transport` | Not applicable to a keypad |
| Onboard hardware profiles | `Single slot` | `No transport` | Profile ships with `onboardProfileCount = 1`. OpenRazer deliberately never switches the Tartarus Pro into driver mode (`DRIVER_MODE = False`) because its analog input handling misbehaves; OpenSnek likewise only reads device mode and must not write mode `0x03` to this device |

### Lighting-only connection and restore validation

Initial reads and reconnect recovery require lighting brightness but do not require unsupported DPI or poll-rate telemetry. Saved-settings restore and USB backend applies filter DPI, poll-rate, power-management, and remapping fields according to the device profile, preserving lighting even when a saved snapshot contains mouse-editor defaults.

Unit coverage checks initial connection, no restore writes while disconnected, lighting restore after reconnect, and continued rejection of missing brightness telemetry. Maintainer hardware validation remains pending: select a saved lighting profile with restore-on-connect enabled, unplug and reconnect each device, and confirm the backlight returns without a disconnected status or unsupported mouse-command failures. On the Tartarus Pro, also verify ordinary analog/key input remains functional.

## Razer Mouse Dock

USB PID `0x007E`, no Bluetooth transport. Lighting-only accessory (`formFactor = .accessory`) with a single logo LED (`0x00`) driven by the extended-matrix effect family (`0x0F:0x02`) and brightness (`0x0F:0x04`). Ships transaction ID `0x1F` (contributor validated; OpenRazer sets `0x3F` for this device).

| Feature Area | USB | BT | Notes |
|---|---|---|---|
| Overall transport status | `Contributor validated` | `No transport` | Lighting-only profile; contributor hardware validated static color and brightness with visual confirmation, and spectrum/off/pulse writes ACK with `status 0x02` over the 90-byte feature-report interface. OpenSnek keeps the dock connected despite its unreadable effect/brightness state |
| DPI stages + active stage | `Not shipped` | `No transport` | No DPI hardware; `supportsDPIControls` is false |
| Independent X/Y DPI | `Not shipped` | `No transport` | No DPI hardware |
| Poll rate | `Not shipped` | `No transport` | Not a mouse; `supportsPollRateControls` is false |
| Sleep timeout | `Not shipped` | `No transport` | Charging accessory; no power management |
| Low battery threshold | `Not shipped` | `No transport` | The dock reports no battery; `usb-battery-read` returns unavailable |
| Battery telemetry | `Not shipped` | `No transport` | The docked mouse keeps reporting its own battery through its own transport |
| Lighting: brightness + static color | `Contributor validated` | `No transport` | One zone: logo LED `0x00`; brightness and static color validated with write and visual confirmation |
| Lighting: extra effects | `Contributor validated` | `No transport` | `off`, `static`, `spectrum`, and the pulse set ACK on contributor hardware; OpenRazer lists no wave or reactive effects for this dock, so they are not exposed |
| Lighting: Battery Meter preset | `Contributor validated` | `No transport` | Software lighting preset that mirrors a connected mouse's battery: configurable low/medium thresholds, low/medium/high palette colors, and a selectable battery source device (defaults to the first connected device that reports battery telemetry; an explicitly selected source is always honored and reads as unavailable while that device is not connected or not responding). The low color flashes below its threshold |
| Lighting: software presets | `Contributor validated` | `No transport` | The animated OpenSnek software presets (flame, scrolling rainbow, comet chase, night rider, aurora, jellybeans) render to the single logo cell via custom frames |
| Button remap: shipped editable slots | `Not shipped` | `No transport` | The dock has no buttons; the profile ships an empty button layout |
| Button remap: unsupported slots | `Hidden` | `No transport` | No slots are documented |
| Scroll controls | `Not shipped` | `No transport` | Not applicable to a dock |
| Onboard hardware profiles | `Single slot` | `No transport` | Profile ships with `onboardProfileCount = 1` |

Readback note: the dock does not answer the effect-state (`0x0F:0x82`) or brightness (`0x0F:0x84`) reads, so OpenSnek reports effect state and brightness as unavailable after reconnect. Writes are still accepted and take effect immediately.

## Razer Mouse Dock Pro

USB PID `0x00A4`, no Bluetooth transport. Lighting-only accessory (`formFactor = .accessory`) with
a single logo LED (`0x00`) driven by the extended-matrix effect family (`0x0F:0x02`) and brightness
(`0x0F:0x04`). Support is based on hardware validation by [jpagh](https://github.com/jpagh) and has
not been validated on maintainer hardware.

This dock is **not** interchangeable with the original Mouse Dock: it answers only transaction ID
`0xFF` (OpenRazer sets the same value), and every request sent with `0x1F` or `0x3F` returns status
`0x04`. The shipped profile pins `usbTransactionID: 0xFF`.

| Feature Area | USB | BT | Notes |
|---|---|---|---|
| Overall transport status | `Contributor validated` | `No transport` | Lighting-only profile; contributor hardware validated with visual confirmation of static color, wave, and breathing, and ACK-verified spectrum and pulse effects |
| DPI stages + active stage | `Not shipped` | `No transport` | No DPI hardware; `supportsDPIControls` is false |
| Independent X/Y DPI | `Not shipped` | `No transport` | No DPI hardware |
| Poll rate | `Not shipped` | `No transport` | Not a mouse; `supportsPollRateControls` is false |
| Sleep timeout | `Not shipped` | `No transport` | Charging accessory; no power management |
| Low battery threshold | `Not shipped` | `No transport` | The dock reports no battery |
| Battery telemetry | `Not shipped` | `No transport` | A docked mouse keeps reporting its own battery through its own transport |
| Lighting: brightness + static color | `Contributor validated` | `No transport` | One zone: logo LED `0x00`. Brightness writes and reads were both validated with restore; reads use LED `0x0F` while writes use `0x00`, so the profile splits the write and read addresses |
| Lighting: extra effects | `Contributor validated` | `No transport` | `off`, `static`, `spectrum`, `wave`, and the pulse set ship. Wave is supported here (unlike the original Mouse Dock) with both directions, and breathing was visually confirmed. `reactive` is not in OpenRazer's method list for this device and is not exposed |
| Lighting: software presets | `Not shipped` | `No transport` | OpenRazer declares a `1x8` matrix and the dock ACKs 1-, 4-, and 8-cell row writes, but per-cell rendering is not mapped yet, so no frame layout ships. As a result this dock has **no Battery Meter preset and no animated software presets**, unlike the original Mouse Dock, which is a visible difference the owner called out |
| Button remap: shipped editable slots | `Not shipped` | `No transport` | The dock has no buttons; the profile ships an empty button layout |
| Scroll controls | `Not shipped` | `No transport` | Not applicable to a dock |
| Onboard hardware profiles | `Single slot` | `No transport` | Profile ships with `onboardProfileCount = 1` |

Service note: if the dock opens cleanly but every write fails with `kIOReturnTimeout`
(`0xE00002D6`) across all report IDs and both feature and output report types, treat it as a stale
HID session and replug the dock before changing protocol logic. Removing Razer Synapse alone did not
clear that state during this pass; the replug did.

Addressing note: `0F:84` reads at LED `0x00` always answer `00`, which looks like a dark dock even at
full brightness. The stored value is readable at LED `0x0F`, and `0F:82` echoes LED `0x0F` no matter
which LED was requested, so associate effect responses with the requested LED rather than that echo.

## References

- [Protocol Index](./protocol/PROTOCOL.md)
- [USB/BLE Parity](./protocol/PARITY.md)
- [Build, Probe, and Validation Notes](../OpenSnek/README.md)
