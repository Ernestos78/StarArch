<p align="center"><img src="assets/logo.svg" width="128" alt="StarArch logo"></p>
<h1 align="center">StarArch</h1>
<p align="center"><b>Real Arch Linux ARM on the Samsung Galaxy S9+.</b><br>
Mainline Linux kernel, StarArch Phosh mobile interface, no Android userspace.</p>
<p align="center"><code>SM-G965F</code> · <code>star2lte</code> · <code>Exynos 9810</code> · experimental</p>
<p align="center"><a href="../../actions/workflows/stararch-build.yml"><img src="../../actions/workflows/stararch-build.yml/badge.svg?branch=main" alt="build status"></a> <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--2.0-blue" alt="GPL-2.0"></a></p>

## <img src="assets/icons/open-source.svg" width="28" align="center" alt=""> Purpose

The Galaxy S9+ is still capable hardware, but its official software support has ended. StarArch wants to give it a second life as a small, open Linux computer:

- **A normal Linux system.** systemd, pacman and a mainline-based kernel instead of Android. No Halium, proot, Termux or chroot.
- **Less e-waste.** Keep a working phone useful as a Linux handheld, a pocket server or a development board.
- **Learning in the open.** Document how a mainline kernel is brought up on the Exynos 9810, so others can reuse the work.
- **Reproducible builds.** The whole system is built by GitHub Actions from this repository.

It is **not** a daily-driver phone: cellular (calls, SMS, mobile data) and cameras are deliberately out of scope.

## <img src="assets/icons/phone.svg" width="28" align="center" alt=""> Status

Tested on a single phone. "Builds in CI" does not mean "works on hardware".

| Feature | State |
|---|---|
| Boot into Arch Linux ARM | works |
| Phosh interface | works |
| StarArch Phosh (StarArch theme at scale 3, guarded session, fallback desktop, `stararch-phosh-ctl`) | experimental, unverified (built on Phosh/Phoc) |
| Wi-Fi | worked on an earlier build; the new firmware loading from `VENDOR` is not yet tested on hardware |
| GNSS / GPS | BLOCKED_BY_NO_MAINLINE_DRIVER: BCM4775 sensor hub, no mainline SPI driver |
| Accelerometer, gyroscope, compass, light, proximity, pressure | BLOCKED_BY_NO_MAINLINE_DRIVER: BCM4775 sensor hub, no mainline driver; IIO + drivers + iio-sensor-proxy are installed and ready |
| NFC | unverified: NXP NCI driver enabled, no star2lte board node |
| Fingerprint | BLOCKED_BY_BLOB: vendor HAL / TrustZone, no native driver |
| Camera (main and selfie) | BLOCKED_BY_BLOB + BLOCKED_BY_NO_MAINLINE_DRIVER: no Exynos9810 FIMC-IS/CSIS mainline driver, proprietary ISP/sensor firmware |
| Flash / torch | UNVERIFIED: needs LED class device; no mainline MAX77705 LED/flash driver |
| CPU frequency (schedutil, EAS), `stararch-power` boost switch, thermal guard, battery guard, zram | experimental, unverified; boost off by default (safe limits 2327/1499 MHz) |
| GPU (Panfrost, Mali-G72), devfreq simple_ondemand with 20 ms polling | experimental, unverified; no overclock, stock max 572 MHz |
| Video playback | software H.264/H.265/VP9 through ffmpeg/mpv; hardware decode BLOCKED (no MFC driver/node) |
| Video hardware decode (Exynos9810 MFC) | BLOCKED_BY_NO_MAINLINE_DRIVER: no MFC board node/driver; no blob added |
| Display scale 3x in Phoc (`/etc/phosh/phoc.ini`, adjustable), manual rotation | experimental, unverified (`stararch-phosh-ctl scale`, `stararch-rotate`) |
| Phosh 60 fps / vsync | unverified; Vulkan/PanVK disabled to avoid crashes |
| Bluetooth, audio, microSD | in progress, unverified |
| Vibrator / haptics, notification LED | UNVERIFIED: needs board LED/haptic node |
| Buttons (Power, Volume, Bixby = KEY_CAMERA) | works (basic input) |
| Suspend to RAM / deep idle | known risk, unverified; sleep targets stay masked, no s2idle claim |
| System stability (journald 100M, coredump limit, oomd, fstrim, watchdog, health guard, boot guard, panic on oops/lockup) | configured, needs real S9+ test |
| GNOME Settings and Software | planned |
| Cellular modem | out of scope |

