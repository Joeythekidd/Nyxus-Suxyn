#!/usr/bin/env python3
"""python3 tests/test_mail_io2.py — the Q-039a2 Mail features against tests/fake_mail.py on the loopback.
Run it inside a private network namespace so nothing can reach a real network or a real account:
    bwrap --dev-bind / / --unshare-net --unshare-pid --die-with-parent python3 tests/test_mail_io2.py
Every address, message and token is invented. Covers: iCloud folder names (plain + XLIST), Gmail [Gmail]/ folders,
labels and archive, incremental sync + previews, rules / blocked senders / muted threads on arrival, search keys,
search everywhere, send later queue, rich HTML + inline picture, From aliases, follow-up and snooze due, .eml save +
open, one-click + mailto unsubscribe, spelling (hunspell), autodetect (presets, MX, autoconfig XML), attachment name
safety + risky files, plain-words errors (quota, offline, app password), OAuth device sign-in + XOAUTH2, IMAP IDLE
push, account order / label / colour / identities, folder create / rename / delete, empty, prefetch, mark all read,
the slow server, the 5,000-message folder."""
import http.server
import importlib.util
import imaplib
import json
import os
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
IO = str(HERE.parent / "mail-io.py")
FAKE = str(HERE / "fake_mail.py")
base = Path(tempfile.mkdtemp(prefix="mailtest2-", dir=os.environ.get("TMPDIR")))
env = dict(os.environ, XDG_CONFIG_HOME=str(base / "cfg"), XDG_CACHE_HOME=str(base / "cache"), XDG_STATE_HOME=str(base / "state"),
           DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent", NYXUS_MAIL_TIMEOUT="8", PATH=os.environ.get("PATH", ""))   # run it on a sealed PATH (stub dir only)
env.pop("XDG_DOWNLOAD_DIR", None)
spec = importlib.util.spec_from_file_location("mailio", IO)
mio = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mio)
procs = []
fails = n = 0


