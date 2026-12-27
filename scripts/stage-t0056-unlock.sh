#!/usr/bin/env bash
# stage-t0056-unlock.sh -- owner step for T-0056: the lock screen's PIN and fingerprint.
#
# THE OWNER RUNS THIS BY HAND (Rule 7). Agents only run --dry-run and the --root tests.
#
#   scripts/stage-t0056-unlock.sh --dry-run        (default) read-only: what is installed, the plan, every check
#   sudo bash scripts/stage-t0056-unlock.sh --apply
#   sudo bash scripts/stage-t0056-unlock.sh --undo
#   ... --root DIR                                  act on DIR/usr/... instead of / (tests; no root needed)
#
# Adds four NEW files, in this order (every half-way state is the plain password lock):
#   /usr/share/polkit-1/actions/com.nyxus.pin.policy    one action per verb of the helper
#   /usr/local/libexec/nyxus-pin-helper                 the root helper that keeps and checks the PIN
#   /etc/pam.d/nyxus-pin                                asked by the lock screen for a PIN only
#   /etc/pam.d/nyxus-fingerprint                        asked by the lock screen for a finger only
# and replaces ONE, if it is exactly the version hyprlock ships today (otherwise it is left alone, and that is said):
#   /etc/pam.d/hyprlock                                 the fallback lock: the password only, no wait for a reader
# It never touches system-auth, system-login, greetd, login, sudo, /etc/shadow or a password. Nothing is restarted.
#
# Run it AFTER the shell with the new Lock.qml is live. That one checks the password against system-auth, so it does not
# depend on any file here. BEFORE you trust it: keep a console signed in on Ctrl+Alt+F2, lock once, use the password.
#
# A file that is neither the expected old state nor the new version is refused before any change. If a step fails or is
# interrupted, everything is put back. --undo restores the exact previous state; nothing is deleted, the files taken out
# are kept in the state folder. A PIN that was set stays in /var/lib/nyxus-pin (root only) and does nothing without them.
# Exit: 0 done / dry run OK, 2 usage, 3 refused (nothing changed), 4 failed and put back, 5 needs a hand step.
set -euo pipefail
umask 022
PATH=/usr/bin; export PATH

# source | target | mode | sha256 to install | what the target must be now: a sha256, or absent | must | may (may = skip if other)
ITEMS=(
  "polkit/actions/com.nyxus.pin.policy|/usr/share/polkit-1/actions/com.nyxus.pin.policy|0644|29eb663bbf1ffa1473a9a4849e07e5fa7f1cbb7167781affe7d10b8d7c9e4d2f|absent|must"
  "libexec/nyxus-pin-helper|/usr/local/libexec/nyxus-pin-helper|0755|449c881443e65359e530ffedf2953d93105a8faf9f02094d54acd95f91bf2a69|absent|must"
  "etc/pam.d/nyxus-pin|/etc/pam.d/nyxus-pin|0644|83be78eb3be589c60070f848bcd029dc8e6e0bcf35c2f726c3bb21e4d356c544|absent|must"
  "etc/pam.d/nyxus-fingerprint|/etc/pam.d/nyxus-fingerprint|0644|60ba87b21ec9b569cdf7a3a4140e8d18ec54d60d6e0af7ee26f27eaabe88a980|absent|must"
  "etc/pam.d/hyprlock|/etc/pam.d/hyprlock|0644|7f19ab2ff151c9af99b7ac26894e1fe639c26eca34bb32808c7794df20e7e3ca|0be96d3381249871a918f95c5485a2b9e862ef2352f63dd3d490bee845db4729|may"
)

say() { printf '%s\n' "$*"; }
usage() { say "usage: $0 [--dry-run | --apply | --undo] [--root DIR]" >&2; exit 2; }
refuse() { say "REFUSED: $*. Nothing changed." >&2; exit 3; }
sha() { sha256sum -- "$1" | cut -d' ' -f1; }

SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
MODE=""; R=""
while (( $# )); do
  case "$1" in
    --dry-run|--apply|--undo) [[ -z "$MODE" ]] || usage; MODE="${1#--}" ;;
    --root)
      [[ -n "${2:-}" && -d "$2" && ! -L "$2" ]] || { say "--root needs an existing folder" >&2; exit 2; }
      R="$(cd "$2" && pwd -P)"
      [[ "$R" != / ]] || { say "--root / is the real system: leave --root out" >&2; exit 2; }
      shift ;;
    -h|--help) awk 'NR > 1 && !/^#/ { exit } NR > 1' "${BASH_SOURCE[0]}"; exit 0 ;;
    *) usage ;;
  esac
  shift
done
MODE="${MODE:-dry-run}"
if [[ "$MODE" != dry-run && -z "$R" && "$EUID" -ne 0 ]]; then say "run --$MODE with sudo" >&2; exit 2; fi
OWN=(); [[ "$EUID" -ne 0 ]] || OWN=(-o root -g root)
STATE="$R/var/lib/nyxus/owner-steps/t0056-unlock"

state() {   # target new old -> new | old | what is wrong
  if [[ -L "$R$1" ]]; then echo "a symlink"
  elif [[ ! -e "$R$1" ]]; then [[ "$3" == absent ]] && echo old || echo missing
  elif [[ ! -f "$R$1" ]]; then echo "not a regular file"
  else case "$(sha "$R$1")" in "$2") echo new ;; "$3") echo old ;; *) echo "a version this was not built on" ;; esac; fi
}
put() {     # file target mode sha : copy, check the COPY, then rename it into place
  local tmp="$R$2.t0056-new"
  install -m "$3" "${OWN[@]}" -T -- "$1" "$tmp" || return 1
  [[ "$(sha "$tmp")" == "$4" ]] || { rm -f -- "$tmp"; say "the copy of $1 is not the pinned file" >&2; return 1; }
  mv -fT -- "$tmp" "$R$2"
}
take_out() {  # target : out of the system, into the state folder (never deleted)
  install -d -m 0755 -- "$(dirname "$STATE/removed$1")" && mv -fT -- "$R$1" "$STATE/removed$1"
}
to_new() { put "$1" "$2" "$3" "$4"; }                                       # file target mode new
to_old() { if [[ "$3" == absent ]]; then take_out "$1"; else put "$STATE/backup$1" "$1" "$2" "$3"; fi; }   # target mode old

