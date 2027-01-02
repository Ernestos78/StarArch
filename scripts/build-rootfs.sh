#!/usr/bin/env bash
# StarArch rootfs for Samsung Galaxy S9+ star2lte (SM-G965F), aarch64.
#
# Build REAL Arch Linux ARM (ArchLinuxARM-aarch64-latest.tar.gz) - NOT Ubuntu,
# NOT Android/Halium. Signature-verified, digest-locked tarball. Chroot provision
# with QEMU user static + pacman (DisableSandbox for build-time inside chroot on
# hosts without Landlock; on real hardware sandbox stays enabled).
#
# Output: ext4 image, label STARARCH, 4096 blocks, sparse, /etc/stararch-release
# + executable /sbin/init. Image first-boot grows filesystem. No flashing.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
B="$ROOT/build"
R="$B/rootfs"
OUT_IMG="${1:-$B/root.img}"
BINARY="$ROOT/ci/archlinuxarm-signing-key.asc"
LOCK="$ROOT/ci/archlinuxarm-rootfs.lock"
IMAGE_SIZE="${STARARCH_ROOTFS_SIZE:-6G}"

[ "$(id -u)" = 0 ] || { echo "run as root (GHA sudo)" >&2; exit 1; }

# --- lock file ---------------------------------------------------------------
[ -s "$LOCK" ] || { echo "missing $LOCK" >&2; exit 1; }
# shell-style key=value, no secrets
# shellcheck disable=SC1090
. "$LOCK"

archive_url="${archive_url:-https://archlinuxarm.org/os/ArchLinuxARM-aarch64-latest.tar.gz}"
archive_sha256="${archive_sha256:-}"
detached_signature_url="${detached_signature_url:-${archive_url}.sig}"
signing_key_fingerprint="${signing_key_fingerprint:-68B3537F39A313B3E574D06777193F152BDBE6A6}"

[ -n "$archive_sha256" ] || { echo "archive_sha256 not pinned in $LOCK" >&2; exit 1; }
[ -s "$BINARY" ] || { echo "missing signing key $BINARY" >&2; exit 1; }

TAR="$B/dl/ArchLinuxARM-aarch64-latest.tar.gz"
SIG="$TAR.sig"
mkdir -p "$B/dl"

echo "=== fetch signature-verified Arch Linux ARM AArch64 tarball ==="
curl -fsSL -o "$TAR" "$archive_url"
curl -fsSL -o "$SIG" "$detached_signature_url"

echo "=== verify SHA256 (locked) ==="
echo "$archive_sha256  $TAR" | sha256sum -c -

echo "=== verify GPG signature + pinned fingerprint ==="
GPGHOME=$(mktemp -d); chmod 700 "$GPGHOME"
export GNUPGHOME="$GPGHOME"
gpg --no-default-keyring --batch --quiet --keyserver keyserver.ubuntu.com 2>/dev/null || true
gpg --batch --quiet --import "$BINARY"
# ensure key fingerprint matches the pinned value
gpg --batch --with-colons --fingerprint \
	| awk -F: '/^fpr:/{print $10; exit}' > "$B/dl/keyfingerprint.actual"
actual_fpr=$(cat "$B/dl/keyfingerprint.actual")
echo "actual fingerprint:   $actual_fpr"
echo "required fingerprint: $signing_key_fingerprint"
if [ "$(echo "$actual_fpr" | tr 'a-f' 'A-F')" != "$(echo "$signing_key_fingerprint" | tr 'a-f' 'A-F')" ]; then
	echo "ERROR: vendored key fingerprint mismatch" >&2; exit 1
fi

if ! gpg_status=$(gpg --status-fd=1 --verify "$SIG" "$TAR" 2>/dev/null); then
	echo "$gpg_status" >&2
	echo "ERROR: GPG verification failed" >&2; exit 1
fi
validsig=$(printf '%s\n' "$gpg_status" | sed -n 's/^\[GNUPG:\] VALIDSIG \([A-F0-9a-f]*\).*/\1/p' | head -n1)
echo "VALIDSIG fingerprint: ${validsig:-<none>}"
if [ "$(echo "${validsig:-}" | tr 'a-f' 'A-F')" != "$(echo "$signing_key_fingerprint" | tr 'a-f' 'A-F')" ]; then
	echo "ERROR: signature not made by pinned key $signing_key_fingerprint" >&2
	printf '%s\n' "$gpg_status" | grep -E 'BADSIG|ERRSIG|VALIDSIG' >&2 || true
	exit 1
fi

echo "=== extract as root, preserving numeric owners + xattrs + ACLs ==="
for p in proc sys dev run; do
	if mountpoint -q "$R/$p" 2>/dev/null; then umount -R "$R/$p" || umount -l "$R/$p"; fi
done
chmod -R u+rwX "$R" 2>/dev/null || true
rm -rf "$R"
mkdir -p "$R"
bsdtar -xpf "$TAR" -C "$R" --numeric-owner --xattrs --acls

echo "=== qemu user static ==="
QEMU=""
for q in /usr/bin/qemu-aarch64-static /usr/bin/qemu-aarch64 /bin/qemu-aarch64-static; do
	if [ -x "$q" ]; then QEMU="$q"; break; fi
done
[ -n "$QEMU" ] || QEMU=$(command -v qemu-aarch64-static || command -v qemu-aarch64 || true)
[ -n "$QEMU" ] || { echo "qemu-aarch64-static not found" >&2; exit 1; }
cp "$QEMU" "$R/usr/bin/qemu-aarch64-static" 2>/dev/null || true

echo "=== pacman build configuration (DisableSandbox inside disposable chroot build root) ==="
PCONF="$R/etc/pacman.conf"
[ -s "$PCONF" ] || { echo "missing $PCONF" >&2; exit 1; }
cp -a "$PCONF" "$PCONF.stararch-backup"
grep -q '^DisableSandbox' "$PCONF" ||
	sed -i '/^\[options\]/a DisableSandbox' "$PCONF"
grep -q '^DisableSandbox' "$PCONF" || { echo "cannot set DisableSandbox" >&2; exit 1; }
# CheckSpace maps the cache dir to a mount point through /proc/mounts, which has no
# entry for "/" inside a plain chroot ("could not determine cachedir mount point").
# The build host has the space; keep the check for the shipped pacman.conf only.
sed -i 's/^CheckSpace/#CheckSpace/' "$PCONF"
if grep -Eq '^#?DownloadUser' "$PCONF"; then
	sed -i 's/^#*DownloadUser.*/DownloadUser = root/' "$PCONF"
