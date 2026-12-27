#!/usr/bin/env python3
"""T-0257: an icon is painted however its page was built, judged by the pixels of a real window in a headless cage.

Qt builds a page (a Loader with asynchronous: true) and the rows a list keeps ready outside its view a few milliseconds at a
time. The Canvas of an icon can then be ready before it has a size: the one paint Qt asks for by itself is empty, and when the
size comes Qt asks again only if the canvas can be seen. On a page that is not shown nobody asked again, and the icon stayed
blank for good. Here such a build is cut on purpose, by neighbours that take longer than one turn:

    hidden-cut    a page that is not shown, built in pieces          this one was blank
    hidden-list   the rows of a list on such a page, as in Condition   and these
    seen-cut      a page that is shown, built in pieces              always painted
    hidden-whole  a page that is not shown, built in one go          always painted

The test also asks whether a build was really cut (a canvas that is ready and has no size): without that it would prove nothing,
so then it FAILS. It waits for the paint of every icon, at most four seconds, so a blank one is not a picture taken too early.

    python3 -I -B tests/test_t0257_icons_painted.py [TREE]     T0257_SHOT=file.ppm keeps the picture
"""
import fcntl, os, pathlib, re, shutil, subprocess, sys, tempfile

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
BASE = pathlib.Path(os.environ.get("NYX_TEST_TMP", pathlib.Path.home() / ".nyx-test" / "tmp"))
NAMES = re.findall(r'^\s*"?([\w-]+)"?: \[', (QS / "NyxIcons.js").read_text(encoding="utf-8").split("ICONS = {", 1)[1].split("\n}", 1)[0], re.M)
SEEN_BLANK = ["check", "warn", "dl", "refresh", "box", "info"]          # the ones people met, at the other sizes too
ICONS = [(n, 14) for n in NAMES] + [(n, s) for s in (12, 16, 20, 24) for n in SEEN_BLANK]
COLS, CELL, ROWS = 36, 26, 12
PAGE_H = CELL * ((len(ICONS) + COLS - 1) // COLS)
PAGES = ["hidden-cut", "seen-cut", "hidden-whole"]

PROBE = r"""import Quickshell
import QtQuick
ShellRoot {
    id: root
    property bool cutting: true
    property var slow: []           // the neighbours that have had their turn
    property var eyes: []           // every canvas: { cv, painted }
    property var unsized: ({})      // group -> how many canvases were ready while they had no size
    property int step: 0
    property int waited: 0
    function canvases(it, out) {
        if (it.canvasWindow !== undefined) out.push(it);
        for (var i = 0; i < it.children.length; ++i) canvases(it.children[i], out);
        return out;
    }
    function watch(it) {
        canvases(it, []).forEach(function (cv) {
            if (root.eyes.some(function (e) { return e.cv === cv; })) return;
            var e = { cv: cv, painted: false };
            cv.painted.connect(function () { e.painted = true; });
            root.eyes.push(e);
        });
    }
    // a neighbour that takes longer than one turn of the build: the turn ends behind it
    function spend(who, group, of) {
        if (!root.cutting || root.slow.indexOf(who) >= 0) return 0;
        root.slow.push(who);
        root.watch(of);
        var bare = root.canvases(of, []).filter(function (cv) { return cv.available && cv.width === 0; }).length;
        if (who.last) root.unsized[group] = (root.unsized[group] || 0) + bare;
        for (var t = Date.now(); Date.now() - t < 15;) {}
        return 1;
    }
    component Slow: Item { id: sl; property string group; property Item of; property bool last: false; property int spent: root.spend(sl, sl.group, sl.of) }
    // its bindings run from the last object to the first, so what stands at the end holds up what stands before it
    Component { id: page
        Item { id: pg
ITEMS
            Slow { group: pg.parent.group; of: pg; last: true }
            Slow { group: pg.parent.group; of: pg }
            Slow { group: pg.parent.group; of: pg }
        } }
    FloatingWindow {
        visible: true; implicitWidth: 960; implicitHeight: 700; color: "black"
        Item {
            id: stage; width: 940; height: 3 * PAGE_H + ROWS * CELL
            Rectangle { anchors.fill: parent; color: "black" }
            Item { id: hiddenCut; visible: false; Loader { id: a; property string group: "hidden-cut"; asynchronous: true; active: false; sourceComponent: page } }
            Item { y: PAGE_H; Loader { id: b; property string group: "seen-cut"; asynchronous: true; active: false; sourceComponent: page } }
            Item { id: hiddenWhole; y: 2 * PAGE_H; visible: false; Loader { id: c; property string group: ""; active: false; sourceComponent: page; onLoaded: root.watch(item) } }
            Item { id: hiddenList; y: 3 * PAGE_H; visible: false
                ListView {
                    id: list; width: 200; height: hiddenList.visible ? ROWS * CELL : CELL; interactive: false
                    delegate: Item {
                        id: row
                        required property int index
                        width: 200; height: CELL
                        GlyphIcon { x: 4; y: 4; size: 14; name: ["check", "warn", "dl", "refresh", "box", "info"][row.index % 6]; color: "white" }
                        Slow { group: "hidden-list"; of: row; last: true }
                        Slow { group: "hidden-list"; of: row }
                        Slow { group: "hidden-list"; of: row }
                        Slow { group: "hidden-list"; of: row }
                    }
                } }
        }
    }
    function rows() { var n = 0; for (var i = 0; i < ROWS; ++i) if (list.itemAtIndex(i)) n++; return n; }
    Timer {
        interval: 50; running: true; repeat: true
        onTriggered: {
            if (root.step === 0) { a.active = true; root.step = 1; }
            else if (root.step === 1 && a.status === Loader.Ready) { b.active = true; root.step = 2; }
            else if (root.step === 2 && b.status === Loader.Ready) { list.model = ROWS; root.step = 3; }
            else if (root.step === 3 && root.rows() === ROWS) { root.cutting = false; c.active = true; root.step = 4; }
            else if (root.step === 4 && c.status === Loader.Ready) { hiddenCut.visible = hiddenWhole.visible = hiddenList.visible = true; root.step = 5; }
            else if (root.step === 5) {
                root.waited += 50;
                var left = root.eyes.filter(function (e) { return !e.painted; }).length;
                if (left && root.waited < 4000) return;
                running = false;
                stage.grabToImage(function (r) {
                    r.saveToFile(Quickshell.env("SHOT"));
                    console.log("FACTS canvases " + root.eyes.length + " unpainted " + left + " waited " + root.waited + " cut " + (root.unsized["hidden-cut"] || 0) + " " + (root.unsized["seen-cut"] || 0) + " " + (root.unsized["hidden-list"] || 0));
                    Qt.quit();
                });
            }
        }
    }
}
"""
BAD = []
sys.stdout.reconfigure(line_buffering=True)


def ok(cond, what, detail=""):
    print(("  ok   " if cond else "  FAIL ") + what + ("" if cond or not detail else "\n         " + str(detail)[:900]))
    if not cond:
        BAD.append(what)


def real(tool):
    """The program itself, past the log-only stand-ins scripts/run-tests.sh puts first in PATH."""
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep) + ["/usr/bin"]:
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
                return p
        except OSError:
            pass
    return None


