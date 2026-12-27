#!/bin/bash
# Adds the VPN/Tor status icon and switch to the GNOME top bar. Run as root, after phase 1.
# Needs no network and does not touch the network lock.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "install: $*" >&2; exit 1; }
id=lumen-status@lumen

[ "$(id -u)" = 0 ] || die "run this as root (su -)"
[ -x /usr/local/sbin/lumen-gate ] && [ -s /etc/lumen/user ] || die "install phase 1 first"
command -v gnome-shell >/dev/null || die "this icon needs the GNOME desktop"
v=$(gnome-shell --version | grep -oE '[0-9]+' | head -1)
[ "$v" = 48 ] || die "this icon is for GNOME 48 (Debian 13), found GNOME $v"
user=$(cat /etc/lumen/user)
[[ $user =~ ^[a-z_][a-z0-9_-]*$ ]] || die "unexpected account name in /etc/lumen/user"
uid=$(id -u "$user") || die "account $user does not exist; put the right name in /etc/lumen/user"

install -m 755 files/lumen-watch /usr/local/sbin/
install -m 644 files/lumen-watch.service files/lumen-mode@.service /etc/systemd/system/
install -d -m 755 /usr/share/gnome-shell/extensions/$id
install -m 644 files/$id/* /usr/share/gnome-shell/extensions/$id/
install -d /etc/polkit-1/rules.d
sed "s/@USER@/$user/" files/50-lumen-mode.rules > /etc/polkit-1/rules.d/50-lumen-mode.rules
chmod 644 /etc/polkit-1/rules.d/50-lumen-mode.rules
systemctl daemon-reload
systemctl enable lumen-watch
systemctl restart lumen-watch

# Switch the extension on for the investigator, keeping any others they use.
as_user() {
  if [ -S "/run/user/$uid/bus" ]; then
    runuser -u "$user" -- env HOME="$(getent passwd "$user" | cut -d: -f6)" XDG_RUNTIME_DIR="/run/user/$uid" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" "$@"
  else
    runuser -u "$user" -- env HOME="$(getent passwd "$user" | cut -d: -f6)" dbus-run-session -- "$@"
  fi
}
now=$(as_user gsettings get org.gnome.shell enabled-extensions)
case $now in
  *"'$id'"*) ;;
  *"[]") as_user gsettings set org.gnome.shell enabled-extensions "['$id']" ;;
  *) as_user gsettings set org.gnome.shell enabled-extensions "${now%]}, '$id']" ;;
esac
as_user gsettings set org.gnome.shell disable-user-extensions false
echo "Done. Log out and back in to see the icon."
