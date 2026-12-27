# Lumen phase 1: the network gate

This turns a minimal Debian 13 VM into a base image that reaches the internet only through ProtonVPN (default) or Tor.

## Install

Follow the steps in the [main README](../README.md). This part is step 3.

## Use

Log in as `user`:

| Command | Effect |
| --- | --- |
| `lumen vpn import FILE.conf` | Load the ProtonVPN file (once) |
| `lumen mode vpn` | ProtonVPN; also connects by itself at every start |
| `lumen mode tor` | Tor, for investigation work |
| `lumen lock` | Cut the network |
| `lumen status` | Current mode |
| `lumen tools` | Menu of the OSINT tools (after installing the toolkit) |
| `lumen update` | Review the newest release and install it (after installing the toolkit) |
| `lumen leaktest` | Try to break out in every mode |

Switching mode closes the programs listed in `/etc/lumen/close-on-switch`.

## Limits

- Root inside the VM can switch the lock off. That is the accepted trade-off of using one VM.
- The ProtonVPN file is stored on the VM's normal disk.
- `apt` works in ProtonVPN mode and still uses Debian's own servers.
- It adds no desktop, browser or tools. Those come from [`lumen-osint`](../lumen-osint/).

## What has been tested

Tested in an emulated Ubuntu 25.10 (x86) VM with a simulated ProtonVPN server and a private Tor network: install, restart, automatic connection, mode switching, tunnel failure, sealing, and all leak tests with a traffic recording. The leak tests also failed as they should when the firewall was opened on purpose.

It has since been installed on Debian 13 (arm64) in UTM.

Not confirmed yet: the leak tests with the real ProtonVPN and Tor networks, and `mac-capture.sh` recording live on macOS.
