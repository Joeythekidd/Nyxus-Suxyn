#!/usr/bin/env python3
"""T-0137 (W1-30): a dense screen starts at a readable size, on the live stick and in a new account.

Runs the real nyxus-first-scale with a stand-in hyprctl and a temporary home, and the build's own lines that put the
monitor file into the image. The live session is not asked and not changed.
"""
import importlib.machinery, importlib.util, json, os, pathlib, shutil, subprocess, sys, tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
ROOTFS = REPO / "iso-builder/profile/airootfs"
TOOL = ROOTFS / "usr/local/bin/nyxus-first-scale"
SKEL = ROOTFS / "etc/skel/.config/hypr/nyxus-monitors.conf"
BUILD = (REPO / "iso-builder/build-iso.sh").read_text(encoding="utf-8")
CUST = (ROOTFS / "root/customize_airootfs.sh").read_text(encoding="utf-8")
sys.dont_write_bytecode = True
bad = 0


def ok(cond, msg, got=""):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg + ("" if cond or got == "" else f"\n         got: {got}"))
    bad += 0 if cond else 1


# ── one file, and it starts the tool ────────────────────────────────────────────
rules = [ln for ln in SKEL.read_text(encoding="utf-8").splitlines() if ln.strip() and not ln.startswith("#")]
ok(rules == ["exec-once = nyxus-first-scale", "monitor = , preferred, auto, 1"], "the image's monitor file: the tool, then the catch-all", rules)
ok("<<'MON'" not in BUILD and 'cat > "${mon}"' not in CUST, "neither build-iso.sh nor customize_airootfs.sh writes its own version over it")

TMP = pathlib.Path(tempfile.mkdtemp(prefix="t0137-scale-", dir=os.environ.get("TMPDIR")))
if "_mon=etc/skel" in BUILD:
    a = BUILD.index("_mon=etc/skel")
    blk = BUILD[a:BUILD.index("# ── GTK THEMING", a)]
    stage = TMP / "stage"
    (stage / "airootfs/etc/skel/.config/hypr").mkdir(parents=True)
    (stage / "airootfs/usr/local/bin").mkdir(parents=True)
    (stage / "airootfs/etc/skel/.config/hypr/nyxus-monitors.conf").write_text("monitor = eDP-1, 1920x1200@165, 0x0, 1\n")
    shutil.copy(TOOL, stage / "airootfs/usr/local/bin")
    run = lambda src: subprocess.run(["bash", "-c", 'set -euo pipefail\ndie() { echo "DIE: $*"; exit 9; }\nlog() { :; }\n' + blk],
                                     env={"PATH": "/usr/bin:/bin", "STAGE": str(stage), "PROFILE_SRC": str(src)}, capture_output=True, text=True)
    r = run(REPO / "iso-builder/profile")
    ok(r.returncode == 0 and (stage / "airootfs/etc/skel/.config/hypr/nyxus-monitors.conf").read_bytes() == SKEL.read_bytes(),
       "the build puts the profile's file back over the one hypr/ brings", r.stdout + r.stderr)
    p2 = TMP / "p2/airootfs/etc/skel/.config/hypr"
    p2.mkdir(parents=True)
    (p2 / "nyxus-monitors.conf").write_text("monitor = , preferred, auto, 1\n")
    ok("DIE" in run(TMP / "p2").stdout, "a monitor file that lost the tool stops the bake")

if not TOOL.is_file():
    ok(False, "nyxus-first-scale is in the image")
    shutil.rmtree(TMP)
    sys.exit(1)
ok(os.access(TOOL, os.X_OK), "nyxus-first-scale can be started")
ldr = importlib.machinery.SourceFileLoader("first_scale", str(TOOL))
fs = importlib.util.module_from_spec(importlib.util.spec_from_loader("first_scale", ldr))
ldr.exec_module(fs)

