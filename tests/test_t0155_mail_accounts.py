#!/usr/bin/env python3
"""T-0155, PRP-0390: Mail never loses the list of accounts and the saved passwords when their file can not be read.

The attacks every writer gets (closed, damaged, full disk, killed, twenty at once ...) are the rows "mail accounts" and
"mail passwords" of test_t0151_writers.py. Here is what only Mail has:

  gone      a removed account's password is in no copy any more: backups, set-aside and kept copies, what a killed save left,
            the file a link leads to. The other accounts keep theirs. What can not be emptied is named.
  unread    a copy that can not be read now is no damaged one: the removal is refused, changes nothing and names it. Once it
            can be read, the removal works. Only a copy that was read and is damaged is emptied, and that is said.
  half      a removal that can not be finished changes nothing, and "nothing was changed" is said only when that is true.
  words     a closed or damaged file is never "no such account", "wrong password" or "no accounts"; scheduled mail waits.
  together  add, change, order and remove from many processes at once, with a keyring and without.
  secret    no password in an answer, an argument or a file others can read.
  window    the real Mail window: it says which file it is and what to do, offers no first start, and goes on by itself later.
  languages every sentence of it in Spanish and French.

Throwaway homes, made-up accounts, no server, no session bus. Run: python3 -B tests/test_t0155_mail_accounts.py [part ...]
(exit 0 = PASS)     T155_TREE=<checkout> tests another tree
"""
import concurrent.futures, contextlib, json, os, pathlib, re, shutil, subprocess, sys, tempfile, traceback

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import test_audit_pack_data_safety as A  # noqa: E402  (the rooms and the QML runner of the T-0090 test)

QS = pathlib.Path(os.environ.get("T155_TREE") or A.REPO) / "quickshell"
PW = {"a": "S3CRET-of-A", "b": "S3CRET-of-B", "c": "S3CRET-of-C"}
ACC = lambda i, where="file": {"id": i, "email": i + "@example.org", "name": i, "label": "", "colour": 0, "secretIn": where, "imapHost": "127.0.0.1", "imapPort": 1, "imapSec": "none",
                               "smtpHost": "127.0.0.1", "smtpPort": 1, "smtpSec": "none", "provider": "other", "auth": "basic"}
# mail-io.py itself with a server that takes every password; `extra` is run before main()
RUN = """import importlib.util, json, sys
s = importlib.util.spec_from_file_location("mail_io", %r); m = importlib.util.module_from_spec(s); s.loader.exec_module(m)
if "real-test" not in sys.argv[1]: m.cmd_test = lambda blob, pw: {"ok": True, "secret": None}
exec(sys.argv.pop(1))
sys.exit(m.main())"""
KEYRING = 'd="$HOME/ring"; mkdir -p "$d"; case "$1" in store) cat > "$d/${@: -1}";; lookup) [ -s "$d/${@: -1}" ] && cat "$d/${@: -1}";; clear) rm -f "$d/${@: -1}";; esac'


class Home:
    def __init__(self, w, ring=False):
        self.w, self.h, self.d = w, w / "h", w / "h/.config/nyxus/mail"
        self.d.mkdir(parents=True)
        self.said = ""
        for t in ("python3", "bash", "cat", "mkdir", "rm"):
            A.link(w, t)
        if ring:
            A.stub(w, "secret-tool", KEYRING)

    def put(self, name, v, mode=0o600):
        f = self.d / name
        f.write_text(v if isinstance(v, str) else json.dumps(v))
        f.chmod(mode)
        return f

    def start(self, *a, extra="", stdin=""):
        p = subprocess.Popen([sys.executable, "-B", "-c", RUN % str(QS / "mail-io.py"), extra or "pass", *map(str, a)], env=A.env(self.w), stdin=subprocess.PIPE,
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, preexec_fn=lambda: os.umask(0))
        p.stdin.write(stdin)
        p.stdin.close()
        p.stdin = None
        return p

    def end(self, p):
        o, e = p.communicate(timeout=60)
        self.said += o + e
        return A.last_json(o) or {"raw": o, "err": e[-600:]}

    def io(self, *a, **k):
        return self.end(self.start(*a, **k))

    def ids(self):
        return [x["id"] for x in json.loads((self.d / "accounts.json").read_text())]

    def passwords(self):
        f = self.d / "secrets.json"
        return json.loads(f.read_text()) if f.exists() else {}

    def holders(self, pw):
        """Every file in the whole home that has it."""
        return sorted(str(p.relative_to(self.h)) for p in self.h.rglob("*") if p.is_file() and pw.encode() in p.read_bytes())


@contextlib.contextmanager
def home(ring=False, accounts="abc", secrets=True):
    with A.room("t155") as w:
        H = Home(w, ring)
        H.put("accounts.json", [ACC(i) for i in accounts])
        if secrets:
            H.put("secrets.json", {i: PW[i] for i in accounts})
        yield H


