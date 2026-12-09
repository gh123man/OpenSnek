#!/bin/zsh
cd "$(dirname "$0")/../../.."
P=OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe
OUT=captures/usb/2026-12-07-naga-v2-hyperspeed/native_form.part
{
echo "== write native-form keypad 8 on slot 64"
$P usb-button-set-raw --slot 64 --hex 02010060000000 --profile both --pid 0x00b4
echo "== readback"
$P usb-button-read --slot 64 --profile both --pid 0x00b4
echo ">>> PRESIONA EL BOTON LATERAL 1 VARIAS VECES (12 s) <<<"
$P usb-input-listen --pid 0x00b4 --duration 12 | grep "usage=0x01:0x06"
} 2>&1 | tee $OUT
mv $OUT captures/usb/2026-12-07-naga-v2-hyperspeed/native_form.txt
echo ">>> LISTO <<<"
