#!/usr/bin/env bash
# lint-bootstrap.sh [--check] [--print] — install the PINNED lint tools (scripts/lint-requirements.txt) into a per-user venv.
#
# WHY (audit R3, 12-11): strict check-all needs shellcheck + pyflakes, which are not part of a desktop install, and the
# baselines only mean something with the versions they were counted with. This makes one venv per pin set, outside the
# tree and outside the system: nothing is installed system-wide, no sudo, no network after the first run.
# scripts/lint_gates.py finds the venv by itself (same path rule below), so no NYX_LINT_BIN is needed.
#
# Where:  $NYX_LINT_VENV if set, else ${XDG_CACHE_HOME:-$HOME/.cache}/nyxus-lint/<first 12 hex of sha256(lint-requirements.txt)>
#         (a new pin set = a new venv; an old one is left alone, never deleted).
#   --print   print the venv path and exit
#   --check   exit 0 if the venv exists and holds exactly the pinned versions, 1 if not (installs nothing)
# Needs: python3 with the venv module (Arch: part of `python`). First run downloads ~4 MB from PyPI (hash-checked).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REQ="$HERE/lint-requirements.txt"
[ -f "$REQ" ] || { echo "lint-bootstrap: $REQ missing" >&2; exit 2; }
PIN="$(sha256sum "$REQ" | cut -c1-12)"
VENV="${NYX_LINT_VENV:-${XDG_CACHE_HOME:-$HOME/.cache}/nyxus-lint/$PIN}"
want() { sed -n 's/^\([A-Za-z0-9_.-]*\)==\([^ ]*\).*/\1 \2/p' "$REQ"; }
check() {
  [ -x "$VENV/bin/python" ] || return 1
  local name ver have
  while read -r name ver; do
    have="$("$VENV/bin/python" -I -c 'import sys
from importlib.metadata import version
print(version(sys.argv[1]))' "$name" 2>/dev/null)" || return 1
    [ "$have" = "$ver" ] || { echo "lint-bootstrap: $name is $have, pin is $ver" >&2; return 1; }
  done < <(want)
  [ -x "$VENV/bin/shellcheck" ] && [ -x "$VENV/bin/pyflakes" ]
}
case "${1:-}" in
  --print) echo "$VENV"; exit 0;;
  --check) if check; then echo "lint-bootstrap: OK $VENV"; exit 0; else echo "lint-bootstrap: not ready ($VENV)"; exit 1; fi;;
  "") ;;
  *) sed -n 2,16p "${BASH_SOURCE[0]}"; exit 2;;
esac
if check; then echo "lint-bootstrap: already pinned: $VENV"; exit 0; fi
mkdir -p "$(dirname "$VENV")"
python3 -m venv "$VENV"
"$VENV/bin/python" -I -m pip install --disable-pip-version-check --no-input --require-hashes -r "$REQ"
check || { echo "lint-bootstrap: install finished but the venv does not match the pins" >&2; exit 1; }
echo "lint-bootstrap: OK $VENV  ($("$VENV/bin/shellcheck" --version | sed -n 's/^version: //p') shellcheck, pyflakes $("$VENV/bin/pyflakes" --version | cut -d' ' -f1))"
