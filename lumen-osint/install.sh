#!/bin/bash
# Installs the OSINT tools and LibreWolf into the lumen base image (Debian 13).
# Run as root, in ProtonVPN mode or before phase 1 locks the network.
# Everything is pinned: a changed download stops the install.
# Safe to run again: what is already installed at the pinned version is left alone.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
export PATH=/usr/sbin:/usr/bin:/sbin:/bin DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8
umask 022
base=/opt/lumen-osint
theharvester_repo=https://github.com/laramies/theHarvester
theharvester_commit=fd832dee7936458a4f6e2029bf37ba6797228676   # release 4.11.1
recon_repo=https://github.com/lanmaster53/recon-ng
recon_commit=32b08fe7b6993ca1f2d8f76ba8f5d23c7f34a11d          # 5.1.2 and later repairs
recon_modules_commit=9527714d2bb38886422bab5f1c4724d4a20d3057   # 2024-05-03
go_toolchain=go1.27.5
die()  { echo "install: $*" >&2; exit 1; }
step() { printf '\n== %s\n' "$*"; }

usage() {
  cat <<'U'
./install.sh [--no-desktop] [--no-browser] [--no-tools] [--update]
  --no-desktop        do not install the small Xfce desktop (skipped anyway if GNOME is there)
  --no-browser        skip LibreWolf and its add-ons
  --no-tools          skip the command-line tools
  --update            also take the newest LibreWolf and Debian packages
U
  exit "${1:-2}"
}
desktop=1 browser=1 tools=1 update=0
options=$(for a in "$@"; do [ "$a" = --update ] || printf "%s " "$a"; done)
for a in "$@"; do case $a in
  --no-desktop) desktop=0 ;; --no-browser) browser=0 ;; --no-tools) tools=0 ;; --update) update=1 ;;
  -h|--help) usage 0 ;; *) usage ;;
esac; done

[ "$(id -u)" = 0 ] || die "run this as root (su -)"
. /etc/os-release
[ "$ID:${VERSION_ID:-}" = debian:13 ] || [ "${LUMEN_ANY_OS:-}" = 1 ] || die "this needs Debian 13, found $PRETTY_NAME"
case $(uname -m) in aarch64) arch=arm64 ;; x86_64) arch=amd64 ;; *) die "unsupported processor $(uname -m)" ;; esac
mode=$(cat /run/lumen/mode 2>/dev/null || echo none)
case $mode in
  vpn|none) ;;
  tor) die "installing needs ProtonVPN mode; run: lumen mode vpn" ;;
  *) die "the network is locked; run: lumen mode vpn" ;;
esac

tmp=$(mktemp -d /var/tmp/lumen-osint.XXXXXX)
# Go marks its module cache read-only, so make it writable before removing it.
trap 'chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
install -d -m 755 "$base" "$base/venv" "$base/bin" /usr/local/bin

has_pkg() { [ "$(dpkg-query -W -f '${db:Status-Status}' "$1" 2>/dev/null || true)" = installed ]; }
go_sum()  { if [ "$arch" = arm64 ]; then echo "$1"; else echo "$2"; fi; }
go_ready() {
  [ "$1" != gitrob ] || { [ -s "$base/gitrob/filesignatures.json" ] && [ -s "$base/gitrob/contentsignatures.json" ]; } || return 1
  [ -x "$base/bin/$1" ] && [ "$(sha256sum < "$base/bin/$1" | cut -d' ' -f1)" = "$2" ]
}
# A Python tool is ready when every library in its lock file is there, complete and at the pinned version.
venv_ready() {
  [ -x "$base/venv/$1/bin/$2" ] || return 1
  "$base/venv/$1/bin/python" -I - "$1" 2>/dev/null <<'P'
import csv, importlib.metadata as meta, sys
from pip._vendor.packaging.requirements import Requirement
for line in open(f"locks/{sys.argv[1]}.txt"):
    if line[:1] in "# \n":
        continue
    req = Requirement(line.rstrip().rstrip("\\").strip())
    if req.marker and not req.marker.evaluate():
        continue
    dist = meta.distribution(req.name)
    if not req.specifier.contains(dist.version, prereleases=True):
        sys.exit(1)
    # RECORD lists every file of a library; pip writes it last.
    for name, *_ in csv.reader(dist.read_text("RECORD").splitlines()):
        if not name.endswith(".pyc") and not dist.locate_file(name).exists():
            sys.exit(1)
P
}

