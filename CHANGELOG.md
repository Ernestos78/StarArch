# Changelog

## Unreleased (CPU/GPU performance, 2027-01-01)
- New `stararch-power` tool: `status` (CPU/GPU clocks, governors, boost, temperature), `boost on|off` (root; switches the CPU driver between validated maxima 2327/1499 MHz and stock maxima 2704/1794 MHz) and `apply` (boot). Settings live in `/etc/default/stararch-power` (`STARARCH_CPU_BOOST=0` default, `STARARCH_GPU_POLL_MS=20`); `stararch-power.service` applies them at boot
- CPU boost stays opt-in: the stock 2704/1794 MHz steps are not fully validated on this phone, so default limits stay at 2327/1499 MHz. The kernel busy-core rule (2704 only with 1 busy core, 2327 with 2, 1794 with more) and thermal steps remain active in both modes
- GPU: `stararch-gpu` also sets the devfreq `polling_interval` to 20 ms (configurable 10..100 ms), so simple_ondemand ramps from 260 to 572 MHz faster; never writes frequencies or voltages. `stararch-health` restores the interval if changed
- Thermal guard: the 75C soft cap is now 90% of stock max instead of 80% (keeps 2327 MHz on the big cluster instead of dropping to 1794 MHz); at 85C a strong cap to 80% is applied with a warning; full speed returns below 70C. Kernel thermal steps and the optional user CPU cap are still respected

## Unreleased (Phosh UI, 2027-01-01)
- Display scale: new `/etc/phosh/phoc.ini` sets `[output:DSI-1] scale = 3`, so the 1440x2960 panel gives a 480x987 logical screen with normal phone-sized text and touch targets (phosh-session uses this file instead of `/usr/share/phosh/phoc.ini`)
- `stararch-phosh-ctl scale [1..4]` shows or sets the display scale (root for set) and `status` shows the configured scale, the live compositor scale/mode/transform, colour scheme and gtk-theme
- Theme (GTK 3): real Phosh selector names (`phosh-top-panel-bg`, `.phosh-lockshield`, `.phosh-settings-menu`, `.phosh-notification-frame .notification-container`, `phosh-media-player`, `.phosh-status-page`, `.phosh-settings-list-box`, `.phosh-topbar-button`, `#phosh-lockscreen-clock`, `.phosh-lockscreen-status-icons`, ...); defines `@phosh_splash_*` colours too; subtle card outline on pure black; stronger text shadow on overview labels and lockscreen text; taller slider trough and rounder buttons
- Defaults (dconf): `gtk-theme='Adwaita-dark'` so GTK 3 apps are dark too (`stararch-phosh-ctl dark|light` switches both keys), `icon-theme='Adwaita'`, Cantarell 11 UI/document font and DejaVu Sans Mono 10 monospace font, `app-filter-mode=[]` (the documented way to show all apps; replaces the non-standard `['off']`), `enable-suspend=false`, `shell-layout='device'`, `stararch-rotate.desktop` in favourites, media automount on, both Phosh/GNOME notification-on-lockscreen key spellings, Squeekboard scale 1.0, screensaver `picture-options='zoom'`
- Lock screen wallpaper: bottom shade gradient behind the unlock keypad for readability
- `stararch-doctor --full` shows the Phosh display scale, colour scheme and gtk-theme
- Build checks: `/etc/phosh/phoc.ini` with `scale = 3`, `gtk-theme='Adwaita-dark'` and `app-filter-mode=[]` are verified in the rootfs image and package
- `scripts/build-kernel.sh`: `REF_OVERRIDE` is defined safely for `set -u` (this fixes the failed CI run on `2adb714`)

## Unreleased (build script and check fixes, 2027-01-01)
- `scripts/build-kernel.sh`: the environment variable `REF_OVERRIDE` was reset to empty while parsing options, so only `--ref` worked; it is now honoured. Header comments are corrected (`scripts/build-kernel.sh`, `--device star2lte|starlte`, `stararch.rescue=1`)
- CI packaging checks: `bash -n` now checks each build script in a loop (`bash -n` with several files only parses the first one); the battery-guard smoke check no longer greps for stale output text and simply requires exit code 0