## <img src="assets/icons/open-source.svg" width="28" align="center" alt=""> Changes in this build

- **Phosh UI:** Phoc runs at scale 3 through `/etc/phosh/phoc.ini`
  (`sudo stararch-phosh-ctl scale 1..4` changes it). The theme uses the real
  Phosh widget names and covers the top panel, quick settings, notification
  cards, status pages, lockscreen clock/date/icons and app grid. GTK 3 apps
  use `Adwaita-dark`; GTK 4 apps keep the Arch blue accent. The lock screen
  wallpaper has a bottom shade behind the keypad.
- **Phosh default settings:** every installed app shows in the app grid
  (`app-filter-mode=[]`), Rotate screen is in the favourites, media automount
  is on, Squeekboard height is standard, suspend stays off and notifications
  show on the lock screen. `stararch-phosh-ctl status` shows scale, colour
  theme, compositor mode, temperature and battery.
- **CPU and GPU performance:** GPU devfreq polls every 20 ms, so it reaches
  the stock 572 MHz faster. The thermal guard caps to 90% of stock max at
  75C (2327 MHz stays available) and to 80% at 85C. `sudo stararch-power
  boost on` releases the stock CPU maxima (2704/1794 MHz); it is off by
  default because those steps are not fully validated on this phone.
- **Firmware (Wi-Fi):** the initramfs rewrites the firmware links to the real
  `/vendor/...` paths after `switch_root`, so Wi-Fi firmware from `VENDOR`
  loads. `/vendor/etc/wifi` is also searched, and `stararch-doctor` lists it.
- **Stability fixes:** battery guard finds charging from status and online
  state, re-applies the 80% limit and clears its warning; `stararch-rotate`
  asks `wlr-randr` before it switches; the Bluetooth service waits longer
  and restarts less often; the charge CPU cap only lowers limits; the USB
  gadget exits cleanly when no UDC exists; `stararch-health` re-applies the
  optional CPU cap on every pass; the kernel build keeps `REF_OVERRIDE` safe
  with `set -u`.

## <img src="assets/icons/kernel.svg" width="28" align="center" alt=""> How it works

```
Samsung bootloader -> uniLoader -> Linux 7.1 (mainline + star2lte support)
                   -> initramfs -> Arch Linux ARM (USERDATA) -> Phosh
```

