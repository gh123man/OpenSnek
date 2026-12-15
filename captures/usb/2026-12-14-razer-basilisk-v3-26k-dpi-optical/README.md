# Basilisk V3 26K wired USB DPI check

[KokaneeYYZ](https://github.com/KokaneeYYZ) tested the RZ01-0400 (`1532:0099`)
with OpenSnek 1.6.0. See the [test setup](test-dpi-stage-changes.md) and
[original log excerpts](test-log-outputs.md).

| Check | Result | Evidence |
|---|---|---|
| Change active stage 3 from 1500 to 1300 DPI | Pass | The app showed stage 3 at 1500 before the edit. A passive USB event then reported 1300 on both axes. |
| Restore stage 3 to 1500 DPI | Pass reported by contributor | The app projected 1500 DPI. The capture ends before a device readback confirms the restore. |
| Physical sensitivity and restore readback | Unconfirmed | No physical observations or post-restore USB report were supplied. |
| Polling rate and other controls | Skipped | This check covered only the DPI edit. |
