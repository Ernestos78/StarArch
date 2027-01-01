#!/sbin/sh
# StarArch custom TWRP update-binary for Samsung Galaxy S9+ star2lte (SM-G965F).
#
# Recovery Flasher semantics. ZIP32 payload:
#   boot-s9plus.img   -> BOOT     (uniLoader Samsung + Linux + star2lte + DTBH)
#   root.img.xz       -> USERDATA (raw ext4 STARARCH, XZ CRC64, decompressed)
#                        stream_decompress_directly, no RAM staging
#
# FULL package: REPLACES USERDATA. All existing user data + OS on USERDATA is
# erased. Only BOOT + USERDATA may ever be written. NEVER touches:
#   RECOVERY (TWRP), EFS, CPEFS, MODEM, RADIO, VENDOR, SYSTEM, BOOTLOADER,
#   PERSIST, partition table (PIT), and all unlisted partitions. No auto reboot.
# REQUIRES the stock VENDOR partition: StarArch mounts it read-only at /vendor
# at boot and loads Wi-Fi/BT/DSP firmware from it. The install aborts if
# VENDOR is missing; VENDOR itself is never written.
#
# Preflight (ALL checks complete BEFORE any write; stop on first error):
#   device=star2lte + SM-G965F; BOOT/USERDATA by-name; GPT PARTNAME match;
#   distinct realpath; no prohibited alias; payload source not on USERDATA or
#   a child mount; USERDATA + every child mount unmounted; no dm/device holder;
#   inner SHA256SUMS; xz stream test; payload sizes vs BOOT/USERDATA capacity;
#   metadata uncompressed size + sha256 match payload.
#
# Writes: USERDATA first + readback + read-only e2fsck; then BOOT + readback.
set -e

OUTFD="${2:-1}"
ZIPFILE="${3:-}"

BYNAME="${STARARCH_TEST_BYNAME:-/dev/block/by-name}"
BOOT_DEV="${STARARCH_TEST_BOOT_DEV:-$BYNAME/BOOT}"
USER_DEV="${STARARCH_TEST_USER_DEV:-$BYNAME/USERDATA}"
TEST_MODE="${STARARCH_TEST_MODE:-0}"

BOOT_NAME=BOOT
USER_NAME=USERDATA
BOOT_MEMBER=boot-s9plus.img
ROOT_MEMBER=root.img.xz
PROHIBITED="RECOVERY EFS CPEFS MODEM RADIO VENDOR SYSTEM BOOTLOADER PIT BOOTLOADER_PARTITION PRELOADER RECOVERY_USERDATA SPLASH FRUPARAM NAD_REF DNIE DQMD DTBO APNHLOS KEYSTORE PERSIST CACHE SYSTEM_EXT ODM PRODUCT OEM SDK METADATA"

root_written=0
boot_written=0
BOOT_REAL=""
USER_REAL=""
ZIP_REAL=""
BOOT_SIZE=0
USER_SIZE=0
BOOT_IN_ZIP_SIZE=0
ROOT_UNCOMPRESSED_SIZE=0
ROOT_UNCOMPRESSED_SHA256=""
BOOT_HASH=""

ui_print() {
	if [ -n "${OUTFD:-}" ]; then
		# shellcheck disable=SC2261
		{ echo "ui_print $1" >&"$OUTFD" || true; } 2>/dev/null || true
		# shellcheck disable=SC2261
		{ echo "ui_print" >&"$OUTFD" || true; } 2>/dev/null || true
	fi
	echo "$1"
}

