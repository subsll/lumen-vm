#!/bin/bash
# Adds the VPN/Tor status icon and the Traces menu to the GNOME top bar. Run as root, after phase 1.
# Needs no network and does not touch the network lock.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
die() { echo "install: $*" >&2; exit 1; }
ids="lumen-status@lumen lumen-traces@lumen"

[ "$(id -u)" = 0 ] || die "run this as root (su -)"
[ -x /usr/local/sbin/lumen-gate ] && [ -s /etc/lumen/user ] || die "install phase 1 first"
command -v gnome-shell >/dev/null || die "this icon needs the GNOME desktop"
v=$(gnome-shell --version | grep -oE '[0-9]+' | head -1)
[ "$v" = 48 ] || die "this icon is for GNOME 48 (Debian 13), found GNOME $v"
user=$(cat /etc/lumen/user)
[[ $user =~ ^[a-z_][a-z0-9_-]*$ ]] || die "unexpected account name in /etc/lumen/user"
uid=$(id -u "$user") || die "account $user does not exist; put the right name in /etc/lumen/user"

install -m 755 files/lumen-watch files/lumen-wipe /usr/local/sbin/
install -m 644 files/lumen-watch.service files/lumen-mode@.service files/lumen-wipe-home.service /etc/systemd/system/
for id in $ids; do
  install -d -m 755 /usr/share/gnome-shell/extensions/$id
  install -m 644 files/$id/* /usr/share/gnome-shell/extensions/$id/
done
install -d /etc/polkit-1/rules.d
for r in 50-lumen-mode.rules 50-lumen-traces.rules; do
  sed "s/@USER@/$user/" files/$r > /etc/polkit-1/rules.d/$r
  chmod 644 /etc/polkit-1/rules.d/$r
done
systemctl daemon-reload
systemctl enable lumen-watch
systemctl restart lumen-watch

# Switch the extensions on for the investigator, keeping any others they use.
as_user() {
  if [ -S "/run/user/$uid/bus" ]; then
    runuser -u "$user" -- env HOME="$(getent passwd "$user" | cut -d: -f6)" XDG_RUNTIME_DIR="/run/user/$uid" \
      DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$uid/bus" "$@"
  else
    runuser -u "$user" -- env HOME="$(getent passwd "$user" | cut -d: -f6)" dbus-run-session -- "$@"
  fi
}
for id in $ids; do
  now=$(as_user gsettings get org.gnome.shell enabled-extensions)
  case $now in
    *"'$id'"*) ;;
    *"[]") as_user gsettings set org.gnome.shell enabled-extensions "['$id']" ;;
    *) as_user gsettings set org.gnome.shell enabled-extensions "${now%]}, '$id']" ;;
  esac
done
as_user gsettings set org.gnome.shell disable-user-extensions false
# The same for a wiped home folder, which has no settings of its own.
schemas=/usr/share/glib-2.0/schemas
install -m 644 files/90_lumen.gschema.override $schemas/
"$(ls /usr/lib/*/glib-2.0/glib-compile-schemas | head -1)" $schemas
echo "Done. Log out and back in to see the icons."