| Part | What it is |
|---|---|
| Kernel | upstream Linux v7.1 plus vendored star2lte drivers and device tree |
| Boot shim | [uniLoader](https://github.com/ivoszbg/uniLoader) |
| Root filesystem | Arch Linux ARM (aarch64), systemd, NetworkManager, OpenSSH |
| Interface | StarArch Phosh: Phosh, Phoc, squeekboard, StarArch theme and guarded session |
| Installer | TWRP flashable zip, writes only BOOT and USERDATA; aborts if VENDOR is missing |
| Firmware | No blobs shipped. Loaded read-only from the phone's stock VENDOR partition at `/vendor` at boot (Wi-Fi from `/vendor/firmware` or `/vendor/etc/wifi`, Bluetooth and ABOX DSP from `/vendor/firmware`). Without VENDOR, Wi-Fi/BT audio do not work |

## <img src="assets/icons/download.svg" width="28" align="center" alt=""> Install

> **Warning**
> Installing **erases all data on the phone** (USERDATA) and replaces BOOT. Back up BOOT, USERDATA and EFS first. Only for **SM-G965F**, not the Snapdragon S9+ or the S9. You flash at your own risk.

1. Unlock the bootloader (this trips Knox permanently) and install TWRP.
2. Download the `stararch-twrp-installer` artifact from a successful [build](../../actions/workflows/stararch-build.yml).
3. Unzip the download and copy `StarArch-star2lte-TWRP.zip` to a microSD card or USB OTG drive (internal storage gets erased).
4. In TWRP choose **Install**, select the zip, then reboot.

The installer checks the device model and verifies what it writes. It never
writes `VENDOR`, `MODEM`, `EFS` or `PERSIST`. StarArch needs the stock `VENDOR`
partition: it is mounted read-only at `/vendor` and the Wi-Fi, Bluetooth and
audio DSP firmware load from it at runtime. **No firmware blobs are shipped in
this repository.** If `VENDOR` is missing, the installer stops with an error.

## <img src="assets/icons/wifi.svg" width="28" align="center" alt=""> Sensors

Sensors are **BLOCKED_BY_BCM4775_HUB**. The kernel enables IIO and the
standard sensor drivers (`IIO_ST_LSM6DSX`, `AK8975`, `IIO_ST_PRESS`), and the
rootfs installs `iio-sensor-proxy` with `stararch-sensors.service` and udev
rules, but no sensor can appear without a BCM4775 hub driver. Screen rotation
is manual through `stararch-rotate` (see below).

On the Galaxy S9+ the sensors are behind the Broadcom **BCM4775 sensor hub**
(SSP). Mainline Linux has **no driver for that hub** (it needs Samsung's
proprietary SensorHub patch). No board node is invented. Status:

| Sensor | IIO channel | State |
|---|---|---|
| Accelerometer | `in_accel` | BLOCKED_BY_NO_MAINLINE_DRIVER (BCM4775 hub) |
| Gyroscope | `in_anglvel` | BLOCKED_BY_NO_MAINLINE_DRIVER (BCM4775 hub) |
| Compass / magnetometer | `in_magn` | BLOCKED_BY_NO_MAINLINE_DRIVER (BCM4775 hub) |
| Light sensor | `in_illuminance` | BLOCKED_BY_NO_MAINLINE_DRIVER (TMD3702/3725, hub) |
| Proximity sensor | `in_proximity` | BLOCKED_BY_NO_MAINLINE_DRIVER (TMD3702/3725, hub) |
| Pressure / barometer | `in_pressure` | BLOCKED_BY_NO_MAINLINE_DRIVER (LPS22HB, hub) |
| Hall sensor, step counter | - | BLOCKED_BY_NO_MAINLINE_DRIVER (hub) |
| GNSS / GPS | - | BLOCKED_BY_NO_MAINLINE_DRIVER (BCM4775 SPI, bbd driver not mainline) |

Test on the phone: `scripts/test-sensors.sh` and `stararch-doctor --sensors`.

## <img src="assets/icons/terminal.svg" width="28" align="center" alt=""> Camera and flash

Camera is **not** usable on the S9+ with mainline Linux today. It needs the
Samsung FIMC-IS/CSIS camera stack and proprietary ISP/sensor firmware; no
Exynos9810 mainline driver exists. No blob is shipped or added.

| Part | State | Reason |
|---|---|---|
| Main camera (S5K2L3) | BLOCKED_BY_BLOB | No mainline FIMC-IS/CSIS driver; proprietary sensor/ISP firmware |
| Selfie camera (S5K3L6) | BLOCKED_BY_BLOB | Same |
| Flash / torch | UNVERIFIED | Needs a LED class device; no mainline MAX77705 flash driver |

Test with `scripts/test-camera.sh`. `libcamera` tools are installed only if the
Arch Linux ARM repos carry them.

## <img src="assets/icons/gpu.svg" width="28" align="center" alt=""> GPU, display and Phosh

- Panfrost (Mali-G72) is built into the kernel (`=y`). The GPU devfreq uses
  `simple_ondemand` with a 20 ms polling interval (`stararch-gpu.service`), so
  the GPU reaches its stock maximum (572 MHz) quickly when a frame needs it
  and drops back to 260 MHz when idle. `stararch-health` restores both the
  governor and the interval. There is **no overclock**: the scripts never
  write frequencies above the stock OPP table. Change the interval with
  `STARARCH_GPU_POLL_MS` in `/etc/default/stararch-power` (10 to 100 ms).
- PanVK (Vulkan) is **disabled** and no Vulkan package is installed. Mesa
  Panfrost stays on stable OpenGL ES 3.1 to avoid GPU crashes.
- Explicit sync support (`DMA_SHARED_BUFFER`, `SYNC_FILE`) is enabled.
- A hung Panfrost job is reset by the kernel and logged to the journal. A
  hard wedge is caught by the hardware watchdog (`RuntimeWatchdogSec=60`).
- Display uses scale 3 in Phoc (`/etc/phosh/phoc.ini`) on the 1440x2960
  panel. Change it with `sudo stararch-phosh-ctl scale`. Manual rotation
  uses `wlr-randr`:

```sh
stararch-rotate portrait      # native portrait
stararch-rotate landscape     # 90 degrees
stararch-rotate auto-off      # rotation off (no gyro)
stararch-rotate toggle
stararch-rotate status
```

A **Rotate screen** launcher is in the app grid. Rotation freezes cannot be
fixed without real hardware logs.

### StarArch Phosh

StarArch keeps Phosh, Phoc and Squeekboard (the stack that works on the
phone), and adds its own interface layer on top:

- **Display scale:** Phoc runs at scale 3 (`/etc/phosh/phoc.ini`,
  `[output:DSI-1] scale = 3`), which turns the 1440x2960 panel into a
  480x987 logical phone screen with normal-sized text and finger-sized
  targets. Pick another scale with `sudo stararch-phosh-ctl scale 2.5`
  (2 gives a larger desktop-like layout) and restart the session.
- **Look:** flat black AMOLED panels, Arch blue accent (`#1793d1`) and
  finger-sized quick settings, switches and sliders. The theme overrides
  Phosh's own colour variables (`@phosh_bg_color`, `@phosh_notification_bg_color`,
  `@phosh_button_bg_color`, ...) and uses the real widget names from Phosh's
  `common.css` (`phosh-top-panel-bg`, `phosh-quick-setting`, `.phosh-status-page`,
  `.phosh-notification-tray`, `#phosh-lockscreen-clock`, ...), so the top
  panel, quick settings, notification cards, status pages and lockscreen
  change together. The theme is in `/usr/share/stararch/phosh/` and is
  installed into the user's GTK 3 and GTK 4 config. GTK 4 apps get the same
  accent and keep dark/light mode. Reset it with
  `stararch-phosh-ctl theme-reset`.
