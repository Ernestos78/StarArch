#!/usr/bin/env bash
# StarArch firmware checker (read-only, no downloads, no copies).
#
# StarArch ships NO proprietary firmware blobs. The Wi-Fi, Bluetooth and ABOX
# DSP firmware stays on your phone's own stock VENDOR partition. At boot the
# initramfs mounts VENDOR read-only at /vendor and links the files into
# /lib/firmware. This script only checks and prints where each file should be.
# It never downloads a blob and never copies one into the repository.
set -eu

cat <<'TXT'
Do you have stock VENDOR on your phone? Run: ls /vendor/firmware

StarArch does NOT distribute Samsung / Broadcom firmware. If you do not have
the stock VENDOR partition on the phone, Wi-Fi, Bluetooth and DSP audio will
not work. The installer never writes VENDOR, MODEM, EFS or PERSIST.

Expected files on the stock VENDOR partition (/vendor/firmware/ or, on some
builds, /vendor/etc/wifi/):

  Wi-Fi (BCM4361):
    bcmdhd_sta.bin_b2        -> /lib/firmware/brcm/brcmfmac4361-pcie.bin
    nvram.txt_r02a_b2        -> /lib/firmware/brcm/brcmfmac4361-pcie.txt
      (or nvram.txt_r02b_b2 / nvram.txt_murata_r041_b2, depending on the module)
    bcmdhd_clm.blob          -> /lib/firmware/brcm/brcmfmac4361-pcie.clm_blob

  Bluetooth (BCM4361B2):
    bcm4361B2_semco.hcd      -> /lib/firmware/brcm/BCM4361B2.hcd
                                /lib/firmware/brcm/BCM.samsung,star2lte.hcd
                                /lib/firmware/brcm/BCM.hcd

  Audio DSP (ABOX calliope):
    calliope_sram.bin        -> /lib/firmware/calliope_sram.bin
    calliope_iva.bin         -> /lib/firmware/calliope_iva.bin
    calliope_dram.bin        -> /lib/firmware/calliope_dram.bin

  Regulatory database (NOT on VENDOR):
    regulatory.db comes from the Arch Linux ARM package wireless-regdb (ISC).
    Use your distro's regulatory.db; StarArch does not vendor it.

StarArch creates these links automatically at boot. Do NOT copy these files
into the StarArch repository: they are proprietary and the build/CI rejects
them. No blob is downloaded or copied by this script.
TXT

if [ -d /vendor/firmware ] || [ -d /vendor/etc/wifi ]; then
	echo
	echo "Checking /vendor/firmware and /vendor/etc/wifi on this device (read-only):"
	check_any() {
		label=$1; shift
		for p in "$@"; do
			if [ -s "$p" ]; then
				echo "  OK      $label ($p)"
				return 0
			fi
		done
		echo "  MISSING $label"
		return 1
	}
	check_any "bcmdhd_sta.bin_b2" /vendor/firmware/bcmdhd_sta.bin_b2 \
		/vendor/etc/wifi/bcmdhd_sta.bin_b2 \
		/vendor/firmware/brcm/brcmfmac4361-pcie.bin || true
	check_any "NVRAM" /vendor/firmware/nvram.txt_r02a_b2 /vendor/firmware/nvram.txt_r02b_b2 \
		/vendor/firmware/nvram.txt_murata_r041_b2 \
		/vendor/etc/wifi/nvram.txt_r02a_b2 /vendor/etc/wifi/nvram.txt_r02b_b2 \
		/vendor/etc/wifi/nvram.txt_murata_r041_b2 /vendor/etc/wifi/nvram.txt \
		/vendor/firmware/brcmfmac4361-pcie.txt || true
	check_any "bcmdhd_clm.blob" /vendor/firmware/bcmdhd_clm.blob \
		/vendor/etc/wifi/bcmdhd_clm.blob \
		/vendor/firmware/brcm/brcmfmac4361-pcie.clm_blob || true
	check_any "bcm4361B2_semco.hcd" /vendor/firmware/bcm4361B2_semco.hcd \
		/vendor/firmware/bcm4361B2_murata.hcd || true
	check_any "calliope_sram.bin" /vendor/firmware/calliope_sram.bin || true
	check_any "calliope_iva.bin" /vendor/firmware/calliope_iva.bin || true
	check_any "calliope_dram.bin" /vendor/firmware/calliope_dram.bin || true
else
	echo
	echo "/vendor/firmware is not present on this machine."
	echo "Run this check on the phone (after boot) or look with TWRP/file manager."
fi
