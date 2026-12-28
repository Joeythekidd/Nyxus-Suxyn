#!/usr/bin/env python3
"""T-0309: Regression tests for 6 UI polish & telemetry accuracy fixes.

Covers:
  1. PRP-0499 (quickshell/AppNav.qml): badge count text color readable under Theme.mxBleed.
  2. PRP-0516 (quickshell/Sysmon.qml + quickshell/VitalsModel.js): DISK tile uses driveBusy
     (excluding zram) and VitalsModel caps io stall by real drive busy %.
  3. PRP-0489 (quickshell/CalcGraph.qml): readout bounds update on resize without pan/zoom.
  4. PRP-0490 (quickshell/FlyCard.qml): binds Sys.vitalsActive while open so Throughput
     populates immediately without opening Start first.
  5. PRP-0515 (quickshell/MediaSources.qml): CareBox tile captions constrained & elided so
     'Missing artist or album' never collides with 'Length unknown' or the right edge.
  6. PRP-0514 (quickshell/tests/t0265_room.py): step index renamed from 'i' to '_stepIdx'
     and eval() wrapped in a function so 'var i' in step code cannot loop forever.
"""
import json
import os
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
QS = ROOT / "quickshell"
sys.path.insert(0, str(QS / "tests"))
from t0265_room import REAL, Room  # noqa: E402

BAD = []


def ok(cond, what, detail=""):
    tag = "  ok   " if cond else "  FAIL "
    msg = tag + what + ("" if cond or not detail else "\n         " + str(detail)[:600])
    print(msg, flush=True)
    if not cond:
        BAD.append(what)


def static_checks():
    print("== 1. Static & unit checks", flush=True)

    # PRP-0499: AppNav.qml badge text color under Theme.mxBleed
    appnav = (QS / "AppNav.qml").read_text(encoding="utf-8")
    m = re.search(r"id:\s*bdg\b.*?\}", appnav, re.S)
    ok(bool(m) and "Theme.mxBleed ? Theme.swaTextValue : Theme.swaVoid" in m.group(0),
       "PRP-0499: AppNav badge text uses Theme.swaTextValue under Theme.mxBleed",
       m.group(0) if m else "bdg block not found")

    # PRP-0516: Sysmon DISK tile uses driveBusy + VitalsModel.js node suite passes
    sysmon = (QS / "Sysmon.qml").read_text(encoding="utf-8")
    dm = re.search(r'kicker:\s*qsTr\("DISK"\).*?tid:\s*"Storage"', sysmon, re.S)
    ok(bool(dm) and "vitals.app.driveBusy" in dm.group(0) and "vitals.app.diskBusy" not in dm.group(0),
       "PRP-0516: Sysmon DISK tile uses driveBusy instead of diskBusy",
       dm.group(0) if dm else "DISK tile not found")

    node = subprocess.run(["node", str(QS / "tests" / "test_vitals_model.js")],
                          capture_output=True, text=True, check=False)
    ok(node.returncode == 0 and "PASS" in node.stdout,
       "PRP-0516: VitalsModel.js unit tests pass",
       (node.stdout + node.stderr).strip())

    # PRP-0489: CalcGraph updates readout on width/height/plot size changes
    cg = (QS / "CalcGraph.qml").read_text(encoding="utf-8")
    ok(bool(re.search(r"onWidthChanged:\s*\{[^}]*g\.updateReadout\(\)[^}]*g\.paintSoon\(\)", cg))
       and bool(re.search(r"onHeightChanged:\s*\{[^}]*g\.updateReadout\(\)[^}]*g\.paintSoon\(\)", cg)),
       "PRP-0489: CalcGraph calls updateReadout() alongside paintSoon() on resize")

    # PRP-0490: FlyCard binds Sys.vitalsActive
    fc = (QS / "FlyCard.qml").read_text(encoding="utf-8")
    ok(bool(re.search(r'Binding\s*\{[^}]*target:\s*Sys[^}]*property:\s*"vitalsActive"[^}]*value:\s*true', fc, re.S)),
       "PRP-0490: FlyCard binds Sys.vitalsActive while open/visible")

    # PRP-0515: MediaSources CareBox tile captions constrained & elided
    ms = (QS / "MediaSources.qml").read_text(encoding="utf-8")
    cm = re.search(r"id:\s*tile\b.*?// formats as one bar", ms, re.S)
    ok(bool(cm)
       and "anchors.right: parent.right" in cm.group(0)
       and "elide: Text.ElideRight" in cm.group(0)
       and "width: parent.width" in cm.group(0),
       "PRP-0515: MediaSources CareBox tile Column & Text constrained and elided",
       cm.group(0) if cm else "tile block not found")
    ok("AppCap { Layout.fillWidth: true; label: col.modelData.cap }" in ms,
       "PRP-0515: MediaSources CareBox column AppCap fills column width")

    # PRP-0514: t0265_room.py renamed step index and wrapped eval()
    rm = (QS / "tests" / "t0265_room.py").read_text(encoding="utf-8")
    ok("property int i:" not in rm and "property int _stepIdx: -1" in rm,
       "PRP-0514: t0265_room.py renames ShellRoot step index from i to _stepIdx")
    ok("return (function () { return eval(code); })();" in rm,
       "PRP-0514: t0265_room.py wraps eval(code) in an isolated function")


