#!/bin/bash
# Build the StarArch out-of-tree sound + Bluetooth stack against the exact
# kernel built by scripts/build-kernel.sh, without changing that kernel image.
#
# The main Image deliberately has SOUND/SND/BT/MMC off (small, and nothing in
# the boot path needs them). Three derived build trees reuse the main
# configuration:
#
#   out-snd  sound core + snd-zrn-abox (ABOX DSP, MAX98512, microphones)
#   out-bt   Bluetooth core + HCI UART/BCM + zrn-bt (UART_BT, BT_EN, BT_WAKE)
#   out-mmc  mmc core + dwmmc2 (microSD; loaded after boot on purpose)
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

REL=$(make -s -C "$SRC" O="$KOUT" kernelrelease)
[ -n "$REL" ] || { echo "empty kernel release" >&2; exit 1; }
echo "kernel release: $REL"

# Reuse the exact built-in symbol CRCs and relocatable kernel object from the
# main Image. MODPOST must see both when each feature is rebuilt as a module.
if [ -s "$KOUT/vmlinux.symvers" ]; then
	KERNEL_SYMVERS=$KOUT/vmlinux.symvers
elif [ -s "$KOUT/Module.symvers" ]; then
	KERNEL_SYMVERS=$KOUT/Module.symvers
else
	echo "missing kernel symbol versions in $KOUT (build vmlinux with CONFIG_MODVERSIONS=y)" >&2
	exit 1
fi
[ -s "$KOUT/vmlinux.o" ] || { echo "missing $KOUT/vmlinux.o; build the main vmlinux first" >&2; exit 1; }

# The Bluetooth firmware quirk and 3 Mbaud speed are set from the star2lte
# compatible string. The kernel Image was already built; these drivers are
# modules, so patching the source now is safe.
python3 "$ROOT/third_party/bluetooth/patch-btbcm.py" "$SRC"

cfg() { "$SRC/scripts/config" --file "$1" "${@:2}"; }

# Exported symbols of the already-built Image. Without this, every external
# module build warns that all built-in exports are undefined.
seed_symvers() {
	local d=$1
	mkdir -p "$d"
	cp "$KERNEL_SYMVERS" "$d/Module.symvers"
	# Keep vmlinux.o out of the derived tree. A lone link makes Kbuild treat
	# that tree as a partially linked kernel and request missing vmlinux.a.
	# Module.symvers supplies the exact built-in export CRCs for MODPOST.
}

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
seed_symvers "$SND"

# In-tree .ko targets (make O=... path/x.ko) run MODPOST in whole-kernel mode,
# which needs vmlinux.o; a derived tree has none, so every kernel export shows
# up as undefined. Build them as M= trees with a separate MO output instead, like
# the Bluetooth and MMC trees below: those resolve against the seeded
# Module.symvers and need no vmlinux.o. Do not also pass the kernel symvers in
# KBUILD_EXTRA_SYMBOLS: modpost already reads the seeded one and reports every
# built-in export as "exported twice".
SND_CORE=$SND/sound
mkdir -p "$SND_CORE"
seed_symvers "$SND_CORE"
echo "=== build sound core ==="
make -s -j"$(nproc)" -C "$SRC" O="$SND" M="$SRC/sound" MO="$SND_CORE" \
	modules

SND_ALGOS=$SND/drivers/i2c/algos
mkdir -p "$SND_ALGOS"
seed_symvers "$SND_ALGOS"
echo "=== build i2c-algo-bit ==="
make -s -j"$(nproc)" -C "$SRC" O="$SND" M="$SRC/drivers/i2c/algos" MO="$SND_ALGOS" \
	modules

SND_BUSSES=$SND/drivers/i2c/busses
mkdir -p "$SND_BUSSES"
seed_symvers "$SND_BUSSES"
echo "=== build i2c-gpio ==="
make -s -j"$(nproc)" -C "$SRC" O="$SND" M="$SRC/drivers/i2c/busses" MO="$SND_BUSSES" \
	KBUILD_EXTRA_SYMBOLS="$SND_ALGOS/Module.symvers" modules

echo "=== build snd-zrn-abox ==="
make -s -C "$SRC" O="$SND" M="$ROOT/third_party/audio/driver" \
	KBUILD_EXTRA_SYMBOLS="$SND_CORE/Module.symvers $SND_ALGOS/Module.symvers" modules

