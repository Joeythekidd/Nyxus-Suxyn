#!/usr/bin/env python3
"""T-0151, PRP-0378 and PRP-0384: no program writes over a file of the person's that it could not read.

One table (WRITERS), one set of attacks. Each writer is the real program, in a throwaway home, with a change to make and
a look at the same file. For each: the file closed, its folder closed, a link to nothing, to itself, to a device, a pipe,
a folder in its place; empty, cut, one bad byte, the wrong type, brackets without end; good entries next to bad ones; a
full disk; ended in the middle; twenty at once. The rule: what can not be read stays as it is and is named, what is
damaged is kept beside it, what is good is still there, looking changes nothing, and saving works again afterwards.

Run: python3 -B tests/test_t0151_writers.py [name ...]     (exit 0 = PASS)     T151_TREE=<checkout> tests another tree
"""
import concurrent.futures, contextlib, json, os, pathlib, random, resource, shutil, signal, subprocess, sys, tempfile, threading, time, traceback, uuid

TREE = pathlib.Path(os.environ.get("T151_TREE") or pathlib.Path(__file__).resolve().parent.parent)
QS, OPT, BIN = TREE / "quickshell", TREE / "opt/nyxus", TREE / "bin"
JOBS = int(os.environ.get("T151_JOBS") or min(10, os.cpu_count() or 4))
CAP = 3 * 10 ** 9                       # address space: a program that swallows a device ends, not the computer
NEST = b"[" * 100000
PY = [sys.executable]
ROOMS = os.environ.get("T151_ROOMS") or ("/dev/shm" if os.access("/dev/shm", os.W_OK) else None)     # in memory: hundreds of saves that each wait for a busy drive took minutes
CACHE = tempfile.TemporaryDirectory(prefix="t151-pyc-", dir=ROOMS)       # compiled once for all runs, and never into the tree


def gtk(module, code):
    """A change through a GTK program's own functions, without opening its window."""
    return lambda h, n: PY + ["-c", "import sys; sys.path.insert(0, %r); import %s as m; n = sys.argv[1]\n%s" % (str(OPT), module, code), str(n)]


def qs(name, *args):
    return lambda h, n: PY + [str(QS / name)] + [a(h, n) if callable(a) else a for a in args]


def acc(*args):
    """nyxus_accounts.py beside a stand-in calendar helper: nothing goes to a server."""
    return lambda h, n: PY + [str(h / "acc/nyxus_accounts.py"), *args]


def mail(*args, keyring=True):
    """mail-io.py itself, with a mail server that says yes: nothing goes to one. Without a keyring the password goes into its file."""
    code = """import importlib.util, sys
s = importlib.util.spec_from_file_location("mail_io", %r); m = importlib.util.module_from_spec(s); s.loader.exec_module(m)
m.cmd_test = lambda blob, pw: {"ok": True, "secret": None}
if not %r: m._secret_tool = lambda: ""
if sys.argv[1] == "learn": m.cmd_learn = lambda n: m._learn([("N", "n%%s@example.org" %% n)]) or {"ok": True}; m.out(m.cmd_learn(sys.argv[2])); sys.exit(0)      # what a sent message does
sys.exit(m.main())""" % (str(QS / "mail-io.py"), keyring)
    return lambda h, n: PY + ["-c", code] + [a(n) if callable(a) else a for a in args]


class W:
    def __init__(self, name, path, good, change, look=None, odd=None, has=None, wrong=b"5", stdin=None, adds=True, text=False, more=()):
        self.name, self.path, self.good, self.change, self.look, self.odd = name, path, good, change, look, odd
        self.has, self.wrong, self.stdin, self.adds, self.text, self.more = has, wrong, stdin, adds, text, more

    def raw(self, d=None):
        d = self.good if d is None else d
        return d if isinstance(d, bytes) else json.dumps(d).encode()


C, S, D = ".config/nyxus/", ".local/state/nyxus/", ".local/share/nyxus/"
ACCTS = {"version": 1, "accounts": [{"id": "dav-%d" % i, "kind": "caldav", "name": "A%d" % i, "server": "https://x", "user": "u", "calendars": []} for i in range(3)]}
ADD = lambda n: json.dumps({"server": "https://y", "user": "n%s" % n, "password": "p", "name": "new%s" % n, "calendars": [{"url": "https://y/c", "name": "C"}]})
BIND = {"id": "u1", "mods": ["SUPER"], "key": "F9", "action": "exec", "arg": "foot", "label": "Mine", "enabled": True}
PROF = {"id": "work", "name": "Work", "font": "", "size": 13, "opacity": 0, "cursor": "", "accent": "", "command": "htop", "cwd": ""}
PIN = {"key": "k1", "kind": "text", "mime": "text/plain", "preview": "mine", "path": "/x", "pinned_at": 1}
HW = {"name": "Mine", "governor": "powersave", "boost": False, "fan_pwm_pct": 20, "fan_mode": "low", "description": "own"}
ACCT = {"url": "https://sync", "token": "t0k", "last_sync": "never", "last_push": 5}
MAILS = [{"id": "m-%d" % i, "email": "m%d@example.org" % i, "secretIn": "file", "colour": i} for i in range(3)]
MAIL = lambda n: json.dumps({"email": "new%s-%s@example.org" % (n, uuid.uuid4().hex[:8]), "imapHost": "127.0.0.1", "smtpHost": "127.0.0.1"})
MLISTS = [(n, [make(-2), make(-1)], make) for n, make in {      # the good ones, and how a new one looks
    "rules": lambda i: {"name": "R%s" % i, "enabled": True, "match": "all", "conds": [{"field": "from", "op": "is", "value": "r%s@example.org" % i}], "actions": [{"do": "read"}]},
    "blocked": lambda i: "b%s@example.org" % i, "vip": lambda i: "v%s@example.org" % i, "templates": lambda i: {"name": "T%s" % i, "subject": "", "text": "x"},
    "searches": lambda i: {"name": "S%s" % i, "query": "is:unread"}}.items()]
