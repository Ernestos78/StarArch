#!/bin/sh
# Install StarArch Shell next to Phosh. Does not switch to it and removes nothing.
set -eu
cd "$(dirname "$0")"
for f in stararch-shell stararch-files stararch-settings stararch-bar stararch-recents stararch-quick stararch-power stararch-update stararch-start stararch-session stararch-ui; do
	install -Dm755 "$f" "/usr/local/bin/$f"
done
install -Dm755 stararch-doctor /usr/local/sbin/stararch-doctor
for f in *.desktop; do
	install -Dm644 "$f" "/usr/local/share/applications/$f"
done
# The shell handles the power button; logind must not power the phone off.
mkdir -p /etc/systemd/logind.conf.d
printf '[Login]\nHandlePowerKey=ignore\n' >/etc/systemd/logind.conf.d/50-stararch-power.conf
systemctl kill -s HUP systemd-logind 2>/dev/null || true
if [ -f "$here/stararch-rotate" ]; then
	install -m755 "$here/stararch-rotate" /usr/local/sbin/stararch-rotate
fi
echo "For notifications and microSD: sudo pacman -S mako libnotify udisks2"
echo "Installed. Try it with: sudo stararch-ui shell"
echo "Back to Phosh with:     sudo stararch-ui phosh"
