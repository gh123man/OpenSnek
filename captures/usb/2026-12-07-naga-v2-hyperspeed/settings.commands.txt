#!/bin/zsh
cd "$(dirname "$0")/../../.."
P=OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe
OUT=captures/usb/2026-12-07-naga-v2-hyperspeed/settings.part
R(){ $P usb-raw "$@" --pid 0x00b4 2>&1 | grep response | cut -c1-140; }
STAGES_ORIG=01,02,05,01,01,90,01,90,00,00,02,03,e8,03,e8,00,00,03,06,40,06,40,00,00,04,0c,80,0c,80,00,00,05,19,00,19,00,00,00
STAGES_TEST=01,02,05,01,01,90,01,90,00,00,02,03,20,03,20,00,00,03,06,40,06,40,00,00,04,0c,80,0c,80,00,00,05,19,00,19,00,00,00
RD(){ echo "-- stages"; R --class 0x04 --cmd 0x86 --size 0x26 --args 01; echo "-- dpi"; R --class 0x04 --cmd 0x85 --size 0x07 --args 01; echo "-- poll"; R --class 0x00 --cmd 0x85 --size 0x01; echo "-- idle"; R --class 0x07 --cmd 0x83 --size 0x02; }
{
echo "== DPI buttons 11/12 (read only)"
for s in 0b 0c; do for p in 01 00; do echo "-- slot 0x$s profile $p"; R --class 0x02 --cmd 0x8C --size 0x0A --args $p,$s,00,00,00,00,00,00,00,00; done; done
echo "== BEFORE"; RD
echo "== WRITE stage2=800, dpi=800, poll=500Hz, idle=600s"
R --class 0x04 --cmd 0x06 --size 0x26 --args $STAGES_TEST
R --class 0x04 --cmd 0x05 --size 0x07 --args 01,03,20,03,20,00,00
R --class 0x00 --cmd 0x05 --size 0x01 --args 02
R --class 0x07 --cmd 0x03 --size 0x02 --args 02,58
echo "== AFTER WRITE"; RD
echo ">>> MUEVE EL MOUSE: DEBERIA IR MAS LENTO (8 s) <<<"; /bin/sleep 8
echo "== RESTORE"
R --class 0x04 --cmd 0x06 --size 0x26 --args $STAGES_ORIG
R --class 0x04 --cmd 0x05 --size 0x07 --args 01,03,e8,03,e8,00,00
R --class 0x00 --cmd 0x05 --size 0x01 --args 01
R --class 0x07 --cmd 0x03 --size 0x02 --args 01,2c
echo "== AFTER RESTORE"; RD
} 2>&1 | tee $OUT
mv $OUT captures/usb/2026-12-07-naga-v2-hyperspeed/settings.txt
echo ">>> LISTO <<<"
