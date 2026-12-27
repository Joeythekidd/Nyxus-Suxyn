#!/usr/bin/env python3
"""T-0243, second round: what the ten Settings pages go on saying, or go on being ready to do, once it is no longer so.

The pages are loaded for real in one sealed window; every tool they ask is a stand-in (those of test_t0243_pages3_shown.py).
  meter        Health asks for the live meter while it is on screen, and lets go: another page, a closed window
  restore      Backup: nothing stands ready on a list of backups that could not be read, and nothing is ready again after it
  roll back    the same for a checked roll back when the restore points cannot be listed any more
  pulled out   Backup: a drive that is pulled out while the page is open, and a closed one is not opened again to look
  guard        Permissions: a record of another shape, or with holes, is one that cannot be read
  midnight     "today" and "yesterday" on every page that says them, one day on; when shown again; and with the clock's minute
  format       Drives: the name typed to confirm does not survive a failed read
  heard        media-io.py: one impossible line costs that line; several artists read as words
midnight and format are run by test_t0243_repairs_clock.py, in a window of their own: all in one took too long for a runner on a busy machine.
The day is moved by the page's own clock, never waited for, so neither the hour nor the speed of the machine matters.
Usage: python3 -I -B tests/test_t0243_repairs.py [the quickshell folder]
"""
import fcntl, importlib.util, json, os, pathlib, shutil, subprocess, sys, time

spec = importlib.util.spec_from_file_location("t0243_shown", pathlib.Path(__file__).resolve().with_name("test_t0243_pages3_shown.py"))
H = importlib.util.module_from_spec(spec)
spec.loader.exec_module(H)
RUN, QS, ok = H.RUN, H.QS, H.ok
PROBE = "qs-probe-t0243b.qml"

PROBE_QML = r"""import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    id: root
    property var steps: JSON.parse(Quickshell.env("T_STEPS"))
    property int at: -1
    property int waited: 0
    property int calm: 0
    property alias win: win
    property var pages: []
    function walk(it, out) {
        if (!it || it.visible === false || it.opacity === 0) return;
        if (typeof it.text === "string" && it.text !== "") out.push(it.text);
        for (var i = 0; i < it.children.length; ++i) walk(it.children[i], out);
    }
    function run(code) { return new Function("root", "page", "Sys", "UsbWatch", code)(root, ld.item, Sys, UsbWatch); }
    function next() {
        root.at++;
        if (root.at >= root.steps.length) { console.log("ALLDONE"); Qt.quit(); return; }
        sh.command = ["/bin/sh", "-c", root.steps[root.at].sh || ":"];
        sh.running = true;
    }
    Process {
        id: sh
        onExited: {
            var s = root.steps[root.at];
            root.waited = 0; root.calm = 0;
            if (s.page) ld.setSource(Qt.resolvedUrl(s.page), {});
            try { if (s.js) root.run(s.js); } catch (e) { console.log("STEPERR\u001f" + s.name + "\u001f" + e); }
            look.restart();
        }
    }
    Timer {
        id: look
        interval: 250; repeat: true
        onTriggered: {
            root.waited++;
            var s = root.steps[root.at], out = [], is = true;
            // the page's clock goes on by itself each minute: the moment a step is about is set anew before each look
            try { if (s.hold) root.run(s.hold); } catch (e) { console.log("STEPERR\u001f" + s.name + "\u001f" + e); }
            if (ld.status === Loader.Ready) root.walk(ld.item, out);
            var all = out.join("\n");
            try { if (s.is) is = root.run("return (" + s.is + ")") === true; } catch (e) { is = false; }
            var right = is && out.length > 0 && s.want.every(function (w) { return all.indexOf(w) >= 0; }) && s.never.every(function (w) { return all.indexOf(w) < 0; });
            root.calm = right ? root.calm + 1 : 0;
            if ((root.calm < 3 || root.waited < s.least) && root.waited < s.most) return;
            look.stop();
            console.log("SHOWN\u001f" + root.at + "\u001f" + (right ? 1 : 0) + "\u001f" + is + "\u001f" + out.join("\u001f").replace(/\n/g, " "));
            root.next();
        }
    }
    FloatingWindow {
        id: win
        visible: true; implicitWidth: 1100; implicitHeight: 2600
        Loader { id: ld; width: 1100; height: 2600 }
        Repeater {
            model: root.pages
            delegate: Loader { required property string modelData; width: 1100; height: 900; opacity: 0; source: Qt.resolvedUrl(modelData); onLoaded: root.held = root.held.concat([item]) }
        }
    }
    // a window of its own, so that this one going away does not end the program
    FloatingWindow { visible: true; implicitWidth: 40; implicitHeight: 40 }
    property var held: []
    Timer { interval: 700; running: true; onTriggered: root.next() }
}
"""