CUT = lambda d: json.dumps(d)[:-2]
PLACES = {      # where a second copy of the password can be: name -> put it there
    "nothing else": lambda H: None,
    "the backup": lambda H: H.put("secrets.json.bak", PW),
    "older backups": lambda H: (H.put("secrets.json.bak-2026-12-01", PW), H.put("secrets.json.bak-2026-12-01-2", PW)),
    "a damaged copy": lambda H: H.put("secrets.json.corrupt-2026-12-01", CUT(PW)),
    "a damaged copy without its name": lambda H: H.put("secrets.json.corrupt-2026-12-01", '{"\x01": "%s' % PW["a"]),
    "a damaged backup": lambda H: H.put("secrets.json.bak", CUT(PW)),
    "a kept copy": lambda H: H.put("secrets.json.kept-2026-12-01", PW),
    "a list in a backup": lambda H: H.put("secrets.json.bak", [PW["a"]]),
    "a killed save": lambda H: H.put(".secrets.json.tmp4242-4242", PW),
    "a killed save of the version before": lambda H: H.put(".secrets.json.x7_k2abc", CUT(PW)),
    "the file is a link": lambda H: link(H, "secrets.json", json.dumps(PW)),
    "a killed save through a link": lambda H: (link(H, "secrets.json", json.dumps(PW)), (H.h / "dots/.far.json.tmp4242-1").write_text(json.dumps(PW))),
    "the damaged copy is a link": lambda H: link(H, "secrets.json.corrupt-2026-12-01", CUT(PW)),
    "the file is damaged, the backup good": lambda H: (H.put("secrets.json.bak", PW), H.put("secrets.json", CUT(PW))),
    "the file is damaged, no backup": lambda H: H.put("secrets.json", CUT(PW)),
    "a real save before": lambda H: H.io("editaccount", "a", "{}", stdin=PW["a"]),
}


def link(H, name, text):
    (H.h / "dots").mkdir()
    far = H.h / "dots/far.json"
    far.write_text(text)
    far.chmod(0o600)
    f = H.d / name
    f.unlink(missing_ok=True)
    f.symlink_to(far)


def part_gone(P):
    for ring in (False, True):
        for name, make in PLACES.items():
            with home(ring) as H:
                make(H)
                if ring:
                    (H.h / "ring").mkdir(exist_ok=True)
                    (H.h / "ring/a").write_text(PW["a"])
                before = H.holders(PW["a"])
                r = H.io("removeaccount", "a")
                left, lost = H.holders(PW["a"]), "the file is damaged, no backup" == name
                P.ok(before and r.get("ok") and not left and H.ids() == ["b", "c"], "%s%s: it is gone" % (name, ", keyring" if ring else ""), (r, before, left))
                P.ok(lost or H.passwords() == {k: PW[k] for k in "bc"}, "   the others keep theirs", H.passwords())
                if name == "the backup":
                    P.ok(json.loads((H.d / "secrets.json.bak").read_text()) == {k: PW[k] for k in "bc"}, "   also in the backup")
                if lost:
                    P.ok(r["notes"][0]["what"] == "secrets" and r["notes"][0]["state"] == "aside", "   and the person hears that the others have to be typed again", r)
                    r = H.io("sync", "b", "INBOX")
                    P.ok(r.get("kind") == "store" and "secrets.json" in r["error"], "   now and later, not 'wrong password'", r)
                P.ok(not [p.name for p in H.d.iterdir() if p.name.startswith(".")], "   nothing half written lies about")
    with home() as H:                                                        # a copy that can not be emptied: named, never a false word
        link(H, "secrets.json.corrupt-2026-12-01", CUT(PW))
        (H.h / "dots/far.json").chmod(0o400)
        (H.h / "dots").chmod(0o500)
        r = H.io("removeaccount", "a")
        P.ok(r.get("ok") and [(n["state"], n["file"]) for n in r.get("notes", [])] == [("left", "~/dots/far.json")], "a copy nobody can change: it is named", r)
    with home() as H:                                                        # adding or changing is no removal: damaged copies stay whole
        H.put("secrets.json.corrupt-2026-12-01", CUT(PW))
        H.io("addaccount", json.dumps(ACC("new")), stdin="pw-n")
        H.io("editaccount", "a", '{"label": "L"}', stdin="pw-2")
        P.ok((H.d / "secrets.json.corrupt-2026-12-01").read_text() == CUT(PW) and H.passwords()["a"] == "pw-2" and H.passwords()["b"] == PW["b"], "no removal: a damaged copy stays as it is")
    with home(True) as H:                                                    # a sign-in that renews itself while the account goes
        H.io("removeaccount", "a")
        H.io("presets", extra='m._renew_secret("a", "S3CRET-of-A")\nm._renew_secret("b", "renewed")')
        P.ok(not H.holders(PW["a"]) and (H.h / "ring/b").read_text() == "renewed" and "b" not in H.passwords(), "a sign-in renewed after the removal is not kept; another one is", H.holders(PW["a"]))
    with home() as H:
        H.io("removeaccount", "a")
        H.io("presets", extra='m._renew_secret("a", "S3CRET-of-A")\nm._renew_secret("b", "renewed")')
        P.ok(not H.holders(PW["a"]) and H.passwords() == {"b": "renewed", "c": PW["c"]}, "   the same without a keyring", H.passwords())


