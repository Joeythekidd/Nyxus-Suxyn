#!/usr/bin/env python3
"""T-0039 (P1-AuditFix2): the first-boot traps of PRP-0049, the Recovery wiring of PRP-0050 and the hometown example
of PRP-0051 F stay fixed.

  Welcome   "Choose a picture…" (zenity, an ordinary window that the compositor puts UNDER the overlay): while it is
            open the Welcome is transparent, click-through and without the keyboard, and takes the keyboard back after.
  Wi-Fi     every network Sys keeps, in a scrolling list (not .slice(0, 5)); a key of 5 characters (WEP) can be typed.
            keyOk() is run under node: 5 and 8..64 characters pass, 0-4, 6, 7 and 65+ do not.
  Start     the Welcome and the Tour teach the key that is bound (Super + Space, hypr/hyprland.conf), not "tap Super".
  Recovery  SetPage has reveal(item), and every page.reveal(...) in a settings page resolves to it; shell.qml's
            "recovery" door has crash(path) -> Bus.showCrash, run under node: an absolute .json path answers "showing",
            sets Bus.crashFocus and opens Settings ▸ Recovery; anything else is refused and opens nothing; the page takes
            the hand-over once (Component.onCompleted + Connections) and clears it.
            (tests/test-recovery-crash-ipc.sh proves the same on the REAL shell, headless.)
  Weather   no personal hometown as the example place.
"""
from __future__ import annotations

import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
PASS = FAIL = 0


def check(cond: bool, msg: str, detail: str = "") -> None:
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f"ok    {msg}")
    else:
        FAIL += 1
        print(f"FAIL  {msg}" + (f": {detail}" if detail else ""))


def code(path: Path) -> str:
    """QML/JS without comments"""
    t = path.read_text(errors="replace")
    t = re.sub(r"/\*.*?\*/", "", t, flags=re.S)
    return "\n".join(re.sub(r"(?<![:\"'\\])//.*$", "", line) for line in t.split("\n"))


def js_function(src: str, name: str) -> str:
    m = re.search(r"\bfunction\s+" + name + r"\s*\(", src)
    if not m:
        return ""
    i = src.index("{", m.end())
    depth, j = 0, i
    while j < len(src):
        depth += {"{": 1, "}": -1}.get(src[j], 0)
        j += 1
        if depth == 0:
            break
    return src[m.start():j]


def node(script: str) -> tuple[int, str]:
    r = subprocess.run(["node", "-e", script], capture_output=True, text=True, timeout=30)
    return r.returncode, (r.stdout + r.stderr).strip()


