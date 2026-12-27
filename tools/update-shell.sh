#!/usr/bin/env bash
# Nyxus Suxyn — update the shell from a terminal.
#
# Moves this checkout forward, then re-runs the deploy (tools/apply-shell.sh), which re-checks pre-flight
# conditions and makes a fresh timestamped rollback snapshot before touching ~/.config.
#
#   ~/src/Nyxus-Suxyn/tools/update-shell.sh                 update
#   ~/src/Nyxus-Suxyn/tools/update-shell.sh --check         report, change nothing
#   ~/src/Nyxus-Suxyn/tools/update-shell.sh --tag TAG       (release checkout) move to release TAG
#
# Two kinds of checkout, two ways forward:
#   · a RELEASE checkout, the one docs/get.sh makes: detached at a release tag's commit. It is moved only to a
#     NEWER release tag signed by the Nyxus release key, fingerprint pinned below, checked exactly as get.sh
#     checks it (PRP-0034, T-0035). Only refs/tags/TAG is fetched, never a branch, so a branch named like the
#     tag cannot be picked. Without --tag the newest plain version tag on origin (v1, v1.2, 2.0.1, ...) is
#     taken. The tag must name itself TAG and point at a commit (no replay of another release's signed tag
#     under a new name), its key is read from the tagged commit, and the commit this checkout is on must be an
#     ancestor of it (no downgrade). Nothing from the new release runs before all of that passes.
#   · a DEVELOPER checkout, on a branch: fast-forwarded from origin/<branch>, as before.
#
# Local edits in the clone are never discarded: a dirty tree stops the update and is reported.
# What you set (screens, own shortcuts and window rules, sleep times, terminals, ...) stays: apply-shell.sh says at its
# top how, and names every file it kept, merged or set aside. When it fails it puts everything back.
#
# The whole script is read before it runs (main, at the bottom): an update rewrites this very file, and bash
# reads a script as it goes.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# The same pin as docs/get.sh; tests/test_p1_8b_update_shell.py keeps the two and their checks identical.
RELEASE_FPR="7537EEED1D9FCC210A36B3866E39E1D8D3AE8D40"
KEY_REL="packaging/keys/nyxus-signing.asc"

ICE='\033[38;2;183;230;242m'
MAGMA='\033[38;2;255;120;71m'
DIM='\033[38;2;138;164;176m'
RST='\033[0m'

note() { printf '%b→%b  %s\n' "$ICE" "$RST" "$1"; }
die()  { printf '%b✗%b  %s\n' "$MAGMA" "$RST" "$1" >&2; exit "${RC:-1}"; }

need() { command -v "$1" >/dev/null 2>&1 || die "missing $1 — install it, then run this again."; }

GH=""
# shellcheck disable=SC2329  # run by the EXIT trap set in main
cleanup() {
  if [[ -n "$GH" && -d "$GH" ]]; then GNUPGHOME="$GH" gpgconf --kill all || :; rm -rf -- "$GH"; fi
}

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

apply_and_report() {
  note "apply   tools/apply-shell.sh (pre-flight + rollback snapshot)"
  # this checkout has moved on already, so the next update would say "already current" and leave the old desktop
  "$ROOT/tools/apply-shell.sh" \
    || die "the checkout is at $1, but it was not applied. Your desktop is as it was. Try again with: $ROOT/tools/apply-shell.sh"
  printf '\n%b✓%b  updated to %s\n' "$ICE" "$RST" "$1"
  printf '%b  reload:  qs ipc call nyxus reload%b\n' "$DIM" "$RST"
}