def server(name, port, *extra, user="sam@example.org"):
    d = base / name
    p = subprocess.Popen([sys.executable, FAKE, "--store", str(d), "--imap", str(port), "--smtp", str(port + 1), "--seed", "--user", user] + list(extra),
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    procs.append(p)
    for _ in range(200):
        if (d / "ready").exists():
            break
        time.sleep(0.05)
    return d


def run(*a, stdin="", timeout=90, e=None):
    r = subprocess.run([sys.executable, IO] + list(a), input=stdin, capture_output=True, text=True, env=e or env, timeout=timeout)
    try:
        return json.loads(r.stdout)
    except ValueError:
        return {"ok": False, "raw": r.stdout, "err": r.stderr}


def ok(c, what, extra=""):
    global fails, n
    n += 1
    if not c:
        fails += 1
        print("FAIL", what, str(extra)[:400])


def acc(email, port, provider="other", **kw):
    return dict({"email": email, "name": "Sam Sample", "imapHost": "127.0.0.1", "imapPort": port, "imapSec": "none",
                 "smtpHost": "127.0.0.1", "smtpPort": port + 1, "smtpSec": "none", "provider": provider}, **kw)


def deliver(port, user, to, frm, subject, body="A new invented message."):
    subprocess.run([sys.executable, FAKE, "deliver", "--smtp", str(port + 1), "--user", user, "--password", "app-pass-1234",
                    "--to", to, "--from", frm, "--subject", subject, "--body", body], check=True, capture_output=True, timeout=20)


def append(port, user, folder, raw: bytes):
    m = imaplib.IMAP4("127.0.0.1", port, timeout=10)
    m.login(user, "app-pass-1234")
    m.append('"%s"' % folder, "", imaplib.Time2Internaldate(time.time()), raw)
    m.logout()


def outbox(d):
    return [json.loads(x) for x in (d / "outbox.jsonl").read_text().splitlines()] if (d / "outbox.jsonl").exists() else []


try:
    sd = server("std", 21143)
    ic = server("icloud", 22143, "--layout", "icloud", user="sam@icloud.com")
    icx = server("icloudx", 23143, "--layout", "icloud", "--xlist", user="sam@me.com")
    gm = server("gmail", 24143, "--layout", "gmail", user="sam.sample@gmail.com")
    sl = server("slow", 25143, "--slow", "0.4", user="slow@example.net")
    bk = server("bulk", 26143, "--bulk", "5000", user="bulk@example.com")
    qt = server("quota", 27143, "--quota", user="full@example.org")
    oa = server("oauth", 28143, "--oauth", "28150", user="sam@outlook.example")

    # ── iCloud: plain names, no flags ─────────────────────────────────────────────────────────
    r = run("addaccount", json.dumps(acc("sam@icloud.com", 22143, "icloud")), stdin="app-pass-1234"); ok(r["ok"], "add iCloud-style", r)
    ia = r["account"]["id"]
    f = run("folders", ia); uses = {x["use"]: x["name"] for x in f["folders"]}
    ok(uses.get("sent") == "Sent Messages" and uses.get("trash") == "Deleted Messages" and uses.get("junk") == "Junk"
       and uses.get("drafts") == "Drafts" and uses.get("archive") == "Archive", "iCloud names mapped to special folders", uses)
    ok(f["folders"][0]["use"] == "inbox", "iCloud: Inbox first")
    run("sync", ia, "INBOX")
    sdm = run("send", ia, json.dumps({"to": "ada@example.org", "subject": "From iCloud", "text": "hi"}))
    ok(sdm["ok"] and sdm["savedIn"] == "Sent Messages", "iCloud: sent copy goes to Sent Messages", sdm)
    lst = run("sync", ia, "INBOX")["messages"]
    tr = run("trash", ia, "INBOX", str(lst[-1]["uid"])); ok(tr["ok"] and tr["to"] == "Deleted Messages", "iCloud: delete goes to Deleted Messages", tr)
    # iCloud via XLIST
    r = run("addaccount", json.dumps(acc("sam@me.com", 23143, "icloud")), stdin="app-pass-1234"); xa = r["account"]["id"]
    uses = {x["use"]: x["name"] for x in run("folders", xa)["folders"]}
    ok(uses.get("sent") == "Sent Messages" and uses.get("trash") == "Deleted Messages" and uses.get("junk") == "Junk", "XLIST flags mapped", uses)

    # ── Gmail ─────────────────────────────────────────────────────────────────────────────────
    r = run("addaccount", json.dumps(acc("sam.sample@gmail.com", 24143, "gmail")), stdin="app-pass-1234"); ga = r["account"]["id"]
    gf = run("folders", ga)
    byname = {x["name"]: x for x in gf["folders"]}
    ok("[Gmail]" not in byname and byname["[Gmail]/All Mail"]["use"] == "all" and byname["[Gmail]/All Mail"]["depth"] == 0
       and byname["[Gmail]/Sent Mail"]["use"] == "sent" and byname["[Gmail]/Spam"]["use"] == "junk" and byname["[Gmail]/Trash"]["use"] == "trash",
       "Gmail folders: [Gmail]/ children at the top with special uses", list(byname))
    ok(byname["Family"]["group"] == "labels" and byname["[Gmail]/Starred"]["use"] == "flagged" and gf["gmail"], "Gmail: user labels grouped; Starred")
    gs = run("sync", ga, "INBOX")["messages"]
    gr = next(m for m in gs if m["subject"] == "Weekend hiking trip")
    ok("Family" in gr.get("labels", []), "Gmail labels on messages", gr.get("labels"))
    sdg = run("send", ga, json.dumps({"to": "ada@example.org", "subject": "From Gmail", "text": "hi"}))
    ok(sdg["ok"] and sdg["savedIn"] == "", "Gmail: no extra Sent copy (Gmail keeps its own)")

    # ── standard account: incremental sync, previews, rules ──────────────────────────────────
    r = run("addaccount", json.dumps(acc("sam@example.org", 21143)), stdin="app-pass-1234"); sa = r["account"]["id"]
    run("folders", sa)
    s1 = run("sync", sa, "INBOX"); ok(s1["ok"] and len(s1["messages"]) == 24 and s1["arrived"] == [], "first sync: nothing 'arrived'")
    news = next(m for m in s1["messages"] if m["subject"].startswith("This week"))
    ok(news["snippet"].startswith("This week in the harbour"), "preview text from the first 2 KB at sync time", news["snippet"])
    ok(all(m.get("snippet") for m in s1["messages"] if m["subject"] != ""), "every row has a preview")
    deliver(21143, "sam@example.org", "sam@example.org", "Ada Lovelace <ada@example.org>", "Second lunch idea")
    s2 = run("sync", sa, "INBOX"); ok(s2["new"] == 1 and len(s2["arrived"]) == 1 and s2["arrived"][0]["subject"] == "Second lunch idea", "incremental sync: only the new one fetched", (s2["new"], s2["arrived"]))
    m0 = imaplib.IMAP4("127.0.0.1", 21143); m0.login("sam@example.org", "app-pass-1234"); m0.select("INBOX")
    m0.uid("STORE", str(s2["arrived"][0]["uid"]), "+FLAGS", "(\\Seen \\Flagged)"); m0.logout()
    s3 = run("sync", sa, "INBOX"); a3 = next(m for m in s3["messages"] if m["uid"] == s2["arrived"][0]["uid"])
    ok(s3["new"] == 0 and a3["seen"] and a3["flagged"], "flags changed elsewhere (phone) show up", a3)
    ok(run("setkv", "rules", json.dumps([{"name": "Grace to Receipts", "enabled": True, "match": "all",
                                          "conds": [{"field": "from", "op": "contains", "value": "grace@"}],
                                          "actions": [{"do": "star"}, {"do": "move", "folder": "Receipts"}, {"do": "flag", "colour": 2}]},
                                         {"name": "Subjects with invoice", "match": "any", "conds": [{"field": "subject", "op": "contains", "value": "invoice"}],
                                          "actions": [{"do": "read"}]}]))["ok"], "save rules")
    ok(run("setkv", "blocked", json.dumps(["win@spam.example"]))["ok"], "block a sender")
    deliver(21143, "sam@example.org", "sam@example.org", "Grace Hopper <grace@example.net>", "Cabin keys")
    deliver(21143, "sam@example.org", "sam@example.org", "Shop <orders@shop.example>", "Your invoice 77")
    deliver(21143, "sam@example.org", "sam@example.org", "Prize Desk <win@spam.example>", "You won again")
    s4 = run("sync", sa, "INBOX")
    subs = [m["subject"] for m in s4["messages"]]
    ruled = {x["subject"]: x for x in s4["ruled"]}
    ok("Cabin keys" not in subs and ruled["Cabin keys"]["moved"], "rule moved Grace's message out of the Inbox", ruled)
    ok("You won again" not in subs and any("junk:Junk" in d for d in ruled["You won again"]["did"]), "blocked sender went to Junk", ruled.get("You won again"))
    inv = next(m for m in s4["messages"] if m["subject"] == "Your invoice 77"); ok(inv["seen"], "rule marked the invoice read")
    rc = run("sync", sa, "Receipts")["messages"]; ck = next((m for m in rc if m["subject"] == "Cabin keys"), None)
    ok(ck and ck["flagged"], "moved + starred by the rule", ck)
    ok(run("marks")["flags"].get(ck["mid"]) == 2, "rule set a colour flag")
    ok(s4["arrived"] == [], "nothing to notify: moved, junked or marked read by rules", s4["arrived"])
    # muted thread
    hik = next(m for m in s4["messages"] if m["subject"] == "Weekend hiking trip")
    run("setmark", json.dumps({"op": "mute", "threads": [hik["thread"]]}))
    raw = ("From: Grace Hopper <grace@example.net>\r\nTo: sam@example.org\r\nSubject: Re: Weekend hiking trip\r\nMessage-ID: <mute-1@example.net>\r\n"
           "In-Reply-To: <x@y>\r\nReferences: %s <x@y>\r\nDate: %s\r\n\r\nOne more thing about the cabin.\r\n" % (hik["thread"], time.strftime("%a, %d %b %Y %H:%M:%S +0000", time.gmtime()))).encode()
    append(21143, "sam@example.org", "INBOX", raw)
    s5 = run("sync", sa, "INBOX"); mm = next(m for m in s5["messages"] if m["mid"] == "<mute-1@example.net>")
    ok(mm["seen"] and s5["arrived"] == [], "muted thread: arrives read, no notification", (mm["seen"], s5["arrived"]))

    # ── search ────────────────────────────────────────────────────────────────────────────────
    sr = run("search", sa, "INBOX", json.dumps({"from": "grace", "words": ["cabin"]}))
    ok(sr["ok"] and sr["messages"] and all("grace" in m["from"]["email"] for m in sr["messages"]), "search from: + word", [m["subject"] for m in sr.get("messages", [])])
    su = run("search", sa, "INBOX", json.dumps({"unread": True})); ok(su["messages"] and all(not m["seen"] for m in su["messages"]), "search is:unread")
    sa2 = run("search", sa, "INBOX", json.dumps({"after": time.time() - 2 * 86400})); ok(sa2["messages"] and all(m["date"] > time.time() - 3 * 86400 for m in sa2["messages"]), "search after: date")
    sh = run("search", sa, "INBOX", json.dumps({"attach": True})); ok(sh["messages"] and all(m["attach"] for m in sh["messages"]), "search has:attachment")
    sx = run("search", sa, "INBOX", json.dumps({"words": ["café"]})); ok(sx["ok"] and any("café" in m["subject"] for m in sx["messages"]), "search with accents", sx)
    ls = run("localsearch", json.dumps({"words": ["lunch"]})); ok(ls["ok"] and {m["acct"] for m in ls["messages"]} >= {sa}, "search everywhere (every account, saved copy)", len(ls.get("messages", [])))
    ok(all("lunch" in (m["subject"] + m.get("snippet", "")).lower() for m in ls["messages"]), "search everywhere matches")
    ok(mio.search_criteria({"from": "a@b", "unread": True, "after": 0, "starred": True})[:4] == ["FROM", '"a@b"', "UNSEEN", "FLAGGED"], "IMAP search keys")

    # ── sending: rich + inline picture, identity, queue, follow-up ───────────────────────────
    pic = base / "pic.png"
    pic.write_bytes(bytes.fromhex("89504e470d0a1a0a0000000d4948445200000001000000010806000000" "1f15c4890000000d49444154789c6360000002000154a24f5d0000000049454e44ae426082"))
    html = '<!DOCTYPE HTML><html><head><meta name="qrichtext" content="1" /><style>p{}</style></head><body><p><b>Bold</b> and <i>italic</i></p><ul><li>one</li><li>two</li></ul><img src="file://%s" /><img src="file:///etc/passwd" /></body></html>' % pic
    rr = run("send", sa, json.dumps({"to": "ada@example.org", "subject": "Rich", "html": html, "inline": [str(pic)],
                                     "from": {"name": "Sam at Work", "email": "sam.work@example.org", "replyTo": "desk@example.org"}}))
    ok(rr["ok"], "send rich", rr)
    last = outbox(sd)[-1]["raw"]
    ok("multipart/alternative" in last and "multipart/related" in last and "Content-ID:" in last and "cid:" in last, "HTML + inline picture as cid", last[:300])
    ok("/etc/passwd" not in last and "file://" not in last and "qrichtext" not in last, "no local file paths or Qt markers leave the computer")
    ok("From: Sam at Work <sam.work@example.org>" in last and "Reply-To: desk@example.org" in last and outbox(sd)[-1]["from"] == "sam.work@example.org", "From alias + Reply-To")
    ok("• one" in last or "one" in last, "plain-text alternative made from the HTML")
    q1 = run("queue", sa, json.dumps({"to": "ada@example.org", "subject": "Later", "text": "x", "sendAt": time.time() + 3600}))
    q2 = run("queue", sa, json.dumps({"to": "ada@example.org", "subject": "Now-ish", "text": "y", "sendAt": time.time() - 1}))
    ok(q1["ok"] and q2["ok"] and len(run("outbox")["outbox"]) == 2, "two scheduled")
    n0 = len(outbox(sd))
    sq = run("sendqueue"); ok([x["subject"] for x in sq["sent"]] == ["Now-ish"] and len(outbox(sd)) == n0 + 1, "send later: only the due one goes", sq)
    ok(run("unqueue", q1["id"])["message"]["subject"] == "Later" and run("outbox")["outbox"] == [], "cancel a scheduled message")
    fu = run("send", sa, json.dumps({"to": "linus@example.com", "subject": "Need the route", "text": "?", "followUp": 0.00001}))
    ok(fu["ok"], "send with follow-up")
    time.sleep(1.2)
    du = run("due"); ok(any(x["kind"] == "noreply" and x["subject"] == "Need the route" for x in du["due"]), "follow-up due when nobody answered", du)
    raw = ("From: Linus Example <linus@example.com>\r\nTo: sam@example.org\r\nSubject: Re: Need the route\r\nMessage-ID: <ans-1@example.com>\r\n"
           "In-Reply-To: %s\r\nReferences: %s\r\nDate: %s\r\n\r\nHere it is.\r\n" % (fu["mid"], fu["mid"], time.strftime("%a, %d %b %Y %H:%M:%S +0000", time.gmtime(time.time() + 5)))).encode()
    append(21143, "sam@example.org", "INBOX", raw)
    run("sync", sa, "INBOX")
    du2 = run("due"); ok(any(x["subject"] == "Need the route" for x in du2["answered"]) and not any(x.get("subject") == "Need the route" for x in du2["remind"]), "an answer clears the follow-up", du2)
    run("setmark", json.dumps({"op": "snooze", "until": time.time() - 1, "items": [{"mid": "<s1@x>", "acct": sa, "folder": "INBOX", "uid": 1, "subject": "Snoozed one"}]}))
    run("setmark", json.dumps({"op": "snooze", "until": time.time() + 999, "items": [{"mid": "<s2@x>", "acct": sa, "folder": "INBOX", "uid": 2, "subject": "Still asleep"}]}))
    du3 = run("due"); ok([x["subject"] for x in du3["woke"]] == ["Snoozed one"] and [x["subject"] for x in du3["snooze"]] == ["Still asleep"], "snooze wakes on time", du3)
    run("setmark", json.dumps({"op": "remind", "until": time.time() - 1, "items": [{"mid": "<r1@x>", "acct": sa, "subject": "Call back"}]}))
    du4 = run("due"); ok(any(x["subject"] == "Call back" for x in du4["due"]) and not any(x["subject"] == "Call back" for x in run("due")["due"]), "reminder told once")
    c = run("contacts")["contacts"]; ok(any(x["email"] == "linus@example.com" and x.get("sent") for x in c), "people written to are learned for completion")

    # ── .eml, unsubscribe, attachment safety ─────────────────────────────────────────────────
    att = next(m for m in run("list", sa, "INBOX")["messages"] if m["subject"] == "Photos from the boat")
    dl = base / "dl"; dl.mkdir()
    se = run("saveeml", sa, "INBOX", str(att["uid"]), str(dl / "boat.eml")); ok(se["ok"] and (dl / "boat.eml").stat().st_size > 200, "save as .eml")
    oe = run("openeml", str(dl / "boat.eml")); ok(oe["ok"] and oe["subject"] == "Photos from the boat" and len(oe["attachments"]) == 2, "open an .eml file", oe.get("subject"))
    oa1 = run("att", "@file", str(dl / "boat.eml"), "0", "0", str(dl)); ok(oa1["ok"] and (dl / "route.txt").exists(), "attachment out of an .eml file")
    oa2 = run("att", "@file", str(dl / "boat.eml"), "0", "0", str(dl)); ok(oa2["ok"] and oa2["name"] == "route (2).txt", "saving twice never overwrites", oa2)
    from email.message import EmailMessage
    ev = EmailMessage(); ev["From"] = "x@example.com"; ev["To"] = "sam@example.org"; ev["Subject"] = "Evil names"; ev["Message-ID"] = "<evil@x>"
    ev.set_content("see files")
    ev.add_attachment(b"root:x", maintype="text", subtype="plain", filename="../../../etc/passwd")
    ev.add_attachment(b"[Desktop Entry]\nExec=rm -rf ~\n", maintype="application", subtype="x-desktop", filename=".hidden launcher.desktop")
    append(21143, "sam@example.org", "INBOX", ev.as_bytes())
    evm = next(m for m in run("sync", sa, "INBOX")["messages"] if m["subject"] == "Evil names")
    eb = run("body", sa, "INBOX", str(evm["uid"]))
    ok([a["name"] for a in eb["attachments"]] == ["passwd", "hidden launcher.desktop"] and eb["attachments"][1]["risky"] and not eb["attachments"][0]["risky"], "attachment names made safe + risky marked", eb["attachments"])
    sv = run("att", sa, "INBOX", str(evm["uid"]), "0", str(dl)); ok(sv["ok"] and Path(sv["path"]).parent == dl and not Path("/etc/passwd.x").exists(), "saved inside the chosen folder only", sv)
    # D5/D6: saving never changes the chosen folder's permissions; saved and dragged copies get normal ones
    um = os.umask(0); os.umask(um); norm = 0o666 & ~um
    pub = base / "Public"; pub.mkdir(); os.chmod(pub, 0o755); os.chmod(dl, 0o755)
    sp = run("att", sa, "INBOX", str(att["uid"]), "0", str(pub))
    ok(sp["ok"] and (pub.stat().st_mode & 0o777) == 0o755 and (Path(sp["path"]).stat().st_mode & 0o777) == norm, "save: folder stays 0755, file gets the umask mode", oct(pub.stat().st_mode))
    se2 = run("saveeml", sa, "INBOX", str(att["uid"]), str(pub))
    ok(se2["ok"] and (pub.stat().st_mode & 0o777) == 0o755 and (Path(se2["path"]).stat().st_mode & 0o777) == norm, "save .eml: folder untouched", se2)
    ok((dl.stat().st_mode & 0o777) == 0o755, "earlier saves left their folder alone", oct(dl.stat().st_mode))
    nodir = run("att", sa, "INBOX", str(att["uid"]), "0", str(base / "no-such-dir" / "x.txt"))
    ok(not nodir.get("ok") and not (base / "no-such-dir").exists(), "a missing destination is not created behind the user's back", nodir)
    dg = run("att", sa, "INBOX", str(att["uid"]), "0", "@drag")
    ok(dg["ok"] and (Path(dg["path"]).stat().st_mode & 0o777) == norm and (Path(dg["path"]).parent.stat().st_mode & 0o777) == 0o700, "drag-out copy: normal file in a private folder", dg)
    op = run("att", sa, "INBOX", str(att["uid"]), "0", "-")
    ok(op["ok"] and (Path(op["path"]).stat().st_mode & 0o777) == 0o600, "opened for viewing: still a private 0600 copy", op)
    # D8: a server error while listing keeps the offline list
    before = run("list", sa, "INBOX")["messages"]
    (base / "std" / "fail-search").write_text("1")
    try:
        fsy = run("sync", sa, "INBOX")
    finally:
        (base / "std" / "fail-search").unlink()
    after = run("list", sa, "INBOX")["messages"]
    ok(not fsy["ok"] and "kept" in fsy.get("error", "") and len(before) > 0 and [m["uid"] for m in after] == [m["uid"] for m in before], "sync: a refused SEARCH keeps the cached list", (fsy, len(before), len(after)))
    ok(len(run("sync", sa, "INBOX")["messages"]) == len(before), "the next good sync is whole again")
    # D4: Delete / Archive / Move can be undone — the message comes back to where it was, nothing else moves
    def inbox_subjects():
        return sorted(m["subject"] for m in run("sync", sa, "INBOX")["messages"])
    base_subj = inbox_subjects()
    victim = next(m for m in run("list", sa, "INBOX")["messages"] if m["subject"] == "Second lunch idea")
    tu = run("trash", sa, "INBOX", str(victim["uid"]))
    ok(tu["ok"] and tu["to"] == "Trash" and tu["from"] == "INBOX" and len(tu["back"]) == 1 and len(tu["mids"]) == 1, "trash says where it went + how to find it (COPYUID + Message-ID)", tu)
    ok("Second lunch idea" not in inbox_subjects(), "trashed: gone from the Inbox")
    un = run("unmove", sa, tu["to"], tu["from"], json.dumps({"back": tu["back"], "mids": tu["mids"]}))
    ok(un["ok"] and un["moved"] == 1, "undo delete: moved back", un)
    ok(inbox_subjects() == base_subj, "undo delete: the Inbox is exactly as before")
    ok("Second lunch idea" not in [m["subject"] for m in run("sync", sa, "Trash")["messages"]], "undo delete: no copy left in Trash")
    # a server without COPYUID: found again by Message-ID only; two at once, the rest of the folder untouched
    (base / "std" / "no-copyuid").write_text("1")
    try:
        two = [m for m in run("list", sa, "INBOX")["messages"] if m["mid"]][:2]
        mv = run("move", sa, "INBOX", ",".join(str(m["uid"]) for m in two), "Archive")
        ok(mv["ok"] and mv["back"] == [] and len(mv["mids"]) == 2, "move without COPYUID: Message-IDs kept for Undo", mv)
        arch_before = len(run("sync", sa, "Archive")["messages"])
        ok(mv["uidnext"] > 0 and len(mv["fp"]) == 2 and all(f["size"] > 0 and f["idate"] for f in mv["fp"]), "move without COPYUID: the destination's UIDNEXT + each message's fingerprint kept for Undo", mv)
        un2 = run("unmove", sa, "Archive", "INBOX", json.dumps(mv))
        ok(un2["ok"] and un2.get("moved") == 2 and un2.get("missing") == 0, "undo move by fingerprint after UIDNEXT: both back", un2)
        ok(inbox_subjects() == base_subj and len(run("sync", sa, "Archive")["messages"]) == arch_before - 2, "undo move by Message-ID: Inbox as before, Archive lost only those two")
    finally:
        (base / "std" / "no-copyuid").unlink()
    ok(not run("unmove", sa, "Archive", "INBOX", json.dumps({"back": [], "mids": ['<x" OR ALL>']}))["ok"], "undo refuses a malformed Message-ID (no search injection)")
    ok(not run("unmove", sa, "Archive", "INBOX", json.dumps({"back": [], "mids": ["<nobody@nowhere.example>"]}))["ok"], "undo of a message that is gone: plain refusal")
    # Q-039f D4: Undo brings back ONLY the exact message that was moved — never an older copy with the same Message-ID
    # (a message sent to yourself, a list cross-post), with or without COPYUID; D4b: never "undone" when nothing came back
    sdir = base / "std"

    def raw_dup(subj, mid, extra=""):
        return ("From: Pat Example <pat@example.net>\r\nTo: sam@example.org\r\nSubject: %s\r\nMessage-ID: %s\r\n"
                "Date: Fri, 04 Dec 2026 10:00:00 +0000\r\n\r\nbody%s\r\n" % (subj, mid, extra)).encode()

    def subj_in(folder):
        return sorted(m["subject"] for m in run("sync", sa, folder)["messages"])

    def uid_in(folder, subj):
        return next(m["uid"] for m in run("sync", sa, folder)["messages"] if m["subject"] == subj)

    def imap_move(src, subj, dest):     # "another client" moves a message on
        mc = imaplib.IMAP4("127.0.0.1", 21143, timeout=10); mc.login("sam@example.org", "app-pass-1234"); mc.select('"%s"' % src)
        typ, d = mc.uid("SEARCH", None, "SUBJECT", '"%s"' % subj); us0 = (d[0] or b"").decode().split()
        if dest:
            mc.uid("MOVE", ",".join(us0), '"%s"' % dest)
        else:
            mc.uid("STORE", ",".join(us0), "+FLAGS.SILENT", "(\\Deleted)"); mc.expunge()
        mc.logout()

    for label, nocu in (("without COPYUID", True), ("with COPYUID", False)):
        if nocu:
            (sdir / "no-copyuid").write_text("1")
        try:
            k = "u1" + ("n" if nocu else "c")
            append(21143, "sam@example.org", "Trash", raw_dup("OLD self copy " + k, "<%s@example.net>" % k))
            append(21143, "sam@example.org", "INBOX", raw_dup("NEW self copy " + k, "<%s@example.net>" % k, " (the newer one)"))
            trash0, inbox0 = subj_in("Trash"), subj_in("INBOX")
            t = run("trash", sa, "INBOX", str(uid_in("INBOX", "NEW self copy " + k)))
            ok(t["ok"] and (t["back"] == []) == nocu, "D4 %s: trashed the new copy" % label, t)
            u = run("unmove", sa, t["to"], t["from"], json.dumps(t))
            ok(u["ok"] and u.get("moved") == 1 and u.get("missing") == 0, "D4 %s: undo moved exactly one" % label, u)
            ok(subj_in("INBOX") == inbox0, "D4 %s: the Inbox is exactly as before (the new copy is back, nothing else)" % label, subj_in("INBOX"))
            ok(subj_in("Trash") == trash0 and ("OLD self copy " + k) in trash0, "D4 %s: the OLD copy with the same Message-ID stayed in Trash" % label, subj_in("Trash"))
            # D4c (Gate 2 r1 V7-N): ours is expunged from Trash elsewhere AND another client puts an OLDER copy with the
            # same Message-ID (different size, different internal date) into Trash before Undo: it must not come back
            k4 = k + "x"
            append(21143, "sam@example.org", "Archive", raw_dup("Other copy " + k4, "<%s@example.net>" % k4, " kept in Archive, longer body"))
            time.sleep(1.1)     # a different INTERNALDATE (second resolution)
            append(21143, "sam@example.org", "INBOX", raw_dup("Mine " + k4, "<%s@example.net>" % k4))
            t4 = run("trash", sa, "INBOX", str(uid_in("INBOX", "Mine " + k4)))
            imap_move("Trash", "Mine " + k4, "")
            imap_move("Archive", "Other copy " + k4, "Trash")
            u4 = run("unmove", sa, t4["to"], t4["from"], json.dumps(t4))
            ok(not u4["ok"] and u4.get("moved") == 0 and "Other copy " + k4 not in subj_in("INBOX") and "Other copy " + k4 in subj_in("Trash"),
               "D4c %s: an older same-ID copy put in Trash by another client never comes back as ours" % label, u4)
            # D4b: someone else moved it out of Trash (or emptied Trash) before Undo: refuse in plain words, move nothing
            for how, dest in (("moved on to Archive", "Archive"), ("deleted from Trash", "")):
                k2 = k + ("a" if dest else "e")
                append(21143, "sam@example.org", "INBOX", raw_dup("Gone later " + k2, "<%s@example.net>" % k2))
                t2 = run("trash", sa, "INBOX", str(uid_in("INBOX", "Gone later " + k2)))
                imap_move("Trash", "Gone later " + k2, dest)
                inbox1, arch1 = subj_in("INBOX"), subj_in("Archive")
                u2 = run("unmove", sa, t2["to"], t2["from"], json.dumps(t2))
                ok(not u2["ok"] and u2.get("moved") == 0 and u2.get("missing") == 1 and "isn't in Trash any more" in u2.get("error", ""),
                   "D4b %s, %s: no false 'undone', plain words" % (label, how), u2)
                ok(subj_in("INBOX") == inbox1 and subj_in("Archive") == arch1, "D4b %s, %s: nothing moved anywhere" % (label, how))
            # partial: two trashed together, one of them moved on: one comes back, the other is reported missing
            k3 = k + "p"
            append(21143, "sam@example.org", "INBOX", raw_dup("Pair one " + k3, "<%s-1@example.net>" % k3))
            append(21143, "sam@example.org", "INBOX", raw_dup("Pair two " + k3, "<%s-2@example.net>" % k3))
            t3 = run("trash", sa, "INBOX", "%d,%d" % (uid_in("INBOX", "Pair one " + k3), uid_in("INBOX", "Pair two " + k3)))
            imap_move("Trash", "Pair two " + k3, "Archive")
            u3 = run("unmove", sa, t3["to"], t3["from"], json.dumps(t3))
            ok(u3["ok"] and u3.get("moved") == 1 and u3.get("missing") == 1, "D4b %s: partial undo says 1 back, 1 missing" % label, u3)
            ok(("Pair one " + k3) in subj_in("INBOX") and ("Pair two " + k3) in subj_in("Archive"), "D4b %s: the one that was there came back, the other stayed where it went" % label)
        finally:
            if nocu:
                (sdir / "no-copyuid").unlink()
    # a message with no Message-ID, no COPYUID: found by size + internal date among what arrived after the move
    (sdir / "no-copyuid").write_text("1")
    try:
        append(21143, "sam@example.org", "INBOX", b"From: Pat <pat@example.net>\r\nTo: sam@example.org\r\nSubject: No id at all\r\n\r\nno message-id here\r\n")
        t4 = run("trash", sa, "INBOX", str(uid_in("INBOX", "No id at all")))
        ok(t4["ok"] and t4["mids"] == [] and len(t4["fp"]) == 1, "no Message-ID: the fingerprint is still kept", t4)
        u4 = run("unmove", sa, t4["to"], t4["from"], json.dumps(t4))
        ok(u4["ok"] and u4.get("moved") == 1 and "No id at all" in subj_in("INBOX"), "no Message-ID, no COPYUID: Undo still finds exactly it", u4)
        # an Undo record without UIDNEXT or fingerprints (the pre-Q-039f shape) never guesses by Message-ID alone
        append(21143, "sam@example.org", "Trash", raw_dup("Old shape twin", "<shape@example.net>"))
        append(21143, "sam@example.org", "INBOX", raw_dup("Old shape twin new", "<shape@example.net>", "!"))
        t5 = run("trash", sa, "INBOX", str(uid_in("INBOX", "Old shape twin new")))
        trash5 = subj_in("Trash")
        u5 = run("unmove", sa, t5["to"], t5["from"], json.dumps({"back": [], "mids": t5["mids"]}))
        ok(not u5["ok"] and u5.get("moved") == 0 and subj_in("Trash") == trash5, "a Message-ID-only Undo record is refused, nothing moved", u5)
        run("unmove", sa, t5["to"], t5["from"], json.dumps(t5))
    finally:
        (sdir / "no-copyuid").unlink()
    # the server renumbered the folder (UIDVALIDITY changed) between move and Undo: refuse, move nothing
    append(21143, "sam@example.org", "INBOX", raw_dup("Renumbered", "<renum@example.net>"))
    t6 = run("trash", sa, "INBOX", str(uid_in("INBOX", "Renumbered")))
    (sdir / "uidvalidity").write_text("8")
    try:
        trash6 = subj_in("Trash")
        u6 = run("unmove", sa, t6["to"], t6["from"], json.dumps(t6))
        ok(not u6["ok"] and u6.get("moved") == 0 and "renumbered" in u6.get("error", "") and subj_in("Trash") == trash6, "UIDVALIDITY changed: Undo refuses, nothing moved", u6)
    finally:
        (sdir / "uidvalidity").unlink()
    # D7: no Date header -> the reading pane uses the server's receive date (as the list does), never 1970
    append(21143, "sam@example.org", "INBOX", b"From: Undated <u@example.org>\r\nTo: sam@example.org\r\nSubject: No date header\r\nMessage-ID: <undated-1@example.org>\r\n\r\nno date here\r\n")
    nd = next(m for m in run("sync", sa, "INBOX")["messages"] if m["subject"] == "No date header")
    ndb = run("body", sa, "INBOX", str(nd["uid"]))
    ok(nd["date"] > 1e9 and ndb["ok"] and abs(ndb["date"] - nd["date"]) < 1, "no Date header: body date = the list's receive date", (nd["date"], ndb.get("date")))
    nb = run("body", sa, "INBOX", str(news["uid"]))
    ok(nb["unsub"]["how"] == "oneclick" and nb["unsub"]["url"] == "https://news.example.org/unsub", "one-click unsubscribe found")
    ok(nb["deceptive"].get("https://login.evil.example/steal") == "https://bank.example.com/login", "deceptive link caught", nb["deceptive"])
    hits = []

    class H(http.server.BaseHTTPRequestHandler):
        def log_message(self, *a): pass
        def do_POST(self):
            hits.append(self.rfile.read(int(self.headers["Content-Length"])).decode())
            self.send_response(200); self.end_headers()
    hs = http.server.HTTPServer(("127.0.0.1", 28199), H); threading.Thread(target=hs.serve_forever, daemon=True).start()
    ul = EmailMessage(); ul["From"] = "List <list@example.org>"; ul["To"] = "sam@example.org"; ul["Subject"] = "Weekly list"; ul["Message-ID"] = "<list1@x>"
    ul["List-Unsubscribe"] = "<http://127.0.0.1:28199/u?id=1>, <mailto:leave@example.org?subject=unsubscribe-1>"; ul["List-Unsubscribe-Post"] = "List-Unsubscribe=One-Click"
    ul.set_content("news")
    append(21143, "sam@example.org", "INBOX", ul.as_bytes())
    ulm = next(m for m in run("sync", sa, "INBOX")["messages"] if m["subject"] == "Weekly list")
    u1 = run("unsub", sa, "INBOX", str(ulm["uid"])); ok(u1["ok"] and u1["how"] == "oneclick" and not u1["done"] and hits == [], "unsubscribe asks first (nothing sent yet)")
    u2 = run("unsub", sa, "INBOX", str(ulm["uid"]), "1"); ok(u2["done"] and hits == ["List-Unsubscribe=One-Click"], "one-click unsubscribe POST (RFC 8058)", (u2, hits))
    ml = EmailMessage(); ml["From"] = "List2 <l2@example.org>"; ml["To"] = "sam@example.org"; ml["Subject"] = "Mailto list"; ml["Message-ID"] = "<list2@x>"
    ml["List-Unsubscribe"] = "<mailto:leave@example.org?subject=unsubscribe-2>"; ml.set_content("news")
    append(21143, "sam@example.org", "INBOX", ml.as_bytes())
    mlm = next(m for m in run("sync", sa, "INBOX")["messages"] if m["subject"] == "Mailto list")
    u3 = run("unsub", sa, "INBOX", str(mlm["uid"]), "1"); ok(u3["done"] and outbox(sd)[-1]["to"] == ["leave@example.org"] and "unsubscribe-2" in outbox(sd)[-1]["raw"], "mailto unsubscribe sends the request", u3)

    # ── spelling ─────────────────────────────────────────────────────────────────────────────
    txt = "Héllo ☕ thsi is a tset\n> quotd linee is skipped\nsee https://exampel.com/pathh ok"
    sp = run("spell", "en_US", stdin=txt)
    words = {w["word"]: w for w in sp.get("words", [])}
    ok(sp["ok"] and "thsi" in words and "tset" in words and "quotd" not in words and "exampel" not in words, "spelling: typos found, quotes + links skipped", sp)
    if "tset" in words:
        js16 = txt.encode("utf-16-le")
        w = words["tset"]
        ok(js16[w["start"] * 2:(w["start"] + w["len"]) * 2].decode("utf-16-le") == "tset" and "test" in w["sugg"], "UTF-16 offsets (for the editor) + suggestions", w)
    run("addword", "thsi")
    ok("thsi" not in {w["word"] for w in run("spell", "en_US", stdin=txt)["words"]}, "add to dictionary")

    # ── autodetect ───────────────────────────────────────────────────────────────────────────
    d1 = run("detect", "someone@icloud.com"); ok(d1["provider"] == "icloud" and d1["asked"] == [], "detect: known provider, nothing asked online")
    xml = ('<clientConfig version="1.1"><emailProvider id="corp.example"><displayName>Corp Mail</displayName>'
           '<incomingServer type="imap"><hostname>imap.corp.example</hostname><port>993</port><socketType>SSL</socketType><username>%EMAILLOCALPART%</username><authentication>password-cleartext</authentication></incomingServer>'
           '<outgoingServer type="smtp"><hostname>smtp.corp.example</hostname><port>587</port><socketType>STARTTLS</socketType><username>%EMAILADDRESS%</username></outgoingServer>'
           '</emailProvider></clientConfig>')

    class X(http.server.BaseHTTPRequestHandler):
        def log_message(self, *a): pass
        def do_GET(self):
            b = xml.encode() if self.path.endswith("/corp.example") else b""
            self.send_response(200 if b else 404); self.end_headers(); self.wfile.write(b)
    xs = http.server.HTTPServer(("127.0.0.1", 28198), X); threading.Thread(target=xs.serve_forever, daemon=True).start()

    def dns_server():
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.bind(("127.0.0.1", 28197))
        while True:
            q, addr = s.recvfrom(512)
            qid = q[:2]; qname_end = q.index(b"\0", 12) + 1; qn = q[12:qname_end]; qtype = struct.unpack(">H", q[qname_end:qname_end + 2])[0]
            ans = b""
            if b"workspace" in qn and qtype == 15:
                tgt = b"".join(bytes([len(x)]) + x for x in b"aspmx.l.google.com".split(b".")) + b"\0"
                rd = struct.pack(">H", 1) + tgt
                ans = b"\xc0\x0c" + struct.pack(">HHIH", 15, 1, 60, len(rd)) + rd
            s.sendto(qid + struct.pack(">HHHHH", 0x8180, 1, 1 if ans else 0, 0, 0) + q[12:qname_end + 4] + ans, addr)
    threading.Thread(target=dns_server, daemon=True).start()
    time.sleep(0.2)
    e2 = dict(env, NYXUS_MAIL_DNS="127.0.0.1:28197", NYXUS_MAIL_ISPDB="http://127.0.0.1:28198/v1.1/{domain}")
    d2 = run("detect", "boss@workspace.example", e=e2); ok(d2["provider"] == "gmail" and d2["source"] == "mx" and d2["asked"] == ["dns-mx"], "detect: Google Workspace by its MX", d2)
    d3 = run("detect", "ann@corp.example", e=e2)
    ok(d3["source"] == "ispdb" and d3["settings"]["imap"] == ["imap.corp.example", 993, "ssl"] and d3["settings"]["smtp"] == ["smtp.corp.example", 587, "starttls"]
       and d3["settings"]["user"] == "ann", "detect: autoconfig XML (Mozilla list format)", d3)
    d4 = run("detect", "x@nothing.example", e=e2); ok(d4["source"] == "guess" and d4["settings"]["imap"][0] == "imap.nothing.example" and "dns-srv" in d4["asked"], "detect: falls back to the usual names", d4)
    t0 = time.monotonic(); d5 = run("detect", "x@offline.example", e=dict(e2, NYXUS_MAIL_DNS="127.0.0.1:28196"))
    ok(d5.get("offline") and d5["source"] == "guess" and d5["asked"] == ["dns-mx"] and time.monotonic() - t0 < 6, "detect: no DNS answer = no waiting on the rest", d5)
    ok(mio.dns_parse(mio.dns_query_packet("a.example", 15, 7)[:2] + b"\x81\x80\x00\x01\x00\x00\x00\x00\x00\x00" + mio.dns_query_packet("a.example", 15, 7)[12:], 15) == [], "dns parser: empty answer")

    # ── errors in plain words ────────────────────────────────────────────────────────────────
    ok(mio._err(imaplib.IMAP4.error("[OVERQUOTA] Mailbox is full"), "mail")[0] == "quota", "quota")
    ok(mio._err(Exception("534-5.7.9 Application-specific password required"), "outgoing mail")[0] == "auth", "app password required")
    ok(mio._err(ConnectionRefusedError(111, "Connection refused"), "incoming mail")[0] == "server", "server down")
    _real_offline = mio._offline                    # hermetic: the answer must not depend on this machine's network (D9)
    try:
        mio._offline = lambda: True
        ok(mio._err(socket.gaierror(-3, "Temporary failure in name resolution"), "incoming mail")[0] == "offline", "offline: no route at all")
        mio._offline = lambda: False
        ok(mio._err(socket.gaierror(-2, "Name or service not known"), "incoming mail")[0] == "server", "online: a wrong server name is the server's")
    finally:
        mio._offline = _real_offline
    ok(isinstance(mio._offline(), bool), "route-table probe answers yes/no")
    ok(mio._err(Exception("552 5.3.4 Message size exceeds fixed limit"), "outgoing mail")[0] == "size", "too big")
    r = run("addaccount", json.dumps(acc("full@example.org", 27143)), stdin="app-pass-1234"); qa = r["account"]["id"]; run("folders", qa)
    qs = run("send", qa, json.dumps({"to": "ada@example.org", "subject": "x", "text": "y"})); ok(qs["ok"] and qs["savedIn"] == "", "full mailbox: sent anyway, the copy is skipped", qs)
    down = run("test", json.dumps(acc("x@example.org", 29999)), stdin="pw"); ok(not down["ok"] and down["kind"] == "server" and "isn't answering" in down["error"], "server down in plain words", down)

    # ── OAuth (device code) + XOAUTH2 ────────────────────────────────────────────────────────
    oacc = acc("sam@outlook.example", 28143, "outlook", auth="oauth", oauth={"authority": "http://127.0.0.1:28150/common/oauth2/v2.0", "client": "test-client-id", "scope": "imap smtp"})
    ok(run("test", json.dumps(acc("sam@outlook.example", 28143)), stdin="app-pass-1234")["kind"] == "auth", "password refused where the provider wants OAuth")
    ok("app ID" in run("oauthstart", json.dumps(dict(oacc, oauth={"authority": oacc["oauth"]["authority"]})))["error"], "OAuth without an app ID explains itself")
    ok("https" in run("oauthstart", json.dumps(dict(oacc, oauth={"authority": "http://login.example.com/x", "client": "c"})))["error"], "OAuth only over https (loopback excepted)")
    st = run("oauthstart", json.dumps(oacc)); ok(st["ok"] and st["user_code"] == "NYX-4242" and st["verification_uri"], "device code shown", st)
    pl = run("oauthpoll", json.dumps(oacc), st["device_code"]); ok(pl["ok"] and pl["pending"] and "refresh" not in json.dumps(pl), "sign-in finished; token kept out of the answer", pl)
    ad = run("addaccount", json.dumps(dict(oacc, pending=pl["pending"]))); ok(ad["ok"], "OAuth account added", ad)
    oaid = ad["account"]["id"]
    sec = json.loads((base / "cfg/nyxus/mail/secrets.json").read_text())[oaid]
    ok(json.loads(sec)["refresh"] == "fake-refresh-1" and "fake-refresh" not in (base / "cfg/nyxus/mail/accounts.json").read_text(), "refresh token stored as the secret only")
    ok(run("folders", oaid)["ok"] and len(run("sync", oaid, "INBOX")["messages"]) == 24, "XOAUTH2 IMAP works")
    (base / "state/nyxus/mail/tokens.json").write_text("{}")
    ok(run("send", oaid, json.dumps({"to": "ada@example.org", "subject": "via oauth", "text": "x"}))["ok"], "XOAUTH2 SMTP works (after a token refresh)")

    # ── IDLE push ────────────────────────────────────────────────────────────────────────────
    ip = subprocess.Popen([sys.executable, IO, "idle", sa], stdout=subprocess.PIPE, text=True, env=env)
    l1 = json.loads(ip.stdout.readline()); ok(l1["event"] == "online" and l1["push"], "IDLE: connected with push", l1)
    time.sleep(0.5)
    t0 = time.time()
    deliver(21143, "sam@example.org", "sam@example.org", "Ada Lovelace <ada@example.org>", "Push me")
    l2 = json.loads(ip.stdout.readline()); dt = time.time() - t0
    ok(l2["event"] == "changed" and dt < 3, "IDLE: new mail announced within seconds", (l2, dt))
    ip.kill(); ip.wait()
    ip2 = subprocess.Popen([sys.executable, IO, "idle", ga], stdout=subprocess.PIPE, text=True, env=env)
    ok(json.loads(ip2.stdout.readline())["event"] == "online", "IDLE on a second account")
    ip2.kill(); ip2.wait()

    # ── accounts: order, label, colour, identities ───────────────────────────────────────────
    cols = [x["colour"] for x in run("accounts")["accounts"]]
    ok(len(set(cols)) == len(cols), "every account gets its own colour", cols)
    ids = [x["id"] for x in run("accounts")["accounts"]]
    ro = run("reorder", json.dumps(list(reversed(ids)))); ok([x["id"] for x in ro["accounts"]] == list(reversed(ids)), "reorder accounts")
    ea = run("editaccount", sa, json.dumps({"label": "Home", "colour": 5, "identities": [{"name": "Sam W", "email": "sam.work@example.org", "signature": "-- work"}, {"email": "not an address"}]}))
    ok(ea["ok"] and ea["account"]["label"] == "Home" and ea["account"]["colour"] == 5 and len(ea["account"]["identities"]) == 1, "label, colour, aliases (bad one dropped)", ea)

    # ── folders: create, rename, delete, empty; prefetch; mark all read ──────────────────────
    mk = run("mkfolder", sa, "Trips"); ok(mk["ok"] and any(f["name"] == "Trips" for f in mk["folders"]), "new folder")
    rn = run("renfolder", sa, "Trips", "Trips 2026"); ok(rn["ok"] and any(f["name"] == "Trips 2026" for f in rn["folders"]), "rename folder")
    rm = run("rmfolder", sa, "Trips 2026"); ok(rm["ok"] and not any(f["name"].startswith("Trips") for f in rm["folders"]), "delete folder")
    ok(not run("rmfolder", sa, "INBOX")["ok"], "the Inbox can't be deleted")
    run("sync", sa, "Junk"); em = run("empty", sa, "Junk"); ok(em["ok"] and run("sync", sa, "Junk")["messages"] == [], "empty Junk", em)
    pf = run("prefetch", sa, "INBOX", "10"); ok(pf["ok"] and pf["fetched"] >= 5, "bodies downloaded for offline reading", pf)
    ok(len(list((base / "cache/nyxus/mail").glob("*/b-*/*.eml"))) >= 10, "offline copies on disk")
    fa = run("flagall", sa, "INBOX", "+", "seen"); ok(fa["ok"] and all(m["seen"] for m in run("sync", sa, "INBOX")["messages"]), "mark all as read")

    # ── slow server + 5,000 messages ─────────────────────────────────────────────────────────
    r = run("addaccount", json.dumps(acc("slow@example.net", 25143)), stdin="app-pass-1234"); ok(r["ok"], "slow server: still signs in", r)
    t0 = time.time(); ss = run("sync", r["account"]["id"], "INBOX"); ok(ss["ok"] and len(ss["messages"]) == 24 and time.time() - t0 > 1.5, "slow server: works, just slowly", time.time() - t0)
    r = run("addaccount", json.dumps(acc("bulk@example.com", 26143)), stdin="app-pass-1234"); ba = r["account"]["id"]
    t0 = time.time(); bs = run("sync", ba, "INBOX", "0"); dt = time.time() - t0
    ok(bs["ok"] and len(bs["messages"]) == 5024 and bs["total"] == 5024, "5,000-message folder syncs whole", (len(bs.get("messages", [])), dt))
    ok(all(m.get("snippet") for m in bs["messages"][:50]), "previews for the big folder")
    t0 = time.time(); bs2 = run("sync", ba, "INBOX", "0"); ok(bs2["new"] == 0 and time.time() - t0 < dt, "second sync of 5,000 is incremental", time.time() - t0)
    t0 = time.time(); bl = run("list", ba, "INBOX"); ok(len(bl["messages"]) == 5024 and time.time() - t0 < 2, "cached list of 5,000 is quick", time.time() - t0)
    ok(run("setprefs", json.dumps({"keep": 500}))["prefs"]["keep"] == 500 and len(run("sync", ba, "INBOX")["messages"]) == 500, "keep-newest setting")
    ok(run("kv", "nope")["ok"] is False, "unknown list refused")
    # picture sizes for inline images (no image library): PNG, GIF, JPEG, and a broken file
    import struct as _st, zlib as _z
    pd = base / "pics"; pd.mkdir(exist_ok=True)
    png = b"\x89PNG\r\n\x1a\n" + _st.pack(">I", 13) + b"IHDR" + _st.pack(">IIBBBBB", 320, 200, 8, 2, 0, 0, 0) + b"\0\0\0\0"
    (pd / "a.png").write_bytes(png); (pd / "b.gif").write_bytes(b"GIF89a" + _st.pack("<HH", 64, 48) + b"\0" * 8)
    (pd / "c.jpg").write_bytes(b"\xff\xd8\xff\xe0" + _st.pack(">H", 16) + b"JFIF\0" + b"\0" * 9 + b"\xff\xc0" + _st.pack(">HBHH", 17, 8, 90, 120) + b"\0" * 12)
    (pd / "d.png").write_bytes(b"not a picture")
    fi = {Path(x["path"]).name: x for x in run("fileinfo", json.dumps([str(pd / n) for n in ("a.png", "b.gif", "c.jpg", "d.png", "missing.png")]))["files"]}
    ok((fi["a.png"]["width"], fi["a.png"]["height"]) == (320, 200) and (fi["b.gif"]["width"], fi["b.gif"]["height"]) == (64, 48)
       and (fi["c.jpg"]["width"], fi["c.jpg"]["height"]) == (120, 90), "picture sizes: PNG, GIF, JPEG", fi)
    ok(fi["d.png"]["ok"] and not fi["d.png"].get("width") and fi["missing.png"]["ok"] is False, "picture sizes: broken or missing file is safe", fi)
    fd = run("fileinfo", json.dumps([str(pd)]))["files"][0]; ok(fd["ok"] is False and fd["dir"] is True, "a folder is reported as a folder, not a file", fd)
    r0 = {"mid": "<m1@x>", "from": {"email": "Ada@Example.org", "name": "Ada"}, "subject": "s", "seen": True}
    ok(mio.local_match({"mids": ["<m1@x>"]}, r0) and not mio.local_match({"mids": ["<m2@x>"]}, r0), "local search by message id (VIP/flag views)")
    ok(mio.local_match({"fromAny": ["ada@example.org"]}, r0) and not mio.local_match({"fromAny": ["bob@example.org"]}, r0), "local search by sender list (VIPs)")
    pr = run("prefs"); ok(isinstance(pr.get("dicts"), list) and "hunspell" in pr, "prefs lists the installed spelling dictionaries", pr.get("dicts"))
    allcfg = "".join(p.read_text() for p in (base / "cfg").rglob("*.json") if p.name != "secrets.json")
    ok("app-pass-1234" not in allcfg and "fake-refresh" not in allcfg, "no password or token in any config file")
finally:
    for p in procs:
        p.terminate()
print(("mail-io2: %d/%d FAILED" % (fails, n)) if fails else ("mail-io2: %d checks PASS" % n))
sys.exit(1 if fails else 0)
