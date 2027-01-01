# Changelog

## Unreleased (StarArch Phosh and stability, 2027-01-01)
- UI: StarArch Phosh theme (GTK3 shell: black AMOLED panels, Arch blue accent, finger-sized quick settings; GTK4 accent for libadwaita apps), GTK3 grayscale font settings for the Pentile panel
- UI: dconf defaults: dark scheme, 24-hour clock with date, lock-screen notifications, privacy defaults, GNOME power plugin told not to suspend (suspend stays disabled)
- UI: greetd now starts `/usr/local/bin/stararch-phosh-session`: waits for `/dev/dri/card0`, restores manual rotation, retries quick Phosh crashes with backoff, falls back to the Weston diagnostic desktop after 3 quick crashes or boot-guard safe mode, logs exits to `/var/lib/stararch/session.log`
- UI: add `stararch-phosh-ctl` (status, dark/light, theme-reset, restart, safe-mode on/off)
- Stability: add `stararch-health.service` (restores GPU `simple_ondemand`, CPU `schedutil`, zram swap, restarts failed core units, rate limited; never raises limits)
- Stability: boot guard in the initramfs (3 boots without reaching userspace -> safe mode fallback desktop); `stararch-boot-ok.service` clears the counter
- Stability: greetd restarts always; NetworkManager/Bluetooth/PipeWire/PipeWire-Pulse/WirePlumber restart on failure; thermal and battery guards start before greetd
- Kernel: `oops=panic`, `hung_task_panic=1`, CI builds with `--lockup` (soft/hard lockup panic with backtrace into ramoops); verify PSTORE and lockup configs
- Tuning: bounded dirty writeback, `watermark_scale_factor=125`, larger inotify limits, UFS `mq-deadline` shallow queue udev rule, 20 s device timeout, journald 32 MB runtime cap + weekly rotation, enable `systemd-pstore` and `systemd-timesyncd`
- Tests/docs: `stararch-doctor --full` and `test-stability.sh` check the new guards, Phosh session/theme and safe mode; README StarArch Phosh section; STARARCH.yaml updated

## Unreleased (stability and daily use, 2026-12-29)
- Kernel: fix sensor Kconfig names (`IIO_ST_LSM6DSX*`); enable `PM_DEVFREQ`, `DEVFREQ_GOV_SIMPLE_ONDEMAND`, `HZ_300`, `PREEMPT`, `DMA_SHARED_BUFFER`, `SYNC_FILE`; disable lockdep/KASAN/UBSAN/SLUB debug; set default governor `schedutil` on cmdline
- Kernel: detect `VIDEO_EXYNOS_MFC` in the tree and enable V4L2 M2M only if present; no MFC board node exists, so hardware decode is documented as BLOCKED
- GPU: Panfrost stays built-in; `stararch-gpu.service` sets simple_ondemand, never overclocks; Vulkan/PanVK disabled (`VK_DRIVER_FILES=/nonexistent`), Vulkan package removed
- Display: 2x scaling and 2 minute idle delay in dconf; manual rotation script `stararch-rotate` plus launcher (`wlr-randr`)
- Thermal: 75C soft CPU cap (80% of stock max), 85C warning, 95C poweroff; `/etc/stararch/thermal.conf` updated
- System: journald 100M, coredump limits, systemd watchdog 60s, oomd limits, protect Phosh/Phoc from OOM kill, swappiness 180, NetworkManager power-save off and no connectivity check
- Video: install mpv, ffmpeg, v4l-utils, GStreamer, glmark2, wlr-randr when available; add `/etc/mpv/mpv.conf`; add `scripts/test-video.sh`
- Firefox policy forces software video decode; Chromium Wayland/GLES flags added
- `stararch-doctor --full`: CPU temp, GPU, video, RAM/zram, battery, Wi-Fi/BT, failed units, dmesg errors
- `scripts/test-stability.sh --full`: 60s stress-ng with peak temperature, glmark2-es2, video test, post-test kernel errors
- README: GPU/display/Phosh, video, rotation, thermal/battery/suspend and stability sections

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

## Unreleased (usability, not yet tested on hardware)
- USB cable networking (172.16.42.1)
- Temperature-guarded faster charging over 5 V
- HID/UHID, WireGuard, zstd for zram
- Default wallpaper, login message, hardware summary in `stararch-doctor`
- Fixed: overlay files no longer keep the build runner's ownership

## 2026-12
- Arch Linux ARM with Phosh boots on the Galaxy S9+; Wi-Fi works
- TWRP installer, persistent journal, zram
