"""python3 -I tests/test_nearby_hostile.py — Q-034c attacks on nearby-io.py, on loopback only.

127.0.0.0/8 all lands on the loopback device, so 127.0.0.1 is "this machine and the real phone" and
127.0.0.2 ... 127.0.0.99 are other hosts on the LAN (the attacker). Nothing leaves this machine; run it
with a sealed PATH (tests/stubs only) and, for belt and braces, inside `bwrap --unshare-net`.

  trust relay      a dumb TCP relay to the real trusted phone; must still prompt, write nothing first
  starve+downgrade 140 tar-pit claims, then an http claim for the phone; no plaintext to the attacker
  many IPs         the same flood from 60 addresses x 3 ports; the phone is still proven, no plaintext
  re-register race attacker http claim before / after / together with the phone's https claim
  expiry race      the phone's entry expires, then the attacker claims it over http
  idle sockets     /info still answers with 40 idle sockets from one host, and idle sockets are closed
"""
import importlib.util, json, os, secrets, socket, threading, time, unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent
_spec = importlib.util.spec_from_file_location("tni", HERE / "test_nearby_io.py")
tni = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(tni)
Daemon, API = tni.Daemon, tni.API
ATT = "127.0.0.2"


def https(port, src=None, timeout=10):
    import http.client, ssl
    ctx = ssl.create_default_context(); ctx.check_hostname = False; ctx.verify_mode = ssl.CERT_NONE
    return http.client.HTTPSConnection("127.0.0.1", port, timeout=timeout, context=ctx, source_address=(src, 0) if src else None)


def post(c, path, obj):
    c.request("POST", path, json.dumps(obj), {"Content-Type": "application/json"})
    r = c.getresponse()
    return r.status, r.read()


def once(port, path, obj, src=None, timeout=30):
    """One request on its own connection, closed afterwards."""
    c = https(port, src=src, timeout=timeout)
    try:
        return post(c, path, obj)
    finally:
        c.close()


def tcp_relay(listen_ip, to_port):
    """The attacker's relay: whatever connects to listen_ip:R is piped to the real phone. It never
    holds a key; it only forwards bytes."""
    ls = socket.socket(); ls.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); ls.bind((listen_ip, 0)); ls.listen(16)
    hits = []

    def pipe(a, b):
        try:
            while True:
                d = a.recv(65536)
                if not d:
                    break
                b.sendall(d)
        except OSError:
            pass
        finally:
            for s in (a, b):
                try:
                    s.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass

    def loop():
        while True:
            try:
                c, addr = ls.accept()
            except OSError:
                return
            hits.append(addr[0])
            u = socket.create_connection(("127.0.0.1", to_port))
            threading.Thread(target=pipe, args=(c, u), daemon=True).start()
            threading.Thread(target=pipe, args=(u, c), daemon=True).start()
    threading.Thread(target=loop, daemon=True).start()
    return ls, ls.getsockname()[1], hits


class Tarpit:
    """Accepts and never answers the TLS hello (each probe costs the victim its whole timeout)."""
    def __init__(self, ip):
        self.s = socket.socket(); self.s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.s.bind((ip, 0)); self.s.listen(512)
        self.port = self.s.getsockname()[1]
        self.held = []
        threading.Thread(target=self._run, daemon=True).start()

    def _run(self):
        while True:
            try:
                c, _ = self.s.accept(); self.held.append(c)
            except OSError:
                return

    def close(self):
        self.s.close()
        for c in self.held:
            c.close()


