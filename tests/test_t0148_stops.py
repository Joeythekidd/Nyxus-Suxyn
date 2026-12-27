#!/usr/bin/env python3
"""T-0148, VER-0354: a repair of reminders.json or clock.json that is stopped half way, at EVERY step of it.

Stopped: killed (as by a power cut), the time limit, a disk that is full from there on. The shell holds a newer list than the
backup, an older one, or none. Whatever the step: no older list wins over a newer one, no deleted alarm comes back, nothing says
"saved" that is not, and the person hears once, not never, that the file was damaged.

  steps      nyxus_remstore.py, with a small stand-in for what Reminders.qml does
  power      the same, but the shell is gone too: the next one starts with nothing
  clock      clock-io.py: the window opened again, a change saved, the shell's start
  shell      the real Reminders.qml: list, file, message and what rings

Throwaway homes, a stand-in notify-send, no bus.
Run: python3 -B tests/test_t0148_stops.py [part ...]     (exit 0 = PASS)     T148_TREE=<checkout> tests another tree
"""
import concurrent.futures, json, os, pathlib, shutil, subprocess, sys, tempfile, time, traceback
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import test_audit_pack_data_safety as A  # noqa: E402  (the rooms, the real shell off-screen and the plan runner)

TREE = pathlib.Path(os.environ.get("T148_TREE") or A.REPO)
A.QS = TREE / "quickshell"
FAR, BAD = 4070908800000, b"{half"
# Runs inside the helper. $HOME/stop = "<step> <how>": the next helper that is asked for a repair stops before that step, once.
# A step is everything that changes the disk (a file made or opened to write, a rename, a second name, a removal, a flush) and
# every answer. $HOME/steps lists them.
SITE = r'''
import os, sys
home = os.environ["HOME"]
if any(a in ("sync", "load", "save", "migrate") for a in sys.orig_argv):
    try:
        at, how = open(home + "/stop").read().split()
        os.unlink(home + "/stop")
        at = int(at)
    except (OSError, ValueError):
        at, how = -1, ""
    n, log = 0, os.open(home + "/steps", os.O_WRONLY | os.O_CREAT | os.O_TRUNC)
    def step(what):
        global n
        n += 1
        os.write(log, (what + "\n").encode())
        if n == at:
            import resource, signal
            if how == "kill":
                os.kill(os.getpid(), 9)
            if how == "late":
                signal.raise_signal(signal.SIGALRM)
            if how == "full":
                resource.setrlimit(resource.RLIMIT_FSIZE, (0, resource.RLIM_INFINITY))
    def hook(event, args):
        if event in ("os.rename", "os.link", "os.remove") or (event == "open" and isinstance(args[2], int) and args[2] & (os.O_WRONLY | os.O_RDWR)):
            if "/nyxus/" in str(args[0]):
                step(event + " " + os.path.basename(str(args[0])).split(".tmp")[0])
    sys.addaudithook(hook)
    flush, say, wr = os.fsync, sys.stdout.write, os.write
    def fsync(fd):
        step("flush")
        flush(fd)
        step("flushed")
    os.fsync = fsync
    def write(fd, data):
        if fd == 1:
            step("early answer")
        return wr(fd, data)
    os.write = write
    class Out:
        first = True
        def write(self, s):
            if self.first:
                self.first = False
                step("answer")
            return say(s)
        def __getattr__(self, k):
            return getattr(sys.__stdout__, k)
    sys.stdout = Out()
'''


def item(i, text=None, **more):
    return dict({"id": i, "ts": FAR, "text": text or i, "kind": "alarm", "recur": "daily", "since": 1}, **more)