report_partial() {
	ui_print "----------------------------------------"
	if [ "$root_written" = 1 ] || [ "$boot_written" = 1 ]; then
		ui_print "PARTIAL WRITE REPORT: USERDATA_written=$root_written BOOT_written=$boot_written"
		ui_print "Phone NOT reported success. Remain in TWRP. Reinstall complete known-good BOOT+USERDATA or restore backup."
	else
		ui_print "No partition write performed (or write not verified)."
	fi
	if [ "$root_written" = 1 ] && [ "$boot_written" != 1 ]; then
		ui_print "USERDATA was already erased+written; BOOT not verified. Restore matching BOOT+USERDATA."
	fi
	if [ "$boot_written" = 1 ]; then
		ui_print "BOOT was written. Restore known-good BOOT+USERDATA pair or full backup."
	fi
	ui_print "----------------------------------------"
}

fail() {
	ui_print "ERROR: $1"
	# `exit` triggers trap EXIT -> report_partial
	exit 1
}

on_exit() {
	rc=$?
	if [ "$rc" -ne 0 ]; then report_partial; fi
}
trap on_exit EXIT

need() { command -v "$1" >/dev/null 2>&1 || fail "required tool missing in TWRP: $1"; }

real_path() {
	if command -v realpath >/dev/null 2>&1; then
		realpath "$1" 2>/dev/null || echo "$1"
	elif command -v readlink >/dev/null 2>&1; then
		readlink -f "$1" 2>/dev/null || echo "$1"
	else
		echo "$1"
	fi
}

partname_of() {
	# GPT PARTNAME recorded by kernel in sysfs uevent; prints empty if unknown.
	dev_real=$(real_path "$1")
	base=$(basename "$dev_real")
	uevent="${STARARCH_TEST_SYSFS:-/sys/class/block}/$base/uevent"
	if [ -f "$uevent" ]; then
		sed -n 's/^PARTNAME=//p' "$uevent" 2>/dev/null | head -n 1
	fi
}

prohibited_aliases_clear() {
	# No symlink/alias may resolve to any prohibited or unlisted partition.
	target_real=$1
	for p in $PROHIBITED; do
		[ "$p" = "$BOOT_NAME" ] && continue
		[ "$p" = "$USER_NAME" ] && continue
		if [ -e "$BYNAME/$p" ]; then
			p_real=$(real_path "$BYNAME/$p")
			if [ "$p_real" = "$target_real" ]; then
				fail "partition alias $BYNAME/$p resolves to prohibited/unlisted target"
			fi
		fi
	done
}

check_vendor() {
	# Stock VENDOR must be present: it is the read-only source of the phone's
	# Wi-Fi/BT/DSP firmware. This installer never writes VENDOR.
	if [ ! -e "$BYNAME/VENDOR" ]; then
		fail "VENDOR partition missing: StarArch needs the stock VENDOR partition for WiFi/BT/DSP firmware. This installer never writes VENDOR; restore stock firmware first."
	fi
	if [ "$TEST_MODE" != 1 ]; then
		v_real=$(real_path "$BYNAME/VENDOR")
		[ -b "$v_real" ] || fail "VENDOR is not a block device: $BYNAME/VENDOR"
		v_name=$(partname_of "$BYNAME/VENDOR")
		[ "$v_name" = "VENDOR" ] || fail "GPT PARTNAME for $BYNAME/VENDOR is '$v_name', expected VENDOR"
		[ "$v_real" != "$BOOT_REAL" ] || fail "VENDOR resolves to BOOT device"
		[ "$v_real" != "$USER_REAL" ] || fail "VENDOR resolves to USERDATA device"
	fi
}

check_target() {
	# check_target <device> <GPT_PARTNAME> ; rechecks realpath + name each write
	dev=$1
	want_name=$2
	[ -n "$dev" ] || fail "empty partition device"
	if [ "$TEST_MODE" = 1 ]; then
		real=$(real_path "$dev")
	else
		[ -e "$dev" ] || fail "partition not found: $dev"
		[ -b "$dev" ] || fail "not a block device: $dev"
		real=$(real_path "$dev")
		have=$(partname_of "$dev")
		[ -n "$have" ] || fail "cannot read GPT PARTNAME for $dev"
		[ "$have" = "$want_name" ] || fail "GPT PARTNAME for $dev is '$have', expected $want_name"
		prohibited_aliases_clear "$real"
		[ "$real" != "$BOOT_REAL" ] || [ "$want_name" = "$BOOT_NAME" ] || fail "$dev resolves to BOOT device"
		[ "$real" != "$USER_REAL" ] || [ "$want_name" = "$USER_NAME" ] || fail "$dev resolves to USERDATA device"
		[ "$BOOT_REAL" != "$USER_REAL" ] || fail "BOOT and USERDATA resolve to same device"
	fi
	REAL=$real
}

