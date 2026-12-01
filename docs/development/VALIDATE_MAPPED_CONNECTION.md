# Validate a mapped connection

A † in the README means OpenSnek has a mapping for that connection and needs results from
someone who owns the device. A report on even one control is useful. Pick your model and
connection in the [device support matrix](../DEVICE_SUPPORT.md) to see which features need testing.

## What to test

1. Connect through the marked cable, dongle, or Bluetooth connection. Confirm OpenSnek detects
   the device. Record the exact model and edition, connection, vendor and product IDs, macOS
   version, and OpenSnek version or commit. Include firmware and side plate if applicable.
2. Before changing a setting, use the exact device ID and save its original settings in a
   recovery journal. The hardware guide covers device discovery, selecting a matching test,
   and recovery. Stop the app and service before running Bluetooth probes.
   [Safe hardware validation](VALIDATION.md#safe-hardware-validation)
3. Pick a mapped control and make one reversible change. Read the value back from the device,
   check its physical behavior where observable, then restore the original and read it back again.
   Record what happened at each step.

| Control | What to confirm |
|---|---|
| DPI stages | Change one stage, select it, and confirm the mouse sensitivity changes. Read back the active stage and its DPI. |
| Buttons | Temporarily remap one identified button. Press it, confirm the assigned action, and verify its original action returns after restore. |
| Lighting | Change one zone’s color or brightness. Check the actual LED as well as the device readback. |
| Polling rate or sleep timeout | Change between two offered values and read back the selected value. A polling-rate readback confirms the setting. Measuring the actual report frequency is a separate test. |

## Open a validation PR

Open a pull request against `main` titled, for example, **Validate Basilisk V3 wired USB DPI stages**.
A validation-only PR can contain evidence and documentation without app code.
[Open a pull request](https://github.com/gh123man/OpenSnek/compare)

- Add a short report and redacted transcripts under `captures/usb/` or `captures/ble/`.
  Include the device details, steps, original and changed readbacks, physical observations and
  restore result. Mark each check **pass**, **fail**, or **skipped**. Remove serial numbers and
  personal profile names before publishing.
- Add or update the matching profile and transport in the [validation manifest](device-validation.json).
  Use `contributor_validated` for the features you confirmed, with your credit and the
  repo-relative evidence path. Use the limitations field to identify the tested product ID and
  any untested controls when cable and dongle share a profile.
- Update the [feature matrix](../DEVICE_SUPPORT.md) with **Contributor validated** for the tested
  scope. Reserve **Validated** for maintainer hardware results. A single-feature result can update
  its feature row. When the evidence supports updating the overall connection row, also remove
  the † from that connection’s icon in the [README](../../README.md). Keep other untested
  connections marked.
- Run `./OpenSnek/scripts/check_device_validation.sh` from the repo root. In the PR description,
  link the report and list what passed, what failed, and what still needs testing.
