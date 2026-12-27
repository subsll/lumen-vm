#!/bin/bash
# Installs the tool menu and adds "lumen tools" to the phase 1 command.
# install.sh runs this too. Run it alone, as root, to add only the menu.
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

# Insert two lines instead of replacing the file, so other changes to it stay.
cmd=/usr/local/bin/lumen
if [ ! -e "$cmd" ]; then
  echo "Phase 1 is not installed here, so start the menu with: lumen-tools"
elif grep -q '^ *tools)' "$cmd"; then
  echo "Ready. Start the menu with: lumen tools"
else
  new=$(mktemp "$cmd.XXXXXX")
  trap 'rm -f "$new"' EXIT
  awk '
    /^lumen leaktest / && !u { print "lumen tools               choose and start an OSINT tool from a menu"; u=1 }
    /^  help\|-h\|--help\)/ && !c { print "  tools)      exec /usr/local/bin/lumen-tools ;;"; c=1 }
    { print }
    END { exit !(u && c) }' "$cmd" > "$new" && sh -n "$new" ||
    die "$cmd looks different than expected and was not changed; start the menu with: lumen-tools"
  chmod 755 "$new"
  mv "$new" "$cmd"
  trap - EXIT
  echo "Ready. Start the menu with: lumen tools"
fi
