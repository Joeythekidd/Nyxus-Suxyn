#!/usr/bin/env python3
"""T-0244 repair: what the sixteen small Settings pages say when an answer is cut, garbled, late or gone.

    python3 tests/test_t0244_pages4_truth.py [the quickshell folder]

The REAL pages, one after the other in one headless shell. Every tool they ask is a stand-in here whose answer is changed
between two looks (whole, cut short, any other text, nothing, an error, one that comes late, one that never comes), and "the Settings window is shown again" is the
page's own `reshown()`. Judged: the words on the page, the page's own values, and what the stand-ins were asked to do.
Nothing real is asked or changed: own HOME, own runtime folder, no session bus, no system bus, no screen.
Each step waits until every reader of the page has finished, never for a fixed time. Red on 1dc26036, check by check.
"""
import fcntl, json, os, pathlib, shutil, subprocess, sys, tempfile

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
BASE = pathlib.Path(os.environ.get("NYX_TEST_TMP", pathlib.Path.home() / ".nyx-test" / "tmp"))
BASE.mkdir(parents=True, exist_ok=True)
RUN = pathlib.Path(tempfile.mkdtemp(prefix="t0244t-", dir=BASE))
LONGEST = float(os.environ.get("NYX_T0244_WAIT", "25"))      # seconds a step may wait for its page; a pass never needs it
H, ST, BIN = RUN / "h", RUN / "st", RUN / "bin"


def real(tool):
    """The program itself: under scripts/run-tests.sh the first `qs` and `cage` on PATH only print TRIPWIRE."""
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep) + ["/usr/bin"]:
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
                return p
        except OSError:
            pass
    return None


PROBE = r"""import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    FloatingWindow {
        id: w
        visible: true; implicitWidth: 1100; implicitHeight: 3200
        property var steps: []
        property int i: -1
        property int calm: 0
        property int waited: 0
        property bool acted: false
        property string page: ""
        readonly property var p: ld.item
        Loader { id: ld; width: 1100; height: 3200 }
        FileView { id: asked; path: Quickshell.env("ST") + "/calls"; blockLoading: true; blockAllReads: true }
        function saw(words) { asked.reload(); return String(asked.text()).indexOf(words) >= 0; }
        FileView { id: plan; path: Quickshell.env("ST") + "/steps.json"; blockLoading: true }
        function kids(it, f) {
            if (!it) return;
            f(it);
            var c = it.children || [];
            for (var k = 0; k < c.length; ++k) w.kids(c[k], f);
        }
        function texts() {
            var out = [];
            (function walk(it) {
                if (!it || it.visible === false || it.opacity === 0) return;
                if (typeof it.text === "string" && it.text !== "") out.push(it.text);
                for (var k = 0; k < it.children.length; ++k) walk(it.children[k]);
            })(ld.item);
            return out;
        }
        // a reader or a writer of the page still at work, or a change on its way to the settings file
        function busy() {
            if (!ld.item || SettingsStore.dirty) return true;
            var n = 0;
            w.kids(ld.item, function (it) {
                var r = it.resources || [];
                for (var k = 0; k < r.length; ++k) if (r[k] && r[k].command !== undefined && r[k].running === true) n++;
            });
            return n > 0;
        }
        function row(title) {
            var hit = null;
            w.kids(ld.item, function (it) { if (!hit && it.isSetRow === true && it.title === title && it.visible) hit = it; });
            return hit;
        }
        function said(title) { var r = w.row(title); return r ? { sub: r.sub, value: r.valueText, chip: r.chip } : null; }
        function sw(title) {
            var hit = null;
            w.kids(w.row(title), function (it) { if (!hit && it.toggled !== undefined && it.checked !== undefined && it.activate !== undefined) hit = it; });
            return hit;
        }
        function hero() { var hit = null; w.kids(ld.item, function (it) { if (!hit && it.artState !== undefined && it.reads !== undefined) hit = it; }); return hit; }
        function read(label) { var h = w.hero(), r = h ? h.reads : []; for (var k = 0; k < r.length; ++k) if (r[k].label === label) return r[k].value; return null; }
        function ev(code) { try { return eval(code); } catch (e) { return "JSERR " + e; } }
        function next() {
            w.i++; w.calm = 0; w.waited = 0; w.acted = false;
            if (w.i >= w.steps.length) { console.log("ALLDONE"); Qt.quit(); return; }
            var s = w.steps[w.i];
            setup.command = ["/usr/bin/bash", "-c", (s.sh || "true") + "; echo '== " + s.n + "' >> $ST/calls"];
            setup.running = true;
        }
        Process {
            id: setup
            onExited: {
                var s = w.steps[w.i];
                if (s.page) { ld.source = ""; ld.setSource(Qt.resolvedUrl("SetPage" + s.page + ".qml"), {}); }
                if (s.re && ld.item) ld.item.reshown();
                if (s.js) { var e = w.ev(s.js); if (String(e).indexOf("JSERR") === 0) console.log("JSERR " + s.n + " " + e); }
                w.acted = true;
            }
        }
        Timer {
            interval: 50; running: true; repeat: true
            onTriggered: {
                if (w.i < 0) { SettingsStore.enableHistory(); w.steps = JSON.parse(plan.text()); w.next(); return; }
                if (!w.acted) return;
                w.waited += interval;
                var s = w.steps[w.i], late = w.waited > LONGEST;
                if (ld.status === Loader.Error) { console.log("LOADFAIL " + s.n); w.next(); return; }
                w.calm = (!s.now && w.busy()) || (s.until && w.ev(s.until) !== true) ? 0 : w.calm + 1;
                if (w.calm < 8 && !late) return;
                console.log("STEP\u001f" + JSON.stringify({ n: s.n, late: late, texts: w.texts(), got: s.get ? w.ev(s.get) : null }));
                w.next();
            }
        }
    }
}
"""

