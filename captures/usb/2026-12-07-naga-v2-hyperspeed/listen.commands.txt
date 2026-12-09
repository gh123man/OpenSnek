#!/bin/zsh
cd "$(dirname "$0")/../../.."
echo ">>> PRESIONA EL BOTON LATERAL 1 VARIAS VECES (15 s) <<<"
OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe usb-input-listen --pid 0x00b4 --duration 15 2>&1 | tee captures/usb/2026-12-07-naga-v2-hyperspeed/slot64_listen.part
mv captures/usb/2026-12-07-naga-v2-hyperspeed/slot64_listen.part captures/usb/2026-12-07-naga-v2-hyperspeed/slot64_listen.txt
echo ">>> LISTO <<<"
