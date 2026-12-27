#!/usr/bin/env bash
# test-owner-boot-p04b.sh — scripts/owner-boot-p04b-1218.sh in a fake root (NYXUS_OS_ROOT), never the real system.
# The fake root is seeded with the exact files the Alienware had on 2026-12-18 (= ship/main-1217 cf0b1cd7, read
# with `git show`), and the script runs from a COPY of the repo's payload, so a source can be tampered with.
# Covers: read-only dry run, apply (hashes, modes, atomic rename, global-enable link, backups), idempotent re-apply,
# undo (byte-for-byte restore, new files archived, never deleted, state dir archived), --watchdog-log-only and
# --undo-log-only, every refusal (unknown target, tampered source, edited after apply, usage), auto-rollback when a
# write fails half way, and the cycle-2 (VER-0004) regressions in section 10. Exit 0 = PASS, 77 = SKIP (no git history to read the old versions from).
# shellcheck disable=SC2015  # `check && ok … || bad …`: ok() always returns 0
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/.." && pwd)"
BASE=cf0b1cd7
T="$(mktemp -d "${TMPDIR:-/tmp}/p04b.XXXXXX")" || exit 2
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
PASS=0; FAILN=0
ok()  { echo "ok    $*"; PASS=$((PASS+1)); }
bad() { echo "FAIL  $*"; FAILN=$((FAILN+1)); }
git -C "$REPO" cat-file -e "$BASE^{commit}" 2>/dev/null || { echo "SKIP: $BASE not in this checkout's history"; exit 77; }

PAYLOAD=(machines/alienware/sbin/nyxus-autoupdate bin/nyxus-recover bin/nyxus-shell-supervisor bin/nyxus-shell-lkg
         bin/nyxus-session-watchdog systemd/user/nyxus-session-watchdog.service)
SR="$T/repo"
for f in scripts/owner-boot-p04b-1218.sh "${PAYLOAD[@]}"; do mkdir -p "$SR/$(dirname "$f")"; cp -a "$REPO/$f" "$SR/$f"; done
S="$SR/scripts/owner-boot-p04b-1218.sh"
sha() { sha256sum "$1" | cut -d' ' -f1; }
# snapshot of a tree: path, type, mode, link target, content hash — to prove "nothing changed"
snap() { (cd "$1" && find . -printf '%p %y %m %l\n' | sort && find . -type f -exec sha256sum {} + | sort -k2); }
seed() {  # fresh fake root with the 12-18 live state
  R="$T/root-$1"; rm -rf "$R"
  mkdir -p "$R/usr/local/sbin" "$R/usr/local/bin" "$R/etc/systemd/user/default.target.wants" "$R/home/owner/.local/bin"
  git -C "$REPO" show "$BASE:machines/alienware/sbin/nyxus-autoupdate" > "$R/usr/local/sbin/nyxus-autoupdate"
  git -C "$REPO" show "$BASE:bin/nyxus-shell-supervisor" > "$R/usr/local/bin/nyxus-shell-supervisor"
  git -C "$REPO" show "$BASE:bin/nyxus-recover" > "$R/usr/local/bin/nyxus-recover"
  chmod 755 "$R"/usr/local/sbin/* "$R"/usr/local/bin/*
  ln -s /etc/systemd/user/nyxus-crashd.service "$R/etc/systemd/user/default.target.wants/nyxus-crashd.service"
}
run() { NYXUS_OS_ROOT="$R" bash "$S" "$@" > "$T/out" 2>&1; echo $?; }
OLD_AU=$(git -C "$REPO" show "$BASE:machines/alienware/sbin/nyxus-autoupdate" | sha256sum | cut -d' ' -f1)
OLD_SUP=$(git -C "$REPO" show "$BASE:bin/nyxus-shell-supervisor" | sha256sum | cut -d' ' -f1)
OLD_REC=$(git -C "$REPO" show "$BASE:bin/nyxus-recover" | sha256sum | cut -d' ' -f1)
ST=var/lib/nyxus/owner-steps/p04b-1218
W=etc/systemd/user/default.target.wants/nyxus-session-watchdog.service
NEWFILES=(usr/local/bin/nyxus-shell-lkg usr/local/bin/nyxus-session-watchdog etc/systemd/user/nyxus-session-watchdog.service)

# ── 1. dry run: plan, read-only ────────────────────────────────────────────────────────────────────
seed a; before=$(snap "$R")
rc=$(run --dry-run)
[[ $rc == 0 ]] && grep -q 'dry run OK: 7 change' "$T/out" && ok "dry run: OK, 7 changes planned" || bad "dry run rc=$rc: $(tail -3 "$T/out")"
grep -q "nyxus-recover ${OLD_REC:0:12} → $(sha "$REPO/bin/nyxus-recover" | cut -c1-12)" "$T/out" && ok "dry run: nyxus-recover is replaced by the T-0154 one" || bad "recover plan line: $(grep recover "$T/out")"
grep -q 'nyxus-shell-supervisor 1c020e6aef9d → 69e5d837c5bf (533 → 884 lines)' "$T/out" && ok "dry run: names the supervisor hashes and sizes" || bad "supervisor plan line: $(grep supervisor "$T/out")"
[[ "$(snap "$R")" == "$before" ]] && ok "dry run wrote nothing" || bad "dry run changed the fake root"
rc=$(run); [[ $rc == 0 ]] && grep -q 'dry run' "$T/out" && ok "no argument = dry run" || bad "default mode rc=$rc"

# ── 2. apply ───────────────────────────────────────────────────────────────────────────────────────
sup_ino=$(stat -c %i "$R/usr/local/bin/nyxus-shell-supervisor")
rc=$(run --apply)
[[ $rc == 0 ]] && ok "apply: rc 0" || bad "apply rc=$rc: $(tail -5 "$T/out")"
allnew=1; for f in "${PAYLOAD[@]}"; do
  case "$f" in machines/*) d=usr/local/sbin/${f##*/} ;; systemd/*) d=etc/systemd/user/${f##*/} ;; *) d=usr/local/bin/${f##*/} ;; esac
  [[ "$(sha "$R/$d")" == "$(sha "$SR/$f")" ]] || { allnew=0; bad "apply: /$d not the new file"; }
done; (( allnew )) && ok "apply: all 6 targets are byte-identical to the pinned sources"
[[ "$(stat -c %a "$R/usr/local/bin/nyxus-session-watchdog")" == 755 && "$(stat -c %a "$R/etc/systemd/user/nyxus-session-watchdog.service")" == 644 ]] \
  && ok "apply: modes 755 (tools) / 644 (unit)" || bad "apply: modes wrong"
[[ "$(stat -c %i "$R/usr/local/bin/nyxus-shell-supervisor")" != "$sup_ino" ]] && ok "apply: supervisor replaced by rename (new inode: the running one is untouched)" || bad "supervisor rewritten in place"
[[ "$(readlink "$R/$W")" == /etc/systemd/user/nyxus-session-watchdog.service ]] && ok "apply: enabled globally (wants link → /etc/systemd/user/…)" || bad "wants link: $(readlink "$R/$W")"
[[ -L "$R/etc/systemd/user/default.target.wants/nyxus-crashd.service" ]] && ok "apply: other wants links untouched" || bad "crashd link touched"
[[ "$(sha "$R/$ST/backup/usr/local/sbin/nyxus-autoupdate")" == "$OLD_AU" && "$(sha "$R/$ST/backup/usr/local/bin/nyxus-shell-supervisor")" == "$OLD_SUP" ]] \
  && ok "apply: backups of both replaced files are the old versions" || bad "backups wrong"
[[ "$(sha "$R/$ST/backup/usr/local/bin/nyxus-recover")" == "$OLD_REC" ]] && ok "apply: the nyxus-recover it replaced is in the backup" || bad "recover backup wrong"
[[ ! -e "$R/etc/systemd/user/nyxus-session-watchdog.service.d" ]] && ok "apply: no log-only drop-in without the flag" || bad "drop-in created"
[[ "$(wc -l < "$R/$ST/applied")" == 7 ]] && ok "apply: 7 changes recorded for --undo" || bad "applied manifest: $(cat "$R/$ST/applied")"
grep -q 'systemctl --user daemon-reload && systemctl --user start nyxus-session-watchdog.service' "$T/out" && ok "apply: tells the owner how to start it now (as themself)" || bad "no start hint"
! compgen -G "$R/usr/local/*/.*p04b-1218*" >/dev/null && ok "apply: no temp files left" || bad "temp files left: $(compgen -G "$R/usr/local/*/.*p04b-1218*")"

# ── 3. re-apply / dry run after apply = nothing to do ─────────────────────────────────────────────
after=$(snap "$R")
rc=$(run --apply); [[ $rc == 0 ]] && grep -q 'nothing to do' "$T/out" && [[ "$(snap "$R")" == "$after" ]] && ok "re-apply: nothing to do, nothing changed" || bad "re-apply rc=$rc: $(tail -3 "$T/out")"
rc=$(run --dry-run); [[ $rc == 0 ]] && grep -q 'nothing to do (already applied)' "$T/out" && ok "dry run after apply: already applied" || bad "dry run after apply rc=$rc"

# ── 4. undo refuses after a later edit, changes nothing ───────────────────────────────────────────
cp -a "$R/usr/local/bin/nyxus-shell-supervisor" "$T/sup.keep"; echo "# local edit" >> "$R/usr/local/bin/nyxus-shell-supervisor"
mid=$(snap "$R")
rc=$(run --undo); [[ $rc == 3 ]] && grep -q 'nyxus-shell-supervisor changed after --apply' "$T/out" && [[ "$(snap "$R")" == "$mid" ]] \
  && ok "undo refuses (3) when a target was edited after apply; nothing changed" || bad "undo after edit rc=$rc: $(tail -3 "$T/out")"
cp -a "$T/sup.keep" "$R/usr/local/bin/nyxus-shell-supervisor"

# ── 5. undo ────────────────────────────────────────────────────────────────────────────────────────
rc=$(run --undo)
[[ $rc == 0 ]] && ok "undo: rc 0" || bad "undo rc=$rc: $(tail -5 "$T/out")"
[[ "$(sha "$R/usr/local/sbin/nyxus-autoupdate")" == "$OLD_AU" && "$(sha "$R/usr/local/bin/nyxus-shell-supervisor")" == "$OLD_SUP" ]] \
  && ok "undo: both replaced files are byte-for-byte the old ones" || bad "undo: not restored"
gone=1; for f in "${NEWFILES[@]}" "$W"; do [[ -e "$R/$f" || -L "$R/$f" ]] && { gone=0; bad "undo: /$f still in place"; }; done
(( gone )) && ok "undo: the 3 new files and the wants link are out of place"
arch=$(compgen -G "$R/$ST.undone-*" | head -1)
[[ -n "$arch" && ! -e "$R/$ST" ]] && ok "undo: state dir archived as ${arch##*/}, not deleted" || bad "undo: state dir not archived"
kept=1; for n in "${NEWFILES[@]}" usr/local/bin/nyxus-shell-supervisor usr/local/sbin/nyxus-autoupdate; do
  [[ -f "$arch/removed-by-undo/$n" && ! -L "$arch/removed-by-undo/$n" ]] || { kept=0; bad "undo: /$n not kept in removed-by-undo"; }
