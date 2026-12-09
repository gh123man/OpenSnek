# Naga V2 HyperSpeed receiver read-only discovery (2026-12-07)

Device: Razer Naga V2 HyperSpeed, 2.4 GHz HyperSpeed receiver, USB `1532:00B4`.
Bluetooth identity (not covered here): vendor `0x068E`, product `0x00B5`, name "Naga V2 HS".
Firmware: `1.1` (`00:81` → `01 01`). Transaction ID `0x1F`.

Collected with `read_only_probe.commands.txt` (reads only, no writes). Raw output: `read_only.txt`.

| Read | Result |
|---|---|
| Battery `07:80` | `0xFF` (100 %) |
| Charging `07:84` | rejected (status `05`): AA battery, not rechargeable |
| Idle time `07:83` | `0x012C` = 300 s |
| Poll rate `00:85` | `0x01` = 1000 Hz; `00:C0` rejected |
| DPI `04:85` | 1000 × 1000 |
| DPI stages `04:86` | active stage 2 of 5: 400, 1000, 1600, 3200, 6400 (X = Y) |
| Brightness `0F:84` | rejected (status `05`): no lighting |
| Active profile `05:84` | read failed: no onboard profile metadata |
| Button inventory `02:84` | 21 slots: 1, 2, 3, 9, 10, 11, 12, 52, 53, 64–75 |

Button reads (both persistent and live layers agree):

- 1/2/3/9/10: standard mouse blocks `01 01 <id>`.
- 52/53 wheel tilt: `0e 01 68/69 00 14` (Naga family native form).
- 64–75 side buttons: `02 01 00 <key>` with keys 1–9, 0, `-`, `=` (`1e`–`27`, `2d`, `2e`).
- 11/12 (top DPI buttons) were first read and mapped in the later [top DPI button check](#top-dpi-buttons-dpi_buttonstxt).
- 4, 5 and 14 fail to read and do not exist on this model.

The `*.commands.txt` files preserve the original session commands as text. Their restore values belong to the contributor’s mouse at the time of the capture.

## Button write test (slot 64, side button 1)

Every write below was read back as written. The key the mouse actually sends was taken from
the keyboard interface (`usb-input-listen`, usage `0x01:0x06`).

| Step | Stored block | Key the mouse sent |
|---|---|---|
| Factory | `02 01 00 1e` | `1e` (1) |
| OpenSnek remap, generic form | `02 02 00 60` (profiles 0 and 1) | `1e`: change not applied |
| Native form | `02 01 00 60` | `1e`: change not applied |
| Native form, third arg `01` | `02 01 00 60` | `1e`: change not applied |
| After power cycling the mouse | `02 01 00 60` | `60` (keypad 8): change applied |

With transaction ID `0x1F`, the receiver stored the side-button change and the mouse loaded it at power-on. The later [slot transaction ID check](#live-apply-command-slot-transaction-ids) found how to apply the change immediately.
The third argument of `02:8C` reads did not act as a stable hypershift selector: right after
a write, its echo and payload alternated between the new and the previous block.

Slot 64 was restored to the factory block `02 01 00 1e` and read back on profiles 0 and 1
with both third-argument values. Transcripts: `slot64_after_opensnek.txt`, `slot64_listen.txt`,
`native_form.txt`, `profiles.txt`, `layer1.txt`, `after_powercycle.txt` and `restore64.txt`.

## Live-apply command (slot transaction IDs)

Same-value writes of device mode (`00:04`), poll rate (`00:05`) and active profile (`05:04`,
rejected with status `03`) did not make a stored side-button write take effect.

Sidearm (danscMax/Sidearm, `mouse_memory.rs` / `device_catalog.rs`, MIT) writes side buttons
`0x40`–`0x4B` with the same `02:0C` command, but puts a per-button "slot" value where the
transaction ID normally goes. Its table: `40→07 41→1C 42→1D 43→1E 44→00 45→01 46→02 47→03
48→08 49→04 4A→05 4B→06`.

`slot_path.txt`: the write `02:0C 01,40,00,02,02,00,68` sent with transaction ID `0x07` made side
button 1 send F13 (`68`) at once, with no power cycle. Restoring `02 01 00 1e` the same way made
it send `1` (`1e`) at once. The `0x1F` readback then showed the factory block on profiles 0 and 1.

OpenSnek now sends `02:0C` writes for slots 64–75 with these transaction IDs
(`DeviceProfile.usbButtonWriteTransactionIDs`).

## All side buttons (`side_all.txt`)

The probe wrote F13–F24 (`02 02 00 68`…`73`) to slots 64–75 with the slot transaction IDs. Pressing
the side buttons labelled 1–12 in order emitted `68`…`73` in order, so printed labels 1–12 map
straight to slots 64–75. Restoring the snapshot (64 = `a`, 68 = `w`, the rest factory) took effect
live: the next presses emitted `04 1f 20 21 1a 23 24 25 26 27 2d 2e`. All 12 slots read back
byte-identical to the snapshot.

## DPI, poll rate and sleep (`settings.txt`, `settings_fix.txt`)

| Setting | Changed to | Readback | Restored |
|---|---|---|---|
| DPI stages `04:06` (VARSTORE) | stage 2 = 800 | matches | yes |
| Current DPI `04:05` | 800 | matches | yes |
| Poll rate `00:05` | `02` (500 Hz) | matches | `01` (1000 Hz) |
| Idle time `07:03` | `0x0258` (600 s) | matches | `0x012C` (300 s) |

The first restore wrote the stages from the morning read instead of the snapshot taken right
before the test. `settings_fix.txt` rewrote the real pre-test state (active stage 1:
800/1000/1600/2000/6400) and read it back.

## Top DPI buttons (`dpi_buttons.txt`)

Factory blocks: slot 11 = `06 01 01`, slot 12 = `06 01 02` (both profiles). One press on the front
top button raised the active stage from 1 to 2 and one press on the rear button lowered it.
F13 written to slot 11 with transaction ID `0x1F` was emitted live, and `06 01 01` was restored
and read back. In the app, a key bound to "DPI Up" (slot 11) typed when the front top button was
pressed, which confirms slot 11 = front (stage up) and slot 12 = rear (stage down).

## Status

Receiver `0x00B4`, checked on hardware with restore:

- Side buttons 1–12 (slots 64–75): remap applies live through slot transaction IDs; checked with
  the probe on all 12 and through the app on slots 64 and 68. Keys typed in apps once
  Karabiner-Elements was removed.
- Top DPI buttons (slots 11/12): factory blocks read; slot 11 = front, slot 12 = rear; a slot 11
  remap applies live with `0x1F`. The profile exposes both with Default restore.
- DPI stages, current DPI, poll rate and idle time: write, readback and restore all pass.

Not checked: wheel and click remaps on this model,
persistence across a power cycle for these settings, Bluetooth (`0x00B5`).

## Keyboard chord and turbo check (app, receiver)

Done in the rebuilt app over the receiver:

- side button 2 was set to Keyboard Key C + Command
- side button 3 was set to Keyboard Key K with turbo

The owner reported that both worked in TextEdit: the Cmd+C chord copied and turbo repeated K.
The stored blocks and HID reports were not captured. The planned read of slots 65/66 and the 12-second input trace are archived in `chord_turbo.commands.txt`.
