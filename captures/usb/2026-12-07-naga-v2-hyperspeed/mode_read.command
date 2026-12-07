#!/bin/zsh
cd "$(dirname "$0")/../../.."
P=OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe
$P usb-raw --class 0x00 --cmd 0x84 --size 0x02 --pid 0x00b4 2>&1 | grep response | cut -c1-60 > captures/usb/2026-12-07-naga-v2-hyperspeed/mode_after_powercycle.part
mv captures/usb/2026-12-07-naga-v2-hyperspeed/mode_after_powercycle.part captures/usb/2026-12-07-naga-v2-hyperspeed/mode_after_powercycle.txt