STEPS = []
PATIENCE = int(os.environ.get("T0243_PATIENCE", "160"))      # looks, four a second, before a page that never gets there is judged as it is


def step(name, page=None, sh="", js="", want=(), never=(), is_="", least=0, most=PATIENCE, hold=""):
    STEPS.append({"name": name, "page": page, "sh": sh, "js": js, "want": list(want), "never": list(never), "is": is_, "least": least, "most": most, "hold": hold})


def over(tool, script):
    """From now on `tool` first runs this; what it does not answer goes to the usual stand-in."""
    f = RUN / "keep" / ("%s-%d" % (tool, len(STEPS)))
    f.parent.mkdir(exist_ok=True)
    f.write_text(script + "\n")
    return 'cp "%s" "%s/over/%s"; ' % (f, RUN, tool)


def back(tool):
    return '/usr/bin/rm -f "%s/over/%s"; ' % (RUN, tool)


def say(value):
    f = RUN / "keep" / ("answer-%d" % len(list((RUN / "keep").glob("answer-*"))))
    f.write_text(json.dumps(value) + "\n")
    return 'cat "%s"; exit 0' % f


def clock(event, days=0):
    """The page's clock stands at this moment, or at the same hour some days on."""
    t = time.localtime(event)
    return "page.nowMs = %d;" % (time.mktime((t.tm_year, t.tm_mon, t.tm_mday + days, t.tm_hour, t.tm_min, t.tm_sec, 0, 0, -1)) * 1000 + 999)


METERED, SILENT = "Sys.ambientVitals === true", "Sys.ambientVitals === false"


def meter():
    step("Health asks for the meter", "SetPageHealth.qml", is_=METERED)
    step("Health, then another page: the meter is let go", "SetPageCalculator.qml", is_=SILENT)
    step("Health once more", "SetPageHealth.qml", js="Sys.ambientVitals = false;", is_=METERED)
    step("Health after Health: the one that leaves does not take the meter from the one that came", "SetPageHealth.qml", js="", is_=METERED, least=8)
    step("Health in a window that closes: the meter is let go", js="root.win.visible = false;", is_="!root.win.visible && " + SILENT)
    step("and stays so when the hidden page is unloaded", "SetPageCalculator.qml", is_=SILENT)
    step("the window is shown again", js="root.win.visible = true;", is_=SILENT)