- **Wallpapers:** `stararch.svg` for the home screen and a dark
  `stararch-lockscreen.svg` (StarArch mark on a deep blue gradient, with a
  bottom shade behind the unlock keypad) for the lock screen.
- **Defaults:** dark colour scheme, `Adwaita-dark` for GTK 3 apps, 24-hour
  clock with date, battery percentage in the top bar, lock screen with
  immediate lock, on-screen keyboard enabled at normal height, favourites
  (Files, Console, browser, Settings, Mobile Settings, Rotate screen) and the
  app grid shows all installed apps. Notifications are on the lock screen,
  microSD/USB drives are mounted in Files, font smoothing is grayscale for
  the Pentile panel, and the GNOME power plugin is told not to suspend.
- **Guarded session:** greetd starts `stararch-phosh-session` instead of
  `phosh-session`. It waits for `/dev/dri/card0`, restores the saved manual
  rotation, retries a quick Phosh crash with backoff, and after three quick
  crashes starts the Weston diagnostic desktop instead of a black screen.
  Exits go to `/var/lib/stararch/session.log`.
- **Control:**

```sh
stararch-phosh-ctl status         # session, theme, scale, colour, rotation, log
stararch-phosh-ctl dark           # dark colour scheme + Adwaita-dark (GTK 3)
stararch-phosh-ctl light          # light colour scheme + Adwaita (GTK 3)
stararch-phosh-ctl theme-reset    # restore the StarArch theme files
stararch-phosh-ctl scale          # show the display scale
sudo stararch-phosh-ctl scale 2.5 # set the display scale (1 to 4)
stararch-phosh-ctl restart        # restart Phosh via greetd (root)
stararch-phosh-ctl safe-mode on|off
```

