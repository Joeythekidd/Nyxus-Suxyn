#!/usr/bin/env python3
"""T-0236, PRP-0409: Mail never loses rules, blocked senders, VIPs, templates, saved searches, contacts or preferences because
their file could not be read, and never treats such a file as "there are none".

The attacks every writer gets (closed, damaged, full disk, killed, twenty at once ...) are the "mail ..." rows of
test_t0151_writers.py. Here is what only Mail has:

  each      for each of the seven: missing, damaged with and without a backup, closed, a read error, another kind of JSON.
  merge     two windows that change the same list from the same start lose neither change; removing and ordering still work.
  order     the person's order and edits are saved as they are, whoever else wrote and whatever happened to the file; mail goes by it.
  arrive    new mail while the rules, blocked senders or preferences can not be used: shown, not sorted, and sorted later.
  send      a message that was sent is never called unsent because the contacts can not be saved.
  window    the real Mail window: it says which file, a refused change is taken back, and the list comes back by itself.
  template  the real Templates sheet: a refused save leaves it open with what was typed.

Throwaway homes, made-up mail, the repo's stand-in server. Run: python3 -B tests/test_t0236_mail_lists.py [part ...]
(exit 0 = PASS)     T236_TREE=<checkout> tests another tree
"""
import contextlib, json, os, pathlib, shutil, socket, subprocess, sys, tempfile, time, traceback

HERE = pathlib.Path(__file__).resolve().parent
if os.environ.get("T236_TREE"):
    os.environ["T155_TREE"] = os.environ["T236_TREE"]
sys.path.insert(0, str(HERE))
import test_audit_pack_data_safety as A  # noqa: E402  (the rooms and the QML runner)
import test_t0155_mail_accounts as T  # noqa: E402  (a home with accounts, and mail-io.py in it)

RULE = lambda n: {"name": n, "enabled": True, "match": "all", "conds": [{"field": "from", "op": "contains", "value": n + "@"}], "actions": [{"do": "move", "folder": "Receipts"}], "stop": True}
KV = {"rules": ([RULE("one"), RULE("two")], RULE("new")), "blocked": (["a@x.org", "b@x.org"], "new@x.org"), "vip": (["a@x.org", "b@x.org"], "new@x.org"),
      "templates": ([{"name": "T1", "subject": "", "text": "x"}, {"name": "T2", "subject": "", "text": "y"}], {"name": "new", "subject": "", "text": "z"}),
      "searches": ([{"name": "S1", "query": "is:unread"}, {"name": "S2", "query": "is:starred"}], {"name": "new", "query": "has:file"})}
GOOD = dict({k: v[0] for k, v in KV.items()}, contacts={"a@x.org": {"email": "a@x.org", "name": "A", "n": 3, "at": 1}, "b@x.org": {"email": "b@x.org", "name": "B", "n": 1, "at": 1}},
            prefs={"blockAction": "trash", "keep": 500})
J = json.dumps


def change(H, n, before=None, extra=""):
    """One new entry, as Mail does it. before: the list the window had (what `kv` said, or nothing)."""
    if n == "contacts":
        return H.io("presets", extra=extra + '\nm._learn([("New", "new@x.org")])')
    if n == "prefs":
        return H.io("setprefs", '{"density": "roomy"}', extra=extra)
    before = GOOD[n] if before is None else before
    return H.io("setkv", n, J(before + [KV[n][1]]), J(before), extra=extra)


def load(f):
    """what is in it, None when it is not there or damaged (an older Mail)"""
    try:
        return json.loads(f.read_text())
    except (OSError, ValueError):
        return None


def has(H, n, old=True):
    """Is the change in the file, and (old) everything that was in it before?"""
    d = load(H.d / (n + ".json")) or {}
    if n == "contacts":
        return "new@x.org" in d and (not old or all(d.get(k) == v for k, v in GOOD[n].items()))
    if n == "prefs":
        return d.get("density") == "roomy" and (not old or all(d.get(k) == v for k, v in GOOD[n].items()))
    return KV[n][1] in d and (not old or all(x in d for x in GOOD[n]))


def said(r, n, state):
    f = "~/.config/nyxus/mail/%s.json" % n
    return any(s and s["what"] == n and s["state"] == state and s["file"] == f for s in [r.get("store")] + r.get("notes", []))


def look(H, n, extra=""):
    return H.io(*(("contacts",) if n == "contacts" else ("prefs",) if n == "prefs" else ("kv", n)), extra=extra)


