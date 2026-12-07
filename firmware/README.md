# Firmware blobs for star2lte BCM4361 Wi-Fi

These three files are **device firmware**, not GPL kernel source. They are read
at *build time* and embedded into the kernel image; they are not shipped as OS
packages and are not licensed under GPL. Provenance and checksums are recorded;
StarArch does not claim relicensing.

## Provenance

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

Build renames at kernel build time:
```
bcmdhd_sta.bin_b2   -> brcmfmac4361-pcie.bin
nvram.txt_r02a_b2   -> brcmfmac4361-pcie.txt
bcmdhd_clm.blob     -> brcmfmac4361-pcie.clm_blob
```
`regulatory.db` + `.p7s` come from vendored `third_party/s9plus/firmware/`
(wireless-regdb, ISC).
