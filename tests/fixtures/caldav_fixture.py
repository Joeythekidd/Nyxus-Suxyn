#!/usr/bin/env python3
"""A tiny LOCAL CalDAV + .ics feed server for Calendar tests (never a real account, never the network).

    caldav_fixture.py ROOT --port N --cert C --key K [--http-port M] [--user U --password P]

Serves HTTPS on 127.0.0.1:N (and, with --http-port, the same thing over plain http, which a Nyxus client
must refuse to send a password to). Everything lives under ROOT:
  feeds/<name>.ics            GET /feeds/<name>.ics (read-only subscriptions); /feeds/fail.ics answers 500,
                              /feeds/notcal.ics answers an HTML page, /feeds/slow.ics never answers in time
  cal/<name>/<object>.ics     the CalDAV calendars: work (events, writable), ro (events, server says 403 on
                              writes), tasks (VTODO only: not a calendar of events)
  requests.log                one line per request: scheme, method, path, "auth" when a password was sent
Discovery: PROPFIND / (or /.well-known/caldav) -> /principals/u/ -> calendar-home-set /cal/u/ -> the three.
Writes follow RFC 4791/7232: If-None-Match: * refuses to overwrite, If-Match must equal the current ETag
(412 otherwise), ETag = a hash of the stored text. Standard library only.
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import http.server
import os
import ssl
import sys
import threading
import time
from pathlib import Path
from urllib.parse import unquote, urlparse

CALS = {"work": ("Work (server)", "VEVENT", True), "ro": ("Shared (read-only)", "VEVENT", False),
        "tasks": ("Tasks", "VTODO", True)}


def etag_of(text: str) -> str:
    return '"%s"' % hashlib.sha1(text.encode("utf-8")).hexdigest()[:20]


def rd(f: Path) -> str:
    return f.read_bytes().decode("utf-8")          # bytes as stored (no newline translation: the ETag is over them)


class H(http.server.BaseHTTPRequestHandler):
    root: Path = Path(".")
    user, password = "u", "p"
    scheme = "https"
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def _log(self):
        auth = "auth" if self.headers.get("Authorization") else "-"
        with open(self.root / "requests.log", "a") as fh:
            fh.write("%s %s %s %s\n" % (self.scheme, self.command, self.path, auth))

    def _send(self, code, body="", ctype="application/xml; charset=utf-8", extra=None):
        raw = body.encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(raw)))
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(raw)

    def _body(self) -> str:
        n = int(self.headers.get("Content-Length") or 0)
        return self.rfile.read(n).decode("utf-8", "replace") if n else ""

    def _authed(self) -> bool:
        want = "Basic " + base64.b64encode(("%s:%s" % (self.user, self.password)).encode()).decode()
        if self.headers.get("Authorization") == want:
            return True
        self._send(401, "", extra={"WWW-Authenticate": 'Basic realm="fixture"'})
        return False

    # ── feeds (no sign-in) ────────────────────────────────────────────
    def do_GET(self):
        self._log()
        p = urlparse(self.path).path
        if p.startswith("/feeds/"):
            name = os.path.basename(unquote(p))
            if name == "fail.ics":
                return self._send(500, "boom", "text/plain")
            if name == "slow.ics":
                time.sleep(40)
                return self._send(200, "", "text/calendar")
            if name == "notcal.ics":
                return self._send(200, "<html><body>Not a calendar</body></html>", "text/html")
            f = self.root / "feeds" / name
            if not f.is_file():
                return self._send(404, "", "text/plain")
            return self._send(200, f.read_text(encoding="utf-8"), "text/calendar; charset=utf-8")
        if p == "/redirect-http":
            return self._send(301, "", extra={"Location": "http://127.0.0.1:1/"})
        if not self._authed():
            return
        f = self._obj(p)
        if f is None or not f.is_file():
            return self._send(404, "", "text/plain")
        t = rd(f)
        return self._send(200, t, "text/calendar; charset=utf-8", {"ETag": etag_of(t)})

    def _obj(self, p: str):
        parts = [x for x in unquote(p).split("/") if x]
        if len(parts) == 4 and parts[0] == "cal" and parts[1] == "u" and parts[2] in CALS:
            return self.root / "cal" / parts[2] / os.path.basename(parts[3])
        return None

    # ── CalDAV ────────────────────────────────────────────────────────
    def do_PROPFIND(self):
        self._log()
        self._body()
        if urlparse(self.path).path == "/redirect-http":
            return self._send(301, "", extra={"Location": "http://127.0.0.1:1/principals/u/"})
        if not self._authed():
            return
        p = urlparse(self.path).path
        if p in ("/", "/.well-known/caldav", "/dav/"):
            return self._send(207, '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:"><d:response><d:href>%s</d:href>'
                              '<d:propstat><d:prop><d:current-user-principal><d:href>/principals/u/</d:href>'
                              '</d:current-user-principal></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat>'
                              '</d:response></d:multistatus>' % p)
        if p == "/principals/u/":
            return self._send(207, '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
                              '<d:response><d:href>/principals/u/</d:href><d:propstat><d:prop><c:calendar-home-set>'
                              '<d:href>/cal/u/</d:href></c:calendar-home-set></d:prop><d:status>HTTP/1.1 200 OK</d:status>'
                              '</d:propstat></d:response></d:multistatus>')
        if p == "/cal/u/":
            rs = ['<d:response><d:href>/cal/u/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype>'
                  '</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>']
            for k, (name, comp, w) in CALS.items():
                privs = '<d:privilege><d:read/></d:privilege>' + ('<d:privilege><d:write/></d:privilege>' if w else '')
                rs.append('<d:response><d:href>/cal/u/%s/</d:href><d:propstat><d:prop><d:displayname>%s</d:displayname>'
                          '<d:resourcetype><d:collection/><c:calendar/></d:resourcetype><c:supported-calendar-component-set>'
                          '<c:comp name="%s"/></c:supported-calendar-component-set><d:current-user-privilege-set>%s'
                          '</d:current-user-privilege-set></d:prop><d:status>HTTP/1.1 200 OK</d:status>'
                          '</d:propstat></d:response>' % (k, name, comp, privs))
            return self._send(207, '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
                              + "".join(rs) + '</d:multistatus>')
        return self._send(404, "")

    def do_REPORT(self):
        self._log()
        self._body()
        if not self._authed():
            return
        parts = [x for x in urlparse(self.path).path.split("/") if x]
        if len(parts) != 3 or parts[2] not in CALS:
            return self._send(404, "")
        d = self.root / "cal" / parts[2]
        rs = []
        for f in sorted(d.glob("*.ics")) if d.is_dir() else []:
            t = rd(f)
            esc = t.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
            rs.append('<d:response><d:href>/cal/u/%s/%s</d:href><d:propstat><d:prop><d:getetag>%s</d:getetag>'
                      '<c:calendar-data>%s</c:calendar-data></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat>'
                      '</d:response>' % (parts[2], f.name, etag_of(t), esc))
        return self._send(207, '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
                          + "".join(rs) + '</d:multistatus>')

    def do_PUT(self):
        self._log()
        body = self._body()
        if not self._authed():
            return
        f = self._obj(urlparse(self.path).path)
        if f is None:
            return self._send(404, "")
        if not CALS[f.parent.name][2]:
            return self._send(403, "")
        cur = rd(f) if f.is_file() else None
        if self.headers.get("If-None-Match") == "*" and cur is not None:
            return self._send(412, "")
        im = self.headers.get("If-Match")
        if im and (cur is None or im != etag_of(cur)):
            return self._send(412, "")
        if "BEGIN:VCALENDAR" not in body:
            return self._send(400, "")
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_bytes(body.encode("utf-8"))
        return self._send(201 if cur is None else 204, "", extra={"ETag": etag_of(body)})

    def do_DELETE(self):
        self._log()
        if not self._authed():
            return
        f = self._obj(urlparse(self.path).path)
        if f is None or not f.is_file():
            return self._send(404, "")
        if not CALS[f.parent.name][2]:
            return self._send(403, "")
        im = self.headers.get("If-Match")
        if im and im != etag_of(rd(f)):
            return self._send(412, "")
        f.unlink()
        return self._send(204, "")


def serve(root: str, port: int, cert: str, key: str, http_port: int = 0, user: str = "u", password: str = "p"):
    H.root, H.user, H.password = Path(root), user, password
    for k in CALS:
        (H.root / "cal" / k).mkdir(parents=True, exist_ok=True)
    (H.root / "feeds").mkdir(parents=True, exist_ok=True)
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", port), H)
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(cert, key)
    srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
    servers = [srv]
    if http_port:
        Hp = type("Hp", (H,), {"scheme": "http"})
        servers.append(http.server.ThreadingHTTPServer(("127.0.0.1", http_port), Hp))
    for s in servers:
        threading.Thread(target=s.serve_forever, daemon=True).start()
    return servers


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("root")
    ap.add_argument("--port", type=int, required=True)
    ap.add_argument("--http-port", type=int, default=0)
    ap.add_argument("--cert", required=True)
    ap.add_argument("--key", required=True)
    ap.add_argument("--user", default="u")
    ap.add_argument("--password", default="p")
    a = ap.parse_args()
    serve(a.root, a.port, a.cert, a.key, a.http_port, a.user, a.password)
    print("ready", flush=True)
    try:
        while True:
            time.sleep(3600)
    except KeyboardInterrupt:
        sys.exit(0)