STEPS, CHECKS = [], []


def step(name, page=None, st=None, sh="", **more):
    cmd = "".join("printf %%s '%s' > $ST/%s; " % (v, k) for k, v in (st or {}).items()) + (sh or "true")
    STEPS.append(dict(n=name, sh=cmd, **({"page": page} if page else {}), **more))


def check(name, what, test):
    CHECKS.append((name, what, test))


def shown(*words):
    return lambda s: all(any(w in t for t in s["texts"]) for w in words)


def hidden(*words):
    return lambda s: not any(w in t for t in s["texts"] for w in words)


# ── Reset first: the history file is damaged when the desktop starts, and nothing has been changed yet ────────────────
HIST = "$HOME/.local/state/nyxus/settings-history.json"
step("history cut", "Reset", until="SettingsStore.historyReady")
check("history cut", "Reset: a damaged change history is said", shown("The change history could not be read"))
check("history cut", 'Reset: and is not "No changes written down yet"', hidden("No changes written down yet"))
step("history closed", sh='printf "[]" > %s; chmod 000 %s' % (HIST, HIST), re=1)
check("history closed", "Reset: a history this page may not open is said too", shown("The change history could not be read"))
step("history empty", sh="chmod 600 %s" % HIST, re=1, until='w.texts().indexOf("No changes written down yet") >= 0')
check("history empty", "Reset: a real empty history is still simply empty", shown("No changes written down yet"))

# ── Language: nothing is applied over a set nobody read ───────────────────────────────────────────────────────────────
FR = "p.draftLang = 'fr_FR.UTF-8'; p.applyLocale()"
step("lang good", "Language", {"localectl": "ok"})
check("lang good", "Language: a whole answer is read", shown("In use"))
step("lang apply good", js=FR)
check("lang apply good", "Language: a change keeps every other LC_* as it was, one by one",
      lambda s: [a.split() for a in s["calls"] if "localectl set-locale" in a] == [
          "localectl set-locale LANG=fr_FR.UTF-8 LC_TIME=en_GB.UTF-8 LC_NUMERIC=de_DE.UTF-8 LC_MONETARY=en_GB.UTF-8 LC_MEASUREMENT=en_GB.UTF-8 LC_PAPER=en_GB.UTF-8".split()])
for mode, words in (("dead", "an error"), ("garbage", "any other text"), ("empty", "nothing at all"), ("cut", "half an answer")):
    step("lang " + mode, st={"localectl": mode}, re=1)
    check("lang " + mode, "Language: %s from localectl is a failed read" % words, shown("The system language could not be read"))
    check("lang " + mode, 'Language: ... and not "No system language is set"', hidden("No system language is set"))
    check("lang " + mode, "Language: ... and no word about formats nobody read", hidden("Same as language", "follow the language", "1,234,567.89"))
    step("lang apply " + mode, js=FR)
    check("lang apply " + mode, "Language: after %s nothing is applied, whatever is asked" % words, lambda s: not [a for a in s["calls"] if "set-locale" in a])
step("lang script dead", st={"localectl": "ok", "sh": "lang"}, re=1)
check("lang script dead", "Language: the whole reader dying is a failed read too", lambda s: shown("The system language could not be read")(s) and hidden("No system language is set")(s))
step("lang refused", st={"sh": "ok", "setlocale": "fail"}, re=1)
step("lang refused 2", js=FR)
check("lang refused 2", "Language: a refused change says why", shown("localectl: it broke"))
step("lang back", st={"setlocale": "ok"}, re=1)
check("lang back", "Language: and that is over when the page is read again", hidden("it broke"))

# ── Secure Boot ───────────────────────────────────────────────────────────────────────────────────────────────────────
WAIT = "w.hero() ? w.hero().artState.wait : 'no hero'"
step("sb on", "Secboot", {"sb": "on"}, get=WAIT)
check("sb on", "Secure Boot: a whole answer is on, with a security chip", lambda s: shown("Secure Boot is on", "A security chip is present")(s) and s["got"] is False)
for mode, words in (("cut", "one line of three"), ("dead", "an error"), ("garbage", "any other text")):
    step("sb " + mode, st={"sb": mode}, re=1, get=WAIT)
    check("sb " + mode, "Secure Boot: %s is a failed read" % words, shown("Could not be checked"))
    check("sb " + mode, "Secure Boot: ... with no fact about the chip", hidden("No security chip was found", "no chip for keys"))
    check("sb " + mode, "Secure Boot: ... and the neutral shield, not the one that is off", lambda s: s["got"] is True)

