#!/bin/zsh
# Second read-only BLE pass: button read variants, longer timeouts, HID identity. No writes.
cd "$(dirname "$0")/../../.."
P=OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe
N="Naga V2 HS"
echo "Mouse en BLUETOOTH y OpenSnek cerrado. Presiona Enter."; read
pgrep -x OpenSnek >/dev/null && { osascript -e 'tell application id "io.opensnek.OpenSnek" to quit' >/dev/null 2>&1; /bin/sleep 2; pkill -x OpenSnek; /bin/sleep 1; }
OUT=captures/ble/2026-12-07-naga-v2-hyperspeed/read_only_2.part
RR(){ echo "== key $1 ($2)"; $P bt-raw-read --key $1 --name "$N" --timeout-ms ${3:-8000} 2>&1 | grep -v "^notify" | head -6; }
{
echo "== hid ids"; $P bt-profile-hid-watch --pid 0x00b5 --name "$N" --duration 1 2>&1 | head -8
RR 00810000 firmware 10000
for t in 00 01 02; do RR 0884${t}40 "button-40 target $t"; done
RR 08840001 "button-01 target 00"
RR 0884000b "button-0b target 00"
RR 08840034 "button-34 target 00"
echo "== bt-profile-read (built-in decoder)"
$P bt-profile-read --stored-slots 1 --button-slots 1,11,52,64,75 --include-live-buttons on --name "$N" 2>&1 | grep -v "^notify" | head -40
} 2>&1 | tee $OUT
mv $OUT captures/ble/2026-12-07-naga-v2-hyperspeed/read_only_2.txt
echo ">>> LISTO <<<"
