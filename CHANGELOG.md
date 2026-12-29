# Changelog

## Unreleased (firmware policy, 2026-12-29)
- No proprietary firmware in the repository or its git history
- Stock VENDOR partition is kept and mounted read-only at /vendor at boot
- Wi-Fi (BCM4361), Bluetooth (BCM4361B2) and ABOX DSP (calliope) firmware load from /vendor/firmware at runtime via /lib/firmware links
- brcmfmac is now a module, loaded after the VENDOR firmware links exist
- Installer aborts with a clear error if VENDOR is missing; still writes only BOOT and USERDATA
- regulatory.db comes from the Arch Linux ARM wireless-regdb package (ISC), not vendored

## Unreleased (PR #2, not yet tested on hardware)
- USB cable networking (172.16.42.1)
- Temperature-guarded faster charging over 5 V
- HID/UHID, WireGuard, zstd for zram
- Default wallpaper, login message, hardware summary in `stararch-doctor`
- Fixed: overlay files no longer keep the build runner's ownership

## 2026-12
- Arch Linux ARM with Phosh boots on the Galaxy S9+; Wi-Fi works
- TWRP installer, persistent journal, zram
