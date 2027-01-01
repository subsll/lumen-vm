# Lumen OSINT tools and LibreWolf

Installs 30 command-line tools with a menu (`lumen tools`), LibreWolf with eight add-ons, and a small Xfce desktop on the phase 1 base image.
Python tools each get their own virtual environment in `/opt/lumen-osint/venv`; no Docker.

## Install

Follow the steps in the [main README](../README.md). This part is step 5.

## Use

`lumen tools` opens a menu: choose a category, a tool and what to do, and it asks for the rest. It shows the network mode and marks what cannot run in it. Run it as the investigator, in the folder where downloads and reports should go. `lumen-tools` does the same.

`osint-tools` lists everything with its version and the modes it works in. Type the tool's name to run it. Each command:

- refuses to start when the network is locked;
- goes through Tor by itself in Tor mode, on a separate Tor port per group of tools;
- is closed when you change mode.

`stratum`, `metacairn`, `gitleaks` and `recognize` never use the network. They work in every mode and are not closed when you switch.

In Tor mode `subsoil` runs only with `--passive` and `envelode` only with `--no-dns`, because the rest of what they do needs direct DNS.

For code repositories, `trufflehog` and `gitrob` search online, and `repo-clone` (Git) downloads a repository for `gitleaks` to scan. Three things differ from the tools' own behaviour:

- `trufflehog` normally tests each key it finds by logging in with it, which can warn the owner and may be illegal. Here it only does that if you add `--verify`.
- `gitleaks` ignores a `.gitleaks.toml` in the scanned folder, because the owner could use it to hide leaks. It still obeys a `.gitleaksignore` file there.
- `gitrob` keeps the repositories it scans in memory instead of on disk, because its old Git library has a known hole when writing files.

`gitrob` needs a GitHub or GitLab token, which links the search to that account. Its results page works only inside the VM.

`amass`, `dnsx` and `theHarvester` need direct DNS. Through Tor they would wrongly report "nothing found", so they refuse to run there.

`gdns` looks up DNS records through Google's public DNS over HTTPS, so it also works in Tor mode. Google sees the names you look up. `hunter` (hunter.io) and `builtwith` need an API key, which links the searches to that account; save it with `hunter key` or `builtwith key`. BuiltWith's free API only counts technologies, so the menu also opens the website, which names them. These three are small clients in `files/lookup`.

`recon-ng` starts with its usage reporting, version check and module downloads switched off. Its 92 modules are pinned to a Git commit. Left out are the modules that attack websites and those that need extra libraries, such as Censys. It names itself as Firefox to websites instead of as Recon-ng. Many modules are from 2019 to 2021, so some of the services they use no longer exist. In Tor mode its modules that look up DNS directly fail with a DNS error; use `gdns` there.

`firstload` saves the first response of a web address as HTML without following
redirects. A page that loads and then sends you to a sign-in page from JavaScript is
saved in full, because no browser is involved and nothing is followed. A real HTTP
redirect is saved as the first response (usually an empty body) and the target is
shown instead; add `--follow` to save the page it redirects to. The metadata
(`--json` or `--meta`) records the status, headers, redirect chain and SHA-256.

`recognize` says what an unknown text is, such as a hash, base64 or XOR, and decodes it if it can. Start it without a text and paste the text when it asks. `recognize --search=FILE` decodes the encoded parts of a log or email. Its limits:

- Many hashes look alike. 32 hexadecimal characters can be MD5, MD4 or NTLM, so it lists them all.
- A hash cannot be decoded. It only recognizes hashes of well-known words, such as `password`.
- It finds XOR when the result is readable text and the key is short compared with the text. It misses XOR on numbers, programs and images.
- Properly encrypted data looks random, and it says so.

The menu categories "Image search" and "AI detection" open websites in LibreWolf, after a warning that the website receives what you upload. In Tor mode they can ask for a captcha or refuse to work. AI detectors are often wrong, both ways: use them as a hint, never as proof. "Look for AI labels in a file" reads the file inside the VM and uploads nothing, but labels are easily removed or faked, so finding none proves nothing.