# ── the size for a screen ───────────────────────────────────────────────────────
for what, args, want in (("16-inch 1920x1200 laptop", (1920, 1200, 344, 215, True), 1),
                         ("15.6-inch 1080p laptop, where Hyprland's auto says 1.5", (1920, 1080, 344, 194, True), 1),
                         ("14-inch 1080p laptop", (1920, 1080, 309, 174, True), 1),
                         ("15.6-inch 4K laptop", (3840, 2160, 344, 194, True), 2),
                         ("13.3-inch 4K laptop", (3840, 2160, 294, 165, True), 2.5),
                         ("16-inch 2560x1600 laptop", (2560, 1600, 344, 215, True), 4 / 3),
                         ("24-inch 1080p monitor", (1920, 1080, 531, 299, False), 1),
                         ("27-inch 1440p monitor", (2560, 1440, 597, 336, False), 1),
                         ("27-inch 4K monitor", (3840, 2160, 597, 336, False), 1.5),
                         ("32-inch 4K monitor", (3840, 2160, 697, 392, False), 1.25),
                         ("65-inch 4K TV", (3840, 2160, 1428, 804, False), 1),
                         ("screen that reports no size", (3840, 2160, 0, 0, False), 1),
                         ("TV that reports 16:9 as millimetres", (3840, 2160, 160, 90, False), 1),
                         # VER-0322 F4: handhelds, and panels whose maker wrote something else into the size field
                         ("Steam Deck", (1280, 800, 151, 94, True), 1), ("Steam Deck, as the panel stands", (800, 1280, 94, 151, True), 1),
                         ("ROG Ally", (1920, 1080, 155, 87, True), 1.5), ("GPD Pocket 7", (1200, 1920, 94, 151, True), 1),
                         ("Legion Go", (1600, 2560, 120, 190, True), 4 / 3), ("Surface Go", (1800, 1200, 222, 148, True), 1.5),
                         ("laptop panel that says 160x90", (1920, 1080, 160, 90, True), 1), ("laptop panel that says 16x9", (1920, 1080, 16, 9, True), 1),
                         ("laptop panel that says 16x10", (2560, 1600, 16, 10, True), 1), ("laptop panel in centimetres", (3840, 2160, 34, 19, True), 1),
                         ("laptop panel with the sides swapped", (3840, 2160, 194, 344, True), 1), ("laptop panel as a square", (3840, 2160, 300, 300, True), 1),
                         ("laptop panel with no size", (3840, 2160, 0, 0, True), 1), ("negative size", (1920, 1080, -1, 5, True), 1)):
    got = fs.pick_scale(*args)
    ok(abs(got - want) < 1e-6, f"{what}: {want * 100:.0f} %", got)
whole = lambda v: abs(v - round(v)) < 1e-9
fits = [(w, h, mm) for w, h in ((3840, 2160), (2560, 1600), (2880, 1800), (3456, 2160), (3200, 2000), (2256, 1504), (3000, 2000), (1366, 768))
        for mm in range(150, 800, 7) for inner in (True, False) for s in [fs.pick_scale(w, h, mm, round(mm * h / w), inner)]
        if not (whole(w / s) and whole(h / s))]
ok(not fits, "every size it picks is one Hyprland accepts (both sides whole)")
small = [(w, h, mm, s) for w, h in ((1280, 800), (1280, 720), (1366, 768), (1920, 1080), (1920, 1200), (2160, 1440), (2256, 1504), (2560, 1600), (2880, 1920), (3840, 2160),
                                    (800, 1280), (1080, 1920), (1200, 1920), (1440, 2560), (1600, 2560), (1024, 600), (3440, 1440), (5120, 1440))
         for mm in range(10, 900, 3) for skew in (0.9, 1, 1.1) for inner in (True, False) for s in [fs.pick_scale(w, h, mm, max(1, round(mm * h / w * skew)), inner)]
         if s != 1 and (w / s < 960 or h / s < 600 + 52)]