## Unreleased (polish, 2027-01-01)
- GTK 3 defaults: `gtk-xft-rgba=grayscale` is not a valid value (GTK accepts rgb/bgr/vrgb/none), so the setting was ignored; grayscale antialiasing is now set with `gtk-xft-rgba=none` plus `gtk-xft-antialias=1`
- `stararch-health` now re-applies the optional CPU cap from `/etc/default/stararch-power` every 30 s if something raised `scaling_max_freq` above it (the one-shot boot service could not catch later changes). It only lowers limits, never raises them
- Packaging README: SSH text no longer says "key-only"; it matches the real sshd config (password 1234 or injected key, no root SSH)
- ROADMAP: mark the default wallpaper and `stararch-doctor` summary as done

## Unreleased (general bug fixes, 2027-01-01)
- Firmware: the initramfs firmware symlinks pointed at `/newroot/vendor/...`, which no longer exists after `switch_root`, so they were dead until the systemd service repaired them. Link targets are now rewritten to their post-`switch_root` path
- Firmware: Wi-Fi firmware is also looked up in `/vendor/etc/wifi` (Samsung VENDOR layout on some builds) in the initramfs, `stararch-firmware`, `extract-firmware.sh` and the docs
- Battery guard: it read `online` from the battery node (which normally has no such file), so it could warn or power off at 5% while the phone was charging. It now treats the battery as charging when its status is Charging/Full or any supply is online; it also re-applies the 80% charge limit every loop and resets the low-battery warning after a charge
- Rotation: `stararch-rotate toggle` asks the compositor (`wlr-randr`) instead of trusting a possibly stale state file
- Bluetooth: `zrn-bluetooth` waits longer for the UART and exits quietly (no failed unit, no tight restart loop) when the UART is absent; the unit has a start limit and 10 s restart delay
- Charging: the 43 C CPU cap only lowers `scaling_max_freq` (never raises a lower thermal or user cap) and restores only the value it set
- USB gadget: no UDC or a failed UDC bind is logged and the unit exits cleanly instead of showing a failed service on every boot
- `stararch-phosh-ctl safe-mode on|off` now needs root (the marker lives in root-owned `/run/stararch`) and reports a write error instead of claiming success; `stararch-doctor --full` also lists `/vendor/etc/wifi`

## Unreleased (StarArch Phosh round 2, 2027-01-01)
- UI: Phosh theme now overrides Phosh's own `@phosh_*` colour variables (`phosh_fg_color`, `phosh_bg_color`, `phosh_button_bg_color`, `phosh_notification_bg_color`, `phosh_action_bg_color`, `phosh_activity_bg_color`, borders, emergency button), so top panel, quick settings, notification cards, status pages and lockscreen change together; real selectors (`phosh-top-panel-bg`, `phosh-lockscreen-bg`, `.phosh-topbar-button`, `#phosh-lockscreen-clock`, `#phosh-lockscreen-date`)
- UI: new dark lock screen wallpaper `stararch-lockscreen.svg`; dconf sets it for the lock screen
- UI: dconf defaults: battery percentage in the top bar, lock enabled with no delay, on-screen keyboard enabled, idle dimming, Phosh favourites (Files, Console, browser, Settings, Mobile Settings), app filter off (all installed apps in the grid)
- UI: `GSK_RENDERER=gl` for GTK4 apps (OpenGL ES on Panfrost, no Vulkan probe); session wrapper sets it and exports a usable PATH/XDG_RUNTIME_DIR
- Stability: `stararch-thermal` respects the optional `/etc/default/stararch-power` CPU cap when it removes its 80% hot throttle
- Stability: `vm.min_free_kbytes=32768`; first-boot growfs unit gets `TimeoutStartSec=600`; fallback Weston runs with `weston --no-config` (no version-specific shell flag)
- Diagnostics: `stararch-doctor --full` shows boot time and previous-boot error-priority journal lines; `test-stability.sh` checks the systemd watchdog, persistent journald and time sync
- Build checks: lock screen wallpaper, Phosh favourites, battery percentage, `GSK_RENDERER=gl`, growfs timeout and `min_free_kbytes` are verified in the rootfs image and package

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
