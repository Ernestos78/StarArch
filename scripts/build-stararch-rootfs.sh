#!/usr/bin/env bash
set -euo pipefail

OUT_IMG="${1:-rootfs-raw.img}"
SIZE_MB="${SIZE_MB:-3072}"
ROOT_LABEL="${ROOT_LABEL:-STARARCH}"

[ "$(id -u)" -eq 0 ] || { echo "must run as root" >&2; exit 1; }

R="$(mktemp -d /mnt/stararch-root.XXXXXX)"
PKG_CACHE="$(mktemp -d /mnt/stararch-pkg.XXXXXX)"
MOUNTED=()
TAR=/tmp/opencode/ArchLinuxARM-aarch64-latest.tar.gz
mkdir -p /tmp/opencode

cleanup() {
  local m
  for m in "${MOUNTED[@]}"; do umount -l "$m" 2>/dev/null || true; done
  MOUNTED=()
  rm -rf "$R" "$PKG_CACHE" 2>/dev/null || true
}
trap cleanup EXIT

mkdir -p "$R"

if [ ! -s "$TAR" ]; then
  curl -L --fail -o "$TAR" http://os.archlinuxarm.org/os/ArchLinuxARM-aarch64-latest.tar.gz
fi
bsdtar -xpf "$TAR" -C "$R"

# Pacman keyring + base system
cp /etc/resolv.conf "$R/etc/resolv.conf.build" 2>/dev/null || true
rm -f "$R/etc/resolv.conf"
cp /etc/resolv.conf "$R/etc/resolv.conf"

for m in proc sys dev dev/pts run; do mkdir -p "$R/$m"; done
mount -t proc proc "$R/proc"; MOUNTED+=("$R/proc")
mount -t sysfs sysfs "$R/sys"; MOUNTED+=("$R/sys")
mount --bind /dev "$R/dev"; MOUNTED+=("$R/dev")
mount -t devpts devpts "$R/dev/pts"; MOUNTED+=("$R/dev/pts")
mount -t tmpfs tmpfs "$R/run"; MOUNTED+=("$R/run")
mkdir -p "$PKG_CACHE" "$R/var/cache/pacman/pkg"
mount --bind "$PKG_CACHE" "$R/var/cache/pacman/pkg"; MOUNTED+=("$R/var/cache/pacman/pkg")

# qemu-user-static + binfmt_misc are required on x86_64; harmless on aarch64 if registered.
chroot "$R" /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root sh -c '
  set -eu
  pacman-key --init
  pacman-key --populate archlinuxarm
  pacman --noconfirm -Syu
  pacman --noconfirm -S --needed \
    base systemd sudo openssh networkmanager wpa_supplicant iwd \
    dbus polkit seatd mesa libglvnd xorg-xwayland \
    phoc phosh squeekboard wlroots wayland \
    pipewire pipewire-pulse wireplumber alsa-utils \
    nano vim git curl wget zstd xz e2fsprogs btrfs-progs \
    phosh-mobile-settings gnome-keyring ttf-dejavu
'

# Required release marker
printf 'ID=stararch\nNAME="StarArch"\nVERSION="experimental"\nVERSION_ID="experimental"\nPRETTY_NAME="StarArch (Arch Linux ARM, star2lte)"\nHOME_URL="https://github.com/Ernestos78/stararch"\n' > "$R/etc/os-release"
cat > "$R/etc/stararch-release" <<'EOF'
STARARCH=1
PROJECT=StarArch
DEVICE=star2lte
MODEL=SM-G965F
ARCH=aarch64
OS_BASE=ArchLinuxARM
EOF

# Systemd Phosh session. Kept diagnostic fallback: can run Weston or console manually.
mkdir -p "$R/etc/greetd" "$R/etc/systemd/system/getty@tty1.service.d"
cat > "$R/etc/greetd/config.toml" <<'EOF'
[terminal]
vt = 1

[default_session]
command = "phoc -C /etc/greetd/phoc.ini -E 'phosh-session'"
user = "stararch"
EOF
cat > "$R/etc/greetd/phoc.ini" <<'EOF'
[output:DSI-1]
scale = 2.5
EOF

chroot "$R" /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin HOME=/root sh -c '
  set -eu
  useradd -m -s /bin/bash -G wheel,audio,video,input,render,seat stararch 2>/dev/null || true
  usermod -p "$(openssl passwd -6 stararch 2>/dev/null || echo "!")" stararch 2>/dev/null || true
  systemctl enable NetworkManager systemd-timesyncd sshd seatd greetd 2>/dev/null || true
  systemctl enable systemd-networkd 2>/dev/null || true
  systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target 2>/dev/null || true
' || true

if [ -x "$R/usr/bin/greetd" ]; then
  mkdir -p "$R/etc/systemd/system"
  ln -sf /usr/lib/systemd/system/greetd.service "$R/etc/systemd/system/display-manager.service" 2>/dev/null || true
fi

# Fstab uses USERDATA as root; USERDATA itself is overwritten by flashing.
printf '/dev/disk/by-partlabel/USERDATA / ext4 rw,noatime 0 1\n' > "$R/etc/fstab"

# Unmount nested mounts before mke2fs -d
for m in "${MOUNTED[@]}"; do :; done
MOUNTED_COPY=("${MOUNTED[@]}")
for m in "${MOUNTED_COPY[@]}"; do umount -l "$m" 2>/dev/null || true; done
MOUNTED=()

# Leave clean space, then create raw ext4. NOTE: mke2fs -d copies tree; mounts must be gone.
rm -f "$OUT_IMG"
truncate -s "${SIZE_MB}M" "$OUT_IMG"
mkfs.ext4 -q -F -L "$ROOT_LABEL" -m 1 -O ^orphan_file -d "$R" "$OUT_IMG"
e2fsck -fn "$OUT_IMG"
