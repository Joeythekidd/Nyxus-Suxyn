#!/usr/bin/env python3
"""nyxus_accounts.py - online accounts (CalDAV) for Settings > Accounts > Online accounts (audit N1).

An account is a server, a user name and a password. The password lives ONLY in the secret service
(`secret-tool`, attributes service=nyxus-account account=<id>); accounts.json holds no secret. A CalDAV
account contributes calendars: each one the person ticks becomes a subscribed calendar (calendar-io
sub-add), so it is shown beside the local ones, refreshed on the same timer, kept offline, read-only.

  nyxus_accounts.py list
  nyxus_accounts.py discover   < {"server","user","password"}              -> {"ok","calendars":[{url,name,colour}]}
  nyxus_accounts.py add        < {"server","user","password","name","calendars":[{url,name,colour}]}
  nyxus_accounts.py remove ID
Passwords travel on stdin only, never on a command line. No OAuth / cloud-provider sign-in is offered:
this is plain CalDAV (Nextcloud, Radicale, Baikal, Fastmail, iCloud app passwords ...).

HTTPS ONLY. A password is never sent in the clear: a plain http:// server is refused, and so is a redirect
that leaves https. Certificates are checked the normal way (the system's trust store).

TWO-WAY. A calendar the server lets us write (`writable` on its subscription) is edited in place: Calendar
saves an event by PUTting its resource (If-Match: the ETag we last saw, so a change made elsewhere in the
meantime is never overwritten) and deletes with DELETE (also If-Match). See put_resource / delete_resource.
"""
from __future__ import annotations

import base64
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
import uuid
import xml.etree.ElementTree as ET
from datetime import datetime, timedelta
from pathlib import Path

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))
import nyxus_safe as _safe  # noqa: E402  (a file that can not be read is never written over)

STORE = Path(os.path.expanduser("~/.config/nyxus/accounts.json"))
NS = {"d": "DAV:", "c": "urn:ietf:params:xml:ns:caldav", "a": "http://apple.com/ns/ical/", "cs": "http://calendarserver.org/ns/"}
SLOTS = ("azure", "teal", "violet", "green", "plum", "indigo", "gold", "accent")


# ── the store ────────────────────────────────────────────────────────────────

def _shape(d) -> bool:
    return isinstance(d, dict) and isinstance(d.get("accounts", []), list)


def _tidy(a) -> dict | None:
    """An account the rest of this file can work with, None when it is none."""
    if not isinstance(a, dict) or not isinstance(a.get("id"), str) or not a["id"]:
        return None
    fix = {k: "" for k in ("name", "server", "user") if not isinstance(a.get(k, ""), str)}
    cals = a.get("calendars", [])
    good = [c for c in cals if isinstance(c, dict)] if isinstance(cals, list) else []
    if good != cals:
        fix["calendars"] = good
    return {**a, **fix} if fix else a


def load(change: bool = False) -> list[dict]:
    """The accounts, by nyxus_safe's rules (T-0151): a file that can not be read stays as it is and save() refuses, a
    damaged one is set aside. `change`: it is about to be saved, so a copy is kept when entries in it will be dropped."""
    d, note = _safe.read_json(STORE, validate=_shape, look=not change)
    rows = d.get("accounts", []) if d else []
    good = [a for a in map(_tidy, rows) if a is not None]
    if change and d and (good != rows or set(d) - {"version", "accounts"}):
        note = _safe.keep_copy(STORE)
    if change and note:
        _safe.tell("Online accounts", note)
    return good


def save(accts: list[dict]) -> str:
    err = _safe.write_json(STORE, {"version": 1, "accounts": accts}, indent=2, mode=0o600, validate=_shape)
    return "The account list was not saved: " + err if err else ""


def _secret_store(aid: str, label: str, pw: str) -> str:
    try:
        r = subprocess.run(["secret-tool", "store", "--label", "Nyxus account " + label, "service", "nyxus-account", "account", aid],
                           input=pw.encode("utf-8"), capture_output=True, timeout=20)
    except (OSError, subprocess.SubprocessError):
        return "The secret service (secret-tool) is not available, so the password cannot be kept safely."
    return "" if r.returncode == 0 else "The password could not be stored in the secret service."