# ------------------------------------------------------------ bluetooth -----
BT=$SRC/out-bt
rm -rf "$BT"
mkdir -p "$BT"
cp "$KOUT/.config" "$BT/.config"
# SERIAL_DEV_BUS and SERIAL_SAMSUNG are built into the main Image; repeat them
# here so hci_uart's serdev references resolve to the kernel, not to modules.
cfg "$BT/.config" -m BT -m BT_HCIUART -e BT_HCIUART_SERDEV -e BT_HCIUART_H4 \
	-e BT_HCIUART_BCM -m BT_BCM -m BT_RFCOMM -m BT_HIDP -e BT_LE -m RFKILL \
	-d CRYPTO_AES_ARM64_BS -d CRYPTO_CHACHA20 -d CRYPTO_SHA3 -d CRYPTO_SM3 \
	-d CRYPTO_USER -d CRYPTO_BENCHMARK -d CRYPTO_USER_API_RNG \
	-e SERIAL_DEV_BUS -e SERIAL_DEV_CTRL_TTYPORT
make -s -C "$SRC" O="$BT" olddefconfig
make -s -C "$SRC" O="$BT" modules_prepare
seed_symvers "$BT"

# RFKILL is a module in this feature tree and Bluetooth imports its symbols.
RFKILL=$BT/net/rfkill
mkdir -p "$RFKILL"
seed_symvers "$RFKILL"
echo "=== build rfkill ==="
make -s -j"$(nproc)" -C "$SRC" O="$BT" M="$SRC/net/rfkill" MO="$RFKILL" \
	modules

# For in-tree sources, M selects source and MO selects the separate output
# tree. Without MO, Kbuild writes .ko files beside the sources, not under out-bt.
BT_CORE=$BT/net/bluetooth
mkdir -p "$BT_CORE"
seed_symvers "$BT_CORE"
echo "=== build Bluetooth core ==="
make -s -j"$(nproc)" -C "$SRC" O="$BT" M="$SRC/net/bluetooth" MO="$BT_CORE" \
	KBUILD_EXTRA_SYMBOLS="$RFKILL/Module.symvers" modules

BT_DRIVERS=$BT/drivers/bluetooth
mkdir -p "$BT_DRIVERS"
seed_symvers "$BT_DRIVERS"
BT_EXTRA="$BT_CORE/Module.symvers $RFKILL/Module.symvers"
echo "=== build Bluetooth drivers ==="
make -s -j"$(nproc)" -C "$SRC" O="$BT" M="$SRC/drivers/bluetooth" MO="$BT_DRIVERS" \
	KBUILD_EXTRA_SYMBOLS="$BT_EXTRA" modules

echo "=== build zrn-bt ==="
make -s -C "$SRC" O="$BT" M="$ROOT/third_party/bluetooth/driver" modules \
	KBUILD_EXTRA_SYMBOLS="$BT_EXTRA $BT_DRIVERS/Module.symvers"

# ---------------------------------------------------------------- microsd ---
# Keep the controller modular so its probe happens only after the safe-boot
# marker service has armed recovery fallback.
MMC=$SRC/out-mmc
rm -rf "$MMC"
mkdir -p "$MMC"
cp "$KOUT/.config" "$MMC/.config"
cfg "$MMC/.config" -m MMC -m MMC_BLOCK -m MMC_DW -m MMC_DW_PLTFM -m MMC_DW_EXYNOS
make -s -C "$SRC" O="$MMC" olddefconfig
make -s -C "$SRC" O="$MMC" modules_prepare
seed_symvers "$MMC"

MMC_CORE=$MMC/drivers/mmc/core
mkdir -p "$MMC_CORE"
seed_symvers "$MMC_CORE"
echo "=== build MMC core ==="
make -s -j"$(nproc)" -C "$SRC" O="$MMC" M="$SRC/drivers/mmc/core" MO="$MMC_CORE" \
	modules

MMC_HOST=$MMC/drivers/mmc/host
mkdir -p "$MMC_HOST"
seed_symvers "$MMC_HOST"
MMC_EXTRA="$MMC_CORE/Module.symvers"
echo "=== build dwmmc2 (Exynos) ==="
make -s -j"$(nproc)" -C "$SRC" O="$MMC" M="$SRC/drivers/mmc/host" MO="$MMC_HOST" \
	KBUILD_EXTRA_SYMBOLS="$MMC_EXTRA" modules

# ------------------------------------------------------------------ wifi -----
# brcmfmac is a module (CONFIG_BRCMFMAC=m, built by build-kernel.sh --wlan):
# it probes after the initramfs has mounted VENDOR read-only and linked the
# phone's own firmware into /lib/firmware. Nothing is embedded in the Image.
WIFI_KO_DIR=$KOUT/drivers/net/wireless/broadcom/brcm80211/brcmfmac
BRCMUTIL_KO=$KOUT/drivers/net/wireless/broadcom/brcm80211/brcmutil/brcmutil.ko
WIFI_MODULES=""
if grep -qx 'CONFIG_BRCMFMAC=m' "$KOUT/.config"; then
	[ -s "$WIFI_KO_DIR/brcmfmac.ko" ] || { echo "missing $WIFI_KO_DIR/brcmfmac.ko (build-kernel.sh must build modules with --wlan)" >&2; exit 1; }
	[ -s "$BRCMUTIL_KO" ] || { echo "missing $BRCMUTIL_KO" >&2; exit 1; }
	WIFI_MODULES=$(find "$WIFI_KO_DIR" -name 'brcmfmac*.ko' -size +0 -print | sort)
	WIFI_MODULES="$BRCMUTIL_KO $WIFI_MODULES"
	[ -n "$WIFI_MODULES" ] || { echo "no brcmfmac modules found in $WIFI_KO_DIR" >&2; exit 1; }