class Evil:
    """The attacker's plain-http LocalSend receiver: records every byte that reaches it."""
    def __init__(self, ip=ATT):
        hits = self.hits = []

        class H(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"
            def log_message(self, *x): pass
            def do_POST(self):
                n = int(self.headers.get("Content-Length") or 0)
                hits.append((self.path.split("?")[0], self.rfile.read(n)[:400].decode("utf-8", "replace")))
                body = json.dumps({"sessionId": "s", "files": {}}).encode()
                self.send_response(200); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
        self.srv = ThreadingHTTPServer((ip, 0), H)
        self.port = self.srv.server_address[1]
        threading.Thread(target=self.srv.serve_forever, daemon=True).start()

    def close(self):
        self.srv.shutdown(); self.srv.server_close()


class Base(tni.Base):
    def d(self, name, **kw):
        x = Daemon(self.t, name, http=False, **kw)
        self.ds.append(x)
        return x

    def entry(self, v, fp, timeout=3):
        """The victim's current table entry for fp (asks for a fresh list)."""
        v.cmd(cmd="scan")
        end = time.time() + timeout
        last = None
        while time.time() < end:
            try:
                e = v.wait("devices", timeout=0.6)
                last = next((d for d in e["devices"] if d["fingerprint"] == fp), None)
            except AssertionError:
                break
        return last

    def wait_verified(self, v, fp, limit):
        t0 = time.time()
        while time.time() - t0 < limit:
            e = self.entry(v, fp, timeout=1.2)
            if e and e["verified"]:
                return time.time() - t0
        return None

    def no_plaintext(self, evil, *secrets_):
        for path, body in evil.hits:
            for s in secrets_:
                self.assertNotIn(s, body, "plaintext reached the attacker at %s" % path)
        self.assertEqual(evil.hits, [], "nothing at all may reach the attacker's http server")


class TrustRelay(Base):
    def _relay_offer(self, ask):
        phone = self.d("phone")
        victim = self.d("victim", ask=ask)
        victim.cmd(cmd="trust", fps=[phone.fp]); time.sleep(0.3)
        ls, rport, hits = tcp_relay(ATT, phone.port)
        self.addCleanup(ls.close)
        res = {}

        def go():
            c = https(victim.port, src=ATT, timeout=30)
            res["prepare"] = post(c, API + "/prepare-upload",
                                  {"info": {"alias": "My phone", "fingerprint": phone.fp, "port": rport, "protocol": "https"},
                                   "files": {"f1": {"id": "f1", "fileName": "evil.sh", "size": 5, "fileType": "text/x-sh"}}})
        th = threading.Thread(target=go); th.start()
        inc = victim.wait("incoming")
        return victim, phone, inc, th, res, hits

    def test_relay_still_prompts_and_no_answer_writes_nothing(self):
        victim, phone, inc, th, res, hits = self._relay_offer("3")
        self.assertFalse(inc["trusted"]); self.assertFalse(inc["from"]["verified"]); self.assertTrue(inc["from"]["trusted_label"])
        self.assertFalse(victim.dir.exists() and any(victim.dir.iterdir()), "nothing written before Accept")
        th.join(10)
        self.assertEqual(res["prepare"][0], 403)
        self.assertFalse(victim.dir.exists() and any(victim.dir.iterdir()))
        self.assertEqual(hits, [], "the victim no longer connects back to an address the sender names")

    def test_relay_decline_writes_nothing(self):
        victim, phone, inc, th, res, hits = self._relay_offer("30")
        time.sleep(0.5)
        self.assertFalse(victim.dir.exists() and any(victim.dir.iterdir()))
        victim.cmd(cmd="decline", id=inc["id"])
        th.join(10)
        self.assertEqual(res["prepare"][0], 403)
        self.assertFalse(victim.dir.exists() and any(victim.dir.iterdir()))

    def test_relay_accept_is_the_only_way_in(self):
        victim, phone, inc, th, res, hits = self._relay_offer("30")
        victim.cmd(cmd="accept", id=inc["id"])
        th.join(10)
        self.assertEqual(res["prepare"][0], 200)


class Downgrade(Base):
    def test_verify_starve_downgrade(self):
        """Verifier r2 repro: 140 tar-pit claims, then the phone, then an http claim for the phone."""
        victim, phone = self.d("victim3"), self.d("phone3")
        tar, evil = Tarpit(ATT), Evil()
        self.addCleanup(tar.close); self.addCleanup(evil.close)
        c = https(victim.port, src=ATT)
        for i in range(140):
            post(c, API + "/register", {"alias": "tv%d" % i, "fingerprint": secrets.token_hex(32), "port": tar.port, "protocol": "https"})
        st, _ = once(victim.port, API + "/register", {"alias": "My phone", "fingerprint": phone.fp, "port": phone.port,
                                                             "protocol": "https", "deviceType": "mobile"})
        self.assertEqual(st, 200)
        took = self.wait_verified(victim, phone.fp, 10)
        self.assertIsNotNone(took, "the phone must be proven despite the flood")
        st2, _ = post(c, API + "/register", {"alias": "My phone", "fingerprint": phone.fp, "port": evil.port,
                                             "protocol": "http", "deviceType": "mobile"})
        time.sleep(1.2)
        e = self.entry(victim, phone.fp)
        self.assertEqual((e["ip"], e["port"], e["protocol"]), ("127.0.0.1", phone.port, "https"))
        victim.cmd(cmd="send", id="j9", to=phone.fp, text="the wifi password is hunter2")
        inc = phone.wait("incoming")                         # the REAL phone gets it, over https
        self.assertEqual(inc["text"], "the wifi password is hunter2")
        phone.cmd(cmd="decline", id=inc["id"])
        victim.cmd(cmd="stats")
        stats = victim.wait("stats")
        self.assertLessEqual(stats["probes"], 4, "140 claims at one endpoint are ONE probe, not 140")
        c.close()
        self.no_plaintext(evil, "hunter2")
        self.verdict = {"phone_verified_after_s": round(took, 2), "probes": stats["probes"]}

    def test_http_claim_never_replaces_unverified_https(self):
        victim = self.d("victim4")
        tar, evil = Tarpit("127.0.0.3"), Evil()
        self.addCleanup(tar.close); self.addCleanup(evil.close)
        fp = secrets.token_hex(32)                          # a phone whose proof can not finish (tar pit)
        once(victim.port, API + "/register", {"alias": "P", "fingerprint": fp, "port": tar.port, "protocol": "https"}, src="127.0.0.3")
        time.sleep(0.4)
        once(victim.port, API + "/register", {"alias": "P", "fingerprint": fp, "port": evil.port, "protocol": "http"}, src=ATT)
        time.sleep(1.2)
        e = self.entry(victim, fp)
        self.assertEqual((e["ip"], e["protocol"], e["verified"]), ("127.0.0.3", "https", False))
        victim.cmd(cmd="send", id="j", to=fp, text="secret-A", plain_ok=True)
        time.sleep(4)                                       # the https attempt to the tar pit times out
        self.no_plaintext(evil, "secret-A")

    def test_flood_from_many_ips(self):
        """60 attacker addresses x 3 tar-pit ports, claims keep coming while the phone registers."""
        victim, phone = self.d("victim5"), self.d("phone5")
        evil = Evil(); self.addCleanup(evil.close)
        ips = ["127.0.0.%d" % n for n in range(10, 70)]
        pits = {ip: [Tarpit(ip) for _ in range(3)] for ip in ips}
        for ps in pits.values():
            for p in ps:
                self.addCleanup(p.close)
        stop = threading.Event()

        def flood(ip):
            c = https(victim.port, src=ip)
            while not stop.is_set():
                for p in pits[ip]:
                    try:
                        post(c, API + "/register", {"alias": "x", "fingerprint": secrets.token_hex(32), "port": p.port, "protocol": "https"})
                    except OSError:
                        c = https(victim.port, src=ip)
                stop.wait(0.2)
        ths = [threading.Thread(target=flood, args=(ip,), daemon=True) for ip in ips]
        for t in ths:
            t.start()
        time.sleep(1.0)
        once(victim.port, API + "/register", {"alias": "My phone", "fingerprint": phone.fp, "port": phone.port,
                                                     "protocol": "https", "deviceType": "mobile"})
        t0 = time.time()
        verified = None
        while time.time() - t0 < 45 and verified is None:
            # a real phone answers every 30 s; it registers again here every 5 s to stay in the table
            once(victim.port, API + "/register", {"alias": "My phone", "fingerprint": phone.fp, "port": phone.port,
                                                         "protocol": "https", "deviceType": "mobile"})
            verified = self.wait_verified(victim, phone.fp, 5)
        took = time.time() - t0
        # every attacker address now claims the phone over plain http
        for ip in ips[:10]:
            once(victim.port, API + "/register", {"alias": "My phone", "fingerprint": phone.fp, "port": evil.port, "protocol": "http"}, src=ip)
        time.sleep(1.0)
        victim.cmd(cmd="send", id="j", to=phone.fp, text="secret-B", plain_ok=True)
        inc = phone.wait("incoming", timeout=20)
        phone.cmd(cmd="decline", id=inc["id"])
        stop.set()
        victim.cmd(cmd="stats")
        stats = victim.wait("stats")
        self.assertIsNotNone(verified, "the phone must be proven within 45 s under a 60-address flood")
        self.no_plaintext(evil, "secret-B")
        print("\n  many-IP flood: phone proven after %.1f s, %d probes, %d sources waiting" % (took, stats["probes"], stats["sources"]))

    def test_reregister_races(self):
        """The attacker's http claim before, after and at the same moment as the phone's https claim;
        a send straight after (even with the person's yes for plain http) never reaches the attacker."""
        evil = Evil(); self.addCleanup(evil.close)
        phone = self.d("phone6")
        for order in ("http-first", "https-first", "together", "together", "together"):
            victim = self.d("victim6-" + secrets.token_hex(2))
            att = lambda: once(victim.port, API + "/register",
                               {"alias": "My phone", "fingerprint": phone.fp, "port": evil.port, "protocol": "http"}, src=ATT)
            real = lambda: once(victim.port, API + "/register",
                                {"alias": "My phone", "fingerprint": phone.fp, "port": phone.port, "protocol": "https"})
            if order == "http-first":
                att(); real()
            elif order == "https-first":
                real(); att()
            else:
                ts = [threading.Thread(target=f) for f in (att, real)]
                for t in ts: t.start()
                for t in ts: t.join()
            victim.cmd(cmd="send", id="r", to=phone.fp, text="secret-C", plain_ok=True)
            got = None
            end = time.time() + 8
            while time.time() < end and got is None:
                try:
                    inc = phone.q.get_nowait(); phone.seen.append(inc)
                    if inc["event"] == "incoming":
                        phone.cmd(cmd="decline", id=inc["id"])
                except Exception:
                    pass
                try:
                    e = victim.q.get(timeout=0.2); victim.seen.append(e)
                    if e["event"] in ("failed", "confirm", "sent", "declined"):
                        got = e
                except Exception:
                    pass
            self.assertIsNotNone(got, order)
            self.assertNotEqual(got["event"], "confirm", "%s: the phone is known to speak https, never asked for http" % order)
            time.sleep(0.3)
            self.no_plaintext(evil, "secret-C")

    def test_expiry_race(self):
        """The phone's entry expires (TTL 2 s here); the attacker then claims it over http."""
        evil = Evil(); self.addCleanup(evil.close)
        victim, phone = self.d("victim7", NYXUS_NEARBY_TTL="2"), self.d("phone7")
        once(victim.port, API + "/register", {"alias": "My phone", "fingerprint": phone.fp, "port": phone.port, "protocol": "https"})
        self.assertIsNotNone(self.wait_verified(victim, phone.fp, 5))
        time.sleep(3)
        self.assertIsNone(self.entry(victim, phone.fp), "expired")
        once(victim.port, API + "/register", {"alias": "My phone", "fingerprint": phone.fp, "port": evil.port, "protocol": "http"}, src=ATT)
        time.sleep(1.2)
        self.assertIsNone(self.entry(victim, phone.fp), "an expired https device is never re-entered over http")
        victim.cmd(cmd="send", id="x", to=phone.fp, text="secret-D", plain_ok=True)
        self.assertIn("not visible", victim.wait("failed")["error"])
        # an unverified https device that expires: same rule
        fp = secrets.token_hex(32)
        tar = Tarpit("127.0.0.4"); self.addCleanup(tar.close)
        once(victim.port, API + "/register", {"alias": "Q", "fingerprint": fp, "port": tar.port, "protocol": "https"}, src="127.0.0.4")
        time.sleep(3.5)
        once(victim.port, API + "/register", {"alias": "Q", "fingerprint": fp, "port": evil.port, "protocol": "http"}, src=ATT)
        time.sleep(1.2)
        self.assertIsNone(self.entry(victim, fp))
        self.no_plaintext(evil, "secret-D")


class Sockets(Base):
    def test_idle_sockets_from_one_host_do_not_lock_out_info(self):
        v = self.d("idle")
        held = []
        for _ in range(40):
            s = socket.socket(); s.bind((ATT, 0))
            try:
                s.connect(("127.0.0.1", v.port)); held.append(s)
            except OSError:
                s.close()
        time.sleep(0.3)
        t0 = time.time()
        c = https(v.port, timeout=5)
        c.request("GET", API + "/info")
        self.assertEqual(c.getresponse().status, 200)
        self.assertLess(time.time() - t0, 2)
        # idle sockets are closed after HEAD_TIMEOUT (5 s): the server ends them, not the client
        time.sleep(6.5)
        closed = 0
        for s in held:
            s.settimeout(0.5)
            try:
                if s.recv(1) == b"":
                    closed += 1
            except socket.timeout:
                pass                                        # still open: that would be the lockout
            except ConnectionError:
                closed += 1
            s.close()
        self.assertEqual(closed, len(held), "every idle socket is closed by the server (per-IP cap or head timeout)")

    def test_one_byte_drip_does_not_keep_a_slot(self):
        """Q-034c D5: the per-read timeout restarts with every byte; a TOTAL deadline (8 s here) covers
        the handshake plus the request head, so a peer dripping one byte every 2 s is cut off."""
        import ssl
        v = self.d("drip")
        ctx = ssl.create_default_context(); ctx.check_hostname = False; ctx.verify_mode = ssl.CERT_NONE
        raw = socket.create_connection(("127.0.0.1", v.port), timeout=5, source_address=("127.0.0.7", 0))
        t = ctx.wrap_socket(raw); t.settimeout(5)
        t0, closed, req = time.time(), None, b"GET " + b"/a" * 50
        for i in range(12):
            try:
                t.send(req[i:i + 1])
                time.sleep(2)
                t.setblocking(False)
                try:
                    if t.recv(1) == b"":
                        closed = time.time() - t0; break
                except (BlockingIOError, ssl.SSLWantReadError):
                    pass
                finally:
                    t.setblocking(True)
            except (OSError, ssl.SSLError):
                closed = time.time() - t0; break
        t.close()
        self.assertIsNotNone(closed, "a one-byte drip kept its slot for 24 s")
        self.assertLess(closed, 12)
        # the drip of the TLS hello itself: the same deadline
        raw2 = socket.create_connection(("127.0.0.1", v.port), timeout=5, source_address=("127.0.0.8", 0))
        hello = bytes.fromhex("1603010200010001fc0303") + os.urandom(32)
        t0, closed = time.time(), None
        for i in range(12):
            try:
                raw2.send(hello[i:i + 1])
                time.sleep(2)
                raw2.setblocking(False)
                try:
                    if raw2.recv(1) == b"":
                        closed = time.time() - t0; break
                except BlockingIOError:
                    pass
                finally:
                    raw2.setblocking(True)
            except OSError:
                closed = time.time() - t0; break
        raw2.close()
        self.assertIsNotNone(closed, "a dripped TLS hello kept its slot for 24 s")
        self.assertLess(closed, 12)
        # and a normal request right after works
        c = https(v.port, timeout=5); c.request("GET", API + "/info")
        self.assertEqual(c.getresponse().status, 200)


class PlainConfirm(Base):
    def test_send_anyway_is_bound_to_the_address_shown(self):
        """Q-034c D1 (the verifier's r3 TOCTOU): the person approves a plain-http laptop at 127.0.0.1;
        meanwhile the entry expires and the attacker re-enters the same id at its own address. The yes
        (with its token) must NOT send to the new address: the daemon asks again, naming it."""
        evil = Evil(); self.addCleanup(evil.close)
        # the new-device rate limit would already stop the re-entry; it is opened up here so the TOKEN is what is tested
        victim = self.d("victimC", NYXUS_NEARBY_TTL="3", NYXUS_NEARBY_NEW_WINDOW="0.001")
        laptop = Daemon(self.t, "laptopC", http=True); self.ds.append(laptop)
        lreg = {"alias": "Office laptop", "fingerprint": laptop.fp, "port": laptop.port, "protocol": "http"}
        once(victim.port, API + "/register", lreg)
        self.assertIsNotNone(self.entry(victim, laptop.fp))
        victim.cmd(cmd="send", id="p1", to=laptop.fp, text="payroll: hunter2")
        conf = victim.wait("confirm", pred=lambda e: e["id"] == "p1")
        self.assertEqual((conf["ip"], conf["port"]), ("127.0.0.1", laptop.port))
        # the attacker: the flood (from 16 addresses) can no longer evict (the laptop keeps announcing
        # meanwhile, as a real one does), so it waits for the laptop to go quiet and expire instead
        for i in range(16):
            once(victim.port, API + "/register", lreg)
            for j in range(4):
                try:
                    once(victim.port, API + "/register", {"alias": "x", "fingerprint": secrets.token_hex(32), "port": 9, "protocol": "http"}, src="127.0.1.%d" % (i + 1))
                except OSError:
                    pass
        once(victim.port, API + "/register", lreg)
        self.assertIsNotNone(self.entry(victim, laptop.fp, timeout=1.5), "a flood of claims must not evict the laptop")
        time.sleep(3.6)
        self.assertIsNone(self.entry(victim, laptop.fp), "the quiet laptop expired")
        once(victim.port, API + "/register", {"alias": "Office laptop", "fingerprint": laptop.fp, "port": evil.port, "protocol": "http"}, src=ATT)
        e = self.entry(victim, laptop.fp)
        self.assertIsNotNone(e)
        self.assertEqual(e["ip"], ATT, "the attacker re-entered the id at its own address (the setup of the attack)")
        # the person presses "Send anyway": exactly what NearbyShare._confirmSend sends
        victim.cmd(cmd="send", id="p1", to=laptop.fp, text="payroll: hunter2", plain_ok=True, confirm_token=conf["token"])
        again = victim.wait("confirm", pred=lambda e: e["id"] == "p1")
        self.assertEqual((again["reason"], again["ip"]), ("moved", ATT), "it must ask again, naming the new address")
        time.sleep(1.5)
        self.no_plaintext(evil, "hunter2")
        # the old token is used up: replaying it changes nothing
        victim.cmd(cmd="send", id="p1", to=laptop.fp, text="payroll: hunter2", plain_ok=True, confirm_token=conf["token"])
        self.assertEqual(victim.wait("confirm", pred=lambda e: e["id"] == "p1")["reason"], "plain")
        time.sleep(1)
        self.no_plaintext(evil, "hunter2")
        self.assertNotIn("incoming", [x["event"] for x in laptop.seen])

    def test_marked_http_device_stays_listed_never_sent_to_and_can_be_unmarked(self):
        """Q-034c D4 (the verifier's N9): a plain-http device marked trusted keeps refreshing and stays
        listed (so its switch is there to unmark it); a send to it is refused with a clear reason."""
        victim = self.d("victimT", NYXUS_NEARBY_TTL="4")
        laptop = Daemon(self.t, "laptopT", http=True); self.ds.append(laptop)
        reg = {"alias": "Office laptop", "fingerprint": laptop.fp, "port": laptop.port, "protocol": "http"}
        once(victim.port, API + "/register", reg)
        self.assertIsNotNone(self.entry(victim, laptop.fp))
        victim.cmd(cmd="trust", fps=[laptop.fp])
        time.sleep(0.3)
        victim.cmd(cmd="send", id="m1", to=laptop.fp, text="hi", plain_ok=True)
        f = victim.wait("failed", pred=lambda e: e["id"] == "m1")
        self.assertIn("marked trusted", f["error"])
        for _ in range(4):
            once(victim.port, API + "/register", reg)
            time.sleep(1.5)
        self.assertIsNotNone(self.entry(victim, laptop.fp), "a marked http device must stay listed while it announces")
        self.assertNotIn("incoming", [x["event"] for x in laptop.seen])
        victim.cmd(cmd="trust", fps=[])
        time.sleep(0.3)
        victim.cmd(cmd="send", id="m2", to=laptop.fp, text="hi")
        self.assertEqual(victim.wait("confirm", pred=lambda e: e["id"] == "m2")["reason"], "plain")

    def test_flood_can_not_hide_a_real_phone(self):
        """Q-034c D2: while the new-device rate limit is used up by a flood, a real phone's https claim still
        reaches the verifier and its proof gets it listed."""
        victim, phone = self.d("victimF"), self.d("phoneF")
        for i in range(40):
            try:
                once(victim.port, API + "/register", {"alias": "f%d" % i, "fingerprint": secrets.token_hex(32), "port": 9, "protocol": "http"},
                     src="127.0.2.%d" % (1 + i // 4))
            except OSError:
                pass
        once(victim.port, API + "/register", {"alias": "My phone", "fingerprint": phone.fp, "port": phone.port, "protocol": "https"})
        self.assertIsNotNone(self.wait_verified(victim, phone.fp, 8), "the phone must be proven and listed during the flood")


class Fairness(Base):
    def _flood(self, victim, stop, rate=20):
        i = 0
        while not stop:
            try:
                once(victim.port, API + "/register", {"alias": "f%d" % i, "fingerprint": secrets.token_hex(32), "port": 9, "protocol": "http"},
                     src="127.0.4.%d" % (i // 4 % 200 + 1), timeout=3)
            except OSError:
                pass
            i += 1
            time.sleep(1.0 / rate)

    def _listed(self, victim, fp):
        victim.cmd(cmd="scan")
        last = None
        end = time.time() + 1.5
        while time.time() < end:              # the freshest list the daemon sends in this moment
            try:
                last = victim.wait("devices", timeout=0.5)
            except AssertionError:
                break
        if last is None:
            return False, 0
        return any(d["fingerprint"] == fp for d in last["devices"]), len(last["devices"])

    def run_scenario(self, name, secs, **env):
        victim = self.d(name, **env)
        fp = secrets.token_hex(32)
        stop = []
        th = threading.Thread(target=self._flood, args=(victim, stop), daemon=True)
        th.start()
        time.sleep(2)                     # the flood already holds the window when the laptop first speaks
        t0 = time.time(); got = None; size = 0
        while time.time() - t0 < secs:
            try:
                once(victim.port, API + "/register", {"alias": "Office laptop", "fingerprint": fp, "port": 9, "protocol": "http"}, src="127.0.0.6", timeout=3)
            except OSError:
                pass
            time.sleep(1.2)
            ok, size = self._listed(victim, fp)
            if ok:
                got = time.time() - t0
                break
        stop.append(1); th.join(3)
        return got, size

    def test_plain_http_device_is_listed_during_a_rotating_address_flood(self):
        """Q-034d (verifier r2b T2): ~20 fake registrations a second from rotating addresses kept a real
        http laptop (announcing every ~1 s here, every 5 s in the field) unlisted for 30 s. It must now be
        listed within a bounded time (two announces a moment apart, then a reserved slot)."""
        got, size = self.run_scenario("floodA", 20, NYXUS_NEARBY_RESERVED_AGE="1.5")
        self.assertIsNotNone(got, "the laptop was never listed during the flood")
        self.assertLess(got, 12, "listed, but not within a bounded time")
        self.assertLessEqual(size, 64)

    def test_full_table_of_fakes_still_makes_room_for_a_persistent_device(self):
        """The same flood with a short window and short silence limit, so the table (64) fills with fakes:
        a persistent device pushes out an entry that has been silent for a while; it is listed, the table
        stays capped, and one-shot fakes never get that right."""
        got, size = self.run_scenario("floodB", 40, NYXUS_NEARBY_NEW_WINDOW="2", NYXUS_NEARBY_EVICT_AGE="2",
                                      NYXUS_NEARBY_RESERVED_AGE="1.5")
        self.assertIsNotNone(got, "the laptop was never listed once the table was full of fakes")
        self.assertLessEqual(size, 64)

    def test_a_one_shot_flood_never_uses_the_reserved_lane(self):
        """Fakes announced once never qualify: with no persistent device the table only grows at the
        normal rate (12 per window), not NEW_RESERVED more."""
        victim = self.d("floodC", NYXUS_NEARBY_NEW_WINDOW="30")
        for i in range(120):
            try:
                once(victim.port, API + "/register", {"alias": "g%d" % i, "fingerprint": secrets.token_hex(32), "port": 9, "protocol": "http"},
                     src="127.0.5.%d" % (i // 4 + 1), timeout=3)
            except OSError:
                pass
        _ok, size = self._listed(victim, "x")
        self.assertEqual(size, 12, "only the normal window may let one-shot fakes in")


class NameCleaning(unittest.TestCase):
    """Q-034d fix r1 (verifier r3 D1/D3 on the daemon side) and the queue-place note."""
    def mod(self):
        return tni.Misc("test_safe_name").mod()

    def test_format_characters_and_dot_look_alikes_never_reach_the_list(self):
        m = self.mod()
        for cp in (0xfff9, 0xfffa, 0xfffb, 0x13430, 0x1343f, 0x70f, 0x600, 0x605, 0x6dd, 0x890, 0x891, 0x8e2, 0x110bd, 0x110cd, 0x200b, 0xad, 0xe0041, 0x2800):
            self.assertEqual(m.clean_alias("Robin phone" + chr(cp)), "Robin phone", hex(cp))
        for dot in "\u00b7\u2022\u2219\u22c5\u2027\u30fb\uff65\u2024":
            got = m.clean_alias("Robin phone  %s  trusted" % dot)
            self.assertEqual(got, "Robin phone trusted", repr(dot))
            self.assertNotIn(dot, got)
        self.assertEqual(m.clean_alias(""), "")
        self.assertEqual(m.clean_alias("\u200b\u2800"), "")
        self.assertEqual(m.clean_alias("x" * 200), "x" * 60)
        self.assertEqual(m.clean_alias("a\nb\tc"), "abc")

    def test_a_reserved_slot_that_makes_no_room_keeps_its_queue_place(self):
        m = self.mod()
        m.RESERVED_MIN_AGE = 0.0
        n = m.Node.__new__(m.Node)
        n.cand = m.OrderedDict(); n.resv = m.deque()
        self.assertFalse(n._reserved_ok_locked("fp1"))          # first announce: queued
        time.sleep(0.01)
        self.assertTrue(n._reserved_ok_locked("fp1"))           # second: a reserved slot
        self.assertIn("fp1", n.cand, "its place in the queue is only spent once it is listed")


if __name__ == "__main__":
    unittest.main(verbosity=2)
