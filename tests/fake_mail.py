#!/usr/bin/env python3
"""fake_mail.py — a small IMAP4rev1 + SMTP server on the loopback for testing Mail (Q-039a). Test use only.

    python3 tests/fake_mail.py --store DIR [--imap 1143] [--smtp 1025] [--seed] [--user U --password P]

IMAP: CAPABILITY LOGIN LIST STATUS SELECT EXAMINE UID SEARCH/FETCH/STORE/COPY/MOVE/EXPUNGE EXPUNGE APPEND
NOOP CLOSE LOGOUT (plain TCP; literals; special-use flags). SMTP: EHLO/HELO AUTH PLAIN/LOGIN MAIL RCPT DATA
RSET NOOP QUIT; a delivered message to the fake user lands in its INBOX, every delivery is also logged to
DIR/outbox.jsonl so a test can see exactly what was sent. The store is one JSON file, saved after each change.
Every message here is invented sample text.
"""
from __future__ import annotations

import argparse
import base64
import email.utils
import json
import os
import re
import socketserver
import threading
import time
from pathlib import Path

LOCK = threading.RLock()
FOLDERS = [("INBOX", ""), ("Drafts", "\\Drafts"), ("Sent", "\\Sent"), ("Archive", "\\Archive"), ("Junk", "\\Junk"),
           ("Trash", "\\Trash"), ("Work", ""), ("Work/Projects", ""), ("Receipts", "")]


class Store:
    def __init__(self, path: Path):
        self.path = path
        if path.exists():
            self.d = json.loads(path.read_text())
        else:
            self.d = {"folders": {n: {"uidnext": 1, "msgs": []} for n, _ in FOLDERS}}

    def save(self):
        tmp = self.path.with_suffix(".tmp")
        tmp.write_text(json.dumps(self.d))
        os.replace(tmp, self.path)

    def add(self, folder, raw: bytes, flags=None, when=None):
        f = self.d["folders"].setdefault(folder, {"uidnext": 1, "msgs": []})
        uid = f["uidnext"]
        f["uidnext"] += 1
        f["msgs"].append({"uid": uid, "flags": list(flags or []), "raw": base64.b64encode(raw).decode(), "date": when or time.time()})
        return uid


def _msg(frm, to, subj, body, days_ago=0.0, html=None, attach=None, mid=None, irt=None, refs=None, lst=False):
    from email.message import EmailMessage
    m = EmailMessage()
    m["From"] = frm
    m["To"] = to
    m["Subject"] = subj
    m["Date"] = email.utils.formatdate(time.time() - days_ago * 86400, localtime=True)
    m["Message-ID"] = mid or email.utils.make_msgid(domain="example.org")
    if irt:
        m["In-Reply-To"] = irt
        m["References"] = refs or irt
    if lst:
        m["List-Unsubscribe"] = "<https://news.example.org/unsub>"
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
                       '<a href="javascript:evil()">bad link</a></p><form><input value="x"></form><table><tr><td>Boats</td><td>3 repaired</td></tr></table></body></html>',
                       lst=True), []),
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
        ("Sent", _msg(me, "Ada Lovelace <ada@example.org>", "Thanks for the notes", "Thanks Ada, very helpful.", 2.0), ["\\Seen"]),
        ("Archive", _msg("Old Friend <old@example.com>", me, "From last year", "Archived sample.", 300), ["\\Seen"]),
        ("Junk", _msg("Prize Desk <win@spam.example>", me, "You won!!!", "Click here to claim.", 1.0), []),
        ("Work/Projects", _msg("Team Lead <lead@example.com>", me, "Project kickoff", "Kickoff is Tuesday 10:00.", 0.5), []),
        ("Receipts", _msg("Shop <orders@shop.example>", me, "Order #1042 shipped", "Your order has shipped.", 5.0), ["\\Seen"]),
    ]
    for folder, (raw, when), flags in rows:
        st.add(folder, raw, flags, when)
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


