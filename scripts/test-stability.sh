#!/bin/sh
# StarArch stability check: CPU governors, thermal zones, GPU, zram, oomd,
# kernel errors. Optional stress test: scripts/test-stability.sh --stress
# Env: STARARCH_TEST_ROOT (default empty = real /sys, /proc)
#      STARARCH_CPU_COUNT (default 8)
set -u
ROOT="${STARARCH_TEST_ROOT:-}"
STRESS=0
[ "${1:-}" = "--stress" ] && STRESS=1
FAIL=0
ok()   { echo "OK         $*"; }
warn() { echo "WARN       $*"; }
fail() { echo "FAIL       $*"; FAIL=1; }

echo "=== CPU governor ==="
gov_found=0
for p in "$ROOT"/sys/devices/system/cpu/cpufreq/policy*; do
	[ -d "$p" ] || continue
	gov_found=1
	g=$(cat "$p/scaling_governor" 2>/dev/null || echo '?')
	case "$g" in
		schedutil|ondemand|conservative) ok "$(basename "$p") governor=$g" ;;
		performance) warn "$(basename "$p") governor=performance (should be schedutil/ondemand)" ;;
		*) warn "$(basename "$p") governor=$g" ;;
	esac
done
[ "$gov_found" -eq 0 ] && warn "no cpufreq policy found (CPU_FREQ / s9p-cpufreq not active?)"

echo "=== Thermal zones ==="
hot=0
for z in "$ROOT"/sys/class/thermal/thermal_zone*; do
	[ -d "$z" ] || continue
	type=$(cat "$z/type" 2>/dev/null || echo '?')
	t=$(cat "$z/temp" 2>/dev/null || echo '')
	[ -n "$t" ] || continue
	c=$((t / 1000))
	if [ "$c" -ge 95 ]; then
		fail "$type ${c}C (>= 95C: kernel thermal shutdown expected)"
		hot=1
	elif [ "$c" -ge 85 ]; then
		warn "$type ${c}C (>= 85C: throttle expected)"
	else
		ok "$type ${c}C"
	fi
done
[ "$hot" -eq 0 ] || FAIL=1

echo "=== GPU (Panfrost / Mali-G72) ==="
gpu=0
for g in "$ROOT"/sys/class/devfreq/*.gpu "$ROOT"/sys/class/devfreq/*gpu*; do
	[ -d "$g" ] || continue
	gpu=1
	f=$(cat "$g/cur_freq" 2>/dev/null || echo '?')
	ok "$(basename "$g") cur_freq=$f"
done
[ "$gpu" -eq 0 ] && warn "no GPU devfreq node found"

echo "=== Swap / zram ==="
if grep -q 'zram' "${ROOT}/proc/swaps" 2>/dev/null; then
	ok "zram active: $(grep zram "${ROOT}/proc/swaps" | head -n1)"
else
	grep -q 'zram' "$ROOT/proc/swaps" 2>/dev/null || warn "zram not active"
fi
echo "=== systemd-oomd ==="
if command -v systemctl >/dev/null 2>&1; then
	if systemctl is-active --quiet systemd-oomd 2>/dev/null; then ok "systemd-oomd active"; else warn "systemd-oomd not active"; fi
else
	warn "systemctl not available"
fi

echo "=== Kernel errors (panfrost / thermal / oops) ==="
if command -v dmesg >/dev/null 2>&1; then
	bad=$(dmesg 2>/dev/null | grep -Ei 'panfrost.*(error|fault|fail)|thermal.*shutdown|Oops|BUG:' | tail -n 20 || true)
	if [ -n "$bad" ]; then
		warn "recent kernel errors:"
		printf '%s\n' "$bad"
	else
		ok "no panfrost/thermal/oops errors in dmesg"
	fi
else
	warn "dmesg not available"
fi

if [ "$STRESS" -eq 1 ]; then
	echo "=== Optional 60 s stress test ==="
	if command -v stress-ng >/dev/null 2>&1; then
		stress-ng --cpu "${STARARCH_CPU_COUNT:-8}" --timeout 60 --metrics-brief 2>&1 | tail -n 5 || true
	else
		warn "stress-ng not installed; skipped"
	fi
fi
[ "$FAIL" -eq 0 ] && echo "STABILITY_OK" || echo "STABILITY_FAIL"
exit "$FAIL"
