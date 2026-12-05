#!/usr/bin/env python3
"""fake_mail.py — a small IMAP4rev1 + SMTP server on the loopback for testing Mail (Q-039a, Q-039a2). Test use only.

    python3 tests/fake_mail.py --store DIR [--imap 1143] [--smtp 1025] [--seed] [--user U --password P]
                               [--layout default|icloud|gmail] [--xlist] [--slow SECONDS] [--bulk N]
                               [--quota] [--oauth PORT]
    python3 tests/fake_mail.py deliver --smtp PORT --user U --password P --to ADDR --from ADDR --subject S [--body B]

IMAP: CAPABILITY LOGIN AUTHENTICATE XOAUTH2 LIST XLIST STATUS SELECT EXAMINE IDLE UID SEARCH/FETCH/STORE/COPY/MOVE/EXPUNGE
EXPUNGE APPEND NOOP CLOSE LOGOUT (plain TCP; literals; special-use flags). SEARCH understands ALL UNSEEN SEEN FLAGGED FROM
TO SUBJECT TEXT BODY SINCE BEFORE LARGER OR NOT. FETCH understands BODY.PEEK[TEXT]<0.n> partials and, in the Gmail layout,
X-GM-LABELS. SMTP: EHLO/HELO AUTH PLAIN/LOGIN/XOAUTH2 MAIL RCPT DATA RSET NOOP QUIT; a delivered message to the fake user
lands in its INBOX (so IDLE sees it), every delivery is also logged to DIR/outbox.jsonl.

Layouts: default (Sent/Drafts/Archive/Junk/Trash + nested), icloud ("Sent Messages", "Deleted Messages", "Junk", no
SPECIAL-USE flags: names only, or XLIST with --xlist), gmail ("[Gmail]/..." under a \\Noselect parent, SPECIAL-USE, labels).
--slow waits that long before every IMAP answer (and SMTP DATA), to prove the app never freezes on a slow server.
--bulk adds N invented messages to INBOX (the 5,000-message list). --quota refuses APPEND with [OVERQUOTA].
--oauth runs a fake device-code sign-in server (http://127.0.0.1:PORT) and accepts only its tokens (XOAUTH2).
Every message here is invented sample text.
"""
from __future__ import annotations

import argparse
import base64
import email.utils
import http.server
import json
import os
import re
import select
import socketserver
import sys
import threading
import time
from pathlib import Path

LOCK = threading.RLock()
LAYOUTS = {
    "default": [("INBOX", ""), ("Drafts", "\\Drafts"), ("Sent", "\\Sent"), ("Archive", "\\Archive"), ("Junk", "\\Junk"),
                ("Trash", "\\Trash"), ("Work", ""), ("Work/Projects", ""), ("Receipts", "")],
    # iCloud: plain names, no special-use flags on LIST (the client must map names); XLIST (with --xlist) flags them
    "icloud": [("INBOX", ""), ("Drafts", "\\Drafts"), ("Sent Messages", "\\Sent"), ("Archive", "\\Archive"), ("Junk", "\\Junk"),
               ("Deleted Messages", "\\Trash"), ("Notes", ""), ("Family", "")],
    "gmail": [("INBOX", ""), ("[Gmail]", "\\Noselect"), ("[Gmail]/All Mail", "\\All"), ("[Gmail]/Drafts", "\\Drafts"),
              ("[Gmail]/Important", "\\Important"), ("[Gmail]/Sent Mail", "\\Sent"), ("[Gmail]/Spam", "\\Junk"),
              ("[Gmail]/Starred", "\\Flagged"), ("[Gmail]/Trash", "\\Trash"), ("Family", ""), ("Receipts", "")],
}
XLIST_FLAG = {"\\Sent": "\\Sent", "\\Trash": "\\Trash", "\\Junk": "\\Spam", "\\Drafts": "\\Drafts", "\\All": "\\AllMail",
              "\\Archive": "\\Archive", "\\Flagged": "\\Starred", "\\Important": "\\Important"}
MONTHS = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
TOKENS = {"access": set(), "refresh": {"fake-refresh-1"}}


class Store:
    def __init__(self, path: Path, layout: str):
        self.path = path
        self.layout = layout
        self.version = 0
        if path.exists():
            self.d = json.loads(path.read_text())
        else:
            self.d = {"folders": {n: {"uidnext": 1, "msgs": []} for n, u in LAYOUTS[layout] if u != "\\Noselect"}}

    def save(self):
        self.version += 1
        tmp = self.path.with_suffix(".tmp")
        tmp.write_text(json.dumps(self.d))
        os.replace(tmp, self.path)

    def add(self, folder, raw: bytes, flags=None, when=None, labels=None):
        f = self.d["folders"].setdefault(folder, {"uidnext": 1, "msgs": []})
        uid = f["uidnext"]
        f["uidnext"] += 1
        f["msgs"].append({"uid": uid, "flags": list(flags or []), "raw": base64.b64encode(raw).decode(), "date": when or time.time(),
                          "labels": list(labels or [])})
        return uid


