#!/bin/bash
# Build the StarArch boot image (Galaxy S9+ star2lte by default; --device
# starlte for the S9): mainline 7.1 kernel with the Exynos 9810 drivers of the
# S9+ port (third_party/s9plus), our initramfs built in, wrapped in uniLoader,
# packed as a Samsung boot image.
#
#   scripts/build-kernel.sh <name> [options]
#     --fallback boot|recovery   where a watchdog reset / panic lands (default
#                                boot: TWRP on BOOT, this image on RECOVERY)
#     --no-ufs                   leave the UFS host disabled
#     --power                    MAX77705 charger + fuel gauge
#     --acpm                     ACPM mailbox to the S2MPS18 PMIC (rails)
#     --cpufreq                  CPU frequency scaling, vendor PLL tables (implies --acpm)
#     --touch                    S6SY761 touch controller (implies --acpm: its
#                                rails have to be power-cycled to answer)
#     --gpu                      Mali-G72 through Panfrost (implies --acpm)
#     --decon                    DECON scanout instead of the bootloader framebuffer
#     --wlan                     BCM4361 over the PCIe root complex; brcmfmac is
#                                a module and loads firmware from VENDOR at boot
#     --sensors                  IIO sensors + NFC/thermal/LED kernel support
#     --pm-debug                 suspend stage tests and device PM diagnostics
#     --lockup                   soft/hard lockup detectors that panic (backtrace in ramoops)
#     --cmdline "..."            extra kernel command line (stararch.rescue=1 forces the initramfs rescue console)
#
# Output: out/<name>.img (+ .config, .dts, .sha256). Runs unprivileged; the
# toolchain, kernel tree and busybox live under build/.
set -euo pipefail
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
B=$ROOT/build
SRC=$B/linux-7.1
PORT=$ROOT/third_party/s9plus
TC=$B/toolchain/arm-gnu-toolchain-14.2.rel1-x86_64-aarch64-none-linux-gnu/bin
REF=${REF_OVERRIDE:-$ROOT/stock/RECOVERY.img}    # stock/TWRP reference; override with --ref
export PATH=$TC:$PATH LC_ALL=C ARCH=arm64 CROSS_COMPILE=aarch64-none-linux-gnu-

NAME=${1:?image name}
shift
DEVICE=${STARARCH_DEVICE:-star2lte}
FALLBACK=boot
DTS_FLAGS=()
EXTRA=
UFS=1 ACPM= CPUFREQ= GPU= DECON= WLAN= SENSORS= PMDEBUG= LOCKUP=
# REF_OVERRIDE may come from the environment or --ref. Keep the environment
# value, but define it so 'set -u' does not fail when neither is given.
REF_OVERRIDE=${REF_OVERRIDE:-}
while [ $# -gt 0 ]; do
	case "$1" in
	--device) DEVICE=$2; shift ;;
	--ref) REF_OVERRIDE=$2; shift ;;
	--fallback) FALLBACK=$2; shift ;;
	--no-ufs) UFS= ;;
	--power) DTS_FLAGS+=(--power) ;;
	--touch) DTS_FLAGS+=(--touch); ACPM=1 ;;
	--gpu) DTS_FLAGS+=(--gpu); GPU=1; ACPM=1 ;;
	--decon) DTS_FLAGS+=(--decon); DECON=1 ;;
	--wlan) DTS_FLAGS+=(--wlan); WLAN=1 ;;
	--sensors) SENSORS=1 ;;
	--pm-debug) PMDEBUG=1 ;;
	--lockup) LOCKUP=1 ;;
	--acpm) ACPM=1 ;;
	--cpufreq) CPUFREQ=1; ACPM=1 ;;
	--cmdline) EXTRA=$2; shift ;;
	*) echo "unknown option $1" >&2; exit 2 ;;
	esac
	shift
done
[ -n "$UFS" ] && DTS_FLAGS+=(--ufs)
case "$FALLBACK" in
boot) INFORM3=0x12345670 ;;
recovery) INFORM3=0x12345674 ;;
*) echo "--fallback boot|recovery" >&2; exit 2 ;;
esac
mkdir -p "$ROOT/out"
OUT=$ROOT/out/$NAME

case "$DEVICE" in
starlte)
	DTS=arch/arm64/boot/dts/exynos/exynos9810-starlte-zt.dts
	DTB=$SRC/out/arch/arm64/boot/dts/exynos/exynos9810-starlte-zt.dtb
	BASE_DTS="$PORT/src/mainline-dts/exynos9810-star2lte.dts"
	REF_DEFAULT=$ROOT/stock/RECOVERY.img
	;;
star2lte)
	DTS=arch/arm64/boot/dts/exynos/exynos9810-star2lte-zt.dts
	DTB=$SRC/out/arch/arm64/boot/dts/exynos/exynos9810-star2lte-zt.dtb
	BASE_DTS="$PORT/src/mainline-dts/exynos9810-star2lte.dts"
	REF_DEFAULT=$ROOT/stock/STAR2LTE-RECOVERY.img
	echo "StarArch star2lte SM-G965F (experimental; not hardware-verified)" >&2
	;;