done
[[ "$(readlink "$arch/removed-by-undo/$W")" == /etc/systemd/user/nyxus-session-watchdog.service ]] || { kept=0; bad "undo: the wants link not kept"; }
(( kept )) && ok "undo: everything it took away is kept in removed-by-undo at its own path (nothing deleted)"
# VER-0004: the unit file and the wants link share one name; with one flat dir the second mv overwrote the first
[[ -f "$arch/removed-by-undo/etc/systemd/user/nyxus-session-watchdog.service" && -L "$arch/removed-by-undo/$W" ]] \
  && ok "undo: the unit FILE and the wants LINK (same basename) are both kept — no collision" || bad "undo: basename collision"
rc=$(run --dry-run); [[ $rc == 0 ]] && grep -q 'dry run OK: 7 change' "$T/out" && ok "after undo the step can be applied again" || bad "dry run after undo rc=$rc"
rc=$(run --undo); [[ $rc == 3 ]] && grep -q 'no --apply recorded' "$T/out" && ok "a second undo refuses (3)" || bad "second undo rc=$rc"

# ── 6. --watchdog-log-only, then --undo-log-only, then undo ───────────────────────────────────────
seed b
rc=$(run --apply --watchdog-log-only)
D="$R/etc/systemd/user/nyxus-session-watchdog.service.d/50-log-only.conf"
[[ $rc == 0 ]] && grep -qx 'Environment=NYXUS_WD_DRY_RUN=1' "$D" && [[ "$(stat -c %a "$D")" == 644 ]] && ok "log-only: drop-in sets NYXUS_WD_DRY_RUN=1 (the watchdog's own switch)" || bad "log-only rc=$rc"
grep -q 'NYXUS_WD_DRY_RUN' "$REPO/bin/nyxus-session-watchdog" && ok "log-only: the watchdog reads NYXUS_WD_DRY_RUN" || bad "watchdog has no NYXUS_WD_DRY_RUN"
rc=$(run --undo-log-only); [[ $rc == 0 && ! -e "$D" ]] && compgen -G "$R/$ST/log-only-archive/50-log-only.conf-*" >/dev/null && ok "--undo-log-only arms it, drop-in archived" || bad "undo-log-only rc=$rc"
rc=$(run --undo-log-only); [[ $rc == 3 ]] && ok "--undo-log-only twice refuses (3)" || bad "second undo-log-only rc=$rc"
rc=$(run --undo); [[ $rc == 0 && "$(sha "$R/usr/local/bin/nyxus-shell-supervisor")" == "$OLD_SUP" ]] && ok "undo after --undo-log-only: clean" || bad "undo after log-only rc=$rc: $(tail -3 "$T/out")"
rc=$(run --apply --watchdog-log-only); rc2=$(run --undo)
[[ $rc == 0 && $rc2 == 0 && ! -e "$D" ]] && ok "undo also takes the log-only drop-in away" || bad "undo with drop-in rc=$rc/$rc2: $(tail -3 "$T/out")"