# ── Keyboard shortcuts ────────────────────────────────────────────────────────────────────────────────────────────────
step("keys good", "Shortcuts", {"binds": "ok"})
check("keys good", "Shortcuts: a read list is counted", shown("every key has one job"))
step("keys refused", js="p.startAdd(); p.edKey = 'Y'; p.edArg = 'foot'; p.commitEdit()")
check("keys refused", "Shortcuts: a refused save says why, in a row of its own", shown("Super + Q is already in use"))
step("keys dead", st={"binds": "dead"}, js="p.editing = false; p.reshown()")
check("keys dead", "Shortcuts: a list that is gone is not still counted", lambda s: shown("Could not read the shortcuts")(s) and hidden("every key has one job", "2 shortcuts", "Terminal")(s))
check("keys dead", 'Shortcuts: and yours are not "None yet"', hidden("None yet"))
step("keys save unread", js="p.saveList([])")
check("keys save unread", "Shortcuts: an unread list is never saved", lambda s: not [a for a in s["calls"] if "binds-save" in a])

# ── Accessibility ─────────────────────────────────────────────────────────────────────────────────────────────────────
MONO = "({ on: SettingsStore.boolValue('mono_audio', false), sw: w.sw('Mono audio') ? w.sw('Mono audio').checked : null, row: w.said('Mono audio') })"
step("access good", "Access", get=MONO)
step("mono broken", st={"mono": "fail"}, js="w.sw('Mono audio').activate()", get=MONO)
check("mono broken", "Mono audio: the tool fails, so the switch goes back", lambda s: s["got"]["on"] is False and s["got"]["sw"] is False)
check("mono broken", "Mono audio: and the row says it was not applied, and why", lambda s: "no output device to feed" in s["got"]["row"]["sub"] and s["got"]["row"]["chip"] == "Not applied")
step("mono broken, back", re=1, get=MONO)
check("mono broken, back", "Mono audio: after coming back nothing says it is on", lambda s: s["got"]["sw"] is False and s["got"]["row"]["sub"] == "Off · stereo sound")
step("mono works", st={"mono": "ok", "monolive": "on"}, js="w.sw('Mono audio').activate()", get=MONO)
check("mono works", "Mono audio: with a working tool it is on", lambda s: s["got"]["sw"] is True and s["got"]["row"]["sub"].startswith("On ·"))
step("mono stopped", st={"monolive": "off"}, re=1, get=MONO)
check("mono stopped", "Mono audio: switched on but not running is said, not called on", lambda s: not s["got"]["row"]["sub"].startswith("On ·") and s["got"]["row"]["chip"] == "Not applied")
step("apps contrast", st={"gsettings": "high-contrast"}, js="SettingsStore.setValue('high_contrast', true)", get="({ m: w.said('Reduce motion').sub, t: w.said('Text size').sub, c: w.said('High contrast').sub })")
check("apps contrast", "Accessibility: gsettings refusing High contrast is said in that row, and only there",
      lambda s: "did not answer" in s["got"]["c"] and "did not answer" not in s["got"]["m"] and "did not answer" not in s["got"]["t"])
step("apps size", st={"gsettings": "text-scaling-factor"}, js="SettingsStore.setValue('font_scale', 1.15)", get="({ m: w.said('Reduce motion').sub, t: w.said('Text size').sub })")
check("apps size", "Accessibility: ... and the text size in its own", lambda s: "did not answer" in s["got"]["t"] and "did not answer" not in s["got"]["m"])
step("filter broken", st={"gsettings": "ok", "shader": "fail"}, js="SettingsStore.setValue('colour_vision_filter', 'protanopia')", get="({ v: p.colourVision, sub: w.said('Colour filter').sub })")
check("filter broken", "Accessibility: a colour filter that did not go on is not called on", lambda s: s["got"]["v"] == "off" and "it broke" in s["got"]["sub"])
step("access dead", st={"shader": "ok", "sh": "access"}, js="p.reshown()", until="!p.probed || p.orcaBin !== ''")
check("access dead", "Accessibility: tools nobody could look for are said to be unread", shown("The tools could not be checked"))

# ── Notes ─────────────────────────────────────────────────────────────────────────────────────────────────────────────
step("notes good", "Notes", {"sh": "ok", "notes": "ok"}, js="p.reshown()", get="({ locked: w.said('diary'), cut: p.newestNotes.length })")
check("notes good", "Notes: a locked note says locked, not 0 words", lambda s: "locked" in s["got"]["locked"]["sub"] and "0 words" not in s["got"]["locked"]["sub"])
check("notes good", "Notes: a title cut at 70 characters ends in …", lambda s: "T" * 70 + "…" in s["texts"])
step("notes open", js="w.row('Shopping').activated()", until="Bus.notesOpen || w.saw('ipc call notes')")
check("notes open", "Notes: a row opens that note", lambda s: any("qs ipc call notes at /w/Shopping.md" in a for a in s["calls"]))
step("notes null", st={"notes": "null"}, re=1)
check("notes null", "Notes: an answer without a list is a failed read", lambda s: shown("Notes cannot be read")(s) and hidden("No notes yet")(s))

