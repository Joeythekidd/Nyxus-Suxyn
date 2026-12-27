# Security in Nyxus v2: twelve layers, measured

`nyxus-shield` reads how well this computer is protected and says so in plain words, with one number. The same report is
shown in three places: **Settings > Security**, **Settings > Privacy** and the **Ctrl+Alt+Del** screen.

This page has three parts: what is measured, what is *not* covered, and what is proposed for the v2.0 image. The
proposals are **not applied**. They touch system files, so the owner decides on them in a separate ticket.

## The rules it keeps

- **It only reads.** It runs as an ordinary user, asks for no password and never becomes root. The programs it may
  start are a fixed list in its source, with the only verbs it may use; anything else raises an error.
- **It never guesses.** What cannot be read without root is reported as "could not be checked". That layer shows WARN,
  is marked `verified: false`, and gets half its points. It is not shown as fine, and not as broken.
- **It never changes the system.** `lockdown --plan` and `stage-hardening` write files for you to read. Nothing in them
  happens until you run them as root yourself.

## Commands

| Command | What you get |
|---|---|
| `nyxus-shield status [--json]` | score, grade, twelve layers with evidence and steps |
| `nyxus-shield ports [--json]` | every listening socket, its program, and who can reach it |
| `nyxus-shield lockdown --status [--json]` | which Travel / Lockdown measures are in place |
| `nyxus-shield lockdown --plan [--json] [--out FILE]` | the reversible lockdown script |
| `nyxus-shield stage-hardening --out DIR` | the hardening bundle, with `apply.sh` |

## The score

Each layer is worth its weight. HARDENED earns all of it, WARN a part, EXPOSED little or nothing. The sum is rounded
down, so 100 means every layer is complete.

| Grade | A+ | A | B | C | D | F |
|---|---|---|---|---|---|---|
| From | 97 | 90 | 80 | 70 | 60 | 0 |

A+ is never given while a layer is EXPOSED. The number compares this computer with itself over time. It is not a
certificate, and two computers with the same score can have different gaps: read the layers.

## The twelve layers

| # | Layer | Weight | HARDENED when | EXPOSED when |
|---|---|---|---|---|
| 1 | Firewall | 14 | firewalld, ufw or nftables runs and refuses inbound by default, in the zone of each network | none runs, or a zone lets everything in |
| 2 | App confinement | 10 | AppArmor is on in the kernel and profiles are enforced | AppArmor is off |
| 3 | Disk encryption | 14 | the disk the system runs from is on LUKS2, and swap is not in the clear | that disk is not encrypted |
| 4 | Secure Boot | 8 | on, and the firmware is out of Setup Mode | the computer starts in the old BIOS way |
| 5 | Kernel hardening | 10 | all nine kernel settings below are set | fewer than two thirds are |
| 6 | Open ports | 10 | nothing unexpected listens beyond this computer | an unexpected program does, and the firewall lets it in |
| 7 | Remote login | 8 | sshd is off, or takes keys only and never root | a password is enough, or root may sign in with one |
| 8 | Private lookups | 6 | DNS over TLS is always used | lookups go out in the clear |
| 9 | USB and Thunderbolt | 5 | USBGuard asks about new devices and the IOMMU is on | neither, or Thunderbolt has no protection |
| 10 | Signed packages | 6 | every source must be signed (`Required`) | a source is never checked, or trusts any key |
| 11 | Camera, mic and screen | 3 | nothing is using them now | the camera is open in another user's program |
| 12 | Auto-lock and rollback | 6 | locks by itself within an hour, before sleep and on lid close, with a restore point under 7 days old | it does not lock by itself, nor before sleep |

### What each layer cannot tell you

1. **Firewall.** It reads the firewall's files and whether the service runs, not the rules loaded in the kernel (that
   needs root). Rules added by hand and never saved are not seen.
2. **App confinement.** Without root the count comes from the profile files. A confined program is only as confined as
   its profile is strict, and most desktop programs have no profile.
3. **Disk encryption.** It protects a computer that is *off*. On, or asleep, the key is in memory. An encrypted USB
   drive does not count: only the disk the system runs from.
