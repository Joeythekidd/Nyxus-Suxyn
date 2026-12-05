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
STORE = Path(os.path.expanduser("~/.config/nyxus/accounts.json"))
NS = {"d": "DAV:", "c": "urn:ietf:params:xml:ns:caldav", "a": "http://apple.com/ns/ical/", "cs": "http://calendarserver.org/ns/"}
SLOTS = ("azure", "teal", "violet", "green", "plum", "indigo", "gold", "accent")


# ── the store ────────────────────────────────────────────────────────────────

def load() -> list[dict]:
    try:
        d = json.loads(STORE.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return []
    return [a for a in d.get("accounts", []) if isinstance(a, dict) and a.get("id")]


def save(accts: list[dict]) -> str:
    try:
        STORE.parent.mkdir(parents=True, exist_ok=True)
        tmp = STORE.with_suffix(".tmp%d" % os.getpid())
        tmp.write_text(json.dumps({"version": 1, "accounts": accts}, indent=2) + "\n", encoding="utf-8")
        os.chmod(tmp, 0o600)
        os.replace(tmp, STORE)
        return ""
    except OSError as e:
        return "Could not save the account list (%s)." % e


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
    return "Basic " + base64.b64encode(("%s:%s" % (a["user"], pw)).encode("utf-8")).decode("ascii")


# ── CalDAV ───────────────────────────────────────────────────────────────────

class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **k):
        return None


_OPENER = urllib.request.build_opener(_NoRedirect)


class NotHttps(OSError):
    """A request (or a redirect) that would leave https: refused before anything is sent."""


def is_https(url: str) -> bool:
    return bool(re.match(r"^https://[^/\s]+", str(url or ""), re.I))


LAST_HEADERS: dict = {}


def _dav(method: str, url: str, auth: str, body: str = "", depth: str = "0", timeout: int = 20,
         ctype: str = "application/xml; charset=utf-8", extra: dict | None = None) -> tuple[int, str, str]:
    """(status, body, final url). Follows redirects by hand (urllib will not for PROPFIND/REPORT), never off https.
    The response headers of the last answer are kept in LAST_HEADERS (lower-case names)."""
    LAST_HEADERS.clear()
    for _ in range(5):
        if not is_https(url):
            raise NotHttps(url)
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
            etag = (resp.findtext(".//d:getetag", default="", namespaces=NS) or "").strip()
            cd = resp.find(".//c:calendar-data", NS)
            for m in re.finditer(r"BEGIN:VEVENT.*?END:VEVENT", (cd.text if cd is not None else "") or "", re.S):
                ev = m.group(0)
                tag = "X-NYXUS-HREF:%s\r\n" % href.replace("\r", "").replace("\n", "")
                if etag:
                    tag += "X-NYXUS-ETAG:%s\r\n" % etag.replace("\r", "").replace("\n", "")
                events.append(ev[: -len("END:VEVENT")] + tag + "END:VEVENT")
    except (ET.ParseError, ValueError):
        return None, "The server sent something unreadable."
    except NotHttps:
        return None, "The server redirected to an insecure (http) address, so nothing was sent."
    except OSError as e:
        return None, _net_problem(e)
    return "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Nyxus//CalDAV//EN\r\n" + "\r\n".join(events) + "\r\nEND:VCALENDAR\r\n", ""


def put_resource(aid: str, href: str, ics: str, etag: str = "") -> dict:
    """Write one calendar object. etag "" = it is new (If-None-Match: *, never overwrites one that exists);
    else If-Match: etag (never overwrites a change made elsewhere). -> {ok, etag} | {ok: False, status, error}."""
    if not is_https(href):
        return {"ok": False, "status": 0, "error": HTTPS_ONLY}
    auth = basic_header(aid)
    if not auth:
        return {"ok": False, "status": 0, "error": "The saved password for this account is missing. Remove the account and add it again."}
    cond = {"If-Match": etag} if etag else {"If-None-Match": "*"}
    try:
        st, _body, _u = _dav("PUT", href, auth, ics, depth=None, ctype="text/calendar; charset=utf-8", extra=cond)
    except NotHttps:
        return {"ok": False, "status": 0, "error": "The server redirected to an insecure (http) address, so nothing was sent."}
    except OSError as e:
        return {"ok": False, "status": 0, "error": _net_problem(e)}
    if st in (200, 201, 204):
        return {"ok": True, "etag": LAST_HEADERS.get("etag", "")}
    return {"ok": False, "status": st, "error": _write_problem(st)}


def delete_resource(aid: str, href: str, etag: str = "") -> dict:
    if not is_https(href):
        return {"ok": False, "status": 0, "error": HTTPS_ONLY}
    auth = basic_header(aid)
    if not auth:
        return {"ok": False, "status": 0, "error": "The saved password for this account is missing. Remove the account and add it again."}
    try:
        st, _body, _u = _dav("DELETE", href, auth, "", depth=None, extra={"If-Match": etag} if etag else {})
    except NotHttps:
        return {"ok": False, "status": 0, "error": "The server redirected to an insecure (http) address, so nothing was sent."}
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
    aid = "dav-" + uuid.uuid4().hex[:8]
    name = str(p.get("name") or "").strip() or (user + " @ " + re.sub(r"^https?://", "", server).split("/")[0])
    e = _secret_store(aid, name, pw)
    if e:
        return {"ok": False, "error": e}
    if not re.match(r"^https://", server, re.I):
        server = "https://" + server
    accts = load()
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
    accts = load()
    for a in accts:
        if a["id"] == aid:
            a["calendars"] = [{"id": d["id"], "name": d["name"], "url": d["url"]} for d in done]
    save(accts)
    if not done:
        remove(aid)
        return {"ok": False, "error": failed[0]["error"] if failed else "No calendar could be added."}
    return {"ok": True, "id": aid, "added": len(done), "failed": failed}


def remove(aid: str) -> dict:
    accts = load()
    a = next((x for x in accts if x["id"] == aid), None)
    if not a:
        return {"ok": False, "error": "That account is not there."}
    for c in a.get("calendars", []):
        if c.get("id"):
            _calio("sub-remove", c["id"])
    _secret_clear(aid)
    e = save([x for x in accts if x["id"] != aid])
    return {"ok": False, "error": e} if e else {"ok": True}


def listing() -> dict:
    return {"ok": True, "accounts": [{"id": a["id"], "kind": a.get("kind", "caldav"), "name": a.get("name", ""),
                                      "server": a.get("server", ""), "user": a.get("user", ""),
                                      "calendars": a.get("calendars", [])} for a in load()]}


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
