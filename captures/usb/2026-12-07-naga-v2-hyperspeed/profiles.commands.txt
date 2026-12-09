#!/bin/zsh
cd "$(dirname "$0")/../../.."
P=OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe
OUT=captures/usb/2026-12-07-naga-v2-hyperspeed/profiles.part
{
for prof in 00 01 02 03 04 05; do for hs in 00 01; do
  echo "== profile $prof slot 64 hypershift $hs"
  $P usb-raw --class 0x02 --cmd 0x8C --size 0x0A --args $prof,40,$hs,00,00,00,00,00,00,00 --pid 0x00b4 | grep response
done; done
echo "== active profile 05:84 / 05:82 / 05:8a"
$P usb-raw --class 0x05 --cmd 0x84 --size 0x01 --pid 0x00b4 | grep response
$P usb-raw --class 0x05 --cmd 0x82 --size 0x01 --pid 0x00b4 | grep response
$P usb-raw --class 0x05 --cmd 0x8A --size 0x01 --pid 0x00b4 | grep response
for txn in 0x3F 0xFF 0x9F; do
  echo "== txn $txn profile 01 slot 64"
  $P usb-raw --class 0x02 --cmd 0x8C --size 0x0A --args 01,40,00,00,00,00,00,00,00,00 --txn $txn --pid 0x00b4 | grep response
done
} 2>&1 | cut -c1-80 | tee $OUT
mv $OUT captures/usb/2026-12-07-naga-v2-hyperspeed/profiles.txt