*)
	echo "unknown --device $DEVICE (expected starlte or star2lte)" >&2; exit 2 ;;
esac
if [ -n "$REF_OVERRIDE" ]; then
	REF="$REF_OVERRIDE"
elif [ -f "$REF_DEFAULT" ]; then
	REF="$REF_DEFAULT"
fi

echo "=== device tree ==="
if [ "$DEVICE" = starlte ]; then
	python3 "$ROOT/kernel/make-dts.py" "$BASE_DTS" "$SRC/$DTS" "${DTS_FLAGS[@]}" --fallback "$FALLBACK"
else
	# Keep the SM-G965F board DTS intact, but honour the same feature switches
	# as the S9 build. In particular --wlan must enable PCIe channel 0 (BCM4361)
	# and restore its GPIO pinctrl providers before PCI resume_noirq.
	python3 "$ROOT/kernel/configure-star2lte-dts.py" "$BASE_DTS" "$SRC/$DTS" "${DTS_FLAGS[@]}" --fallback "$FALLBACK"
fi
DTB_NAME=$(basename "$DTS" .dts).dtb
grep -q "$DTB_NAME" "$SRC/arch/arm64/boot/dts/exynos/Makefile" ||
	sed -i "s|^\(\s*\)exynos9810-starlte.dtb\(.*\)$|&\n\1${DTB_NAME}\2|" \
		"$SRC/arch/arm64/boot/dts/exynos/Makefile"
grep -q "$DTB_NAME" "$SRC/arch/arm64/boot/dts/exynos/Makefile"

echo "=== port drivers ==="
BUILD=$B bash "$PORT/scripts/build/apply_drivers.sh" "$SRC" | tail -n 3
# our own changes to the port's drivers, applied to the copies in the tree
# the panel brightness (AOR) as /sys/class/backlight/s9p-panel, and the panel
# commands sent with the frame trigger held off; kept here, not in the port
patch -d "$SRC" -p1 --forward --no-backup-if-mismatch < "$ROOT/kernel/s9p-decon-backlight.patch"
grep -q s9p_bl_ops "$SRC/drivers/gpu/drm/s9p/s9p-decon.c" ||
	{ echo "s9p-decon.c has no backlight device after patching" >&2; exit 1; }
# PCIe (the BCM4361 Wi-Fi) survives system sleep: stop the link on suspend and
# replay PHY/host setup on resume, since SYS_SLEEP loses ELBI and iATU state
grep -q exynos9810_pcie_pm_ops "$SRC/drivers/pci/controller/dwc/pcie-exynos9810.c" ||
	patch -d "$SRC" -p1 --forward --no-backup-if-mismatch < "$ROOT/kernel/s9p-pcie-pm.patch"
grep -q exynos9810_pcie_pm_ops "$SRC/drivers/pci/controller/dwc/pcie-exynos9810.c" ||
	{ echo "pcie-exynos9810.c has no suspend/resume PM ops after patching" >&2; exit 1; }
# a link that fails to train after sleep is tried again, and config accesses
# while it is down are answered as an absent device instead of hanging the SoC
grep -q exynos9810_pcie_guard_cfg "$SRC/drivers/pci/controller/dwc/pcie-exynos9810.c" ||
	patch -d "$SRC" -p1 --forward --no-backup-if-mismatch < "$ROOT/kernel/s9p-pcie-resume-retry.patch"
grep -q exynos9810_pcie_guard_cfg "$SRC/drivers/pci/controller/dwc/pcie-exynos9810.c" ||
	{ echo "pcie-exynos9810.c has no resume retry after patching" >&2; exit 1; }
python3 "$ROOT/kernel/patch-decon-wake.py" "$SRC"
python3 "$ROOT/kernel/patch-decon-flip.py" "$SRC"
python3 "$ROOT/kernel/patch-decon-panel-lock.py" "$SRC"
python3 "$ROOT/kernel/patch-decon-panel-io.py" "$SRC"
python3 "$ROOT/kernel/patch-suspend-mpidr.py" "$SRC"
python3 "$ROOT/kernel/patch-ufs-suspend.py" "$SRC"
python3 "$ROOT/kernel/patch-touch-suspend.py" "$SRC"
python3 "$ROOT/kernel/patch-pinctrl-resume.py" "$SRC"

echo "=== initramfs ==="
mkdir -p "$B/initramfs-root"
if [ ! -x "$B/busybox-arm64" ]; then
	echo "fetching busybox-arm64 from Alpine minirootfs..."
	MINIROOT="$B/alpine-minirootfs-aarch64.tar.gz"
	curl -L --fail -o "$MINIROOT" \
		"https://dl-cdn.alpinelinux.org/alpine/v3.24/releases/aarch64/alpine-minirootfs-3.24.4-aarch64.tar.gz"
	tar -xzf "$MINIROOT" -C "$B/initramfs-root" ./bin/busybox ./lib/ld-musl-aarch64.so.1 ./lib/libc.musl-aarch64.so.1
	cp "$B/initramfs-root/bin/busybox" "$B/busybox-arm64"
	chmod +x "$B/busybox-arm64"
