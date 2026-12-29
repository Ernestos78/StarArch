#!/bin/sh
# Exercise stararch-charge against a fake sysfs.
set -eu
S=$(mktemp -d); trap 'rm -rf "$S"' EXIT
C=$S/class/power_supply/max77705-charger; B=$S/class/power_supply/bat
M=$S/bus/i2c/drivers/s9p-max77705-muic/0-0025
mkdir -p "$C" "$B" "$M"
touch "$C/input_current_limit" "$C/constant_charge_current" "$C/charge_behaviour"
echo Battery > "$B/type"; echo USB > "$C/type"
run() { echo "$1" > "$M/charger_type"; echo "$2" > "$B/temp"; SYS=$S CONF=/dev/null sh rootfs/overlay/usr/local/sbin/stararch-charge once; }
is() { [ "$(cat "$C/$1")" = "$2" ] || { echo "FAIL $3: $1=$(cat "$C/$1") want $2"; exit 1; }; }
run dcp 300; is constant_charge_current 1500000 "wall charger"; is charge_behaviour auto "wall charger"
run dcp 410; is constant_charge_current 1000000 "warm"
run dcp 460; is charge_behaviour inhibit-charge "hot"
run dcp -10; is charge_behaviour inhibit-charge "frozen"
run sdp 300; is input_current_limit 500000 "PC port"
run dcp 9999; is constant_charge_current 1000000 "no temperature reading"
echo "charge tests OK"
