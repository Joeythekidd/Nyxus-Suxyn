#!/usr/bin/env python3
"""T-0136 (PRP-0321): the release hotkey asks the shell and writes nothing anywhere.

Run: python3 tests/test_t0136_release_bind.py   (exit 0 = PASS)
"""
import pathlib, re, subprocess, sys, tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
bad = 0


def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    bad += 0 if cond else 1


text = (REPO / "hypr/conf.d/nyxus-release-bind.conf").read_text()
binds = re.findall(r"^bind\s*=\s*SUPER SHIFT, Escape, exec, (.+)$", text, re.M)
ok(len(binds) == 1, "one bind on SUPER+SHIFT+Escape")
ok("agent-state" not in text and "scratch" not in text, "no private folder is named")

with tempfile.TemporaryDirectory() as tmp:
    tmp = pathlib.Path(tmp)
    home, bin_ = tmp / "home", tmp / "bin"
    (home / ".nyxus/agent-state/scratch/overlay-bug").mkdir(parents=True)   # even where the old folder exists
    bin_.mkdir()
    (bin_ / "qs").write_text('#!/bin/sh\necho "$*" > "%s"\n' % (tmp / "asked"))
    (bin_ / "hyprctl").write_text('#!/bin/sh\necho "namespace: x"\n')
    for f in bin_.iterdir():
        f.chmod(0o755)
    before = sorted(str(p) for p in home.rglob("*"))
    for cmd in binds:
        subprocess.run(["sh", "-c", cmd], env={"HOME": str(home), "PATH": "%s:/usr/bin:/bin" % bin_}, check=True, timeout=30)
    ok((tmp / "asked").is_file() and (tmp / "asked").read_text().strip() == "ipc call nyxus release", "it asks the shell to release")
    after = sorted(str(p) for p in home.rglob("*"))
    ok(before == after, "and leaves no file behind (%s)" % [p for p in after if p not in before])

print("\ntest_t0136_release_bind: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
