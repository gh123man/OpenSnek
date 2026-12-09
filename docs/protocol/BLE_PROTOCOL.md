# Razer BLE Vendor Protocol Specification

## 1. Scope

This document is the reference for the BLE protocol currently implemented by the Swift codebase:

- `OpenSnek/Sources/OpenSnekProtocols/BLEVendorProtocol.swift`
- `OpenSnek/Sources/OpenSnek/Bridge/BTVendorClient.swift`
- `OpenSnek/Sources/OpenSnek/Bridge/BridgeClient.swift`
- `OpenSnek/Sources/OpenSnekProbe/main.swift`
- `OpenSnek/Tests/OpenSnekTests/BLEVendorProtocolTests.swift`

Source-of-truth rule:
- Swift is authoritative.
- Python tooling under `tools/python/` may contain older mappings or compatibility experiments; do not treat it as canonical when this document disagrees.

Supported device baseline:
- Basilisk V4 HyperSpeed Bluetooth (`VID=0x068E`, `PID=0x00EC`; scoped DPI/power/brightness/button support, see bring-up notes)
- Basilisk V3 X HyperSpeed Bluetooth (`VID=0x068E`, `PID=0x00BA`)
- Basilisk V3 Pro Bluetooth (`VID=0x068E`, `PID=0x00AC`)
- Basilisk V3 Pro 35K Phantom Green Edition Bluetooth (`VID=0x068E`, `PID=0x00D8`, contributor validated)
- Naga V3 Pro Bluetooth (`VID=0x068E`, `PID=0x00E9`, contributor validated)

Document goal:
- A new reader should be able to build a client that implements the current OpenSnek Bluetooth feature set from scratch:
  - DPI stage read/write
  - lighting brightness read/write
  - lighting color read/write
  - limited lighting mode selection (`spectrum` fallback)
  - battery read
  - sleep-timeout read/write
  - button remap write

Out of scope:
- Full catalog of all possible vendor keys on all Razer devices
- Basilisk V3 X Hypershift / Sniper read-back over BLE (writes to slot `0x39` are press-validated)
- Media/macro/system button action taxonomy beyond the payloads listed here

