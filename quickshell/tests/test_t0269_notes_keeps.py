#!/usr/bin/env python3
"""T-0269: notes are not lost. notes-io.py on its own, in a throwaway home.
  1. A full disk: no empty note is left, it is told, and with room again today's journal begins as it should.
  2. Two notes of one name moved at once, lines added at once, pins set at once: all of them are there.
  3. Lock and unlock give a note back byte for byte, whatever its encoding.
  4. Ticking a to-do or adding a line leaves the other lines' ends alone.
  5. A note that is moved while a line is added, a to-do ticked or the note locked is there once, with what was said to be done.
Run: python3 -B tests/test_t0269_notes_keeps.py     exit 0 = PASS"""
import fcntl, json, os, pathlib, shutil, subprocess, sys, tempfile, time, traceback, urllib.parse

IO = str(pathlib.Path(__file__).resolve().parent.parent / "notes-io.py")
bad = n = 0


def ok(c, what, more=""):
    global bad, n
    n += 1
    bad += not c
    print("%s  %s%s" % ("ok  " if c else "FAIL", what, "" if c else "\n      %s" % str(more)[:700]), flush=True)


def room(base, name):
    h = base / name
    d = h / ".config/nyxus/notes"
    d.mkdir(parents=True)
    e = dict(os.environ, HOME=str(h), XDG_CONFIG_HOME=str(h / ".config"), XDG_CACHE_HOME=str(h / "cache"), XDG_STATE_HOME=str(h / "state"), DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent")

    def start(*a):
        return subprocess.Popen([sys.executable, "-B", IO, *map(str, a)], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=e)

    def end(p):
        o, err = p.communicate(timeout=60)
        try:
            return json.loads(o)
        except ValueError:
            return {"raw": o.strip(), "err": err[-300:], "rc": p.returncode}
    return d, start, end, lambda *a: end(start(*a))


FULL = r'''import json, os, pathlib, subprocess, sys
H = pathlib.Path(sys.argv[1]); IO = sys.argv[2]; N = H/".config/nyxus/notes"; N.mkdir(parents=True)
e = dict(os.environ, HOME=str(H), XDG_CONFIG_HOME=str(H/".config"), XDG_CACHE_HOME=str(H/"cache"), XDG_STATE_HOME=str(H/"state"))
def run(*a):
    p = subprocess.run([sys.executable, "-B", IO, *a], input="", capture_output=True, text=True, env=e, timeout=60)
    return [p.returncode, p.stdout.strip(), p.stderr.strip()[-200:]]
def files(): return sorted((str(p.relative_to(N)), p.stat().st_size) for p in N.rglob("*") if p.is_file())
(N/"One.txt").write_text("One\n\n- [ ] a\n"); (H/"big.txt").write_text("words\n" * 1500); (N/"Journal").mkdir(); (H/"out").mkdir()
run("backup", str(N/"One.txt")); BAK = next(p for p in H.rglob("*.bak")); was = BAK.read_bytes()
f = open(H/"fill", "wb", buffering=0)
try:
    while True: f.write(b"x" * 4096)
except OSError: pass
before = files(); J = ["create", "Journal", "--name", "journal-2026-12-26.txt", "--text-uri", "Today%0A%0Awords"]
out = {"named": run(*J), "plain": run("create", "Notes", "--text-uri", "Untitled%0A"), "import": run("import", str(H/"big.txt"), "Notes")}
out["new"] = [x for x in files() if x not in [list(b) for b in before] and x not in before]
out["bak"] = run("backup", str(N/"One.txt")); out["bakwhole"] = BAK.read_bytes() == was
f.close(); os.unlink(H/"fill")
out["again"] = run(*J); t = N/"Journal"/"journal-2026-12-26.txt"; out["today"] = t.read_text() if t.exists() else None
t.write_text(""); out["empty"] = run(*J); out["filled"] = t.read_text()
t.write_text("my own words"); run(*J); out["kept"] = t.read_text()
print(json.dumps(out))
'''


def part_full(base):
    if not shutil.which("bwrap"):
        ok(False, "bwrap is not installed, so a full disk could not be tried")
        return
    d = base / "tiny"
    d.mkdir()
    p = subprocess.run(["bwrap", "--dev-bind", "/", "/", "--size", "400000", "--tmpfs", str(d), sys.executable, "-B", "-c", FULL, str(d), IO], capture_output=True, text=True, timeout=110)
    if not p.stdout.strip():
        ok(False, "the full disk was tried", p.stderr[-600:])
        return
    o = json.loads(p.stdout)
    ok(not o["new"], "a full disk: no empty or half note is left", o["new"])
    ok(all(o[k][0] != 0 and "Traceback" not in o[k][2] and o[k][2] for k in ("named", "plain", "import")), "   it is told in words", [o[k] for k in ("named", "plain", "import")])
    ok(o["bakwhole"], "   and the backup that was there stays whole", o["bak"])
    ok(o["today"] == "Today\n\nwords", "with room again today's journal begins as it should", (o["again"], o["today"]))
    ok(o["filled"] == "Today\n\nwords" and o["kept"] == "my own words", "an empty file an earlier full disk left gets its beginning; a note with words is not touched", (o["filled"], o["kept"]))


def part_once(base):
    d, start, end, run = room(base, "once")
    lost, rounds = 0, 25
    for b in ("A", "B", "C", "D"):
        (d / b).mkdir()
    for i in range(rounds):
        for b in ("A", "B", "C"):
            (d / b / ("n%d.txt" % i)).write_text("note %d of %s" % (i, b))
        for p in [start("move", d / b / ("n%d.txt" % i), "D") for b in ("A", "B", "C")]:
            end(p)
        there = {f.read_text() for f in d.rglob("n%d*.txt" % i)}
        lost += 3 - len(there)
    ok(lost == 0 and len(list((d / "D").glob("n*.txt"))) == 3 * rounds, "three notes of one name moved into one folder at once, %d times: all are there" % rounds, "%d of %d lost" % (lost, 3 * rounds))
    f = d / "Lines.txt"
    f.write_text("Lines\n")
    for p in [start("append", f, "line%%20%d" % i) for i in range(24)]:
        end(p)
    ok(sorted(f.read_text().split("\n")[1:-1]) == sorted("line %d" % i for i in range(24)), "24 lines added at once are all kept", f.read_text().count("line "))
    ns = [d / ("p%d.txt" % i) for i in range(12)]
    for x in ns:
        x.write_text("p")
    for p in [start("pin", x, "1") for x in ns]:
        end(p)
    pins = [json.loads(m.read_text()).get("pinned", {}) for m in d.glob(".*.json") if "pinned" in m.read_text()]
    ok(pins and len(pins[0]) == 12, "12 pins set at once are all kept", pins)


def part_bytes(base):
    d, start, end, run = room(base, "bytes")
    raw = "# Café\n\nna".encode("latin-1") + b"\xefve words\r\nsecond line\r\n\xff\x81"
    f = d / "Old.txt"
    f.write_bytes(raw)
    a = run("lock", f)
    shut = f.read_bytes()
    b = run("unlock", f)
    ok(a.get("locked") is True and shut != raw and shut.endswith(raw), "a locked note holds its own bytes", (a, shut))
    ok(b.get("locked") is False and f.read_bytes() == raw, "lock and unlock give it back byte for byte", (b, f.read_bytes()))
    q = lambda s: urllib.parse.quote(s, safe="")
    f = d / "Win.txt"
    f.write_bytes("Wïn\r\n- [ ] milk\r\n- [ ] bread\r\nlast".encode())
    a = run("patch", f, 1, q("- [ ] milk"), q("- [x] milk"))
    ok(a.get("ok") and f.read_bytes() == "Wïn\r\n- [x] milk\r\n- [ ] bread\r\nlast".encode(), "ticking a to-do keeps Windows line ends", (a, f.read_bytes()))
    a = run("append", f, q("- [ ] tea"))
    ok(a.get("ok") and f.read_bytes() == "Wïn\r\n- [x] milk\r\n- [ ] bread\r\nlast\r\n- [ ] tea\r\n".encode(), "   and so does adding a line", (a, f.read_bytes()))
    a, was = run("patch", f, 1, q("- [ ] milk"), q("gone")), f.read_bytes()
    ok(a.get("ok") is False and a.get("stale") and b"gone" not in was, "a line that changed meanwhile is not written over", a)
    f = d / "Unix.txt"
    f.write_bytes(b"a\n- [ ] b\n")
    run("patch", f, 1, q("- [ ] b"), q("- [x] b"))
    run("append", f, "c")
    ok(f.read_bytes() == b"a\n- [x] b\nc\n", "plain line ends stay plain", f.read_bytes())


def part_move(base):
    d, start, end, run = room(base, "move")
    (d / "A").mkdir()
    (d / "B").mkdir()
    # the lock itself: while somebody changes a note, its move waits
    f = d / "A/wait.txt"
    f.write_text("wait\n")
    fd = os.open(d / "A", os.O_RDONLY | os.O_DIRECTORY)
    fcntl.flock(fd, fcntl.LOCK_EX)
    p = start("move", f, "B")
    time.sleep(1.2)
    held = p.poll() is None and f.exists() and not (d / "B/wait.txt").exists()
    os.close(fd)
    a = end(p)
    ok(held and a.get("ok") and not f.exists() and (d / "B/wait.txt").read_text() == "wait\n", "a note that is being changed is moved after that, not in the middle of it", (held, a))
    # and for real, at the same moment
    q, long = lambda s: urllib.parse.quote(s, safe=""), "words of the note\n" * 12000
    acts = {"append": (("line",), "line\n"), "patch": ((1, q("- [ ] milk"), q("- [x] milk")), "- [x] milk"), "lock": ((), "NYXUS-NOTE-LOCK")}
    twice, lost, said = [], [], []
    for i in range(24):
        verb = list(acts)[i % 3]
        f = d / "A" / ("m%d.txt" % i)
        f.write_text("m\n- [ ] milk\n" + long)
        ps = [start(verb, f, *acts[verb][0]), start("move", f, "B")]
        c, m = [end(p) for p in (ps if i % 2 else ps[::-1])][::1 if i % 2 else -1]
        there = [x for x in d.rglob("m%d*.txt" % i)]
        if len(there) != 1 or not m.get("ok"):
            twice.append((verb, [str(x.relative_to(d)) for x in there], c, m))
        elif c.get("ok") and acts[verb][1] not in there[0].read_text():
            lost.append((verb, c))
        said += [c] if "ok" not in c else []
    ok(not twice, "moved while a line is added, a to-do ticked or the note locked, 24 times: it is there once", "%d times not: %s" % (len(twice), twice[:3]))
    ok(not lost and not said, "   and what was said to be done is in it", (lost[:3], said[:2]))
    a = run("move", d / "A/none.txt", "B")
    ok(a.get("ok") is False and "not there any more" in a.get("error", "") and not (d / "B/none.txt").exists(), "a note that is gone is told as gone", a)


PARTS = {"full": part_full, "once": part_once, "bytes": part_bytes, "move": part_move}


def main():
    base = pathlib.Path(tempfile.mkdtemp(prefix="t269n-"))
    try:
        for name in sys.argv[1:] or list(PARTS):
            try:
                PARTS[name](base)
            except Exception:  # noqa: BLE001 - a part that breaks is a failure of that part
                ok(False, "the part '%s' ran to its end" % name, traceback.format_exc()[-650:])
    finally:
        shutil.rmtree(base, ignore_errors=True)
    print("\nT-0269 notes: %d of %d" % (n - bad, n))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
