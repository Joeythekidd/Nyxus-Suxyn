#!/usr/bin/env python3
"""T-0180: under Black from the Glass the light round a window is white into black again, and its halo is black.

The owner, 12-23: "looks to purple almost", "its shifting to purple again"; the standing rule is black from the glass,
light only white, no purple. The velvet edge of 12-18 (white, #7B2491, #7B2491, #4C0C5C and a plum halo round every
focused window) is taken back to what it was the day before, in both places that write it:

  1. Read. Prefs.applyHyprLook's first paint and BorderPulse's writer carry the old stops, the halo is Onyx, and no
     velvet token or colour is left in the code of either file. The other looks' arms are the lines they were.
  2. Run. The real Prefs, Theme and BorderPulse, headless (Qt's offscreen platform, own HOME and runtime folder, no
     window, no compositor: `hyprctl` is a stand-in that writes down what it is told). What is SENT is read back:
     the first paint, BorderPulse's batch at rest, and the same after the look is changed to high contrast and to Magma.
  3. glass_rich starts off (the owner's own pick of 12-12: glass_tone on, glass_rich off). A settings file that has the
     key keeps what it has; a Reset (the key taken out of the file) gives the new starting value in the running shell.
     glass_tone, theme_wear and theme_black_glass start as they did.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0180_window_edge.py     (exit 0 = PASS)
"""
import json, os, pathlib, re, shutil, subprocess, sys, tempfile

repo = pathlib.Path(__file__).resolve().parent.parent
bad = 0
def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond: bad += 1
def read(p): return (repo / p).read_text(encoding="utf-8")
def code(text): return re.sub(r"//[^\n]*", "", text)

prefs, pulse = read("quickshell/Prefs.qml"), read("quickshell/BorderPulse.qml")
pc, fc = code(pulse), code(prefs)
EDGE = "rgba(ffffffc2) rgba(ffffff1a) rgba(050407ff) 45deg"
EDGE_OFF = "rgba(0504078c) rgba(05040754) 135deg"

# ---------------------------------------------------------------- 1. read
m = re.search(r'const glassEdge = "([^"]+)";', prefs)
ok(m is not None and m.group(1) == EDGE, "Prefs first paint: the white glint, a breath of white, then Onyx at 45deg (%s)" % (m.group(1) if m else None))
ok(('const glassEdgeOff = "%s";' % EDGE_OFF) in prefs, "Prefs: a window that is not focused ends in black, as it did")
ok('parts = ["rgba(ffffff" + Math.round(255 * (0.62 + 0.14 * (1 - t) + 0.24 * k)).toString(16).padStart(2, "0") + ")", "rgba(ffffff1a)", "rgba(050407ff)"];' in pc,
   "BorderPulse writes the same three stops; the glint keeps its strength formula (0.62 .. 1.0)")
ok('const shCol = bleed ? "050407" : mixHex(shBase, root._magma ? root.cStrikeB : root.gStrike, k * 0.65);' in pc and 'const shColIn = bleed ? "050407" :' in pc,
   "BorderPulse: the halo is Onyx round the focused window and round the others; the other looks' glow formula is the line it was")
left = [w for w in ("cVelvetLit", "cVelvetDeep", "cGlintSoft", "7b2491", "4c0c5c", "ead8ee") if w in pc.lower() or w in pc or w in fc.lower() or w in fc]
ok(left == [], "no velvet token or colour is left in the code of BorderPulse or Prefs (%s)" % left)
ok('parts.push("rgba(" + (i % 2 === 0 ? a : b) + "ff)");' in pc and "const bleed = Theme.mxBleed && !root._magma;" in pc
   and 'const inBleed = "rgba(0504078c) rgba(05040754)";' in pc and "const shBase = root._magma ? mixHex(root.cLightB, root.cHaloDeep, t) : root.glowAt(t);" in pc
   and "const restRange = bleed ? root.haloRange : root._restRange;" in pc and "const restAlpha = bleed ? root.haloAlpha : root._restAlpha;" in pc
   and "readonly property bool _tone: Theme.mxBleed && !Theme.lookMagma" in pc
   and "readonly property bool _beatLive: !root._tone && Beat.enabled && Beat.hot && !Prefs.reducedMotion" in pc,
   "the six-stop edge of the other looks, the unfocused edge, the halo's size and the still edge under this look are the lines they were")
ok('strong ? strongEdge : magma ? "rgba(ff4500ff) rgba(ffa500ff) 45deg" : glass ? glassEdge : "rgba(4f7fa6a6)",' in prefs and 'strong ? strongEdgeOff : magma ? "rgba(4a2318a6)" : glass ? glassEdgeOff : "rgba(4f7fa673)",' in prefs,
   "Prefs: Magma's and ICE's first paint are the lines they were")
