#!/usr/bin/env python3
"""T-0137 (PRP-0105): when the installer could not switch on the firewall or AppArmor, the person is told at sign-in.

Runs the real nyxus-baseline-notice with stand-ins for nyxus-secure, notify-send and nyxus-settings.
"""
import configparser, os, pathlib, shutil, subprocess, sys, tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
ROOTFS = REPO / "iso-builder/profile/airootfs"
TOOL = ROOTFS / "usr/local/bin/nyxus-baseline-notice"
AUTO = ROOTFS / "etc/xdg/autostart/nyxus-baseline-notice.desktop"
TMP = pathlib.Path(tempfile.mkdtemp(prefix="t0137-notice-", dir=os.environ.get("TMPDIR")))
bad = 0


def ok(cond, msg, got=""):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg + ("" if cond or got == "" else f"\n         got: {got}"))
    bad += 0 if cond else 1


inst = (ROOTFS / "etc/calamares/modules/shellprocess.conf").read_text()
ok("/var/lib/nyxus/security-baseline-failed" in inst, "the installer writes the file")
if not TOOL.is_file():
    ok(False, "something reads it")
    sys.exit(1)
ok("/var/lib/nyxus/security-baseline-failed" in TOOL.read_text() and os.access(TOOL, os.X_OK), "nyxus-baseline-notice reads the same file")
d = configparser.ConfigParser(interpolation=None)
d.optionxform = str
d.read(AUTO)
ok(d["Desktop Entry"]["Exec"] == "/usr/local/bin/nyxus-baseline-notice" and "OnlyShowIn" not in d["Desktop Entry"], "it starts at every sign-in")
ok("dex --autostart --environment Hyprland" in (REPO / "hypr/hyprland.conf").read_text(), "the session runs /etc/xdg/autostart")
if shutil.which("dex"):
    # (dex reads XDG_CONFIG_DIRS; --dry-run starts nothing)
    r = subprocess.run(["dex", "--autostart", "--dry-run", "--verbose", "--environment", "Hyprland"], capture_output=True, text=True,
                       env={"PATH": "/usr/bin:/bin", "HOME": str(TMP), "XDG_CONFIG_DIRS": str(ROOTFS / "etc/xdg"), "XDG_CONFIG_HOME": str(TMP / "none")})
    ok("nyxus-baseline-notice" in r.stdout + r.stderr, "and dex picks the entry up", r.stdout + r.stderr)
BIN = TMP / "bin"
BIN.mkdir()


def run(mark=True, status=("firewall=off\napparmor=off",), answer=""):
    log = TMP / "log"
    log.unlink(missing_ok=True)
    m = TMP / "mark"
    m.unlink(missing_ok=True)
    if mark:
        m.write_text("what=nyxus-secure apply firewall=on apparmor=on\nexit=1\n")
    (TMP / "n").write_text("0")
    say = "\n".join(f"  {i}) printf '%s\\n' {s!r} | sed 's/\\\\n/\\n/g' ;;" for i, s in enumerate(status))
    for n, body in (("nyxus-secure", f'n=$(cat {TMP}/n); echo $((n + 1)) > {TMP}/n; [ $n -ge {len(status)} ] && n={len(status) - 1}\ncase $n in\n{say}\nesac'),
                    ("notify-send", f'printf "%s|" "$@" >> {log}; echo >> {log}; echo "{answer}"'),
                    ("nyxus-settings", f'echo "settings $*" >> {log}')):
        (BIN / n).write_text("#!/bin/bash\n" + body + "\n")
        (BIN / n).chmod(0o755)
    r = subprocess.run([str(TOOL)], env={"PATH": f"{BIN}:/usr/bin:/bin", "HOME": str(TMP), "NYXUS_BASELINE_MARK": str(m), "NYXUS_BASELINE_WAIT": "0"},
                       capture_output=True, text=True, timeout=20)
    return r.returncode, (log.read_text().splitlines() if log.exists() else []), r.stderr


ok(run(mark=False)[:2] == (0, []), "an install that went well: quiet")
rc, did, err = run()
ok(rc == 0 and len(did) == 1 and "the firewall and AppArmor" in did[0] and "critical" in did[0], "both off: one message that stays until it is read", did + [err])
rc, did, err = run(status=("firewall=on\napparmor=off",))
ok(len(did) == 1 and "switch on AppArmor." in did[0], "it names the one that is off", did)
rc, did, err = run(answer="open")
ok(did[1:] == ["settings security"], "its button opens Settings > Security", did)
ok(run(status=("firewall=on\napparmor=on",))[1] == [], "both on: quiet, so it stops once they were switched on")
ok(run(status=("firewall=off\napparmor=off", "firewall=on\napparmor=on"))[1] == [], "still starting at sign-in: it looks twice before it says so")
ok(len(run(status=("",))[1]) == 1, "no answer about them is not a yes")
shutil.rmtree(TMP)
print(f"\n{bad} failed" if bad else "\nall passed")
sys.exit(1 if bad else 0)
