#!/usr/bin/env python3
"""python3 tests/test_mail_io.py — mail-io.py against tests/fake_mail.py on the loopback.
Run it inside a private network namespace so nothing touches a real network:
    bwrap --dev-bind / / --unshare-net --unshare-pid --die-with-parent python3 tests/test_mail_io.py
Every address and message is invented. Covers: setup test (good + bad password), add account (secret kept
out of accounts.json, 0600), folders + special uses + unread counts, sync, cached list, body (HTML cleaned:
script/style/form/javascript links/remote pixel removed; remote=1 keeps the picture), attachments, flags,
move, trash, search, send (+ copy in Sent, threading headers, attachment), drafts, check, contacts, remove."""
import json, os, subprocess, sys, tempfile, time
from pathlib import Path
HERE = Path(__file__).resolve().parent
IO = str(HERE.parent / "mail-io.py")
base = Path(tempfile.mkdtemp(prefix="mailtest-", dir=os.environ.get("TMPDIR")))
env = dict(os.environ, XDG_CONFIG_HOME=str(base / "cfg"), XDG_CACHE_HOME=str(base / "cache"), XDG_STATE_HOME=str(base / "state"),
           DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent", NYXUS_MAIL_TIMEOUT="8")
srv = subprocess.Popen([sys.executable, str(HERE / "fake_mail.py"), "--store", str(base / "srv"), "--imap", "11143", "--smtp", "11025", "--seed"])
for _ in range(100):
    if (base / "srv" / "ready").exists(): break
    time.sleep(0.05)
fails = n = 0
def run(*a, stdin=""):
    r = subprocess.run([sys.executable, IO] + list(a), input=stdin, capture_output=True, text=True, env=env, timeout=60)
    try: return json.loads(r.stdout)
    except ValueError: return {"ok": False, "raw": r.stdout, "err": r.stderr}
def ok(c, what, extra=""):
    global fails, n
    n += 1
    if not c: fails += 1; print("FAIL", what, extra)
ACC = {"email": "sam@example.org", "name": "Sam Sample", "imapHost": "127.0.0.1", "imapPort": 11143, "imapSec": "none",
       "smtpHost": "127.0.0.1", "smtpPort": 11025, "smtpSec": "none", "provider": "other"}
try:
    ok({"gmail", "icloud", "outlook", "yahoo", "aol", "fastmail", "proton", "other"} <= {p["id"] for p in run("presets")["presets"]}, "presets")
    r = run("test", json.dumps(ACC), stdin="wrong"); ok(not r["ok"] and r["step"] == "password" and "app password" in r["error"], "bad password plain words", r)
    r = run("test", json.dumps(dict(ACC, imapHost="mail.example.org", imapSec="none")), stdin="x"); ok(not r["ok"] and "only allowed" in r["error"], "no plain text to a remote host", r)
    r = run("test", json.dumps(dict(ACC, email="not-an-address")), stdin="x"); ok(not r["ok"] and r["step"] == "email", "bad email")
    r = run("addaccount", json.dumps(ACC), stdin="app-pass-1234"); ok(r["ok"], "add account", r)
    aid = r["account"]["id"]
    ok("password" not in json.dumps(run("accounts")), "no password in accounts list")
    ok("app-pass-1234" not in (base / "cfg/nyxus/mail/accounts.json").read_text(), "no password in accounts.json")
    sec = base / "cfg/nyxus/mail/secrets.json"
    ok(r["secretIn"] == "file" and sec.exists() and (sec.stat().st_mode & 0o777) == 0o600, "secret fallback file is 0600", r.get("secretIn"))
    ok(run("addaccount", json.dumps(ACC), stdin="app-pass-1234")["ok"] is False, "same address twice refused")
    f = run("folders", aid); ok(f["ok"], "folders", f)
    uses = {x["use"]: x for x in f["folders"]}
    ok(f["folders"][0]["use"] == "inbox" and uses["sent"]["name"] == "Sent" and uses["trash"]["name"] == "Trash" and uses["junk"]["name"] == "Junk", "special uses + order")
    ok(any(x["path"] == "Work/Projects" and x["depth"] == 1 for x in f["folders"]), "nested folder depth")
    ok(uses["inbox"]["unread"] >= 4 and uses["inbox"]["total"] == 24, "inbox counts", uses["inbox"])
    s = run("sync", aid, "INBOX"); ok(s["ok"] and len(s["messages"]) == 24, "sync inbox", len(s.get("messages", [])))
    msgs = s["messages"]; ok(msgs[0]["subject"] == "Lunch on Friday?" and not msgs[0]["seen"], "newest first, unread")
    ok(any(m["subject"].startswith("Ünïcödé") for m in msgs), "unicode subject")
    ok(len({m["thread"] for m in msgs if "hiking" in m["subject"]}) == 1, "thread grouping by references")
    ok(run("list", aid, "INBOX")["messages"][0]["uid"] == msgs[0]["uid"], "cached list")
    news = next(m for m in msgs if m["subject"].startswith("This week")); att = next(m for m in msgs if m["subject"] == "Photos from the boat")
    ok(att["attach"] and att["flagged"], "attachment + flagged flags")
    b = run("body", aid, "INBOX", str(news["uid"])); ok(b["ok"], "body", b)
    h = b["html"]
    ok("<script" not in h and "alert(1)" not in h and "<style" not in h and "<form" not in h and "<input" not in h, "html cleaned of script/style/form")
    ok("javascript:" not in h and "track.example.org" not in h and b["blocked"] == 1, "remote pixel + javascript link removed", (b["blocked"],))
    ok('href="https://news.example.org/w48"' in h and "<b>lantern festival</b>" in h and "<td>" in h, "safe parts kept")
    ok("color:#333" not in h and 'bgcolor' not in h, "colours stripped in the reader view")
    ok('style="color:#333"' in b["original"] and "<script" not in b["original"] and "track.example.org" not in b["original"], "original colours kept (safely) for the paper view")
    ok(b["unsubscribe"].startswith("<https://news.example.org/unsub>"), "list-unsubscribe")
    b2 = run("body", aid, "INBOX", str(news["uid"]), "1"); ok('src="https://track.example.org/pixel.gif"' in b2["html"], "remote=1 shows pictures")
    ok(run("list", aid, "INBOX")["messages"] and any(m.get("snippet", "").startswith("This week in the harbour") for m in run("list", aid, "INBOX")["messages"]), "snippet cached after reading")
    ba = run("body", aid, "INBOX", str(att["uid"])); names = [a["name"] for a in ba["attachments"]]
    ok(names == ["route.txt", "notes.pdf"], "attachments listed", names)
    dest = base / "dl"; dest.mkdir()
    sv = run("att", aid, "INBOX", str(att["uid"]), "0", str(dest)); ok(sv["ok"] and (dest / "route.txt").read_text() == "Harbour -> Lighthouse -> Cove\n", "save attachment", sv)
    tmpo = run("att", aid, "INBOX", str(att["uid"]), "1", "-"); ok(tmpo["ok"] and Path(tmpo["path"]).exists() and (Path(tmpo["path"]).stat().st_mode & 0o777) == 0o600, "open attachment = private temp copy")
    u0 = str(msgs[0]["uid"])
    ok(run("flag", aid, "INBOX", u0, "+", "seen")["ok"], "mark read")
    ok(run("sync", aid, "INBOX")["messages"][0]["seen"], "read flag on server")
    run("flag", aid, "INBOX", u0, "-", "seen"); ok(not run("sync", aid, "INBOX")["messages"][0]["seen"], "mark unread")
    run("flag", aid, "INBOX", u0, "+", "flagged"); ok(run("list", aid, "INBOX")["messages"][0]["flagged"], "star")
    mv = run("move", aid, "INBOX", u0, "Archive"); ok(mv["ok"] and mv["moved"] == 1, "move to Archive")
    ok(len(run("sync", aid, "INBOX")["messages"]) == 23 and any(m["subject"] == "Lunch on Friday?" for m in run("sync", aid, "Archive")["messages"]), "moved on the server")
    last = str(run("list", aid, "INBOX")["messages"][-1]["uid"])
    tr = run("trash", aid, "INBOX", last); ok(tr["ok"] and tr.get("to") == "Trash", "delete -> Trash")
    tsync = run("sync", aid, "Trash")["messages"]; ok(len(tsync) == 1, "in Trash")
    tr2 = run("trash", aid, "Trash", str(tsync[0]["uid"]), "--forever"); ok(tr2["ok"] and tr2.get("forever"), "delete in Trash = for good")
    ok(len(run("sync", aid, "Trash")["messages"]) == 0, "Trash empty")
    sr = run("search", aid, "INBOX", "cabin"); ok(sr["ok"] and len(sr["messages"]) >= 1 and all("hiking" in m["subject"].lower() for m in sr["messages"]), "server search", [m["subject"] for m in sr.get("messages", [])])
    note = base / "note.txt"; note.write_text("attached sample\n")
    d = {"to": "Ada Lovelace <ada@example.org>", "cc": "", "bcc": "sam@example.org", "subject": "Re: Lunch on Friday?", "text": "Yes, noon works.\n\n> Are you free",
         "inReplyTo": msgs[0]["mid"], "references": "", "attachments": [str(note)], "replyTo": msgs[0]["uid"], "replyFolder": "Archive"}
    sd = run("send", aid, json.dumps(d)); ok(sd["ok"] and sd["savedIn"] == "Sent", "send + copy in Sent", sd)
    ob = [json.loads(l) for l in (base / "srv/outbox.jsonl").read_text().splitlines()]
    last_out = ob[-1]
    ok(set(last_out["to"]) == {"ada@example.org", "sam@example.org"}, "rcpts include bcc", last_out["to"])
    ok("Bcc" not in last_out["raw"] and "In-Reply-To: " + msgs[0]["mid"] in last_out["raw"] and "note.txt" in last_out["raw"], "no Bcc header, threading + attachment")
    ok(any(m["subject"] == "Re: Lunch on Friday?" for m in run("sync", aid, "Sent")["messages"]), "copy in Sent")
    ok(run("send", aid, json.dumps({"to": "", "subject": "x", "text": "y"}))["ok"] is False, "no recipient refused")
    ok(run("send", aid, json.dumps({"to": "nope", "subject": "x", "text": "y"}))["error"].startswith("“nope”"), "bad address refused")
    ok(run("send", aid, json.dumps({"to": "a@example.org", "attachments": ["/no/such/file"]}))["ok"] is False, "missing attachment refused")
    dr = run("savedraft", json.dumps({"account": aid, "to": "x@example.org", "subject": "Draft", "text": "half"})); ok(dr["ok"], "save draft")
    ok(run("drafts")["drafts"][0]["subject"] == "Draft", "list drafts")
    run("dropdraft", dr["id"]); ok(run("drafts")["drafts"] == [], "drop draft")
    ch = run("check"); ok(ch["ok"] and ch["unread"] >= 1, "check unread", ch)
    ch2 = run("check"); ok(ch2["new"] == [], "check: nothing new the second time")
    c = run("contacts")["contacts"]; ok(any(x["email"] == "grace@example.net" for x in c) and not any("noreply" in x["email"] for x in c), "contacts")
    rm = run("removeaccount", aid); ok(rm["ok"] and run("accounts")["accounts"] == [] and aid not in sec.read_text(), "remove account + secret")
finally:
    srv.terminate()
print(("mail-io: %d/%d FAILED" % (fails, n)) if fails else ("mail-io: %d checks PASS" % n)); sys.exit(1 if fails else 0)