names = lambda rows, k: [r.get(k) for r in rows if isinstance(r, dict)]
KEEP = lambda k, v: (lambda d: d.get(k) == v)

WRITERS = [
    W("accounts", C + "accounts.json", ACCTS, acc("add"), acc("list"), dict(ACCTS, accounts=ACCTS["accounts"] + [5, {"id": 7}, {"name": "x"}]),
      lambda d: names(d["accounts"], "id")[:3] == ["dav-0", "dav-1", "dav-2"], b'{"accounts": 5}', stdin=ADD),
    W("playlist", D + "media/mixes/Road.m3u8", b"#EXTM3U\n#PLAYLIST:Road\n#EXTINF:3,A - a\n/m/a.mp3\n#EXTINF:3,B - b\n/m/b.mp3\n",
      qs("media-io.py", "pl", "add", "Road", lambda h, n: "/m/new%s.mp3" % n), None, b"#EXTM3U\n#EXTALB:Mine\n/m/a.mp3\n/m/b.mp3\n/m/\xff.mp3\n",
      lambda d: d[:2] == ["/m/a.mp3", "/m/b.mp3"], text=True),
    W("stations", D + "media/radio.json", [{"name": "Own", "url": "http://own"}], qs("media-io.py", "radio", "add", lambda h, n: "S%s" % n, lambda h, n: "http://s%s" % n), None,
      [{"name": "Own", "url": "http://own"}, 5, None], lambda d: "http://own" in names(d, "url")),
    W("hearts", D + "media/stats.json", {"/m/a.mp3": {"loved": True, "rating": 5}}, qs("media-io.py", "love", "on", lambda h, n: "/m/n%s.mp3" % n), None,
      {"/m/a.mp3": {"loved": True, "rating": 5}, "/m/b.mp3": 7}, KEEP("/m/a.mp3", {"loved": True, "rating": 5}), b"[1]"),
    W("shortcuts", C + "user-binds.json", {"version": 1, "binds": [BIND]}, qs("settings-io.py", "binds-save", lambda h, n: json.dumps([BIND, dict(BIND, id="n%s" % n, key="F8", label="N")])),
      qs("settings-io.py", "binds-list"), {"binds": [BIND, 5, dict(BIND, mods=5)]}, lambda d: "u1" in names(d["binds"], "id"), adds=False),
    W("terminal", C + "terminal/profiles.json", [PROF], qs("terminal-io.py", "profile-save", lambda h, n: json.dumps({"name": "P%s" % n})), qs("terminal-io.py", "state"),
      [PROF, 5, {"name": ""}, dict(PROF, id="odd", name="Odd", accent=[1])], lambda d: PROF in d, b'{"a": 1}', adds=False),
    W("clips (app)", S + "clipboard-pins/pins.json", [PIN], qs("clip-io.py", "pin", lambda h, n: str(n)), qs("clip-io.py", "list"), [PIN, 5, {"kind": "text"}], lambda d: "k1" in names(d, "key"), b"{}"),
    W("clips (command)", S + "clipboard-pins/pins.json", [PIN], lambda h, n: ["bash", str(BIN / "nyxus-clipboard"), "pin", str(n)], lambda h, n: ["bash", str(BIN / "nyxus-clipboard"), "json"],
      [PIN, 5, {"kind": "text"}], lambda d: "k1" in names(d, "key"), b"{}"),
    W("clips (window)", C + "clipboard-pins.json", ["mine"], gtk("nyxus_clipboard", "x = 'new' + n\nif hasattr(m, 'change_pins'): m.change_pins(lambda p: [x] + p)\nelse: m.save_pins([x] + m.load_pins())"),
      gtk("nyxus_clipboard", "m.load_pins()"), ["mine", 5, None], lambda d: "mine" in d, b"{}"),
    W("starred", D + "files-starred.json", ["/own/file"], qs("files-io.py", "star", "add", lambda h, n: str(h / "f" / str(n))), qs("files-io.py", "list", "starred:///"), ["/own/file", 5, None],
      lambda d: "/own/file" in d, b"{}"),
    W("hardware", C + "hardware-profiles.json", [HW], qs("hardware-io.py", "profiles", "new"), qs("hardware-io.py", "profiles", "list"), [HW, 5, "x"], lambda d: HW in d, b"{}"),
    W("account (command)", C + "account.json", ACCT, lambda h, n: ["bash", str(BIN / "nyxus-account"), "--init", "https://new", "t%s" % n], lambda h, n: ["bash", str(BIN / "nyxus-account"), "--status"],
      dict(ACCT, url=5), KEEP("last_push", 5), b"[1]", adds=False),
    W("account (window)", C + "account.json", ACCT, gtk("nyxus_account", "c = m.load_cfg(); c['n' + n] = 1; m.save_cfg(c)"), gtk("nyxus_account", "m.load_cfg()"),
      dict(ACCT, url=5), KEEP("token", "t0k"), b"[1]"),
    W("desktop notes", S + "sticky-desk.json", {"notes": [{"name": "Shop"}]}, lambda h, n: PY + [str(QS / "nyxus_safe.py"), "save", str(h / S / "sticky-desk.json")],
      lambda h, n: PY + [str(QS / "nyxus_safe.py"), "look", str(h / S / "sticky-desk.json")], None, lambda d: "Shop" in names(d["notes"], "name"), b"[1]",
      stdin=lambda n: json.dumps({"json": True, "loaded": True, "text": json.dumps({"notes": [{"name": "Shop"}, {"name": "N%s" % n}]})}), adds=False),
    W("mail accounts", C + "mail/accounts.json", MAILS, mail("addaccount", MAIL), mail("accounts"), MAILS + [5, {"id": 7}, {"id": "x"}, {"email": "x@example.org"}],
      lambda d: names(d, "id")[:3] == ["m-0", "m-1", "m-2"], b"{}", stdin=lambda n: "pw-%s" % n),
    W("mail passwords", C + "mail/secrets.json", {"m-0": "S-0", "m-1": "S-1"}, mail("addaccount", MAIL, keyring=False), mail("accounts", keyring=False), None,
      lambda d: (d.get("m-0"), d.get("m-1")) == ("S-0", "S-1"), b"[1]", stdin=lambda n: "pw-%s" % n),
    # Mail's lists and preferences (T-0236). A whole file of another kind is refused there, not set aside: test_t0236_mail_lists.py
    *(W("mail " + n, C + "mail/%s.json" % n, good, mail("setkv", n, lambda k, g=good, e=new: json.dumps(g + [e(k)]), json.dumps(good)), mail("kv", n), None,
        lambda d, g=good: d[:len(g)] == g, b"nul") for n, good, new in MLISTS),
    W("mail contacts", C + "mail/contacts.json", {"a@example.org": {"email": "a@example.org", "name": "A", "n": 3}}, mail("learn", str), mail("contacts"), None,
      lambda d: d["a@example.org"]["n"] == 3, b"nul"),
    W("mail preferences", C + "mail/prefs.json", {"blockAction": "trash", "keep": 500}, mail("setprefs", '{"density": "roomy"}'), mail("prefs"), None,
      lambda d: (d["blockAction"], d["keep"]) == ("trash", 500), b"nul", adds=False),
    # preferences (section 2)
    W("media settings", C + "media.json", {"folders": ["/m"], "auto_mixes": False}, qs("media-io.py", "folders", "add", lambda h, n: str(h / ("f/d%s" % n))), None, None,
      lambda d: d.get("auto_mixes") is False, b"[1]", adds=False),
    W("files view", C + "files-prefs.json", {"viewMode": "grid", "zoom": 2}, qs("files-io.py", "prefs", "set", '{"sortKey": "size"}'), qs("files-io.py", "prefs"), None, KEEP("viewMode", "grid"), b"[1]", adds=False),
    W("editor", C + "editor.json", {"prefs": {"fontSize": 20}, "recent": ["/a"]}, qs("editor-io.py", "setprefs", '{"wrap": false}'), qs("editor-io.py", "prefs"), None,
      lambda d: d["recent"] == ["/a"] and d["prefs"]["fontSize"] == 20, b"[1]", adds=False),
    W("screenshot", C + "screenshot.json", {"folder": "/shots", "format": "jpg"}, qs("screenshot-io.py", "setpref", "delay", "3"), qs("screenshot-io.py", "prefs"), None, KEEP("folder", "/shots"), b"[1]", adds=False),
    W("app settings", C + "app-prefs.json", {"other": {"a": 1}}, gtk("nyxus_appkit", "m.save_prefs('app' + n, {'b': 2})"), gtk("nyxus_appkit", "m.load_prefs('other')"), None, KEEP("other", {"a": 1}), b"[1]"),
    W("battery", C + "battery.json", {"limit": 80}, gtk("nyxus_battery", "s = m.load_settings(); s['n'] = 1; m.save_settings(s)"), gtk("nyxus_battery", "m.load_settings()"), None, KEEP("limit", 80), b"[1]", adds=False),
    W("network use", C + "netusage.json", {"cap": 80}, gtk("nyxus_netusage", "s = m.load_settings(); s['n'] = 1; m.save_settings(s)"), gtk("nyxus_netusage", "m.load_settings()"), None, KEEP("cap", 80), b"[1]", adds=False),
]