# ── Date & time ───────────────────────────────────────────────────────────────────────────────────────────────────────
CLOCK = "$HOME/.config/nyxus/clock.json"
step("time garbage", "Datetime", {"timedatectl": "garbage", "zones": "dead", "autotz": "dead"}, sh="rm -f %s" % CLOCK)
check("time garbage", 'Date & time: any other text is not "Set by hand"', lambda s: shown("Not readable")(s) and hidden("Set by hand")(s))
check("time garbage", "Date & time: nor the name of a zone", hidden("Traceback"))
check("time garbage", "Date & time: an automatic time zone tool that broke is not a missing one", shown("the tool is here but gave no answer"))
check("time garbage", "Date & time: the offset is written in minutes", lambda s: "5.5" not in str(s["texts"]) and shown("UTC+5:30")(s))
step("time empty", st={"timedatectl": "empty"}, re=1)
check("time empty", 'Date & time: nothing at all is not "Set by hand" either', lambda s: shown("Not readable")(s) and hidden("Set by hand")(s))
step("time back", st={"timedatectl": "ok", "zones": "ok", "autotz": "ok"}, re=1, get="p.zones.length")
check("time back", "Date & time: the list of zones is read again when the page is shown again", lambda s: s["got"] == 3 and hidden("could not be read")(s))
for name, body in (("empty", ""), ("null", "null"), ("a list", "[]"), ("a wrong log", '{"focusLog": 5}')):
    step("clock " + name, "Datetime", sh="printf %%s '%s' > %s" % (body, CLOCK), until="p.focusRead || p.focusFail")
    check("clock " + name, "Date & time: a focus record that is %s is said to be unread" % name, lambda s: shown("The focus record could not be read")(s) and hidden("No focus blocks")(s))

# ── Fonts ─────────────────────────────────────────────────────────────────────────────────────────────────────────────
step("fonts dead", "Fonts", {"fonts": "dead", "userfonts": "dead"}, get="w.read('Yours')")
check("fonts dead", "Fonts: your own fonts unread are not 0", lambda s: s["got"] == "—")
step("fonts back", st={"fonts": "ok", "userfonts": "ok"}, re=1, get="[w.read('Installed'), w.read('Yours')]")
check("fonts back", "Fonts: everything is read again when the page is shown again", lambda s: s["got"] == ["2", "0"] and hidden("could not be", "not readable")(s))
step("fonts garbage", st={"userfonts": "garbage"}, re=1, get="w.read('Yours')")
check("fonts garbage", 'Fonts: an answer without a list is not "No fonts added yet"', lambda s: s["got"] == "—" and hidden("No fonts added yet")(s))

# ── Rooms ─────────────────────────────────────────────────────────────────────────────────────────────────────────────
SHARD = "$HOME/.config/hypr/conf.d/nyxus-station.conf"
step("rooms", "Station", get="[p.roomsOn, Rooms.liveWs]")
check("rooms", "Rooms: with no workspace reported nobody is outside the rooms", lambda s: s["got"] == [True, 0] and hidden("Outside the rooms")(s))
step("rooms closed", "Station", sh='mkdir -p "${0%%/*}" $HOME/.config/hypr/conf.d; echo "bind = SUPER, C, exec, nyxus-house carry" > %s; chmod 000 %s' % (SHARD, SHARD), get="w.said('Carry')")
check("rooms closed", "Rooms: a key file that will not open is not a missing one", lambda s: "could not be read" in s["got"]["sub"] and s["got"]["chip"] != "Not installed")

# ── the same faults on the pages nobody named ─────────────────────────────────────────────────────────────────────────
step("share braces", "Screenshare", {"share": "{}"})
check("share braces", "Screen sharing: an empty answer says nothing about any part", lambda s: shown("Could not be checked")(s) and hidden("is not installed")(s))
DESK = "$HOME/.local/state/nyxus/sticky-desk.json"
for name, body in (("null", "null"), ("empty", ""), ("a list", "[]")):
    step("desk " + name, "Widgets", sh="printf %%s '%s' > %s" % (body, DESK), get="w.read('Placed')", until="p.deskFail")
    check("desk " + name, "Widgets: a notes file that is %s is not 0 notes" % name, lambda s: s["got"] == "—")
step("mouse good", "Mouse", {"hyprctl": "ok"})
check("mouse good", "Mouse: the mouse that is here is named", shown("demo optical mouse"))
for mode in ("dead", "null"):
    step("mouse " + mode, st={"hyprctl": mode}, re=1)
    check("mouse " + mode, "Mouse: and not after its list is gone (%s)" % mode, lambda s: shown("Mice cannot be read")(s) and hidden("demo optical mouse", "demo-optical-mouse")(s))
step("pointer good", "Cursor", {"hyprctl": "ok", "sh": "ok"}, sh="mkdir -p $HOME/.icons/demo/cursors", get="p.scanFailed")
check("pointer good", "Mouse pointer: a whole scan is counted", lambda s: s["got"] is False)
step("pointer empty", st={"sh": "cursors"}, re=1)
check("pointer empty", "Mouse pointer: a scan that brought nothing is not counted as none", shown("could not be counted"))

