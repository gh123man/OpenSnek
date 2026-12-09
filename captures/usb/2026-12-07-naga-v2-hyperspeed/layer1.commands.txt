#!/bin/zsh
cd "$(dirname "$0")/../../.."
P=OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe
OUT=captures/usb/2026-12-07-naga-v2-hyperspeed/layer1.part
{
for prof in 01 00; do
  echo "== write profile $prof slot 64 layer 01 -> 02 01 00 60"
  $P usb-raw --class 0x02 --cmd 0x0C --size 0x0A --args $prof,40,01,02,01,00,60,00,00,00 --pid 0x00b4 | grep response
done
for prof in 00 01; do for hs in 00 01; do
  echo "== read profile $prof layer $hs"
  $P usb-raw --class 0x02 --cmd 0x8C --size 0x0A --args $prof,40,$hs,00,00,00,00,00,00,00 --pid 0x00b4 | grep response
done; done
echo ">>> PRESIONA EL BOTON LATERAL 1 VARIAS VECES (12 s) <<<"
$P usb-input-listen --pid 0x00b4 --duration 12 | grep "usage=0x01:0x06" | grep -v "00 00 00 00 00 00 00 00"
} 2>&1 | cut -c1-90 | tee $OUT
mv $OUT captures/usb/2026-12-07-naga-v2-hyperspeed/layer1.txt
echo ">>> LISTO <<<"