4. **Secure Boot.** The initramfs is not signed. See `SECURE-BOOT.md` for what that leaves open.
5. **Kernel hardening.** These settings make an attack harder. They do not fix a kernel bug: updates do.
6. **Open ports.** A program belonging to another user is named by its service, or not at all. A UDP port that is gone
   half a second later, or that a browser opened for a call, is not reported as a service.
7. **Remote login.** It reads sshd's files. `sudo sshd -T` is the last word. Another remote tool (a VPN's own SSH, a
   remote desktop) is not SSH and is only seen under Open ports.
8. **Private lookups.** The server you use (Quad9) still sees the lookups, and the network still sees which addresses
   you connect to. A browser with its own DNS setting goes its own way.
9. **USB and Thunderbolt.** A device that was allowed once can still turn bad.
10. **Signed packages.** A signature proves who built a package, not that it is harmless. The AUR is not signed.
11. **Camera, mic and screen.** It is a moment, not a history. It sees what goes through PipeWire or opens the camera
    device; a program running as root can hide. A lens cover cannot be talked out of it.
12. **Auto-lock and rollback.** A restore point is on the same disk. It is not a backup.

## Travel / Lockdown Mode

For a hotel, an airport, a conference. Settings > Privacy shows the five measures, which of them already stand, and the
whole script. It can copy the script or save it; it cannot run it.

```
nyxus-shield lockdown --plan --out ~/lockdown.sh
bash ~/lockdown.sh                  # says what it would do, changes nothing
sudo bash ~/lockdown.sh --apply
sudo bash ~/lockdown.sh --undo      # every file and service as it was
```

1. Refuses every new inbound connection, in an nftables table of its own. Your firewall is not touched. **This includes
   SSH, Phone link and file sharing.** An open session stays open.
2. Bluetooth off. Bluetooth keyboards and mice stop working.
3. Discovery and casting off (avahi, cups-browsed).
4. Lookups to Quad9 over TLS or not at all. **A Wi-Fi sign-in page may not open:** undo, sign in, apply again.
5. Closing the lid sleeps, and the script checks that your session locks before sleep.

It stays on after a restart, until `--undo`. The state from before is kept in `/var/lib/nyxus/shield-lockdown`, and is
renamed after an undo, never deleted.

---

## Proposed for the v2.0 image (`[LOCK: SYSTEM]`: owner approval needed)

Nothing in this part is in the tree. `nyxus-shield stage-hardening --out DIR` writes exactly these files, so what is
reviewed is what would ship. Target folder in the source: `iso-builder/profile/airootfs`.

### P1. Kernel settings: `/etc/sysctl.d/90-nyxus-hardening.conf`

```
kernel.kptr_restrict = 1
kernel.dmesg_restrict = 1
kernel.yama.ptrace_scope = 1
kernel.unprivileged_bpf_disabled = 2
net.ipv4.conf.all.rp_filter = 2
net.ipv4.tcp_syncookies = 1
fs.protected_symlinks = 1
fs.protected_hardlinks = 1
kernel.kexec_load_disabled = 1
```

| Risk | Detail |
|---|---|
| `dmesg` needs root | a support script that reads it as a user has to change |
| `gdb -p` needs root | starting a program *under* a debugger still works |
| one-way | `kexec_load_disabled` cannot be switched back until a restart. `unprivileged_bpf_disabled = 1` would be too, which is why it is 2 |
| `rp_filter` is 2, not 1 | strict mode breaks a VPN, or Wi-Fi and cable at once |

**Recommended: yes.** Low risk, and it takes effect at the next start.

### P2. Firewall: keep firewalld, do not add a second one

The image already ships firewalld with the Nyxus zones, and the installer switches it on. It already refuses inbound by
default. The strict nftables rules in the bundle are for a computer *without* firewalld or ufw (`apply.sh` leaves them
out when one runs). Two firewalls at once only make it hard to find out why something does not connect.

If the owner wants plain nftables instead, these are the rules (`nftables/nyxus-strict.nft`):

```
table inet nyxus_strict {
  chain input {
    type filter hook input priority filter; policy drop;
    ct state established,related accept
    ct state invalid drop
    iif "lo" accept
    meta l4proto { icmp, ipv6-icmp } limit rate 20/second accept
    udp sport 67 udp dport 68 accept
    udp sport 547 udp dport 546 accept
    limit rate 5/minute log prefix "nyxus_strict drop: "
  }
  chain forward { type filter hook forward priority filter; policy drop; }
}
```

