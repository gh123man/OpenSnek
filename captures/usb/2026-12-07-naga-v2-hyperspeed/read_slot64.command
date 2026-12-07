#!/bin/zsh
cd "$(dirname "$0")/../../.."
OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe usb-button-read --slot 64 --profile both --pid 0x00b4 2>&1 | tee captures/usb/2026-12-07-naga-v2-hyperspeed/slot64_after_opensnek.txt