STUBS = {"notify-send": 'printf "%s\\n" "$*" >> "$HOME/told"', "secret-tool": "exit 0", "wl-copy": "cat > /dev/null",
         "cliphist": 'case "$1" in list) for i in $(seq 0 40); do printf "%s\\tclip %s\\n" $i $i; done;; decode) printf "clip %s" "$(cat)";; esac'}
CALIO = 'import json\nprint(json.dumps({"ok": True, "calendar": {"id": "c1"}}))\n'


class Room:
    def __init__(self, w):
        self.w, self.h = w, pathlib.Path(tempfile.mkdtemp(prefix="t151-", dir=ROOMS))
        (self.h / "bin").mkdir()
        for n, body in STUBS.items():
            (self.h / "bin" / n).write_text("#!/bin/bash\n%s\n" % body)
            (self.h / "bin" / n).chmod(0o755)
        (self.h / "acc").mkdir()
        for n in ("nyxus_accounts.py", "nyxus_safe.py"):
            shutil.copy(QS / n, self.h / "acc" / n)
        (self.h / "acc/calendar-io.py").write_text(CALIO)
        for i in range(41):
            (self.h / ("f/d%d" % i)).mkdir(parents=True)
            (self.h / "f" / str(i)).write_text("")
        self.f = self.h / w.path
        self.f.parent.mkdir(parents=True)
        self.env = {"HOME": str(self.h), "PATH": "%s/bin:/usr/bin" % self.h, "LANG": "C.UTF-8", "PYTHONPYCACHEPREFIX": CACHE.name, "NYXUS_APP_DIR": str(OPT), "NYXUS_QS_DIR": str(QS),
                    "XDG_RUNTIME_DIR": str(self.h), "NYXUS_TERM_NO_RELOAD": "1", "NYXUS_TERM_NO_VALIDATE": "1", "GSETTINGS_BACKEND": "memory",
                    "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent"}

    def __enter__(self):
        return self

    def __exit__(self, *_a):
        for d, _dirs, _files in os.walk(self.h):
            os.chmod(d, 0o700)
        shutil.rmtree(self.h, ignore_errors=True)

    def fresh(self, raw=None, bak=None):
        """Only this file (and its backup) in its folder, nothing told yet."""
        self.f.parent.chmod(0o700)
        for p in [*self.f.parent.glob(self.f.name + "*"), self.h / "told", self.h / S / "data-told.json"]:
            if p.is_dir() and not p.is_symlink():
                p.rmdir()
            elif os.path.lexists(p):
                p.unlink()
        if raw is not None:
            self.f.write_bytes(raw)
            self.f.chmod(0o600)
        if bak is not None:
            self.bak().write_bytes(bak)
            self.bak().chmod(0o600)

    def bak(self):
        return self.f.with_name(self.f.name + ".bak")

    def start(self, make, n=1):
        inp = self.w.stdin(n) if self.w.stdin and make is self.w.change else ""
        p = subprocess.Popen(make(self.h, n), env=self.env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, errors="replace", cwd="/", start_new_session=True,
                             preexec_fn=lambda: resource.setrlimit(resource.RLIMIT_AS, (CAP, CAP)))
        with contextlib.suppress(OSError):
            p.stdin.write(inp)
            p.stdin.flush()
        return p

    def end(self, p, secs=25):
        try:
            o, e = p.communicate(timeout=secs)
        except subprocess.TimeoutExpired:
            os.killpg(p.pid, signal.SIGKILL)
            p.communicate()
            raise AssertionError("it hangs") from None
        if "Traceback" in e:
            raise AssertionError("traceback: " + e.strip().splitlines()[-1][:200])
        return o + e

    def run(self, make, n=1):
        return self.end(self.start(make, n))

    def heard(self, said):
        """The person is told: in the answer, or with a notification (started by itself, so it may come a moment later)."""
        end = time.monotonic() + 3
        while self.f.name not in said:
            if (self.h / "told").exists():
                said += (self.h / "told").read_text()
            if time.monotonic() > end:
                return False
            time.sleep(0.03)
        return True

    def holds(self, raw=None):
        raw = self.f.read_bytes() if raw is None else raw
        if self.w.text:
            d = [x for x in raw.decode("utf-8", "surrogateescape").splitlines() if x and x[0] != "#"]
        else:
            d = json.loads(raw.decode("utf-8"))
        return d if self.w.has(d) else None

    def aside(self):
        return [p.read_bytes() for p in self.f.parent.iterdir() if p.name.startswith((self.f.name + ".corrupt-", self.f.name + ".kept-"))]

    def picture(self):
        return {p.name: (p.lstat().st_mode, p.lstat().st_ino, p.lstat().st_mtime_ns, p.read_bytes() if p.is_file() else b"") for p in self.f.parent.iterdir()}


