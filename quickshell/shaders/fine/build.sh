#!/usr/bin/env bash
# Compile the "fine" glass shaders (the approved-render glass: PaneFine / CutRectFine / GlassEdgeFine / MirrorEdgeFine) to .qsb.
# Same flags as ../build.sh. Sources added 2026-12-06 (they were only ever checked in as .qsb; byte-equivalent
# GLSL was verified with `qsb -d` before editing).   bash shaders/fine/build.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
case "${LC_ALL:-${LANG:-C}}" in *[Uu][Tt][Ff]-8*|*[Uu][Tt][Ff]8*) ;; *) export LC_ALL=C.UTF-8 ;; esac
QSB="${QSB:-/usr/lib/qt6/bin/qsb}"
[[ -x "$QSB" ]] || QSB="$(command -v qsb)" || { echo "qsb not found (pacman -S qt6-shadertools)" >&2; exit 1; }
for src in *.frag; do "$QSB" --glsl "300 es,330" -o "${src}.qsb" "${src}"; echo "built ${src}.qsb"; done
