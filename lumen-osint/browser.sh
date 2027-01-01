# shellcheck shell=bash disable=SC2154
# Part of install.sh: LibreWolf, its add-ons and the per-mode launcher.
step "LibreWolf"
if [ "${LUMEN_SKIP_APT:-}" = 1 ]; then
  :
elif has_pkg librewolf && [ "$update" = 0 ]; then
  echo "already installed"
else
  # extrepo is Debian's own tool; the LibreWolf address and key come from data signed by Debian.
  extrepo enable librewolf
  extrepo update librewolf
  # That repository may supply LibreWolf and nothing else.
  printf 'Package: *\nPin: origin repo.librewolf.net\nPin-Priority: -1\n\nPackage: librewolf\nPin: origin repo.librewolf.net\nPin-Priority: 500\n' \
    > /etc/apt/preferences.d/librewolf
  apt-get update
  apt-get install -y --no-install-recommends librewolf
fi
lw=$(dirname "$(readlink -f /usr/bin/librewolf)")
[ -f "$lw/distribution/policies.json" ] || lw=/usr/share/librewolf
[ -f "$lw/distribution/policies.json" ] || die "LibreWolf's own policies.json was not found"

step "Browser add-ons"
install -d -m 755 "$base/addons" /etc/librewolf/policies
: > "$tmp/addons.tsv"
while IFS=$'\t' read -r label id version url sum; do
  case $label in ''|\#*) continue ;; esac
  f=$(basename "$url")
  if [ "$url" = highlighter ]; then
    # Our own add-on: packed here from its source, which lumen update shows before you approve it.
    f=lumen-highlighter-$version.xpi
    echo "  $label $version: packed from source"
    python3 -I - highlighter "$version" "$tmp/$f" <<'P' || die "could not pack $label"
import json, os, sys, zipfile
src, version, out = sys.argv[1:]
with open(src + "/manifest.json") as m:
    if json.load(m)["version"] != version:
        sys.exit("the versions in addons.tsv and manifest.json differ")
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    for folder, _, names in sorted(os.walk(src)):
        for n in sorted(names):
            path = os.path.join(folder, n)
            with open(path, "rb") as f:
                z.writestr(zipfile.ZipInfo(os.path.relpath(path, src)), f.read(), zipfile.ZIP_DEFLATED)
P
    install -m 644 "$tmp/$f" "$base/addons/$f"
  elif [ -f "$base/addons/$f" ] && [ "$(sha256sum < "$base/addons/$f" | cut -d' ' -f1)" = "$sum" ]; then
    echo "  $label $version: already installed"
  else
    echo "  $label $version"
    curl -fsSL --proto '=https' --retry 3 -o "$tmp/$f" "$url" || die "could not download $label"
    [ "$(sha256sum < "$tmp/$f" | cut -d' ' -f1)" = "$sum" ] || die "$label does not match its reviewed checksum"
    install -m 644 "$tmp/$f" "$base/addons/$f"
  fi
  printf '%s\t%s\n' "$id" "$base/addons/$f" >> "$tmp/addons.tsv"
done < addons.tsv

# Start from LibreWolf's own policies, so its privacy settings stay, and add ours.
python3 -I - "$lw/distribution/policies.json" "$tmp/addons.tsv" > "$tmp/policies.json" <<'P'
import json, sys
doc = json.load(open(sys.argv[1]))
pol = doc["policies"]
pol["ExtensionUpdate"] = False
ext = pol.setdefault("ExtensionSettings", {})
star = ext.setdefault("*", {})
star.pop("allowed_types", None)
star["installation_mode"] = "blocked"
star["blocked_install_message"] = "Add-ons are installed through the reviewed lumen image."
for line in open(sys.argv[2]):
    ident, path = line.rstrip("\n").split("\t")
    ext[ident] = {"installation_mode": "normal_installed", "install_url": "file://" + path,
                  "updates_disabled": True, "private_browsing": True}
json.dump(doc, sys.stdout, indent=2)
P
install -m 644 "$tmp/policies.json" /etc/librewolf/policies/policies.json


install -m 755 files/librewolf /usr/local/bin/librewolf
install -d -m 755 /usr/local/share/applications
sed "s|^Exec=$lw/librewolf|Exec=/usr/local/bin/librewolf|" /usr/share/applications/librewolf.desktop \
  > /usr/local/share/applications/librewolf.desktop