# ── 7. refusals: unknown target, tampered source, shadow warning, usage ───────────────────────────
seed c; echo "# someone's hotfix" >> "$R/usr/local/bin/nyxus-shell-supervisor"; before=$(snap "$R")
rc=$(run --dry-run); [[ $rc == 3 ]] && grep -q 'not the version this was built on' "$T/out" && ok "dry run: unknown supervisor → would refuse (3)" || bad "unknown target dry rc=$rc"
rc=$(run --apply); [[ $rc == 3 && "$(snap "$R")" == "$before" ]] && ok "apply: unknown supervisor → refused, nothing changed" || bad "unknown target apply rc=$rc"
seed d; before=$(snap "$R"); cp -a "$SR/bin/nyxus-shell-lkg" "$T/lkg.keep"; echo "# tamper" >> "$SR/bin/nyxus-shell-lkg"
rc=$(run --apply); [[ $rc == 3 && "$(snap "$R")" == "$before" ]] && grep -q 'changed after review' "$T/out" && ok "apply: a source that differs from its pin → refused, nothing changed" || bad "tampered source rc=$rc"
cp -a "$T/lkg.keep" "$SR/bin/nyxus-shell-lkg"
seed e; printf '#!/bin/bash\n' > "$R/home/owner/.local/bin/nyxus-shell-supervisor"
rc=$(run --dry-run); [[ $rc == 0 ]] && grep -q '/home/owner/.local/bin/nyxus-shell-supervisor shadows' "$T/out" && ok "warns about a ~/.local/bin shadow (and leaves it alone)" || bad "no shadow warning rc=$rc"
[[ "$(cat "$R/home/owner/.local/bin/nyxus-shell-supervisor")" == '#!/bin/bash' ]] && ok "shadow file untouched" || bad "shadow touched"
rc=$(run --bogus); [[ $rc == 2 ]] && ok "unknown option → usage (2)" || bad "usage rc=$rc"
rc=$(run --undo --watchdog-log-only); [[ $rc == 2 ]] && ok "--watchdog-log-only only goes with --apply / --dry-run (2)" || bad "flag combo rc=$rc"
# (cycle 4) the REAL root is only ever run as a non-root user: run as root, this test must never reach --apply on /
if [[ "$(id -u)" -ne 0 ]]; then
  rc=$(env -u NYXUS_OS_ROOT bash "$S" --apply > "$T/out" 2>&1; echo $?)
  [[ $rc == 2 ]] && grep -q 'with sudo' "$T/out" && ok "real root, not root: --apply refuses before anything (2)" || bad "non-root apply rc=$rc"
fi

# ── 8. auto-rollback when a write fails half way ──────────────────────────────────────────────────
seed f; before=$(snap "$R")
chmod 555 "$R/usr/local/bin"         # autoupdate (in sbin) gets replaced, then the supervisor write fails
rc=$(run --apply)
chmod 755 "$R/usr/local/bin"
[[ $rc == 4 ]] && grep -q 'could not install /usr/local/bin/nyxus-recover' "$T/out" && ok "failed write → exit 4 (failed + rolled back), names the file" || bad "rollback rc=$rc: $(tail -6 "$T/out")"
[[ "$(sha "$R/usr/local/sbin/nyxus-autoupdate")" == "$OLD_AU" && "$(sha "$R/usr/local/bin/nyxus-shell-supervisor")" == "$OLD_SUP" ]] \
  && ok "rollback: the already-replaced autoupdate is back to the old file" || bad "rollback did not restore"
for f in "${NEWFILES[@]}" "$W"; do [[ -e "$R/$f" || -L "$R/$f" ]] && bad "rollback left /$f"; done
[[ ! -e "$R/$ST/applied" ]] && compgen -G "$R/$ST/rolled-back-*/applied.rolled-back" >/dev/null && ok "rollback: no apply recorded (the rolled-back record is kept)" || bad "applied left after rollback"
rc=$(run --dry-run); [[ $rc == 0 ]] && grep -q 'dry run OK: 7 change' "$T/out" && ok "after a rollback the step can run again" || bad "dry run after rollback rc=$rc"

# ── 10. Stage-1 VER-0004 (cycle 2) regressions ────────────────────────────────────────────────────
# 10a. exactly one mode: `--dry-run --apply` used to APPLY (the last mode won)
seed g; before=$(snap "$R"); allrej=1
for args in "--dry-run --apply" "--apply --dry-run" "--apply --undo" "--undo --apply" "--apply --apply" "--apply --help" \
            "--help --apply" "--watchdog-log-only" "--watchdog-log-only --apply --watchdog-log-only" "--undo-log-only --undo"; do
  # shellcheck disable=SC2086  # split on purpose
  rc=$(run $args); [[ $rc == 2 ]] || { allrej=0; bad "'$args' rc=$rc"; }
done
(( allrej )) && [[ "$(snap "$R")" == "$before" ]] && ok "conflicting/duplicate modes and a bare --watchdog-log-only: usage (2), nothing changed" || bad "a mode combination changed the root"
rc=$(run --dry-run --watchdog-log-only); [[ $rc == 0 ]] && grep -q 'will be CREATED (watchdog log-only)' "$T/out" && [[ "$(snap "$R")" == "$before" ]] \
  && ok "--dry-run --watchdog-log-only previews the drop-in, read-only" || bad "dry-run log-only rc=$rc"
rc=$(run --help); [[ $rc == 0 ]] && grep -q 'OWNER RUNS THIS BY HAND' "$T/out" && ok "--help alone: help (0)" || bad "help rc=$rc"

# 10b. a drop-in directory the owner already had: --apply/--undo never move it or what is in it
seed h; D="$R/etc/systemd/user/nyxus-session-watchdog.service.d/50-log-only.conf"; mkdir -p "$R/etc/systemd/user/nyxus-session-watchdog.service.d"; printf '[Service]\nNice=5\n' > "$R/etc/systemd/user/nyxus-session-watchdog.service.d/10-mine.conf"
rc=$(run --apply --watchdog-log-only); rc2=$(run --undo)
[[ $rc == 0 && $rc2 == 0 && -f "$R/etc/systemd/user/nyxus-session-watchdog.service.d/10-mine.conf" && ! -e "$D" ]] \
  && ok "pre-existing drop-in dir (with the owner's own file): undo leaves the dir and the file in place" || bad "owner's drop-in dir touched rc=$rc/$rc2: $(tail -3 "$T/out")"
# …and a drop-in directory --apply made is archived by undo (so the tree is as before)
seed h2; before=$(snap "$R"); rc=$(run --apply --watchdog-log-only); rc2=$(run --undo)
arch=$(compgen -G "$R/$ST.undone-*" | head -1)
[[ $rc == 0 && $rc2 == 0 && ! -e "$R/etc/systemd/user/nyxus-session-watchdog.service.d" && -d "$arch/removed-by-undo/empty-dirs/%etc%systemd%user%nyxus-session-watchdog.service.d" ]] \
  && [[ -z "$(ls -A "$arch/removed-by-undo/empty-dirs/%etc%systemd%user%nyxus-session-watchdog.service.d")" ]] \
  && ok "a drop-in dir made by --apply is moved into removed-by-undo once empty" || bad "made drop-in dir left: $(ls "$R/etc/systemd/user")"
