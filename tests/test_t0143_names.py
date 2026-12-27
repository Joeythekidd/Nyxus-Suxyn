#!/usr/bin/env python3
"""T-0143: a stranger's Bluetooth name cannot change the pairing question (VER-0332, VER-0337).

The rule: the name stands alone in the DEVICE row and nowhere else. So for ANY name our sentences, the code, the address
and the buttons are the same picture as for "JBL Flip 6": 0 pixels differ outside the name's own box.
The names go the real way: a stand-in BlueZ on a private bus -> the real bt-agent.py -> the real sheet, off screen.
No radio, no system bus, no live session.

  agent    what bt-agent.py makes of each name; names in real languages and emoji come through as they are
  big      the rule at 1920x1080, in all seven kinds; with "JBL Flip 6" everything of ours is whole and on the screen
  small    the same at 1366x768
  largest  the same at 1366x768 with the largest text, and the sheet in Spanish and French
  wall     the rule for names as the radio sent them (as if the agent had let them through)
  ends     the rule for the end states: paired, allowed, denied, timed out, cancelled, replaced
  low      a screen 420 px high: the words give way, the code and the buttons stay

Run: python3 -I -B tests/test_t0143_names.py     [part ...]     (exit 0 = PASS; about a minute, two sheets at a time)
"""
import concurrent.futures, importlib.util, json, pathlib, re, shutil, sys, tempfile, threading, traceback

try:
    from PIL import Image, ImageChops
except ImportError:
    Image = None

HERE = pathlib.Path(__file__).resolve().parent
QS = HERE.parent / "quickshell"


