#!/bin/zsh
cd "$(dirname "$0")/../../.."
P=OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe
OUT=captures/usb/2026-12-07-naga-v2-hyperspeed/restore64.part
{
for prof in 01 00; do for hs in 01 00; do
  echo "== restore profile $prof slot 64 layer $hs -> 02 01 00 1e"
  $P usb-raw --class 0x02 --cmd 0x0C --size 0x0A --args $prof,40,$hs,02,01,00,1e,00,00,00 --pid 0x00b4 | grep response
done; done
for prof in 00 01; do for hs in 00 01; do
  echo "== read profile $prof layer $hs"
  $P usb-raw --class 0x02 --cmd 0x8C --size 0x0A --args $prof,40,$hs,00,00,00,00,00,00,00 --pid 0x00b4 | grep response
done; done
} 2>&1 | cut -c1-70 | tee $OUT
mv $OUT captures/usb/2026-12-07-naga-v2-hyperspeed/restore64.txt
