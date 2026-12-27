#!/usr/bin/env bash
# M-13 owner step: install.sh / undo.sh / sync-user.sh in a SANDBOX ROOT (--root DIR), as the ordinary user.
# The sandbox starts from copies of the files a real machine has (by default the ones on THIS machine when
# they are readable, else stand-ins with the pinned "known-old" hashes faked through NYXUS_M13_PINS).
# Proves: dry run changes nothing; apply puts exactly the pinned files (helpers first, policy last); a second
# apply is a no-op; undo puts every original back BYTE FOR BYTE and keeps the added helper in the record; a
# tampered live file or a tampered source is refused with nothing changed; a failure half-way is undone;
# undo works with an empty environment (root TTY: no SUDO_USER, no HOME); the user shadow sync round-trips.
#   bash tests/test-m13-ownerstep.sh      exit 0 = all PASS
set -u
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
P=$REPO/machines/alienware/owner-steps/m13-polkit
T=$(mktemp -d "${TMPDIR:-$HOME/.cache}/m13-own.XXXXXX") || exit 2
trap 'chmod -R u+w "$T" 2>/dev/null; rm -rf "$T"' EXIT
FAIL=0; ok(){ echo "PASS  $*"; }; bad(){ echo "FAIL  $*"; FAIL=$((FAIL+1)); }
tree_sum() { (cd "$1" && find . -path ./var/lib/nyxus/m13 -prune -o -type f -print0 | sort -z | xargs -0 sha256sum); }