def _msg(frm, to, subj, body, days_ago=0.0, html=None, attach=None, mid=None, irt=None, refs=None, lst=False, cc=None,
         onepost=False):
    from email.message import EmailMessage
    m = EmailMessage()
    m["From"] = frm
    m["To"] = to
    if cc:
        m["Cc"] = cc
    m["Subject"] = subj
    m["Date"] = email.utils.formatdate(time.time() - days_ago * 86400, localtime=True)
    m["Message-ID"] = mid or email.utils.make_msgid(domain="example.org")
    if irt:
        m["In-Reply-To"] = irt
        m["References"] = refs or irt
    if lst:
        m["List-Unsubscribe"] = lst if isinstance(lst, str) else "<https://news.example.org/unsub>"
        if onepost:
            m["List-Unsubscribe-Post"] = "List-Unsubscribe=One-Click"
    m.set_content(body)
    if html:
        m.add_alternative(html, subtype="html")
    for name, data, ctype in attach or []:
        maj, sub = ctype.split("/")
        m.add_attachment(data, maintype=maj, subtype=sub, filename=name)
    return m.as_bytes(), time.time() - days_ago * 86400


def seed(st: Store, user: str):
    me = "Sam Sample <%s>" % user
    t1 = "<trip-1@example.org>"
    sent, trash, junk, arch = {"default": ("Sent", "Trash", "Junk", "Archive"),
                               "icloud": ("Sent Messages", "Deleted Messages", "Junk", "Archive"),
                               "gmail": ("[Gmail]/Sent Mail", "[Gmail]/Trash", "[Gmail]/Spam", "[Gmail]/All Mail")}[st.layout]
    rows = [
        ("INBOX", _msg("Ada Lovelace <ada@example.org>", me, "Lunch on Friday?", "Hi Sam,\n\nAre you free for lunch on Friday at noon? The new place by the harbour.\n\nAda", 0.02), []),
        ("INBOX", _msg("Grace Hopper <grace@example.net>", me, "Weekend hiking trip", "Hey!\n\nI booked the cabin for the weekend. We leave at 7. Bring boots.\n\nGrace", 0.3, mid=t1), ["\\Seen"]),
        ("INBOX", _msg(me, "Grace Hopper <grace@example.net>", "Re: Weekend hiking trip", "Sounds great. I'll bring snacks.\n\n> I booked the cabin for the weekend.", 0.25, irt=t1), ["\\Seen"]),
        ("INBOX", _msg("Grace Hopper <grace@example.net>", me, "Re: Weekend hiking trip", "Perfect. Weather looks clear.\n\n> Sounds great. I'll bring snacks.\n>> I booked the cabin.", 0.2, irt="<x@y>", refs=t1 + " <x@y>"), []),
        ("INBOX", _msg("Harbour Weekly <news@news.example.org>", me, "This week: lanterns, boats and a new bakery",
                       "This week in the harbour: the lantern festival, boat repairs and a new bakery.\nRead online: https://news.example.org/w48",
                       1.1, html='<html><head><style>p{color:red}</style><script>alert(1)</script></head><body bgcolor="#ffffff">'
                       '<h1>Harbour Weekly</h1><p style="color:#333">The <b>lantern festival</b> is back on Saturday.</p>'
                       '<img src="https://track.example.org/pixel.gif" alt="logo"><p><a href="https://news.example.org/w48">Read online</a> · '
                       '<a href="javascript:evil()">bad link</a> · <a href="https://login.evil.example/steal">https://bank.example.com/login</a></p>'
                       '<form><input value="x"></form><table><tr><td>Boats</td><td>3 repaired</td></tr></table></body></html>',
                       lst=True, onepost=True), []),
        ("INBOX", _msg("Linus Example <linus@example.com>", me, "Photos from the boat", "Here are two of the pictures and the route.\n\nLinus", 1.6,
                       attach=[("route.txt", b"Harbour -> Lighthouse -> Cove\n", "text/plain"), ("notes.pdf", b"%PDF-1.4\n% sample\n", "application/pdf")]), ["\\Flagged"]),
        ("INBOX", _msg("Margaret H <margaret@example.org>", me, "A very long subject line that keeps going and going so the message list has to cut it off neatly at the end without breaking anything",
                       "Just checking that long subjects behave.", 2.2), ["\\Seen"]),
        ("INBOX", _msg("José Ñúñez <jose@example.es>", me, "Ünïcödé test — café ☕", "Hola Sam, ¿qué tal? Todo bien por aquí.\n\nJosé", 3.0), []),
        ("INBOX", _msg("Bank of Samples <alerts@bank.example.com>", me, "Your monthly statement is ready", "Your statement for November is ready to view in online banking.", 4.5), ["\\Seen"]),
        ("INBOX", _msg("Katherine J <kj@example.net>", me, "Orbit numbers", "The numbers check out. See you Monday.", 6.0), ["\\Seen", "\\Answered"]),
    ]
    for i in range(14):
        rows.append(("INBOX", _msg("Sample Sender %d <sender%d@example.com>" % (i, i), me, "Older message number %d" % (i + 1),
                                   "This is an older sample message, number %d.\n" % (i + 1) * 3, 8 + i * 2.5), ["\\Seen"]))
    rows += [
        (sent, _msg(me, "Ada Lovelace <ada@example.org>", "Thanks for the notes", "Thanks Ada, very helpful.", 2.0), ["\\Seen"]),
        (arch, _msg("Old Friend <old@example.com>", me, "From last year", "Archived sample.", 300), ["\\Seen"]),
        (junk, _msg("Prize Desk <win@spam.example>", me, "You won!!!", "Click here to claim.", 1.0), []),
        ("Receipts" if st.layout != "icloud" else "Family", _msg("Shop <orders@shop.example>", me, "Order #1042 shipped", "Your order has shipped.", 5.0), ["\\Seen"]),
    ]
    if st.layout == "default":
        rows.append(("Work/Projects", _msg("Team Lead <lead@example.com>", me, "Project kickoff", "Kickoff is Tuesday 10:00.", 0.5), []))
    for folder, (raw, when), flags in rows:
        labels = []
        if st.layout == "gmail" and folder == "INBOX":
            labels = ["\\Inbox"] + (["\\Important"] if "Lunch" in raw.decode(errors="replace") else []) + (["Family"] if b"Grace" in raw[:400] else [])
        st.add(folder, raw, flags, when, labels)
        if st.layout == "gmail" and folder != "[Gmail]/All Mail":
            st.add("[Gmail]/All Mail", raw, flags, when, labels)
    st.save()