def ok(cond, what):
    if not cond:
        raise AssertionError(what)


def unreadable(r, how):
    w, f = r.w, r.f
    r.fresh(w.raw())
    keep = f.with_name("away")
    if how == "closed":
        f.chmod(0)
    elif how == "folder closed":
        f.parent.chmod(0)
    else:
        f.rename(keep)
        {"link to nothing": lambda: f.symlink_to(r.h / "drive/x"), "link to itself": lambda: f.symlink_to(f), "device": lambda: f.symlink_to("/dev/zero"),
         "pipe": lambda: os.mkfifo(f), "folder": f.mkdir}[how]()
    was = f.lstat() if how != "folder closed" else None
    try:
        said = r.run(w.change)
        looked = r.run(w.look) if w.look else ""
    finally:
        f.parent.chmod(0o700)
    if was:
        now = f.lstat()
        ok((now.st_mode, now.st_ino) == (was.st_mode, was.st_ino), "it was replaced")
    ok(not (r.h / "drive").exists(), "something was made at the far end of the link")
    if how == "closed":
        f.chmod(0o600)
    elif how != "folder closed":
        f.rmdir() if how == "folder" else f.unlink()
        keep.rename(f)
    ok(f.read_bytes() == w.raw(), "the file is not as it was")
    ok(not r.aside(), "it was set aside, though it may be fine tomorrow")
    other = how == "folder closed" and w.name == "mail passwords" and "mail/accounts.json" in said      # both are in it, and this one is asked for first
    ok(other or r.heard(said), "the file is not named: %r" % said[-200:])
    ok(looked is not None, "")
    r.run(w.change)
    ok(r.holds() is not None and f.read_bytes() != w.raw(), "it can be read again, but the change is not saved")


def damage(w):
    if w.text:
        return {}
    good = w.raw()
    return {"empty": b"", "cut": good[:-3], "one bad byte": good.replace(b'"', b'"\xff', 1), "wrong type": w.wrong, "no end of brackets": NEST}


def damaged(r, raw, far):
    w, f = r.w, r.f
    r.fresh(raw, w.raw())
    if w.look:
        was = r.picture()
        r.run(w.look)
        ok(r.picture() == was, "looking at it changed the disk")
    said = r.run(w.change)
    ok(raw in r.aside(), "the damaged file is not kept")
    ok(r.holds() is not None, "the backup was not used")
    ok(r.heard(said) or w.name in QUIET, "nobody is told")
    if not far:                  # once per writer is enough for the rest: it does not look at the kind of damage any more
        return
    for n in (2, 3):
        r.run(w.change, n)
    ok(any(r.holds(p.read_bytes()) is not None for p in f.parent.glob(f.name + ".bak*")) or w.name in NO_BAK, "the good backup is gone")
    r.fresh(raw)
    r.run(w.change)
    ok(raw in r.aside() and f.exists() and f.read_bytes() != raw, "without a backup: the damaged file is not kept")


QUIET = ("battery", "network use", "app settings", "files view", "editor", "screenshot", "media settings")       # a preference: a copy is kept, no word is said
NO_BAK = ("account (command)", "account (window)")      # Disconnect promises that the token is gone, so there is no .bak


def odd(r):
    w = r.w
    raw = w.raw(w.odd)
    r.fresh(raw)
    if w.look:
        was = r.picture()
        r.run(w.look)
        ok(r.picture() == was, "looking at it changed the disk")
    for n in (1, 2):
        r.run(w.change, n)
    ok(r.aside() == [raw], "one copy of the whole file is kept, not %d" % len(r.aside()))
    if w.name not in ("account (command)",):
        ok(r.holds() is not None, "a good entry is gone")