def _secret_get(aid: str) -> str | None:
    try:
        r = subprocess.run(["secret-tool", "lookup", "service", "nyxus-account", "account", aid], capture_output=True, timeout=20)
    except (OSError, subprocess.SubprocessError):
        return None
    return r.stdout.decode("utf-8") if r.returncode == 0 and r.stdout else None


def _secret_clear(aid: str) -> None:
    try:
        subprocess.run(["secret-tool", "clear", "service", "nyxus-account", "account", aid], capture_output=True, timeout=20)
    except (OSError, subprocess.SubprocessError):
        pass


def basic_header(aid: str) -> str | None:
    """The Authorization header for a stored account (used by calendar-io when it refreshes)."""
    a = next((x for x in load() if x["id"] == aid), None)
    pw = _secret_get(aid) if a else None
    if a is None or pw is None:
        return None
    return "Basic " + base64.b64encode(("%s:%s" % (a.get("user", ""), pw)).encode("utf-8")).decode("ascii")


# ── CalDAV ───────────────────────────────────────────────────────────────────

class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **k):
        return None


_OPENER = urllib.request.build_opener(_NoRedirect)


class NotHttps(OSError):
    """A request (or a redirect) that would leave https: refused before anything is sent."""


def is_https(url: str) -> bool:
    return bool(re.match(r"^https://[^/\s]+", str(url or ""), re.I))


class OtherOrigin(OSError):
    """A redirect to a different scheme, host or port: refused, so the password never follows it there."""
    def __init__(self, url: str):
        super().__init__(url)
        self.url = url


def origin(url: str) -> tuple[str, str, int] | None:
    """(scheme, host, port) of an absolute http(s) URL, None when it is not one (or carries a user:password@)."""
    try:
        u = urllib.parse.urlsplit(str(url or "").strip())
        if u.scheme.lower() not in ("https", "http") or not u.hostname or u.username is not None or u.password is not None:
            return None
        return (u.scheme.lower(), u.hostname.lower().rstrip("."), u.port or (443 if u.scheme.lower() == "https" else 80))
    except ValueError:                                   # a bad port number, a broken [IPv6] host
        return None


def same_origin(a: str, b: str) -> bool:
    oa = origin(a)
    return oa is not None and oa == origin(b)


def _segments(path: str) -> list[str] | None:
    """The decoded path segments, None when one of them is "." or ".." (a way out of the collection)."""
    segs = [urllib.parse.unquote(x) for x in path.split("/")]
    if any(x in (".", "..") or "/" in x or "\\" in x for x in segs):
        return None
    return segs


def inside(href: str, coll: str) -> bool:
    """True when href is a resource INSIDE the collection coll: same scheme/host/port and under its path
    (no "..", no user:password@, no fragment). The collection itself is not inside itself."""
    if not same_origin(href, coll):
        return False
    try:
        h, c = urllib.parse.urlsplit(href.strip()), urllib.parse.urlsplit(coll.strip())
    except ValueError:
        return False
    if h.fragment or h.query:
        return False
    hs, cs = _segments(h.path), _segments(c.path.rstrip("/") + "/")
    if hs is None or cs is None:
        return False
    cs = cs[:-1]                                         # the trailing "" of "/coll/"
    return len(hs) > len(cs) and hs[:len(cs)] == cs and any(hs[len(cs):])


def collections(aid: str) -> list[str]:
    """Every calendar collection URL this account owns: the ones saved with the account and the subscriptions
    made from it. A write (PUT/DELETE) with the account's password may only go inside one of these."""
    out = []
    for a in load():
        if a["id"] == aid:
            out += [str(c.get("url") or "") for c in a.get("calendars", []) if isinstance(c, dict)]
    try:
        import nyxus_calendars as cl
        out += [str(c["sub"].get("url") or "") for c in cl.load()["calendars"]
                if isinstance(c.get("sub"), dict) and c["sub"].get("account") == aid]
    except Exception:                                    # the calendar store unreadable: the account list alone
        pass
    return [u for u in dict.fromkeys(x.strip() for x in out) if is_https(u)]


OUTSIDE = "That event points outside this account's calendars, so nothing was sent to it."


def in_account(aid: str, href: str) -> bool:
    return any(inside(href, c) for c in collections(aid))


_UNFORGEABLE = re.compile(r"^X-NYXUS-(?!INVITEE[;:])", re.I)