Not verified on the phone yet. If a selector in the theme is wrong, the
interface is still usable; run `stararch-phosh-ctl theme-reset` to go back to
the stock files.

## <img src="assets/icons/terminal.svg" width="28" align="center" alt=""> Video

Hardware video decode on the Exynos9810 needs the MFC block. Mainline has no
star2lte MFC board node/driver; the new `VIDEO_EXYNOS_MFC` driver is enabled
only if the kernel tree has it and a node exists. No firmware blob is shipped.
Software decode is the supported path (ffmpeg NEON, mpv `hwdec=auto`,
`vo=gpu`, `profile=fast`).

| Format | State | Decode |
|---|---|---|
| H.264 1080p | works (software) | SW; hardware BLOCKED |
| H.265 / HEVC 1080p | works (software) | SW; hardware BLOCKED |
| VP9 1080p | works (software) | SW; hardware BLOCKED |
| YouTube / browser video | partial; 720p/1080p software | SW; Firefox HW decode locked off |
| Hardware MFC decode | BLOCKED_BY_NO_MAINLINE_DRIVER | - |

Test with `scripts/test-video.sh` and `scripts/test-stability.sh --full`.

## <img src="assets/icons/terminal.svg" width="28" align="center" alt=""> Stability, battery and suspend

- CPU governor defaults to `schedutil`; EAS and energy model are enabled; no
  overclock and no performance governor.
- **CPU limits:** the CPU driver keeps the validated maxima by default (big
  cluster 2327 MHz, little 1499 MHz). `sudo stararch-power boost on` releases
  the stock maxima (big 2704 MHz with one busy core, 2327 MHz with two,
  1794 MHz with more; little 1794 MHz); the busy-core and kernel thermal
  rules still apply. Those top steps are stock values but are not yet fully
  validated on this phone, so they are off by default. `stararch-power status`
  shows CPU and GPU clocks, governors, boost state and the maximum
  temperature. `sudo stararch-power boost off` returns to the safe limits.
  The setting is saved in `/etc/default/stararch-power` and re-applied at
  boot by `stararch-power.service`.
- Thermal guard: 75C soft cap (90% of stock max, which still lets the big
  cluster run 2327 MHz), 85C strong cap (80% of stock max) plus a warning,
  95C clean poweroff. Full speed returns below 70C. Edit
  `/etc/stararch/thermal.conf`. The kernel driver also applies its own steps
  (big 72/80/84/88C, little 76/86C, GPU 80/90C).
- Battery guard: 80% charge limit where the charger supports it, 15% warning,
  5% safe shutdown. It never warns or powers off while the phone is charging
  (battery status or any supply online). Edit `/etc/stararch/battery.conf`.
- zram uses zstd at 50% of RAM, `vm.swappiness=180`; `systemd-oomd` is enabled
  and Phosh/Phoc are protected from OOM kill (`OOMScoreAdjust=-500`).
- journald limit is 100 MB; coredumps are limited; `fstrim.timer` runs weekly;
  the root filesystem is mounted `noatime`; NetworkManager skips the
  connectivity check.
- Hardware watchdog is pet by systemd (`RuntimeWatchdogSec=60`). Kernel
  `panic=5`, `oops=panic`, `hung_task_panic=1` and the soft/hard lockup
  detectors reboot into the recovery fallback with the backtrace kept in
  ramoops. `PREEMPT` and `HZ=300` are enabled.
- **Health guard:** `stararch-health.service` runs every 30 s and restores
  the GPU governor to `simple_ondemand` and its polling interval back to the
  configured value, puts a `performance` CPU policy back
  to `schedutil`, re-applies the optional CPU cap from
  `/etc/default/stararch-power` if something raised a limit above it, starts a
  missing zram swap and restarts failed core units (at most once per 5 minutes
  each). It never raises a frequency, voltage or thermal limit.
