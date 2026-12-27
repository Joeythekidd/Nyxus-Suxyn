#!/usr/bin/env python3
"""T-0143, off screen, with the shell's own QML in a throwaway home (no display, no bus, no Bluetooth, no live compositor):

  pair    the real pairing sheet gets requests from devices whose names look like HTML, in every kind and every end state.
          Every character of the name is drawn as it is, in the device line and nowhere else.
  parts   the same for the shared settings row and choice, the app row and tile, the print sheet and the Clock's city list

Run: python3 -I -B tests/test_t0143_live.py     [pair|parts]     (exit 0 = PASS; under a minute)
"""
import importlib.util, pathlib, re, shutil, sys, tempfile, traceback

HERE = pathlib.Path(__file__).resolve().parent
QS = HERE.parent / "quickshell"
_spec = importlib.util.spec_from_file_location("t90_bench", HERE / "test_audit_pack_data_safety.py")
B = importlib.util.module_from_spec(_spec)      # the bench: a sealed PATH, a home, one run of the real tree
_spec.loader.exec_module(B)

COMMON = r"""
    function bad(w) { return "<b>" + w + "</b><img src='file:///none/" + w + ".png'>"; }
    Text { id: plain; visible: false; textFormat: Text.PlainText }
    // every Text that holds one of our words: is it as wide as the same characters drawn as they are?
    function read(step, top, more) {
        var out = {}, seen = [];
        (function walk(o, d) {
            if (!o || d > 80 || seen.indexOf(o) >= 0) return;
            seen.push(o);
            var s = o.textFormat !== undefined && o.implicitWidth !== undefined ? String(o.text) : "";
            // where our own markup is meant, the words were escaped: what is to be seen is the text without our tag
            if (o.textFormat === Text.StyledText) s = s.replace(/<\/?font[^>]*>/g, "").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&").replace(/ +/g, " ");      // styled text draws a run of blanks as one
            var m = /<b>([A-Z]+)</.exec(s);
            if (m) { plain.font = o.font; plain.wrapMode = Text.NoWrap; plain.text = s;
                // a wrapped text reports the width of its one long line too
                (out[m[1]] = out[m[1]] || []).push(Math.round(o.implicitWidth) >= Math.round(plain.implicitWidth) - 2); }
            var k = []; [o.data, o.children].forEach(function (l) { for (var i = 0; l && i < l.length; i++) k.push(l[i]); });
            if (o.contentItem && o.contentItem !== o) k.push(o.contentItem);
            if (o.item) k.push(o.item);
            k.forEach(function (c) { walk(c, d + 1); });
        })(top, 0);
        root.say(step, Object.assign({ got: out }, more || {}));
    }
"""

def offscreen(text):
    """The sheet's layer surface as an ordinary window: its layer-shell lines need a compositor. Nothing else is changed."""
    text = re.sub(r"^    (?:WlrLayershell\.|exclusionMode|anchors \{ top: true|mask: ).*\n", "", text, flags=re.M)
    return re.sub(r"^PanelWindow \{", "FloatingWindow {", text, flags=re.M)


KINDS = ("confirm", "pin", "passkey", "authorize", "service", "display_passkey", "display_pin")
ENDS = ("paired", "rejected", "timeout", "cancelled")

PAIR = COMMON + r"""
    BtPair { id: bp }
    function ask(kind, result) {
        bp.reqs = [];
        bp.onLine(JSON.stringify({ ev: "request", id: 1, kind: kind, device: "/d", name: root.bad("NAME"), address: root.bad("ADDR"),
            icon: "", code: "123456", service: "", service_name: root.bad("SERVICE"), timeout: 60 }));
        if (result) { bp.reqs[0].result = result; bp.touch(); }
    }
    property var plan: [
%s
        [100, function () { bp.reqs = [];
            bp.onLine(JSON.stringify({ ev: "request", id: 2, kind: "service", device: "/d", name: "%%2 $& $1", address: "A", icon: "", code: "", service: "", service_name: "audio", timeout: 60 }));
            root.say("holes", { title: bp.titleText }); }],
        [100, function () { Qt.quit(); }]
    ]
"""

