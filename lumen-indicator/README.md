# Lumen icons for the GNOME top bar

- **VPN/Tor:** shows the network state next to the sound icon. Its menu switches between ProtonVPN and Tor.
- **Traces:** wipes the browsers or the whole user folder.

Works on the GNOME 48 desktop of Debian 13, not on the toolkit's small Xfce desktop.

## Install

Follow the steps in the [main README](../README.md). This part is step 6.

It needs no network and does not change the network lock. Log out and back in afterwards.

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

## Traces

Both actions ask first, and Cancel is the default. Neither can be undone.

| | Wipe browsers | Wipe user folder |
| --- | --- | --- |
| Deletes | Everything LibreWolf stored, for ProtonVPN and Tor: cookies, logins, history, bookmarks, cache, add-on settings | Everything in the home folder: downloads, reports, stratum cases, exported cases, API keys and logins of tools, browsers, desktop settings |
| Keeps | Downloaded files and everything else | Cases inside the Lumen app, the loaded ProtonVPN file, the installed tools, the login password |
| Password | No | Yes, your own |
| Afterwards | LibreWolf starts clean, with its add-ons | You are back at the login screen, with a clean desktop and both icons |

**Copy out what you need before you wipe the user folder.** Exported cases are lost too if they are only in that folder.

- Wipe browsers covers LibreWolf only. Another browser, such as the Firefox that Debian installs with GNOME, is covered by Wipe user folder.
- If Wipe browsers is not complete, a notification says so. If Wipe user folder is not complete, Traces is red at the next login and its menu says how to find the reason.
- The screen can stay black for a moment while the user folder is wiped.
- Display scale and keyboard choices made in GNOME's settings are part of the user folder, so set them again.

**This is not forensic erasure.** Deleted data may be recoverable from the VM's disk file on the Mac, and logs outside the home folder stay. Deleting the clone after a case is still the way to finish it.

## Remove

As the investigator: `gnome-extensions disable lumen-status@lumen` and `gnome-extensions disable lumen-traces@lumen`. Then as root:

    systemctl disable --now lumen-watch
    rm -r /usr/share/gnome-shell/extensions/lumen-status@lumen /usr/share/gnome-shell/extensions/lumen-traces@lumen
    rm /usr/local/sbin/lumen-watch /etc/systemd/system/lumen-watch.service /etc/systemd/system/lumen-mode@.service /etc/polkit-1/rules.d/50-lumen-mode.rules
    rm /usr/local/sbin/lumen-wipe /etc/systemd/system/lumen-wipe-home.service /etc/polkit-1/rules.d/50-lumen-traces.rules
    rm /usr/share/glib-2.0/schemas/90_lumen.gschema.override
    /usr/lib/*/glib-2.0/glib-compile-schemas /usr/share/glib-2.0/schemas
    systemctl daemon-reload

## Tested

**VPN/Tor icon,** on Debian 13 with GNOME 48.7 (Intel container): every state above, switching, wrong password, cancel and a failed switch.
The network connections themselves were simulated. It has since been installed on arm64 in UTM. Not confirmed yet: switching with the real ProtonVPN and Tor.

**Traces,** in an emulated Debian 13 VM (Intel) with GNOME 48.7 and its login screen: the install, both wipes from the menu, cancelling, a program that kept writing to the folder, a wipe that could not finish, and logging in again afterwards.
Wiping the real LibreWolf while it was running, and its add-ons coming back, was tested in a Debian 13 container. Not confirmed yet: UTM on arm64.
