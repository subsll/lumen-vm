#!/bin/bash
# Phase 1: turn a fresh, minimal Debian 13 VM into the lumen base image.
# Run once as root, inside the VM, while it still has normal internet access.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
export PATH=/usr/sbin:/usr/bin:/sbin:/bin DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8
die()  { echo "install: $*" >&2; exit 1; }
step() { printf '\n== %s\n' "$*"; }

[ "$(id -u)" = 0 ] || die "run this as root (su -)"
. /etc/os-release
if [ "$ID:${VERSION_ID:-}" != debian:13 ] && [ "${LUMEN_ANY_OS:-}" != 1 ]; then
  die "this needs Debian 13, found $PRETTY_NAME"
fi
[ "$(systemd-detect-virt || true)" != none ] || [ "${LUMEN_ANY_OS:-}" = 1 ] || die "this does not look like a virtual machine; refusing to change it"

# The investigator account: first argument, or the first normal user.
user=${1:-$(awk -F: '$3>=1000 && $3<60000 {print $1; exit}' /etc/passwd)}
[ -n "$user" ] && id "$user" >/dev/null 2>&1 || die "no normal user found; create one or name it: ./install.sh NAME"
[ "$(id -u "$user")" -ge 1000 ] || die "$user is a system account"
echo "Investigator account: $user"

# That account loses general sudo below, so root must be able to log in.
if [ "$(passwd -S root | cut -d' ' -f2)" != P ]; then
  echo "Root has no password yet. Choose one; you need it for maintenance."
  passwd root
fi

step "Installing packages"
# Tor must never start in the golden image: its first run picks entry servers.
systemctl mask tor.service tor@default.service >/dev/null 2>&1 || true
pkgs="nftables wireguard-tools tor busybox iproute2 conntrack curl ca-certificates sudo python3 procps iputils-ping qemu-guest-agent"
apt-cache show util-linux-extra >/dev/null 2>&1 && pkgs="$pkgs util-linux-extra"
# shellcheck disable=SC2086
if ! dpkg-query -W -f '${db:Status-Status}\n' $pkgs 2>/dev/null | grep -qv '^installed$' \
   && dpkg-query -W $pkgs >/dev/null 2>&1; then
  echo "already installed"
else
  apt-get update
  apt-get -y full-upgrade
  apt-get install -y --no-install-recommends $pkgs
fi
busybox udhcpc --help >/dev/null 2>&1 || busybox --list | grep -qx udhcpc || die "this busybox has no udhcpc"
modinfo wireguard >/dev/null || die "this kernel has no WireGuard"

step "Removing software that phones home or manages the network"
unwanted="popularity-contest avahi-daemon avahi-autoipd cups cups-daemon cups-browsed geoclue-2.0 \
  packagekit fwupd modemmanager unattended-upgrades network-manager \
  network-manager-config-connectivity-debian openssh-server rpcbind rsyslog \
  systemd-timesyncd systemd-resolved chrony ntpsec isc-dhcp-client dhcpcd-base dhcpcd"
for p in $unwanted; do
  [ "$(dpkg-query -W -f '${db:Status-Status}' "$p" 2>/dev/null || true)" = installed ] || continue
  # Never let a removal take a package with it that is not on the list.
  extra=$(apt-get -s purge "$p" | awk '$1=="Purg" || $1=="Remv" {print $2}' |
          grep -vxF "$(printf '%s\n' $unwanted)" || true)
  if [ -n "$extra" ]; then
    echo "keeping $p (removing it would also remove: $(echo $extra)); its services are switched off instead"
  else
    apt-get purge -y "$p"
  fi
done
for u in networking systemd-networkd systemd-networkd.socket apt-daily.timer apt-daily-upgrade.timer \
         systemd-timesyncd systemd-resolved nftables dhcpcd NetworkManager ModemManager ssh ssh.socket \
         avahi-daemon avahi-daemon.socket cups cups.socket cups-browsed rsyslog unattended-upgrades \
         fwupd fwupd-refresh.timer packagekit chrony ntpsec rpcbind rpcbind.socket; do
  systemctl disable "$u" >/dev/null 2>&1 || true
  systemctl mask "$u" >/dev/null 2>&1 || true
done