fi
if [ ! -f "$B/initramfs-root/lib/ld-musl-aarch64.so.1" ]; then
	MINIROOT="$B/alpine-minirootfs-aarch64.tar.gz"
	if [ ! -f "$MINIROOT" ]; then
		curl -L --fail -o "$MINIROOT" \
			"https://dl-cdn.alpinelinux.org/alpine/v3.24/releases/aarch64/alpine-minirootfs-3.24.4-aarch64.tar.gz"
	fi
	tar -xzf "$MINIROOT" -C "$B/initramfs-root" ./lib/ld-musl-aarch64.so.1 ./lib/libc.musl-aarch64.so.1
fi
LIST=$B/initramfs.list
cat > "$LIST" <<EOF
dir /bin 0755 0 0
dir /dev 0755 0 0
dir /proc 0755 0 0
dir /sys 0755 0 0
dir /run 0755 0 0
dir /tmp 1777 0 0
dir /etc 0755 0 0
dir /lib 0755 0 0
dir /newroot 0755 0 0
nod /dev/console 0600 0 0 c 5 1
nod /dev/null 0666 0 0 c 1 3
nod /dev/kmsg 0600 0 0 c 1 11
file /bin/busybox $B/busybox-arm64 0755 0 0
file /lib/ld-musl-aarch64.so.1 $B/initramfs-root/lib/ld-musl-aarch64.so.1 0755 0 0
file /lib/libc.musl-aarch64.so.1 $B/initramfs-root/lib/libc.musl-aarch64.so.1 0755 0 0
slink /bin/sh busybox 0777 0 0
file /init $ROOT/initramfs/stararch-init 0755 0 0
EOF

echo "=== config ==="
cd "$SRC"
[ -f out/.config ] || make -s O=out defconfig
cfg() { ./scripts/config --file out/.config "$@"; }
for sym in ARCH_ACTIONS ARCH_AIROHA ARCH_SUNXI ARCH_ALPINE ARCH_APPLE ARCH_BCM \
	ARCH_BCM2835 ARCH_BCMBCA ARCH_BRCMSTB ARCH_BERLIN ARCH_BLAIZE ARCH_EXYNOSAUTOV9 \
	ARCH_SPARX5 ARCH_K3 ARCH_LG1K ARCH_HISI ARCH_KEEMBAY ARCH_MEDIATEK ARCH_MESON \
	ARCH_MVEBU ARCH_MXC ARCH_LAYERSCAPE ARCH_MA35 ARCH_NPCM ARCH_NXP ARCH_QCOM \
	ARCH_REALTEK ARCH_RENESAS ARCH_ROCKCHIP ARCH_S32 ARCH_SEATTLE ARCH_INTEL_SOCFPGA \
	ARCH_STM32 ARCH_SYNQUACER ARCH_TEGRA ARCH_TESLA_FSD ARCH_SPRD ARCH_THUNDER \
	ARCH_THUNDER2 ARCH_UNIPHIER ARCH_VEXPRESS ARCH_VISCONTI ARCH_XGENE ARCH_ZYNQMP \
	ARCH_SOPHGO ARCH_STM32MP ARCH_MMP ARCH_WPCM450 ARCH_VT8500 \
	SOUND SND MEDIA_SUPPORT PCI PCIE_DW ACPI EFI NUMA XEN KVM VIRTUALIZATION \
	VIRTIO_MENU INFINIBAND RDMA_RXE MTD ATA MD NVME_CORE SCSI_LOWLEVEL \
	ETHERNET WLAN WWAN USB_NET_DRIVERS PHYLIB NET_VENDOR_SAMSUNG \
	INPUT_JOYSTICK INPUT_TABLET INPUT_MISC \
	IIO HWMON W1 FUSION FIREWIRE MACINTOSH_DRIVERS \
	BT CAN NFC WIRELESS RFKILL \
	BTRFS_FS XFS_FS F2FS_FS GFS2_FS OCFS2_FS JFS_FS NTFS3_FS EROFS_FS SQUASHFS \
	NFS_FS NFSD CIFS CEPH_FS 9P_FS CODA_FS AFS_FS ORANGEFS_FS \
	DRM_AMDGPU DRM_NOUVEAU DRM_I915 DRM_RADEON DRM_MSM DRM_ETNAVIV DRM_ROCKCHIP \
	DRM_MEDIATEK DRM_TEGRA DRM_VC4 DRM_SUN4I DRM_ARM DRM_KOMEDA DRM_HDLCD DRM_MALI_DISPLAY \
	DRM_PL111 DRM_RCAR_DU DRM_IMX DRM_MXSFB DRM_MESON DRM_TIDSS DRM_VIRTIO_GPU \
	DRM_LIMA DRM_V3D DRM_EXYNOS DRM_TVE200 DRM_LOGICVC DRM_SSD130X \
	DRM_PANEL_BRIDGE DRM_DISPLAY_DP_HELPER DRM_DP_AUX_CHARDEV \
	STAGING COMEDI GREYBUS FPGA MAILBOX_TEST TEE OPTEE \
	SERIAL_8250 I2C_MUX SPI_MEM MTD_SPI_NOR \
	COMPAT DEBUG_INFO_DWARF_TOOLCHAIN_DEFAULT FTRACE STACK_TRACER \
	LOCKDEP PROVE_LOCKING DEBUG_ATOMIC_SLEEP SCHED_DEBUG DEBUG_LIST \
	DEBUG_OBJECTS SLUB_DEBUG KASAN UBSAN \
	SECURITY_SELINUX SECURITY_APPARMOR SECURITY_SMACK SECURITY_TOMOYO \
	NET_SCHED NET_CLS_ACT IP_VS BRIDGE VLAN_8021Q \
	TYPEC WATCHDOG_NOWAYOUT \
	USB_G_SERIAL RANDOMIZE_BASE ARM64_VA_BITS_52 ARM64_PA_BITS_52 \
	PSTORE_PMSG PSTORE_COMPRESS STRICT_DEVMEM SCSI_UFS_CRYPTO MMC; do
	cfg --disable "$sym"
