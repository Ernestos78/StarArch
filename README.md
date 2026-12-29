<p align="center"><img src="assets/logo.svg" width="128" alt="StarArch logo"></p>
<h1 align="center">StarArch</h1>
<p align="center"><b>Real Arch Linux ARM on the Samsung Galaxy S9+.</b><br>
Mainline Linux kernel, Phosh mobile shell, no Android userspace.</p>
<p align="center"><code>SM-G965F</code> · <code>star2lte</code> · <code>Exynos 9810</code> · experimental</p>
<p align="center"><a href="../../actions/workflows/stararch-build.yml"><img src="../../actions/workflows/stararch-build.yml/badge.svg?branch=stararch-mainline" alt="build status"></a> <a href="LICENSE"><img src="https://img.shields.io/badge/license-GPL--2.0-blue" alt="GPL-2.0"></a></p>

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
| Wi-Fi | works |
| GPU (Panfrost, Mali-G72) and display | experimental, unverified |
| Bluetooth, audio, microSD | in progress, unverified |
| GNSS, sensors, NFC, fingerprint | planned or in progress |
| GNOME Settings and Software | planned |
| Cellular modem, cameras, flash | out of scope |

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
| Interface | Phosh, Phoc, squeekboard |
| Installer | TWRP flashable zip, writes only BOOT and USERDATA; aborts if VENDOR is missing |
| Firmware | No blobs shipped. Loaded read-only from the phone's stock VENDOR partition at `/vendor` at boot (Wi-Fi, Bluetooth, ABOX DSP). Without VENDOR, Wi-Fi/BT audio do not work |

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

## <img src="assets/icons/terminal.svg" width="28" align="center" alt=""> First login

Default password for `root` and `stararch` is **1234**, and SSH password login is enabled.
**Change it right away** with `passwd` (for both users), before putting the phone on a network you do not trust.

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

Board support comes from the [star2lte mainline port](https://github.com/SheroAbi/galaxy-s9plus-mainline-linux) by way of ztOS, plus [uniLoader](https://github.com/ivoszbg/uniLoader), [Linux](https://kernel.org), [Arch Linux ARM](https://archlinuxarm.org) and [Phosh](https://phosh.mobi).

## License

| Part | Licence |
|---|---|
| StarArch's own code (scripts, workflows, initramfs, rootfs overlay, docs, artwork) | GPL-2.0-only |
| Kernel patches and vendored board support (`kernel/`, `third_party/`) | GPL-2.0 (per-file as listed in [THIRD-PARTY.md](third_party/s9plus/THIRD-PARTY.md)) |
| Device firmware (Wi-Fi, Bluetooth, ABOX DSP) | Proprietary. Loaded from the phone's own `VENDOR` partition at runtime. **Not shipped** in this repository. |
| `regulatory.db` | From the distro package `wireless-regdb` (ISC), installed at build time. Not vendored here. |

See [LICENSE](LICENSE) and [NOTICE.md](NOTICE.md). The GPL does not cover
firmware. StarArch is not affiliated with Samsung or Arch Linux.