# 10c. same-second apply/undo/apply/undo: two archives, never one nested in the other
seed i; r1=$(run --apply); r2=$(run --undo); r3=$(run --apply); r4=$(run --undo)
n=$(compgen -G "$R/$ST.undone-*" | wc -l)
[[ "$r1$r2$r3$r4" == 0000 && $n == 2 ]] && ! compgen -G "$R/$ST.undone-*/p04b-1218*" >/dev/null && ok "two undos in a row: two separate archives, none nested" || bad "archives: rc=$r1$r2$r3$r4 n=$n $(ls "$R/var/lib/nyxus/owner-steps")"
# 10d. NYXUS_OS_ROOT with a trailing slash: recorded paths are the in-root ones
seed j; rc=$(NYXUS_OS_ROOT="$R/" bash "$S" --apply > "$T/out" 2>&1; echo $?)
[[ $rc == 0 ]] && ! grep -qvE '^/(usr|etc)/' "$R/$ST/applied" && ok "NYXUS_OS_ROOT=<root>/: applied records /usr/… and /etc/… paths" || bad "trailing slash rc=$rc: $(cat "$R/$ST/applied")"
rc=$(NYXUS_OS_ROOT="$R/" bash "$S" --undo > "$T/out" 2>&1; echo $?); [[ $rc == 0 && "$(sha "$R/usr/local/sbin/nyxus-autoupdate")" == "$OLD_AU" ]] && ok "…and undo with it restores" || bad "trailing slash undo rc=$rc"
# 10e. symlinks and non-regular targets are refused before anything changes
seed k; ln -s /usr/bin/true "$R/usr/local/bin/nyxus-shell-lkg"; before=$(snap "$R")
rc=$(run --apply); [[ $rc == 3 && "$(snap "$R")" == "$before" ]] && grep -q 'nyxus-shell-lkg is symlink' "$T/out" && ok "a symlink where a new file goes: refused, nothing changed" || bad "symlink target rc=$rc: $(grep lkg "$T/out")"
seed l; mkdir "$R/usr/local/bin/nyxus-session-watchdog"; before=$(snap "$R")
rc=$(run --apply); [[ $rc == 3 && "$(snap "$R")" == "$before" ]] && grep -q 'nyxus-session-watchdog is not-a-regular-file' "$T/out" && ok "a directory where a file goes: refused" || bad "dir target rc=$rc"
seed m; mkdir -p "$T/elsewhere"; mv "$R/etc/systemd/user/default.target.wants" "$T/wants.moved"
ln -s "$T/elsewhere" "$R/etc/systemd/user/default.target.wants"; before=$(snap "$R")
rc=$(run --apply); [[ $rc == 3 && "$(snap "$R")" == "$before" && -z "$(ls -A "$T/elsewhere")" ]] && grep -q 'default.target.wants is a symlink' "$T/out" \
  && ok "a symlinked directory on the way: refused, nothing written through it" || bad "symlinked dir rc=$rc"
# 10f. undo / undo-log-only refuse a target swapped for a symlink (even one to identical bytes)
seed n; D="$R/etc/systemd/user/nyxus-session-watchdog.service.d/50-log-only.conf"; rc=$(run --apply --watchdog-log-only)
cp -a "$R/usr/local/bin/nyxus-shell-lkg" "$T/lkg.same"; mv "$R/usr/local/bin/nyxus-shell-lkg" "$T/lkg.real"; ln -s "$T/lkg.same" "$R/usr/local/bin/nyxus-shell-lkg"
mid=$(snap "$R"); rc=$(run --undo)
[[ $rc == 3 && "$(snap "$R")" == "$mid" ]] && grep -q 'nyxus-shell-lkg changed after --apply' "$T/out" && ok "undo refuses a target turned into a symlink (same bytes)" || bad "undo symlink rc=$rc"
cp "$D" "$T/dropin.same"; mv "$D" "$T/dropin.real"; ln -s "$T/dropin.same" "$D"; mid=$(snap "$R")
rc=$(run --undo-log-only); [[ $rc == 3 && "$(snap "$R")" == "$mid" ]] && grep -q 'is a symlink' "$T/out" && ok "--undo-log-only refuses a symlinked drop-in" || bad "undo-log-only symlink rc=$rc"
# 10g. the log-only drop-in is verified: written with the wrong mode → rolled back (exit 4)
seed o; before=$(snap "$R"); mkdir -p "$T/nochmod"; printf '#!/bin/sh\nexit 0\n' > "$T/nochmod/chmod"; chmod 755 "$T/nochmod/chmod"
rc=$(umask 077; NYXUS_OS_ROOT="$R" PATH="$T/nochmod:$PATH" bash "$S" --apply --watchdog-log-only > "$T/out" 2>&1; echo $?)
[[ $rc == 4 ]] && grep -q 'not the log-only drop-in with mode 644 (mode 600)' "$T/out" && ok "drop-in with mode 600 caught by verify → rolled back (4)" || bad "drop-in verify rc=$rc: $(tail -4 "$T/out")"
diff <(echo "$before") <(snap "$R" | grep -vE '^\./var( |/lib( |/nyxus( |/owner-steps)))|owner-steps/p04b-1218') > "$T/d" && ok "…and every target is as before" || { bad "drop-in rollback left changes"; sed 's/^/      /' "$T/d"; }
# 10h. a failing state write (applied-at) rolls back instead of dying half way under set -e
seed p; mkdir -p "$R/$ST/applied-at"; before=$(snap "$R")
rc=$(run --apply); [[ $rc == 3 && "$(snap "$R")" == "$before" ]] && grep -q 'p04b-1218/applied-at exists and is not a regular file' "$T/out" && ok "applied-at not a file → refused up front (3, cycle-3 B2 check), named" || bad "applied-at rc=$rc: $(tail -3 "$T/out")"
[[ "$(sha "$R/usr/local/sbin/nyxus-autoupdate")" == "$OLD_AU" && ! -e "$R/usr/local/bin/nyxus-shell-lkg" ]] && ok "…no target was touched" || bad "applied-at: targets changed"
# 10i. interrupted (TERM) between writing a temp file and renaming it: rolled back, the partial temp moved aside
seed q; mkdir -p "$T/slowinst"; cat > "$T/slowinst/install" <<'EOF'
#!/bin/bash
n=$(( $(cat "$WDIR/n" 2>&1 || echo 0) + 1 )); echo $n > "$WDIR/n"
/usr/bin/install "$@" || exit 1
if (( n == 3 )); then kill -TERM "$PPID"; fi
EOF
cat > "$T/slowinst/cmp" <<'EOF'
#!/bin/bash
kill -TERM "$PPID"    # a second TERM while the rollback runs (cmp is only called there in this run)
exec /usr/bin/cmp "$@"
EOF
chmod 755 "$T/slowinst/install" "$T/slowinst/cmp"; : > "$T/n"
rc=$(WDIR="$T" NYXUS_OS_ROOT="$R" PATH="$T/slowinst:$PATH" timeout -k 5 60 bash "$S" --apply > "$T/out" 2>&1; echo $?)
[[ $rc == 4 ]] && grep -q interrupted "$T/out" && [[ "$(grep -c '^rolling back' "$T/out")" == 1 ]] && ok "TERM mid-apply, and again DURING the rollback → one rollback, finished, exit 4" || bad "interrupt rc=$rc: $(tail -5 "$T/out")"
[[ "$(sha "$R/usr/local/sbin/nyxus-autoupdate")" == "$OLD_AU" && "$(sha "$R/usr/local/bin/nyxus-shell-supervisor")" == "$OLD_SUP" && ! -e "$R/usr/local/bin/nyxus-shell-lkg" ]] \
  && ok "…every target back" || bad "interrupt: targets not restored"
