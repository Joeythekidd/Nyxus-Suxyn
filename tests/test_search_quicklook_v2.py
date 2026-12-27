#!/usr/bin/env python3
"""T-0119: search v2 in Start (W2-16) and one Quick Look for Files, Open/Save and Start (W2-17).

  find    startfind.py: the order of matches, typing mistakes, searching inside documents and what it leaves out, the
          list of what was opened (off, on, forgotten), a search that is stopped, Quick Look's pages
  calc    StartCalc.js under node: currency from the cached rates, and names with abbreviations or mistakes
  start   the real Launcher.qml: ranking, currency, inside documents, learning on and off, Space and the preview's keys
  live    startfind.py resident: new files are found by themselves (inotify), what it can not watch by the crawl, one per
          person, gone with its shell
  desk    Space on a desktop icon: the real key handler and socket of nyxus_desktop.py, `qs ipc call` to the real
          Launcher.qml, the shared preview, and Enter back to the desktop
  files   the real Files.qml: the shared preview, PDF pages, the player, and the keys going back

Everything runs in throwaway homes with made-up files, on the "offscreen" platform: no display, no bus, no network. The
Start menu is a layer surface, which needs a compositor, so the copy under test has its windows changed to plain
ones and nothing else. The bench is the one of test_audit_pack_data_safety.py.

Run: python3 -I -B tests/test_search_quicklook_v2.py     (exit 0 = PASS; under a minute)
     NYX_ONLY=find,calc ... runs some parts only
"""
import concurrent.futures, importlib.util, json, os, pathlib, re, shutil, signal, stat, subprocess, sys, tempfile, time, traceback

HERE = pathlib.Path(__file__).resolve().parent
QS = HERE.parent / "quickshell"
spec = importlib.util.spec_from_file_location("t90_bench", HERE / "test_audit_pack_data_safety.py")
B = importlib.util.module_from_spec(spec)
spec.loader.exec_module(B)
FEED = {"base": "EUR", "asOf": "2026-12-21", "source": "European Central Bank", "rates": {"USD": 1.08, "GBP": 0.85, "JPY": 165.2, "KRW": 1700}}