zip_p() { $UNZIP -p "$ZIPFILE" "$1"; }

check_zip_sha() {
	name=$1
	sums=$($UNZIP -p "$ZIPFILE" SHA256SUMS)
	exp=$(printf '%s\n' "$sums" | awk -v n="$name" '{f=$2; sub(/^\*/,"",f); sub(/^\.\//,"",f); if(f==n){print $1; exit}}')
	[ -n "$exp" ] || fail "SHA256SUMS has no entry for $name"
	got=$(zip_p "$name" | sha256sum | awk '{print $1}')
	[ -n "$got" ] || fail "cannot hash $name from zip"
	[ "$got" = "$exp" ] || fail "checksum mismatch inside zip: $name (want $exp got $got)"
}

part_bytes() {
	dev=$1
	if [ "$TEST_MODE" = 1 ]; then
		stat -c %s "$dev" 2>/dev/null || echo 0
	elif command -v blockdev >/dev/null 2>&1; then
		blockdev --getsize64 "$dev" 2>/dev/null || echo 0
	else
		stat -c %s "$dev" 2>/dev/null || echo 0
	fi
}

json_number() { # json_number <json> <key>
	printf '%s' "$1" | sed -n "s/.*\"$2\"[ ]*:[ ]*\([0-9][0-9]*\).*/\1/p" | head -n 1
}
json_string() { # json_string <json> <key>
	printf '%s' "$1" | sed -n "s/.*\"$2\"[ ]*:[ ]*\"\([^\"]*\)\".*/\1/p" | head -n 1
}

mountpoints_for_user() {
	# print mountpoints whose source realpath == USER_REAL (also nested children)
	if [ ! -r /proc/mounts ]; then return 0; fi
	while read -r src mnt rest; do
		[ -n "$mnt" ] || continue
		src_real=$(real_path "$src" 2>/dev/null || echo "$src")
		if [ "$src_real" = "$USER_REAL" ]; then
			echo "$mnt"
		fi
	done < /proc/mounts
}

