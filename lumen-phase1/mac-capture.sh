#!/bin/bash
# Run on the Mac, BEFORE starting the VM. Records everything the VM sends and
# reports any packet that is not DHCP, ARP, ProtonVPN or Tor.
#   ./mac-capture.sh -m VM_MAC_ADDRESS -v PROTON_FILE.conf
set -euo pipefail
usage() { echo "usage: $0 -m VM_MAC_ADDRESS -v PROTON_FILE.conf [-r saved.pcap -t relays.txt]" >&2; exit 2; }
mac="" conf="" pcap="" relays=""
while getopts m:v:r:t: o; do
  case $o in m) mac=$OPTARG ;; v) conf=$OPTARG ;; r) pcap=$OPTARG ;; t) relays=$OPTARG ;; *) usage ;; esac
done
[[ $mac =~ ^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$ && -r $conf ]] || usage
ep=$(sed -nE 's/^[[:space:]]*Endpoint[[:space:]]*=[[:space:]]*([0-9.]+:[0-9]+).*/\1/p' "$conf" | head -1)
[ -n "$ep" ] || { echo "no Endpoint in $conf" >&2; exit 1; }
out=${TMPDIR:-/tmp}/lumen-capture; mkdir -p "$out"

if [ -z "$relays" ]; then
  relays=$out/relays.txt
  echo "Downloading the public list of Tor relays ..."
  curl -fsS "https://onionoo.torproject.org/details?type=relay&fields=or_addresses" |
    grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+:[0-9]+' | sort -u > "$relays"
fi
[ "$(wc -l < "$relays")" -gt 0 ] || { echo "the relay list is empty" >&2; exit 1; }

if [ -z "$pcap" ]; then
  pcap=$out/vm.pcap
  sudo -v
  echo "Waiting for the VM. Start it now in UTM."
  # vmnet creates its bridge when the first VM starts; the VM boots seconds later.
  until br=$(ifconfig -l | tr ' ' '\n' | grep -E '^bridge1[0-9][0-9]$' | tail -1) && [ -n "$br" ]; do sleep 0.1; done
  echo "Recording on $br. Boot, run 'lumen leaktest' in the VM, then press Ctrl-C here."
  trap : INT
  sudo tcpdump -i "$br" -n -U -s 128 -w "$pcap" "ether src $mac" || true
  trap - INT
  sudo chown "$(id -u)" "$pcap"
fi

# One line per packet, sorted into expected and not expected.
tcpdump -n -q -r "$pcap" -tt 2>/dev/null | awk -v ep="$ep" -v rf="$relays" '
  function hp(a,   n, p) { sub(/:$/, "", a); n = split(a, p, "."); return p[1]"."p[2]"."p[3]"."p[4] (n > 4 ? ":" p[5] : "") }
  BEGIN { while ((getline l < rf) > 0) tor[l] = 1 }
  { total++ }
  $2 == "ARP," { ok["ARP"]++; next }
  $2 == "IP" {
    src = hp($3); dst = hp($5)
    if (src ~ /:68$/ && dst ~ /:67$/) { ok["DHCP"]++; next }
    if (dst == ep && $0 ~ /: UDP/)      { ok["ProtonVPN"]++; next }
    if ((dst in tor) && $0 ~ /: tcp /) { ok["Tor"]++; next }
    leak[dst]++; if (!(dst in first)) first[dst] = $0; n++; next
  }
  { leak[$2]++; if (!($2 in first)) first[$2] = $0; n++ }
  END {
    printf "\n%d packets from the VM\n", total
    for (k in ok) printf "  expected    %-10s %d\n", k, ok[k]
    for (k in leak) printf "  UNEXPECTED  %-22s %d   first: %s\n", k, leak[k], first[k]
    if (!total) { print "FAIL: nothing recorded; check the MAC address"; exit 1 }
    if (n) { print "FAIL: the VM sent traffic outside ProtonVPN and Tor"; exit 1 }
    if (!ok["ProtonVPN"] || !ok["Tor"]) { print "INCOMPLETE: need both ProtonVPN and Tor traffic; run the leak test while recording"; exit 1 }
    print "PASS: only ProtonVPN, Tor and local setup traffic left the VM"
  }'