NOREAD = """import errno, pathlib
real = pathlib.Path.read_bytes
def rb(self):
    if self.name == %r: raise OSError(errno.EIO, "Input/output error")
    return real(self)
pathlib.Path.read_bytes = rb"""


def far_copy(H, name, there):
    """a copy that is a link: to a closed file, or to a drive that is not there. -> what makes it readable"""
    link(H, name, json.dumps(PW))
    far = H.h / "dots/far.json"
    if there:
        far.chmod(0)
        return lambda: far.chmod(0o600)
    (H.h / "dots").rename(H.h / "unplugged")
    return lambda: (H.h / "unplugged").rename(H.h / "dots")


def shut(H, name, text=None):
    f = H.put(name, text or PW, 0)
    return lambda: f.chmod(0o600)


UNREAD = {      # name -> (the file, how it is spoiled -> how it is mended, what the helper is run with)
    "a closed backup": ("secrets.json.bak", shut, ""),
    "an older closed backup": ("secrets.json.bak-2026-12-01", shut, ""),
    "a backup with a read error": ("secrets.json.bak", lambda H, n: H.put(n, PW) and None, NOREAD % "secrets.json.bak"),
    "a backup that links to a closed file": ("secrets.json.bak", lambda H, n: far_copy(H, n, True), ""),
    "a backup on an unplugged drive": ("secrets.json.bak", lambda H, n: far_copy(H, n, False), ""),
    "an older backup on an unplugged drive": ("secrets.json.bak-2026-12-01", lambda H, n: far_copy(H, n, False), ""),
    "a closed damaged copy": ("secrets.json.corrupt-2026-12-01", lambda H, n: shut(H, n, CUT(PW)), ""),
    "a damaged copy on an unplugged drive": ("secrets.json.corrupt-2026-12-01", lambda H, n: far_copy(H, n, False), ""),
    "a closed kept copy": ("secrets.json.kept-2026-12-01", shut, ""),
}


def everything(H):
    """each name in Mail's folder: what kind it is, its mode, its bytes (or that they can not be read), where a link leads"""
    out = {}
    for p in sorted(H.d.iterdir()):
        try:
            b = p.read_bytes()
        except OSError as e:
            b = e.errno
        out[p.name] = (oct(p.lstat().st_mode), p.lstat().st_size, os.readlink(p) if p.is_symlink() else "", b)
    return out