need_go=0
if [ "$tools" = 1 ]; then
  while IFS=$'\t' read -r cmd _ sum_arm64 sum_amd64 _; do
    case $cmd in ''|\#*) continue ;; esac
    go_ready "$cmd" "$(go_sum "$sum_arm64" "$sum_amd64")" || need_go=1
  done < go.tsv
fi
if [ "$desktop" = 1 ] && has_pkg gnome-shell && ! has_pkg xfce4-session; then
  echo "GNOME is already installed, so the small Xfce desktop is skipped."
  desktop=0
fi

step "Debian packages"
pkgs="ca-certificates curl git gnupg python3 python3-venv torsocks whois bind9-dnsutils \
  libimage-exiftool-perl mat2 ffmpeg mediainfo poppler-utils tesseract-ocr jq zip unzip less"
[ "$need_go" = 0 ] || pkgs="$pkgs golang-go"
[ "$desktop" = 0 ] || pkgs="$pkgs xserver-xorg-core xserver-xorg-input-libinput xinit xauth x11-xserver-utils \
  dbus-user-session dbus-x11 libpam-systemd xfce4-session xfwm4 xfdesktop4 xfce4-panel xfce4-settings \
  xfce4-terminal thunar adwaita-icon-theme fonts-noto-core fonts-dejavu-core libgl1-mesa-dri \
  mousepad ristretto atril xdg-utils"
[ "$browser" = 0 ] || pkgs="$pkgs extrepo zenity"
missing=
for p in $pkgs; do has_pkg "$p" || missing="$missing $p"; done
if [ "${LUMEN_SKIP_APT:-}" = 1 ]; then
  :
elif [ -z "$missing" ] && [ "$update" = 0 ]; then
  echo "already installed"
else
  apt-get update
  # shellcheck disable=SC2086
  if [ "$update" = 1 ]; then apt-get install -y --no-install-recommends $pkgs
  else apt-get install -y --no-install-recommends $missing; fi
fi

