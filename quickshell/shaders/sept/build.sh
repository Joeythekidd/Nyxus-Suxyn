#!/usr/bin/env bash
# Sept-glass shaders (byte-exact copies of quickshell-20260906/shaders/{pane,bleed,lip,mirror}.frag), same qsb flags as ../build.sh.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
case "${LC_ALL:-${LANG:-C}}" in *[Uu][Tt][Ff]-8*|*[Uu][Tt][Ff]8*) ;; *) export LC_ALL=C.UTF-8 ;; esac
QSB="${QSB:-/usr/lib/qt6/bin/qsb}"; [[ -x "$QSB" ]] || QSB="$(command -v qsb)"
for src in *.frag; do "$QSB" --glsl "300 es,330" -o "${src}.qsb" "${src}"; echo "built ${src}.qsb"; done
