# Naga V2 HyperSpeed Bluetooth discovery (2026-12-07)

Device: Razer Naga V2 HyperSpeed over Bluetooth Low Energy.
macOS HID identity: vendor `0x068E`, product `0x00B5`, name "Naga V2 HS", usage `0x01:0x02`.
Receiver identity and USB findings: `captures/usb/2026-12-07-naga-v2-hyperspeed/`.

Collected with `read_only.commands.txt` and `read_only_2.commands.txt` (reads only, no writes). OpenSnek
was not running. Raw output: `read_only.txt`, `read_only_2.txt`.

| Key | Result |
|---|---|
| Firmware `00 81 00 00` | `01 01 00 00` (1.1); the first read timed out, the retry answered |
| Serial `00 82 00 00` | no payload |
| Battery status `05 80 00 01` | `01` on an AA cell (not a charging signal) |
| Battery raw `05 81 00 01` | `ff`, byte-scaled (100 %) |
| Power `07 80` / `07 81` | no payload |
| Profile inventory `03 80 00 00` | `01` |
| Active target `03 82 00 00` | `01` (live projection) |
| DPI live table `0B 84 01 00` | active 2 of 5: 400, 1000, 1600, 2000, 6400 (little-endian X/Y) |
| DPI hardware `0B 81/82/83 00 00` | 1000 scalar, same five stages, token `02` |
| Lighting `10 83/85 00 04` | no payload: no lighting |
| Buttons `08 84 01 <slot>` | no payload on any of the 21 slots |
| Buttons `08 84 00 <slot>` | answer; the same blocks as the receiver |

Button reads on target 0 (hardware-active), from `read_only_2.txt`:

- slot 1 `01 01 01`, slot 11 `06 01 01`, slot 52 `0e 01 68 00 14`, slot 75 `02 01 00 2e`
- slot 64 interleaves the current `02 02 00 04` (key A, written through the receiver earlier
  that day) with the factory `02 01 00 1e`

So button bindings live in one memory shared by the receiver and Bluetooth. The DPI tables
are separate: the receiver's stage 1 was 800 at the time, Bluetooth's was 400.

## OpenSnek profile

`DeviceProfiles.nagaV2HyperspeedBluetooth` (`068E:00B5`) reuses the receiver's button layout,
declares no lighting, uses the Naga byte-scaled Bluetooth battery, and reports the AA cell as
never charging (status `01` would otherwise show as charging).

## App check

With the mouse on Bluetooth, the rebuilt app showed the Naga V2 HyperSpeed and the owner
reported that it works. They were asked to check the battery (100 %, not charging), a side
button 1 remap typed in TextEdit, and a DPI stage change. Their reply ("aparece y funciona")
did not report each check separately. The probe did not verify the app's Bluetooth writes.

Not checked: whether `08 04 01 <slot>` writes apply live in every case, top DPI button
remaps over Bluetooth, stale-response behaviour, sleep and reconnect.