! compgen -G "$R/usr/local/*/.*p04b-1218*" >/dev/null && compgen -G "$R/$ST/rolled-back-*/partial/usr/local/bin/.*p04b-1218*" >/dev/null \
  && ok "…the half-installed temp file was moved into rolled-back-*/partial (not left, not deleted)" || bad "partial temp: $(compgen -G "$R/usr/local/*/.*p04b-1218*")"

# ── 11. Stage-1 VER-0019 (cycle 3) regressions ────────────────────────────────────────────────────
# 11a (B1). every directory made by --apply (here /etc/systemd and all below it) is archived flat under empty-dirs:
# no nyxus-session-watchdog.service.d/nyxus-session-watchdog.service.d, nothing left, by --undo AND by a rollback
nested() { find "$1" -path '*nyxus-session-watchdog.service.d/nyxus-session-watchdog.service.d*' -print -quit; }
seed r; rm -rf "$R/etc/systemd"; before=$(snap "$R")
rc=$(run --apply --watchdog-log-only); rc2=$(run --undo); arch=$(compgen -G "$R/$ST.undone-*" | head -1)
ed="$arch/removed-by-undo/empty-dirs"
[[ $rc == 0 && $rc2 == 0 && ! -e "$R/etc/systemd" && -z "$(nested "$arch")" ]] \
  && [[ -d "$ed/%etc%systemd" && -d "$ed/%etc%systemd%user" && -d "$ed/%etc%systemd%user%default.target.wants" && -d "$ed/%etc%systemd%user%nyxus-session-watchdog.service.d" ]] \
  && ok "B1: undo archives 4 made dirs flat in empty-dirs, none nested, /etc/systemd gone again" || { bad "B1 undo dirs rc=$rc/$rc2"; tail -8 "$T/out"; find "$arch" | sed 's/^/      /'; }
seed r2; rm -rf "$R/etc/systemd"; before=$(snap "$R")
rc=$(umask 077; NYXUS_OS_ROOT="$R" PATH="$T/nochmod:$PATH" bash "$S" --apply --watchdog-log-only > "$T/out" 2>&1; echo $?)
rb=$(compgen -G "$R/$ST/rolled-back-*" | head -1)
[[ $rc == 4 && ! -e "$R/etc/systemd" && -n "$rb" && -z "$(nested "$rb")" && -d "$rb/empty-dirs/%etc%systemd" ]] \
  && ! compgen -G "$R/usr/local/*/*p04b-1218*" >/dev/null \
  && ok "B1: rollback archives made dirs flat too, no nesting, no visible temp in /usr/local" || { bad "B1 rollback dirs rc=$rc"; tail -8 "$T/out"; }
# 11b (B2). a DANGLING $STATE/applied symlink: refused before `: >` can create its target
seed s; mkdir -p "$R/$ST"; ln -s "$T/dangle.out" "$R/$ST/applied"; before=$(snap "$R")
rc=$(run --apply); [[ $rc == 3 && ! -e "$T/dangle.out" && "$(snap "$R")" == "$before" ]] && grep -q 'applied is a symlink (dangling or not)' "$T/out" \
  && ok "B2: dangling \$STATE/applied symlink: refused, nothing written through it" || bad "B2 dangling rc=$rc exists=$([[ -e "$T/dangle.out" ]] && echo yes)"
# 11c (B2). --undo refuses a symlinked parent dir and a symlinked state subdir
seed t; rc=$(run --apply); mv "$R/usr/local/sbin" "$T/sbin.real"; ln -s "$T/sbin.real" "$R/usr/local/sbin"; mid=$(snap "$R"); ms=$(snap "$T/sbin.real")
rc=$(run --undo); [[ $rc == 3 && "$(snap "$R")" == "$mid" && "$(snap "$T/sbin.real")" == "$ms" ]] && grep -q '/usr/local/sbin is a symlink' "$T/out" \
  && ok "B2: --undo with /usr/local/sbin symlinked: refused, nothing written through it" || bad "B2 undo parent rc=$rc"
seed t2; rc=$(run --apply); mv "$R/$ST/backup" "$T/backup.real"; ln -s "$T/backup.real" "$R/$ST/backup"; mid=$(snap "$R")
rc=$(run --undo); [[ $rc == 3 && "$(snap "$R")" == "$mid" ]] && grep -q 'p04b-1218/backup is a symlink' "$T/out" && ok "B2: --undo with \$STATE/backup symlinked: refused" || bad "B2 undo backup rc=$rc"
seed t3; rc=$(run --apply --watchdog-log-only); mkdir -p "$T/la"; ln -s "$T/la" "$R/$ST/log-only-archive"; mid=$(snap "$R")
rc=$(run --undo-log-only); [[ $rc == 3 && "$(snap "$R")" == "$mid" && -z "$(ls -A "$T/la")" ]] && ok "B2: --undo-log-only with a symlinked log-only-archive: refused" || bad "B2 log-only-archive rc=$rc"
seed t4; rc=$(run --apply --watchdog-log-only); rc=$(run --undo-log-only)
[[ $rc == 0 ]] && ! grep -q 50-log-only "$R/$ST/applied" && ! compgen -G "$R/$ST/.applied.*" >/dev/null && ! compgen -G "$R/$ST/applied.tmp" >/dev/null \
  && ok "B2: --undo-log-only rewrites applied via a dot temp, none left" || bad "B2 undo-log-only rewrite rc=$rc"
# 11d (B4, cycle 4). NYXUS_OS_ROOT that is the real root in ANY spelling, a symlink, or no directory: refused (3)
# before a single path is derived from it — never "the real root with the root check skipped". Run as a non-root
# user only (a regression that let one through must not be able to touch /).
if [[ "$EUID" -ne 0 ]]; then
  ln -s / "$T/to-root"; ln -s "$T/root-a" "$T/to-fake"
  b4=1
  for v in / /// /. /./ //./ /tmp/.. /tmp/../ /usr/.. "$T/to-root" "$T/to-root/" "$T/to-fake" "$T/no-such-dir" "$(realpath --relative-to="$PWD" /)"; do
    for m in --undo --apply --undo-log-only --dry-run; do
      rc=$(NYXUS_OS_ROOT="$v" bash "$S" "$m" > "$T/out" 2>&1; echo $?)
      if [[ $rc != 3 ]] || ! grep -q 'is not a fake root' "$T/out"; then b4=0; bad "B4: NYXUS_OS_ROOT=$v $m → rc=$rc: $(head -2 "$T/out")"; fi
    done
  done
  (( b4 )) && ok "B4: NYXUS_OS_ROOT = / /// /. /./ //./ /tmp/.. /usr/.. relative-to-/ symlink-to-/ symlink-to-fake missing-dir → all refused (3) in every mode"
