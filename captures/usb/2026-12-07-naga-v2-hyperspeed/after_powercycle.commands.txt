#!/bin/zsh
cd "$(dirname "$0")/../../.."
P=OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe
OUT=captures/usb/2026-12-07-naga-v2-hyperspeed/after_powercycle.part
echo ">>> EN 3 SEGUNDOS: PRESIONA EL BOTON LATERAL 1 VARIAS VECES (15 s) <<<"; /bin/sleep 3; echo ">>> AHORA <<<"
$P usb-input-listen --pid 0x00b4 --duration 15 2>&1 | grep "usage=0x01:0x06" | cut -c1-110 | tee $OUT
mv $OUT captures/usb/2026-12-07-naga-v2-hyperspeed/after_powercycle.txt
echo ">>> LISTO <<<"
