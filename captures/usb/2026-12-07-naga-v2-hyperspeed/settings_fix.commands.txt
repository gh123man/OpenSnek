#!/bin/zsh
cd "$(dirname "$0")/../../.."
P=OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe
OUT=captures/usb/2026-12-07-naga-v2-hyperspeed/settings_fix.part
R(){ $P usb-raw "$@" --pid 0x00b4 2>&1 | grep response | cut -c1-140; }
{
echo "== restore user's pre-test stages: active 1, 800/1000/1600/2000/6400, dpi 800"
R --class 0x04 --cmd 0x06 --size 0x26 --args 01,01,05,01,03,20,03,20,00,00,02,03,e8,03,e8,00,00,03,06,40,06,40,00,00,04,07,d0,07,d0,00,00,05,19,00,19,00,00,00
R --class 0x04 --cmd 0x05 --size 0x07 --args 01,03,20,03,20,00,00
echo "== readback"
R --class 0x04 --cmd 0x86 --size 0x26 --args 01
R --class 0x04 --cmd 0x85 --size 0x07 --args 01
} 2>&1 | tee $OUT
mv $OUT captures/usb/2026-12-07-naga-v2-hyperspeed/settings_fix.txt
