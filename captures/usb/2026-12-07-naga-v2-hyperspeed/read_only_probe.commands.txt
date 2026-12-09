#!/bin/zsh
# Read-only discovery for Razer Naga V2 HyperSpeed receiver (1532:00B4). No writes.
cd "$(dirname "$0")/../../.."
P=OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe
OUT=captures/usb/2026-12-07-naga-v2-hyperspeed/read_only.txt
{
r(){ echo "== $*"; $P "$@" --pid 0x00b4 2>&1; echo; }
r usb-info
r usb-raw --class 0x00 --cmd 0x81 --size 0x02            # firmware
r usb-raw --class 0x00 --cmd 0x84 --size 0x01            # device mode
r usb-raw --class 0x07 --cmd 0x80 --size 0x02            # battery level
r usb-raw --class 0x07 --cmd 0x84 --size 0x02            # charging
r usb-raw --class 0x07 --cmd 0x83 --size 0x02            # idle time
r usb-raw --class 0x00 --cmd 0x85 --size 0x01            # poll rate
r usb-raw --class 0x00 --cmd 0xC0 --size 0x01            # poll rate v2
r usb-raw --class 0x04 --cmd 0x85 --size 0x07 --args 01  # current DPI
r usb-raw --class 0x04 --cmd 0x86 --size 0x26 --args 01  # DPI stages
r usb-raw --class 0x0F --cmd 0x84 --size 0x03 --args 01,00,00  # brightness (expect reject: no RGB)
r usb-button-inventory
r usb-profile-active-read
for s in 1 2 3 4 5 9 10 14 52 53 64 65 66 67 68 69 70 71 72 73 74 75; do r usb-button-read --slot $s --profile both; done
} | tee "$OUT"
echo "Saved to $OUT"
