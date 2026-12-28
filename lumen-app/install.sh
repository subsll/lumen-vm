#!/bin/bash
# Adds the Lumen app (cases, evidence and web captures) to the lumen base VM.
# Run as root, in ProtonVPN mode, after lumen-phase1 and lumen-osint. Safe to run again.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
export PATH=/usr/sbin:/usr/bin:/sbin:/bin DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8
umask 022
die()  { echo "install: $*" >&2; exit 1; }
step() { printf '\n== %s\n' "$*"; }

[ "$(id -u)" = 0 ] || die "run this as root (su -)"
. /etc/os-release
[ "$ID:${VERSION_ID:-}" = debian:13 ] || die "this needs Debian 13, found $PRETTY_NAME"
[ -s /etc/lumen/user ] || die "install lumen-phase1 first"
grep -qs /run/lumen-clone /usr/local/sbin/lumen-base || die "this needs Lumen VM v1.3.0 or newer; run: lumen update"
[ "$(cat /run/lumen/mode 2>/dev/null)" = vpn ] || die "installing needs ProtonVPN mode; run: lumen mode vpn"
user=$(cat /etc/lumen/user)
[[ $user =~ ^[a-z_][a-z0-9_-]*$ ]] || die "unexpected account name in /etc/lumen/user"
[ "$(df --output=avail -k /var/lib | tail -1)" -gt 8000000 ] || die "this needs 8 GB of free disk space"
. ./versions.env
home=/var/lib/lumen-app
app=/opt/lumen-app

step "Debian packages"
# Docker's normal service would run as root and change the firewall. It must never start.
systemctl mask docker.service docker.socket containerd.service
pkgs="docker.io docker-cli docker-compose docker-buildx rootlesskit slirp4netns uidmap iptables polkitd git curl openssl ca-certificates"
# shellcheck disable=SC2086
if [ "$(dpkg-query -W -f '${db:Status-Status}\n' $pkgs 2>/dev/null | grep -c '^installed$')" = "$(echo $pkgs | wc -w)" ]; then
  echo "already installed"
else
  apt-get update
  apt-get install -y --no-install-recommends $pkgs
fi

step "The account that runs the app"
id lumenapp >/dev/null 2>&1 || useradd --system --home-dir "$home" --shell /usr/sbin/nologin lumenapp
install -d -m 700 -o lumenapp -g lumenapp "$home"
for f in /etc/subuid /etc/subgid; do
  grep -q '^lumenapp:' "$f" 2>/dev/null && continue
  first=$(awk -F: 'BEGIN {n = 100000} $2 + $3 > n {n = $2 + $3} END {print n}' "$f" 2>/dev/null || echo 100000)
  echo "lumenapp:$first:65536" >> "$f"
done

step "Lumen ${LUMEN_COMMIT:0:7}"
if [ "$(git -C "$app/src" rev-parse HEAD 2>/dev/null || true)" != "$LUMEN_COMMIT" ]; then
  rm -rf "$app/src.new"
  git init -q "$app/src.new"
  git -C "$app/src.new" fetch -q --depth 1 "$LUMEN_REPO" "$LUMEN_COMMIT"
  git -C "$app/src.new" -c advice.detachedHead=false checkout -q "$LUMEN_COMMIT"
  rm -rf "$app/src"
  mv "$app/src.new" "$app/src"
fi
install -m 644 versions.env files/compose.vm.yml "$app/"
install -d -m 755 /usr/local/lib/lumen-app /etc/polkit-1/rules.d
install -m 755 files/run files/compose /usr/local/lib/lumen-app/
install -m 755 files/lumen-app /usr/local/bin/
install -m 644 files/lumen-app.service files/lumen-app-docker.service /etc/systemd/system/
sed "s/@USER@/$user/" files/50-lumen-app.rules > /etc/polkit-1/rules.d/50-lumen-app.rules
systemctl daemon-reload

step "Building the app (this can take 20 minutes)"
systemctl stop lumen-app.service
systemctl start lumen-app-docker.service
trap 'systemctl stop lumen-app-docker.service' EXIT
as_app() { runuser -u lumenapp -- env HOME="$home" "$@"; }
# Building needs no keys, but Lumen's compose file refuses to load without them.
compose() { as_app env VAULT_TOKEN=x POSTGRES_PASSWORD=x /usr/local/lib/lumen-app/compose "$@"; }
# One at a time, because the VM has little memory.
for s in vault api metadata capture web; do echo "  $s"; compose build -q "$s"; done
compose pull -q proxy db
as_app docker -H unix:///run/lumen-app/docker.sock builder prune -af >/dev/null
as_app docker -H unix:///run/lumen-app/docker.sock image prune -f >/dev/null
apt-get clean

step "Done"
echo "In a clone, run: lumen-app start"
[ -e /run/lumen-clone ] || echo "If this VM is itself for a case and you will never clone it, first run as root: lumen-app allow"
