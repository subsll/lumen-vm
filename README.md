![The lumen tools menu on the Lumen VM desktop, with ProtonVPN on](docs/desktop.png)

# Lumen VM

Scripts that turn a fresh Debian 13 virtual machine into a disposable machine for OSINT investigations.

- **Network lock:** the VM reaches the internet only through ProtonVPN or Tor. If the connection drops, nothing leaves the VM.
- **Tools:** 25 command-line OSINT tools at pinned versions with a menu to start them, and LibreWolf with eight add-ons.
- **Clones:** build one base VM, then clone it for each investigation and delete the clone afterwards.

It is made for [UTM](https://mac.getutm.app/) on a Mac with an M-series chip.

> **Status: early.** Do not use a VM for real work until both leak tests in step 7 pass on your own machine. See [What has been tested](#what-has-been-tested).

## What is in this repository

| Folder | What it does | Needed? |
| --- | --- | --- |
| [`lumen-phase1/`](lumen-phase1/) | The network lock, the `lumen` command and the leak tests | Yes, install first |
| [`lumen-osint/`](lumen-osint/) | OSINT tools, LibreWolf and a small Xfce desktop | Yes, install second |
| [`lumen-indicator/`](lumen-indicator/) | Top bar icons: the VPN/Tor switch, and Traces to wipe the browsers or the user folder | Optional, GNOME only |
| [`lumen-app/`](lumen-app/) | The [Lumen](https://github.com/subsll/Lumen) app for cases, encrypted evidence and page captures | Optional |

## Before you start

You need:

- a Mac with UTM and about 40 GB of free disk space
- a ProtonVPN account
- a new, empty VM. **Never run these scripts on a computer you use for anything else.** They remove software, replace the network setup and take away `sudo`.

Choose a desktop now, because it changes steps 2 and 5:

| | Xfce (recommended) | GNOME |
| --- | --- | --- |
| Installed by | the toolkit, in step 5 | the Debian installer, in step 2 |
| Extra software | little | much more |
| Lumen icons in the top bar | no | yes |

## 1. Create the VM

1. Download the **arm64** network installer from [debian.org](https://www.debian.org/distrib/netinst). It must be Debian 13.
2. In UTM, choose **Create a New Virtual Machine > Virtualize > Linux**. Leave Apple Virtualization off and pick the image. Give it 4 GB of memory and a 32 GB disk.
3. Before the first start, open the VM's settings:
   - **Network:** Shared Network, one network card only.
   - **Sharing:** clipboard off, directory sharing off.
   - Remove the sound device and turn USB sharing off.
4. In UTM's own settings, turn on **Regenerate MAC addresses on clone** and **Do not save VM screenshot to disk**.

## 2. Install Debian

Start the VM and follow the installer. These answers matter:

- **Root password:** set one. You need it for all maintenance.
- **Full name and username:** enter `user` for both. A real name would end up in file paths and in every clone.
- **Keyboard:** pick the layout of your Mac, otherwise your passwords may not match later.
- **Software selection:**
  - For Xfce, untick everything except **standard system utilities**.
  - For GNOME, leave **Debian desktop environment** and **GNOME** ticked too.

After the restart, log in as `root` at the text `login:` prompt. GNOME shows a graphical login screen that refuses root, so press Ctrl+Option+F3 (with Fn on a MacBook) to get the text prompt.

## 3. Install the network lock

The VM still has normal internet access at this point, so it can download this repository. Do this as `root`:

```
apt-get update && apt-get install -y wget ca-certificates
cd /root
wget -O lumen.tar.gz https://github.com/subsll/lumen-vm/archive/HEAD.tar.gz
mkdir lumen-vm
tar xzf lumen.tar.gz -C lumen-vm --strip-components=1
bash lumen-vm/lumen-phase1/install.sh
```

Wait for `Done. Restart the VM now`, then run:

```
systemctl reboot
```

From now on the VM has no internet until you load a ProtonVPN file, and it can't reach your Mac.

## 4. Connect ProtonVPN

1. On your Mac, sign in at [account.protonvpn.com](https://account.protonvpn.com), open **Downloads > WireGuard configuration** and create a file for **Linux**. It contains a private key, so never share it or add it to a repository.
2. With the VM running, send the file in from Terminal on your Mac. Use the VM's name from the list and your own file name:

   ```
   utm=/Applications/UTM.app/Contents/MacOS/utmctl
   $utm list
   $utm file push "VM NAME" /home/user/proton.conf < ~/Downloads/YOUR-FILE.conf
   ```

   Click **Allow** if macOS asks whether Terminal may control UTM.
3. In the VM, log in as `user` and run:

   ```
   lumen vpn import ~/proton.conf
   lumen mode vpn
   lumen status
   ```

   It asks for the password of `user`. The status should say `mode: vpn` and `tunnel: up`. If it doesn't, stop here.

## 5. Install the tools

Stay in ProtonVPN mode. Become root with `su -`, including the dash, then run:

```
bash /root/lumen-vm/lumen-osint/install.sh
```

This takes roughly 15 minutes plus downloads, and needs 10 GB of free disk space. It installs the Xfce desktop, or skips that if you already have GNOME. If the install is interrupted, run the same command again: it keeps what is already there and repairs the rest.

When it is done, type `exit`. With Xfce, run `startx` as `user` to open the desktop. Then run `lumen tools` for a menu of everything that was installed.

Don't open LibreWolf in this base VM. Its profile would be copied into every clone.

## 6. Optional extras

### The top bar icons (GNOME only)

As root (`su -`):

```
bash /root/lumen-vm/lumen-indicator/install.sh
```

Log out and back in. The icon next to the sound icon shows the network state, and its menu switches between ProtonVPN and Tor.

The **Traces** menu beside it has two actions. **Wipe browsers** deletes everything LibreWolf stored. **Wipe user folder** deletes everything in the home folder, including reports, stratum cases and exported cases, and returns you to the login screen. Neither can be undone, and neither replaces deleting the clone after a case. See the [icons README](lumen-indicator/README.md#traces).

![The top bar icon with its menu open, showing that Tor is on](docs/top-bar.png)

### The Lumen app

[Lumen](https://github.com/subsll/Lumen) keeps cases, encrypted evidence and page captures, at `http://localhost:8080` inside the VM. It runs in Docker with its own limited account, so the network lock applies to it too. It needs 8 GB of free disk space.

In ProtonVPN mode, as root (`su -`):

```
bash /root/lumen-vm/lumen-app/install.sh
```

Building it can take 20 minutes. If the folder doesn't exist because you installed an older version, run `lumen update` first. Then remove `/root/lumen-vm` and download the repository again with the lines from step 3, without the last one.

Start it only in clones, with `lumen-app start`. It refuses to start in the base VM, because every clone would then share the same encryption key. If you installed Lumen inside a clone, run `lumen-app allow` there as root first, and don't clone that VM again. The [app README](lumen-app/README.md) explains captures in each network mode.

## 7. Test for leaks

Test on a **clone**. Starting Tor in the base VM would leave traces that link later clones to each other.

1. Shut the base VM down, clone it in UTM, and note the clone's MAC address under **Network**.
2. On your Mac, download this repository. With the clone still off, run this in the repository's folder:

   ```
   bash lumen-phase1/mac-capture.sh -m CLONE_MAC -v ~/Downloads/YOUR-FILE.conf
   ```

3. Start the clone, log in as `user` and run `lumen leaktest`. It takes a few minutes.
4. Press Ctrl-C in the Mac window.

**Both the VM and the Mac must report a pass.** A relay that joined Tor in the last hour can show up as `UNEXPECTED`, so run the capture once more before you worry.

When both pass, turn on **Isolate Guest from Host** in the VM's network settings as extra protection, and test again.

## 8. Seal the base VM and clone it

In the base VM, as root (`su -`):

```
lumen-gate seal
```

This removes Tor state, the ProtonVPN file, logs and machine IDs, then powers the VM off. From then on, for each investigation:

1. Clone the base VM in UTM and start the clone.
2. Send in a ProtonVPN file and load it, as in step 4. You can skip this if the case only uses Tor.
3. Run `lumen mode tor` and do your work.
4. Copy out what you need to keep, then delete the clone. **If you used the Lumen app, export every case first.** The evidence and the key to it exist only in that clone.

Start the base VM only to maintain it, and seal it again afterwards.

## Everyday commands

Run these as `user`:

| Command | Effect |
| --- | --- |
| `lumen status` | Show the current mode |
| `lumen mode tor` | Use Tor, for investigation work |
| `lumen mode vpn` | Use ProtonVPN, for setup and updates |
| `lumen lock` | Cut the network |
| `lumen vpn import FILE` | Load a ProtonVPN file |
| `lumen leaktest` | Run the leak tests |
| `lumen tools` | Pick a tool from a menu and start it |
| `lumen update` | Show what changed in the newest release, and install it if you approve |
| `lumen-app start` | Start the Lumen app, if you installed it. `stop` and `status` work too |
| `osint-tools` | List the installed tools and the modes they work in |
| `librewolf` | Open the browser, with a separate profile for each mode |

Switching modes closes your browsers and every OSINT tool that uses the network.

## Installed tools

The menu in `lumen tools` uses these categories:

| Category | Tools |
| --- | --- |
| People and usernames | sherlock, maigret, user-scanner |
| Email and Google accounts | [envelode](https://github.com/subsll/envelode), ghunt, user-scanner, hunter, and the websites IPQualityScore and APIVoid for email reputation |
| Social media | instaloader (Instagram), twscrape (X) |
| Domains and websites | [subsoil](https://github.com/subsll/subsoil), subfinder, amass, dnsx, httpx, dnstwist, theHarvester, whois, shodan, gdns, builtwith, [recon-ng](https://github.com/lanmaster53/recon-ng) |
| Code repositories | trufflehog, gitrob, gitleaks, and repo-clone to download a repository |
| Web archives | gau, waymore |
| Video and image downloads | yt-dlp, gallery-dl |
| Files and metadata | exiftool, mat2, mediainfo, [metacairn](https://github.com/subsll/metacairn), tesseract, pdfinfo, pdftotext |
| Image search | Websites: TinEye, Google Lens, Yandex Images, Bing Visual Search |
| AI detection | exiftool (reads AI labels without uploading), and the websites Content Credentials, SynthID Detector, Hive, Sightengine, AI or Not |
| Hashes and encodings | recognize, built on [Ciphey](https://github.com/bee-san/Ciphey) and [Name-That-Hash](https://github.com/bee-san/Name-That-Hash) |
| Cases and evidence | [stratum](https://github.com/subsll/stratum), and [Lumen](https://github.com/subsll/Lumen) if you installed `lumen-app` |
| Browser | librewolf |

amass, dnsx and theHarvester work only in ProtonVPN mode. They need direct DNS and would wrongly report "nothing found" through Tor, so they refuse to start there. For the same reason, subsoil runs only with `--passive` and envelode only with `--no-dns` in Tor mode.

trufflehog never logs in with the keys it finds, unless you add `--verify`. gitrob needs a GitHub or GitLab token, which links the search to that account.

**LibreWolf add-ons:** uBlock Origin, Multi-Account Containers, SingleFile, Search by Image, FoxyRecon, [HackBar V2](https://addons.mozilla.org/firefox/addon/hackbar-free/), [xIFr](https://addons.mozilla.org/firefox/addon/xifr/) (EXIF viewer) and Lumen Highlighter.

HackBar opens in the developer tools (F12). It is made to attack websites, so use it only on sites you have permission to test. xIFr works from the right-click menu of an image.

Lumen Highlighter marks your own keywords on every page you open. Click its toolbar button to add keywords, see how often each one appears and jump between them. Lists can be exported and imported in another clone; each network mode has its own. It sends nothing anywhere, but a website that looks for it can see which of your keywords are highlighted on its own pages.

Use these tools only where you are allowed to, and follow the law and the terms of the sites you search.

## Updating

Nothing updates itself. In the base VM, in ProtonVPN mode, run:

```
lumen update
```

It asks for the root password, downloads the newest [release](https://github.com/subsll/lumen-vm/releases) and shows every changed line compared with what you have. Nothing is installed until you type `yes`. Use `lumen update --diff` to only look. If the network lock changed, restart the VM and run the leak tests on a clone again. Then seal the base VM.

`lumen tools` tells you when a newer release is out, with a link to it. It asks GitHub at most once a day, only in ProtonVPN mode and only in the VM where Lumen was installed. Clones never ask: UTM gives them a new machine ID, so they no longer match. To turn it off in the base VM too, run `touch /etc/lumen/no-update-notice` as root.

The diff shows new version numbers and checksums of the tools, not the tools' own code. For Go tools it also prints links to their code changes on GitHub.

LibreWolf and Debian packages are not part of a release. To take their newest versions, run `bash /usr/local/share/lumen/src/lumen-osint/install.sh --update` as root.

**To publish an update,** commit it and create a release with a higher number, for example `gh release create v1.1.0 --generate-notes`. The [toolkit README](lumen-osint/README.md#update) says where each version is pinned.

## Troubleshooting

| Problem | Fix |
| --- | --- |
| `Permission denied` when starting `install.sh` | Start it with `bash`, as in the steps above. |
| `user is not in the sudoers file` | Expected. Use `su -` and the root password. |
| `usermod`, `systemctl` or another command is not found as root | You used plain `su`. Type `exit`, then use `su -`. |
| The correct root password is refused | The graphical login screen doesn't accept root. Use the text prompt from step 2. |
| `Device 'drive…' not found` when the VM starts | Usually a leftover CD drive. Shut the VM down, open **Edit > Drives** and remove the empty CD/ISO entry. **Don't remove the main disk.** |
| `the network is locked` | Run `lumen mode vpn` or `lumen mode tor`. |
| `ProtonVPN did not answer` | The file may have expired. Create a new one and repeat step 4. |
| The keyboard types the wrong characters | As root, run `dpkg-reconfigure keyboard-configuration`, then restart. |
| The screen looks blurry | Shut the VM down and turn on **Retina Mode** under **Edit > Display**. In GNOME, set the scale to 200%. It makes the VM slower. |

## Limits

- Anyone with root inside the VM can switch the network lock off. Malware that gains root could too.
- The ProtonVPN file is stored unencrypted on the VM's disk.
- Your internet provider can see that you use Tor, but not what you visit.
- Add-ons make LibreWolf stand out from other browsers. Use Tor Browser when blending in matters.

## What has been tested

- **In UTM on an M-series Mac, with Debian 13 and GNOME:** the network lock, the toolkit and the top bar icon install, the tool menu opens, and the VM connects through ProtonVPN.
- **In simulated setups:** the network lock, mode switching, dropped connections and leak tests, with a simulated ProtonVPN server and a private Tor network.
- **In Debian 13 containers:** the full toolkit install on Intel, running it again, repairing damaged tools, the tool menu in all three modes, and `lumen update` with test releases. The command-line tools and LibreWolf were also installed on emulated arm64.
- **The Traces menu:** both wipes, in an emulated Debian 13 VM with GNOME on Intel. Not yet in UTM.
- **The Lumen app:** installed in a Debian 13 container and started in an emulated Debian 13 VM, both on Intel, with stand-ins for ProtonVPN and Tor.

**Not confirmed yet:** installing a real release with `lumen update`, the Lumen app in UTM, the leak tests in UTM with the real ProtonVPN and Tor networks, switching to the real Tor network, searches that need a login or API key, the Xfce desktop on screen, and these steps from start to finish on one new VM.

## Licence

The scripts in this repository are under the [MIT licence](LICENSE). The tools, add-ons and packages they download have their own licences.
