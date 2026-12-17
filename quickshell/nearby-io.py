#!/usr/bin/env python3
"""nearby-io.py — Nearby Share for the shell (Q-034): send and receive files and links with other
devices on the same network, speaking the open LocalSend protocol v2 (so the LocalSend app on an
iPhone, Android phone or another computer sees this machine and the other way round).

    nearby-io.py daemon --dir DIR [--alias NAME] [--port N] [--http] [--no-multicast] [--state DIR]

The daemon is driven by the shell over stdio, one JSON document per line.

Commands in:  {"cmd":"accept","id":S} {"cmd":"decline","id":S} {"cmd":"scan"}
              {"cmd":"add","ip":"x.x.x.x","port":53317}                 (connect by address)
              {"cmd":"send","to":FINGERPRINT,"paths":[...]}  or  {"cmd":"send","to":FP,"text":"..."}
                  + "plain_ok":true,"confirm_token":T  only after the person said yes to sending WITHOUT
                  encryption; T comes from the "confirm" event and is bound to (id, device, ip, port)
              {"cmd":"cancel","id":S} {"cmd":"trust","fps":[...]} {"cmd":"quit"}
Events out:   ready devices incoming progress received text sent declined cancelled failed error
              confirm (a send to a plain-http device waits for the person's yes; nothing has left)

What it refuses to do (each one tested):
  * It only listens while the shell has switched Nearby Share on (the shell starts and stops it).
  * Nothing is written until the person says Accept; no answer in 60 s is a Decline. EVERY offer asks,
    from every device, "trusted" or not: LocalSend v2 gives the receiver no way to authenticate the
    sender (no client certificate; a connect-back to the claimed address is defeated by a plain TCP
    relay to the real device), so "trusted" is a label the prompt shows, marked as unverified.
  * One incoming offer at a time (a second one is told it is blocked), never overwrites a file,
    keeps only the base name of what the sender calls a file, never writes outside --dir.
  * A sender can not talk to us with a session id or token it was not given; each token works once,
    and a session nobody sends anything on for a minute is closed.
  * No downgrade to plain http: a claim over http never replaces a device seen over https (verified
    or not), a fingerprint ever seen over https, proven or trusted is never sent to over http, and any
    send over http waits for the person's explicit yes ("confirm"). Over https every send pins the
    certificate to the fingerprint BEFORE a byte of the offer leaves.
  * A device entry never moves to another address on a mere claim: the new address must present the
    certificate that hashes to the fingerprint. Verification is fair: work is queued per source
    address (at most VERIFY_PER_SRC endpoints each, served round-robin by VERIFY_WORKERS threads),
    one endpoint is probed once however many claims point at it (results cached), and an address
    whose probe went nowhere is not probed again for VERIFY_BACKOFF seconds, so a flood from one or
    many addresses can not starve a real device's proof.
  * One idle or slow connection can not stop the listener (TLS handshake in the request thread, with
    timeouts), at most MAX_CONNS connections at a time and PER_IP_CONNS from one address, an idle
    socket is closed after HEAD_TIMEOUT, handshake + request head must be in within HEAD_DEADLINE in
    total (a one-byte drip does not keep a slot), new unverified devices are rate-limited and a flood
    of claims never evicts an entry (only a proven device may, or a device that keeps announcing, over an
    entry silent for EVICT_AGE; Q-034d: such a device has reserved slots, so a flood of one-shot fakes can
    not keep a real plain-http device off the list), bodies are capped, the device table is capped (and at most
    PER_IP_DEVICES entries per address) and its updates to the shell are coalesced.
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
import unicodedata
import uuid
from collections import OrderedDict, deque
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
DEVICE_TTL = float(os.environ.get("NYXUS_NEARBY_TTL", "150"))
MAX_DEVICES = 64                 # the table the shell sees; a flood of fake devices stops here
MAX_CONNS = 64                   # connections served at once; more are closed straight away
PER_IP_CONNS = 6                 # ... and from one address (one host can not take every slot)
HEAD_TIMEOUT = float(os.environ.get("NYXUS_NEARBY_HEAD_TIMEOUT", "5"))    # handshake, request line, idle keep-alive
REQ_TIMEOUT = float(os.environ.get("NYXUS_NEARBY_REQ_TIMEOUT", "20"))     # per read, once a body is flowing
PER_IP_DEVICES = 4               # device-table entries one address may hold
HTTPS_MEMORY = 4096              # fingerprints remembered as "speaks https" (never sent to over http)
VERIFY_WORKERS = 8               # certificate probes at once
VERIFY_TIMEOUT = float(os.environ.get("NYXUS_NEARBY_VERIFY_TIMEOUT", "2.5"))
VERIFY_PER_SRC = 2               # endpoints waiting for a probe, per source address
VERIFY_MAX_SRCS = 512            # source addresses waiting at once
VERIFY_CLAIMS = 4                # fingerprints one endpoint may claim while it waits
VERIFY_CACHE = 30.0              # an endpoint's certificate is known for this long
VERIFY_BACKOFF = float(os.environ.get("NYXUS_NEARBY_VERIFY_BACKOFF", "30"))   # an address whose probe went nowhere
REGISTER_OUT = 8                 # our own /register calls to announcers, at once
BODY_DEADLINE = 15.0             # a JSON body must arrive whole within this
SESSION_IDLE = float(os.environ.get("NYXUS_NEARBY_IDLE", "60"))           # accepted, but nothing arrives
REGISTER_LIMIT = 64 * 1024
NAME_BYTES = 200                 # a received file's name, in UTF-8 bytes (the file system allows 255)
HEAD_DEADLINE = float(os.environ.get("NYXUS_NEARBY_HEAD_DEADLINE", "8"))  # TOTAL: handshake + request line + headers
NEW_UNVERIFIED = 12              # new unverified devices let into the table ...
NEW_WINDOW = float(os.environ.get("NYXUS_NEARBY_NEW_WINDOW", "10"))       # ... per this many seconds (a flood waits)
NEW_RESERVED = 4                 # Q-034d: extra new-device slots per window for devices that KEEP announcing (a flood
                                 # of one-shot fake devices can not use them, so a real plain-http device gets listed)
RESERVED_MIN_AGE = float(os.environ.get("NYXUS_NEARBY_RESERVED_AGE", "2"))   # it must have announced twice, this far apart
CAND_MAX = 1024                  # announcers waiting for a reserved slot
CAND_TTL = 60.0                  # ... forgotten after this long without an announce
EVICT_AGE = float(os.environ.get("NYXUS_NEARBY_EVICT_AGE", "15"))  # a full table gives up an unverified entry silent this long
CONFIRM_TTL = 300.0              # a plain-http "Send anyway" token is good for this long, once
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


# Q-034d fix r1 (D3): a name arrives from the network and is shown beside our own " · " and status words, so the
# characters that read as that dot (or as a separator) are replaced by a space where the name is stored
_DOTLIKE = set("\u00b7\u2022\u2023\u2027\u2219\u22c5\u2024\u2043\u30fb\uff65\u0387\u16eb\u16ec\u2e31\u2e30\u25cf\u25e6\u26ac\u00a6|\u2713\u2714\u2611")  # HF1 r2: check marks are status decoration, not name


def clean_alias(name, limit: int = 60) -> str:
    """A device name or model from the network: no Unicode Format characters (category Cf: zero-width,
    interlinear annotation, direction marks, ...), no control characters, no dot / separator look-alikes,
    spaces collapsed, at most `limit` characters."""
    out = []
    for ch in str(name or ""):
        cat = unicodedata.category(ch)
        if cat in ("Cf", "Cc", "Cs", "Co", "Cn") or ch == "\u2800":
            continue
        out.append(" " if ch in _DOTLIKE or cat in ("Zl", "Zp") else ch)
    return re.sub(r"\s+", " ", "".join(out)).strip()[:limit]


def safe_name(name: str) -> str:
    """Only the base name, no control characters, never empty, never a dot-dot."""
    n = str(name or "").replace("\\", "/").split("/")[-1]
    n = BIDI.sub("", n)                          # no right-to-left tricks ("\u202egnp.exe" shows as "exe.png")
    n = re.sub("[\x00-\x1f\x7f\ud800-\udfff]", "", n).strip().strip(".") if n.strip(".") else ""
    # the cap is in BYTES (a Linux file name is at most 255 bytes, and one CJK character is 3 of them),
    # cut on a character boundary, keeping a sane extension, with room left for " (9999)"
    if len(n.encode("utf-8")) > NAME_BYTES:
        stem, suf = os.path.splitext(n)
        sb = suf.encode("utf-8")
        if not suf or len(sb) > 32:
            stem, sb = n, b""
        n = stem.encode("utf-8")[: NAME_BYTES - len(sb)].decode("utf-8", "ignore").rstrip(" .") + sb.decode("utf-8")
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
        self.https_seen: OrderedDict = OrderedDict()   # fingerprints ever claimed over https (LRU, capped)
        # fair verification: source address -> {endpoint (ip, port): {fp: claim}}, served round-robin
        self.vlock = threading.Lock()
        self.vwake = threading.Condition(self.vlock)
        self.vpending: OrderedDict = OrderedDict()
        self.vflight: set = set()         # endpoints being probed right now
        self.vcache: dict = {}            # (ip, port) -> (cert hash or "", until)
        self.vbad: dict = {}              # ip -> until: its last probe went nowhere
        self.vids: dict = {}              # ip -> (fingerprints it claimed lately, since): a real device has ONE
        self.vprobes = 0                  # probes made (tests read it through the "stats" command)
        self.reg_slots = threading.BoundedSemaphore(REGISTER_OUT)
        self.dirty = threading.Event()
        self.trusted: set[str] = set()
        self.new_unv: deque = deque()     # when new unverified devices were let in (rate limit)
        self.resv: deque = deque()        # ... and through the reserved lane (Q-034d)
        self.cand: OrderedDict = OrderedDict()   # fingerprint -> [first, last, announces] of devices the limiter turned away
        self.confirms: OrderedDict = OrderedDict()   # one-time "Send anyway" tokens -> ((job, fp, ip, port), until)
        self.clock = threading.Lock()
        self.session = None          # the one incoming offer
        self.slock = threading.Lock()
        self.cancel_out: set[str] = set()
        self.stop = threading.Event()
        self.server = None

    def info(self) -> dict:
        return {"alias": self.alias, "version": PROTO_VERSION, "deviceModel": "Nyxus", "deviceType": "desktop",
                "fingerprint": self.fp, "port": self.port, "protocol": "https" if self.tls else "http", "download": False}

    # ---- device table ----
    def speaks_https(self, fp: str) -> bool:
        """This fingerprint is known to speak https: proven, trusted, in the table over https, or ever
        claimed over https. Such a device is never sent anything over plain http."""
        with self.dlock:
            cur = self.devices.get(fp)
            return (fp in self.proven or fp in self.https_seen
                    or (cur is not None and cur["protocol"] == "https"))

    def _seen_https_locked(self, fp: str) -> None:
        self.https_seen[fp] = True
        self.https_seen.move_to_end(fp)
        while len(self.https_seen) > HTTPS_MEMORY:
            self.https_seen.popitem(last=False)

    def remember(self, d: dict, ip: str, proven: bool = False) -> bool:
        """Add or refresh a device. `proven`: the fingerprint IS the certificate hash we just saw at
        ip:port over https. Returns True when the table changed.
        - A claim over plain http never replaces a device seen over https (verified or not), and a
          fingerprint known to speak https is never entered as http at all.
        - An entry never moves (address, port, protocol) on a mere claim: the new address is queued for
          a certificate probe and only a proof moves it."""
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
        if proven:
            proto = "https"
        rec = {"fingerprint": fp, "alias": clean_alias(d.get("alias")) or "Unknown", "ip": ip, "port": port, "protocol": proto,
               "type": str(d.get("deviceType") or "desktop")[:20], "model": clean_alias(d.get("deviceModel"), 40),
               "seen": time.time(), "verified": bool(proven)}
        probe = False
        with self.dlock:
            old = self.devices.get(fp)
            if proto == "http" and (fp in self.proven or fp in self.https_seen
                                    or (old is not None and old["protocol"] == "https")):
                return False                     # a device known to speak https is never downgraded
            # (a device marked trusted that only speaks http stays LISTED, so it can be unmarked; it is
            # never sent anything: send() refuses plain http to a trusted fingerprint)
            if proto == "https":
                self._seen_https_locked(fp)
            if old is not None and not proven and (old["ip"], old["port"], old["protocol"]) != (ip, port, proto):
                # someone says this device is somewhere else now: only a proof at the new place moves it
                if proto == "https":
                    probe = True
                    rec = None
                else:
                    return False
            if rec is not None:
                if old is not None and old["verified"] and (old["ip"], old["port"], old["protocol"]) == (ip, port, proto):
                    rec["verified"] = True
                if old is None:
                    if sum(1 for v in self.devices.values() if v["ip"] == ip) >= PER_IP_DEVICES and not proven:
                        return False             # one address does not fill the table
                    room = True
                    reserved = False
                    if not proven and not self._new_unverified_ok_locked():
                        # a flood of made-up devices is let in a few at a time; but a device that keeps
                        # announcing (the same fingerprint, twice or more, a moment apart) has a reserved lane
                        # of its own, oldest first, which a flood of one-shot fakes can not fill (Q-034d)
                        reserved = self._reserved_ok_locked(fp)
                        room = reserved
                    if room and len(self.devices) >= MAX_DEVICES:
                        # only a PROVEN device (or a persistent one, and then only over an entry that has been
                        # silent for EVICT_AGE) may push an unverified one out: a flood of claims can never evict
                        # a real entry (that eviction let an attacker re-enter a device at its own address)
                        self._prune_locked(make_room=proven or reserved, min_age=0.0 if proven else EVICT_AGE)
                        room = len(self.devices) < MAX_DEVICES
                    if not room:
                        # not listed for now; an https claim still goes to the (fair) verifier, and a proof
                        # gets in whatever the flood does, so a flood can not hide a real phone
                        rec = None
                        changed = False
                        probe = proto == "https" and not proven
                if rec is not None:
                    changed = old is None or any(old.get(k) != rec[k] for k in ("alias", "ip", "port", "protocol", "verified", "type", "model"))
                    self.devices[fp] = rec
                    self.cand.pop(fp, None)      # listed now: the queue place is spent
                    if proven:
                        self.proven.add(fp)
                    if not rec["verified"] and proto == "https":
                        probe = True
            else:
                changed = False
        if probe:
            self.queue_verify(fp, ip, port, d)
        if changed:
            self.mark_devices()
        return changed

    def _new_unverified_ok_locked(self) -> bool:
        """At most NEW_UNVERIFIED new unverified entries per NEW_WINDOW seconds, from everyone together.
        A real phone or computer comes back with its next announce; a proven one is never held back."""
        now = time.time()
        while self.new_unv and now - self.new_unv[0] > NEW_WINDOW:
            self.new_unv.popleft()
        if len(self.new_unv) >= NEW_UNVERIFIED:
            return False
        self.new_unv.append(now)
        return True

    def _reserved_ok_locked(self, fp: str) -> bool:
        """Q-034d flood fairness. The window above is first come first served, so a steady flood of
        one-shot fake devices from rotating addresses takes every slot and a real plain-http device was
        never listed. A device the window turned away is remembered (by fingerprint, bounded); one that
        announces again at least RESERVED_MIN_AGE later is let in through NEW_RESERVED extra slots per
        window, the longest-announcing first. A fake that is announced once never qualifies."""
        now = time.time()
        for k in [k for k, v in list(self.cand.items())[:8] if now - v[1] > CAND_TTL]:
            del self.cand[k]
        c = self.cand.get(fp)
        if c is None or now - c[1] > CAND_TTL:
            self.cand[fp] = [now, now, 1]
            self.cand.move_to_end(fp)
            while len(self.cand) > CAND_MAX:     # one-shot announcers go first, then the oldest
                drop = next((k for k, v in self.cand.items() if v[2] == 1), next(iter(self.cand)))
                del self.cand[drop]
            return False
        c[1], c[2] = now, c[2] + 1
        if c[2] < 2 or now - c[0] < RESERVED_MIN_AGE:
            return False
        while self.resv and now - self.resv[0] > NEW_WINDOW:
            self.resv.popleft()
        left = NEW_RESERVED - len(self.resv)
        if left <= 0:
            return False
        eligible = sorted((v[0], k) for k, v in self.cand.items()
                          if v[2] >= 2 and now - v[0] >= RESERVED_MIN_AGE and now - v[1] <= CAND_TTL)
        if fp not in [k for _f, k in eligible[:left]]:
            return False
        self.resv.append(now)
        return True            # its place in the queue (self.cand) stays until it is actually listed

    def _prune_locked(self, make_room: bool = False, min_age: float = 0.0) -> None:
        now = time.time()
        for k in [k for k, v in self.devices.items() if now - v["seen"] > DEVICE_TTL]:
            del self.devices[k]
        if make_room and len(self.devices) >= MAX_DEVICES:
            # oldest unverified first, devices marked trusted last; with min_age only entries silent that long
            unv = sorted((k in self.trusted, v["seen"], k) for k, v in self.devices.items()
                         if not v["verified"] and now - v["seen"] >= min_age)
            for _t, _seen, k in unv[: len(self.devices) - MAX_DEVICES + 1]:
                del self.devices[k]

    # ---- verification: is the certificate at ip:port the one that hashes to the claimed fingerprint? ----
    def queue_verify(self, fp: str, ip: str, port: int, d: dict) -> None:
        now = time.time()
        ep = (ip, port)
        with self.vlock:
            hit = self.vcache.get(ep)
            if hit is not None and hit[1] > now:
                cached = hit[0]                   # this endpoint was probed a moment ago: no new probe
            elif self.vbad.get(ip, 0) > now:
                return                            # its last probe went nowhere; it may try again later
            else:
                cached = None
                eps = self.vpending.get(ip)
                if eps is None:
                    if len(self.vpending) >= VERIFY_MAX_SRCS:
                        return                    # very many addresses at once; each real one comes back
                    eps = self.vpending[ip] = OrderedDict()
                claims = eps.get(ep)
                if claims is None:
                    if len(eps) >= VERIFY_PER_SRC:
                        return                    # this address already waits for enough probes
                    claims = eps[ep] = {}
                if fp not in claims and len(claims) >= VERIFY_CLAIMS:
                    return
                claims[fp] = d
                ids, since = self.vids.get(ip, (set(), now))
                if now - since > 60:
                    ids, since = set(), now
                if len(ids) < 8:
                    ids.add(fp)
                self.vids[ip] = (ids, since)
                self.vwake.notify()
        if cached is not None:
            self._verdict(ep, cached, {fp: d})

    def _next_probe(self):
        """Round-robin over source addresses: the next one's oldest endpoint not being probed already.
        Addresses that claimed ONE identity lately (what a real phone or computer does) go before
        addresses that claimed many (what a flood of made-up devices looks like)."""
        for single in (True, False):
            for _ in range(len(self.vpending)):
                ip, eps = next(iter(self.vpending.items()))
                self.vpending.move_to_end(ip)
                if (len(self.vids.get(ip, ((), 0))[0]) <= 1) != single:
                    continue
                for ep in list(eps):
                    if ep not in self.vflight:
                        claims = eps.pop(ep)
                        if not eps:
                            del self.vpending[ip]
                        self.vflight.add(ep)
                        return ep, claims
        return None

    def cert_hash_at(self, ip: str, port: int, timeout: float = VERIFY_TIMEOUT) -> str:
        """The SHA-256 of the certificate whoever listens at ip:port presents over https ("" if none).
        The whole probe (connect + handshake) is bounded by `timeout`."""
        try:
            ctx = ssl.create_default_context()
            ctx.minimum_version = ssl.TLSVersion.TLSv1_2
            ctx.check_hostname = False
            ctx.verify_mode = ssl.CERT_NONE
            with socket.create_connection((ip, port), timeout=timeout) as raw:
                raw.settimeout(timeout)
                with ctx.wrap_socket(raw) as t:
                    der = t.getpeercert(binary_form=True)
            return hashlib.sha256(der).hexdigest() if der else ""
        except (OSError, ssl.SSLError, ValueError):
            return ""

    def verifier(self) -> None:
        while not self.stop.is_set():
            with self.vlock:
                job = self._next_probe()
                if job is None:
                    self.vwake.wait(1.0)
                    continue
            ep, claims = job
            got = self.cert_hash_at(*ep)
            with self.vlock:
                self.vprobes += 1
                self.vflight.discard(ep)
                self.vcache[ep] = (got, time.time() + VERIFY_CACHE)
                if not got:
                    self.vbad[ep[0]] = time.time() + VERIFY_BACKOFF
                if len(self.vcache) > 4096:
                    now = time.time()
                    self.vcache = {k: v for k, v in self.vcache.items() if v[1] > now}
                    self.vbad = {k: v for k, v in self.vbad.items() if v > now}
                    self.vids = {k: v for k, v in self.vids.items() if now - v[1] <= 60}
            self._verdict(ep, got, claims)

    def _verdict(self, ep, got: str, claims: dict) -> None:
        ip, port = ep
        for fp, d in claims.items():
            if got and got == fp:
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
            if self.remember(d, ip) and not known and self.reg_slots.acquire(blocking=False):
                # answer a new announcer with our own /register, a few at a time (a flood of
                # announces from made-up addresses must not become a flood of threads)
                threading.Thread(target=self.register_with, args=(ip, d), daemon=True).start()

    def conn(self, ip: str, port: int, proto: str, timeout=8):
        if proto == "https":
            ctx = ssl.create_default_context()
            ctx.minimum_version = ssl.TLSVersion.TLSv1_2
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
        finally:
            self.reg_slots.release()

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
    def _new_confirm(self, bind: tuple) -> str:
        tok = secrets.token_urlsafe(18)
        with self.clock:
            now = time.time()
            for k in [k for k, v in self.confirms.items() if v[1] <= now or v[0][0] == bind[0]]:
                del self.confirms[k]              # expired, or an older question for this same send
            self.confirms[tok] = (bind, now + CONFIRM_TTL)
            while len(self.confirms) > 256:
                self.confirms.popitem(last=False)
        return tok

    def _take_confirm(self, tok: str, bind: tuple):
        """(ok, moved): the token is used up either way. ok = it was given for exactly this send, this
        device, this address and port; moved = it was given for this send and device, somewhere else."""
        with self.clock:
            rec = self.confirms.pop(tok, None) if tok else None
        if rec is None or rec[1] <= time.time():
            return False, False
        return rec[0] == bind, rec[0][:2] == bind[:2] and rec[0] != bind

    def send(self, to: str, paths: list, text: str | None, job: str, plain_ok: bool = False, token: str = "") -> None:
        with self.dlock:
            dev = self.devices.get(to)
            dev = dict(dev) if dev is not None else None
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
        if dev["protocol"] != "https":
            # plain http: nothing on the wire is encrypted and nothing proves who listens there
            with self.dlock:
                known_tls = to in self.proven or to in self.https_seen
                marked = to in self.trusted
            if known_tls:
                return emit(event="failed", id=job, error="This device's identity changed since it was found. Nothing was sent.")
            if marked:
                return emit(event="failed", id=job, error="%s is marked trusted, and a trusted device is never sent anything "
                            "unencrypted. It only takes unencrypted transfers. Nothing was sent." % dev["alias"])
            # "Send anyway" counts only for the address the person was shown: a one-time token bound to
            # (this send, this device, its ip, its port). If the entry moved since, ask again.
            bind = (job, to, dev["ip"], int(dev["port"]))
            ok, moved = self._take_confirm(token, bind) if plain_ok else (False, False)
            if not ok:
                return emit(event="confirm", id=job, to=dev["alias"], fingerprint=to, ip=dev["ip"], port=int(dev["port"]),
                            token=self._new_confirm(bind), reason="moved" if moved else "plain",
                            count=len(files), text=text is not None)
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
        timeout = HEAD_TIMEOUT          # handshake, request line + headers, idle keep-alive: short

        def setup(self):
            # the TLS handshake happens HERE, in this connection's own thread and under a timeout, never
            # in accept() on the listener thread (one idle connection used to stop the whole listener).
            # The per-read timeout restarts with every byte, so a peer dripping one byte at a time would
            # never hit it: a TOTAL deadline (HEAD_DEADLINE) covers handshake + request line + headers,
            # enforced by the server's watchdog, and again for every keep-alive request after it.
            self._first = True
            self.server.head_start(self, self.request)
            self.request.settimeout(HEAD_TIMEOUT)
            if isinstance(self.request, ssl.SSLSocket):
                self.request.do_handshake()
            super().setup()

        def handle_one_request(self):
            if not self._first:
                self.server.head_start(self, self.connection)   # the next keep-alive request: a fresh deadline
            self._first = False
            super().handle_one_request()

        def parse_request(self):
            ok = super().parse_request()
            self.server.head_done(self)                         # the head is in; bodies have their own limits
            return ok

        def finish(self):
            self.server.head_done(self)
            try:
                super().finish()
            except (OSError, ssl.SSLError):
                pass

        def flowing(self, on: bool) -> None:
            """A body is flowing: a longer per-read timeout (a phone on weak Wi-Fi), back to short after."""
            try:
                self.connection.settimeout(REQ_TIMEOUT if on else HEAD_TIMEOUT)
            except OSError:
                pass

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
            self.flowing(True)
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
            self.flowing(False)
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
            claimed = str(sender.get("fingerprint") or "")[:128]
            # "verified" is always False: LocalSend v2 can not prove who is sending (see the top of the file)
            who = {"alias": clean_alias(sender.get("alias")) or "Unknown", "ip": self.client_address[0],
                   "fingerprint": claimed, "type": str(sender.get("deviceType") or "")[:20],
                   "verified": False, "trusted_label": bool(claimed) and claimed in node.trusted}
            with node.slock:
                if node.session is not None:
                    return self.reply(409, {"message": "blocked by another session"})
                sid = uuid.uuid4().hex
                sess = {"id": sid, "event": threading.Event(), "decision": None, "items": {i["id"]: i for i in items},
                        "tokens": {}, "got": set(), "failed": set(), "who": who, "text_only": text_only, "cancelled": False,
                        "paths": [], "last": time.time()}
                node.session = sess
            # EVERY offer waits for the person. There is no auto-accept, not even for a "trusted" device:
            # the claimed fingerprint is public, and a connect-back to the sender's address only proves
            # that the address can reach the real device (a dumb TCP relay passes that test). "trusted"
            # travels as a label for the prompt, never as a decision.
            emit(event="incoming", id=sid, **{"from": who}, files=[{k: v for k, v in i.items() if k != "preview"} for i in items],
                 total=total, text=(items[0]["preview"] if text_only and len(items) == 1 else None), kind="text" if text_only else "files",
                 trusted=False)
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
            self.flowing(True)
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
                self.flowing(False)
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
        self.per_ip: dict[str, int] = {}
        self.ip_lock = threading.Lock()
        self.heads: dict = {}                    # handler -> (deadline, socket) while its head is coming in
        self.hlock = threading.Lock()
        self.dog_stop = threading.Event()
        super().__init__(addr, handler)
        threading.Thread(target=self.watchdog, daemon=True).start()

    def head_start(self, h, sock) -> None:
        with self.hlock:
            self.heads[id(h)] = (time.monotonic() + HEAD_DEADLINE, sock)

    def head_done(self, h) -> None:
        with self.hlock:
            self.heads.pop(id(h), None)

    def watchdog(self) -> None:
        """A connection whose handshake + request head is not in by its deadline is shut down (its
        blocked read returns at once and the slot is freed), however slowly it drips bytes."""
        while not self.dog_stop.wait(0.25):
            now = time.monotonic()
            with self.hlock:
                late = [k for k, (dl, _s) in self.heads.items() if dl <= now]
                socks = [self.heads.pop(k)[1] for k in late]
            for sk in socks:
                try:
                    socket.socket.shutdown(sk, socket.SHUT_RDWR)   # the plain socket call, under any TLS layer
                except OSError:
                    pass

    def _take(self, ip: str) -> bool:
        with self.ip_lock:
            if self.per_ip.get(ip, 0) >= PER_IP_CONNS:
                return False
            self.per_ip[ip] = self.per_ip.get(ip, 0) + 1
            return True

    def _give(self, ip: str) -> None:
        with self.ip_lock:
            n = self.per_ip.get(ip, 0) - 1
            if n > 0:
                self.per_ip[ip] = n
            else:
                self.per_ip.pop(ip, None)

    def conn_counts(self) -> dict:
        with self.ip_lock:
            return dict(self.per_ip)

    def process_request(self, request, client_address):
        ip = client_address[0]
        if not self._take(ip):
            self.shutdown_request(request)       # this address already holds its share of slots
            return
        if not self.slots.acquire(blocking=False):
            self._give(ip)
            self.shutdown_request(request)       # full: this one is closed at once, the rest keep going
            return
        try:
            super().process_request(request, client_address)
        except BaseException:
            self.slots.release()
            self._give(ip)
            raise

    def process_request_thread(self, request, client_address):
        try:
            super().process_request_thread(request, client_address)
        finally:
            self.slots.release()
            self._give(client_address[0])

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
        ctx.minimum_version = ssl.TLSVersion.TLSv1_2
        ctx.load_cert_chain(node.cert, node.key)
        node.server.socket = ctx.wrap_socket(node.server.socket, server_side=True, do_handshake_on_connect=False)
    threading.Thread(target=node.server.serve_forever, kwargs={"poll_interval": 0.25}, daemon=True).start()
    if node.multicast:
        threading.Thread(target=node.listen_multicast, daemon=True).start()
    for fn in [node.pusher, node.session_watch] + [node.verifier] * VERIFY_WORKERS:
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
            threading.Thread(target=node.send, args=(str(c.get("to", "")), list(c.get("paths") or []), c.get("text"), job,
                                                     c.get("plain_ok") is True, str(c.get("confirm_token") or "")),
                             daemon=True).start()
        elif cmd == "stats":                     # tests: how much verification work was done
            with node.vlock:
                emit(event="stats", probes=node.vprobes, pending=sum(len(v) for v in node.vpending.values()),
                     sources=len(node.vpending), conns=node.server.conn_counts())
    # stdin closed (the shell quit or crashed) or "quit": stop listening NOW, whatever the peers do
    node.stop.set()
    node.server.dog_stop.set()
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
