#!/usr/bin/env python3
"""nearby-io.py — Nearby Share for the shell (Q-034): send and receive files and links with other
devices on the same network, speaking the open LocalSend protocol v2 (so the LocalSend app on an
iPhone, Android phone or another computer sees this machine and the other way round).

    nearby-io.py daemon --dir DIR [--alias NAME] [--port N] [--http] [--no-multicast] [--state DIR]

The daemon is driven by the shell over stdio, one JSON document per line.

Commands in:  {"cmd":"accept","id":S} {"cmd":"decline","id":S} {"cmd":"scan"}
              {"cmd":"add","ip":"x.x.x.x","port":53317}                 (connect by address)
              {"cmd":"send","to":FINGERPRINT,"paths":[...]}  or  {"cmd":"send","to":FP,"text":"..."}
              {"cmd":"cancel","id":S} {"cmd":"trust","fps":[...]} {"cmd":"quit"}
Events out:   ready devices incoming progress received text sent declined cancelled failed error

What it refuses to do (each one tested):
  * It only listens while the shell has switched Nearby Share on (the shell starts and stops it).
  * Nothing is written until the person says Accept; no answer in 60 s is a Decline.
  * One incoming offer at a time (a second one is told it is blocked), never overwrites a file,
    keeps only the base name of what the sender calls a file, never writes outside --dir.
  * A sender can not talk to us with a session id or token it was not given.
"""
from __future__ import annotations

import hashlib
import http.client
import json
import mimetypes
import os
import re
import secrets
import shutil
import socket
import ssl
import struct
import subprocess
import sys
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

PROTO_VERSION = "2.0"
DEFAULT_PORT = 53317
MCAST = "224.0.0.167"
API = "/api/localsend/v2"
ASK_TIMEOUT = float(os.environ.get("NYXUS_NEARBY_ASK", "60"))
MAX_FILES = 1000
MAX_TOTAL = 64 * 1024 ** 3
DEVICE_TTL = 150
OUT_LOCK = threading.Lock()


def emit(**ev) -> None:
    with OUT_LOCK:
        sys.stdout.write(json.dumps(ev, sort_keys=True) + "\n")
        sys.stdout.flush()


def safe_name(name: str) -> str:
    """Only the base name, no control characters, never empty, never a dot-dot."""
    n = str(name or "").replace("\\", "/").split("/")[-1]
    n = re.sub(r"[\x00-\x1f\x7f]", "", n).strip().strip(".") if n.strip(".") else ""
    n = n[:180]
    return n or "file"


def unique_path(d: Path, name: str) -> Path:
    p = d / name
    if not p.exists():
        return p
    stem, suf = os.path.splitext(name)
    i = 2
    while True:
        q = d / ("%s (%d)%s" % (stem, i, suf))
        if not q.exists():
            return q
        i += 1


def human(n: int) -> str:
    v = float(n)
    for u in ("B", "KB", "MB", "GB", "TB"):
        if v < 1000 or u == "TB":
            return ("%d %s" % (v, u)) if u == "B" else ("%.1f %s" % (v, u))
        v /= 1000.0
    return "%d B" % n


# ───────────────────────────── identity ─────────────────────────────

def make_identity(state: Path, use_tls: bool):
    """(fingerprint, certfile, keyfile). TLS: a self-signed key pair, created once; the fingerprint is
    the SHA-256 of the certificate (what LocalSend peers pin). Plain http: a random persistent id."""
    state.mkdir(parents=True, exist_ok=True)
    os.chmod(state, 0o700)
    if not use_tls:
        f = state / "fingerprint"
        if not f.exists():
            f.write_text(secrets.token_hex(32))
        return f.read_text().strip(), None, None
    crt, key = state / "cert.pem", state / "key.pem"
    if not (crt.exists() and key.exists()):
        openssl = shutil.which("openssl")
        if openssl is None:
            raise RuntimeError("openssl is needed to make this device's identity")
        r = subprocess.run([openssl, "req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:prime256v1",
                            "-nodes", "-keyout", str(key), "-out", str(crt), "-days", "3650", "-subj", "/CN=Nyxus Nearby"],
                           capture_output=True, text=True)
        if r.returncode != 0:
            raise RuntimeError("could not make a certificate: " + r.stderr.strip()[:200])
        os.chmod(key, 0o600)
    der = ssl.PEM_cert_to_DER_cert(crt.read_text())
    return hashlib.sha256(der).hexdigest(), str(crt), str(key)