done
make -s O=out olddefconfig
for sym in BLK_DEV_INITRD DRM DRM_EXYNOS_BOOTFB DRM_FBDEV_EMULATION \
	FRAMEBUFFER_CONSOLE FRAMEBUFFER_CONSOLE_DETECT_PRIMARY SYSFB_SIMPLEFB \
	ARCH_EXYNOS PINCTRL_EXYNOS KEYBOARD_GPIO INPUT_EVDEV EXYNOS_PMU EXYNOS_PM_DOMAINS \
	SERIAL_SAMSUNG SERIAL_DEV_BUS SERIAL_DEV_CTRL_TTYPORT \
	DMA_CMA SCSI BLK_DEV_SD SCSI_UFSHCD SCSI_UFSHCD_PLATFORM SCSI_UFS_EXYNOS9810 \
	USB_GADGET USB_LIBCOMPOSITE USB_U_SERIAL USB_U_ETHER USB_F_ACM USB_F_NCM USB_F_ECM \
	USB_F_RNDIS USB_F_MASS_STORAGE USB_CONFIGFS USB_CONFIGFS_SERIAL USB_CONFIGFS_ACM \
	USB_CONFIGFS_NCM USB_CONFIGFS_ECM USB_CONFIGFS_RNDIS USB_CONFIGFS_MASS_STORAGE \
	USB_CONFIGFS_F_FS USB_DWC3 USB_DWC3_GADGET GENERIC_PHY PHY_EXYNOS5_USBDRD \
	I2C I2C_CHARDEV I2C_EXYNOS5 INPUT_TOUCHSCREEN TOUCHSCREEN_S6SY761 \
	MFD_MAX77705 MFD_SIMPLE_MFD_I2C CHARGER_MAX77705 BATTERY_MAX1720X BATTERY_MAX17042 \
	POWER_SUPPLY REGMAP_I2C REGMAP_IRQ EXT4_FS TMPFS DEVTMPFS DEVTMPFS_MOUNT \
	PSTORE PSTORE_RAM PSTORE_CONSOLE MAGIC_SYSRQ DEVMEM \
	POWER_RESET_SYSCON POWER_RESET_SYSCON_POWEROFF SYSCON_REBOOT_MODE \
	WATCHDOG WATCHDOG_SYSFS S3C2410_WATCHDOG ARM64_VA_BITS_48 ARM64_PA_BITS_48 \
	UCLAMP_TASK CMDLINE_FORCE \
	NETFILTER CGROUPS NAMESPACES FHANDLE AUTOFS_FS SECCOMP INOTIFY_USER SIGNALFD \
	SECURITY_LANDLOCK \
	TIMERFD EPOLL UNIX INET IPV6 PACKET TUN ZRAM FUSE_FS \
	HID_SUPPORT HID HID_GENERIC UHID WIREGUARD ZRAM_BACKEND_ZSTD \
	HZ_300 PREEMPT \
	THERMAL THERMAL_OF CPU_THERMAL DEVFREQ_THERMAL PM_DEVFREQ \
	DEVFREQ_GOV_SIMPLE_ONDEMAND THERMAL_GOV_STEP_WISE \
	THERMAL_GOV_USER_SPACE ENERGY_MODEL LEDS_CLASS LEDS_TRIGGERS \
	INPUT_FF_MEMLESS DMA_SHARED_BUFFER SYNC_FILE; do
	cfg --enable "$sym"