def bulk(st: Store, user: str, n: int):
    """n invented messages in INBOX, oldest first, quickly (no MIME library per message)."""
    now = time.time()
    names = ["Ada", "Grace", "Linus", "Margaret", "Katherine", "Alan", "Barbara", "Dennis", "Edsger", "Frances"]
    f = st.d["folders"]["INBOX"]
    for i in range(n):
        when = now - (n - i) * 1800
        who = names[i % len(names)]
        raw = ("From: %s Bulk <%s.bulk%d@example.com>\r\nTo: Sam Sample <%s>\r\nSubject: Bulk sample %d about item %d\r\n"
               "Date: %s\r\nMessage-ID: <bulk-%d@example.com>\r\nContent-Type: text/plain; charset=utf-8\r\n\r\n"
               "Sample body %d. Nothing in here is real; it only fills the list so scrolling can be measured.\r\n"
               % (who, who.lower(), i % 37, user, i + 1, i * 7 % 1000, email.utils.formatdate(when, localtime=True), i, i + 1)).encode()
        f["msgs"].append({"uid": f["uidnext"], "flags": ["\\Seen"] if i % 5 else [], "raw": base64.b64encode(raw).decode(), "date": when, "labels": []})
        f["uidnext"] += 1
    st.save()


# ── IMAP ────────────────────────────────────────────────────────────────────────────────────────
def _uids(spec: str, msgs: list) -> list:
    out = set()
    allu = [m["uid"] for m in msgs]
    top = max(allu) if allu else 0
    for part in spec.split(","):
        if ":" in part:
            a, b = part.split(":")
            a = top if a == "*" else int(a)
            b = top if b == "*" else int(b)
            lo, hi = min(a, b), max(a, b)
            out.update(u for u in allu if lo <= u <= hi)
        elif part == "*":
            if top:
                out.add(top)
        elif part:
            out.add(int(part))
    return [m for m in msgs if m["uid"] in out]


def _tokens(s: str) -> list:
    return re.findall(r'"(?:[^"\\]|\\.)*"|\([^)]*\)|\[[^\]]*\]|\S+', s)


def _unq(s: str) -> str:
    return s[1:-1].replace('\\"', '"').replace("\\\\", "\\") if s.startswith('"') else s


def _hdr(raw: bytes, name: str) -> str:
    head = raw.split(b"\r\n\r\n", 1)[0] if b"\r\n\r\n" in raw else raw.split(b"\n\n", 1)[0]
    m = re.search(rb"(?im)^" + name.encode() + rb":(.*(?:\r?\n[ \t].*)*)", head)
    return m.group(1).decode(errors="replace").strip() if m else ""


def _sdate(s: str) -> float:
    d, mo, y = s.split("-")
    return time.mktime((int(y), MONTHS.index(mo[:3].title()) + 1, int(d), 0, 0, 0, 0, 0, -1))


