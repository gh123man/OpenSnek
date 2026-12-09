#!/bin/zsh
cd "$(dirname "$0")/../../.."
P=OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe
OUT=captures/usb/2026-12-07-naga-v2-hyperspeed/app_test.part
{
for s in 64 68; do echo "== stored slot $s"; $P usb-button-read --slot $s --profile both --pid 0x00b4 2>&1 | grep profile; done
echo ">>> PRESIONA LOS BOTONES LATERALES 1 Y 5 (12 s) <<<"
$P usb-input-listen --pid 0x00b4 --duration 12 2>&1 | grep "usage=0x01:0x06" | grep report | grep -v -E "(00 ){7}00$" | sed 's/.*\(candidate\[[0-9]\]\).*report/\1 report/' | sort | uniq -c
} 2>&1 | tee $OUT
mv $OUT captures/usb/2026-12-07-naga-v2-hyperspeed/app_test.txt
echo ">>> LISTO <<<"
