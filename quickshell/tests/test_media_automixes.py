#!/usr/bin/env python3
"""Media > Auto mixes has ONE source of truth: settings key app_media_auto_mixes (audit m-3).
Run with HOME pointing at a SCRATCH dir:   HOME=<scratch> python3 tests/test_media_automixes.py <worktree>"""
import json, os, subprocess, sys

WT = sys.argv[1]
HOME = os.environ["HOME"]
assert "/scratch/" in HOME, "refusing to run outside a scratch HOME"
IO = os.path.join(WT, "media-io.py")
os.makedirs(os.path.join(HOME, "Music/A"), exist_ok=True)
os.makedirs(os.path.join(HOME, ".config/nyxus"), exist_ok=True)
for i in range(6):
    with open(os.path.join(HOME, f"Music/A/t{i}.mp3"), "wb") as f:
        f.write(os.urandom(3000))
SET = os.path.join(HOME, ".config/nyxus/settings.json")
MED = os.path.join(HOME, ".config/nyxus/media.json")
fails = 0


def lst(*a):
    r = subprocess.run([sys.executable, "-I", IO, "list", *a], capture_output=True, text=True, cwd=HOME, env=os.environ)
    assert r.returncode == 0, r.stderr
    j = json.loads(r.stdout)
    return j["autoMixes"], len(j.get("autoMixesList") or [])


def check(name, cond):
    global fails
    print(("ok   " if cond else "FAIL ") + name)
    fails += 0 if cond else 1


def write(path, d):
    json.dump(d, open(path, "w"))


for p in (SET, MED):
    if os.path.exists(p): os.unlink(p)
on, n = lst(); check("nothing set -> on, mixes made", on is True and n > 0)
write(SET, {"app_media_auto_mixes": False}); on, n = lst()
check("settings key false -> off, NO mixes", on is False and n == 0)
write(SET, {"app_media_auto_mixes": True}); on, n = lst()
check("settings key true -> on, mixes back", on is True and n > 0)
write(SET, {"app_media_auto_mixes": True}); write(MED, {"auto_mixes": False}); on, n = lst()
check("settings key wins over stale media.json", on is True and n > 0)
os.unlink(SET); on, n = lst()
check("key never set -> legacy media.json flag still honoured", on is False and n == 0)
write(SET, {"app_media_auto_mixes": True}); on, n = lst("--auto-mixes=off")
check("shell's live value (--auto-mixes=off) beats a lagging file", on is False and n == 0)
write(SET, {"app_media_auto_mixes": False}); on, n = lst("--auto-mixes=on")
check("--auto-mixes=on beats a lagging file", on is True and n > 0)
open(SET, "w").write("{not json"); os.unlink(MED); on, n = lst()
check("garbage settings.json -> default on, no crash", on is True and n > 0)
print("PASS" if not fails else "FAILED"); sys.exit(1 if fails else 0)