else
	sed -i '/^\[options\]/a DownloadUser = root' "$PCONF"
fi

mount -t proc proc "$R/proc"
mount -t sysfs sysfs "$R/sys"
mount --bind /dev "$R/dev"
mount -t tmpfs tmpfs "$R/run"
# The ALARM tarball's /etc/resolv.conf is normally a symlink into /run (which
# is now a fresh tmpfs), so DNS inside the chroot would be dead. Copy the
# runner's working resolver instead.
rm -f "$R/etc/resolv.conf"
cp -L /etc/resolv.conf "$R/etc/resolv.conf"
[ -s "$R/etc/resolv.conf" ] || { echo "ERROR: empty resolv.conf in chroot" >&2; exit 1; }

cleanup() {
	set +e
	umount -R "$R/run" 2>/dev/null || umount -l "$R/run" 2>/dev/null
	umount -R "$R/dev" 2>/dev/null || umount -l "$R/dev" 2>/dev/null
	umount "$R/sys" 2>/dev/null || umount -l "$R/sys" 2>/dev/null
	umount "$R/proc" 2>/dev/null || umount -l "$R/proc" 2>/dev/null
}
trap cleanup EXIT

echo "=== provision StarArch in chroot ==="
cat > "$R/tmp/stararch-provision.sh" <<'PROV'
#!/bin/sh
set -eu
export LC_ALL=C
export HOME=/root

PACKAGES="
base systemd networkmanager openssh sudo e2fsprogs kmod
iw pciutils wpa_supplicant gnome-console wireless-regdb
bluez bluez-utils mesa weston udisks2
phosh phoc squeekboard
pipewire pipewire-pulse pipewire-alsa wireplumber rtkit alsa-utils lsp-plugins-ladspa
usbutils cloud-guest-utils
seatd greetd
"

pacman-key --init
pacman-key --populate archlinuxarm
pacman -Syyu --noconfirm

# Full Phosh/GNOME mobile app set (everything is optional: a name that the
# configured Arch Linux ARM repos do not carry is skipped, not fatal).
FULL_APPS_FLAG=$(cat /tmp/stararch-full-apps 2>/dev/null || echo 1)
FULL_APPS=""
if [ "$FULL_APPS_FLAG" != 0 ]; then
	FULL_APPS="
	gnome-text-editor nautilus gnome-calculator gnome-clocks gnome-contacts
	gnome-calendar gnome-weather gnome-maps gnome-system-monitor gnome-disk-utility
	gnome-characters gnome-font-viewer gnome-keyring gnome-themes-extra
	adwaita-icon-theme loupe papers evince epiphany firefox showtime totem
	xdg-desktop-portal xdg-desktop-portal-gnome xdg-user-dirs
	gvfs gvfs-mtp gvfs-smb gvfs-afc flatpak
	noto-fonts noto-fonts-emoji ttf-dejavu
	phosh-mobile-settings feedbackd calls
	htop nano vim git wget curl man-db bash-completion"
fi
# Vulkan (PanVK) is disabled: still experimental on Bifrost G72 and a crash
# risk. No Vulkan ICD package is installed; see the environment drop-in below.
VULKAN_PKGS=""
SENSOR_PKGS="iio-sensor-proxy lm_sensors upower power-profiles-daemon gnome-settings-daemon zram-generator"
# Optional video/display userspace: software and v4l2m2m decode, GLES test,
# manual rotation. Missing names are skipped (never fatal).
MEDIA_PKGS="mpv ffmpeg v4l-utils gstreamer gst-plugins-base gst-plugins-good gst-plugins-bad gst-plugins-ugly gst-libav glmark2 wlr-randr"
# Optional hardware-enablement userspace: GNSS, NFC, camera, stress test.
# Missing names are skipped (never fatal).
EXTRA_HW_PKGS="gpsd geoclue neard libcamera libcamera-tools gnome-camera stress-ng"
OPTIONAL_PACKAGES=""
for optional_pkg in gnome-control-center gnome-software $VULKAN_PKGS $SENSOR_PKGS $MEDIA_PKGS $EXTRA_HW_PKGS mako libnotify $FULL_APPS; do
	if pacman -Si "$optional_pkg" >/dev/null 2>&1; then
		OPTIONAL_PACKAGES="$OPTIONAL_PACKAGES $optional_pkg"
	else
		echo "INFO: optional package $optional_pkg is unavailable in configured Arch Linux ARM aarch64 repos."
	fi
done

echo "=== verify required AArch64 packages exist in configured repos ==="
for p in $PACKAGES $OPTIONAL_PACKAGES; do
	if ! pacman -Si "$p" >/dev/null 2>&1; then
		echo "ERROR: package not available for aarch64: $p" >&2
		exit 1
	fi
done

pacman -S --noconfirm --needed $PACKAGES $OPTIONAL_PACKAGES

echo "=== BlueZ: power the controller on boot ==="
if [ -f /etc/bluetooth/main.conf ]; then
	sed -i 's/^#\?AutoEnable *=.*/AutoEnable = true/' /etc/bluetooth/main.conf
	grep -qi '^AutoEnable *= *true' /etc/bluetooth/main.conf || \
		printf '\n[Policy]\nAutoEnable = true\n' >> /etc/bluetooth/main.conf
fi

echo "=== remove distribution kernel + headers; StarArch uses its own boot ==="
for k in linux-aarch64 linux-aarch64-headers linux-aarch64-z16 linux; do
	if pacman -Q "$k" >/dev/null 2>&1; then pacman -Rns --noconfirm "$k" || true; fi
done

echo "=== pacman version locks: keep distribution kernel out of future upgrades ==="
if grep -q '^#\?IgnorePkg' /etc/pacman.conf; then
	sed -i 's/^#\?IgnorePkg *=.*/IgnorePkg   = linux-aarch64 linux-aarch64-headers linux-firmware/' /etc/pacman.conf
else
	sed -i '/^\[options\]/a IgnorePkg   = linux-aarch64 linux-aarch64-headers linux-firmware' /etc/pacman.conf
fi

echo "=== account policy: no shared defaults ==="
passwd -l root
# lock + remove ALARM defaults
if id alarm >/dev/null 2>&1; then
	passwd -l alarm || true
	userdel -r alarm 2>/dev/null || true
fi
if ! id stararch >/dev/null 2>&1; then
	useradd -m -G wheel -s /bin/bash stararch
fi
passwd -l stararch

# sudo for wheel, no shared password
mkdir -p /etc/sudoers.d
printf '%%wheel ALL=(ALL:ALL) ALL\n' > /etc/sudoers.d/10-stararch-wheel
chmod 440 /etc/sudoers.d/10-stararch-wheel

