#!/bin/zsh
cd "$(dirname "$0")/../../.."
P=OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe
OUT=captures/usb/2026-12-07-naga-v2-hyperspeed/apply_candidates.part
L(){ echo ">>> PRESIONA EL BOTON LATERAL 1 (6 s) <<<"; $P usb-input-listen --pid 0x00b4 --duration 6 2>&1 | grep "usage=0x01:0x06" | grep report | grep -v "00 00 00 00 00 00 00 00" | awk '{print "key", $(NF-5)}' | sort | uniq -c; echo "--- suelta ---"; /bin/sleep 2; }
R(){ $P usb-raw "$@" --pid 0x00b4 2>&1 | grep response | cut -c1-60; }
{
echo "== baseline (stored 1e, live expected 60)"; L
echo "== candidate 1: device mode write 00:04 00,00 (same value)"; R --class 0x00 --cmd 0x04 --size 0x02 --args 00,00; L
echo "== candidate 2: poll rate write 00:05 01 (same value)"; R --class 0x00 --cmd 0x05 --size 0x01 --args 01; L
echo "== candidate 3: active profile write 05:04 01"; R --class 0x05 --cmd 0x04 --size 0x01 --args 01; L
echo "== final mode/poll"; R --class 0x00 --cmd 0x84 --size 0x02; R --class 0x00 --cmd 0x85 --size 0x01
} 2>&1 | tee $OUT
mv $OUT captures/usb/2026-12-07-naga-v2-hyperspeed/apply_candidates.txt
echo ">>> LISTO <<<"