def strip_private(text: str) -> str:
    """Server or feed text with every X-NYXUS-* property removed, BEFORE anything reads it. Those names are this
    computer's own bookkeeping (where an event lives on the server, its version, its calendar), so a server or a
    feed must never be able to set them. Works on the unfolded lines, split exactly the way parse_ics splits
    them (CRLF, LF and a bare CR), so a folded or CR-hidden name is caught too. X-NYXUS-INVITEE is kept: it is an
    invitee without an e-mail address (what this computer writes for one), read exactly like an ATTENDEE."""
    out: list[str] = []
    for ln in str(text or "").replace("\r\n", "\n").replace("\r", "\n").split("\n"):
        if ln[:1] in (" ", "\t") and out:
            out[-1] += ln[1:]
        else:
            out.append(ln)
    return "\r\n".join(ln for ln in out if not _UNFORGEABLE.match(ln))


LAST_HEADERS: dict = {}


def _dav(method: str, url: str, auth: str, body: str = "", depth: str = "0", timeout: int = 20,
         ctype: str = "application/xml; charset=utf-8", extra: dict | None = None) -> tuple[int, str, str]:
    """(status, body, final url). Follows redirects by hand (urllib will not for PROPFIND/REPORT), never off https
    and never to another origin: a redirect to a different scheme, host or port is refused (OtherOrigin) before
    anything is sent there, so the password only ever goes to the server it was given for.
    The response headers of the last answer are kept in LAST_HEADERS (lower-case names)."""
    LAST_HEADERS.clear()
    first = url
    for _ in range(5):
        if not is_https(url):
            raise NotHttps(url)
        if not same_origin(url, first):
            raise OtherOrigin(url)
        h = {"Authorization": auth, "Content-Type": ctype, "User-Agent": "Nyxus-Accounts"}
        if depth is not None:
            h["Depth"] = depth
        h.update(extra or {})
        req = urllib.request.Request(url, data=body.encode("utf-8") if body else None, method=method, headers=h)
        try:
            with _OPENER.open(req, timeout=timeout) as r:
                LAST_HEADERS.update({k.lower(): v for k, v in r.headers.items()})
                return r.status, r.read(12 * 1024 * 1024).decode("utf-8", "replace"), url
        except urllib.error.HTTPError as e:
            LAST_HEADERS.update({k.lower(): v for k, v in (e.headers or {}).items()})
            if e.code in (301, 302, 303, 307, 308) and e.headers.get("Location"):
                url = urllib.parse.urljoin(url, e.headers["Location"])
                continue
            return e.code, "", url
    return 0, "", url


def _auth(user: str, pw: str) -> str:
    return "Basic " + base64.b64encode(("%s:%s" % (user, pw)).encode("utf-8")).decode("ascii")


def _problem(status: int) -> str:
    if status in (401, 403):
        return "The server refused that user name or password."
    if status == 404:
        return "The server has no calendar service at that address."
    return "The server answered %d." % status if status else "Could not reach the server. Is this computer online?"


def _href_of(root, path: str) -> str:
    e = root.find(path, NS)
    return (e.text or "").strip() if e is not None else ""


HTTPS_ONLY = "Only secure (https://) servers can be used, so your password is never sent in the clear."


def _elsewhere(e: OtherOrigin) -> str:
    o = origin(e.url)
    where = ("%s:%d" % (o[1], o[2])) if o else "another address"
    return ("The server tried to send your sign-in on to a different server (%s), so it was stopped. "
            "If you trust that server, enter its address instead." % where)


