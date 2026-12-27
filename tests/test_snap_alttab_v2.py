#!/usr/bin/env python3
"""T-0120: window keys inside the shell, Snap Assist and Snap Groups (W2-19).

  keys    nyxus-window-mode.conf and shell.qml name the same shortcuts; each key has its old command behind the "is the
          shell alive" test; that test, run by /bin/sh; and Hyprland itself reads the file (if one that reads .conf is here)
  help    Help still lists each of those keys in words, once
  snap    the real WinCtl and SnapLayouts against a stand-in for Hyprland's sockets: what is offered after a snap, filling a
          layout, when it stays away, the switch
  focus   where the keyboard goes when Snap Assist closes: Esc, another desktop, a click, another window
  alttab  the real AltTab with shell.qml's own altStep: Snap Assist lets the keyboard go before the switcher opens
  altoff  the same with the switcher switched off: the plain next window, 45 ms later if the keyboard had to be let go first
  group   the groups that make: going to a member, minimised, moved, replaced, restored, on another desktop
  task    Task View's card for a group

Everything runs in throwaway homes on the "offscreen" platform: no display, no bus, no live compositor. The keys themselves
need the compositor's shortcut protocol, so what a real key press does was checked in a nested Hyprland, not here.

Run: python3 -I -B tests/test_snap_alttab_v2.py     (exit 0 = PASS; under a minute)     NYX_ONLY=keys,snap ... some parts only
"""
import concurrent.futures, importlib.util, json, os, pathlib, re, shutil, socket, subprocess, sys, tempfile, threading, traceback

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent
QS = ROOT / "quickshell"
CONF = ROOT / "hypr/conf.d/nyxus-window-mode.conf"
spec = importlib.util.spec_from_file_location("t90_bench", HERE / "test_audit_pack_data_safety.py")
B = importlib.util.module_from_spec(spec)
spec.loader.exec_module(B)
A = {"red": "0xa1", "green": "0xa2", "blue": "0xa3", "gold": "0xa4", "tiny": "0xa5"}