# ───────────────────────────── the node ─────────────────────────────

class Node:
    def __init__(self, a):
        self.dir = Path(a.dir)
        self.alias = a.alias
        self.port = a.port
        self.tls = not a.http
        self.multicast = not a.no_multicast
        self.fp, self.cert, self.key = make_identity(Path(a.state), self.tls)
        self.devices: dict[str, dict] = {}
        self.dlock = threading.Lock()
        self.trusted: set[str] = set()
        self.session = None          # the one incoming offer
        self.slock = threading.Lock()
        self.cancel_out: set[str] = set()
        self.stop = threading.Event()
        self.server = None

    def info(self) -> dict:
        return {"alias": self.alias, "version": PROTO_VERSION, "deviceModel": "Nyxus", "deviceType": "desktop",
                "fingerprint": self.fp, "port": self.port, "protocol": "https" if self.tls else "http", "download": False}

    # ---- device table ----
    def remember(self, d: dict, ip: str) -> bool:
        fp = str(d.get("fingerprint") or "")
        if not fp or fp == self.fp or not re.match(r"^[0-9a-fA-F]{8,128}$", fp):
            return False
        rec = {"fingerprint": fp, "alias": str(d.get("alias") or "Unknown")[:60], "ip": ip,
               "port": int(d.get("port") or DEFAULT_PORT), "protocol": "http" if d.get("protocol") == "http" else "https",
               "type": str(d.get("deviceType") or "desktop")[:20], "model": str(d.get("deviceModel") or "")[:40], "seen": time.time()}
        with self.dlock:
            new = fp not in self.devices
            self.devices[fp] = rec
        return new

    def device_list(self) -> list[dict]:
        now = time.time()
        with self.dlock:
            for fp in [k for k, v in self.devices.items() if now - v["seen"] > DEVICE_TTL]:
                del self.devices[fp]
            return sorted(({k: v for k, v in d.items() if k != "seen"} for d in self.devices.values()), key=lambda d: d["alias"].lower())

    def push_devices(self) -> None:
        emit(event="devices", devices=self.device_list())

    # ---- discovery ----
    def announce(self) -> None:
        if not self.multicast:
            return
        msg = dict(self.info(), announce=True)
        try:
            s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            s.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_TTL, 1)
            s.sendto(json.dumps(msg).encode(), (MCAST, DEFAULT_PORT))
            s.close()
        except OSError:
            pass

    def listen_multicast(self) -> None:
        try:
            s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            s.bind(("", DEFAULT_PORT))
            s.setsockopt(socket.IPPROTO_IP, socket.IP_ADD_MEMBERSHIP, struct.pack("4sl", socket.inet_aton(MCAST), socket.INADDR_ANY))
            s.settimeout(1.0)
        except OSError as e:
            emit(event="error", error="Discovery is not available: %s" % e)
            return
        while not self.stop.is_set():
            try:
                data, (ip, _p) = s.recvfrom(8192)
            except socket.timeout:
                continue
            except OSError:
                return
            try:
                d = json.loads(data.decode("utf-8", "replace"))
            except ValueError:
                continue
            if not isinstance(d, dict) or not d.get("announce"):
                continue
            if self.remember(d, ip):
                self.push_devices()
                threading.Thread(target=self.register_with, args=(ip, d), daemon=True).start()

    def conn(self, ip: str, port: int, proto: str, timeout=8):
        if proto == "https":
            ctx = ssl.create_default_context()
            ctx.check_hostname = False
            ctx.verify_mode = ssl.CERT_NONE        # identity is checked by fingerprint, not by a CA
            return http.client.HTTPSConnection(ip, port, timeout=timeout, context=ctx)
        return http.client.HTTPConnection(ip, port, timeout=timeout)

    def peer_fp(self, c) -> str:
        try:
            der = c.sock.getpeercert(binary_form=True)
            return hashlib.sha256(der).hexdigest() if der else ""
        except (AttributeError, ssl.SSLError, OSError):
            return ""

    def register_with(self, ip: str, d: dict) -> None:
        try:
            c = self.conn(ip, int(d.get("port") or DEFAULT_PORT), "http" if d.get("protocol") == "http" else "https", 4)
            c.request("POST", API + "/register", json.dumps(self.info()), {"Content-Type": "application/json"})
            c.getresponse().read()
            c.close()
        except (OSError, ssl.SSLError, http.client.HTTPException, ValueError):
            pass

    def add_by_address(self, ip: str, port: int) -> None:
        """Connect by address: ask the other side who it is (works where multicast does not)."""
        if not re.match(r"^[0-9.]{7,15}$", ip or "") and not re.match(r"^[0-9a-fA-F:]{3,39}$", ip or ""):
            emit(event="failed", id="add", error="That is not an address.")
            return
        for proto in ("https", "http"):
            try:
                c = self.conn(ip, port, proto, 4)
                c.request("GET", API + "/info")
                r = c.getresponse()
                body = r.read()
                fp = self.peer_fp(c) if proto == "https" else ""
                c.close()
                if r.status == 200:
                    d = json.loads(body)
                    d["protocol"] = proto
                    d["port"] = port
                    if fp:
                        d["fingerprint"] = fp
                    if self.remember(d, ip):
                        pass
                    self.push_devices()
                    return
            except (OSError, ssl.SSLError, http.client.HTTPException, ValueError):
                continue
        emit(event="failed", id="add", error="Nothing answered at %s:%d." % (ip, port))

    # ---- sending ----
    def send(self, to: str, paths: list, text: str | None, job: str) -> None:
        with self.dlock:
            dev = self.devices.get(to)
        if dev is None:
            return emit(event="failed", id=job, error="That device is not visible any more.")
        files, meta = {}, {}
        if text is not None:
            fid = uuid.uuid4().hex
            files[fid] = {"id": fid, "fileName": "message.txt", "size": len(text.encode()), "fileType": "text/plain", "preview": text}
        else:
            for p in paths:
                pp = Path(p)
                if not pp.is_file():
                    return emit(event="failed", id=job, error="%s is not a file (folders are sent as a file list in a later version)." % pp.name)
                fid = uuid.uuid4().hex
                ft = mimetypes.guess_type(pp.name)[0] or "application/octet-stream"
                files[fid] = {"id": fid, "fileName": pp.name, "size": pp.stat().st_size, "fileType": ft}
                meta[fid] = pp
        if not files:
            return emit(event="failed", id=job, error="Nothing to send.")
        total = sum(f["size"] for f in files.values())
        try:
            c = self.conn(dev["ip"], dev["port"], dev["protocol"], 70)
            c.connect()
            # pin the identity BEFORE a single byte of the offer leaves: a different device on this
            # address must never see the file names, let alone the files
            if dev["protocol"] == "https" and self.peer_fp(c) != dev["fingerprint"]:
                c.close()
                return emit(event="failed", id=job, error="This device's identity changed since it was found. Nothing was sent.")
            c.request("POST", API + "/prepare-upload", json.dumps({"info": self.info(), "files": files}), {"Content-Type": "application/json"})
            r = c.getresponse()
            body = r.read()
            c.close()
        except (OSError, ssl.SSLError, http.client.HTTPException) as e:
            return emit(event="failed", id=job, error="Could not reach %s: %s" % (dev["alias"], e))
        if r.status == 403:
            return emit(event="declined", id=job, to=dev["alias"])
        if r.status == 409:
            return emit(event="failed", id=job, error="%s is busy with another transfer." % dev["alias"])
        if r.status == 204:
            return emit(event="sent", id=job, to=dev["alias"], count=len(files), text=text is not None)
        if r.status != 200:
            return emit(event="failed", id=job, error="%s answered %d." % (dev["alias"], r.status))
        try:
            ans = json.loads(body)
            sid, tokens = ans["sessionId"], ans["files"]
        except (ValueError, KeyError, TypeError):
            return emit(event="failed", id=job, error="%s sent an answer that could not be understood." % dev["alias"])
        done = 0
        for fid, f in files.items():
            tok = tokens.get(fid)
            if tok is None:
                continue                                  # the receiver skipped this one
            if job in self.cancel_out:
                self.cancel_out.discard(job)
                self._cancel_remote(dev, sid)
                return emit(event="cancelled", id=job)
            try:
                c = self.conn(dev["ip"], dev["port"], dev["protocol"], 60)
                c.connect()
                if dev["protocol"] == "https" and self.peer_fp(c) != dev["fingerprint"]:
                    c.close()
                    return emit(event="failed", id=job, error="This device's identity changed during the transfer. It was stopped.")
                path = "%s/upload?sessionId=%s&fileId=%s&token=%s" % (API, sid, fid, tok)
                with open(meta[fid], "rb") as fh:
                    c.putrequest("POST", path)
                    c.putheader("Content-Length", str(f["size"]))
                    c.putheader("Content-Type", f["fileType"])
                    c.endheaders()
                    sent, last = 0, 0.0
                    while True:
                        chunk = fh.read(256 * 1024)
                        if not chunk:
                            break
                        c.send(chunk)
                        sent += len(chunk)
                        if time.time() - last > 0.2:
                            last = time.time()
                            emit(event="progress", id=job, dir="out", name=f["fileName"], done=done + sent, total=total)
                            if job in self.cancel_out:
                                break
                    rr = c.getresponse()
                    rr.read()
                    c.close()
                if job in self.cancel_out:
                    self.cancel_out.discard(job)
                    self._cancel_remote(dev, sid)
                    return emit(event="cancelled", id=job)
                if rr.status != 200:
                    return emit(event="failed", id=job, error="%s refused %s (%d)." % (dev["alias"], f["fileName"], rr.status))
            except (OSError, ssl.SSLError, http.client.HTTPException) as e:
                return emit(event="failed", id=job, error="The transfer broke off: %s" % e)
            done += f["size"]
        emit(event="progress", id=job, dir="out", name="", done=total, total=total)
        emit(event="sent", id=job, to=dev["alias"], count=len(files), text=False)

    def _cancel_remote(self, dev, sid) -> None:
        try:
            c = self.conn(dev["ip"], dev["port"], dev["protocol"], 4)
            c.request("POST", "%s/cancel?sessionId=%s" % (API, sid))
            c.getresponse().read()
            c.close()
        except (OSError, ssl.SSLError, http.client.HTTPException):
            pass

    # ---- receiving ----
    def decide(self, sid: str, ok: bool) -> None:
        with self.slock:
            s = self.session
            if s and s["id"] == sid and s["decision"] is None:
                s["decision"] = ok
                s["event"].set()

    def end_session(self, sid: str) -> None:
        with self.slock:
            if self.session and self.session["id"] == sid:
                self.session = None