def discover(server: str, user: str, pw: str) -> dict:
    server = server.strip()
    if re.match(r"^http://", server, re.I):
        return {"ok": False, "error": HTTPS_ONLY}
    if not re.match(r"^https://", server, re.I):
        server = "https://" + server
    auth = _auth(user, pw)
    try:
        st, body, url = _dav("PROPFIND", server, auth, '<d:propfind xmlns:d="DAV:"><d:prop><d:current-user-principal/></d:prop></d:propfind>')
        if st in (404, 405) and "/.well-known/" not in server:
            st, body, url = _dav("PROPFIND", urllib.parse.urljoin(server, "/.well-known/caldav"), auth,
                                 '<d:propfind xmlns:d="DAV:"><d:prop><d:current-user-principal/></d:prop></d:propfind>')
        if st not in (200, 207):
            return {"ok": False, "error": _problem(st)}
        principal = urllib.parse.urljoin(url, _href_of(ET.fromstring(body), ".//d:current-user-principal/d:href") or url)
        st, body, url2 = _dav("PROPFIND", principal, auth,
                              '<d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav"><d:prop><c:calendar-home-set/></d:prop></d:propfind>')
        if st not in (200, 207):
            return {"ok": False, "error": _problem(st)}
        home = urllib.parse.urljoin(url2, _href_of(ET.fromstring(body), ".//c:calendar-home-set/d:href") or url2)
        st, body, url3 = _dav("PROPFIND", home, auth,
                              '<d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav" xmlns:a="http://apple.com/ns/ical/">'
                              '<d:prop><d:displayname/><d:resourcetype/><a:calendar-color/><c:supported-calendar-component-set/>'
                              '<d:current-user-privilege-set/></d:prop></d:propfind>',
                              depth="1")
        if st not in (200, 207):
            return {"ok": False, "error": _problem(st)}
    except (ET.ParseError, ValueError):
        return {"ok": False, "error": "That address did not answer like a calendar server."}
    except NotHttps:
        return {"ok": False, "error": "The server tried to send the sign-in to an insecure (http) address, so it was stopped."}
    except OtherOrigin as e:
        return {"ok": False, "error": _elsewhere(e)}
    except OSError as e:
        return {"ok": False, "error": _net_problem(e)}
    cals = []
    for r in ET.fromstring(body).findall("d:response", NS):
        if r.find(".//d:resourcetype/c:calendar", NS) is None:
            continue
        comps = [c.get("name", "") for c in r.findall(".//c:supported-calendar-component-set/c:comp", NS)]
        if comps and "VEVENT" not in comps:
            continue                                     # a task list, not a calendar
        href = urllib.parse.urljoin(url3, _href_of(r, "d:href"))
        name = (r.findtext(".//d:displayname", default="", namespaces=NS) or "").strip() or href.rstrip("/").rsplit("/", 1)[-1]
        # RFC 3744 current-user-privilege-set: a calendar shared read-only says so before the first write is refused
        # (no privilege set at all = unknown: treat as writable; the first 403 still marks it read-only)
        privs = r.find(".//d:current-user-privilege-set", NS)
        writable = True
        if privs is not None:
            names = {p.tag.rsplit("}", 1)[-1] for p in privs.findall("d:privilege/*", NS)}
            writable = bool(names & {"all", "write", "write-content", "bind"})
        cals.append({"url": href, "name": name[:60], "colour": SLOTS[len(cals) % len(SLOTS)], "writable": writable})
    if not cals:
        return {"ok": False, "error": "Signed in, but this account has no calendars."}
    return {"ok": True, "calendars": cals}


def _net_problem(e: BaseException) -> str:
    import ssl
    r = getattr(e, "reason", e)
    if isinstance(r, ssl.SSLCertVerificationError) or isinstance(e, ssl.SSLCertVerificationError):
        return "The server's security certificate could not be verified, so nothing was sent."
    return "Could not reach the server. Is this computer online?"