class Hypr:
    """Hyprland's two sockets, as far as WinCtl uses them: the lists, and the dispatchers that change them."""
    def __init__(self, w):
        self.sig, self.log, self.ws, self.lock, self.grab = "t120", [], 1, threading.Lock(), False
        size = {"tiny": (200, 100)}
        self.wins = [dict(address=a, title=n.capitalize(), cls="app-" + n, ws=1, x=100 + 40 * i, y=80 + 30 * i, w=size.get(n, (600, 400))[0], h=size.get(n, (600, 400))[1])
                     for i, (n, a) in enumerate(A.items())]
        self.mru = [A[n] for n in ("red", "green", "blue", "gold", "tiny")]
        d = w / "r/hypr" / self.sig
        d.mkdir(parents=True)
        self.subs = []
        for name, fn in ((".socket.sock", self.request), (".socket2.sock", self.subs.append)):
            s = socket.socket(socket.AF_UNIX)
            s.bind(str(d / name))
            s.listen(64)
            threading.Thread(target=self.serve, args=(s, fn), daemon=True).start()

    def serve(self, s, fn):
        while True:
            c = s.accept()[0]
            if fn == self.subs.append:
                fn(c)
            else:
                threading.Thread(target=fn, args=(c,), daemon=True).start()

    def emit(self, line):
        for c in self.subs:
            try:
                c.sendall((line + "\n").encode())
            except OSError:
                pass

    def by(self, a):
        return next((x for x in self.wins if x["address"] == a), None)

    def request(self, c):
        with c:
            for part in [c.recv(65536).decode()]:
                with self.lock:
                    c.sendall(self.answer(part).encode())

    def answer(self, q):
        name = q.split("/", 1)[-1] if q.startswith("j/") else q
        spec = lambda w: {"id": -99, "name": "special:minimized"} if w["ws"] < 0 else {"id": w["ws"], "name": str(w["ws"])}
        cl = lambda w: {"address": w["address"], "mapped": True, "hidden": False, "visible": w["ws"] == self.ws, "at": [w["x"], w["y"]], "size": [w["w"], w["h"]], "workspace": spec(w),
                        "floating": True, "monitor": 0, "class": w["cls"], "title": w["title"], "initialClass": w["cls"], "initialTitle": w["title"], "pid": 1, "xwayland": False,
                        "pinned": False, "fullscreen": 0, "focusHistoryID": self.mru.index(w["address"])}
        if name.startswith("monitors"):
            return json.dumps([{"id": 0, "name": "T1", "x": 0, "y": 0, "width": 1600, "height": 1000, "scale": 1.0, "transform": 0, "reserved": [0, 0, 0, 100], "focused": True,
                                "activeWorkspace": {"id": self.ws, "name": str(self.ws)}, "specialWorkspace": {"id": 0, "name": ""}}])
        if name == "clients":
            return json.dumps([cl(w) for w in self.wins])
        if name == "activewindow":
            return json.dumps(cl(self.by(self.mru[0])))
        if name.startswith("workspaces"):
            return json.dumps([{"id": i, "name": str(i), "monitor": "T1", "windows": 1} for i in (1, 2)])
        if name.startswith("activeworkspace"):
            return json.dumps({"id": self.ws, "name": str(self.ws)})
        if q.startswith("dispatch "):
            self.dispatch(q[9:])
            return "ok"
        return "{}" if q.startswith("j/") else "ok"

    def dispatch(self, d):
        self.log.append(d)
        m = re.search(r"address:(0x\w+)", d)
        w = self.by(m.group(1)) if m else None
        op = d.split(" ")[0]
        if op == "test-grab":                       # a surface took the whole keyboard, or let it go (see COMMON)
            self.grab = d.endswith("1")
        elif op == "workspace":
            self.ws = int(d.split(" ")[1])
            self.emit("workspacev2>>%d,%d" % (self.ws, self.ws))
        elif op in ("focuswindow", "cyclenext") and self.grab:     # as Hyprland does: no window gets the focus while a surface holds the keyboard
            return
        if op == "cyclenext":
            here = [x["address"] for x in self.wins if x["ws"] == self.ws]
            i = here.index(self.mru[0]) if self.mru[0] in here else 0
            return self.dispatch("focuswindow address:" + here[(i + (-1 if "prev" in d else 1)) % len(here)])
        n = [int(x) for x in re.findall(r"(?<![\w])-?\d+(?=[ ,])", d.split("address:")[0])]
        if op == "resizewindowpixel" and w:
            w["w"], w["h"] = n[:2]
        elif op == "movewindowpixel" and w:
            w["x"], w["y"] = n[:2]
        elif op == "movetoworkspacesilent" and w:
            w["ws"] = -99 if "special" in d else n[0]
        elif op == "alterzorder" and w:
            self.wins.remove(w); self.wins.append(w)
        elif op == "focuswindow" and w:
            self.wins.remove(w); self.wins.append(w)
            self.mru.remove(w["address"]); self.mru.insert(0, w["address"])
            if w["ws"] > 0:
                self.ws = w["ws"]
            self.emit("activewindowv2>>" + w["address"][2:])
        elif op == "closewindow" and w:
            self.wins.remove(w); self.mru.remove(w["address"])
            self.emit("closewindow>>" + w["address"][2:])


def plan(steps):
    return "property var plan: [\n%s,\n [200, function () { Qt.quit(); }]]" % ",\n".join("[%s, function () { %s }]" % s for s in steps)


COMMON = r"""
    SnapLayouts { id: sl }
    property var alt: null
    readonly property bool grab: (sl.open && sl.keyMode) || (alt !== null && alt.open)
    // taking the keyboard shows at once; that it was let go reaches the compositor only a moment later, as with a real surface
    onGrabChanged: { late.stop(); if (grab) WinCtl.d("test-grab 1"); else late.start(); }
    Timer { id: late; interval: 20; onTriggered: WinCtl.d("test-grab 0") }
    readonly property var n: ({ "0xa1": "red", "0xa2": "green", "0xa3": "blue", "0xa4": "gold", "0xa5": "tiny" })
    function a(x) { for (var k in n) if (n[k] === x) return k; return ""; }
    function st(step) { var j = JSON.parse(sl.stateJson()), z = {}; for (var k in WinCtl.snapRec) z[n[k]] = WinCtl.snapRec[k].zone;
        say(step, { open: j.assist, key: j.key, cells: j.cells, offers: j.offers, snap: z, groups: WinCtl.groups.map(function (g) { return g.m.map(function (x) { return n[x]; }).sort().join("+"); }),
                    mini: WinCtl.wins.filter(function (w) { return w.mini; }).map(function (w) { return w.title; }), top: WinCtl.wins.slice(-3).map(function (w) { return n[w.address]; }),
                    active: n[WinCtl.activeAddr] || "", desk: WinCtl.focusedMon().wsId, ws: WinCtl.wins.map(function (w) { return n[w.address] + w.wsId; }), at: WinCtl.byAddr[a("green")] ? [WinCtl.byAddr[a("green")].x, WinCtl.byAddr[a("green")].y, WinCtl.byAddr[a("green")].w, WinCtl.byAddr[a("green")].h] : [] }); }
    function put(x, z) { WinCtl.sync(function () { WinCtl.snap(a(x), z, null, null, null, true); WinCtl.raise(a(x)); }); }
"""