fi
seed b4c; rc=$(NYXUS_OS_ROOT="$R/usr/.." bash "$S" --dry-run > "$T/out" 2>&1; echo $?)
[[ $rc == 0 ]] && grep -q 'dry run OK: 7 change' "$T/out" && ok "B4: a fake root given as \$R/usr/.. is made canonical and works" || bad "B4 canonical rc=$rc: $(tail -3 "$T/out")"
# polish: an existing drop-in with this step's bytes but mode 600 is a pre-flight FAIL, not "already there"
seed u; rc=$(run --apply --watchdog-log-only); chmod 600 "$R/etc/systemd/user/nyxus-session-watchdog.service.d/50-log-only.conf"
rc=$(run --dry-run --watchdog-log-only); [[ $rc == 3 ]] && grep -q "has this step's bytes but mode 600, not 644" "$T/out" && ok "pre-flight checks the drop-in mode (600 → FAIL)" || bad "dropin mode rc=$rc"
# polish: TERM during --undo is ignored: the undo finishes (every target back, exit 0)
seed v; rc=$(run --apply); mkdir -p "$T/termcp"; cat > "$T/termcp/cp" <<'EOF'
#!/bin/bash
if [[ ! -e "$WDIR/cp-term.done" ]]; then : > "$WDIR/cp-term.done"; kill -TERM "$PPID"; kill -INT "$PPID"; fi
exec /usr/bin/cp "$@"
EOF
chmod 755 "$T/termcp/cp"; rm -f "$T/cp-term.done"
rc=$(WDIR="$T" NYXUS_OS_ROOT="$R" PATH="$T/termcp:$PATH" timeout -k 5 60 bash "$S" --undo > "$T/out" 2>&1; echo $?)
[[ $rc == 0 && -e "$T/cp-term.done" && "$(sha "$R/usr/local/sbin/nyxus-autoupdate")" == "$OLD_AU" && "$(sha "$R/usr/local/bin/nyxus-shell-supervisor")" == "$OLD_SUP" && ! -e "$R/usr/local/bin/nyxus-shell-lkg" ]] \
  && ok "TERM + INT during --undo: ignored, the undo finishes (exit 0, all back)" || bad "undo TERM rc=$rc: $(tail -3 "$T/out")"

# ── 12. cycle 4 (VER-0034) ─────────────────────────────────────────────────────────────────────────
# B2: a symlink (dangling or not) or a directory where a BACKUP goes is refused before anything is written
for kind in dangling live dir; do
  seed "b2$kind"; mkdir -p "$R/$ST/backup/usr/local/bin"; : > "$T/victim.$kind"
  case $kind in
    dangling) ln -s "$T/nowhere.$kind" "$R/$ST/backup/usr/local/bin/nyxus-shell-supervisor" ;;
    live)     ln -s "$T/victim.$kind" "$R/$ST/backup/usr/local/bin/nyxus-shell-supervisor" ;;
    dir)      mkdir "$R/$ST/backup/usr/local/bin/nyxus-shell-supervisor" ;;
  esac
  before=$(snap "$R")
  rc=$(run --apply)
  [[ $rc == 3 && "$(snap "$R")" == "$before" && ! -s "$T/victim.$kind" && ! -e "$T/nowhere.$kind" ]] \
    && grep -q 'backup/usr/local/bin/nyxus-shell-supervisor' "$T/out" \
    && ok "B2: \$STATE/backup\$dst is a $kind → --apply refused, nothing written through it" || bad "B2 backup $kind rc=$rc: $(grep FAIL "$T/out" | head -2)"
done
# B2: a backup swapped for a symlink after --apply: --undo refuses, the link's target is never copied in
seed b2u; rc=$(run --apply); : > "$T/foreign"; echo FOREIGN > "$T/foreign"
mv "$R/$ST/backup/usr/local/sbin/nyxus-autoupdate" "$T/au.bak"; ln -s "$T/foreign" "$R/$ST/backup/usr/local/sbin/nyxus-autoupdate"; mid=$(snap "$R")
rc=$(run --undo); [[ $rc == 3 && "$(snap "$R")" == "$mid" ]] && ! grep -q FOREIGN "$R/usr/local/sbin/nyxus-autoupdate" \
  && ok "B2: --undo with a symlinked backup file: refused, nothing copied" || bad "B2 undo backup link rc=$rc"
# atomicity: no predictable $$ temp name is left in the script; an --apply + --undo leaves no temp anywhere
nop=1; grep -nE '\$\$' "$S" | grep -vE '^[0-9]+:[[:space:]]*#' && nop=0
(( nop )) && ok "no \$\$ temp names in the script (mktemp only)" || bad "a \$\$ name is still in the script"
seed tmpx; rc=$(run --apply --watchdog-log-only); rc2=$(run --undo-log-only); rc3=$(run --undo)
left=$(find "$R" -name '.*p04b-1218*' -print)
[[ $rc == 0 && $rc2 == 0 && $rc3 == 0 && -z "$left" ]] && ok "apply → undo-log-only → undo: no temp file left anywhere" || bad "temps left rc=$rc/$rc2/$rc3: $left"
# B2/atomicity: a failed write parks its mktemp temp in rolled-back-*/partial (not deleted, not under the real name)
mkdir -p "$T/failmv"; cat > "$T/failmv/mv" <<'EOF'
#!/bin/bash
for a in "$@"; do :; done
if [[ "$a" == "$FAILMV_AT" ]]; then echo "mv: simulated failure" >&2; exit 1; fi
exec /usr/bin/mv "$@"
EOF
chmod 755 "$T/failmv/mv"
seed tmpy; before=$(snap "$R"); rc=$(FAILMV_AT="$(realpath "$R")/usr/local/bin/nyxus-shell-supervisor" NYXUS_OS_ROOT="$R" PATH="$T/failmv:$PATH" bash "$S" --apply > "$T/out" 2>&1; echo $?)
rb=$(compgen -G "$R/$ST/rolled-back-*" | head -1)
[[ $rc == 4 ]] && compgen -G "$rb/partial/usr/local/bin/.nyxus-shell-supervisor.p04b-1218.new.*" >/dev/null && ! compgen -G "$R/usr/local/bin/.*" >/dev/null \
  && [[ "$(sha "$R/usr/local/sbin/nyxus-autoupdate")" == "$OLD_AU" && "$(sha "$R/usr/local/bin/nyxus-shell-supervisor")" == "$OLD_SUP" ]] \
  && ok "a failed rename: exit 4, the mktemp temp is parked in rolled-back-*/partial, targets are the old files" || { bad "failed mv rc=$rc"; tail -6 "$T/out"; find "$R/$ST" | sed 's/^/      /'; }
# fail closed: an empty `applied`, an unknown action
seed fc1; rc=$(run --apply); : > "$R/$ST/applied"; mid=$(snap "$R")
rc=$(run --undo); [[ $rc == 3 && "$(snap "$R")" == "$mid" ]] && grep -q 'applied is empty' "$T/out" && ok "fail closed: --undo on an empty applied → refused (3)" || bad "empty applied rc=$rc"
seed fc2; rc=$(run --apply); printf '/usr/local/bin/nyxus-recover\tfrobbed\n' >> "$R/$ST/applied"; mid=$(snap "$R")
rc=$(run --undo); [[ $rc == 3 && "$(snap "$R")" == "$mid" ]] && grep -q 'unknown entry' "$T/out" && ok "fail closed: --undo with an unknown action in applied → refused (3)" || bad "unknown act rc=$rc"
# --undo keeps going after one failure (set +e), puts back everything else, exit 5
seed u5; rc=$(run --apply); chmod 555 "$R/usr/local/sbin"
rc=$(run --undo); chmod 755 "$R/usr/local/sbin"
[[ $rc == 5 && "$(sha "$R/usr/local/bin/nyxus-shell-supervisor")" == "$OLD_SUP" && ! -e "$R/usr/local/bin/nyxus-shell-lkg" ]] && grep -q 'could not restore /usr/local/sbin/nyxus-autoupdate' "$T/out" \
  && ok "--undo: one restore fails → the rest are still put back, exit 5 names it" || { bad "undo partial rc=$rc"; tail -5 "$T/out"; }