class Home:
    """A throwaway home, and what Reminders.qml does with the helper."""
    def __init__(self):
        self.t = tempfile.TemporaryDirectory(prefix="t148-")
        self.h = pathlib.Path(self.t.name)
        self.f = self.h / ".local/state/nyxus/reminders.json"
        self.clock = self.h / ".config/nyxus/clock.json"
        self.f.parent.mkdir(parents=True)
        self.clock.parent.mkdir(parents=True)
        (self.h / "site").mkdir()
        (self.h / "site/sitecustomize.py").write_text(SITE)
        self.start()

    def start(self):
        self.items, self.base, self.whole, self.said, self.stamps, self.told, self.lies = {}, None, False, [], [], [], []

    def run(self, prog, *args, data="", stop=None):
        (self.h / "stop").write_text("%d %s" % stop) if stop else (self.h / "stop").unlink(missing_ok=True)
        r = subprocess.run([sys.executable, "-B", str(TREE / "quickshell" / prog), *args], input=data, capture_output=True, text=True, timeout=60,
                           env={"HOME": str(self.h), "PATH": "/usr/bin", "LANG": "C.UTF-8", "TZ": "UTC", "PYTHONPATH": str(self.h / "site"), "PYTHONDONTWRITEBYTECODE": "1"})
        return A.last_json(r.stdout)

    def steps(self):
        return (self.h / "steps").read_text().splitlines()

    def pending(self):
        was = self.base or {}
        return [i for i in self.items if self.items[i] != was.get(i)], [i for i in was if i not in self.items]

    def sync(self, stop=None):
        changed, gone = self.pending()
        told, sent = list(self.said), json.loads(json.dumps(self.items))
        j = self.run("nyxus_remstore.py", "sync", stop=stop, data=json.dumps(dict(items=list(self.items.values()), changed=changed, gone=gone, held=self.base is not None,
                     whole=self.whole, stamps=self.stamps, told=told, early=True)))
        news = [n for n in j.get("tell", ["?"]) if n not in self.said]
        if j.get("note") and news:
            self.told.append(j["note"])
            now = self.now(self.f)
            if ("is saved again" in j["note"] and now != sorted(i["text"] for i in self.items.values())) or ("was restored" in j["note"] and not isinstance(now, list)):
                self.lies.append((j["note"], now))
        if j.get("ok"):
            self.whole, self.base, self.stamps = False, sent, j.get("stamps", [])
            self.said = [n for n in self.said if n not in told]
            if "items" in j:
                self.items = {i["id"]: i for i in j["items"]}
                self.base = json.loads(json.dumps(self.items))
        else:
            self.whole = self.whole or bool(j.get("whole"))
        self.said += [n for n in j.get("tell", []) if n not in self.said]
        return j

    @staticmethod
    def now(f):
        """The texts in the file, or its bytes when it holds no list."""
        try:
            return sorted(i["text"] for i in json.loads(f.read_bytes()))
        except ValueError:
            return f.read_bytes()
        except OSError:
            return None

    def names(self):
        return sorted(i["text"] for i in self.items.values())

    def left(self):
        """What a stop may not leave behind for good."""
        return [p.name for d in (self.f.parent, self.clock.parent) for p in d.iterdir() if ".tmp" in p.name or p.name.endswith(".untold")]

    def aside(self, f):
        return sorted(p.read_bytes() for p in f.parent.glob(f.name + ".corrupt-*"))


def damaged(kind):
    """A home whose reminders.json has just been damaged. -> (it, the list that has to come out, the one a new shell may get)"""
    h = Home()
    if kind == "none":                                    # nobody has read it yet; one was added in the first moment
        h.f.with_name("reminders.json.bak").write_text(json.dumps([item("Old")]))
        h.items = {"Mine": item("Mine")}
        want, later = ["Mine", "Old"], ["Old"]
    else:
        h.f.write_text(json.dumps([item("Old"), item("Deleted")]))
        h.sync()
        if kind == "newer":                               # the backup has the deleted alarm, and not the last one
            del h.items["Deleted"]
            h.items["Last"] = item("Last")
            h.sync()
            want, later = ["Last", "Old"], ["Deleted", "Old"]
        else:                                             # others saved twice since, and one is on its way from here
            other = [item("Old"), item("Deleted")]
            for name in ("Theirs", "Lost with the file"):
                other.append(item(name))
                h.run("nyxus_remstore.py", "sync", data=json.dumps(dict(items=other, changed=[name], gone=[], held=True)))
            del h.items["Deleted"]
            h.items["Mine"] = item("Mine")
            want, later = ["Mine", "Old", "Theirs"], ["Deleted", "Old", "Theirs"]
    h.f.write_bytes(BAD)
    return h, want, later


