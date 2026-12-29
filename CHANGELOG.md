# Changelog

## Unreleased (hardware enablement, 2026-12-29)
- Kernel: add `--sensors` flag enabling IIO, IIO_SYSFS_TRIGGER, LSM6DSX (accel+gyro), AK8975 (compass), IIO_ST_PRESS (pressure), NXP NCI NFC, LED class and thermal/cpufreq cooling options
- Rootfs: install iio-sensor-proxy, gpsd/geoclue, neard, libcamera tools, gnome-camera and stress-ng when Arch Linux ARM has them
- Add stararch-sensors.service, udev rules for IIO/LED/NFC/camera, and scripts/test-sensors.sh
- Add stararch-thermal guard (warn 85C, poweroff 95C) with /etc/stararch/thermal.conf
- Add stararch-battery-guard (80% charge limit, low warning 15%, poweroff 5%) with /etc/stararch/battery.conf
- Add zram/oomd/fstrim enablement and scripts/test-stability.sh
- Add scripts/test-camera.sh; camera and flash documented as BLOCKED_BY_BLOB / no mainline driver
- stararch-doctor: add --sensors, --gps, --audio and full hardware summary
- Document that S9+ sensors and GNSS sit behind the BCM4775 sensor hub (no mainline driver); no blobs added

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