- **Boot guard:** the initramfs counts boots that never reach userspace.
  After 3 failed boots it enables safe mode, and the session wrapper starts
  the Weston diagnostic desktop. A successful boot clears the counter
  (`stararch-boot-ok.service`). Three quick Phosh crashes do the same without
  a reboot. Clear it with `stararch-phosh-ctl safe-mode off`.
- **Fewer stalls:** bounded dirty writeback (16 MB background / 64 MB hard
  limit), `watermark_scale_factor=125`, `vm.min_free_kbytes=32768`, the UFS
  disk on `mq-deadline` with a shallow queue, and a 20 s device timeout.
  journald keeps 100 MB on disk and at most 32 MB in RAM; `systemd-pstore`
  stores crash logs; `systemd-timesyncd` keeps the clock (and TLS) correct.
  The first-boot filesystem grow gets 10 minutes instead of 45 s.
- **Diagnostics:** `stararch-doctor --full` shows boot time
  (`systemd-analyze time`), previous-boot error-priority journal lines, Phosh
  session state, theme, safe mode, watchdog and health state.
- **Restart instead of giving up:** greetd always restarts; NetworkManager,
  Bluetooth, PipeWire, WirePlumber and PipeWire-Pulse restart on failure.
- **Suspend is not enabled.** Suspend/resume is broken in the reference port,
  and arm64 s2idle is not proven here. Sleep targets stay masked. Auto screen
  off is set to 2 minutes through Phosh idle delay. Do not enable suspend
  until a real phone test passes.
- NetworkManager disables Wi-Fi power save. BlueZ and PipeWire/A-Box audio
  stay enabled; A2DP and mic need a real S9+ test.

## <img src="assets/icons/terminal.svg" width="28" align="center" alt=""> First login

**Default password for `root` and `stararch` is `1234`, and SSH password login is enabled.**
**Change it right away with `passwd` (for both users), before putting the phone on a network you do not trust.**

## <img src="assets/icons/gpu.svg" width="28" align="center" alt=""> Build it yourself

Fork the repository, open **Actions**, run **stararch-build**. Optional inputs include your SSH **public** key. The design specification is [STARARCH.yaml](STARARCH.yaml).

| Path | Content |
|---|---|
| `kernel/` | kernel patches and device tree preparation |
| `initramfs/` | early init |
| `rootfs/` | files added to the root filesystem |
| `scripts/` | build and packaging scripts |
| `third_party/` | vendored board support |
| `firmware/` | firmware loading notes (no blobs shipped; loaded from the phone's VENDOR partition) |

## <img src="assets/icons/wifi.svg" width="28" align="center" alt=""> Contributing

Test reports from real SM-G965F phones are the most useful help. Open an issue with the build you flashed, what worked, and `dmesg` / `journalctl -b` output (remove Wi-Fi names, passwords and other personal data first).

## Project

[Roadmap](ROADMAP.md) · [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md)

## Credits

Board support comes from the star2lte mainline port by way of ztOS / Zerone Laboratories, SheroAbi, uniLoader, Linux, Arch Linux ARM, and Phosh. Full credits: see third_party/s9plus/THIRD-PARTY.md

## License

| Part | Licence |
|---|---|
| StarArch's own code (scripts, workflows, initramfs, rootfs overlay, docs, artwork) | GPL-2.0-only |
| Kernel patches and vendored board support (`kernel/`, `third_party/`) | GPL-2.0 (per-file as listed in [THIRD-PARTY.md](third_party/s9plus/THIRD-PARTY.md)) |
| Device firmware (Wi-Fi, Bluetooth, ABOX DSP) | Proprietary. Loaded from the phone's own `VENDOR` partition at runtime. **Not shipped** in this repository. |
| `regulatory.db` | From the distro package `wireless-regdb` (ISC), installed at build time. Not vendored here. |

See [LICENSE](LICENSE) and [NOTICE.md](NOTICE.md). The GPL does not cover
firmware. StarArch is not affiliated with Samsung or Arch Linux.
