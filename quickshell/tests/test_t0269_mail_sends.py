#!/usr/bin/env python3
"""T-0269: a letter goes out at most once, a cancelled one never, and none is lost. mail-io.py against a server of our own on this
computer, in a throwaway home; no real mail is sent and no real account is opened.
  1. Two send runs at once, a file that can not be removed, a helper killed right after the server took the letter: sent once.
  2. The server takes the letter and never confirms it: nobody knows. It is said, it is asked about, it is not sent again.
  3. "Don't send it" and "Send it on" while a try is running hold.
  4. A full disk: every save that did not work is told, and the letter stays where it was, whole.
  5. What a person does to a letter while the run is still busy with another one counts: another day, "Don't send it", other words.
  6. One odd letter, one odd mark or a copy made by a sync program does not stop or repeat the others.
Run: python3 -B tests/test_t0269_mail_sends.py     exit 0 = PASS"""
import json, os, pathlib, shutil, signal, socket, subprocess, sys, tempfile, threading, time, traceback

QS = pathlib.Path(__file__).resolve().parent.parent
IO, FAKE = str(QS / "mail-io.py"), str(QS / "tests/fake_mail.py")
bad = n = 0


def ok(c, what, more=""):
    global bad, n
    n += 1
    bad += not c
    print("%s  %s%s" % ("ok  " if c else "FAIL", what, "" if c else "\n      %s" % str(more)[:700]), flush=True)


def port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class Stub:
    """An outgoing server that misbehaves in one way. taken: the letters it was handed whole."""
    def __init__(self, how):
        self.how, self.taken, self.asked, self.go = how, [], threading.Event(), threading.Event()
        self.s = socket.create_server(("127.0.0.1", 0))
        self.port = self.s.getsockname()[1]
        threading.Thread(target=self.loop, daemon=True).start()

    def loop(self):
        while True:
            try:
                c, _ = self.s.accept()
            except OSError:
                return
            threading.Thread(target=self.talk, args=(c,), daemon=True).start()

    def talk(self, c):
        f, say = c.makefile("rb"), lambda t: c.sendall(t.encode() + b"\r\n")
        try:
            self.asked.set()
            if self.how == "silent":
                self.go.wait(30)
                c.close()
                return
            say("220 here")
            for line in f:
                v = line[:4].upper()
                if v == b"EHLO":
                    say("250-here\r\n250 AUTH PLAIN LOGIN")
                elif v == b"AUTH":
                    say("235 yes")
                elif v == b"DATA":
                    say("354 go on")
                    letter = b""
                    for line in f:
                        if line == b".\r\n":
                            break
                        letter += line
                    self.taken.append(letter)
                    if self.how == "drop":                 # it has the letter, and is gone
                        c.shutdown(socket.SHUT_RDWR)
                        return
                    if self.how == "wait":
                        self.go.wait(30)
                    say("554 no" if self.how == "no" else "250 taken")
                elif v == b"QUIT":
                    say("221 bye")
                    return
                else:
                    say("250 fine")
        except OSError:
            pass