def shell(P, w, name, steps, want, more=""):
    B.link(w, "python3")
    for t in ("nyxus-sound", "nyxus-monitor-plan"):
        B.stub(w, t)
    B.stub(w, "hyprctl", "echo '{\"version\": \"0.56.2\"}'")
    h = Hypr(w)
    rows, log = B.qml(w, name, COMMON + more + plan(steps), 45, W=w, HYPRLAND_INSTANCE_SIGNATURE=h.sig)
    return (rows, h) if B.got_all(P, rows, want, log, name) and P.ok(not (bad := [x for x in log.splitlines() if re.search(r"(WinCtl|SnapLayouts|TaskView)\.qml.*(Error|undefined)", x)]), "no script errors", bad[:3]) else (None, h)


OFFER = "function () { return sl.assist; }"


def part_snap(P):
    with B.room("snap") as w:
        r, h = shell(P, w, "snap", [
            ("function () { return WinCtl.wins.length === 5; }", "WinCtl.key('left');"),
            (OFFER, "st('left'); sl.offerKey(Qt.Key_Right); sl.offerKey(Qt.Key_Return);"),
            ("function () { return !sl.assist; }", ""), (300, "st('filled'); WinCtl.key('up');"),
            (700, "st('corner'); WinCtl.key('down');"), (700, "st('again'); WinCtl.focus(a('blue'));"),
            (300, "sl.address = a('blue'); sl.pick(4, 0);"),
            (OFFER, "st('quarters'); sl.choose(0);"), ("function () { return sl.ask && sl.ask.cells.length === 1; }", "st('second'); sl.offerKey(Qt.Key_A);"),
            (300, "st('typed'); WinCtl.key('up'); WinCtl.key('down');"), (600, "sl.setAssist(false);"),
            (200, "WinCtl.focus(a('gold'));"), (300, "WinCtl.key('right');"), (700, "st('off'); sl.setAssist(true); WinCtl.unsnap(a('gold'));"),
            (300, "WinCtl.lmb(true); WinCtl.drag = { addr: a('gold'), moving: true, zone: 'left', mon: WinCtl.mons[0], cx: 0, cy: 500, base: { x: 1, y: 1, w: 600, h: 400 } }; WinCtl.lmb(false);"),
            (700, "st('dragged'); WinCtl.lmb(true);"), (100, "st('pressed'); WinCtl.lmb(false);")],
            ("left", "filled", "corner", "again", "quarters", "second", "typed", "off", "dragged", "pressed"))
        if not r:
            return
        P.ok(r["left"]["open"] and r["left"]["key"] and r["left"]["cells"] == ["right"] and r["left"]["offers"] == ["Green", "Blue", "Gold"], "a half: the other half is offered, most recent first, no small dialog, with the keyboard", r["left"])
        P.ok(r["filled"]["snap"] == {"red": "left", "blue": "right"} and r["filled"]["groups"] == ["blue+red"] and r["filled"]["active"] == "blue", "the chosen window fills it, gets the keyboard, and the two are a group", r["filled"])
        P.ok(r["corner"]["snap"].get("blue") == "tr" and r["corner"]["open"] and r["corner"]["cells"] == ["br"], "Up makes it a corner: only the corner still free is offered", r["corner"])
        P.ok(r["again"]["snap"].get("blue") == "right" and not r["again"]["open"], "nothing free: nothing is offered", r["again"])
        P.ok(r["quarters"]["snap"].get("blue") == "tl" and r["quarters"]["cells"] == ["tr", "br"], "picked from a layout: that layout's other cells, less the one taken", r["quarters"])
        P.ok(r["second"]["cells"] == ["br"] and r["second"]["snap"].get("green") == "tr" and r["second"]["open"], "then the next free one", r["second"])
        P.ok(not r["typed"]["open"], "any other key closes it", r["typed"])
        P.ok(r["off"]["snap"].get("gold") == "right" and not r["off"]["open"], "switched off: snapping works, nothing is offered", r["off"])
        P.ok(r["dragged"]["snap"].get("gold") == "left" and not r["dragged"]["key"] and r["dragged"]["open"], "after a drag the keyboard is left alone", r["dragged"])
        P.ok(not r["pressed"]["open"], "a press elsewhere closes it", r["pressed"])


FILLED = "function () { return sl.assist && !sl.filling && sl.fills === %d && sl.ask.cells.length === 1; }"