def backup():
    vers = ["20261222-020000", "20261224-020000"]
    listed = say({"source": "Desk", "machine": "me", "sets": {"home": {"snapshots": vers, "latest": vers[-1], "held": []}}, "others": [], "own_missing": False})
    plan = say({"ok": True, "what": "home", "source": "Desk", "machine": "me", "snapshot": vers[-1], "in_place": False, "folder": "/x/Restored", "needs_yes": False,
                "counts": {"created": 2, "replaced": 0, "newer": 0}, "changes": [{"path": "one-file.txt", "kind": "created"}, {"path": "b.txt", "kind": "created"}]})
    status = lambda near: say({"targets": [{"name": "Desk", "label": "Desk", "path": "", "reachable": near, "fstype": "ext4" if near else "", "mode": "history", "why": "" if near else "no drive labelled Desk is plugged in"}],
                               "last_run": None, "runs": [], "days": [], "schedule": {"enabled": True, "active": True, "next": ""}, "undo": None})
    tool = lambda ls, st=status(True), pv=plan: 'case " $* " in *" restore "*) %s;; *" list "*) %s;; *" status "*) %s;; esac' % (pv, ls, st)
    good = tool(listed)
    ready, gone = ["Preview restoring home", "one-file.txt"], ["Preview restoring", "Restore home", "one-file.txt", "Newest first"]
    step("Backup: a restore can be previewed", "SetPageBackup.qml", sh=over("nyxus-backup", good), want=["Preview restoring home"])
    lost = [("no word", tool("exit 0")), ("no list", tool("echo '<html>404</html>'; exit 0")), ("null", tool("echo null; exit 0")), ("an answer without backups", tool("echo '{}'; exit 0")),
            ("an error", tool(say({"error": "no reachable target (plug the drive in, or pass --from DIR)"}))), ("no status", tool(listed, "exit 1"))]
    for what, script in lost:
        step("Backup, %s: first the preview" % what, js="page.bkLook();", want=ready, is_="page.bkPreviewed")
        step("Backup, %s: no version, no preview, no Restore" % what, sh=over("nyxus-backup", script), js="page.reshown();", want=["Backups could not be read"], never=gone, is_="!page.bkPreviewed")
        step("Backup, %s: and none by hand" % what, js="page.bkRestore(); page.bkLook();", want=["Backups could not be read"], never=gone, is_="!page.bkPreviewed && !page.bkRestoreJob.busy")
        step("Backup, %s: read again, a preview is asked for first" % what, sh=over("nyxus-backup", good), js="page.reshown();", want=["Preview restoring home", "Preview first"], never=["one-file.txt"], is_="!page.bkPreviewed")
    late = tool("exit 0", pv='sleep 1; touch "%s/late"; %s' % (RUN, plan))
    step("Backup: the list is lost while a preview is on its way", sh=over("nyxus-backup", late), js="page.bkLook(); page.reshown();", want=["Backups could not be read"], never=gone, is_="!page.bkPreviewed", least=12)
    step("Backup: and it is not taken up when the list is back", sh='while [ ! -e "%s/late" ]; do sleep 0.1; done; ' % RUN + over("nyxus-backup", good), js="page.reshown();", want=["Preview restoring home"], never=["one-file.txt"], least=8)
    # the drive
    step("Backup: the drive is in", js="page.bkLook(); UsbWatch.refresh();", want=["all in reach", "plugged in (ext4)", "one-file.txt"])
    one = json.loads(H.answers()["lsblk"][0][1])
    one["blockdevices"] = one["blockdevices"][:1]
    step("Backup: the drive is pulled out", sh='echo PULLED >> "%s/calls"; ' % RUN + over("lsblk", say(one)) + over("nyxus-backup", tool(listed, status(False))), js="UsbWatch.refresh();",
         want=["Not here", "0 in reach now", "Backups could not be read"], never=["all in reach", "plugged in (ext4)"] + gone)
    step("Backup: the drive is back", sh='echo BACK >> "%s/calls"; ' % RUN + back("lsblk") + over("nyxus-backup", good), js="UsbWatch.refresh();", want=["all in reach", "plugged in (ext4)", "Preview restoring home"], never=["one-file.txt"])
    # the restore points
    snaps = lambda t=H.NOW - 3600: say({"ok": True, "readable": True, "grubBtrfs": False, "latest": 7, "snapshots": [{"num": n, "type": "single", "date": time.strftime("%Y-%m-%d %H:%M", time.localtime(t)), "description": "point-%d" % n,
                                       "cleanup": "number", "important": False, "pre": 0, "path": "/x", "browsable": False, "bootable": False} for n in (7, 6)]})
    py = lambda ans: 'case "$*" in *snapshots-list*) %s;; esac' % ans
    checked = "page.rbMode = 'rollback'; page.rbPlan = { pre: 6, post: 7, label: 'x', when: '', files: 1, package_count: 0, packages: [] }; page.rbHead = 'Rolling back would put';"
    step("Backup: a checked roll back stands ready", sh=over("python3", py(snaps())), js="page.reshown();", want=["2 restore points on this disk"])
    step("Backup: … with its button", js=checked, want=["Roll back now"])
    step("Backup: the restore points cannot be listed any more", sh=over("python3", py("echo '<html>'; exit 1")), js="page.reshown();", want=["Restore points could not be listed"], never=["Roll back now"])
    step("Backup: listed again, the roll back is checked again first", sh=over("python3", py(snaps())), js="page.reshown();", want=["2 restore points on this disk"], never=["Roll back now", "Rolling back would put"], is_="page.rbPlan === null")
    midnight("SetPageBackup.qml", H.NOW - 3600, first="Today", more="page.nights.length === 14 && page.nights[13].today")
    step("Backup: how long ago the last run was goes on with the clock", js="page.bkLastRun = { when: new Date(%d).toISOString(), ok: true, bytes: 1 };" % (H.NOW * 1000), hold=clock(H.NOW + 600), is_="page.bkLastAge === 10")
    step("Backup: … an hour on", hold=clock(H.NOW + 4200), is_="page.bkLastAge === 70")


