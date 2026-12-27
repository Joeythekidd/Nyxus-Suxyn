# Security Policy

## Report a problem

This is a personal project, maintained by one person. If you think you have found a security problem, please **do not** write the
details in a public issue. Use one of these instead:

- e-mail to **Nyxus.Suxyn@gmail.com**, or
- a [GitHub security advisory](https://github.com/Joeythekidd/Nyxus-Suxyn/security/advisories/new), which only the maintainer sees.

Say which version you have (Settings > About), the file and line if you know them, what you did, what happened and what somebody
could do with it. There is no fixed answer time.

## Which versions get repairs

The newest one. Repairs come as updates through Settings > Updates.

**You have version 1.0?** Its Nyxus updates were switched off, so nothing reaches it until you switch them on:
[`docs/UPGRADING.md`](docs/UPGRADING.md). On a computer installed from a 1.0 image every program could read the files that hold
the scrambled passwords. Update, and then change the password of every account. The same page has the commands.

## What runs with administrator rights

Most of Nyxus runs as you, and asks for nothing. The parts that do more are small, and each has one job:

- **The helpers in `libexec/`.** They are installed to `/usr/local/libexec` and run as root: packages, updates, backups, accounts,
  the firewall, the sign-in screen and so on. Everybody can read them, on purpose.
- **The rules in `polkit/actions/`.** They say who may start which job. Nearly every job asks for the administrator password each
  time. No password is asked, while you sit at the computer, for brightness, keyboard light, power profile and fan mode, or for
  reading, checking and removing your own lock screen PIN. Setting a PIN asks for your own password.
- **The image build in `iso-builder/`.** It runs as root on the computer that bakes an image. It is not part of the desktop.
- **`tools/nyxus-repair-at-root`.** A repair tool for the sign-in screen that you start yourself with `sudo`. It is not installed
  with the desktop.

## What is protected, and how

- **Packages.** The package manager refuses a package from a repository without a valid signature. That holds for Arch's packages and for
  those of Nyxus, whose key has the fingerprint `7537EEED1D9FCC210A36B3866E39E1D8D3AE8D40`
  ([`packaging/keys/`](packaging/keys/FINGERPRINT)). The image is signed with the same key: [`docs/ISO.md`](docs/ISO.md#verifying-a-download).
- **Passwords.** Signing in and unlocking go through PAM. Nyxus does not store, log or send your password. The optional PIN is kept as a
  salted scrypt hash in a folder that only root can open.
- **Screen capture and typing.** Hyprland asks before a program that is not on its list copies the screen or types through a
  virtual keyboard. This is one layer, not a wall: a program can start another one that is on the list.
- **The rest.** The firewall and AppArmor are on. What each part does, and what it cannot do, is in
  [`docs/SECURITY-V2.md`](docs/SECURITY-V2.md), [`docs/SHIELD-DAEMON.md`](docs/SHIELD-DAEMON.md) and
  [`docs/SECURE-BOOT.md`](docs/SECURE-BOOT.md).

## What the scripts in this repository do to a system

- `tools/apply-shell.sh` lays the desktop over an Arch system that you already have. It writes to your `~/.config`, `~/.local` and
  to `/usr/local/libexec` and `/usr/share/polkit-1/actions`. What it replaces it copies first. It does not touch the sign-in screen,
  the start-up files or the boot menu. When it needs root and cannot get it, it stops before it changes anything.
- `docs/get.sh` fetches one release of this repository, and accepts it only when its tag is signed with the key above. It then runs
  a check of your computer that changes nothing.

## Not a security problem of this project

- Something that needs an account that is already taken over.
- The repair tools changing the system when you run them with `sudo`. That is what they are for.
- A hole in a program that Nyxus only uses (Hyprland, Quickshell, Qt, PipeWire and others). Please report it to that project. If Nyxus
  makes it worse, do tell us.