def make_handler(node: Node):
    class H(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, *a):
            pass

        def reply(self, code, obj=None):
            body = b"" if obj is None else json.dumps(obj).encode()
            self.send_response(code)
            if body:
                self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            if body:
                self.wfile.write(body)

        def body_json(self, limit=4 * 1024 * 1024):
            n = int(self.headers.get("Content-Length") or 0)
            if n > limit:
                raise ValueError("too big")
            return json.loads(self.rfile.read(n) or b"{}")

        def do_GET(self):
            if urlparse(self.path).path == API + "/info":
                return self.reply(200, node.info())
            self.reply(404, {"message": "not found"})

        def do_POST(self):
            u = urlparse(self.path)
            q = {k: v[0] for k, v in parse_qs(u.query).items()}
            try:
                if u.path == API + "/register":
                    d = self.body_json()
                    if node.remember(d, self.client_address[0]):
                        node.push_devices()
                    return self.reply(200, node.info())
                if u.path == API + "/prepare-upload":
                    return self.prepare(self.body_json())
                if u.path == API + "/upload":
                    return self.upload(q)
                if u.path == API + "/cancel":
                    s = node.session
                    if s and s["id"] == q.get("sessionId"):
                        s["cancelled"] = True
                        s["event"].set()
                        emit(event="cancelled", id=s["id"])
                        node.end_session(s["id"])
                    return self.reply(200)
            except (ValueError, KeyError, TypeError):
                return self.reply(400, {"message": "bad request"})
            self.reply(404, {"message": "not found"})

        def prepare(self, d):
            files = d.get("files")
            sender = d.get("info") or {}
            if not isinstance(files, dict) or not files or len(files) > MAX_FILES or not isinstance(sender, dict):
                return self.reply(400, {"message": "invalid request"})
            items, total = [], 0
            for k, f in files.items():
                size = int(f.get("size") or 0)
                if size < 0:
                    return self.reply(400, {"message": "invalid size"})
                total += size
                items.append({"id": str(k)[:64], "name": safe_name(f.get("fileName")), "size": size,
                              "type": str(f.get("fileType") or "")[:100], "preview": f.get("preview") if isinstance(f.get("preview"), str) else None})
            if total > MAX_TOTAL:
                return self.reply(413, {"message": "too large"})
            text_only = all(i["preview"] and i["type"].startswith("text/") for i in items)
            who = {"alias": str(sender.get("alias") or "Unknown")[:60], "ip": self.client_address[0],
                   "fingerprint": str(sender.get("fingerprint") or "")[:128], "type": str(sender.get("deviceType") or "")[:20]}
            with node.slock:
                if node.session is not None:
                    return self.reply(409, {"message": "blocked by another session"})
                sid = uuid.uuid4().hex
                sess = {"id": sid, "event": threading.Event(), "decision": None, "items": {i["id"]: i for i in items},
                        "tokens": {}, "got": set(), "who": who, "text_only": text_only, "cancelled": False, "paths": []}
                node.session = sess
            emit(event="incoming", id=sid, **{"from": who}, files=[{k: v for k, v in i.items() if k != "preview"} for i in items],
                 total=total, text=(items[0]["preview"] if text_only and len(items) == 1 else None), kind="text" if text_only else "files")
            if who["fingerprint"] in node.trusted:
                node.decide(sid, True)
            sess["event"].wait(ASK_TIMEOUT)
            if sess["cancelled"]:
                return self.reply(499 if False else 403, {"message": "cancelled"})
            if sess["decision"] is not True:
                node.end_session(sid)
                emit(event="declined", id=sid, **{"from": who})
                return self.reply(403, {"message": "declined"})
            if text_only:
                for i in items:
                    emit(event="text", id=sid, **{"from": who}, text=i["preview"])
                node.end_session(sid)
                return self.reply(204)
            node.dir.mkdir(parents=True, exist_ok=True)
            sess["tokens"] = {i["id"]: secrets.token_urlsafe(24) for i in items}
            self.reply(200, {"sessionId": sid, "files": sess["tokens"]})

        def upload(self, q):
            s = node.session
            if not s or q.get("sessionId") != s["id"] or s["tokens"].get(q.get("fileId")) != q.get("token") or not q.get("token"):
                return self.reply(403, {"message": "invalid token or session"})
            item = s["items"][q["fileId"]]
            n = int(self.headers.get("Content-Length") or 0)
            if n != item["size"]:
                return self.reply(400, {"message": "size does not match what was offered"})
            dest = unique_path(node.dir, item["name"])
            part = dest.with_name(dest.name + ".part")
            got, last = 0, 0.0
            try:
                with open(part, "wb") as out:
                    while got < n:
                        chunk = self.rfile.read(min(256 * 1024, n - got))
                        if not chunk:
                            break
                        out.write(chunk)
                        got += len(chunk)
                        if time.time() - last > 0.2:
                            last = time.time()
                            emit(event="progress", id=s["id"], dir="in", name=item["name"], done=got, total=item["size"])
                if got != n:
                    part.unlink(missing_ok=True)
                    return self.reply(400, {"message": "cut short"})
                os.replace(part, dest)
            except OSError as e:
                part.unlink(missing_ok=True)
                emit(event="failed", id=s["id"], error="Could not save %s: %s" % (item["name"], e))
                return self.reply(500, {"message": "could not save"})
            s["got"].add(q["fileId"])
            s["paths"].append(str(dest))
            emit(event="progress", id=s["id"], dir="in", name=item["name"], done=n, total=n)
            self.reply(200)
            if len(s["got"]) == len(s["items"]):
                emit(event="received", id=s["id"], files=s["paths"], count=len(s["paths"]), **{"from": s["who"]})
                node.end_session(s["id"])

    return H