def fetch_caldav(aid: str, url: str) -> tuple[str | None, str]:
    """All events of one calendar as one .ics text, or (None, a sentence). Each VEVENT carries where it lives
    on the server (X-NYXUS-HREF) and its version (X-NYXUS-ETAG), so an edit can be written back to it."""
    if not is_https(url):
        return None, HTTPS_ONLY
    auth = basic_header(aid)
    if not auth:
        return None, "The saved password for this account is missing. Remove the account and add it again."
    a, b = datetime.now() - timedelta(days=365), datetime.now() + timedelta(days=730)
    body = ('<?xml version="1.0" encoding="utf-8"?><c:calendar-query xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
            '<d:prop><d:getetag/><c:calendar-data/></d:prop><c:filter><c:comp-filter name="VCALENDAR"><c:comp-filter name="VEVENT">'
            '<c:time-range start="%s" end="%s"/></c:comp-filter></c:comp-filter></c:filter></c:calendar-query>'
            % (a.strftime("%Y%m%dT000000Z"), b.strftime("%Y%m%dT000000Z")))
    try:
        st, text, _ = _dav("REPORT", url, auth, body, depth="1", timeout=30)
        if st not in (200, 207):
            return None, _problem(st)
        events = []
        for resp in ET.fromstring(text).findall("d:response", NS):
            href = urllib.parse.urljoin(url, _href_of(resp, "d:href"))
            if not inside(href, url):                    # an answer about something outside this calendar: ignored
                continue
            etag = (resp.findtext(".//d:getetag", default="", namespaces=NS) or "").strip()
            cd = resp.find(".//c:calendar-data", NS)
            data = strip_private((cd.text if cd is not None else "") or "")   # the server can never set our X-NYXUS-*
            for m in re.finditer(r"BEGIN:VEVENT.*?END:VEVENT", data, re.S):
                ev = m.group(0)
                tag = "X-NYXUS-HREF:%s\r\n" % href.replace("\r", "").replace("\n", "")
                if etag:
                    tag += "X-NYXUS-ETAG:%s\r\n" % etag.replace("\r", "").replace("\n", "")
                events.append(ev[: -len("END:VEVENT")] + tag + "END:VEVENT")
    except (ET.ParseError, ValueError):
        return None, "The server sent something unreadable."
    except NotHttps:
        return None, "The server redirected to an insecure (http) address, so nothing was sent."
    except OtherOrigin as e:
        return None, _elsewhere(e)
    except OSError as e:
        return None, _net_problem(e)
    return "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Nyxus//CalDAV//EN\r\n" + "\r\n".join(events) + "\r\nEND:VCALENDAR\r\n", ""


def put_resource(aid: str, href: str, ics: str, etag: str = "") -> dict:
    """Write one calendar object. etag "" = it is new (If-None-Match: *, never overwrites one that exists);
    else If-Match: etag (never overwrites a change made elsewhere). -> {ok, etag} | {ok: False, status, error}."""
    if not is_https(href):
        return {"ok": False, "status": 0, "error": HTTPS_ONLY}
    if not in_account(aid, href):
        return {"ok": False, "status": 0, "error": OUTSIDE}
    auth = basic_header(aid)
    if not auth:
        return {"ok": False, "status": 0, "error": "The saved password for this account is missing. Remove the account and add it again."}
    cond = {"If-Match": etag} if etag else {"If-None-Match": "*"}
    try:
        st, _body, _u = _dav("PUT", href, auth, ics, depth=None, ctype="text/calendar; charset=utf-8", extra=cond)
    except NotHttps:
        return {"ok": False, "status": 0, "error": "The server redirected to an insecure (http) address, so nothing was sent."}
    except OtherOrigin as e:
        return {"ok": False, "status": 0, "error": _elsewhere(e)}
    except OSError as e:
        return {"ok": False, "status": 0, "error": _net_problem(e)}
    if st in (200, 201, 204):
        return {"ok": True, "etag": LAST_HEADERS.get("etag", "")}
    return {"ok": False, "status": st, "error": _write_problem(st)}


def delete_resource(aid: str, href: str, etag: str = "") -> dict:
    if not is_https(href):
        return {"ok": False, "status": 0, "error": HTTPS_ONLY}
    if not in_account(aid, href):
        return {"ok": False, "status": 0, "error": OUTSIDE}
    auth = basic_header(aid)
    if not auth:
        return {"ok": False, "status": 0, "error": "The saved password for this account is missing. Remove the account and add it again."}
    try:
        st, _body, _u = _dav("DELETE", href, auth, "", depth=None, extra={"If-Match": etag} if etag else {})
    except NotHttps:
        return {"ok": False, "status": 0, "error": "The server redirected to an insecure (http) address, so nothing was sent."}
    except OtherOrigin as e:
        return {"ok": False, "status": 0, "error": _elsewhere(e)}
    except OSError as e:
        return {"ok": False, "status": 0, "error": _net_problem(e)}
    if st in (200, 204, 404):                            # 404: already gone, which is what was asked
        return {"ok": True}
    return {"ok": False, "status": st, "error": _write_problem(st)}


def _write_problem(st: int) -> str:
    if st == 412:
        return "This event was changed on the server in the meantime. The calendar has been refreshed: look at it again and redo your change."
    if st in (401,):
        return "The server refused the saved user name or password."
    if st in (403, 405):
        return "The server does not let you change this calendar."
    if st == 507:
        return "The server is out of space."
    return _problem(st)


# ── commands ─────────────────────────────────────────────────────────────────