# ── shown again: the answer of the last look, one that comes late, and a reader that never ends ────────────────────────
# "held:x": the tool has its answer x already and gives it only when $ST/release is there; while $ST/stubborn is there it
# does not go when it is asked to. So a reading that began before the page was shown again always ends after it.
# "slow:x" is the same for the new question ($ST/release2): the late old answer comes in while the new one is still out.
def again(page, tools, hold, reading, fresh, lost, back, js="", get=None):
    """tools: {key: (the old answer, the new one)}; hold, fresh, lost, back: (what, test) or a list of them."""
    n = "again %s " % page
    many = lambda c: c if isinstance(c, list) else [c]
    step(n + "old", page, {k: v[0] for k, v in tools.items()}, sh="rm -f $ST/release $ST/release2 $ST/stubborn", get=get)
    step(n + "held", st={k: "held:" + v[0] for k, v in tools.items()}, sh="touch $ST/stubborn", js="p.reshown(); " + js, until=reading, now=1, get=get)
    step(n + "asked anew", st={k: "slow:" + v[1] for k, v in tools.items()}, js="p.reshown()", until=reading, now=1)
    step(n + "late", sh="touch $ST/release", until=" && ".join("w.saw('late %s.')" % k for k in tools), now=1, get=get)
    step(n + "new", sh="touch $ST/release2", get=get)
    step(n + "hangs", st={k: "held:" + v[0] for k, v in tools.items()}, sh="rm $ST/release $ST/release2", js="p.readLimit = 600; p.reshown()", get=get)
    step(n + "back", st={k: v[0] for k, v in tools.items()}, sh="rm $ST/stubborn; touch $ST/release", js="p.readLimit = 15000; p.reshown()", get=get)
    old, test = many(hold)[0]
    check(n + "late", old.split(":")[0] + ": an answer from before the page was shown again is not used when it comes", test)
    for at, checks in (("held", hold), ("new", fresh), ("hangs", lost), ("back", back)):
        for what, test in many(checks):
            check(n + at, what, test)


both = lambda *t: lambda s: all(x(s) for x in t)
again("Secboot", {"sb": ("on", "off")}, reading="w.texts().join().indexOf('Asking the firmware') >= 0", get=WAIT,
      hold=("Secure Boot: shown again, it is being asked, and the last look's On is gone", both(shown("Asking the firmware"), hidden("Secure Boot is on", "Verified start", "A security chip is present"), lambda s: s["got"] is True)),
      fresh=("Secure Boot: what is said is the new answer", both(shown("Secure Boot is off"), hidden("Secure Boot is on"))),
      lost=("Secure Boot: a reader that never ends is a failed read, not On", both(shown("Could not be checked"), hidden("Secure Boot is on", "Verified start", "Asking the firmware"))),
      back=("Secure Boot: and the next look can read again", shown("Secure Boot is on")))
again("Language", {"localectl": ("ok", "de")}, reading="w.texts().join().indexOf('Reading the system language') >= 0", js=FR,
      hold=[("Language: shown again, the old language is not stated while it is asked", both(shown("Reading the system language"), hidden("In use", "American English"))),
            ("Language: ... and nothing is applied over the old set", lambda s: not [a for a in s["calls"] if "set-locale" in a])],
      fresh=("Language: what is said is the new answer", both(shown("Deutsch"), hidden("American English"))),
      lost=("Language: a localectl that never ends is a failed read", both(shown("The system language could not be read"), hidden("In use"))),
      back=("Language: and the next look can read again", shown("In use")))
again("Shortcuts", {"binds": ("ok", "one")}, reading="w.texts().indexOf('Reading your shortcuts') >= 0", js="p.saveList([])", get="p.binds.length",
      hold=[("Shortcuts: shown again, the list is being read and nothing is claimed about it", both(shown("Reading your shortcuts"), hidden("every key has one job", "None yet"))),
            ("Shortcuts: ... and an old list is not saved, and that is said", both(shown("Your shortcuts are still being read"), lambda s: not [a for a in s["calls"] if "binds-save" in a]))],
      fresh=("Shortcuts: what is said is the new answer", lambda s: s["got"] == 1),
      lost=("Shortcuts: a reader that never ends is a failed read", both(shown("Shortcuts cannot be read"), hidden("every key has one job", "Terminal"))),
      back=("Shortcuts: and the next look can read again", lambda s: s["got"] == 2))
SWITCH = "(function (x) { return x && x.visible ? [x.checked, x.enabled] : null; })(w.sw('%s'))"
again("Datetime", {"timedatectl": ("ok", "off"), "autotz": ("ok", "on")}, reading="w.texts().join().indexOf('Reading') >= 0", get="({ ntp: %s, auto: %s })" % (SWITCH % "Set time automatically", SWITCH % "Automatic time zone"),
      hold=[("Date & time: shown again, neither the clock's nor the location's old state stands", hidden("Sets itself", "Synced", "nothing is reading your location")),
            ("Date & time: ... and no switch acts on it", lambda s: s["got"] == {"ntp": None, "auto": None})],
      fresh=("Date & time: what is said is the new answer", lambda s: s["got"] == {"ntp": [False, True], "auto": [True, True]} and hidden("Sets itself")(s)),
      lost=("Date & time: tools that never end are a failed read", both(shown("Not readable", "the tool is here but gave no answer"), hidden("Sets itself"))),
      back=("Date & time: and the next look can read again", lambda s: s["got"] == {"ntp": [True, True], "auto": [False, True]}))
