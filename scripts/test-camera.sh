#!/bin/sh
# StarArch camera + flash/torch test.
# Main camera, selfie camera and camera flash on star2lte need the Samsung
# FIMC-IS/CSIS camera stack and proprietary sensor/ISP firmware. Mainline has
# no usable Exynos9810 FIMC-IS driver, so CAMERA is BLOCKED_BY_BLOB and
# BLOCKED_BY_NO_MAINLINE_DRIVER. No blob is added. Torch can work only if a
# LED class device (something ending in ":torch") appears.
# Env: STARARCH_DEV_ROOT (default /dev), STARARCH_LED_ROOT (default /sys/class/leds)
set -u
DEV="${STARARCH_DEV_ROOT:-/dev}"
LEDROOT="${STARARCH_LED_ROOT:-/sys/class/leds}"
status=0

echo "=== Media nodes ==="
media=0
for d in "$DEV"/media* "$DEV"/video*; do
	[ -e "$d" ] || continue
	media=$((media + 1))
	echo "OK         $d"
done
[ "$media" -eq 0 ] && echo "MISSING    no /dev/video* or /dev/media*"

echo "=== libcamera ==="
cam=0
for c in libcamera-hello cam; do
	if command -v "$c" >/dev/null 2>&1; then
		cam=1
		echo "command: $c"
		if [ "$c" = libcamera-hello ]; then
			libcamera-hello --list-cameras 2>&1 | head -n 40 || true
		else
			"$c" --list 2>&1 | head -n 40 || true
		fi
	fi
done
[ "$cam" -eq 0 ] && echo "MISSING    libcamera userspace tools not installed"

echo "=== Flash / torch LEDs ==="
torch=0
for led in "$LEDROOT"/*:torch "$LEDROOT"/*flash*; do
	[ -e "$led" ] || continue
	torch=1
	echo "OK         $led brightness=$(cat "$led/brightness" 2>/dev/null || echo '?')"
done
[ "$torch" -eq 0 ] && echo "MISSING    no LED torch/flash device"

if [ "$media" -eq 0 ] && [ "$cam" -eq 0 ]; then
	echo "RESULT     CAMERA=BLOCKED_BY_NO_MAINLINE_DRIVER+BLOCKED_BY_BLOB"
	status=0
elif [ "$torch" -eq 1 ]; then
	echo "RESULT     CAMERA=PARTIAL TORCH=UNVERIFIED"
else
	echo "RESULT     CAMERA=UNVERIFIED TORCH=UNVERIFIED"
fi
exit "$status"