# --undo-log-only: a grep I/O error (exit 2) is not "not listed": refused (3), drop-in untouched, temp parked
mkdir -p "$T/grep2"; cat > "$T/grep2/grep" <<'EOF'
#!/bin/bash
for a in "$@"; do :; done
if [[ "$a" == */.applied.p04b-1218.* ]]; then echo "grep: simulated I/O error" >&2; exit 2; fi
exec /usr/bin/grep "$@"
EOF
chmod 755 "$T/grep2/grep"
seed g2; rc=$(run --apply --watchdog-log-only); dsum=$(sha "$R/etc/systemd/user/nyxus-session-watchdog.service.d/50-log-only.conf"); asum=$(sha "$R/$ST/applied")
rc=$(NYXUS_OS_ROOT="$R" PATH="$T/grep2:$PATH" bash "$S" --undo-log-only > "$T/out" 2>&1; echo $?)
[[ $rc == 3 && "$(sha "$R/etc/systemd/user/nyxus-session-watchdog.service.d/50-log-only.conf")" == "$dsum" && "$(sha "$R/$ST/applied")" == "$asum" ]] \
  && grep -q 'grep exit 2' "$T/out" && compgen -G "$R/$ST/log-only-archive/partial/$ST/.applied.p04b-1218.*" >/dev/null && ! compgen -G "$R/$ST/.applied.*" >/dev/null \
  && ok "--undo-log-only: grep exit 2 → refused (3), drop-in and applied untouched, the temp parked" || { bad "grep2 rc=$rc"; cat "$T/out"; }
# pre-flight: a target that has the new bytes but the wrong mode is a FAIL, not "already the new version"
seed md; rc=$(run --apply); chmod 700 "$R/usr/local/bin/nyxus-shell-lkg"
rc=$(run --dry-run); [[ $rc == 3 ]] && grep -q 'nyxus-shell-lkg has the new bytes but mode 700, not 755' "$T/out" && ok "pre-flight checks the mode of an already-new target (700 → FAIL)" || bad "new-mode rc=$rc"
# SIGPIPE (Head #185): a dead stdout ends neither --apply (with its rollback) nor --undo half way
closed() {  # mode… : stdout+stderr into a pipe whose read end is already closed (every write: EPIPE / SIGPIPE)
  python3 -c 'import os, subprocess, sys
r, w = os.pipe(); os.close(r)
print(subprocess.run(sys.argv[1:], stdout=w, stderr=w).returncode)' env NYXUS_OS_ROOT="$R" "$@"
}
seed sp1; rc=$(closed bash "$S" --apply)
[[ $rc == 0 ]] && grep -q "^/usr/local/bin/nyxus-session-watchdog	created" "$R/$ST/applied" && [[ "$(sha "$R/usr/local/bin/nyxus-shell-supervisor")" != "$OLD_SUP" ]] \
  && ok "SIGPIPE: --apply into a closed pipe finishes (exit 0, applied)" || bad "closed apply rc=$rc"
rc=$(closed bash "$S" --undo)
[[ $rc == 0 && ! -e "$R/$ST" && "$(sha "$R/usr/local/bin/nyxus-shell-supervisor")" == "$OLD_SUP" ]] && compgen -G "$R/$ST.undone-*" >/dev/null \
  && ok "SIGPIPE: --undo into a closed pipe finishes (all back, state archived)" || bad "closed undo rc=$rc"
seed sp2; chmod 555 "$R/usr/local/bin"; rc=$(closed bash "$S" --apply); chmod 755 "$R/usr/local/bin"
[[ $rc == 4 && "$(sha "$R/usr/local/sbin/nyxus-autoupdate")" == "$OLD_AU" ]] && ok "SIGPIPE: a failing --apply into a closed pipe still rolls back (exit 4, autoupdate back)" || bad "closed failing apply rc=$rc"
hp=1; for h in say ok warn bad; do grep -E "^$h\(\) +\{ printf .*\|\| :; \}$" "$S" >/dev/null || { hp=0; bad "$h() can still fail under set -e"; }; done
(( hp )) && ok "the output helpers (say/ok/warn/bad) cannot fail under set -e"

# ── 9. the pins are this branch's real files and the live 12-18 state ─────────────────────────────
for f in "${PAYLOAD[@]}"; do grep -qF "$(sha "$REPO/$f")" "$REPO/scripts/owner-boot-p04b-1218.sh" || bad "pin for $f is stale"; done
# ── 13. cycle 5 ─────────────────────────────────────────────────────────────────────────────────────
# check-personal: no machine name in the script; the autoupdate payload is found by its pin, exactly one match
grep -qiE 'alienware|\bmsi\b|ideapad' "$S" && bad "a machine name is spelled out in the script" || ok "c5: no machine name in the script (check-personal)"
seed pin1; mkdir -p "$SR/machines/other/sbin"; cp -a "$SR/machines/alienware/sbin/nyxus-autoupdate" "$SR/machines/other/sbin/nyxus-autoupdate"
before=$(snap "$R"); rc=$(run --apply)
[[ $rc == 3 && "$(snap "$R")" == "$before" ]] && grep -q 'more than one machines/\*/sbin/nyxus-autoupdate matches the pin' "$T/out" \
  && ok "c5: two machines/*/sbin/nyxus-autoupdate with the pinned bytes → refused (3), nothing changed" || { bad "pin two rc=$rc"; tail -3 "$T/out"; }
echo '# other machine' >> "$SR/machines/other/sbin/nyxus-autoupdate"
rc=$(run --dry-run); [[ $rc == 0 ]] && grep -q 'dry run OK: 7 change' "$T/out" && ok "c5: another machine's (different) autoupdate is ignored" || { bad "pin other rc=$rc"; tail -3 "$T/out"; }
rm -r "$SR/machines/other"; mv "$SR/machines/alienware" "$T/au-away"
rc=$(run --dry-run); [[ $rc == 3 ]] && grep -q 'no machines/\*/sbin/nyxus-autoupdate in this checkout matches the pin' "$T/out" \
  && ok "c5: no matching autoupdate payload → refused (3)" || { bad "pin none rc=$rc"; tail -3 "$T/out"; }
mv "$T/au-away" "$SR/machines/alienware"
# VER (c5 FAIL): a repo autoupdate that changed AFTER --apply must never block --undo / --undo-log-only / --help
seed pin2; rc=$(run --apply --watchdog-log-only); cp -a "$SR/machines/alienware/sbin/nyxus-autoupdate" "$T/au.keep"
echo '# a later edit' >> "$SR/machines/alienware/sbin/nyxus-autoupdate"
rc=$(run --apply); [[ $rc == 3 ]] && grep -q 'no machines/\*/sbin/nyxus-autoupdate in this checkout matches the pin' "$T/out" \
  && ok "c6: a changed payload still refuses --apply (3)" || { bad "c6 changed apply rc=$rc"; tail -3 "$T/out"; }
