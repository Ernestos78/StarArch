# Firmware blobs for star2lte

These files are **device firmware**, not GPL kernel source. They are read at
build time and either embedded into the kernel image (Wi-Fi) or installed into
the root filesystem (ABOX DSP + Bluetooth). Provenance and checksums are
recorded; StarArch does not claim relicensing.

## Provenance

### Wi-Fi (BCM4361, embedded into the kernel Image)

- `bcmdhd_sta.bin_b2`, `nvram.txt_r02a_b2`, `bcmdhd_clm.blob`
- **Source:** Samsung SM-G965F (Galaxy S9+ star2lte) stock/vendor firmware for
  the Broadcom BCM4361 (`brcmfmac4361-pcie.{bin,txt,clm_blob}` renaming done at
  kernel build time), copied from the local ztOS star2lte `firmware/` directory,
  which records them as *"BCM4361 firmware, NVRAM, CLM blob, Bluetooth patchram
  - Samsung SM-G965F stock firmware; Broadcom, redistributed as shipped on the
  device; not GPL"*.
- Wi-Fi **NVRAM note:** the ztOS tree itself notes `nvram.txt_r02a_b2` is the
  S9 calibration, not necessarily the S9+ calibration; on real hardware verify
  regulatory + RF calibration. Only include if your redistribution terms allow.
- The user opted to include these blobs in this private build repo. Per
  `STARARCH.yaml` `firmware.policy`, only files with reviewed redistribution
  rights belong in a *public* artifact; keep this repo private or strip
  `WLAN=1` + `firmware/` if that has not been reviewed.
- Checksums: `SHA256SUMS.txt`.

### Audio DSP (ABOX / calliope, installed in the rootfs)

- `calliope_sram.bin`, `calliope_iva.bin`, `calliope_dram.bin`
- **Source:** the local ztOS star2lte `firmware/` directory (Samsung Exynos 9810
  ABOX DSP firmware). They are loaded by `snd-zrn-abox.ko` with
  `request_firmware()` into `/lib/firmware`.
- The ztOS tree flags these as the **S9/base** files. If the S9+ stock
  `VENDOR.img` is available, extract its `calliope_*.bin` into
  `firmware/star2lte/`; `scripts/build-rootfs.sh` prefers those and falls back
  to the base files here. Sound may work with the base files, but this must be
  verified on hardware.

### Bluetooth patchram (BCM4361, installed in the rootfs)

- `bcm4361B2_semco.hcd`
- **Source:** `third_party/s9plus/firmware/bcm4361B2_semco.hcd` from the local
  ztOS star2lte tree. Installed as
  `/usr/lib/firmware/brcm/BCM4361B2.hcd` and as the device-tree fallback names
  `BCM.samsung,star2lte.hcd` / `BCM.samsung,starlte.hcd`.

`regulatory.db` + `.p7s` come from vendored `third_party/s9plus/firmware/`
(wireless-regdb, ISC).

## Wi-Fi rename at kernel build time

```
bcmdhd_sta.bin_b2   -> brcm/brcmfmac4361-pcie.bin
nvram.txt_r02a_b2   -> brcm/brcmfmac4361-pcie.txt
bcmdhd_clm.blob     -> brcm/brcmfmac4361-pcie.clm_blob
```