def guard():
    file = '"%s/home/.local/state/nyxus/permguard.json"' % RUN
    base = json.loads(H.answers()["nyxus-permguard"][0][1])

    def record(rec, name=None):
        kept = RUN / "keep" / ("rec-%d" % len(list((RUN / "keep").glob("rec-*"))))
        kept.write_text(json.dumps(rec))
        tool = dict(base, seen=rec.get("seen") if isinstance(rec, dict) and rec.get("seen") is not None else {})
        tool["config"] = dict(base["config"], mic={"deny": ["shutapp"]})
        return '/usr/bin/cp "%s" %s; ' % (kept, file) + over("nyxus-permguard", say(tool))
    ev = {"t": int(H.NOW - 3600), "what": "muted", "kind": "mic", "app": "Chatter", "detail": ""}
    seen = {"mic": {"Chatter": {"first": int(H.NOW - 9e5), "last": int(H.NOW - 9e3), "count": 1200, "ids": ["chatter"]}}, "camera": {}, "screen": {}}
    bad = "The permission guard's own record cannot be read"
    step("Permissions: nothing was blocked", "SetPagePermissions.qml", sh=record({"seen": {}, "events": []}), want=["Nothing blocked yet", "shutapp", "Switched off before it asked"], never=[bad])
    for what, rec in (("two wrong shapes", {"seen": [], "events": {}}), ("events of the wrong shape", {"seen": seen, "events": {}}), ("a hole among the events", {"seen": seen, "events": [None, ev]}), ("an app without its entry", {"seen": {"mic": {"Chatter": None}}, "events": [ev]}),
                      ("a device without its apps", {"seen": {"mic": None}, "events": []}), ("a list", [1, 2]), ("null", None)):
        step("Permissions, %s: it could not be read" % what, sh=record(rec), js="page.reshown();", want=[bad, "What was blocked is not known", "Which apps have used the camera is not known", "shutapp"],
             never=["Nothing blocked yet", "No app has used", "Switched off before it asked", "Stopped by the guard"])
    step("Permissions: a whole record is shown again", sh=record({"seen": seen, "events": [ev]}), js="page.reshown();", want=["Chatter · microphone muted", "1,200 times since", "Stopped by the guard"], never=[bad])
    midnight("SetPagePermissions.qml", H.NOW - 3600, more="page.stopDays[13].n === 1", then="page.stopDays[12].n === 1 && page.stopDays[13].n === 0")


def midnight(page, event, first="", more="true", then="true"):
    """The page is up and holds something of the time `event`: an hour later, a day later, and shown again."""
    name = page[7:-4]
    word = [first] if first else []
    step(name + ": on the day itself", hold=clock(event), want=word, never=["Yesterday"], is_=more)
    step(name + ": a day on it was yesterday", hold=clock(event, 1), want=["Yesterday"], never=word and [first + " "], is_=then)
    step(name + ": two days on it has its date", hold=clock(event, 2), never=["Yesterday"] + (word and [first + " "]))
    step(name + ": shown again it speaks from now", js="page.reshown();", is_="page.nowMs >= %d && page.nowMs <= Date.now() + 1000" % (H.NOW * 1000))


