# Basilisk X HyperSpeed receiver validation (2026-12-29)

Device: Razer Basilisk X HyperSpeed, 2.4 GHz HyperSpeed receiver, USB `1532:0083`, macOS 27.2.
Firmware: `1.1` (`00:81` → `01 01`). Transaction ID `0xFF`, as in OpenRazer. The firmware read also answered `0x1F`; every other check used `0xFF`.

Collected with `OpenSnekProbe`. The device was read first (`read_only.txt`). Every write in `write_restore.txt` was then read back and restored.

## Reads

| Read | Result |
|---|---|
| Battery `07:80` | `0xBD` (74%), AA cell |
| Poll rate `00:85` | `0x01` = 1000 Hz |
| Idle time `07:83` | `0x0384` = 900 s |
| Low-battery threshold `07:81` | `0x0D` |
| DPI `04:85` | 3600 × 3600 |
| DPI stages `04:86` | active stage 3 of 5: 800, 1800, 3600, 7200, 16000 (X = Y) |
| Profile list `05:81` | one profile |
| Button inventory `02:84` | 8 slots: 1, 2, 3, 4, 5, 96, 9, 10 |

## Button read layout

`02:8C` replies with payload size `0x0A` and a stored-layer flag between the slot and the function block, like the Basilisk V3 X HyperSpeed:

```text
01 04 01 | 01 01 04 00 00 00 00    slot 4, factory Back
01 60 01 | 06 01 06 00 00 00 00    slot 96, factory DPI cycle
```

Reading the block one byte early shifts it to `01 01 01 04 …`, so the profile needs the flagged layout.

## Writes

| Control | Write, readback, restore |
|---|---|
| Poll rate `00:05` | 1000 → 500 → 1000 Hz |
| Idle time `07:03` | 900 → 300 → 900 s |
| Low-battery threshold `07:01` | `0x0D` → `0x26` → `0x0D` |
| DPI stages `04:06` | stage 2: 1800 → 1700 → 1800, active stage unchanged |
| Buttons 1, 2, 3, 9, 10 `02:0C` | same-value writes on the persistent and direct layers |
| Button 4 | `02 02 01 50` (Control + Left), then factory `01 01 04` |
| Button 5 | `02 02 01 4F` (Control + Right), then factory `01 01 05` |
| Button 96 | `02 02 0B 21` (Control + Shift + Command + 4), then factory `06 01 06` |

## Not checked

- Bluetooth. The mouse also has a Bluetooth mode, which has no profile here.
- Persistence after a power cycle.
- Independent X/Y DPI.