class IMAPHandler(socketserver.StreamRequestHandler):
    def send(self, s):
        self.wfile.write(s if isinstance(s, bytes) else s.encode())

    def handle(self):
        st: Store = self.server.store
        self.sel = None
        self.ro = False
        self.authed = False
        self.send("* OK [CAPABILITY IMAP4rev1 LITERAL+ UIDPLUS MOVE SPECIAL-USE] fake ready\r\n")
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
            try:
                with LOCK:
                    if self.dispatch(st, tag, cmd, arg, literal) == "bye":
                        return
            except Exception as e:  # noqa: BLE001
                self.send("%s BAD %s\r\n" % (tag, e))

    def dispatch(self, st, tag, cmd, arg, literal):
        if cmd == "CAPABILITY":
            self.send("* CAPABILITY IMAP4rev1 LITERAL+ UIDPLUS MOVE SPECIAL-USE\r\n%s OK done\r\n" % tag); return
        if cmd == "NOOP":
            self.send("%s OK noop\r\n" % tag); return
        if cmd == "LOGOUT":
            self.send("* BYE bye\r\n%s OK bye\r\n" % tag); return "bye"
        if cmd == "LOGIN":
            t = _tokens(arg)
            if _unq(t[0]) == self.server.user and _unq(t[1]) == self.server.password:
                self.authed = True
                self.send("%s OK [CAPABILITY IMAP4rev1 LITERAL+ UIDPLUS MOVE SPECIAL-USE] logged in\r\n" % tag)
            else:
                self.send("%s NO [AUTHENTICATIONFAILED] Invalid credentials\r\n" % tag)
            return
        if not self.authed:
            self.send("%s NO log in first\r\n" % tag); return
        if cmd in ("LIST", "LSUB"):
            for name, use in FOLDERS:
                kids = any(n.startswith(name + "/") for n, _ in FOLDERS)
                fl = ["\\HasChildren" if kids else "\\HasNoChildren"] + ([use] if use else [])
                self.send('* %s (%s) "/" "%s"\r\n' % (cmd, " ".join(fl), name))
            self.send("%s OK list\r\n" % tag); return
        if cmd == "STATUS":
            t = _tokens(arg)
            f = st.d["folders"].get(_unq(t[0]))
            if not f:
                self.send("%s NO no such folder\r\n" % tag); return
            un = sum(1 for x in f["msgs"] if "\\Seen" not in x["flags"])
            self.send('* STATUS "%s" (MESSAGES %d UNSEEN %d UIDNEXT %d)\r\n%s OK status\r\n' % (_unq(t[0]), len(f["msgs"]), un, f["uidnext"], tag)); return
        if cmd in ("SELECT", "EXAMINE"):
            name = _unq(_tokens(arg)[0])
            f = st.d["folders"].get(name) or (st.d["folders"].get("INBOX") if name.upper() == "INBOX" else None)
            if not f:
                self.send("%s NO no such folder\r\n" % tag); return
            self.sel = "INBOX" if name.upper() == "INBOX" else name
            self.ro = cmd == "EXAMINE"
            self.send("* %d EXISTS\r\n* 0 RECENT\r\n* FLAGS (\\Seen \\Answered \\Flagged \\Deleted \\Draft)\r\n* OK [UIDVALIDITY 7] ok\r\n* OK [UIDNEXT %d] ok\r\n%s OK [%s] selected\r\n"
                      % (len(f["msgs"]), f["uidnext"], tag, "READ-ONLY" if self.ro else "READ-WRITE")); return
        if cmd == "CLOSE":
            self.sel = None
            self.send("%s OK closed\r\n" % tag); return
        if cmd == "APPEND":
            t = _tokens(arg)
            name = _unq(t[0])
            flags = t[1][1:-1].split() if len(t) > 1 and t[1].startswith("(") else []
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
            q = rest
            if q.upper().startswith("CHARSET"):
                q = q.split(" ", 2)[2]
            res = [mm for mm in f["msgs"] if self.match(mm, q)]
            self.send("* SEARCH %s\r\n%s OK search\r\n" % (" ".join(str(mm["uid"]) for mm in res), tag)); return
        spec, _, what = rest.partition(" ")
        sel = _uids(spec, f["msgs"])
        if sub == "FETCH":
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
                lit = None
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
                    lit = ("BODY[HEADER.FIELDS (%s)]" % hm.group(2), b"\r\n".join(keep) + b"\r\n\r\n")
                elif re.search(r"BODY(\.PEEK)?\[\]", W):
                    lit = ("BODY[]", raw)
                    if ".PEEK" not in W and "\\Seen" not in mm["flags"]:
                        mm["flags"].append("\\Seen")
                if lit:
                    self.send(("* %d FETCH (%s %s {%d}\r\n" % (seq, " ".join(items), lit[0], len(lit[1]))).encode() + lit[1] + b")\r\n")
                else:
                    self.send("* %d FETCH (%s)\r\n" % (seq, " ".join(items)))
            st.save()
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
            for mm in sel:
                st.add(dest, base64.b64decode(mm["raw"]), [x for x in mm["flags"] if x != "\\Deleted"], mm["date"])
            if sub == "MOVE":
                for mm in sel:
                    mm["flags"].append("\\Deleted")
                self.expunge(st, {mm["uid"] for mm in sel})
            st.save()
            self.send("%s OK %s\r\n" % (tag, sub.lower())); return
        if sub == "EXPUNGE":
            self.expunge(st, {mm["uid"] for mm in sel})
            self.send("%s OK expunge\r\n" % tag); return
        self.send("%s BAD uid %s\r\n" % (tag, sub))

    def match(self, mm, q):
        Q = q.strip()
        if Q.upper() in ("ALL", ""):
            return True
        if Q.upper() == "UNSEEN":
            return "\\Seen" not in mm["flags"]
        words = re.findall(r'"((?:[^"\\]|\\.)*)"', Q)
        raw = base64.b64decode(mm["raw"]).decode("utf-8", errors="replace").lower()
        return any(w.lower() in raw for w in words if w)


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
                self.wfile.write(b"250-fake.smtp\r\n250-AUTH PLAIN LOGIN\r\n250 8BITMIME\r\n")
            elif U.startswith("HELO"):
                self.send("250 fake.smtp")
            elif U.startswith("AUTH PLAIN"):
                p = ln.split(" ", 2)[2] if len(ln.split(" ")) > 2 else ""
                if not p:
                    self.send("334 ")
                    p = self.rfile.readline().decode().strip()
                bits = base64.b64decode(p).split(b"\0")
                authed = len(bits) == 3 and bits[1].decode() == srv.user and bits[2].decode() == srv.password
                self.send("235 ok" if authed else "535 5.7.8 Authentication credentials invalid")
            elif U.startswith("AUTH LOGIN"):
                self.send("334 VXNlcm5hbWU6")
                u = base64.b64decode(self.rfile.readline().strip()).decode()
                self.send("334 UGFzc3dvcmQ6")
                p = base64.b64decode(self.rfile.readline().strip()).decode()
                authed = u == srv.user and p == srv.password
                self.send("235 ok" if authed else "535 5.7.8 Authentication credentials invalid")
            elif U.startswith("MAIL FROM"):
                if not authed:
                    self.send("530 auth first"); continue
                frm, rcpt = ln[10:].strip(" <>"), []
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
                with LOCK:
                    with open(srv.store.path.parent / "outbox.jsonl", "a") as o:
                        o.write(json.dumps({"from": frm, "to": rcpt, "raw": raw.decode("utf-8", errors="replace"), "at": time.time()}) + "\n")
                    if srv.user in rcpt:
                        srv.store.add("INBOX", raw, [])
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


class TS(socketserver.ThreadingMixIn, socketserver.TCPServer):
    allow_reuse_address = True
    daemon_threads = True


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--store", required=True)
    ap.add_argument("--imap", type=int, default=1143)
    ap.add_argument("--smtp", type=int, default=1025)
    ap.add_argument("--user", default="sam@example.org")
    ap.add_argument("--password", default="app-pass-1234")
    ap.add_argument("--seed", action="store_true")
    a = ap.parse_args()
    d = Path(a.store)
    d.mkdir(parents=True, exist_ok=True)
    st = Store(d / "store.json")
    if a.seed and not (d / "store.json").exists():
        seed(st, a.user)
    servers = []
    for port, h in ((a.imap, IMAPHandler), (a.smtp, SMTPHandler)):
        s = TS(("127.0.0.1", port), h)
        s.store, s.user, s.password = st, a.user, a.password
        threading.Thread(target=s.serve_forever, daemon=True).start()
        servers.append(s)
    (d / "ready").write_text(str(os.getpid()))
    while True:
        time.sleep(3600)


if __name__ == "__main__":
    main()