PARTS = COMMON + r"""
    FloatingWindow { visible: true; implicitWidth: 1200; implicitHeight: 900
        Column { id: col; width: 1200
            SetRow { width: 1200; title: "t"; valueText: root.bad("VALUE") }
            SetRow { width: 1200; title: "t"; valueText: root.bad("SLOT"); valueReserve: "100 %" }
            SetChoice { options: [1, 2, 3, 4, 5, 6].map(function (i) { return { value: i, label: root.bad("CHOICE") + i }; }); value: 3 }
            AppRow { width: 1200; title: "t"; value: root.bad("APPROW") }
            AppStat { width: 300; label: "l"; value: root.bad("STAT"); unit: root.bad("UNIT") }
        }
        PrintSheet { id: prn; anchors.fill: parent; heading: root.bad("HEADING"); previewErr: root.bad("PREVIEW"); sendErr: root.bad("SEND") }
    }
    ClockApp { id: clock }
    property var plan: [
        [500, function () { Bus.clockAppOpen = true; }],
        [2500, function () { clock.page = "world"; clock.allZones = [{ zone: "Qq/Qq", city: "Qq" + root.bad("CITY"), region: root.bad("REGION"), utc: 0 }]; clock.zoneDraft = "Qq"; }],
        [800, function () { root.read("parts", col); root.read("print", prn); root.read("clock", clock, { n: clock.suggestions.length }); }],
        [200, function () { Qt.quit(); }]
    ]
"""


def verdicts(P, rows, step, words):
    got = rows[step]["got"]
    for k in words:
        v = got.get(k)
        P.ok(v and all(v), "%s: %s: every character is drawn as it is" % (step, k), got)


def part_pair(P):
    steps = [(k, "") for k in KINDS] + [("confirm", e) for e in ENDS] + [("authorize", "rejected")]
    name = lambda k, e: k + ("_" + e if e else "")
    plan = "\n".join('        [150, function () { root.ask("%s", "%s"); }], [150, function () { root.read("%s", bp, { title: bp.titleText, body: bp.bodyText }); }],'
                     % (k, e, name(k, e)) for k, e in steps)
    with B.room("pair") as w:
        rows, log = B.qml(w, "pair", PAIR % plan, 60)
        if not B.got_all(P, rows, [name(*s) for s in steps] + ["holes"], log, "pair"):
            return
        for s in steps:
            r = rows[name(*s)]
            P.ok(len(r["got"].get("NAME", [])) == 1 and "NAME" not in r["title"] + r["body"], "%s: the name stands in the device line and in none of our sentences" % name(*s), r)
            verdicts(P, rows, name(*s), ("NAME", "ADDR"))
        P.ok(rows["holes"]["title"] == "This device wants to use audio", "a name that holds a placeholder fills nothing in", rows["holes"])
        P.ok(not re.search(r"BtPair\.qml.*(Error|undefined)", log), "no script errors", log[-800:])


def part_parts(P):
    with B.room("parts") as w:
        rows, log = B.qml(w, "parts", PARTS, 60)
        if not B.got_all(P, rows, ("parts", "print", "clock"), log, "parts"):
            return
        verdicts(P, rows, "parts", ("VALUE", "SLOT", "CHOICE", "APPROW", "STAT", "UNIT"))
        verdicts(P, rows, "print", ("HEADING", "PREVIEW", "SEND"))
        P.ok(rows["clock"]["n"] == 1, "the city is suggested", rows["clock"])
        verdicts(P, rows, "clock", ("CITY",))


ALL = {"pair": part_pair, "parts": part_parts}


def main():
    work, bad = pathlib.Path(tempfile.mkdtemp(prefix="t143-")), 0
    try:
        B.TREE["qs"] = B.real("qs")
        if not B.TREE["qs"]:
            print("test_t0143_live: SKIP, Quickshell is not installed")
            return 77
        B.TREE["dir"] = work / "tree"
        shutil.copytree(QS, B.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
        sheet = B.TREE["dir"] / "BtPair.qml"
        sheet.write_text(offscreen(sheet.read_text(encoding="utf-8")), encoding="utf-8")
        for name, fn in ALL.items():
            if sys.argv[1:] and name not in sys.argv[1:]:
                continue
            P = B.Part(name, name)
            try:
                fn(P)
            except Exception:
                P.ok(False, "ran to its end", traceback.format_exc())
            print("== " + name + "\n" + "\n".join(P.rows), flush=True)
            bad += P.bad
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("test_t0143_live: " + ("FAIL (%d)" % bad if bad else "PASS"))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