def days():
    at = H.NOW - 3600
    ago = lambda k: say({"ok": True, "flatpakError": "", "lastFullUpgrade": 0, "events": [{"ts": int(at), "kind": "installed", "name": "standin-new", "from": "", "to": "1-1", "source": "pacman"}] * k})
    step("Store search is up", "SetPageStoreSearch.qml", sh=over("python3", 'case "$*" in *"store-io.py history"*) %s;; esac' % ago(1200)), want=["standin-new", "1,200"])
    midnight("SetPageStoreSearch.qml", at, more="page.pastDays[13].n === 1200", then="page.pastDays[12].n === 1200 && page.pastDays[13].n === 0")
    step("Calculator is up", "SetPageCalculator.qml", sh=back("python3") + '/usr/bin/cp "%s/fix/0" "%s/home/.local/state/nyxus/calculator.json"' % (RUN, RUN), want=["12 + 30"])
    midnight("SetPageCalculator.qml", at, more="page.sumsToday === 1", then="page.sumsToday === 0 && page.sumDays[12].n === 1")
    lp = "%s nyx 1024 " % "Desk_Laser-7" + time.strftime("%a %b %d %H:%M:%S %Y", time.localtime(at))
    step("Printers is up", "SetPagePrinters.qml", sh=over("lpstat", 'case "$*" in "-W completed -o"|-o) echo "%s"; exit 0;; esac' % lp), want=["Desk Laser"], is_="page.sent.length === 1")
    midnight("SetPagePrinters.qml", at, more="page.sentDays[13].n === 1", then="page.sentDays[12].n === 1 && page.sentDays[13].n === 0")
    heard = lambda title: say({"ok": True, "none": False, "total": 60000, "since": int(at), "sinceDays": 0, "days": [{"dom": 1 + i, "n": int(i == 13), "secs": 200 * int(i == 13)} for i in range(14)],
                               "rows": [{"t": int(at), "title": title, "artist": "Nobody", "secs": 200, "art": ""}], "top": None})
    ask = lambda title: over("python3", 'case "$*" in *media-io.py*) %s;; esac' % heard(title))
    step("Media: many songs are grouped", "SetPageMedia.qml", sh=ask("First Song"), want=["First Song", "60,000 songs in all"])
    step("Media: on the day itself", hold=clock(at), never=["Yesterday"], want=["First Song"])
    step("Media: a day on it was yesterday, and the days are counted anew", sh=ask("Second Song"), js=clock(at, 1), hold=clock(at, 1), want=["Yesterday", "Second Song"])
    fc = RUN / "keep" / "forecast.json"
    day = lambda k: time.strftime("%Y-%m-%d", time.localtime(H.NOW + k * 86400))
    fc.write_text(json.dumps({"v": 1, "ok": True, "at": int(H.NOW), "place": "Standin", "units": "metric", "now": {"temp": 5, "text": "Clear", "kind": "clear", "day": True}, "hours": [],
                              "days": [{"date": day(k), "hi": 9, "lo": 1, "kind": "clear", "text": "Clear", "pop": 0} for k in range(4)]}))
    step("Weather: a new copy", "SetPageWeather.qml", sh=back("python3") + '/usr/bin/cp "%s" "%s/home/.cache/nyxus/forecast.json"' % (fc, RUN), never=["This forecast is an old copy"], is_="page.wxHas && !page.wx.stale")
    step("Weather: two days on it is an old one, and its first day is not today's", hold=clock(H.NOW, 2), want=["This forecast is an old copy"], is_="page.wx.stale && page.wx.days.length === 2")
    step("Health is up", "SetPageHealth.qml", want=["In good health", "checked at"])
    step("Health: the checks of the day", hold=clock(at), js="page.past = [{ t: %d, ok: true, fails: 0, warns: 0 }]; page.pastState = 'ok';" % (at * 1000), is_="page.pastDays[13].n === 1")
    step("Health: a day on they are of the day before, and so is the last look", hold=clock(H.NOW, 1), is_="page.pastDays[13].n === 0 && page.pastCount === 1 && page.headlineCaption().indexOf(Qt.formatDate(new Date(page.doctorAt), 'MMM d')) > 0")
    step("USB is up", "SetPageUsb.qml", js="", want=["Desk"])
    step("USB: just plugged in", js="page.gearAt = %d;" % (H.NOW * 1000), hold=clock(H.NOW), is_="page.sinceWord(30000) === 'just plugged in'")
    step("USB: two hours on it is not any more", hold=clock(H.NOW + 7200), is_="page.sinceWord(30000) === 'connected for 2 h'")


def minute():
    """The clock itself: every page is told the time is long past, and none is shown again. The next minute has to put it right."""
    names = ["SetPage%s.qml" % n for n in ("StoreSearch", "Calculator", "Media", "Weather", "Backup", "Usb", "Printers", "Permissions", "Health")]
    step("nine pages are up", "SetPageDrives.qml", js="root.pages = %s;" % json.dumps(names), is_="root.held.length === 9", most=400)
    step("within a minute each page has the time right by itself", js="root.held.forEach(function (p) { p.nowMs = 1; });", is_="root.held.length === 9 && root.held.every(function (p) { return p.nowMs > %d; })" % (H.NOW * 1000), most=400)
    step("they are let go", js="root.pages = []; root.held = [];")