done
cfg --set-val HZ 300
# Bluetooth LE pairing looks these algorithms up by name at runtime; the
# Bluetooth stack itself is a module, so keep every algorithm built in. That
# also keeps crypto out of the module staging path (no alg-name autoloading).
for sym in CRYPTO_AES CRYPTO_CMAC CRYPTO_ECDH; do
	cfg --enable "$sym"
done
# MODVERSIONS is required so the main build emits vmlinux.symvers, which the
# derived module builds (sound/bt/mmc) seed from to resolve built-in exports.
cfg --enable MODVERSIONS
# Suspend stage tests are opt-in and do not enter sleep automatically.
if [ -n "$PMDEBUG" ]; then
	cfg --enable PM_DEBUG
	cfg --enable PM_ADVANCED_DEBUG
fi
# A CPU stuck with interrupts on or off panics with its backtrace (into
# ramoops) instead of hanging silently until the hardware watchdog.
if [ -n "$LOCKUP" ]; then
	cfg --enable SOFTLOCKUP_DETECTOR
	# BOOTPARAM_SOFTLOCKUP_PANIC is an int in Linux 7.1: the panic threshold
	# in multiples of 20 s. 1 = panic on the first soft lockup report.
	cfg --set-val BOOTPARAM_SOFTLOCKUP_PANIC 1
	cfg --enable HARDLOCKUP_DETECTOR
	cfg --enable HARDLOCKUP_DETECTOR_PREFER_BUDDY
	cfg --enable BOOTPARAM_HARDLOCKUP_PANIC
	cfg --enable DETECT_HUNG_TASK
	# BOOTPARAM_HUNG_TASK_PANIC is an int: panic when this many hung tasks
	# are found in one scan.
	cfg --set-val BOOTPARAM_HUNG_TASK_PANIC 1
fi
# Everything below this line is a block that hangs the bus when it is read
# while gated or unpowered, so each one is a switch, off by default.
if [ -n "$ACPM" ]; then
	cfg --enable S9P_ACPM
else
	cfg --disable S9P_ACPM
fi
if [ -n "$CPUFREQ" ]; then
	cfg --enable CPU_FREQ
	cfg --enable CPU_FREQ_STAT
	cfg --enable CPU_FREQ_GOV_SCHEDUTIL
	cfg --enable CPU_FREQ_DEFAULT_GOV_SCHEDUTIL
	cfg --enable ARM_S9P_CPUFREQ
else
	cfg --disable CPU_FREQ
	cfg --disable ARM_S9P_CPUFREQ
fi
if [ -n "$GPU" ]; then
	cfg --enable DRM_PANFROST
	cfg --enable IOMMU_SUPPORT
	cfg --enable IOMMU_IO_PGTABLE_LPAE
	cfg --enable ARM_MALI_LPAE
	cfg --enable DRM_GEM_SHMEM_HELPER
else
	cfg --disable DRM_PANFROST
fi
if [ -n "$DECON" ]; then
	cfg --enable DRM_S9P_DECON
	cfg --enable DRM_KMS_HELPER
	cfg --enable DRM_GEM_DMA_HELPER
	# the panel's own brightness (AOR), as a backlight device
	cfg --enable BACKLIGHT_CLASS_DEVICE
else
	cfg --disable DRM_S9P_DECON
fi
# Firmware is never embedded in the kernel: StarArch loads Wi-Fi, Bluetooth
# and ABOX DSP firmware read-only from the phone's stock VENDOR partition at
# boot (see firmware/README.md). WLAN=1 builds the PCIe root complex in and
# brcmfmac as a module, so it probes after the initramfs has mounted VENDOR
# and linked the phone's own firmware into /lib/firmware.
cfg --set-str EXTRA_FIRMWARE ""
if [ -n "$WLAN" ]; then
	cfg --enable PCI
	cfg --enable PCI_MSI
	cfg --enable PCIE_DW
	cfg --enable PCIE_DW_HOST
	cfg --enable PCIE_EXYNOS9810
	cfg --enable WLAN
	cfg --enable WIRELESS
	cfg --enable CFG80211
	cfg --module BRCMFMAC
	cfg --enable BRCMFMAC_PCIE
	cfg --disable BRCMFMAC_SDIO
	cfg --disable BRCMFMAC_USB
fi
# Sensors, NFC and display/camera-adjacent kernel support. The S9+ sensors
# sit behind the BCM4775 sensor hub, which has no mainline driver; the standard
# IIO drivers are still built in so they bind as soon as a hub driver exists.
# No proprietary sensor firmware is ever embedded.
if [ -n "$SENSORS" ]; then
	for sym in IIO IIO_BUFFER IIO_KFIFO_BUF IIO_TRIGGERED_BUFFER IIO_SYSFS_TRIGGER \
		IIO_CONFIGFS IIO_ST_LSM6DSX IIO_ST_LSM6DSX_I2C AK8975 IIO_ST_PRESS \
		IIO_ST_PRESS_I2C LPS22HB NFC NFC_NCI NFC_NXP_NCI \
		NFC_NXP_NCI_I2C NFC_DIGITAL; do
		cfg --enable "$sym"
	done