def again(do, fills=0):
    """Red alone on desktop 1, then in the top-left corner with the panel up; with `fills`, Green (the fills-th choice) put below it."""
    return [(100, "WinCtl.d('workspace 1'); sl.dismiss(); ['red', 'green', 'blue', 'gold'].forEach(function (x) { WinCtl.unsnap(a(x)); });"), (300, "WinCtl.focus(a('green'));"),
            (150, "WinCtl.focus(a('red'));"), (300, "WinCtl.key('tl');")] + ([(OFFER, "sl.choose(0);"), (FILLED % fills, do)] if fills else [(OFFER, do)])


def part_focus(P):
    with B.room("focus") as w:
        r, h = shell(P, w, "focus", [("function () { return WinCtl.wins.length === 5; }", "")]
            + again("st('up'); WinCtl.d('workspace 2');", 1) + [(700, "st('desk');")]
            + again("WinCtl.lmb(true);", 2) + [(15, "WinCtl.d('focuswindow address:' + a('red'));"), (20, "WinCtl.lmb(false);"), (600, "st('click');")]
            + again("sl.keyMode = false;", 3) + [(100, "WinCtl.focus(a('gold'));"), (600, "st('other');")]
            + again("sl.offerKey(Qt.Key_Escape);", 4) + [(600, "st('esc');")]
            + again("sl.offerKey(Qt.Key_Escape); WinCtl.d('workspace 2');", 5) + [(600, "st('escdesk');")]
            + again("sl.offerKey(Qt.Key_Escape); WinCtl.lmb(true);", 6) + [(15, "WinCtl.d('focuswindow address:' + a('red'));"), (20, "WinCtl.lmb(false);"), (600, "st('escclick');")],
            ("up", "desk", "click", "other", "esc", "escdesk", "escclick"))
        if not r:
            return
        P.ok(r["up"]["open"] and r["up"]["key"] and r["up"]["snap"] == {"red": "tl", "green": "bl"} and r["up"]["active"] == "red", "one space filled, the next one offered: the keyboard is with the panel", r["up"])
        P.ok(r["desk"]["desk"] == 2 and not r["desk"]["open"], "another desktop: the panel closes and you stay there", r["desk"])
        P.ok(r["click"]["active"] == "red" and not r["click"]["open"], "a click on another window: that window keeps the keyboard", r["click"])
        P.ok(r["other"]["active"] == "gold" and not r["other"]["open"], "another window takes the focus: it keeps it", r["other"])
        P.ok(r["esc"]["active"] == "green" and r["esc"]["desk"] == 1 and not r["esc"]["open"], "Esc: the window chosen last gets the keyboard", r["esc"])
        P.ok(r["escdesk"]["desk"] == 2, "Esc and at once another desktop: you stay there", r["escdesk"])
        P.ok(r["escclick"]["active"] == "red", "Esc and at once a click: the window clicked keeps the keyboard", r["escclick"])


def alt_bench(P):
    """shell.qml's own altOpen, altStep and its wait, beside the real AltTab"""
    src = (QS / "shell.qml").read_text()
    fns = re.findall(r"^    function alt(?:Open|Step)\(.*?^    \}\n", src, re.M | re.S)
    wait = re.findall(r"^    Timer \{\n        id: altCycle\n.*?^    \}\n", src, re.M | re.S)
    if not P.ok(len(wait) == 1 and "interval: 45\n" in wait[0], "shell.qml has the 45 ms wait for the plain next window", wait):
        return None
    P.ok(src.count("altTab.step(") == 1 and "altTab.step(" in "".join(fns), "every way to open the switcher, keys and IPC, goes through the one that closes Snap Assist", src.count("altTab.step("))
    return "    AltTab { id: altTab; Component.onCompleted: root.alt = altTab }\n    readonly property var snapLayouts: sl\n    readonly property var shellRoot: root\n" + "".join(fns + wait) + """
    function sw(step) { say(step, { open: altTab.open, to: altTab.cur ? n[altTab.cur.address] : "", panel: sl.open, active: n[WinCtl.activeAddr] || "", waits: altCycle.running }); }
    function off(step, twice) { WinCtl.d("mark " + step); altStep(1, ''); if (twice) altStep(-1, ''); sw(step); }
"""