# SSH: password or key for stararch; root cannot log in over SSH
mkdir -p /etc/ssh/sshd_config.d
cat > /etc/ssh/sshd_config.d/10-stararch.conf <<'SSHCFG'
PermitRootLogin no
PermitEmptyPasswords no
PasswordAuthentication yes
KbdInteractiveAuthentication no
PubkeyAuthentication yes
AllowAgentForwarding no
AllowTcpForwarding no
X11Forwarding no
PermitTunnel no
AllowUsers stararch
SSHCFG

rm -f /etc/ssh/ssh_host_*   # regenerated on first boot by sshdgenkeys
truncate -s0 /etc/machine-id
rm -f /var/lib/dbus/machine-id

# hardware rescue + battery honesty
mkdir -p /var/lib/stararch

pacman -Scc --noconfirm || true
PROV
echo "${STARARCH_FULL_APPS:-1}" > "$R/tmp/stararch-full-apps"
chmod +x "$R/tmp/stararch-provision.sh"
chroot "$R" /tmp/stararch-provision.sh

# One password for the whole system: root, stararch (console, SSH, sudo).
# Override with STARARCH_PASSWORD; set it empty to keep the accounts locked.
STARARCH_PASSWORD="${STARARCH_PASSWORD-1234}"
if [ -n "$STARARCH_PASSWORD" ]; then
	printf 'root:%s\nstararch:%s\n' "$STARARCH_PASSWORD" "$STARARCH_PASSWORD" | chroot "$R" chpasswd
fi

echo "=== StarArch hardware overlay: audio + Bluetooth + PipeWire ==="
if [ -d "$ROOT/rootfs/overlay" ]; then
	cp -a --no-preserve=ownership "$ROOT/rootfs/overlay/." "$R/"
fi
chmod 755 "$R/usr/local/sbin/"* 2>/dev/null || true
chmod 755 "$R/usr/local/bin/"* 2>/dev/null || true
mkdir -p "$R/etc/stararch"
chroot "$R" usermod -aG audio,bluetooth,video,input,render stararch 2>/dev/null || true

# StarArch Phosh theme: one master copy in /usr/share/stararch/phosh, installed
# into the user's GTK config for first boot (stararch-phosh-ctl theme-reset can
# restore it at any time).
install -d "$R/home/stararch/.config/gtk-3.0" "$R/home/stararch/.config/gtk-4.0"
install -m644 "$R/usr/share/stararch/phosh/gtk-3.0/gtk.css" "$R/home/stararch/.config/gtk-3.0/gtk.css"
install -m644 "$R/usr/share/stararch/phosh/gtk-4.0/gtk.css" "$R/home/stararch/.config/gtk-4.0/gtk.css"

echo "=== firmware: loaded from the phone's VENDOR partition at boot (no blobs in image) ==="
mkdir -p "$R/usr/lib/firmware/brcm" "$R/vendor"
# No firmware is copied into the image. The initramfs mounts the stock VENDOR
# partition read-only at /vendor and links the phone's own firmware into
# /lib/firmware; stararch-firmware.service repeats this at boot. The distro's
# wireless-regdb package provides regulatory.db (ISC, not vendored here).

echo "=== kernel modules for this exact kernel ==="
KREL="${STARARCH_KERNEL_RELEASE:-}"
if [ -n "${STARARCH_MODULES_DIR:-}" ]; then
	if [ -z "$KREL" ] && [ -s "$STARARCH_MODULES_DIR/modules-metadata.txt" ]; then
		KREL=$(sed -n 's/^kernel_release=//p' "$STARARCH_MODULES_DIR/modules-metadata.txt" | head -n1)
	fi
	[ -n "$KREL" ] || { echo "ERROR: kernel release unknown" >&2; exit 1; }
	SRC_MOD="$STARARCH_MODULES_DIR/lib/modules/$KREL"
	[ -d "$SRC_MOD" ] || { echo "ERROR: modules for $KREL missing in $STARARCH_MODULES_DIR" >&2; exit 1; }
	mkdir -p "$R/usr/lib/modules/$KREL"
	cp -a "$SRC_MOD/." "$R/usr/lib/modules/$KREL/"
	depmod -b "$R" "$KREL"
	[ -s "$R/usr/lib/modules/$KREL/extra/snd-zrn-abox.ko" ] || { echo "ERROR: audio module missing" >&2; exit 1; }
	[ -s "$R/usr/lib/modules/$KREL/extra/zrn-bt.ko" ] || { echo "ERROR: Bluetooth module missing" >&2; exit 1; }
	[ -s "$R/usr/lib/modules/$KREL/extra/dw_mmc-exynos.ko" ] || { echo "ERROR: microSD module missing" >&2; exit 1; }
else
	echo "WARNING: STARARCH_MODULES_DIR not set: image has no audio/Bluetooth modules" >&2
	if [ "${STARARCH_REQUIRE_AUDIO_BT:-0}" = 1 ]; then exit 1; fi
fi

echo "=== StarArch identity ==="
cp -a "$R/etc/os-release" "$R/etc/os-release.alarm.bak" 2>/dev/null || true
cat > "$R/etc/os-release" <<OS
NAME="StarArch"
PRETTY_NAME="StarArch star2lte (Arch Linux ARM)"
ID=stararch
ID_LIKE=arch
BUILD_ID="${STARARCH_BUILD_ID:-gha}"
VARIANT="Samsung Galaxy S9+ SM-G965F star2lte"
VARIANT_ID=star2lte
HOME_URL="https://github.com/Ernestos78/stararch"
DOCUMENTATION_URL="https://github.com/Ernestos78/stararch"
SUPPORT_URL="https://github.com/Ernestos78/stararch/issues"
BUG_REPORT_URL="https://github.com/Ernestos78/stararch/issues"
OS
cat > "$R/etc/stararch-release" <<OS
NAME="StarArch"
OS_ID=stararch
BASE="Arch Linux ARM aarch64"
TARGET=star2lte
MODEL="Samsung Galaxy S9+"
MODEL_NUMBER=SM-G965F
SOC="Exynos 9810 (S5E9810)"
KERNEL="mainline Linux + star2lte port (StarArch build)"
BUILD_DATE="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
BUILD_ID="${STARARCH_BUILD_ID:-local-gha}"
NOT_HARDWARE_VERIFIED=1
OS
[ -s "$R/etc/stararch-release" ]

echo "stararch" > "$R/etc/hostname"
cat > "$R/etc/hosts" <<'EOF'
127.0.0.1 localhost
::1       localhost
127.0.1.1 stararch.localdomain stararch
EOF