def runtime_calc_and_room():
    print("== 2. Runtime: CalcGraph resize readout (PRP-0489) + Room var i safety (PRP-0514)", flush=True)
    room = Room(QS, "Calculator", "Bus.calculatorOpen = true")
    read_graph = """(function () {
        var g = null;
        root.walk(function (it) {
            if (!g && it.ppu !== undefined && it.readout !== undefined && it.pw !== undefined) g = it;
        });
        if (!g) return null;
        return { readout: g.readout, cx: g.cx, cy: g.cy, ppu: g.ppu, pw: g.pw, ph: g.ph };
    })()"""
    steps = [
        {"n": "small", "size": "480x720", "js": "win.setMode('graph')", "hold": 500,
         "until": "(function () { var g = null; root.walk(function (it) { if (!g && it.ppu !== undefined && it.pw > 100) g = it; }); return !!g; })()",
         "most": 10000, "get": read_graph},
        # PRP-0514: step index is 1; assigning `var i = 0` inside eval previously reset root.i and looped forever!
        {"n": "var_i_guard", "js": "for (var i = 0; i < 2; i++) {}", "hold": 150,
         "get": "({ stepIdx: root._stepIdx, ran: true })"},
        {"n": "large", "size": "1200x800", "hold": 600,
         "until": "(function () { var g = null; root.walk(function (it) { if (!g && it.ppu !== undefined && it.pw > 700) g = it; }); return !!g; })()",
         "most": 10000, "get": read_graph},
    ]
    try:
        said = room.run(steps, 90)
        ok(room.done() and len(said) == 3,
           "PRP-0514: Room finishes all 3 steps even when step code uses 'var i'",
           (list(said.keys()), room.log[-600:]))
        vg = (said.get("var_i_guard") or {}).get("got") or {}
        ok(vg.get("stepIdx") == 1 and vg.get("ran") is True,
           "PRP-0514: _stepIdx stays intact across 'var i' loop", vg)

        s = (said.get("small") or {}).get("got") or {}
        lg = (said.get("large") or {}).get("got") or {}
        ok(bool(s) and bool(lg) and lg.get("pw", 0) > s.get("pw", 0) + 300,
           "PRP-0489: CalcGraph plot grew after resize", (s, lg))
        nums = re.findall(r"-?\d+(?:\.\d+)?", str(lg.get("readout", "")).replace("\u2212", "-"))
        ok(len(nums) == 4 and s.get("readout") != lg.get("readout"),
           "PRP-0489: CalcGraph readout text updated on resize without pan/zoom",
           (s.get("readout"), lg.get("readout")))
        if len(nums) == 4 and lg.get("ppu"):
            x0, x1, y0, y1 = [float(v) for v in nums]
            hw = lg["pw"] / 2.0 / lg["ppu"]
            hh = lg["ph"] / 2.0 / lg["ppu"]
            ex0, ex1 = lg["cx"] - hw, lg["cx"] + hw
            ey0, ey1 = lg["cy"] - hh, lg["cy"] + hh
            tol = 0.05
            ok(abs(x0 - ex0) < tol and abs(x1 - ex1) < tol and abs(y0 - ey0) < tol and abs(y1 - ey1) < tol,
               "PRP-0489: resized readout bounds match cx/cy/ppu/pw/ph",
               {"got": [x0, x1, y0, y1], "want": [round(ex0, 4), round(ex1, 4), round(ey0, 4), round(ey1, 4)]})
        ok(not room.errors(), "CalcGraph/Room: no QML errors", room.errors()[:4])
    finally:
        room.close()


