#!/usr/bin/env python3
"""tests/test_startapps.py - startapps.py (start-allapps): missing programs and dead TryExec entries.

Everything runs against a throwaway folder: its own XDG dirs and a PATH that is ONE stub folder (sealed: no
real tool is ever found or run; startapps.py only looks at files). A program appearing in / leaving the stub
folder must flip the answer, which is what Start shows or hides.
"""
import json, os, shutil, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
TOOL = os.path.join(HERE, "..", "startapps.py")
fails = n = 0


def eq(a, b, msg):
    global fails, n
    n += 1
    if a != b:
        fails += 1
        print("FAIL", msg, repr(a), "!=", repr(b))


def entry(d, name, body):
    os.makedirs(os.path.dirname(os.path.join(d, name)), exist_ok=True)
    with open(os.path.join(d, name), "w") as f:
        f.write(body)


def tool(stub, name, on):
    p = os.path.join(stub, name)
    if on:
        with open(p, "w") as f:
            f.write("#!/bin/sh\nexit 0\n")
        os.chmod(p, 0o755)
    elif os.path.exists(p):
        os.unlink(p)


def run(env, *bins):
    out = subprocess.run([sys.executable, "-I", TOOL, "dead"] + list(bins), env=env, capture_output=True, text=True, timeout=20)
    eq(out.returncode, 0, "exit 0 (" + out.stderr.strip() + ")")
    return json.loads(out.stdout)


t = tempfile.mkdtemp(prefix="startapps-")
try:
    home, sysd, stub = os.path.join(t, "home"), os.path.join(t, "sys"), os.path.join(t, "stub")
    os.makedirs(stub)
    uapps, sapps = os.path.join(home, ".local/share/applications"), os.path.join(sysd, "applications")
    entry(sapps, "fx-try.desktop", "[Desktop Entry]\nName=Try\nTryExec=fx-trytool\nExec=fx-trytool %U\n")
    entry(sapps, "fx-abs.desktop", "[Desktop Entry]\nName=Abs\nTryExec=" + os.path.join(stub, "fx-abs") + "\nExec=x\n")
    entry(sapps, "fx-notry.desktop", "[Desktop Entry]\nName=NoTry\nExec=fx-other\n")
    entry(sapps, "fx-action.desktop", "[Desktop Entry]\nName=Act\nExec=a\n[Desktop Action new]\nTryExec=fx-never\n")
    entry(sapps, "fx-hidden.desktop", "[Desktop Entry]\nName=Hid\nHidden=true\nTryExec=fx-never\n")
    entry(sapps, "vendor/fx-sub.desktop", "[Desktop Entry]\nName=Sub\nTryExec=fx-subtool\n")
    # the user's own copy of fx-shadow has no TryExec: the system copy's TryExec must not hide it
    entry(sapps, "fx-shadow.desktop", "[Desktop Entry]\nName=Shadow\nTryExec=fx-never\n")
    entry(uapps, "fx-shadow.desktop", "[Desktop Entry]\nName=Shadow (mine)\nExec=fx-other\n")
    env = {"PATH": stub, "HOME": home, "XDG_DATA_DIRS": sysd}

    r = run(env, "fx-trytool", "fx-other", "/no/such/abs", "fx-trytool")
    eq(sorted(r["missing"]), ["/no/such/abs", "fx-other", "fx-trytool"], "nothing in the stub: all missing, once each")
    eq(sorted(r["deadIds"]), ["fx-abs", "fx-try", "vendor-fx-sub"],
       "dead TryExec (ids as Quickshell gives them: no .desktop, sub-folder id uses '-'; action groups, Hidden and the user's own copy are not judged)")

    tool(stub, "fx-trytool", True); tool(stub, "fx-other", True); tool(stub, "fx-abs", True); tool(stub, "fx-subtool", True)
    r = run(env, "fx-trytool", "fx-other", os.path.join(stub, "fx-abs"))
    eq(r["missing"], [], "installed: nothing missing")
    eq(r["deadIds"], [], "installed: no dead entries")

    tool(stub, "fx-trytool", False)
    r = run(env, "fx-trytool", "fx-other")
    eq(r["missing"], ["fx-trytool"], "removed again: missing again")
    eq(r["deadIds"], ["fx-try"], "removed again: its entry is dead again")

    # a file that is there but not executable is not a program
    p = os.path.join(stub, "fx-trytool")
    with open(p, "w") as f:
        f.write("x")
    os.chmod(p, 0o644)
    eq(run(env, "fx-trytool")["missing"], ["fx-trytool"], "not executable = missing")

    out = subprocess.run([sys.executable, "-I", TOOL], env=env, capture_output=True, text=True, timeout=20)
    eq(out.returncode, 2, "no verb: usage, exit 2")
finally:
    shutil.rmtree(t)

print(("%d FAILED of %d" % (fails, n)) if fails else ("OK %d checks" % n))
sys.exit(1 if fails else 0)