OTHER = lambda n: b'["another", "kind"]' if isinstance(GOOD[n], dict) else b'{"another": "kind"}'


def part_each(P):
    for n in GOOD:
        try:
            each(P, n)
        except Exception:  # noqa: BLE001 - the other files still count
            P.ok(False, "%s, all of it" % n, traceback.format_exc()[-300:])


def each(P, n):
    cut, name = J(GOOD[n])[:-2], n + ".json"
    with T.home() as H:
        r = look(H, n)
        P.ok(r.get("ok") and not r.get("notes") and not (H.d / name).exists() and H.io("accounts", "lists")["stores"] == [], "%s, no file: nothing is wrong, and looking makes none" % n, r)
        r = change(H, n, [])
        P.ok(r.get("ok") and not r.get("notes") and has(H, n, False) and (H.d / name).stat().st_mode & 0o777 == 0o600, "   the first change is saved", r)
    with T.home() as H:
        H.put(name, GOOD[n])
        r = change(H, n)
        P.ok(r.get("ok") and not r.get("notes") and has(H, n) and load(H.d / (name + ".bak")) == GOOD[n], "   a change is saved, and the one before is the backup", r)
    with T.home() as H:
        H.put(name + ".bak", GOOD[n])
        H.put(name, cut)
        was = T.everything(H)
        r = look(H, n)
        P.ok(r.get("ok") and said(r, n, "backup") and T.everything(H) == was and [s["what"] for s in H.io("accounts", "lists")["stores"]] == [n], "%s, damaged with a backup: the backup is shown, that is said, nothing is touched" % n, r)
        r = change(H, n, [])
        P.ok(r.get("ok") and said(r, n, "restored") and has(H, n) and [p.read_text() for p in H.d.glob(name + ".corrupt-*")] == [cut], "   a change goes into the backup, the damaged file is kept, and that is said", (r, os.listdir(H.d)))
    with T.home() as H:
        H.put(name, cut)
        r = look(H, n)
        P.ok(said(r, n, "damaged") and (r.get("ok") is False if n in KV else True), "%s, damaged without a backup: not 'there are none'" % n, r)
        r = change(H, n)
        P.ok(r.get("ok") and said(r, n, "aside") and has(H, n, n in KV) and [p.read_text() for p in H.d.glob(name + ".corrupt-*")] == [cut], "   a change starts a new one with what the window still had, the damaged file is kept", (r, os.listdir(H.d)))
    eio = "import errno, pathlib\nreal = pathlib.Path.read_bytes\ndef rb(self):\n    if self.name == %r: raise OSError(errno.EIO, 'Input/output error')\n    return real(self)\npathlib.Path.read_bytes = rb\n" % name
    for how, state, mode, text, extra in (("closed", "closed", 0, GOOD[n], ""), ("a read error", "closed", 0o600, GOOD[n], eio), ("another kind of JSON", "shape", 0o600, OTHER(n).decode(), "")):
        for bak in (False, True):
            with T.home() as H:
                if bak:
                    H.put(name + ".bak", GOOD[n])
                H.put(name, text, mode)
                was, seen = T.everything(H), (H.d / name).stat().st_ino
                r = look(H, n, extra)
                P.ok(said(r, n, state) and (r.get("ok") is False if n in KV else True) and r.get("prefs", {}) == {}, "%s, %s%s: it is named, never 'there are none'" % (n, how, ", with a backup" if bak else ""), r)
                r = change(H, n, [], extra)
                P.ok(said(r, n, state) and (r.get("ok") is False or n == "contacts") and T.everything(H) == was and (H.d / name).stat().st_ino == seen, "   the change is refused and nothing is touched", (r, os.listdir(H.d)))
                if state == "closed":
                    (H.d / name).chmod(0o600)
                    r = change(H, n, [])
                    P.ok(r.get("ok") and not r.get("notes") and has(H, n), "   it can be read again: the change goes in beside the old entries", r)
    with T.home() as H:
        H.put(name, GOOD[n])
        was = T.everything(H)
        r = change(H, n, extra='import errno\ndef no(fd): raise OSError(errno.ENOSPC, "No space left on device")\nm._safe.os.fsync = no\n')
        P.ok(said(r, n, "unsaved") and (r.get("ok") is False or n == "contacts") and T.everything(H) == was, "%s, a full disk: said, and the old one is whole" % n, r)