fi
# Hardware video decode: the new Exynos-MFC driver (VIDEO_EXYNOS_MFC) may or
# may not be in this kernel tree. Enable it only when it exists, and only if
# the board has a matching node. No firmware is ever embedded: a driver that
# uses request_firmware() can load mfc_fw.bin from VENDOR via /lib/firmware.
HAS_EXYNOS_MFC=0
if grep -rq 'config VIDEO_EXYNOS_MFC' "$SRC/drivers/media/platform/samsung" 2>/dev/null; then
	HAS_EXYNOS_MFC=1
	cfg --enable MEDIA_SUPPORT
	cfg --enable VIDEO_DEV
	cfg --enable V4L2_MEM2MEM_DEV
	cfg --enable VIDEO_EXYNOS_MFC
else
	echo "NOTE: VIDEO_EXYNOS_MFC is not in this kernel tree; hardware video decode is BLOCKED" >&2
fi
cfg --set-str INITRAMFS_SOURCE "$LIST"
cfg --set-val CMA_SIZE_MBYTES 128
cfg --set-str LOCALVERSION "-stararch"
# The watchdog is armed by uniLoader and again by the clock-gates node, then
# taken over by s3c2410_wdt (tmr_atboot). The kernel pets it until userspace
# opens /dev/watchdog, so a wedged kernel resets into the fallback target.
# oops=panic + panic=5: an oops or lockup reboot cleanly into the fallback
# target (recovery) with the backtrace kept in ramoops, instead of limping on
# in a broken state. hung_task_panic=1 catches a task stuck in D state.
CMDLINE="console=tty0 console=ramoops-1 loglevel=7 panic=5 oops=panic hung_task_panic=1 keep_bootcon maxcpus=8 cpufreq.default_governor=schedutil s9p_vendor_m3_defaults s3c2410_wdt.tmr_atboot=1 s3c2410_wdt.tmr_margin=60${EXTRA:+ $EXTRA}"
cfg --set-str CMDLINE "$CMDLINE"
make -s O=out olddefconfig
if [ -n "$WLAN" ]; then
	for sym in PCI PCI_MSI PCIE_DW PCIE_DW_HOST PCIE_EXYNOS9810 WLAN WIRELESS CFG80211 BRCMFMAC_PCIE; do
		grep -qx "CONFIG_${sym}=y" out/.config || {
			echo "ERROR: required Wi-Fi kernel option CONFIG_${sym} is not built-in" >&2
			exit 1
		}
	done
	grep -Fq 'status = "okay"; /* WLAN-STATUS */' "$SRC/$DTS" || {
		echo "ERROR: star2lte PCIe Wi-Fi node is not enabled in the generated DTS" >&2; exit 1;
	}
	[ "$(grep -c 'samsung,noirq-resume;' "$SRC/$DTS")" -ge 2 ] || {
		echo "ERROR: PCIe GPIO pinctrl providers are missing noirq-resume restore" >&2; exit 1;
	}
	grep -qx 'CONFIG_BRCMFMAC=m' out/.config || {
		echo "ERROR: CONFIG_BRCMFMAC must be =m so it probes after VENDOR is mounted" >&2; exit 1
	}
	grep -qx 'CONFIG_BRCMUTIL=m' out/.config || {
		echo "ERROR: CONFIG_BRCMUTIL must be =m with BRCMFMAC=m" >&2; exit 1
	}
	grep -Eq '^CONFIG_EXTRA_FIRMWARE=""$' out/.config || {
		echo "ERROR: firmware must not be embedded in the kernel image" >&2; exit 1
	}
	grep -E '^CONFIG_(PCI|PCI_MSI|PCIE_DW|PCIE_DW_HOST|PCIE_EXYNOS9810|WLAN|WIRELESS|CFG80211|BRCMUTIL|BRCMFMAC|BRCMFMAC_PCIE|EXTRA_FIRMWARE)=' out/.config
fi
if [ -n "$GPU" ]; then
	for sym in DRM_PANFROST PM_DEVFREQ DEVFREQ_GOV_SIMPLE_ONDEMAND DMA_SHARED_BUFFER SYNC_FILE; do
		grep -Eq "^CONFIG_${sym}=[ym]$" out/.config || {
			echo "ERROR: required GPU/display kernel option CONFIG_${sym} is not enabled" >&2
			exit 1
		}
	done
	grep -E '^CONFIG_DEVFREQ_GOV_(SIMPLE_ONDEMAND|PERFORMANCE)=' out/.config || true