def picture(path):
    """A binary PPM, as Qt writes it: width, height and the rows of RGB."""
    raw = path.read_bytes()
    m = re.match(rb"P6\s+(\d+)\s+(\d+)\s+255\s", raw)
    return int(m[1]), int(m[2]), raw[m.end():]


def cell(pic, x, y, s):
    w, h, px = pic
    return b"".join(px[(r * w + x) * 3:(r * w + x + s) * 3] for r in range(y, y + s)) if x + s <= w and y + s <= h else b""


def run(tmp):
    cage, qs = real("cage"), real("qs") or real("quickshell")
    if not cage or not qs:
        return "quickshell and cage are not installed", None
    tree, home = tmp / "t", tmp / "h"
    shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "tests"))
    for d in (home / ".config/nyxus", home / "x"):
        d.mkdir(parents=True)
    (home / "x").chmod(0o700)
    (home / ".config/nyxus/settings.json").write_text('{"schema_version":5,"look_set":"ice"}')
    items = "\n".join('            NyxIcon { x: %d; y: %d; name: "%s"; size: %d; color: "white" }' % (i % COLS * CELL, i // COLS * CELL, n, s) for i, (n, s) in enumerate(ICONS))
    (tree / "qs-probe-t0257.qml").write_text(PROBE.replace("ITEMS", items).replace("PAGE_H", str(PAGE_H)).replace("ROWS", str(ROWS)).replace("CELL", str(CELL)), encoding="utf-8")
    env = {"LANG": "C.UTF-8", "PATH": "/usr/bin", "HOME": str(home), "XDG_RUNTIME_DIR": str(home / "x"), "TMPDIR": str(home / "x"), "SHOT": str(tmp / "shot.ppm"),
           "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0257", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0257", "PYTHONDONTWRITEBYTECODE": "1",
           "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland"}
    lockp = pathlib.Path(os.environ.get("NYX_HEAVY_LOCK") or os.environ.get("NYX_APPS_LOCK") or pathlib.Path.home() / ".nyx-test" / "heavy.lock")
    lockp.parent.mkdir(parents=True, exist_ok=True)
    with open(lockp, "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        p = subprocess.run(["timeout", "-k", "5", "60", cage, "--", qs, "-p", str(tree / "qs-probe-t0257.qml")], env=env, capture_output=True, text=True, errors="replace")
    return re.sub(r"\x1b\[[0-9;]*m", "", p.stdout + p.stderr), tmp / "shot.ppm"


def main():
    BASE.mkdir(parents=True, exist_ok=True)
    tmp = pathlib.Path(tempfile.mkdtemp(prefix="t0257-", dir=BASE))
    try:
        log, shot = run(tmp)
        facts = re.search(r"FACTS canvases (\d+) unpainted (\d+) waited (\d+) cut (\d+) (\d+) (\d+)", log)
        if not facts or not shot.is_file():
            ok(False, "the window was drawn", log[-900:])
            return
        n, unpainted, waited, cut, cut_seen, cut_list = map(int, facts.groups())
        if os.environ.get("T0257_SHOT"):
            shutil.copyfile(shot, os.environ["T0257_SHOT"])
        pic = picture(shot)
        ok(n >= 3 * len(ICONS) + ROWS, "the window holds three pages of %d icons and a list of %d" % (len(ICONS), ROWS), "%d canvases" % n)
        ok(cut == len(ICONS) and cut_seen == len(ICONS) and cut_list >= ROWS // 2, "the builds were cut between an icon's canvas and its size",
           "ready without a size: %d and %d of %d on the pages, %d of %d in the list" % (cut, cut_seen, len(ICONS), cut_list, ROWS))
        print("       %d of %d canvases painted, looked at %d ms after the pages were shown" % (n - unpainted, n, waited))
        got = {}
        for g, page in enumerate(PAGES):
            got[page] = [cell(pic, i % COLS * CELL, g * PAGE_H + i // COLS * CELL, s) for i, (_, s) in enumerate(ICONS)]
            blank = ["%s %d px" % ICONS[i] for i, c in enumerate(got[page]) if not c or max(c) < 90]
            ok(not blank, "%s: all %d icons are there" % (page, len(ICONS)), "%d blank: %s" % (len(blank), ", ".join(blank)))
        rows = [cell(pic, 4, 3 * PAGE_H + i * CELL + 4, 14) for i in range(ROWS)]
        blank = ["row %d %s" % (i + 1, SEEN_BLANK[i % 6]) for i, c in enumerate(rows) if not c or max(c) < 90]
        ok(not blank, "hidden-list: all %d rows have their icon" % ROWS, "%d blank: %s" % (len(blank), ", ".join(blank)))
        for page in PAGES[:2]:
            other = ["%s %d px" % ICONS[i] for i in range(len(ICONS)) if got[page][i] != got["hidden-whole"][i]]
            ok(not other, "%s: every icon is, pixel for pixel, the one of a page built in one go" % page, "%d differ: %s" % (len(other), ", ".join(other)))
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


main()
print("test_t0257_icons_painted: " + ("PASS" if not BAD else "FAIL (%d): %s" % (len(BAD), "; ".join(BAD))))
sys.exit(1 if BAD else 0)
