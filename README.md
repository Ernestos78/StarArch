<p align="center"><img src="assets/logo.svg" width="112" alt="StarArch logo"></p>
<h1 align="center">StarArch</h1>
<p align="center">Native Arch Linux ARM with a mainline kernel for the Samsung Galaxy S9+ (SM-G965F, <code>star2lte</code>, Exynos 9810).<br>No Android userspace, no Halium, no chroot.</p>

## Status

Experimental hobby project. Tested on one phone.

| What | State |
|---|---|
| Boot into Arch Linux ARM with Phosh | works |
| Wi-Fi | works |
| GPU (Panfrost, Mali-G72), Bluetooth, audio, sensors, GNSS, NFC, fingerprint, microSD | work in progress or unverified |
| Cellular modem, cameras | out of scope |

"Builds in CI" does not mean "works on hardware".

## Warning

- Flashing **erases all data on USERDATA** and replaces the BOOT partition. Back up BOOT, USERDATA and EFS first.
- Only for **SM-G965F**. Not for the Snapdragon model or the S9.
- You need an unlocked bootloader and TWRP. Unlocking trips Knox permanently.
- Default password for `root` and `stararch` is **1234** and SSH password login is on. **Change it** (`passwd`) before using the phone on any network.
- You flash at your own risk.

## Install

1. Get the `stararch-twrp-installer` artifact from the latest successful [build](../../actions/workflows/stararch-build.yml) (or run the workflow yourself).
2. Unzip the download and copy `StarArch-star2lte-TWRP.zip` to a microSD card or USB OTG drive (not internal storage, it gets erased).
3. In TWRP: Install, select the zip, then reboot.

## Build

Everything is built by GitHub Actions: run **stararch-build** from the Actions tab. Specification: [STARARCH.yaml](STARARCH.yaml).

## Layout

| Path | Content |
|---|---|
| `kernel/` | kernel patches and device tree preparation |
| `initramfs/` | early init |
| `rootfs/` | files added to the Arch root filesystem |
| `scripts/` | build and packaging scripts |
| `third_party/` | vendored board support |
| `firmware/` | device firmware blobs (proprietary) |

## Credits

Board support comes from the [star2lte mainline port](https://github.com/SheroAbi/galaxy-s9plus-mainline-linux) by way of ztOS, plus [uniLoader](https://github.com/ivoszbg/uniLoader), [Linux](https://kernel.org) and [Arch Linux ARM](https://archlinuxarm.org).

## License

GPL-2.0-only for the project's own code. Firmware blobs are **not** covered. See [NOTICE.md](NOTICE.md).
