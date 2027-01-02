# Firmware for star2lte

## English

**No firmware blobs are shipped in this repo. Firmware is not shipped with
StarArch. Firmware is loaded read-only from YOUR OWN phone's VENDOR partition
at runtime, like ztOS does. StarArch does not distribute Samsung / Broadcom
firmware. If you do not have stock VENDOR, WiFi/BT will not work.**

StarArch keeps the stock `VENDOR` partition on the phone. The installer writes
only `BOOT` and `USERDATA`. It never writes `VENDOR`, `MODEM`, `EFS` or
`PERSIST`. The installer stops with an error if `VENDOR` is missing.

At boot:

1. The initramfs finds the partition with GPT name `VENDOR` and mounts it
   **read-only** at `/vendor`.
2. It links the phone's own firmware files into `/lib/firmware` (for example
   `/lib/firmware/brcm/brcmfmac4361-pcie.bin`). The NVRAM text file is copied
   to RAM with Windows (CRLF) line endings removed, because the Wi-Fi driver
   rejects CRLF. Nothing is copied to `USERDATA`.
3. The `stararch-firmware.service` systemd unit does the same check at boot and
   loads the `brcmfmac` Wi-Fi module after the links exist.
4. The Wi-Fi, Bluetooth and audio DSP drivers call `request_firmware()` and
   read the files from `/vendor/firmware` through those links.
5. If `VENDOR` is missing, boot continues. The log says:
   `VENDOR not found - WiFi/BT/DSP firmware not loaded. Restore stock VENDOR. See firmware/README.md`
   Wi-Fi, Bluetooth and DSP audio do not work in that case.

The `regulatory.db` file comes from Arch Linux ARM's `wireless-regdb` package
(ISC licence), installed by the build. It is not stored in this repository.

Sensors, GNSS, NFC and cameras need no firmware from StarArch. Sensors and
GNSS sit behind the BCM4775 sensor hub, which needs Samsung's proprietary
SensorHub patch and has no mainline driver; camera needs proprietary ISP
firmware and has no mainline Exynos9810 driver. StarArch marks these as
BLOCKED and never adds a blob. Torch, haptics and LED need board support.
See README.md sections Sensors and Camera.

### Files expected on your phone's stock VENDOR partition

| On `/vendor/firmware/` (stock) | Loaded by StarArch as |
|---|---|
| `bcmdhd_sta.bin_b2` | `/lib/firmware/brcm/brcmfmac4361-pcie.bin` |
| `nvram.txt_r02a_b2` (or `nvram.txt_r02b_b2`, `nvram.txt_murata_r041_b2`) | `/lib/firmware/brcm/brcmfmac4361-pcie.txt` (CRLF stripped in RAM) |
| `bcmdhd_clm.blob` | `/lib/firmware/brcm/brcmfmac4361-pcie.clm_blob` |
| `bcm4361B2_semco.hcd` | `/lib/firmware/brcm/BCM4361B2.hcd`, `BCM.samsung,star2lte.hcd`, `BCM.hcd` |
| `calliope_sram.bin`, `calliope_iva.bin`, `calliope_dram.bin` | `/lib/firmware/calliope_*.bin` |

Check your phone with:

```
ls /vendor/firmware
```

On some Samsung VENDOR builds the Wi-Fi files are in `/vendor/etc/wifi/`
instead of `/vendor/firmware/`. StarArch checks both locations.

`scripts/extract-firmware.sh` only explains this. It does not download or copy
anything into the repository.

### Provenance

The files on the phone come from Samsung's stock firmware for the Galaxy S9+
(SM-G965F, star2lte) and belong to Samsung and Broadcom. StarArch does not
redistribute them and gives no licence for them. The method (mount `VENDOR`
read-only and use its firmware at runtime) follows the approach of
[ztOS](https://github.com/Zerone-Laboratories/ztOS) by Zerone Laboratories.

## Română

**În acest depozit nu este livrat niciun blob de firmware. Firmware-ul nu este
livrat cu StarArch. Firmware-ul este încărcat doar în citire din partiția
`VENDOR` a telefonului TĂU, la pornire, ca în ztOS. StarArch nu distribuie
firmware Samsung / Broadcom. Dacă nu ai `VENDOR` original, WiFi/BT nu vor
funcționa.**

StarArch păstrează partiția `VENDOR` originală pe telefon. Instalatorul scrie
doar în `BOOT` și `USERDATA`. Nu scrie niciodată în `VENDOR`, `MODEM`, `EFS`
sau `PERSIST`. Instalatorul se oprește cu eroare dacă lipsește `VENDOR`.

La pornire:

1. Initramfs găsește partiția cu numele GPT `VENDOR` și o montează **doar în
   citire** la `/vendor`.
2. Creează legături în `/lib/firmware` către fișierele telefonului (de exemplu
   `/lib/firmware/brcm/brcmfmac4361-pcie.bin`). Fișierul NVRAM este copiat în
   RAM fără terminații de rând Windows (CRLF), pentru că driverul Wi-Fi nu
   acceptă CRLF. Nimic nu este copiat în `USERDATA`.
3. Serviciul systemd `stararch-firmware.service` face aceeași verificare și
   încarcă modulul Wi-Fi `brcmfmac` după ce legăturile există.
4. Driverele Wi-Fi, Bluetooth și DSP audio apelează `request_firmware()` și
   citesc fișierele din `/vendor/firmware` prin aceste legături.
5. Dacă lipsește `VENDOR`, pornirea continuă. În jurnal apare:
   `VENDOR not found - WiFi/BT/DSP firmware not loaded. Restore stock VENDOR. See firmware/README.md`
   Wi-Fi, Bluetooth și sunetul DSP nu funcționează în acest caz.

Fișierul `regulatory.db` vine din pachetul `wireless-regdb` (licență ISC) al
Arch Linux ARM, instalat la build. Nu este stocat în acest depozit.

### Fișiere așteptate pe partiția `VENDOR` originală

| În `/vendor/firmware/` (original) | Folosit de StarArch ca |
|---|---|
| `bcmdhd_sta.bin_b2` | `/lib/firmware/brcm/brcmfmac4361-pcie.bin` |
| `nvram.txt_r02a_b2` (sau `nvram.txt_r02b_b2`, `nvram.txt_murata_r041_b2`) | `/lib/firmware/brcm/brcmfmac4361-pcie.txt` |
| `bcmdhd_clm.blob` | `/lib/firmware/brcm/brcmfmac4361-pcie.clm_blob` |
| `bcm4361B2_semco.hcd` | `/lib/firmware/brcm/BCM4361B2.hcd`, `BCM.samsung,star2lte.hcd`, `BCM.hcd` |
| `calliope_sram.bin`, `calliope_iva.bin`, `calliope_dram.bin` | `/lib/firmware/calliope_*.bin` |

Verifică telefonul cu:

```
ls /vendor/firmware
```

Pe unele versiuni Samsung VENDOR fișierele Wi-Fi sunt în `/vendor/etc/wifi/`
în loc de `/vendor/firmware/`. StarArch verifică ambele locații.

`scripts/extract-firmware.sh` doar explică acest lucru. Nu descarcă și nu copiază
nimic în depozit.