collect_user_mountpoints() {
	# all targets for USERDATA + every child mount (mountpoints under a USERDATA root)
	if [ ! -r /proc/mounts ]; then return 0; fi
	# first find roots for source==USERDATA
	roots=""
	while read -r src mnt rest; do
		[ -n "$mnt" ] || continue
		src_real=$(real_path "$src" 2>/dev/null || echo "$src")
		if [ "$src_real" = "$USER_REAL" ]; then
			roots="$roots $mnt"
			echo "$mnt"
		fi
	done < /proc/mounts
	# children mounts whose target begins root + /
	for m in $roots; do
		while read -r src mnt rest; do
			[ -n "$mnt" ] || continue
			case "$mnt" in
			"$m"/*) echo "$mnt" ;;
			esac
		done < /proc/mounts
	done
}

check_source_not_on_userdata() {
	if [ "$TEST_MODE" = 1 ]; then return 0; fi
	[ -r /proc/mounts ] || return 0
	conflict=""
	while read -r src mnt rest; do
		[ -n "$mnt" ] || continue
		src_real=$(real_path "$src" 2>/dev/null || echo "$src")
		if [ "$src_real" = "$USER_REAL" ]; then
			case "$ZIP_REAL" in
			"$mnt"|"$mnt"/*) conflict="$mnt" ;;
			esac
		fi
	done < /proc/mounts
	[ -z "$conflict" ] || fail "package source $ZIP_REAL is on USERDATA or a child mount ($conflict); use external microSD/USB OTG"
	# common internal-storage roots
	case "$ZIP_REAL" in
	/data/*|/sdcard/*|/storage/*|/cache/*|/userdata/*|/mnt/userdata/*|/mnt/media_rw/*)
		fail "package source appears to be on internal USERDATA: $ZIP_REAL" ;;
	esac
}

unmount_userdata_all() {
	if [ "$TEST_MODE" = 1 ]; then return 0; fi
	if ! command -v umount >/dev/null 2>&1; then fail "umount not available"; fi

	# repeatedly snapshot + reverse-sort + umount; longest paths first
	i=0
	while [ "$i" -lt 5 ]; do
		i=$((i + 1))
		mnts=$(collect_user_mountpoints 2>/dev/null | sort -r -u)
		[ -n "$mnts" ] || break
		for m in $mnts; do
			umount "$m" 2>/dev/null || umount -l "$m" 2>/dev/null || true
		done
	done
	# directly target source if still mounted
	if mountpoints_for_user 2>/dev/null | grep -q .; then
		for m in $(mountpoints_for_user); do
			umount "$m" 2>/dev/null || umount -l "$m" 2>/dev/null || true
		done
	fi
}

check_no_mounts_or_holders() {
	if [ "$TEST_MODE" = 1 ]; then return 0; fi
	remaining=$(collect_user_mountpoints 2>/dev/null | sort -u)
	[ -z "$remaining" ] || fail "mountpoints remain on USERDATA or children: $remaining"
	base=$(basename "$USER_REAL")
	holders=/sys/class/block/$base/holders
	if [ -d "$holders" ]; then
		for h in "$holders"/*; do
			[ -e "$h" ] || continue
			fail "device-mapper or other holder still holds USERDATA: $(basename "$h")"
		done
	fi
	# no mounts on children mounts rooted under USERDATA-root mounts
	: 
}

check_metadata() {
	meta=$($UNZIP -p "$ZIPFILE" build-metadata.json)
	[ -n "$meta" ] || fail "build-metadata.json missing inside zip"

	print=$(json_string "$meta" "print"); print=${print:-}

	# device identity claims inside package must match
	m=$(json_string "$meta" "model_number"); [ -z "$m" ] || [ "$m" = "SM-G965F" ] || fail "metadata model_number=$m"
	d=$(json_string "$meta" "device"); [ -z "$d" ] || [ "$d" = "star2lte" ] || fail "metadata device=$d"
	arch=$(json_string "$meta" "arch"); [ -z "$arch" ] || [ "$arch" = "aarch64" ] || fail "metadata arch=$arch"

	ROOT_UNCOMPRESSED_SIZE=$(json_number "$meta" "root_img_uncompressed_size")
	ROOT_UNCOMPRESSED_SHA256=$(json_string "$meta" "root_img_uncompressed_sha256")
	if [ -z "$ROOT_UNCOMPRESSED_SIZE" ]; then
		ROOT_UNCOMPRESSED_SIZE=$(zip_p "$ROOT_MEMBER" | $XZ -dc | wc -c | tr -d ' ')
	else
		# verify metadata uncompressed size matches payload
		actual=$(zip_p "$ROOT_MEMBER" | $XZ -dc | wc -c | tr -d ' ')
		[ "$actual" = "$ROOT_UNCOMPRESSED_SIZE" ] || fail "metadata root_img_uncompressed_size=$ROOT_UNCOMPRESSED_SIZE actual=$actual"
	fi
	if [ -n "$ROOT_UNCOMPRESSED_SHA256" ]; then
		actual_sha=$(zip_p "$ROOT_MEMBER" | $XZ -dc | sha256sum | awk '{print $1}')
		[ "$actual_sha" = "$ROOT_UNCOMPRESSED_SHA256" ] || fail "metadata root_img_uncompressed_sha256 mismatch"
	fi
}

# ------------------------- begin -------------------------
ui_print "==============================================="
ui_print " StarArch star2lte (SM-G965F) TWRP package"
ui_print " WRITES ONLY: BOOT + USERDATA"
ui_print " REQUIRES stock VENDOR (kept, never written; WiFi/BT/DSP firmware source)"
ui_print " USERDATA WILL BE ERASED; TWRP + EFS + backups kept"
ui_print " BOOT gets boot-s9plus.img (uniLoader + mainline + star2lte)"
ui_print " root.img.xz -> xz -dc | raw ext4 -> USERDATA"
ui_print " prohibited: RECOVERY EFS CPEFS MODEM RADIO VENDOR SYSTEM BOOTLOADER PIT ..."
ui_print "==============================================="

# tools
UNZIP=""
if command -v unzip >/dev/null 2>&1; then UNZIP="unzip"; fi
if [ -z "$UNZIP" ] && command -v busybox >/dev/null 2>&1; then UNZIP="busybox unzip"; fi
[ -n "$UNZIP" ] || fail "no unzip in TWRP"

if ! command -v sha256sum >/dev/null 2>&1; then
	if command -v busybox >/dev/null 2>&1 && busybox sha256sum -h >/dev/null 2>&1; then
		# `sha256sum` applet reachable through busybox; callers use `sha256sum`.
		: 
	else
		fail "no sha256sum"
	fi
fi

XZ=""
if command -v xz >/dev/null 2>&1; then XZ="xz"; fi
if [ -z "$XZ" ] && command -v busybox >/dev/null 2>&1 && busybox xz -h >/dev/null 2>&1; then XZ="busybox xz"; fi
if [ -z "$XZ" ] && [ -x /sbin/xz ]; then XZ=/sbin/xz; fi
if [ -z "$XZ" ] && [ -x /tmp/xz ]; then XZ=/tmp/xz; fi
if [ -z "$XZ" ] && [ -x /tmp/stararch-tools/arm64-static-xz ]; then XZ=/tmp/stararch-tools/arm64-static-xz; fi
[ -n "$XZ" ] || fail "no xz; use tested arm64-static-xz or pre-decompressed matching root"

need dd sync stat wc awk sed head basename
need sha256sum
if [ "$TEST_MODE" != 1 ]; then need blockdev; fi
E2FSCK=""
if command -v e2fsck >/dev/null 2>&1; then E2FSCK="e2fsck"; fi
if [ -z "$E2FSCK" ] && command -v fsck.ext4 >/dev/null 2>&1; then E2FSCK="fsck.ext4"; fi
if [ -z "$E2FSCK" ] && [ -x /sbin/e2fsck ]; then E2FSCK=/sbin/e2fsck; fi
if [ -z "$E2FSCK" ] && [ -x /tmp/stararch-tools/arm64-static-e2fsck ]; then E2FSCK=/tmp/stararch-tools/arm64-static-e2fsck; fi
if [ "$TEST_MODE" != 1 ]; then [ -n "$E2FSCK" ] || fail "no e2fsck/fsck.ext4; use tested arm64-static-e2fsck"; fi

# package source
[ -n "$ZIPFILE" ] || fail "no ZIPFILE passed"
if [ "$TEST_MODE" = 1 ]; then
	[ -f "$ZIPFILE" ] || fail "zip not found: $ZIPFILE"
else
	[ -f "$ZIPFILE" ] || fail "zip not found: $ZIPFILE"
fi
ZIP_REAL=$(real_path "$ZIPFILE")

# device identity
if [ "$TEST_MODE" = 1 ]; then
	device=star2lte
	model=SM-G965F
else
	device=$(getprop ro.product.device 2>/dev/null || true)
	model=$(getprop ro.product.model 2>/dev/null || true)
fi
[ "$device" = star2lte ] || fail "ro.product.device='$device', expected star2lte"
case "$model" in
*SM-G965F*) : ;;
# Some TWRP builds report the marketing name. device=star2lte was checked above,
# and only the Exynos S9+ uses that codename.
"Galaxy S9+") : ;;
*) fail "ro.product.model='$model', expected SM-G965F" ;;
esac

# named partitions + realpath + GPT PARTNAME + distinct
[ -n "$BOOT_DEV" ] || fail "no BOOT device"
[ -n "$USER_DEV" ] || fail "no USERDATA device"
check_target "$BOOT_DEV" "$BOOT_NAME"; BOOT_REAL=$REAL
check_target "$USER_DEV" "$USER_NAME"; USER_REAL=$REAL
[ "$BOOT_REAL" != "$USER_REAL" ] || fail "BOOT and USERDATA resolve to same device: $BOOT_REAL"

if [ -e "$BYNAME/RECOVERY" ]; then
	rec=$(real_path "$BYNAME/RECOVERY")
	[ "$rec" != "$BOOT_REAL" ] || fail "BOOT alias resolves to RECOVERY"
	[ "$rec" != "$USER_REAL" ] || fail "USERDATA alias resolves to RECOVERY"
fi
prohibited_aliases_clear "$BOOT_REAL"
prohibited_aliases_clear "$USER_REAL"

# stock VENDOR must exist (read-only firmware source, never written)
check_vendor

# package source + unmount
check_source_not_on_userdata
unmount_userdata_all
check_no_mounts_or_holders
check_source_not_on_userdata   # recheck after unmounting

# inner checksums - verify EVERY listed entry + required payloads before any write
sums=$($UNZIP -p "$ZIPFILE" SHA256SUMS) || fail "cannot read SHA256SUMS"
[ -n "$sums" ] || fail "SHA256SUMS empty"

TMP_SUMS=/tmp/stararch-sums.$$
printf '%s\n' "$sums" > "$TMP_SUMS" || fail "cannot read checksums"
while read -r digest name; do
	[ -n "$digest" ] && [ -n "$name" ] || continue
	name=${name#\*}; name=${name#./}
	[ ${#digest} -eq 64 ] || fail "bad SHA256SUMS digest line"
	check_zip_sha "$name"
done < "$TMP_SUMS"
rm -f "$TMP_SUMS"

check_zip_sha "$BOOT_MEMBER"
check_zip_sha "$ROOT_MEMBER"
check_zip_sha "META-INF/com/google/android/update-binary"
check_zip_sha "META-INF/com/google/android/updater-script"
check_zip_sha "build-metadata.json"
check_zip_sha "README-install-and-recovery.txt"

# xz test + metadata size + payload sizes
zip_p "$ROOT_MEMBER" | $XZ -t - || fail "xz -t failed for $ROOT_MEMBER"
check_metadata

BOOT_IN_ZIP_SIZE=$(zip_p "$BOOT_MEMBER" | wc -c | tr -d ' ')
BOOT_SIZE=$(part_bytes "$BOOT_REAL")
USER_SIZE=$(part_bytes "$USER_REAL")
[ "$BOOT_IN_ZIP_SIZE" -gt 0 ] || fail "empty $BOOT_MEMBER"
[ "$BOOT_SIZE" -gt 0 ] || fail "cannot get BOOT partition size"
[ "$USER_SIZE" -gt 0 ] || fail "cannot get USERDATA partition size"
[ "$BOOT_IN_ZIP_SIZE" -le "$BOOT_SIZE" ] || fail "boot image too big: $BOOT_IN_ZIP_SIZE > BOOT capacity $BOOT_SIZE"
[ "$ROOT_UNCOMPRESSED_SIZE" -gt 0 ] || fail "root uncompressed size unknown"
[ "$ROOT_UNCOMPRESSED_SIZE" -le "$USER_SIZE" ] || fail "root image too big: $ROOT_UNCOMPRESSED_SIZE > USERDATA capacity $USER_SIZE"

BOOT_HASH=$(zip_p "$BOOT_MEMBER" | sha256sum | awk '{print $1}')

ui_print "ALL PREFLIGHT CHECKS PASSED"
ui_print "BOOT=$BOOT_REAL capacity=$BOOT_SIZE payload=$BOOT_IN_ZIP_SIZE"
ui_print "USERDATA=$USER_REAL capacity=$USER_SIZE root_uncompressed=$ROOT_UNCOMPRESSED_SIZE"
ui_print "root_uncompressed_sha256=${ROOT_UNCOMPRESSED_SHA256:-unknown}"
ui_print "USERDATA WILL BE ERASED NOW"

# --- write USERDATA first + verify + e2fsck --------------------------------------
check_target "$USER_DEV" "$USER_NAME"; USER_REAL=$REAL
check_target "$BOOT_DEV" "$BOOT_NAME"; BOOT_REAL=$REAL
check_source_not_on_userdata
check_no_mounts_or_holders

ui_print "Writing root.img.xz -> USERDATA..."
if ! zip_p "$ROOT_MEMBER" | $XZ -dc | dd of="$USER_REAL" bs=4M; then
	fail "root stream/write to USERDATA failed"
fi
root_written=1
sync

ui_print "Readback verification USERDATA..."
if [ -n "$ROOT_UNCOMPRESSED_SHA256" ]; then
	want_root="$ROOT_UNCOMPRESSED_SHA256"
else
	want_root=$(zip_p "$ROOT_MEMBER" | $XZ -dc | sha256sum | awk '{print $1}')
fi
got_root=$(head -c "$ROOT_UNCOMPRESSED_SIZE" "$USER_REAL" | sha256sum | awk '{print $1}') || fail "USERDATA readback failed"
[ -n "$got_root" ] || fail "USERDATA readback empty"
[ "$got_root" = "$want_root" ] || fail "USERDATA readback sha256 mismatch (want $want_root got $got_root)"
ui_print "USERDATA readback verified sha256=$got_root"

if [ "$TEST_MODE" != 1 ]; then
	ui_print "Read-only e2fsck USERDATA..."
	if ! $E2FSCK -fn "$USER_REAL"; then
		fail "e2fsck -fn failed on USERDATA"
	fi
fi

# --- write BOOT + verify -------------------------------------------------------
check_target "$BOOT_DEV" "$BOOT_NAME"; BOOT_REAL=$REAL
check_target "$USER_DEV" "$USER_NAME"; USER_REAL=$REAL

ui_print "Writing $BOOT_MEMBER -> BOOT..."
if ! zip_p "$BOOT_MEMBER" | dd of="$BOOT_REAL" bs=4M; then
	fail "boot write failed"
fi
boot_written=1
sync

ui_print "Readback verification BOOT..."
got_boot=$(head -c "$BOOT_IN_ZIP_SIZE" "$BOOT_REAL" | sha256sum | awk '{print $1}') || fail "BOOT readback failed"
[ "$got_boot" = "$BOOT_HASH" ] || fail "BOOT readback sha256 mismatch (want $BOOT_HASH got $got_boot)"
ui_print "BOOT readback verified sha256=$got_boot"

# success
root_written=2
boot_written=2
ui_print "SUCCESS: USERDATA + BOOT verified; RECOVERY/TWRP + EFS + modem + VENDOR + all other partitions untouched"
if [ "$TEST_MODE" != 1 ]; then
	ui_print "USERDATA erased + rootfs verified + read-only e2fsck passed; BOOT verified"
else
	ui_print "TEST MODE: readback verified; hardware checks skipped"
fi
ui_print "No auto reboot. Remain in TWRP; keep backups; reboot manually only after review."

trap - EXIT
exit 0
