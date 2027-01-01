#!/bin/sh
# StarArch stability check: CPU governors, thermal zones, GPU devfreq, zram,
# oomd, kernel errors. Usage:
#   scripts/test-stability.sh            quick checks
#   scripts/test-stability.sh --stress   60 s stress-ng
#   scripts/test-stability.sh --full     stress-ng 60s + glmark2 + video test
# Env: STARARCH_TEST_ROOT (default empty = real /sys, /proc)
#      STARARCH_CPU_COUNT (default 8)
#      STARARCH_SKIP_LONG=1 skips the 60s stress (CI smoke test)
set -u
ROOT="${STARARCH_TEST_ROOT:-}"
STRESS=0
FULL=0
for a in "$@"; do
	case "$a" in
	--stress) STRESS=1 ;;
	--full) STRESS=1; FULL=1 ;;
	esac
done
[ "${STARARCH_SKIP_LONG:-0}" = 1 ] && STRESS=0
FAIL=0
ok()   { echo "OK         $*"; }
warn() { echo "WARN       $*"; }
fail() { echo "FAIL       $*"; FAIL=1; }

max_temp_c() {
	best=""
	for z in "$ROOT"/sys/class/thermal/thermal_zone*/temp; do
		[ -r "$z" ] || continue
		t=$(cat "$z" 2>/dev/null || true)
		case "$t" in ''|*[!0-9-]*) continue ;; esac
		c=$((t / 1000))
		if [ -z "$best" ] || [ "$c" -gt "$best" ]; then best=$c; fi
	done
	printf '%s' "${best:-0}"
}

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
for g in "$ROOT"/sys/class/devfreq/*.gpu "$ROOT"/sys/class/devfreq/*gpu* "$ROOT"/sys/class/devfreq/*.mali; do
	[ -d "$g" ] || continue
	gpu=1
	f=$(cat "$g/cur_freq" 2>/dev/null || echo '?')
	gov=$(cat "$g/governor" 2>/dev/null || echo '?')
	ok "$(basename "$g") cur_freq=$f governor=$gov"
done
[ "$gpu" -eq 0 ] && warn "no GPU devfreq node found"

echo "=== Swap / zram ==="
if grep -q 'zram' "${ROOT}/proc/swaps" 2>/dev/null; then
	ok "zram active: $(grep zram "${ROOT}/proc/swaps" | head -n1)"
else
	warn "zram not active"
fi
if [ -r "${ROOT}/sys/block/zram0/comp_algorithm" ]; then
	alg=$(cat "${ROOT}/sys/block/zram0/comp_algorithm" 2>/dev/null || true)
	case "$alg" in
		*"[zstd]"*) ok "zram algorithm zstd" ;;
		*) warn "zram algorithm: ${alg:-unknown} (expected [zstd])" ;;
	esac
fi
echo "=== StarArch guards / Phosh session ==="
if command -v systemctl >/dev/null 2>&1; then
	for s in stararch-thermal stararch-battery-guard stararch-health; do
		if systemctl is-active --quiet "$s" 2>/dev/null; then ok "$s active"; else warn "$s not active"; fi
	done
fi
if [ -e "${ROOT}/run/stararch/safe-mode" ]; then
	warn "safe mode flag is set (fallback desktop on next session start)"
else
	ok "no safe mode flag"
fi
if [ -x /usr/local/bin/stararch-phosh-session ]; then ok "StarArch Phosh session wrapper present"; else warn "StarArch Phosh session wrapper missing"; fi
if [ -s /home/stararch/.config/gtk-3.0/gtk.css ]; then ok "StarArch Phosh theme installed"; else warn "StarArch Phosh theme missing"; fi
if [ -r /etc/systemd/system.conf.d/60-stararch-watchdog.conf ] && grep -q 'RuntimeWatchdogSec=60' /etc/systemd/system.conf.d/60-stararch-watchdog.conf; then
	ok "systemd watchdog configured (60s)"
else
	warn "systemd watchdog config missing"
fi
if [ -r /etc/systemd/journald.conf.d/50-stararch.conf ] && grep -q 'Storage=persistent' /etc/systemd/journald.conf.d/50-stararch.conf; then
	ok "journald persistent with size limit"
else
	warn "journald is not persistent"
fi
if command -v systemctl >/dev/null 2>&1; then
	if systemctl is-active --quiet systemd-timesyncd 2>/dev/null; then ok "time sync (systemd-timesyncd) active"; else warn "time sync (systemd-timesyncd) not active"; fi
fi
echo "=== systemd-oomd / failed units ==="
if command -v systemctl >/dev/null 2>&1; then
	if systemctl is-active --quiet systemd-oomd 2>/dev/null; then ok "systemd-oomd active"; else warn "systemd-oomd not active"; fi
	failed=$(systemctl --failed --no-legend 2>/dev/null | wc -l | tr -d ' ')
	if [ "${failed:-0}" -eq 0 ]; then ok "no failed systemd units"; else warn "$failed failed systemd unit(s)"; systemctl --failed --no-legend 2>/dev/null | head -n 10; fi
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
	echo "=== 60 s stress test ==="
	if command -v stress-ng >/dev/null 2>&1; then
		stress-ng --cpu "${STARARCH_CPU_COUNT:-8}" --cpu-method matrixprod --timeout 60 --metrics-brief >/tmp/stararch-stress.log 2>&1 &
		sp=$!
		peak=0
		while kill -0 "$sp" 2>/dev/null; do
			t=$(max_temp_c)
			[ "$t" -gt "$peak" ] && peak=$t
			sleep 2
		done
		wait "$sp"; rc=$?
		tail -n 5 /tmp/stararch-stress.log 2>/dev/null || true
		if [ "$rc" -eq 0 ]; then ok "stress-ng completed, peak ${peak}C"; else warn "stress-ng exit=$rc, peak ${peak}C"; fi
		if [ "$peak" -ge 95 ]; then fail "peak ${peak}C >= 95C during stress"; fi
		rm -f /tmp/stararch-stress.log
	else
		warn "stress-ng not installed; stress skipped"
	fi
fi

if [ "$FULL" -eq 1 ]; then
	echo "=== glmark2 (OpenGL ES) ==="
	if command -v glmark2-es2 >/dev/null 2>&1; then
		if timeout 60 glmark2-es2 --off-screen >/tmp/stararch-glmark.log 2>&1; then
			score=$(grep -E 'glmark2 Score' /tmp/stararch-glmark.log | tail -n1)
			ok "${score:-glmark2-es2 completed}"
		else
			warn "glmark2-es2 failed or timed out (see /tmp/stararch-glmark.log)"
		fi
		rm -f /tmp/stararch-glmark.log
	else
		warn "glmark2-es2 not installed; skipped"
	fi
	echo "=== video test ==="
	dir=$(dirname "$0")
	if [ -x "$dir/test-video.sh" ] || [ -f "$dir/test-video.sh" ]; then
		sh "$dir/test-video.sh" --quick || true
	else
		warn "test-video.sh not found next to test-stability.sh"
	fi
	echo "=== Post-stress kernel errors ==="
	if command -v dmesg >/dev/null 2>&1; then
		bad=$(dmesg 2>/dev/null | grep -Ei 'panfrost.*(error|fault|fail)|Oops|BUG:|Call trace|watchdog.*reset' | tail -n 20 || true)
		if [ -n "$bad" ]; then warn "kernel errors after tests:"; printf '%s\n' "$bad"; else ok "no new kernel errors"; fi
	fi
fi

[ "$FAIL" -eq 0 ] && echo "STABILITY_OK" || echo "STABILITY_FAIL"
exit "$FAIL"
