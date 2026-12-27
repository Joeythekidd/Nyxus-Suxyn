#!/usr/bin/env bash
# install-q023-translator.sh -- Q-023 (Settings > Language): the shell's translation plugin that
# reads `LANGUAGE=xx` in ~/.config/nyxus/locale.conf exactly as opt/nyxus/nyxus_i18n.py does
# (the old build read the whole file as the tag, so the language picker did nothing).
#
#   scripts/install-q023-translator.sh --dry-run --so FILE     # plan only (no root needed)
#   sudo scripts/install-q023-translator.sh --so FILE          # install
#   sudo scripts/install-q023-translator.sh --undo             # put the previous plugin back (no --so needed)
#   ... --root DIR                                             # act on DIR/usr/lib/... instead of / (fake-root test)
#
# FILE is libnyxustranslator.so built (no root) from quickshell/i18n/loader/nyxustranslator.cpp:
#   moc $(pkg-config --cflags-only-I Qt6Gui Qt6Core) nyxustranslator.cpp -o nyxustranslator.moc
#   g++ -std=c++17 -shared -fPIC -O2 -I. $(pkg-config --cflags Qt6Gui Qt6Core) nyxustranslator.cpp \
#       -o libnyxustranslator.so $(pkg-config --libs Qt6Gui Qt6Core)          (moc = /usr/lib/qt6/moc)
# Its sha256 is pinned below; any other file is refused. The live plugin must be exactly the
# version this replaces (or already the new one). Backup: <file>.pre-q023, made once.
# The running shell keeps the old plugin until its next start (the file is renamed into place).
set -euo pipefail
umask 022
OLD=c72cfdbc997b7cc410e052f205f14ed09db63c6e348011abde9804894102a2f2
NEW=0d5dfb224d81e9408a69a9629796129e8dc1fd1800744b4d4d51974181f80b12

MODE=install; DEST=""; SO=""
while (( $# )); do
  case "$1" in
    --dry-run) MODE=dry ;;
    --undo) MODE=undo ;;
    --root) DEST="${2:?--root needs a directory}"; shift ;;
    --so) SO="${2:?--so needs the built plugin}"; shift ;;
    -h|--help) sed -n '2,19p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done
if [[ -n "$DEST" ]]; then
  [[ -d "$DEST" && ! -L "$DEST" ]] || { echo "--root $DEST is not a directory" >&2; exit 2; }
  DEST="$(cd "$DEST" && pwd -P)"; [[ "$DEST" != / ]] || DEST=""
fi
if [[ "$MODE" != dry && -z "$DEST" && "$(id -u)" -ne 0 ]]; then echo "run as root (sudo), or --dry-run" >&2; exit 2; fi
OWN=(); [[ "$(id -u)" -eq 0 ]] && OWN=(-o root -g root)
F="$DEST/usr/lib/qt6/plugins/generic/libnyxustranslator.so"
sha() { sha256sum -- "$1" | cut -d' ' -f1; }
state() {
  if [[ -L "$F" ]]; then echo link; elif [[ ! -e "$F" ]]; then echo missing; elif [[ ! -f "$F" ]]; then echo other
  else local s; s="$(sha "$F")"; if [[ "$s" == "$OLD" ]]; then echo old; elif [[ "$s" == "$NEW" ]]; then echo new; else echo other; fi; fi
}
put() { install -m 0755 "${OWN[@]}" -- "$1" "$F.q023-new"; mv -f -- "$F.q023-new" "$F"; }
st="$(state)"; echo "live $F: $st"

if [[ "$MODE" == undo ]]; then
  case "$st" in
    old) echo "ok: already the previous plugin"; exit 0 ;;
    new) [[ -f "$F.pre-q023" && ! -L "$F.pre-q023" && "$(sha "$F.pre-q023")" == "$OLD" ]] \
           || { echo "REFUSE: $F.pre-q023 missing or not the expected plugin" >&2; exit 4; }
         put "$F.pre-q023"; [[ "$(state)" == old ]] && { echo "restored $F (c72cfdbc)"; exit 0; }; exit 5 ;;
    *) echo "REFUSE: live plugin is '$st', not this change's file: left alone" >&2; exit 4 ;;
  esac
fi

[[ -n "$SO" && -f "$SO" && ! -L "$SO" ]] || { echo "REFUSE: --so FILE (the built plugin) is required" >&2; exit 3; }
[[ "$(sha "$SO")" == "$NEW" ]] || { echo "REFUSE: $SO is not the pinned build (sha $(sha "$SO"))" >&2; exit 3; }
[[ "$st" == old || "$st" == new ]] || { echo "REFUSE: live plugin is '$st', not the version this replaces. Nothing changed." >&2; exit 4; }
if [[ -e "$F.pre-q023" || -L "$F.pre-q023" ]] && { [[ -L "$F.pre-q023" ]] || [[ "$(sha "$F.pre-q023")" != "$OLD" ]]; }; then
  echo "REFUSE: $F.pre-q023 exists and is not the previous plugin. Nothing changed." >&2; exit 4
fi
[[ "$st" == new ]] && { echo "already installed; nothing to do"; exit 0; }
if [[ "$MODE" == dry ]]; then
  [[ -e "$F.pre-q023" ]] || echo "would back up $F -> $F.pre-q023"
  echo "would install $SO -> $F (0755)"; echo "dry run: nothing changed"; exit 0
fi
[[ -e "$F.pre-q023" ]] || { cp -a -- "$F" "$F.pre-q023"; echo "backup  $F.pre-q023"; }
put "$SO"
[[ "$(state)" == new ]] && echo "installed $F (0d5dfb22); the shell picks it up at its next start. Undo: $0 --undo${DEST:+ --root $DEST}" \
  || { echo "VERIFY FAILED: restoring" >&2; put "$F.pre-q023"; exit 5; }
