# Roadmap

A feature is only "done" once it has been confirmed on a real SM-G965F.

## Now: needs hardware testing
- [ ] Wi-Fi and Bluetooth firmware loading from the phone's `VENDOR` partition
- [ ] SSH over the USB cable
- [ ] Temperature-guarded charging up to 1.5 A at 5 V
- [ ] Bluetooth keyboard and mouse
- [ ] WireGuard, zram with zstd
- [x] Default wallpaper, lock screen wallpaper and `stararch-doctor` summary

## Next
- [ ] CPU and GPU thermal sensor driver for Exynos 9810 (most important safety item)
- [ ] Confirm GPU (Panfrost), audio, Bluetooth and microSD
- [ ] 9 V fast charging negotiation (only after thermal monitoring is solid)

## Later (needs new drivers)
- [ ] USB host / OTG
- [ ] Vibration
- [ ] Sensors (auto-rotate, proximity, light)
- [ ] GNSS, NFC, fingerprint

## Not planned
Cellular modem and cameras.