That choice would also need changes to Settings > Firewall, Phone link and `nyxus-listeners-check`, which all speak
firewalld. **Recommended: keep firewalld.**

### P3. AppArmor

The installer already switches AppArmor on (`nyxus-secure apply firewall=on apparmor=on`). Proposed on top:

- set to enforce, where the profile is installed: `avahi-daemon`, `dnsmasq`, `fusermount3`, `ping`. The list is
  `apparmor/enforce.list`; a profile that is not there is skipped.
- run the browser and the PDF viewer with a profile in **complain** mode for one release, read the log, then enforce.

**Recommended: the short list now, the browser later.** A wrong browser profile breaks downloads and screen sharing.

### P4. Encrypted lookups: `/etc/systemd/resolved.conf.d/90-nyxus-dot.conf`

```
[Resolve]
DNS=
DNS=9.9.9.9#dns.quad9.net 149.112.112.112#dns.quad9.net 2620:fe::fe#dns.quad9.net
FallbackDNS=
Domains=~.
DNSOverTLS=yes
LLMNR=no
MulticastDNS=no
```

`nyxus-doh` writes a file that sorts later, so a person's own choice in Settings still wins.

| Risk | Detail |
|---|---|
| sign-in pages on public Wi-Fi | may not open while this is on. Needs a visible "allow for this network" first |
| home names (`printer.home`) | the router's own names stop resolving |
| one company sees the lookups | Quad9 instead of the internet provider. This is a choice to make for people, so it should be asked at first run |

**Recommended: not silently.** Ask in the first-run set-up, with the switch on.

### P5. Kernel lockdown and signed modules

`lockdown=integrity` on the kernel command line stops even root from changing the running kernel.

| Risk | Detail |
|---|---|
| **unsigned modules do not load** | the NVIDIA driver is built on the computer by DKMS. Without a key that signs it, the screen stays black |
| **no hibernation** | the kernel refuses it under lockdown |
| some tools stop | reading MSRs, raw `/dev/mem`, some fan and undervolt tools |

**Recommended: not in v2.0.** It should follow Secure Boot with the person's own keys: `nyxus-secureboot` signs the DKMS
modules first, then lockdown is offered, and hibernation is hidden while it is on.

### P6. Remote login, lid and avahi

- `/etc/ssh/sshd_config.d/10-nyxus-keyonly.conf`: `PasswordAuthentication no`, `KbdInteractiveAuthentication no`,
  `PermitEmptyPasswords no`, `PermitRootLogin no`. sshd stays off. **Recommended: yes**, for new installations only: on
  an update it would lock out somebody who signs in with a password.
- `/etc/systemd/logind.conf.d/90-nyxus-lid.conf`: the lid sleeps on battery and on the charger. **Recommended: check
  against the image's present lid settings first**, a closed laptop on an external screen would now sleep.
- `/etc/systemd/system/avahi-daemon.service.d/50-nyxus-sandbox.conf`: `ProtectHome`, `PrivateTmp`,
  `ProtectKernelTunables`, `ProtectKernelModules`, `ProtectControlGroups`, `MemoryDenyWriteExecute`. **Recommended: yes.**

### Before any of it ships

1. A fresh install in a VM: starts, signs in, sound, Wi-Fi, printing, Phone link, screen sharing.
2. The same on a computer with NVIDIA, with a restart, sleep and hibernation.
3. `nyxus-shield status` before and after. Only the layers meant to change may change.
4. `apply.sh --undo` on an installed system, and every file compared with the one from before.

What has been tested so far: `--dry-run`, `--apply` and `--undo` of both scripts in a scratch folder with stand-ins for
the system's tools, and both nftables files loaded in a private network namespace. **No script has been applied to a
real system yet.**

## Known gaps

- What the tool says (titles, reasons, steps) is English only. The pages' own buttons are translated.
- The layer cards, the ports list and the lockdown plan are not in the Settings search yet.
- The score is not kept over time, so there is no history to look back on.
