#!/usr/bin/env python3
"""m-25: nyxus-resolve-home-paths resolves @NYXUS_HOME@ for an account added after first boot (fake new-user HOME),
and the Silent power profile is not the performance governor. Scratch dirs only."""
import json, os, subprocess, sys, tempfile, pathlib
repo = pathlib.Path(__file__).resolve().parent.parent
bad = 0
def ok(c, m):
    global bad
    print(("PASS " if c else "FAIL ") + m); bad += 0 if c else 1
_scr = os.path.expanduser("~/.nyxus/agent-state/scratch")
_tdir = os.environ.get("NYX_TEST_TMP") or os.environ.get("TMPDIR") or (_scr if os.path.isdir(_scr) else tempfile.gettempdir())
with tempfile.TemporaryDirectory(dir=_tdir) as d:
    home = pathlib.Path(d) / "newuser"
    for dd, src in (("dunst", "dunst/dunstrc"), ("qt5ct", "qt5ct/qt5ct.conf"), ("qt6ct", "qt6ct/qt6ct.conf")):
        t = home / ".config" / dd; t.mkdir(parents=True); (t / pathlib.Path(src).name).write_text((repo / src).read_text())
    untouched = home / ".config" / "other.conf"; untouched.write_text("path=@NYXUS_HOME@/x\n")
    ok(all("@NYXUS_HOME@" in p.read_text() for p in (home / ".config").rglob("*") if p.is_file()), "fixture: raw placeholders present")
    env = {"PATH": "/usr/bin:/bin", "HOME": str(home)}
    for _ in range(2):   # second run = idempotent
        r = subprocess.run(["bash", str(repo / "bin/nyxus-resolve-home-paths")], env=env, capture_output=True, text=True)
        ok(r.returncode == 0, "rc 0 " + r.stdout.strip())
    left = [str(p) for dd in ("dunst", "qt5ct", "qt6ct") for p in (home / ".config" / dd).rglob("*") if p.is_file() and "@NYXUS_HOME@" in p.read_text()]
    ok(not left, "no placeholder left in dunst/qt5ct/qt6ct %r" % left)
    ok(f"color_scheme_path={home}/.config/qt5ct/colors/nyxus-galaxy.conf" in (home / ".config/qt5ct/qt5ct.conf").read_text(), "qt5ct path is the new user's home")
    ok("@NYXUS_HOME@" in untouched.read_text(), "files outside the three dirs untouched")
    # sed-hostile home is left alone
    bad_home = pathlib.Path(d) / "a#b"; (bad_home / ".config/dunst").mkdir(parents=True); f = bad_home / ".config/dunst/dunstrc"; f.write_text("x=@NYXUS_HOME@\n")
    r = subprocess.run(["bash", str(repo / "bin/nyxus-resolve-home-paths")], env=dict(env, HOME=str(bad_home)), capture_output=True, text=True)
    ok(r.returncode == 0 and "@NYXUS_HOME@" in f.read_text(), "hostile path left alone, rc 0")
    r = subprocess.run(["bash", "-n", str(repo / "bin/nyxus-session-start")]); ok(r.returncode == 0, "session-start parses")
    ok("nyxus-resolve-home-paths" in (repo / "bin/nyxus-session-start").read_text(), "session-start calls the resolver")
prof = {p["name"]: p for p in json.load(open(repo / "skel/nyxus/hardware-profiles.json"))}
ok(prof["Silent"]["governor"] != "performance" and prof["Silent"]["boost"] is False, "Silent profile: %s, boost %s" % (prof["Silent"]["governor"], prof["Silent"]["boost"]))
sys.exit(1 if bad else 0)