def part_merge(P):
    a, b, x, y = "a@x.org", "b@x.org", "x@x.org", "y@x.org"
    rows = (("two that add", [a, b], [a, b, x], [a, b, y], {a, b, x, y}), ("one adds, one removes", [a, b], [a, b, x], [b], {b, x}), ("two that remove", [a, b, x], [b, x], [a, x], {x}),
            ("a window that saw nothing", [a, b], [a, b, x], None, {a, b, x, y}))
    for name, start, one, two, want in rows:
        with T.home() as H:
            H.put("blocked.json", start)
            H.io("setkv", "blocked", J(one), J(start))
            r = H.io("setkv", "blocked", J([y] if two is None else two), J([] if two is None else start))
            now = json.loads((H.d / "blocked.json").read_text())
            P.ok(r.get("ok") and set(now) == want and len(now) == len(want) and r["value"] == now, "%s: both are in" % name, (r, now))
    with T.home() as H:
        H.put("rules.json", [RULE("one"), RULE("two")])
        r = H.io("setkv", "rules", J([RULE("two"), RULE("one")]), J([RULE("one"), RULE("two")]))
        P.ok([x["name"] for x in json.loads((H.d / "rules.json").read_text())] == ["two", "one"], "another order is saved as it is", r)
        r = H.io("setkv", "rules", "[]", J([RULE("two"), RULE("one")]))
        P.ok(r.get("ok") and json.loads((H.d / "rules.json").read_text()) == [], "the last ones can be taken out", r)
    for n in ("vip", "contacts"):
        with T.home() as H:
            H.put(n + ".json", GOOD[n])
            ps = [H.start("setkv", "vip", J(GOOD[n] + ["n%d@x.org" % i]), J(GOOD[n])) if n == "vip" else H.start("presets", extra='m._learn([("", "n%d@x.org")])' % i) for i in range(12)]
            rs = [H.end(p) for p in ps]
            now = json.loads((H.d / (n + ".json")).read_text())
            P.ok(all(r.get("ok") for r in rs) and len(now) == 14, "%s: twelve at once, every one is in" % n, sorted(now))
    with T.home() as H:
        ps = [H.start("setprefs", J({k: v})) for k, v in (("density", "roomy"), ("keep", 500), ("blockAction", "trash"), ("previewLines", 0), ("pane", "off"))]
        [H.end(p) for p in ps]
        d = json.loads((H.d / "prefs.json").read_text())
        P.ok([d[k] for k in ("density", "keep", "blockAction", "previewLines", "pane")] == ["roomy", 500, "trash", 0, "off"], "prefs: five at once, every one is in", d)


