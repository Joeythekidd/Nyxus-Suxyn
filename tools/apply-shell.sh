#!/usr/bin/env bash
# Copy this repo's Quickshell + Hyprland chrome onto the current user.
# Makes a timestamped backup. Does not touch greetd, initramfs, or /etc.
#
# This is the DEVELOPER / STAGING helper. The supported install on Arch is the signed [nyxus] pacman
# repository (Settings > Updates, or `sudo pacman -S nyxus-tools nyxus-settings-defaults nyxus-apps nyxus-shell`).
#
#   tools/apply-shell.sh [--preflight-only] [--user-only] [--dev]
#     --preflight-only  check this machine, change nothing
#     --user-only       stage only the user-level parts; the privileged helpers (/usr/local/libexec) and
#                       polkit actions are skipped, so the greeter, the Store and updates will not work
#     --dev             allow a tree that is not a git checkout (a copy you made by hand)
# FAIL-CLOSED (T-0007): it refuses, before changing anything, when the tree is not a git checkout (unless
# --dev), when the preflight fails, or when the privileged parts need root and it cannot get it (unless
# --user-only). It never half-applies and then prints what it could not do.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
STAMP=$(date +%Y%m%d-%H%M%S)
BAK="$HOME/.local/share/nyxus/shell-bak-$STAMP"
PREFLIGHT="$ROOT/tools/preflight-shell.sh"
TMP_QUICKSHELL="$HOME/.config/.nyxus-quickshell-$STAMP"
OLD_QUICKSHELL="$HOME/.config/.nyxus-quickshell-prev-$STAMP"

snapshot_existing() {
  mkdir -p "$BAK"
  [[ -d "$HOME/.config/quickshell" ]] && cp -a "$HOME/.config/quickshell" "$BAK/quickshell"
  [[ -d "$HOME/.config/hypr" ]] && cp -a "$HOME/.config/hypr" "$BAK/hypr"
  cat > "$BAK/RESTORE.txt" <<EOF
Nyxus Suxyn rollback snapshot
Created: $(date -Is)

Restore with:
  mkdir -p "$HOME/.config/quickshell" "$HOME/.config/hypr"
  [ -d "$BAK/quickshell" ] && cp -a "$BAK/quickshell/." "$HOME/.config/quickshell/"
  [ -d "$BAK/hypr" ] && cp -a "$BAK/hypr/." "$HOME/.config/hypr/"
  for g in gtk-3.0 gtk-4.0; do
    [ -d "$BAK/\$g" ] && cp -a "$BAK/\$g/." "$HOME/.config/\$g/"
  done
EOF
}

DEV=0; USER_ONLY=0
for _a in "$@"; do
  case "$_a" in
    --preflight-only) exec "$PREFLIGHT" ;;
    --dev) DEV=1 ;;
    --user-only) USER_ONLY=1 ;;
    -h|--help) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) printf 'apply-shell: unknown option %s (see --help)\n' "$_a" >&2; exit 2 ;;
  esac
done
refuse() { printf 'apply-shell: REFUSED: %s\nNothing was changed.\n' "$1" >&2; exit 3; }

printf 'The supported install is the signed [nyxus] repository:\n'
printf '  sudo pacman -S nyxus-tools nyxus-settings-defaults nyxus-apps nyxus-shell   (or Settings > Updates)\n'
printf 'This helper copies THIS tree onto the current user, for development and staging.\n\n'

if (( ! DEV )); then
  _top="$(git -C "$ROOT" rev-parse --show-toplevel 2>/dev/null || true)"
  [[ -n "$_top" && "$(cd "$_top" && pwd -P)" == "$(cd "$ROOT" && pwd -P)" ]] \
    || refuse "$ROOT is not a git checkout (a copy cannot say what it is). Use the [nyxus] repository, or --dev."