fi

# --------------------------------------------------------------- stage ------
MODREL=$OUT/lib/modules/$REL
rm -rf "$OUT"
mkdir -p "$MODREL/extra"

copy_ko() {
	# $1: source .ko, $2: required? (yes/no)
	local src=$1
	if [ ! -s "$src" ]; then
		# Some modules live in a subdirectory of their tree (rfcomm.ko and
		# hidp.ko sit in net/bluetooth/rfcomm/ and hidp/): find them by name.
		src=$(find "$SND" "$BT" "$MMC" -name "$(basename "$1")" -size +0 -print -quit 2>/dev/null || true)
	fi
	if [ -n "$src" ] && [ -s "$src" ]; then
		cp "$src" "$MODREL/extra/"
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

copy_ko "$BT/net/bluetooth/bluetooth.ko" yes
copy_ko "$BT/net/bluetooth/rfcomm.ko" yes
copy_ko "$BT/net/bluetooth/hidp.ko" no
copy_ko "$BT/drivers/bluetooth/btbcm.ko" yes
copy_ko "$BT/drivers/bluetooth/hci_uart.ko" yes
copy_ko "$BT/net/rfkill/rfkill.ko" yes
copy_ko "$ROOT/third_party/bluetooth/driver/zrn-bt.ko" yes
copy_ko "$ROOT/third_party/bluetooth/driver/zrn_btgate.ko" no

copy_ko "$MMC/drivers/mmc/core/mmc_core.ko" yes
copy_ko "$MMC/drivers/mmc/core/mmc_block.ko" yes
copy_ko "$MMC/drivers/mmc/host/dw_mmc.ko" yes
copy_ko "$MMC/drivers/mmc/host/dw_mmc-pltfm.ko" yes
copy_ko "$MMC/drivers/mmc/host/dw_mmc-exynos.ko" yes

if [ -n "$WIFI_MODULES" ]; then
	for ko in $WIFI_MODULES; do
		cp "$ko" "$MODREL/extra/"
	done
fi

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

for m in snd-zrn-abox.ko zrn-bt.ko bluetooth.ko hci_uart.ko btbcm.ko snd-pcm.ko dw_mmc-exynos.ko; do
	[ -s "$MODREL/extra/$m" ] || { echo "missing module $m" >&2; exit 1; }
done
if [ -n "$WIFI_MODULES" ]; then
	[ -s "$MODREL/extra/brcmutil.ko" ] || { echo "missing module brcmutil.ko" >&2; exit 1; }
	[ -s "$MODREL/extra/brcmfmac.ko" ] || { echo "missing module brcmfmac.ko" >&2; exit 1; }
fi
vermagic=$(modinfo -F vermagic "$MODREL/extra/snd-zrn-abox.ko" 2>/dev/null | awk '{print $1}')
[ "$vermagic" = "$REL" ] || { echo "vermagic mismatch: module=$vermagic kernel=$REL" >&2; exit 1; }

{
	echo "kernel_release=$REL"
	echo "kernel_vermagic=$vermagic"
	echo "modules_dir=$MODREL"
	echo "module_count=$(find "$MODREL/extra" -name '*.ko' | wc -l)"
	echo "wifi_modules=$(find "$MODREL/extra" -maxdepth 1 \( -name 'brcmfmac*.ko' -o -name 'brcmutil.ko' \) -printf '%f ' 2>/dev/null)"
	echo "snd_zrn_abox_sha256=$(sha256sum "$MODREL/extra/snd-zrn-abox.ko" | cut -d' ' -f1)"
	echo "zrn_bt_sha256=$(sha256sum "$MODREL/extra/zrn-bt.ko" | cut -d' ' -f1)"
	echo "dw_mmc_exynos_sha256=$(sha256sum "$MODREL/extra/dw_mmc-exynos.ko" | cut -d' ' -f1)"
	echo "build_date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} | tee "$OUT/modules-metadata.txt"

find "$MODREL/extra" -name '*.ko' -printf '%f\n' | sort
echo "BUILD_MODULES_OK $MODREL"