adapter = prefs[prefs.index("JsonAdapter {"):]
start = {k: v for k, v in re.findall(r"(?m)^            property \w+ (glass_rich|glass_tone|theme_wear|theme_black_glass): (\S+)", adapter)}
ok(start == {"glass_rich": "false", "glass_tone": "true", "theme_wear": "2", "theme_black_glass": "true"},
   "glass_rich starts off; glass_tone on, theme_wear 2 and theme_black_glass on start as they did (%s)" % start)

# ---------------------------------------------------------------- 2. and 3. run
ENTRY = r"""
import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    id: root
    function say(step) {
        console.log("T0180 " + JSON.stringify({ step: step, bleed: Theme.mxBleed, magma: Theme.lookMagma, rich: Prefs.glassRich, tRich: Theme.glassRich,
            tone: Prefs.glassTone, tTone: Theme.glassTone, wear: Prefs.themeWear, black: Prefs.themeBlackGlass, shipped: Prefs._shipped ? Prefs._shipped.glass_rich : null,
            alpha: bp.haloAlpha, range: bp.haloRange, batch: bp._lastBatch }));
    }
    function put(o) { raw.setText(JSON.stringify(o)); }
    FileView { id: raw; path: Quickshell.env("HOME") + "/.config/nyxus/settings.json"; printErrors: false; blockWrites: true }
    BorderPulse { id: bp }
    property var plan: [
        function () { root.say("own-file"); root.put({ schema_version: 5 }); },                              // the key is taken out: a Reset
        function () { root.say("reset"); root.put({ schema_version: 5, glass_rich: true }); },
        function () { root.say("on-again"); root.put({ schema_version: 5, high_contrast: true }); },
        function () { bp.write(true); root.say("contrast"); root.put({ schema_version: 5, look_set: "magma" }); },
        function () { bp.write(true); root.say("magma"); root.put({ schema_version: 5 }); },
        function () { bp.write(true); root.say("back"); Qt.quit(); }
    ]
    property int at: 0
    Timer { interval: 1300; running: true; repeat: true; onTriggered: root.plan[root.at++]() }
}
"""

