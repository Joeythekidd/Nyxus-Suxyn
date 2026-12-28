#!/usr/bin/env python3
"""T-0295: Restart, Shut down and Log out ask first while a backup, a restore or an update is running.

    python3 -B quickshell/tests/test_t0295_power_job_guard.py [TREE] [part ...]

The REAL PowerMenu, SessionEnd, Bus and UpdateWatch run in one Quickshell (offscreen, scratch HOME, dead D-Bus, a PATH of
stand-ins), and the test presses their real buttons and keys. The only change to the two files under test is mechanical: a
layer-shell PanelWindow becomes a FloatingWindow, because offscreen has no layer shell. The jobs are real too: they are started by
UpdateWatch's own job runner, and the nightly backup is the real bin/nyxus-backup held up in its copy. systemctl, hyprctl and
the rest only write down what they were asked.
"""
import concurrent.futures, json, os, pathlib, re, shutil, signal, subprocess, sys, tempfile, time

HERE = pathlib.Path(__file__).resolve().parent
args = sys.argv[1:]
QS = pathlib.Path(args.pop(0)).resolve() if args and "/" in args[0] else HERE.parent
TOOL = QS.parent / "bin" / "nyxus-backup"
BASE = pathlib.Path(tempfile.mkdtemp(prefix="t0295-"))
FAILS, COUNT = [], [0]


def ok(good, what, more=""):
    COUNT[0] += 1
    if not good:
        FAILS.append(what)
        print("FAIL  %s  %s" % (what, str(more)[-1500:]))


PROBE = r"""import Quickshell
import Quickshell.Io
import QtQuick
import QtTest
ShellRoot {
    id: root
    property var steps: []
    property int i: -1
    property real t0: 0
    property bool acting: false
    property var skipped: []
    PowerMenu { id: menu }
    SessionEnd { id: se }
    Connections { target: Bus; function onSessionEndSkipped(id, names, why) { root.skipped = [id, why]; } }
    Item { id: hand; TestEvent { id: te } }
    FileView { id: plan; path: Quickshell.env("ST") + "/steps.json"; blockLoading: true }
    readonly property var card: se.tConfirm
    readonly property var top: se.tCard
    function walk(win, f) {
        (function w(it) { if (!it || it.visible === false) return; f(it); for (var k = 0; k < it.children.length; ++k) w(it.children[k]); })(win.contentItem);
    }
    function words(win) { var out = []; walk(win, function (it) { if (typeof it.text === "string" && it.text !== "" && it.contentWidth !== undefined) out.push(it.text); }); return out; }
    function has(win, w) { return words(win).some(function (t) { return t.indexOf(w) >= 0; }); }
    function buttons(win) { var out = []; walk(win, function (it) { if (typeof it.press === "function" && typeof it.text === "string") out.push(it); }); return out; }
    function names(win) { return buttons(win).map(function (b) { return b.busy ? b.busyText : b.text; }); }
    function press(win, name) { var b = buttons(win).find(function (x) { return x.text === name; }); if (!b) return false; b.press(); return true; }
    function key(win, k) { hand.parent = win.contentItem; te.keyClick(k, Qt.NoModifier, 0); }
    function jobs() { return UpdateWatch.activeJobs.map(function (j) { return j.kind; }).join(" "); }
    // a job of the shell's own: it says when it is asked to stop, and lives until then or until `go` is there
    function job(j, how, meta) {
        return j.start(["sh", "-c", 'trap "echo TERM ' + j.kind + ' >> $ST/termed; [ -e $ST/deaf ] || exit 9" TERM; while [ ! -e "$ST/go" ]; do sleep 0.05; done; exit ' + (how || 0), "sh"], meta || { title: "t" });
    }
    function ev(code) { try { return eval(code); } catch (e) { console.log("JSERR " + String(code).slice(0, 120) + ": " + e); return null; } }
    function next() {
        root.i++;
        if (root.i >= root.steps.length) { console.log("ALLDONE"); Qt.quit(); return; }
        root.acting = false;
        setup.command = ["sh", "-c", root.steps[root.i].sh || "true"];
        setup.running = true;
    }
    Process { id: setup; onExited: { var s = root.steps[root.i]; if (s.js) root.ev(s.js); root.t0 = Date.now(); root.acting = true; } }
    Process { id: calls; property string want: ""
        // a step that ends the session waits (5 s at most) for the line the stand-in writes
        command: ["sh", "-c", 'i=0; while [ -n "$1" ] && ! grep -qE "$1" "$ST/calls" && [ $i -lt 100 ]; do sleep 0.05; i=$((i+1)); done; cat "$ST/calls"; echo; cat "$ST/termed"', "sh", calls.want]
        stdout: StdioCollector { onStreamFinished: root.say(String(this.text)) } }
    Timer {
        interval: 25; repeat: true; running: root.acting
        onTriggered: {
            var s = root.steps[root.i], t = Date.now() - root.t0;
            if (t < (s.hold || 50) || s.until && !root.ev(s.until) && t < 9000) return;
            root.acting = false;
            calls.want = s.want || "";
            calls.running = true;
        }
    }
    function say(text) {
        var s = root.steps[root.i];
        console.log("STEP\u001f" + JSON.stringify({ n: s.n, met: s.until ? !!root.ev(s.until) : true, phase: se.phase, open: Bus.powerOpen, menu: root.words(menu), menuB: root.names(menu),
            card: root.words(root.card), cardB: root.names(root.card), jobs: root.jobs(), state: se.stateLine(), calls: text, got: s.get ? root.ev(s.get) : null }) + "\u001f");
        root.next();
    }
    Component.onCompleted: { root.steps = JSON.parse(plan.text()); begin.start(); }
    Timer { id: begin; interval: 500; onTriggered: root.next() }
}
"""