def serve(a) -> int:
    node = Node(a)
    try:
        node.server = ThreadingHTTPServer(("0.0.0.0", node.port), make_handler(node))
    except OSError as e:
        emit(event="error", error="Port %d is in use (is another sharing app running?): %s" % (node.port, e))
        return 1
    node.port = node.server.server_address[1]
    if node.tls:
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.load_cert_chain(node.cert, node.key)
        node.server.socket = ctx.wrap_socket(node.server.socket, server_side=True)
    node.server.daemon_threads = True
    threading.Thread(target=node.server.serve_forever, daemon=True).start()
    if node.multicast:
        threading.Thread(target=node.listen_multicast, daemon=True).start()
    emit(event="ready", alias=node.alias, fingerprint=node.fp, port=node.port, protocol=node.info()["protocol"], dir=str(node.dir))
    node.announce()

    def reaper():
        while not node.stop.wait(30):
            node.push_devices()
            node.announce()
    threading.Thread(target=reaper, daemon=True).start()

    for line in sys.stdin:
        try:
            c = json.loads(line)
        except ValueError:
            continue
        cmd = c.get("cmd")
        if cmd == "quit":
            break
        elif cmd == "accept":
            node.decide(str(c.get("id")), True)
        elif cmd == "decline":
            node.decide(str(c.get("id")), False)
        elif cmd == "scan":
            node.announce()
            node.push_devices()
        elif cmd == "add":
            threading.Thread(target=node.add_by_address, args=(str(c.get("ip", "")), int(c.get("port") or DEFAULT_PORT)), daemon=True).start()
        elif cmd == "trust":
            node.trusted = set(str(x) for x in c.get("fps", []))
        elif cmd == "cancel":
            node.cancel_out.add(str(c.get("id")))
            node.decide(str(c.get("id")), False)
        elif cmd == "send":
            job = str(c.get("id") or uuid.uuid4().hex[:8])
            threading.Thread(target=node.send, args=(str(c.get("to", "")), list(c.get("paths") or []), c.get("text"), job), daemon=True).start()
    node.stop.set()
    node.server.shutdown()
    return 0


def main(argv) -> int:
    import argparse
    ap = argparse.ArgumentParser(prog="nearby-io.py")
    sub = ap.add_subparsers(dest="mode", required=True)
    d = sub.add_parser("daemon")
    d.add_argument("--dir", required=True)
    d.add_argument("--alias", default=socket.gethostname())
    d.add_argument("--port", type=int, default=DEFAULT_PORT)
    d.add_argument("--http", action="store_true")
    d.add_argument("--no-multicast", action="store_true")
    d.add_argument("--state", default=str(Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local" / "state") / "nyxus" / "nearby"))
    a = ap.parse_args(argv[1:])
    try:
        return serve(a)
    except RuntimeError as e:
        emit(event="error", error=str(e))
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