def _calio(*args: str) -> dict:
    r = subprocess.run([sys.executable, str(HERE / "calendar-io.py")] + list(args), capture_output=True, timeout=120)
    try:
        return json.loads(r.stdout.decode("utf-8"))
    except ValueError:
        return {"ok": False, "error": "The calendar helper did not answer."}


def add(p: dict) -> dict:
    server, user, pw = str(p.get("server", "")).strip(), str(p.get("user", "")).strip(), str(p.get("password", ""))
    chosen = [c for c in p.get("calendars", []) if isinstance(c, dict) and c.get("url")]
    if not (server and user and pw):
        return {"ok": False, "error": "Fill in the server, user name and password."}
    if re.match(r"^http://", server, re.I):
        return {"ok": False, "error": HTTPS_ONLY}
    if not chosen:
        return {"ok": False, "error": "Tick at least one calendar to add."}
    e = _safe.unreadable(STORE)
    if e:
        return {"ok": False, "error": e}                 # before the password is stored and calendars are added
    aid = "dav-" + uuid.uuid4().hex[:8]
    name = str(p.get("name") or "").strip() or (user + " @ " + re.sub(r"^https?://", "", server).split("/")[0])
    e = _secret_store(aid, name, pw)
    if e:
        return {"ok": False, "error": e}
    if not re.match(r"^https://", server, re.I):
        server = "https://" + server
    with _safe.locked(STORE):
        accts = load(change=True)
        accts.append({"id": aid, "kind": "caldav", "name": name[:60], "server": server, "user": user,
                      "added": datetime.now().isoformat(timespec="seconds"), "calendars": []})
        e = save(accts)
    if e:
        _secret_clear(aid)
        return {"ok": False, "error": e}
    done, failed = [], []
    for c in chosen:
        r = _calio("sub-add", json.dumps({"url": c["url"], "name": c.get("name", ""), "colour": c.get("colour"),
                                          "interval": 15, "account": aid, "writable": c.get("writable", True) is not False}))
        (done if r.get("ok") else failed).append({"url": c["url"], "name": c.get("name", ""), "id": (r.get("calendar") or {}).get("id", ""),
                                                  "error": r.get("error", "")})
    with _safe.locked(STORE):
        accts = load(change=True)
        for a in accts:
            if a["id"] == aid:
                a["calendars"] = [{"id": d["id"], "name": d["name"], "url": d["url"]} for d in done]
        e = save(accts)
    if e:
        _safe.tell("Online accounts", e)
    if not done:
        remove(aid)
        return {"ok": False, "error": failed[0]["error"] if failed else "No calendar could be added."}
    return {"ok": True, "id": aid, "added": len(done), "failed": failed}


def remove(aid: str) -> dict:
    with _safe.locked(STORE):
        accts = load(change=True)
        e = _safe.unreadable(STORE)
        a = next((x for x in accts if x["id"] == aid), None)
        if e or not a:
            return {"ok": False, "error": e or "That account is not there."}
        e = save([x for x in accts if x["id"] != aid])
    if e:
        return {"ok": False, "error": e}                 # nothing is half removed: its calendars and password stay too
    for c in a.get("calendars", []):
        if c.get("id"):
            _calio("sub-remove", c["id"])
    _secret_clear(aid)
    return {"ok": True}


def listing() -> dict:
    rows = load()
    why = _safe.unreadable(STORE)
    if why:
        _safe.tell("Online accounts", why)
    return {"ok": not why, "error": why, "accounts": [{"id": a["id"], "kind": a.get("kind", "caldav"), "name": a.get("name", ""),
                                      "server": a.get("server", ""), "user": a.get("user", ""),
                                      "calendars": a.get("calendars", [])} for a in rows]}


if __name__ == "__main__":
    op = sys.argv[1] if len(sys.argv) > 1 else ""
    if op == "list":
        print(json.dumps(listing()))
    elif op in ("discover", "add"):
        try:
            p = json.loads(sys.stdin.read())
        except ValueError:
            print(json.dumps({"ok": False, "error": "bad input"})); sys.exit(0)
        print(json.dumps(discover(str(p.get("server", "")), str(p.get("user", "")), str(p.get("password", ""))) if op == "discover" else add(p)))
    elif op == "remove" and len(sys.argv) > 2:
        print(json.dumps(remove(sys.argv[2])))
    else:
        print(__doc__)