LOGGED = '#!/bin/sh\necho "%s $*" >> "$ST/calls"\nexit %d\n'
TOOLS = "sh bash cat sleep env mkdir rm mv cp ls id uname grep sed awk tr head tail cut readlink stat flock basename dirname true false test printf printenv touch chmod wc sort date setsid setpriv pgrep python3 findmnt timeout"


def windowed(text, aliases):
    """The same file with its layer-shell windows as ordinary ones."""
    text = re.sub(r"\n\s*mask: Region \{\n.*?\n\s*\}", "", text, flags=re.S)
    text = re.sub(r"\n\s*mask: Region \{.*\}(?=\n)", "", text)
    text = re.sub(r"\n\s*WlrLayershell\.keyboardFocus:.*(\n\s+:.*)?", "", text)
    text = re.sub(r"\n\s*(WlrLayershell\.\w+|exclusionMode|margins\.\w+):.*", "", text)
    text = re.sub(r"\n\s*anchors \{ top: true;.*\}", "", text)
    text = text.replace("PanelWindow {", "FloatingWindow {\n    implicitWidth: 1600; minimumSize: Qt.size(1600, 900)")
    return text.replace("    id: se\n", "    id: se\n" + aliases, 1)


def make_tree():
    tree = BASE / "tree"
    shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("tests", "*.bak*", ".git", "__pycache__"))
    se = windowed((tree / "SessionEnd.qml").read_text(), "    property alias tConfirm: confirmWin\n    property alias tCard: cardWin\n    property alias tJobs: longJobs\n")
    assert se.count("interval: 30000") == 1
    (tree / "SessionEnd.qml").write_text(se.replace("interval: 30000", "interval: 1500"))      # "it has not stopped", sooner
    (tree / "PowerMenu.qml").write_text(windowed((tree / "PowerMenu.qml").read_text(), ""))
    (tree / "scripts/nyxus-session-end").write_text(LOGGED % ("nyxus-session-end", 0))
    (tree / "scripts/nyxus-session-end").chmod(0o755)
    (tree / "zz_t0295.qml").write_text(PROBE)
    return tree


