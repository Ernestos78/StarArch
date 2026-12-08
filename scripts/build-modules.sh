#!/bin/bash
# Build the StarArch out-of-tree sound + Bluetooth stack against the exact
# kernel built by scripts/build-kernel.sh, without changing that kernel image.
#
# The main Image deliberately has SOUND/SND/BT off (small, and nothing in the
# boot path needs them). Two derived build trees reuse the main configuration:
#
#   out-snd  sound core + snd-zrn-abox (ABOX DSP, MAX98512, microphones)
#   out-bt   Bluetooth core + HCI UART/BCM + zrn-bt (UART_BT, BT_EN, BT_WAKE)
#
# Only modular options are added, so every built-in stays byte-identical to the
# flashed kernel and the modules load by vermagic. This is the recipe proven on
# the ztOS starlte/star2lte bring-up.
#
#   scripts/build-modules.sh
# Env:
#   STARARCH_KERNEL_SRC   source tree (default: build/linux-7.1)
#   STARARCH_KERNEL_OUT   main kernel build dir (default: $SRC/out)
#   STARARCH_MODULES_OUT  staging root (default: build/modules)
#
# Output: $STARARCH_MODULES_OUT/lib/modules/<release>/extra/*.ko + depmod files
#         $STARARCH_MODULES_OUT/modules-metadata.txt
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SRC=${STARARCH_KERNEL_SRC:-$ROOT/build/linux-7.1}
KOUT=${STARARCH_KERNEL_OUT:-$SRC/out}
OUT=${STARARCH_MODULES_OUT:-$ROOT/build/modules}
TC=$ROOT/build/toolchain/arm-gnu-toolchain-14.2.rel1-x86_64-aarch64-none-linux-gnu/bin

[ -x "$TC/aarch64-none-linux-gnu-gcc" ] || { echo "missing toolchain in $TC" >&2; exit 1; }
[ -f "$KOUT/.config" ] || { echo "missing $KOUT/.config; run build-kernel.sh first" >&2; exit 1; }
[ -f "$SRC/Makefile" ] || { echo "missing kernel source $SRC" >&2; exit 1; }
command -v depmod >/dev/null 2>&1 || { echo "depmod not found (install kmod)" >&2; exit 1; }

export PATH="$TC:$PATH"
export LC_ALL=C ARCH=arm64 CROSS_COMPILE=aarch64-none-linux-gnu-
export KBUILD_MODPOST_WARN=1

REL=$(make -s -C "$SRC" O="$KOUT" kernelrelease)
[ -n "$REL" ] || { echo "empty kernel release" >&2; exit 1; }
echo "kernel release: $REL"

# The Bluetooth firmware quirk and 3 Mbaud speed are set from the star2lte
# compatible string. The kernel Image was already built; these drivers are
# modules, so patching the source now is safe.
python3 "$ROOT/third_party/bluetooth/patch-btbcm.py" "$SRC"

cfg() { "$SRC/scripts/config" --file "$1" "${@:2}"; }

# --------------------------------------------------------------- sound ------
SND=$SRC/out-snd
rm -rf "$SND"
mkdir -p "$SND"
cp "$KOUT/.config" "$SND/.config"
cfg "$SND/.config" -m SOUND -m SND -m SND_DUMMY -e SND_DRIVERS \
	-d SND_SOC -d SND_USB -d SND_HRTIMER -d SND_ALOOP -d SND_OSSEMUL -d SND_SEQUENCER \
	-d SND_PCI -d SND_HDA -d SND_SPI -d SND_ARM -d SND_VIRTIO
make -s -C "$SRC" O="$SND" olddefconfig
make -s -C "$SRC" O="$SND" modules_prepare
[ -f "$KOUT/Module.symvers" ] && cp "$KOUT/Module.symvers" "$SND/Module.symvers"

echo "=== build sound core ==="
make -s -j"$(nproc)" -C "$SRC" O="$SND" \
	sound/soundcore.ko sound/core/snd.ko sound/core/snd-timer.ko sound/core/snd-pcm.ko \
	drivers/i2c/algos/i2c-algo-bit.ko drivers/i2c/busses/i2c-gpio.ko

echo "=== build snd-zrn-abox ==="
make -s -C "$SRC" O="$SND" M="$ROOT/third_party/audio/driver" modules

# ------------------------------------------------------------ bluetooth -----
BT=$SRC/out-bt
rm -rf "$BT"
mkdir -p "$BT"
cp "$KOUT/.config" "$BT/.config"
# SERIAL_DEV_BUS and SERIAL_SAMSUNG are built into the main Image; repeat them
# here so hci_uart's serdev references resolve to the kernel, not to modules.
cfg "$BT/.config" -m BT -m BT_HCIUART -e BT_HCIUART_SERDEV -e BT_HCIUART_H4 \
	-e BT_HCIUART_BCM -m BT_BCM -m BT_RFCOMM -m BT_HIDP -e BT_LE -m RFKILL \
	-m CRYPTO_ECDH -m CRYPTO_AES -m CRYPTO_CMAC \
	-e SERIAL_DEV_BUS -e SERIAL_DEV_CTRL_TTYPORT
