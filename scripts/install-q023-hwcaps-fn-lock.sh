#!/usr/bin/env bash
# install-q023-hwcaps-fn-lock.sh -- Q-023 (Settings > Hardware > Function keys): put the
# Fn-lock-capable hardware helpers live, BOTH halves together, with one undo.
#
#   scripts/install-q023-hwcaps-fn-lock.sh --dry-run          # show the plan, change nothing (no root needed)
#   sudo scripts/install-q023-hwcaps-fn-lock.sh               # install
#   sudo scripts/install-q023-hwcaps-fn-lock.sh --undo        # put the exact previous files back
#   ... --root DIR                                            # act on DIR/usr/local/... instead of / (fake-root test)
#
# What it installs (from this build source, sha256-pinned below):
#   libexec/nyxus-hwcaps-root -> /usr/local/libexec/nyxus-hwcaps-root   (root helper, first)
#   bin/nyxus-hwcaps          -> /usr/local/bin/nyxus-hwcaps            (user-side probe/writer)
# Both are the 11-27 hardened design (the user side hands root work to the root-owned helper
# through the exact-path polkit action com.nyxus.hwcaps.helper and never runs pkexec on itself)
# plus the fn-lock target. The polkit policy is NOT changed.
#
# Refuses, changing nothing, unless each live file is EXACTLY the hardened version this was
# built on (or already this new version). A stale or hand-edited live file is never replaced.
# Backups: <file>.pre-q023 (cp -a, made once, must themselves be the hardened version).
# Nothing is ever deleted. Undo needs no environment variables.
set -euo pipefail
umask 022

# the live versions this change was built on (trunk nyxus/main-1204 b0c008f = live 11-27/12-04)
USER_OLD=ec1ab558f5d9cde0b96ca532789db1dcb8681bb2b10b237cc2bd26219b3e1a8e
ROOT_OLD=779fc4ae372354f1eca62a14ee7744e5296d25a2f287926942b68b6e68326a22
# the versions this installs (this build source)
# USER_NEW re-pinned in T-0007: d32ab036 (87520e49, Q-023) -> 1195f532 (cbe17c94 stripped two TRK- tags from
# comment lines, nothing else). The Alienware's /usr/local/bin/nyxus-hwcaps is already 1195f532.
# Both re-pinned in T-0106 (W3-13: the verb is the helper's first argument): user 1195f532 -> 74ff90b4, root f4c75078 -> 331ded39.
# The live machine goes there with scripts/stage-wave6c-hwcaps.sh, which also installs the matching policy.
USER_NEW=74ff90b4627e0f5f2f3eb84a21d7eee6cd68a0df21e7fcc00e2ec359b6c1f41f
ROOT_NEW=331ded39870be335a5f7209c4fe54bd6daa26c64e01edaadf61de470a9e88f7b

SRC="$(cd "$(dirname "$0")/.." && pwd)"
MODE=install; DEST=""
while (( $# )); do
  case "$1" in
    --dry-run) MODE=dry ;;
    --undo) MODE=undo ;;
    --root) DEST="${2:?--root needs a directory}"; shift ;;
    -h|--help) sed -n '2,22p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done
if [[ -n "$DEST" ]]; then
  [[ -d "$DEST" && ! -L "$DEST" ]] || { echo "--root $DEST is not a directory" >&2; exit 2; }
  DEST="$(cd "$DEST" && pwd -P)"
  [[ "$DEST" != / ]] || DEST=""
fi
if [[ "$MODE" != dry && -z "$DEST" && "$(id -u)" -ne 0 ]]; then
  echo "run as root (sudo), or --dry-run" >&2; exit 2
fi
OWN=(); [[ "$(id -u)" -eq 0 ]] && OWN=(-o root -g root)

U_SRC="$SRC/bin/nyxus-hwcaps";            U="$DEST/usr/local/bin/nyxus-hwcaps"
R_SRC="$SRC/libexec/nyxus-hwcaps-root";   R="$DEST/usr/local/libexec/nyxus-hwcaps-root"
POLICY="$DEST/usr/share/polkit-1/actions/com.nyxus.hwcaps.policy"

sha() { sha256sum -- "$1" | cut -d' ' -f1; }
# state of a live file: old | new | other | missing | link
state() {   # $1 path  $2 old-sha  $3 new-sha
  if [[ -L "$1" ]]; then echo link; return; fi
  if [[ ! -e "$1" ]]; then echo missing; return; fi
  if [[ ! -f "$1" ]]; then echo other; return; fi
  local s; s="$(sha "$1")"
  if [[ "$s" == "$2" ]]; then echo old; elif [[ "$s" == "$3" ]]; then echo new; else echo other; fi
}
syntax_ok() {   # parse only: never writes a __pycache__
  python3 -I -B -c 'import sys; compile(open(sys.argv[1], "rb").read(), sys.argv[1], "exec")' "$1"
}
put() {   # $1 src  $2 dest : a new inode, renamed into place (running readers keep the old file)
  install -m 0755 "${OWN[@]}" -- "$1" "$2.q023-new"
  mv -f -- "$2.q023-new" "$2"
}
hardened() {   # the user side still hands root work to the root-owned helper, never to itself
  grep -qxF 'ADMIN_HELPER = "/usr/local/libexec/nyxus-hwcaps-root"' "$1" \
    && grep -qF 'subprocess.call([PKEXEC, ADMIN_HELPER, target, str(value)])' "$1" \
    && ! grep -qE 'sys\.argv\[0\]|__file__|os\.execv' "$1"
}