again("Access", {"a11y": ("run1", "run0"), "monolive": ("on", "off")}, reading="p.toolsKnown === false && p.monoLive === ''", get="({ orca: %s, mono: w.said('Mono audio').sub })" % (SWITCH % "Screen reader"),
      hold=[("Accessibility: shown again, the screen reader's switch waits for its answer", lambda s: s["got"]["orca"] == [True, False]),
            ("Mono audio: shown again, it is not said to be on before the tool says so", lambda s: s["got"]["mono"] == "Checking…")],
      fresh=("Accessibility: what is said is the new answer", lambda s: s["got"]["orca"] == [False, True] and "still stereo" in s["got"]["mono"]),
      lost=("Accessibility: tools that never answer are said to be unread", lambda s: shown("The tools could not be checked")(s) and s["got"]["orca"] is None and "could not be read" in s["got"]["mono"]),
      back=("Accessibility: and the next look can read again", lambda s: s["got"]["orca"] == [True, True] and s["got"]["mono"].startswith("On ·")))
again("Screenshare", {"share": ("good", "missing")}, reading="w.texts().indexOf('Checking screen sharing') >= 0",
      hold=("Screen sharing: shown again, it is being checked and not said to be ready", both(shown("Checking screen sharing"), hidden("Ready to share", "Found"))),
      fresh=("Screen sharing: what is said is the new answer", both(shown("Sharing will not work yet"), hidden("Ready to share"))),
      lost=("Screen sharing: a check that never ends is a failed one", both(shown("Could not be checked"), hidden("Ready to share"))),
      back=("Screen sharing: and the next look can read again", shown("Ready to share")))
again("Reset", {"snaps": ("three", "one")}, reading="w.read('Restore points') === '—'", get="w.read('Restore points')",
      hold=("Reset: shown again, the old number of restore points does not stand", lambda s: s["got"] == "—"),
      fresh=("Reset: what is said is the new answer", lambda s: s["got"] == "1"),
      lost=("Reset: a count that never comes is not a number", both(lambda s: s["got"] == "—", shown("could not be counted"))),
      back=("Reset: and the next look can read again", lambda s: s["got"] == "3"))

# ── the stand-ins ─────────────────────────────────────────────────────────────────────────────────────────────────────
HEAD = """#!/usr/bin/bash
[ -e "$ST/stubborn" ] && trap '' TERM
g() { local v; v=$(/usr/bin/cat "$ST/$1" 2>/dev/null)
  case "$v" in held:*) while [ -d "$ST" ] && [ ! -e "$ST/release" ]; do /usr/bin/sleep 0.05; done; v=${v#held:}; echo "late $1." >> "$ST/calls";;
    slow:*) while [ -d "$ST" ] && [ ! -e "$ST/release2" ]; do /usr/bin/sleep 0.05; done; v=${v#slow:};; esac; printf %s "${v:-ok}"; }
echo "NAME $*" >> "$ST/calls"
no() { case "$1" in garbage) echo 'Traceback: boom'; exit 0;; empty) exit 0;; null) echo null; exit 0;; '{}') echo '{}'; exit 0;; *) echo "NAME: it broke" >&2; exit 1;; esac; }
"""
KEY = '{"chord":"%s","cid":"64:%s","mods":["SUPER"],"key":"%s","action":"%s","description":"%s","group":"Apps & commands","submap":"","user":"","dispatcher":"exec","arg":"","mouse":false,"locked":false,"release":false,"repeat":false,"observer":false}'
BINDS = '{"ok":true,"error":"","unread":"","version":"0.56.2","lua":false,"config":"~/.config/hypr/hyprland.conf","userFile":"~/user.conf","includeLine":"","linked":true,"binds":[%s,%s],"user":[],"conflicts":[],"actions":[]}' % (
    KEY % ("Super + Return", "return", "Return", "Run: foot", "Terminal"), KEY % ("Super + Q", "q", "Q", "killactive", "Close window"))
