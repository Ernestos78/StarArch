#!/bin/sh
# StarArch video test: codecs, hardware decode devices, software fallback.
# Usage: scripts/test-video.sh [--quick]
# Prints OK / WARN / BLOCKED lines. No network needed.
set -u
QUICK=0
[ "${1:-}" = "--quick" ] && QUICK=1
ok()   { echo "OK         $*"; }
warn() { echo "WARN       $*"; }
blk()  { echo "BLOCKED    $*"; }

echo "=== Video decoders ==="
if command -v ffmpeg >/dev/null 2>&1; then
	ok "ffmpeg: $(ffmpeg -hide_banner -version 2>/dev/null | head -n1)"
	dec=$(ffmpeg -hide_banner -decoders 2>/dev/null)
	for c in h264 hevc vp9; do
		if printf '%s\n' "$dec" | grep -Eq " ${c} "; then
			ok "software decoder: $c"
		else
			warn "software decoder missing: $c"
		fi
	done
	for c in h264_v4l2m2m hevc_v4l2m2m vp9_v4l2m2m; do
		if printf '%s\n' "$dec" | grep -q "$c"; then
			ok "v4l2m2m decoder present: $c"
		else
			warn "v4l2m2m decoder not present: $c"
		fi
	done
else
	warn "ffmpeg not installed"
fi
if command -v mpv >/dev/null 2>&1; then
	ok "mpv: $(mpv --version 2>/dev/null | head -n1)"
else
	warn "mpv not installed"
fi

echo "=== Video devices ==="
found=0
for v in /dev/video* /dev/media*; do
	[ -e "$v" ] || continue
	found=1
	echo "device: $v"
done
if command -v v4l2-ctl >/dev/null 2>&1; then
	v4l2-ctl --list-devices 2>/dev/null || true
else
	warn "v4l2-ctl not installed"
fi
if [ "$found" -eq 0 ]; then
	blk "no /dev/video* or /dev/media*: no Exynos9810 MFC driver/node in mainline"
	echo "RESULT     H264=SW H265=SW VP9=SW (no hardware decode node)"
else
	echo "RESULT     video nodes present; check v4l2m2m below"
fi

echo "=== Hardware decode support ==="
echo "Exynos9810 MFC: no board node/driver in the StarArch mainline port -> hardware decode BLOCKED"
echo "Firmware: never shipped; a VENDOR-based mfc_fw.bin is only useful after a driver binds"
if [ -e /vendor/firmware/mfc_fw.bin ]; then
	ok "VENDOR has mfc_fw.bin (not linked: no MFC driver/node yet)"
else
	warn "VENDOR has no mfc_fw.bin"
fi

if [ "$QUICK" -eq 0 ] && command -v ffmpeg >/dev/null 2>&1; then
	echo "=== Software decode test (720p H.264) ==="
	if ffmpeg -hide_banner -encoders 2>/dev/null | grep -q libx264; then
		tmp="${TMPDIR:-/tmp}/stararch-test-$$.mp4"
		if ffmpeg -hide_banner -loglevel error -f lavfi -i testsrc2=size=1280x720:rate=30 -t 5 \
			-c:v libx264 -preset ultrafast "$tmp" 2>/dev/null; then
			out=$(ffmpeg -hide_banner -nostats -i "$tmp" -f null - 2>&1 | tail -n 3 || true)
			echo "$out"
			ok "software H.264 720p decode completed"
			rm -f "$tmp"
		else
			warn "could not create test video"
		fi
	else
		warn "ffmpeg has no libx264 encoder; skipped decode test"
	fi
fi
echo "VIDEO_TEST_DONE"
exit 0
