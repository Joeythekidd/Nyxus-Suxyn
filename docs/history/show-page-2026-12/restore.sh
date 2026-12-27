#!/usr/bin/env bash
# Puts the show page's clips that were set aside in December 2026 back where they were.
#   restore.sh            show what would move; change nothing (the default)
#   restore.sh --check    compare every archived file with the SHA-256 list in RESTORE.md
#   restore.sh --apply    move the files back with git mv (stages the moves; commits nothing)
# It never overwrites: a file that already exists at the old place is reported and left alone.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$here/../../.." && pwd)"
mode="${1:---dry-run}"
case "$mode" in --dry-run|--check|--apply) ;; *) echo "usage: restore.sh [--dry-run|--check|--apply]" >&2; exit 2 ;; esac
cd "$root" || exit 2
bad=0 n=0
while IFS='|' read -r _ was _ sha _; do
  was="$(printf '%s' "$was" | tr -d ' `')"; sha="$(printf '%s' "$sha" | tr -d ' `')"
  case "$was" in docs/*) ;; *) continue ;; esac
  now="docs/history/show-page-2026-12/${was#docs/}"
  n=$((n + 1))
  if [[ ! -f "$now" ]]; then echo "MISSING  $now"; bad=$((bad + 1)); continue; fi
  if [[ "$mode" == "--check" ]]; then
    got="$(sha256sum "$now" | cut -d' ' -f1)"
    if [[ "$got" == "$sha" ]]; then echo "ok       $now"; else echo "CHANGED  $now"; bad=$((bad + 1)); fi
    continue
  fi
  if [[ -e "$was" ]]; then echo "KEEP     $was already exists; not moved"; bad=$((bad + 1)); continue; fi
  if [[ "$mode" == "--apply" ]]; then
    mkdir -p "$(dirname "$was")" && git mv "$now" "$was" && echo "moved    $now -> $was" || bad=$((bad + 1))
  else
    echo "would move  $now -> $was"
  fi
done < <(grep -E '^\| `docs/' "$here/RESTORE.md")
echo "$n file(s) listed, $bad problem(s), mode $mode"
[[ $bad -eq 0 ]]
