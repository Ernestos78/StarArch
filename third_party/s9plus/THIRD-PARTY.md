# Third-party components

StarArch's own code is GPL-2.0-only. The table lists every third-party
component used by the project, its source, its licence, and what StarArch uses
from it. No proprietary firmware is shipped in this repository; see
[`firmware/README.md`](../../firmware/README.md).

| Component | Source URL | Licence | What StarArch uses |
|---|---|---|---|
| ztOS (Zerone Laboratories) | https://github.com/Zerone-Laboratories/ztOS | GPL-2.0 for kernel drivers/patches; GPL-3.0-or-later for its userland (none used) | Upstream for the VENDOR-loading approach and provenance information; vendored `third_party/s9plus/` snapshot and `kernel/` patches |
| SheroAbi / galaxy-s9plus-mainline-linux | https://github.com/SheroAbi/galaxy-s9plus-mainline-linux | GPL-2.0 | Exynos 9810 kernel drivers, star2lte device tree and build scripts (vendored through ztOS) |
| uniLoader | https://github.com/ivoszbg/uniLoader | GPL-2.0 (see `bootloader/uniLoader/LICENSE`) | Boot shim from the Samsung boot chain to the mainline kernel; vendored in `bootloader/uniLoader/` with `star2lte_defconfig` |
| Linux kernel | https://git.kernel.org/pub/scm/linux/kernel/git/torvalds/linux.git | GPL-2.0-only (per-file as indicated) | Fetched at build time at the pinned v7.1 commit; `kernel/` patches and `third_party/s9plus/src/` drivers are applied on top |
| Samsung UFS PHY calibration | Samsung Exynos 9810 vendor kernel (via ztOS / galaxy-s9plus-mainline-linux) | GPL-2.0 | `src/ufs/ufs-cal-9810.[ch]`, unchanged |
| MAX77705 charger driver | mainline Linux v7.1 (Dzmitry Sankouski) | GPL-2.0 | `src/soc/max77705_charger.c` with the `charge_behaviour` addition; `src/reference/max77705_charger.c` is the unmodified pinned copy |
| `exynos-bootfb.c` | Generated at build time from the kernel tree's `drivers/gpu/drm/sysfb/simpledrm.c` | GPL-2.0 | Display driver for the bootloader framebuffer (renamed) |
| Arch Linux ARM | https://archlinuxarm.org | Per package (free software licences, e.g. GPL, MIT, ISC) | Base root filesystem, systemd, NetworkManager, BlueZ, PipeWire, Phosh, Mesa and other packages, installed from the signed tarball and Arch Linux ARM repositories at build time |
| wireless-regdb (`regulatory.db`, `regulatory.db.p7s`) | https://git.kernel.org/pub/scm/linux/kernel/git/sforshee/wireless-regdb.git | ISC | **Not vendored in this repo.** The build installs the Arch Linux ARM `wireless-regdb` package; use your distro's `regulatory.db` |
| TWRP 3.3.1-0 for star2lte | https://twrp.me/samsung/samsunggalaxys9plus.html | Its own terms | Not in this repository. Fetched at build time and used only as the boot header reference for `boot-s9plus.img` |
| Samsung / Broadcom device firmware (BCM4361 Wi-Fi, BCM4361B2 Bluetooth, ABOX calliope DSP) | The phone's own stock `VENDOR` partition | Proprietary. Not licensed by StarArch. **Not shipped in this repo** | Loaded read-only from `/vendor/firmware` at runtime by `request_firmware()` after the initramfs mounts `VENDOR` at `/vendor` |

The firmware files remain the property of their owners. StarArch does not
distribute them, does not claim any licence for them, and the GPL licence of
StarArch does not cover them.
