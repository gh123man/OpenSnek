#!/bin/zsh
cd "$(dirname "$0")/../../.."
P=OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe
OUT=captures/usb/2026-12-07-naga-v2-hyperspeed/side_all.part
SEQ(){ $P usb-input-listen --pid 0x00b4 --duration $1 2>&1 | grep "usage=0x01:0x06" | grep report | grep -v -E "(00 ){7}00$" | awk '{print $(NF-5)}' | uniq | tr '\n' ' '; echo; }
typeset -A ORIG
{
echo "== snapshot (profile 1)"
for s in {64..75}; do b=$($P usb-button-read --slot $s --profile both --pid 0x00b4 2>&1 | grep "^profile=1" | sed 's/.*block=\([0-9a-f]*\).*/\1/'); ORIG[$s]=$b; echo "slot $s $b"; done
echo "== write F13..F24 to slots 64..75"
k=0x68
for s in {64..75}; do $P usb-button-set-raw --slot $s --hex $(printf "020200%02x000000" $k) --profile both --pid 0x00b4 >/dev/null 2>&1 || echo "write fail $s"; k=$((k+1)); done
echo ">>> PRESIONA LOS BOTONES LATERALES 1 AL 12 EN ORDEN (25 s) <<<"
echo -n "keys: "; SEQ 25
echo "== restore snapshot"
for s in {64..75}; do $P usb-button-set-raw --slot $s --hex ${ORIG[$s]} --profile both --pid 0x00b4 >/dev/null 2>&1 || echo "restore fail $s"; done
echo ">>> OTRA VEZ: PRESIONA LOS BOTONES LATERALES 1 AL 12 EN ORDEN (25 s) <<<"
echo -n "keys: "; SEQ 25
echo "== readback"
for s in {64..75}; do b=$($P usb-button-read --slot $s --profile both --pid 0x00b4 2>&1 | grep "^profile=1" | sed 's/.*block=\([0-9a-f]*\).*/\1/'); [ "$b" = "${ORIG[$s]}" ] && echo "slot $s OK $b" || echo "slot $s MISMATCH $b expected ${ORIG[$s]}"; done
} 2>&1 | tee $OUT
mv $OUT captures/usb/2026-12-07-naga-v2-hyperspeed/side_all.txt
echo ">>> LISTO <<<"