def part_unread(P):
    for name, (file, spoil, extra) in UNREAD.items():
        for main in ("good", "damaged", "typed again"):
            with home() as H:
                if main != "good":
                    H.put("secrets.json", CUT(PW))
                mend = spoil(H, file)
                if main == "typed again":
                    H.io("editaccount", "a", "{}", stdin="S3CRET-a2", extra=extra)
                was = everything(H)
                r = H.io("removeaccount", "a", extra=extra)
                tag = "%s, secrets.json %s" % (name, main)
                P.ok(r.get("ok") is False and r.get("kind") == "store" and r["store"]["state"] == "copy" and r["store"]["file"].startswith("~/.config/nyxus/mail/" + file), "%s: refused, and it is named" % tag, r)
                P.ok(everything(H) == was and H.ids() == ["a", "b", "c"], "   nothing at all is changed", (was, everything(H)))
                with contextlib.suppress(OSError):                           # an older Mail deleted it
                    if mend:
                        mend()
                P.ok("corrupt" in file or H.holders(PW["b"]), "   b's password is still there", H.holders(PW["b"]))
                r = H.io("removeaccount", "a")
                P.ok(r.get("ok") and H.ids() == ["b", "c"] and not H.holders(PW["a"]) and not H.holders("S3CRET-a2"), "   it can be read again: the account and its password go", (r, H.holders(PW["a"])))
                if "corrupt" not in file:
                    P.ok(H.holders(PW["b"]) and H.holders(PW["c"]), "   and the others' passwords are still there", os.listdir(H.d))
    with home() as H:                                                        # the list is damaged too: also that is left for later
        H.put("accounts.json.bak", [ACC(i) for i in "abc"])
        H.put("accounts.json", "[")
        shut(H, "secrets.json.bak")
        was = everything(H)
        r = H.io("removeaccount", "a")
        P.ok(r.get("ok") is False and r["store"]["state"] == "copy" and everything(H) == was, "a damaged list and a closed backup: nothing is changed", r)
    with home() as H:                                                        # no removal: such a copy is in nobody's way
        shut(H, "secrets.json.bak-2026-12-01")
        r = H.io("addaccount", json.dumps(ACC("new")), stdin="pw-n"), H.io("editaccount", "a", '{"label": "L"}', stdin="pw-2"), H.io("reorder", '["c"]')
        P.ok(all(x.get("ok") for x in r) and (H.d / "secrets.json.bak-2026-12-01").stat().st_size > 0, "adding, changing and ordering go on beside a closed backup", r)
    with home() as H:                                                        # a folder of that name is no copy
        (H.d / "secrets.json.bak-old").mkdir()
        r = H.io("removeaccount", "a")
        P.ok(r.get("ok") and not H.holders(PW["a"]), "a folder with such a name stops nothing", r)
    # the file Mail promised to keep
    with home() as H:
        H.put("secrets.json", CUT(PW))
        H.io("editaccount", "a", "{}", stdin="typed again")
        kept = next(H.d.glob("secrets.json.corrupt-*"))
        r = H.io("removeaccount", "c")
        P.ok(r.get("ok") and kept.read_bytes() == b"" and [(n["state"], n["file"]) for n in r.get("notes", [])] == [("emptied", "~/.config/nyxus/mail/" + kept.name)], "the damaged file Mail kept is emptied later: that is said, with its name", r)
        r = H.io("removeaccount", "b")
        P.ok(r.get("ok") and not r.get("notes"), "   once", r)
    # a good copy that can not be saved
    deny = 'w = m._safe.write_bytes\ndef no(p, *a, **k):\n    return "could not save %s: No space left on device" % p.name if ".bak" in p.name else w(p, *a, **k)\nm._safe.write_bytes = no'
    with home() as H:
        H.put("secrets.json.bak", PW)
        was = everything(H)
        r = H.io("removeaccount", "a", extra=deny)
        P.ok(r.get("ok") is False and r["store"]["state"] == "unsaved" and everything(H) == was, "a good backup that can not be saved is not emptied, and nothing is changed", (r, os.listdir(H.d)))


def picture(H):
    return {p.name: p.read_bytes() for p in H.d.iterdir() if p.is_file()}


def part_half(P):
    with home() as H:
        was = picture(H)
        (H.d / "secrets.json").chmod(0)
        r = H.io("removeaccount", "a")
        (H.d / "secrets.json").chmod(0o600)
        P.ok(r.get("ok") is False and r["store"]["what"] == "secrets" and r["store"]["state"] == "closed" and picture(H) == was, "the passwords can not be read: the account is not removed either", r)
    full = ('w = m._safe.write_json\ndef no(p, *a, **k):\n    if p.name == "accounts.json": return "could not save accounts.json: No space left on device"\n    return w(p, *a, **k)\nm._safe.write_json = no')
    with home() as H:
        r = H.io("removeaccount", "a", extra=full)
        P.ok(r.get("ok") is False and r["store"]["state"] == "unsaved" and H.ids() == ["a", "b", "c"] and H.passwords() == PW, "the list can not be saved: the password is back", (r, H.passwords()))
    # the disk is full from the list on: what was done before can not be undone, so the words must not say it was
    after = full + '\nreal_no = no\ndef no2(p, *a, **k):\n    e = real_no(p, *a, **k)\n    if e: m._safe.write_json = lambda q, *a, **k: "could not save %s: No space left on device" % q.name\n    return e\nm._safe.write_json = no2'
    with home() as H:
        r = H.io("removeaccount", "a", extra=after)
        P.ok(r.get("ok") is False and H.ids() == ["a", "b", "c"] and "a" not in H.passwords() and r["store"]["state"] == "partly", "the password can not be put back: it is not said that nothing was changed", (r, H.passwords()))
        r = H.io("removeaccount", "a")
        P.ok(r.get("ok") and H.ids() == ["b", "c"] and not H.holders(PW["a"]), "   and trying again finishes it", r)
    with home() as H:
        r = H.io("addaccount", json.dumps(ACC("new")), stdin="S3CRET-new", extra=after)
        P.ok(r.get("ok") is False and H.ids() == ["a", "b", "c"] and H.holders("S3CRET-new") and r["store"]["state"] == "stray", "the password of an account that was not added can not be taken out: that is said", r)
    for name, make in (("a backup had it too", lambda H: H.put("secrets.json.bak", PW)), ("a damaged copy was emptied", lambda H: H.put("secrets.json.corrupt-2026-12-01", CUT(PW)))):
        with home() as H:
            make(H)
            r = H.io("removeaccount", "a", extra=full)
            P.ok(r.get("ok") is False and r["store"]["state"] == "partly" and H.ids() == ["a", "b", "c"] and H.passwords() == PW, "the list can not be saved, %s: the password is back, and 'nothing was changed' is not said" % name, r)
    for ring in (False, True):
        with home(ring) as H:
            r = H.io("editaccount", "a", '{"label": "L"}', stdin="S3CRET-a2", extra=full)
            P.ok(r.get("ok") is False and r["store"]["state"] == "partly" and H.holders("S3CRET-a2"), "a new password is saved and the list is not%s: the same" % (", keyring" if ring else ""), r)
    with home() as H:
        was = everything(H)
        r = H.io("editaccount", "a", '{"label": "L"}', extra=full)
        P.ok(r["store"]["state"] == "unsaved" and everything(H) == was, "only the list, and it can not be saved: nothing was changed, and that is said", r)
    for ring in (False, True):
        with home(ring) as H:
            r = H.io("addaccount", json.dumps(ACC("new")), stdin="S3CRET-new", extra=full)
            P.ok(r.get("ok") is False and "accounts.json" in r["error"] and not H.holders("S3CRET-new"), "an account that could not be saved leaves no password%s" % (" in the keyring" if ring else ""), (r, H.holders("S3CRET-new")))
            r = H.io("addaccount", json.dumps(ACC("a")), stdin="S3CRET-new")
            P.ok(r.get("ok") is False and "already set up" in r["error"] and not H.holders("S3CRET-new"), "   nor does one that is there already", r)
    with home(secrets=False) as H:
        H.put("accounts.json", [ACC("a")], 0)
        r = H.io("addaccount", json.dumps(ACC("new")), stdin="x", extra='m.cmd_test = lambda *a: (_ for _ in ()).throw(SystemExit("signed in"))')
        P.ok(r.get("kind") == "store", "it is said before the sign-in, not after it", r)


