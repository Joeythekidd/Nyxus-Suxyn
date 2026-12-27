#!/usr/bin/env python3
"""test_t0147_r2.py [TREE]: the three faults the check of T-0147 found, each run for real.

  1. Files never puts one drive's figures under another drive's name. The window's own driveOf(), readMounts() and
     mountOf() are taken out of Files.qml and RUN on a table of mounts: a drive mounted inside Home, a share, /tmp
     and /boot are not "Computer"; a share from the network list is named; "Computer" is said only for a folder on
     the filesystem / is on; a table that was not read names nothing.
  2. Condition says "No firmware update offered" only when fwupd was asked and said so. The page's own fwRead() is
     RUN on what fwupd really prints: an {"Error": ...} answer with exit 1, the time limit, no answer at all, and the
     good answers. The command keeps fwupdmgr's own exit code.
  3. The Text Editor's start page at 640x420 with text at 130 %: the page is BUILT on a headless screen of that size
     and every line of it is measured. Nothing is drawn outside the room between the toolbar and the status line,
     and the last line can be reached by scrolling.

Exit 0 = all pass. It reads the tree and writes nothing into it."""
import json, os, re, shutil, subprocess, sys, tempfile

ARGS = [a for a in sys.argv[1:] if not a.startswith("--")]
ROOT = os.path.abspath(ARGS[0] if ARGS else os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
SYSTEM_PATH = "/usr/local/bin:/usr/bin:/bin"
fails = 0


def ok(cond, what, extra=""):
    global fails
    if not cond:
        fails += 1
    print(("ok    " if cond else "FAIL  ") + what + ("" if cond or not extra else ": " + str(extra)[:900]))


def read(name):
    with open(os.path.join(ROOT, name), encoding="utf-8") as fh:
        return fh.read()


def real(tool):
    """Past the test runner's stand-ins: these runs are sealed (own HOME, no bus, headless screen)."""
    for d in SYSTEM_PATH.split(":"):
        p = os.path.join(d, tool)
        if os.access(p, os.X_OK):
            return p
    return None


def func(src, name):
    """The text of `function name(...) { ... }` from a QML file ('' when it is not there)."""
    m = re.search(r"(?m)^\s*function %s\(" % re.escape(name), src)
    if not m:
        return ""
    j = src.find("{", m.end())
    depth, k, quote = 0, j, ""
    while k < len(src):
        c = src[k]
        if quote:
            if c == "\\":
                k += 1
            elif c == quote:
                quote = ""
        elif c in "\"'":
            quote = c
        elif c == "/" and src[k + 1] == "/":
            k = src.find("\n", k)
        elif c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                return src[m.start():k + 1].strip()
        k += 1
    return ""


def node_run(js):
    node = real("node")
    if not node:
        return None
    r = subprocess.run([node, "-"], input=js, capture_output=True, text=True, timeout=60)
    if r.returncode != 0:
        return {"crash": (r.stderr or r.stdout)[-900:]}
    return json.loads(r.stdout)


PRELUDE = r"""
String.prototype.arg = function (a) { return this.replace(/%\d/, String(a)); };
const qsTr = (s) => s;
const win = {};
"""

# ── 1 · Files: the drive a folder is on ───────────────────────────────────────────────────────────────────────
MOUNTS = "\n".join([
    "/dev/nvme0n1p2 / ext4 rw,relatime 0 0",
    "proc /proc proc rw,nosuid 0 0",
    "/dev/nvme0n1p1 /boot vfat rw,relatime 0 0",
    "tmpfs /tmp tmpfs rw,nosuid,nodev 0 0",
    "/dev/nvme0n1p2 /people/u/Snap\\040Shots ext4 rw,relatime 0 0",
    "/dev/sdb1 /people/u/Vault ext4 ro,relatime 0 0",
    "cloud: /people/u/Cloud fuse.rclone rw,nosuid,nodev 0 0",
    "/dev/sdc1 /run/media/u/STICK vfat rw,nosuid 0 0",
    "/dev/loop3 /run/media/u/STICK/inner squashfs ro 0 0",
    "//nas/films /mnt/nas cifs rw,relatime 0 0",
    "gvfsd-fuse /run/user/1000/gvfs fuse.gvfsd-fuse rw,nosuid 0 0", ""])


def test_files():
    print("1. Files: the drive a folder is on")
    src = read("Files.qml")
    parts = {n: func(src, n) for n in ("readMounts", "mountOf", "driveOf", "roDrive")}
    ok(parts["driveOf"] != "", "Files.qml has driveOf()")
    js = PRELUDE + "\n".join("win.%s = %s;" % (n, t) for n, t in parts.items() if t) + r"""
win.computer = { kind: "computer", label: "Computer", path: "/" };
win.devices = [{ kind: "usb", label: "STICK", path: "/run/media/u/STICK", removable: true }];
win.network = [{ kind: "share", label: "films on nas", path: "/mnt/nas" }];
const table = %s;
win.mounts = win.readMounts ? win.readMounts(table) : [];
const name = (p) => { const d = win.driveOf(p); return d === null ? null : d === win.computer ? "COMPUTER" : String(d.label || ""); };
const out = { rows: win.mounts.length, spaced: win.mounts.some((m) => m.path === "/people/u/Snap Shots") };
for (const p of ["/people/u/Documents", "/people/u/Vault/letters", "/people/u/Cloud/a", "/tmp/x", "/boot", "/people/u/Snap Shots/1",
                 "/run/media/u/STICK/a", "/run/media/u/STICK/inner/b", "/mnt/nas/2026", "/run/user/1000/gvfs/smb-share:server=nas,share=films/a", "notes"])
    out[p] = name(p);
out.ro = win.roDrive ? [win.roDrive("/people/u/Vault/letters"), win.roDrive("/people/u/Documents"), win.roDrive("/etc")] : null;
win.mounts = [];
out.unread = name("/people/u/Documents");
win.mounts = win.readMounts ? win.readMounts(table) : [];
win.devices = [];                                    // the stick was pulled: its folder is no drive of the lists any more
win.mounts = win.mounts.filter((m) => m.path.indexOf("/run/media/u/STICK") !== 0);
out.pulled = name("/run/media/u/STICK/a");
console.log(JSON.stringify(out));
""" % json.dumps(MOUNTS)
    r = node_run(js)
    if r is None:
        print("  SKIP node is not installed: driveOf() was not run")
        return
    if "crash" in r:
        ok(False, "driveOf() and its helpers run on a table of mounts", r["crash"])
        return
    ok(r["rows"] == 11 and r["spaced"], "the kernel's table is read, a space in a path too (%d mounts)" % r["rows"])
    ok(r["/people/u/Documents"] == "COMPUTER" and r["/people/u/Snap Shots/1"] == "COMPUTER", "a folder on the disk / is on is Computer, also through a second mount of that disk")
    ok(r["/people/u/Vault/letters"] == "", "a drive mounted inside Home is not called Computer", r["/people/u/Vault/letters"])
    ok(r["/people/u/Cloud/a"] == "" and r["/tmp/x"] == "" and r["/boot"] == "", "nor is a share inside Home, /tmp or /boot", [r["/people/u/Cloud/a"], r["/tmp/x"], r["/boot"]])
    ok(r["/run/media/u/STICK/a"] == "STICK", "a stick from the list of drives has its own name")
    ok(r["/run/media/u/STICK/inner/b"] == "", "what is mounted inside that stick does not borrow the stick's name", r["/run/media/u/STICK/inner/b"])
    ok(r["/mnt/nas/2026"] == "films on nas", "a share from the network list is named", r["/mnt/nas/2026"])
    ok(r["/run/user/1000/gvfs/smb-share:server=nas,share=films/a"] == "", "a share the lists do not know has no name, never Computer")
    ok(r["notes"] is None, "a place that is no folder has no drive")
    ok(r["ro"] == [True, False, False], "read-only is said of a drive mounted read-only, not of a folder you may not write to", r["ro"])
    ok(r["unread"] == "", "before the table is read nothing is named", r["unread"])
    ok(r["pulled"] != "STICK" and r["pulled"] == "COMPUTER", "a pulled stick's empty folder is on this computer's own disk, which is true", r["pulled"])
    st = read("files/FiStage.qml")
    ok("roDrive(" in st and re.search(r"driveRo\s*:", st) is not None, "the stage asks whether the DRIVE is read-only")
    ok(re.search(r"id:\s*mountProc[^}]*timeout", src, re.S) is not None and re.search(r"Timer\s*\{[^}]*mountProc", src, re.S) is None,
       "the table is read with a time limit and by no clock")


# ── 2 · Condition: what fwupd answered ────────────────────────────────────────────────────────────────────────
def test_condition():
    print("2. Condition: what fwupd answered")
    src = read("Condition.qml")
    fw = func(src, "fwRead")
    ok(fw != "", "Condition.qml reads fwupd's answer in fwRead()")
    at = src.find("id: fwProc")
    cmd = src[at:at + 900]
    ok(re.search(r"fwupdmgr get-updates[^\n]*;\s*rc=\$\?;", cmd) is not None and 'echo "RC=$?"' not in cmd, "the command keeps fwupdmgr's own exit code, not echo's")
    ok("timeout 20 fwupdmgr" in cmd and "win.fwRead(" in cmd, "it has a time limit and its answer goes through fwRead()")
    if not fw:
        return
    cases = {
        "daemon": '{"Error":{"Domain":"FwupdError","Code":6,"Message":"Failed to connect to daemon"}}\n\nRC=1',
        "daemon0": '{"Error":{"Message":"Failed to connect to daemon"}}\n\nRC=0',
        "late": "\nRC=124", "killed": "\nRC=137", "silent": "", "words": "Failed to load: no bus\n\nRC=1", "empty1": "\nRC=3",
        "none": '{"Devices":[]}\n\nRC=0', "nothing": "No updates available\n\nRC=2", "odd": "{}\n\nRC=0", "missing": "\nRC=127",
        "one": '{"Devices":[{"Name":"SSD","Version":"1.0","Vendor":"Maker","Releases":[{"Version":"1.2","Urgency":"high"}]},{"Name":"Dock","Version":"3"}]}\n\nRC=0',
    }
    r = node_run(PRELUDE + "win.fwRead = %s;\nconst c = %s, out = {};\nfor (const k in c) out[k] = win.fwRead(c[k]);\nconsole.log(JSON.stringify(out));" % (fw, json.dumps(cases)))
    if r is None:
        print("  SKIP node is not installed: fwRead() was not run")
        return
    if "crash" in r:
        ok(False, "fwRead() runs on fwupd's answers", r["crash"])
        return
    bad = lambda k: r[k]["loaded"] and not r[k]["ok"] and not r[k]["missing"] and r[k]["list"] == []
    ok(bad("daemon") and "Failed to connect to daemon" in r["daemon"]["error"], "an {\"Error\": ...} answer with exit 1 is an error, in fwupd's own words", r["daemon"])
    ok(bad("daemon0"), "and it stays an error whatever the exit code says", r["daemon0"])
    ok(bad("late") and "in time" in r["late"]["error"] and bad("killed") and "in time" in r["killed"]["error"], "the time limit says fwupd did not answer in time", r["late"])
    ok(bad("silent") and r["silent"]["error"] != "" and bad("empty1") and r["empty1"]["error"] != "", "no answer at all is an error with a reason", [r["silent"], r["empty1"]])
    ok(bad("words") and r["words"]["error"] == "Failed to load: no bus", "plain words with exit 1 are told as they came", r["words"])
    ok(bad("odd"), "an answer without a list of devices is not taken for \"no update\"", r["odd"])
    ok(r["none"]["ok"] and r["none"]["list"] == [] and r["nothing"]["ok"] and r["nothing"]["list"] == [], "no update is said when fwupd was asked and said so (exit 0 with its list, or its own exit 2)")
    ok(r["missing"]["missing"] and not r["missing"]["ok"], "fwupd not installed is said as that")
    ok(r["one"]["ok"] and r["one"]["list"] == [{"name": "SSD", "from": "1.0", "to": "1.2", "maker": "Maker", "urgency": "high"}], "a waiting update is told with its versions", r["one"])
    code = re.sub(r"(?m)(^|[^:\"'])//[^\n]*", r"\1", src)
    ok("Sys.diskPercent" not in code and re.search(r'command:\s*\["timeout",\s*"3",\s*"df"', code) is not None, "Storage is the disk's own figure, asked with a time limit, and a dash until it is read")


# ── 3 · Text Editor: the start page in its smallest window with large text ────────────────────────────────────
PROBE = r"""import Quickshell
import QtQuick
ShellRoot {
  id: root
  property int waited: 0
  property int calm: 0
  Editor { id: ed }
  function walk(o, d, each) { if (!o || d > 60) return; each(o); var k = o.children || []; for (var i = 0; i < k.length; i++) root.walk(k[i], d + 1, each); }
  function measure(desk) {
    var rows = [];
    root.walk(desk, 0, function (o) {
      if (o === desk || typeof o.text !== "string" || o.text.length === 0 || o.font === undefined || !o.visible || o.height <= 0) return;
      var p = o.mapToItem(desk, 0, 0), top = p.y, bottom = p.y + o.height, full = true;
      for (var a = o.parent; a && a !== desk; a = a.parent)
        if (a.clip === true) { var q = a.mapToItem(desk, 0, 0); if (q.y > top + 0.5 || q.y + a.height < bottom - 0.5) full = false; top = Math.max(top, q.y); bottom = Math.min(bottom, q.y + a.height); }
      rows.push({ text: o.text.slice(0, 28), raw: Math.round(p.y + o.height), top: Math.round(top), bottom: Math.round(bottom), shown: bottom - top > 0.5, full: full, over: bottom - top > 0.5 && (top < -0.5 || bottom > desk.height + 0.5) });
    });
    return rows;
  }
  Timer { interval: 150; running: true; repeat: true; onTriggered: {
    root.waited += 1;
    if (root.waited === 1) Bus.openEditor();
    if (root.waited > 200) { console.log("T147 " + JSON.stringify({ late: true, started: ed.started, recent: ed.recent.length })); Qt.quit(); return; }
    if (!ed.started || ed.recent.length < 4 || !ed.contentItem) return;
    root.calm += 1;
    if (root.calm < 8) return;
    var title = null, flick = null;
    root.walk(ed.contentItem, 0, function (o) { if (title === null && o.text === "Nothing open" && o.font !== undefined) title = o; });
    var desk = title; while (desk && desk.sheets === undefined) desk = desk.parent;
    if (!title || !desk) { console.log("T147 " + JSON.stringify({ lost: true })); Qt.quit(); return; }
    root.walk(desk, 0, function (o) { if (flick === null && o.contentY !== undefined && o.contentHeight !== undefined && o.flick !== undefined) flick = o; });
    var at = desk.mapToItem(null, 0, 0), first = root.measure(desk), last = first;
    if (flick !== null && flick.contentHeight > flick.height) { flick.contentY = flick.contentHeight - flick.height; last = root.measure(desk); }
    console.log("T147 " + JSON.stringify({ w: ed.width, h: ed.height, scale: Prefs.textScale, desk: [Math.round(at.x), Math.round(at.y), Math.round(desk.width), Math.round(desk.height)],
      sheets: desk.sheets.length, scroll: flick !== null ? Math.round(flick.contentHeight - flick.height) : null, first: first, last: last }));
    Qt.quit();
  } }
}
"""


def test_editor():
    print("3. Text Editor: the start page at 640x420 with text at 130 %")
    qs, cage, randr = real("qs"), real("cage"), real("wlr-randr")
    if not qs or not cage or not randr:
        print("  SKIP qs, cage or wlr-randr is not installed: the page was not built or measured")
        return
    work = tempfile.mkdtemp(prefix="t0147r2-")
    try:
        tree, home, run = os.path.join(work, "tree"), os.path.join(work, "home"), os.path.join(work, "run")
        shutil.copytree(ROOT, tree, ignore=shutil.ignore_patterns("__pycache__", ".git"))
        with open(os.path.join(tree, "zz_t0147.qml"), "w", encoding="utf-8") as fh:
            fh.write(PROBE)
        cfg = os.path.join(home, ".config", "nyxus")
        os.makedirs(cfg)
        os.makedirs(run, mode=0o700)
        docs = os.path.join(home, "Documents")
        os.makedirs(docs)
        names = ["notes.md", "plan.txt", "tool.py", "page.html", "list.json", "letter.txt"]
        for n in names[:-1]:                                 # the last one is "no longer there"
            with open(os.path.join(docs, n), "w") as fh:
                fh.write("x\n")
        with open(os.path.join(cfg, "settings.json"), "w") as fh:
            json.dump({"schema_version": 5, "font_scale": 1.3}, fh)
        with open(os.path.join(cfg, "editor.json"), "w") as fh:
            json.dump({"recent": [os.path.join(docs, n) for n in names]}, fh)
        env = {"PATH": SYSTEM_PATH, "LANG": "C.UTF-8", "HOME": home, "USER": "newuser", "XDG_RUNTIME_DIR": run, "TMPDIR": run, "XDG_CACHE_HOME": os.path.join(work, "cache"),
               "PYTHONDONTWRITEBYTECODE": "1", "NYXUS_LOOK_SOCK": os.path.join(work, "no.sock"), "NYXUS_LOOK_FILE": os.path.join(work, "no", "look"),
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/bus", "QT_QPA_PLATFORM": "wayland",
               "QT_WAYLAND_DISABLE_WINDOWDECORATION": "1", "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman"}
        inner = '"$1" --output HEADLESS-1 --custom-mode 640x420 --scale 1 || exit 9; exec "$2" -p "$3"'
        r = subprocess.run(["timeout", "-k", "5", "90", cage, "--", "/bin/sh", "-c", inner, "sh", randr, qs, os.path.join(tree, "zz_t0147.qml")],
                           env=env, cwd=work, capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        m = re.search(r"T147 (\{.*\})", log)
        if not m:
            ok(False, "the start page was built and measured", log[-1800:])
            return
        d = json.loads(m.group(1))
        if d.get("late") or d.get("lost"):
            ok(False, "the start page came up with its recent files", str(d) + "\n" + log[-1500:])
            return
        ok((d["w"], d["h"]) == (640, 420) and abs(d["scale"] - 1.3) < 0.001, "the window is 640x420 and text is at 130 %% (it is %sx%s at %s)" % (d["w"], d["h"], d["scale"]))
        ok(d["sheets"] >= 1 and d["desk"][3] < 420, "the page shows its recent files in the room between toolbar and status line (%d px high)" % d["desk"][3])
        over = [x for x in d["first"] + d["last"] if x["over"]]
        ok(not over, "no line is drawn outside that room, at the top of the page or scrolled to its end", [(x["text"], x["top"], x["bottom"]) for x in over[:4]])
        title = [x for x in d["first"] if x["text"] == "Nothing open"]
        ok(len(title) == 1 and title[0]["shown"] and title[0]["full"], "the page opens on its title, whole", title)
        end = max(d["last"], key=lambda x: x["raw"]) if d["last"] else None
        ok(end is not None and end["shown"] and end["full"], "the lowest line of the page can be reached, whole (it scrolls %s px)" % d["scroll"], end)
        errors = [line for line in log.splitlines() if "Editor.qml" in line and re.search(r"Error|Unable|loop|undefined|Cannot", line)]
        ok(not errors, "the page has no binding error", errors[:3])
    finally:
        shutil.rmtree(work, ignore_errors=True)


def main():
    test_files()
    test_condition()
    test_editor()
    print("\n%s" % ("ALL PASS" if fails == 0 else "%d FAILED" % fails))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