class IMAPHandler(socketserver.StreamRequestHandler):
    def send(self, s):
        self.wfile.write(s if isinstance(s, bytes) else s.encode())

    def caps(self):
        c = ["IMAP4rev1", "LITERAL+", "UIDPLUS", "MOVE", "IDLE"]
        c.append("XLIST" if self.server.xlist else "SPECIAL-USE" if self.server.store.layout != "icloud" else "")
        if self.server.store.layout == "gmail":
            c.append("X-GM-EXT-1")
        if self.server.oauth:
            c.append("AUTH=XOAUTH2")
        return " ".join(x for x in c if x)

    def handle(self):
        st: Store = self.server.store
        self.sel = None
        self.ro = False
        self.authed = False
        self.send("* OK [CAPABILITY %s] fake ready\r\n" % self.caps())
        while True:
            line = self.rfile.readline()
            if not line:
                return
            line = line.decode(errors="replace").rstrip("\r\n")
            m = re.match(r"\{(\d+)\+?\}$", line[-12:].split(" ")[-1]) if line.endswith("}") else None
            literal = None
            if m:
                n = int(m.group(1))
                if not line.endswith("+}"):
                    self.send("+ go\r\n")
                literal = self.rfile.read(n)
                rest = self.rfile.readline()
                line = line[: line.rfind("{")] + "LITERAL" + rest.decode(errors="replace").rstrip("\r\n")
            parts = line.split(" ", 2)
            if len(parts) < 2:
                continue
            tag, cmd = parts[0], parts[1].upper()
            arg = parts[2] if len(parts) > 2 else ""
            if self.server.slow and cmd not in ("LOGOUT",):
                time.sleep(self.server.slow)
            if cmd == "IDLE":
                if self.idle(st, tag) == "bye":
                    return
                continue
            if cmd == "AUTHENTICATE":
                self.authenticate(tag, arg)
                continue
            try:
                with LOCK:
                    if self.dispatch(st, tag, cmd, arg, literal) == "bye":
                        return
            except Exception as e:  # noqa: BLE001
                self.send("%s BAD %s\r\n" % (tag, e))

    def authenticate(self, tag, arg):
        if arg.upper() != "XOAUTH2" or not self.server.oauth:
            self.send("%s NO unsupported mechanism\r\n" % tag); return
        self.send("+ \r\n")
        resp = self.rfile.readline().strip()
        try:
            s = base64.b64decode(resp).decode()
        except Exception:  # noqa: BLE001
            s = ""
        m = re.match(r"user=([^\x01]*)\x01auth=Bearer ([^\x01]*)\x01\x01$", s)
        if m and m.group(1) == self.server.user and m.group(2) in TOKENS["access"]:
            self.authed = True
            self.send("%s OK [CAPABILITY %s] authenticated\r\n" % (tag, self.caps()))
        else:
            self.send("%s NO [AUTHENTICATIONFAILED] Invalid credentials (Failure)\r\n" % tag)

    def idle(self, st, tag):
        """IDLE: tell the client about new / removed / changed messages in the selected folder until DONE."""
        if not self.authed or self.sel is None:
            self.send("%s NO select first\r\n" % tag); return
        self.send("+ idling\r\n")
        f = st.d["folders"][self.sel]
        seen = (len(f["msgs"]), json.dumps([m["flags"] for m in f["msgs"]]))
        while True:
            r, _, _ = select.select([self.connection], [], [], 0.2)
            if r:
                ln = self.rfile.readline()
                if not ln:
                    return "bye"
                if ln.strip().upper() == b"DONE":
                    self.send("%s OK idle done\r\n" % tag)
                    return
                continue
            with LOCK:
                f = st.d["folders"][self.sel]
                now = (len(f["msgs"]), json.dumps([m["flags"] for m in f["msgs"]]))
            if now[0] != seen[0]:
                self.send("* %d EXISTS\r\n" % now[0])
            elif now[1] != seen[1]:
                self.send("* 1 FETCH (FLAGS ())\r\n")
            seen = now

    def dispatch(self, st, tag, cmd, arg, literal):
        if cmd == "CAPABILITY":
            self.send("* CAPABILITY %s\r\n%s OK done\r\n" % (self.caps(), tag)); return
        if cmd == "NOOP":
            self.send("%s OK noop\r\n" % tag); return
        if cmd == "LOGOUT":
            self.send("* BYE bye\r\n%s OK bye\r\n" % tag); return "bye"
        if cmd == "LOGIN":
            t = _tokens(arg)
            if self.server.oauth:
                self.send("%s NO [AUTHENTICATIONFAILED] Use OAuth to sign in\r\n" % tag); return
            if _unq(t[0]) == self.server.user and _unq(t[1]) == self.server.password:
                self.authed = True
                self.send("%s OK [CAPABILITY %s] logged in\r\n" % (tag, self.caps()))
            else:
                self.send("%s NO [AUTHENTICATIONFAILED] Invalid credentials\r\n" % tag)
            return
        if not self.authed:
            self.send("%s NO log in first\r\n" % tag); return
        if cmd in ("LIST", "LSUB", "XLIST"):
            names = [(n, u) for n, u in LAYOUTS[st.layout] if n in st.d["folders"] or u == "\\Noselect"]
            extra = [n for n in st.d["folders"] if n not in dict(names)]
            for name, use in names + [(n, "") for n in extra]:
                kids = any(n.startswith(name + "/") for n, _ in names)
                fl = ["\\HasChildren" if kids else "\\HasNoChildren"]
                if use == "\\Noselect":
                    fl.append(use)
                elif cmd == "XLIST":
                    fl += ["\\Inbox"] if name == "INBOX" else ([XLIST_FLAG[use]] if use in XLIST_FLAG else [])
                elif use and st.layout != "icloud" and not self.server.xlist:
                    fl.append(use)
                self.send('* %s (%s) "/" "%s"\r\n' % (cmd, " ".join(fl), name))
            self.send("%s OK list\r\n" % tag); return
        if cmd == "STATUS":
            t = _tokens(arg)
            f = st.d["folders"].get(_unq(t[0]))
            if not f:
                self.send("%s NO no such folder\r\n" % tag); return
            un = sum(1 for x in f["msgs"] if "\\Seen" not in x["flags"])
            uv = (" UIDVALIDITY %d" % self.uidv(st)) if "UIDVALIDITY" in arg.upper() else ""
            self.send('* STATUS "%s" (MESSAGES %d UNSEEN %d UIDNEXT %d%s)\r\n%s OK status\r\n' % (_unq(t[0]), len(f["msgs"]), un, f["uidnext"], uv, tag)); return
        if cmd in ("SELECT", "EXAMINE"):
            name = _unq(_tokens(arg)[0])
            f = st.d["folders"].get(name) or (st.d["folders"].get("INBOX") if name.upper() == "INBOX" else None)
            if not f:
                self.send("%s NO no such folder\r\n" % tag); return
            self.sel = "INBOX" if name.upper() == "INBOX" else name
            self.ro = cmd == "EXAMINE"
            self.send("* %d EXISTS\r\n* 0 RECENT\r\n* FLAGS (\\Seen \\Answered \\Flagged \\Deleted \\Draft)\r\n* OK [PERMANENTFLAGS (\\Seen \\Answered \\Flagged \\Deleted \\Draft \\*)] ok\r\n* OK [UIDVALIDITY %d] ok\r\n* OK [UIDNEXT %d] ok\r\n%s OK [%s] selected\r\n"
                      % (len(f["msgs"]), self.uidv(st), f["uidnext"], tag, "READ-ONLY" if self.ro else "READ-WRITE")); return
        if cmd in ("CREATE", "DELETE", "RENAME"):
            t = [_unq(x) for x in _tokens(arg)]
            fs = st.d["folders"]
            if cmd == "CREATE":
                if t[0] in fs:
                    self.send("%s NO [ALREADYEXISTS] exists\r\n" % tag); return
                fs[t[0]] = {"uidnext": 1, "msgs": []}
            elif t[0] not in fs or t[0] == "INBOX":
                self.send("%s NO [NONEXISTENT] no such folder\r\n" % tag); return
            elif cmd == "DELETE":
                del fs[t[0]]
            else:
                fs[t[1]] = fs.pop(t[0])
            st.save()
            self.send("%s OK %s done\r\n" % (tag, cmd.lower())); return
        if cmd == "CLOSE":
            self.sel = None
            self.send("%s OK closed\r\n" % tag); return
        if cmd == "APPEND":
            t = _tokens(arg)
            name = _unq(t[0])
            flags = t[1][1:-1].split() if len(t) > 1 and t[1].startswith("(") else []
            if self.server.quota:
                self.send("%s NO [OVERQUOTA] Mailbox is full\r\n" % tag); return
            if name not in st.d["folders"]:
                self.send("%s NO [TRYCREATE] no such folder\r\n" % tag); return
            uid = st.add(name, literal or b"", flags)
            st.save()
            self.send("%s OK [APPENDUID 7 %d] appended\r\n" % (tag, uid)); return
        if cmd == "EXPUNGE":
            self.expunge(st, None)
            self.send("%s OK expunged\r\n" % tag); return
        if cmd == "UID":
            sub, _, rest = arg.partition(" ")
            return self.uid(st, tag, sub.upper(), rest)
        self.send("%s BAD unknown %s\r\n" % (tag, cmd))

    def uidv(self, st):
        """UIDVALIDITY (7; test switch file `uidvalidity` holds another number = the server renumbered its folders)"""
        p = st.path.parent / "uidvalidity"
        return int(p.read_text().strip()) if p.exists() and p.read_text().strip().isdigit() else 7

    def folder(self, st):
        return st.d["folders"][self.sel]

    def expunge(self, st, uids):
        f = self.folder(st)
        keep = []
        for i, mm in enumerate(f["msgs"]):
            if "\\Deleted" in mm["flags"] and (uids is None or mm["uid"] in uids):
                self.send("* %d EXPUNGE\r\n" % (len(keep) + 1))
            else:
                keep.append(mm)
        f["msgs"] = keep
        st.save()

    def uid(self, st, tag, sub, rest):
        if self.sel is None:
            self.send("%s NO select first\r\n" % tag); return
        f = self.folder(st)
        if sub == "SEARCH":
            if (st.path.parent / "fail-search").exists():   # test switch: the server refuses to list (sync must keep its cache)
                self.send("%s NO [UNAVAILABLE] search failed, try later\r\n" % tag); return
            q = rest
            if q.upper().startswith("CHARSET"):
                q = q.split(" ", 2)[2]
            toks = _tokens(q)
            res = [mm for mm in f["msgs"] if self.match_all(mm, list(toks))]
            self.send("* SEARCH %s\r\n%s OK search\r\n" % (" ".join(str(mm["uid"]) for mm in res), tag)); return
        spec, _, what = rest.partition(" ")
        sel = _uids(spec, f["msgs"])
        if sub == "FETCH":
            chunks = []
            for mm in sel:
                seq = f["msgs"].index(mm) + 1
                raw = base64.b64decode(mm["raw"])
                items = ["UID %d" % mm["uid"]]
                W = what.upper()
                if "FLAGS" in W:
                    items.append("FLAGS (%s)" % " ".join(mm["flags"]))
                if "RFC822.SIZE" in W:
                    items.append("RFC822.SIZE %d" % len(raw))
                if "INTERNALDATE" in W:
                    items.append('INTERNALDATE "%s"' % time.strftime("%d-%b-%Y %H:%M:%S +0000", time.gmtime(mm["date"])))
                if "X-GM-LABELS" in W and st.layout == "gmail":
                    items.append("X-GM-LABELS (%s)" % " ".join(('"%s"' % x) if " " in x else x for x in mm.get("labels") or []))
                lits = []
                hm = re.search(r"BODY(\.PEEK)?\[HEADER\.FIELDS \(([^)]*)\)\]", W)
                if hm:
                    want = set(hm.group(2).split())
                    head = raw.split(b"\r\n\r\n", 1)[0] if b"\r\n\r\n" in raw else raw.split(b"\n\n", 1)[0]
                    keep, on = [], False
                    for hl in re.split(rb"\r?\n", head):
                        if hl[:1] in (b" ", b"\t"):
                            if on:
                                keep.append(hl)
                            continue
                        on = hl.split(b":", 1)[0].strip().upper().decode(errors="replace") in want
                        if on:
                            keep.append(hl)
                    lits.append(("BODY[HEADER.FIELDS (%s)]" % hm.group(2), b"\r\n".join(keep) + b"\r\n\r\n"))
                tm = re.search(r"BODY(\.PEEK)?\[TEXT\](?:<(\d+)\.(\d+)>)?", W)
                if tm:
                    sep = b"\r\n\r\n" if b"\r\n\r\n" in raw else b"\n\n"
                    body = raw.split(sep, 1)[1] if sep in raw else b""
                    if tm.group(2) is not None:
                        a = int(tm.group(2))
                        body = body[a:a + int(tm.group(3))]
                        lits.append(("BODY[TEXT]<%s>" % tm.group(2), body))
                    else:
                        lits.append(("BODY[TEXT]", body))
                if re.search(r"BODY(\.PEEK)?\[\]", W):
                    lits.append(("BODY[]", raw))
                    if ".PEEK" not in W and "\\Seen" not in mm["flags"]:
                        mm["flags"].append("\\Seen")
                if lits:
                    b = ("* %d FETCH (%s" % (seq, " ".join(items))).encode()
                    for name, data in lits:
                        b += (" %s {%d}\r\n" % (name, len(data))).encode() + data
                    chunks.append(b + b")\r\n")
                else:
                    chunks.append(("* %d FETCH (%s)\r\n" % (seq, " ".join(items))).encode())
            self.send(b"".join(chunks))
            self.send("%s OK fetch\r\n" % tag); return
        if sub == "STORE":
            mode, _, fl = what.partition(" ")
            flags = fl.strip("()").split()
            for mm in sel:
                if mode.upper().startswith("+"):
                    mm["flags"] = sorted(set(mm["flags"]) | set(flags))
                elif mode.upper().startswith("-"):
                    mm["flags"] = [x for x in mm["flags"] if x not in flags]
                else:
                    mm["flags"] = flags
            st.save()
            self.send("%s OK store\r\n" % tag); return
        if sub in ("COPY", "MOVE"):
            dest = _unq(what.strip())
            if dest not in st.d["folders"]:
                self.send("%s NO [TRYCREATE] no such folder\r\n" % tag); return
            new = [st.add(dest, base64.b64decode(mm["raw"]), [x for x in mm["flags"] if x != "\\Deleted"], mm["date"], mm.get("labels")) for mm in sel]
            # UIDPLUS (RFC 4315 / 6851): COPYUID says which new UID each message got (switch file no-copyuid = a server that doesn't)
            cu = "" if (st.path.parent / "no-copyuid").exists() or not sel else "[COPYUID 7 %s %s] " % (",".join(str(mm["uid"]) for mm in sel), ",".join(str(u) for u in new))
            if sub == "MOVE":
                if cu:
                    self.send("* OK %s\r\n" % cu.strip())
                for mm in sel:
                    mm["flags"].append("\\Deleted")
                self.expunge(st, {mm["uid"] for mm in sel})
            st.save()
            self.send("%s OK %s%s\r\n" % (tag, cu if sub == "COPY" else "", sub.lower())); return
        if sub == "EXPUNGE":
            self.expunge(st, {mm["uid"] for mm in sel})
            self.send("%s OK expunge\r\n" % tag); return
        self.send("%s BAD uid %s\r\n" % (tag, sub))

    # SEARCH keys (a useful subset of RFC 3501 6.4.4); every key must match (AND), OR / NOT take what follows
    def match_all(self, mm, toks):
        ok = True
        while toks:
            ok = self.match_one(mm, toks) and ok
        return ok

    def match_one(self, mm, toks):
        k = toks.pop(0)
        K = k.upper()
        raw = base64.b64decode(mm["raw"])
        if k.startswith("("):
            return self.match_all(mm, _tokens(k[1:-1]))
        if K == "ALL":
            return True
        if K == "UNSEEN":
            return "\\Seen" not in mm["flags"]
        if K == "SEEN":
            return "\\Seen" in mm["flags"]
        if K == "FLAGGED":
            return "\\Flagged" in mm["flags"]
        if K == "UNFLAGGED":
            return "\\Flagged" not in mm["flags"]
        if K == "ANSWERED":
            return "\\Answered" in mm["flags"]
        if K == "NOT":
            return not self.match_one(mm, toks)
        if K == "OR":
            a = self.match_one(mm, toks)
            b = self.match_one(mm, toks)
            return a or b
        if K == "HEADER":
            name = _unq(toks.pop(0))
            w = _unq(toks.pop(0)).lower()
            return w in _hdr(raw, name).lower()
        if K in ("FROM", "TO", "CC", "SUBJECT"):
            w = _unq(toks.pop(0)).lower()
            return w in _hdr(raw, K.title() if K != "CC" else "Cc").lower()
        if K in ("TEXT", "BODY"):
            w = _unq(toks.pop(0)).lower()
            return w in raw.decode("utf-8", errors="replace").lower()
        if K == "SINCE":
            return mm["date"] >= _sdate(toks.pop(0))
        if K == "BEFORE":
            return mm["date"] < _sdate(toks.pop(0))
        if K == "LARGER":
            return len(raw) > int(toks.pop(0))
        if K == "UID":
            return mm in _uids(toks.pop(0), [mm])
        # bare quoted word (old Q-039a searches): anywhere in the message
        w = _unq(k).lower()
        return w in raw.decode("utf-8", errors="replace").lower()