fi
NEED_ROOT=0; [[ -d "$ROOT/libexec" || -d "$ROOT/polkit/actions" ]] && NEED_ROOT=1
if (( NEED_ROOT && ! USER_ONLY )) && [[ "${EUID:-$(id -u)}" -ne 0 ]] && ! sudo -n true 2>/dev/null; then
  refuse "the privileged helpers (/usr/local/libexec) and polkit actions need root, and sudo needs a password.
  Run \`sudo -v\` first and try again, or pass --user-only to stage only the user-level parts
  (then the greeter cannot authenticate, the Store cannot install and updates will not run)."
fi

printf 'Nyxus Suxyn · apply shell\n'
printf '  from  %s\n' "$ROOT"
printf '  bak   %s\n' "$BAK"

"$PREFLIGHT"
snapshot_existing
printf '  snap  rollback snapshot created\n'

mkdir -p "$HOME/.config"
rm -rf "$TMP_QUICKSHELL" "$OLD_QUICKSHELL"
mkdir -p "$TMP_QUICKSHELL"
cp -a "$ROOT/quickshell/." "$TMP_QUICKSHELL/"
if [[ -d "$HOME/.config/quickshell" ]]; then
  mv "$HOME/.config/quickshell" "$OLD_QUICKSHELL"
fi
if ! mv "$TMP_QUICKSHELL" "$HOME/.config/quickshell"; then
  [[ -d "$OLD_QUICKSHELL" ]] && mv "$OLD_QUICKSHELL" "$HOME/.config/quickshell"
  printf 'failed to install quickshell config; restored previous copy\n' >&2
  exit 1
fi
rm -rf "$OLD_QUICKSHELL"
# hypr: copy conf, keep user's walls
mkdir -p "$HOME/.config/hypr"
find "$ROOT/hypr" -maxdepth 1 -type f -exec cp -a {} "$HOME/.config/hypr/" \;
if [[ -d "$ROOT/hypr/conf.d" ]]; then
  mkdir -p "$HOME/.config/hypr/conf.d"
  # USER-OWNED shards ship as empty placeholders (a source= at a missing file
  # is an error banner) but must never be replaced once they exist: the
  # Lintel's window rules and the Settings ▸ Keyboard shortcuts binds.
  for f in "$ROOT/hypr/conf.d/"* "$ROOT/hypr/conf.d/".[!.]*; do
    [[ -e $f ]] || continue
    case "${f##*/}" in
      nyxus-user-rules.conf|nyxus-user-binds.conf|nyxus-machine.conf)
        [[ -e "$HOME/.config/hypr/conf.d/${f##*/}" ]] && continue ;;
    esac
    cp -a "$f" "$HOME/.config/hypr/conf.d/"
  done
fi

# ── THE TOOLING ───────────────────────────────────────────── TRK-4131 ──
# Audit 2026-09-14: 19 of the 20 programs the shell spawns were not in
# this repository. They lived only in the bin directories of the one
# machine the build was made on, so a fresh install produced a shell that
# started, themed correctly, and then did nothing when you clicked
# brightness, files, media, backup or the updater — and never moved the
# music visualizer, because nyxus-beat-engine was missing too.
#
# The shell is only half the product. These are the other half.
if [[ -d "$ROOT/bin" ]]; then
  mkdir -p "$HOME/.local/bin"
  install -m755 "$ROOT/bin"/* "$HOME/.local/bin/"
  printf '  bin   installed %s tools to ~/.local/bin\n' \
    "$(find "$ROOT/bin" -maxdepth 1 -type f | wc -l)"
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) printf '  warn  ~/.local/bin is not on your PATH — add it or the shell cannot find these\n' >&2 ;;
  esac
fi

# ── PHONE LINK IS A CHOICE ─────────────────────────────────── Q-014 ──
# kdeconnectd ships an /etc/xdg/autostart entry that `dex --autostart` (hyprland.conf) would run on every login,
# whatever the Phone link switch says. A user-level entry with Hidden=true overrides it; the shell starts the daemon
# itself (`nyxus-phone-link start`, hyprland.conf) only when settings.json phone_link_enabled is true.
# Written only if absent: a file the user already has there is never overwritten.
_au="$HOME/.config/autostart/org.kde.kdeconnect.daemon.desktop"
if [[ ! -e "$_au" ]]; then
  mkdir -p "$HOME/.config/autostart"
  printf '[Desktop Entry]\nType=Application\nName=KDE Connect\nHidden=true\n' > "$_au"
  printf '  phone KDE Connect autostart hidden (starts only when Phone link is on)\n'
fi

# ── THE PRIVILEGED HELPERS ───────────────────────────────────────────────
# Eleven helpers belong at /usr/local/libexec: greeter authentication, the
# Store's package installs, updates, the pre-update snapshot, the system
# sound default, the welcome screen's security toggles, plus accounts,
# login configuration, parental controls, USB watching and Widevine. The
# shell calls them by absolute path because they are the privilege boundary.
#
# They were never staged by anything — they simply existed on the author's
# disk, so nothing noticed. Everywhere else the Store could not install and
# the Quickshell greeter could not check a password.
#
# This script is deliberately root-free (see the icons note below), so this
# is the one place it asks. If it cannot elevate it prints the exact command
# rather than failing silently, which is the whole family of bugs this audit
# was about.
if (( USER_ONLY )); then
  printf '  lib   privileged helpers skipped (--user-only): the greeter, the Store and updates will not work\n' >&2
elif [[ -d "$ROOT/libexec" ]]; then
  _lx=/usr/local/libexec
  _n=$(find "$ROOT/libexec" -maxdepth 1 -type f | wc -l)
  if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
    install -d "$_lx" && install -m755 "$ROOT/libexec"/* "$_lx/"
    printf '  lib   installed %s privileged helpers to %s\n' "$_n" "$_lx"
  elif sudo -n true 2>/dev/null; then
    sudo install -d "$_lx" && sudo install -m755 "$ROOT/libexec"/* "$_lx/"
    printf '  lib   installed %s privileged helpers to %s (via sudo)\n' "$_n" "$_lx"
  else
    printf '  lib   %s privileged helpers NOT installed — they need root.\n' "$_n" >&2
    printf '        Without them the greeter cannot authenticate, the Store\n' >&2
    printf '        cannot install, and updates will not run. Run:\n\n' >&2
    printf '          sudo install -d %s\n' "$_lx" >&2
    printf '          sudo install -m755 %s/libexec/* %s/\n\n' "$ROOT" "$_lx" >&2
  fi
fi

# ── THE POLKIT ACTIONS ────────────────────────────────────── WIP-631 ──
# A libexec helper is only half of the privilege boundary. The other half
# is the polkit action that authorises it: pkexec matches on the annotated
# `org.freedesktop.policykit.exec.path`, so a helper with no action is a
# helper nobody can invoke.
#
# All seventeen com.nyxus.* actions existed only on the author's disk. On
# any other machine Settings' account, firewall, backup, update, sound,
# parental, USB and Widevine controls had no action to match, and the live
# ISO's Install button had none either.
if (( USER_ONLY )); then
  printf '  pk    polkit actions skipped (--user-only)\n' >&2
elif [[ -d "$ROOT/polkit/actions" ]]; then
  _pk=/usr/share/polkit-1/actions
  _pn=$(find "$ROOT/polkit/actions" -maxdepth 1 -name '*.policy' | wc -l)
  if [[ "${EUID:-$(id -u)}" -eq 0 ]]; then
    install -d "$_pk" && install -m644 "$ROOT/polkit/actions"/*.policy "$_pk/"
    printf '  pk    installed %s polkit actions to %s\n' "$_pn" "$_pk"
  elif sudo -n true 2>/dev/null; then
    sudo install -d "$_pk" && sudo install -m644 "$ROOT/polkit/actions"/*.policy "$_pk/"
    printf '  pk    installed %s polkit actions to %s (via sudo)\n' "$_pn" "$_pk"
  else
    printf '  pk    %s polkit actions NOT installed — they need root.\n' "$_pn" >&2
    printf '        Without them every privileged Settings control is refused\n' >&2
    printf '        or asks for a root password it should not need. Run:\n\n' >&2
    printf '          sudo install -m644 %s/polkit/actions/*.policy %s/\n\n' "$ROOT" "$_pk" >&2
  fi
fi

# ── THE ICON THEME ────────────────────────────────────────── TRK-4132 ──
# The dock tile is a live shader, but the GLYPH etched into its face is
# an SVG pulled from the icon theme by Quickshell.iconPath(). 51 of those
# glyphs are Nyxus's own and exist in no other theme.
#
# NYXUS-Dark was referenced by gtk-3.0/settings.ini, gtk-4.0/settings.ini
# and the firstboot icon-cache hook — and shipped by none of them. It
# lived in /usr/share/icons on the build machine only. Everywhere else
# every Nyxus app fell back to application-x-executable.
#
# Installed per-user so no root is needed; ~/.local/share/icons wins over
# /usr/share/icons in the XDG lookup order.
if [[ -d "$ROOT/icons" ]]; then
  mkdir -p "$HOME/.local/share/icons"
  cp -a "$ROOT/icons/." "$HOME/.local/share/icons/"
  printf '  icon  installed icon theme(s) to ~/.local/share/icons\n'
  if command -v gtk-update-icon-cache >/dev/null 2>&1; then
    for theme in "$HOME/.local/share/icons"/*/; do
      [[ -f "$theme/index.theme" ]] && \
        gtk-update-icon-cache -q -f -t "$theme" 2>/dev/null || true
    done
  fi
fi

# ── SOUND THEME ───────────────────────────────────────────────────────────
# Same finding as the icons above, one layer further out. bin/nyxus-sound.sh
# resolves in this order:
#     1) ~/.local/share/sounds/nyxus/<event>.oga     (user override)
#     2) /usr/share/sounds/nyxus/<event>.oga         (system theme)
#     3) canberra-gtk-play -i <event>                (freedesktop fallback)
# and index.theme carries Inherits=freedesktop, so a missing theme never
# errors -- the desktop just plays stock sounds. Nothing in the repo installed
# it anywhere, on any path.
#
# Tier 1 is used here because it is the one this root-free script can write,
# and because it wins the lookup outright. The ISO stages tier 2 instead.
if [[ -d "$ROOT/sounds/nyxus" ]]; then
  mkdir -p "$HOME/.local/share/sounds"
  cp -a "$ROOT/sounds/nyxus" "$HOME/.local/share/sounds/"
  rm -f "$HOME/.local/share/sounds/nyxus/compose_nyxus.py"
  rm -rf "$HOME/.local/share/sounds/nyxus/__pycache__"
  printf '  snd   installed sound theme to ~/.local/share/sounds/nyxus (%s events)\n' \
    "$(find "$HOME/.local/share/sounds/nyxus" -name '*.oga' 2>/dev/null | wc -l)"
fi

# ── THE THREE CHARACTER FACES ─────────────────────────────────────────────
# Theme.qml claims these ship in the profile; no font file was tracked at all,
# and no Arch package provides them. Because Theme.qml resolves families via
# fam([...]) fallback chains, a missing face is silent -- the spray-paint
# wordmark simply becomes Inter Display.
# ~/.local/share/fonts is in fontconfig's default path, so this needs no root.
if [[ -d "$ROOT/fonts/nyxus" ]]; then
  mkdir -p "$HOME/.local/share/fonts/nyxus"
  cp -a "$ROOT/fonts/nyxus/." "$HOME/.local/share/fonts/nyxus/"
  printf '  font  installed %s character face(s) to ~/.local/share/fonts/nyxus\n' \
    "$(find "$HOME/.local/share/fonts/nyxus" -name '*.ttf' 2>/dev/null | wc -l)"
  command -v fc-cache >/dev/null 2>&1 && fc-cache -f "$HOME/.local/share/fonts" >/dev/null 2>&1 || true
fi

# ── GTK THEMING ───────────────────────────────────────────────── item 2 ──
# Audit 2026-09-16: the same finding as the tooling above, one layer out.
# 3,427 lines of GTK theming lived only in ~/.config on the build machine.
# The repository shipped settings.ini and nothing else, and nothing in
# iso-builder/, installer/ or scripts/ ever mentioned gtk.css — so the shell
# was fully themed and every GTK application inside it fell back to plain
# adw-gtk3-dark. Half a desktop, with no error to explain why.
#
# The CSS is committed now, so this makes the repo the source of truth for the
# live machine too.
for gtkdir in gtk-3.0 gtk-4.0; do
  [[ -d "$ROOT/$gtkdir" ]] || continue
  [[ -d "$HOME/.config/$gtkdir" ]] && cp -a "$HOME/.config/$gtkdir" "$BAK/$gtkdir"
  mkdir -p "$HOME/.config/$gtkdir"
  for f in "$ROOT/$gtkdir"/*; do
    [[ -f "$f" ]] || continue
    # look-override.css is REWRITTEN at runtime by Prefs.applyHyprLook() to
    # carry the current look's accent. The repo's copy is an ICE-valued
    # placeholder that exists so gtk.css's @import never dangles on a fresh
    # install; overwriting a live one would flip a MAGMA desktop's GTK accent
    # back to ICE until the next shell start. Leave an existing one alone.
    if [[ "$(basename "$f")" == "look-override.css" && -s "$HOME/.config/$gtkdir/look-override.css" ]]; then
      continue
    fi
    cp -a "$f" "$HOME/.config/$gtkdir/"
  done
  printf '  gtk   installed %s\n' "$gtkdir"
done

# ── THE REST OF THE DESKTOP ───────────────────────────────── item 2 (b) ──
# Audit 2026-09-17: the same finding as the tooling, the icons and the GTK
# CSS above — one more layer out, and the last one.
#
# `nyxus-apply-accent` rewrites 35 files when you change the accent. Ten of
# them were in this repository. The other twenty-five lived only in ~/.config
# on the build machine, so on a fresh install changing the accent silently
# repainted the shell and nothing else: rofi, dunst, swaync, the terminals,
# cava, btop and the Qt apps all kept whatever their package defaults were.
# It failed silently because `sed` on a file that does not exist is not an
# error — the switch reported success every time. That exact trap is written
# up at bin/nyxus-apply-accent:210 for an earlier instance of it.
#
# Two keybinds were dead for the same reason: Super+/ (the shortcut cheat
# sheet, which is how a new user discovers every OTHER key) ran a script that
# was never in the repo, and Super+Shift+E ran wlogout against a layout and a
# stylesheet that were never in the repo either.
#
# Paths that must be absolute get @NYXUS_HOME@ in the committed copy and are
# rewritten here. dunst, qt5ct and qt6ct do not expand ~ or $HOME in their
# config files, so carrying a literal path is the only thing those formats
# allow — and carrying the BAKER'S literal path is how this broke.
for cfgdir in ghostty rofi wlogout dunst swaync alacritty kitty cava btop qt5ct qt6ct; do
  [[ -d "$ROOT/$cfgdir" ]] || continue
  [[ -d "$HOME/.config/$cfgdir" ]] && cp -a "$HOME/.config/$cfgdir" "$BAK/$cfgdir"
  mkdir -p "$HOME/.config/$cfgdir"
  cp -a "$ROOT/$cfgdir/." "$HOME/.config/$cfgdir/"
  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    sed -i "s#@NYXUS_HOME@#${HOME}#g" "$f"
  done < <(grep -rl '@NYXUS_HOME@' "$HOME/.config/$cfgdir" 2>/dev/null || true)
  printf '  cfg   installed %s\n' "$cfgdir"
done
if grep -rq '@NYXUS_HOME@' "$HOME/.config"/{ghostty,rofi,wlogout,dunst,swaync,alacritty,kitty,cava,btop,qt5ct,qt6ct} 2>/dev/null; then
  printf '  warn  an @NYXUS_HOME@ placeholder survived installation\n' >&2
fi

printf 'done. reload:  qs ipc call nyxus reload\n'
printf 'undo:          copy %s back over ~/.config\n' "$BAK"