def part_words(P):
    each = (("folders", "a"), ("sync", "a", "INBOX"), ("send", "a", '{"to": "x@example.org"}'), ("queue", "a", '{"sendAt": 5}'), ("editaccount", "a", '{"label": "X"}'), ("reorder", '["c", "a"]'),
            ("removeaccount", "a"), ("check",), ("contacts",), ("localsearch", "{}"))
    for state, spoil in (("closed", lambda f: f.chmod(0)), ("damaged", lambda f: f.write_text('[{"id": "a"'))):
        with home() as H:
            f = H.d / "accounts.json"
            spoil(f)
            f.chmod(f.stat().st_mode & 0o600)
            was = (f.stat().st_ino, f.stat().st_mtime_ns)
            for a in each:
                r = H.io(*a)
                P.ok(r.get("ok") is False and r.get("kind") == "store" and r["store"]["state"] == state and r["store"]["file"] == "~/.config/nyxus/mail/accounts.json", "%s list, %s: names the file" % (state, a[0]), r)
            r = H.io("accounts")
            P.ok(r["accounts"] == [] and r["stores"][0]["state"] == state and r["ok"] is (state == "damaged"), "   `accounts` says it is not empty", r)
            P.ok((f.stat().st_ino, f.stat().st_mtime_ns) == was and len(list(H.d.iterdir())) == 2, "   and the file is where it was", os.listdir(H.d))
            box = H.h / ".local/state/nyxus/mail/outbox"
            box.mkdir(parents=True)
            (box / "q1.json").write_text('{"account": "a", "to": "x@example.org", "sendAt": 5}')
            r = H.io("sendqueue")
            P.ok(r.get("ok") and r["failed"] == [] and r["notes"][0]["state"] == state and json.loads((box / "q1.json").read_text()) == {"account": "a", "to": "x@example.org", "sendAt": 5},
                 "   a scheduled message waits as it is", r)
            p = H.start("idle", "a", extra="def stop(_s): sys.exit(0)\nm.time.sleep = stop")
            r = H.end(p)
            P.ok(r.get("event") == "offline" and r["store"]["state"] == state, "   push tries again later, it does not stop for good", r)
    with home() as H:                                                        # set aside by a program in between: still no first start
        (H.d / "accounts.json").rename(H.d / "accounts.json.corrupt-2026-12-01")
        r = H.io("accounts")
        P.ok(r["accounts"] == [] and r["stores"][0]["state"] == "damaged" and r["stores"][0]["kept"] == "accounts.json.corrupt-2026-12-01", "set aside, nothing saved since: that is said", r)
    for state, spoil in (("closed", lambda f: f.chmod(0)), ("damaged", lambda f: f.write_text(CUT(PW)))):
        with home() as H:
            spoil(H.d / "secrets.json")
            r = H.io("check")
            P.ok(r.get("ok") and len(r["errors"]) == 3 and all(e["kind"] == "store" and e["store"]["what"] == "secrets" and e["store"]["state"] == state for e in r["errors"]), "%s passwords: not 'wrong password'" % state, r)
            r = H.io("accounts")
            P.ok(r["ok"] and len(r["accounts"]) == 3 and [s["state"] for s in r["stores"]] == [state], "   the accounts are there, and what is wrong", r)
            r = H.io("editaccount", "a", '{"label": "X"}')
            P.ok(r.get("ok") and r["account"]["label"] == "X", "   a new name for an account does not need them", r)
    with home() as H:
        H.put("secrets.json", CUT(PW))
        H.io("editaccount", "a", "{}", stdin="typed again")
        P.ok(H.passwords() == {"a": "typed again"} and [p.read_text() for p in H.d.glob("secrets.json.corrupt-*")] == [CUT(PW)], "typed again: saved, and the damaged file is kept beside it", os.listdir(H.d))
    with home() as H:
        H.put("accounts.json", [dict(ACC(i), secretIn="keyring") for i in "abc"])
        H.put("secrets.json", "{", 0o600)
        P.ok(H.io("accounts")["stores"] == [], "all passwords in the keyring: an old file nobody uses is no news")
    with A.room("t155n") as w:
        H = Home(w)
        r = H.io("accounts")
        P.ok(r == {"ok": True, "error": "", "stores": [], "accounts": []} and not any(H.d.iterdir()), "a first start is a first start, and makes no file", r)