def runtime_flycard_vitals():
    print("== 3. Runtime: FlyCard binds Sys.vitalsActive & Throughput populates (PRP-0490)", flush=True)
    room = Room(QS, "SidePanel", "Bus.flyoutOpen = false")
    if os.path.exists("/usr/bin/setpriv"):
        (room.bin / "setpriv").symlink_to("/usr/bin/setpriv")
    steps = [
        {"n": "closed", "hold": 500, "until": "true",
         "get": "({ active: Sys.vitalsActive, net: Sys.netText, expanded: win.expanded })"},
        {"n": "opened", "js": "win.open = true", "hold": 300,
         "until": "Sys.vitalsActive === true && Sys.netText !== '—' && Sys.netText !== ''",
         "most": 10000,
         "get": "({ active: Sys.vitalsActive, net: Sys.netText, expanded: win.expanded })"},
        {"n": "reclosed", "js": "win.collapse()", "hold": 300,
         "until": "Sys.vitalsActive === false",
         "most": 5000,
         "get": "({ active: Sys.vitalsActive, expanded: win.expanded })"},
    ]
    try:
        said = room.run(steps, 90)
        ok(room.done() and len(said) == 3, "PRP-0490: SidePanel/FlyCard room completed all steps", room.log[-600:])
        c = (said.get("closed") or {}).get("got") or {}
        o = (said.get("opened") or {}).get("got") or {}
        r = (said.get("reclosed") or {}).get("got") or {}
        ok(c.get("active") is False and c.get("expanded") is False,
           "PRP-0490: Sys.vitalsActive is false while flyout is closed", c)
        ok(o.get("active") is True and o.get("expanded") is True
           and bool(re.search(r"\d+\s*(?:B/s|KB/s|MB/s)", str(o.get("net", "")))),
           "PRP-0490: opening only SidePanel/FlyCard activates vitals and populates Throughput", o)
        ok(r.get("active") is False and r.get("expanded") is False,
           "PRP-0490: closing flyout releases Sys.vitalsActive", r)
        ok(not [e for e in room.errors() if "FlyCard" in e or "SidePanel" in e or "JSERR" in e],
           "PRP-0490: no FlyCard/SidePanel QML errors", room.errors()[:4])
    finally:
        room.close()


def runtime_appnav_badge():
    print("== 4. Runtime: AppNav badge text color under Theme.mxBleed (PRP-0499)", flush=True)
    probe = """import Quickshell
import QtQuick
ShellRoot {
    id: root
    FloatingWindow {
        id: fw
        visible: true
        implicitWidth: 240; implicitHeight: 60
        AppNav { id: nav; anchors.fill: parent; label: "Inbox"; count: "7"; badge: true }
    }
    function badgeColor() {
        var c = null;
        (function w(it) {
            if (!it || !it.visible || c !== null) return;
            if (it.text === "7" && it.color !== undefined) { c = String(it.color); return; }
            for (var k = 0; k < it.children.length; ++k) w(it.children[k]);
        })(nav);
        return c;
    }
    Timer {
        interval: 350; running: true; repeat: false
        onTriggered: {
            var res = { bleed: Theme.mxBleed, col: root.badgeColor(), voidCol: String(Theme.swaVoid), valCol: String(Theme.swaTextValue) };
            console.log("APPNAV_RES " + JSON.stringify(res));
            console.log("ALLDONE");
            Qt.quit();
        }
    }
}
"""

    def run_mode(master, bleed_flag):
        room = Room(QS, "SidePanel", "true")
        (room.home / ".config/nyxus/settings.json").write_text(json.dumps({
            "schema_version": 5, "look_set": "ice", "theme_master": master, "theme_bleed": bleed_flag,
        }))
        try:
            (room.tree / "probe.qml").write_text(probe)
            p = subprocess.run(
                [REAL["cage"], "--", REAL["qs"], "-p", str(room.tree / "probe.qml")],
                env=room.env, capture_output=True, text=True, check=False, timeout=25,
            )
            out = p.stdout + p.stderr
            m = re.search(r"APPNAV_RES (\{.*\})", out)
            return json.loads(m.group(1)) if m else {"raw": out[-600:]}
        finally:
            room.close()

    bleed = run_mode(True, True)
    ice = run_mode(False, False)
    ok(bleed.get("bleed") is True and bleed.get("col") == bleed.get("valCol")
       and bleed.get("col") != bleed.get("voidCol"),
       "PRP-0499: under Theme.mxBleed, AppNav badge text is Theme.swaTextValue (not black-on-black swaVoid)",
       bleed)
    ok(ice.get("bleed") is False and ice.get("col") == ice.get("voidCol"),
       "PRP-0499: outside Theme.mxBleed, AppNav badge text stays Theme.swaVoid",
       ice)


def main():
    static_checks()
    lacks = [t for t in ("qs", "cage", "wlr-randr") if not REAL.get(t)]
    if lacks:
        print("SKIP runtime checks: needs " + ", ".join(lacks), flush=True)
    else:
        runtime_calc_and_room()
        runtime_flycard_vitals()
        runtime_appnav_badge()
    print("test_t0309_ui_telemetry: " + ("PASS" if not BAD else "FAIL %d" % len(BAD)), flush=True)
    return 1 if BAD else 0


if __name__ == "__main__":
    sys.exit(main())
