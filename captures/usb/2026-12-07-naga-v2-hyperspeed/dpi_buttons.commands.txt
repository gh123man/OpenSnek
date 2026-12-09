#!/bin/zsh
cd "$(dirname "$0")/../../.."
P=OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe
OUT=captures/usb/2026-12-07-naga-v2-hyperspeed/dpi_buttons.part
R(){ $P usb-raw "$@" --pid 0x00b4 2>&1 | grep response | cut -c1-70; }
ST(){ $P usb-raw --class 0x04 --cmd 0x86 --size 0x26 --args 01 --pid 0x00b4 2>&1 | grep response | awk '{print "active_stage=" $11}'; $P usb-raw --class 0x04 --cmd 0x85 --size 0x07 --args 01 --pid 0x00b4 2>&1 | grep response | awk '{print "dpi=0x" $11 $12}'; }
{
echo "== start"; ST
echo ">>> PRESIONA UNA VEZ EL BOTON DE DPI DE ADELANTE (tienes 6 s) <<<"; /bin/sleep 6; ST
echo ">>> PRESIONA UNA VEZ EL BOTON DE DPI DE ATRAS (tienes 6 s) <<<"; /bin/sleep 6; ST
echo "== write slot 11 -> F13 (02 02 00 68), txn 0x1f, profiles 1 and 0"
R --class 0x02 --cmd 0x0C --size 0x0A --args 01,0b,00,02,02,00,68,00,00,00
R --class 0x02 --cmd 0x0C --size 0x0A --args 00,0b,00,02,02,00,68,00,00,00
echo ">>> PRESIONA VARIAS VECES EL DE ADELANTE Y LUEGO EL DE ATRAS (12 s) <<<"
$P usb-input-listen --pid 0x00b4 --duration 12 2>&1 | grep "usage=0x01:0x06" | grep report | grep -v -E "(00 ){7}00$" | awk '{print "key", $(NF-5)}' | uniq -c
echo "== restore slot 11 -> 06 01 01"
R --class 0x02 --cmd 0x0C --size 0x0A --args 01,0b,00,06,01,01,00,00,00,00
R --class 0x02 --cmd 0x0C --size 0x0A --args 00,0b,00,06,01,01,00,00,00,00
R --class 0x02 --cmd 0x8C --size 0x0A --args 01,0b,00,00,00,00,00,00,00,00
R --class 0x02 --cmd 0x8C --size 0x0A --args 00,0b,00,00,00,00,00,00,00,00
echo "== stage after button presses"; ST
echo "== restore stage 1 / 800"
$P usb-raw --class 0x04 --cmd 0x06 --size 0x26 --args 01,01,05,01,03,20,03,20,00,00,02,03,e8,03,e8,00,00,03,06,40,06,40,00,00,04,07,d0,07,d0,00,00,05,19,00,19,00,00,00 --pid 0x00b4 >/dev/null 2>&1
$P usb-raw --class 0x04 --cmd 0x05 --size 0x07 --args 01,03,20,03,20,00,00 --pid 0x00b4 >/dev/null 2>&1
ST
} 2>&1 | tee $OUT
mv $OUT captures/usb/2026-12-07-naga-v2-hyperspeed/dpi_buttons.txt
echo ">>> LISTO <<<"
