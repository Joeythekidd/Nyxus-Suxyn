#!/usr/bin/env bash
# Build the Nyxus Media player from THIS checkout and install it as a new,
# versioned copy. Never touches the version in use: switching is activate.sh.
#
#   install-user.sh [--allow-dirty] [--build-dir DIR] [--prefix-root DIR]
#
# Installs  <prefix-root>/<build-id>/{bin/nyxus-media-app, share/...}
# default prefix-root: ~/.local/opt/nyxus-media
# build-id: YYYY.MM.DD-<commit>  (refuses a tree with uncommitted engine
# changes unless --allow-dirty, so every installed build maps to a commit).
set -euo pipefail
ENGINE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="${HOME}/.local/opt/nyxus-media"
BUILD_DIR=""
ALLOW_DIRTY=0
while [[ $# -gt 0 ]]; do
    case "$1" in
        --allow-dirty) ALLOW_DIRTY=1 ;;
        --build-dir) BUILD_DIR="$2"; shift ;;
        --prefix-root) ROOT="$2"; shift ;;
        *) echo "unknown option $1" >&2; exit 2 ;;
    esac
    shift
done
sha="$(git -C "$ENGINE" rev-parse --short=8 HEAD)"
if [[ -n "$(git -C "$ENGINE" status --porcelain -- .)" ]]; then
    [[ $ALLOW_DIRTY == 1 ]] || { echo "engine/ has uncommitted changes; commit first or pass --allow-dirty" >&2; exit 1; }
    sha="${sha}-dirty"
fi
ID="$(date +%Y.%m.%d)-${sha}"
PREFIX="${ROOT}/${ID}"
[[ -e "$PREFIX" ]] && { echo "already installed: $PREFIX (nothing changed)"; echo "$ID"; exit 0; }
BUILD_DIR="${BUILD_DIR:-${HOME}/.cache/nyxus-media-build/${ID}}"
echo "== build ${ID} in ${BUILD_DIR}"
cmake -S "$ENGINE" -B "$BUILD_DIR" -G Ninja -DCMAKE_BUILD_TYPE=Release \
      -DNYXUS_MEDIA_BUILD="$ID" -DCMAKE_INSTALL_PREFIX="$PREFIX" >/dev/null
# NYXUS_MEDIA_JOBS / NYXUS_MEDIA_NICE: keep a desktop responsive while it builds (e.g. 4 / 19).
JOBS="${NYXUS_MEDIA_JOBS:-$(( $(nproc) > 2 ? $(nproc) - 2 : 1 ))}"
nice -n "${NYXUS_MEDIA_NICE:-10}" cmake --build "$BUILD_DIR" -j"$JOBS"
got="$("$BUILD_DIR/nyxus-media-app" --version)"
[[ "$got" == "nyxus-media-app ${ID}" ]] || { echo "build id mismatch: $got" >&2; exit 1; }
echo "== install to ${PREFIX}"
cmake --install "$BUILD_DIR" >/dev/null
"$PREFIX/bin/nyxus-media-app" --version
echo "installed. activate with: $(dirname "${BASH_SOURCE[0]}")/activate.sh ${ID}"
echo "$ID"
