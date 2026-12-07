#!/bin/zsh
cd "$(dirname "$0")/../../.."
P=OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe
OUT=captures/usb/2026-12-07-naga-v2-hyperspeed/chord_turbo.part
R(){ $P usb-raw "$@" --pid 0x00b4 2>&1 | grep response | cut -c1-80; }
{
for s in 41 42; do
  echo "== slot 0x$s (perfil 1, luego perfil 0)"
  R --class 0x02 --cmd 0x8C --size 0x0A --args 01,$s,00,00,00,00,00,00,00,00
  R --class 0x02 --cmd 0x8C --size 0x0A --args 00,$s,00,00,00,00,00,00,00,00
done
echo ">>> PRESIONA 3 VECES EL LATERAL 2 Y LUEGO MANTEN EL LATERAL 3 UNOS 2 SEGUNDOS (tienes 12 s) <<<"
$P usb-input-listen --pid 0x00b4 --duration 12 2>&1 | grep "usage=0x01:0x06" | grep report | awk '{print "mod=" $(NF-7), "key=" $(NF-5)}' | sort | uniq -c
} 2>&1 | tee $OUT
mv $OUT captures/usb/2026-12-07-naga-v2-hyperspeed/chord_turbo.txt
echo ">>> LISTO <<<"