# Firmware links from the phone's stock VENDOR partition, before network/BT/audio.
mkdir -p "$R/etc/systemd/system/sysinit.target.wants"
ln -sf /etc/systemd/system/stararch-firmware.service "$R/etc/systemd/system/sysinit.target.wants/stararch-firmware.service"

# USB cable networking: DHCP server on usb0, so "ssh stararch@172.16.42.1" works.
mkdir -p "$R/etc/systemd/system/multi-user.target.wants"
ln -sf /usr/lib/systemd/system/systemd-networkd.service "$R/etc/systemd/system/multi-user.target.wants/systemd-networkd.service"
ln -sf /etc/systemd/system/stararch-charge.service "$R/etc/systemd/system/multi-user.target.wants/stararch-charge.service"
# StarArch wallpaper as the system default (the user can still change it).
chroot "$R" dconf update || echo "WARNING: dconf update failed, default wallpaper not set" >&2

echo "=== fstab ==="
cat > "$R/etc/fstab" <<'EOF'
# StarArch star2lte - root on GPT PARTNAME=USERDATA, mounted ext4 by initramfs.
# Left intentionally empty; root remount uses the already-mounted root.
#
# Stock VENDOR partition: read-only source of the phone's own Wi-Fi, Bluetooth
# and ABOX DSP firmware. Never write to it. nofail: boot continues without
# Wi-Fi/BT audio if VENDOR is missing (see firmware/README.md).
/dev/disk/by-partlabel/VENDOR  /vendor  ext4  ro,noatime,nofail,x-systemd.device-timeout=5s  0  0
EOF

echo "=== services ==="
# Phosh via greetd, autologin as stararch (graphical.target is the default).
# Console (serial ttyGS0) and SSH stay available if the display fails.
ln -sf /usr/lib/systemd/system/graphical.target "$R/etc/systemd/system/default.target"
mkdir -p "$R/etc/greetd" "$R/etc/systemd/system/graphical.target.wants" "$R/etc/systemd/system/multi-user.target.wants"
cat > "$R/etc/greetd/config.toml" <<'CFG'
[terminal]
vt = 1

[default_session]
command = "/usr/local/bin/stararch-phosh-session"
user = "stararch"

[initial_session]
command = "/usr/local/bin/stararch-phosh-session"
user = "stararch"
CFG
ln -sf /usr/lib/systemd/system/greetd.service "$R/etc/systemd/system/display-manager.service"
ln -sf /usr/lib/systemd/system/greetd.service "$R/etc/systemd/system/graphical.target.wants/greetd.service"
chroot "$R" chown -R stararch:stararch /home/stararch/.config

# StarArch Shell (Rust), built by CI. Installed next to Phosh, not selected.
if [ -n "${STARARCH_SHELL_DIR:-}" ]; then
	echo "=== StarArch Shell ==="
	mkdir -p "$R/tmp/shell"
	tar -C "$R/tmp/shell" -xzf "$STARARCH_SHELL_DIR/stararch-shell-aarch64.tar.gz"
	chroot "$R" sh /tmp/shell/install.sh
	# Fail the build if a binary needs a library the image does not have.
	for b in shell files settings bar recents quick power; do
		libs=$(chroot "$R" ldd "/usr/local/bin/stararch-$b")
		case "$libs" in *"not found"*) echo "ERROR: stararch-$b: $libs" >&2; exit 1 ;; esac
	done
	# Phosh stays the default; the Rust shell is opt-in (sudo stararch-ui shell).
	rm -rf "$R/tmp/shell"
fi
# Persistent journal: the log of a crash/reboot on battery survives the restart.
mkdir -p "$R/var/log/journal" "$R/etc/systemd/journald.conf.d"
printf '[Journal]\nStorage=persistent\nSystemMaxUse=100M\nRuntimeMaxUse=32M\nMaxFileSec=7day\nSyncIntervalSec=5s\n' > "$R/etc/systemd/journald.conf.d/50-stararch.conf"
# No swap + 5.4 GiB RAM: a browser (Epiphany/Firefox) can use 2+ GiB. Compressed RAM swap.
printf '[zram0]\nzram-size = ram / 2\ncompression-algorithm = zstd\nswap-priority = 100\n' > "$R/etc/systemd/zram-generator.conf"
# Brown-out guard: on battery the 2.7 GHz big cores + GPU peak can reset the phone.
# Optional: cap every cpufreq policy above STARARCH_CPU_MAX_KHZ (empty by default = no cap). Edit /etc/default/stararch-power
# (or `systemctl disable stararch-power-limit`) to change/remove it.
mkdir -p "$R/usr/local/sbin" "$R/etc/default"
printf '# StarArch power defaults (read by stararch-power, stararch-gpu, stararch-health).\n# STARARCH_CPU_MAX_KHZ: empty = no cap. Set e.g. 1800000 if the phone resets on battery.\n# STARARCH_CPU_BOOST: 1 = stock CPU maxima 2704/1794 MHz (not fully validated);\n#   0 = validated limits 2327/1499 MHz (default). Change with: sudo stararch-power boost on|off\n# STARARCH_GPU_POLL_MS: GPU devfreq polling interval in ms (default 20, range 10..100).\nSTARARCH_CPU_MAX_KHZ=\nSTARARCH_CPU_BOOST=0\nSTARARCH_GPU_POLL_MS=20\n' > "$R/etc/default/stararch-power"
cat > "$R/usr/local/sbin/stararch-power-limit" <<'PWR'
#!/bin/sh
[ -r /etc/default/stararch-power ] && . /etc/default/stararch-power
cap="${STARARCH_CPU_MAX_KHZ:-}"
[ -n "$cap" ] || exit 0
for p in /sys/devices/system/cpu/cpufreq/policy*; do
	[ -w "$p/scaling_max_freq" ] || continue
	max=$(cat "$p/cpuinfo_max_freq" 2>/dev/null || echo 0)
	[ "$max" -gt "$cap" ] && echo "$cap" > "$p/scaling_max_freq"
