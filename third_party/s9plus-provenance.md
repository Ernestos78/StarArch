# Vendored Exynos9810 star2lte board support (no network dependency on its origin)

This repo **vendors** a copy of the Exynos9810 Galaxy S9+ port, kernel patches,
uniLoader, DTS and drivers; the GHA build never clones, fetches, patches, or
executes anything from any other repository to build board support. Building
`third_party/s9plus` + `kernel/` + `initramfs/stararch-init` uses only what is
committed here.

## What is vendored

- `third_party/s9plus/` — a copy of ztOS `third_party/s9plus` (samsung-star2lte
  S9+ Exynos9810 port): out-of-tree drivers (UFS, DECON display, Panfrost GPU
  helpers, PCIe/BCM4361, USB PHY, MAX77705, clk, power-domain, ACPM/CPUFREQ
  glue), `src/mainline-dts/exynos9810-star2lte.dts`, `scripts/build/*`
  (mkboot/mkdtbh/uniLoader packing, apply_drivers, purge_fbband,
  uniloader-failsafe...), `bootloader/uniLoader`, `firmware/regulatory.db{,.p7s}`,
  GPL-2.0 `LICENSE`.
- `kernel/` — ztOS star2lte patches + DTS prep scripts (`s9p-*`, `patch-*`,
  `uniloader-failsafe`, `make-dts`, ...), GPL-2.0 as derivative of the kernel.
- `firmware/` — BCM4361 device firmware (see `firmware/README.md`); not source.

## Provenance (honest, per STARARCH.yaml audit)

- Original board-support port origin (recorded for attribution; **not contacted
  at build time**): `https://github.com/SheroAbi/galaxy-s9plus-mainline-linux.git`
- Snapshot source for this copy: local ztOS `1st project/ztOS-star2lte`
  `third_party/s9plus` (ztOS commit `4a347f3`, s9plus pinned
  `bcee6014fc2e44a4c4f1c34bca0a880d4b543ec3` in ztOS's `.gitmodules`-style pin),
  plus ztOS `kernel/*`, with ztOS star2lte patches already applied where noted
  in git history.
- Kernel itself is **not** taken from any phone distro kernel: Linux
  **v7.1** upstream `torvalds/linux`, commit `8cd9520d35a6c38db6567e97dd93b1f11f185dc6`,
  plus this vendored board support.
- uniLoader: vendored `ivoszbg/uniLoader`, `star2lte_defconfig`, GPL-2.0.
- Nothing here is fetched from any other full distro repository.

## Requirement check

If your rule is literally "no files from X in repo", only replacing these
vendored files with independently written Exynos9810 drivers + DTBH packing can
satisfy it; there is no fully upstream Linux 7.1 driver set for star2lte UFS,
DECON, Panfrost GPU integration, PCIe calibration and MAX77705 glue. Boot on
real hardware is **not** claimed; only build correctness + packaging checks.