def part_order(P):
    K, O, B, X, N = (dict(RULE(n), actions=[{"do": "move", "folder": n}]) for n in ("keep", "other", "bin", "theirs", "new"))
    K2, B2, off = dict(K, actions=[{"do": "star"}]), dict(B, name="bin 2"), dict(K, enabled=False)
    show = lambda l: [x["name"] + ("" if x["enabled"] else " off") + ("*" if x["actions"][0]["do"] == "star" else "") for x in l or []]
    # what the person did -> the new list, what is saved when somebody else added X after "other", and when somebody took "other" out
    acts = {"another order": ([K, O, B], [B, K, O], [B, K, O, X], [B, K]), "the first one edited": ([K, O, B], [K2, O, B], [K2, O, X, B], [K2, B]),
            "the first one switched off": ([K, O, B], [off, O, B], [off, O, X, B], [off, B]), "the last one renamed": ([K, O, B], [K, O, B2], [K, O, X, B2], [K, B2]),
            "one removed": ([K, O, B], [K, B], [K, X, B], [K, B]), "one added": ([K, O, B], [K, O, B, N], [K, O, X, B, N], [K, B, N]),
            "one added in front": ([K, O, B], [N, K, O, B], [N, K, O, X, B], [N, K, B]), "duplicates, another order": ([K, O, K, B], [B, K, O, K], [B, K, O, X, K], [B, K, K]),
            "a duplicate added": ([K, O, B], [K, O, B, K], [K, O, X, B, K], [K, B, K]), "a duplicate removed": ([K, O, K, B], [K, O, B], [K, O, X, B], [K, B])}
    for act, (was, new, added, taken) in acts.items():
        plus, less = [y for x in was for y in ([x, X] if x == O else [x])], [x for x in was if x != O]
        for how, disk, bak, want in (("a healthy file", was, None, new), ("a damaged file and its backup", None, was, new),
                                     ("somebody else added one", plus, None, added), ("somebody else took one out", less, None, taken),
                                     ("damaged, and the backup has one more", None, plus, added), ("damaged, and the backup has one less", None, less, new)):
            with T.home(accounts="a") as H:
                H.put("rules.json", J(was)[:-3] if disk is None else disk)
                if bak is not None:
                    H.put("rules.json.bak", bak)
                r = H.io("setkv", "rules", J(new), J(was))
                now = load(H.d / "rules.json")
                P.ok(r.get("ok") and now == want and r["value"] == now, "%s, %s: %s" % (act, how, ", ".join(show(want))), (r.get("error"), show(now)))
    rows = (("one that somebody put in front stays in front, also when the next was edited", [K, O], [K2, O], [X, K, O], [X, K2, O]), ("one that somebody put last stays last", [K, B], [K, B2], [K, B, X], [K, B2, X]),
            ("two that somebody added stay in their order", [K, B], [B, K], [K, X, O, B], [B, K, X, O]), ("somebody else's edit and the person's other one are both in", [K, O, B], [K, O, B2], [off, O, B], [off, O, B2]))
    for name, was, new, disk, want in rows:
        with T.home(accounts="a") as H:
            H.put("rules.json", disk)
            H.io("setkv", "rules", J(new), J(was))
            P.ok(load(H.d / "rules.json") == want, name, show(load(H.d / "rules.json")))
    with T.home(accounts="a") as H:                                          # the last change before the damage was to switch it off
        H.put("rules.json", "[{")
        H.put("rules.json.bak", [K, O, B])
        H.io("setkv", "rules", J([off, O, B2]), J([off, O, B]))
        P.ok(load(H.d / "rules.json") == [off, O, B2], "a rule that was switched off does not come back from an older backup", show(load(H.d / "rules.json")))
    # and the mail: both rules match, the first one counts
    with server(P) as H:
        if not H:
            return
        to = lambda f: dict(RULE("grace"), name="to " + f, actions=[{"do": "move", "folder": f}])
        R, W, off = to("Receipts"), to("Work"), dict(to("Receipts"), enabled=False)
        for i, (name, disk, bak, new) in enumerate((("another order over a damaged file", "[{", [R, W], [W, R]), ("switched off over a damaged file", "[{", [R, W], [off, W]),
                                                    ("another order while somebody else added one", [R, W, X], None, [W, R]), ("switched off while somebody else added one", [R, W, X], None, [off, W]))):
            for f in H.d.glob("rules.json*"):
                f.unlink()
            H.put("rules.json", disk)
            if bak:
                H.put("rules.json.bak", bak)
            r = H.io("setkv", "rules", J(new), J([R, W]))
            subject = "Order %d" % i
            H.deliver("Grace <grace@example.net>", subject)
            H.io("sync", H.aid, "INBOX")
            P.ok(r.get("ok") and subject in H.subjects("Work") and subject not in H.subjects("Receipts"), "%s: the mail goes where the first rule says now" % name, r)