done
exit 0
PWR
chmod +x "$R/usr/local/sbin/stararch-power-limit"
cat > "$R/etc/systemd/system/stararch-power-limit.service" <<'PWRU'
[Unit]
Description=StarArch CPU frequency cap (brown-out guard)
After=sysinit.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/stararch-power-limit
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
PWRU
mkdir -p "$R/etc/systemd/system/multi-user.target.wants"
ln -sf /etc/systemd/system/stararch-power-limit.service "$R/etc/systemd/system/multi-user.target.wants/stararch-power-limit.service"
# Vulkan is disabled (PanVK is experimental on Mali-G72 Bifrost and can crash).
mkdir -p "$R/etc/environment.d"
rm -f "$R/etc/environment.d/50-panvk.conf"
sed -i '/^PAN_I_WANT_A_BROKEN_VULKAN_DRIVER=/d' "$R/etc/environment" 2>/dev/null || true
printf 'VK_DRIVER_FILES=/nonexistent\n' > "$R/etc/environment.d/50-no-vulkan.conf"
ln -sf /usr/lib/systemd/system/seatd.service "$R/etc/systemd/system/multi-user.target.wants/seatd.service"
mkdir -p "$R/etc/systemd/system/multi-user.target.wants" "$R/etc/systemd/system/getty.target.wants"
ln -sf /usr/lib/systemd/system/NetworkManager.service "$R/etc/systemd/system/multi-user.target.wants/NetworkManager.service"
ln -sf /usr/lib/systemd/system/sshd.service "$R/etc/systemd/system/multi-user.target.wants/sshd.service"
ln -sf /usr/lib/systemd/system/sshdgenkeys.service "$R/etc/systemd/system/multi-user.target.wants/sshdgenkeys.service"
ln -sf /usr/lib/systemd/system/serial-getty@.service "$R/etc/systemd/system/getty.target.wants/serial-getty@ttyGS0.service"

# audio + Bluetooth + microSD at boot (audio first, then the controller, then BlueZ)
for u in ztoscirrusaudio.service zrn-bluetooth.service zrn-bluetooth-addr.service stararch-sdcard.service \
	stararch-thermal.service stararch-battery-guard.service stararch-sensors.service \
	stararch-gpu.service stararch-power.service stararch-health.service stararch-boot-ok.service; do
	if [ -f "$R/etc/systemd/system/$u" ]; then
		ln -sf "/etc/systemd/system/$u" "$R/etc/systemd/system/multi-user.target.wants/$u"
	fi
done
# Optional userspace stacks: enable only when the package provided the unit.
mkdir -p "$R/etc/systemd/system/sockets.target.wants" "$R/etc/systemd/system/timers.target.wants"
for u in gpsd.socket; do
	[ -f "$R/usr/lib/systemd/system/$u" ] && ln -sf "/usr/lib/systemd/system/$u" "$R/etc/systemd/system/sockets.target.wants/$u"
done
for u in neard.service systemd-oomd.service systemd-pstore.service systemd-timesyncd.service; do
	[ -f "$R/usr/lib/systemd/system/$u" ] && ln -sf "/usr/lib/systemd/system/$u" "$R/etc/systemd/system/multi-user.target.wants/$u"
done
[ -f "$R/usr/lib/systemd/system/fstrim.timer" ] && ln -sf /usr/lib/systemd/system/fstrim.timer "$R/etc/systemd/system/timers.target.wants/fstrim.timer"
if [ -f "$R/usr/lib/systemd/system/bluetooth.service" ]; then
	ln -sf /usr/lib/systemd/system/bluetooth.service "$R/etc/systemd/system/multi-user.target.wants/bluetooth.service"
fi
if [ -f "$R/usr/lib/systemd/system/udisks2.service" ]; then
	ln -sf /usr/lib/systemd/system/udisks2.service "$R/etc/systemd/system/multi-user.target.wants/udisks2.service"
fi
# PipeWire/WirePlumber for the stararch user at login (SSH or Phosh).
mkdir -p "$R/etc/systemd/user/default.target.wants" "$R/etc/systemd/user/sockets.target.wants"
for u in pipewire.service pipewire-pulse.service wireplumber.service; do
	if [ -f "$R/usr/lib/systemd/user/$u" ]; then
		ln -sf "/usr/lib/systemd/user/$u" "$R/etc/systemd/user/default.target.wants/$u"
	fi
done
for u in pipewire.socket pipewire-pulse.socket; do
	if [ -f "$R/usr/lib/systemd/user/$u" ]; then
		ln -sf "/usr/lib/systemd/user/$u" "$R/etc/systemd/user/sockets.target.wants/$u"
	fi
done

for t in sleep suspend hibernate hybrid-sleep suspend-then-hibernate; do
	ln -sf /dev/null "$R/etc/systemd/system/$t.target"
done
rm -f "$R/etc/systemd/system/sysinit.target.wants/systemd-firstboot.service" 2>/dev/null || true

# first-boot grow + usb gadget + phosh helper
mkdir -p "$R/usr/local/sbin" "$R/var/lib/stararch"

cat > "$R/usr/local/sbin/stararch-growfs" <<'EOS'
#!/bin/sh
set -eu
src=$(findmnt -n -o SOURCE /)
[ -n "$src" ] || exit 0
part=$(readlink -f "$src" 2>/dev/null || echo "$src")
[ -b "$part" ] || exit 0
resize2fs "$part" || echo "stararch-growfs: resize2fs $part failed" >&2
EOS
chmod 755 "$R/usr/local/sbin/stararch-growfs"

cat > "$R/etc/systemd/system/stararch-growfs.service" <<'EOS'
[Unit]
Description=StarArch first boot: grow root ext4 to USERDATA
After=local-fs.target
ConditionPathExists=!/var/lib/stararch/growfs.done

[Service]
Type=oneshot
# First-boot resize2fs of a large USERDATA can take longer than the default
# 45 s start timeout; give it 10 minutes.
TimeoutStartSec=600
ExecStart=/usr/local/sbin/stararch-growfs
ExecStartPost=/bin/mkdir -p /var/lib/stararch
ExecStartPost=/bin/touch /var/lib/stararch/growfs.done

[Install]
WantedBy=multi-user.target
EOS
ln -sf /etc/systemd/system/stararch-growfs.service "$R/etc/systemd/system/multi-user.target.wants/stararch-growfs.service"

cat > "$R/usr/local/sbin/stararch-usb-gadget" <<'EOS'
#!/bin/sh
set -eu
mountpoint -q /sys/kernel/config || mount -t configfs none /sys/kernel/config 2>/dev/null || true
g=/sys/kernel/config/usb_gadget/stararch
[ -d "$g" ] && exit 0

i=0
while [ -z "$(ls /sys/class/udc 2>/dev/null)" ] && [ "$i" -lt 40 ]; do
	i=$((i + 1)); sleep 0.25
done
udc=$(ls /sys/class/udc 2>/dev/null | head -n1)
# The gadget is optional (USB network/serial for development). Without a
# UDC, stop quietly instead of leaving a failed unit on every boot.
[ -n "$udc" ] || { echo "stararch-usb-gadget: no UDC; gadget not started"; exit 0; }

