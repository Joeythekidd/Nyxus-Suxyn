#!/usr/bin/env bash
# install-root-scripts.sh -- put the build source's copies of every program that
# runs as root into /usr/local/bin and /usr/local/libexec (audit S-1, 2026-12-04).
#
#   sudo scripts/install-root-scripts.sh --dry-run        # show the plan, change nothing
#   sudo scripts/install-root-scripts.sh                  # install tools/root-scripts.list
#   sudo scripts/install-root-scripts.sh --refresh-user-copies
#        also refresh every OTHER /usr/local/bin/<name> whose build copy is the
#        exact file the user already runs from ~/.local/bin (so full-path callers
#        get the same program as PATH callers); skipped if the installed copy was
#        changed in the last 7 days (someone hand-installed it: look first).
#
# Rules: a file is only replaced when it differs; the old one is kept beside it as
# <name>.bak-<stamp> (cp -a); nothing is ever deleted; lockout-class rows (`check`
# in the list: greeter / login) are never touched; every installed file is
# root:root 0755. Afterwards run tools/nyxus-rootcopy-check as the user.
set -euo pipefail

SRC="$(cd "$(dirname "$0")/.." && pwd)"
LIST="${SRC}/tools/root-scripts.list"
STAMP="$(date +%Y%m%d-%H%M%S)"
DRY=0; REFRESH=0
for a in "$@"; do
  case "$a" in
    --dry-run) DRY=1 ;;
    --refresh-user-copies) REFRESH=1 ;;
    -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
    *) echo "unknown option: $a" >&2; exit 2 ;;
  esac
done
if (( ! DRY )) && [[ "$(id -u)" -ne 0 ]]; then
  echo "run as root (sudo), or --dry-run" >&2; exit 2
fi
[[ -r "${LIST}" ]] || { echo "missing ${LIST}" >&2; exit 2; }

# The user whose ~/.local/bin is compared (only for --refresh-user-copies).
USER_HOME=""
if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != root ]]; then
  USER_HOME="$(getent passwd "${SUDO_USER}" | cut -d: -f6)"
elif [[ "$(id -u)" -ne 0 ]]; then
  USER_HOME="${HOME}"
fi

changed=0; same=0; skipped=0
declare -A LISTED=()

put() {   # $1 src  $2 dest
  local s="$1" d="$2"
  if [[ -e "$d" ]] && cmp -s "$s" "$d"; then same=$((same + 1)); return 0; fi
  if (( DRY )); then
    if [[ -e "$d" ]]; then echo "would replace $d (backup $d.bak-${STAMP})"; else echo "would add     $d"; fi
    changed=$((changed + 1)); return 0
  fi
  if [[ -e "$d" ]]; then
    cp -a -- "$d" "$d.bak-${STAMP}"
    echo "backup  $d.bak-${STAMP}"
  fi
  install -o root -g root -m 0755 -- "$s" "$d"
  echo "install $d"
  changed=$((changed + 1))
}

while read -r kind name flag _; do
  [[ -z "${kind}" || "${kind}" == \#* ]] && continue
  case "${kind}" in
    bin) dest="/usr/local/bin/${name}" ;;
    libexec) dest="/usr/local/libexec/${name}" ;;
    *) echo "bad list row: ${kind} ${name}" >&2; exit 2 ;;
  esac
  LISTED["${name}"]=1
  src="${SRC}/${kind}/${name}"
  [[ -f "${src}" ]] || { echo "MISSING in build source: ${kind}/${name}" >&2; exit 3; }
  if [[ "${flag:-}" == check ]]; then
    if ! cmp -s "${src}" "${dest}"; then
      echo "LEFT    ${dest} differs but is lockout-class (install by hand)"; skipped=$((skipped + 1))
    else same=$((same + 1)); fi
    continue
  fi
  put "${src}" "${dest}"
done < <(sed 's/#.*//' "${LIST}")

if (( REFRESH )); then
  [[ -n "${USER_HOME}" ]] || { echo "--refresh-user-copies needs sudo from the user (SUDO_USER)" >&2; exit 2; }
  now="$(date +%s)"
  for d in /usr/local/bin/*; do
    name="${d##*/}"
    [[ -f "$d" && ! -L "$d" ]] || continue
    [[ "${name}" == *.bak* || "${name}" == *.pre-* ]] && continue
    [[ -n "${LISTED[${name}]:-}" ]] && continue
    case "${name}" in   # login / greeter / lock guard: lockout-class, never refreshed here
      *greet*|*lock-guard*|nyxus-enable-qs-greeter) cmp -s "${SRC}/bin/${name}" "$d" 2>/dev/null \
          || { echo "LEFT    $d (lockout-class: greeter/login, install by hand)"; skipped=$((skipped + 1)); }
        continue ;;
    esac
    s="${SRC}/bin/${name}"; u="${USER_HOME}/.local/bin/${name}"
    [[ -f "$s" && -f "$u" ]] || continue
    cmp -s "$s" "$d" && continue
    if ! cmp -s "$s" "$u"; then
      echo "LEFT    $d (the ~/.local/bin copy is not the build copy: decide which is current)"
      skipped=$((skipped + 1)); continue
    fi
    if (( now - $(stat -c %Y "$d") < 7 * 86400 )); then
      echo "LEFT    $d (changed in the last 7 days: someone installed it by hand)"
      skipped=$((skipped + 1)); continue
    fi
    put "$s" "$d"
  done
fi

echo "done: ${changed} $( (( DRY )) && echo 'to change' || echo changed ), ${same} already current, ${skipped} left"