fi
grep -qx 'CONFIG_HZ=300' out/.config || { echo "ERROR: CONFIG_HZ must be 300" >&2; exit 1; }
for sym in THERMAL CPU_THERMAL ENERGY_MODEL WATCHDOG S3C2410_WATCHDOG ZRAM ZRAM_BACKEND_ZSTD PSTORE PSTORE_RAM; do
	grep -Eq "^CONFIG_${sym}=[ym]$" out/.config || {
		echo "ERROR: required stability kernel option CONFIG_${sym} is not enabled" >&2
		exit 1
	}
done
if [ -n "$LOCKUP" ]; then
	# Soft lockup + hung task panic are required; the hard lockup detector
	# depends on arm64 perf/buddy support in the tree, so it is reported,
	# not fatal (the hardware watchdog still resets a hard hang).
	for sym in SOFTLOCKUP_DETECTOR DETECT_HUNG_TASK; do
		grep -qx "CONFIG_${sym}=y" out/.config || {
			echo "ERROR: required lockup-panic kernel option CONFIG_${sym} is not enabled" >&2
			exit 1
		}
	done
	for sym in BOOTPARAM_SOFTLOCKUP_PANIC BOOTPARAM_HUNG_TASK_PANIC; do
		grep -Eq "^CONFIG_${sym}=[1-9][0-9]*$" out/.config || {
			echo "ERROR: required lockup-panic kernel option CONFIG_${sym} must be a non-zero int" >&2
			exit 1
		}
	done
	if grep -qx 'CONFIG_HARDLOCKUP_DETECTOR=y' out/.config; then
		echo "lockup: hard lockup detector enabled"
	else
		echo "NOTE: hard lockup detector is not available in this tree; soft lockup panic + hardware watchdog remain" >&2
	fi
	grep -E '^CONFIG_(SOFTLOCKUP_DETECTOR|BOOTPARAM_SOFTLOCKUP_PANIC|DETECT_HUNG_TASK|BOOTPARAM_HUNG_TASK_PANIC|HARDLOCKUP_DETECTOR|BOOTPARAM_HARDLOCKUP_PANIC)=' out/.config || true
fi
if [ "$HAS_EXYNOS_MFC" = 1 ]; then
	grep -Eq '^CONFIG_VIDEO_EXYNOS_MFC=[ym]$' out/.config || {
		echo "WARNING: VIDEO_EXYNOS_MFC exists but is not enabled (missing dependency)" >&2
	}
fi
if [ -n "$SENSORS" ]; then
	for sym in IIO IIO_SYSFS_TRIGGER IIO_ST_LSM6DSX IIO_ST_LSM6DSX_I2C AK8975 \
		IIO_ST_PRESS IIO_ST_PRESS_I2C NFC NFC_NXP_NCI NFC_NXP_NCI_I2C \
		LEDS_CLASS THERMAL CPU_THERMAL; do
		grep -Eq "^CONFIG_${sym}=[ym]$" out/.config || {
			echo "ERROR: required sensor/NFC kernel option CONFIG_${sym} is not enabled" >&2
			exit 1
		}
	done
	grep -E '^CONFIG_(IIO|IIO_SYSFS_TRIGGER|IIO_ST_LSM6DSX|IIO_ST_LSM6DSX_I2C|AK8975|IIO_ST_PRESS|IIO_ST_PRESS_I2C|NFC|NFC_NXP_NCI|NFC_NXP_NCI_I2C|LEDS_CLASS|THERMAL|CPU_THERMAL)=' out/.config || true
fi
grep -E '^CONFIG_(PREEMPT|PREEMPT_DYNAMIC|HZ|HZ_300|PM_DEVFREQ|DEVFREQ_GOV_SIMPLE_ONDEMAND|DRM_PANFROST|VIDEO_EXYNOS_MFC|DMA_SHARED_BUFFER|SYNC_FILE)=' out/.config || true
grep -E '^CONFIG_(CMDLINE|SCSI_UFS_EXYNOS9810|USB_CONFIGFS_NCM|S3C2410_WATCHDOG|PSTORE_RAM|DRM_EXYNOS_BOOTFB|PHY_EXYNOS5_USBDRD|USB_DWC3_GADGET|USB_DWC3_MODE)' out/.config ||
	true
grep -E '^(# )?CONFIG_(S9P_ACPM|ARM_S9P_CPUFREQ|DRM_PANFROST|DRM_S9P_DECON|CPU_FREQ)[ =]' out/.config || true