step "Installing the network gate"
install -d -m 755 -o root -g root /usr/local/sbin /usr/local/bin /usr/local/lib/lumen /etc/lumen /etc/lumen/torrc.d
install -d -m 700 /etc/lumen/vpn
install -m 755 files/lumen-gate files/lumen-leaktest /usr/local/sbin/
install -m 755 files/lumen /usr/local/bin/
install -m 755 files/dhcp-event /usr/local/lib/lumen/
install -m 644 files/torrc /etc/lumen/
install -m 644 files/lumen-*.service /etc/systemd/system/
echo "$user" > /etc/lumen/user
if [ ! -e /etc/lumen/close-on-switch ]; then
  cat > /etc/lumen/close-on-switch <<'L'
# Programs closed when the mode changes, one process name per line.
firefox
firefox.real
firefox-esr
librewolf
mullvadbrowser
mullvadbrowser.real
chromium
L
fi
cat > /etc/network/interfaces <<'L'
# The network card belongs to the lumen gate. Do not configure it here.
auto lo
iface lo inet loopback
L
rm -f /etc/network/interfaces.d/* /etc/netplan/* 2>/dev/null || true
rm -f /etc/resolv.conf
echo "# lumen: network is locked" > /etc/resolv.conf

cat > /etc/sudoers.d/lumen.new <<L
Defaults!/usr/local/sbin/lumen-gate timestamp_timeout=0
Defaults!/usr/local/sbin/lumen-leaktest timestamp_timeout=0
$user ALL=(root) /usr/local/sbin/lumen-gate mode tor, /usr/local/sbin/lumen-gate mode vpn, /usr/local/sbin/lumen-gate vpn-import, /usr/local/sbin/lumen-leaktest ""
$user ALL=(root) NOPASSWD: /usr/local/sbin/lumen-gate status, /usr/local/sbin/lumen-gate lock
L
chmod 440 /etc/sudoers.d/lumen.new
visudo -cqf /etc/sudoers.d/lumen.new || die "sudo rules did not validate"
mv /etc/sudoers.d/lumen.new /etc/sudoers.d/lumen
for g in sudo admin netdev docker lxd; do gpasswd -d "$user" "$g" >/dev/null 2>&1 || true; done
if grep -rsE "^[[:space:]]*($user|ALL)[[:space:]]" /etc/sudoers /etc/sudoers.d --exclude=lumen; then
  die "another sudo rule still applies to $user (shown above); remove it and run this again"
fi

step "Hardening and removing identifying settings"
cat > /etc/sysctl.d/99-lumen.conf <<'L'
net.ipv6.conf.all.disable_ipv6 = 1
net.ipv6.conf.default.disable_ipv6 = 1
net.ipv4.ip_forward = 0
net.ipv4.tcp_timestamps = 0
kernel.kptr_restrict = 2
kernel.dmesg_restrict = 1
kernel.unprivileged_bpf_disabled = 1
kernel.yama.ptrace_scope = 2
kernel.core_pattern = |/bin/false
fs.suid_dumpable = 0
L
install -d /etc/systemd/journald.conf.d
printf '[Journal]\nStorage=volatile\n' > /etc/systemd/journald.conf.d/lumen.conf
printf 'APT::Install-Recommends "false";\nAPT::Periodic::Enable "0";\n' > /etc/apt/apt.conf.d/90lumen
swapoff -a || true
sed -i -E '/^[^#].*[[:space:]]swap[[:space:]]/s/^/# lumen: /' /etc/fstab
old=$(hostname)
echo debian > /etc/hostname
sed -i "s/\b$old\b/debian/g" /etc/hosts
grep -qE '^127\..*[[:space:]]debian([[:space:]]|$)' /etc/hosts || echo "127.0.1.1 debian" >> /etc/hosts
hostname debian || true
ln -sf /usr/share/zoneinfo/Etc/UTC /etc/localtime
echo Etc/UTC > /etc/timezone

step "Turning it on"
systemctl daemon-reload
systemctl enable lumen-firewall lumen-gate lumen-dhcp lumen-default
cat <<L

Done. Restart the VM now: systemctl reboot
After the restart the network is locked until you load a ProtonVPN file:
  lumen vpn import FILE.conf
  lumen mode vpn
L
