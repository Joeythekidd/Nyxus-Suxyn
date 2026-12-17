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
#   sudo scripts/install-root-scripts.sh --drifted
#        also install every row of tools/root-drift.list decided `install`
#        (S04-17: root-owned namesakes that drifted from the build source;
#        `leave` rows are never touched). Combine with --dry-run to see the plan.
#   ROOT=<dir> ... (tests only, never as real root): every installed path is
#        prefixed with <dir>; ownership is left as it is.
#
# Rules: a file is only replaced when it differs; the old one is kept beside it as
# <name>.bak-<stamp> (cp -a); nothing is ever deleted; lockout-class rows (`check`
# in the list: greeter / login) are never touched; every installed file is
# root:root 0755. Afterwards run tools/nyxus-rootcopy-check as the user.
set -euo pipefail

SRC="$(cd "$(dirname "$0")/.." && pwd)"
LIST="${SRC}/tools/root-scripts.list"
STAMP="$(date +%Y%m%d-%H%M%S)"
DRIFT_LIST="${SRC}/tools/root-drift.list"
DRY=0; REFRESH=0; DRIFTED=0
ROOT="${ROOT:-}"
for a in "$@"; do
  case "$a" in
    --dry-run) DRY=1 ;;
    --refresh-user-copies) REFRESH=1 ;;
    --drifted) DRIFTED=1 ;;
    -h|--help) sed -n '2,23p' "$0"; exit 0 ;;
    *) echo "unknown option: $a" >&2; exit 2 ;;
  esac
done
if [[ -n "${ROOT}" ]]; then
  # test mode: refused for real root in the initial user namespace
  if [[ "$(id -u)" -eq 0 && "$(readlink /proc/self/ns/user)" == "$(readlink /proc/1/ns/user 2>/dev/null)" ]]; then
    echo "ROOT= is for tests only; refused as real root" >&2; exit 2
  fi
  [[ -d "${ROOT}" ]] || { echo "ROOT=${ROOT} is not a folder" >&2; exit 2; }
elif (( ! DRY )) && [[ "$(id -u)" -ne 0 ]]; then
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

put() {   # $1 src  $2 dest (a real path; ROOT is added here)
  local s="$1" d="${ROOT}$2"
  # A symlink is never "already current", even when it points at an identical
  # file: the point is that root must run a root-owned FILE (AUD-016).
  if [[ ! -L "$d" && -e "$d" ]] && cmp -s "$s" "$d"; then same=$((same + 1)); return 0; fi
  if (( DRY )); then
    if [[ -L "$d" ]]; then echo "would replace $2 (a symlink to $(readlink "$d"); kept as $2.bak-${STAMP})"
    elif [[ -e "$d" ]]; then echo "would replace $2 (backup $2.bak-${STAMP})"; else echo "would add     $2"; fi
    changed=$((changed + 1)); return 0
  fi
  if [[ -L "$d" ]]; then
    # install(1) would write THROUGH the link into the user's own file: move the
    # link itself aside (it is the backup), then put a real file in its place
    mv -n -- "$d" "$d.bak-${STAMP}"
    [[ -L "$d" ]] && { echo "could not move the link $2 aside" >&2; exit 4; }
    echo "backup  $2.bak-${STAMP} (the symlink)"
  elif [[ -e "$d" ]]; then
    cp -a -- "$d" "$d.bak-${STAMP}"
    echo "backup  $2.bak-${STAMP}"
  fi
  if [[ -n "${ROOT}" ]]; then
    install -m 0755 -- "$s" "$d"
  else
    install -o root -g root -m 0755 -- "$s" "$d"
  fi
  echo "install $2"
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
    if ! cmp -s "${src}" "${ROOT}${dest}"; then
      echo "LEFT    ${dest} differs but is lockout-class (install by hand)"; skipped=$((skipped + 1))
    else same=$((same + 1)); fi
    continue
  fi
  put "${src}" "${dest}"
done < <(sed 's/#.*//' "${LIST}")

if (( DRIFTED )); then
  [[ -r "${DRIFT_LIST}" ]] || { echo "missing ${DRIFT_LIST}" >&2; exit 2; }
  while read -r kind name decision _; do
    [[ -z "${kind}" ]] && continue
    case "${kind}" in
      bin) dest="/usr/local/bin/${name}" ;;
      libexec) dest="/usr/local/libexec/${name}" ;;
      *) echo "bad drift row: ${kind} ${name}" >&2; exit 2 ;;
    esac
    [[ -n "${LISTED[${name}]:-}" ]] && { echo "drift row ${name} is also in root-scripts.list" >&2; exit 2; }
    if [[ "${decision}" != install ]]; then
      cmp -s "${SRC}/${kind}/${name}" "${ROOT}${dest}" \
        || { echo "LEFT    ${dest} (root-drift.list: leave)"; skipped=$((skipped + 1)); }
      continue
    fi
    src="${SRC}/${kind}/${name}"
    [[ -f "${src}" ]] || { echo "MISSING in build source: ${kind}/${name}" >&2; exit 3; }
    case "${name}" in   # belt and braces: the list can never send a login program through here (*greet* covers nyxus-enable-qs-greeter)
      *greet*|*lock-guard*|*loginscreen*|nyxus-session-start)
        echo "refused: ${name} is lockout-class" >&2; exit 2 ;;
    esac
    put "${src}" "${dest}"
  done < <(sed 's/#.*//' "${DRIFT_LIST}")
fi

if (( REFRESH )); then
  [[ -n "${USER_HOME}" ]] || { echo "--refresh-user-copies needs sudo from the user (SUDO_USER)" >&2; exit 2; }
  now="$(date +%s)"
  declare -A LEAVE=()
  if [[ -r "${DRIFT_LIST}" ]]; then
    while read -r k n dec _; do [[ "${dec:-}" == leave ]] && LEAVE["$n"]=1; done < <(sed 's/#.*//' "${DRIFT_LIST}")
  fi
  for rd in "${ROOT}"/usr/local/bin/*; do
    d="${rd#"${ROOT}"}"
    name="${d##*/}"
    [[ -f "$rd" && ! -L "$rd" ]] || continue
    [[ "${name}" == *.bak* || "${name}" == *.pre-* ]] && continue
    [[ -n "${LISTED[${name}]:-}" ]] && continue
    [[ -n "${LEAVE[${name}]:-}" ]] && continue
    case "${name}" in   # login / greeter / lock guard: lockout-class, never refreshed here (*greet* covers nyxus-enable-qs-greeter)
      *greet*|*lock-guard*|*loginscreen*|nyxus-session-start) cmp -s "${SRC}/bin/${name}" "$rd" 2>/dev/null \
          || { echo "LEFT    $d (lockout-class: greeter/login, install by hand)"; skipped=$((skipped + 1)); }
        continue ;;
    esac
    s="${SRC}/bin/${name}"; u="${USER_HOME}/.local/bin/${name}"
    [[ -f "$s" && -f "$u" ]] || continue
    cmp -s "$s" "$rd" && continue
    if ! cmp -s "$s" "$u"; then
      echo "LEFT    $d (the ~/.local/bin copy is not the build copy: decide which is current)"
      skipped=$((skipped + 1)); continue
    fi
    if (( now - $(stat -c %Y "$rd") < 7 * 86400 )); then
      echo "LEFT    $d (changed in the last 7 days: someone installed it by hand)"
      skipped=$((skipped + 1)); continue
    fi
    put "$s" "$d"
  done
fi

echo "done: ${changed} $( (( DRY )) && echo 'to change' || echo changed ), ${same} already current, ${skipped} left"