# ── SMTP ────────────────────────────────────────────────────────────────────────────────────────
class SMTPHandler(socketserver.StreamRequestHandler):
    def send(self, s):
        self.wfile.write((s + "\r\n").encode())

    def handle(self):
        srv = self.server
        self.send("220 fake.smtp ESMTP ready")
        authed, frm, rcpt = False, "", []
        while True:
            line = self.rfile.readline()
            if not line:
                return
            ln = line.decode(errors="replace").rstrip("\r\n")
            U = ln.upper()
            if U.startswith("EHLO"):
                self.wfile.write(b"250-fake.smtp\r\n250-AUTH PLAIN LOGIN XOAUTH2\r\n250-SIZE 26214400\r\n250 8BITMIME\r\n")
            elif U.startswith("HELO"):
                self.send("250 fake.smtp")
            elif U.startswith("AUTH XOAUTH2"):
                p = ln.split(" ", 2)[2] if len(ln.split(" ")) > 2 else ""
                if not p:
                    self.send("334 ")
                    p = self.rfile.readline().decode().strip()
                try:
                    s = base64.b64decode(p).decode()
                except Exception:  # noqa: BLE001
                    s = ""
                m = re.match(r"user=([^\x01]*)\x01auth=Bearer ([^\x01]*)\x01\x01$", s)
                authed = bool(srv.oauth and m and m.group(1) == srv.user and m.group(2) in TOKENS["access"])
                self.send("235 ok" if authed else "535 5.7.8 Authentication credentials invalid")
            elif U.startswith("AUTH PLAIN"):
                p = ln.split(" ", 2)[2] if len(ln.split(" ")) > 2 else ""
                if not p:
                    self.send("334 ")
                    p = self.rfile.readline().decode().strip()
                bits = base64.b64decode(p).split(b"\0")
                authed = not srv.oauth and len(bits) == 3 and bits[1].decode() == srv.user and bits[2].decode() == srv.password
                self.send("235 ok" if authed else "535 5.7.8 Authentication credentials invalid")
            elif U.startswith("AUTH LOGIN"):
                self.send("334 VXNlcm5hbWU6")
                u = base64.b64decode(self.rfile.readline().strip()).decode()
                self.send("334 UGFzc3dvcmQ6")
                p = base64.b64decode(self.rfile.readline().strip()).decode()
                authed = not srv.oauth and u == srv.user and p == srv.password
                self.send("235 ok" if authed else "535 5.7.8 Authentication credentials invalid")
            elif U.startswith("MAIL FROM"):
                if not authed:
                    self.send("530 auth first"); continue
                frm, rcpt = ln[10:].strip(" <>").split(">")[0].strip(" <"), []
                self.send("250 ok")
            elif U.startswith("RCPT TO"):
                rcpt.append(re.sub(r"^TO:\s*", "", ln[5:], flags=re.I).strip(" <>"))
                self.send("250 ok")
            elif U == "DATA":
                self.send("354 go")
                buf = []
                while True:
                    d = self.rfile.readline()
                    if d in (b".\r\n", b".\n", b""):
                        break
                    buf.append(d[1:] if d.startswith(b"..") else d)
                raw = b"".join(buf)
                if srv.slow:
                    time.sleep(srv.slow)
                with LOCK:
                    with open(srv.store.path.parent / "outbox.jsonl", "a") as o:
                        o.write(json.dumps({"from": frm, "to": rcpt, "raw": raw.decode("utf-8", errors="replace"), "at": time.time()}) + "\n")
                    if srv.user in rcpt:
                        srv.store.add("INBOX", raw, [], labels=["\\Inbox"] if srv.store.layout == "gmail" else [])
                        srv.store.save()
                self.send("250 queued")
            elif U == "RSET":
                frm, rcpt = "", []
                self.send("250 ok")
            elif U == "NOOP":
                self.send("250 ok")
            elif U == "QUIT":
                self.send("221 bye")
                return
            else:
                self.send("502 unknown")