def run(name, steps, settings=None, before=None):
    """One shell of its own through these steps -> ({step: what was there}, log)."""
    w = BASE / name
    home, st, b, r = w / "h", w / "st", w / "b", w / "r"
    for d in (home / ".config/nyxus", home / ".local/state/nyxus", st, b, r):
        d.mkdir(parents=True)
    r.chmod(0o700)
    for t in TOOLS.split():
        if os.path.exists("/usr/bin/" + t):
            (b / t).symlink_to("/usr/bin/" + t)
    for t, rc in (("systemctl", 0), ("loginctl", 0), ("systemd-inhibit", 1), ("notify-send", 0), ("nyxus-hibernate", 1), ("nyxus-lock-guard", 0),
                  ("sudo", 97), ("pkexec", 97), ("pacman", 0), ("nyxus-ping", 0)):
        (b / t).write_text(LOGGED % (t, rc))
    (b / "systemd-run").write_text("#!/bin/sh\nexit 1\n")        # no user bus: the job runner starts it detached
    (b / "hyprctl").write_text('#!/bin/sh\n[ "$*" = "-j clients" ] && exec cat "$ST/clients"\necho "hyprctl $*" >> "$ST/calls"\necho ok\n')
    (b / "busctl").write_text('#!/bin/sh\n[ -e "$ST/hang" ] && exec sleep 30\ncase "$*" in *ListInhibitors) exec cat "$ST/inhib" ;; esac\nexit 1\n')
    if TOOL.exists():       # a copy that never gets to its end; a look at what would be copied is answered by the real one
        (b / "rsync").write_text('#!/bin/sh\ncase " $* " in *" --dry-run "*) exec /usr/bin/rsync "$@" ;; esac\ntrap \'echo "rsync TERM" >> "$ST/termed"; exit 20\' TERM\n'
                                 'touch "$ST/copying"\nwhile :; do sleep 0.05; done\n')
    for f in b.iterdir():
        if not f.is_symlink():
            f.chmod(0o755)
    for f, t in (("calls", ""), ("termed", ""), ("clients", "[]"), ("inhib", '{"type":"a(ssssuu)","data":[[]]}')):
        (st / f).write_text(t)
    (home / ".config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5, "look_set": "ice", **(settings or {})}))
    for s in steps:
        if s.get("until") == 'se.phase === "going"' or s["n"] == "alone-any":
            s["want"] = ENDS
    (st / "steps.json").write_text(json.dumps(steps))
    env = {"LANG": "C.UTF-8", "HOME": str(home), "USER": "tester", "ST": str(st), "PATH": str(b), "XDG_RUNTIME_DIR": str(r), "TMPDIR": str(r), "QML_XHR_ALLOW_FILE_READ": "1", "PYTHONDONTWRITEBYTECODE": "1",
           "NYXUS_LANG": "en", "NYXUS_LOOK": "ice", "QT_QUICK_BACKEND": "software", "QT_QPA_PLATFORM": "offscreen", "NYXUS_LOOK_SOCK": str(w / "no.sock"), "NYXUS_LOOK_FILE": str(w / "no-look"),
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0295", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0295"}
    kept = before(w, env) if before else None
    p = subprocess.run(["/usr/bin/timeout", "-k", "5", "100", "/usr/bin/qs", "-p", str(BASE / "tree/zz_t0295.qml")], env=env, capture_output=True, text=True, errors="replace")
    (st / "go").touch()
    log = re.sub(r"\x1b\[[0-9;]*m", "", p.stdout + p.stderr)
    seen = {j["n"]: j for j in (json.loads(m) for m in re.findall("STEP\u001f(.*?)\u001f", log))}
    if kept:
        kept()
    ok("ALLDONE" in log, name + ": every step was reached", log[-1500:])
    for s in steps[:len(seen) + 1]:
        if s.get("until"):
            ok(seen.get(s["n"], {}).get("met"), "%s/%s: came to %s" % (name, s["n"], s["until"]), json.dumps(seen.get(s["n"]))[:1200])
    bad = [l for l in log.splitlines() if re.search(r"JSERR|(SessionEnd|PowerMenu|UpdateWatch|Bus)\.qml.*(Error|Unable to assign|Cannot assign|Binding loop|is not a|undefined)", l)]
    ok(not bad, name + ": the files run without a warning", "\n".join(bad[:4]))
    ok(not re.search(r"^(sudo|pkexec) ", (st / "calls").read_text(), re.M), name + ": nothing asked for root")
    return seen


CLEAN = 'rm -f "$ST/go" "$ST/deaf"; : > "$ST/calls"; : > "$ST/termed"'
IDS = {"restart": ("Restart", "systemctl reboot"), "shutdown": ("Shut down", "systemctl poweroff"), "logout": ("Log out", "nyxus-session-end final logout")}
KINDS = {"backup": ("UpdateWatch.backupJob", "A backup is running"), "restore": ("UpdateWatch.restoreJob", "A restore is running"), "update": ("UpdateWatch.updateJob", "An update is running")}
GONE = {"n": "end", "sh": 'touch "$ST/go"', "js": "se.dismiss(); Bus.powerOpen = false", "until": 'root.jobs() === ""'}


ENDS = "reboot|poweroff|final logout|dispatch.*exit"


def acts(got):
    """The lines that would have ended the session."""
    return [l for l in got["calls"].splitlines() if re.search(ENDS, l)]


def part_idle():
    steps = []
    for i, (verb, _) in IDS.items():
        steps += [{"n": i + "-menu", "sh": CLEAN, "js": "Bus.powerOpen = true", "hold": 500},
                  {"n": i + "-card", "js": "menu.run(%r)" % i, "until": 'se.phase === "confirm"', "hold": 400},
                  {"n": i + "-go", "js": "root.key(root.card, Qt.Key_Return)", "until": 'se.phase === "going"', "hold": 300}, {"n": i + "-end", "js": "se.dismiss()"}]
    g = run("idle", steps)
    for i, (verb, act) in IDS.items():
        ok("What would you like to do?" in g[i + "-menu"]["menu"] and not any("running" in t for t in g[i + "-menu"]["menu"]), i + ": an idle menu names no job", g[i + "-menu"]["menu"])
        c = g[i + "-card"]
        ok(c["cardB"] == ["Cancel", verb] and not c["open"] and not any("is running" in t for t in c["card"]), i + ": the ordinary question, nothing claimed", c)
        ok(any("automatically in" in t for t in c["card"]), i + ": the countdown runs", c["card"])
        ok(acts(g[i + "-go"]) == [act], i + ": one press of Enter goes on", g[i + "-go"]["calls"])


def part_noask():
    steps = []
    for i in IDS:
        steps += [{"n": i, "sh": CLEAN, "js": "root.t0 = Date.now(); Bus.requestSessionEnd(%r)" % i, "until": 'se.phase === "going"', "get": "Date.now() - root.t0", "hold": 200}, {"n": i + "-end", "js": "se.dismiss()"}]
    steps += [{"n": "job", "sh": CLEAN, "js": "root.job(UpdateWatch.backupJob)", "until": "UpdateWatch.backupJob.live"},
              {"n": "held", "js": 'Bus.requestSessionEnd("restart")', "until": 'se.phase === "confirm" && se.jobs.length === 1', "hold": 300},
              {"n": "planned", "js": 'se.dismiss(); Bus.requestSessionEndPlanned("restart")', "until": "root.skipped.length === 2", "get": "root.skipped"},
              {"n": "going-past", "js": 'Bus.requestSessionEnd("restart")', "until": 'se.phase === "confirm" && se.jobs.length === 1'},
              {"n": "past", "js": 'root.press(root.card, "Restart anyway"); root.press(root.card, "Restart anyway")', "until": 'se.phase === "going"', "hold": 300}, GONE,
              # a job that begins while the apps are still closing
              {"n": "app", "sh": CLEAN + '''; echo '[{"address":"0x1","class":"writer","pid":999999,"mapped":true,"title":"w"}]' > "$ST/clients"''', "js": 'Bus.requestSessionEnd("restart")', "until": 'se.phase === "closing" && se.apps.length === 1'},
              {"n": "late-job", "js": "root.job(UpdateWatch.backupJob)", "until": "UpdateWatch.backupJob.live"},
              {"n": "late", "sh": 'echo "[]" > "$ST/clients"', "until": 'se.phase === "confirm" && se.jobs.length === 1', "hold": 300}, dict(GONE, n="end2")]
    g = run("noask", steps, {"session_confirm": False})
    for i, (_, act) in IDS.items():
        ok(acts(g[i]) == [act] and g[i]["got"] < 3000, i + ": without the question set, it goes at once", g[i])
    ok(acts(g["held"]) == [] and "A backup is running" in g["held"]["card"], "a running job is asked about even when the question is switched off", g["held"])
    ok(g["planned"]["got"] == ["restart", "busy"] and acts(g["planned"]) == [], "a planned restart leaves a running backup alone", g["planned"])
    ok(acts(g["past"]) == ["systemctl reboot"], "anyway goes on, and asks once", g["past"]["calls"])
    ok(acts(g["late"]) == [] and "A backup is running" in g["late"]["card"], "a backup that began while the apps closed is still asked about", g["late"])


def part_names():
    """Every kind, every way out, in both places."""
    steps = []
    for k, (job, _) in KINDS.items():
        steps += [{"n": k, "sh": CLEAN, "js": "root.job(%s)" % job, "until": job + ".live"}]
        for i in IDS:
            t = k + "-" + i
            steps += [{"n": t + "-open", "js": "Bus.powerOpen = true", "hold": 250},
                      # through the power menu, answered with Esc; then as Start, the keys and Settings ask, answered with Wait
                      {"n": t + "-menu", "js": "menu.run(%r)" % i, "until": 'se.phase === "confirm" && se.jobs.length === 1', "hold": 150},
                      {"n": t + "-menu-esc", "js": "root.key(root.card, Qt.Key_Escape)", "until": 'se.phase === "idle"', "hold": 150},
                      {"n": t + "-card", "js": "Bus.requestSessionEnd(%r)" % i, "until": 'se.phase === "confirm" && se.jobs.length === 1', "hold": 150},
                      {"n": t + "-card-wait", "js": 'root.press(root.card, "Wait")', "until": 'se.phase === "idle"', "hold": 150}]
        steps += [dict(GONE, n=k + "-end")]
    g = run("names", steps)
    for k, (_, title) in KINDS.items():
        for i, (verb, _) in IDS.items():
            t = k + "-" + i
            want = ["Wait"] + ([] if k == "update" else ["Stop it"]) + [verb + " anyway"]
            ok("Running now: t" in g[t + "-open"]["menu"], t + ": the open menu names it", g[t + "-open"]["menu"])
            for c in (g[t + "-menu"], g[t + "-card"]):
                ok(title in c["card"] and c["cardB"] == want and not c["open"], t + ": asked, by name, with its choices", c)
                ok("Nothing happens by itself while this is running." in c["card"], t + ": no countdown", c["card"])
                ok(any("can't be stopped safely" in x for x in c["card"]) == (k == "update"), t + ": says when it cannot be stopped", c["card"])
            for e in ("-menu-esc", "-card-wait"):
                ok(acts(g[t + e]) == [] and g[t + e]["jobs"] == k and "TERM" not in g[t + e]["calls"], t + e + ": nothing ends, the job goes on", g[t + e])


def part_choices():
    back = "UpdateWatch.backupJob"
    start = {"n": "", "sh": CLEAN, "js": "root.job(%s)" % back, "until": back + ".live"}
    menu = [{"n": "", "js": "Bus.powerOpen = true", "hold": 250}, {"n": "", "js": 'menu.run("restart")', "until": 'se.phase === "confirm" && se.jobs.length > 0', "hold": 100}]
    card = [{"n": "", "js": 'Bus.requestSessionEnd("restart")', "until": 'se.phase === "confirm" && se.jobs.length > 0', "hold": 100}]
    steps = []

    def play(tag, *more):
        for k, s in enumerate(more):
            steps.append(dict(s, n=s["n"] if s["n"].startswith(tag) else "%s.%d" % (tag, k)))
    idle = 'se.phase === "idle"'
    play("wait", start, *menu, {"n": "wait-menu", "js": 'root.press(root.card, "Wait")', "until": idle, "hold": 300}, *card, {"n": "wait-esc", "js": "root.key(root.card, Qt.Key_Escape)", "until": idle, "hold": 300},
         *card, {"n": "wait-enter", "js": "root.key(root.card, Qt.Key_Return)", "until": idle, "hold": 300}, *card, {"n": "wait-w", "js": "root.key(root.card, Qt.Key_W)", "until": idle, "hold": 300},
         {"n": "wait.x", "js": "Bus.powerOpen = true", "hold": 250}, {"n": "wait-lock", "js": 'menu.run("lock")', "until": "!Bus.powerOpen", "hold": 200}, GONE)
    play("stop", start, *menu, {"n": "stop-card", "js": 'root.press(root.card, "Stop it")', "until": 'root.jobs() === "" && se.jobs.length === 0', "hold": 2600},
         {"n": "stop-then", "js": "root.key(root.card, Qt.Key_Return)", "until": 'se.phase === "going"', "hold": 200}, GONE)
    play("deaf", dict(start, sh=CLEAN + '; touch "$ST/deaf"'), *card, {"n": "deaf-asked", "js": 'root.press(root.card, "Stop it")', "until": "se.tJobs.stopping", "hold": 300},
         {"n": "deaf-says", "until": 'se.tJobs.trouble !== ""', "hold": 1700}, GONE)
    for w, way in (("menu", menu), ("card", card)):
        play("any-" + w, start, *way, {"n": "any-%s-1" % w, "js": 'root.press(root.card, "Restart anyway")', "hold": 300},
             {"n": "any-%s-2" % w, "js": 'root.press(root.card, "Restart anyway")', "until": 'se.phase === "going"', "hold": 200}, GONE)
    g = run("choices", steps)
    for s in ("wait-menu", "wait-esc", "wait-enter", "wait-w", "wait-lock"):
        ok(acts(g[s]) == [] and g[s]["jobs"] == "backup" and "TERM" not in g[s]["calls"], s + ": the job goes on and nothing ends", g[s])
    ok("nyxus-lock-guard --now" in g["wait-lock"]["calls"], "Lock is not held up by a job", g["wait-lock"]["calls"])
    ok("TERM" in g["stop-card"]["calls"] and acts(g["stop-card"]) == [], "the job was asked to stop, and nothing restarted by itself", g["stop-card"])
    ok("The backup was stopped." in g["stop-card"]["card"] and g["stop-card"]["cardB"] == ["Cancel", "Restart"], "the card is the ordinary question again", g["stop-card"])
    ok(acts(g["stop-then"]) == ["systemctl reboot"], "and one Enter answers it", g["stop-then"]["calls"])
    ok(g["deaf-asked"]["cardB"][1] == "Stopping…", "it says that it is stopping", g["deaf-asked"]["cardB"])
    ok(g["deaf-says"]["jobs"] == "backup" and g["deaf-says"]["cardB"][1] == "Stop it" and "It has not stopped. It is still running." in g["deaf-says"]["card"], "a job that does not stop is said so, never killed", g["deaf-says"])
    for w in ("menu", "card"):
        ok(acts(g["any-%s-1" % w]) == [] and acts(g["any-%s-2" % w]) == ["systemctl reboot"], w + ": anyway takes two presses, and is asked once", g["any-%s-2" % w]["calls"])


def part_changes():
    u, r = "UpdateWatch.updateJob", "UpdateWatch.restoreJob"
    card = 'Bus.requestSessionEnd("restart")'
    many = json.dumps({"type": "a(ssssuu)", "data": [[["shutdown:sleep", "nyxus-update", "System update in progress", "block", 0, 1]]]})
    none = '{"type":"a(ssssuu)","data":[[]]}'
    steps = [{"n": "a", "sh": CLEAN, "js": "root.job(%s)" % r, "until": r + ".live"}, {"n": "b", "js": card, "until": 'se.phase === "confirm" && se.jobs.length === 1'},
             {"n": "finished", "sh": 'touch "$ST/go"', "until": "se.jobs.length === 0", "hold": 2800}, {"n": "c", "js": "se.dismiss()"},
             {"n": "d", "sh": CLEAN, "js": "root.job(%s, 3)" % u, "until": u + ".live"}, {"n": "e", "js": "Bus.powerOpen = true; menu.run('restart')", "until": 'se.phase === "confirm" && se.jobs.length === 1'},
             {"n": "failed", "sh": 'touch "$ST/go"', "until": "se.jobs.length === 0", "hold": 400}, {"n": "f", "js": "se.dismiss()"},
             # two at once
             {"n": "g", "sh": CLEAN, "js": "root.job(%s); root.job(UpdateWatch.backupJob)" % u, "until": 'root.jobs() === "update backup"'}, {"n": "both", "js": card, "until": "se.jobs.length === 2", "hold": 200},
             {"n": "both-stop", "js": 'root.press(root.card, "Stop it")', "until": 'root.jobs() === "update" && se.jobs.length === 1', "hold": 300},
             {"n": "forced", "js": 'root.press(root.card, "Restart anyway"); root.press(root.card, "Restart anyway")', "until": 'se.phase === "going"', "hold": 200}, GONE,
             # undoing a restore is not cut off
             {"n": "h", "sh": CLEAN, "js": "root.job(%s, 0, { undo: true })" % r, "until": r + ".live"}, {"n": "undo", "js": card, "until": 'se.phase === "confirm" && se.jobs.length === 1', "hold": 200}, dict(GONE, n="end2"),
             # an update that the shell did not start holds logind's lock
             {"n": "store", "sh": CLEAN + "; echo '%s' > \"$ST/inhib\"" % many, "js": card, "until": "se.jobs.length === 1", "hold": 200},
             {"n": "store-logout", "js": 'se.dismiss(); Bus.requestSessionEnd("logout")', "until": 'se.phase === "confirm"', "hold": 500},
             {"n": "store-gone", "sh": "echo '%s' > \"$ST/inhib\"" % none, "js": "se.dismiss(); " + card, "until": 'se.phase === "confirm"', "hold": 500}, {"n": "i", "js": "se.dismiss()"},
             # another program's lock keeps its own question
             {"n": "other", "sh": "echo '%s' > \"$ST/inhib\"" % many.replace("nyxus-update", "Writer"), "js": card, "until": "se.inhib.length === 1", "hold": 200}, {"n": "j", "js": "se.dismiss()", "sh": "echo '%s' > \"$ST/inhib\"" % none},
             # SessionEnd is not there: the menu still asks
             {"n": "k", "sh": CLEAN, "js": "root.job(UpdateWatch.backupJob)", "until": "UpdateWatch.backupJob.live"},
             {"n": "alone", "js": 'Bus.sessionEndAlive = false; Bus.powerOpen = true; menu.run("shutdown")', "until": 'menu.pendingId === "shutdown"', "hold": 1200},
             {"n": "alone-esc", "js": "root.key(menu, Qt.Key_Escape)", "until": 'menu.pendingId === ""', "hold": 200}, {"n": "l", "js": 'menu.run("shutdown")', "until": 'menu.pendingId === "shutdown"', "hold": 1200},
             {"n": "alone-any", "js": 'menu.run("shutdown")', "until": "!Bus.powerOpen", "hold": 300}, dict(GONE, n="end3", js="Bus.sessionEndAlive = true"),
             # a look that hangs keeps nobody from restarting
             {"n": "hang", "sh": CLEAN + '; touch "$ST/hang"', "js": card, "until": 'se.phase === "confirm"'}, {"n": "hang-go", "js": "root.key(root.card, Qt.Key_Return)", "until": 'se.phase === "going"', "hold": 200}]
    g = run("changes", steps, {"session_confirm_secs": 1})
    f = g["finished"]
    ok("The restore has finished." in f["card"] and f["cardB"] == ["Cancel", "Restart"] and f["phase"] == "confirm" and acts(f) == [], "a job that finishes: said, and nothing happens by itself", f)
    ok("The update did not finish." in g["failed"]["card"] and acts(g["failed"]) == [], "a job that fails is not called finished", g["failed"]["card"])
    ok("A backup is running" in g["both"]["card"] and "An update is running" in g["both"]["card"] and "Stop it" in g["both"]["cardB"], "two jobs are both named", g["both"])
    ok(g["both-stop"]["cardB"] == ["Wait", "Restart anyway"] and "TERM backup" in g["both-stop"]["calls"] and "TERM update" not in g["both-stop"]["calls"], "Stop it leaves the update alone", g["both-stop"])
    ok(acts(g["forced"]) == ["systemctl reboot --check-inhibitors=no"], "past an update, logind's lock is passed as well", g["forced"]["calls"])
    ok("A restore is being undone" in g["undo"]["card"] and g["undo"]["cardB"] == ["Wait", "Restart anyway"], "undoing a restore cannot be stopped", g["undo"])
    ok("An update is running" in g["store"]["card"] and g["store"]["cardB"] == ["Wait", "Restart anyway"], "an update from the Store is named", g["store"])
    ok(g["store-logout"]["cardB"] == ["Cancel", "Log out"], "it outlives a log out, so that is not held up", g["store-logout"])
    ok(g["store-gone"]["cardB"] == ["Cancel", "Restart"], "gone is gone", g["store-gone"])
    ok("Writer is running" in g["other"]["card"] and g["other"]["cardB"] == ["Cancel", "Wait", "Restart anyway"], "other inhibitors keep their question", g["other"])
    ok("Running now: t" in g["alone"]["menu"] and any("would be cut off" in x for x in g["alone"]["menu"]) and acts(g["alone"]) == [] and g["alone-esc"]["open"] and acts(g["alone-any"]) == ["systemctl poweroff"], "without the session-end flow the menu still asks", g["alone-any"])
    ok(acts(g["hang-go"]) == ["systemctl reboot"], "a look that hangs does not lock anybody in", g["hang-go"]["calls"])


def part_nightly():
    """The real nyxus-backup, started by nobody in this shell."""
    if not TOOL.exists() or not os.path.exists("/usr/bin/rsync"):
        print("SKIP  nightly: bin/nyxus-backup is not beside this tree, or there is no rsync")
        return
    procs = []

    def before(w, env):
        home, drive = w / "h", w / "drive"
        (home / "Documents").mkdir()
        (home / "Documents/a.txt").write_text("a" * 5000)
        drive.mkdir()
        (home / ".config/nyxus/backup.json").write_text(json.dumps({"targets": {"d": {"kind": "path", "path": str(drive), "allow_on_disk": True}}, "sets": ["home"]}))
        (w / "b/nyxus-backup").write_text(TOOL.read_text())
        (w / "b/nyxus-backup").chmod(0o755)
        (w / "b/night").write_text('#!/bin/sh\nrm -f "$ST/copying"\nnyxus-backup run --if-reachable --quiet > "$ST/night.log" 2>&1 &\necho $! > "$ST/night"\ni=0; while [ ! -e "$ST/copying" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i+1)); done\n')
        (w / "b/night").chmod(0o755)
        # somebody else holding the same lock file is no backup
        (w / "b/stranger").write_text('#!/bin/sh\nexec 9>>"$HOME/.local/state/nyxus/backup.lock"\nflock -n 9\nexec sleep 20\n')
        (w / "b/stranger").chmod(0o755)
        procs.append(w)

        def after():
            f = w / "st/night"
            if f.exists():
                try:
                    os.kill(int(f.read_text()), signal.SIGTERM)
                except OSError:
                    pass
        return after
    steps = [{"n": "night", "sh": "night", "js": "Bus.powerOpen = true", "get": "UpdateWatch.activeJobs.length", "hold": 300},
             {"n": "asked", "js": 'menu.run("shutdown")', "until": "se.jobs.length === 1", "hold": 100}, {"n": "a", "js": "se.dismiss()"},
             {"n": "card", "js": 'Bus.requestSessionEnd("logout")', "until": "se.jobs.length === 1", "hold": 200},
             {"n": "stopped", "js": 'root.press(root.card, "Stop it")', "until": "se.jobs.length === 0", "hold": 500},
             {"n": "b", "js": "se.dismiss()"},
             {"n": "stranger", "sh": "stranger & echo $! > \"$ST/stranger\"; sleep 0.3", "js": 'Bus.requestSessionEnd("restart")', "until": 'se.phase === "confirm"', "hold": 600},
             {"n": "c", "sh": 'kill "$(cat "$ST/stranger")"', "js": "se.dismiss()"}]
    g = run("nightly", steps, None, before)
    w = procs[0]
    ok(g["night"]["got"] == 0 and "A backup is running" in g["asked"]["card"], "the nightly backup is seen, though the shell did not start it", (g["asked"], (w / "st/night.log").read_text()))
    ok(g["asked"]["cardB"] == ["Wait", "Stop it", "Shut down anyway"], "and asked about", g["asked"]["cardB"])
    ok("A backup is running" in g["card"]["card"] and acts(g["card"]) == [], "the card sees it too", g["card"])
    ok("rsync TERM" in g["stopped"]["calls"], "Stop it reaches the copy itself, not only the program that waits for it", g["stopped"]["calls"])
    ok("The backup was stopped." in g["stopped"]["card"], "and says so", g["stopped"]["card"])
    ok(g["stranger"]["cardB"] == ["Cancel", "Restart"], "a lock that something else holds is not called a backup", g["stranger"])
    ok(not list((w / "drive").rglob("*.complete")), "the stopped version is not marked complete")


def part_bystander():
    """PRP-0520: a stale or unrelated PID in <jobs>/<kind>.pid is never reported or sent SIGTERM."""
    procs = []

    def before(w, env):
        (w / "b/bystander").write_text('#!/bin/sh\necho $$ > "$ST/bystander.pid"\ntrap \'echo "BYSTANDER_TERM" >> "$ST/termed"; exit 0\' TERM\nwhile :; do sleep 0.1; done\n')
        (w / "b/bystander").chmod(0o755)
        (w / "b/locker").write_text('#!/bin/sh\nmkdir -p "$HOME/.local/state/nyxus/jobs"\nexec 9>>"$HOME/.local/state/nyxus/jobs/backup.lock"\nflock -n 9 || exit 1\necho $$ > "$ST/locker.pid"\nwhile :; do sleep 0.1; done\n')
        (w / "b/locker").chmod(0o755)
        procs.append(w)

        def after():
            for name in ("bystander.pid", "locker.pid"):
                f = w / "st" / name
                if f.exists():
                    try:
                        os.kill(int(f.read_text().strip()), signal.SIGKILL)
                    except (OSError, ValueError):
                        pass
        return after

    jobs_dir = "$HOME/.local/state/nyxus/jobs"
    steps = [
        # 1. bystander runs; locker holds jobs/backup.lock and backup.pid points at bystander -> not seen as a backup
        {"n": "spawn", "sh": CLEAN + '; bystander & locker & i=0; while { [ ! -s "$ST/bystander.pid" ] || [ ! -s "$ST/locker.pid" ]; } && [ $i -lt 50 ]; do sleep 0.05; i=$((i+1)); done; cp "$ST/bystander.pid" "' + jobs_dir + '/backup.pid"'},
        {"n": "look-stale", "js": 'Bus.requestSessionEnd("restart")', "until": 'se.phase === "confirm"', "hold": 600},
        {"n": "drop-lock", "sh": 'kill "$(cat "$ST/locker.pid")" 2>/dev/null || true; sleep 0.2', "js": "se.dismiss()", "until": 'se.phase === "idle"'},
        # 2. real backup job starts, then backup.pid is replaced with bystander's PID; pressing Stop it must NOT kill bystander
        {"n": "real-job", "js": "root.job(UpdateWatch.backupJob)", "until": "UpdateWatch.backupJob.live"},
        {"n": "hijack", "sh": 'cp "$ST/bystander.pid" "' + jobs_dir + '/backup.pid"', "js": 'Bus.requestSessionEnd("restart")', "until": 'se.phase === "confirm" && se.jobs.length === 1', "hold": 200},
        {"n": "stop-hijacked", "js": 'root.press(root.card, "Stop it")', "until": 'se.tJobs.trouble !== ""', "hold": 2600},
        {"n": "alive", "sh": 'kill -0 "$(cat "$ST/bystander.pid")" 2>/dev/null && echo "BYSTANDER_ALIVE" >> "$ST/calls" || echo "BYSTANDER_DEAD" >> "$ST/calls"'},
        GONE,
    ]
    g = run("bystander", steps, None, before)
    ok(g["look-stale"]["cardB"] == ["Cancel", "Restart"], "a stale non-job pid in jobs/backup.pid is not treated as a running backup", g["look-stale"])
    ok("BYSTANDER_TERM" not in g["stop-hijacked"]["calls"], "Stop it never sends SIGTERM to an unrelated process named in backup.pid", g["stop-hijacked"])
    ok("BYSTANDER_ALIVE" in g["alive"]["calls"] and "BYSTANDER_DEAD" not in g["alive"]["calls"], "the unrelated process is still alive after Stop it", g["alive"]["calls"])


def part_text():
    se, pm = (QS / "SessionEnd.qml").read_text(), (QS / "PowerMenu.qml").read_text()
    lj = se[se.index("component LongJobs: Scope {"):se.index("// ── the power button ──")]
    ok("UpdateWatch.activeJobs" in lj and "UpdateWatch.activeJobs" in pm, "both go by the shell's own list of jobs")
    ok(not re.search(r"SIGKILL|kill -9|-KILL|sudo|pkexec", lj), "nothing harder than TERM, nothing as root")
    lint = "/usr/lib/qt6/bin/qmllint"       # the one on the PATH can be Qt 5's, which says nothing
    if os.path.exists(lint):
        for f in ("SessionEnd.qml", "PowerMenu.qml"):
            r = subprocess.run([lint, "--max-warnings", "-1", "-I", str(QS), str(QS / f)], capture_output=True, text=True)
            bad = [l for l in (r.stdout + r.stderr).splitlines() if re.search(r"\[(syntax|unqualified|import|duplicate\S*|unresolved-type)\]|^Error", l)]
            ok(r.returncode == 0 and not bad, "qmllint: " + f, "\n".join(bad[:5]))


PARTS = {n[5:]: f for n, f in list(globals().items()) if n.startswith("part_")}
if __name__ == "__main__":
    if not os.path.exists("/usr/bin/qs"):
        print("quickshell is not installed")
        sys.exit(77)
    try:
        make_tree()
        todo = {n: f for n, f in PARTS.items() if not args or n in args}
        t = time.time()
        with concurrent.futures.ThreadPoolExecutor(3) as pool:
            for n, fut in [(n, pool.submit(f)) for n, f in todo.items()]:
                try:
                    fut.result()
                except Exception as e:      # a step that never came is a failure with a name
                    ok(False, "%s: %s: %s" % (n, type(e).__name__, e))
    finally:
        if not os.environ.get("T0295_KEEP"):
            shutil.rmtree(BASE, ignore_errors=True)
    print("%d checks, %d failed, %.0f s" % (COUNT[0], len(FAILS), time.time() - t))
    sys.exit(1 if FAILS else 0)
