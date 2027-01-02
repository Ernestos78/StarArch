#!/usr/bin/env bash
# StarArch-star2lte-TWRP.zip - single-file ZIP32 TWRP package, star2lte SM-G965F.
#
#   BOOT_IMG=boot-s9plus.img ROOT_IMG=root.img OUT_DIR=release-assets ...
#
# Contents: boot-s9plus.img + root.img.xz + META-INF custom update-binary +
# minimal updater-script + SHA256SUMS + build-metadata.json + README.
# ZIP32 (no Zip64), stored (no outer deflate), no split parts, total < 4 GiB.
# Writes only BOOT + USERDATA; never touches RECOVERY/EFS/modem/VENDOR/etc.
set -euo pipefail

BOOT_IMG="${BOOT_IMG:-out/stararch-star2lte-boot.img}"
ROOT_IMG="${ROOT_IMG:-build/root.img}"        # raw ext4 label STARARCH
OUT_DIR="${OUT_DIR:-release-assets}"
PKG_DIR="${PKG_DIR:-build/stararch-twrp}"
ZIP_NAME="${ZIP_NAME:-StarArch-star2lte-TWRP.zip}"
MAX_TOTAL_BYTES="${MAX_TOTAL_BYTES:-4294967295}"
BOOT_PARTITION_BYTES="${BOOT_PARTITION_BYTES:-57671680}"
XZ_PRESET="${XZ_PRESET:--6}"

BOOT_OUT_NAME=boot-s9plus.img
ROOT_OUT_NAME=root.img.xz

[ -s "$BOOT_IMG" ] || { echo "missing BOOT_IMG=$BOOT_IMG" >&2; exit 1; }
[ -s "$ROOT_IMG" ] || { echo "missing ROOT_IMG=$ROOT_IMG" >&2; exit 1; }

for t in zip sha256sum xz stat python3 cmp; do
	command -v "$t" >/dev/null 2>&1 || { echo "missing tool $t" >&2; exit 1; }
done

# --- e2fsck raw rootfs checks ---------------------------------------------------
if command -v e2fsck >/dev/null 2>&1; then
	echo "=== read-only e2fsck on root.img ==="
	e2fsck -fn "$ROOT_IMG" || { echo "e2fsck failed on $ROOT_IMG" >&2; exit 1; }
fi

# --- paths -----------------------------------------------------------------------
mkdir -p "$OUT_DIR" "$PKG_DIR"
OUT_DIR_ABS=$(cd "$OUT_DIR" && pwd)
PKG_DIR_ABS=$(cd "$PKG_DIR" && pwd)
UPDATER_SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stararch-update-binary.sh"
[ -s "$UPDATER_SRC" ] || { echo "missing $UPDATER_SRC" >&2; exit 1; }

rm -rf "$PKG_DIR_ABS"
mkdir -p "$PKG_DIR_ABS/META-INF/com/google/android"

BOOT_SIZE=$(stat -c %s "$BOOT_IMG")
[ "$BOOT_SIZE" -gt 0 ] || { echo "empty boot" >&2; exit 1; }
[ "$BOOT_SIZE" -le "$BOOT_PARTITION_BYTES" ] || { echo "boot image too big: $BOOT_SIZE > $BOOT_PARTITION_BYTES" >&2; exit 1; }

cp "$BOOT_IMG" "$PKG_DIR_ABS/$BOOT_OUT_NAME"

# --- rootfs xz + verify roundtrip ----------------------------------------------
UNCOMPRESSED_SIZE=$(stat -c %s "$ROOT_IMG")
UNCOMPRESSED_SHA=$(sha256sum "$ROOT_IMG" | cut -d' ' -f1)

echo "=== xz (single stream, CRC64, deterministic single-thread) ==="
xz --version | head -n1
xz -T1 -c --check=crc64 $XZ_PRESET "$ROOT_IMG" > "$PKG_DIR_ABS/$ROOT_OUT_NAME"
xz -t "$PKG_DIR_ABS/$ROOT_OUT_NAME"

TMPD=$(mktemp -d); trap 'rm -rf "$TMPD"' EXIT
xz -dc "$PKG_DIR_ABS/$ROOT_OUT_NAME" > "$TMPD/roundtrip.img"
cmp "$ROOT_IMG" "$TMPD/roundtrip.img" || { echo "xz roundtrip mismatch" >&2; exit 1; }
got_size=$(stat -c %s "$TMPD/roundtrip.img")
got_sha=$(sha256sum "$TMPD/roundtrip.img" | cut -d' ' -f1)
[ "$UNCOMPRESSED_SIZE" = "$got_size" ] || { echo "size roundtrip mismatch" >&2; exit 1; }
[ "$UNCOMPRESSED_SHA" = "$got_sha" ] || { echo "sha roundtrip mismatch" >&2; exit 1; }
[ "$got_size" -gt 0 ]
ROOT_XZ_SIZE=$(stat -c %s "$PKG_DIR_ABS/$ROOT_OUT_NAME")