NOTE = '{"path":"/w/%s.md","name":"%s.md","book":"Notes","title":"%s","snippet":"","words":%d,"locked":%s,"mtime":%d}'
NOTES = "[%s]" % ",".join((NOTE % ("Shopping", "Shopping", "Shopping", 3, "false", 300), NOTE % ("long", "long", "T" * 70, 9, "false", 200), NOTE % ("diary", "diary", "diary", 0, "true", 100)))
TOOLS = {
    "localectl": """m=$(g localectl)
case "$1" in status) [ "$m" = de ] && { printf '%s\\n' '   System Locale: LANG=de_DE.UTF-8' '       VC Keymap: de'; exit 0; }; [ "$m" = ok ] || { [ "$m" = cut ] && { echo "   System Locale: LANG=en_US.UTF-8"; exit 0; }; no "$m"; }
  printf '%s\\n' '   System Locale: LANG=en_US.UTF-8' '                  LC_TIME=en_GB.UTF-8' '                  LC_NUMERIC=de_DE.UTF-8' '                  LC_PAPER=en_GB.UTF-8' '       VC Keymap: us' '      X11 Layout: us';;
set-locale) [ "$(g setlocale)" = ok ] || no dead;; esac""",
    "locale": "printf '%s\\n' C POSIX en_US.utf8 en_GB.utf8 de_DE.utf8 fr_FR.utf8",
    # the pages' own scripts run for real, except the one a step takes away (by a word only that script has)
    "sh": """m=$(g sh); case "$m $*" in "lang "*localectl*|"access "*orca_run*) exit 1;; "cursors "*/cursors*) exit 0;; esac
case "$*" in *SecureBoot-*) t=$(printf '\\t'); case "$(g sb)" in on) printf 'efi\\t1\\ntpm\\t1\\nsb\\t1\\n';; off) printf 'efi\\t1\\ntpm\\t1\\nsb\\t0\\n';; cut) printf 'efi\\t1\\n';; *) no "$(g sb)";; esac; exit 0;; esac
case "$*" in *orca_run*) a=$(g a11y); case "$a" in run*) printf 'orca\\t/x/orca\\norca_run\\t%s\\nosk\\t\\nosk_run\\t0\\nlens\\t0\\nshader\\t1\\ngs\\t1\\nkeys\\t0\\nzoom\\t{"float":1.0}\\n' "${a#run}"; exit 0;; esac;; esac
exec /usr/bin/bash --posix "$@\"""",
    "timedatectl": """m=$(g timedatectl); case "$1" in list-timezones) m=$(g zones);; esac; n=yes; [ "$m" = off ] && { n=no; m=ok; }; [ "$m" = ok ] || no "$m"
case "$*" in *Timezone*) echo Asia/Kolkata;; *NTP*) echo $n;; list-timezones*) printf '%s\\n' America/New_York Asia/Kolkata Europe/Paris;; esac""",
    "nyxus-autotz": """m=$(g autotz); [ "$m" = on ] && { echo '{"enabled":true,"zone":"","reason":""}'; exit 0; }; [ "$m" = ok ] || no "$m"; echo '{"enabled":false,"zone":"","reason":""}'""",
    "nyxus-fonts": """m=$(g fonts); [ "$m" = ok ] || no "$m"; case "$1" in
list) echo '{"ok":true,"families":[{"name":"Inter","role":"ui","curated":true,"monospace":false},{"name":"JetBrains Mono","role":"mono","curated":true,"monospace":true}],"pairings":[],"curated":[]}';;
status) echo '{"ok":true,"source":"default","managed":false,"matches":true,"ui":"Inter","mono":"JetBrains Mono","display":"Inter","hinting":"hintslight","subpixel":"rgb","lcdfilter":"lcddefault","screens":[]}';;
*) echo '{"ok":true,"samples":[],"warnings":[]}';; esac""",
    "nyxus-share-portal-status": """m=$(g share); case "$m" in good) echo '{"ok":true,"picker":"/x/picker","portal":"/x/portal","interfaces":"ScreenCast","summary":""}'; exit 0;; missing) echo '{"ok":false,"picker":"","portal":"","interfaces":"","summary":""}'; exit 0;; esac; no "$m" """,
    "nyxus-mono-audio": """case "$1" in status) g monolive; echo;; *) [ "$(g mono)" = ok ] || { echo "nyxus-mono-audio: no output device to feed" >&2; exit 1; };; esac""",
    "gsettings": """case "$*" in *"$(g gsettings)"*) no dead;; esac""",
    "nyxus-shader": """m=$(g shader); [ "$m" = ok ] || no "$m" """,
    "orca": "exit 1", "squeekboard": "exit 1", "nyxus-house": "exit 0", "qs": "exit 0",
    "hyprctl": """m=$(g hyprctl); [ "$m" = ok ] || no "$m"
case "$*" in *devices*) echo '{"mice":[{"name":"demo-optical-mouse","defaultSpeed":0.0}],"keyboards":[{"name":"kb","main":true,"active_keymap":"English (US)"}]}';; *getoption*) echo '{"float":1.0}';; *) echo ok;; esac""",
    "python3": """case "$*" in
*settings-io.py\\ binds-list*) m=$(g binds); [ "$m" = one ] && { /usr/bin/cat "$ST/binds1.json"; exit; }; [ "$m" = ok ] || no "$m"; /usr/bin/cat "$ST/binds.json"; exit;;
*settings-io.py\\ binds-save*) echo '{"ok":false,"refused":true,"error":"Super + Q is already in use"}'; exit;;
*settings-io.py\\ fonts-list*) [ "$(g userfonts)" = ok ] || no "$(g userfonts)"; echo '{"ok":true,"fcScan":true,"fcCache":true,"gio":true,"target":"~","fonts":[]}'; exit;;
*settings-io.py\\ snapshots-list*) case "$(g snaps)" in three) n='{},{},{}';; one) n='{}';; *) n=;; esac; echo '{"ok":true,"readable":true,"snapshots":['"$n"']}'; exit;;
*notes-io.py\\ list*) [ "$(g notes)" = ok ] || no "$(g notes)"; /usr/bin/cat "$ST/notes.json"; exit;;
esac
exit 1""",
}
# whatever else a page or a part of the shell may call: it is here, it does nothing, and it is not the real one
QUIET = """sudo su pkexec bluetoothctl rfkill wpctl pactl pw-cli pw-dump pw-loopback playerctl brightnessctl loginctl notify-send reboot poweroff
shutdown systemctl busctl curl wget nmcli gio gdbus dbus-send xdg-open udisksctl secret-tool wl-copy wl-paste systemd-run systemd-inhibit paplay pw-play
nyxus-sound nyxus-hwcaps nyxus-publish-look nyxus-qt-look nyxus-set-wallpaper.sh nyxus-shell-restart pkill killall setsid pgrep""".split()


