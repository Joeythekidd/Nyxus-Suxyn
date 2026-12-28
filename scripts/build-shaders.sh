#!/usr/bin/env bash
#
# build-shaders.sh — compile quickshell/shaders/*.frag to the .qsb files the
# shell actually loads, and prove the two halves agree.
#
# WHY THIS EXISTS
#
# The shell ships 33 compiled shaders and, until this script, nothing in the
# repository knew how to produce one. The recipe lived in whoever last ran
# `qsb` by hand. That is a bad place for it in a build meant to be released:
# a .qsb is opaque, a stale one fails silently (the old picture just keeps
# rendering), and an edit to a .frag that never gets recompiled looks exactly
# like an edit that did not work.
#
# It was also actively costing something. `floor_court.frag.qsb` sat in the
# tree as a compiled binary with NO source and NO reference from any QML --
# nobody could rebuild it, nobody could read it, and the ISO copied it in
# regardless because the shaders directory ships wholesale. It was removed in
# the same change that added this script, which is the kind of thing a check
# mode finds and a human reading a directory listing does not.
#
# THE TARGET SETS ARE NOT UNIFORM, AND THAT IS DELIBERATE
#
# Most shaders here carry three targets -- SPIR-V, GLSL 300 es and GLSL 330.
# A few carry two, dropping the GLES target. That is a real difference in the
# shipped files, not an accident to be normalised away, so this script reads
# the target set out of the EXISTING .qsb and rebuilds each file the way it
# was already built. A shader with no .qsb yet gets the three-target set,
# which is the majority and the safer default (it keeps GLES hardware able to
# load it). If you deliberately want a two-target file, build it once by hand
# and this script will honour that from then on.
#
# VERIFIED, NOT ASSUMED
#
# The flags were not guessed. Every one of the 33 sources was recompiled with
# the per-file target set and compared byte-for-byte against the .qsb already
# in the tree: 33 reproduced exactly, 0 differed. So this script is known to
# produce the shipped bytes, and `--check` is therefore a real gate rather
# than a warning that everyone learns to ignore.
#
# USAGE
#   ./scripts/build-shaders.sh           rebuild every shader
#   ./scripts/build-shaders.sh --check   verify only; non-zero if anything is
#                                        stale, orphaned, or unbuildable.
#                                        Nothing is written. Use this in CI.
#   ./scripts/build-shaders.sh <name>    rebuild one (with or without .frag),
#                                        its .open / .round builds included
#
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
dir="$here/quickshell/shaders"

# qsb is not on PATH on Arch; it lives in Qt's own bindir. Take whichever is
# found rather than hardcoding, so this works on a dev box and in a container.
qsb="$(command -v qsb || true)"
[ -z "$qsb" ] && [ -x /usr/lib/qt6/bin/qsb ] && qsb=/usr/lib/qt6/bin/qsb
if [ -z "$qsb" ]; then
    echo "build-shaders: qsb not found (try: pacman -S qt6-shadertools)" >&2
    exit 127
fi

[ -d "$dir" ] || { echo "build-shaders: no $dir" >&2; exit 1; }

check=0
only=""
for a in "$@"; do
    case "$a" in
        --check) check=1 ;;
        -h|--help) sed -n '2,48p' "$0"; exit 0 ;;
        *) only="${a%.frag}" ;;
    esac
done

# Read the target set back out of a built .qsb. Three entries means the GLES
# target is present, two is the build without it. Any other count is a file
# somebody built by hand with other flags (`qsb --qt6` gives six): it is
# reported and left alone, because rebuilding it here as "330" would quietly
# drop the targets it has.
targets_for() {
    local q="$1"
    [ -f "$q" ] || { echo "300es,330"; return; }
    local n
    n=$(LC_ALL=C "$qsb" --dump "$q" 2>/dev/null | grep -c '^  Shader ')
    case "$n" in
        3) echo "300es,330" ;;
        2) echo "330" ;;
        *) echo "unknown:$n" ;;
    esac
}

built=0 stale=0 failed=0 orphan=0

# VARIANTS
#
# A source that carries `#ifdef NYX_OPEN_TOP` is built a second time with that
# macro set, to `<name>.open.frag.qsb` (the bar's open-top swirl); one that
# carries `#ifdef NYX_ROUND_MASK` likewise to `<name>.round.frag.qsb` (the sky
# cuts a host's rounded corners in the shader). quickshell/shaders/build.sh
# has the same rule. Keyed on the source containing the macro, so adding a
# variant cannot mean forgetting to list it here.
#   variant suffix : macro
variants="open:NYX_OPEN_TOP round:NYX_ROUND_MASK"

# Does source $1 declare macro $2?
has_macro() { grep -q "^#ifdef $2\$" "$1" 2>/dev/null || grep -q "^#ifdef $2[[:space:]]" "$1" 2>/dev/null; }

