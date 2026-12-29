#!/bin/sh
# StarArch sensor test: reads the standard Linux IIO sysfs interface.
# Usage: scripts/test-sensors.sh
# Env: STARARCH_IIO_ROOT (default /sys/bus/iio/devices)
#      STARARCH_SENSORS_STRICT=1 makes missing channels exit non-zero.
# The S9+ sensors are behind the BCM4775 sensor hub (no mainline driver yet),
# so on a real phone this script normally reports MISSING. That is expected.
set -u
ROOT="${STARARCH_IIO_ROOT:-/sys/bus/iio/devices}"
STRICT="${STARARCH_SENSORS_STRICT:-0}"
found=0
missing=0

read_channel() {
	# $1 = device dir, $2 = channel prefix (in_accel, in_anglvel, ...)
	dev=$1
	ch=$2
	vals=""
	for f in "$dev/${ch}_x_raw" "$dev/${ch}_y_raw" "$dev/${ch}_z_raw" \
		"$dev/${ch}_raw" "$dev/${ch}_input"; do
		[ -r "$f" ] || continue
		v=$(cat "$f" 2>/dev/null || true)
		[ -n "$v" ] && vals="$vals $(basename "$f")=$v"
	done
	if [ -n "$vals" ]; then
		printf 'OK         %s:%s%s\n' "$(cat "$dev/name" 2>/dev/null || basename "$dev")" "$ch" "$vals"
	else
		printf 'MISSING    %s:%s\n' "$(cat "$dev/name" 2>/dev/null || basename "$dev")" "$ch"
		missing=$((missing + 1))
	fi
}

for dev in "$ROOT"/iio:device*; do
	[ -d "$dev" ] || continue
	found=$((found + 1))
	echo "=== IIO device: $(basename "$dev") name=$(cat "$dev/name" 2>/dev/null || echo unknown) ==="
	for ch in in_accel in_anglvel in_magn in_illuminance in_proximity in_pressure; do
		read_channel "$dev" "$ch"
	done
done

if [ "$found" -eq 0 ]; then
	echo "MISSING    no IIO devices under $ROOT"
	exit 0
fi
echo "IIO devices: $found, missing channels: $missing"
if [ "$STRICT" = 1 ] && [ "$missing" -gt 0 ]; then
	exit 1
fi
exit 0