def part_together(P):
    for ring in (False, True):
        with home(ring) as H:
            if ring:
                (H.h / "ring").mkdir()
            jobs = [("addaccount", json.dumps(ACC("n%d" % i))) for i in range(10)] + [("editaccount", "a", json.dumps({k: "new-" + k})) for k in ("label", "name", "signature")] \
                + [("reorder", '["c", "b", "a"]'), ("removeaccount", "b"), ("editaccount", "c", '{"colour": 7}')]
            ps = [H.start(*a, stdin="pw-of-%s" % json.loads(a[1])["id"] if a[0] == "addaccount" else "") for a in jobs]
            rs = [H.end(p) for p in ps]
            rows = {x["email"]: x for x in json.loads((H.d / "accounts.json").read_text())}
            tag = "with a keyring" if ring else "without a keyring"
            P.ok(all(r.get("ok") for r in rs) and len(rows) == 12 and "b@example.org" not in rows, "sixteen at once, %s: every change went in" % tag, ([r for r in rs if not r.get("ok")], sorted(rows)))
            P.ok([rows["a@example.org"][k] for k in ("label", "name", "signature")] == ["new-label", "new-name", "new-signature"] and rows["c@example.org"]["colour"] == 7, "   three changes to one account do not undo each other", rows["a@example.org"])
            have = {p.name: p.read_text() for p in (H.h / "ring").iterdir()} if ring else H.passwords()
            P.ok(all(have.get(x["id"]) == "pw-of-" + e.split("@")[0] for e, x in rows.items() if e[0] == "n"), "   every new account has its own password", have)
            P.ok(not H.holders(PW["b"]), "   the removed one's is gone", H.holders(PW["b"]))


def part_secret(P):
    for ring in (False, True):
        with home(ring) as H:
            for f, m in (("accounts.json", 0o644), ("secrets.json", 0o644)):
                (H.d / f).chmod(m)
            H.d.chmod(0o755)
            H.io("accounts")
            H.io("addaccount", json.dumps(ACC("n1")), stdin="S3CRET-n1")
            H.io("editaccount", "a", '{"label": "X"}', stdin="S3CRET-a2")
            H.io("addaccount", json.dumps(ACC("n2")), stdin="S3CRET-n2")
            (H.d / "secrets.json").write_text(CUT(PW))
            H.io("editaccount", "b", "{}", stdin="S3CRET-b2")
            for a in (("accounts",), ("check",), ("removeaccount", "c"), ("sync", "a", "INBOX")):
                H.io(*a)
            H.put("secrets.json", PW, 0)
            for a in (("accounts",), ("check",), ("removeaccount", "a"), ("addaccount", json.dumps(ACC("n3")))):
                H.io(*a, stdin="S3CRET-n3")
            (H.d / "secrets.json").chmod(0o600)
            tag = "keyring" if ring else "file"
            P.ok("S3CRET" not in H.said and "Traceback" not in H.said, "%s: no password in any answer" % tag, H.said[-600:])
            P.ok("S3CRET" not in (H.w / "calls").read_text(), "   nor on a command line", (H.w / "calls").read_text()[-300:])
            own = [p for p in H.d.iterdir() if p.is_file() and b"S3CRET" in p.read_bytes() and ".corrupt-" not in p.name]
            P.ok(H.d.stat().st_mode & 0o777 == 0o700 and all(p.stat().st_mode & 0o777 == 0o600 for p in own), "   nor in a file others can read", [(p.name, oct(p.stat().st_mode)) for p in own])