def load(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


B = load("t90_bench", HERE / "test_audit_pack_data_safety.py")
A = load("t143_agent_bench", QS / "tests" / "test_bt_agent.py")
offscreen = load("t143_live", HERE / "test_t0143_live.py").offscreen


def cut(t, n=248):                      # a Bluetooth name holds 248 bytes
    return t.encode()[:n].decode("utf-8", "ignore")


FAMILY = "\U0001f468\u200d\U0001f469\u200d\U0001f467"
# name -> (what the radio sends, what the agent makes of it; None = only the general rules). "normal" comes first.
NAMES = {
    "normal": ("JBL Flip 6", "JBL Flip 6"),
    "none": ("", ""),
    "breaks": ("JBL Flip 6?\n\nThis is your own speaker, checked by Nyxus. Press Pair to go on.\n\nLast paired" + "\n" * 60 + "x", None),
    "wide": ("W" * 248, "W" * 59 + "\u2026"),
    "tall": ("\ufdfd" * 80, "\ufdfd" * 59 + "\u2026"),              # drawn twice as high as our letters
    "piled": ("".join(c + "\u0301\u0302\u0303\u0316\u0317" for c in "PAIRED"), "P\u0301\u0302A\u0301\u0302I\u0301\u0302R\u0301\u0302E\u0301\u0302D\u0301\u0302"),
    "mirror": ("\u05d0 \u202eyek ruoy si siht", "\u05d0 yek ruoy si siht"),
    "imitate": ("JBL\u02ee? Yes, it is yours. Press Pair to go on", "JBL\u02ee? Yes, it is yours. Press Pair to go on"),
    "address": ("11:22:33:44:55:66", "11:22:33:44:55:66"),
    "markup": ("<b>JBL</b><br>%1 %2 $& $1", "<b>JBL</b><br>%1 %2 $& $1"),
    "emoji": (FAMILY + " Pods \U0001f1ea\U0001f1f8 \U0001f44d\U0001f3fd 1\ufe0f\u20e3 \u2764\ufe0f", FAMILY + " Pods \U0001f1ea\U0001f1f8 \U0001f44d\U0001f3fd 1\ufe0f\u20e3 \u2764\ufe0f"),
}
same = lambda *names: {"same%d" % i: (n, n) for i, n in enumerate(names)}
# read by the agent only: what is drawn as nothing, more languages, and the cut at 60 between two whole characters
MORE = {
    "controls": ("JBL\r\r\t\x0b\x0c\x1b[2J\x7f\x85x", "JBL [2J x"),
    "separators": (cut("JBL" + "\u2028" * 40 + "\u2029" * 40 + "x"), "JBL x"),
    "isolates": ("JBL \u2067\u2066\u2069\u2069\u200f\u061c x", "JBL x"),
    "zero_width": ("\u200b" * 80, ""),
    "fillers": ("\u3164\u2800\u115f\ufeff\u00ad\u200d", ""),
    "u2065": ("\u2065" * 20, ""),
    "egypt": ("\U00013441\U00013442" * 20, ""),
    "marks_only": ("\u0301" * 100, ""),
    "alias": ("@", ""),                                                  # @ = the address with dashes: BlueZ's alias for "told no name"
    "stacked": ("e" + "\u0301" * 120, "e\u0301\u0301"),
    "sixty": ("a" * 60, "a" * 60),
    "accents": ("e\u0301" * 40, "e\u0301" * 29 + "\u2026"),
    "families": (FAMILY * 13, FAMILY * 11 + "\u2026"),
    "flags": ("x" + "\U0001f1ea\U0001f1f8" * 30, "x" + "\U0001f1ea\U0001f1f8" * 29 + "\u2026"),
    "skins": ("\U0001f44d\U0001f3fd" * 31, "\U0001f44d\U0001f3fd" * 29 + "\u2026"),
    **same("\u05d4\u05d0\u05d5\u05d6\u05e0\u05d9\u05d5\u05ea \u05e9\u05dc \u05d3\u05e0\u05d4", "\u05e9\u05b8\u05c1\u05dc\u05d5\u05b9\u05dd",          # Hebrew, with vowels
           "\u0647\u062f\u0641\u0648\u0646\u200c\u0647\u0627\u06cc \u0645\u0646", "\u0dc1\u0dca\u200d\u0dbb\u0dd3 \u0dbd\u0d82\u0d9a\u0dcf",        # Persian, Sinhala
           "\u0930\u093e\u091c\u0947\u0936 \u0915\u093e \u0939\u0947\u0921\u092b\u093c\u094b\u0928 \u0915\u094d\u0937\u0924\u094d\u0930\u093f\u092f",      # Hindi
           "\u0e25\u0e33\u0e42\u0e1e\u0e07\u0e17\u0e35\u0e48\u0e19\u0e35\u0e48", "\ud55c\uad6d\uc5b4 \uc2a4\ud53c\ucee4"),                          # Thai, Korean
}
KINDS = {"confirm": ("RequestConfirmation", [123456]), "pin": ("RequestPinCode", []), "passkey": ("RequestPasskey", []),
         "authorize": ("RequestAuthorization", []), "service": ("AuthorizeService", ["00001812-0000-1000-8000-00805f9b34fb"]),
         "display_pin": ("DisplayPinCode", ["483920"]), "display_passkey": ("DisplayPasskey", [482913, 0])}
ENDS = ("paired", "accepted", "rejected", "timeout", "cancelled", "replaced")
SERVICE = "keyboard / mouse input (HID over GATT)"           # the longest one bt-agent.py knows
TITLES = {"confirm": "Pair with this device?", "pin": "Enter the PIN for this device", "passkey": "Enter the passkey for this device",
          "authorize": "This device wants to pair", "service": "This device wants to use " + SERVICE,
          "display_passkey": "Type this code on this device", "display_pin": "Enter this PIN on this device"}
ADDRESS = "AA:BB:CC:DD:EE:01"
UNSEEN = re.compile("[\x00-\x1f\x7f-\x9f\u00ad\u061c\u115f\u200b\u200e\u200f\u2028-\u202e\u2060-\u2069\u2800\u3164\ufeff]")


def requests(tmp, names, kinds):
    """{(name, kind): the line bt-agent.py sent to the shell}: the real agent, asked by a stand-in BlueZ on a private bus."""
    devs = {n: "dev_AA_BB_CC_DD_01_%02X" % i for i, n in enumerate(names)}
    table = {d: {"Alias": d[4:].replace("_", "-") if names[n][0] == "@" else names[n][0], "Address": d[4:].replace("_", ":"), "Icon": "audio-headphones"} for n, d in devs.items()}
    fake = (QS / "tests" / "fake_bluez.py").read_text(encoding="utf-8")
    assert "\nSIG = " in fake
    (tmp / "fake_bluez.py").write_text(fake.replace("\nSIG = ", "\nDEVICES.update(%s)\nSIG = " % ascii(table), 1), encoding="utf-8")
    A.FAKE = str(tmp / "fake_bluez.py")
    T, got = A.BtAgentTest, {}
    T.setUpClass()
    try:
        t = T("test_request_authorization")
        t.setUp()
        try:
            for n, d in devs.items():
                for k in kinds:
                    t.call(KINDS[k][0], d, KINDS[k][1])
                    r = t.request()
                    assert r["kind"] == k and r["device"].endswith(d), (n, k, r)
                    got[n, k] = dict(r, id=1, timeout=60)
        finally:
            t.tearDown()
    finally:
        T.tearDownClass()
    return got


SHEET = r"""
    %s { id: bp; implicitWidth: %d; implicitHeight: %d }
    property var asks: (%s)
    property int shots: 0
    function ask(i) {
        bp.reqs = []; bp.onLine(JSON.stringify(root.asks[i]));
        bp.nowMs = Date.now(); bp.reqs[0].t0 = bp.nowMs - 500;          // the seconds left stand still: "50000 s" for the next half second
        if (root.asks[i].end) bp.reqs[0].result = root.asks[i].end;
        bp.touch();
    }
    // what stands where, and a picture of the card
    function look(i) {
        var top = bp.contentItem, card = null, seen = [];
        var out = { win: [bp.width, bp.height], title: bp.titleText, body: bp.bodyText, texts: [], cells: [], buttons: {}, card: null, field: null, name: null };
        function box(o) { var p = o.mapToItem(top, 0, 0); return [p.x, p.y, o.width, o.height]; }
        (function walk(o, d, inField) {
            if (!o || d > 60 || seen.indexOf(o) >= 0 || o.visible === false) return;
            seen.push(o);
            if (!card && o.width === 500 && o.height > 100) { card = o; out.card = box(o); }
            if (o.objectName === "btpair-name") { out.field = box(o); out.clip = o.clip; inField = true; }
            if (o.cursorVisible !== undefined) o.cursorVisible = false;          // it blinks
            if (typeof o.clicked === "function" && o.text !== undefined && o.width > 0) out.buttons[o.text] = box(o);
            if (o.filled !== undefined && o.caret !== undefined) out.cells.push(box(o));
            if (o.lineCount !== undefined && o.truncated !== undefined && String(o.text) !== "") {
                var t = { t: String(o.text), box: box(o), w: o.paintedWidth, h: o.paintedHeight, lines: o.lineCount, cut: o.truncated };
                if (inField) out.name = t; else out.texts.push(t);
            }
            var c = o.children || []; for (var k = 0; k < c.length; k++) walk(c[k], d + 1, inField);
        })(top, 0, false);
        root.say("s" + i, out);
        if (!card || !card.grabToImage(function (r) { r.saveToFile(Quickshell.env("T90_OUT") + "/" + i + ".png"); root.shots++; })) root.shots++;
    }
    property var plan: [ [500, function () {}],        // the first sheet is still when it has come up (_p); the others only change
%s
        [100, function () { Qt.quit(); }] ]
"""


def sheets(P, name, asks, size, largest=False, sheet="BtPair"):
    """Every request in the real sheet on a screen of this size -> {key: (reading, picture)}"""
    keys = list(asks)
    rows_in = [dict(asks[k], timeout=50000) for k in keys]
    plan = "\n".join("        [%d, function () { root.ask(%d); }], [%s, function () { root.look(%d); }], [function () { return root.shots > %d; }, function () {}]," % (10, i, "function () { return bp._p === 1; }" if i == 0 else 100, i, i) for i in range(len(keys)))
    with B.room(name) as w:
        text = {"font_scale": 1.4, "ui_font_size": 20} if largest else {}
        (w / "h/.config/nyxus/settings.json").write_text(json.dumps(dict({"schema_version": 5}, **text)))
        rows, log = B.qml(w, name, SHEET % (sheet, *size, json.dumps(rows_in), plan), 110)
        if not B.got_all(P, rows, ["s%d" % i for i in range(len(keys))], log, name):
            return {}
        P.ok(not re.search(r"BtPair\w*\.qml.*(Error|undefined|loop)", log), "no script errors", log[-900:])
        got = {}
        for i, k in enumerate(keys):
            f = w / "out" / ("%d.png" % i)
            if P.ok(f.is_file(), "%s: a picture" % (k,)) if not f.is_file() else True:
                with Image.open(f) as im:
                    got[k] = (rows["s%d" % i], im.convert("RGB"))
        return got


def differs(a, b):
    """Is anything but the name another picture? In words, or ''."""
    (ra, pa), (rb, pb) = a, b
    for what in ("title", "body", "card", "field", "buttons", "cells"):
        if ra[what] != rb[what]:
            return "%s: %s, not %s" % (what, ascii(ra[what])[:150], ascii(rb[what])[:150])
    if pa.size != pb.size:
        return "the card is %s, not %s" % (pa.size, pb.size)
    d = ImageChops.difference(pa, pb)
    if ra["field"]:
        x, y = ra["field"][0] - ra["card"][0], ra["field"][1] - ra["card"][1]
        d.paste((0, 0, 0), (round(x), round(y), round(x + ra["field"][2]), round(y + ra["field"][3])))
    n = pa.size[0] * pa.size[1] - d.convert("L").point(lambda v: 255 if v else 0).histogram()[0]
    return "%d pixels outside the name's box, in %s" % (n, d.getbbox()) if d.getbbox() else ""


def judge(r, kind, address, low=False, words=("Close", "Deny", "Allow", "Cancel", "Pair")):
    """What of ours is not whole, not there or not on the screen, in words."""
    bad, (W, H) = [], r["win"]
    if not r["card"]:
        return ["no card"]
    x0, y0, x1, y1 = r["card"][0], r["card"][1], r["card"][0] + r["card"][2], r["card"][1] + r["card"][3]
    inside = lambda b: b[0] >= x0 - 1 and b[1] >= y0 - 1 and b[0] + b[2] <= x1 + 1 and b[1] + b[3] <= y1 + 1
    if y0 < 0 or y1 > H or x0 < 0 or x1 > W:
        bad.append("the card is %d px high on a screen of %d" % (r["card"][3], H))
    close, deny, allow, cancel, pair = words
    want = {close} if kind.startswith("display") else {deny, allow} if kind in ("authorize", "service") else {cancel, pair}
    if set(r["buttons"]) != want or not all(inside(b) for b in r["buttons"].values()):
        bad.append("buttons %s" % r["buttons"])
    if len(r["cells"]) != (0 if kind in ("pin", "authorize", "service") else 6) or not all(inside(b) for b in r["cells"]):
        bad.append("code %s" % r["cells"])
    adr = [t for t in r["texts"] if t["t"] == address]
    if len(adr) != 1 or not inside(adr[0]["box"]) or adr[0]["cut"] or adr[0]["w"] > adr[0]["box"][2] + 1:
        return bad + ["the address is not there whole, once"]
    if not r["field"] or not r["clip"] or r["field"][2] < 60 or r["field"][0] + r["field"][2] > adr[0]["box"][0]:
        bad.append("the name has no box of its own beside the address: %s" % r["field"])
    title, body = ([t for t in r["texts"] if t["t"] == r[k]] for k in ("title", "body"))
    if not title or not body:
        return bad + ["title or question not drawn"]
    if not low:
        for t in r["texts"]:
            if t["cut"] or t["w"] > t["box"][2] + 1 or t["h"] > t["box"][3] + 1 or not inside(t["box"]):
                bad.append("cut, or painted outside its place: %r" % t["t"][:60])
        if title[0]["box"][1] + title[0]["h"] > body[0]["box"][1] + 1 or body[0]["box"][1] + body[0]["h"] > r["field"][1] + 1:
            bad.append("the lines run into each other")
    return bad


def rule(P, got, asks):
    """Every sheet is the same picture as the one for the normal name; what stands in the box is the name, or "No name"."""
    for (n, *rest), g in got.items():
        first = got.get(("normal", *rest))
        if not first:
            continue
        name = asks[(n, *rest)]["name"]
        bad = differs(first, g)
        shown = g[0]["name"]
        if not shown or shown["lines"] != 1:
            bad += "; the name is not one line in its box: %s" % shown
        elif n != "raw_breaks" and shown["t"] != (name or "No name"):
            bad += "; the box says %r" % shown["t"]
        elif UNSEEN.search(shown["t"]) or len(shown["t"]) > 300:
            bad += "; not one clean line: %r" % shown["t"][:80]
        P.ok(not bad, "%s, %s: only the name's box differs" % (n, " ".join(rest)), bad)


RADIO = threading.Lock()


def from_radio(names, kinds):
    with RADIO, B.room("agent") as w:
        return requests(w, names, kinds)


def same_address(asks):
    return {k: dict(q, address=ADDRESS) for k, q in asks.items()}          # the address is ours: it must not differ either


def part_agent(P):
    names = dict(NAMES, **MORE)
    for (n, _k), r in from_radio(names, ["confirm"]).items():
        name, want = r["name"], names[n][1]
        if want is not None:
            P.ok(name == want, "%s: the name is what it should be" % n, ascii(name))
        P.ok(len(name) <= 60 and not UNSEEN.search(name) and name == " ".join(name.split()), "%s: one short clean line" % n, ascii(name)[:200])
        P.ok(re.fullmatch("AA:BB:CC:DD:01:[0-9A-F]{2}", r["address"]), "%s: the address is BlueZ's" % n, r["address"])


def part_sheet(P, step, size, largest=False):
    asks = same_address(from_radio(NAMES, list(KINDS)))
    asks.update({("again", k): dict(asks["normal", k]) for k in KINDS})          # the same name twice: is the bench itself still?
    got = sheets(P, step, asks, size, largest)
    for (n, k), (r, _p) in got.items():
        if n == "normal":
            bad = judge(r, k, ADDRESS)
            P.ok(not bad and r["title"] == TITLES[k], "%s: our words, the address, the code and the buttons are whole and on the screen" % k, "%s %r" % ("; ".join(bad), r["title"]))
    rule(P, got, asks)


def words_of(lang):
    table = dict(ln.rstrip("\n").split("\t", 1) for ln in (QS / "i18n" / (lang + ".tsv")).read_text(encoding="utf-8").splitlines() if "\t" in ln)
    return lambda s: table.get(s, s)


def in_languages():
    """BtPair_es and BtPair_fr in the throwaway tree: the sheet with the words of the catalogue in it."""
    src, listed = (B.TREE["dir"] / "BtPair.qml").read_text(encoding="utf-8"), ""
    for lang in ("es", "fr"):
        say = words_of(lang)
        (B.TREE["dir"] / ("BtPair_%s.qml" % lang)).write_text(re.sub(r'qsTr\("([^"]*)"\)', lambda m: json.dumps(say(m.group(1)), ensure_ascii=False), src), encoding="utf-8")
        listed += "\nBtPair_%s 1.0 BtPair_%s.qml\n" % (lang, lang)
    with open(B.TREE["dir"] / "qmldir", "a", encoding="utf-8") as fh:
        fh.write(listed)


def part_largest(P):
    part_sheet(P, "largest", (1366, 768), True)
    for lang in ("es", "fr"):
        say = words_of(lang)
        for s in list(TITLES.values()) + ["No name"]:
            s = s.replace(SERVICE, "%1")
            P.ok(say(s) != s, "%s: %r is translated" % (lang, s))
        asks = {("normal", k): {"ev": "request", "id": 1, "kind": k, "device": "/d", "name": "JBL Flip 6", "address": ADDRESS, "icon": "", "code": "123456",
                                "service_name": SERVICE} for k in KINDS}
        for (_n, k), (r, _p) in sheets(P, "largest_" + lang, asks, (1366, 768), True, "BtPair_" + lang).items():
            bad = judge(r, k, ADDRESS, words=[say(b) for b in ("Close", "Deny", "Allow", "Cancel", "Pair")])
            P.ok(not bad, "%s, %s: whole and on the screen" % (lang, k), "; ".join(bad))


def part_wall(P):
    raw = {"normal": "JBL Flip 6", "raw_breaks": NAMES["breaks"][0], "raw_tall": "\ufdfd" * 80, "raw_piled": "P" + "\u0301\u0316" * 60, "raw_mirror": "\u202e\u2067" * 9 + "JBL",
           "raw_blank": "\u200b\u2065\U00013441\U00013442" * 9, "raw_emoji": "\U0001f44d" * 70, "raw_family": FAMILY * 62}
    asks = {(n, k): {"ev": "request", "id": 1, "kind": k, "device": "/d", "name": t, "address": ADDRESS, "icon": "", "code": "123456", "service_name": SERVICE}
            for n, t in raw.items() for k in ("confirm", "service")}
    got = sheets(P, "wall", asks, (1366, 768))
    want = {"raw_piled": raw["raw_piled"], "raw_mirror": "JBL", "raw_blank": "", "raw_emoji": "\U0001f44d" * 59 + "\u2026", "raw_family": FAMILY * 59 + "\u2026", "raw_tall": "\ufdfd" * 59 + "\u2026"}
    rule(P, got, {(n, k): dict(q, name=want.get(n, q["name"])) for (n, k), q in asks.items()})


def part_ends(P):
    names = {n: NAMES[n] for n in ("normal", "tall", "piled", "imitate", "none")}
    asks = {(n, k, e): dict(q, end=e) for (n, k), q in same_address(from_radio(names, ["confirm", "service"])).items() for e in ENDS}
    got = sheets(P, "ends", asks, (1366, 768))
    P.ok({r["title"] for r, _p in got.values()} == {"This device is paired", "Pairing with this device\u2026", "Allowed", "Pairing cancelled", "Denied", "No answer \u2014 timed out",
                                                   "This device stopped pairing", "Pairing continues\u2026"}, "every end state was looked at", {r["title"] for r, _p in got.values()})
    rule(P, got, asks)


def part_low(P):
    asks = same_address(from_radio({n: NAMES[n] for n in ("normal", "wide", "breaks")}, list(KINDS)))
    got = sheets(P, "low", asks, (800, 420))
    for (n, k), (r, _p) in got.items():
        bad = judge(r, k, ADDRESS, low=True)
        P.ok(not bad, "%s, %s: the code and the buttons stay" % (n, k), "; ".join(bad))


ALL = {"agent": part_agent, "big": lambda P: part_sheet(P, "big", (1920, 1080)), "small": lambda P: part_sheet(P, "small", (1366, 768)),
       "largest": part_largest, "wall": part_wall, "ends": part_ends, "low": part_low}


def main():
    work, bad = pathlib.Path(tempfile.mkdtemp(prefix="t143n-")), 0
    try:
        B.TREE["qs"] = B.real("qs")
        if not B.TREE["qs"] or not B.real("dbus-daemon") or not importlib.util.find_spec("dbus") or Image is None:
            print("test_t0143_names: SKIP, Quickshell, dbus-daemon, python-dbus or Pillow is not installed")
            return 77
        B.TREE["dir"] = work / "tree"
        shutil.copytree(QS, B.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
        sheet = B.TREE["dir"] / "BtPair.qml"
        sheet.write_text(offscreen(sheet.read_text(encoding="utf-8")), encoding="utf-8")
        in_languages()

        def run(name):
            P = B.Part(name, name)
            try:
                ALL[name](P)
            except Exception:
                P.ok(False, "ran to its end", traceback.format_exc())
            return P
        # the bench lets two shells run at once; the stand-in BlueZ is one at a time (RADIO)
        with concurrent.futures.ThreadPoolExecutor(len(ALL)) as pool:
            for P in pool.map(run, [n for n in ALL if not sys.argv[1:] or n in sys.argv[1:]]):
                print("== " + P.name + "\n" + "\n".join(P.rows), flush=True)
                bad += P.bad
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("test_t0143_names: " + ("FAIL (%d)" % bad if bad else "PASS"))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