# ---- checks, for every mode, before anything is written ----
say "== $MODE ${R:+(root $R)}"
for d in /usr/local/libexec /usr/share/polkit-1/actions /etc/pam.d /var/lib/nyxus/owner-steps/t0056-unlock/backup/etc/pam.d \
         /var/lib/nyxus/owner-steps/t0056-unlock/removed; do
  p="$R"; IFS=/ read -r -a parts <<<"${d#/}"
  for x in "${parts[@]}"; do p+="/$x"; [[ ! -L "$p" ]] || refuse "$p is a symlink"; done
done
for d in /usr/local/libexec /usr/share/polkit-1/actions /etc/pam.d; do [[ -d "$R$d" ]] || refuse "$d is missing"; done
[[ -f "$R/etc/pam.d/system-auth" ]] || refuse "/etc/pam.d/system-auth is missing: the lock screen's password needs it"
TODO=()
for it in "${ITEMS[@]}"; do
  IFS='|' read -r src dst mode new old must <<<"$it"
  st="$(state "$dst" "$new" "$old")"
  if [[ "$st" == old && "$old" == absent ]]; then say "  $dst: not there yet"; else say "  $dst: $st"; fi
  if [[ "$MODE" != undo ]]; then
    [[ -f "$SRC/$src" && ! -L "$SRC/$src" && "$(sha "$SRC/$src")" == "$new" ]] || refuse "$src is not the reviewed file (re-pin)"
  fi
  if [[ "$st" != new && "$st" != old ]]; then
    [[ "$must" == may ]] || refuse "$dst is $st"
    say "    left alone: only the fallback lock uses it, and it goes on as it is"; continue
  fi
  bak="$STATE/backup$dst"
  if [[ -e "$bak" || -L "$bak" ]]; then
    [[ ! -L "$bak" && -f "$bak" && "$(sha "$bak")" == "$old" ]] || refuse "the backup $bak is not the previous version"
  fi
  if [[ "$MODE" == undo ]]; then
    [[ "$st" == new ]] || continue
    [[ "$old" == absent || -e "$bak" ]] || refuse "there is no backup of $dst"
    TODO=("$it" "${TODO[@]}")          # undo runs backwards: the PAM files first, the policy last
  else
    [[ "$st" == new ]] || TODO+=("$it")
  fi
done
if (( ${#TODO[@]} == 0 )); then say "nothing to do"; exit 0; fi

if [[ "$MODE" == dry-run ]]; then
  for it in "${TODO[@]}"; do
    IFS='|' read -r src dst mode new old must <<<"$it"
    if [[ "$old" == absent ]]; then say "  would add $dst (${new:0:12}, mode $mode)"
    else say "  would back up and replace $dst (${old:0:12} -> ${new:0:12}, mode $mode)"; fi
  done
  say "dry run OK: nothing changed"; exit 0
fi

# ---- apply / undo: all or nothing ----
DONE=()
put_back() {
  trap '' INT TERM HUP; trap - EXIT
  local it src dst mode new old must bad=0
  say "FAILED: putting back ${#DONE[@]} file(s)" >&2
  for it in "${DONE[@]}"; do
    IFS='|' read -r src dst mode new old must <<<"$it"
    if [[ "$MODE" == apply ]]; then
      [[ "$(state "$dst" "$new" "$old")" == old ]] || to_old "$dst" "$mode" "$old" || bad=1
    else
      [[ "$(state "$dst" "$new" "$old")" == new ]] || to_new "$STATE/replaced$dst" "$dst" "$mode" "$new" || bad=1
    fi
  done
  (( bad == 0 )) || { say "NEEDS A HAND STEP: the previous files are in $STATE" >&2; exit 5; }
  say "everything is as it was" >&2; exit 4
}
trap put_back EXIT; trap 'exit 1' INT TERM HUP
for it in "${TODO[@]}"; do
  IFS='|' read -r src dst mode new old must <<<"$it"
  keep="$STATE/backup$dst"; [[ "$MODE" == apply ]] || keep="$STATE/replaced$dst"
  if [[ "$MODE" == undo || "$old" != absent ]]; then
    install -d -m 0755 -- "$(dirname "$keep")"
    [[ -e "$keep" ]] || cp -a -T -- "$R$dst" "$keep"
  fi
  DONE=("$it" "${DONE[@]}")
  if [[ "$MODE" == apply ]]; then to_new "$SRC/$src" "$dst" "$mode" "$new"; else to_old "$dst" "$mode" "$old"; fi
  say "  $MODE: $dst"
done
for it in "${TODO[@]}"; do
  IFS='|' read -r src dst mode new old must <<<"$it"
  want=new; [[ "$MODE" == apply ]] || want=old
  [[ "$(state "$dst" "$new" "$old")" == "$want" ]]
done
trap - EXIT INT TERM HUP
if [[ "$MODE" == undo ]]; then
  aside="$STATE.undone-$(date +%Y%m%d-%H%M%S).$$"
  mv -T -- "$STATE" "$aside"; say "undo complete; the files that were taken out are kept at $aside"
else
  say "applied; undo with: sudo bash $0 --undo"
fi
