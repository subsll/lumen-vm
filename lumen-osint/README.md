# Lumen OSINT tools and LibreWolf

Installs 21 command-line tools with a menu (`lumen tools`), LibreWolf with five add-ons, and a small Xfce desktop on the phase 1 base image.
Python tools each get their own virtual environment in `/opt/lumen-osint/venv`; no Docker.

## Install

Follow the steps in the [main README](../README.md). This part is step 5.

## Use

`lumen tools` opens a menu: choose a category, a tool and what to do, and it asks for the rest. It shows the network mode and marks what cannot run in it. Run it as the investigator, in the folder where downloads and reports should go. `lumen-tools` does the same.

`osint-tools` lists everything with its version and the modes it works in. Type the tool's name to run it. Each command:

- refuses to start when the network is locked;
- goes through Tor by itself in Tor mode, on a separate Tor port per group of tools;
- is closed when you change mode.

`stratum` and `metacairn` never use the network. They work in every mode and are not closed when you switch.

In Tor mode `subsoil` runs only with `--passive` and `envelode` only with `--no-dns`, because the rest of what they do needs direct DNS.

`amass`, `dnsx` and `theHarvester` need direct DNS. Through Tor they would wrongly report "nothing found", so they refuse to run there.

`librewolf` opens a separate profile per mode: dark theme in Tor mode, light in ProtonVPN mode. Only the add-ons in this package can be installed.

## Update

Nothing updates itself; the tools' own update checks are off where they can be switched off. (Sherlock, GHunt and Waymore still ask GitHub for the newest version number when run.) `lumen update` fetches the newest release of [lumen-vm](https://github.com/subsll/lumen-vm), shows what changed and installs it only after you type `yes`. `lumen update --diff` only shows the changes. It asks for the root password and needs ProtonVPN mode. The last installed version is kept in `/usr/local/share/lumen` for the comparison.

LibreWolf and Debian packages are not part of a release. Running `install.sh --update` as root takes their newest versions.

These files hold the versions. Change them to make a new release:

| File | Pins |
| --- | --- |
| `locks/*.txt` | every Python library, by checksum |
| `go.tsv` | Go tools, by version and checksum of the finished program |
| `menu.tsv` | nothing; it holds the menu's categories and commands |
| `addons.tsv` | browser add-ons, by version and checksum |
| `install.sh` | theHarvester, by Git commit |

LibreWolf and Debian packages are not pinned here. They are signed, and take the newest version when you install them.

`envelode` and `stratum` are pinned to a commit newer than their latest release, because `envelode check` and `stratum compare` are not in a release yet.

## What has been tested

- The full install on Debian 13 in an Intel container. The Python and Go tools and LibreWolf were also installed on emulated arm64.
- Running the installer again: nothing is reinstalled when all is present, and a damaged tool is repaired.
- Every command in locked, ProtonVPN and simulated Tor mode. In Tor mode their connections went to the Tor port with the site name unresolved.
- The menu in a terminal, in all three modes.
- `lumen update` with test releases: approved, declined, failed, damaged, older and nothing new. Downloading a real release from GitHub has not been tried yet.
- LibreWolf in both modes on Intel: all five add-ons active, Tor proxy in use. On arm64 it was installed and started only to show its version.

Not tested yet: a real UTM VM, the Xfce desktop on screen, the real Tor and ProtonVPN networks, and searches that need a login or API key.