# ── the sandbox root: the live "known-old" files, or stand-ins + a pins file that names them ──
R=$T/root; mkdir -p "$R/usr/local/bin" "$R/usr/local/sbin" "$R/usr/local/libexec" "$R/etc/polkit-1/rules.d" "$R/usr/share/polkit-1/actions" "$R/var/lib/nyxus"
PINS=$T/pins.txt; cp "$P/files/pins.txt" "$PINS"
while read -r step tgt mode old new _; do
    [[ "$step" == \#* || "$step" == user ]] && continue
    [[ "$old" == absent || "$old" == same-or-absent ]] && continue
    if [[ -r "$tgt" && "$(sha256sum "$tgt" | cut -c1-64)" == "$old" ]]; then cp -p "$tgt" "$R$tgt"
    else printf 'stand-in for %s\n' "$tgt" >"$R$tgt"; chmod "$mode" "$R$tgt"
         sed -i "s|$old|$(sha256sum "$R$tgt" | cut -c1-64)|" "$PINS"; fi
done <"$P/files/pins.txt"
export NYXUS_M13_PINS=$PINS
BEFORE=$(tree_sum "$R")
inst() { bash "$P/install.sh" --root "$R" "$@"; }
undo() { bash "$P/undo.sh" --root "$R" "$@"; }

# 1. dry run and status change nothing
inst >"$T/o" 2>&1; rc=$?
[[ $rc -eq 0 && "$(tree_sum "$R")" == "$BEFORE" ]] && ok "dry run: exit 0, nothing changed" || bad "dry run rc=$rc"
grep -q 'not applied (4 to change)' "$T/o" && ok "dry run lists the 4 updater files (Qt guard, helper, nyxus-update, policy)" || bad "dry run text: $(cat "$T/o")"
inst --status >/dev/null 2>&1 && [[ "$(tree_sum "$R")" == "$BEFORE" ]] && ok "--status changes nothing" || bad "--status"
inst --apply updater firewall >/dev/null 2>&1; [[ $? -eq 2 ]] && ok "--apply refuses two steps at once" || bad "--apply two steps"

for step in updater firewall loginscreen nokeep; do
    # 2. apply
    inst --apply "$step" >"$T/o" 2>&1; rc=$?
    good=1
    while read -r s tgt mode old new _; do
        [[ "$s" == "$step" ]] || continue
        [[ "$(sha256sum "$R$tgt" | cut -c1-64)" == "$new" ]] || good=0
        [[ "$(stat -c %a "$R$tgt")" == "${mode#0}" ]] || good=0
    done <"$PINS"
    [[ $rc -eq 0 && $good -eq 1 ]] && ok "$step: apply -> every target is the pinned new file, right mode" || bad "$step: apply rc=$rc $(cat "$T/o")"
    [[ -f "$R/var/lib/nyxus/m13/$step/applied" && -f "$R/var/lib/nyxus/m13/$step/manifest" ]] && ok "$step: record written" || bad "$step: no record"
    # policy written LAST (manifest order)
    last=$(grep -E '^(added|replaced) ' "$R/var/lib/nyxus/m13/$step/manifest" | tail -1)
    [[ "$last" == *".policy" ]] && ok "$step: the policy is the last file written" || bad "$step: last written = $last"
    # 3. again = no-op
    S1=$(tree_sum "$R"); inst --apply "$step" >"$T/o" 2>&1; rc=$?
    [[ $rc -eq 0 && "$(tree_sum "$R")" == "$S1" ]] && grep -q 'already applied' "$T/o" && ok "$step: second apply is a no-op" || bad "$step: second apply rc=$rc"
    # 4. undo from an EMPTY environment (a root TTY login has no SUDO_USER; no HOME needed)
    env -i /usr/bin/bash "$P/undo.sh" --root "$R" --apply "$step" >"$T/o" 2>&1; rc=$?
    [[ $rc -eq 0 ]] && ok "$step: undo with an empty environment: exit 0" || bad "$step: undo rc=$rc $(cat "$T/o")"
done
[[ "$(tree_sum "$R")" == "$BEFORE" ]] && ok "after the four undos every file is byte-identical to before" || { bad "tree differs after undo"; diff <(echo "$BEFORE") <(tree_sum "$R"); }
compgen -G "$R/var/lib/nyxus/m13/updater.undone-*/removed/usr/local/libexec/nyxus-updater-helper" >/dev/null \
  && ok "the added helper was moved into the record, not deleted" || bad "helper not kept in the record"
ls -d "$R/var/lib/nyxus/m13/"*.undone-* >/dev/null 2>&1 && ok "records are kept (renamed .undone-*)" || bad "records gone"


# HF2: undo refuses when the live file is no longer the pinned new one (a later legitimate change), unless --force
inst --apply loginscreen >/dev/null 2>&1
LP=$R/usr/share/polkit-1/actions/com.nyxus.loginscreen.policy
printf '<!-- changed later -->\n' >>"$LP"; S1=$(tree_sum "$R")
undo --apply loginscreen >"$T/o" 2>&1; rc=$?
[[ $rc -eq 3 && "$(tree_sum "$R")" == "$S1" ]] && grep -q 'not the version this step installed' "$T/o" \
  && ok "HF2: undo of a file changed since the install: refused (3), nothing changed" || bad "HF2 refusal rc=$rc $(cat "$T/o")"
[[ -f "$R/var/lib/nyxus/m13/loginscreen/applied" ]] && ok "HF2: the record is still there after the refusal" || bad "HF2: record gone"
undo --apply loginscreen --force >/dev/null 2>&1; rc=$?
[[ $rc -eq 0 && "$(tree_sum "$R")" == "$BEFORE" ]] && ok "HF2: --force puts the old copy back, byte for byte" || bad "HF2 force rc=$rc"

# the Qt guard row: already there byte for byte = left alone (not in the record); a different one = refused
cp -p "$REPO/bin/nyxus-qt-guard" "$R/usr/local/sbin/nyxus-qt-guard"; BEFORE2=$(tree_sum "$R")
inst >"$T/o" 2>&1; grep -q 'not applied (3 to change)' "$T/o" && ok "guard already installed: dry run counts only the other 3 updater files" || bad "guard-present dry run: $(grep -A3 '== updater' "$T/o")"
inst --apply updater >/dev/null 2>&1; rc=$?
grep -q 'nyxus-qt-guard' "$R/var/lib/nyxus/m13/updater/manifest" && bad "guard in the record although it was already there" || ok "guard already installed: left alone, not in the record"
undo --apply updater >/dev/null 2>&1
[[ $rc -eq 0 && "$(tree_sum "$R")" == "$BEFORE2" && -f "$R/usr/local/sbin/nyxus-qt-guard" ]] && ok "guard already installed: apply + undo leave it exactly as it was" || bad "guard-present cycle rc=$rc"
printf '#' >>"$R/usr/local/sbin/nyxus-qt-guard"; S1=$(tree_sum "$R")
inst --apply updater >"$T/o" 2>&1; rc=$?
[[ $rc -eq 3 && "$(tree_sum "$R")" == "$S1" ]] && ok "a different Qt guard on the machine: refused (3), nothing changed" || bad "other guard rc=$rc"
rm -f "$R/usr/local/sbin/nyxus-qt-guard"; BEFORE=$(tree_sum "$R")

# N6: tidy MOVES only *.bak-q006-* / *.bak-restore-undo regular files out of the actions folder; never anything else
A=$R/usr/share/polkit-1/actions
echo old1 >"$A/com.nyxus.loginscreen.policy.bak-q006-20261204-123516"; echo old2 >"$A/com.nyxus.recovery.policy.bak-restore-undo"
echo keep >"$A/com.nyxus.keepme.policy"; echo keep2 >"$A/com.nyxus.other.policy.bak-1"; ln -s /etc/hostname "$A/x.bak-q006-link"
S1=$(tree_sum "$R")
inst tidy >"$T/o" 2>&1; [[ "$(tree_sum "$R")" == "$S1" ]] && grep -c 'would: move' "$T/o" | grep -qx 2 && ok "tidy dry run: lists exactly the 2 stale files, changes nothing" || bad "tidy dry: $(cat "$T/o")"
inst --apply tidy >"$T/o" 2>&1; rc=$?
[[ $rc -eq 0 && ! -e "$A/com.nyxus.loginscreen.policy.bak-q006-20261204-123516" && ! -e "$A/com.nyxus.recovery.policy.bak-restore-undo" ]] \
  && [[ -f "$R/var/lib/nyxus/m13/attic/com.nyxus.recovery.policy.bak-restore-undo" && -f "$R/var/lib/nyxus/m13/attic/com.nyxus.loginscreen.policy.bak-q006-20261204-123516" ]] \
  && ok "tidy: the 2 stale files are in the attic (moved, not deleted)" || bad "tidy apply rc=$rc $(cat "$T/o")"
[[ -f "$A/com.nyxus.keepme.policy" && -f "$A/com.nyxus.other.policy.bak-1" && -L "$A/x.bak-q006-link" ]] && ok "tidy: real policies, other backups and links untouched" || bad "tidy touched something else"
undo --apply tidy >/dev/null 2>&1
[[ -f "$A/com.nyxus.recovery.policy.bak-restore-undo" && -f "$A/com.nyxus.loginscreen.policy.bak-q006-20261204-123516" ]] && ok "tidy undo: both put back" || bad "tidy undo"
rm -f "$A/com.nyxus.loginscreen.policy.bak-q006-20261204-123516" "$A/com.nyxus.recovery.policy.bak-restore-undo" "$A/com.nyxus.keepme.policy" "$A/com.nyxus.other.policy.bak-1" "$A/x.bak-q006-link"
rm -rf "$R/var/lib/nyxus/m13/attic"; BEFORE=$(tree_sum "$R")

# N5: --status reports what the polkit rules folder says about com.nyxus (root can read it; the test user can)
printf '// x\npolkit.addRule(function(a,s){ if (a.id.indexOf("com.nyxus.")==0) return null; });\n' >"$R/etc/polkit-1/rules.d/60-test.rules"
inst --status >"$T/o" 2>&1; grep -q 'polkit rules mentioning com.nyxus: etc/polkit-1/rules.d/60-test.rules\|polkit rules mentioning com.nyxus: /etc/polkit-1/rules.d/60-test.rules' "$T/o" \
  && ok "--status lists the rules that mention com.nyxus" || bad "--status rules line: $(tail -3 "$T/o")"
chmod 0000 "$R/etc/polkit-1/rules.d"; inst --status >"$T/o" 2>&1; chmod 0755 "$R/etc/polkit-1/rules.d"
[[ $(id -u) -eq 0 ]] || { grep -q 'NOT CHECKED' "$T/o" && ok "--status says NOT CHECKED when the rules folder is unreadable" || bad "--status unreadable: $(tail -2 "$T/o")"; }
rm -f "$R/etc/polkit-1/rules.d/60-test.rules"

# N2: the rule file itself: run it in a JS engine (node, in a stub 'polkit') for each case
if command -v node >/dev/null; then
  cat >"$T/rule-test.js" <<'JS'
const fs = require("fs"), vm = require("vm");
let rules = [];
const polkit = { addRule: f => rules.push(f), Result: { NO: "no", YES: "yes", AUTH_ADMIN: "auth_admin", AUTH_ADMIN_KEEP: "auth_admin_keep", NOT_HANDLED: null } };
vm.runInNewContext(fs.readFileSync(process.argv[2], "utf8"), { polkit });
const run = (id, local, active) => { for (const r of rules) { const v = r({ id }, { local, active }); if (v !== undefined && v !== null) return v; } return null; };
const t = (name, got, want) => { if (got !== want) { console.log("FAIL " + name + ": got " + got + " want " + want); process.exitCode = 1; } else console.log("ok " + name); };
t("meson local active", run("com.mesonbuild.install.run", true, true), "auth_admin");
t("meson remote", run("com.mesonbuild.install.run", false, true), null);
t("meson inactive", run("com.mesonbuild.install.run", true, false), null);
t("other action untouched", run("com.nyxus.pkg.manage", true, true), null);
t("no grants of yes", [run("com.mesonbuild.install.run", true, true)].includes("yes"), false);
t("exactly one rule", rules.length, 1);
JS
  node "$T/rule-test.js" "$REPO/polkit/rules.d/49-nyxus-no-keep-python.rules" >"$T/o" 2>&1 && ok "N2: the rule gives AUTH_ADMIN (never _KEEP) to local active sessions only, nothing else ($(grep -c '^ok' "$T/o") node checks)" || { bad "N2 rule: $(cat "$T/o")"; }
else
  grep -q 'polkit.Result.AUTH_ADMIN;' "$REPO/polkit/rules.d/49-nyxus-no-keep-python.rules" && ! grep -q 'KEEP\|Result.YES' "$REPO/polkit/rules.d/49-nyxus-no-keep-python.rules" \
    && ok "N2: static check of the rule (no node here)" || bad "N2 static check"
fi

# HF6: after a correct apply of nokeep, a NON-root status/dry run (rules.d unreadable) says NOT CHECKED, never PARTLY applied
if [[ $(id -u) -ne 0 ]]; then
  inst --apply nokeep >/dev/null 2>&1
  chmod 0000 "$R/etc/polkit-1/rules.d"; inst --status nokeep >"$T/o" 2>&1; inst nokeep >"$T/o2" 2>&1; chmod 0755 "$R/etc/polkit-1/rules.d"
  grep -q 'nokeep: NOT CHECKED' "$T/o" && ! grep -q 'PARTLY' "$T/o" "$T/o2" && grep -q 'NOT CHECKED' "$T/o2" \
    && ok "HF6: unreadable rules.d -> NOT CHECKED (status and dry run), never PARTLY applied" || bad "HF6: $(cat "$T/o" "$T/o2")"
  inst --status nokeep >"$T/o" 2>&1; grep -q 'nokeep: applied' "$T/o" && ok "HF6: readable again -> applied" || bad "HF6 readable: $(cat "$T/o")"
  undo --apply nokeep >/dev/null 2>&1
fi

# HF8: tidy only touches names made of [A-Za-z0-9._-]
A=$R/usr/share/polkit-1/actions
echo s >"$A/com.nyxus.sp ace.policy.bak-q006-1"; echo s >"$A/com.nyxus.nl"$'\n'"x.bak-restore-undo"; echo s >"$A/com.nyxus.ok.policy.bak-q006-1"
mapfile -t _tl < <(NYXUS_M13_PINS=$PINS bash -c ". '$P/lib.sh'; R='$R'; tidy_list")
[[ "${#_tl[@]}" -eq 1 && "${_tl[0]}" == */com.nyxus.ok.policy.bak-q006-1 ]] && ok "HF8: tidy lists only the plain-named file (not names with a space or newline)" || bad "HF8: ${_tl[*]}"
rm -f "$A/com.nyxus.sp ace.policy.bak-q006-1" "$A/com.nyxus.nl"$'\n'"x.bak-restore-undo" "$A/com.nyxus.ok.policy.bak-q006-1"

# 5. re-install after undo is allowed, and undo again restores again
inst --apply updater >/dev/null 2>&1 && undo --apply updater >/dev/null 2>&1 && [[ "$(tree_sum "$R")" == "$BEFORE" ]] \
  && ok "install -> undo -> install -> undo: originals again" || bad "second cycle"

# 6. a live file this package does not know: refused, nothing changed
printf '#' >>"$R/usr/local/bin/nyxus-update"; S1=$(tree_sum "$R")
inst --apply updater >"$T/o" 2>&1; rc=$?
[[ $rc -eq 3 && "$(tree_sum "$R")" == "$S1" ]] && grep -q 'version this step does not know' "$T/o" \
  && ok "unknown live version: refused (3), nothing changed" || bad "tamper live rc=$rc"
[[ ! -e "$R/var/lib/nyxus/m13/updater" ]] && ok "no record left by the refusal" || bad "refusal left a record"
truncate -s -1 "$R/usr/local/bin/nyxus-update"

# 7. a source that is not the pinned build version: refused
awk '$1=="firewall" && $2 ~ /helper/ {$5="0000000000000000000000000000000000000000000000000000000000000000"} {print}' "$PINS" >"$T/pins-bad"
S1=$(tree_sum "$R"); NYXUS_M13_PINS=$T/pins-bad bash "$P/install.sh" --root "$R" --apply firewall >"$T/o" 2>&1; rc=$?
[[ $rc -eq 3 && "$(tree_sum "$R")" == "$S1" ]] && grep -q 'not the pinned build version' "$T/o" \
  && ok "source not the pinned build: refused (3), nothing changed" || bad "tamper source rc=$rc $(cat "$T/o")"

# 8. failure half-way (the policy cannot be written): what this run did is undone, exit 4
chmod 0555 "$R/usr/share/polkit-1/actions"
inst --apply updater >"$T/o" 2>&1; rc=$?
chmod 0755 "$R/usr/share/polkit-1/actions"
[[ $rc -eq 4 && "$(tree_sum "$R")" == "$BEFORE" ]] && ok "failure half-way: exit 4, originals back byte for byte" || { bad "half-way rc=$rc"; cat "$T/o"; }
[[ ! -e "$R/usr/local/libexec/nyxus-updater-helper" ]] && ok "half-way: the added helper is gone from libexec (kept in the record)" || bad "half-way left the helper"

# 9. not root and no --root: refused before anything
bash "$P/install.sh" --apply firewall >"$T/o" 2>&1; rc=$?
[[ $rc -eq 2 ]] && grep -q 'needs root' "$T/o" && ok "real system without sudo: refused (2)" || bad "no-root rc=$rc"

# 10. the user shadow copy
H=$T/home; mkdir -p "$H/.local/bin"
old_user=$(awk '$1=="user"{print $4}' "$PINS")
if [[ -r "$HOME/.local/bin/nyxus-update" && "$(sha256sum "$HOME/.local/bin/nyxus-update" | cut -c1-64)" == "$old_user" ]]; then
    cp -p "$HOME/.local/bin/nyxus-update" "$H/.local/bin/nyxus-update"
    U0=$(sha256sum "$H/.local/bin/nyxus-update")
    bash "$P/sync-user.sh" --home "$H" >/dev/null && [[ "$(sha256sum "$H/.local/bin/nyxus-update")" == "$U0" ]] && ok "sync-user dry run changes nothing" || bad "sync-user dry"
    bash "$P/sync-user.sh" --home "$H" --apply >/dev/null && cmp -s "$H/.local/bin/nyxus-update" "$REPO/bin/nyxus-update" && ok "sync-user apply: the build copy is in place" || bad "sync-user apply"
    bash "$P/sync-user.sh" --home "$H" --apply | grep -q 'already the new copy' && ok "sync-user second apply: no-op" || bad "sync-user again"
    printf '#later' >>"$H/.local/bin/nyxus-update"; U1=$(sha256sum "$H/.local/bin/nyxus-update")
    bash "$P/sync-user.sh" --home "$H" --undo >"$T/o" 2>&1; rc=$?
    [[ $rc -eq 3 && "$(sha256sum "$H/.local/bin/nyxus-update")" == "$U1" ]] && grep -q 'no longer the copy' "$T/o" && ok "sync-user undo: refuses when the live copy changed since (nothing changed)" || bad "sync-user stale undo rc=$rc"
    bash "$P/sync-user.sh" --home "$H" --undo --force >/dev/null && [[ "$(sha256sum "$H/.local/bin/nyxus-update")" == "$U0" ]] && ok "sync-user undo --force: byte-identical" || bad "sync-user undo force"
else
    echo "SKIP  sync-user (no readable known-old ~/.local/bin/nyxus-update on this machine)"
fi

echo "---"; [[ $FAIL -eq 0 ]] && { echo "test-m13-ownerstep: ALL PASS"; exit 0; } || { echo "test-m13-ownerstep: $FAIL FAILED"; exit 1; }
