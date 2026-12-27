# Security review — PIN-at-greeter authentication (`wt/pin`)

**Date:** 2026-09-17
**Scope:** the PIN unlock feature on branch `wt/pin` — the PAM stacks in
`security/pin-unlock/pam.d/`, the verifier `libexec/nyxus-pin-auth`, the
tmpfiles policy, and the two QML callers.
**Status: NOT MERGED.** None of this ships in
`nyxus-suxyn-2026.09.17-x86_64.iso` (`4f56c4a9…`, built from `293d203`).
The branch is held out of the merge queue until the two HIGH findings are
closed.

This review was run because the feature moves an authentication boundary:
it adds a second way to log in. That is worth auditing before it becomes
the front door.

## Summary

| # | Severity | File | Lines | Vulnerability | Confidence |
|---|----------|------|-------|---------------|------------|
| 1 | HIGH | `security/pin-unlock/pam.d/greetd` | 20-29 | PIN branch bypasses a `passwd -l` account lock | 9/10 |
| 2 | HIGH | `libexec/nyxus-pin-auth` | 276-296 | `enroll` mints a login credential with no proof of an existing one | 8/10 |
| 3 | MEDIUM | `security/pin-unlock/tmpfiles.d/nyxus-pin-unlock.conf` | 15-17 | `pam_faillock` lockout is inert on the lock screen | 9/10 |
| 4 | MEDIUM | `tmpfiles.d/nyxus-pin-unlock.conf`, `libexec/nyxus-pin-auth` | 7-13, 143-159 | World-writable auth store; DoS and an unknown-user grant | 8/10 |

Findings 1 and 2 **chain**. Together they turn a few seconds at an
unattended unlocked session into a persistent credential that survives the
administrator's own attempt to revoke it.

## 1. HIGH — the PIN gets past a locked account

`auth [success=2 default=ignore] pam_exec.so … nyxus-pin-auth` jumps, on
success, straight to `sufficient pam_faillock.so authsucc`, which ends the
auth stack successfully. `auth include system-login` — and therefore
`pam_unix.so` — is never reached.

Only `pam_unix`'s **auth** side rejects a locked hash (`verify_pwd_hash()`
returns `PAM_AUTH_ERR` when the hash begins `!` or `*`). Its **account**
side never looks at the password field at all: `pam_sm_acct_mgmt` →
`_unix_verify_user()` → `check_shadow_expiry()` reads only `sp_expire`,
`sp_lstchg`, `sp_max`, `sp_inact`, `sp_warn`. `sp_pwdp` is not examined.
Nothing else in the account phase (`pam_access`, `pam_nologin`,
`pam_time`, `pam_permit`) inspects it either.

**Scenario.** An admin disables a departing user with `passwd -l alice`.
Password login is correctly refused. Alice selects PIN at the greeter,
types four digits, and gets a session.

**This is the repository's documented defect class.** `nyxus-pin-lock` and
`nyxus-pin-greeter` both carry a comment asserting the opposite:

> `… it does not know whether the account is locked (passwd -l), expired, or`
> `outside a pam_time window … These mirror /etc/pam.d/system-auth so the PIN`
> `path is never weaker than the password path.`

`pam_unix` account management does not provide that property. The comment
is a confident reference to a guarantee that is not there.

**Fix.** Do not let the PIN branch short-circuit the credential check. Add
an explicit root-side test that the target's shadow field does not begin
with `!` or `*` before the verifier returns 0, or gate the PIN branch
behind a module that fails on locked accounts. Correct both comments.

## 2. HIGH — anyone can enrol a PIN with no authentication

`enroll` reads a PIN, hashes it, and writes the record. It never calls
PAM, `unix_chkpwd`, or polkit, and never requires root. Self-enrolment
succeeds unprivileged because the store is world-writable: tmpfiles ships
`d /var/lib/nyxus-pin-auth/records 1733 root root -`, and the helper's own
`ensure_parent` / `ensure_shared_dir` require only `W_OK|X_OK`, which mode
`1733` grants everyone. `atomic_json` writes the record as the caller's
uid, and `stat_record` later accepts it because `st_uid` matches the target
user.

The resulting record is honoured by the **root-run** verifier in the greetd
stack — it is a full interactive-login credential.

**Scenario.** Anyone with twenty seconds at an unattended unlocked
session, or any code already running as the user (a malicious AppImage, a
browser payload, a line appended to `~/.bashrc`), runs
`printf 1234 | nyxus-pin-auth enroll`. They never learn the password. On
the next lock or reboot they log in from the greeter with `1234`.

The lock screen exists to defend a running session against physical
access. This converts a momentary compromise into a permanent one.

**Fix.** Require authentication before enrolling or replacing a record —
run enrolment through a PAM transaction against the real password, or
require root/polkit, the way fingerprint and GNOME/Windows Hello PIN setup
do. Invalidate records on password change and on `passwd -l`.

## 3. MEDIUM — the PIN lockout does not work on the lock screen

