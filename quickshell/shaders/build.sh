#!/usr/bin/env bash
# Compile the swirl shaders to .qsb (Qt 6 requires precompiled shaders; there
# is no hot reload for these — tune in design/swirl-live.html first, then
# freeze the numbers here and rebuild).
#
#   bash shell/shaders/build.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"

# S04-38: qsb is a Qt tool and warns ("Detected locale C ... not UTF-8", 4 journal lines per call) when it runs under a
# bare C locale (build hosts, sealed test shells). It switches to C.UTF-8 itself, so say so up front.
case "${LC_ALL:-${LANG:-C}}" in *[Uu][Tt][Ff]-8*|*[Uu][Tt][Ff]8*) ;; *) export LC_ALL=C.UTF-8 ;; esac

QSB="${QSB:-/usr/lib/qt6/bin/qsb}"
[[ -x "$QSB" ]] || QSB="$(command -v qsb)" || { echo "qsb not found (pacman -S qt6-shadertools)" >&2; exit 1; }

# Every .frag in this directory, so adding a shader cannot mean forgetting to
# list it here — a stale .qsb next to an edited .frag is invisible until it is
# on screen.
#
# Crystal identity shaders are 330-only: they use textureLod / textureSize /
# fwidth, and the 300 es + raymarch combo is the deserialize trap that made
# gem_crystal / crystal_etch drop to an analytical cabochon in the first place.
for src in *.frag; do
  case "$src" in
    ocular_crystal.frag|crystal_etch.frag|gem_crystal.frag|hardened_magma.frag)
      "$QSB" --glsl "330" -o "${src}.qsb" "${src}"
      ;;
    *)
      "$QSB" --glsl "300 es,330" -o "${src}.qsb" "${src}"
      ;;
  esac
  echo "✓ ${src}.qsb"
  # A shader that carries NYX_OPEN_TOP is built a SECOND time with the macro
  # set, to `<name>.open.frag.qsb`. The plain build above leaves the macro
  # unset, so the preprocessor hands the compiler the tokens that file has
  # always compiled from and every surface that has not asked for an open
  # top loads the shader it always loaded (Swirl.qml `_sfx`). Keyed on the
  # source containing the macro, for the same reason the loop globs: adding
  # a variant cannot mean forgetting to list it.
  if grep -q '^#ifdef NYX_OPEN_TOP' "$src"; then
    "$QSB" --glsl "300 es,330" -D NYX_OPEN_TOP -o "${src%.frag}.open.frag.qsb" "${src}"
    echo "✓ ${src%.frag}.open.frag.qsb"
  fi
  # The same for NYX_ROUND_MASK: HeadlinerSky cuts a host's rounded corners in
  # the shader (no live layer round the sky). `<name>.round.frag.qsb`.
  if grep -q '^#ifdef NYX_ROUND_MASK' "$src"; then
    "$QSB" --glsl "300 es,330" -D NYX_ROUND_MASK -o "${src%.frag}.round.frag.qsb" "${src}"
    echo "✓ ${src%.frag}.round.frag.qsb"
  fi
done
