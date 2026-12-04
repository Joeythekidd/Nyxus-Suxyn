#!/usr/bin/env python3
# Nyxus — change your own password through passwd's own PAM conversation (Ctrl+Alt+Delete ▸ Change password,
# power-1204, 2026-12-04).
#
# The three answers arrive on STDIN, one per line: current, new, new again. They never touch argv, the
# environment, a file or a log. `passwd` (shadow, PAM "passwd" service -> system-auth) runs in a private
# pseudo-terminal, exactly as if typed at a terminal; this script answers each prompt as it appears and
# stops at any prompt it does not recognise. Output: ONE JSON line {"ok": bool, "message": "..."}; the
# message is passwd's own last words with any of the three answers scrubbed out, so it is safe to show.
import json, os, pty, re, select, sys, time

def done(ok, msg):
    print(json.dumps({"ok": ok, "message": msg}), flush=True)
    sys.exit(0 if ok else 1)

lines = []
for _ in range(3):
    l = sys.stdin.readline()
    if not l:
        done(False, "Nothing was changed (the answers did not arrive).")
    lines.append(l.rstrip("\n"))
cur, new, again = lines
if new != again:
    done(False, "The two new passwords do not match.")
if not new:
    done(False, "The new password is empty.")
if any(c in s for s in lines for c in "\r\0"):
    done(False, "A password cannot contain a line break.")

PROMPTS = [
    (re.compile(rb"(current|old|\(current\)).{0,40}password[^\n]*:\s*$", re.I), cur),
    (re.compile(rb"(retype|re-enter|again).{0,40}password[^\n]*:\s*$", re.I), again),
    (re.compile(rb"new.{0,40}password[^\n]*:\s*$", re.I), new),
    (re.compile(rb"password[^\n]*:\s*$", re.I), cur),     # pam_unix's plain "Password:" = the current one
]

env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "LANG": "C", "LC_ALL": "C", "HOME": os.environ.get("HOME", "/")}
pid, fd = pty.fork()
if pid == 0:
    try:
        os.execvpe("passwd", ["passwd"], env)
    finally:
        os._exit(127)

buf, out, answered, deadline = b"", b"", 0, time.time() + 30
while True:
    if time.time() > deadline:
        os.kill(pid, 15)
        done(False, "passwd did not finish within 30 seconds, so nothing was changed.")
    r, _, _ = select.select([fd], [], [], 0.25)
    if r:
        try:
            chunk = os.read(fd, 4096)
        except OSError:
            break
        if not chunk:
            break
        buf += chunk
        out += chunk
        for rx, ans in PROMPTS:
            if rx.search(buf):
                if answered >= 4:
                    os.kill(pid, 15)
                    done(False, "passwd kept asking, so nothing more was sent.")
                os.write(fd, ans.encode() + b"\n")
                answered += 1
                buf = b""
                break
    else:
        p, st = os.waitpid(pid, os.WNOHANG)
        if p:
            break
try:
    _, st = os.waitpid(pid, 0)
except ChildProcessError:
    st = 0
code = os.waitstatus_to_exitcode(st) if hasattr(os, "waitstatus_to_exitcode") else (st >> 8)
text = out.decode("utf-8", "replace")
for s in (cur, new, again):
    if s:
        text = text.replace(s, "•••")
words = [l.strip() for l in text.replace("\r", "").split("\n") if l.strip() and not re.search(r"password[^\n]*:\s*$", l, re.I)]
words = [re.sub(r"^passwd:\s*", "", w) for w in words]
if code == 0:
    done(True, "Password changed. Use it the next time you sign in or unlock.")
why = [w for w in words if not re.match(r"(password unchanged|changing password for)", w, re.I)]
msg = why[-1] if why else ""
FRIENDLY = [
    (r"authentication token manipulation error|authentication failure", "The current password is not right. Nothing was changed."),
    (r"do not match", "The two new passwords do not match. Nothing was changed."),
    (r"longer password|too short", "The new password is too short. Nothing was changed."),
    (r"same as|not changed|was already used|reuse", "The new password must be different from the old one."),
]
for rx, say in FRIENDLY:
    if re.search(rx, msg, re.I):
        done(False, say)
done(False, (msg + " · nothing was changed.") if msg else ("passwd refused (exit %d). Nothing was changed." % code))