def every_step(P, title, first, check, hows=("kill", "late", "full")):
    """`first(stop)` -> the home after a repair stopped at that step; `check(home)` -> what is wrong with it, or None."""
    h = first(None)
    names = h.first
    wrong = check(h)
    P.ok(not wrong, "%s: not stopped" % title, wrong)
    jobs = [(n, how) for n in range(1, len(names) + 1) for how in hows]
    with concurrent.futures.ThreadPoolExecutor(4) as ex:
        res = list(ex.map(lambda j: check(first(j)), jobs))
    bad = ["before step %d (%s), %s: %s" % (n, names[n - 1], how, r) for (n, how), r in zip(jobs, res) if r]
    P.ok(len(names) > 3 and not bad, "%s: stopped at each of its %d steps, %s" % (title, len(names), ", ".join(hows)), "%d of %d wrong\n         %s" % (len(bad), len(jobs), "\n         ".join(bad[:6])))


def steps(P):
    for kind in ("newer", "older", "none"):
        def first(stop):
            h, h.want, _ = damaged(kind)
            h.sync(stop)
            h.first, h.after = h.steps(), h.now(h.f)
            return h

        def check(h):
            if h.after not in (BAD, h.want):
                return "stopped, the file is %s" % (h.after,)
            for _ in range(3):
                h.sync()
            if (h.names(), h.now(h.f)) != (h.want, h.want):
                return "list %s, file %s" % (h.names(), h.now(h.f))
            if len(h.told) != 1 or "damaged" not in h.told[0] or h.lies:
                return "told %s, untrue %s" % (h.told, h.lies)
            if h.left() or h.aside(h.f) != [BAD]:
                return "left %s, set aside %s" % (h.left(), h.aside(h.f))
        every_step(P, "the shell holds %s" % {"newer": "a newer list", "older": "an older list", "none": "none"}[kind], first, check)


def power(P):
    for kind in ("newer", "older", "none"):
        def first(stop):
            h, h.want, h.later = damaged(kind)
            h.sync(stop)
            h.first, h.after, h.heard = h.steps(), h.now(h.f), len(h.told)
            h.start()
            h.sync()
            h.sync()
            return h

        def check(h):
            want = h.want if h.after == h.want else h.later
            if h.after not in (BAD, h.want) or (h.names(), h.now(h.f)) != (want, want):
                return "stopped, the file is %s; then list %s, file %s" % (h.after, h.names(), h.now(h.f))
            if not h.told and not h.heard:
                return "nobody is told"
            if len(h.told) > 1 + bool(h.heard) or h.lies or h.left() or h.aside(h.f) != [BAD]:
                return "told %s, untrue %s, left %s, set aside %s" % (h.told, h.lies, h.left(), h.aside(h.f))
        every_step(P, "and then the power is cut, the shell held %s" % {"newer": "a newer list", "older": "an older one", "none": "none"}[kind], first, check, ("kill",))


ALARM = {"h": 7, "m": 30, "label": "Up", "days": [0], "on": True}
OLD = {"zones": ["Asia/Tokyo"], "labels": {"Asia/Tokyo": "Aiko"}, "page": "world", "alarms": [], "alarms_legacy": [ALARM], "migrated_apps23": "2026-11-21", "own": 1}
NEW = {"zones": ["Asia/Tokyo", "Europe/Oslo"], "labels": {}, "page": "focus"}


