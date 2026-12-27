#!/usr/bin/env bash
# stage-wave6c-hwcaps.sh -- owner step for W3-13 (T-0106): brightness, keyboard light, power profile and fan stop
# asking for a password; every other hardware verb keeps asking; no general root tool is left in Hardware.
#
# THE OWNER RUNS THIS BY HAND (Rule 7). Agents only run --dry-run and the --root tests.
#
#   scripts/stage-wave6c-hwcaps.sh --dry-run        (default) read-only: what is installed, the plan, every check
#   sudo bash scripts/stage-wave6c-hwcaps.sh --apply
#   sudo bash scripts/stage-wave6c-hwcaps.sh --undo
#   ... --root DIR                                  act on DIR/usr/... instead of / (tests; no root needed)
#
# Replaces exactly three files, in this order, each sha256-pinned both ways (what is there now, what goes in):
#   /usr/local/libexec/nyxus-hwcaps-root                    the root helper, verb first (still takes the old spelling)
#   /usr/share/polkit-1/actions/com.nyxus.hwcaps.policy     one action per verb
#   /usr/local/bin/nyxus-hwcaps                             calls the helper verb first
# In this order every half-way state works. polkit picks the policy up by itself; nothing is restarted.
# Run it BEFORE the shell with the new quickshell/hardware-io.py goes live: that one needs the new helper for
# processor boost and for ending another user's process.
#
# A file that is neither the known old version nor the new one is refused before any change. If a step fails or is
# interrupted, the files already replaced are put back. --undo restores the exact previous files and moves the backup
# folder aside (it is never deleted).
# Exit: 0 done / dry run OK, 2 usage, 3 refused (nothing changed), 4 failed and put back, 5 needs a hand step.
set -euo pipefail
umask 022
PATH=/usr/bin; export PATH

# source | target | mode | sha256 to install | sha256 the target must have now
ITEMS=(
  "libexec/nyxus-hwcaps-root|/usr/local/libexec/nyxus-hwcaps-root|0755|331ded39870be335a5f7209c4fe54bd6daa26c64e01edaadf61de470a9e88f7b|f4c7507873a8b4f2c64ab32a3c56c660d937c80730839bb0fef842f4c917144a"
  "polkit/actions/com.nyxus.hwcaps.policy|/usr/share/polkit-1/actions/com.nyxus.hwcaps.policy|0644|e69702d04779c7cc33eb9deecd0933a8299dc549cdd23c9c3a688a4aec6ca10b|77e4469ee020023e8a2bef187b7462e4f8a786b7e3d62430b67b67e8f8862638"
  "bin/nyxus-hwcaps|/usr/local/bin/nyxus-hwcaps|0755|74ff90b4627e0f5f2f3eb84a21d7eee6cd68a0df21e7fcc00e2ec359b6c1f41f|1195f532fc6728f3385e2fe6f5c347e0006297ed7b2038d0ac3f32ed92a69e96"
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
STATE="$R/var/lib/nyxus/owner-steps/wave6c-hwcaps"

state() {   # target new old -> new | old | what is wrong
  if [[ -L "$R$1" ]]; then echo "a symlink"; elif [[ ! -e "$R$1" ]]; then echo missing
  elif [[ ! -f "$R$1" ]]; then echo "not a regular file"
  else case "$(sha "$R$1")" in "$2") echo new ;; "$3") echo old ;; *) echo "a version this was not built on" ;; esac; fi
}
put() {     # file target mode sha : copy, check the COPY, then rename it into place
  local tmp="$R$2.wave6c-new"
  install -m "$3" "${OWN[@]}" -T -- "$1" "$tmp" || return 1
  [[ "$(sha "$tmp")" == "$4" ]] || { rm -f -- "$tmp"; say "the copy of $1 is not the pinned file" >&2; return 1; }
  mv -fT -- "$tmp" "$R$2"
}

