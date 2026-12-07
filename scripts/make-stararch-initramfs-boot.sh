#!/usr/bin/env bash
set -euo pipefail

SHERO_REPO="${SHERO_REPO:-https://github.com/SheroAbi/galaxy-s9plus-mainline-linux.git}"
WORK="${1:-/tmp/opencode/stararch-kernel}"
mkdir -p "$WORK"

if [ ! -d "$WORK/galaxy-s9plus-mainline-linux" ]; then
  git clone --depth 1 "$SHERO_REPO" "$WORK/galaxy-s9plus-mainline-linux"
fi

SRC="$WORK/galaxy-s9plus-mainline-linux"
OUT="$SRC/device/stararch-mainline-init-boot"
cp "$SRC/device/mainline-init-boot" "$OUT"

python3 - "$OUT" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text()

# Strip Ubuntu-specific description; actual handoff checks below are StarArch-specific.
s = s.replace('Production init for the mainline 7.1 kernel: hand over to the Ubuntu install\n# on USERDATA. Same rootfs the 4.9 kernel boots, so this is a straight swap of\n# the kernel underneath a system that already works.', 'Production init for StarArch on USERDATA (no Ubuntu/Android userspace).')
s = s.replace('log "===== S9+ MAINLINE $(uname -r) booting Ubuntu ====="', 'log "===== S9+ MAINLINE $(uname -r) booting StarArch ====="')

start = s.index("i=0\nwhile [ \"$i\" -lt 60 ]; do")
end = s.index("# Register snapshot of the USB stack", start)
replacement = r'''root=""
i=0
# Find root by GPT PARTNAME, not fixed /dev/sdaN. Bounded wait; rescue on failure.
while [ "$i" -lt 120 ]; do
	for u in /sys/class/block/*/uevent; do
		[ -f "$u" ] || continue
		if grep -qx 'PARTNAME=USERDATA' "$u"; then
			dev=$(sed -n 's/^DEVNAME=//p' "$u" | head -n 1)
			if [ -n "$dev" ]; then
				root=/dev/$dev
				break
			fi
		fi
	done
	[ -n "$root" ] && break
	i=$((i + 1))
	sleep 0.5
done

if [ -z "$root" ]; then
	log "USERDATA (GPT PARTNAME) never appeared; dropping to a rescue shell"
	log "block: $(echo $(ls -d /dev/sd* /dev/mmcblk* 2>/dev/null))"
	exec setsid sh -i </dev/console >/dev/console 2>&1
fi

log "USERDATA found at $root after $i half-seconds"
if ! mount -t ext4 -o rw,noatime "$root" /root; then
	log "mount of $root failed, retrying read-only"
	mount -t ext4 -o ro "$root" /root || {
		log "rootfs is not mountable"
		exec setsid sh -i </dev/console >/dev/console 2>&1
	}
fi

if [ ! -x /root/sbin/init ]; then
	log "no /sbin/init in the rootfs"
	exec setsid sh -i </dev/console >/dev/console 2>&1
fi

if [ ! -s /root/etc/stararch-release ]; then
	log "/etc/stararch-release missing; refusing non-StarArch rootfs"
	exec setsid sh -i </dev/console >/dev/console 2>&1
fi

'''
s = s[:start] + replacement + s[end:]

# Replace remaining Ubuntu wording if any; actual checks are StarArch.
s = s.replace('> /root/var/log/s9p-boot.log 2>&1\nlog "udc:', '> /root/var/log/stararch-boot.log 2>&1\nlog "udc:') if False else s
s = s.replace('log "switching to the Ubuntu rootfs"', 'log "switching to the StarArch rootfs"')

p.write_text(s)
PY

grep -nEi 'Ubuntu|/dev/sda25|stararch|USERDATA' "$OUT" | head -80