def clock(P):
    def setup(bak):
        h = Home()
        h.clock.write_bytes(BAD)
        h.clock.with_name("clock.json.bak" if bak is OLD else "clock.json.bak-apps23").write_text(json.dumps(bak))
        return h

    def now(h):
        with open(h.clock, "rb") as fh:
            raw = fh.read()
        return raw if raw == BAD else {k: v for k, v in json.loads(raw).items() if k != "migrated_apps23"}

    def job(bak, args, want):
        want = {k: v for k, v in want.items() if k != "migrated_apps23"}

        def first(stop):
            h = setup(bak)
            h.run("clock-io.py", *args, stop=stop)
            h.first = h.steps()
            try:
                h.after = now(h)
            except OSError as e:
                h.after = str(e)
            return h

        def check(h):
            if h.after not in (BAD, want):
                return "stopped, the file is %s" % (h.after,)
            h.run("clock-io.py", *args)                   # the window tries again, the shell starts again
            seen = h.run("clock-io.py", "load")
            notes = str(seen.get("notices"))
            if now(h) != want or seen.get("unread") or "damaged" not in notes:
                return "the file is %s, unread %s, notices %s" % (now(h), seen.get("unread"), notes)
            if h.left() or set(h.aside(h.clock)) != {BAD} or (h.now(h.f) or []):
                return "left %s, set aside %s, alarms %s" % (h.left(), h.aside(h.clock), h.now(h.f))
        return first, check
    # `load` with what the window holds is new: the old one does not look at it
    for title, bak, args, want in (("the window is opened again and holds a newer list", OLD, ("load", json.dumps(NEW)), dict(OLD, **NEW)),
                                   ("the window saves a change", OLD, ("save", json.dumps(NEW)), dict(OLD, **NEW)),
                                   ("the shell starts, nobody holds a list", OLD, ("migrate",), OLD),
                                   ("the backup is from before the alarms moved", {"zones": ["UTC"], "alarms": [ALARM]}, ("migrate",), {"zones": ["UTC"], "alarms": [], "alarms_legacy": [ALARM]})):
        every_step(P, "clock.json, " + title, *job(bak, args, want), hows=("kill", "full"))


SHELL = r"""
    property var told: []
    property var rang: []
    Connections { target: Sys; function onNotified(summary, body) { root.told.push(summary + "|" + body); } }
    Connections { target: Reminders; function onFired(it) { root.rang.push(it.text); } }
    property var early: Reminders.items
    function sh(c) { Quickshell.execDetached(["sh", "-c", "cd \"$HOME/.local/state/nyxus\"; " + c]); }
    function names() { return Reminders.items.map(function (i) { return String(i.text); }).sort(); }
    function drop(t) { Reminders.items.filter(function (i) { return i.text.indexOf(t) === 0; }).forEach(function (i) { Reminders.remove(i.id); }); }
    function st(s) { root.say(s, { names: root.names(), told: root.told, rang: root.rang }); root.told = []; root.rang = []; }
    // no fixed times: a round goes on when the helper has answered, however slow the computer is
    function idle() { var p = Reminders._pending(); return Reminders._base !== null && !Reminders._again && !Reminders._failed && !p.changed.length && !p.gone.length && !(Reminders._said || []).length; }
    function hit() { return Reminders._failed || root.idle() && root.told.some(function (t) { return t.indexOf("damaged") >= 0; }); }
    function done() { return root.idle() && root.rang.length > 0; }
"""
#: What this shell knew is forgotten: as it is when a shell starts. Only while no helper runs: its answer would be taken for this list's.
FRESH = 'Reminders._base = null; Reminders._stamps = []; Reminders._said = []; Reminders._told = ""; Reminders.items = [];'


