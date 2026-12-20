#!/usr/bin/env bash
# Nyxus Suxyn — get the desktop source from a terminal, at a SIGNED release tag.
#   Download it, read it, then run it:  curl -fsSLO <page>/get.sh ; less get.sh ; bash get.sh --tag <release>
#   (README: no piping into a shell.)
#
# Most people want the ISO or the [nyxus] packages instead (both signed): see the page below. This script is
# for reading and trying the shell on a machine that already runs Nyxus Suxyn.
#
#   bash get.sh --tag TAG         clone (or update) at release TAG, and accept it ONLY if TAG is an annotated tag
#                                 signed by the Nyxus release key, fingerprint pinned below (NYXUS_RELEASE_TAG=TAG
#                                 works too). Nothing from the clone runs before the check passes.
#   bash get.sh --unverified-dev  the floating main branch, NOT verified: for developers only. Nothing from it is
#                                 run; the commands are only printed.
#
# How the check works (P1-8): an EMPTY repository in a fresh staging dir fetches the one ref refs/tags/TAG and
# nothing else (no branch, so a branch that shares the tag's name is never fetched, let alone checked out).
# The tag object must name ITSELF TAG (its own `tag` header) and point at a commit, so another release's signed
# tag cannot be replayed under this name. The public key is read from the tagged commit itself
# (packaging/keys/nyxus-signing.asc) into a throwaway GnuPG home, so a key you already trust plays no part, and
# `git verify-tag` must report a good signature (VALIDSIG) whose key, or primary key, is EXACTLY the fingerprint
# below. Only then are files checked out, detached at the tag's commit, and only then does anything run. A
# release that carries a different key cannot pass: the fingerprint is in THIS file, which you read. Check it
# against a second source (README: "Check it before you write it to a stick").
set -euo pipefail

RELEASE_FPR="7537EEED1D9FCC210A36B3866E39E1D8D3AE8D40"
KEY_REL="packaging/keys/nyxus-signing.asc"

ICE='\033[38;2;183;230;242m'
MAGMA='\033[38;2;255;120;71m'
DIM='\033[38;2;138;164;176m'
RST='\033[0m'
BOLD='\033[1m'

REPO="${NYXUS_GET_REPO:-https://github.com/Joeythekidd/Nyxus-Suxyn.git}"
DEST="${NYXUS_GET_DIR:-$HOME/src/Nyxus-Suxyn}"
PAGE="https://joeythekidd.github.io/Nyxus-Suxyn/"
PREFLIGHT_REL="tools/preflight-shell.sh"

TAG="${NYXUS_RELEASE_TAG:-}"
DEV=0
while (( $# )); do
  case "$1" in
    --tag) [[ $# -ge 2 ]] || { echo "get.sh: --tag needs a release tag" >&2; exit 2; }; TAG="$2"; shift 2 ;;
    --tag=*) TAG="${1#--tag=}"; shift ;;
    --unverified-dev) DEV=1; shift ;;
    -h|--help) sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "get.sh: unknown argument: $1 (see --help)" >&2; exit 2 ;;
  esac
done

banner() {
  printf '\n'
  printf '%b' "$ICE"
  cat <<'EOF'
          ·  ·    ·      ·   ·
       ·     SUXYN     ·
          ·    ·    ·
EOF
  printf '%b\n' "$RST"
  printf '%b%s%b  %s\n' "$BOLD" "Nyxus Suxyn" "$RST" "shell source"
  printf '%b%s%b\n\n' "$DIM" "Hyprland + Quickshell desktop. Starlight, Horizon bar, glass lock." "$RST"
}

die() { printf '%bget.sh: %s%b\n' "$MAGMA" "$*" "$RST" >&2; exit "${RC:-1}"; }

need() {
  command -v "$1" >/dev/null && return 0
  printf '%bmissing %s%b — install it, then run this again.\n' "$MAGMA" "$1" "$RST"
  exit 1
}

banner
printf '%bFirst choice:%b the signed ISO or the [nyxus] packages: %s\n\n' "$BOLD" "$RST" "$PAGE"
need git

if (( DEV )); then
  [[ -z "$TAG" ]] || RC=2 die "--unverified-dev and --tag are exclusive"
