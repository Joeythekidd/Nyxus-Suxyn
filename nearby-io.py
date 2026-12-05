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
  * A sender can not talk to us with a session id or token it was not given; each token works once,
    and a session nobody sends anything on for a minute is closed.
  * "Trust this device" only skips the prompt when the sender PROVES it is that device: we connect
    back over https to the address it came from and its certificate must hash to the fingerprint it
    claims (fingerprints are public, so a claimed one alone proves nothing).
  * A device proven over https keeps its address: a later announce or /register for the same
    fingerprint from another address, another port or over plain http is ignored unless the new
    address presents the same certificate.
  * One idle or slow connection can not stop the listener (TLS handshake in the request thread, with
    timeouts), at most MAX_CONNS connections at a time, bodies are capped, the device table is capped
    and its updates to the shell are coalesced.
  * Received files are written to a fresh private temp file (O_EXCL|O_NOFOLLOW) and linked into place
    without replacing anything, so an existing "<name>.part" or a planted symlink is never touched.
"""
from __future__ import annotations

import hashlib
import http.client
import json
import mimetypes
import os
import queue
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
MAX_DEVICES = 64                 # the table the shell sees; a flood of fake devices stops here
MAX_CONNS = 32                   # connections served at once; more are closed straight away
REQ_TIMEOUT = float(os.environ.get("NYXUS_NEARBY_REQ_TIMEOUT", "20"))     # idle socket, per read
BODY_DEADLINE = 15.0             # a JSON body must arrive whole within this
SESSION_IDLE = float(os.environ.get("NYXUS_NEARBY_IDLE", "60"))           # accepted, but nothing arrives
REGISTER_LIMIT = 64 * 1024
OFFER_LIMIT = 4 * 1024 * 1024
OUT_LOCK = threading.Lock()
BIDI = re.compile("[\u200e\u200f\u202a-\u202e\u2066-\u2069]")
_UMASK = os.umask(0)
os.umask(_UMASK)
FILE_MODE = 0o666 & ~_UMASK


def emit(**ev) -> None:
    with OUT_LOCK:
        sys.stdout.write(json.dumps(ev, sort_keys=True) + "\n")
        sys.stdout.flush()


def safe_name(name: str) -> str:
    """Only the base name, no control characters, never empty, never a dot-dot."""
    n = str(name or "").replace("\\", "/").split("/")[-1]
    n = BIDI.sub("", n)                          # no right-to-left tricks ("\u202egnp.exe" shows as "exe.png")
    n = re.sub(r"[\x00-\x1f\x7f]", "", n).strip().strip(".") if n.strip(".") else ""
    n = n[:180]
    return n or "file"


def name_candidates(name: str):
    yield name
    stem, suf = os.path.splitext(name)
    for i in range(2, 10000):
        yield "%s (%d)%s" % (stem, i, suf)


def place_file(dfd: int, tmp: str, name: str) -> str:
    """Give the finished temp file its real name WITHOUT replacing anything: a hard link fails if the
    name is taken (a file, a folder or a symlink), so the next free name is tried. Returns the name."""
    for cand in name_candidates(name):
        try:
            os.link(tmp, cand, src_dir_fd=dfd, dst_dir_fd=dfd, follow_symlinks=False)
        except FileExistsError:
            continue
        except OSError:
            # a file system without hard links (some USB sticks): rename, but only onto a free name
            try:
                os.stat(cand, dir_fd=dfd, follow_symlinks=False)
                continue
            except FileNotFoundError:
                os.rename(tmp, cand, src_dir_fd=dfd, dst_dir_fd=dfd)
                return cand
        os.unlink(tmp, dir_fd=dfd)
        return cand
    raise OSError("no free name for %s" % name)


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
        self.proven: set[str] = set()     # fingerprints this daemon has seen prove themselves over https
        self.vq: queue.Queue = queue.Queue(maxsize=128)
        self.dirty = threading.Event()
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
    def remember(self, d: dict, ip: str, proven: bool = False) -> bool:
        """Add or refresh a device. `proven`: the fingerprint IS the certificate hash we just saw at
        ip:port over https. Returns True when the table changed. A device proven over https never
        moves (address, port, protocol) on a mere claim: the new address must prove the same cert."""
        if not isinstance(d, dict):
            return False
        fp = str(d.get("fingerprint") or "")
        if not fp or fp == self.fp or not re.match(r"^[0-9a-fA-F]{8,128}$", fp):
            return False
        try:
            port = int(d.get("port") or DEFAULT_PORT)
        except (TypeError, ValueError):
            return False
        if not 0 < port < 65536:
            return False
        proto = "http" if d.get("protocol") == "http" else "https"
        if proto == "http" and (fp in self.proven or fp in self.trusted):
            return False                         # a device known to speak https is never downgraded
        rec = {"fingerprint": fp, "alias": str(d.get("alias") or "Unknown")[:60], "ip": ip, "port": port, "protocol": proto,
               "type": str(d.get("deviceType") or "desktop")[:20], "model": str(d.get("deviceModel") or "")[:40],
               "seen": time.time(), "verified": bool(proven)}
        with self.dlock:
            old = self.devices.get(fp)
            if old is not None and not proven and (old["ip"], old["port"], old["protocol"]) != (ip, port, proto):
                if old["verified"]:
                    if proto == "https":
                        self.queue_verify(fp, ip, port, d)      # moved? it has to show the same certificate
                    return False
            if old is not None and old["verified"] and (old["ip"], old["port"], old["protocol"]) == (ip, port, proto):
                rec["verified"] = True
            if old is None and len(self.devices) >= MAX_DEVICES:
                self._prune_locked()
                if len(self.devices) >= MAX_DEVICES:
                    return False
            changed = old is None or any(old.get(k) != rec[k] for k in ("alias", "ip", "port", "protocol", "verified", "type", "model"))
            self.devices[fp] = rec
            if proven:
                self.proven.add(fp)
        if not rec["verified"] and proto == "https":
            self.queue_verify(fp, ip, port, d)
        if changed:
            self.mark_devices()
        return changed

    def _prune_locked(self) -> None:
        now = time.time()
        for k in [k for k, v in self.devices.items() if now - v["seen"] > DEVICE_TTL]:
            del self.devices[k]
        if len(self.devices) >= MAX_DEVICES:
            unv = sorted((v["seen"], k) for k, v in self.devices.items() if not v["verified"])
            for _seen, k in unv[: len(self.devices) - MAX_DEVICES + 1]:
                del self.devices[k]

    def queue_verify(self, fp: str, ip: str, port: int, d: dict) -> None:
        try:
            self.vq.put_nowait((fp, ip, port, d))
        except queue.Full:
            pass                                  # a flood; real devices announce again within 30 s

    def cert_hash_at(self, ip: str, port: int, timeout: float = 4.0) -> str:
        """The SHA-256 of the certificate whoever listens at ip:port presents over https ("" if none)."""
        try:
            ctx = ssl.create_default_context()
            ctx.check_hostname = False
            ctx.verify_mode = ssl.CERT_NONE
            with socket.create_connection((ip, port), timeout=timeout) as raw:
                with ctx.wrap_socket(raw) as t:
                    der = t.getpeercert(binary_form=True)
            return hashlib.sha256(der).hexdigest() if der else ""
        except (OSError, ssl.SSLError, ValueError):
            return ""

    def verifier(self) -> None:
        while not self.stop.is_set():
            try:
                fp, ip, port, d = self.vq.get(timeout=1.0)
            except queue.Empty:
                continue
            got = self.cert_hash_at(ip, port)
            if got == fp:
                self.remember(dict(d, protocol="https", port=port), ip, proven=True)
            elif got:
                with self.dlock:                  # someone else's certificate: that claim was a lie
                    cur = self.devices.get(fp)
                    if cur is not None and not cur["verified"] and (cur["ip"], cur["port"]) == (ip, port):
                        del self.devices[fp]
                        self.mark_devices()

    def device_list(self) -> list[dict]:
        now = time.time()
        with self.dlock:
            for fp in [k for k, v in self.devices.items() if now - v["seen"] > DEVICE_TTL]:
                del self.devices[fp]
            return sorted(({k: v for k, v in d.items() if k != "seen"} for d in self.devices.values()), key=lambda d: d["alias"].lower())[:MAX_DEVICES]

    def push_devices(self) -> None:
        emit(event="devices", devices=self.device_list())

    def mark_devices(self) -> None:
        self.dirty.set()

    def pusher(self) -> None:
        """Device changes reach the shell at most once a second, as one list (a flood of /register
        calls used to send the whole, growing list once per fake device)."""
        while not self.stop.is_set():
            if not self.dirty.wait(1.0):
                continue
            self.dirty.clear()
            self.push_devices()
            self.stop.wait(1.0)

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
            with self.dlock:
                known = str(d.get("fingerprint") or "") in self.devices
            if self.remember(d, ip) and not known:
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
                    if not isinstance(d, dict):
                        raise ValueError("not an object")
                    d["protocol"] = proto
                    d["port"] = port
                    if fp:
                        d["fingerprint"] = fp          # over https the fingerprint is what we SAW, not what it says
                    self.remember(d, ip, proven=bool(fp))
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
        if dev["protocol"] != "https" and (to in self.proven or to in self.trusted):
            return emit(event="failed", id=job, error="This device's identity changed since it was found. Nothing was sent.")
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

    def cancel_incoming(self, sid: str) -> bool:
        """The person pressed Cancel on a transfer that is coming in: the session ends, a running upload
        stops at its next chunk (its temp file goes), nothing more is accepted."""
        with self.slock:
            s = self.session
            if not s or s["id"] != sid or s["decision"] is not True:
                return False
            s["cancelled"] = True
            self.session = None
        emit(event="cancelled", id=sid, reason="you", count=len(s["paths"]))
        return True

    def session_watch(self) -> None:
        """An accepted session on which nothing arrives for SESSION_IDLE seconds is closed, so a sender
        that went quiet can not hold the one session slot (every later offer would get 409)."""
        while not self.stop.wait(1.0):
            with self.slock:
                s = self.session
                if not s or s["decision"] is not True or time.time() - s["last"] < SESSION_IDLE:
                    continue
                s["cancelled"] = True
                self.session = None
            emit(event="cancelled", id=s["id"], reason="idle", count=len(s["paths"]), expected=len(s["items"]),
                 files=list(s["paths"]), **{"from": s["who"]})


def make_handler(node: Node):
    class H(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"
        timeout = REQ_TIMEOUT

        def setup(self):
            # the TLS handshake happens HERE, in this connection's own thread and under a timeout, never
            # in accept() on the listener thread (one idle connection used to stop the whole listener)
            self.request.settimeout(REQ_TIMEOUT)
            if isinstance(self.request, ssl.SSLSocket):
                self.request.do_handshake()
            super().setup()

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

        def body_json(self, limit=OFFER_LIMIT):
            n = int(self.headers.get("Content-Length") or 0)
            if n < 0 or n > limit:
                self.close_connection = True
                raise ValueError("bad length")
            buf, end = bytearray(), time.time() + BODY_DEADLINE
            while len(buf) < n:
                if time.time() > end:
                    self.close_connection = True
                    raise ValueError("too slow")
                try:
                    chunk = self.rfile.read1(min(65536, n - len(buf)))
                except (TimeoutError, ConnectionError, ssl.SSLError):
                    chunk = b""
                if not chunk:
                    self.close_connection = True
                    raise ValueError("cut short")
                buf += chunk
            d = json.loads(bytes(buf) or b"{}")
            if not isinstance(d, dict):
                raise ValueError("not an object")
            return d

        def do_GET(self):
            if urlparse(self.path).path == API + "/info":
                return self.reply(200, node.info())
            self.reply(404, {"message": "not found"})

        def do_POST(self):
            u = urlparse(self.path)
            q = {k: v[0] for k, v in parse_qs(u.query).items()}
            try:
                if u.path == API + "/register":
                    d = self.body_json(REGISTER_LIMIT)
                    node.remember(d, self.client_address[0])
                    return self.reply(200, node.info())
                if u.path == API + "/prepare-upload":
                    return self.prepare(self.body_json())
                if u.path == API + "/upload":
                    return self.upload(q)
                if u.path == API + "/cancel":
                    with node.slock:
                        s = node.session
                        hit = bool(s and q.get("sessionId") and s["id"] == q.get("sessionId"))
                        if hit:
                            s["cancelled"] = True
                            node.session = None
                    if hit:
                        s["event"].set()
                        emit(event="cancelled", id=s["id"], reason="sender", count=len(s["paths"]))
                    return self.reply(200)
            except (ValueError, KeyError, TypeError, AttributeError):
                return self.reply(400, {"message": "bad request"})
            self.reply(404, {"message": "not found"})

        def prepare(self, d):
            files = d.get("files")
            sender = d.get("info") or {}
            if not isinstance(files, dict) or not files or len(files) > MAX_FILES or not isinstance(sender, dict):
                return self.reply(400, {"message": "invalid request"})
            items, total = [], 0
            for k, f in files.items():
                if not isinstance(f, dict):
                    return self.reply(400, {"message": "invalid request"})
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
                   "fingerprint": str(sender.get("fingerprint") or "")[:128], "type": str(sender.get("deviceType") or "")[:20],
                   "verified": False}
            with node.slock:
                if node.session is not None:
                    return self.reply(409, {"message": "blocked by another session"})
                sid = uuid.uuid4().hex
                sess = {"id": sid, "event": threading.Event(), "decision": None, "items": {i["id"]: i for i in items},
                        "tokens": {}, "got": set(), "failed": set(), "who": who, "text_only": text_only, "cancelled": False,
                        "paths": [], "last": time.time()}
                node.session = sess
            # Trust skips the prompt ONLY when the sender proves it holds that device's key: the claimed
            # fingerprint is public (every LocalSend device broadcasts it), so connect back over https to
            # the address this offer came from and compare the certificate there with the claim.
            auto = False
            if who["fingerprint"] in node.trusted and node.tls and sender.get("protocol") != "http":
                try:
                    back = int(sender.get("port") or DEFAULT_PORT)
                except (TypeError, ValueError):
                    back = 0
                if 0 < back < 65536 and node.cert_hash_at(self.client_address[0], back) == who["fingerprint"]:
                    who["verified"] = auto = True
            emit(event="incoming", id=sid, **{"from": who}, files=[{k: v for k, v in i.items() if k != "preview"} for i in items],
                 total=total, text=(items[0]["preview"] if text_only and len(items) == 1 else None), kind="text" if text_only else "files",
                 trusted=auto)
            if auto:
                node.decide(sid, True)
            sess["event"].wait(ASK_TIMEOUT)
            if sess["cancelled"]:
                return self.reply(403, {"message": "cancelled"})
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
            with node.slock:
                sess["tokens"] = {i["id"]: secrets.token_urlsafe(24) for i in items}
                sess["last"] = time.time()
                answer = {"sessionId": sid, "files": dict(sess["tokens"])}
            self.reply(200, answer)

        def upload(self, q):
            fid, tok = q.get("fileId"), q.get("token")
            with node.slock:
                s = node.session
                if not s or not tok or q.get("sessionId") != s["id"] or s["tokens"].get(fid) != tok:
                    return self.reply(403, {"message": "invalid token or session"})
                item = s["items"][fid]
                n = int(self.headers.get("Content-Length") or 0)
                if n != item["size"]:
                    return self.reply(400, {"message": "size does not match what was offered"})
                del s["tokens"][fid]                     # a token works ONCE: no re-upload of the same file
                s["last"] = time.time()
            try:
                dfd = os.open(node.dir, os.O_RDONLY | os.O_DIRECTORY | os.O_CLOEXEC)
            except OSError as e:
                return self.fail(s, fid, item, "Could not open %s: %s" % (node.dir, e))
            tmp = ".nearby-%s.part" % secrets.token_hex(8)
            got, last, fd = 0, 0.0, -1
            try:
                # a fresh private temp file: never an existing "<name>.part", never through a symlink
                fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC, 0o600, dir_fd=dfd)
                while got < n:
                    if s["cancelled"]:
                        break
                    try:
                        chunk = self.rfile.read1(min(256 * 1024, n - got))
                    except (TimeoutError, ConnectionError, ssl.SSLError):
                        chunk = b""                      # the sender went quiet or hung up: cut short
                    if not chunk:
                        break
                    os.write(fd, chunk)
                    got += len(chunk)
                    s["last"] = time.time()
                    if s["last"] - last > 0.2:
                        last = s["last"]
                        emit(event="progress", id=s["id"], dir="in", name=item["name"], done=got, total=item["size"])
                if got != n:
                    os.close(fd)
                    fd = -1
                    os.unlink(tmp, dir_fd=dfd)
                    self.close_connection = True
                    self.fail(s, fid, item, None)
                    return self.reply(400, {"message": "cancelled" if s["cancelled"] else "cut short"})
                os.fchmod(fd, FILE_MODE)
                os.fsync(fd)
                os.close(fd)
                fd = -1
                name = place_file(dfd, tmp, item["name"])
            except (OSError, ValueError) as e:
                if fd >= 0:
                    os.close(fd)
                try:
                    os.unlink(tmp, dir_fd=dfd)
                except OSError:
                    pass
                self.close_connection = True
                self.fail(s, fid, item, "Could not save %s: %s" % (item["name"], e))
                return self.reply(500, {"message": "could not save"})
            finally:
                os.close(dfd)
            dest = str(node.dir / name)
            with node.slock:
                s["got"].add(fid)
                s["paths"].append(dest)
            emit(event="progress", id=s["id"], dir="in", name=item["name"], done=n, total=n)
            self.reply(200)
            self.maybe_finish(s)

        def fail(self, s, fid, item, msg):
            with node.slock:
                s["failed"].add(fid)
            if msg:
                emit(event="failed", id=s["id"], error=msg)
            self.maybe_finish(s)

        def maybe_finish(self, s):
            with node.slock:
                if len(s["got"]) + len(s["failed"]) < len(s["items"]) or s.get("finished") or s["cancelled"]:
                    return
                s["finished"] = True
                if node.session is s:
                    node.session = None
            if s["paths"]:
                emit(event="received", id=s["id"], files=s["paths"], count=len(s["paths"]), expected=len(s["items"]), **{"from": s["who"]})
            else:
                emit(event="cancelled", id=s["id"], reason="broken", count=0)

    return H


class Server(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True

    def __init__(self, addr, handler):
        self.slots = threading.BoundedSemaphore(MAX_CONNS)
        super().__init__(addr, handler)

    def process_request(self, request, client_address):
        if not self.slots.acquire(blocking=False):
            self.shutdown_request(request)       # full: this one is closed at once, the rest keep going
            return
        try:
            super().process_request(request, client_address)
        except BaseException:
            self.slots.release()
            raise

    def process_request_thread(self, request, client_address):
        try:
            super().process_request_thread(request, client_address)
        finally:
            self.slots.release()

    def handle_error(self, request, client_address):
        pass                                     # a peer that hangs up or speaks nonsense is not our error


def serve(a) -> int:
    node = Node(a)
    try:
        node.server = Server(("0.0.0.0", node.port), make_handler(node))
    except OSError as e:
        emit(event="error", error="Port %d is in use (is another sharing app running?): %s" % (node.port, e))
        return 1
    node.port = node.server.server_address[1]
    if node.tls:
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.load_cert_chain(node.cert, node.key)
        node.server.socket = ctx.wrap_socket(node.server.socket, server_side=True, do_handshake_on_connect=False)
    threading.Thread(target=node.server.serve_forever, kwargs={"poll_interval": 0.25}, daemon=True).start()
    if node.multicast:
        threading.Thread(target=node.listen_multicast, daemon=True).start()
    for fn in (node.verifier, node.pusher, node.session_watch):
        threading.Thread(target=fn, daemon=True).start()
    emit(event="ready", alias=node.alias, fingerprint=node.fp, port=node.port, protocol=node.info()["protocol"], dir=str(node.dir))
    node.announce()

    def reaper():
        while not node.stop.wait(30):
            node.mark_devices()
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
            node.mark_devices()
        elif cmd == "add":
            try:
                port = int(c.get("port") or DEFAULT_PORT)
            except (TypeError, ValueError):
                port = DEFAULT_PORT
            threading.Thread(target=node.add_by_address, args=(str(c.get("ip", "")), port), daemon=True).start()
        elif cmd == "trust":
            node.trusted = set(str(x) for x in c.get("fps", []))
        elif cmd == "cancel":
            node.cancel_out.add(str(c.get("id")))
            if not node.cancel_incoming(str(c.get("id"))):
                node.decide(str(c.get("id")), False)
        elif cmd == "send":
            job = str(c.get("id") or uuid.uuid4().hex[:8])
            threading.Thread(target=node.send, args=(str(c.get("to", "")), list(c.get("paths") or []), c.get("text"), job), daemon=True).start()
    # stdin closed (the shell quit or crashed) or "quit": stop listening NOW, whatever the peers do
    node.stop.set()
    node.server.shutdown()
    node.server.server_close()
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