mkdir -p "$g"
echo 0x1d6b > "$g/idVendor"
echo 0x0104 > "$g/idProduct"
mkdir -p "$g/strings/0x409" "$g/configs/c.1/strings/0x409"
echo "StarArch" > "$g/strings/0x409/manufacturer"
echo "StarArch star2lte" > "$g/strings/0x409/product"
echo star2lte > "$g/strings/0x409/serialnumber"
echo "ncm+acm" > "$g/configs/c.1/strings/0x409/configuration"
mkdir -p "$g/functions/ncm.usb0" "$g/functions/acm.GS0"
echo 02:5a:42:00:00:01 > "$g/functions/ncm.usb0/dev_addr" 2>/dev/null || true
echo 02:5a:42:00:00:02 > "$g/functions/ncm.usb0/host_addr" 2>/dev/null || true
ln -s "$g/functions/ncm.usb0" "$g/configs/c.1/" 2>/dev/null || true
ln -s "$g/functions/acm.GS0" "$g/configs/c.1/" 2>/dev/null || true
echo "$udc" > "$g/UDC" || echo "stararch-usb-gadget: could not bind UDC $udc"
EOS
chmod 755 "$R/usr/local/sbin/stararch-usb-gadget"

cat > "$R/etc/systemd/system/stararch-usb-gadget.service" <<'EOS'
[Unit]
Description=StarArch USB gadget (NCM + ACM serial)
After=sys-kernel-config.mount
Wants=sys-kernel-config.mount
ConditionPathExists=/sys/class/udc

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/stararch-usb-gadget

[Install]
WantedBy=multi-user.target
EOS
ln -sf /etc/systemd/system/stararch-usb-gadget.service "$R/etc/systemd/system/multi-user.target.wants/stararch-usb-gadget.service"

cat > "$R/usr/local/sbin/stararch-enable-phosh" <<'EOS'
#!/bin/sh
set -eu
echo "Only run after DRM, touch, GPU, seat tests pass on real star2lte."
systemctl enable seatd
# greetd autologin to Phosh session
mkdir -p /etc/greetd
if [ -f /etc/greetd/config.toml ]; then cp -a /etc/greetd/config.toml /etc/greetd/config.toml.bak; fi
cat > /etc/greetd/config.toml <<CFG
[terminal]
vt = 7

[default_session]
user = "stararch"
command = "/usr/local/bin/stararch-phosh-session"
CFG
systemctl set-default graphical.target
systemctl enable greetd
echo "Set a password for stararch or configure keys, then reboot."
EOS
chmod 755 "$R/usr/local/sbin/stararch-enable-phosh"

# SSH key injection (no embedded private keys; user-supplied public key only)
if [ -n "${STARARCH_SSH_PUBLIC_KEY:-}" ]; then
	key="${STARARCH_SSH_PUBLIC_KEY}"
	case "$key" in
	ssh-ed25519\ *|ssh-rsa\ *|ecdsa-sha2-*\ *|sk-*\ *) : ;;
	*) echo "ERROR: STARARCH_SSH_PUBLIC_KEY does not look like a public key" >&2; exit 1 ;;
	esac
	mkdir -p "$R/home/stararch/.ssh"
	printf '%s\n' "$key" > "$R/home/stararch/.ssh/authorized_keys"
	chmod 700 "$R/home/stararch/.ssh"
	chmod 600 "$R/home/stararch/.ssh/authorized_keys"
fi
# chown with numeric ids from generated /etc/passwd
st_uid=$(grep '^stararch:' "$R/etc/passwd" | cut -d: -f3 || echo 1000)
st_gid=$(grep '^stararch:' "$R/etc/passwd" | cut -d: -f4 || echo 1000)
chown -R "$st_uid:$st_gid" "$R/home/stararch"
# Manual rotation state, session log and theme reset are written by stararch.
chown "$st_uid:$st_gid" "$R/var/lib/stararch"

echo "=== clean provision script + package caches ==="
rm -f "$R/tmp/stararch-provision.sh" "$R/tmp/stararch-full-apps"
find "$R/var/cache/pacman/pkg" -mindepth 1 -delete 2>/dev/null || true
find "$R/var/log" -type f -exec truncate -s0 {} + 2>/dev/null || true

echo "=== package versions (exact) ==="
mkdir -p "$ROOT/build"
chroot "$R" pacman -Q 2>/dev/null | sort > "$ROOT/build/packages-stararch.txt" || true
wc -l "$ROOT/build/packages-stararch.txt"

cleanup; trap - EXIT

echo "=== mkfs.ext4 STARARCH ==="
mkdir -p "$(dirname "$OUT_IMG")"
if mountpoint -q "$R" 2>/dev/null; then umount -R "$R"; fi
rm -f "$OUT_IMG"
truncate -s "$IMAGE_SIZE" "$OUT_IMG"
mkfs.ext4 -F -L STARARCH -b 4096 -d "$R" "$OUT_IMG"
echo "=== read-only e2fsck on unmounted image ==="
e2fsck -fn "$OUT_IMG"