# --- updater ---------------------------------------------------------------------
UPDATER="$PKG_DIR_ABS/META-INF/com/google/android/update-binary"
cp "$UPDATER_SRC" "$UPDATER"
chmod 755 "$UPDATER"
sh -n "$UPDATER"

printf '# StarArch custom TWRP updater; see update-binary.\n' \
	> "$PKG_DIR_ABS/META-INF/com/google/android/updater-script"

XZ_VERSION=$(xz --version | head -n1)

cat > "$PKG_DIR_ABS/README-install-and-recovery.txt" <<'TXT'
StarArch star2lte (Samsung Galaxy S9+ SM-G965F) - EXPERIMENTAL, NOT HARDWARE VERIFIED
==========================================================================================

Target: star2lte ONLY (SM-G965F). NOT starlte S9. NOT Snapdragon SM-G965U.
OS: StarArch = Arch Linux ARM aarch64 + Linux mainline + star2lte + systemd.
No Android/Halium, no Ubuntu, no proot/chroot/Termux.

RECOVERY: official TWRP for star2lte. Keep TWRP on RECOVERY. S-Boot untouched.
Bootloader unlocked. Battery sufficient. Backup EFS, modem, BOOT, RECOVERY, USERDATA.
Keep a known-good BOOT image + full backup. If in doubt, STOP.

ZIP32, one file, no Zip64, no splits. Source: external microSD or verified USB OTG.
NOT from USERDATA, NOT adb sideload. Flash from TWRP, reboot manually.

WRITES ONLY:
  boot-s9plus.img -> /dev/block/by-name/BOOT        (uniLoader Samsung boot)
  root.img.xz     -> xz -dc | raw ext4 -> /dev/block/by-name/USERDATA

REQUIRES the stock VENDOR partition: StarArch mounts it read-only at /vendor
at boot and loads Wi-Fi, Bluetooth and ABOX DSP firmware from it. The installer
checks VENDOR and stops if it is missing. It NEVER writes VENDOR, MODEM, EFS or
PERSIST. No firmware blobs are shipped in this package.

USERDATA (all existing data + OS) IS ERASED. Root image written first + verified;
then BOOT. On any partial write/failure: remain in TWRP; reinstall complete known-good
BOOT + USERDATA pair, or restore full backup. If BOOT was already written but USERDATA
failed, do NOT reboot into the new BOOT without restoring matching USERDATA.
If USERDATA was already written + verified but BOOT failed, USERDATA already erased;
restore known-good or re-flash full pair. Flash a complete known-good pair.

NEVER touches: RECOVERY, EFS, CPEFS, modem, RADIO, VENDOR, SYSTEM, BOOTLOADER,
partition table (PIT), all other partitions.

All inner checksums (SHA256SUMS), payload xz test, sizes vs BOOT/USERDATA,
device identity (star2lte + SM-G965F), partition identity (GPT PARTNAME),
mounts + holders are checked BEFORE any write. Stops on first error.
Readback verification after each write + read-only e2fsck on USERDATA.
Leave phone in TWRP; no auto reboot.

Rootfs: GPT PARTNAME=USERDATA, ext4 label STARARCH, /etc/stararch-release,
/sbin/init, Arch systemd. First boot: USB serial (ttyGS0) or display. SSH for
stararch uses the default password 1234 or a public key injected at build
(root cannot log in over SSH). Users root and stararch have the password 1234
(console, SSH for stararch, sudo); change it with `passwd`.

Recovery after failure: restore TWRP backup; or stock firmware via Odin/Heimdall;
do not restore EFS/modem unless you have verified backups and explicit recovery.
TXT

