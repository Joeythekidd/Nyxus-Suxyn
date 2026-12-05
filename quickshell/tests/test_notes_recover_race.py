#!/usr/bin/env python3
"""Q-020c D8: concurrent recoveries that pick the same "(recovered)" name never overwrite each other.
Fixture dirs only (a temp HOME); run on a sealed PATH. Usage: test_notes_recover_race.py [rounds] [racers]"""
import os, shutil, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__))
IO = os.path.join(os.path.dirname(HERE), "notes-io.py")
ROUNDS = int(sys.argv[1]) if len(sys.argv) > 1 else 100
RACERS = int(sys.argv[2]) if len(sys.argv) > 2 else 8
HOME = tempfile.mkdtemp(prefix="notes-race-")
ENV = dict(os.environ, HOME=HOME, PYTHONPATH=os.path.dirname(IO))
ROOT = os.path.join(HOME, ".config/nyxus/notes"); DR = os.path.join(HOME, ".config/nyxus/notes-drafts")
S = " (recovered)"

def units(s):
    u = s.encode("utf-16-le", "surrogatepass"); return [u[i] | (u[i+1] << 8) for i in range(0, len(u), 2)]
def dname(n):
    h = 5381
    for c in units(n): h = ((h*33) & 0xFFFFFFFF) ^ c
    return "notes-draft-%x.txt" % h
def reset():
    shutil.rmtree(os.path.join(HOME, ".config"), ignore_errors=True); os.makedirs(ROOT); os.makedirs(DR, mode=0o700)
def W(p, t):
    os.makedirs(os.path.dirname(p), exist_ok=True); open(p, "w").write(t)
def alltext():
    out = ""
    for base in (ROOT, DR):
        for r, ds, fs in os.walk(base):
            for f in fs:
                out += open(os.path.join(r, f), "rb").read().decode("utf-8", "replace")
    return out
def run(cmds):
    ps = [subprocess.Popen([sys.executable, IO, *c], env=ENV, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) for c in cmds]
    for p in ps: p.wait()

lost = 0; fails = []
for i in range(ROUNDS):
    # (b) open-note D2a recover-draft racing the window-start scan, same target name
    reset()
    x = os.path.join(ROOT, "Kites.md"); W(x, "# Kites\nchanged outside\n")
    dx = os.path.join(DR, dname(x)); W(dx, x + "\nnyxus-draft-base 1:0\n# Kites\nRACE-OPEN-%d\n" % i)
    o = os.path.join(ROOT, "Old", "Kites.md"); W(o, "x"); W(os.path.join(DR, dname(o)), o + "\nnyxus-draft-base 1:0\n# Kites\nRACE-ORPHAN-%d\n" % i)
    shutil.rmtree(os.path.join(ROOT, "Old"))
    run([["draft-scan", "Notes", S], ["recover-draft", dx, "Notes", S]])
    t = alltext()
    for m in ("RACE-OPEN-%d" % i, "RACE-ORPHAN-%d" % i):
        if m not in t: lost += 1; fails.append(m)
    # (a) RACERS scans at once, RACERS orphans, one common target name
    reset()
    for k in range(RACERS):
        n = os.path.join(ROOT, "Gone%d" % k, "Kites.md"); W(n, "x")
        W(os.path.join(DR, dname(n)), n + "\nnyxus-draft-base 1:0\n# Kites\nMANY-%d-%d\n" % (k, i))
        shutil.rmtree(os.path.join(ROOT, "Gone%d" % k))
    run([["draft-scan", "Notes", S] for _ in range(RACERS)])
    t = alltext()
    for k in range(RACERS):
        m = "MANY-%d-%d" % (k, i)
        if m not in t: lost += 1; fails.append(m)
        else:
            # kept in a note (not only a draft), and each exactly once among notes
            notes = [open(os.path.join(r, f), "rb").read().decode("utf-8", "replace") for r, _, fs in os.walk(ROOT) for f in fs if not f.startswith(".")]
            c = sum(m in s for s in notes)
            if c != 1: lost += 1; fails.append("%s kept %d times in notes" % (m, c))
print("recover race: %d rounds x (2 procs + %d racers): lost/dup %d %s" % (ROUNDS, RACERS, lost, fails[:5]))
shutil.rmtree(HOME, ignore_errors=True)
sys.exit(1 if lost else 0)