def plain(r):
    """Normal use: the change is in, the rest is as it was, nothing is left lying about; a first start works; looking makes no file."""
    w, f = r.w, r.f
    r.fresh(w.raw())
    mode = f.stat().st_mode & 0o777
    r.run(w.change)
    ok(r.holds() is not None and f.read_bytes() != w.raw(), "the change is not saved")
    left = {p.name for p in f.parent.iterdir() if p.name.startswith("." + f.name) or p.name.startswith(f.name)}
    ok(left <= {f.name, f.name + ".bak"}, "left behind: %s" % left)
    ok(f.stat().st_mode & 0o777 in (mode, 0o600), "the mode changed")
    ok(not (r.h / "told").exists(), "a word is said about nothing")
    r.fresh()
    if w.look:
        r.run(w.look)
        ok(not f.exists(), "looking at it made the file")
    if w.name != "playlist":
        r.run(w.change)
        ok(f.exists(), "a first start does not save")
    r.fresh()
    real = r.h / "real"
    real.write_bytes(w.raw())
    f.symlink_to(real)
    r.run(w.change)
    ok(f.is_symlink() and r.holds() is not None and real.read_bytes() != w.raw(), "a link to the file is no link any more")


def twenty(r):
    """Eight for those that save their whole list: there is nothing to count, only that it is whole."""
    w = r.w
    r.fresh(w.raw())
    ps = [r.start(w.change, n) for n in range(1, 21 if w.adds else 9)]
    said = [r.end(p, 60) for p in ps]
    d = r.holds()
    ok(d is not None and not r.aside(), "the file is not whole")
    if w.adds:
        rows = d["accounts"] if w.name == "accounts" else d
        ok(len(rows) >= 20, "%d of 20 changes are in: %s" % (len(rows) - 1, said[0][-100:]))


def ended(r):
    w = r.w
    r.fresh(w.raw())
    t = time.monotonic()
    r.run(w.change)
    whole = time.monotonic() - t
    rnd = random.Random(151)
    for n in range(2, 7):
        p = r.start(w.change, n)
        time.sleep(whole * rnd.uniform(0.3, 1.0))
        with contextlib.suppress(ProcessLookupError):
            os.killpg(p.pid, signal.SIGKILL)
        p.communicate()
        ok(r.holds() is not None, "half a file")
        ok(not r.bak().exists() or r.holds(r.bak().read_bytes()) is not None, "half a backup")


FULL = """
import os, subprocess, sys
home, f, raw, damaged, argv, inp = [eval(a) for a in sys.argv[1:7]]
d = os.path.dirname(f)
for x in os.listdir(d): os.unlink(os.path.join(d, x)) if not os.path.isdir(os.path.join(d, x)) else None
subprocess.run(["mount", "-t", "tmpfs", "-o", "size=256k", "none", d], check=True)
open(f, "wb").write(damaged or raw)
if damaged: open(f + ".bak", "wb").write(raw)
def files(): return [x for x in os.listdir(d) if os.path.isfile(os.path.join(d, x))]
def fill():
    with open(d + "/fill", "wb", buffering=0) as fh:
        try:
            while True: fh.write(b"x" * 512)
        except OSError: pass
fill()
r = subprocess.run(argv, input=inp, capture_output=True, text=True, errors="replace", timeout=25)
full = {x: open(os.path.join(d, x), "rb").read() for x in files() if x != "fill"}
os.unlink(d + "/fill")
for _ in range(3 if damaged else 1): subprocess.run(argv, input=inp, capture_output=True, text=True, errors="replace", timeout=25)
print(repr((r.stdout + r.stderr, full, {x: open(os.path.join(d, x), "rb").read() for x in files()})))
"""


def full(r, raw):
    w, f = r.w, r.f
    inp = w.stdin(1) if w.stdin else ""
    p = subprocess.run(["unshare", "-Urm", sys.executable, "-c", FULL, *map(repr, (str(r.h), str(f), w.raw(), raw, w.change(r.h, 1), inp))], env=r.env, capture_output=True, text=True, timeout=120)
    ok(p.returncode == 0, "the small disk: " + p.stderr[-300:])
    said, then, after = eval(p.stdout.strip().splitlines()[-1])  # noqa: S307 - our own repr
    ok("Traceback" not in said, "traceback: " + said[-200:])
    good = [x for x in then if r.w.text and then[x] == w.raw() or not w.text and whole(r, then[x])]
    ok(good and (raw or then.get(f.name) == w.raw()), "on the full disk nothing good is left: %s" % sorted(then))
    if raw:
        ok(raw in then.values(), "the damaged file is gone")
        ok(whole(r, after[f.name]), "with room again the backup is not used")
        ok(raw in after.values(), "the damaged file is gone")
    else:
        ok(whole(r, after[f.name]) and after[f.name] != w.raw(), "with room again it is not saved")


def whole(r, raw):
    try:
        return r.holds(raw) is not None
    except (ValueError, KeyError, TypeError, AttributeError):
        return False


