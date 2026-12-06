#!/usr/bin/env python3
"""Calendar security tests (APP-calendar fix round): the CalDAV password never leaves the server it was given
for, and nothing a server or a feed sends can steer where this computer writes.

  D1  a redirect to another scheme / host / port is refused before anything (or any password) is sent there;
      a redirect on the same origin still works.
  D2  every X-NYXUS-* line a server or a feed sends is removed before parsing (plain, lower case, with params,
      folded, hidden behind a bare CR); a REPORT answer about anything outside the calendar collection is
      ignored (another origin, "..", %2F.., the collection itself); PUT/DELETE refuse any URL outside the
      account's calendar collections.
  HF1 a subscription is https only: http://, file:// and an https -> http redirect are refused.
  HF2 the dead Authorization lookup for plain feeds is gone.
  HF3 the account list's temporary file is 0600 from the moment it is created.

    HOME=<empty scratch dir> PATH=<sealed stub dir> SSL_CERT_FILE=<dir>/ca.pem \\
        python3 test_calendar_security.py <worktree> <cert dir from tests/fixtures/mkcert.sh>

Loopback only (run it in a network namespace); the "evil" server is a second local https server.
"""
import base64
import glob
import http.server
import json
import os
import shutil
import socket
import ssl
import subprocess
import sys
import tempfile
import threading
import time

WT, CERTS = sys.argv[1], sys.argv[2]
HOME = os.environ["HOME"]
assert "/scratch/" in HOME, "refusing to run outside a scratch HOME"
assert "/usr/bin" not in os.environ.get("PATH", "").split(":"), "PATH must be sealed (stub dir only)"
sys.path.insert(0, os.path.join(WT, "tests", "fixtures"))
sys.path.insert(0, WT)
import caldav_fixture as fx  # noqa: E402

PW = "S3c-test-pw"
fails = 0


def check(name, cond, extra=""):
    global fails
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)[:500]) if (extra != "" and not cond) else ""))
    if not cond:
        fails += 1


def free_port():
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    p = s.getsockname()[1]
    s.close()
    return p


def fresh_home():
    for x in (".config", ".local", ".fake-keyring.json"):
        p = os.path.join(HOME, x)
        if os.path.isdir(p):
            shutil.rmtree(p)
        elif os.path.exists(p):
            os.unlink(p)
    os.makedirs(os.path.join(HOME, ".config/nyxus"), exist_ok=True)


def run(script, *a, stdin=None):
    r = subprocess.run([sys.executable, os.path.join(WT, script), *a], capture_output=True, text=True, input=stdin,
                       env=dict(os.environ, PYTHONDONTWRITEBYTECODE="1"), cwd=WT, timeout=120)
    try:
        return json.loads(r.stdout)
    except ValueError:
        return {"ok": False, "raw": r.stdout, "stderr": r.stderr[-800:]}


def io(*a):
    return run("calendar-io.py", *a)


def acc(op, p):
    return run("nyxus_accounts.py", op, stdin=json.dumps(p))


def ctx():
    c = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    c.load_cert_chain(os.path.join(CERTS, "server.pem"), os.path.join(CERTS, "server.key"))
    return c


# ── the evil server (another origin): logs every request and whether it carried a password ──────────────
EVIL = []


