# Licensing

StarArch's own code (build scripts, workflows, initramfs, rootfs overlay, documentation and the artwork in `assets/`) is licensed under **GPL-2.0-only**, see [LICENSE](LICENSE).

The LICENSE file does **not** cover:

| Component | Where | Terms |
|---|---|---|
| Vendored board support and kernel patches | `third_party/`, `kernel/` | GPL-2.0, see `third_party/s9plus/THIRD-PARTY.md` and `third_party/s9plus-provenance.md` |
| Samsung / Broadcom firmware blobs | `firmware/`, `third_party/s9plus/firmware/*.hcd` | Proprietary. **Not** GPL, no license is granted by this project. See `firmware/README.md` |
| `regulatory.db` | `third_party/s9plus/firmware/` | ISC (wireless-regdb) |

"Samsung" and "Galaxy" are trademarks of Samsung. "Arch Linux" is a trademark of its owners. StarArch is an independent hobby project, not affiliated with or endorsed by Samsung, Arch Linux or Arch Linux ARM.