WINDOW = r"""
    Mail { id: m; Component.onCompleted: Bus.mailOpen = true }
    function texts() { var out = []; (function walk(o, d) { if (!o || d > 70 || o.visible === false) return; if (typeof o.text === "string" && o.text.length && (o.font !== undefined || typeof o.clicked === "function")) out.push(o.text);
        var k = o.data || o.children || []; for (var i = 0; i < k.length; i++) walk(k[i], d + 1);
        if (o.contentItem && o.contentItem !== o) walk(o.contentItem, d + 1); })(m, 0); return out; }
    function press(t) { var hit = null; (function walk(o, d) { if (!o || hit || d > 70 || o.visible === false) return; if (o.text === t && typeof o.clicked === "function") { hit = o; return; }
        var k = o.data || o.children || []; for (var i = 0; i < k.length; i++) walk(k[i], d + 1);
        if (o.contentItem && o.contentItem !== o) walk(o.contentItem, d + 1); })(m, 0); if (hit) hit.clicked(); }
    function now() { return { quiet: !m.local.active, texts: root.texts(), sheet: m.sheet, title: m.subtitleText, n: m.accounts.length, stores: (m.stores || []).map(function (s) { return s.what + " " + s.state; }), compose: m.composeOn,
                              label: m.accounts.length ? m.accounts[0].label : "" }; }
    Process { id: fix; command: ["sh", "-c", "chmod 600 \"$HOME\"/.config/nyxus/mail/*.json"] }
    Process { id: shut; command: ["sh", "-c", "chmod 000 \"$HOME\"/.config/nyxus/mail/accounts.json"] }
"""
# a step comes when the helper has been quiet for so many tenths of a second: a busy machine only makes it later. The runner
# looks for 10 s at most, and Mail starts eleven helpers one after the other: so it is asked again, four times at the start.
WAIT = '[function () { return m.booted && m.started && !m.local.active; }, function () { }, 3]'
SHOT = '[function () { return m.booted && m.started && !m.local.active; }, function () { root.say("%s", root.now()); try { %s } catch (e) { console.warn(e); } }, %d]'