echo "=== kernel ==="
# Build Image, dtbs, AND vmlinux so vmlinux.symvers is emitted (required
# for derived module builds to resolve built-in exports like jiffies,
# rfkill_*, mmc_*, snd_*, hci_*, etc.).
make -j"$(nproc)" O=out Image dtbs vmlinux > "$B/kernel-build.log" 2>&1 || {
	echo "ERROR: kernel/Image/DTB build failed; matching diagnostics:" >&2
	grep -nEi 'error:|fatal|syntax error|warning:|undefined reference|no such file|not found|\*\*\*' "$B/kernel-build.log" | tail -100 >&2 || true
	echo "---- last 160 lines of kernel-build.log ----" >&2
	tail -n 160 "$B/kernel-build.log" >&2
	exit 1
}
if [ -n "$WLAN" ]; then
	# brcmfmac is a module: it loads after the initramfs has mounted VENDOR
	# and linked the phone's own firmware into /lib/firmware.
	echo "=== kernel modules (brcmfmac) ==="
	make -j"$(nproc)" O=out modules >> "$B/kernel-build.log" 2>&1 || {
		echo "ERROR: kernel module build failed; matching diagnostics:" >&2
		grep -nEi 'error:|fatal|syntax error|warning:|undefined reference|no such file|not found|\*\*\*' "$B/kernel-build.log" | tail -100 >&2 || true
		echo "---- last 160 lines of kernel-build.log ----" >&2
		tail -n 160 "$B/kernel-build.log" >&2
		exit 1
	}
	WIFI_KO_DIR=$SRC/out/drivers/net/wireless/broadcom/brcm80211/brcmfmac
	[ -s "$WIFI_KO_DIR/brcmfmac.ko" ] || { echo "ERROR: brcmfmac.ko was not built" >&2; exit 1; }
	ls -l "$WIFI_KO_DIR"/brcmfmac*.ko
fi
IMAGE=$SRC/out/arch/arm64/boot/Image
DTB="${DTB:-$SRC/out/arch/arm64/boot/dts/exynos/$DTB_NAME}"
ls -l "$IMAGE" "$DTB"
if grep -q '=m$' out/.config; then
	echo "note: $(grep -c '=m$' out/.config) symbols are =m (brcmfmac is built by the modules step)"
fi

echo "=== uniLoader ==="
STAGE=$B/uniloader-stage
rm -rf "$STAGE"
cp -r "$PORT/bootloader/uniLoader" "$STAGE"
python3 "$ROOT/kernel/uniloader-failsafe.py" "$STAGE/board/samsung/board-starlte.c" "$INFORM3"
mkdir -p "$STAGE/blob"
cp "$IMAGE" "$STAGE/blob/Image"
cp "$DTB" "$STAGE/blob/dtb"
# The port's validated ramdisk blob: a 20-byte empty gzip (see its
# build_uniloader.sh for why this is not a cpio archive).
printf '' | gzip -n > "$STAGE/blob/ramdisk"
(
	cd "$STAGE"
	make ARCH=aarch64 CROSS_COMPILE=$CROSS_COMPILE star2lte_defconfig
	make ARCH=aarch64 CROSS_COMPILE=$CROSS_COMPILE -j"$(nproc)"
) > "$B/uniloader-build.log" 2>&1 || { tail -n 30 "$B/uniloader-build.log"; exit 1; }
ls -l "$STAGE/uniLoader"

echo "=== boot image ==="
PARTS=$B/parts
mkdir -p "$PARTS"

# A device-matching star2lte (SM-G965F) reference image is REQUIRED for header
# layout; never fall back to a starlte (S9) image or generate headers blindly.
# DTBH is always generated from the DTB we just built for this target.
HEADER_REF=""
if [ -f "$REF" ]; then
	HEADER_REF="$REF"
else
	echo "ERROR: star2lte reference image not found: $REF" >&2
	echo "Provide TWRP_IMG/REF_OVERRIDE: official TWRP 3.3.1-0 star2lte image." >&2
	exit 1
fi

python3 -I "$PORT/scripts/build/mkdtbh.py" -o "$PARTS/dt.img" -s 2048 "$DTB"
printf '' | gzip -n > "$PARTS/ramdisk.gz"

rm -f "$OUT.img"
if [ -n "$HEADER_REF" ]; then
	python3 -I "$PORT/scripts/build/mkboot.py" --ref "$HEADER_REF" --kernel "$STAGE/uniLoader" \
		--ramdisk "$PARTS/ramdisk.gz" --dt "$PARTS/dt.img" --cmdline "console=tty0" -o "$OUT.img"
else
	python3 -I "$PORT/scripts/build/mkboot.py" --kernel "$STAGE/uniLoader" \
		--ramdisk "$PARTS/ramdisk.gz" --dt "$PARTS/dt.img" --cmdline "console=tty0" \
		--base 0x10000000 --kernel_offset 0x00008000 --ramdisk_offset 0x01000000 \
		--second_offset 0x00F00000 --tags_offset 0x00000100 --pagesize 2048 \
		-o "$OUT.img"
fi
cp "$SRC/out/.config" "$OUT.config"
cp "$SRC/$DTS" "$OUT.dts"
echo "$CMDLINE" > "$OUT.cmdline"
(cd "$ROOT/out" && sha256sum "$NAME.img" > "$NAME.img.sha256" && cat "$NAME.img.sha256")
echo "BUILD_OK $OUT.img fallback=$FALLBACK"
