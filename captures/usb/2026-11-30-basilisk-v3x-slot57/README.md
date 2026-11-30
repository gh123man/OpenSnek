# Basilisk V3 X HyperSpeed: Hypershift / Sniper is slot 57

- Device: Basilisk V3 X HyperSpeed on the HyperSpeed receiver, `1532:00B9`, firmware `0x02114000`.
- Date: 2026-11-30, OpenSnekProbe built from v1.5.1-rc.2.
- Starting state: Synapse on Windows had set the button to keyboard `C`.

## Findings

1. `usb-button-inventory` (`0x02:0x84`) lists slots `1,2,3,4,5,96,57,9,10`. Slot 57 (`0x39`) is the only one the V3 X profile did not use.
2. Slot 57 reads back `02 02 00 06 …`, which is keyboard `C`. That matches the Synapse setting, so slot 57 is the Hypershift / Sniper button.
3. Slots 6 and 15 return `read_failed` (status `0x03`).
4. `slot57-write-roundtrip.txt`: keyboard `D`, then the factory Hypershift block `0C 01 39`, then the original `C`. Each write read back exactly on profiles 0 and 1. The final state matches the starting state.

`0C 01 39` matches the factory block OpenSnek already ships for slot 57 on the Basilisk V4 and Naga V3 Pro. It has been written and read back on the V3 X. Whether it physically acts as Hypershift on the V3 X still needs a press test.

## Synapse layer flag

`synapse-profile1-raw-button-reads.txt` holds raw replies for every button. Body buttons store layer flag `1` at byte 10, while slot 57 stores `0`. The v1.5.1-rc.2 decoder showed those body buttons as Left Click. This change reads the block at byte 11 whenever the data size is `0x0A`.

## In-app check

From the app built with this change, the Hypershift / Sniper key was changed C → D → C. The probe confirmed each write on both layers, and `app-remap-final-state.txt` shows every button back at its starting value.

## Physical press test (no Synapse, macOS)

With slot 57 set to keyboard C, each press of the Hypershift / Sniper button sends a keyboard report `00 00 06 …` on the `0x01:0x06` interface, then a release `00 00 00 …`. Typing confirmed a `c` per press. The firmware honors the slot-57 binding on its own. So on this unit the remap works without Synapse running (see issue #116). See `press-test-keyC.txt` (trimmed to the device header and keyboard-interface reports; mouse-movement reports removed).

## Bluetooth (`068E:00BA`)

- Before any Bluetooth write, the USB-written key C was already typed over Bluetooth, so the receiver and Bluetooth share the slot-57 binding.
- From the app over Bluetooth: Keyboard Key D (`01 39 00 02 02 00 07 00 00 00` on key `08 04 01 39`) was written and press-validated as `d`, then C was restored the same way.
- The app has no Bluetooth button readback on this device, so validation was by physical press.
- Default over Bluetooth now writes `01 39 00 0C 01 39 …`. Before this change it would have written the no-op mouse action `01 39 00 01 00 …`.
