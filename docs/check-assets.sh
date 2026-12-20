#!/usr/bin/env bash
# Nyxus Suxyn — asset/link checker for the showcase page.
#
# The defining rule of this project is that the page must never make a
# confident reference to something that is not there. A missing <img src>
# does not throw — it renders a broken icon and fails silently. So every
# local src=, href=, poster= and srcset= this page emits gets resolved
# against the filesystem here, and the script exits non-zero if any of
# them does not land on a real file.
#
#   usage:  docs/check-assets.sh [file.html ...]
#   default: docs/index.html
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.." || exit 2
ROOT="$PWD"

FILES=("$@")
if [[ ${#FILES[@]} -eq 0 ]]; then FILES=("docs/index.html"); fi

checked=0 ok=0 missing=0 external=0 anchors=0
declare -a MISSING_LIST
declare -a EXTERNAL_LIST

for html in "${FILES[@]}"; do
  if [[ ! -f "$ROOT/$html" ]]; then
    printf 'FATAL: no such file: %s\n' "$html" >&2
    exit 2
  fi
  base_dir="$(dirname "$ROOT/$html")"

  # Pull every attribute value we care about. srcset is split on commas and
  # the trailing descriptor (2x, 800w) is stripped.
  while IFS= read -r ref; do
    [[ -z "$ref" ]] && continue
    checked=$((checked + 1))

    case "$ref" in
      '#'*)
        # in-page anchor: verify the target id actually exists in the document
        anchors=$((anchors + 1))
        id="${ref#\#}"
        if [[ "$id" == "main" || -n "$id" ]] && \
           grep -qE "id=\"${id}\"|id='${id}'" "$ROOT/$html"; then
          ok=$((ok + 1))
        else
          missing=$((missing + 1))
          MISSING_LIST+=("$html -> $ref  (no element with that id)")
        fi
        continue
        ;;
      http://*|https://*|//*|mailto:*|data:*|tel:*)
        external=$((external + 1))
        EXTERNAL_LIST+=("$html -> $ref")
        continue
        ;;
      /*)
        target="$ROOT$ref"
        ;;
      *)
        target="$base_dir/${ref%%\#*}"
        ;;
    esac

    target="${target%%\?*}"
    target="${target%%\#*}"

    if [[ -e "$target" ]]; then
      ok=$((ok + 1))
    else
      missing=$((missing + 1))
      MISSING_LIST+=("$html -> $ref  (resolved: ${target#$ROOT/})")
    fi
  done < <(
    grep -oE '(src|href|poster|srcset)="[^"]*"' "$ROOT/$html" \
      | sed -E 's/^(src|href|poster|srcset)="//; s/"$//' \
      | tr ',' '\n' \
      | sed -E 's/[[:space:]]+[0-9.]+[wx]$//' \
      | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//'
  )
done

echo "──────────────────────────────────────────────────────────"
printf 'checked   %d references in %d file(s)\n' "$checked" "${#FILES[@]}"
printf '  resolved         %d\n' "$ok"
printf '  in-page anchors  %d  (included in resolved)\n' "$anchors"
printf '  external (skipped, not fetched)  %d\n' "$external"
printf '  MISSING          %d\n' "$missing"
echo "──────────────────────────────────────────────────────────"

if [[ $external -gt 0 ]]; then
  echo
  echo "external references (not resolved by this script — reviewed by hand):"
  printf '  %s\n' "${EXTERNAL_LIST[@]}"
fi

if [[ $missing -gt 0 ]]; then
  echo
  echo "MISSING — these would render as broken icons / dead links:"
  printf '  %s\n' "${MISSING_LIST[@]}"
  echo
  echo "RESULT: FAIL"
  exit 1
fi

echo
echo "RESULT: PASS — every local src/href/poster/srcset resolves to a real file."