# ── a fake OAuth 2.0 device-code sign-in (RFC 8628) for the XOAUTH2 path ──────────────────────────
class OAuthHandler(http.server.BaseHTTPRequestHandler):
    polls = 0

    def log_message(self, *a):
        pass

    def reply(self, code, obj):
        b = json.dumps(obj).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def do_POST(self):
        n = int(self.headers.get("Content-Length") or 0)
        q = dict(x.split("=", 1) for x in self.rfile.read(n).decode().split("&") if "=" in x)
        q = {k: __import__("urllib.parse").parse.unquote_plus(v) for k, v in q.items()}
        if self.path.endswith("/devicecode"):
            OAuthHandler.polls = 0
            self.reply(200, {"device_code": "dc-1", "user_code": "NYX-4242", "verification_uri": "http://127.0.0.1:%d/device" % self.server.server_port,
                             "expires_in": 900, "interval": 1, "message": "fake"})
        elif self.path.endswith("/token"):
            gt = q.get("grant_type", "")
            if gt.endswith("device_code"):
                OAuthHandler.polls += 1
                if OAuthHandler.polls < 2:
                    self.reply(400, {"error": "authorization_pending"}); return
                tok = "fake-access-%d" % int(time.time() * 1000)
                TOKENS["access"].add(tok)
                self.reply(200, {"access_token": tok, "refresh_token": "fake-refresh-1", "expires_in": 3600, "token_type": "Bearer"})
            elif gt == "refresh_token" and q.get("refresh_token") in TOKENS["refresh"]:
                tok = "fake-access-%d" % int(time.time() * 1000)
                TOKENS["access"].add(tok)
                self.reply(200, {"access_token": tok, "expires_in": 3600, "token_type": "Bearer"})
            else:
                self.reply(400, {"error": "invalid_grant", "error_description": "The sign-in has expired."})
        else:
            self.reply(404, {"error": "not found"})