ok(not small, "whatever a screen says it measures, Settings (960x600) and the bar fit, and so does the installer (800x520)", small[:5])
sett = (REPO / "quickshell/Settings.qml").read_text(encoding="utf-8")
ok("minimumSize: Qt.size(960, 600)" in sett, "960x600 is still what Settings needs")


# ── what it writes ──────────────────────────────────────────────────────────────
def mon(name="eDP-1", desc="Sharp Corporation 0x1523", w=3840, h=2160, mm=(344, 194), scale=1.0, **k):
    return {"name": name, "description": desc, "width": w, "height": h, "physicalWidth": mm[0], "physicalHeight": mm[1],
            "scale": scale, "mirrorOf": "none", "disabled": False, **k}


def first(mons, conf=None, *args):
    home = pathlib.Path(tempfile.mkdtemp(dir=TMP))
    (home / "hypr").mkdir()
    f = home / "hypr/nyxus-monitors.conf"
    f.write_text(SKEL.read_text() if conf is None else conf)
    (home / "mons.json").write_text(json.dumps(mons))
    (home / "bin").mkdir()
    (home / "bin/hyprctl").write_text(f'#!/bin/sh\nif [ "$1" = -j ]; then cat {home}/mons.json; else echo "$@" >> {home}/told; fi\n')
    (home / "bin/hyprctl").chmod(0o755)
    env = {"PATH": f"{home}/bin:/usr/bin:/bin", "XDG_CONFIG_HOME": str(home), "HOME": str(home)}
    r = subprocess.run(["python3", "-I", str(TOOL), *args], env=env, capture_output=True, text=True)
    told = (home / "told").read_text() if (home / "told").exists() else ""
    return r, f.read_text(), told, lambda: subprocess.run(["python3", "-I", str(TOOL)], env=env, capture_output=True, text=True), f


base = SKEL.read_text()
r, conf, told, again, f = first([mon(), mon("DP-1", "Dell U2415", 1920, 1200, (518, 324))])
want = base.replace("monitor = , preferred", "monitor = desc:Sharp Corporation 0x1523, preferred, auto, 2\nmonitor = , preferred")
ok(r.returncode == 0 and conf == want, "4K laptop: one line, above the catch-all; the ordinary monitor gets none", conf[-300:] + r.stderr)
ok(told.strip() == "--batch keyword monitor desc:Sharp Corporation 0x1523, preferred, auto, 2", "and Hyprland is told at once", told)
again()
ok(f.read_text() == want, "the next sign-in adds nothing")
ok(first([mon(scale=1.5)])[1] == base, "a screen that is not at 100 % was set by somebody: left alone")
ok(first([mon()], base.replace("monitor = ,", "monitor = eDP-1, preferred, auto, 1\nmonitor = ,"))[1].count("desc:") == 0, "a screen with a line of its own: left alone")
ok(first([mon()], "monitor = eDP-1, 3840x2160@60, 0x0, 1\nmonitor = , preferred, auto, auto\n")[1:3] ==
   ("monitor = eDP-1, 3840x2160@60, 0x0, 1\nmonitor = , preferred, auto, auto\n", ""), "after a Keep in Settings (no exec-once line) it does nothing")
ok(first([mon(disabled=True)])[1] == base and first([mon(mirrorOf="1")])[1] == base, "a screen that is off or a copy: left alone")
ok("monitor = desc:Odd ##7 Panel, preferred" in first([mon(desc="Odd #7 Panel")])[1], "a # in a name is written the way Hyprland reads it")
ok("monitor = eDP-1, preferred, auto, 2" in first([mon(desc="A, B")])[1], "a comma in a name: the socket's name instead")
r, conf, told, _, _ = first([mon()], None, "--dry-run")
ok("desc:Sharp" in r.stdout and conf == base and told == "", "--dry-run changes nothing")
shutil.rmtree(TMP)
print(f"\n{bad} failed" if bad else "\nall passed")
sys.exit(1 if bad else 0)
