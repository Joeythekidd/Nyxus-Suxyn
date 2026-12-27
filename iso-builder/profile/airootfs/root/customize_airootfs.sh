#!/usr/bin/env bash
# mkarchiso runs this in a chroot of the image after the packages are installed, then deletes it from the image. A step
# that exits 1 here stops the bake. (archiso 92 does this and warns that a later version will not. Until 2026-12-20 this
# header said the file was not run; the bake log of the 2026.12.19 image shows that it was.) More leak guards are in
# iso-builder/build-iso.sh and iso-builder/bake-refuse.sh, which read the staged files before mkarchiso starts.
# Nyxus Suxyn airootfs customize (runs inside the mkarchiso work root).
# HARD RULES — this hook must never copy the baker's machine into the stick:
#   - no /etc/mkinitcpio.conf.d/20-nyxus-hardware.conf
#   - no eDP-1 1920x1200@165 as an active monitor line
#   - no account of the baker, no baker hostname, no Wi-Fi secrets, no lat/lon
#   - no localmodconfig / firmware strip
set -euo pipefail

say() { printf '[customize] %s\n' "$*"; }

if [[ -e /etc/mkinitcpio.conf.d/20-nyxus-hardware.conf ]]; then
  say "FATAL: 20-nyxus-hardware.conf is install-time only — removing from live root"
  rm -f /etc/mkinitcpio.conf.d/20-nyxus-hardware.conf
fi

# Two rules that need no name: the host name is the image's own, and the only person's account is `nyx`.
if [[ -e /etc/hostname ]] && [[ "$(tr -d '[:space:]' < /etc/hostname)" != suxyn ]]; then
  say "FATAL: hostname is not suxyn (leaked from the baker?)"
  exit 1
fi

if awk -F: '$3 >= 1000 && $3 < 60000 && $1 != "nyx" { found = 1 } END { exit !found }' /etc/passwd; then
  say "FATAL: an account other than nyx exists on the stick"
  exit 1
fi

if [[ -d /etc/NetworkManager/system-connections ]] && \
   compgen -G '/etc/NetworkManager/system-connections/*' >/dev/null 2>&1; then
  say "FATAL: Wi-Fi/system-connections leaked into the image"
  exit 1
fi

# The baker's weather location is not checked here: it would have to be written here. build-iso.sh looks for it in the
# staged image, from the baker's private list (iso-builder/bake-refuse.sh).

# Live user groups (sysusers + usermod: packages create audio/video after overlay).
if id nyx >/dev/null 2>&1; then
  # no `input`: it reads every keystroke; seat ACLs cover the devices (sec-udev)
  for g in wheel audio video network storage lp scanner optical rfkill sys users; do
    getent group "${g}" >/dev/null 2>&1 && usermod -aG "${g}" nyx || true
  done

  # systemd-sysusers creates `nyx` with a LOCKED password (`!*`), which no
  # password can ever satisfy. Several files in this repo already state that
  # "the live account is nyx:nyx" — polkit-1/rules.d/49-nyxus-calamares.rules
  # says so in its own header — but nothing ever set it, so that claim was
  # false on every image baked so far. Set it for real.
  # LIVE-ONLY: sudoers.d/99-nyxus-live and the greetd autologin block are
  # both removed by Calamares, and nyxus-remove-live-user deletes this
  # account entirely unless the installed user is also named nyx.
  if echo 'nyx:nyx' | chpasswd; then
    say "live user nyx password set"
  else
    say "FATAL: could not set the live user password; the stick would be unloggable"
    exit 1
  fi
  passwd -u nyx >/dev/null 2>&1 || true

  mkdir -p /home/nyx
  if [[ -d /etc/skel ]]; then
    cp -a /etc/skel/. /home/nyx/ 2>/dev/null || true
  fi
  chown -R nyx:nyx /home/nyx
fi

# Generic monitors on the stick, even if skel was restaged from the repo.
mon=/etc/skel/.config/hypr/nyxus-monitors.conf
if [[ -f "${mon}" ]]; then
  # The file itself is the profile's (build-iso.sh puts it there); this only refuses one that names a screen.
  if grep -E '^[[:space:]]*monitor[[:space:]]*=' "${mon}" | grep -qvE '^[[:space:]]*monitor[[:space:]]*=[[:space:]]*,'; then
    say "FATAL: ${mon} names one computer's screen"
    exit 1
  fi
  if [[ -f /home/nyx/.config/hypr/nyxus-monitors.conf ]]; then
    cp -a "${mon}" /home/nyx/.config/hypr/nyxus-monitors.conf
    chown nyx:nyx /home/nyx/.config/hypr/nyxus-monitors.conf
  fi
fi

if [[ -f /etc/locale.gen ]]; then
  locale-gen || true
fi

systemctl enable NetworkManager.service || true
systemctl enable bluetooth.service || true
systemctl enable chronyd.service || true
systemctl enable greetd.service || true

# nyxus-greeter exports XDG_CACHE_HOME=/var/cache/regreet and writes three
# things there: the seeded login background, the per-panel regreet.css it
# generates from the DRM mode, and wlroots' shader cache. The directory was
# never created and /var/cache is root-owned 0755, so the greeter (uid 955)
# could not create it either. Every one of those writes failed silently and
# ReGreet rendered as an unstyled white GTK card — which is exactly what an
# evaluator sees the moment the Quickshell greeter falls through.
# Verified on the 2026-09-17 image: `ls /var/cache/regreet` -> No such file.
if getent passwd greeter >/dev/null 2>&1; then
  install -d -m 0755 -o greeter -g greeter /var/cache/regreet
  say "created /var/cache/regreet for the greeter"
else
  say "FATAL: greeter account missing; greetd cannot run"
  exit 1
fi
systemctl enable nyxus-firstboot.service || true
systemctl set-default graphical.target || true

# Live ISO must not enable systemd-timesyncd next to chrony.
systemctl disable systemd-timesyncd.service >/dev/null 2>&1 || true

chmod 0755 /usr/local/bin/nyxus-* /usr/local/sbin/nyxus-* 2>/dev/null || true
chmod 0755 /etc/nyxus-firstboot.d/*.sh 2>/dev/null || true

say "customize complete (generic live root)"