class TS(socketserver.ThreadingMixIn, socketserver.TCPServer):
    allow_reuse_address = True
    daemon_threads = True


def deliver(argv):
    import smtplib
    ap = argparse.ArgumentParser()
    for k in ("smtp", "user", "password", "to", "from", "subject"):
        ap.add_argument("--" + k, required=True)
    ap.add_argument("--body", default="A new invented message.")
    a = ap.parse_args(argv)
    from email.message import EmailMessage
    m = EmailMessage()
    m["From"], m["To"], m["Subject"] = getattr(a, "from"), a.to, a.subject
    m["Date"] = email.utils.formatdate(localtime=True)
    m["Message-ID"] = email.utils.make_msgid(domain="example.org")
    m.set_content(a.body)
    s = smtplib.SMTP("127.0.0.1", int(a.smtp), timeout=10)
    s.login(a.user, a.password)
    s.send_message(m)
    s.quit()
    print("delivered")


def main():
    if len(sys.argv) > 1 and sys.argv[1] == "deliver":
        return deliver(sys.argv[2:])
    ap = argparse.ArgumentParser()
    ap.add_argument("--store", required=True)
    ap.add_argument("--imap", type=int, default=1143)
    ap.add_argument("--smtp", type=int, default=1025)
    ap.add_argument("--user", default="sam@example.org")
    ap.add_argument("--password", default="app-pass-1234")
    ap.add_argument("--seed", action="store_true")
    ap.add_argument("--layout", default="default", choices=sorted(LAYOUTS))
    ap.add_argument("--xlist", action="store_true")
    ap.add_argument("--slow", type=float, default=0)
    ap.add_argument("--bulk", type=int, default=0)
    ap.add_argument("--quota", action="store_true")
    ap.add_argument("--oauth", type=int, default=0)
    a = ap.parse_args()
    d = Path(a.store)
    d.mkdir(parents=True, exist_ok=True)
    fresh = not (d / "store.json").exists()
    st = Store(d / "store.json", a.layout)
    if a.seed and fresh:
        seed(st, a.user)
    if a.bulk and fresh:
        bulk(st, a.user, a.bulk)
    for port, h in ((a.imap, IMAPHandler), (a.smtp, SMTPHandler)):
        s = TS(("127.0.0.1", port), h)
        s.store, s.user, s.password = st, a.user, a.password
        s.slow, s.xlist, s.quota, s.oauth = a.slow, a.xlist, a.quota, bool(a.oauth)
        threading.Thread(target=s.serve_forever, daemon=True).start()
    if a.oauth:
        hs = http.server.ThreadingHTTPServer(("127.0.0.1", a.oauth), OAuthHandler)
        threading.Thread(target=hs.serve_forever, daemon=True).start()
    (d / "ready").write_text(str(os.getpid()))
    while True:
        time.sleep(3600)


if __name__ == "__main__":
    main()