def part_window(P):
    def run(name, spoil, steps, accounts="ab"):
        with home(accounts=accounts) as H:
            A.link(H.w, "chmod")
            spoil(H)
            plan = ",\n        ".join([WAIT] * 4 + [x for ms, what, do in steps + [(400, "last", "Qt.quit();")] for x in (WAIT, SHOT % (what, do, ms // 100))])
            rows, log = A.qml(H.w, name, WINDOW + "    property var plan: [\n        %s\n    ]\n" % plan)
            return rows if A.got_all(P, rows, [s[1] for s in steps], log, "%s, the real Mail window" % name) else None
    saw = lambda r, t: any(t in x for x in r["texts"])
    F = "~/.config/nyxus/mail/accounts.json"
    with concurrent.futures.ThreadPoolExecutor(5) as ex:             # two shells at a time: A.SHELLS
        got = {a[0]: ex.submit(run, *a) for a in (
            ("closed", lambda H: (H.d / "accounts.json").chmod(0), [(1200, "up", "m.compose(null);"), (400, "write", "m.openSheet('setup');"), (900, "add", "fix.running = true;"), (300, "open", "m.checkStores();"), (1500, "again", "")]),
            ("damaged", lambda H: H.put("accounts.json", '[{"id": '), [(1200, "up", "m.openSheet('setup');"), (400, "add", "")]),
            ("backup", lambda H: (H.put("accounts.json.bak", [ACC(i) for i in "ab"]), H.put("accounts.json", "[")), [(1200, "up", "m.local.run(['editaccount', 'a', '{\"label\": \"Mine\"}'], function () { m.loadAccounts(false); });"), (1500, "saved", "root.press('OK');"), (500, "read", "")]),
            ("passwords", lambda H: (H.d / "secrets.json").chmod(0), [(1500, "up", "fix.running = true;"), (300, "open", "m.checkStores();"), (1200, "again", "shut.running = true;"), (300, "gone", "m.moveAccount('a', 1);"), (900, "late", "")]),
            ("first", lambda H: (H.d / "accounts.json").unlink(), [(1200, "up", "")], ""),
        )}
    r = got["closed"].result()
    if r:
        P.ok(saw(r["up"], "can't be read right now") and saw(r["up"], F) and saw(r["up"], "are not gone") and saw(r["up"], "Try again"), "a closed list: which file, that nothing is lost, what to do", r["up"])
        P.ok(r["up"]["sheet"] == "" and not saw(r["up"], "All your mail") and not saw(r["up"], "Add an account") and r["up"]["title"] == "Your accounts can't be read", "   and it does not look like a first start", r["up"])
        P.ok(r["add"]["sheet"] == "" and not r["add"]["compose"], "   New message and Add an account lead to that page, not into a set-up that can not be saved", (r["write"], r["add"]))
        P.ok(r["again"]["n"] == 2 and r["again"]["stores"] == [] and not saw(r["again"], F), "   it can be read again: the accounts are back", r["again"])
    r = got["damaged"].result()
    if r:
        P.ok(saw(r["up"], "is damaged") and saw(r["up"], F) and saw(r["up"], "Add an account") and r["up"]["sheet"] == "", "a damaged list without a backup: said, with the way on", r["up"])
        P.ok(r["add"]["sheet"] == "setup", "   and accounts can be added", r["add"])
    r = got["backup"].result()
    if r:
        P.ok(r["up"]["n"] == 2 and saw(r["up"], "uses its last good backup") and saw(r["up"], F), "a damaged list with a backup: the accounts are there, and it is said", r["up"])
        P.ok(r["saved"]["label"] == "Mine" and r["saved"]["stores"] == [] and saw(r["saved"], "The damaged file is kept as accounts.json.corrupt-") and saw(r["saved"], "OK"), "   after a change: where the damaged one is, until it is read", r["saved"])
        P.ok(not saw(r["read"], "The damaged file is kept"), "   and then it goes", r["read"])
    r = got["passwords"].result()
    if r:
        P.ok(r["up"]["n"] == 2 and saw(r["up"], "can't read your saved passwords: ~/.config/nyxus/mail/secrets.json"), "closed passwords: the accounts are there, and it is said", r["up"])
        P.ok(r["again"]["stores"] == [] and not saw(r["again"], "secrets.json"), "   it goes when they can be read", r["again"])
        P.ok(r["late"]["n"] == 2 and saw(r["late"], F), "the list is closed while Mail is open: the accounts stay on the screen, and a change that is refused says why", r["late"])
    r = got["first"].result()
    if r:
        P.ok(saw(r["up"], "All your mail, in Nyxus") and r["up"]["sheet"] == "setup" and r["up"]["stores"] == [], "a first start: as before", r["up"])


def part_languages(P):
    src = (QS / "Mail.qml").read_text(encoding="utf-8")
    m = re.search(r"\n    function storeWords\(.*?\n    }\n", src, re.S)
    if not P.ok(m, "the sentences are in Mail.qml's storeWords"):
        return
    want = set(re.findall(r'qsTr\("((?:[^"\\]|\\.)*)"\)', m.group(0))) | {"Your accounts can't be read", "Your accounts can't be read right now", "Your list of accounts is damaged", "Try again", "Add an account", "OK"}
    P.ok(len(want) >= 24, "all of them were found", len(want))
    for lang in ("es", "fr"):
        t = dict(ln.rstrip("\n").split("\t", 1) for ln in (QS / "i18n" / (lang + ".tsv")).read_text(encoding="utf-8").splitlines() if "\t" in ln)
        P.ok(not [s for s in want if not t.get(s)], "%s: every one is translated" % lang, [s for s in want if not t.get(s)])
        P.ok(not [s for s in want if s in t and sorted(re.findall(r"%\d", s)) != sorted(re.findall(r"%\d", t[s]))], "   with the same file names in it")
    states = set(re.findall(r'"(closed|damaged|backup|restored|aside|odd|unsaved|left|partly|stray|copy|emptied)"', (QS / "mail-io.py").read_text(encoding="utf-8")))
    P.ok({s for s in states if '"%s"' % s not in m.group(0)} <= {"aside"}, "every state the helper names has words (aside is the last one, without a test)", states)


PARTS = {"gone": part_gone, "unread": part_unread, "half": part_half, "words": part_words, "together": part_together, "secret": part_secret, "window": part_window, "languages": part_languages}


def main():
    if os.getuid() == 0:
        print("SKIP root reads everything")
        return 0
    want = sys.argv[1:] or list(PARTS)
    work = pathlib.Path(tempfile.mkdtemp(prefix="t155-tree-"))
    try:
        if "window" in want:
            A.TREE["qs"] = A.real("qs")
            if not A.TREE["qs"]:
                print("FAIL qs is not installed, so the real window could not be run")
                return 1
            A.TREE["dir"] = work / "quickshell"
            shutil.copytree(QS, A.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))

        def one(name):
            P = A.Part(name, PARTS[name].__name__)
            try:
                PARTS[name](P)
            except Exception:  # noqa: BLE001 - a part that breaks is a failure of that part, the others still count
                P.ok(False, "the part ran to its end", traceback.format_exc()[-900:])
            return P
        with concurrent.futures.ThreadPoolExecutor(3) as ex:
            parts = list(ex.map(one, want))
    finally:
        shutil.rmtree(work, ignore_errors=True)
    for P in parts:
        print("\n%s\n%s" % (P.name, "\n".join(r for r in P.rows if os.environ.get("T155_ALL") or not r.startswith("  ok") or len(P.rows) < 30)))
    bad, n = sum(P.bad for P in parts), sum(len(P.rows) for P in parts)
    print("\ntest_t0155_mail_accounts: %s  %d of %d checks" % ("PASS" if not bad else "FAIL", n - bad, n))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