def pdf(path, pages):
    """A small PDF with `pages` pages, each saying its number."""
    objs = ["<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Count %d /Kids [%s] >>" % (pages, " ".join("%d 0 R" % (4 + 2 * i) for i in range(pages))),
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"]
    for i in range(pages):
        text = "BT /F1 40 Tf 60 400 Td (Page %d) Tj ET" % (i + 1)
        objs += ["<< /Type /Page /Parent 2 0 R /MediaBox [0 0 400 600] /Contents %d 0 R /Resources << /Font << /F1 3 0 R >> >> >>" % (5 + 2 * i),
                 "<< /Length %d >>\nstream\n%s\nendstream" % (len(text), text)]
    out, at = "%PDF-1.4\n", []
    for n, o in enumerate(objs, 1):
        at.append(len(out))
        out += "%d 0 obj\n%s\nendobj\n" % (n, o)
    x = len(out)
    out += "xref\n0 %d\n0000000000 65535 f \n%s" % (len(objs) + 1, "".join("%010d 00000 n \n" % a for a in at))
    path.write_text(out + "trailer << /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, x))


def wav(path, secs=20):
    import wave
    with wave.open(str(path), "wb") as f:
        f.setnchannels(1); f.setsampwidth(2); f.setframerate(8000)
        f.writeframes(b"\0\0" * 8000 * secs)


def home(w):
    h = w / "h"
    for p, text in (("Documents/report.txt", "x"), ("Documents/report-draft.txt", "x"), ("Documents/my report.txt", "x"), ("Documents/prereports.txt", "x"),
                    ("report/other.txt", "x"), ("Pictures/wallpaper-dawn.png", "x"), ("Documents/annual_report.txt", "one\nThe marmalade budget is 40.\n"),
                    ("Notes/jam.md", "marmalade\n"), ("Documents/passwords.txt", "marmalade\n"), ("Documents/.hidden.txt", "marmalade\n"),
                    ("Projects/app/node_modules/x.js", "marmalade\n"), ("Documents/secret/plain.txt", "marmalade\n"), ("Elsewhere/far.txt", "marmalade\n"),
                    ("Documents/meeting.txt", "".join("line %d\n" % i for i in range(3000)))):
        B.put(h / p, text)
    pdf(h / "Documents/manual.pdf", 3)
    wav(h / "Documents/tone.wav")
    B.link(w, "rg", "grep", "fd", "pdftoppm", "pdfinfo", "python3", "ffprobe", "file")
    return h


def find(w, *a, **more):
    r = subprocess.run([sys.executable, "-B", str(QS / "startfind.py"), *a], env=B.env(w, **more), capture_output=True, text=True, timeout=30)
    return B.last_json(r.stdout) if r.returncode == 0 else {"rc": r.returncode, "err": r.stderr[-600:]}


def part_find(P):
    names = lambda j: [f["name"] for f in j.get("files", [])]
    with B.room("find") as w:
        h = home(w)
        find(w, "build")
        j = find(w, "q", "report")
        P.ok(names(j)[:4] == ["report.txt", "report-draft.txt", "my report.txt", "annual_report.txt"] and names(j)[4] == "prereports.txt",
             "the whole name first, then its start, a word in it, then inside it", names(j))
        P.ok(names(j)[-1] == "other.txt" and [d["name"] for d in j["dirs"]] == ["report"] and j["total"] == 7, "a file only its folder matches comes last; the count is of all", j)
        P.ok(names(find(w, "q", "annual report"))[:1] == ["annual_report.txt"], "words match across _ and -", find(w, "q", "annual report"))
        for typed, want in (("reprot", "report.txt"), ("rport", "report.txt"), ("reportt", "report.txt"), ("wallpapre", "wallpaper-dawn.png"),
                            ("wllpapre", "wallpaper-dawn.png"), ("annaul report", "annual_report.txt"), ("meetnig", "meeting.txt")):
            j = find(w, "q", typed)
            P.ok(names(j)[:1] == [want] and j["files"][0].get("near") is True, "typed “%s”: finds %s, marked as a similar name" % (typed, want), j)
        P.ok(not names(find(w, "q", "zzqqxx")) and not names(find(w, "q", "rpt")), "nothing near, or a word too short to guess at: nothing", find(w, "q", "rpt"))
        P.ok(not any(f.get("near") for f in find(w, "q", "report")["files"]), "names that match as typed are not marked")
        a, b = find(w, "q", "report"), None
        (w / "bin/rg").unlink()
        b = find(w, "q", "report")
        P.ok(names(a) == names(b) and names(find(w, "q", "reprot"))[:1] == ["report.txt"], "without ripgrep, grep gives the same answers", b)
        B.link(w, "rg")
        P.ok(find(w, "q", "a(b[c*")["state"] == "ok", "signs that mean something in a pattern are only text", find(w, "q", "a(b[c*"))

        # a word that is in very many paths
        idx = h / ".cache/nyxus/startfind/index.txt"
        good = idx.read_text()
        idx.write_text("".join("%s/zdeep/a/b/c/xreportx%d.txt\n" % (h, i) for i in range(30000)) + good)
        j = find(w, "q", "report")
        P.ok(names(j)[:2] == ["report.txt", "report-draft.txt"] and j["total"] == 30007, "with 30,000 weaker matches ahead of them the best ones still come first", (names(j)[:3], j.get("total")))
        idx.write_text(good)

        # inside documents
        j = find(w, "c", "marmalade")
        P.ok(sorted(names(j)) == ["annual_report.txt", "jam.md"], "inside documents: found by what they say; no dot-file, password file, secret folder, node_modules or other folder", names(j))
        P.ok(any(f["line"] == 2 and "marmalade budget" in f["text"] for f in j["files"]), "with the line it is on", j)
        P.ok(find(w, "c", "ma")["files"] == [], "two letters are not searched for")

        # what was opened
        use = h / ".local/state/nyxus/start-usage.json"
        key = "@file:%s" % (h / "Documents/prereports.txt")
        P.ok(not use.exists(), "searching writes nothing down")
        for _ in range(3):
            find(w, "used", key)
        P.ok(use.exists() and stat.S_IMODE(use.stat().st_mode) == 0o600 and json.loads(use.read_text())["items"][key][0] > 2.9, "what was opened is counted, readable by its owner only", use.exists() and use.read_text())
        n = names(find(w, "q", "report"))
        P.ok(n[0] == "report.txt" and n.index("prereports.txt") < n.index("my report.txt"), "opened often: ahead of a slightly better match, not of the whole name", n)
        d = json.loads(use.read_text()); d["items"][key][1] -= 120 * 86400; use.write_text(json.dumps(d))
        n = names(find(w, "q", "report"))
        P.ok(n.index("prereports.txt") > n.index("my report.txt"), "four months later it has worn off", n)
        for k in ("@run:rm x", "@web:q", "@filesearch:q", "@file:%s/.ssh/config" % h):
            find(w, "used", k)
        P.ok(list(json.loads(use.read_text())["items"]) == [key], "a command, a web search and a hidden file are never written down", use.read_text())
        use.write_text("{broken")
        P.ok(names(find(w, "q", "report"))[:1] == ["report.txt"], "a damaged list does not stop the search")
        find(w, "used", "@desk:a"); find(w, "used", "@desk:b"); find(w, "forget", "@desk:a")
        P.ok(list(json.loads(use.read_text())["items"]) == ["@desk:b"], "one entry can be forgotten", use.read_text())
        find(w, "forget")
        P.ok(not use.exists(), "Forget removes the file")

        # stopped
        (w / "bin/rg").unlink()
        B.stub(w, "rg", "echo $$ > %s/rgpid; exec %s 30" % (w, B.real("sleep")))
        p = subprocess.Popen([sys.executable, "-B", str(QS / "startfind.py"), "q", "report"], env=B.env(w), stdout=subprocess.PIPE)
        end = time.monotonic() + 5
        while not (w / "rgpid").exists() and time.monotonic() < end:
            time.sleep(0.05)
        time.sleep(0.2)
        p.send_signal(signal.SIGTERM)
        p.wait(5)
        p.stdout.close()
        pid = int((w / "rgpid").read_text())
        time.sleep(0.2)
        gone = not os.path.exists("/proc/%d" % pid) or open("/proc/%d/stat" % pid).read().split(")")[1].split()[0] == "Z"
        P.ok(gone, "a search Start gives up on does not leave its program running")

    with B.room("look") as w:
        h = home(w)
        doc = str(h / "Documents/manual.pdf")
        a, b = find(w, "look", doc), find(w, "look", doc, "3")
        P.ok(a.get("pages") == 3 and a.get("page") == 1 and b.get("page") == 3 and a.get("src") != b.get("src") and open(b["src"], "rb").read(4) == b"\x89PNG", "a PDF: any page as a picture, and how many there are", (a, b))
        P.ok(find(w, "look", doc, "99").get("page") == 3 and find(w, "look", doc, "0").get("page") == 1, "a page number out of range is the nearest page")
        d = pathlib.Path(a["src"]).parent
        P.ok(str(d).startswith(str(w / "r")) and stat.S_IMODE(d.stat().st_mode) == 0o700, "the pictures live in the session's own folder", d)
        for i in range(60):
            (d / ("%032x.png" % i)).write_bytes(b"x"); os.utime(d / ("%032x.png" % i), (i, i))
        (d / "keep.txt").write_text("x")
        find(w, "look", doc, "2")
        P.ok(len(list(d.glob("*.png"))) == 40 and (d / "keep.txt").exists(), "at most 40 are kept", len(list(d.glob("*.png"))))
        j = find(w, "look", str(h / "Documents/meeting.txt"))
        P.ok(j.get("kind") == "text" and "line 2999" in j["text"] and j.get("cut") is False, "a text file, whole")
        bad = B.put(h / "Documents/bad.pdf", "%PDF-1.4 nonsense")
        j = find(w, "look", str(bad))
        P.ok(j.get("ok") is False and j.get("error"), "a broken PDF is told", j)


CALC = r"""
const fs = require("fs"), vm = require("vm"), c = {}; vm.createContext(c);
vm.runInContext(fs.readFileSync(process.argv[2], "utf8").replace(".pragma library", ""), c);
const F = JSON.parse(process.argv[3]), t = q => { const a = c.answer(q, F); return a && a.text; }, out = {};
out.money = ["20 usd in eur", "$20 to pounds", "20€ in $", "1,000 eur in yen", "5 pounds to dollars", "1 won in eur", "€5 in £", "convert 20 dollars to euros", "1000000 eur to usd"].map(t);
out.not = ["5 pounds in kg", "5 ft in cm", "12*7.5", "72 f to c", "5 abc in xyz", "20 usd in", "usd in eur", "20 usd in chf"].map(t);
out.line = c.answer("20 usd in eur", F).line; out.copy = c.answer("1000000 eur to usd", F).copy;
out.none = [c.answer("20 usd in eur", null), c.answer("20 usd in eur"), !!c.moneyQuery("20 usd in eur", null), !!c.moneyQuery("5 ft in cm", null)];
out.age = [c.moneyAge(F, Date.parse("2026-12-31")), c.moneyAge({}, 0)];
out.tier = [["visual studio code", "vis"], ["visual studio code", "stu"], ["visual studio code", "udio"], ["visual studio code", "vsc"], ["visual studio code", "xyz"], ["files", "f"]].map(a => c.matchTier(...a));
out.near = [["settings", "setings"], ["settings", "sttigns"], ["bluetooth", "blutooth"], ["files", "fils"], ["calculator", "clock"], ["mail", "mal"], ["visual studio code", "visul studio"], ["wi-fi", "wfi"], ["calculator", "calculatr"]].map(a => c.near(...a));
console.log(JSON.stringify(out));
"""


def part_calc(P):
    with B.room("calc") as w:
        (w / "t.js").write_text(CALC)
        r = subprocess.run([B.real("node"), str(w / "t.js"), str(QS / "StartCalc.js"), json.dumps(FEED)], capture_output=True, text=True, timeout=30)
        o = B.last_json(r.stdout)
        if not P.ok(bool(o), "StartCalc.js runs", r.stderr[-900:]):
            return
    P.ok(o["money"] == ["18.52 EUR", "15.74 GBP", "21.60 USD", "165,200 JPY", "6.35 USD", "0.000588 EUR", "4.25 GBP", "18.52 EUR", "1,080,000.00 USD"], "currency: codes, signs and words", o["money"])
    P.ok(o["not"][:4] == ["2.267962 kg", "152.4 cm", "90", "22.22 °C"] and o["not"][4:] == [None] * 4, "pounds of weight, units and sums are what they were; no rate means no answer", o["not"])
    P.ok("European Central Bank" in o["line"] and "21 Dec 2026" in o["line"] and o["copy"] == "1080000.00", "the answer names its source and day; the copied number has no commas", o)
    P.ok(o["none"] == [None, None, True, False], "without rates nothing is made up, and the question is still understood", o["none"])
    P.ok(o["age"] == [10, -1], "how old the rates are", o["age"])
    P.ok(o["tier"] == [0, 1, 2, 4, -1, 0], "names: start, word, inside, first letters, no", o["tier"])
    P.ok(o["near"][0] == 1 and o["near"][2] == 1 and o["near"][3] == 1 and o["near"][4] == -1 and o["near"][5] == -1 and o["near"][6] == 1 and o["near"][8] == 1, "names with a mistake", o["near"])


def offscreen(text):
    """Launcher.qml as an ordinary window: its layer-shell lines need a compositor."""
    text, n = re.subn(r"^ +(?:WlrLayershell\.|exclusionMode|anchors \{ bottom: true; left: true).*\n", "", text, flags=re.M)
    text, m = re.subn(r"^    margins \{.*?^    \}\n", "", text, count=1, flags=re.M | re.S)
    text, windows = re.subn(r"^( *)PanelWindow \{", r"\1FloatingWindow {", text, flags=re.M)      # Start, and the desktop's preview
    return text, n == 10 and m == 1 and windows == 2


FAST = "import sys; sys.path.insert(0, %r); import signal, startfind as s\nfor k, v in %r.items(): setattr(s, k, v)\nsignal.signal(signal.SIGTERM, s._leave); sys.exit(s.resident())"


class Stay:
    """A resident that runs while the block does. With settings (CRAWL ...) in place of the real ones, or as it is."""
    def __init__(self, w, via=(), **settings):
        self.w = w
        cmd = [sys.executable, "-B"] + (["-c", FAST % (str(QS), settings)] if settings else [str(QS / "startfind.py"), "resident"])
        self.p = subprocess.Popen(list(via) + cmd, env=B.env(w), stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)

    def __enter__(self):
        return self

    def stop(self):
        self.p.terminate()
        try: self.p.wait(5)
        except subprocess.TimeoutExpired: self.p.kill()
        return self.p.returncode

    def __exit__(self, *_):
        if self.p.poll() is None: self.stop()
        self.p.stdout.close()


def until(test, secs=15):
    end = time.monotonic() + secs
    while True:
        v = test()
        if v or time.monotonic() > end:
            return v
        time.sleep(0.1)


def paths(w, q):
    return [f["path"] for f in find(w, "q", q).get("files", [])]


def held(c):
    return (c / "resident.lock").exists() and (c / "resident.lock").read_text()


def part_live(P):
    with B.room("live") as w:
        h = home(w)
        c = h / ".cache/nyxus/startfind"
        with Stay(w) as r:
            P.ok(until(lambda: held(c) == "full"), "it makes the first index by itself and watches every folder", held(c))
            first = (c / "index.txt").stat()
            same = lambda: ((c / "index.txt").stat().st_ino, (c / "index.txt").stat().st_mtime_ns) == (first.st_ino, first.st_mtime_ns)
            new = B.put(h / "Documents/zebra-plan.txt")
            t = time.monotonic()
            P.ok(until(lambda: paths(w, "zebra") == [str(new)]) and same(), "a new file is found, without a rebuild", (paths(w, "zebra"), same()))
            P.ok(time.monotonic() - t < 8, "within seconds", time.monotonic() - t)
            P.ok(paths(w, "zebar") == [str(new)], "and with a typing mistake", paths(w, "zebar"))
            deep = B.put(h / "Projects/okapi/a/b/okapi-notes.txt")
            P.ok(until(lambda: str(deep) in paths(w, "okapi-notes")), "in folders made a moment before it", paths(w, "okapi"))
            later = B.put(deep.parent / "okapi-later.txt")
            P.ok(until(lambda: str(later) in paths(w, "okapi-later")), "and later in such a folder", paths(w, "okapi"))
            (h / "Projects/okapi").rename(h / "Documents/tapir")
            moved = h / "Documents/tapir/a/b"
            P.ok(until(lambda: paths(w, "okapi-notes") == [str(moved / "okapi-notes.txt")]), "a folder that moved: its files are found where they are now, once", paths(w, "okapi-notes"))
            B.put(moved / "after-move.txt")
            P.ok(until(lambda: paths(w, "after-move") == [str(moved / "after-move.txt")]), "and what is made in it after that", paths(w, "after-move"))
            B.put(h / "Documents/.quagga.txt"); B.put(h / "Projects/node_modules/quagga.js"); B.put(h / "Documents/quagga.tmp").unlink()
            B.put(h / "Documents/quagga-real.txt")
            until(lambda: paths(w, "quagga"))
            P.ok(paths(w, "quagga") == [str(h / "Documents/quagga-real.txt")] and "quagga.tmp" not in (c / "fresh.txt").read_text(),
                 "dot-files, node_modules and what is gone again are left out", (c / "fresh.txt").read_text())
            B.put(h / "Documents/quagga.tmp")
            P.ok(until(lambda: str(h / "Documents/quagga.tmp") in paths(w, "quagga")), "what comes back is new again")
            j = find(w, "q", "zebra")
            new.unlink(); B.put(new); time.sleep(1.5)
            P.ok(find(w, "q", "zebra")["total"] == j["total"] == 1, "a file that is written again is listed once", find(w, "q", "zebra"))
            find(w, "ensure", "0")
            time.sleep(1)
            P.ok(same(), "Start and Files do not start rebuilds while it watches everything")
            two = subprocess.run([sys.executable, "-B", str(QS / "startfind.py"), "resident"], env=B.env(w), capture_output=True, text=True, timeout=30)
            P.ok(two.returncode == 0 and r.p.poll() is None, "a second one leaves", two)
            cpu = lambda: sum(int(x) for x in open("/proc/%d/stat" % r.p.pid).read().rsplit(")", 1)[1].split()[11:13])
            a = cpu(); time.sleep(2)
            P.ok(cpu() - a <= 1, "with nothing going on it does nothing", cpu() - a)
            P.ok(r.stop() == 143 and not (c / "build.lock").exists(), "told to stop, it stops", r.p.returncode)
        off = B.put(h / "Documents/while-away.txt"); B.put(h / "Documents/away/deep.txt")
        with Stay(w):
            P.ok(until(lambda: paths(w, "while-away") == [str(off)] and paths(w, "deep.txt")) and same(), "what was made while it was not running is found when it is back", paths(w, "away"))


def part_crawl(P):
    with B.room("crawl") as w:
        h = home(w)
        c = h / ".cache/nyxus/startfind"
        far = h / "Elsewhere/x/y/z"
        far.mkdir(parents=True)
        with Stay(w, WATCHES=4, CRAWL=1.0):
            P.ok(until(lambda: held(c) == "part"), "more folders than it may watch: it says so", held(c))
            B.put(far / "narwhal.txt")
            P.ok(until(lambda: paths(w, "narwhal"), 25), "a file in a folder it does not watch is found by the next crawl", (c / "index.txt").read_text())
            (h / "Documents/meeting.txt").unlink()
            P.ok(until(lambda: "meeting.txt" not in (c / "index.txt").read_text(), 25), "and a name that is gone leaves the index")

    with B.room("many") as w:
        h = home(w)
        c = h / ".cache/nyxus/startfind"
        with Stay(w, FRESH_MAX=50, CRAWL=2.0):
            until(lambda: held(c) == "full")
            for i in range(400):
                B.put(h / ("Documents/herd/gnu-%03d.txt" % i))
            P.ok(until(lambda: find(w, "q", "gnu-")["total"] == 400, 25), "very many at once: all of them, by a crawl", find(w, "q", "gnu-")["total"])

    with B.room("during") as w:
        h = home(w)
        c = h / ".cache/nyxus/startfind"
        (w / "bin/fd").unlink()
        B.stub(w, "fd", "%s \"$@\"; touch %s/listed; exec %s 2" % (B.real("fd"), w, B.real("sleep")))
        B.link(w, "touch")
        with Stay(w):
            until(lambda: (w / "listed").exists())
            B.put(h / "Documents/ibex.txt")
            P.ok(until(lambda: paths(w, "ibex")) and "ibex" not in (c / "index.txt").read_text(), "a file made while the index was being made is not missed", paths(w, "ibex"))
        shutil.rmtree(c)
        (w / "listed").unlink()
        with Stay(w) as r:
            until(lambda: (w / "listed").exists())
            r.stop()
            P.ok(not list(c.glob("*.tmp")) and not (c / "build.lock").exists(), "stopped in the middle of a crawl it leaves nothing behind", list(c.iterdir()))
        # the shell that started it is killed
        (c / "resident.lock").unlink()
        with Stay(w, via=[B.real("bash"), "-c", '"$@" & echo $!; wait', "sh"], CRAWL=1.0) as r:
            pid = int(r.p.stdout.readline())
            until(lambda: held(c))
            r.p.kill(); r.p.wait()
            gone = lambda: not os.path.exists("/proc/%d" % pid) or open("/proc/%d/stat" % pid).read().rsplit(")", 1)[1].split()[0] == "Z"
            P.ok(until(gone), "it ends with the shell that started it")
            if not gone(): os.kill(pid, signal.SIGKILL)


# The desktop's own code without a screen: its key handler, Quick Look and socket as they are, on icons that are only names and places.
DESK = r"""
import json, os, sys, threading, time, types
sys.path.insert(0, sys.argv[1])
import nyxus_desktop as D
from gi.repository import Gdk, GLib
def say(k, **v): print(json.dumps(dict(v, step=k)), flush=True)
class Surface:
    _on_key, quick_look, _open_entry = D.DesktopSurface._on_key, D.DesktopSurface.quick_look, D.DesktopSurface._open_entry
    monitor = types.SimpleNamespace(get_connector=lambda: "NONE-1")
    def _icon_position(self, i): return i._pos
def icon(name, x, y): return types.SimpleNamespace(entry=D.DesktopEntry(D.DESKTOP_DIR / name), _pos=(x, y), is_selected=False, _renaming=False)
s = Surface()
s.icons = [icon("app.desktop", 100, 0), icon("manual.pdf", 0, 0), icon("note.txt", 0, 90), icon("a, b [c] \u201cd\u201d.txt", 200, 0)]
app = types.SimpleNamespace(windows_by_monitor={"NONE-1": s})
app.open_icon = types.MethodType(D.DesktopApp.open_icon, app)
D.IPCServer(app).start()
modes = []
D.LayerShell = types.SimpleNamespace(KeyboardMode=D.LayerShell.KeyboardMode, set_keyboard_mode=lambda _w, m: modes.append({0: "none", 1: "exclusive", 2: "on-demand"}[int(m)]))
class Keys:
    _kb_on, _take_source = False, 0
    _set_keyboard, _take_keyboard = D.DesktopSurface._set_keyboard, D.DesktopSurface._take_keyboard
    _took_keyboard, _cancel_take = D.DesktopSurface._took_keyboard, D.DesktopSurface._cancel_take
def turns(*what):
    k = Keys(); modes.clear()
    for f in what: f(k)
    time.sleep(0.4)
    return list(modes)
press = lambda k, m=0: s._on_key(None, k, 0, Gdk.ModifierType(m))
def pick(*n):
    for i in s.icons: i.is_selected = i.entry.path.name in n
def talk():
    try:
        for line in sys.stdin:
            say("did", did=eval(line))
    finally:
        loop.quit()
loop = GLib.MainLoop()
threading.Thread(target=talk, daemon=True).start()
loop.run()
"""


def part_desk(P):
    try:
        r = subprocess.run([sys.executable, "-c", "import gi; gi.require_version('Gtk','4.0'); gi.require_version('Gtk4LayerShell','1.0')"], capture_output=True, text=True, timeout=30)
    except subprocess.TimeoutExpired:
        r = None
    if not r or r.returncode:
        return P.skip("GTK 4 and gtk4-layer-shell are not installed")
    # a socket's path may be 107 characters long, and Quickshell adds 60 to the runtime folder's
    with B.room("desk") as w, tempfile.TemporaryDirectory(prefix="t9-", dir=None if len(tempfile.gettempdir()) < 32 else "/tmp") as run:
        env = B.env(w, XDG_RUNTIME_DIR=run)
        h = home(w)
        pdf_ = h / "Desktop/manual.pdf"
        pdf_.parent.mkdir()
        pdf(pdf_, 3)
        B.put(h / "Desktop/a, b [c] \u201cd\u201d.txt", "x")
        B.put(h / "Desktop/note.txt", "remember the milk\n")
        B.put(h / "Desktop/app.desktop", "[Desktop Entry]\nType=Application\nName=App\nExec=desk-app --go\n")
        for t in ("notify-send", "xdg-open", "desk-app", "gio"):
            B.stub(w, t)
        entry = B.TREE["dir"] / "zz_t90_desk.qml"
        B.stub(w, "qs", 'shift; exec "%s" ipc -p "%s" "$@"' % (B.TREE["qs"], entry))
        d = subprocess.Popen([sys.executable, "-B", "-c", DESK, str(HERE.parent / "opt/nyxus/desktop")], env=env, text=True,
                             stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)

        def did(what):
            d.stdin.write(what + "\n"); d.stdin.flush()
            return B.last_json(d.stdout.readline()).get("did")

        def ipc(*a):
            r = subprocess.run([str(w / "bin/qs"), "ipc", "call", "quicklook", *a], env=env, capture_output=True, text=True, timeout=10)
            return B.last_json(r.stdout) or r.stdout.strip()
        state = lambda **want: until(lambda: (lambda j: j if isinstance(j, dict) and all(j.get(k) == v for k, v in want.items()) else None)(ipc("state"))) or ipc("state")
        press = "press(Gdk.KEY_space)"
        try:
            # before there is a shell
            P.ok(did("(pick(), %s)[1]" % press) is False and not B.calls(w, "qs"), "nothing selected: Space is not ours")
            P.ok(did("(pick('note.txt'), %s)[1]" % press) is True and B.soon(w, "notify-send"), "no shell: it says that there is no preview", B.calls(w))
            P.ok(did("(setattr(s.icons[2], '_renaming', True), %s, setattr(s.icons[2], '_renaming', False))[1]" % press) is False, "while a name is typed a space is a space")
            # a click with the mouse held still: Hyprland gives the keyboard to an exclusive layer only
            a, b, c = did("[turns(lambda k: k._set_keyboard(True)), turns(lambda k: k._set_keyboard(True), lambda k: k._cancel_take()), turns(lambda k: k._set_keyboard(True), lambda k: k._set_keyboard(False))]")
            P.ok(a == ["on-demand", "exclusive", "on-demand"], "selecting an icon takes the keyboard, and does not keep it for itself", a)
            P.ok(b == ["on-demand"] and c == ["on-demand", "none"], "not when a menu opens or the selection is gone", (b, c))
            n = len(B.calls(w, "qs"))
            P.ok(did("press(Gdk.KEY_space, 4)") is False and len(B.calls(w, "qs")) == n, "Ctrl+Space is not ours")
            with concurrent.futures.ThreadPoolExecutor(1) as pool:
                shell = pool.submit(B.qml, w, "desk", DESKQML, 60, W=w, XDG_RUNTIME_DIR=run)
                try:
                    if not P.ok(isinstance(until(lambda: isinstance(ipc("state"), dict) and ipc("state"), 40), dict), "the shell answers"):
                        return
                    did("(pick('manual.pdf'), %s)[1]" % press)
                    j = state(mode="pdf", pages=3)
                    if not P.ok(j == {"path": str(pdf_), "at": 0, "of": 4, "mode": "pdf", "page": 1, "pages": 3}, "Space on a PDF on the desktop: the shared preview, with its pages", j):
                        return
                    ipc_key(w, "Page"); j = state(page=2)
                    P.ok(j["page"] == 2, "Page Down turns the page", j)
                    ipc_key(w, "Down"); j = state(mode="text")
                    P.ok(j["path"].endswith("note.txt") and j["at"] == 1, "the next icon down the column", j)
                    ipc_key(w, "Space"); j = state(of=0)
                    P.ok(j["of"] == 0 and j["mode"] == "", "Space closes it", j)
                    did("(pick('app.desktop', 'note.txt'), %s)[1]" % press)
                    j = state(mode="text")
                    P.ok(j["of"] == 2 and j["path"].endswith("note.txt"), "several selected: only those", j)
                    ipc_key(w, "Enter")
                    P.ok(any("Desktop/note.txt" in c for c in B.soon(w, "xdg-open")) and state(of=0)["of"] == 0, "Enter opens the file and closes the preview", B.calls(w))
                    did("(pick('app.desktop'), %s)[1]" % press); state(of=4)
                    ipc_key(w, "Enter")
                    P.ok(B.soon(w, "desk-app") == ["desk-app --go"], "Enter on an app icon starts the app, as a double-click does", B.calls(w))
                    did("(app.open_icon('/etc/passwd'), app.open_icon(str(D.HOME / 'Documents/meeting.txt')))"); time.sleep(0.3)
                    P.ok(len(B.calls(w, "xdg-open")) == 1, "the desktop opens nothing that is not on it", B.calls(w, "xdg-open"))
                    P.ok(ipc("preview", '{"files": ["relative"]}') == ipc("preview", '{"files": []}') == ipc("preview", "{") == "bad list", "a list that is not one is refused")
                finally:
                    ipc_key(w, "quit")
                    rows, log = shell.result()
            bad = [ln for ln in log.splitlines() if re.search(r"(Launcher|QuickLook|StartSlab)\.qml.*(Error|undefined)", ln)]
            P.ok(not bad, "no script errors", bad[:4])
        finally:
            d.stdin.close()
            try: d.wait(5)
            except subprocess.TimeoutExpired: d.kill()
            err = d.stderr.read()
            P.ok("Traceback" not in err, "no error in the desktop's code", err[-900:])


# keys arrive through a file: a key press can not be sent to a window without a screen. They go where the window's own handler sends them.
DESKQML = r"""
    Launcher { id: starts }
    FileView { id: keys; path: Quickshell.env("W") + "/key"; watchChanges: true; printErrors: false; onFileChanged: reload(); onLoaded: {
        const k = text().trim().split(" ")[0], map = { Page: Qt.Key_PageDown, Down: Qt.Key_Down, Space: Qt.Key_Space, Enter: Qt.Key_Return }, l = starts.pane();
        if (k === "quit") Qt.quit();
        else if (map[k] !== undefined && l.deskLook && !l.deskLook.key(map[k], 0)) l.deskKey(map[k]); } }
    property var plan: [ [function () { return false; }, function () { }] ]
"""


def ipc_key(w, name):
    ipc_key.n = getattr(ipc_key, "n", 0) + 1
    (w / "key.new").write_text("%s %d" % (name, ipc_key.n))
    os.replace(w / "key.new", w / "key")


START = r"""
    Launcher { id: starts }
    property var l: null                    // Start has a window on each screen since T-0097; this is the one it opens in
    function names() { return l.resultRows.map(function (r) { return r.name; }); }
    function type(q) { Bus.launcherOpen = true; l.setSearchText(q); }
    function press(k) { return l.kbKey({ key: k, modifiers: 0 }); }
    function find(o, d) { if (!o || d > 6) return null; if (o.scrimRadius !== undefined && o.hint !== undefined) return o;
        var k = o.children || []; for (var i = 0; i < k.length; i++) { var h = find(k[i], d + 1); if (h) return h; } return null; }
    property var ql: null
    function there() { return l.homeHits.q === l.query.trim() && l.homeHits.state === "ok"; }
    property var plan: [
        [900, function () { l = starts.pane(); ql = find(l.contentItem, 0); type("setings"); }],
        [300, function () { say("typo", { n: names() }); type("wfi"); }],
        [200, function () { say("short", { n: names() }); type("50 usd in gbp"); }],
        [300, function () { say("money", { a: l.answer ? l.answer.text : "", n: names() }); type("50 usd in sek"); }],
        [function () { return there(); }, function () { say("norate", { a: l.answer, n: names(), e: l.resultRows.map(function (r) { return r.exec; }) }); type("learn"); }],
        [300, function () { say("own", { n: names(), on: l.learns }); l.launch("@learn:on"); }],
        [300, function () { say("on", { n: names(), on: l.learns, open: Bus.launcherOpen }); type("marmalade"); }],
        [function () { return there(); }, function () { say("ask", { n: names(), e: l.resultRows.map(function (r) { return r.exec; }) }); l.launch(l.resultRows.filter(function (r) { return r.exec.indexOf("@inside:") === 0; })[0].exec); }],
        [function () { return l.insideHits.state === "ok"; }, function () { say("inside", { n: names(), sub: l.resultRows.map(function (r) { return r.sub || ""; }), sec: l.kbSec, idx: l.kbIdx }); type("manual.pdf"); }],
        [function () { return there(); }, function () { say("space0", { mine: press(Qt.Key_Space), look: l.lookPath });
             for (var i = 0; i < 12 && !l.pathAt(l.kbSec, l.kbIdx); i++) press(Qt.Key_Down);
             press(Qt.Key_Space); say("space1", { look: l.lookPath }); }],
        [function () { return ql && ql.pages === 3 && !!ql.look.src; }, function () { say("pdf", { mode: ql.mode, vis: ql.visible, page: ql.page, facts: ql.facts() }); press(Qt.Key_PageDown); press(Qt.Key_PageDown); press(Qt.Key_PageDown); }],
        [function () { return ql.look.page === 3; }, function () { say("page3", { page: ql.page, src: ql.look.src, typed: press(Qt.Key_A), q: l.query }); press(Qt.Key_Escape);
             say("esc", { look: l.lookPath, open: Bus.launcherOpen, q: l.query }); type("tone.wav"); }],
        [function () { return there(); }, function () { for (var i = 0; i < 12 && !l.pathAt(l.kbSec, l.kbIdx); i++) press(Qt.Key_Down); press(Qt.Key_Space); }],
        [function () { return !!ql.player; }, function () { say("tone", { mode: ql.mode, playing: ql.player.playing }); Bus.launcherOpen = false; }],
        [300, function () { say("shut", { look: l.lookPath, player: !!ql.player }); type("report"); }],
        [function () { return there(); }, function () { say("rank", { n: names() }); l.openPath(HOMEDIR + "/Documents/prereports.txt"); }],
        [900, function () { type("learn"); l.launch("@learn:off"); say("off", { on: l.learns }); }],
        [900, function () { Qt.quit(); }] ]
"""


def part_start(P):
    with B.room("start") as w:
        h = home(w)
        B.put(h / ".cache/nyxus/rates.json", json.dumps(FEED))
        find(w, "build")
        rows, log = B.qml(w, "start", START.replace("HOMEDIR", json.dumps(str(h))), 45, W=w)
        if not B.got_all(P, rows, ("typo", "short", "money", "norate", "own", "on", "ask", "inside", "space0", "space1", "pdf", "page3", "esc", "tone", "shut", "rank", "off"), rows and log or log, "Start"):
            return
        P.ok(rows["typo"]["n"][:1] == ["Settings"], "“setings” finds Settings", rows["typo"])
        P.ok(rows["money"]["a"] == "39.35 GBP" and not any("exchange rates" in n for n in rows["money"]["n"]), "currency is answered from the cached rates", rows["money"])
        P.ok(rows["norate"]["a"] is None and "@currency" in rows["norate"]["e"], "a rate that is not there: a row that opens the Calculator, no made-up number", rows["norate"])
        P.ok(rows["own"]["n"][:1] == ["Learn from what I open"] and rows["own"]["on"] is False, "learning is off, and can be found by typing it", rows["own"])
        P.ok(rows["on"]["on"] is True and rows["on"]["open"] and rows["on"]["n"][:2] == ["Stop learning from what I open", "Forget what I opened"], "turned on there and then", rows["on"])
        P.ok(any(e == "@inside:marmalade" for e in rows["ask"]["e"]) and "jam.md" not in rows["ask"]["n"], "looking inside documents is offered, not done", rows["ask"])
        P.ok({"jam.md", "annual_report.txt"} <= set(rows["inside"]["n"]) and "passwords.txt" not in rows["inside"]["n"] and any("marmalade budget" in s for s in rows["inside"]["sub"])
             and rows["inside"]["sec"] == "list" and rows["inside"]["idx"] >= 0, "asked for: the documents with the line, and the cursor on the first", rows["inside"])
        P.ok(rows["space0"]["mine"] is False and rows["space0"]["look"] == "", "Space in the search box is a space", rows["space0"])
        P.ok(rows["space1"]["look"].endswith("manual.pdf") and rows["pdf"]["mode"] == "pdf" and rows["pdf"]["vis"] and "3 pages" in rows["pdf"]["facts"], "Space on a file previews it", (rows["space1"], rows["pdf"]))
        P.ok(rows["page3"]["page"] == 3 and rows["page3"]["src"].endswith(".png"), "Page Down turns the pages and stops at the last", rows["page3"])
        P.ok(rows["page3"]["typed"] is True and rows["page3"]["q"] == "manual.pdf", "nothing is typed behind the preview", rows["page3"])
        P.ok(rows["esc"] == {"step": "esc", "look": "", "open": True, "q": "manual.pdf"}, "Escape closes the preview, not Start", rows["esc"])
        P.ok(rows["tone"]["mode"] == "media" and rows["shut"] == {"step": "shut", "look": "", "player": False}, "a sound gets the player, and closing Start removes it", (rows["tone"], rows["shut"]))
        P.ok(not (h / ".local/state/nyxus/start-usage.json").exists() and rows["off"]["on"] is False, "turned off: the list is gone", rows["off"])
        bad = [ln for ln in log.splitlines() if re.search(r"(Launcher|QuickLook|PhotosVideo)\.qml.*(Error|undefined)", ln)]
        P.ok(not bad, "no script errors", bad[:4])


FILES = r"""
    Files { id: f }
    property var ql: null
    function find(o, d) { if (!o || d > 40) return null; if (o.scrimRadius !== undefined && o.hint !== undefined) return o;
        var k = o.children || []; for (var i = 0; i < k.length; i++) { var h = find(k[i], d + 1); if (h) return h; } return null; }
    property var plan: [
        [900, function () { Bus.filesOpen = true; f.ipcDoor.at(HOMEDIR + "/Documents"); }],
        [function () { return f.ap && f.ap.shown.length > 3; }, function () { ql = find(f.contentItem, 0); f.openPreview(HOMEDIR + "/Documents/manual.pdf"); }],
        [function () { return ql && ql.pages === 3; }, function () { say("pdf", { mode: ql.mode, key: ql.key(Qt.Key_PageDown, 0) }); }],
        [function () { return ql.look.page === 2; }, function () { say("p2", { page: ql.page }); f.previewStep(1); }],
        [function () { return ql.mode === "text" && ql.look.kind === "text"; }, function () { say("step", { path: f.previewPath, page: ql.page, len: ql.look.text.length, space: ql.key(Qt.Key_Space, 0) }); f.openPreview(HOMEDIR + "/Documents"); }],
        [function () { return ql.mode === "more"; }, function () { say("folder", { mode: ql.mode, more: ql.more !== null }); f.openPreview(HOMEDIR + "/Documents/tone.wav"); }],
        [function () { return !!ql.player; }, function () { say("tone", { mode: ql.mode, k: ql.key(Qt.Key_K, 0), ctrlk: ql.key(Qt.Key_K, Qt.ControlModifier) }); f.closePreview(); }],
        [200, function () { say("shut", { vis: ql.visible, player: !!ql.player }); Qt.quit(); }] ]
"""


def part_files(P):
    with B.room("files") as w:
        h = home(w)
        rows, log = B.qml(w, "files", FILES.replace("HOMEDIR", json.dumps(str(h))), 45, W=w)
        if not B.got_all(P, rows, ("pdf", "p2", "step", "folder", "tone", "shut"), log, "Files"):
            return
        P.ok(rows["pdf"]["mode"] == "pdf" and rows["pdf"]["key"] is True and rows["p2"]["page"] == 2, "a PDF in Files (and in Open and Save): pages turn", rows["pdf"])
        P.ok(rows["step"]["path"].endswith("meeting.txt") and rows["step"]["page"] == 1 and rows["step"]["len"] > 20000, "the next file starts afresh; text is there whole", rows["step"])
        P.ok(rows["step"]["space"] is False, "Space is left to the window, which closes the preview")
        P.ok(rows["folder"] == {"step": "folder", "mode": "more", "more": True}, "a folder shows the details the preview pane has", rows["folder"])
        P.ok(rows["tone"]["mode"] == "media" and rows["tone"]["k"] is True and rows["tone"]["ctrlk"] is False and rows["shut"] == {"step": "shut", "vis": False, "player": False}, "K is the player's, Ctrl+K is not; closed, the player is gone", (rows["tone"], rows["shut"]))
        bad = [ln for ln in log.splitlines() if re.search(r"(FiQuickLook|QuickLook|PhotosVideo)\.qml.*(Error|undefined)", ln)]
        P.ok(not bad, "no script errors", bad[:4])


def part_shape(P):
    fi = (QS / "files/FiQuickLook.qml").read_text()
    P.ok(re.search(r"^QuickLook \{", fi, re.M) and "pdftoppm" not in fi and "Image {" not in fi, "Files has no preview of its own any more")
    P.ok(re.search(r"^QuickLook\s+1\.0 QuickLook\.qml$", (QS / "qmldir").read_text(), re.M), "QuickLook is in the module list")
    lint = B.real("/usr/lib/qt6/bin/qmllint") or "/usr/lib/qt6/bin/qmllint"
    if not os.path.exists(lint):
        return P.skip("qmllint is not installed")
    for f in ("QuickLook.qml", "files/FiQuickLook.qml", "Launcher.qml"):
        r = subprocess.run([lint, "-I", str(QS), str(QS / f)], capture_output=True, text=True, timeout=60)
        P.ok(r.returncode == 0, "qmllint: " + f, r.stderr[-600:])
        if f == "Launcher.qml":          # the number there was before search v2
            n = len(re.findall(r"\[block-scope-var-declaration\]", r.stdout + r.stderr))
            P.ok(n <= 104, "qmllint: Launcher.qml has no new `var` in a block", n)


PARTS = {"find": (part_find, "startfind.py", 0), "calc": (part_calc, "StartCalc.js", 0), "shape": (part_shape, "one preview", 0),
         "live": (part_live, "the resident", 0), "crawl": (part_crawl, "the resident's crawl", 0), "desk": (part_desk, "the desktop's icons", 1), "start": (part_start, "Start", 1), "files": (part_files, "Files", 1)}


def main():
    only = [x for x in os.environ.get("NYX_ONLY", "").split(",") if x] or list(PARTS)
    work = pathlib.Path(tempfile.mkdtemp(prefix="t119-"))
    parts = []
    try:
        B.TREE["qs"] = B.real("qs")
        if B.TREE["qs"] and any(PARTS[n][2] for n in only):
            B.TREE["dir"] = work / "quickshell"
            shutil.copytree(QS, B.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
            text, fits = offscreen((QS / "Launcher.qml").read_text())
            (B.TREE["dir"] / "Launcher.qml").write_text(text)

        def one(n):
            fn, title, shell = PARTS[n]
            P = B.Part(n, title)
            try:
                if shell and not B.TREE["qs"]:
                    P.skip("Quickshell is not installed")
                elif n in ("start", "desk") and not fits:
                    P.ok(False, "Launcher.qml's window lines are where this test looks for them")
                else:
                    fn(P)
            except Exception:
                P.ok(False, "ran to its end", traceback.format_exc())
            return P
        with concurrent.futures.ThreadPoolExecutor(8) as pool:
            parts = list(pool.map(one, only))
    finally:
        shutil.rmtree(work, ignore_errors=True)
    for P in parts:
        print("== %s: %s" % (P.name, P.title))
        print("\n".join(P.rows))
    bad, total = sum(P.bad for P in parts), sum(1 for P in parts for r in P.rows if not r.startswith("  skip"))
    print("test_search_quicklook_v2: %s (%d checks%s)" % ("FAIL" if bad else "PASS", total, ", %d failed" % bad if bad else ""))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