def part_alttab(P):
    more = alt_bench(P)
    if not more:
        return
    go = [(200, "altTab.release('alt-bind');"), (700, "")]
    with B.room("alttab") as w:
        r, h = shell(P, w, "alttab", [("function () { return WinCtl.wins.length === 5; }", "")]
            + again("altStep(1, ''); sw('plain');") + go + [(50, "sw('went');")]
            + again("altStep(1, '');", 1) + [(100, "altStep(1, ''); sw('filled');")] + go + [(50, "sw('went2');")]
            + again("") + [(50, "sl.dismiss(); WinCtl.key('tl');"), (120, "altStep(1, '');")] + go + [(50, "sw('early');")]
            + again("sl.dismiss(); sl.showKey();") + [(100, "altStep(1, ''); sw('picker');")] + go + [(50, "sw('went3');")],
            ("plain", "went", "filled", "went2", "early", "picker", "went3"), more)
        if not r:
            return
        P.ok(r["plain"]["open"] and not r["plain"]["panel"] and r["plain"]["to"] == "green", "Alt+Tab with the panel up: the panel closes, the switcher opens", r["plain"])
        P.ok(r["went"]["active"] == "green" and not r["went"]["panel"] and not r["went"]["open"], "letting go of Alt goes to the chosen window", r["went"])
        P.ok(r["filled"]["open"] and not r["filled"]["panel"] and r["filled"]["to"] not in ("", "red") and r["went2"]["active"] == r["filled"]["to"], "the same after a space was filled: the switcher's choice counts, not the panel's", (r["filled"], r["went2"]))
        P.ok(not r["early"]["panel"] and r["early"]["active"] == "green", "Alt+Tab just after a snap: the panel does not come up any more", r["early"])
        P.ok(not r["picker"]["panel"] and r["went3"]["active"] == r["picker"]["to"] != "", "the layouts picker lets go of the keyboard too", (r["picker"], r["went3"]))


def part_altoff(P):
    more = alt_bench(P)
    if not more:
        return
    after = lambda step: [(300, "WinCtl.d('mark end'); sw('%s2');" % step)]
    with B.room("altoff") as w:
        r, h = shell(P, w, "altoff", [("function () { return WinCtl.wins.length === 5; }", "SettingsStore.setValue('alttab_on', false);")]
            + again("off('off');") + after("off")
            + again("off('offfill');", 1) + after("offfill")
            + again("sl.dismiss(); sl.showKey();") + [(100, "off('offpick');")] + after("offpick")
            + again("off('offtwice', true);") + after("offtwice")
            + again("sl.dismiss();") + [(200, "off('bare');")] + after("bare")
            + again("sl.dismiss();") + [(200, "sl.showFor(a('red'), 300, 200);"), (50, "say('hover', { open: sl.open, key: sl.keyMode }); off('offhover');")] + after("offhover"),
            ("hover",) + tuple(x + y for x in ("off", "offfill", "offpick", "offtwice", "bare", "offhover") for y in ("", "2")), more)
        if not r:
            return

        def sent(step):
            i = h.log.index("mark " + step)
            return [x for x in h.log[i:h.log.index("mark end", i)] if x.startswith(("cyclenext", "test-grab"))]
        for step, what in (("off", "Snap Assist"), ("offfill", "Snap Assist, one space filled"), ("offpick", "the layouts picker")):
            P.ok(not r[step]["open"] and not r[step]["panel"] and r[step]["waits"] and sent(step) == ["test-grab 0", "cyclenext"] and r[step + "2"]["active"] not in ("", "red"),
                 "switcher switched off, %s holds the keyboard: it closes, and the next window comes once the keyboard is free" % what, (r[step], sent(step), r[step + "2"]))
        P.ok(r["offtwice"]["waits"] and sorted(sent("offtwice")) == ["cyclenext", "cyclenext prev", "test-grab 0"] and sent("offtwice")[0] == "test-grab 0", "a second press during that wait waits too, none is lost", (r["offtwice"], sent("offtwice")))
        P.ok(not r["bare"]["waits"] and sent("bare") == ["cyclenext"] and r["bare2"]["active"] not in ("", "red"), "switcher switched off, nothing holds the keyboard: the next window at once", (r["bare"], sent("bare"), r["bare2"]))
        P.ok(r["hover"]["open"] and not r["hover"]["key"] and not r["offhover"]["waits"] and not r["offhover"]["panel"] and sent("offhover") == ["cyclenext"], "the picker under the pointer never held it: at once too", (r["hover"], r["offhover"], sent("offhover")))