# A release checkout (detached): move to a newer signed release tag, or change nothing.
update_release() {
  need gpg
  if [[ -z "$TAG" ]]; then
    note "find    the newest release tag on origin"
    local tags
    tags=$(git -C "$ROOT" ls-remote --tags --refs origin) \
      || RC=1 die "could not list the release tags on origin — check the network and try again."
    TAG=$(sed -n 's|^[0-9a-f]*[[:space:]]*refs/tags/||p' <<<"$tags" | grep -E '^v?[0-9]+(\.[0-9]+)*$' | sort -V | tail -n1 || :)
    [[ -n "$TAG" ]] || RC=1 die "origin has no release tag (vN, vN.N, ...); name one with --tag."
  fi
  note "release $TAG (must be signed by $RELEASE_FPR)"
  local here want
  here="$(git -C "$ROOT" rev-parse HEAD)"
  # only the one tag; no depth limit, so the ancestry check below can see the path from here to it
  git -C "$ROOT" fetch --quiet --no-tags origin "+refs/tags/$TAG:refs/tags/$TAG" \
    || RC=1 die "could not fetch release tag $TAG from origin — check the name and the network."
  verify_tag "$ROOT" "$TAG" || RC=3 die "$TAG is NOT verified; your checkout was left as it was."
  want="$(git -C "$ROOT" rev-parse --verify -q "refs/tags/$TAG^{commit}")"
  if [[ $here == "$want" ]]; then
    note "already current ($TAG, $(git -C "$ROOT" rev-parse --short HEAD))"
    exit 0
  fi
  git -C "$ROOT" merge-base --is-ancestor "$here" "$want" \
    || RC=3 die "$TAG is older than (or not a successor of) this checkout — refusing to go back. Your checkout was left as it was."
  note "signed  $TAG verified; $(git -C "$ROOT" rev-list --count "$here..$want") commit(s) ahead"
  if [[ $CHECK_ONLY -eq 1 ]]; then
    note "--check: nothing changed. Re-run without it to move to $TAG and apply."
    exit 0
  fi
  git -C "$ROOT" -c advice.detachedHead=false checkout -q --detach "refs/tags/$TAG^{commit}" \
    || RC=1 die "checkout of $TAG failed — tree is untouched; resolve and re-run."
  on_signed_commit "$ROOT" || RC=3 die "the checkout is not at the signed commit of $TAG — nothing was applied."
  apply_and_report "$TAG ($(git -C "$ROOT" rev-parse --short HEAD))"
}

# A developer checkout (on a branch): fast-forward from origin/<branch>, as before.
update_branch() {
  local branch="$1" local_rev remote_rev count
  note "fetch   origin/$branch"
  git -C "$ROOT" fetch --quiet origin "$branch" \
    || die "could not reach origin — check the network and try again."

  local_rev="$(git -C "$ROOT" rev-parse HEAD)"
  remote_rev="$(git -C "$ROOT" rev-parse "origin/$branch")"

  if [[ $local_rev == "$remote_rev" ]]; then
    note "already current ($(git -C "$ROOT" rev-parse --short HEAD))"
    exit 0
  fi

  if ! git -C "$ROOT" merge-base --is-ancestor "$local_rev" "$remote_rev"; then
    die "local $branch has commits origin does not — refusing to merge. Push or rebase first."
  fi

  count="$(git -C "$ROOT" rev-list --count "$local_rev..$remote_rev")"
  note "behind  $count commit(s):"
  git -C "$ROOT" log --oneline --no-decorate "$local_rev..$remote_rev" | sed 's/^/      /'

  if [[ $CHECK_ONLY -eq 1 ]]; then
    note "--check: nothing changed. Re-run without it to pull and apply."
    exit 0
  fi

  note "pull    --ff-only"
  git -C "$ROOT" pull --ff-only \
    || die "pull failed — tree is untouched; resolve and re-run."

  apply_and_report "$(git -C "$ROOT" rev-parse --short HEAD)"
}

main() {
  CHECK_ONLY=0
  TAG=""
  while (( $# )); do
    case "$1" in
      --check) CHECK_ONLY=1; shift ;;
      --tag) [[ $# -ge 2 ]] || RC=2 die "--tag needs a release tag"; TAG="$2"; shift 2 ;;
      --tag=*) TAG="${1#--tag=}"; shift ;;
      -h|--help) sed -n '2,24p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
      *) RC=2 die "unknown argument: $1 (see --help)" ;;
    esac
  done
  if [[ -n "$TAG" ]] && { ! [[ "$TAG" =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$ ]] || [[ "$TAG" == *..* || "$TAG" == *.lock ]]; }; then
    RC=2 die "not a release tag name: $TAG"
  fi

  need git
  trap cleanup EXIT

  [[ -d "$ROOT/.git" ]] || die "$ROOT is not a git clone — reinstall with docs/get.sh."

  note "repo    $ROOT"
  if ! git -C "$ROOT" remote get-url origin >/dev/null 2>&1; then
    die "no 'origin' remote on $ROOT — reinstall with docs/get.sh."
  fi
  note "origin  $(git -C "$ROOT" remote get-url origin)"

  if [[ -n $(git -C "$ROOT" status --porcelain) ]]; then
    die "local changes in $ROOT — commit or stash them first; update never discards edits."
  fi

  local branch
  branch="$(git -C "$ROOT" symbolic-ref --short -q HEAD || true)"
  if [[ -z $branch ]]; then
    update_release
  else
    [[ -z "$TAG" ]] || RC=2 die "--tag is for a release checkout (the one docs/get.sh makes); this one is on branch $branch."
    update_branch "$branch"
  fi
}

main "$@"; exit
