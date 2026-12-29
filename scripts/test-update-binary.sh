#!/usr/bin/env bash
# CI test: run StarArch update-binary in test mode against temporary regular
# files. Verifies checksums, xz, readback, prohibited partitions unchanged.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
UPD="$ROOT/scripts/stararch-update-binary.sh"
sh -n "$UPD"

T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/pkg/META-INF/com/google/android" "$T/fake" "$T/src"

# payloads
printf 'stararch test boot image\n' > "$T/pkg/boot-s9plus.img"
head -c 1048576 /dev/zero > "$T/src/root.img"
xz -c --check=crc64 "$T/src/root.img" > "$T/pkg/root.img.xz"

cp "$UPD" "$T/pkg/META-INF/com/google/android/update-binary"
printf '# test\n' > "$T/pkg/META-INF/com/google/android/updater-script"
printf 'readme\n' > "$T/pkg/README-install-and-recovery.txt"
chmod 755 "$T/pkg/META-INF/com/google/android/update-binary"

root_size=$(stat -c %s "$T/src/root.img")
root_sha=$(sha256sum "$T/src/root.img" | cut -d' ' -f1)

cat > "$T/pkg/build-metadata.json" <<JSON
{
  "project": "StarArch",
  "device": "star2lte",
  "model_number": "SM-G965F",
  "arch": "aarch64",
  "root_img_uncompressed_size": $root_size,
  "root_img_uncompressed_sha256": "$root_sha",
  "partitions_written": ["BOOT","USERDATA"]
}
JSON

( cd "$T/pkg"
  sha256sum \
    boot-s9plus.img root.img.xz \
    META-INF/com/google/android/update-binary \
    META-INF/com/google/android/updater-script \
    README-install-and-recovery.txt build-metadata.json > SHA256SUMS
  zip -0 -qr "$T/stararch-test.zip" .
)

# fake block files + prohibited partitions
mkdir -p "$T/fake"
head -c 4194304 /dev/zero > "$T/fake/USERDATA"
head -c 1048576 /dev/zero > "$T/fake/BOOT"
printf 'EFS-KEEP\n' > "$T/fake/EFS"
printf 'RECOVERY-KEEP\n' > "$T/fake/RECOVERY"
printf 'VENDOR-KEEP\n' > "$T/fake/VENDOR"
printf 'MODEM-KEEP\n' > "$T/fake/MODEM"

sha256sum "$T/fake/EFS" "$T/fake/RECOVERY" "$T/fake/VENDOR" "$T/fake/MODEM" > "$T/prohibited.before"

# recovery invokes update-binary <update-binary-name> <OUTFD> <ZIPFILE>
if ! STARARCH_TEST_MODE=1 \
	STARARCH_TEST_BOOT_DEV="$T/fake/BOOT" \
	STARARCH_TEST_USER_DEV="$T/fake/USERDATA" \
	STARARCH_TEST_BYNAME="$T/fake" \
	sh "$T/pkg/META-INF/com/google/android/update-binary" "" 1 "$T/stararch-test.zip"; then
	echo "update-binary test run failed" >&2
	exit 1
fi

sha256sum "$T/fake/EFS" "$T/fake/RECOVERY" "$T/fake/VENDOR" "$T/fake/MODEM" > "$T/prohibited.after"
# hash file lines contain tmpdir path same; compare checksums column
cut -d' ' -f1 "$T/prohibited.before" > "$T/prohibited.before.h"
cut -d' ' -f1 "$T/prohibited.after" > "$T/prohibited.after.h"
diff "$T/prohibited.before.h" "$T/prohibited.after.h" || { echo "prohibited partitions changed!" >&2; exit 1; }

# Missing VENDOR must abort before any write, with a clear error.
mkdir -p "$T/fake-novendor"
head -c 4194304 /dev/zero > "$T/fake-novendor/USERDATA"
head -c 1048576 /dev/zero > "$T/fake-novendor/BOOT"
printf 'EFS-KEEP\n' > "$T/fake-novendor/EFS"
user_before=$(sha256sum "$T/fake-novendor/USERDATA" | cut -d' ' -f1)
boot_before=$(sha256sum "$T/fake-novendor/BOOT" | cut -d' ' -f1)
if out=$(STARARCH_TEST_MODE=1 \
	STARARCH_TEST_BOOT_DEV="$T/fake-novendor/BOOT" \
	STARARCH_TEST_USER_DEV="$T/fake-novendor/USERDATA" \
	STARARCH_TEST_BYNAME="$T/fake-novendor" \
	sh "$T/pkg/META-INF/com/google/android/update-binary" "" 1 "$T/stararch-test.zip" 2>&1); then
	echo "update-binary must fail when VENDOR is missing" >&2
	exit 1
fi
printf '%s\n' "$out" | grep -q 'VENDOR partition missing' || {
	echo "missing VENDOR error message" >&2
	printf '%s\n' "$out" >&2
	exit 1
}
[ "$(sha256sum "$T/fake-novendor/USERDATA" | cut -d' ' -f1)" = "$user_before" ] || { echo "USERDATA changed without VENDOR!" >&2; exit 1; }
[ "$(sha256sum "$T/fake-novendor/BOOT" | cut -d' ' -f1)" = "$boot_before" ] || { echo "BOOT changed without VENDOR!" >&2; exit 1; }

echo "UPDATE_BINARY_TEST_MODE_OK"