def part_group(P):
    with B.room("group") as w:
        r, h = shell(P, w, "group", [
            ("function () { return WinCtl.wins.length === 5; }", "put('red', 'left');"), (300, "put('green', 'right');"),
            (400, "st('pair'); WinCtl.focus(a('gold'));"), (300, "WinCtl.focus(a('red'));"), (300, "st('member'); WinCtl.minimise(a('green'));"),
            (400, "st('one'); WinCtl.focus(a('gold'));"), (200, "WinCtl.focus(a('red'));"), (300, "st('stays'); WinCtl.minimise(a('red'));"),
            (400, "st('both'); WinCtl.focus(a('green'));"), (900, "st('back'); put('blue', 'left');"), (400, "st('over'); put('gold', 'right');"),
            (400, "st('step'); WinCtl.focus(a('red'));"), (900, "st('older'); WinCtl.moveGroup(WinCtl.groupOf(a('red')).id, 2);"),
            (900, "st('moved'); WinCtl.restoreGroup(WinCtl.groupOf(a('blue')).id);"), (900, "st('restored'); WinCtl.toDesktop(a('blue'), 2);"),
            (900, "WinCtl.sync();"), (200, "st('left'); WinCtl.place(a('green'), 300, 300, 500, 400);"), (900, "WinCtl.sync();"), (200, "st('free');"), (100, "put('red', 'left');"),
            (300, "put('green', 'right');"), (400, "WinCtl.close(a('red'));"), (400, "st('closed');")],
            ("pair", "member", "one", "stays", "both", "back", "over", "step", "older", "moved", "restored", "left", "free", "closed"))
        if not r:
            return
        P.ok(r["pair"]["groups"] == ["green+red"] and r["pair"]["at"] == [800, 42, 800, 858], "side by side: a group, above the taskbar and under its own title bar", r["pair"])
        P.ok(r["member"]["top"][-2:] == ["green", "red"] and r["member"]["active"] == "red", "going to one brings the other up behind it, over the window that was in front", r["member"])
        P.ok(r["one"]["mini"] == ["Green"] and r["one"]["active"] != "green" and r["one"]["groups"] == ["green+red"], "minimised: still in the group, and the keyboard does not stay with it", r["one"])
        P.ok(r["stays"]["mini"] == ["Green"], "going to its neighbour does not bring it back", r["stays"])
        P.ok(sorted(r["both"]["mini"]) == ["Green", "Red"] and r["back"]["mini"] == [] and r["back"]["at"] == [800, 42, 800, 858] and r["back"]["active"] == "green", "the whole group minimised: going to one brings all of it back in place", (r["both"], r["back"]))
        P.ok(sorted(r["over"]["groups"]) == ["blue+green", "green+red"], "a window over one of them: a new group, the first one kept", r["over"])
        P.ok(sorted(r["step"]["groups"]) == ["blue+gold", "green+red"], "the other side replaced too: the step between is gone, both pairs are there", r["step"])
        P.ok(r["older"]["top"][-2:] == ["green", "red"], "the first pair comes back as a pair", r["older"])
        P.ok({"red2", "green2", "blue1", "gold1"} <= set(r["moved"]["ws"]) and sorted(r["moved"]["groups"]) == ["blue+gold", "green+red"], "a group moves to another desktop whole, and stays one", r["moved"])
        P.ok(set(r["restored"]["top"][-2:]) == {"blue", "gold"} and r["restored"]["active"] in ("blue", "gold"), "restored: both in front", r["restored"])
        P.ok(r["left"]["groups"] == ["green+red"], "one taken to another desktop leaves its group", r["left"])
        P.ok(r["free"]["groups"] == [] and "green" not in r["free"]["snap"], "one moved by hand leaves its group", r["free"])
        P.ok(r["closed"]["groups"] == [], "a closed window leaves no group behind", r["closed"])


def part_task(P):
    with B.room("task") as w:
        r, h = shell(P, w, "task", [
            ("function () { return WinCtl.wins.length === 5; }", "put('red', 'left');"), (300, "put('green', 'right');"),
            (400, "tv.ingestClients(JSON.parse(WinCtl._clientsText)); tv.desks = [{ id: 1 }, { id: 2 }]; var c = tv.cols[0], g = c.windows[0]; "
                  "say('cards', { n: c.windows.length, count: c.count, title: g.title, group: g.group > 0, parts: g.members.length, rows: tv.cardMenu(g).length });"
                  " tv.closeClient(g); tv.moveClient(g, 2);"),
            (100, "say('there', { a: tv.cols[0].count, b: tv.cols[1].count, card: tv.cols[1].windows[0].group > 0 }); tv.focusClient(tv.cols[1].windows[0]);"),
            (900, "st('opened'); tv.cardMenu(tv.cols[1].windows[0])[1].action(); say('ungrouped', { g: WinCtl.groups.length, card: tv.cols[1].windows[0].group > 0 });")],
            ("cards", "there", "opened", "ungrouped"), "    TaskView { id: tv }\n")
        if not r:
            return
        c = r["cards"]
        P.ok(c["n"] == 6 and c["count"] == 5 and c["group"] and c["parts"] == 2 and " + " in c["title"], "Task View: the group is one card, first, and is not counted as a window", c)
        P.ok(r["there"] == {"step": "there", "a": 3, "b": 2, "card": True} and not any(d.startswith("closewindow") for d in h.log), "taken to desktop 2: both windows go; Delete on a group closes nothing", r["there"])
        P.ok(r["opened"]["active"] in ("red", "green") and {"red2", "green2"} <= set(r["opened"]["ws"]), "opening the card goes to the group", r["opened"])
        P.ok(r["ungrouped"] == {"step": "ungrouped", "g": 0, "card": False}, "Ungroup takes the card away", r["ungrouped"])