# An orphan is a .qsb with no source that builds it: unbuildable by definition
# and invisible to review. Always reported, in both modes. `<name>.<variant>.frag.qsb`
# is built from `<name>.frag` when that source declares the variant's macro;
# without the macro (or the source) it is an orphan like any other.
for q in "$dir"/*.qsb; do
    [ -e "$q" ] || continue
    src="${q%.qsb}"
    [ -f "$src" ] && continue
    owned=0
    for v in $variants; do
        sfx="${v%%:*}" macro="${v#*:}"
        case "$src" in
            *."$sfx".frag)
                parent="${src%."$sfx".frag}.frag"
                [ -f "$parent" ] && has_macro "$parent" "$macro" && owned=1 ;;
        esac
    done
    # swirl_pressure<K>.gather.frag.qsb has no .frag: its source is gen-swirl-pressure.py (see GENERATED below).
    case "$(basename "$q")" in
        swirl_pressure[24].gather.frag.qsb) [ -f "$dir/gen-swirl-pressure.py" ] && owned=1 ;;
    esac
    if [ "$owned" = 0 ]; then
        echo "ORPHAN   $(basename "$q") — compiled, no source, cannot be rebuilt"
        orphan=$((orphan + 1))
    fi
done

# Build source $1 to $2 (extra qsb arguments follow), or in --check mode say
# whether $2 is what the source builds to. $3 is the name to print.
one() {
    local f="$1" out="$2" name="$3"; shift 3
    local tgt tmp
    tgt="$(targets_for "$out")"
    case "$tgt" in unknown:*)
        echo "FAIL     $name — its .qsb holds ${tgt#unknown:} builds, not the 2 or 3 this script makes; rebuild it once by hand (see quickshell/shaders/build.sh)"
        failed=$((failed + 1))
        return ;;
    esac
    tmp="$(mktemp)"

    if ! "$qsb" --glsl "$tgt" "$@" --output "$tmp" "$f" 2>"$tmp.err"; then
        echo "FAIL     $name"
        sed 's/^/           /' "$tmp.err" >&2
        failed=$((failed + 1))
        rm -f "$tmp" "$tmp.err"
        return
    fi
    rm -f "$tmp.err"

    if cmp -s "$tmp" "$out"; then
        rm -f "$tmp"
        return                        # already current; say nothing
    fi

    if [ "$check" = 1 ]; then
        if [ -f "$out" ]; then
            echo "STALE    $name — .qsb does not match its source"
        else
            echo "STALE    $name — the source declares this build and its .qsb is missing"
        fi
        stale=$((stale + 1))
        rm -f "$tmp"
    else
        # mktemp creates 0600 files. Moving one straight into the resource
        # tree makes the shader unreadable to the greeter account when this
        # tree is installed as root under /usr/share.
        chmod 0644 "$tmp"
        mv "$tmp" "$out"
        echo "built    $name  [$tgt]"
        built=$((built + 1))
    fi
}

for f in "$dir"/*.frag; do
    [ -e "$f" ] || continue
    base="$(basename "$f")"
    [ -n "$only" ] && [ "$base" != "$only.frag" ] && continue

    one "$f" "$f.qsb" "$base"
    for v in $variants; do
        sfx="${v%%:*}" macro="${v#*:}"
        has_macro "$f" "$macro" || continue
        one "$f" "${f%.frag}.$sfx.frag.qsb" "${base%.frag}.$sfx.frag" -D "$macro"
    done
done

# GENERATED (T-0327)
#
# The `gather` builds of the pressure passes are GLSL 4.00 only (textureGather), so no .frag of them stands in the
# folder, where build.sh would compile it for 300 es + 330 and fail. The generator writes the .qsb itself.
for k in 2 4; do
    name="swirl_pressure$k.gather.frag"
    [ -f "$dir/gen-swirl-pressure.py" ] || continue      # (its .qsb would be reported as an orphan above)
    [ -n "$only" ] && [ "$only" != "swirl_pressure$k" ] && [ "$only.frag" != "$name" ] && continue
    tmp="$(mktemp)"
    if ! QSB="$qsb" python3 "$dir/gen-swirl-pressure.py" "$k" gather -o "$tmp"; then
        echo "FAIL     $name"; failed=$((failed + 1)); rm -f "$tmp"
    elif cmp -s "$tmp" "$dir/$name.qsb"; then
        rm -f "$tmp"
    elif [ "$check" = 1 ]; then
        echo "STALE    $name — .qsb does not match what gen-swirl-pressure.py $k gather makes"
        stale=$((stale + 1)); rm -f "$tmp"
    else
        chmod 0644 "$tmp"; mv "$tmp" "$dir/$name.qsb"
        echo "built    $name  [400]"; built=$((built + 1))
    fi
done

if [ "$check" = 1 ]; then
    if [ "$stale" = 0 ] && [ "$failed" = 0 ] && [ "$orphan" = 0 ]; then
        echo "shaders: every .qsb matches its source, no orphans."
        exit 0
    fi
    echo "shaders: $stale stale, $failed failed, $orphan orphaned." >&2
    exit 1
fi

echo "shaders: $built rebuilt, $failed failed, $orphan orphaned."
[ "$failed" = 0 ] && [ "$orphan" = 0 ]