elif [[ -z "$TAG" ]]; then
  RC=2 die "no release tag. Run: bash get.sh --tag <release>  (the releases are on $PAGE). Developers who want the unverified main branch: --unverified-dev"
elif ! [[ "$TAG" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$ ]] || [[ "$TAG" == *..* || "$TAG" == *.lock ]]; then
  RC=2 die "not a release tag name: $TAG"
fi
(( DEV )) || need gpg

GH=""; STAGE=""
cleanup() {
  if [[ -n "$GH" && -d "$GH" ]]; then GNUPGHOME="$GH" gpgconf --kill all || :; rm -rf -- "$GH"; fi
  if [[ -n "$STAGE" && -d "$STAGE" ]]; then rm -rf -- "$STAGE"; fi
}
trap cleanup EXIT

# verify_tag REPO_DIR TAG: 0 only for an annotated tag that names itself TAG, points at a commit, and carries a good
# signature by RELEASE_FPR (key or primary key). Reads git objects only: needs no checkout and runs nothing from one.
verify_tag() {
  local dir="$1" tag="$2" raw fpr primary ok=1 hdr ls
  [[ "$(git -C "$dir" cat-file -t "refs/tags/$tag")" == tag ]] \
    || { printf '%b%s is not an annotated (signable) tag%b\n' "$MAGMA" "$tag" "$RST" >&2; return 1; }
  # VER-0055 B2: the signature covers the tag object, whose header carries its own name. Without this check
  # refs/tags/v2.0 pointed at the old signed v1.0 object passed as "v2.0 is signed" (a downgrade replay).
  hdr=$(git -C "$dir" cat-file tag "refs/tags/$tag" | sed '/^$/q')
  if ! grep -qxF "tag $tag" <<<"$hdr" || ! grep -qxF "type commit" <<<"$hdr"; then
    printf '%brefs/tags/%s holds a tag object that is not "%s" (it says: %s)%b\n' "$MAGMA" "$tag" "$tag" \
      "$(sed -n 's/^tag //p' <<<"$hdr" | head -n1)" "$RST" >&2
    return 1
  fi
  # the key comes from the tagged commit itself, as a plain file (mode 100644), never a link
  ls=$(git -C "$dir" ls-tree "refs/tags/$tag^{commit}" -- "$KEY_REL")
  [[ "$ls" == "100644 blob "* ]] \
    || { printf '%bthe release has no %s%b\n' "$MAGMA" "$KEY_REL" "$RST" >&2; return 1; }
  GH=$(mktemp -d) && chmod 700 "$GH"
  git -C "$dir" cat-file blob "refs/tags/$tag^{commit}:$KEY_REL" | GNUPGHOME="$GH" gpg --batch --quiet --import \
    || { printf '%bcould not read the release key%b\n' "$MAGMA" "$RST" >&2; return 1; }
  raw=$(GNUPGHOME="$GH" git -C "$dir" verify-tag --raw "refs/tags/$tag" 2>&1) || ok=0
  if grep -qE '^\[GNUPG:\] (BADSIG|ERRSIG|REVKEYSIG|EXPKEYSIG|EXPSIG|NO_PUBKEY) ' <<<"$raw"; then ok=0; fi
  read -r _ _ fpr _ _ _ _ _ _ _ _ primary _ < <(grep -m1 '^\[GNUPG:\] VALIDSIG ' <<<"$raw" || :) || :
  if (( ok )) && [[ "${fpr:-}" == "$RELEASE_FPR" || "${primary:-}" == "$RELEASE_FPR" ]]; then return 0; fi
  printf '%bthe signature on %s is not a good one by %s%b\n' "$MAGMA" "$tag" "$RELEASE_FPR" "$RST" >&2
  printf '%s\n' "$raw" | grep -E '^\[GNUPG:\] (GOODSIG|VALIDSIG|BADSIG|ERRSIG|NO_PUBKEY|EXPKEYSIG|REVKEYSIG)|^gpg: ' >&2 || :
  return 1
}

# on_signed_commit DIR: HEAD is exactly the commit the verified tag points at (nothing ran from DIR before this)
on_signed_commit() {
  local head want
  head=$(git -C "$1" rev-parse --verify -q HEAD) || return 1
  want=$(git -C "$1" rev-parse --verify -q "refs/tags/$TAG^{commit}") || return 1
  [[ -n "$head" && "$head" == "$want" ]]
}

