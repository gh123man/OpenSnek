# DeathAdder Essential (2021) wired USB, 2026-12-16

Contributor [Timor88](https://github.com/Timor88) tested one wired Razer DeathAdder Essential on macOS, firmware 1.0,
VID/PID `1532:0098`. Serial number and host identifiers omitted.

## Read-only discovery

1. `hidutil list --matching '{"VendorID":5426}'` identified a mouse and two keyboard
   interfaces. IORegistry reported maximum feature sizes of 90, 1 and 0 bytes.
   `OpenSnekProbe usb-info --pid 0x0098` selected the mouse.
2. Before registration the installed 1.6.0 service logged two DPI stages and
   `USB telemetry is incomplete (missing lighting)` on the generic USB path.
3. The standalone probe lacked Input Monitoring. The user authorized the staged app.
   After `./run.sh --no-build`, the app reported a visible window and its service
   logged successful USB state reads. No missing-lighting warning recurred during the check.
4. Read-only service calls to `listDevices`, `usbControlAvailability` and `readState`
   returned the following selected fields, summarized from the app response.

```text
profile_id       deathadder_essential_2021
availability     receiverPresentMouseReachable
firmware         1.0
dpi              (3600,3600)
dpi_stages       [(2600,2600),(3600,3600)]
active_stage     1 (zero based)
poll_rate        1000 Hz
led_value        255
```

The availability name is shared with receiver devices. This test used a cable.
Brightness is a register reading. DPI, polling rate and lighting writes were outside
the scope of this check.

## Button remapping

A local diagnostic build queried the inventory and recorded payload sizes and flags.
The staged app service provided the seven-byte blocks via `debugUSBReadButtonBinding`.
All requests below used transaction `FF`. The read request used layer zero.

```text
02:84 status 02   07 01 02 03 04 05 09 0A
02:8C size 0A     target slot flag class length data[5]

slot   flag   action (same on stored 01 and live 00)
01     01     01 01 01 00 00 00 00
02     01     01 01 02 00 00 00 00
03     01     01 01 03 00 00 00 00
04     01     01 01 04 00 00 00 00
05     00     02 02 00 .. 00 00 00  (custom key omitted)
09     01     01 01 09 00 00 00 00
0A     01     01 01 0A 00 00 00 00
```

With permission, a private journal captured slot 4 on both targets before changing it.
The test used the app's apply path on the exact discovered USB device ID. Each line
summarizes a separate read on both targets, stored first and live second.

| Slot 4 step | Flag | Seven-byte action on both targets |
|---|---|---|
| Original Back | 01 | `01 01 04 00 00 00 00` |
| Change to Right Click | 00 | `01 01 02 00 00 00 00` |
| Assign Back explicitly | 00 | `01 01 04 00 00 00 00` |
| Restore using Default | 01 | `01 01 04 00 00 00 00` |

The first restore reproduced the action but left flag zero. The initial build sent
flag one for Default and verified the flag and all seven bytes on both targets via
`02:8C`. An independent read confirmed the original actions for all seven slots.
The journal was marked restored.

## Restoring Forward over an existing keyboard binding

The app logged a failed Default write on slot 5. Separate reads of both targets
still showed the previous keyboard action. With user approval a second private
journal recorded the original blocks before the following comparison on that slot.

| Operation | Write byte 2 | Stored and live readback |
|---|---|---|
| Initial Default | 01 | Original keyboard action, verification failed |
| Explicit Mouse Forward | 00 | `01 01 05 00 00 00 00` |
| Restore original keyboard action | 00 | Both original blocks verified |

The two Forward operations encoded the same seven action bytes. The earlier
slot 4 experiment had already written Back before changing the flag, so it
did not establish that flag one could replace an existing action. Primary
button writes now use zero for both explicit assignments and Default.

After verifying the restore, the user requested Forward as the final setting.
The corrected app's Default command replaced the keyboard action with
`01 01 05 00 00 00 00` on both targets. The same blocks were present after
restarting the app and service. All six other bindings matched the journal.

Writes to the other five slots, physical clicks, keyboard output and power-cycle
persistence remain unverified. The temporary diagnostic logging was removed.
