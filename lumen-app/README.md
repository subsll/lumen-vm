# Lumen app

Adds [Lumen](https://github.com/subsll/Lumen), the case and evidence app, to the Lumen VM: cases, encrypted evidence, page captures and a chain of custody, at `http://localhost:8080` inside the VM. Optional.

It runs in Docker inside the VM. Docker needs only Debian's Linux kernel, so it works in UTM without nested virtualization.

## Install

You need Lumen VM v1.3.0 or newer, 8 GB of free disk space and ProtonVPN mode. In the base VM, as root (`su -`):

```
bash lumen-app/install.sh
```

It builds the app from the commit in `versions.env`. Running it again is safe. Seal the base VM afterwards.

## Use

Start the app in a clone, as `user`:

| Command | Effect |
| --- | --- |
| `lumen-app start` | Start it, then open `http://localhost:8080` in LibreWolf |
| `lumen-app stop` | Stop it. Cases stay in the VM |
| `lumen-app status` | Show if it is running |
| `lumen-app allow` | As root: let the app start in a VM that was recorded as the base VM. See below |

It does not start by itself. Without `lumen-app allow`, it starts only in a clone, because the vault key is made at the first start and every clone of a VM would get the same one.

**Export each case before you delete a clone.** The evidence and the key to it exist only in that clone.

### The app refuses to start

In the base VM this is normal: make a clone and start the app there.

It also happens in a VM that you cloned first and installed Lumen in afterwards, because that VM was recorded as the base VM, and when the update notice was turned off with `echo off > /etc/lumen/base-vm`. To use the app in that VM, run this as root (`su -`):

```
lumen-app allow
```

It asks for confirmation. **Don't clone the VM afterwards:** every clone would hold the same vault key and the cases in it. Never run it in a base VM that you still want to clone.

## Page captures and the network mode

| Mode | Captures |
| --- | --- |
| ProtonVPN | Work, with all DNS records |
| Tor | Work, `.onion` addresses too, on a Tor port that no other tool uses |
| Locked | Fail. You can still open and export evidence |

After a mode change, captures need a few seconds. A capture that is running at that moment fails.

In Tor mode, a capture's record differs in two ways:

- The remote IP address is `10.200.200.1`, the VM's own Tor gateway, not the website's.
- Tor can look up only addresses. Other DNS records (TXT, MX, NS and so on) show `NOTIMP`, which means "not asked", not "none exist".

AI summaries, breach checks and the collector for monitors do not work in Tor mode. They would link the case to an account or server of yours. Security keys need USB sharing, which the VM setup turns off.

## How it fits the network lock

Docker normally runs as root and rewrites the firewall. Here it does neither:

- Docker's own services are switched off for good. The app has a separate Docker that runs as `lumenapp`, an account without rights.
- That Docker has its own private network. The VM sees its traffic as that of an ordinary program, so the lock applies to it and no lock file is changed.
- `user` can start and stop the app, but cannot use Docker or read the vault key.

As with the rest of the VM, anyone with root can get around this.

## Update

Change `LUMEN_COMMIT`, or an image, in `versions.env` and run `install.sh` again. ExifTool comes from Alpine's signed packages and is not pinned.

## What has been tested

- The install in a Debian 13 container on Intel, and starting the app in an emulated Debian 13 VM with Debian's own kernel, 4 GB of memory and phase 1's kernel settings.
- Captures with phase 1's own firewall rules and a stand-in for ProtonVPN, Tor and the websites. They worked in ProtonVPN and Tor mode and failed when locked. Direct connections from a container were blocked in Tor and locked mode, and nothing left through the VM's real network card.
- Restarting, a crash of Docker, the permissions of `user`, and opening the app in LibreWolf in both modes.
- The base images exist for arm64, and the Go services compile for it.

Not tested yet: UTM on an M-series Mac, the real ProtonVPN and Tor networks, and `lumen leaktest` with the app running. ExifTool was installed from Debian instead of Alpine in the test.
