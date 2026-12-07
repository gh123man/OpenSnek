#!/bin/zsh
cd "$(dirname "$0")/../../.."
P=OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe
OUT=captures/usb/2026-12-07-naga-v2-hyperspeed/live_mode00.part
L(){ $P usb-input-listen --pid 0x00b4 --duration $1 2>&1 | grep "usage=0x01:0x06" | grep report | grep -v "00 00 00 00 00 00 00 00" | awk '{print $(NF-5)}' | sort | uniq -c; }
{
echo "== mode"; $P usb-raw --class 0x00 --cmd 0x84 --size 0x02 --pid 0x00b4 | grep response | cut -c1-50
echo "== write slot 64 -> keypad 8 (02 01 00 60)"
$P usb-raw --class 0x02 --cmd 0x0C --size 0x0A --args 01,40,00,02,01,00,60,00,00,00 --pid 0x00b4 | grep response | cut -c1-60
$P usb-raw --class 0x02 --cmd 0x0C --size 0x0A --args 00,40,00,02,01,00,60,00,00,00 --pid 0x00b4 | grep response | cut -c1-60
echo ">>> ESCUCHA 1: PRESIONA EL BOTON LATERAL 1 (10 s) <<<"
L 10
echo "== restore slot 64 -> 1 (02 01 00 1e)"
$P usb-raw --class 0x02 --cmd 0x0C --size 0x0A --args 01,40,00,02,01,00,1e,00,00,00 --pid 0x00b4 | grep response | cut -c1-60
$P usb-raw --class 0x02 --cmd 0x0C --size 0x0A --args 00,40,00,02,01,00,1e,00,00,00 --pid 0x00b4 | grep response | cut -c1-60
echo ">>> ESCUCHA 2: PRESIONA EL BOTON LATERAL 1 OTRA VEZ (10 s) <<<"
L 10
echo "== mode"; $P usb-raw --class 0x00 --cmd 0x84 --size 0x02 --pid 0x00b4 | grep response | cut -c1-50
} 2>&1 | tee $OUT
mv $OUT captures/usb/2026-12-07-naga-v2-hyperspeed/live_mode00.txt
echo ">>> LISTO <<<"