# ---- checks, for every mode, before anything is written ----
say "== $MODE ${R:+(root $R)}"
for d in /usr/local/libexec /usr/share/polkit-1/actions /usr/local/bin /var/lib/nyxus/owner-steps/wave6c-hwcaps/backup; do
  p="$R"; IFS=/ read -r -a parts <<<"${d#/}"
  for x in "${parts[@]}"; do p+="/$x"; [[ ! -L "$p" ]] || refuse "$p is a symlink"; done
done
TODO=()
for it in "${ITEMS[@]}"; do
  IFS='|' read -r src dst mode new old <<<"$it"
  st="$(state "$dst" "$new" "$old")"
  say "  $dst: $st"
  [[ "$st" == new || "$st" == old ]] || refuse "$dst is $st"
  bak="$STATE/backup$dst"
  if [[ -e "$bak" || -L "$bak" ]]; then
    [[ ! -L "$bak" && -f "$bak" && "$(sha "$bak")" == "$old" ]] || refuse "the backup $bak is not the previous version"
  fi
  if [[ "$MODE" == undo ]]; then
    [[ "$st" == new ]] || continue
    [[ -e "$bak" ]] || refuse "there is no backup of $dst"
    TODO=("$it" "${TODO[@]}")          # undo runs backwards: the caller first, the helper last
  else
    [[ -f "$SRC/$src" && ! -L "$SRC/$src" && "$(sha "$SRC/$src")" == "$new" ]] || refuse "$src is not the reviewed file (re-pin)"
    [[ "$st" == new ]] || TODO+=("$it")
  fi
done
if (( ${#TODO[@]} == 0 )); then say "nothing to do"; exit 0; fi

if [[ "$MODE" == dry-run ]]; then
  for it in "${TODO[@]}"; do
    IFS='|' read -r src dst mode new old <<<"$it"
    say "  would back up and replace $dst (${old:0:12} -> ${new:0:12}, mode $mode)"
  done
  say "dry run OK: nothing changed"; exit 0
fi

# ---- apply / undo: all or nothing ----
DONE=()
put_back() {
  trap '' INT TERM HUP; trap - EXIT
  local it src dst mode new old bad=0
  say "FAILED: putting back ${#DONE[@]} file(s)" >&2
  for it in "${DONE[@]}"; do
    IFS='|' read -r src dst mode new old <<<"$it"
    if [[ "$MODE" == apply ]]; then
      [[ "$(state "$dst" "$new" "$old")" == old ]] || put "$STATE/backup$dst" "$dst" "$mode" "$old" || bad=1
    else
      [[ "$(state "$dst" "$new" "$old")" == new ]] || put "$STATE/replaced$dst" "$dst" "$mode" "$new" || bad=1
    fi
  done
  (( bad == 0 )) || { say "NEEDS A HAND STEP: the previous files are in $STATE" >&2; exit 5; }
  say "every file is as it was" >&2; exit 4
}
trap put_back EXIT; trap 'exit 1' INT TERM HUP
for it in "${TODO[@]}"; do
  IFS='|' read -r src dst mode new old <<<"$it"
  if [[ "$MODE" == apply ]]; then
    keep="$STATE/backup$dst"; from="$SRC/$src"; want="$new"
  else
    keep="$STATE/replaced$dst"; from="$STATE/backup$dst"; want="$old"
  fi
  install -d -m 0755 -- "$(dirname "$keep")"
  [[ -e "$keep" ]] || cp -a -T -- "$R$dst" "$keep"
  DONE=("$it" "${DONE[@]}")
  put "$from" "$dst" "$mode" "$want"
  say "  $MODE: $dst"
done
for it in "${ITEMS[@]}"; do
  IFS='|' read -r src dst mode new old <<<"$it"
  want=new; [[ "$MODE" == apply ]] || want=old
  [[ "$(state "$dst" "$new" "$old")" == "$want" ]]
done
trap - EXIT INT TERM HUP
if [[ "$MODE" == undo ]]; then
  aside="$STATE.undone-$(date +%Y%m%d-%H%M%S).$$"
  mv -T -- "$STATE" "$aside"; say "undo complete; the backup folder is kept at $aside"
else
  say "applied; undo with: sudo bash $0 --undo"
fi
