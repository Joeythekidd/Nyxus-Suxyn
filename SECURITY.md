# Security Policy

## Scope

Nyxus Suxyn is a Linux desktop distribution: Quickshell configuration,
Hyprland configuration, the `nyxus-*` tooling, privileged helpers, an ISO
builder, and documentation.

Most of it is user-level and requests no root at all. The parts that do are
small, named, and listed here:

- `libexec/` — 18 helpers installed to `/usr/local/libexec`, most of them run
  as root by design. They are the privilege boundary. Among them: `nyxus-greet-auth` (the
  greeter's PAM conversation), `nyxus-pkg-helper` (the Store's package
  installs), `nyxus-update-helper`, `nyxus-backup-helper`,
  `nyxus-sound-system-default`, and `nyxus-welcome-helper` (the welcome
  screen's firewall/AppArmor/DNS toggles). They are world-readable on
  purpose — a privilege boundary nobody can read is not one you can trust.
- `iso-builder/` — builds a bootable image. It runs as root when baking, and
  it is not part of installing or using the desktop.
- `tools/nyxus-pin-gtk-greeter` and `tools/nyxus-repair-at-root` — explicitly
  sudo-guarded, machine-specific login recovery. Deliberately kept out of
  `bin/`, which installs wholesale into every user's `~/.local/bin`.

## What this repository does to a system

- `tools/apply-shell.sh` copies `quickshell/`, `hypr/`, `gtk-3.0/`,
  `gtk-4.0/`, `ghostty/` and the other per-app config trees into the
  **current user's** `~/.config`, after a timestamped backup. It does not
  touch `/etc`, greetd, initramfs, or the boot chain. It asks for root in
  exactly one place — installing `libexec/` to `/usr/local/libexec` — and if
  it cannot elevate it prints the command rather than continuing silently.
- `docs/get.sh` clones this repository over HTTPS and runs a read-only
  pre-flight diagnostic. It changes nothing outside the clone.
- Runtime helpers (`quickshell/*-io.py`, `hypr/scripts/*.sh`) read and write
  state under `~/.config/nyxus`, `~/.local/share/nyxus`, and `~/.cache/nyxus`.
- Session locking authenticates through PAM via `hyprlock` / the Quickshell
  lock surface; no credentials are stored, logged, or transmitted by anything
  in this repository.

## Reporting a vulnerability

This is a personal project maintained by one person. If you believe you have
found a security issue — for example a script that writes outside the paths
listed above, a shell-injection vector in a helper, or a lock-screen
weakness — please **do not** open a public issue with exploit details.

Instead, open a
[GitHub security advisory](https://github.com/Joeythekidd/Nyxus-Suxyn/security/advisories/new)
(privately visible to the maintainer) or open an issue that says only that a
security concern exists and asks for a private contact channel.

There is no formal SLA. Reports are read and answered on a best-effort
basis. Please include the file and line, the observed behavior, and the
impact you believe is possible.

## Out of scope

- Issues that require an already-compromised local account.
- The machine-specific recovery helpers being able to modify the system when
  run with `sudo` — that is their documented purpose; they are interactive,
  verbose about what they restore, and never run by the install path.
- Vulnerabilities in upstream dependencies (Hyprland, Quickshell, PipeWire,
  Qt, …). Report those to their respective projects.

## Supply-chain notes

- No build step in this repository downloads or executes third-party code at
  install time. `get.sh` fetches only this repository over HTTPS from
  GitHub.
- `.gitignore` excludes common secret material (`*.pem`, `id_rsa*`,
  `github_pat_*`, `*token*`, `.env`) so credentials are not committed by
  accident.
