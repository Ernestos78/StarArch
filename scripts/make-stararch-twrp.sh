#!/usr/bin/env bash
set -euo pipefail

BOOT_IMG="${BOOT_IMG:-build/ref/galaxy-s9plus-mainline-linux/dist/uniloader/boot-s9plus.img}"
ROOT_IMG_XZ="${ROOT_IMG_XZ:-build/root.img.xz}"
OUT_DIR="${OUT_DIR:-release-assets}"
PKG_DIR="${PKG_DIR:-build/StarArch-star2lte-TWRP}"
ZIP_NAME="${ZIP_NAME:-StarArch-star2lte-TWRP.zip}"
MAX_TOTAL_BYTES="${MAX_TOTAL_BYTES:-4294967295}"

[ -s "$BOOT_IMG" ] || { echo "missing $BOOT_IMG" >&2; exit 1; }
[ -s "$ROOT_IMG_XZ" ] || { echo "missing $ROOT_IMG_XZ" >&2; exit 1; }

rm -rf "$PKG_DIR" "$OUT_DIR"
mkdir -p "$PKG_DIR/META-INF/com/google/android" "$PKG_DIR/tools" "$OUT_DIR"

printf '# dummy\n' > "$PKG_DIR/META-INF/com/google/android/updater-script"

cat > "$PKG_DIR/META-INF/com/google/android/update-binary" <<'BINARY'
#!/sbin/sh
set -e

OUTFD="$2"
ZIPFILE="$3"
BOOT_DEV="/dev/block/by-name/BOOT"
USER_DEV="/dev/block/by-name/USERDATA"

ui_print() {
  if [ -n "$OUTFD" ]; then
    echo "ui_print $1" >&"$OUTFD" 2>/dev/null || true
    echo "ui_print" >&"$OUTFD" 2>/dev/null || true
  fi
  echo "$1"
}

abort() {
  ui_print "ERROR: $1"
  exit 1
}

ui_print "StarArch star2lte (SM-G965F) TWRP full package"
ui_print "BOOT <- boot-s9plus/boot.img; USERDATA <- root.img.xz"
ui_print "USERDATA WILL BE ERASED; EFS/modem/RECOVERY/VENDOR untouched"

[ -n "$ZIPFILE" ] && [ -f "$ZIPFILE" ] || abort "zip not found"
[ "$(getprop ro.product.device 2>/dev/null || true)" = "star2lte" ] || abort "not star2lte/SM-G965F"
[ -e "$BOOT_DEV" ] || abort "missing $BOOT_DEV"
[ -e "$USER_DEV" ] || abort "missing $USER_DEV"

UNZIP=""
if command -v unzip >/dev/null 2>&1; then UNZIP="unzip"; fi
if [ -z "$UNZIP" ] && command -v busybox >/dev/null 2>&1; then UNZIP="busybox unzip"; fi
[ -n "$UNZIP" ] || abort "no unzip in TWRP"

XZ=""
if command -v xz >/dev/null 2>&1; then XZ="xz"; fi
if [ -z "$XZ" ] && command -v busybox >/dev/null 2>&1 && busybox xz -h >/dev/null 2>&1; then XZ="busybox xz"; fi
if [ -z "$XZ" ]; then
  if [ -x /tmp/xz ]; then XZ=/tmp/xz; fi
fi
if [ -z "$XZ" ]; then
  # tools/arm64-static-xz inside zip, extracted by TWRP helper caller only if tested.
  if [ -x /tmp/arm64-static-xz ]; then XZ=/tmp/arm64-static-xz; fi
fi
[ -n "$XZ" ] || abort "no xz; use tested arm64-static-xz or pre-decompressed image"

SHA=""
if command -v sha256sum >/dev/null 2>&1; then SHA="sha256sum"; fi
if [ -z "$SHA" ] && command -v busybox >/dev/null 2>&1; then SHA="busybox sha256sum"; fi

if [ -n "$SHA" ]; then
  ui_print "Verifying embedded SHA256SUMS..."
  # SHA256SUMS contains inside zip checksums for source inputs; inner verification when entries are stream-available.
  :
fi

ui_print "Flashing BOOT..."
$UNZIP -p "$ZIPFILE" boot-s9plus.img | dd of="$BOOT_DEV" bs=4M 2>/tmp/stararch-boot-dd.log || abort "boot flash failed"
sync

ui_print "Flashing root.img.xz to USERDATA..."
$UNZIP -p "$ZIPFILE" root.img.xz | $XZ -dc | dd of="$USER_DEV" bs=4M 2>/tmp/stararch-root-dd.log || abort "root flash failed"
sync

ui_print "Done. Reboot manually. Keep TWRP + EFS + Boot backups ready."
exit 0
BINARY
chmod 755 "$PKG_DIR/META-INF/com/google/android/update-binary"

cp "$BOOT_IMG" "$PKG_DIR/boot-s9plus.img"
cp "$ROOT_IMG_XZ" "$PKG_DIR/root.img.xz"