# ── PRP-0384 and the rest of the module itself ────────────────────────────
SAFE = '''
import errno, json, os, pathlib, sys, time
sys.path.insert(0, %r)
import nyxus_safe as s
f = pathlib.Path(sys.argv[1]); bak = f.with_name("x.json.bak"); GOOD, BAD = b'{"a": [1, 2]}', b'{"a": [1'
def names(): return sorted(p.name for p in f.parent.iterdir())
def every(): return [p.read_bytes() for p in f.parent.iterdir()]
def clean():
    for p in f.parent.iterdir(): p.unlink()
real = os.fsync
def full(on):
    def no(fd): raise OSError(errno.ENOSPC, "No space left on device")
    os.fsync = no if on else real
import subprocess
NEW = {"new": 1}
SAVE = """import json, pathlib, sys
sys.path.insert(0, sys.argv[1])
import nyxus_safe as s
NEW = {"new": 1}
if len(sys.argv) > 3: print("r", end="", flush=True); sys.stdin.read()
"""
OWN = SAVE; SAVE += "sys.exit(s.write_json(pathlib.Path(sys.argv[2]), NEW) or 0)"
def after(moment, code=None):
    "Right after that step of the module another program saves NEW. It gets 1.5 s: with the lock it waits, and saves then."
    was = getattr(s, moment)
    def step(*a, **k):
        global saver
        out = was(*a, **k); setattr(s, moment, was)
        saver = subprocess.Popen([sys.executable, "-c", OWN + code if code else SAVE, sys.path[0], str(f)])
        try: saver.wait(1.5)
        except subprocess.TimeoutExpired: pass
        return out
    setattr(s, moment, step)
    return lambda: setattr(s, moment, was)
'''
BACKUP = {
    "a full disk while the backup comes back": """
f.write_bytes(BAD); bak.write_bytes(GOOD); full(True)
for _ in range(3): assert s.read_json(f)[0] == {"a": [1, 2]}
full(False)
assert f.exists() and GOOD in every() and BAD in every(), names()
assert s.read_json(f)[0] == {"a": [1, 2]} and f.read_bytes() == GOOD and BAD in every()
for i in range(4): assert s.write_json(f, {"n": i}) == ""
assert BAD in every()
""",
    "a loss of the version before: the file missing, the damaged copy newer than the backup": """
bak.write_bytes(GOOD); time.sleep(0.02); f.write_bytes(BAD); os.replace(f, f.with_name("x.json.corrupt-2026-12-01"))
d, note = s.read_json(f, look=True); assert d == {"a": [1, 2]} and not f.exists()
d, note = s.read_json(f); assert d == {"a": [1, 2]} and "x.json.bak" in note and f.read_bytes() == GOOD, note
time.sleep(0.02); f.unlink(); assert s.read_json(f) == (None, ""), "deleted on purpose right after: it stays away"
""",
    "the same, but nothing reads it before two saves": """
bak.write_bytes(GOOD); time.sleep(0.02); f.write_bytes(BAD); os.replace(f, f.with_name("x.json.corrupt-2026-12-01"))
for i in range(3): assert s.write_json(f, {"n": i}) == ""
assert GOOD in every(), names()
""",
    "deleted on purpose": """
assert s.write_json(f, {"n": 1}) == s.write_json(f, {"n": 2}) == "" and bak.exists(); f.unlink()
assert s.read_json(f) == (None, "") and not f.exists()
f.write_bytes(BAD); assert s.read_json(f)[0] == {"n": 1}; time.sleep(0.02)
assert s.write_json(f, {"n": 3}) == ""; f.unlink()
assert s.read_json(f) == (None, "") and not f.exists(), "an old damaged copy beside it changes nothing"
""",
    "a save straight over a damaged file, twice": """
f.write_bytes(BAD); bak.write_bytes(GOOD)
for i in range(3): assert s.write_json(f, {"n": i}) == ""
assert GOOD in every() and BAD in every(), names()
f.unlink(); assert s.read_json(f) == (None, "")
""",
    "a full disk while the backup is rolled": """
f.write_bytes(GOOD); bak.write_bytes(b'{"old": 1}'); n = []
def second(fd):
    n.append(fd)
    if len(n) == 2: raise OSError(errno.ENOSPC, "No space left on device")       # the first is the file, the second its backup
    real(fd)
os.fsync = second; assert s.write_json(f, {"n": 1}) == "" and len(n) == 2; os.fsync = real
assert bak.read_bytes() == b'{"old": 1}' and names() == ["x.json", "x.json.bak"], names()
""",
    "ended between the two steps": """
f.write_bytes(BAD); bak.write_bytes(GOOD); r = os.replace
def stop(a, b): raise SystemExit
os.replace = stop
try: s.read_json(f)
except SystemExit: pass
os.replace = r; assert f.exists(); s.read_json(f)
assert f.read_bytes() == GOOD and len([n for n in names() if ".corrupt-" in n]) == 1, names()
""",
    "a private file stays private": """
os.umask(0o022); assert s.write_json(f, {"n": 1}, mode=0o600) == s.write_json(f, {"n": 2}, mode=0o600) == s.write_json(f, {"n": 3}) == ""
assert [p.stat().st_mode & 0o777 for p in (f, bak)] == [0o600, 0o600]
""",
    "and so at every step": """
os.umask(0); open_ = set()
def step(frame, event, arg):
    for p in f.parent.iterdir():
        try: m = p.stat().st_mode & 0o777
        except OSError: continue
        if m != 0o600: open_.add((p.name[:12], oct(m), frame.f_lineno))
    return step
for n, v in enumerate((1, 2, 3)):
    if n == 2: f.write_bytes(BAD); f.chmod(0o600)
    sys.settrace(step); assert s.write_json(f, {"n": v}, mode=0o600, validate=lambda x: True) == ""; sys.settrace(None)
assert not open_ and len(names()) == 4, (open_, names())
""",
    # a save that said "saved" is never replaced by the older backup: another program saves in exactly that moment
    "saved elsewhere while the backup of a missing file comes back": """
bak.write_bytes(GOOD); time.sleep(0.02); f.with_name("x.json.corrupt-2026-12-01").write_bytes(BAD)
after("_tmp_with"); s.read_json(f); saver.wait()
assert saver.returncode == 0 and json.loads(f.read_bytes()) == NEW and GOOD in every(), (names(), every())
""",
    "saved elsewhere while the backup of a damaged file comes back": """
for moment in ("_tmp_with", "_set_aside"):
    clean(); f.write_bytes(BAD); bak.write_bytes(GOOD)
    undo = after(moment); s.read_json(f); saver.wait(); undo()
    assert saver.returncode == 0 and json.loads(f.read_bytes()) == NEW and GOOD in every() and BAD in every(), (moment, names(), every())
""",
    "the same by a program that knows no lock": """
for moment, raw in (("_tmp_with", None), ("_tmp_with", BAD), ("_set_aside", BAD)):
    clean(); bak.write_bytes(GOOD); time.sleep(0.02)
    f.write_bytes(raw) if raw else f.with_name("x.json.corrupt-2026-12-01").write_bytes(BAD)
    undo = after(moment, "import os; open(sys.argv[2] + '.own', 'w').write(json.dumps(NEW)); os.replace(sys.argv[2] + '.own', sys.argv[2])")
    d, note = s.read_json(f); undo()
    assert d == NEW and json.loads(f.read_bytes()) == NEW and GOOD in every(), (moment, raw, d, note, names())
    assert BAD in every() or raw and moment == "_tmp_with", "that program wrote over the damaged file itself, else it is kept"
""",
    "many real races, nothing held up": """
for n in range(12):
    clean(); bak.write_bytes(GOOD); time.sleep(0.02); f.with_name("x.json.corrupt-2026-12-01").write_bytes(BAD)
    p = subprocess.Popen([sys.executable, "-c", SAVE, sys.path[0], str(f), "wait"], stdin=subprocess.PIPE, stdout=subprocess.PIPE); p.stdout.read(1)
    p.stdin.write(b"x"); p.stdin.close(); time.sleep(n / 10000); s.read_json(f); p.wait()
    assert p.returncode == 0 and json.loads(f.read_bytes()) == NEW, (n, names(), every())
""",
    "a drive without second names": """
def no(*a, **k): raise PermissionError(errno.EPERM, "Operation not permitted")
os.link = no; bak.write_bytes(GOOD); time.sleep(0.02); f.with_name("x.json.corrupt-2026-12-01").write_bytes(BAD)
assert s.read_json(f)[0] == {"a": [1, 2]} and f.read_bytes() == GOOD and names() == ["x.json", "x.json.bak", "x.json.corrupt-2026-12-01"], names()
""",
    "the lock: a save inside it does not wait for itself, one outside does": """
t = time.monotonic(); (f.parent.parent / "again").symlink_to(f.parent)
with s.locked(f), s.locked(f.parent.parent / "again/x.json"): assert s.write_json(f, {"n": 1}) == ""
f.write_bytes(BAD)
with s.locked(f): assert s.read_json(f)[0] is None and s.write_json(f, {"n": 2}) == ""
assert time.monotonic() - t < 2, "it waited for itself"
with s.locked(f):
    p = subprocess.Popen([sys.executable, "-c", SAVE, sys.path[0], str(f)]); time.sleep(0.6)
    assert p.poll() is None and json.loads(f.read_bytes()) == {"n": 2}, "it did not wait"
assert p.wait() == 0 and json.loads(f.read_bytes()) == NEW
""",
    "the longest names": """
for name in ("\u6b4c" * 80 + ".m3u8", "\u6b4c" * 83 + ".json", "n" * 255, "a" * 229 + "\u6b4c.json"):
    clean(); g = f.with_name(name)
    assert s.write_json(g, {"n": 1}) == s.write_json(g, {"n": 2}) == "" and json.loads(g.read_bytes()) == {"n": 2}, name
    g.write_bytes(BAD); note = s.keep_copy(g); assert s.keep_copy(g) == note and len(s.beside(g, "kept")) == 1, (note, names())
    assert s.write_json(g, {"n": 3}) == "" and [p.read_bytes() for p in s.beside(g, "corrupt")] == [BAD] and not s.leftovers(g), names()
    assert len(s.pending_notices([g])) == 2
""",
}


