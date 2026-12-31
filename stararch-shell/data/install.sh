#!/bin/sh
# Install StarArch Shell next to Phosh. Does not switch to it and removes nothing.
set -eu
cd "$(dirname "$0")"
for f in stararch-shell stararch-files stararch-settings stararch-bar stararch-recents stararch-quick stararch-start stararch-session stararch-ui; do
	install -Dm755 "$f" "/usr/local/bin/$f"
done
install -Dm755 stararch-doctor /usr/local/sbin/stararch-doctor
for f in *.desktop; do
	install -Dm644 "$f" "/usr/local/share/applications/$f"
done
echo "For notifications and microSD: sudo pacman -S mako libnotify udisks2"
echo "Installed. Try it with: sudo stararch-ui shell"
echo "Back to Phosh with:     sudo stararch-ui phosh"