make -s -C "$SRC" O="$BT" olddefconfig
make -s -C "$SRC" O="$BT" modules_prepare
[ -f "$KOUT/Module.symvers" ] && cp "$KOUT/Module.symvers" "$BT/Module.symvers"

echo "=== build crypto helpers ==="
make -s -j"$(nproc)" -C "$SRC" O="$BT" \
	crypto/aes.ko crypto/cmac.ko crypto/ecc.ko crypto/ecdh_generic.ko crypto/kpp.ko

echo "=== build Bluetooth core ==="
make -s -j"$(nproc)" -C "$SRC" O="$BT" M="$SRC/net/bluetooth" modules

echo "=== build Bluetooth drivers ==="
make -s -j"$(nproc)" -C "$SRC" O="$BT" M="$SRC/drivers/bluetooth" modules \
	KBUILD_EXTRA_SYMBOLS="$BT/crypto/Module.symvers $BT/net/bluetooth/Module.symvers"

echo "=== build zrn-bt ==="
make -s -C "$SRC" O="$BT" M="$ROOT/third_party/bluetooth/driver" modules

echo "=== build rfkill ==="
make -s -C "$SRC" O="$BT" net/rfkill/rfkill.ko

# --------------------------------------------------------------- stage ------
MODREL=$OUT/lib/modules/$REL
rm -rf "$OUT"
mkdir -p "$MODREL/extra"

copy_ko() {
	# $1: source .ko, $2: required? (yes/no)
	if [ -s "$1" ]; then
		cp "$1" "$MODREL/extra/"
	else
		[ "$2" = no ] && return 0
		echo "missing module: $1" >&2
		exit 1
	fi
}

copy_ko "$SND/sound/soundcore.ko" yes
copy_ko "$SND/sound/core/snd.ko" yes
copy_ko "$SND/sound/core/snd-timer.ko" yes
copy_ko "$SND/sound/core/snd-pcm.ko" yes
copy_ko "$SND/drivers/i2c/algos/i2c-algo-bit.ko" yes
copy_ko "$SND/drivers/i2c/busses/i2c-gpio.ko" yes
copy_ko "$ROOT/third_party/audio/driver/snd-zrn-abox.ko" yes

copy_ko "$BT/crypto/aes.ko" yes
copy_ko "$BT/crypto/cmac.ko" yes
copy_ko "$BT/crypto/ecc.ko" yes
copy_ko "$BT/crypto/ecdh_generic.ko" yes
copy_ko "$BT/crypto/kpp.ko" yes
copy_ko "$BT/net/bluetooth/bluetooth.ko" yes
copy_ko "$BT/net/bluetooth/rfcomm.ko" yes
copy_ko "$BT/net/bluetooth/hidp.ko" no
copy_ko "$BT/drivers/bluetooth/btbcm.ko" yes
copy_ko "$BT/drivers/bluetooth/hci_uart.ko" yes
copy_ko "$BT/net/rfkill/rfkill.ko" yes
copy_ko "$ROOT/third_party/bluetooth/driver/zrn-bt.ko" yes
copy_ko "$ROOT/third_party/bluetooth/driver/zrn_btgate.ko" no

# Remove build products accidentally left in the source directory.
rm -f "$ROOT/third_party/audio/driver/snd-zrn-abox.ko" \
	"$ROOT/third_party/bluetooth/driver/zrn-bt.ko" \
	"$ROOT/third_party/bluetooth/driver/zrn_btgate.ko"

# Modules the main Image has built in, so modprobe does not look for them.
for f in modules.builtin modules.builtin.modinfo; do
	[ -f "$KOUT/$f" ] && cp "$KOUT/$f" "$MODREL/$f"
done

depmod -b "$OUT" "$REL"
[ -s "$MODREL/modules.dep" ] || { echo "depmod produced no modules.dep" >&2; exit 1; }

for m in snd-zrn-abox.ko zrn-bt.ko bluetooth.ko hci_uart.ko btbcm.ko snd-pcm.ko; do
	[ -s "$MODREL/extra/$m" ] || { echo "missing module $m" >&2; exit 1; }
done
vermagic=$(modinfo -F vermagic "$MODREL/extra/snd-zrn-abox.ko" 2>/dev/null | awk '{print $1}')
[ "$vermagic" = "$REL" ] || { echo "vermagic mismatch: module=$vermagic kernel=$REL" >&2; exit 1; }

{
	echo "kernel_release=$REL"
	echo "kernel_vermagic=$vermagic"
	echo "modules_dir=$MODREL"
	echo "module_count=$(find "$MODREL/extra" -name '*.ko' | wc -l)"
	echo "snd_zrn_abox_sha256=$(sha256sum "$MODREL/extra/snd-zrn-abox.ko" | cut -d' ' -f1)"
	echo "zrn_bt_sha256=$(sha256sum "$MODREL/extra/zrn-bt.ko" | cut -d' ' -f1)"
	echo "build_date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} | tee "$OUT/modules-metadata.txt"

find "$MODREL/extra" -name '*.ko' -printf '%f\n' | sort
echo "BUILD_MODULES_OK $MODREL"