# --- inner checksums + metadata ----------------------------------------------------
cat > "$PKG_DIR_ABS/build-metadata.json" <<JSON
{
  "project": "StarArch",
  "filename": "$ZIP_NAME",
  "device": "star2lte",
  "model_number": "SM-G965F",
  "model": "Samsung Galaxy S9+",
  "soc": "Exynos 9810 (S5E9810)",
  "arch": "aarch64",
  "distribution": "Arch Linux ARM",
  "os_name": "StarArch",
  "kernel": "mainline Linux + star2lte + uniLoader + StarArch initramfs",
  "boot_image": "$BOOT_OUT_NAME",
  "root_payload_member": "$ROOT_OUT_NAME",
  "rootfs": "ext4 label STARARCH; /etc/stararch-release; /sbin/init; Arch systemd",
  "rootfs_compression": "xz single stream CRC64",
  "xz_version": "$XZ_VERSION",
  "root_img_uncompressed_size": $UNCOMPRESSED_SIZE,
  "root_img_uncompressed_sha256": "$UNCOMPRESSED_SHA",
  "root_img_xz_size": $ROOT_XZ_SIZE,
  "boot_image_size": $BOOT_SIZE,
  "boot_partition_capacity_bytes_reference": $BOOT_PARTITION_BYTES,
  "partitions_written": ["BOOT", "USERDATA"],
  "partitions_prohibited": ["RECOVERY","EFS","CPEFS","MODEM","RADIO","VENDOR","SYSTEM","BOOTLOADER","PIT","PERSIST","all_unlisted"],
  "vendor_required": true,
  "firmware_blobs_shipped": false,
  "firmware_source": "phone stock VENDOR partition, mounted read-only at /vendor at boot",
  "userdata_erased": true,
  "zip_format": "ZIP32 no Zip64 no splits",
  "zip_compression": "stored (no outer deflate on payloads)",
  "hardware_validation": false,
  "source_spec": "STARARCH.yaml unchanged",
  "build_id": "${STARARCH_BUILD_ID:-gha}",
  "build_date": "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
}
JSON

(	cd "$PKG_DIR_ABS"
	sha256sum \
		"$BOOT_OUT_NAME" "$ROOT_OUT_NAME" \
		META-INF/com/google/android/update-binary \
		META-INF/com/google/android/updater-script \
		README-install-and-recovery.txt \
		build-metadata.json > SHA256SUMS
)

# --- ZIP32 stored ---------------------------------------------------------------
ZIP_ABS="$OUT_DIR_ABS/$ZIP_NAME"
rm -f "$ZIP_ABS" "$ZIP_ABS.sha256"
(	cd "$PKG_DIR_ABS"
	zip -0 -r "$ZIP_ABS" \
		META-INF README-install-and-recovery.txt SHA256SUMS build-metadata.json \
		"$BOOT_OUT_NAME" "$ROOT_OUT_NAME"
)
[ -s "$ZIP_ABS" ] || { echo "zip not created" >&2; exit 1; }

SIZE=$(stat -c %s "$ZIP_ABS")
echo "StarArch zip bytes=$SIZE max=$MAX_TOTAL_BYTES"
[ "$SIZE" -lt "$MAX_TOTAL_BYTES" ] || { echo "ERROR total zip >= 4GiB" >&2; exit 1; }

(	cd "$OUT_DIR_ABS" && sha256sum "$ZIP_NAME" > "$ZIP_NAME.sha256" )

# --- verification ---------------------------------------------------------------
python3 - "$ZIP_ABS" "$UNCOMPRESSED_SIZE" "$UNCOMPRESSED_SHA" <<'PY'
import sys, zipfile, hashlib
p, uncompressed_size, uncompressed_sha = sys.argv[1], int(sys.argv[2]), sys.argv[3]

with zipfile.ZipFile(p) as z:
    infos = z.infolist()
    bad = z.testzip(); assert bad is None, bad
    names = {i.filename for i in infos}
    required = {
        'META-INF/com/google/android/updater-script',
        'META-INF/com/google/android/update-binary',
        'boot-s9plus.img', 'root.img.xz', 'SHA256SUMS',
        'build-metadata.json', 'README-install-and-recovery.txt',
    }
    assert required <= names, sorted(required - names)
    assert all(i.file_size < 4294967295 for i in infos), 'ZIP64-sized entry'
    assert sum(1 for _ in infos) < 4294967295

    updater = z.read('META-INF/com/google/android/update-binary').decode('utf-8')
    assert updater.startswith('#!/sbin/sh'), 'shebang #!/sbin/sh'

    sums = z.read('SHA256SUMS').decode('utf-8').strip().splitlines()
    for line in sums:
        digest, _, name = line.partition('  ')
        name = name.removeprefix('*').removeprefix('./')
        assert len(digest) == 64, line
        if name == 'SHA256SUMS': continue
        actual = hashlib.sha256(z.read(name)).hexdigest()
        assert actual == digest, f'checksum {name}'
    print('ZIP32_STRUCTURE_OK inner checksums OK entries=%d' % len(infos))
    print('uncompressed_root_img_size=%d' % uncompressed_size)
    print('uncompressed_root_img_sha256=%s' % uncompressed_sha)
PY

if command -v shellcheck >/dev/null 2>&1; then
	shellcheck -S error -s sh "$UPDATER_SRC" || { echo "shellcheck failed" >&2; exit 1; }
fi

ls -lh "$ZIP_ABS" "$ZIP_ABS.sha256"
echo "MAKE_TWRP_ZIP_OK $ZIP_ABS"