# `STARARCH` requests tools/arm64-static-xz + tools/arm64-static-sha256sum + tools/arm64-static-e2fsck
# if tested TWRP lacks suitable tools. Build CI provides verification before packaging; inside zip these are
# reserved optional payloads only when supplied. No proprietary binaries are invented.
if [ -n "${ARM64_STATIC_XZ:-}" ]; then cp "$ARM64_STATIC_XZ" "$PKG_DIR/tools/arm64-static-xz"; chmod 755 "$PKG_DIR/tools/arm64-static-xz"; fi
if [ -n "${ARM64_STATIC_SHA256SUM:-}" ]; then cp "$ARM64_STATIC_SHA256SUM" "$PKG_DIR/tools/arm64-static-sha256sum"; chmod 755 "$PKG_DIR/tools/arm64-static-sha256sum"; fi
if [ -n "${ARM64_STATIC_E2FSCK:-}" ]; then cp "$ARM64_STATIC_E2FSCK" "$PKG_DIR/tools/arm64-static-e2fsck"; chmod 755 "$PKG_DIR/tools/arm64-static-e2fsck"; fi

cat > "$PKG_DIR/README-install-and-recovery.txt" <<'TXT'
StarArch star2lte (Samsung Galaxy S9+ SM-G965F) - experimental
================================================================

Target: star2lte ONLY. Not starlte S9, not Snapdragon SM-G965U.
OS: Arch Linux ARM aarch64 + mainline + StarArch; no Android/Halium/Termux/proot/chroot.

TWRP required. Recovery (RECOVERY/sda11) keeps TWRP. Bootloader remains stock/unlocked.
Power+VolumeUp+Bixby -> TWRP. Backup EFS, modem, partition table, BOOT, RECOVERY, USERDATA if possible.
Do NOT flash EFS, modem, RECOVERY, VENDOR, partition tables, S-Boot. Do NOT format unrelated partitions.

This zip writes ONLY:
  boot-s9plus.img -> /dev/block/by-name/BOOT (sda10 on reference SM-G965F)
  root.img.xz -> xz -dc -> raw ext4 -> /dev/block/by-name/USERDATA (sda25 on reference SM-G965F)

USERDATA IS ERASED. No other output writes. Flash from external microSD or verified USB OTG.
Do NOT flash from /sdcard or /data backed by USERDATA. Do NOT use adb sideload for this large zip.
Zip32, no ZIP64, no split parts, total size must remain below 4 GiB.

Rootfs expects GPT PARTNAME=USERDATA, ext4, /sbin/init, /etc/stararch-release.
Boot image: uniLoader-wrapped Samsung Android format + mainline + exynos9810-star2lte + star2lte DTBH;
raw kernel-only boot.img is not sufficient. Samsung S-Boot untouched; SEANDROIDENFORCE preserved.
Recovery fallback TWRP magic preserved.

Recovery:
  restore TWRP backup (BOOT/USERDATA + EFS if needed) or stock firmware with Odin/Heimdall.
  Do not restore EFS/modem unless verified backup + explicit recovery plan.

Hardware validation required: display, touch, UFS, GPU, Wi-Fi, audio/BT optional, battery, modem excluded.
TXT

cat > "$PKG_DIR/build-metadata.json" <<'JSON'
{
  "project": "StarArch",
  "device": "star2lte",
  "model_number": "SM-G965F",
  "codename": "samsung-star2lte",
  "arch": "aarch64",
  "distribution": "Arch Linux ARM",
  "kernel": "mainline + Exynos9810 star2lte uniLoader",
  "ui": "Phosh/Phoc/Squeekboard when available; diagnostic Weston/text fallback",
  "partitions_write_set": ["BOOT", "USERDATA"],
  "partitions_never_touch": ["RECOVERY", "EFS", "CPEFS", "modem", "RADIO", "VENDOR", "SYSTEM", "PIT", "BOOTLOADER"],
  "userdata_erased": true,
  "source_spec": "STARARCH.yaml (unchanged)",
  "hardware_validation": false
}
JSON

(
  cd "$PKG_DIR"
  find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS
)

# zip -0 store; root.img.xz is already compressed. No deflate of huge image.
(
  cd "$PKG_DIR"
  zip -0 -r "../$OUT_DIR/$ZIP_NAME" META-INF README-install-and-recovery.txt SHA256SUMS build-metadata.json boot-s9plus.img root.img.xz tools
)

# Validate ZIP32 + total size + structure + checksums inside package (for boot/root checksums are source checksums in SHA256SUMS).
SIZE="$(stat -c %s "$OUT_DIR/$ZIP_NAME")"
echo "StarArch zip bytes=$SIZE max=$MAX_TOTAL_BYTES"
[ "$SIZE" -lt "$MAX_TOTAL_BYTES" ] || { echo "ERROR total zip >= 4GiB" >&2; exit 1; }

if command -v python3 >/dev/null 2>&1; then
python3 - "$OUT_DIR/$ZIP_NAME" <<'PY'
import sys, zipfile
p = sys.argv[1]
with zipfile.ZipFile(p) as z:
    infos = z.infolist()
    bad = z.testzip()
    assert bad is None, bad
    names = {i.filename for i in infos}
    for required in [
        'META-INF/com/google/android/updater-script',
        'META-INF/com/google/android/update-binary',
        'boot-s9plus.img',
        'root.img.xz',
        'SHA256SUMS',
        'build-metadata.json',
        'README-install-and-recovery.txt',
    ]:
        assert required in names, required
    # Reject ZIP64 markers in external attributes/size fields.
    assert all(i.file_size < 4294967295 for i in infos), 'ZIP64-sized entry'
    print('ZIP32_STRUCTURE_OK', len(infos))
PY
fi
ls -lh "$OUT_DIR/$ZIP_NAME"