def run():
    qs = next((p for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep) for p in [os.path.join(d or ".", "qs")]
               if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256)), None)
    if not qs: return None, [], "qs is not installed, so nothing could be run"
    work = pathlib.Path(tempfile.mkdtemp(prefix="t0180-"))
    try:
        tree = work / "tree"
        shutil.copytree(repo / "quickshell", tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git"))
        (tree / "zz_t0180.qml").write_text(ENTRY, encoding="utf-8")
        (work / "h/.config/nyxus").mkdir(parents=True); (work / "r").mkdir(mode=0o700); (work / "bin").mkdir()
        # a computer that already has the key: it was switched on there, and it stays on
        (work / "h/.config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5, "glass_rich": True}))
        # Stand-ins, first on this run's PATH only. hyprctl writes down what it is told and reaches no compositor; the
        # rest are silent, so the run changes nothing outside its own folder (the login screen's look among them).
        (work / "bin/hyprctl").write_text("#!/bin/sh\nprintf '%s\\n' \"$*\" >> \"$T0180_SENT\"\nexit 0\n")
        for tool in ("nyxus-publish-look", "nyxus-qt-look", "gsettings", "nyxus-brightness", "udevadm"):
            (work / "bin" / tool).write_text("#!/bin/sh\nexit 0\n")
        for f in (work / "bin").iterdir(): f.chmod(0o755)
        env = {"PATH": "%s%s%s" % (work / "bin", os.pathsep, os.environ.get("PATH", "/usr/bin")), "LANG": "C.UTF-8", "HOME": str(work / "h"),
               "XDG_RUNTIME_DIR": str(work / "r"), "QT_QPA_PLATFORM": "offscreen", "PYTHONDONTWRITEBYTECODE": "1", "T0180_SENT": str(work / "sent.txt"),
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/bus",
               "NYXUS_LOOK_SOCK": str(work / "no-look.sock"), "NYXUS_LOOK_FILE": str(work / "no-look-state" / "look")}
        r = subprocess.run(["timeout", "-k", "5", "50", qs, "-p", str(tree / "zz_t0180.qml")], env=env, capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        sent = (work / "sent.txt").read_text().split("\n") if (work / "sent.txt").exists() else []
        errs = [l for l in log.split("\n") if re.search(r"(ReferenceError|TypeError|is not a type|is not defined|Cannot assign|Failed to load configuration)", l)
                and re.search(r"(BorderPulse|Prefs|zz_t0180)\.qml", l)]
        return {d["step"]: d for d in (json.loads(m.group(1)) for m in re.finditer(r"T0180 (\{.*\})", log))}, sent, "\n".join(errs[:5]) or log[-1200:]
    finally:
        shutil.rmtree(work, ignore_errors=True)

def sent_edge(batch):
    m = re.search(r"keyword general:col\.active_border (.*?) ; ", batch); return m.group(1) if m else ""
def sent_halo(batch):
    m = re.search(r"keyword decoration:shadow:color rgba\(([0-9a-f]{6})([0-9a-f]{2})\) ;", batch); return m.groups() if m else ("", "")

o, sent, tail = run()
STEPS = ["own-file", "reset", "on-again", "contrast", "magma", "back"]
if o is None:
    ok(False, tail)
elif sorted(o) != sorted(STEPS):
    ok(False, "all %d readings came back (%s)\n%s" % (len(STEPS), sorted(o), tail))
else:
    ok(not re.search(r"(ReferenceError|TypeError|is not a type|is not defined|Cannot assign)", tail) or "T0180" in tail.split("\n")[0],
       "the real Prefs and BorderPulse load and run with no QML error in them")
    a, b, c, hc, mg, back = (o[s] for s in STEPS)
    # ---- the edge and the halo, as sent
    # at rest the edge is exactly the first paint; coming back from another look it is still easing home, so there the
    # glint is held to its formula's range (0.62 .. 1.0 of white) and the halo to its resting size or a little over
    for name, d, still in (("at rest", a, True), ("after the other looks, back in this one", back, False)):
        col, alpha = sent_halo(d["batch"]); e = sent_edge(d["batch"])
        g = re.fullmatch(r"rgba\(ffffff([0-9a-f]{2})\) rgba\(ffffff1a\) rgba\(050407ff\) 45deg", e)
        ok(d["bleed"] is True and g is not None and (e == EDGE if still else 0.62 <= int(g.group(1), 16) / 255.0 <= 1.0)
           and ("keyword general:col.inactive_border %s ;" % EDGE_OFF) in d["batch"],
           "%s, the batch BorderPulse sends: the focused edge is white into black, the others end in black (%s)" % (name, e))
        rng = re.search(r"keyword decoration:shadow:range (\d+) ;", d["batch"]); rng = int(rng.group(1)) if rng else 0
        ok(col == "050407" and (int(alpha or "0", 16) == d["alpha"] and rng == d["range"] if still else d["alpha"] <= int(alpha or "0", 16) <= 0xe0 and d["range"] <= rng <= d["range"] + 8)
           and "keyword decoration:shadow:color_inactive rgba(050407" in d["batch"],
           "%s: the halo is Onyx #050407 at strength 0x%s over %d px (it was plum 7b2491)" % (name, alpha, rng))
    first = [l for l in sent if l.startswith("keyword general:col.active_border ")]
    ok(len(first) >= 1 and first[0] == "keyword general:col.active_border " + EDGE and ("keyword general:col.inactive_border " + EDGE_OFF) in sent,
       "the first paint Prefs sends is the same edge (%s)" % (first[0] if first else None))
    told = "\n".join(sent) + "".join(d["batch"] for d in o.values())
    ok(not re.search(r"7b2491|4c0c5c|ead8ee", told, re.I), "in the whole run, in all three looks, no velvet colour is sent to the compositor")
    # ---- the other looks still get their own
    # T-0209: high contrast is this look made stronger: the whole edge is white, and a window that is not in use has a grey one
    ok(hc["bleed"] is True and sent_edge(hc["batch"]) == "rgba(ffffffff) rgba(ffffffff) 45deg" and "keyword general:col.inactive_border rgba(767676ff) 135deg ;" in hc["batch"]
       and "keyword general:col.active_border rgba(ffffffff)" in sent,
       "high contrast: the same look with a solid white edge, a grey one on the other windows (%s)" % sent_edge(hc["batch"])[:44])
    ok(mg["magma"] is True and len(re.findall(r"rgba\(", sent_edge(mg["batch"]))) == 6 and sent_halo(mg["batch"])[0] not in ("", "050407")
       and "keyword general:col.active_border rgba(ff4500ff) rgba(ffa500ff) 45deg" in sent,
       "Magma: its own first paint, six-stop edge and glow, as before (%s, halo %s)" % (sent_edge(mg["batch"])[:44], sent_halo(mg["batch"])[0]))
    # ---- glass_rich
    ok(a["shipped"] is False, "the shipped starting value of glass_rich is off (%s)" % a["shipped"])
    ok(a["rich"] is True and a["tRich"] is True, "a computer that already has glass_rich on in its settings file keeps it on (%s)" % a["rich"])
    ok(b["rich"] is False and b["tRich"] is False and b["tTone"] is True,
       "a Reset (the key out of the file) gives off in the running shell, and the glass keeps its darker plum (glass_tone) (%s, %s)" % (b["rich"], b["tTone"]))
    ok(c["rich"] is True and back["rich"] is False, "switched on again it is on; a file without the key is off again")
    ok(b["tone"] is True and b["wear"] == 2 and b["black"] is True, "glass_tone, theme_wear and theme_black_glass start as they did (%s, %s, %s)" % (b["tone"], b["wear"], b["black"]))

print("\ntest_t0180_window_edge: %s" % ("PASS" if bad == 0 else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