def main() -> int:
    wel, tour = code(QS / "Welcome.qml"), code(QS / "Tour.qml")
    have_node = shutil.which("node") is not None

    # ── Welcome: the picture chooser is never trapped under the overlay ──
    check(re.search(r"_picking\s*:\s*facePick\.running", wel) is not None, "the Welcome knows when the picture chooser is open")
    check(re.search(r"_present\s*:\s*root\.shown\s*&&\s*!root\._picking", wel) is not None, "…and is 'present' only when shown and not picking")
    check(re.search(r"keyboardFocus:\s*root\._present\s*\?", wel) is not None, "it lets go of the keyboard while the chooser is open")
    check(re.search(r"mask:\s*Region\s*\{\s*width:\s*root\._present", wel) is not None, "it lets clicks through while the chooser is open")
    check(len(re.findall(r"opacity:\s*root\._present\s*\?\s*1\s*:\s*0", wel)) >= 2, "the scrim and the card fade out while the chooser is open")
    fp = re.search(r"id:\s*facePick(.*?)\n    \}", wel, re.S)
    check(bool(fp) and re.search(r"onRunningChanged:.*!running.*forceActiveFocus", fp.group(1)) is not None,
          "when the chooser closes, the Welcome takes the keyboard back")
    check(re.search(r"keyboardFocus:\s*root\.shown\s*\?", wel) is None, "no keyboard grab is tied to `shown` alone any more")

    # ── Wi-Fi: all networks, scrolling; WEP keys ──
    check(".slice(0, 5)" not in wel, "the Wi-Fi step no longer cuts the list at five networks")
    check(re.search(r"readonly property var nets:\s*Sys\.wifiNetworks\s*\|\|\s*\[\]", wel) is not None, "it lists every network Sys keeps")
    check(re.search(r"Flickable\s*\{\s*id:\s*wf\b", wel) is not None and "ScrollRail { flick: wf" in wel, "the list scrolls, with a rail")
    check("length >= 8" not in wel, "no `length >= 8` gate is left on the Wi-Fi key")
    check(wel.count("wp.keyOk(pw.text)") == 2, "Connect and Enter both use keyOk()")
    ko = js_function(wel, "keyOk")
    if have_node and ko:
        cases = {"": False, "abcd": False, "abcde": True, "abcdef": False, "abcdefg": False, "abcdefgh": True,
                 "a" * 13: True, "a" * 26: True, "a" * 63: True, "a" * 64: True, "a" * 65: False}
        rc, out = node(ko + "\nconsole.log(JSON.stringify(" + json.dumps(list(cases)) + ".map(keyOk)));")
        got = json.loads(out) if rc == 0 else None
        check(got == list(cases.values()), "keyOk(): 5 (WEP) and 8-64 (WPA, WEP 10/13/26) pass; 0-4, 6, 7, 65+ do not",
              f"rc={rc} out={out}")
    else:
        check(bool(ko), "keyOk() is defined (node not found: its cases were not run)")

    # ── Start: teach the key that is bound ──
    hy = (REPO / "hypr" / "hyprland.conf").read_text()
    check(re.search(r"^\$mod\s*=\s*SUPER\b", hy, re.M) is not None
          and re.search(r"^bind\s*=\s*\$mod,\s*Space,\s*exec,\s*qs ipc call nyxus launcher\s*$", hy, re.M) is not None,
          "hyprland.conf binds Start to Super + Space")
    row = re.search(r'\{\s*k:\s*(\[[^\]]*\])\s*,\s*t:\s*qsTr\("Start"\)', wel)
    check(bool(row) and json.loads(row.group(1)) == ["Super", "Space"], "the Welcome's Start keycap is Super + Space",
          row.group(1) if row else "no Start row")
    for key in ("start", "search"):
        m = re.search(r'\{\s*key:\s*"' + key + r'".*?keyHint:\s*(\[[^\]]*\])', tour, re.S)
        check(bool(m) and json.loads(m.group(1)) == ["Super", "Space"], f"the Tour's '{key}' stop shows Super + Space",
              m.group(1) if m else "no stop")
    check(re.search(r"tap the Super key|tap Super\b", wel + tour, re.I) is None, "nothing teaches 'tap the Super key' any more")
    check("**Super + Space** opens the Start menu" in (REPO / "docs" / "USER-GUIDE.md").read_text(),
          "the user guide agrees (Super + Space)")

    # ── Recovery: page.reveal exists; crash() door ──
    sp = code(QS / "SetPage.qml")
    check(re.search(r"\bfunction\s+reveal\s*\(\s*it\s*\)", sp) is not None, "SetPage has reveal(item)")
    check(re.search(r"function revealFocus\(\)\s*\{[^}]*page\.reveal\(", sp, re.S) is not None, "revealFocus() goes through reveal()")
    # reveal() run under node on a mock item tree (Stage 1, T-0039: a click into a SCROLLED crash report gave the text
    # focus, revealFocus() followed the text's top — thousands of px above its 360 px box — and the panel left the view)
    rv, isc = js_function(sp, "reveal"), js_function(sp, "isScroller")
    check(bool(isc), "SetPage has isScroller() (reveal() uses it to find an inner scroller)")
    if have_node and rv:
        isc = isc or "function isScroller(o) { return false; }"     # an older reveal() without it: run it as it was
        harness = r"""
function Item(y, h, parent) { this.y = y; this.height = h; this.parent = parent; }
Item.prototype.mapToItem = function (t, x, yy) {
    var s = 0, p = this; while (p && p !== t) { s += p.y; p = p.parent; }
    if (p !== t) throw new Error("not an ancestor"); return { x: x, y: s + yy };
};
function Flick(y, h, parent, ch, cy) {
    Item.call(this, y, h, parent); this.flickableDirection = 1; this.contentHeight = ch;
    var self = this; this.contentItem = new Item(0, ch, this);
    Object.defineProperty(this, "contentY", { get: function () { return -self.contentItem.y; }, set: function (v) { self.contentItem.y = -v; } });
    this.contentY = cy;
}
Flick.prototype = Object.create(Item.prototype);
var root = new Item(0, 800, null);
var ctx = { flick: new Flick(0, 687, root, 3000, 688), Theme: { s6: 24 }, page: {} };
with (ctx) { var reveal = REVEAL; var isScroller = ISSCROLLER; }
ctx.page.isScroller = isScroller;
var f = ctx.flick, out = {};
var panel = new Item(728, 500, f.contentItem);
var inner = new Flick(60, 360, panel, 5000, 3000);
var text = new Item(0, 5000, inner.contentItem);
out.scrolledReport = [reveal(text), f.contentY, inner.contentY];
f.contentY = 688; out.below = [reveal(new Item(2500, 40, f.contentItem)), f.contentY];
f.contentY = 688; out.above = [reveal(new Item(100, 40, f.contentItem)), f.contentY];
f.contentY = 688; out.offPage = [reveal(new Item(0, 40, root)), f.contentY];
f.contentY = 688; var low = new Item(2600, 500, f.contentItem); var lowInner = new Flick(60, 360, low, 5000, 4000);
out.innerBelow = [reveal(new Item(0, 5000, lowInner.contentItem)), f.contentY];
f.contentY = 688; var tall = new Flick(100, 2000, f.contentItem, 2000, 0); var row = new Item(1500, 40, tall.contentItem);
out.rowOfTallList = [reveal(row), f.contentY];
f.contentY = 688; var shown = new Item(900, 400, f.contentItem); var list = new Flick(0, 360, shown, 2000, 200);
out.rowInsideBox = [reveal(new Item(300, 40, list.contentItem)), f.contentY];
f.contentY = 688; out.rowOutsideBox = [reveal(new Item(1500, 40, list.contentItem)), f.contentY];
f.contentY = 688; out.isScroller = [isScroller(inner), isScroller(text), isScroller(null)];
console.log(JSON.stringify(out));
""".replace("REVEAL", rv.replace("function reveal", "function", 1)).replace("ISSCROLLER", isc.replace("function isScroller", "function", 1))
        rc, outp = node(harness)
        got = json.loads(outp) if rc == 0 else {}
        check(got.get("scrolledReport") == [True, 688, 3000],
              "reveal(text inside a scrolled inner report) keeps the report's box in view (page stays at 688, report at 3000)",
              f"rc={rc} out={outp}")
        check(got.get("below") == [True, 1877] and got.get("above") == [True, 76],
              "reveal() scrolls just enough for an item below / above the view", f"{got.get('below')} {got.get('above')}")
        check(got.get("offPage") == [False, 688], "reveal() leaves an item that is not on the page alone", str(got.get("offPage")))
        check(got.get("innerBelow") == [True, 2313], "an inner scroller below the view is brought in by its box (clamped to the end)",
              str(got.get("innerBelow")))
        check(got.get("isScroller") == [True, False, False], "isScroller() tells a Flickable from a plain item", str(got.get("isScroller")))
        check(got.get("rowOfTallList") == [True, 977],
              "a row far down a tall inner list that does not scroll is followed to the row, not the list's top",
              str(got.get("rowOfTallList")))
        check(got.get("rowInsideBox") == [True, 688] and got.get("rowOutsideBox") == [True, 688],
              "a row of a scrolling list already in view leaves the page still, in or out of the list's own box",
              f"{got.get('rowInsideBox')} {got.get('rowOutsideBox')}")
    else:
        check(bool(rv), "reveal() is defined (node not found: its cases were not run)")

    callers = []
    for p in sorted(QS.glob("SetPage*.qml")):
        if p.name == "SetPage.qml":            # the scaffold itself (revealFocus uses it)
            continue
        c = code(p)
        if re.search(r"\bpage\.reveal\b", c):
            callers.append(p.name)
            check(re.search(r"^SetPage\s*\{\s*\n\s*id:\s*page\b", c, re.M) is not None,
                  f"{p.name} calls page.reveal and its `page` is a SetPage")
    check("SetPageRecovery.qml" in callers, "SetPageRecovery's Get files back / Restore buttons scroll with page.reveal", ", ".join(callers))

    shell = code(QS / "shell.qml")
    rec = re.search(r'IpcHandler\s*\{\s*target:\s*"recovery"(.*?)\n    \}', shell, re.S)
    check(bool(rec) and re.search(r"function crash\(path: string\): string\s*\{\s*return Bus\.showCrash\(path\);", rec.group(1)) is not None,
          "shell.qml's recovery door has crash(path) -> Bus.showCrash(path)")
    bus = code(QS / "Bus.qml")
    sc = js_function(bus, "showCrash")
    check(bool(sc) and "property string crashFocus" in bus and "property int crashFocusSeq" in bus, "Bus has showCrash, crashFocus and crashFocusSeq")
    if have_node and sc:
        harness = ("var ctx = { crashFocus: '', crashFocusSeq: 0, opened: [], openSettings: function (k) { this.opened.push(k); } };\n"
                   "with (ctx) { var showCrash = " + sc.replace("function showCrash", "function", 1) + "; }\n"
                   "var out = [];\n"
                   "out.push([showCrash('/home/u/.cache/nyxus/crashes/20261218-1-x.json'), ctx.crashFocus, ctx.crashFocusSeq, ctx.opened.slice()]);\n"
                   "out.push([showCrash('/home/u/.cache/nyxus/crashes/20261218-1-x.json'), ctx.crashFocusSeq]);\n"
                   "ctx.crashFocus = ''; ctx.opened = [];\n"
                   "out.push([showCrash('relative.json'), showCrash(''), showCrash(null), showCrash('/tmp/x.txt'), ctx.crashFocus, ctx.opened.length]);\n"
                   "console.log(JSON.stringify(out));")
        rc, outp = node(harness)
        got = json.loads(outp) if rc == 0 else None
        want = [["showing", "/home/u/.cache/nyxus/crashes/20261218-1-x.json", 1, ["recovery"]], ["showing", 2],
                ["not a crash report"] * 4 + ["", 0]]
        check(got == want, "Bus.showCrash: an absolute .json answers \"showing\", hands it over and opens Recovery; the "
              "same twice opens it twice; anything else is refused and opens nothing", f"rc={rc} out={outp}")
    rp = code(QS / "SetPageRecovery.qml")
    tf = js_function(rp, "takeCrashFocus")
    check(bool(tf) and re.search(r'Bus\.crashFocus\s*=\s*""', tf) is not None and "page.viewCrash(" in tf,
          "the Recovery page takes the hand-over once, clears it and opens the report")
    check(re.search(r"Component\.onCompleted:\s*\{[^}]*page\.takeCrashFocus\(\)", rp) is not None, "…when it is built for the request")
    check(re.search(r"target:\s*Bus\s*\n\s*function onCrashFocusSeqChanged\(\)\s*\{\s*page\.takeCrashFocus\(\);", rp) is not None,
          "…and when it was already open")
    check(re.search(r'\[\s*"python3",\s*page\.io,\s*"crash-report",\s*p\s*\]', rp) is not None,
          "the report comes from recovery-io.py crash-report (it checks the digest is in the crash folder)")
    check(re.search(r"Qt\.callLater\(page\.reveal,\s*crashPanel\)", rp) is not None, "the open report is scrolled into view")

    # ── Weather: no hometown ──
    hits = [str(p.relative_to(REPO)) for p in QS.glob("*.qml") if re.search(r"gaylord", p.read_text(errors="replace"), re.I)]
    check(not hits, "no shell file uses a personal hometown as its example place", ", ".join(hits))
    check("like Chicago or Tokyo, or a postal code" in (QS / "Weather.qml").read_text(), "Weather's example is worldwide")

    print(f"test_p1_auditfix2: {'PASS' if not FAIL else f'FAIL ({FAIL})'} ({PASS} ok)")
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
