#!/bin/bash
# Installs the tool menu and the updater, and adds "lumen tools" and "lumen update" to the phase 1 command.
# install.sh runs this too. Run it alone, as root, to add only these.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C.UTF-8
umask 022
die() { echo "menu: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "run this as root (su -)"
/usr/bin/python3 -c 'import curses' 2>/dev/null || die "python3 with curses is missing"

install -d -m 755 /opt/lumen-osint /usr/local/bin
install -m 644 menu.tsv /opt/lumen-osint/menu.tsv
install -m 755 files/lumen-tools /usr/local/bin/lumen-tools
install -d -m 755 /usr/local/sbin
install -m 755 files/lumen-update /usr/local/sbin/lumen-update
# The update notice in the menu: only in this VM, not in clones made from it.
install -m 755 files/lumen-base /usr/local/sbin/lumen-base
install -d -m 755 /etc/lumen
install -m 644 files/lumen-base.service /etc/systemd/system/lumen-base.service
if command -v systemctl >/dev/null; then systemctl enable -q lumen-base.service; fi
/usr/local/sbin/lumen-base record

# Insert the missing lines instead of replacing the file, so other changes to it stay.
cmd=/usr/local/bin/lumen
if [ ! -e "$cmd" ]; then
  echo "Phase 1 is not installed here, so start the menu with: lumen-tools"
elif grep -q '^ *tools)' "$cmd" && grep -q '^ *update|' "$cmd"; then
  echo "Ready. Start the menu with: lumen tools"
else
  new=$(mktemp "$cmd.XXXXXX")
  trap 'rm -f "$new"' EXIT
  if ! awk '
    NR == FNR { if (/^ *tools\)/) t=1; if (/^ *update\|/) p=1; next }
    /^lumen leaktest / && !u {
      if (!t) print "lumen tools               choose and start an OSINT tool from a menu"
      if (!p) print "lumen update [--diff]     review the newest release and install it"
      u=1
    }
    /^  help\|-h\|--help\)/ && !c {
      if (!t) print "  tools)      exec /usr/local/bin/lumen-tools ;;"
      if (!p) print "  update|\"update --diff\") exec su - root -c \"/usr/local/sbin/lumen-update ${2:-}\" ;;"
      c=1
    }
    { print }
    END { exit !(u && c) }' "$cmd" "$cmd" > "$new" || ! sh -n "$new"; then
    die "$cmd looks different than expected and was not changed; start the menu with: lumen-tools"
  fi
  chmod 755 "$new"
  mv "$new" "$cmd"
  trap - EXIT
  echo "Ready. Start the menu with: lumen tools"
fi