def main():
    for d in (H / ".config/nyxus", H / ".config/hypr/conf.d", H / ".local/share", H / ".local/state/nyxus", H / ".cache", ST, BIN, RUN / "r", RUN / "tmp"):
        d.mkdir(parents=True)
    (RUN / "r").chmod(0o700)
    (H / ".config/nyxus/settings.json").write_text('{"schema_version": 5, "look_set": "ice", "station_enabled": true}')
    (H / ".local/state/nyxus/settings-history.json").write_text('[{"id": "a", "t": 17')
    for name in QUIET:
        TOOLS.setdefault(name, "exit 1")
    for name, body in TOOLS.items():
        (BIN / name).write_text(HEAD.replace("NAME", name) + body + "\n")
        (BIN / name).chmod(0o755)
    (ST / "calls").write_text("")
    (ST / "binds.json").write_text(BINDS)
    one = json.loads(BINDS)
    (ST / "binds1.json").write_text(json.dumps(dict(one, binds=one["binds"][:1])))
    (ST / "notes.json").write_text(NOTES)
    (ST / "steps.json").write_text(json.dumps(STEPS))
    tree = RUN / "tree"
    shutil.copytree(QS, tree, symlinks=True, ignore=shutil.ignore_patterns("tests", "*.bak*", ".git", "__pycache__"))
    (tree / "qs-probe-t0244t.qml").write_text(PROBE.replace("LONGEST", str(int(LONGEST * 1000))))
    env = {"LANG": "C.UTF-8", "TZ": "Asia/Kolkata", "HOME": str(H), "TMPDIR": str(RUN / "tmp"), "ST": str(ST), "PATH": "%s:/usr/bin" % BIN,
           "NYXUS_BIN_DIR": str(BIN), "XDG_RUNTIME_DIR": str(RUN / "r"), "PYTHONDONTWRITEBYTECODE": "1", "QML_XHR_ALLOW_FILE_READ": "1",
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0244-bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0244-bus",
           "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland"}
    qs, cage = real("qs"), real("cage")
    if not qs or not cage:
        print("  FAIL qs and cage are needed: the pages were not loaded")
        return 1
    lock = pathlib.Path(os.environ.get("NYX_HEAVY_LOCK", str(pathlib.Path.home() / ".nyx-test" / "heavy.lock")))
    lock.parent.mkdir(parents=True, exist_ok=True)
    with open(lock, "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        r = subprocess.run(["timeout", "-k", "5", "900", cage, "--", qs, "-p", str(tree / "qs-probe-t0244t.qml")], env=env, capture_output=True, text=True, errors="replace")
    log = r.stdout + r.stderr
    said = {}
    for line in log.splitlines():
        if "STEP\u001f" in line:
            j = json.loads(line.split("STEP\u001f", 1)[1].replace("\x1b[0m", ""))
            said[j["n"]] = j
    at = ""
    for line in (ST / "calls").read_text(errors="replace").splitlines():      # what the stand-ins were asked, step by step
        if line.startswith("== "):
            at = line[3:]
        elif at in said:
            said[at].setdefault("calls", []).append(line)
    bad = 0
    for name, what, test in CHECKS:
        s = said.get(name)
        why = ""
        if s is None:
            good, why = False, "the step did not run"
        else:
            s.setdefault("calls", [])
            try:
                good = bool(test(s))
            except Exception as e:
                good, why = False, "%s: %s" % (type(e).__name__, e)
            if not good and not why:
                why = "%s | %s" % (json.dumps(s["got"], ensure_ascii=False), " / ".join(s["texts"][:14]))
        print(("  ok   " if good else "  FAIL ") + what + ("" if good else "  [%s: %s]" % (name, why[:420])))
        bad += not good
    odd = [l for l in log.splitlines() if any(x in l for x in ("JSERR", "LOADFAIL", "ReferenceError", "TypeError", "is not a type"))]
    print(("  ok   " if not odd and "ALLDONE" in log else "  FAIL ") + "the pages ran through without a script error" + ("" if not odd else "  %s" % odd[:6]) + ("" if "ALLDONE" in log else "  (the shell stopped early, rc %s: %s)" % (r.returncode, log[-600:])))
    bad += bool(odd) or "ALLDONE" not in log
    print("test_t0244_pages4_truth: " + ("PASS" if not bad else "FAIL %d" % bad))
    return 1 if bad else 0


try:
    sys.exit(main())
finally:
    subprocess.run(["chmod", "-R", "u+rwX", str(RUN)], check=False)
    shutil.rmtree(RUN, ignore_errors=True)