def binds():
    """Every bind line of the file: (flags, mods, key, dispatcher, argument)."""
    out = []
    for ln in CONF.read_text().splitlines():
        m = re.match(r"^bind([a-z]*) = (.*)$", ln)
        if m:
            f = [x.strip() for x in m.group(2).split(",", 4 if "d" in m.group(1) else 3)]
            if "d" in m.group(1):
                f.pop(2)
            f += [""] * (4 - len(f))
            out.append((m.group(1).replace("d", ""), f[0], f[1], f[2], re.sub(r"\s+#.*$", "", f[3])))
    return out


QUIET = {"lmb", "rmb", "winpoke", "alttab-release"}      # nothing to do without the shell


def part_keys(P):
    rows, qml = binds(), (QS / "shell.qml").read_text()
    table = qml[qml.index("readonly property var keyActions"):qml.index("function altStep")]
    known = set(re.findall(r'^        "([a-z-]+)":', table, re.M))
    asked = {r[4][6:] for r in rows if r[3] == "global"}
    P.ok(known == asked and len(known) == 26, "the key file and the shell name the same shortcuts", known ^ asked)
    lost, bare = [], [r for r in rows if r[3] == "exec" and re.search(r"nyxus-(alttab|snap-window|minimize)|ipc call (nyxus|winsnap|winbar) (?!barHold)", r[4]) and not r[4].startswith("$nyxKeysUp || ")]
    for i, r in enumerate(rows):
        if r[3] == "global" and r[4][6:] not in QUIET:
            n = rows[i + 1]
            if n[1:3] != r[1:3] or n[3] != "exec" or not n[4].startswith("$nyxKeysUp || "):
                lost.append(r)
    P.ok(not lost and not bare, "each key: the shell first, its old command only behind the test", (lost, bare))
    main = (ROOT / "hypr/hyprland.conf").read_text()
    taken = re.findall(r"^unbind = (.*?), *(\S+)$", CONF.read_text(), re.M)
    same = [t for t in taken if not any(re.match(r"^bind = %s, *%s, *exec, *%s\b" % (re.escape(t[0]), t[1], re.escape(r[4].split("|| ")[1])), ln)
                                        for ln in main.splitlines() for r in rows if r[1:3] == t and r[3] == "exec")]
    P.ok(len(taken) == 8 and not same, "the keys taken over from hyprland.conf keep the command they had there", same)
    test = re.search(r"^\$nyxKeysUp = (.*)$", CONF.read_text(), re.M).group(1)
    with B.room("keys") as w:
        f = B.put(w / "r/hypr/sig/nyxus-keys", "")
        def runs(text):
            f.unlink(missing_ok=True)
            if text is not None:
                f.write_text(text)
            r = subprocess.run([B.real("sh"), "-c", test + " || echo RAN"], env=B.env(w, HYPRLAND_INSTANCE_SIGNATURE="sig"), capture_output=True, text=True, timeout=10)
            return r.stdout.strip() == "RAN", r.stderr
        dead = subprocess.Popen([B.real("true")])
        dead.wait()
        got = [runs(None), runs("%d\n" % os.getpid()), runs("%d\n" % dead.pid), runs("\n"), runs("garbage\n")]
        P.ok([g[0] for g in got] == [True, False, True, True, True] and not any(g[1] for g in got), "the test: no file, a dead shell or nonsense runs the command; a living shell does not", got)
        exe = next((x for x in (B.real("Hyprland"), os.path.expanduser("~/.local/opt/hyprland-0.56.2/bin/Hyprland")) if x and os.path.exists(x) and
                    re.search(r"Hyprland 0\.5[0-6]\.", subprocess.run([x, "--version"], capture_output=True, text=True, env=lib(x)).stdout)), None)
        if not exe:
            return P.skip("no Hyprland here that reads .conf files: the file was not parsed by a compositor")
        c = B.put(w / "t.conf", "$mod = SUPER\n" + "".join("bind = %s, %s, exec, true\n" % t for t in taken) + "source = %s\n" % CONF)
        r = subprocess.run([exe, "--verify-config", "-c", str(c)], capture_output=True, text=True, timeout=30, env=dict(lib(exe), **B.env(w)))
        P.ok("config ok" in r.stdout and r.returncode == 0, "Hyprland reads the file without an error", (r.stdout + r.stderr)[-700:])