@contextlib.contextmanager
def server(P):
    """a home with one account at the stand-in server, and a way to have a message arrive there"""
    with A.room("t236") as w:
        H = T.Home(w)
        store, port, smtp = w / "srv", A.free_port(), A.free_port()
        fake = str(HERE.parent / "quickshell/tests/fake_mail.py")
        srv = subprocess.Popen([sys.executable, "-B", fake, "--store", str(store), "--imap", str(port), "--smtp", str(smtp), "--user", "work@example.org", "--password", "app-pass-1234", "--seed"],
                               env=A.env(w), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            for _ in range(400):
                with contextlib.suppress(OSError):
                    socket.create_connection(("127.0.0.1", port), 0.2).close()
                    socket.create_connection(("127.0.0.1", smtp), 0.2).close()
                    break
                time.sleep(0.05)
            r = H.io("addaccount", J({"email": "work@example.org", "name": "Sam", "label": "Work", "imapHost": "127.0.0.1", "imapPort": port, "imapSec": "none",
                                      "smtpHost": "127.0.0.1", "smtpPort": smtp, "smtpSec": "none", "provider": "other"}), stdin="app-pass-1234", extra="'real-test'")
            if P.ok(r.get("ok"), "the stand-in server answers and the account is added", r):
                H.aid = r["account"]["id"]
                H.io("folders", H.aid)
                H.io("sync", H.aid, "INBOX")

                def deliver(who, subject):
                    subprocess.run([sys.executable, "-B", fake, "deliver", "--smtp", str(smtp), "--user", "work@example.org", "--password", "app-pass-1234", "--to", "work@example.org",
                                    "--from", who, "--subject", subject], env=A.env(w), check=True, capture_output=True, timeout=30)
                H.deliver = deliver
                H.subjects = lambda f: {m["subject"] for m in H.io("sync", H.aid, f).get("messages", [])}
                yield H
            else:
                yield None
        finally:
            srv.terminate()
            srv.wait(10)


def part_arrive(P):
    with server(P) as H:
        if not H:
            return
        H.put("rules.json", [RULE("grace")])
        H.put("blocked.json", ["win@spam.example"])
        H.put("prefs.json", {"blockAction": "trash", "keep": 500})
        n = 0
        for name, state, spoil in [(f, s, k) for f in ("rules", "blocked", "prefs") for s, k in (("closed", lambda f: f.chmod(0)), ("shape", lambda f: f.write_text('5')), ("damaged", lambda f: f.write_text("[{")))]:
            f = H.d / (name + ".json")
            keep = f.read_bytes()
            n += 1
            f.with_name(f.name + ".bak").unlink(missing_ok=True)
            spoil(f)
            a, b = "From Grace %d" % n, "You won %d" % n
            H.deliver("Grace <grace@example.net>", a)
            H.deliver("Prize <win@spam.example>", b)
            r = H.io("check")
            tag = "%s.json %s" % (name, state)
            P.ok(r.get("ok") and not r["errors"] and {a, b} <= {x["subject"] for x in r["new"]} and said(r, name, state), "%s, the background check: the new mail is there, and it is said" % tag, r)
            r = H.io("sync", H.aid, "INBOX")
            P.ok({a, b} <= {m["subject"] for m in r["messages"]} and r["ruled"] == [] and r["arrived"] == [], "   nothing is sorted as if there were none, and nothing is new twice", (r.get("ruled"), r.get("arrived")))
            r = H.io("runrules", H.aid, "INBOX")
            P.ok(r.get("ok") is False and r["store"]["what"] == name, "   'Run on the Inbox now' says why it does not", r)
            f.chmod(0o600)
            f.write_bytes(keep)
            r = H.io("sync", H.aid, "INBOX")
            P.ok(not {a, b} & {m["subject"] for m in r["messages"]} and {x["subject"] for x in r["ruled"]} == {a, b} and not r.get("notes"), "   it can be used again: what waited is sorted", (r.get("ruled"), r.get("notes")))
            P.ok(a in H.subjects("Receipts") and b in H.subjects("Trash"), "   to where the person wanted it")
            r = H.io("sync", H.aid, "INBOX")
            P.ok(r["ruled"] == [], "   once", r["ruled"])
        # how many messages to keep is not known: the ones that are here stay
        meta = next((H.h / ".cache/nyxus/mail").glob("*/h-*.json"))
        have = len(H.io("sync", H.aid, "INBOX")["messages"])
        (H.d / "prefs.json").chmod(0)
        r = H.io("sync", H.aid, "INBOX", extra='m.DEFAULT_PREFS["keep"] = 3')
        P.ok(meta.exists() and have > 3 and len(r["messages"]) == have, "prefs.json closed: no message leaves this computer", (have, len(r.get("messages", []))))


def part_send(P):
    with server(P) as H:
        if not H:
            return
        for state, spoil in (("closed", lambda f: f.chmod(0)), ("shape", lambda f: f.write_text("[1]"))):
            f = H.put("contacts.json", GOOD["contacts"])
            spoil(f)
            was = T.everything(H)["contacts.json"]
            r = H.io("send", H.aid, J({"to": "New <new@example.net>", "subject": "Hello", "text": "x"}))
            P.ok(r.get("ok") and r.get("to") == ["new@example.net"] and said(r, "contacts", state) and T.everything(H)["contacts.json"] == was, "contacts.json %s: the message is sent and said to be, the file is named and left alone" % state, r)
            f.chmod(0o600)
        H.put("contacts.json", dict(GOOD["contacts"], **{"odd@x.org": 5}))
        r = H.io("send", H.aid, J({"to": "odd@x.org, new@example.net", "subject": "Hello", "text": "x"}))
        d = json.loads((H.d / "contacts.json").read_text())
        P.ok(r.get("ok") and d["odd@x.org"]["n"] == 1 and "new@example.net" in d and d["a@x.org"]["n"] == 3, "an entry nobody can use stops nothing", (r, d))


        for n in ("abc", [1], {"a": 1}, float("inf"), "7", None, True):
            H.put("contacts.json", {"odd@x.org": {"email": "odd@x.org", "name": "O", "n": n, "at": "then"}, "a@x.org": GOOD["contacts"]["a@x.org"]})
            r = H.io("send", H.aid, J({"to": "odd@x.org", "subject": "Hello", "text": "x"}))
            d = load(H.d / "contacts.json") or {}
            P.ok(r.get("ok") and r.get("to") == ["odd@x.org"] and isinstance(d["odd@x.org"]["n"], int) and d["a@x.org"]["n"] == 3 and H.io("contacts").get("ok"), "a contact written to %r times: sent, and said to be" % (n,), r)
        H.put("contacts.json", dict({"p%d@x.org" % i: {"email": "p%d@x.org" % i, "name": "", "n": 1, "at": "then"} for i in range(3000)}))
        r = H.io("send", H.aid, J({"to": "late@x.org", "subject": "Hello", "text": "x"}))
        d = load(H.d / "contacts.json")
        P.ok(r.get("ok") and len(d) == 3000 and "late@x.org" in d, "too many of them with no time in it: the same", r)
        r = H.io("send", H.aid, J({"to": "late@x.org", "subject": "Hello", "text": "x"}), extra='def no(*a): raise RuntimeError("anything")\nm._learn_in = no')
        P.ok(r.get("ok") and r.get("to") == ["late@x.org"], "whatever goes wrong with the contacts: the message was sent, and that is said", r)


def part_template(P):
    F = "~/.config/nyxus/mail/templates.json"
    T1 = {"name": "T1", "subject": "", "text": "old"}
    body = T.WINDOW.replace("compose: m.composeOn,", "compose: m.composeOn, notice: m.notice, tpls: root.sheet().tpls,") + """
    property var sheetItem: null
    function sheet() { if (!root.sheetItem) (function walk(o, d) { if (!o || root.sheetItem || d > 70) return; if (typeof o.setTpl === "function") { root.sheetItem = o; return; }
        var k = o.data || o.children || []; for (var i = 0; i < k.length; i++) walk(k[i], d + 1);
        if (o.contentItem && o.contentItem !== o) walk(o.contentItem, d + 1); })(m, 0); return root.sheetItem; }
"""
    with T.home(accounts="a") as H:
        A.link(H.w, "chmod")
        H.put("templates.json", [T1])
        steps = [(1200, "up", "m.openSheet('templates');"), (400, "sheet", "shut.command = ['sh', '-c', 'chmod 000 \"$HOME\"/.config/nyxus/mail/templates.json']; shut.running = true; root.sheet().setTpl('text', 'typed for an hour');"),
                 (600, "typed", "root.press('Save');"), (800, "refused", "fix.running = true;"), (400, "fixed", "root.press('Save');"), (800, "saved", ""), (400, "last", "Qt.quit();")]
        plan = ",\n        ".join([T.WAIT] * 4 + [x for ms, what, do in steps for x in (T.WAIT, T.SHOT % (what, do, ms // 100))])
        r, log = A.qml(H.w, "template", body + "    property var plan: [\n        %s\n    ]\n" % plan)
        if not A.got_all(P, r, [s[1] for s in steps[:-1]], log, "the real Templates sheet"):
            return
        typed = [dict(T1, text="typed for an hour")]
        P.ok(r["refused"]["sheet"] == "templates" and r["refused"]["tpls"] == typed and "Mail can't read " + F in r["refused"]["notice"], "a refused save: the sheet stays open with the text, and it says why", r["refused"])
        P.ok(r["saved"]["sheet"] == "" and r["saved"]["notice"] == "Templates saved" and load(H.d / "templates.json") == typed, "saved the next time: then it closes and says so", (r["saved"], load(H.d / "templates.json")))


def part_window(P):
    F = "~/.config/nyxus/mail/%s.json"
    with T.home(accounts="ab") as H:
        A.link(H.w, "chmod")
        H.put("blocked.json", ["a@x.org", "b@x.org"], 0)
        H.put("rules.json", [RULE("one"), RULE("two")], 0)
        H.put("prefs.json", {"density": "roomy"}, 0)
        H.put("vip.json", ["v@x.org"])
        body = T.WINDOW.replace("compose: m.composeOn,", "compose: m.composeOn, notice: m.notice, blocked: m.blocked, rules: m.rules.map(function (r) { return r.name; }), vip: m.vip, density: m.prefs.density,")
        steps = [(1200, "up", "m.addPerson('blocked', 'new@x.org');"), (600, "refused", "m.setPref('density', 'compact');"), (600, "pref", "m.openSheet('rules');"),
                 (400, "sheet", "fix.running = true;"), (300, "open", "m.checkStores();"), (1500, "again", "m.closeSheet(); m.addPerson('blocked', 'new@x.org'); m.addPerson('vip', 'w@x.org'); m.dropPerson('vip', 'v@x.org');"),
                 (1000, "saved", ""), (400, "last", "Qt.quit();")]
        plan = ",\n        ".join([T.WAIT] * 4 + [x for ms, what, do in steps for x in (T.WAIT, T.SHOT % (what, do, ms // 100))])
        r, log = A.qml(H.w, "lists", body + "    property var plan: [\n        %s\n    ]\n" % plan)
        if not A.got_all(P, r, [s[1] for s in steps[:-1]], log, "closed lists, the real Mail window"):
            return
        saw = lambda s, t: any(t in x for x in r[s]["texts"])
        P.ok(all(saw("up", "Mail can't read " + F % n) for n in ("blocked", "rules", "prefs")) and saw("up", "stays in the Inbox unsorted") and r["up"]["n"] == 2, "each closed file is named, with what it means for new mail", r["up"])
        P.ok("Mail can't read " + F % "blocked" in r["refused"]["notice"] and r["refused"]["blocked"] == [], "a blocked sender that can not be saved: said, and not shown as blocked", r["refused"])
        P.ok("Mail can't read " + F % "prefs" in r["pref"]["notice"] and r["pref"]["density"] == "comfortable", "a preference: the same", r["pref"])
        P.ok(r["sheet"]["sheet"] == "rules" and not saw("sheet", "No rules yet."), "the Rules sheet does not say that there are none", r["sheet"])
        P.ok(r["again"]["stores"] == [] and r["again"]["blocked"] == ["a@x.org", "b@x.org"] and r["again"]["rules"] == ["one", "two"] and r["again"]["density"] == "roomy" and not saw("again", "Mail can't read"), "they can be read again: all is back, by itself", r["again"])
        d = json.loads((H.d / "blocked.json").read_text()), json.loads((H.d / "vip.json").read_text())
        P.ok(d == (["a@x.org", "b@x.org", "new@x.org"], ["w@x.org"]) and r["saved"]["blocked"] == d[0] and r["saved"]["vip"] == d[1], "and a change is saved beside the old entries", (d, r["saved"]))


PARTS = {"each": part_each, "merge": part_merge, "order": part_order, "arrive": part_arrive, "send": part_send, "window": part_window, "template": part_template}


def main():
    if os.getuid() == 0:
        print("SKIP root reads everything")
        return 0
    want = sys.argv[1:] or list(PARTS)
    work = pathlib.Path(tempfile.mkdtemp(prefix="t236-tree-"))
    parts = []
    try:
        if {"window", "template"} & set(want):
            A.TREE["qs"] = A.real("qs")
            if not A.TREE["qs"]:
                print("FAIL qs is not installed, so the real window could not be run")
                return 1
            A.TREE["dir"] = work / "quickshell"
            shutil.copytree(T.QS, A.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
        for name in want:
            P = A.Part(name, PARTS[name].__name__)
            parts.append(P)
            try:
                PARTS[name](P)
            except Exception:  # noqa: BLE001 - a part that breaks is a failure of that part, the others still count
                P.ok(False, "the part ran to its end", traceback.format_exc()[-900:])
    finally:
        shutil.rmtree(work, ignore_errors=True)
    for P in parts:
        print("\n%s\n%s" % (P.name, "\n".join(r for r in P.rows if os.environ.get("T236_ALL") or not r.startswith("  ok") or len(P.rows) < 30)))
    bad, n = sum(P.bad for P in parts), sum(len(P.rows) for P in parts)
    print("\ntest_t0236_mail_lists: %s  %d of %d checks" % ("PASS" if not bad else "FAIL", n - bad, n))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