`librewolf` opens a separate profile per mode: dark theme in Tor mode, light in ProtonVPN mode. Only the add-ons in this package can be installed. Mozilla's signature check is off, because Lumen Highlighter is our own and not signed; the other add-ons are checked against the checksums in `addons.tsv` instead.

## Update

Nothing updates itself; the tools' own update checks are off where they can be switched off. (Sherlock, GHunt and Waymore still ask GitHub for the newest version number when run.) `lumen update` fetches the newest release of [lumen-vm](https://github.com/subsll/lumen-vm), shows what changed and installs it only after you type `yes`. `lumen update --diff` only shows the changes. It asks for the root password and needs ProtonVPN mode. The last installed version is kept in `/usr/local/share/lumen` for the comparison.

`lumen tools` tells you when a newer release is out, with a link to it. It asks GitHub at most once a day, only in ProtonVPN mode and only in the VM where Lumen was installed. Clones never ask: UTM gives them a new machine ID, so they no longer match. To turn it off in the base VM too, run `touch /etc/lumen/no-update-notice` as root.

LibreWolf and Debian packages are not part of a release. Running `install.sh --update` as root takes their newest versions.

These files hold the versions. Change them to make a new release:

| File | Pins |
| --- | --- |
| `locks/*.txt` | every Python library, by checksum |
| `go.tsv` | Go tools, by version or Git commit, and checksum of the finished program |
| `menu.tsv` | nothing; it holds the menu's categories, commands and websites |
| `addons.tsv` | browser add-ons, by version and checksum |
| `highlighter/` | nothing; it is the source of Lumen Highlighter, which the installer packs |
| `install.sh` | theHarvester, recon-ng and its modules, by Git commit |

LibreWolf and Debian packages are not pinned here. They are signed, and take the newest version when you install them.

`gitrob` comes from the [GitLab Red Team's version](https://gitlab.com/gitlab-com/gl-security/security-operations/redteam/redteam-public/tools/gitrob), because the [original](https://github.com/michenriksen/gitrob) is archived. That version has not changed since 2022 either.

`envelode` and `stratum` are pinned to a commit newer than their latest release, because `envelode check` and `stratum compare` are not in a release yet.

## What has been tested

- The full install on Debian 13 in an Intel container. The Python and Go tools and LibreWolf were also installed on emulated arm64.
- Running the installer again: nothing is reinstalled when all is present, and a damaged tool is repaired.
- Every command in locked, ProtonVPN and simulated Tor mode. In Tor mode their connections went to the Tor port with the site name unresolved.
- The menu in a terminal, in all three modes.
- `recognize` with samples: hashes, encodings, XOR with short and longer keys, random data, files and logs. Also installed and run on emulated arm64.
- Opening the image search and AI websites from the menu, with a stand-in for LibreWolf. The websites themselves were not tested, and not over Tor.
- `gdns`, `hunter`, `builtwith` and `recon-ng` in simulated Tor mode, with stand-ins for the services. The real services were not tried. `recon-ng` was also started on emulated arm64.
- `lumen update` with test releases: approved, declined, failed, damaged, older and nothing new. Downloading a real release from GitHub has not been tried yet.
- The update notice with a stand-in for GitHub, in all three modes and in a simulated clone. Not yet in UTM.
- `gitrob`, `gitleaks`, `trufflehog` and `repo-clone` on a public test repository in simulated Tor mode. GitHub's account search was replaced by a stand-in, so a search with a real token has not been tried.
- LibreWolf in both modes on Intel: all eight add-ons active, Tor proxy in use. On arm64 it was installed and started only to show its version.

Not tested yet: a real UTM VM, the Xfce desktop on screen, the real Tor and ProtonVPN networks, and searches that need a login or API key.
