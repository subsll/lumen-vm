# Lumen VPN/Tor icon for the GNOME top bar

Shows the network state next to the sound icon. Its menu switches between ProtonVPN and Tor.
Works on the GNOME 48 desktop of Debian 13, not on the toolkit's small Xfce desktop.

## Install

Follow the steps in the [main README](../README.md). This part is step 6.

It needs no network and does not change the network lock.

## What it shows

| Label | Meaning |
| --- | --- |
| VPN on (green) | ProtonVPN is connected |
| Tor on (purple) | Tor is connected, ProtonVPN is off |
| VPN off (yellow) | Locked: nothing can leave |
| VPN … / Tor … | Connecting: nothing can leave yet |
| VPN down / Tor down (red) | The connection dropped: nothing can leave |
| VPN ? (red) | The status could not be read; run `lumen status` |

A dropped ProtonVPN connection can take up to 3 minutes to show, because that is how WireGuard reports it.
The lock does not depend on the icon.

## Switching

Pick ProtonVPN or Tor in the menu and enter your own password, as with `lumen mode`.
Switching closes browsers and OSINT tools. If it fails, the network stays locked and a notification appears.

## Remove

As the investigator: `gnome-extensions disable lumen-status@lumen`. Then as root:

    systemctl disable --now lumen-watch
    rm -r /usr/share/gnome-shell/extensions/lumen-status@lumen
    rm /usr/local/sbin/lumen-watch /etc/systemd/system/lumen-watch.service /etc/systemd/system/lumen-mode@.service /etc/polkit-1/rules.d/50-lumen-mode.rules

## Tested

On Debian 13 with GNOME 48.7 (Intel container): every state above, switching, wrong password, cancel and a failed switch.
The network connections themselves were simulated. It has since been installed on arm64 in UTM. Not confirmed yet: switching with the real ProtonVPN and Tor.