`d /run/nyxus-pin-faillock 0755 root root -`, with a comment claiming
`0700 root made the user-side lock screen unable to record failures`.
`0755` does not fix that: it permits read and traverse, not **create**.
The lock screen runs PAM as the unprivileged session user.

`pam_faillock`'s `open_tally()` does `open(path, O_RDWR|O_CREAT, 0660)`
inside that directory, which returns `EACCES` for a non-root caller with no
pre-existing tally. In `FAILLOCK_ACTION_AUTHFAIL` the return value of
`write_tally()` is **discarded**, so the failure is silent: the attempt is
still denied, but nothing is recorded, so `preauth`'s `deny=3` never fires.

`/run/faillock` works on this machine only because its tally is created by
a *root-run* stack and then `fchown`ed to the user. `/run/nyxus-pin-faillock`
is a new PIN-only directory where that root-created file usually does not
exist.

The remaining throttle is the helper's own tally in `/run/nyxus-pin-auth-rate`
(which does work), so this is loss of the intended hard gate rather than
unlimited guessing — but the lockout becomes nondeterministic.

**Fix.** Create the directory `0730 root:<interactive-user group>`, or
pre-create per-user tallies, or drop `pam_faillock` from the user-side
service and state plainly that the helper tally is the only gate there. At
minimum remove the comment asserting a property mode `0755` does not give.

## 4. MEDIUM — world-writable auth state, and a skipped ownership check

`records/` and `/run/nyxus-pin-auth-rate` are mode `1733`, and the root-run
helper re-asserts that on every write, so the world-writable bit is
load-bearing rather than an accident. Consequences:

- Squatting `records/<victim>.json` with an attacker-owned file makes
  `stat_record` raise for that victim permanently: they can never enrol,
  and the greeter reports `available: false`.
- Squatting `/run/nyxus-pin-auth-rate/<victim>.json` makes `is_locked()`
  raise on every attempt, silently killing that user's PIN unlock.
- `nyxus-pin-auth status --user <anyone>` returns `"enrolled": true` from
  an unprivileged shell, leaking which accounts have PINs.
- For a name absent from `passwd`, `expected_uid()` returns `None` and the
  ownership check is **skipped entirely**, so an attacker-owned record is
  accepted and `verify --user ghost` returns 0. This is not currently
  reachable as a login — `pam_faillock` returns `PAM_IGNORE` for unknown
  users so the `sufficient` rung stops short-circuiting, and the account
  phase rejects them — but it is a live hole in the verifier that only
  external layers close.

**Fix.** Make both directories `0711 root:root` and move enrolment to a
small root-side path (which should require authentication anyway — see
finding 2). Drop the `W_OK` requirement for read-only callers. In
`stat_record`, treat `expected_uid(user) is None` as a hard failure.

## Checked and clean

1. **PIN storage.** `scrypt` N=16384, r=8, p=1, dklen=32, fresh 16-byte
   `os.urandom` salt. Records `0600`, rejected if `mode & 0o077`. No
   plaintext PIN, no length field, no password, no LUKS material. Nothing
   in `iso-builder/` enrols a PIN, so no credential is baked into the image.
2. **Brute force.** Adequate at the greeter (both gates work, plus the
   helper's 60s → 300s → 900s → 3600s escalation); weakened at the lock
   screen — see finding 3. The hidden `--now` override is not
   attacker-reachable; argv comes from root-owned `pam.d` files.
3. **Authentication bypass / fail-open.** None. Empty input is rejected
   with no timing or logic shortcut. A missing helper yields
   `PAM_SYSTEM_ERR`, which `default=5` routes to the password path. The
   `success=2` / `default=5` jump arithmetic is correct.
4. **Shell / argument injection.** None. No `eval`, no command
   substitution, no `sh -c`. Both QML callers use array-form
   `Process.command` (`execve`, no shell). Secrets reach the helper on
   stdin only, never argv. `USER_RE` excludes `/` and `quote(safe="")`
   blocks traversal.
5. **Privileges.** Not setuid. Root only via `pam_exec` under greetd. An
   unprivileged user cannot use it as an offline oracle against another
   account.
6. **Live ISO vs installed system.** Nothing enrols at build time;
   `records/` is created at boot by tmpfiles and is not in `airootfs.sfs`.
   `unpackfs` unpacks the read-only lower, not the live overlay, so no live
   PIN can reach an installed disk.
7. **TOCTOU / atomic write.** `O_CREAT|O_EXCL|O_NOFOLLOW` plus a 64-bit
   random suffix, `fsync`, `rename`. `lstat` rejects symlinks and
   non-regular files before every read and replace. The sticky bit closes
   the unlink race.

## Decision

`wt/assets` and `wt/shell` are unaffected and may merge on their own
verification. `wt/pin` stays shelved until findings 1 and 2 are closed and
re-reviewed; 3 and 4 should be fixed in the same pass, since they are all
in the same three files.