class Evil(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def _any(self):
        n = int(self.headers.get("Content-Length") or 0)
        if n:
            self.rfile.read(n)
        EVIL.append((self.command, self.path, self.headers.get("Authorization") or ""))
        self.send_response(201)
        self.send_header("Content-Length", "0")
        self.end_headers()
    do_GET = do_PUT = do_DELETE = do_PROPFIND = do_REPORT = _any


# ── the account's server, with hostile extras ─────────────────────────────────────────────────────────
MODE = {"report": None}
SEEN = []          # (Host header, method, path, carried a password)


class F(fx.H):
    def _log(self):
        SEEN.append((self.headers.get("Host") or "", self.command, self.path, bool(self.headers.get("Authorization"))))
        super()._log()

    def do_PROPFIND(self):
        p = self.path
        if p.startswith("/xport/"):                     # other port on the same host
            self._log(); self._body()
            return self._send(301, "", extra={"Location": "https://127.0.0.1:%d/stolen/" % EVIL_PORT})
        if p.startswith("/xhost/"):                     # same port, other host name (localhost): this very server
            self._log(); self._body()
            return self._send(302, "", extra={"Location": "https://localhost:%d/" % PORT})
        if p.startswith("/same/"):                      # the same origin: followed
            self._log(); self._body()
            return self._send(301, "", extra={"Location": "/"})
        return super().do_PROPFIND()

    def do_REPORT(self):
        if MODE["report"] == "xredir":
            self._log(); self._body()
            return self._send(307, "", extra={"Location": "https://127.0.0.1:%d/stolen-report/" % EVIL_PORT})
        if MODE["report"] is not None:
            self._log(); self._body()
            if not self._authed():
                return
            return self._send(207, MODE["report"])
        return super().do_REPORT()

    def do_PUT(self):
        if self.path.endswith("/redir-x.ics"):
            self._log(); self._body()
            return self._send(307, "", extra={"Location": "https://127.0.0.1:%d/stolen-put.ics" % EVIL_PORT})
        if self.path.endswith("/redir-http.ics"):
            self._log(); self._body()
            return self._send(307, "", extra={"Location": "http://127.0.0.1:%d/cal/u/work/x.ics" % HPORT})
        return super().do_PUT()

    def do_GET(self):
        if self.path == "/feeds/tohttp.ics":
            self._log()
            return self._send(302, "", extra={"Location": "http://127.0.0.1:%d/feeds/team.ics" % HPORT})
        if self.path == "/feeds/tohttps.ics":
            self._log()
            return self._send(302, "", extra={"Location": "/feeds/team.ics"})
        return super().do_GET()


PORT, EVIL_PORT, HPORT = free_port(), free_port(), free_port()
SRV = tempfile.mkdtemp(dir=HOME)
F.root, F.user, F.password = fx.Path(SRV), "u", PW
for k in fx.CALS:
    (F.root / "cal" / k).mkdir(parents=True, exist_ok=True)
(F.root / "feeds").mkdir(parents=True, exist_ok=True)
s1 = http.server.ThreadingHTTPServer(("127.0.0.1", PORT), F)
s1.socket = ctx().wrap_socket(s1.socket, server_side=True)
s2 = http.server.ThreadingHTTPServer(("127.0.0.1", EVIL_PORT), Evil)
s2.socket = ctx().wrap_socket(s2.socket, server_side=True)
Hp = type("Hp", (F,), {"scheme": "http"})
s3 = http.server.ThreadingHTTPServer(("127.0.0.1", HPORT), Hp)
for s in (s1, s2, s3):
    threading.Thread(target=s.serve_forever, daemon=True).start()
base, evil, hbase = "https://127.0.0.1:%d" % PORT, "https://127.0.0.1:%d" % EVIL_PORT, "http://127.0.0.1:%d" % HPORT
time.sleep(0.3)


def leaked():
    return [x for x in EVIL if x[2]]


def write(rel, text):
    p = os.path.join(SRV, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", newline="") as f:
        f.write(text)


def vcal(uid, title, extra="", day="20261210"):
    return ("BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//x//x//EN\r\nBEGIN:VEVENT\r\nUID:%s\r\nDTSTAMP:20261201T000000Z\r\n"
            "DTSTART:%sT100000Z\r\nDTEND:%sT110000Z\r\nSUMMARY:%s\r\n%sEND:VEVENT\r\nEND:VCALENDAR\r\n" % (uid, day, day, title, extra))


# ── in-process units: origin / inside / strip_private ─────────────────────────────────────────────────
import nyxus_accounts as A  # noqa: E402

coll = base + "/cal/u/work/"
check("unit: same origin = same scheme, host, port", A.same_origin(base + "/a", base + "/b/c"))
check("unit: other port is another origin", not A.same_origin(base + "/a", evil + "/a"))
check("unit: other host name is another origin", not A.same_origin(base + "/a", "https://localhost:%d/a" % PORT))
check("unit: http vs https is another origin", not A.same_origin(base + "/a", "http://127.0.0.1:%d/a" % PORT))
check("unit: user:password@ is never an origin", A.origin("https://u:p@127.0.0.1:%d/" % PORT) is None)
for good in (coll + "x.ics", coll + "sub/x.ics", coll + "a%20b.ics"):
    check("unit: inside the collection: " + good[len(base):], A.inside(good, coll))
for bad in (evil + "/cal/u/work/x.ics", "https://localhost:%d/cal/u/work/x.ics" % PORT, coll, coll.rstrip("/"),
            base + "/cal/u/work/../ro/x.ics", base + "/cal/u/work/%2e%2e/ro/x.ics", base + "/cal/u/work%2F..%2Fro/x.ics",
            base + "/cal/u/workX/x.ics", base + "/cal/u/ro/x.ics", "https://u@127.0.0.1:%d/cal/u/work/x.ics" % PORT,
            "http://127.0.0.1:%d/cal/u/work/x.ics" % PORT, coll + "x.ics#frag", coll + "./x.ics", base + ":99999/cal/u/work/x"):
    check("unit: NOT inside: " + bad.replace(base, "BASE").replace(evil, "EVIL"), not A.inside(bad, coll))

hostile = ("BEGIN:VEVENT\r\nUID:a\r\nX-NYXUS-HREF:EVIL1\r\nx-nyxus-href;VALUE=URI:EVIL2\r\nX-NYX\r\n US-HREF:EVIL3\r\n"
           "SUMMARY:s\rX-NYXUS-ETAG:EVIL4\r\nX-NYXUS-CALENDAR:EVIL5\r\nX-NYXUS-HREF:EVIL6\r\n\tcontinued\r\n"
           "X-NYXUS-INVITEE;CN=\"Ann\":no-address\r\nEND:VEVENT\r\n")
st = A.strip_private(hostile)
check("unit: strip_private removes plain, lower-case, param, folded, bare-CR and continued X-NYXUS-* lines",
      "EVIL" not in st and "continued" not in st, st)
check("unit: strip_private keeps the event and an invitee without address", "SUMMARY:s" in st and "UID:a" in st
      and "X-NYXUS-INVITEE;CN=\"Ann\":no-address" in st, st)

# ── D1: discover ───────────────────────────────────────────────────────────────────────────────────────
fresh_home()
EVIL.clear()
r = acc("discover", {"server": base + "/xport/", "user": "u", "password": PW})
check("D1 redirect to another port: refused in words", not r.get("ok") and "different server" in r.get("error", ""), r)
check("D1 redirect to another port: the other server got nothing", not EVIL, EVIL)
SEEN.clear()
r = acc("discover", {"server": base + "/xhost/", "user": "u", "password": PW})
check("D1 redirect to another host name: refused", not r.get("ok") and "different server" in r.get("error", ""), r)
check("D1 redirect to another host name: no request under that name at all",
      not [x for x in SEEN if x[0].startswith("localhost")], SEEN)
r = acc("discover", {"server": base + "/same/", "user": "u", "password": PW})
check("D1 a redirect on the same origin is still followed (discover works)", r.get("ok") and len(r.get("calendars", [])) == 2, r)

# ── account (work + ro) ────────────────────────────────────────────────────────────────────────────────
r = acc("add", {"server": base + "/", "user": "u", "password": PW, "calendars": r.get("calendars", [])})
check("account added", r.get("ok"), r)
aid = r.get("id", "")
W = next(c for c in io("calendars")["calendars"] if c["name"].startswith("Work"))
check("the account's collections are its calendars", sorted(A.collections(aid)) == sorted([base + "/cal/u/work/", base + "/cal/u/ro/"]),
      A.collections(aid))


def store_items(cid):
    p = glob.glob(os.path.join(HOME, ".local/state/nyxus/calendar-subs", "*.json"))
    p = [x for x in p if os.path.basename(x).startswith(cid.replace(":", "_"))]
    return json.load(open(p[0]))["items"] if p else []


def rows(title):
    return [e for e in io("range", "2026-12-01", "2026-12-31")["events"] if e.get("title") == title]


# ── D2a: X-NYXUS-* planted by someone else in a server event ────────────────────────────────────────────
plants = {
    "p1": "X-NYXUS-HREF:%s/stolen1.ics\r\n" % evil,
    "p2": "x-nyxus-href;VALUE=URI:%s/stolen2.ics\r\n" % evil,
    "p3": "X-NYX\r\n US-HREF:%s/stolen3.ics\r\n" % evil,
    "p4": "X-NYXUS-ETAG:\"forged\"\r\nX-NYXUS-HREF:%s/stolen4.ics\r\n" % evil,
}
for k, extra in plants.items():
    write("cal/work/%s.ics" % k, vcal("%s@other" % k, "Plant " + k, extra))
r = io("sub-refresh", "all")
items = {i["title"]: i for i in store_items(W["id"])}
for k in plants:
    it = items.get("Plant " + k) or {}
    check("D2a planted %s: stored href is the server's own resource" % k,
          it.get("href") == base + "/cal/u/work/%s.ics" % k, it.get("href"))
check("D2a a forged X-NYXUS-ETAG never wins", (items.get("Plant p4") or {}).get("etag", "") not in ("", '"forged"'), items.get("Plant p4"))
EVIL.clear()
for k in plants:
    ev = rows("Plant " + k)
    r = io("save", json.dumps({"id": ev[0]["id"], "title": "Plant %s edited" % k})) if ev else {"ok": False, "why": "not shown"}
    check("D2a edit of planted %s saves to the real server" % k, r.get("ok") and "Plant %s edited" % k in open(
        os.path.join(SRV, "cal/work/%s.ics" % k), newline="").read(), r)
for k in plants:
    ev = rows("Plant %s edited" % k)
    r = io("delete", ev[0]["id"]) if ev else {"ok": False}
    check("D2a delete of planted %s removes the real server copy" % k, r.get("ok") and not os.path.exists(
        os.path.join(SRV, "cal/work/%s.ics" % k)), r)
check("D2a the evil origin received NOTHING (no PUT, no DELETE, no password)", not EVIL, EVIL)

# ── D2a for feeds: a plain subscription cannot set X-NYXUS-* either ────────────────────────────────────
write("feeds/team.ics", vcal("f1@feed", "Feed one", "X-NYXUS-HREF:%s/feed.ics\r\nX-NYXUS-ETAG:x\r\n" % evil))
r = io("sub-add", json.dumps({"url": base + "/feeds/team.ics"}))
check("feed subscribed", r.get("ok"), r)
fid = (r.get("calendar") or {}).get("id", "")
fi = store_items(fid)
check("D2a a feed's X-NYXUS-HREF/ETAG are dropped (no href, no etag stored)", fi and all(not i.get("href") and not i.get("etag") for i in fi), fi)

# ── D2b: REPORT answers about things outside the collection are ignored ─────────────────────────────────
def resp(href, uid, title, raw=False):
    t = vcal(uid, title, day="20261211")
    t = t.replace("<", "&lt;") if raw else t.replace("&", "&amp;").replace("<", "&lt;")
    return ('<d:response><d:href>%s</d:href><d:propstat><d:prop><d:getetag>"e-%s"</d:getetag><c:calendar-data>%s'
            '</c:calendar-data></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>' % (href, uid, t))


bad_hrefs = [evil + "/abs.ics", "../ro/rel.ics", "/cal/u/work/../ro/dots.ics", "/cal/u/work%2F..%2Fro/enc.ics",
             "/cal/u/work/", "https://localhost:%d/cal/u/work/host.ics" % PORT, "//127.0.0.1:%d/net.ics" % EVIL_PORT]
MODE["report"] = ('<?xml version="1.0"?><d:multistatus xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
                  + "".join(resp(h, "b%d" % n, "Outside %d" % n) for n, h in enumerate(bad_hrefs))
                  + resp("/cal/u/work/good.ics", "good", "Inside good")
                  + resp("/cal/u/work/cr.ics", "cr", "Cr&#13;X-NYXUS-HREF:%s/cr.ics" % evil, raw=True) + '</d:multistatus>')
r = io("sub-refresh", W["id"])
got = {i["title"]: i for i in store_items(W["id"])}
check("D2b every answer outside the collection is ignored", not [t for t in got if t.startswith("Outside")], sorted(got))
check("D2b the answer inside the collection is kept", "Inside good" in got and got["Inside good"]["href"] == base + "/cal/u/work/good.ics",
      sorted(got))
crs = [i for t, i in got.items() if t.startswith("Cr")]
check("D2b an X-NYXUS-HREF hidden behind an XML-escaped bare CR is removed",
      crs and crs[0].get("href") == base + "/cal/u/work/cr.ics" and "NYXUS" not in crs[0]["title"], crs)
EVIL.clear()
ev = rows("Inside good")
r = io("save", json.dumps({"id": ev[0]["id"], "title": "Inside good 2"})) if ev else {"ok": False}
check("D2b editing an event of that answer sends nothing to the evil origin", not EVIL, EVIL)
MODE["report"] = "xredir"
r = io("sub-refresh", W["id"])
check("D1 a REPORT redirected to another origin is refused and the last copy kept",
      not r["results"][0]["ok"] and "different server" in r["results"][0]["error"] and r["results"][0].get("kept"), r)
check("D1 the evil origin got no REPORT", not EVIL, EVIL)
MODE["report"] = None

# ── D2c: put_resource / delete_resource only inside the account's collections ─────────────────────────
ICS = vcal("direct@x", "Direct")
EVIL.clear()
for bad in (evil + "/cal/u/work/x.ics", "https://localhost:%d/cal/u/work/x.ics" % PORT, base + "/cal/u/work/../tasks/x.ics",
            base + "/cal/u/work/%2E%2E/tasks/x.ics", base + "/cal/u/tasks/x.ics", base + "/cal/u/work/",
            "https://u@127.0.0.1:%d/cal/u/work/x.ics" % PORT, base + "/elsewhere/x.ics"):
    r1, r2 = A.put_resource(aid, bad, ICS), A.delete_resource(aid, bad)
    check("D2c PUT+DELETE refused outside the collections: " + bad.replace(base, "BASE").replace(evil, "EVIL"),
          not r1.get("ok") and not r2.get("ok") and "outside" in r1.get("error", "") and "outside" in r2.get("error", ""), (r1, r2))
r = A.put_resource("dav-other", base + "/cal/u/work/y.ics", ICS)
check("D2c another account id cannot write into this account's calendar", not r.get("ok"), r)
check("D2c nothing reached the evil origin", not EVIL, EVIL)
SEEN.clear()
r = A.put_resource(aid, base + "/cal/u/work/direct.ics", ICS)
check("D2c PUT inside the collection still works", r.get("ok") and os.path.exists(os.path.join(SRV, "cal/work/direct.ics")), r)
r = A.delete_resource(aid, base + "/cal/u/work/direct.ics")
check("D2c DELETE inside the collection still works", r.get("ok") and not os.path.exists(os.path.join(SRV, "cal/work/direct.ics")), r)
r = A.put_resource(aid, base + "/cal/u/work/redir-x.ics", ICS)
check("D1 a PUT redirected to another origin is refused", not r.get("ok") and "different server" in r.get("error", ""), r)
check("D1 ... and the evil origin got nothing", not EVIL, EVIL)
r = A.put_resource(aid, base + "/cal/u/work/redir-http.ics", ICS)
check("a PUT redirected down to http is refused, nothing over http",
      not r.get("ok") and "insecure" in r.get("error", "") and not [x for x in SEEN if x[0].endswith(":%d" % HPORT)], (r, SEEN))

# ── HF1: subscriptions are https only ──────────────────────────────────────────────────────────────────
write("feeds/team.ics", vcal("f2@feed", "Feed two"))
SEEN.clear()
r = io("sub-add", json.dumps({"url": hbase + "/feeds/team.ics"}))
check("HF1 http:// feed refused", not r.get("ok") and "https" in r.get("error", ""), r)
fpath = os.path.join(HOME, "feed.ics")
open(fpath, "w").write(vcal("f3@file", "File feed"))
r = io("sub-add", json.dumps({"url": "file://" + fpath}))
check("HF1 file:// feed refused", not r.get("ok") and "https" in r.get("error", ""), r)
r = io("sub-add", json.dumps({"url": base + "/feeds/tohttp.ics"}))
check("HF1 https -> http redirect refused", not r.get("ok") and "insecure" in r.get("error", ""), r)
check("HF1 nothing was fetched over http", not [x for x in SEEN if x[2] == "/feeds/team.ics" and x[0].endswith(":%d" % HPORT)], SEEN)
r = io("sub-add", json.dumps({"url": base + "/feeds/tohttps.ics", "name": "Redirected feed"}))
check("HF1 an https -> https redirect still works", r.get("ok") and r.get("count") == 1, r)

# ── HF2 / HF3 ──────────────────────────────────────────────────────────────────────────────────────────
check("HF2 no Authorization lookup for plain feeds left", "_auth_header" not in open(os.path.join(WT, "calendar-io.py")).read())
modes = []
real_replace = os.replace


def spy(src, dst, *a, **k):
    modes.append(oct(os.stat(src).st_mode & 0o777))
    return real_replace(src, dst, *a, **k)


old = os.umask(0)
try:
    leftover = A.STORE.with_suffix(".tmp%d" % os.getpid())
    open(leftover, "w").close()
    os.chmod(leftover, 0o644)
    os.replace = spy
    e = A.save(A.load())
finally:
    os.replace = real_replace
    os.umask(old)
check("HF3 the tmp file is 0600 before it becomes accounts.json (umask 0, a 0644 leftover)", not e and modes == ["0o600"], (e, modes))
check("HF3 accounts.json is 0600", oct(os.stat(A.STORE).st_mode & 0o777) == "0o600")

# ── the password is nowhere on disk ────────────────────────────────────────────────────────────────────
on_disk = [f for f in glob.glob(HOME + "/.config/**/*", recursive=True) + glob.glob(HOME + "/.local/**/*", recursive=True)
           if os.path.isfile(f) and PW in open(f, errors="replace").read()]
check("the password is in no file but the keyring stand-in", not on_disk, on_disk)
check("in the whole run the evil origin never saw a password", not leaked(), EVIL)

print("ALL PASS — 0 failure(s)" if not fails else "FAILED — %d failure(s)" % fails)
sys.exit(1 if fails else 0)