def shell(P):
    """One shell, a round per step. Its own second try comes after 30 s; here it is asked for at once."""
    def rounds(kind, how, count):
        plan, soon = [], '[{"id":"old","text":"Old","ts":4070908800000,"kind":"alarm","recur":"daily","since":1},{"id":"b%d","text":"From the backup %d","ts":\'$(($(date +%%s)*1000+2300))\',"kind":"alarm","recur":"daily","since":1}]'
        for n in range(1, count + 1):
            stop = "printf '%d %s' > \"$HOME/stop\"; printf {half > new; mv new reminders.json" % (n, how)
            if kind == "newer":                           # the backup: with the deleted alarm, without the last one
                plan += [["root.idle", 'root.drop("Last"); Reminders.add(Date.now() + 2700, "Deleted %d", "alarm", "daily", {});' % n],
                         ["root.idle", 'root.drop("Deleted"); Reminders.add(Date.now() + 2300, "Last %d", "alarm", "daily", {});' % n],
                         ["root.idle", "root.sh(%s);" % json.dumps(stop)]]
            else:                                         # nobody holds a list, or an older one than the backup; one is added before it is repaired
                plan += [["root.idle", (FRESH if kind == "none" else "") + " root.sh(%s);" % json.dumps("rm -f reminders.json.corrupt-*; printf %%s '%s' > reminders.json.bak; " % (soon % (n, n)) + stop)],
                         [400, "Reminders._sync();" if kind == "none" else ""],       # what a shell does when it starts
                         ["root.hit", 'Reminders.add(4070908800000, "Mine %d", "reminder", "none", {});' % n, 1]]
            plan += [["root.hit", "Reminders._sync();", 1], ["root.done", 'root.sh("cp reminders.json $HOME/after-%d");' % n], [600, 'root.st("%d");' % n]]
        return plan

    def one(job):
        kind, how = job
        bad = []
        with A.room("t148p") as w:
            f = w / "h/.local/state/nyxus/reminders.json"
            f.parent.mkdir(parents=True)
            f.write_text(json.dumps([item("Old")]))
            (w / "site").mkdir()
            (w / "site/sitecustomize.py").write_text(SITE)
            (w / "bin/python3").write_text("#!/bin/sh\nPYTHONPATH=%s exec %s \"$@\"\n" % (w / "site", A.real("python3")))
            (w / "bin/python3").chmod(0o755)
            A.link(w, "printf", "cp", "date", "gdbus")
            h, _, _ = damaged(kind)
            h.sync()
            count = len(h.steps())
            rows, log = A.qml(w, "stop_%s_%s" % job, SHELL + "    property var plan: [[1500, function () { root.told = []; }], "
                              + ", ".join("[%s, function () { %s }, %d]" % (w8, do, (held or [4])[0]) for w8, do, *held in rounds(kind, how, count)) + ", [400, function () { Qt.quit(); }]]\n", secs=60 + 8 * count)
            for n in range(1, count + 1):
                r = rows.get(str(n))
                want = sorted(["Old"] + (["Last %d" % n] if kind == "newer" else ["From the backup %d" % n, "Mine %d" % n]))
                rings = ["Last %d" % n] if kind == "newer" else ["From the backup %d" % n]
                file = Home.now(w / ("h/after-%d" % n))
                if not r or (r["names"], file, r["rang"]) != (want, want, rings) or len([t for t in r["told"] if t.startswith("Reminders file was damaged|")]) != 1:
                    bad.append("before step %d: %s, file %s" % (n, r or log[-600:], file))
        return "the running shell holds %s, its helper is stopped at each of %d steps (%s)" % ({"newer": "a newer list", "older": "an older one"}.get(kind, kind), count, how), bad
    with concurrent.futures.ThreadPoolExecutor(2) as ex:
        for title, bad in ex.map(one, [("newer", "kill"), ("none", "kill"), ("older", "kill"), ("newer", "full")]):
            P.ok(not bad, title + ": list, file, one message, what rings", "%d wrong\n         %s" % (len(bad), "\n         ".join(bad[:4])))


def main():
    work, bad = pathlib.Path(tempfile.mkdtemp(prefix="t148-tree-")), 0
    want = [p for p in (steps, power, clock, shell) if p.__name__ in sys.argv[1:] or not sys.argv[1:]]
    try:
        A.TREE["qs"] = A.real("qs")
        A.TREE["dir"] = work / "quickshell"
        if shell in want:
            shutil.copytree(A.QS, A.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))

        def one(job):
            P, t = A.Part("T-0148", job.__name__), time.monotonic()
            try:
                if job is shell and not A.TREE["qs"]:
                    P.ok(False, "qs is not installed, so the real QML could not be run")
                else:
                    job(P)
            except Exception:  # noqa: BLE001 - a part that breaks is a failure, the others still count
                P.ok(False, "the part ran to its end", traceback.format_exc()[-900:])
            print("\n%s: %s (%.0f s)\n%s" % (P.name, P.title, time.monotonic() - t, "\n".join(P.rows)), flush=True)
            return P.bad
        with concurrent.futures.ThreadPoolExecutor(2) as ex:                # the shell mostly waits: the others run beside it
            bad = sum(ex.map(lambda jobs: sum(map(one, jobs)), [[j for j in want if j is shell], [j for j in want if j is not shell]]))
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("\ntest_t0148_stops: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