echo "=== read-only image inspection ==="
MNT=$(mktemp -d)
mount -o ro,norecovery,loop "$OUT_IMG" "$MNT" 2>/dev/null || mount -o ro,loop "$OUT_IMG" "$MNT"
[ -s "$MNT/etc/stararch-release" ] || { echo "missing marker" >&2; umount "$MNT"; exit 1; }
[ -x "$MNT/sbin/init" ] || { echo "missing /sbin/init" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/etc/os-release" ] || { echo "missing os-release" >&2; umount "$MNT"; exit 1; }
grep -q '^ID=stararch' "$MNT/etc/os-release" || { echo "os-release ID not stararch" >&2; umount "$MNT"; exit 1; }
for bin in iw lspci wpa_supplicant kgx; do
	[ -x "$MNT/usr/bin/$bin" ] || { echo "missing required userspace command: $bin" >&2; umount "$MNT"; exit 1; }
done
# Firmware policy: no blobs in the image; loaded read-only from stock VENDOR.
for fb in calliope_sram.bin calliope_iva.bin calliope_dram.bin brcm/brcmfmac4361-pcie.bin brcm/BCM4361B2.hcd; do
	if [ -e "$MNT/usr/lib/firmware/$fb" ]; then
		echo "ERROR: firmware blob must not be in rootfs image: $fb" >&2; umount "$MNT"; exit 1
	fi
done
[ -s "$MNT/usr/lib/firmware/regulatory.db" ] || { echo "missing distro regulatory.db (wireless-regdb package)" >&2; umount "$MNT"; exit 1; }
[ -x "$MNT/usr/local/sbin/stararch-firmware" ] || { echo "missing stararch-firmware script" >&2; umount "$MNT"; exit 1; }
grep -q 'by-partlabel/VENDOR' "$MNT/etc/fstab" || { echo "VENDOR mount missing from /etc/fstab" >&2; umount "$MNT"; exit 1; }
[ -L "$MNT/etc/systemd/system/sysinit.target.wants/stararch-firmware.service" ] || { echo "stararch-firmware.service not enabled" >&2; umount "$MNT"; exit 1; }
[ -x "$MNT/usr/local/sbin/stararch-thermal" ] || { echo "missing stararch-thermal" >&2; umount "$MNT"; exit 1; }
[ -x "$MNT/usr/local/sbin/stararch-battery-guard" ] || { echo "missing stararch-battery-guard" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/etc/stararch/thermal.conf" ] || { echo "missing thermal.conf" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/etc/stararch/battery.conf" ] || { echo "missing battery.conf" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/etc/udev/rules.d/70-stararch-sensors.rules" ] || { echo "missing sensor udev rules" >&2; umount "$MNT"; exit 1; }
[ -L "$MNT/etc/systemd/system/multi-user.target.wants/stararch-sensors.service" ] || { echo "stararch-sensors.service not enabled" >&2; umount "$MNT"; exit 1; }
[ -L "$MNT/etc/systemd/system/multi-user.target.wants/stararch-thermal.service" ] || { echo "stararch-thermal.service not enabled" >&2; umount "$MNT"; exit 1; }
[ -L "$MNT/etc/systemd/system/multi-user.target.wants/stararch-gpu.service" ] || { echo "stararch-gpu.service not enabled" >&2; umount "$MNT"; exit 1; }
[ -x "$MNT/usr/local/sbin/stararch-gpu" ] || { echo "missing stararch-gpu" >&2; umount "$MNT"; exit 1; }
[ -x "$MNT/usr/local/bin/stararch-power" ] || { echo "missing stararch-power" >&2; umount "$MNT"; exit 1; }
[ -L "$MNT/etc/systemd/system/multi-user.target.wants/stararch-power.service" ] || { echo "stararch-power.service not enabled" >&2; umount "$MNT"; exit 1; }
grep -q '^STARARCH_CPU_BOOST=0$' "$MNT/etc/default/stararch-power" || { echo "missing STARARCH_CPU_BOOST default" >&2; umount "$MNT"; exit 1; }
grep -q '^STARARCH_GPU_POLL_MS=20$' "$MNT/etc/default/stararch-power" || { echo "missing STARARCH_GPU_POLL_MS default" >&2; umount "$MNT"; exit 1; }
[ -x "$MNT/usr/local/sbin/stararch-health" ] || { echo "missing stararch-health" >&2; umount "$MNT"; exit 1; }
[ -L "$MNT/etc/systemd/system/multi-user.target.wants/stararch-health.service" ] || { echo "stararch-health.service not enabled" >&2; umount "$MNT"; exit 1; }
[ -L "$MNT/etc/systemd/system/multi-user.target.wants/stararch-boot-ok.service" ] || { echo "stararch-boot-ok.service not enabled" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/etc/systemd/system/NetworkManager.service.d/20-stararch-restart.conf" ] || { echo "missing NetworkManager restart drop-in" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/etc/systemd/system/bluetooth.service.d/20-stararch-restart.conf" ] || { echo "missing bluetooth restart drop-in" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/etc/systemd/user/pipewire.service.d/10-stararch-restart.conf" ] || { echo "missing pipewire restart drop-in" >&2; umount "$MNT"; exit 1; }
[ -x "$MNT/usr/local/sbin/stararch-rotate" ] || { echo "missing stararch-rotate" >&2; umount "$MNT"; exit 1; }
[ -x "$MNT/usr/local/bin/stararch-phosh-session" ] || { echo "missing stararch-phosh-session" >&2; umount "$MNT"; exit 1; }
[ -x "$MNT/usr/local/bin/stararch-phosh-ctl" ] || { echo "missing stararch-phosh-ctl" >&2; umount "$MNT"; exit 1; }
grep -q 'command = "/usr/local/bin/stararch-phosh-session"' "$MNT/etc/greetd/config.toml" || { echo "greetd does not start the StarArch Phosh session" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/etc/systemd/system/greetd.service.d/20-stararch-session.conf" ] || { echo "missing greetd restart drop-in" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/etc/mpv/mpv.conf" ] || { echo "missing /etc/mpv/mpv.conf" >&2; umount "$MNT"; exit 1; }
grep -q 'SystemMaxUse=100M' "$MNT/etc/systemd/journald.conf.d/50-stararch.conf" || { echo "journald limit must be 100M" >&2; umount "$MNT"; exit 1; }
grep -q 'RuntimeMaxUse=32M' "$MNT/etc/systemd/journald.conf.d/50-stararch.conf" || { echo "journald runtime limit must be 32M" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/etc/udev/rules.d/60-stararch-io.rules" ] || { echo "missing block IO udev rules" >&2; umount "$MNT"; exit 1; }
grep -q 'dirty_bytes=67108864' "$MNT/etc/sysctl.d/60-stararch.conf" || { echo "missing writeback tuning" >&2; umount "$MNT"; exit 1; }
grep -q 'DefaultDeviceTimeoutSec=20s' "$MNT/etc/systemd/system.conf.d/60-stararch-watchdog.conf" || { echo "missing device timeout" >&2; umount "$MNT"; exit 1; }
[ -L "$MNT/etc/systemd/system/multi-user.target.wants/systemd-timesyncd.service" ] || [ ! -f "$MNT/usr/lib/systemd/system/systemd-timesyncd.service" ] || { echo "systemd-timesyncd not enabled" >&2; umount "$MNT"; exit 1; }
[ -L "$MNT/etc/systemd/system/multi-user.target.wants/systemd-pstore.service" ] || [ ! -f "$MNT/usr/lib/systemd/system/systemd-pstore.service" ] || { echo "systemd-pstore not enabled" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/etc/sysctl.d/60-stararch.conf" ] || { echo "missing sysctl tuning" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/etc/systemd/coredump.conf.d/60-stararch.conf" ] || { echo "missing coredump limits" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/etc/systemd/system.conf.d/60-stararch-watchdog.conf" ] || { echo "missing watchdog config" >&2; umount "$MNT"; exit 1; }
grep -q 'scaling-factor=uint32 2' "$MNT/etc/dconf/db/local.d/00-stararch" || { echo "missing 2x scaling in dconf" >&2; umount "$MNT"; exit 1; }
grep -q "color-scheme='prefer-dark'" "$MNT/etc/dconf/db/local.d/00-stararch" || { echo "missing dark colour scheme in dconf" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/usr/share/stararch/phosh/gtk-3.0/gtk.css" ] || { echo "missing StarArch Phosh GTK3 theme" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/usr/share/stararch/phosh/gtk-4.0/gtk.css" ] || { echo "missing StarArch Phosh GTK4 theme" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/home/stararch/.config/gtk-3.0/gtk.css" ] || { echo "GTK3 theme not installed in user config" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/home/stararch/.config/gtk-4.0/gtk.css" ] || { echo "GTK4 theme not installed in user config" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/etc/gtk-3.0/settings.ini" ] || { echo "missing /etc/gtk-3.0/settings.ini" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/usr/share/backgrounds/stararch-lockscreen.svg" ] || { echo "missing StarArch lockscreen wallpaper" >&2; umount "$MNT"; exit 1; }
grep -q 'sm/puri/phosh' "$MNT/etc/dconf/db/local.d/00-stararch" || { echo "missing Phosh favorites defaults" >&2; umount "$MNT"; exit 1; }
grep -q 'show-battery-percentage=true' "$MNT/etc/dconf/db/local.d/00-stararch" || { echo "missing battery percentage default" >&2; umount "$MNT"; exit 1; }
grep -q 'GSK_RENDERER=gl' "$MNT/etc/environment.d/50-stararch-wayland.conf" || { echo "missing GSK_RENDERER=gl" >&2; umount "$MNT"; exit 1; }
grep -q 'TimeoutStartSec=600' "$MNT/etc/systemd/system/stararch-growfs.service" || { echo "growfs timeout missing" >&2; umount "$MNT"; exit 1; }
grep -q 'min_free_kbytes=32768' "$MNT/etc/sysctl.d/60-stararch.conf" || { echo "missing min_free_kbytes tuning" >&2; umount "$MNT"; exit 1; }
[ -s "$MNT/etc/phosh/phoc.ini" ] || { echo "missing /etc/phosh/phoc.ini" >&2; umount "$MNT"; exit 1; }
grep -q '^scale = 3$' "$MNT/etc/phosh/phoc.ini" || { echo "phoc.ini display scale must be 3" >&2; umount "$MNT"; exit 1; }
grep -Fq "gtk-theme='Adwaita-dark'" "$MNT/etc/dconf/db/local.d/00-stararch" || { echo "missing gtk-theme default" >&2; umount "$MNT"; exit 1; }
grep -Fq 'app-filter-mode=[]' "$MNT/etc/dconf/db/local.d/00-stararch" || { echo "app-filter-mode must be empty (all apps)" >&2; umount "$MNT"; exit 1; }
if [ -e "$MNT/usr/lib/firmware/mfc_fw.bin" ]; then echo "ERROR: MFC firmware blob must not be in rootfs image" >&2; umount "$MNT"; exit 1; fi
for bin in gnome-control-center gnome-software; do
	if [ -x "$MNT/usr/bin/$bin" ]; then
		echo "optional desktop command installed: $bin"
	else
		echo "optional desktop command unavailable: $bin"
	fi
done
[ -L "$MNT/etc/systemd/system/multi-user.target.wants/NetworkManager.service" ] || {
	echo "NetworkManager is not enabled" >&2; umount "$MNT"; exit 1;
}
grep -q '^PasswordAuthentication yes' "$MNT/etc/ssh/sshd_config.d/10-stararch.conf" || {
	echo "SSH password authentication must be enabled (password 1234)" >&2; umount "$MNT"; exit 1;
}
[ -x "$MNT/usr/lib/systemd/systemd" ] || [ -x "$MNT/sbin/init" ] || true
if [ "${STARARCH_REQUIRE_AUDIO_BT:-0}" = 1 ]; then
	[ -n "${KREL:-}" ] || { echo "missing kernel release for audio/BT checks" >&2; umount "$MNT"; exit 1; }
	[ -s "$MNT/usr/lib/modules/$KREL/extra/snd-zrn-abox.ko" ] || { echo "no audio module in image" >&2; umount "$MNT"; exit 1; }
	[ -s "$MNT/usr/lib/modules/$KREL/extra/zrn-bt.ko" ] || { echo "no Bluetooth module in image" >&2; umount "$MNT"; exit 1; }
	[ -s "$MNT/usr/lib/modules/$KREL/extra/dw_mmc-exynos.ko" ] || { echo "no microSD module in image" >&2; umount "$MNT"; exit 1; }
	[ -s "$MNT/usr/lib/modules/$KREL/extra/brcmfmac.ko" ] || { echo "no Wi-Fi module in image" >&2; umount "$MNT"; exit 1; }
	[ -L "$MNT/etc/systemd/system/multi-user.target.wants/ztoscirrusaudio.service" ] || { echo "audio service not enabled" >&2; umount "$MNT"; exit 1; }
	[ -L "$MNT/etc/systemd/system/multi-user.target.wants/stararch-sdcard.service" ] || { echo "microSD service not enabled" >&2; umount "$MNT"; exit 1; }
	[ -L "$MNT/etc/systemd/system/multi-user.target.wants/bluetooth.service" ] || { echo "BlueZ not enabled" >&2; umount "$MNT"; exit 1; }
	[ -L "$MNT/etc/systemd/user/default.target.wants/pipewire.service" ] || { echo "PipeWire not enabled" >&2; umount "$MNT"; exit 1; }
fi
umount "$MNT"; rmdir "$MNT"

# record hashes + sizes
( cd "$(dirname "$OUT_IMG")" && sha256sum "$(basename "$OUT_IMG")" ) > "$OUT_IMG.sha256"
{
	echo "image=$OUT_IMG"
	echo "label=STARARCH block_size=4096 fs=ext4 sparse=1"
	echo "uncompressed_bytes=$(stat -c %s "$OUT_IMG")"
	echo "min_userdata_capacity_check=preflight_TWRP_blockdev_getsize64_required"
	echo "archlinuxarm_tarball_url=$archive_url"
	echo "archlinuxarm_tarball_sha256=$archive_sha256"
	echo "archlinuxarm_signing_key_fingerprint=$signing_key_fingerprint"
	echo "packages_file=$ROOT/build/packages-stararch.txt"
	echo "build_date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} > "$ROOT/build/rootfs-build-metadata.txt"

echo "ROOTFS_OK $OUT_IMG"
ls -lh "$OUT_IMG"