def lib(exe):
    d = pathlib.Path(exe).parent.parent / "lib"
    return dict(os.environ, **({"LD_LIBRARY_PATH": str(d)} if "opt" in str(d) else {}))


def part_help(P):
    bits = {"$mod": 64, "SHIFT": 1, "CTRL": 4, "ALT": 8}
    live = [{"modmask": sum(bits[m] for m in r[1].split()), "key": r[2], "dispatcher": r[3], "arg": r[4], "submap": ""} for r in binds()]
    with B.room("help") as w:
        (w / "b.json").write_text(json.dumps(live))
        B.link(w, "cat")
        B.stub(w, "hyprctl", "cat %s" % (w / "b.json"))
        r = subprocess.run([sys.executable, "-B", str(QS / "help-io.py"), "binds"], env=B.env(w), capture_output=True, text=True, timeout=30)
        said = {}
        for b in B.last_json(r.stdout).get("binds", []):
            said.setdefault(b["keys"], []).append(b["does"])
        want = {"Alt+Tab": "Switch windows", "Super+←": "Snap the window to the left half", "Super+M": "Minimize the window", "Super+Space": "Open Start", "Super+A": "Quick settings", "Super+X": "Power menu",
                "Super+Tab": "Task view — every open window"}
        P.ok(all(said.get(k) == [v] for k, v in want.items()), "Help lists each key in words, once", {k: said.get(k) for k in want})


def part_shape(P):
    lint = "/usr/lib/qt6/bin/qmllint"
    if not os.path.exists(lint):
        return P.skip("qmllint is not installed")
    for f in ("WinCtl.qml", "SnapLayouts.qml", "SnapPreview.qml", "TaskView.qml", "shell.qml"):
        r = subprocess.run([lint, "-I", str(QS), str(QS / f)], capture_output=True, text=True, timeout=60)
        P.ok(r.returncode == 0, "qmllint: " + f, r.stderr[-600:])


def offscreen(text):
    """A layer surface as an ordinary window: its layer-shell lines need a compositor. Nothing else is changed."""
    text = re.sub(r"^ {4,8}(?:WlrLayershell\.|exclusiveZone|exclusionMode|anchors \{ left: true|mask: ).*\n", "", text, flags=re.M)
    text = re.sub(r"^    HyprlandFocusGrab \{.*?^    \}\n", "", text, flags=re.M | re.S)
    return re.sub(r"^( *)PanelWindow \{", r"\1FloatingWindow {", text, flags=re.M)


PARTS = {"keys": (part_keys, "the key file", 0), "help": (part_help, "Help", 0), "shape": (part_shape, "qmllint", 0),
         "snap": (part_snap, "Snap Assist", 1), "focus": (part_focus, "Snap Assist and the keyboard", 1), "alttab": (part_alttab, "Snap Assist and Alt+Tab", 1),
         "altoff": (part_altoff, "Alt+Tab with the switcher switched off", 1),
         "group": (part_group, "Snap Groups", 1), "task": (part_task, "Task View", 1)}


def main():
    only = [x for x in os.environ.get("NYX_ONLY", "").split(",") if x] or list(PARTS)
    work = pathlib.Path(tempfile.mkdtemp(prefix="t120-"))
    try:
        B.TREE["qs"] = B.real("qs")
        if B.TREE["qs"] and any(PARTS[n][2] for n in only):
            B.TREE["dir"] = work / "quickshell"
            shutil.copytree(QS, B.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
            for f in ("SnapLayouts.qml", "TaskView.qml", "AltTab.qml"):
                (B.TREE["dir"] / f).write_text(offscreen((QS / f).read_text()))

        def one(n):
            fn, title, needs = PARTS[n]
            P = B.Part(n, title)
            try:
                if needs and not B.TREE["qs"]:
                    P.skip("Quickshell is not installed")
                else:
                    fn(P)
            except Exception:
                P.ok(False, "ran to its end", traceback.format_exc())
            return P
        with concurrent.futures.ThreadPoolExecutor(6) as pool:
            parts = list(pool.map(one, only))
    finally:
        shutil.rmtree(work, ignore_errors=True)
    for P in parts:
        print("== %s: %s" % (P.name, P.title))
        print("\n".join(P.rows))
    bad, total = sum(P.bad for P in parts), sum(1 for P in parts for r in P.rows if not r.startswith("  skip"))
    print("test_snap_alttab_v2: %s (%d checks%s)" % ("FAIL" if bad else "PASS", total, ", %d failed" % bad if bad else ""))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
