#!/bin/zsh
# Read-only BLE discovery for Razer Naga V2 HyperSpeed (068E:00B5, "Naga V2 HS"). No writes.
cd "$(dirname "$0")/../../.."
P=OpenSnek/.build/arm64-apple-macosx/debug/OpenSnekProbe
N="Naga V2 HS"
echo "1) Cambia el interruptor de abajo del mouse a BLUETOOTH y muevelo para que se conecte."
echo "2) Cierra OpenSnek desde su icono en la barra de menu (Quit)."
echo "Luego presiona Enter aqui."; read
osascript -e 'tell application id "io.opensnek.OpenSnek" to quit' >/dev/null 2>&1; /bin/sleep 2; pkill -x OpenSnek 2>/dev/null; /bin/sleep 1
pgrep -x OpenSnek >/dev/null && echo "AVISO: OpenSnek sigue abierto"
OUT=captures/ble/2026-12-07-naga-v2-hyperspeed/read_only.part
RR(){ echo "== key $1 ($2)"; $P bt-raw-read --key $1 --name "$N" --timeout-ms 4000 2>&1 | grep -v "^notify" | head -6; }
{
echo "== bt-info"; $P bt-info 2>&1
echo "== hid ids"; $P bt-profile-hid-watch --name "$N" --duration 1 2>&1 | head -8
RR 00810000 firmware
RR 00820000 serial
RR 05800001 battery-status
RR 05810001 battery-raw
RR 07800000 power-07-80
RR 07810000 power-07-81
RR 03800000 profile-inventory
RR 03820000 active-target
RR 0b840100 dpi-stages-live
RR 0b820000 dpi-stages-hw
RR 0b830000 dpi-token-hw
RR 0b810000 dpi-scalar-hw
RR 10850004 brightness-logo
RR 10830004 lighting-logo
for s in 01 02 03 09 0a 0b 0c 34 35 40 41 42 43 44 45 46 47 48 49 4a 4b; do RR 088401$s button-$s; done
} 2>&1 | tee $OUT
mv $OUT captures/ble/2026-12-07-naga-v2-hyperspeed/read_only.txt
echo ">>> LISTO. Puedes regresar el mouse al receptor cuando quieras. <<<"