us="$(state "$U" "$USER_OLD" "$USER_NEW")"; rs="$(state "$R" "$ROOT_OLD" "$ROOT_NEW")"
echo "live $U: $us"
echo "live $R: $rs"

if [[ "$MODE" == undo ]]; then
  bad=0
  for pair in "$R|$ROOT_OLD|$ROOT_NEW|$rs" "$U|$USER_OLD|$USER_NEW|$us"; do
    IFS='|' read -r f old _ st <<<"$pair"
    case "$st" in
      old) echo "ok      $f is already the previous version" ;;
      new)
        if [[ -f "$f.pre-q023" && ! -L "$f.pre-q023" && "$(sha "$f.pre-q023")" == "$old" ]]; then
          put "$f.pre-q023" "$f"; echo "restore $f from $f.pre-q023"
        else
          echo "REFUSE  $f: backup $f.pre-q023 missing or not the expected version" >&2; bad=1
        fi ;;
      *) echo "REFUSE  $f is '$st', not this change's file: left alone" >&2; bad=1 ;;
    esac
  done
  [[ "$(state "$U" "$USER_OLD" "$USER_NEW")" == old && "$(state "$R" "$ROOT_OLD" "$ROOT_NEW")" == old ]] \
    && echo "undo complete: both files are the hardened 12-04 versions again" || bad=1
  exit $bad
fi

# install / dry-run: the sources must be exactly what was reviewed
[[ "$(sha "$U_SRC")" == "$USER_NEW" ]] || { echo "REFUSE: $U_SRC is not the pinned build (sha $(sha "$U_SRC"))" >&2; exit 3; }
[[ "$(sha "$R_SRC")" == "$ROOT_NEW" ]] || { echo "REFUSE: $R_SRC is not the pinned build (sha $(sha "$R_SRC"))" >&2; exit 3; }
syntax_ok "$U_SRC" && syntax_ok "$R_SRC" || { echo "REFUSE: a source does not parse" >&2; exit 3; }
hardened "$U_SRC" || { echo "REFUSE: $U_SRC lost the hardened root route" >&2; exit 3; }
for p in "$U:$us" "$R:$rs"; do
  st="${p##*:}"
  if [[ "$st" != old && "$st" != new ]]; then
    echo "REFUSE: ${p%:*} is '$st', not the hardened version this was built on. Nothing changed." >&2
    exit 4
  fi
done
for f in "$U" "$R"; do
  if [[ -e "$f.pre-q023" || -L "$f.pre-q023" ]]; then
    old="$USER_OLD"; [[ "$f" == "$R" ]] && old="$ROOT_OLD"
    if [[ -L "$f.pre-q023" || "$(sha "$f.pre-q023")" != "$old" ]]; then
      echo "REFUSE: $f.pre-q023 exists and is not the hardened version. Nothing changed." >&2; exit 4
    fi
  fi
done
[[ -f "$POLICY" ]] || echo "note: $POLICY is not installed; the root route stays off until it is"
if [[ "$us" == new && "$rs" == new ]]; then echo "already installed; nothing to do"; exit 0; fi

if [[ "$MODE" == dry ]]; then
  for f in "$R" "$U"; do
    st="$rs"; [[ "$f" == "$U" ]] && st="$us"
    [[ "$st" == new ]] && { echo "would keep    $f (already new)"; continue; }
    [[ -e "$f.pre-q023" ]] || echo "would back up $f -> $f.pre-q023"
    echo "would install $f (0755${OWN:+ root:root})"
  done
  echo "dry run: nothing changed"; exit 0
fi

for pair in "$R|$R_SRC|$rs" "$U|$U_SRC|$us"; do        # root helper first, then the user side
  IFS='|' read -r f s st <<<"$pair"
  [[ "$st" == new ]] && { echo "keep    $f (already new)"; continue; }
  [[ -e "$f.pre-q023" ]] || { cp -a -- "$f" "$f.pre-q023"; echo "backup  $f.pre-q023"; }
  put "$s" "$f"; echo "install $f"
done
if [[ "$(state "$U" "$USER_OLD" "$USER_NEW")" == new && "$(state "$R" "$ROOT_OLD" "$ROOT_NEW")" == new ]] && hardened "$U"; then
  echo "installed: both halves are the Fn-lock build; ADMIN_HELPER route kept. Undo: $0 --undo${DEST:+ --root $DEST}"
else
  echo "VERIFY FAILED after install: undoing" >&2
  "$0" --undo ${DEST:+--root "$DEST"} || true
  exit 5
fi