def module(name, code):
    with tempfile.TemporaryDirectory(prefix="t151-", dir=ROOMS) as t:
        (pathlib.Path(t) / "d").mkdir()
        r = subprocess.run(PY + ["-c", SAFE % str(QS) + code + "\nprint('done')", t + "/d/x.json"], env={"HOME": t, "PATH": "/usr/bin", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent", "PYTHONPYCACHEPREFIX": CACHE.name}, capture_output=True, text=True, timeout=30)
        ok(r.stdout.strip() == "done", r.stderr[-400:])


# ── Disconnect: no copy of the token stays ────────────────────────────────
TOKEN = "S3CR3T-T0KEN"
WINDOW = """
import os, signal, sys, threading, types
sys.path.insert(0, %r)
import nyxus_account as m
class Any:
    def __getattr__(self, k): return lambda *a, **kw: None
said = []
class Toast(Any):
    def add_toast(self, t): said.append(t.get_title())
w = types.SimpleNamespace(cfg={}, row_url=Any(), row_token=Any(), toast=Toast(), _render_stamp=lambda: None, _render_link_state=lambda: None)
def save(**more):
    w.cfg = m.load_cfg(); w.cfg.update(url="https://x", token=%r, **more); return m.save_cfg(w.cfg)
def disconnect(): m.AccountWindow._disconnect_response(w, None, "go")
def die(*a, **k): os.kill(os.getpid(), signal.SIGKILL)
""" % (str(OPT), TOKEN)
KILLED = "os.replace = die; save()"
LINK = lambda f, far, raw="{}": (far.parent.mkdir(), far.write_text(raw), f.symlink_to(far))
FORGET = {      # what happened before: programs of their own, one after the other, or a change made here
    "a save ended half way": (KILLED,),
    "a save ended half way, then a good one": (KILLED, "save()"),
    "a save of the version before ended half way": (lambda f, far: f.with_name(f.name + ".tmp").write_text(TOKEN), "save()"),
    "the file is a link": (LINK, "save()"),
    "a link, and a save through it ended half way": (LINK, KILLED),
    "a link to a damaged file": (lambda f, far: LINK(f, far, '{"token": "%s"' % TOKEN), "save()"),
    "a link to a link": (lambda f, far: (LINK(f, far), f.unlink(), f.with_name("mid").symlink_to(far), f.symlink_to("mid")), "save()"),
    "damaged, set aside and saved again": ("save()", lambda f, far: f.write_bytes(f.read_bytes()[:-2]), "save()"),
    "odd entries, a copy kept": (lambda f, far: f.write_text(json.dumps({"url": 5, "token": TOKEN})), "save()"),
    "a backup beside it": ("save()", lambda f, far: shutil.copy(f, str(f) + ".bak")),
    "a save of another thread that waits meanwhile": ("save()", """
save(); w.cfg["last_test"] = 1; go = threading.Event(); was = m._safe.locked
def late(*a, **k):
    go.set(); return was(*a, **k)
def other(): m._safe.locked = late; m.save_cfg(w.cfg)
t = threading.Thread(target=other)
with was(m.CFG): t.start(); go.wait(); disconnect()
t.join(); m._safe.locked = was; m.save_cfg(w.cfg)"""),
}


def forget(r, steps):
    f, far = r.f, r.h / "dots/acc.json"
    r.fresh()

    def program(code):
        return subprocess.run(PY + ["-c", WINDOW + code], env=r.env, capture_output=True, text=True, timeout=60)
    for step in steps:
        if callable(step):
            step(f, far)
        else:
            p = program(step)
            ok(p.returncode in (0, -9), p.stderr[-300:])
    if far.parent.exists():
        far.with_name("acc.json.bak-mine").write_text("the person's own")
    holds = lambda: [str(p.relative_to(r.h)) for p in r.h.rglob("*") if p.is_file() and TOKEN.encode() in p.read_bytes()]
    ok(holds() or "thread" in str(steps), "the case is empty: no token was there")
    p = program("disconnect(); print(said)")
    ok(p.returncode == 0 and "['Disconnected']" in p.stdout, p.stdout[-100:] + p.stderr[-300:])
    ok(not holds(), "the token is still in %s" % holds())
    ok(not far.parent.exists() or far.with_name("acc.json.bak-mine").exists(), "a file that is not ours is gone")


def cannot_forget(r):
    """A closed folder: what can not be removed is emptied; a closed file in it is named, never a false word."""
    r.fresh(json.dumps({"token": TOKEN}).encode())
    for mode, word in ((0o600, "['Disconnected']"), (0o400, "['Not everything")):
        r.f.write_bytes(json.dumps({"token": TOKEN}).encode())
        r.f.chmod(mode)
        r.f.parent.chmod(0o500)
        p = subprocess.run(PY + ["-c", WINDOW + "disconnect(); print(said)"], env=r.env, capture_output=True, text=True, timeout=60)
        r.f.parent.chmod(0o700)
        ok(word in p.stdout, p.stdout[-200:] + p.stderr[-300:])
        ok((TOKEN in r.f.read_text()) == (mode == 0o400), "the closed file: %o" % mode)
        r.f.chmod(0o600)
    ok(r.heard(""), "nobody is told which file")


def long_names(r):
    """Playlists of 78 to 80 Chinese letters: made, added to, and one with another player's lines is kept once."""
    for n in (78, 79, 80):
        name = "\u6b4c" * n
        for args in (("create", name), ("add", name, "/m/a.mp3"), ("add", name, "/m/b.mp3")):
            said = r.end(r.start(lambda h, _n, a=args: PY + [str(QS / "media-io.py"), "pl", *a]))
            ok('"ok": true' in said, "%d letters: %s" % (n, said[-200:]))
        f = r.f.with_name(name + ".m3u8")
        ok("/m/a.mp3" in f.read_text() and "/m/b.mp3" in f.read_text(), "%d letters: not saved" % n)
        f.write_bytes(b"#EXTM3U\n#EXTALB:Mine\n/m/\xff.mp3\n")
        for i in range(3):
            r.end(r.start(lambda h, _n, i=i: PY + [str(QS / "media-io.py"), "pl", "add", name, "/m/%d.mp3" % i]))
        ok(b"/m/2.mp3" in f.read_bytes(), "%d letters: with another player's lines it is not saved" % n)
        ok(sum(b"EXTALB" in p.read_bytes() for p in f.parent.iterdir()) == 1 and len(list(f.parent.iterdir())) == 2, "one copy is kept: %d files" % len(list(f.parent.iterdir())))
        for p in f.parent.iterdir():
            p.unlink()


def same():
    ok((QS / "nyxus_safe.py").read_bytes() == (OPT / "nyxus_safe.py").read_bytes(), "the two copies of nyxus_safe.py differ")


def main():
    if os.getuid() == 0:
        print("SKIP root reads everything")
        return 0
    want = sys.argv[1:]
    todo = [("nyxus_safe", n, lambda n=n, c=c: module(n, c)) for n, c in BACKUP.items()] + [("nyxus_safe", "both copies", same)]

    def with_room(w, fn, *a):
        def go():
            with Room(w) as r:
                fn(r, *a)
        return go
    window = next(w for w in WRITERS if w.name == "account (window)")
    todo += [("disconnect", n, with_room(window, forget, steps)) for n, steps in FORGET.items()]
    todo.append(("disconnect", "a closed folder", with_room(window, cannot_forget)))
    todo.append(("long names", "playlists", with_room(next(w for w in WRITERS if w.name == "playlist"), long_names)))
    for w in WRITERS:
        todo.append((w.name, "normal use", with_room(w, plain)))
        for how in ("closed", "folder closed", "link to nothing", "link to itself", "device", "pipe", "folder"):
            todo.append((w.name, how, with_room(w, unreadable, how)))
        for how, raw in damage(w).items():
            todo.append((w.name, how, with_room(w, damaged, raw, how == "cut")))
        if w.odd is not None:
            todo.append((w.name, "good next to bad", with_room(w, odd)))
        todo.append((w.name, "twenty at once", with_room(w, twenty)))
        todo.append((w.name, "ended in the middle", with_room(w, ended)))
        todo.append((w.name, "full disk", with_room(w, full, b"")))
        if not w.text:
            todo.append((w.name, "full disk, damaged", with_room(w, full, w.raw()[:-3])))
    todo = [t for t in todo if not want or t[0] in want]
    bad, spoken = [], threading.Lock()

    def one(t):
        why = ""
        try:
            t[2]()
        except AssertionError as e:
            why = str(e)
        except Exception:  # noqa: BLE001 - a case that breaks is a failure, the others still count
            why = traceback.format_exc()[-300:]
        with spoken:
            if why:
                bad.append(t)
                print("FAIL %s, %s: %s" % (t[0], t[1], why), flush=True)
    t0 = time.monotonic()
    with concurrent.futures.ThreadPoolExecutor(JOBS) as ex:
        list(ex.map(one, todo))
    print("test_t0151_writers: %s  %d of %d cases, %d writers, %.0f s" % ("FAIL" if bad else "PASS", len(todo) - len(bad), len(todo), len(WRITERS), time.monotonic() - t0))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
