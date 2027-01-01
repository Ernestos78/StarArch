# Licensing

StarArch's own code (build scripts, workflows, initramfs, rootfs overlay, documentation and the artwork in `assets/`) is licensed under **GPL-2.0-only**, see [LICENSE](LICENSE).

The LICENSE file does **not** cover:

| Component | Where | Terms |
|---|---|---|
| Vendored board support and kernel patches | `third_party/`, `kernel/` | GPL-2.0, see `third_party/s9plus/THIRD-PARTY.md` and `third_party/s9plus-provenance.md` |
| Samsung / Broadcom firmware (Wi-Fi, Bluetooth, ABOX DSP) | **Not in this repository** | Proprietary. Loaded read-only from the phone's own `VENDOR` partition at runtime. StarArch does not distribute it and grants no licence for it. See `firmware/README.md` |
| `regulatory.db` / `regulatory.db.p7s` | Not vendored in this repository | ISC (wireless-regdb), installed at build time from the Arch Linux ARM `wireless-regdb` package. Use your distro's `regulatory.db` |

"Samsung" and "Galaxy" are trademarks of Samsung. "Arch Linux" is a trademark of its owners. StarArch is an independent hobby project, not affiliated with or endorsed by Samsung, Arch Linux or Arch Linux ARM.

## StarArch Shell

`stararch-shell/` is licensed GPL-3.0-only (`stararch-shell/LICENSE`) and uses Slint under GPL-3.0. Everything else keeps the license stated above.