Hardware validation uses an opt-in, immutable CoreBluetooth peripheral UUID on its transport
client. Every exchange, including reconnect and journal recovery, is restricted to that UUID;
an absent target fails without selecting a same-name peripheral. Normal app name-based routing
is unchanged. See [hardware validation](../development/VALIDATION.md#safe-hardware-validation).

## 2. GATT Endpoints

During pairing, Bluetooth Settings can expose the vendor service before macOS publishes
the mouse HID interface. For the Basilisk V3 Pro, OpenSnek waits for a Generic Desktop
Mouse in IORegistry whose `PhysicalDeviceUniqueID` matches the CoreBluetooth peripheral
UUID. This check also applies to unnamed fallback candidates. It reads registry properties
without opening the HID interface. Vendor discovery requests only the service and the two
characteristics listed below.

In a local forget-and-re-pair check on macOS 26.5.2, both the installed
1.4.1-rc.2 and the updated build recovered. With the updated app and background
service running, Bluetooth Settings cancelled its own connection 54 ms after pairing.
The mouse remained registered with HID, and OpenSnek resumed vendor reads.
The immediate disconnect reported on macOS 26.6.1 remains unconfirmed locally.
See [issue #147](https://github.com/gh123man/OpenSnek/issues/147).

| Item | UUID | Access | Notes |
|---|---|---|---|
| Vendor service | `52401523-F97C-7F90-0E7F-6C6F4E36DB1C` | Service | Required |
| Vendor write characteristic | `52401524-F97C-7F90-0E7F-6C6F4E36DB1C` | Write Request | OpenSnek uses ATT Write Request / `.withResponse` |
| Vendor notify characteristic | `52401525-F97C-7F90-0E7F-6C6F4E36DB1C` | Notify | Responses and payload frames arrive here |
| Notify CCCD | `0x2902` | Write `0x0100` | Enable before any command exchange |

Observed Windows handles in captures:
- service area: `0x003B`
- write characteristic: `0x003D`
- notify characteristic: `0x003F`
- CCCD: `0x0040`

The UUIDs matter; the numeric handles are capture-specific.

## 3. Exchange Model

### 3.1 One Exchange at a Time

The protocol is request/notify based, but OpenSnek treats it as strictly serialized:

- enable notifications first
- send one logical exchange at a time
- wait for its notify header and any payload frames
- start response-idle completion only after receiving a notification; an ATT write
  acknowledgement alone must not return an empty successful exchange
- only then start the next exchange

Do not pipeline requests on a single connection. The only correlation token is the one-byte request ID, and out-of-order notify interleaving is easy to create if you overlap commands.

### Manual probe isolation

The app/service and an independent probe can receive each other's vendor notifications, so
per-client serialization alone is not sufficient for an isolated capture. `OpenSnekProbe` now
acquires a per-user BLE probe lease and checks that bundled OpenSnek app/service processes are
stopped before each vendor exchange. Another probe or running app causes a clear error and
nonzero exit status before commands are sent. Offline `support-catalog` does not acquire the
lease or open Bluetooth. The lease is advisory, conservatively covers all BLE probes for this
user, and is released by the kernel on process exit; it does not change normal app reconnect
logic or coordinate arbitrary third-party clients. See
[the safe hardware workflow](../development/VALIDATION.md#safe-hardware-validation).

### 3.2 Request ID

- Byte 0 of every request is a caller-chosen request ID (`req`).
- The response notify header echoes that same ID.
- OpenSnek and OpenSnekProbe start at `0x30` and increment modulo `0x100`.
- The exact starting value is not important; uniqueness across in-flight requests is.

### 3.3 Write Type

Current Swift behavior:
- all vendor writes use ATT Write Request (`withResponse`)

Capture-backed behavior:
- the implemented write flows in this repo also succeed as Write Request

If you are implementing a compatible client, use write-with-response unless you have a reason not to.

### 3.4 End of Exchange

OpenSnek considers an exchange complete after:
- all queued writes have been acknowledged at the ATT layer,
- at least one response notification has arrived (except connection-only warmup), and
- no more notify frames arrive for a short idle window

That idle window is a client policy, not an on-wire field. Your client can instead finish as soon as it has:
- the first matching notify header with `req`, and
- enough payload bytes to satisfy `payload_length`

## 4. Frame Formats

### 4.1 Request Header

All commands start with an 8-byte header:

```text
byte 0  req_id
byte 1  payload_length (0x00 for reads)
byte 2  reserved (0x00)
byte 3  reserved (0x00)
byte 4  key byte 0
byte 5  key byte 1
byte 6  key byte 2
byte 7  key byte 3
```

Read header:

```text
[req, 00, 00, 00, key0, key1, key2, key3]
```

Write header:

```text
[req, payload_len, 00, 00, key0, key1, key2, key3]
```

### 4.2 Notify Header

Observed notify-header variants:

- 20-byte header on the Basilisk V3 X HyperSpeed Bluetooth path
- 8-byte header on the Basilisk V3 Pro Bluetooth path

Shared parsed fields:

```text
byte 0   req_id echo
byte 1   payload_length
byte 2   reserved
byte 3   reserved
byte 4   reserved
byte 5   reserved
byte 6   reserved
byte 7   status
byte 8   reserved/session (20-byte variant only)
...
byte 19  reserved/session (20-byte variant only)
```

Current status values:

| Status | Meaning |
|---:|---|
| `0x02` | success |
| `0x03` | error |
| `0x05` | parameter error / unsupported parameter |

### 4.3 Payload Frames

After a successful notify header:

- payload bytes usually arrive in one or more additional notify frames
- concatenate those continuation frames in arrival order
- truncate the concatenated stream to `payload_length`

OpenSnek parser details:
- it searches for the first notify header (currently `>= 8` bytes) whose `req` matches and whose status is in `{0x02, 0x03, 0x05}`
- if status is not `0x02`, the operation is treated as failed
- if there are continuation frames, payload comes from those frames
- if there are no continuation frames but `payload_length > 0`, the parser falls back to bytes `8...` of the notify header itself

That last fallback exists in Swift for robustness. The implemented keys in this repo are still capture-backed as header-plus-continuation transactions.

V3 Pro Bluetooth framing note:
- observed read responses use the same request header and key catalog as the V3 X Bluetooth path
- notify headers shrink to 8 bytes (`req len 00 00 00 00 00 status`)
- continuation frames may end with a short final fragment instead of always being 20 bytes

## 5. Key Catalog

The primary table lists keys currently used by the Swift app/probe and
therefore covered by this spec as product behavior.

| Feature | Read key | Write key | Write payload length | Payload type |
|---|---|---|---:|---|
| DPI stage table | `0B 84 01 00` | `0B 04 01 00` | `0x26` | 38-byte live/projection table with stage IDs |
| Lighting zone catalog | `10 80 00 01` | none | none | LED ID list |
| Lighting brightness (legacy/global) | `10 85 01 01` | `10 05 01 00` | `0x01` | `u8` |
| Lighting brightness (V3 Pro zone) | `10 85 01 <led>` | `10 05 01 <led>` | `0x01` | `u8` |
| Lighting frame color (legacy) | `10 84 00 00` | `10 04 00 00` | `0x08` | 8-byte frame |
| Lighting zone static state (V3 Pro) | `10 83 00 <led>` | `10 03 00 <led>` | `0x0A` | 10-byte zone state |
| Lighting mode selector (legacy) | none | `10 03 00 00` | `0x04` | `u32 LE` |
| Sleep timeout | `05 84 00 00` | `05 04 00 00` | `0x02` | `u16 LE` |
| Battery raw | `05 81 00 01` | none | none | `u8` |
| Battery status | `05 80 00 01` | none | none | `u8` |
| Button bind | none | `08 04 01 <slot>` | `0x0A` | 10-byte action |

Not source-of-truth in Swift:
- older Python tooling also contains additional candidate keys such as `05 82 00 00`, `05 02 00 00`, `01 82 00 00`, and `01 83 00 00`
- Basilisk V3 Pro Bluetooth Windows Synapse captures now show research-only profile/projection traffic on `01 86 00 00`, `01 82 00 00`, `01 8C <target> 00`, `03 04 <target> 00`, `03 05 <target> 00`, `03 06 <target> 00`, `03 80 00 00`, `03 84 <target> 00`, `08 05 <target> 00`, `08 06 01 00`, and `08 07 <target> 00`; live macOS probing additionally validated `03 82 00 00` as the current active target read and `03 02 00 00` plus a one-byte target payload as the active target selector; see [BLE Profile CRUD Draft](./BLE_PROFILE_CRUD_SPEC.md) and [Basilisk V3 Pro BT Extended Notes](../research/BASILISK_V3_PRO_BT_EXTENDED.md)
- those keys are intentionally omitted from the main spec because current Swift OpenSnek does not rely on them

Capture-backed V3 Pro Bluetooth profile-cycle read candidates:

| Feature | Read key | Payload shape | Status |
|---|---|---|---|
| Active profile target | `03 82 00 00` | 1-byte target ID | live macOS probe evidence, preferred active-profile read |
| Active profile selector | write `03 02 00 00` | 1-byte target ID payload | target `3` ACKed and moved `03 82`; non-inventory target `2` rejected with status `0x03` |
| Profile metadata UUID/name | `03 84 <target> 00` with 4-byte `<offset_le16><length_le16>` request payload | chunked metadata bytes | live macOS probe read back UUID/name for created targets `2` and `3` |
| Hardware-active button binding | `08 84 00 <slot>` | 16-byte packed button readback | mirrors active stored target after firmware profile-cycle |
| Stored profile brightness | read `10 85 <target> <led>`, write `10 05 <target> 00` | 1-byte brightness payload | live macOS stored-only update/readback validated on target `3` |
| Hardware-active brightness | `10 85 00 <led>` | 1-byte brightness payload | mirrors active stored target after firmware profile-cycle |
| Stored profile static color | read `10 83 <target> <led>`, write `10 03 <target> <led>` | 10-byte static-zone payload | live macOS stored-only update/readback validated on target `3`, LED `0x01` |
| Hardware-active static color | `10 83 00 <led>` | 10-byte static/effect-zone payload | mirrors active stored target after firmware profile-cycle |
| Hardware-active DPI scalar | `0B 81 00 00` | 6-byte DPI scalar pair | research/probe evidence, not Swift product behavior |
| Hardware-active DPI stage list | `0B 82 00 00` | five 6-byte DPI pairs without stage IDs | research/probe evidence, not Swift product behavior |
| Hardware-active DPI stage token | `0B 83 00 00` | 1-byte token/index | research/probe evidence, not Swift product behavior |
| Stored target DPI scalar/stages/token | `0B 81/82/83 <target> 00`, targets `2..5` | same as active forms | research/probe evidence, useful for fingerprint matching |

`03 82 00 00` is the current best path for event-driven V3 Pro Bluetooth
profile UI refresh after a passive profile-button HID hint. `03 02 00 00`
selects an assigned target directly when written with the target byte as its
payload; the live probe selected target `3`, restored target `1`, and rejected
non-inventory target `2` with status `0x03`. The `0B 81/82/83` reads remain
useful as validation/fallback surfaces and should move into product Swift only
with tests and guarded device-profile support. After firmware cycling or direct
selection, target `0` reads are the active hardware surfaces for mapped setting
families (`0B 81/82/83`, `08 84`, `10 85`, and `10 83`), while target `1`
remains a separate live/projection bank.

No atomic V3 Pro Bluetooth whole-profile bulk command has been mapped. Profile
CRUD currently composes per-surface exchanges: inventory/active target,
metadata chunks, DPI scalar/stages, individual button slots, and the partial
lighting surfaces documented below. Shipping OpenSnek Bluetooth live-state
refresh still uses the existing live/projection per-feature reads such as
`0B 84 01 00`; profile inventory and metadata reads are
probe/documentation-backed only.

Delete/unassign note: `03 06 <target> 00` removes a target from the `03 80`
cycle inventory, but live macOS validation showed it does not immediately erase
metadata/settings banks. If the deleted target is active, `03 82` can keep
returning it until the next firmware profile-cycle press skips to an
inventory-listed target.

Reconnect note: after deleting and recreating target `3`, a Bluetooth
disconnect/reconnect preserved `03 80` inventory, `03 84` metadata, stored DPI
(`0B 81/82/83 03 00`), and stored brightness (`10 85 03 <led>`). In that pass
`03 82` reset to target `1` on reconnect.

## 6. Payload Layouts

### 6.1 Scalar Payloads

Scalar writes are little-endian:

- `u8`: one byte
- `u16 LE`: low byte first
- `u32 LE`: four bytes, low byte first

Examples:

- lighting brightness `128` -> payload `80`
- sleep timeout `300` seconds -> payload `2C 01`
- lighting mode `8` -> payload `08 00 00 00`

### 6.2 DPI Stage Table

#### 6.2.1 Write Payload Layout

DPI stage writes always send a fixed 38-byte payload:

```text
byte 0   active stage token
byte 1   declared stage count (1..5)

then 5 entries of 7 bytes each:
  byte 0   stage_id
  byte 1   dpi_x low
  byte 2   dpi_x high
  byte 3   dpi_y low
  byte 4   dpi_y high
  byte 5   reserved (0x00)
  byte 6   reserved/marker (only entry 5 uses the preserved marker value)

final trailing byte:
  0x00
```

Equivalent shape:

```text
[active][count]
  [sid0][x0_lo][x0_hi][y0_lo][y0_hi][00][00]
  [sid1][x1_lo][x1_hi][y1_lo][y1_hi][00][00]
  [sid2][x2_lo][x2_hi][y2_lo][y2_hi][00][00]
  [sid3][x3_lo][x3_hi][y3_lo][y3_hi][00][00]
  [sid4][x4_lo][x4_hi][y4_lo][y4_hi][00][marker]
[00]
```

Important:
- the active byte is not a UI index in the Swift client; it is written as the selected entry's `stage_id`
- stage IDs should be preserved from the most recent read snapshot when possible
- OpenSnek reads current stage IDs first, then reuses them on write
- OpenSnek now preserves the distinct `dpi_x` and `dpi_y` values from this table for Basilisk V3 Pro-class devices instead of flattening them into a mirrored scalar stage list

#### 6.2.2 Read Payload Layout

Read payloads are variable-length:

```text
[active][count][entry0][entry1]...[entryN]
```

Each entry is the same 7-byte structure used above:

```text
[stage_id][dpi_x_le16][dpi_y_le16][reserved][marker_or_reserved]
```

Observed lengths:
- 2 stages: 16 bytes
- 3 stages: 23 bytes
- 5 stages: 37 bytes

Observed truncation:
- some payloads are short by one byte and omit the final entry marker
- OpenSnek still parses them as long as the declared `count` entries have stage ID plus DPI X/Y bytes

#### 6.2.3 Stage Order and Active Resolution

Swift source-of-truth behavior:

- preserve wire entry order exactly; do not sort by `stage_id`
- resolve `active` this way:
  1. if `active_raw` matches one of the visible `stage_id` bytes, use that entry index
  2. else if `active_raw` is in `1...count`, treat it as 1-based
  3. else clamp `active_raw` into `0...(count-1)`

This is required for correct behavior on the validated device family because the active byte behaves like a stage-ID token in normal traffic.

#### 6.2.4 OpenSnek-Compatible Write Policy

If you want write behavior that matches the app/probe:

- always write 5 stage entries even when `count < 5`
- preserve existing stage IDs from the last read
- preserve the final entry marker from the last read
- for multi-stage writes, replace only the first `count` stage values and keep the tail slots unchanged

#### 6.2.5 Passive HID DPI Input Report

The Bluetooth DPI-stage vendor exchange is still request/notify over GATT, but validated devices can also emit a passive HID input report when the on-device DPI cycle control changes the live DPI.

Validated macOS HID topology for Basilisk V3 X HyperSpeed Bluetooth (`VID=0x068E`, `PID=0x00BA`) and Basilisk V3 Pro Bluetooth (`VID=0x068E`, `PID=0x00AC`):
- transport: `Bluetooth Low Energy`
- primary usage: `0x01:0x02`
- max input report size: `9`
- max feature report size: `1`

Observed passive frame shapes in the existing Python HID sniff path and live macOS `IOHIDDeviceRegisterInputReportCallback` captures on the Basilisk V3 X HyperSpeed / Basilisk V3 Pro Bluetooth paths:

```text
05 05 02 <x_hi> <x_lo> <y_hi> <y_lo> ...
05 05 10 00 00 00 00 00 00
04 04 00 00 00 00 00 00 00
05 05 39 00 00 00 00 00 00
```

Where:
- first `0x05`: report ID
- second `0x05`: duplicated report ID on the current hidapi path
- `0x02`: DPI subtype
- `0x10`: heartbeat/status subtype
- `0x39`: Basilisk V3 Pro Bluetooth profile-cycle/status subtype observed after a physical onboard profile-button press
- X/Y DPI are big-endian 16-bit values
- `04 04 ...`: Basilisk V3 Pro Bluetooth profile-cycle hint report observed immediately before `05 05 39 ...`

Observed V3 Pro Bluetooth examples:
- `05 05 02 03 84 03 84 00 00` -> `900 / 900 DPI`
- `05 05 02 07 D0 07 D0 00 00` -> `2000 / 2000 DPI`
- `05 05 02 04 4C 04 4C 00 00` -> `1100 / 1100 DPI`
- `05 05 10 00 00 00 00 00 00` -> heartbeat / stream-alive status frame, not a DPI payload
- `04 04 00 00 00 00 00 00 00`, then `05 05 39 00 00 00 00 00 00` about 200 ms later -> physical onboard profile-button press with Synapse closed; use as a refresh hint, not as a decoded profile ID
- The same `04 04 ...` / `05 05 39 ...` pair was observed through Swift
  `IOHIDDeviceRegisterInputReportCallback` on macOS after creating a stored
  target-`2` profile with `OpenSnekProbe`; a follow-up `0B 82 00 00` read moved
  to the target-`2` DPI table.
- Live macOS probing then found `03 82 00 00` returns the active target ID
  directly: `02` with target `2` active, `01` after cycling back to the default
  target, and `03` after creating/cycling to target `3`.

OpenSnek's parser also accepts `05 02 ...` and `02 ...` report prefixes because macOS `IOHIDDeviceRegisterInputReportCallback` can normalize away one or both leading report-ID bytes. That normalization detail is an inference from current host behavior, not a separate wire-format claim.

Heartbeat notes:
- the `0x10` subtype is useful as a liveness signal for the passive Bluetooth HID stream
- it does not encode a DPI change and should not be treated as a DPI-bearing frame
- OpenSnek uses heartbeat to distinguish `HID stream active` from `waiting for first DPI event`, while still treating only subtype `0x02` as a DPI update

Profile-cycle notes:
- `04 04 ...` followed by `05 05 39 ...` is capture-backed on Basilisk V3 Pro Bluetooth in firmware/onboard cycling mode with Synapse closed
- OpenSnek requires the captured two-frame sequence for Bluetooth profile-cycle handling; `05 05 39 ...` by itself is not enough to trigger a profile reload because other hardware controls can share that report prefix
- the `05 05 39 ...` profile-cycle report is matched as the captured zero-tail status frame, not as an arbitrary three-byte prefix
- no profile target ID has been decoded from these reports
- use these reports to trigger an immediate one-shot active-target read, not to directly select a profile from the HID payload
- this should be event-driven; do not continuously poll the current profile just to notice onboard profile-button changes
- current V3 Pro BT captures show that known live-target reads (`0B 84 01 00`, `08 84 01 04`) can remain unchanged after firmware-ring profile-button cycles; use `03 82 00 00` for active target identity and `0B 82 00 00` rather than `0B 84 01 00` for active hardware DPI-stage validation

Current app policy for passive Bluetooth DPI:
- subscribe to passive HID DPI reports only on capture-validated Bluetooth profiles
- treat passive Bluetooth heartbeat frames as stream-liveness only
- update cached `dpi.x/y` immediately from the HID report
- recompute `active_stage` only when the reported DPI uniquely matches one cached stage value
- keep Bluetooth fast DPI polling enabled until the first passive HID event is actually observed at runtime, then disable the fast-poll fallback for that device
- for single-stage writes, mirror the single value across all 5 slots

Profile-monitoring implementation guidance:
- treat passive Bluetooth profile-cycle reports as refresh hints only
- require the `04 04 ...` prelude before accepting the `05 05 39 ...` frame as a Bluetooth profile-cycle hint
- after a profile-cycle hint, perform only bounded/event-scoped follow-up work; do not run a continuous current-profile polling loop
- on the V3 Pro BT path, read `03 82 00 00` for the current active target
- on the V3 Pro BT path, write `03 02 00 00` with a one-byte target payload to select an assigned/cycleable target, then confirm with `03 82 00 00`
- use `0B 82 00 00` and stored target tables (`0B 82 02 00` through `0B 82 05 00`) only as validation/fallback when inventory-listed DPI tables are unique
- prefer cycleable targets listed by `03 80 00 00` when matching active fingerprints; hidden/stale target banks can remain readable and may duplicate an active table
- if multiple stored targets have identical DPI tables, mark the selected profile ambiguous until another fingerprint axis is available

The passive DPI app-policy bullets reflect current Swift behavior. The
profile-monitoring bullets are implementation guidance for guarded future Swift
support, not shipped profile UI behavior yet.

### 6.3 Lighting Payloads

#### 6.3.1 Legacy Frame Payload (`10 84` / `10 04`)

The legacy static-color payload used by the Basilisk V3 X HyperSpeed Bluetooth path is 8 bytes:

```text
04 00 00 00 [marker] [R] [G] [B]
```

OpenSnek writes:
- prefix `04 00 00 00`
- marker `00`
- RGB bytes

Read payloads accepted by Swift:

1. 8-byte form

```text
04 00 00 00 [marker] [R] [G] [B]
```

2. compact 4-byte form

```text
[marker] [R] [G] [B]
```

#### 6.3.2 V3 Pro Zone-State Payload (`10 83` / `10 03`)

The Basilisk V3 Pro Bluetooth path uses per-zone static state instead of the legacy frame stream.

Validated LED IDs:
- `0x01` scroll wheel
- `0x04` logo
- `0x0A` underglow

Read key:
- `10 83 00 <led>`

Write key:
- `10 03 00 <led>`

Payload layout:

```text
01 00 00 01 [R] [G] [B] 00 00 00
```

Observed examples:
- `01 00 00 01 bf 00 f2 00 00 00`
- `01 00 00 01 00 00 ff 00 00 00`
- `01 00 00 01 00 ff 00 00 00 00`

OpenSnek now treats bytes `4...6` as `R/G/B` and fans out one `10 03 00 <led>` write per targeted zone.

#### 6.3.3 V3 Pro Zone Brightness (`10 85` / `10 05`)

The Basilisk V3 Pro Bluetooth path also exposes per-zone brightness:

- read: `10 85 01 <led>`
- write: `10 05 01 <led>`
- payload: one brightness byte

Observed reads on the validated device have returned consistent values across
the zone set. Earlier lighting validation saw `ff` for `0x01`, `0x04`, and
`0x0A`; the profile-scope sweep later saw `54` for those same zones.

Profile-scope notes:

- Basilisk V3 Pro Bluetooth profile create/rewrite traffic also writes
  `10 05 <target> 00` with a one-byte brightness payload. This is evidence that
  stored profiles carry at least a brightness byte.
- Stored brightness readback uses the target and LED bytes:
  `10 85 <target> <led>`. After writing `0xc8` to target `3`,
  `10 85 03 <led>` returned `c8` while live `10 85 01 <led>` stayed `54`.
- `10 85 <target> 00` is not the stored brightness getter; target `2`/`3` with
  LED `0x00` returned error status on the tested device.

### 6.4 Lighting Mode Selector Payload

The write payload for key `10 03 00 00` is a `u32 LE`.

Currently validated value:
- `08 00 00 00` -> spectrum fallback mode

No other BLE vendor selector values are source-of-truth in Swift today.

Stored profile static-color state uses the same 10-byte static-zone payload with
the target byte in key byte 2:

- read: `10 83 <target> <led>`
- write: `10 03 <target> <led>`

A live stored-only probe wrote target `3`, LED `0x01` with
`01 00 00 01 12 34 56 00 00 00` and read the same payload back from
`10 83 03 01`, while live `10 83 00 01` remained white. Advanced/effect payloads
are still not decoded; unedited stored zones can return an effect-shaped payload
such as `03 01 28 01 00 ff 00 00 ff 00`.

### 6.5 Button-Bind Payload

Button-binding writes use key `08 04 01 <slot>` and a 10-byte payload:

```text
[profile][slot][layer][action][p0_le16][p1_le16][p2_le16]
```

Field meanings:
- `profile`: always `0x01` in current Swift implementation
- `slot`: physical/logical slot selector
- `layer`: `0x00` normal, `0x01` clear-layer payloads
- `action`: action family
- `p0`, `p1`, `p2`: action-specific little-endian `u16` values

#### 6.5.1 Validated Action Families

| Action | Meaning | Payload notes |
|---:|---|---|
| `0x00` | clear layer override | uses `layer=0x01`, params all zero |
| `0x01` | mouse button action | `p0 = (button_id << 8) | 0x01` |
| `0x02` | simple keyboard action | function data is `modifier byte, HID key` |
| `0x06` | DPI action | `p0 = 0x0601` for slot `0x60` DPI-cycle default; `p0 = 0x0505`, `p1/p2 = dpi_be16` for Basilisk V3 Pro Bluetooth slot `0x0F` DPI clutch |
| `0x0D` | keyboard turbo action | function data is `modifier byte, HID key, turbo rate` |
| `0x0E` | mouse turbo action | function block `0E 03 <target> <rate_hi> <rate_lo> 00 00`; `target` is the 0-based `button_id - 1` for body buttons (`0x00` left click … `0x04` forward) but stays the raw wheel action id for wheel tilt (`0x68`/`0x69`) and wheel up/down (`0x09`/`0x0A`) |

Bluetooth button-binding payloads wrap the same 7-byte function block used by USB. For keyboard actions, OpenSnek writes the Basilisk-family keyboard modifier byte at the same position used by USB captures: `0x01` left Ctrl, `0x02` left Shift, `0x04` left Alt/Option, `0x08` left GUI/Command, `0x10` right Ctrl, `0x20` right Shift, `0x40` right Alt/Option, `0x80` right GUI/Command. A modifier key bound on its own is written as its modifier bit with an empty key (Left Option: `01 <slot> 00 02 02 04 00 00 00 00`); see the keyboard notes in [USB_PROTOCOL.md](USB_PROTOCOL.md) for why the bare `0xE0`-`0xE7` usage form does not act as a held modifier on macOS.

The `0x0E` turbo rate is stored big-endian in function-block bytes 3-4, exactly like the USB block: `captures/ble/right-click-turbo.pcapng` writes `01 02 00 0E 03 01 00 8E 00 00` for slot `0x02` at rate `0x008E` and `01 02 00 0E 03 01 00 3E 00 00` at rate `0x003E`, and the tilt read-backs (`0E 03 68 00 14 00 00`) carry the rate in byte 4 as well. Do not move the rate to bytes 5-6 or emit `rate_lo, rate_hi`; the firmware then receives `rate << 8`. Wheel up/down are wheel functions rather than HID buttons, so their turbo `target` keeps the raw wheel action id (`0x09`/`0x0A`); subtracting one (which is correct for body buttons, e.g. right click `0x02` -> `0x01`) writes the invalid target `0x08` for wheel-down and leaves that wheel direction inert. See `captures/ble/scroll-up-down-rebind.pcapng` for the non-turbo wheel bindings.

Observed Basilisk V3 Pro Bluetooth button-read format:
- read key family: `08 84 01 <slot>`
- observed payload shape on slots `0x0F`, `0x34`, and `0x6A`:

```text
[slot][00][b0][b0][b1][b1][b2][b2][b3][b3][b4][b4][b5][b5][b6][b6]
```

- recover the usual 7-byte function block by taking every other byte starting at offset `2`
- observed examples:
  - `08 84 01 34` -> payload `34 00 0e 0e 03 03 68 68 00 00 14 14 00 00 00 00` -> function block `0e 03 68 00 14 00 00`
  - `08 84 01 0f` -> payload `0f 00 06 06 05 05 05 05 01 01 90 90 01 01 90 90` -> function block `06 05 05 01 90 01 90`
  - `08 84 01 6a` -> payload `6a 00 12 12 01 01 01 01 00 00 00 00 00 00 00 00` -> function block `12 01 01 00 00 00 00`

Observed Basilisk V3 Pro Bluetooth sensitivity-clutch writes on slot `0x0F`:
- Synapse writes the selected stored target and then the live/projection target `1`.
- In the captured pass, the selected stored target was `4`; the same 7-byte function block was retargeted by replacing the first payload byte.
- Right click / Synapse "Menu":
  - `08 04 04 0F` payload `04 0F 00 01 01 02 00 00 00 00`
  - `08 04 01 0F` payload `01 0F 00 01 01 02 00 00 00 00`
- DPI clutch at 400 DPI:
  - `08 04 04 0F` payload `04 0F 00 06 05 05 01 90 01 90`
  - `08 04 01 0F` payload `01 0F 00 06 05 05 01 90 01 90`
- DPI clutch at 800 DPI:
  - `08 04 04 0F` payload `04 0F 00 06 05 05 03 20 03 20`
  - `08 04 01 0F` payload `01 0F 00 06 05 05 03 20 03 20`
- The clutch DPI is encoded big-endian inside the 7-byte function block even
  though the generic `p0/p1/p2` table names those fields as little-endian
  action parameters.

Observed Basilisk V3 Pro Bluetooth exception:
- wheel-tilt horizontal scroll does not use the older plain mouse-action form on the validated BT path
- a working Synapse-written V3 Pro Bluetooth rebind on `0x34` / `0x35` reads back as the raw function blocks `0e036800140000` / `0e036900140000`
- stored and active profile targets can report default wheel tilt as the shortened raw function blocks `0e016800140000` / `0e016900140000`; normalize these to the slot default instead of decoding the packed payload prefix as a mouse button action
- OpenSnek writes that same raw `0x0E` block for Bluetooth `Scroll Left` / `Scroll Right` and for wheel-tilt default restore

Contributor-validated Naga Pro Bluetooth exception (`PID 0x0092`):
- the device keeps vendor ID `0x1532` and uses the same seven-byte function-block encoding as its USB/receiver paths
- wheel tilt on slots `0x34` / `0x35` uses raw blocks `0e0309008e0000` / `0e030a008e0000`, so Naga writes must not reuse the Basilisk `0x68` / `0x69` encoder
- side-panel slots now offer `Default` and remapping, including 6-button slots `0x53..0x55`, after their native factory blocks were captured and physically press-validated on the receiver path; the same native blocks read back over Bluetooth from the unassigned stored banks (see `captures/ble/2026-10-06-naga-pro-native-default-read/`)

Contributor-validated Naga V2 Pro Bluetooth (vendor `0x068E`, PID `0x00A9`):
- the device resolves through the shared Naga V2 Pro profile and uses the same seven-byte function-block encoding as its USB paths
- button reads (`08 84 <target> <slot>`) return the current and previous function blocks interleaved byte-by-byte when they differ, and the duplicated-byte form when they match; clients must decode both
- wheel tilt on slots `0x34` / `0x35` uses the Basilisk-family IDs `0x68` / `0x69` (not the Naga Pro's `0x09` / `0x0A`)
- lighting uses the per-zone keys `10 83` / `10 03` for color and `10 85` / `10 05` for brightness on LEDs `0x04` (palm logo) and `0x05` (12-button side panel)
- battery raw `05 81 00 01` is a 0-255 byte (`0x45` = 27%); the standard HID battery characteristic reports a stale 100%, and `05 80 00 01` does not reliably indicate charging, so the app reads the separate charging key described in section 8.2
- stored-bank writes accept the 10-byte `01 <slot> 00 <block>` payload form and restore byte-for-byte (validated on target 3, slot `0x40`)
- see `captures/ble/2026-10-07-naga-v2-pro-buttons/`

Naga V2 HyperSpeed Bluetooth (vendor `0x068E`, PID `0x00B5`) exposes the receiver's active button bindings through `08 84 00 <slot>`. The captured response starts with the slot and a zero byte, followed by seven pairs of current and previous bytes. For slot 64, the current bytes decode to key A while the previous bytes decode to the factory key 1. The editor uses the current bytes and keeps the cached binding when it cannot decode a slot. Bluetooth writes still await individual hardware checks. See [the contributor's capture](../../captures/ble/2026-12-07-naga-v2-hyperspeed/read_only_2.txt).

Contributor-validated Basilisk V3 Pro 35K Phantom Green Edition Bluetooth (vendor `0x068E`, PID `0x00D8`, advertised as `BSKV3P 35K`):
- the device uses the Basilisk V3 Pro Bluetooth key catalog and 8-byte notify header; each fresh connection first emits an unsolicited `01 00 00 00 00 00 00 03` notify that request-ID matching ignores
- metadata reads `03 84 <target> 00` return status `0x03` on targets `0`, `1`, and `2` (with or without the `offset,length` read request), so the mapped profile CRUD transaction is unavailable and OpenSnek edits through the live keys (`0B 04 01 00`, `08 04 01 <slot>`, `10 03 00 <led>`, `10 05 01 <led>`)
- untouched stored banks return the compact clutch block `06 01 05 01 90 01 90` for slot `0x0F` (the Basilisk V3 Pro reads `06 05 05 01 90 01 90`) and the short wheel-tilt blocks `0e 01 68/69 00 14 00 00`
- peripheral selection runs before reusing a ready connection; overlapping V3 Pro/35K names cannot reuse the other model, and an absent requested model waits for reconnection instead of falling back to another mouse
- the zone list `10 80 00 01` still returns `04 01 0a`, but this edition has no logo LED; OpenSnek only drives `0x01` (scroll wheel) and `0x0A` (underglow)
- live writes do not persist: after a power cycle the device restores its own lighting effect, brightness, and DPI table
- see `captures/ble/2026-10-13-basilisk-v3-pro-35k/`

#### 6.5.2 Mouse Button IDs Used by Swift

| Meaning | Button ID |
|---|---:|
| left click | `0x01` |
| right click | `0x02` |
| middle click | `0x03` |
| back | `0x04` |
| forward | `0x05` |
| scroll up | `0x09` |
| scroll down | `0x0A` |
| scroll left | `0x68` |
| scroll right | `0x69` |

#### 6.5.3 Default-Restore Payloads

OpenSnek does not write a generic "restore default" opcode for normal mouse slots. It writes the slot-native payload explicitly.

Examples:

- slot `0x01` default:
  - `01 01 00 01 01 01 00 00 00 00`
- slot `0x02` default:
  - `01 02 00 01 01 02 00 00 00 00`
- slot `0x04` default:
  - `01 04 00 01 01 04 00 00 00 00`
- slot `0x05` default:
  - `01 05 00 01 01 05 00 00 00 00`
- slot `0x34` default:
  - `01 34 00 0e 03 68 00 14 00 00`
- slot `0x35` default:
  - `01 35 00 0e 03 69 00 14 00 00`
- slot `0x09` default:
  - `01 09 00 01 01 09 00 00 00 00`
- slot `0x0A` default:
  - `01 0A 00 01 01 0A 00 00 00 00`

Special case:

- slot `0x39` (57) is the Hypershift / Sniper control on the Basilisk V3 X; slot `0x06` is not a button on this device. Writes use the usual `08 04 01 39` key: keyboard D `01 39 00 02 02 00 07 00 00 00` was press-validated on contributor hardware on 2026-11-30, and Default restores the factory Hypershift block `01 39 00 0C 01 39 00 00 00 00`. The receiver and Bluetooth share this binding (a USB-written key was typed over Bluetooth)
- slot `0x60` is the top DPI button; its native/default binding is `DPI cycle`

- slot `0x60` default binding (top DPI button -> DPI cycle):
  - `01 60 00 06 01 06 00 00 00 00`

- Basilisk V3 Pro Bluetooth slot `0x0F` default binding (sensitivity clutch, 400 DPI):
  - `01 0F 00 06 05 05 01 90 01 90`

- Basilisk V3 Pro Bluetooth slot `0x0F` 800-DPI clutch binding:
  - `01 0F 00 06 05 05 03 20 03 20`

#### 6.5.4 Slot Coverage

Validated writable slots in current project:
- `0x01`
- `0x02`
- `0x03`
- `0x04`
- `0x05`
- `0x09`
- `0x0A`
- `0x60`

Capture-validated but not enabled in the app UI yet:
- `0x0F` on Basilisk V3 Pro Bluetooth for sensitivity-clutch remap/restore

Known rejection:
- slot `0x06` returns error status `0x03` on the validated BLE key family because it is not a button; the Hypershift / Sniper control is slot `0x39`

## 7. Complete Transaction Examples

All examples below use zero-filled reserved bytes in notify headers because only `req`, `payload_length`, and `status` are semantically consumed by current Swift code.

### 7.1 Read DPI Stages

Request header:

```text
34 00 00 00 0B 84 01 00
```

Success notify header (`payload_length = 0x17 = 23`):

```text
34 17 00 00 00 00 00 02 00 00 00 00 00 00 00 00 00 00 00 00
```

Payload continuation #1:

```text
01 03 02 80 0C 80 0C 00 00 00 20 03 20 03 00 00 01 40 06 40
```

Payload continuation #2:

```text
06 00 03 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00
```

Decoded 23-byte payload:

```text
01 03
02 80 0C 80 0C 00 00
00 20 03 20 03 00 00
01 40 06 40 06 00 03
```

Interpretation:
- `active_raw = 0x01`
- `count = 3`
- wire entries:
  - stage ID `0x02` -> `3200`
  - stage ID `0x00` -> `800`
  - stage ID `0x01` -> `1600`
- active resolves to index `2` because `active_raw` matches the third entry's `stage_id`

### 7.2 Write DPI Stages

Target state:
- visible stages = `[800, 1600, 3200]`
- active index = `2`
- preserved stage IDs = `[1, 2, 3, 4, 5]`
- preserved tail slots = `[6400, 12000]`
- preserved marker = `0x03`

Write header:

```text
35 26 00 00 0B 04 01 00
```

38-byte payload:

```text
03 03
01 20 03 20 03 00 00
02 40 06 40 06 00 00
03 80 0C 80 0C 00 00
04 00 19 00 19 00 00
05 E0 2E E0 2E 00 03
00
```

Sent as two characteristic writes after the header:

Payload chunk #1 (20 bytes):

```text
03 03 01 20 03 20 03 00 00 02 40 06 40 06 00 00 03 80 0C 80
```

Payload chunk #2 (18 bytes):

```text
0C 00 00 04 00 19 00 19 00 00 05 E0 2E E0 2E 00 03 00
```

ACK header:

```text
35 00 00 00 00 00 00 02 00 00 00 00 00 00 00 00 00 00 00 00
```

### 7.3 Read Lighting Brightness

Request header:

```text
40 00 00 00 10 85 01 01
```

Success notify header:

```text
40 01 00 00 00 00 00 02 00 00 00 00 00 00 00 00 00 00 00 00
```

Payload frame:

```text
80 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00
```

Decoded value:
- brightness raw = `0x80` (`128`)

### 7.4 Write Lighting Brightness

Write header:

```text
41 01 00 00 10 05 01 00
```

Payload:

```text
80
```

ACK header:

```text
41 00 00 00 00 00 00 02 00 00 00 00 00 00 00 00 00 00 00 00
```

### 7.5 Read Lighting Color

Request header:

```text
42 00 00 00 10 84 00 00
```

Success notify header:

```text
42 08 00 00 00 00 00 02 00 00 00 00 00 00 00 00 00 00 00 00
```

Payload frame:

```text
04 00 00 00 00 FF 40 10 00 00 00 00 00 00 00 00 00 00 00 00
```

Decoded value:
- marker `00`
- RGB = `FF 40 10`

### 7.6 Write Lighting Color

Write header:

```text
43 08 00 00 10 04 00 00
```

Payload:

```text
04 00 00 00 00 FF 40 10
```

ACK header:

```text
43 00 00 00 00 00 00 02 00 00 00 00 00 00 00 00 00 00 00 00
```

### 7.7 Select Spectrum Lighting Mode

Write header:

```text
44 04 00 00 10 03 00 00
```

Payload:

```text
08 00 00 00
```

ACK header:

```text
44 00 00 00 00 00 00 02 00 00 00 00 00 00 00 00 00 00 00 00
```

### 7.8 Read Sleep Timeout

Request header:

```text
45 00 00 00 05 84 00 00
```

Success notify header:

```text
45 02 00 00 00 00 00 02 00 00 00 00 00 00 00 00 00 00 00 00
```

Payload frame for `300` seconds:

```text
2C 01 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00
```

### 7.9 Write Button Binding

Example: slot `0x02` -> right click

Write header:

```text
46 0A 00 00 08 04 01 02
```

Payload:

```text
01 02 00 01 01 02 00 00 00 00
```

ACK header:

```text
46 00 00 00 00 00 00 02 00 00 00 00 00 00 00 00 00 00 00 00
```

Example: slot `0x02` -> right-click turbo with rate `0x003E`

```text
01 02 00 0E 03 01 00 3E 00 00
```

Example: slot `0x0A` (Scroll Down) -> Scroll Up turbo with rate `0x0094`

```text
01 0A 00 0E 03 09 00 94 00 00
```

Example: slot `0x03` -> keyboard key `0x08` with turbo rate `0x008E`

```text
01 03 00 0D 04 00 08 00 8E 00
```

Example: slot `0x02` -> keyboard shortcut `Command + [` (modifier `0x08`, HID `0x2F`)

```text
01 02 00 02 02 08 2F 00 00 00
```

### Naga V3 Pro Bluetooth (`068E:00E9`)

Contributor validation by [jpagh](https://github.com/jpagh), captured in
[`captures/ble/2026-10-18-naga-v3-pro/`](../../captures/ble/2026-10-18-naga-v3-pro/).
The device name is `Naga V3 Pro`; eight-byte headers and continuation payloads use
the existing vendor GATT service. All exchanges remain serialized without command retries.

- DPI: `0B 84 01 00` / `0B 04 01 00`, preserving IDs and active token. The read is
  36 bytes; the existing 38-byte write includes final marker/padding bytes. Changed
  `1700x1800` read/write/restore and the real multi/single-stage hardware gate passed.
  Both merge and write builders now take an optional profile ID, retaining the default
  30,000 ceiling while allowing this profile's 50,000-DPI stage. App and probe pass
  the selected/connected profile, rather than silently clamping an unchanged tail stage.
- Lighting inventory: `10 80 00 01` returns `04 01 05`; app presentation stays wheel,
  logo, side panel. Static state/color uses `10 83 00 <LED>` / `10 03 00 <LED>`;
  brightness uses `10 85 01 <LED>` / `10 05 01 <LED>`.
- All eight USB-style effect bodies work through `10 03 00 <LED>`, after omitting
  USB's storage/LED prefix and padding the body to ten bytes. Off is `00` plus
  padding, Spectrum is `03` plus padding, Wave is `04 <direction> 28 00` plus
  padding; static/reactive/pulse retain their color-count/RGB fields. All modes
  matched readback and the owner confirmed rendering in the full app. Off does not
  zero brightness. Individual static patches retain their LED filter; advanced
  effects apply across the device, matching the existing effect-picker semantics.
- Button reads use the interleaved 16-byte Naga layout; writes use the seven-byte
  USB-style function block wrapped with target/slot/layer. Front scroll `106` factory
  block is `12 01 01`; rear `128` is `00 01 00`. Rear remap/restore was read back
  on targets `00` and `01` and physically checked through the app. The
  [gap follow-up](../../captures/ble/2026-10-18-naga-v3-pro/follow-up/README.md) then
  verified changed writes/readback and exact restore for all 33 shipped slots on
  both targets, with a final 66-block snapshot matching the original. Six-button
  printed labels `1...6` were physically verified as slots `80...85`.
- Battery `05 81 00 01` is byte-scaled. Status `05 80 00 01` returned `01` with
  the cable unplugged, so it does not prove charging. Sleep timeout is little-endian
  through `05 84 00 00` / `05 04 00 00` and changed read/write/restore passed.
- The owner confirmed off/on recovery and approximately two-minute idle/wake
  stability. An isolated one-cycle follow-up with app/service stopped found changed
  DPI stages, sleep timeout, and wheel brightness persisted; live wheel static color
  reverted to its prior value. All baselines were restored. This is setting-specific
  evidence, not universal persistence or long-duration reliability. Poll rate, profile
  CRUD, scroll-wheel setting control, and custom software-lighting frames stay unexposed.

### Basilisk Mobile Bluetooth (`068E:00D5`)

Contributor validation on owner hardware, captured in
[`captures/ble/2026-11-22-basilisk-mobile/`](../../captures/ble/2026-11-22-basilisk-mobile/).
Razer's guide names the Bluetooth device `BSK MOBILE`.

- Lighting inventory: `10 80 00 01` lists only LED `0x04` (logo and status indicator).
- Colour uses the V3 Pro zone-state keys: live `10 83 00 04` / `10 03 00 04`, stored
  target 1 `10 83 01 04` / `10 03 01 04`. The static payload
  `01 00 00 01 RR GG BB 00 00 00` reads back exactly on both.
- Live colour reverts after a power cycle. Target 1 is loaded at boot (static red was
  visually confirmed after power-cycling), so the profile sets
  `bluetoothStoredLightingTarget = 0x01` and the bridge writes each colour and effect to
  the live key and then to target 1. Breathing green written to target 1 also survived a
  power cycle.
- Effects: the eight Naga V3 Pro effect bodies (off `00`, spectrum `03`, wave `04 01 28 00`,
  random/single/dual breathing `02 …`, reactive `05 00 <speed> 01 RGB`) ACK and read back
  unchanged on LED `0x04`; the owner saw each render. Wave shows as a fast colour cycle, so OpenSnek does not offer it.
- DPI: `0B 84 01 00` returns the shared 36-byte table (little-endian X/Y, seven bytes per
  stage, stage IDs 1-5); `0B 04 01 00` takes the 38-byte form. Independent X/Y was written
  and read back on stage 3 and on the scalar `0B 81 01 00`, then restored exactly; 18,000 on
  stage 5 also read back exactly.
- Sleep: `05 84 00 00` / `05 04 00 00`, little-endian seconds (`2c 01` = 300); survives a
  power cycle.
- Buttons: inventory `08 80 00/01 00` = `01 02 03 04 05 80 34 35 09 0a` on both targets.
  `08 84 <target> <slot>` returns slot, layer, then the current and factory blocks interleaved
  (the V4 layout); the factory lane is reported unchanged after remaps. `08 04 01 <slot>` with
  `[01, slot, 00] + block` updates both targets. Factory blocks: 1-5, 9, 10 standard mouse
  buttons; 52/53 `0E 01 68/69 00 14 00 00`; 128 `00 01 00`.
- Factory state on both keys is `03 00 00 00 01 00 00 00 00 00`, the Spectrum effect body
  with an undecoded byte 4.
- Battery `05 81 00 01` is byte-scaled (OpenSnek and macOS agreed at 77%). After power-on it
  can report a transient `00`, which OpenSnek treats as unknown; `ff` after a charge matched macOS
  at 100%, and both later read 90%. Charging
  `05 85 00 01` reads `00` on battery, `01` on the cable.
- Brightness `10 05 01 04` / `10 85 01 04` is live only and resets at power-on; no stored
  brightness target was found (`10 85 00 04` reverted to `ff`, targets `02`/`03` read `00`).
- Profile metadata is not probed.

## 8. Feature Semantics Used by OpenSnek

These behaviors are not pure wire-format rules, but they are part of what you need if you want a client that behaves like the current app.

### 8.1 DPI Reliability Rules

OpenSnek:
- ignores malformed DPI-stage reads without retrying the command
- rejects parsed DPI results if:
  - the value list is empty
  - active index is out of range
  - any visible value is outside the resolved profile's DPI range (default `100...30000`; Naga V3 Pro supports `100...50000`)
- after a successful DPI write, temporarily masks a small number of stale readbacks if they do not match the just-written state

Those stale-read masks are bounded and expire quickly; they are meant to hide transient firmware lag, not permanent mismatches.

### 8.2 Battery Interpretation

Current Swift interpretation:
- All registered rechargeable Bluetooth mice read their device-wide battery level (`05 81 00 01`) independently of onboard profiles, at most once every 30 seconds. Intervening refreshes reuse the latest successful sample for that connection.
- `batteryRaw`:
  - if `<= 100`, treat as direct percentage
  - else scale `0...255` to `0...100`
  - exception: on Basilisk V3 X HyperSpeed Bluetooth (`0x00BA`), always scale `0...255` to `0...100`, because that device reports values at or below 100 on the same `0...255` scale (observed raw `0x52` = 82 while the standard BLE Battery Service `0x2A19` and macOS reported 32%)
  - exception: on Basilisk V3 Pro 35K Phantom Green Edition Bluetooth (`0x00D8`), always scale `0...255` to `0...100`; the device reported raw `0x7B`, so values at or below 100 are on the same scale
- Naga V2 Pro (`0x00A9`) and Naga V3 Pro (`0x00E9`) use the `0...255` scale even below 100, with USB-compatible truncation; the V3 Pro capture observed `0xC7`. Percentage calibration was not independently measured in that pass
- On Basilisk V3 Pro Bluetooth (`0x00AC`), the 9-byte HID report `05 05 0C 01 00 00 00 00 00` arrived on cable attachment and `05 05 0C 00 00 00 00 00 00` on removal. The vendor status register `05 80 00 01` returned `01` in both states. Synapse's startup capture also reads `05 85 00 01`. This register returned `00` with the cable unplugged and `01` with it plugged in while the mouse stayed on Bluetooth. OpenSnek samples it alongside the battery level on the first read and every 30 seconds, and uses the HID reports between samples.
- The Basilisk V3 Pro 35K Phantom Green Edition, Basilisk V4 HyperSpeed, Naga Pro, Naga V2 Pro, and Naga V3 Pro use the same charging read and HID report mapping. Their physical charging transitions remain unverified. The app accepts a single `00` or `01` payload from `05 85 00 01`. Without a valid charging observation for the current connection or a USB fallback reading, charging stays unknown and a valid percentage remains visible.
- on Basilisk V3 X HyperSpeed Bluetooth (`0x00BA`), OpenSnek ignores `batteryStatus` for charging UI and reports `not charging` because that device is AA-powered

Those semantics are client policy inferred from observed behavior, not a fully decoded vendor spec.

### 8.3 Lighting Feature Surface

Current Swift BLE feature surface:
- brightness scalar read/write
- color frame read/write
- spectrum fallback via mode selector value `8`

Not currently source-of-truth on BLE vendor path:
- wave
- reactive
- pulse random
- pulse single
- pulse dual

The app may still expose richer lighting on USB HID, but this BLE document only guarantees the vendor path above.

## 9. Reference Swift API Map

| Swift API | Protocol operation |
|---|---|
| `BLEVendorProtocol.buildReadHeader` | request header encoder |
| `BLEVendorProtocol.buildWriteHeader` | request header encoder |
| `BLEVendorProtocol.parsePayloadFrames` | notify/payload decoder |
| `BLEVendorProtocol.parseDpiStageSnapshot` | DPI read payload parser with stage IDs |
| `BLEVendorProtocol.parseDpiStages` | DPI read payload parser for visible values |
| `BLEVendorProtocol.parseDpiPairList` | flat `0B 82 <target> 00` DPI fingerprint parser for profile research/probe work |
| `BLEVendorProtocol.buildDpiStagePayload` | 38-byte DPI write payload builder |
| `BLEVendorProtocol.buildButtonPayload` | 10-byte button action builder |
| `BLEVendorProtocol.Key.profileTargetsGet` / `.profileActiveTargetGet` / `.profileMetadataGet(target:)` / `.profileMetadataSet(target:)` / `.buttonBindGet(target:slot:)` / `.buttonBindSet(target:slot:)` / `.dpiPairListGet(target:)` / `.profileLightingBrightnessGet(target:ledID:)` / `.profileLightingZoneStateGet(target:ledID:)` / `.profileLightingZoneStateSet(target:ledID:)` | research/probe profile target helpers |
| `BTVendorClient.run` | one serialized exchange over CoreBluetooth |
| `BridgeClient.btGetDpiStages` | DPI read + validation + stale-read handling |
| `BridgeClient.btSetDpiStages` | DPI write with ID/marker preservation |
| `PassiveDPIParser.parse` | passive HID DPI input parser used for Bluetooth live updates |
| `PassiveDPIEventMonitor.replaceTargets` | passive HID input-report subscription manager |
| `BridgeClient.readLightingColor` | lighting-frame read |
| `BridgeClient.btSetLightingRGB` | lighting-frame write |
| `BridgeClient.btSetLightingModeRaw` | mode-selector write |
| `BridgeClient.btSetButtonBinding` | button-bind write |

## 10. Current Gaps

- No source-of-truth BLE vendor key for serial read in Swift
- No source-of-truth BLE vendor key for device mode in Swift
- BLE low-battery-threshold control (`05 82 00 00` / `05 02 00 00`) is validated and exposed only for Basilisk V4 HyperSpeed (`068E:00EC`; contributor evidence in `captures/ble/2026-10-18-basilisk-v4-hyperspeed/parity-followup.md`); other Bluetooth profiles remain unvalidated
- No source-of-truth BLE vendor key for poll-rate control in Swift
- Basilisk V3 X slot `0x39` writes are contributor press-validated over BLE, but Bluetooth button readback (`08 84 01 39`) is not yet decoded for this device
- No complete button action taxonomy for media, macro, or system families
- No multi-device validation beyond the Basilisk V3 X Bluetooth family

## 11. Cross-References

- [Basilisk V4 HyperSpeed Bluetooth bring-up](../research/BASILISK_V4_HYPERSPEED_BT.md): local `068E:00EC` read/write/restore research, including DPI, power, button inventory, and ACK-without-changed-readback lighting limitations; the scoped Bluetooth profile now exposes DPI, power, brightness, and all twelve button/wheel slots with app-path remap, native Default, and original-state restore checks.
- [Protocol Index](./PROTOCOL.md)
- [USB Protocol](./USB_PROTOCOL.md)
- [USB/BLE Parity](./PARITY.md)
- [BLE Reverse Engineering Notes](../research/BLE_REVERSE_ENGINEERING.md)