if [ "$tools" = 1 ]; then
  : > "$tmp/installed.tsv"
  py=$(command -v python3.13 || command -v python3)
  "$py" -c 'import sys; sys.exit(sys.version_info[:2] != (3, 13))' || die "the lock files are for Python 3.13"
  pipq() { "$1/bin/pip" --disable-pip-version-check --no-cache-dir -q install --no-deps "${@:2}"; }

  harvester_ready() {
    "$base/venv/theharvester/bin/python" -I -c 'import importlib.metadata as m, sys; sys.exit(m.version("theharvester") != "4.11.1")' 2>/dev/null
  }

  recon_ready() { [ "$(cat "$base/venv/recon-ng/recon-ng/lumen-commits" 2>/dev/null)" = "$recon_commit $recon_modules_commit" ]; }
  fetch_commit() {   # ADDRESS COMMIT FOLDER
    git init -q "$3"
    git -C "$3" fetch -q --depth 1 "$1" "$2"
    git -C "$3" -c advice.detachedHead=false checkout -q "$2"
  }
  # recon-ng is not a Python package: put it and its modules next to its libraries.
  install_recon() {
    local app=$1/recon-ng market=$tmp/recon-modules
    fetch_commit "$recon_repo" "$recon_commit" "$tmp/recon-ng"
    fetch_commit "$recon_repo-marketplace" "$recon_modules_commit" "$market"
    # Left out: modules that attack a website, and modules for libraries that are not installed.
    rm -r "$market/modules/exploitation"
    grep -rlE '^(from|import) (censys|cryptography|PyPDF3|olefile|bs4)\b' "$market/modules" | xargs rm --
    # Its own name in every request would tell a website that it is being investigated.
    sed -i "s#f\"Recon-ng/v{__version__.split('.')\[0\]}\"#'Mozilla/5.0 (X11; Linux x86_64; rv:140.0) Gecko/20100101 Firefox/140.0'#" "$tmp/recon-ng/recon/core/base.py"
    ! grep -q 'Recon-ng/v' "$tmp/recon-ng/recon/core/base.py" || die "could not change the name recon-ng sends"
    sed -i "1s#.*#\#!$1/bin/python#" "$tmp/recon-ng/recon-ng"
    install -d -m 755 "$app"
    cp -r "$tmp/recon-ng/recon" "$tmp/recon-ng/recon-ng" "$tmp/recon-ng/VERSION" "$tmp/recon-ng/LICENSE" "$market/modules" "$market/data" "$app/"
    chmod 755 "$app/recon-ng"
    ln -s ../recon-ng/recon-ng "$1/bin/recon-ng"
    echo "$recon_commit $recon_modules_commit" > "$app/lumen-commits"
  }

  while IFS=$'\t' read -r name cmd; do
    case $name in ''|\#*) continue ;; esac
    step "$cmd (own Python environment)"
    new=$base/venv/$name
    if venv_ready "$name" "$cmd" && { [ "$name" != theharvester ] || harvester_ready; } && { [ "$name" != recon-ng ] || recon_ready; }; then
      echo "already installed"
    else
      rm -rf "${new:?}"
      "$py" -m venv "$new"
      pipq "$new" --require-hashes --only-binary :all: -r locks/build.txt
      # Build isolation would fetch build tools without checksums, so it is off.
      pipq "$new" --require-hashes --no-build-isolation -r "locks/$name.txt"
      if [ "$name" = theharvester ]; then
        git -c advice.detachedHead=false clone -q --depth 1 --branch 4.11.1 "$theharvester_repo" "$tmp/theharvester"
        [ "$(git -C "$tmp/theharvester" rev-parse HEAD)" = "$theharvester_commit" ] || die "theHarvester 4.11.1 is not the reviewed commit"
        pipq "$new" --no-build-isolation "$tmp/theharvester"
      fi
      [ "$name" != recon-ng ] || install_recon "$new"
    fi
    if [ "$name" = user-scanner ]; then
      sed -i 's/"auto_update_status": true/"auto_update_status": false/' "$new"/lib/python3.13/site-packages/user_scanner/config.json
    fi
    # GHunt, Maigret and theHarvester ask for old library versions with known security holes.
    # The lock files use the repaired versions (tested), so these complaints are expected.
    problems=$("$new/bin/pip" --disable-pip-version-check check 2>&1 |
      grep -vE '^No broken|^ghunt .* requirement pillow|^maigret .* requirement soupsieve|^theharvester .* requirement (aiohttp|certifi|dnspython|ujson)==' || true)
    [ -z "$problems" ] || die "$name has missing or conflicting libraries: $problems"
    [ -x "$new/bin/$cmd" ] || die "$cmd was not installed"
    if [ "$name" = recon-ng ]; then printf 'recon-ng\t5.1.2-%s\n' "${recon_commit:0:7}" >> "$tmp/installed.tsv"; continue; fi
    dist=$name; [ "$name" != sherlock ] || dist=sherlock-project
    printf '%s\t%s\n' "$cmd" "$("$new/bin/python" -c 'import sys,importlib.metadata as m; print(m.version(sys.argv[1]))' "$dist")" >> "$tmp/installed.tsv"
  done < python.tsv

  gorun() {
    env HOME="$tmp" GOPATH="$tmp/go" GOBIN="$tmp/gobin" GOCACHE="$tmp/gocache" CGO_ENABLED=0 GOFLAGS=-trimpath \
        GOTOOLCHAIN=$go_toolchain GOPROXY=https://proxy.golang.org GOSUMDB=sum.golang.org GOTELEMETRY=off "$@"
  }
  step "Go tools (built here, then compared with the reviewed checksums)"
  while IFS=$'\t' read -r cmd module sum_arm64 sum_amd64 stamp; do
    case $cmd in ''|\#*) continue ;; esac
    printf '%s\t%s\n' "$cmd" "$([ -n "$stamp" ] && echo "v${stamp##*=}" || echo "${module##*@}")" >> "$tmp/installed.tsv"
    want=$(go_sum "$sum_arm64" "$sum_amd64")
    if go_ready "$cmd" "$want"; then echo "  $cmd: already installed"; continue; fi
    echo "  $cmd: building"
    if [ "${module#git:}" = "$module" ]; then
      gorun go install ${stamp:+-ldflags "-X $stamp"} "$module"
    else
      from=${module#git:} from=${from%@*}   # ADDRESS@COMMIT
      src=$tmp/src/$cmd
      git init -q "$src"
      git -C "$src" fetch -q --depth 1 "${from%@*}" "${from##*@}"
      git -C "$src" -c advice.detachedHead=false checkout -q "${from##*@}"
      if [ "$cmd" = gitrob ]; then
        # gitrob looks for its signature files in the current folder; give it a fixed place.
        sed -i "s#\"\./\(file\|content\)signatures\.json\"#\"$base/gitrob/\1signatures.json\"#" "$src/matching/signatures.go"
        install -d -m 755 "$base/gitrob"
        install -m 644 "$src/filesignatures.json" "$src/contentsignatures.json" "$base/gitrob/"
      fi
      # trufflehog is large: compile fewer parts at once when memory is short.
      jobs=$(awk -v max="$(nproc)" '/^MemAvailable/ {j = int($2 / 1500000); print (j < 1 ? 1 : j > max ? max : j)}' /proc/meminfo)
      gorun go build -C "$src" -p "$jobs" -buildvcs=false -o "$tmp/gobin/$cmd" .
      rm -rf "$src"
    fi
    [ "$(sha256sum < "$tmp/gobin/$cmd" | cut -d' ' -f1)" = "$want" ] || die "$cmd does not match its reviewed checksum"
    install -m 755 "$tmp/gobin/$cmd" "$base/bin/$cmd"
  done < go.tsv
  printf '%s\t%s\n' whois "$(dpkg-query -W -f '${Version}' whois 2>/dev/null || echo -)" \
    repo-clone "$(git --version | cut -d' ' -f3)" \
    recognize "$(awk '$1=="ciphey" {print $2}' "$tmp/installed.tsv")" >> "$tmp/installed.tsv.new"
  cat "$tmp/installed.tsv.new" >> "$tmp/installed.tsv"

  install -m 755 files/osint-run "$base/osint-run"
  install -m 755 files/recognize files/lookup "$base/bin/"
  install -m 644 wrap.tsv "$tmp/installed.tsv" "$base/"
  install -m 755 files/osint-tools /usr/local/bin/osint-tools
  while IFS=$'\t' read -r cmd _; do
    case $cmd in ''|\#*) continue ;; esac
    ln -sfn "$base/osint-run" "/usr/local/bin/$cmd"
  done < wrap.tsv
  # For anything started by hand with torsocks.
  if [ -d /etc/tor ]; then
    printf 'TorAddress 10.200.200.1\nTorPort 9059\n' > /etc/tor/torsocks.conf
  fi
  printf 'export DO_NOT_TRACK=1 TWS_TELEMETRY=0\n' > /etc/profile.d/lumen-osint.sh
  # Go was only needed to build. Remove its own packages and nothing else.
  if [ "${LUMEN_SKIP_APT:-}" != 1 ] && has_pkg golang-go; then
    # shellcheck disable=SC2046
    apt-get purge -y $(dpkg-query -W -f '${db:Status-Status} ${Package}\n' 'golang-*' | awk '$1=="installed" {print $2}')
  fi
fi

if [ "$browser" = 1 ]; then . ./browser.sh; fi

step "Tool menu"
bash ./menu.sh

step "Closing these programs when the network mode changes"
install -d -m 755 /etc/lumen
touch /etc/lumen/close-on-switch
# Tools that never use the network keep running, so evidence is not cut off halfway.
{ awk -F'\t' '!/^#/ && NF && $3 != "offline" {print $1}' wrap.tsv
  # repo-clone runs as git; these are the parts of git that use the network.
  printf '%s\n' git-remote-http git-remote-https librewolf; } | while read -r n; do
  grep -qxF -- "$n" /etc/lumen/close-on-switch || echo "$n" >> /etc/lumen/close-on-switch
done

if [ "$tools" = 1 ]; then
  # Keep a copy of what was installed, so lumen update can show the differences.
  kept=/usr/local/share/lumen
  install -d -m 755 "$kept/src"
  rm -rf "$kept/src/lumen-osint.new"
  cp -r . "$kept/src/lumen-osint.new"
  rm -rf "$kept/src/lumen-osint"
  mv "$kept/src/lumen-osint.new" "$kept/src/lumen-osint"
  echo "$options" > "$kept/osint-options"
fi

[ "${LUMEN_SKIP_APT:-}" = 1 ] || apt-get clean
step "Done"
[ "$tools" = 0 ] || /usr/local/bin/osint-tools