def drives():
    plan = {"ok": True, "eligible": True, "reasons": [], "erase": [], "confirmWord": "sda", "disk": {"name": "sda", "path": "/dev/sda", "model": "Portable", "sizeText": "2.0 TB"}}
    py = over("python3", 'case "$*" in *disk-format-plan*) %s;; *disk-format*) echo "FORMAT $*" >> "%s/calls"; exit 1;; esac' % (say(plan), RUN))
    find = "page.disks.filter(function (d) { return d.name === 'sda'; })"
    step("Drives is up", "SetPageDrives.qml", sh=py + back("lsblk"), is_=find + ".length === 1")
    step("Drives: the form is open", js="page.openFormat(%s[0]);" % find, want=["Type sda to confirm"])
    step("Drives: the name is typed", js="page.fmtConfirm = 'sda';", is_="page.confirmMatches")
    step("Drives: the list fails", sh=over("lsblk", "echo '<html>'; exit 1"), js="page.reload();", want=["Drives cannot be read"], is_="!page.confirmMatches")
    step("Drives: the list is back, and the name has to be typed again", sh=back("lsblk"), js="page.reload();", want=["Type sda to confirm"], is_="!page.failed && page.fmtConfirm === '' && !page.confirmMatches")


def helper():
    """media-io.py heard, as Settings asks it."""
    home = RUN / "music"
    data = home / ".local/share/nyxus/media"
    data.mkdir(parents=True)
    t = int(time.mktime(time.localtime(H.NOW)[:3] + (0, 0, 1, 0, 0, -1)))
    good = [json.dumps({"t": t, "path": "/m/a.mp3", "secs": 200}), json.dumps({"t": t, "path": "/m/b.mp3", "secs": 100})]
    (data / "library.json").write_text(json.dumps({"/m/a.mp3": {"title": ["One", "Two"], "artist": ["Ann", "Ben"], "art": ["x"]}, "/m/b.mp3": {"title": "Plain", "artist": "Cy", "art": "\0"}}))
    odd = {"a time in thousandths": '{"t": %d, "path": "/m/a.mp3", "secs": 5}' % (t * 1000), "a time past all": '{"t": 1e300, "path": "/m/a.mp3", "secs": 5}', "a time without end": '{"t": Infinity, "path": "/m/a.mp3", "secs": 5}',
           "a time in the year 5000": '{"t": 95617584000, "path": "/m/a.mp3", "secs": 5}', "a length without end": '{"t": %d, "path": "/m/a.mp3", "secs": Infinity}' % t, "a length past all": '{"t": %d, "path": "/m/a.mp3", "secs": 1e300}' % t, "no number": '{"t": NaN, "path": "/m/a.mp3", "secs": 5}'}
    for what, line in list(odd.items()) + [("nothing odd", None)]:
        (data / "history.jsonl").write_text("\n".join(good[:1] + ([line] if line else []) + good[1:]) + "\n")
        p = subprocess.run([sys.executable, "-B", str(QS / "media-io.py"), "heard", "24"], capture_output=True, text=True, env={"HOME": str(home), "PATH": "/usr/bin", "LANG": "C.UTF-8", "PYTHONDONTWRITEBYTECODE": "1"})
        try:
            d = json.loads(p.stdout)
        except ValueError:
            d = {}
        ok(p.returncode == 0 and d.get("total") == 2 and len(d.get("rows", [])) == 2 and sum(x["secs"] for x in d["days"]) == 300, "heard, %s: the two good lines are counted, no more" % what, (p.stdout[-200:] + p.stderr[-300:]))
    rows = {r["title"]: r["artist"] for r in d.get("rows", [])}
    ok(rows == {"One, Two": "Ann, Ben", "Plain": "Cy"}, "heard: several titles or artists read as words", str(rows))