printf '%b→%b  repo   %s\n' "$ICE" "$RST" "$REPO"
printf '%b→%b  into   %s\n' "$ICE" "$RST" "$DEST"
if (( DEV )); then printf '%b→%b  at     main (UNVERIFIED, developers only)\n\n' "$MAGMA" "$RST"
else printf '%b→%b  at     %s (signed by %s)\n\n' "$ICE" "$RST" "$TAG" "$RELEASE_FPR"; fi

if [[ -d "$DEST/.git" ]]; then
  if (( DEV )); then
    git -C "$DEST" pull --ff-only
  else
    git -C "$DEST" fetch --depth 1 --no-tags origin "+refs/tags/$TAG:refs/tags/$TAG"
    verify_tag "$DEST" "$TAG" || RC=3 die "NOT verified; your checkout was left as it was"
    git -C "$DEST" -c advice.detachedHead=false checkout -q --detach "refs/tags/$TAG^{commit}"
    on_signed_commit "$DEST" || RC=3 die "the checkout is not at the signed commit of $TAG"
  fi
elif [[ -e "$DEST" ]]; then
  RC=2 die "$DEST exists and is not a git checkout; move it or set NYXUS_GET_DIR"
else
  mkdir -p "$(dirname "$DEST")"
  STAGE=$(mktemp -d "$(dirname "$DEST")/.nyxus-get.XXXXXX")
  if (( DEV )); then
    git clone --depth 1 "$REPO" "$STAGE/src"
  else
    # VER-0055 B1: NOT `git clone --branch "$TAG"`. That prefers a BRANCH of the same name over the tag, so the
    # verified tag and the files checked out could differ, and the preflight ran the branch's code. An empty
    # repository fetches only refs/tags/$TAG; files are checked out from the tag's commit only after the check.
    git -c init.defaultBranch=main init -q "$STAGE/src"
    git -C "$STAGE/src" remote add origin "$REPO"
    git -C "$STAGE/src" fetch --depth 1 --no-tags origin "+refs/tags/$TAG:refs/tags/$TAG"
    verify_tag "$STAGE/src" "$TAG" || RC=3 die "NOT verified; nothing was kept (the staging clone is removed)"
    git -C "$STAGE/src" -c advice.detachedHead=false checkout -q --detach "refs/tags/$TAG^{commit}"
    on_signed_commit "$STAGE/src" || RC=3 die "the checkout is not at the signed commit of $TAG; nothing was kept"
  fi
  mv -T -- "$STAGE/src" "$DEST"
fi

if (( ! DEV )); then
  printf '\n%bverified:%b %s is signed by %s\n' "$ICE" "$RST" "$TAG" "$RELEASE_FPR"
  if [[ -x "$DEST/$PREFLIGHT_REL" ]]; then
    printf '\n%b→%b  preflight  %s/%s\n' "$ICE" "$RST" "$DEST" "$PREFLIGHT_REL"
    if ! "$DEST/$PREFLIGHT_REL"; then
      printf '%bpre-flight found blocking issues.%b fix those before running apply-shell.\n' "$MAGMA" "$RST"
    fi
  fi
else
  printf '\n%bUNVERIFIED checkout:%b nothing from it was run. Read it before you run anything from it.\n' "$MAGMA" "$RST"
fi

printf '\n%bsource is in%b  %s\n' "$ICE" "$RST" "$DEST"
printf '%b  quickshell/%b  bar, Start, lock, Settings\n' "$DIM" "$RST"
printf '%b  hypr/%b        compositor\n' "$DIM" "$RST"
printf '%b  installer/%b   Calamares branding for the next ISO bake\n' "$DIM" "$RST"

printf '\n%bThis is the shell source, not the OS.%b To install, use the ISO or the [nyxus] packages: %s\n' "$DIM" "$RST" "$PAGE"
printf 'To try this shell on a machine already running Nyxus Suxyn (backs up first):\n\n'
printf '  %b%s/tools/apply-shell.sh --preflight-only%b   then   %b%s/tools/apply-shell.sh%b\n\n' "$MAGMA" "$DEST" "$RST" "$MAGMA" "$DEST" "$RST"
