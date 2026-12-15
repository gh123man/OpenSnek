# Basilisk V3 26K wired USB DPI check

[KokaneeYYZ](https://github.com/KokaneeYYZ) tested the RZ01-0400 (`1532:0099`)
with OpenSnek 1.6.0. See the [test setup](test-dpi-stage-changes.md) and
[log excerpts](test-log-outputs.md).

| Check | Result | Evidence |
|---|---|---|
| Change active stage 3 from 1500 to 1300 DPI | Pass | The app showed stage 3 at 1500 before the edit. A passive USB event then reported 1300 on both axes. |
| Restore stage 3 to 1500 DPI | Pass | A [later USB report](test-log-outputs.md#follow-up-usb-report-at-1500-dpi) from the same mouse confirmed 1500 DPI on both axes with stage 3 active. |
| Polling rate and other controls | Skipped | This check covered only the DPI edit. |

The follow-up confirms the restored value. The logs do not establish when it took effect.