def main(parts, name="test_t0243_repairs"):
    tree = RUN / "tree"
    tree.mkdir()
    subprocess.run("tar --exclude=.git --exclude=.claude --exclude='*.bak*' -cf - . | tar -C '%s' -xf -" % tree, shell=True, cwd=QS, check=True)
    (tree / PROBE).write_text(PROBE_QML)
    home, bins = H.stand_ins(RUN)
    (RUN / "over").mkdir()
    (RUN / "keep").mkdir()
    (bins / "systemd-run").write_text("#!/bin/sh\nexit 1\n")
    for f in bins.iterdir():                                    # what `over` put down answers first, and every call is written down
        if f.name == "cp":
            f.unlink()                                          # here the kept files are changed by name, not with the state
            continue
        first, rest = f.read_text().split("\n", 1)
        f.write_text('%s\necho "%s $*" >> "%s/calls"\n[ -f "%s/over/%s" ] && . "%s/over/%s"\n%s' % (first, f.name, RUN, RUN, f.name, RUN, f.name, rest))
        f.chmod(0o755)
    (RUN / "now").write_text("good\n")
    for i, rel in enumerate((".local/state/nyxus/calculator.json", ".cache/nyxus/forecast.json", ".local/state/nyxus/permguard.json")):
        shutil.copy(RUN / "fix" / str(i), home / rel)
    for part in parts:
        if part is not helper:
            part()
    r = RUN / "x"
    r.mkdir()
    r.chmod(0o700)
    env = {"LANG": "en_US.UTF-8", "QML_XHR_ALLOW_FILE_READ": "1", "PATH": str(bins) + ":/usr/bin", "HOME": str(home), "XDG_RUNTIME_DIR": str(r), "PYTHONDONTWRITEBYTECODE": "1",
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0243-bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0243-bus",
           "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland", "NYXUS_BIN_DIR": str(bins), "T_STEPS": json.dumps(STEPS)}
    lockp = pathlib.Path(os.environ.get("NYX_HEAVY_LOCK", str(pathlib.Path.home() / ".nyx-test" / "heavy.lock")))
    lockp.parent.mkdir(parents=True, exist_ok=True)
    with open(lockp, "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        p = subprocess.run(["timeout", "-k", "5", os.environ.get("T0243_LIMIT", "280"), H.real("cage"), "--", H.real("qs"), "-p", str(tree / PROBE)], env=env, capture_output=True, text=True)
    log = p.stdout + p.stderr
    if os.environ.get("T0243_KEEP"):
        pathlib.Path(os.environ["T0243_KEEP"]).write_text(log)
    got = {}
    for line in log.splitlines():
        if "SHOWN\u001f" in line:
            f = line.split("\u001f")
            got[int(f[1])] = f[2:]
    ok(bool(got), "a window was drawn and the pages spoke", log[-900:])
    for i, s in enumerate(STEPS):
        f = got.get(i)
        text = "\n".join(f[2:]) if f else ""
        ok(bool(f) and f[0] == "1", s["name"], "no look was taken" if not f else "missing: %s · wrongly there: %s · %s is %s" % ([w for w in s["want"] if w not in text], [w for w in s["never"] if w in text], s["is"] or "-", f[1]))
    ok("ALLDONE" in log, "all %d looks were taken" % len(STEPS))
    broke = [ln for ln in log.splitlines() if "SetPage" in ln and ("TypeError" in ln or "ReferenceError" in ln)]
    ok(not broke, "no page tripped over an answer", "\n         ".join(broke[:6]))
    calls = (RUN / "calls").read_text().splitlines()
    ok(not [c for c in calls if c.startswith("systemd-run") or c.startswith("FORMAT") or "restore" in c and "--progress" in c], "nothing was restored and nothing was formatted", str(calls[-5:]))
    out = calls[calls.index("PULLED"):calls.index("BACK")] if "PULLED" in calls and "BACK" in calls else None
    ok(backup not in parts or out is not None and any("nyxus-backup status" in c for c in out) and not any("nyxus-backup list" in c for c in out), "with no place in reach only `status` is asked, which opens no drive", str(out))
    if helper in parts:
        helper()
    print(name + ": " + ("PASS" if not H.BAD else "FAIL %d" % len(H.BAD)))
    return 1 if H.BAD else 0


if __name__ == "__main__":
    try:
        rc = main((meter, backup, guard, helper))
    finally:
        shutil.rmtree(RUN, ignore_errors=True)
    sys.exit(rc)
