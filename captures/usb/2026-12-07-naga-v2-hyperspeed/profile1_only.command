#!/bin/zsh
cd "$(dirname "$0")/../../.."
P=OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe
OUT=captures/usb/2026-12-07-naga-v2-hyperspeed/profile1_only.part
L(){ echo ">>> PRESIONA EL BOTON LATERAL 1 (8 s) <<<"; $P usb-input-listen --pid 0x00b4 --duration 8 2>&1 | grep "usage=0x01:0x06" | grep report | grep -v "00 00 00 00 00 00 00 00" | awk '{print "key", $(NF-5)}' | sort | uniq -c; echo "--- suelta ---"; /bin/sleep 2; }
R(){ $P usb-raw "$@" --pid 0x00b4 2>&1 | grep response | cut -c1-66; }
{
echo "== write PROFILE 1 ONLY slot 64 -> F13 (02 02 00 68)"; R --class 0x02 --cmd 0x0C --size 0x0A --args 01,40,00,02,02,00,68,00,00,00; L
echo "== restore PROFILE 1 ONLY slot 64 -> 1 (02 01 00 1e)"; R --class 0x02 --cmd 0x0C --size 0x0A --args 01,40,00,02,01,00,1e,00,00,00; L
echo "== readback p1 / p0"; R --class 0x02 --cmd 0x8C --size 0x0A --args 01,40,00,00,00,00,00,00,00,00; R --class 0x02 --cmd 0x8C --size 0x0A --args 00,40,00,00,00,00,00,00,00,00
} 2>&1 | tee $OUT
mv $OUT captures/usb/2026-12-07-naga-v2-hyperspeed/profile1_only.txt
echo ">>> LISTO <<<"