class Room:
    def __init__(self, base, name, *extra):
        self.d = base / name
        self.home, self.srv = self.d / "home", self.d / "srv"
        self.home.mkdir(parents=True)
        self.env = dict(os.environ, HOME=str(self.home), XDG_CONFIG_HOME=str(self.home / "cfg"), XDG_CACHE_HOME=str(self.home / "cache"), XDG_STATE_HOME=str(self.home / "state"),
                        DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent", NYXUS_MAIL_TIMEOUT="6")
        self.imap, self.smtp = port(), port()
        self.p = subprocess.Popen([sys.executable, "-B", FAKE, "--store", str(self.srv), "--imap", str(self.imap), "--smtp", str(self.smtp), "--seed", "--user", "sam@example.org", *extra], stdout=subprocess.DEVNULL)
        for _ in range(200):
            if (self.srv / "ready").exists():
                break
            time.sleep(0.05)
        r = self.run("addaccount", json.dumps({"email": "sam@example.org", "name": "Sam", "imapHost": "127.0.0.1", "imapPort": self.imap, "imapSec": "none",
                                               "smtpHost": "127.0.0.1", "smtpPort": self.smtp, "smtpSec": "none", "provider": "other"}), stdin="app-pass-1234")
        assert r.get("ok"), r
        self.a = r["account"]["id"]
        self.conf = next(self.home.rglob("accounts.json"))
        self.run("folders", self.a)

    def start(self, *a, stdin=""):
        p = subprocess.Popen([sys.executable, "-B", IO, *a], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=self.env)
        try:
            p.stdin.write(stdin)
            p.stdin.close()
        except BrokenPipeError:
            pass
        p.stdin = None
        return p

    def end(self, p):
        o, e = p.communicate(timeout=60)
        try:
            return json.loads(o)
        except ValueError:
            return {"ok": False, "raw": o[-300:], "err": e[-400:], "rc": p.returncode}

    def run(self, *a, **k):
        return self.end(self.start(*a, **k))

    def to(self, how):
        """The outgoing server is a Stub now; None: the good one again."""
        s = Stub(how) if how else None
        v = json.loads(self.conf.read_text())
        for a in v if isinstance(v, list) else v["accounts"]:
            a["smtpPort"] = s.port if s else self.smtp
        self.conf.write_text(json.dumps(v))
        return s

    def sent(self, subject):
        f = self.srv / "outbox.jsonl"
        return sum(subject in x for x in f.read_text().splitlines()) if f.exists() else 0

    def queue(self, subject, at=None, **k):
        r = self.run("queue", self.a, json.dumps(dict({"to": "ada@example.org", "subject": subject, "text": "Dear Ada, " + subject, "sendAt": at or time.time() - 5}, **k)))
        assert r.get("ok"), r
        return r["id"]

    def box(self, what="outbox"):
        return self.home / "state/nyxus/mail" / what

    def due(self, i):
        """The next try is now, whatever the letter says about it."""
        f = self.box() / (i + ".json")
        if f.exists():
            f.write_text(json.dumps(dict(json.loads(f.read_text()), sendAt=1)))

    def waits(self):
        return self.run("outbox").get("outbox", [])


def part_once(base):
    r = Room(base, "once", "--slow", "0.3")
    r.queue("Twice?")
    ps = [r.start("sendqueue") for _ in range(3)]
    a = [r.end(p) for p in ps]
    ok(r.sent("Twice?") == 1 and not r.waits(), "three send runs at once: the letter goes once", (r.sent("Twice?"), a))
    r.queue("Stays")
    r.box().chmod(0o500)
    try:
        a = [r.run("sendqueue") for _ in range(3)]
        w = r.waits()
    finally:
        r.box().chmod(0o700)
    ok(r.sent("Stays") <= 1 and (r.sent("Stays") == 1) == (not w) and (not w or not a[0].get("sent")), "the folder can not be written: not sent again and again, and what is said is so", (r.sent("Stays"), a, w))
    d = r.run("savedraft", json.dumps({"to": "ada@example.org", "subject": "Now", "text": "Dear Ada"}))["id"]
    r.box("drafts").chmod(0o500)
    try:
        a = r.run("send", r.a, json.dumps({"to": "ada@example.org", "subject": "Now", "text": "Dear Ada", "draft": d}))
        left = r.run("drafts").get("drafts")
    finally:
        r.box("drafts").chmod(0o700)
    ok(a.get("ok") and r.sent("Now") == 1 and not left, "the draft can not be removed after sending: the answer says sent, and it is no draft any more", (a, left))
    s = r.to("wait")
    i = r.queue("Killed")
    p = r.start("sendqueue")
    for _ in range(200):
        if s.taken:
            break
        time.sleep(0.05)
    p.send_signal(signal.SIGKILL)
    r.end(p)
    s.go.set()
    r.to(None)
    r.due(i)
    a = [r.run("sendqueue") for _ in range(2)]
    w = r.waits()
    ok(len(s.taken) == 1 and r.sent("Killed") == 0 and len(w) == 1 and w[0].get("unsure"), "the helper is killed after the server took the letter: it is not sent again, and it says nobody knows", (len(s.taken), r.sent("Killed"), a, w))


def part_unsure(base):
    r = Room(base, "unsure")
    s = r.to("drop")
    i = r.queue("Perhaps")
    a = r.run("sendqueue")
    r.to(None)
    r.due(i)
    b, w = r.run("sendqueue"), r.waits()
    ok(len(s.taken) == 1 and r.sent("Perhaps") == 0, "the server takes a scheduled letter and never confirms it: not sent again by itself", (len(s.taken), r.sent("Perhaps"), a, b))
    ok([x["id"] for x in a.get("unsure", [])] == [i] and not a.get("failed") and len(w) == 1 and w[0].get("unsure"), "   it is told as not known, not as failed", (a, w))
    q = r.run("queue", r.a, json.dumps(dict(w[0] if w else {}, sendAt=time.time() - 1)))
    ok(q.get("kind") == "unsure" and r.run("sendqueue").get("sent") == [] and r.sent("Perhaps") == 0, "   sending it again needs a yes", q)
    r.run("queue", r.a, json.dumps(dict(w[0] if w else {}, sendAt=time.time() - 1, again=True)))
    r.run("sendqueue")
    ok(r.sent("Perhaps") == 1 and not r.waits(), "   and with a yes it goes", (r.sent("Perhaps"), r.waits()))
    s = r.to("drop")
    d = r.run("savedraft", json.dumps({"to": "ada@example.org", "subject": "Direct", "text": "Dear Ada"}))["id"]
    a = r.run("send", r.a, json.dumps({"to": "ada@example.org", "subject": "Direct", "text": "Dear Ada", "draft": d}))
    left = r.run("drafts").get("drafts", [])
    ok(a.get("kind") == "unsure" and len(left) == 1 and left[0].get("unsure"), "the same with 'Send': not known is said, and the draft says it too", (a, left))
    s = r.to("no")
    i = r.queue("Refused")
    a = r.run("sendqueue")
    w = [x for x in r.waits() if x["id"] == i]
    ok(len(a.get("failed", [])) == 1 and len(w) == 1 and not w[0].get("unsure") and w[0].get("tries") == 1, "a clear no is a failure, with a later try", (a, w))


def part_cancel(base):
    r = Room(base, "cancel")
    s = r.to("silent")
    i = r.queue("Cancelled")
    p = r.start("sendqueue")
    s.asked.wait(20)
    u = r.run("unqueue", i)
    s.go.set()
    r.end(p)
    r.to(None)
    w = r.waits()
    r.due(i)
    r.run("sendqueue")
    ok(u.get("ok") and not w and r.sent("Cancelled") == 0, "taken back while the server does not answer: it stays taken back, and is never sent", (u, w, r.sent("Cancelled")))
    ds = [x["subject"] for x in r.run("drafts").get("drafts", [])]
    ok(ds == ["Cancelled"], "   it is in Drafts, once", ds)
    s = r.to("silent")
    i = r.queue("Moved")
    p, far = r.start("sendqueue"), time.time() + 9e5
    s.asked.wait(20)
    q = r.run("queue", r.a, json.dumps(dict(r.waits()[0], sendAt=far, text="the new words")))
    s.go.set()
    r.end(p)
    w = r.waits()
    ok(q.get("ok") and len(w) == 1 and abs(w[0]["sendAt"] - far) < 2 and w[0]["text"] == "the new words" and not w[0].get("error"), "another day and other words while the server does not answer: they hold", w)
    s = r.to("wait")
    i = r.queue("Handed")
    p = r.start("sendqueue")
    for _ in range(200):
        if s.taken:
            break
        time.sleep(0.05)
    p2 = r.start("unqueue", i)
    time.sleep(1)
    early = p2.poll()
    s.go.set()
    a, u = r.end(p), r.end(p2)
    ok(early is None and len(a.get("sent", [])) == 1 and not u.get("ok") and u.get("kind") == "gone" and "Handed" not in str(r.run("drafts")), "taken back when the server has it already: not told as taken back", (early, a, u))
    s = r.to("no")
    s.how = "wait"
    i = r.queue("Handed2")
    p = r.start("sendqueue")
    for _ in range(200):
        if s.taken:
            break
        time.sleep(0.05)
    p2 = r.start("unqueue", i)
    time.sleep(1)
    s.how = "no"
    s.go.set()
    a, u = r.end(p), r.end(p2)
    ok(u.get("ok") and (u.get("message") or {}).get("subject") == "Handed2" and "Handed2" not in str(r.waits()), "   and when the server then says no, it is taken back and not tried again", (a, u, r.waits()))
    q = r.run("queue", r.a, json.dumps({"id": i, "to": "ada@example.org", "subject": "Handed2", "text": "x", "sendAt": 1}))
    ok(q.get("kind") == "gone" and "Handed2" not in str(r.waits()), "   a late 'Send it on' does not bring it back", (q, r.waits()))


def part_behind(base):
    """Three letters are due. While the first one is with the server, the others are changed: the run read them all before."""
    r = Room(base, "behind")
    s, t0, far = r.to("wait"), time.time(), time.time() + 9e5
    r.queue("Head", at=t0 - 40)
    ids = {k: r.queue(k, at=t0 - 30 + n) for n, k in enumerate(("Later", "Back", "Words"))}
    p = r.start("sendqueue")
    for _ in range(200):
        if s.taken:
            break
        time.sleep(0.05)
    new = lambda k, **o: json.dumps(dict({"id": ids[k], "to": "ada@example.org", "subject": k, "text": "x", "sendAt": t0 - 5}, **o))
    ps = [r.start("queue", r.a, new("Later", sendAt=far, text="on another day")), r.start("unqueue", ids["Back"]), r.start("queue", r.a, new("Words", subject="Other words", to="grace@example.org"))]
    did = [r.end(x) for x in ps]
    held = p.poll() is None
    s.go.set()
    a, w = r.end(p), r.waits()
    got = [x.decode("utf-8", "replace") for x in s.taken]
    ok(held and all(x.get("ok") for x in did) and len(got) == 2 and "Subject: Head" in got[0], "three letters are changed while the first of the run is with the server", (held, did, len(got), a))
    ok(not any("Subject: Later" in x for x in got) and [(x["id"], x["text"], round(x["sendAt"])) for x in w] == [(ids["Later"], "on another day", round(far))] and not w[0].get("tries") and not w[0].get("error"),
       "   put off to another day: it is not sent, and waits for that day", (len(got), w))
    ok(not any("Subject: Back" in x for x in got) and [x["subject"] for x in r.run("drafts").get("drafts", [])] == ["Back"], "   taken back: it is not sent, and is in Drafts", r.run("drafts"))
    ok("Subject: Other words" in got[-1] and [(x["subject"], x["to"]) for x in a.get("sent", [])] == [("Head", "ada@example.org"), ("Other words", "grace@example.org")], "   other words: those go out, and those are told", a)
    ok(not a.get("failed") and not a.get("unsure"), "   and none of it is told as a failure", a)


FULL = r'''import json, os, pathlib, subprocess, sys, time
H = pathlib.Path(sys.argv[1]); IO = sys.argv[2]
e = dict(os.environ, HOME=str(H), XDG_CONFIG_HOME=str(H/"cfg"), XDG_CACHE_HOME=str(H/"cache"), XDG_STATE_HOME=str(H/"state"))
def run(*a):
    p = subprocess.run([sys.executable, "-B", IO, *a], input="", capture_output=True, text=True, env=e, timeout=60)
    try: return json.loads(p.stdout)
    except ValueError: return {"raw": p.stdout[-200:], "err": p.stderr[-300:]}
(H/"cfg/nyxus/mail").mkdir(parents=True); (H/"cfg/nyxus/mail/accounts.json").write_text(json.dumps([{"id": "a", "email": "sam@example.org", "smtpHost": "127.0.0.1", "smtpPort": 9, "imapHost": "127.0.0.1", "imapPort": 9}]))
L = {"to": "ada@example.org", "subject": "s", "text": "first words"}
d = run("savedraft", json.dumps(L)); q = run("queue", "a", json.dumps(dict(L, sendAt=time.time() + 9e5)))
D, Q = H/"state/nyxus/mail/drafts"/(d["id"] + ".json"), H/"state/nyxus/mail/outbox"/(q["id"] + ".json")
was = [D.read_bytes(), Q.read_bytes()]
f = open(H/"fill", "wb", buffering=0)
try:
    while True: f.write(b"x" * 4096)
except OSError: pass
big = dict(L, text="y" * 9000)
out = {"draft": run("savedraft", json.dumps(dict(big, id=d["id"]))), "new": run("savedraft", json.dumps(big)), "queue": run("queue", "a", json.dumps(dict(big, id=q["id"], sendAt=time.time() + 8e5)))}
out["whole"] = [D.read_bytes() == was[0], Q.read_bytes() == was[1]]
out["back"] = run("unqueue", q["id"])
out["texts"] = [x["text"] for x in run("drafts").get("drafts", [])]; out["box"] = run("outbox").get("outbox")
print(json.dumps(out))
'''


def part_full(base):
    if not shutil.which("bwrap"):
        ok(False, "bwrap is not installed, so a full disk could not be tried")
        return
    d = base / "tiny"
    d.mkdir()
    p = subprocess.run(["bwrap", "--dev-bind", "/", "/", "--size", "400000", "--tmpfs", str(d), sys.executable, "-B", "-c", FULL, str(d), IO], capture_output=True, text=True, timeout=110, env=dict(os.environ, DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent"))
    if not p.stdout.strip():
        ok(False, "the full disk was tried", p.stderr[-600:])
        return
    o = json.loads(p.stdout)
    ok(all(o[k].get("ok") is False and o[k].get("error") for k in ("draft", "new", "queue")), "a full disk: every save that did not work says so, in words", {k: o[k] for k in ("draft", "new", "queue")})
    ok(o["whole"] == [True, True], "   and what was there stays whole", o["whole"])
    ok(o["back"].get("ok") and o["texts"] == ["first words"] * 2 and o["box"] == [], "   taking a scheduled letter back needs no room: it is in Drafts and not in Scheduled", (o["back"], o["texts"], o["box"]))


def part_odd(base):
    r = Room(base, "odd")
    good = r.queue("Good one")
    f = r.box() / "a0.json"
    f.write_text(json.dumps({"id": "a0", "account": r.a, "to": 5, "subject": ["x"], "attachments": 7, "sendAt": 1, "tries": "many"}))
    (r.box() / "a1.json").write_text(json.dumps({"id": "a1", "account": r.a, "to": "ada@example.org", "subject": "Odd time", "text": "x", "sendAt": "soon"}))
    a = r.run("sendqueue")
    ok(r.sent("Good one") == 1 and f.exists(), "a letter with wrong fields does not hold up the others, and is kept", a)
    ok(good not in str(r.waits()), "   what was sent does not wait any more", r.waits())
    i = r.queue("Copied")
    g = r.box() / (i + ".json")
    g.rename(r.box() / (i + ".sync-conflict-2026.json"))
    a = [r.run("sendqueue") for _ in range(3)]
    w = [x for x in r.waits() if x["subject"] == "Copied"]
    ok(r.sent("Copied") == 0 and len(w) == 1 and w[0].get("unsure"), "a letter whose file a sync program gave another name: asked about, not sent at every try", (r.sent("Copied"), a, w))
    u = r.run("unqueue", w[0]["id"]) if w else {}
    ok(u.get("ok") and not [x for x in r.waits() if x["subject"] == "Copied"], "   and it can be taken back", u)
    long = "Dear Ada, " + "many words " * 30000
    a = r.run("savedraft", "-", stdin=json.dumps({"to": "ada@example.org", "subject": "Long", "text": long}))
    ok(a.get("ok") and long in [x.get("text") for x in r.run("drafts").get("drafts", [])], "a letter longer than one argument can be is kept whole", str(a)[:300])
    item = {"mid": "s1", "acct": r.a, "folder": "INBOX", "uid": 1, "subject": "s1"}
    ok(r.run("setmark", json.dumps({"op": "snooze", "until": time.time() + 9e5, "items": [item]})).get("ok"), "a snooze")
    m = next(r.home.rglob("marks.json"))
    v = json.loads(m.read_text())
    v["snooze"].insert(0, "odd")
    v["remind"] = [7, {"id": "r1", "kind": "time", "acct": r.a, "until": 1, "at": 1, "subject": "call", "mid": "s2"}]
    m.write_text(json.dumps(v))
    a, look = r.run("due"), r.run("marks")
    ok(a.get("ok") and [x.get("subject") for x in a.get("due", [])] == ["call"] and [x["mid"] for x in look.get("snooze", [])] == ["s1"], "an odd entry in the marks does not stop the reminders", (a, look))


PARTS = {"once": part_once, "unsure": part_unsure, "cancel": part_cancel, "behind": part_behind, "full": part_full, "odd": part_odd}


def main():
    base = pathlib.Path(tempfile.mkdtemp(prefix="t269s-"))
    rooms, make = [], Room.__init__

    def init(self, *a):
        rooms.append(self)
        make(self, *a)
    Room.__init__ = init
    try:
        for name in sys.argv[1:] or list(PARTS):
            try:
                PARTS[name](base)
            except Exception:  # noqa: BLE001 - a part that breaks is a failure of that part
                ok(False, "the part '%s' ran to its end" % name, traceback.format_exc()[-650:])
    finally:
        for r in rooms:
            if getattr(r, "p", None):
                r.p.kill()
                r.p.wait()
        shutil.rmtree(base, ignore_errors=True)
    print("\nT-0269 mail sends: %d of %d" % (n - bad, n))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
