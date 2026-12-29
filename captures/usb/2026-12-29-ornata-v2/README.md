# Ornata V2 validation (2026-12-29)

Device: Razer Ornata V2, USB `1532:025D`, macOS 27.2.
Firmware: `1.1` (`00:81` → `01 01`). Transaction ID `0x1F`.

Collected with `OpenSnekProbe`. The keyboard was read first (`read_only.txt`). Every write in `write_restore.txt` was then read back, and the original brightness and spectrum effect were restored.

| Control | Result |
|---|---|
| Brightness `0F:84/04`, LED `0x05` | 255 → 128 → 255, read back each time |
| Effects `0F:02`, LED `0x05` | static, off, wave, reactive, breathing (single, dual, random) and spectrum were accepted; each `0F:82` read returned the effect just written |

## Not checked

- Rendering was not recorded; the evidence is the write status and the effect-state read.
- Key remapping, the media keys, the wheel, the game-mode and macro LEDs, starlight and per-key frames.
- Poll-rate reads.