rc=$(run --help); [[ $rc == 0 ]] && ok "c6: --help works with a changed payload" || bad "c6 help rc=$rc"
rc=$(run --undo-log-only); [[ $rc == 0 && ! -e "$R/etc/systemd/user/nyxus-session-watchdog.service.d/50-log-only.conf" ]] \
  && ok "c6: --undo-log-only works with a changed payload (0)" || { bad "c6 undo-log-only rc=$rc"; tail -3 "$T/out"; }
rc=$(run --undo); [[ $rc == 0 && "$(sha "$R/usr/local/sbin/nyxus-autoupdate")" == "$OLD_AU" && "$(sha "$R/usr/local/bin/nyxus-shell-supervisor")" == "$OLD_SUP" ]] \
  && ok "c6: --undo works with a changed payload (0, old files back) — the step stays reversible" || { bad "c6 undo rc=$rc"; tail -3 "$T/out"; }
cp -a "$T/au.keep" "$SR/machines/alienware/sbin/nyxus-autoupdate"

# cut-off --apply (kill -9 / power loss): `applied` without `applied-complete`. --apply and --undo both refuse (3),
# change nothing, and print the put-back commands; running exactly those puts the machine back.
run_cut_cmds() {  # run the printed "  sudo cp -a -- A B" / "  sudo mv -T -- A B" lines against the fake root
  local _s op fl dd a b
  while read -r _s op fl dd a b; do
    case "$op $fl $dd" in
      "cp -a --") cp -a -- "$R$a" "$R$b" ;;
      "mv -T --") mv -T -- "$R$a" "$R$b" ;;
      *) echo "unexpected line: $op $fl $dd $a $b"; return 1 ;;
    esac || return 1
  done < <(grep -E '^  sudo (cp -a|mv -T) -- ' "$T/out")
}
mkdir -p "$T/killcp"; cat > "$T/killcp/cp" <<'EOF'
#!/bin/bash
last="${*: -1}"
if [[ -n "$KILL_AT" && "$last" =~ $KILL_AT ]]; then head -c 8 -- "${*: -2:1}" > "$last"; kill -9 "$PPID"; exit 1; fi
exec /usr/bin/cp "$@"
EOF
chmod 755 "$T/killcp/cp"
# (a) killed while backing up the supervisor: autoupdate is already the new file, the supervisor backup a partial temp
seed k1
KILL_AT='backup/usr/local/bin/\.nyxus-shell-supervisor\..*\.bk\.' NYXUS_OS_ROOT="$R" PATH="$T/killcp:$PATH" bash "$S" --apply > "$T/out" 2>&1
[[ -f "$R/$ST/applied" && ! -e "$R/$ST/applied-complete" && "$(sha "$R/usr/local/sbin/nyxus-autoupdate")" != "$OLD_AU" ]] \
  && ok "c5 cut-off (a): kill -9 mid --apply left applied without applied-complete, autoupdate already new" || bad "c5 kill setup: $(tail -3 "$T/out")"
mid=$(snap "$R")
for m in --apply --undo; do
  rc=$(run "$m")
  [[ $rc == 3 && "$(snap "$R")" == "$mid" ]] && grep -q 'did not finish (no applied-complete)' "$T/out" \
    && grep -q "^  sudo cp -a -- /$ST/backup/usr/local/sbin/nyxus-autoupdate /usr/local/sbin/nyxus-autoupdate$" "$T/out" \
    && ! grep -q 'nyxus-shell-supervisor' "$T/out" && grep -q "sudo mv -T -- /$ST /$ST.cut-off" "$T/out" \
    && ok "c5 cut-off (a): $m refuses (3), changes nothing, prints the put-back (the partial temp is never offered)" || { bad "c5 cut-off (a) $m rc=$rc"; tail -12 "$T/out"; }
done
run_cut_cmds && mv -T -- "$R/$ST" "$R/$ST.cut-off"
[[ "$(sha "$R/usr/local/sbin/nyxus-autoupdate")" == "$OLD_AU" && "$(sha "$R/usr/local/bin/nyxus-shell-supervisor")" == "$OLD_SUP" ]] \
  && ok "c5 cut-off (a): the printed commands put every file back" || bad "c5 cut-off (a): put-back incomplete"
rc=$(run --apply); [[ $rc == 0 && -f "$R/$ST/applied-complete" ]] && ok "c5 cut-off (a): after the move aside, --apply finishes (0, applied-complete written)" || { bad "c5 re-apply rc=$rc"; tail -3 "$T/out"; }
# (b) cut just before the last write (everything installed): the put-back names every replaced AND created target
seed k2; rc=$(run --apply); mv "$R/$ST/applied-complete" "$T/ac.away"
rc=$(run --undo)
[[ $rc == 3 ]] && grep -q "sudo cp -a -- /$ST/backup/usr/local/bin/nyxus-shell-supervisor /usr/local/bin/nyxus-shell-supervisor" "$T/out" \
  && grep -q "sudo mv -T -- /usr/local/bin/nyxus-shell-lkg /usr/local/bin/nyxus-shell-lkg.p04b-cut-off" "$T/out" \
  && grep -q "sudo mv -T -- /$W /$W.p04b-cut-off" "$T/out" \
  && ok "c5 cut-off (b): --undo lists the replaced (cp) and created (mv aside) targets" || { bad "c5 cut-off (b) rc=$rc"; tail -14 "$T/out"; }
run_cut_cmds
gone=1; for n in "${NEWFILES[@]}" "$W"; do [[ -e "$R/$n" || -L "$R/$n" ]] && gone=0; done
[[ $gone == 1 && "$(sha "$R/usr/local/sbin/nyxus-autoupdate")" == "$OLD_AU" && "$(sha "$R/usr/local/bin/nyxus-shell-supervisor")" == "$OLD_SUP" ]] \
  && ok "c5 cut-off (b): the printed commands put the old files back and move every new one aside (nothing deleted)" || bad "c5 cut-off (b): put-back incomplete"
# a finished --apply writes applied-complete; a rollback takes it away with `applied`
seed k3; rc=$(run --apply); [[ $rc == 0 && -f "$R/$ST/applied-complete" ]] && ok "c5: a finished --apply writes applied-complete" || bad "c5 complete rc=$rc"
rc=$(run --undo); [[ $rc == 0 ]] && ok "c5: --undo of a finished --apply still works (0)" || { bad "c5 undo rc=$rc"; tail -3 "$T/out"; }
seed k4; mkdir -p "$R/$ST"; echo stray > "$R/$ST/applied-complete"; before=$(snap "$R"); rc=$(run --apply)
[[ $rc == 3 && "$(snap "$R")" == "$before" ]] && grep -q 'applied-complete is there without an applied record' "$T/out" \
  && ok "c5: a stray applied-complete with no applied record is refused (3), never vouches for a new run" || { bad "c5 stray rc=$rc"; tail -3 "$T/out"; }

grep -qF "$OLD_AU" "$S" && grep -qF "$OLD_SUP" "$S" && ok "pins: every payload file and both OLD versions match" || bad "old pins stale"
cmp -s "$REPO/bin/nyxus-shell-supervisor" "$REPO/iso-builder/profile/airootfs/usr/local/bin/nyxus-shell-supervisor" && ok "ISO supervisor = the one this step installs" || bad "ISO supervisor differs"

echo "---- $PASS passed, $FAILN failed"
[[ $FAILN -eq 0 ]]
