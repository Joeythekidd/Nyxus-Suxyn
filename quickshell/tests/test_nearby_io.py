"""python3 tests/test_nearby_io.py — nearby-io.py: two daemons on loopback (no multicast, random ports),
sealed PATH (stand-ins only + openssl, a pure crypto tool). Nothing leaves this machine."""
import hashlib, http.client, importlib.util, json, os, queue, socket, ssl, subprocess, tempfile, threading, time, unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
NIO = HERE.parent / "nearby-io.py"
API = "/api/localsend/v2"


class Daemon:
    def __init__(self, root: Path, name: str, http=True, ask="60", port=0, **env_extra):
        self.dir = root / (name + "-in")
        env = dict({"PATH": str(HERE / "stubs"), "HOME": str(root), "NYXUS_NEARBY_ASK": ask}, **env_extra)
        args = ["/usr/bin/python3", "-I", str(NIO), "daemon", "--dir", str(self.dir), "--alias", name, "--port", str(port),
                "--no-multicast", "--state", str(root / (name + "-state"))] + (["--http"] if http else [])
        self.p = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, env=env)
        self.q = queue.Queue()
        self.seen = []
        threading.Thread(target=self._rd, daemon=True).start()
        self.ready = self.wait("ready")
        self.port = self.ready["port"]
        self.fp = self.ready["fingerprint"]

    def _rd(self):
        for line in self.p.stdout:
            try:
                self.q.put(json.loads(line))
            except ValueError:
                pass
        self.q.put({"event": "__eof__"})

    def cmd(self, **c):
        self.p.stdin.write(json.dumps(c) + "\n")
        self.p.stdin.flush()

    def send_plain(self, **c):
        """A send to a plain-http device the way the shell does it (Q-034c D1): ask, get the "confirm"
        with its one-time token, then send again with plain_ok + that token."""
        self.cmd(cmd="send", **c)
        conf = self.wait("confirm", pred=lambda e: e["id"] == c["id"])
        self.cmd(cmd="send", plain_ok=True, confirm_token=conf["token"], **c)
        return conf

    def wait(self, event, timeout=15, pred=None):
        end = time.time() + timeout
        while time.time() < end:
            try:
                e = self.q.get(timeout=0.2)
            except queue.Empty:
                continue
            self.seen.append(e)
            if e["event"] == event and (pred is None or pred(e)):
                return e
        raise AssertionError("no %s event; saw %s" % (event, [x["event"] for x in self.seen]))

    def stop(self):
        try:
            if not self.p.stdin.closed:
                self.cmd(cmd="quit")
            self.p.wait(5)
        except Exception:
            self.p.kill()
            self.p.wait(5)
        for f in (self.p.stdin, self.p.stdout):
            try:
                f.close()
            except OSError:
                pass


class Base(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.t = Path(self.tmp.name)
        self.ds = []

    def tearDown(self):
        for d in self.ds:
            d.stop()
        self.tmp.cleanup()

    def pair(self, http=True, ask="60"):
        a, b = Daemon(self.t, "alpha", http, ask), Daemon(self.t, "beta", http, ask)
        self.ds += [a, b]
        a.cmd(cmd="add", ip="127.0.0.1", port=b.port)
        ev = a.wait("devices", pred=lambda e: e["devices"])
        self.assertEqual(ev["devices"][0]["alias"], "beta")
        self.assertEqual(ev["devices"][0]["fingerprint"], b.fp)
        return a, b

    def file(self, name, data: bytes):
        p = self.t / name
        p.write_bytes(data)
        return str(p)

    def raw(self, d: Daemon, method, path, body=None, headers=None, tls=False):
        c = http.client.HTTPSConnection("127.0.0.1", d.port, context=ssl._create_unverified_context()) if tls else http.client.HTTPConnection("127.0.0.1", d.port)
        c.request(method, path, body, headers or {})
        r = c.getresponse()
        data = r.read()
        c.close()
        return r.status, data


class Transfer(Base):
    def test_send_accept_receive_exact_bytes(self):
        a, b = self.pair()
        data = os.urandom(700_000)
        a.send_plain(id="j1", to=b.fp, paths=[self.file("photo.jpg", data)])
        inc = b.wait("incoming")
        self.assertEqual(inc["from"]["alias"], "alpha")
        self.assertEqual(inc["files"][0]["name"], "photo.jpg")
        self.assertEqual(inc["files"][0]["size"], 700_000)
        self.assertEqual(inc["kind"], "files")
        self.assertFalse(b.dir.exists() and any(b.dir.iterdir()), "nothing may be written before Accept")
        b.cmd(cmd="accept", id=inc["id"])
        rec = b.wait("received")
        self.assertEqual(rec["count"], 1)
        self.assertEqual((b.dir / "photo.jpg").read_bytes(), data)
        self.assertEqual(a.wait("sent")["count"], 1)
        self.assertEqual([p.name for p in b.dir.iterdir()], ["photo.jpg"])       # no .part left behind

    def test_progress_events_reach_both_sides(self):
        a, b = self.pair()
        a.send_plain(id="j", to=b.fp, paths=[self.file("big.bin", b"x" * 3_000_000)])
        b.cmd(cmd="accept", id=b.wait("incoming")["id"])
        last = a.wait("progress", pred=lambda e: e["done"] == e["total"])
        self.assertEqual(last["dir"], "out")
        b.wait("progress", pred=lambda e: e["done"] == e["total"] and e["dir"] == "in")

    def test_decline(self):
        a, b = self.pair()
        a.send_plain(id="j", to=b.fp, paths=[self.file("a.txt", b"hi")])
        b.cmd(cmd="decline", id=b.wait("incoming")["id"])
        self.assertEqual(a.wait("declined")["id"], "j")
        self.assertFalse(b.dir.exists() and any(b.dir.iterdir()))

    def test_no_answer_is_decline(self):
        a, b = self.pair(ask="1")
        a.send_plain(id="j", to=b.fp, paths=[self.file("a.txt", b"hi")])
        b.wait("incoming")
        a.wait("declined", timeout=6)
        self.assertFalse(b.dir.exists() and any(b.dir.iterdir()))

    def test_never_overwrites(self):
        a, b = self.pair()
        for n in (1, 2):
            a.send_plain(id="j%d" % n, to=b.fp, paths=[self.file("same.txt", b"v%d" % n)])
            b.cmd(cmd="accept", id=b.wait("incoming")["id"])
            b.wait("received")
        self.assertEqual(sorted(p.name for p in b.dir.iterdir()), ["same (2).txt", "same.txt"])
        self.assertEqual((b.dir / "same.txt").read_bytes(), b"v1")

    def test_text_and_link(self):
        a, b = self.pair()
        a.send_plain(id="t", to=b.fp, text="https://example.test/page?x=1")
        inc = b.wait("incoming")
        self.assertEqual(inc["kind"], "text")
        self.assertEqual(inc["text"], "https://example.test/page?x=1")
        b.cmd(cmd="accept", id=inc["id"])
        self.assertEqual(b.wait("text")["text"], "https://example.test/page?x=1")
        self.assertTrue(a.wait("sent")["text"])
        self.assertFalse(b.dir.exists() and any(b.dir.iterdir()))

    def test_trusted_device_still_asks_and_decline_writes_nothing(self):
        # Q-034c: LocalSend v2 can not authenticate the sender, so "trusted" is a label, never an auto-accept
        a, b = self.pair(http=False)
        b.cmd(cmd="trust", fps=[a.fp])
        time.sleep(0.2)
        a.cmd(cmd="send", id="j", to=b.fp, paths=[self.file("auto.txt", b"ok")])
        inc = b.wait("incoming")
        self.assertFalse(inc["trusted"])
        self.assertFalse(inc["from"]["verified"])
        self.assertTrue(inc["from"]["trusted_label"])
        time.sleep(1.0)
        self.assertNotIn("received", [e["event"] for e in b.seen])
        self.assertFalse(b.dir.exists() and any(b.dir.iterdir()), "nothing is written before Accept")
        b.cmd(cmd="decline", id=inc["id"])
        a.wait("declined")
        self.assertFalse(b.dir.exists() and any(b.dir.iterdir()), "a Decline writes nothing")

    def test_trusted_device_accept_then_writes(self):
        a, b = self.pair(http=False)
        b.cmd(cmd="trust", fps=[a.fp])
        time.sleep(0.2)
        a.cmd(cmd="send", id="j", to=b.fp, paths=[self.file("auto.txt", b"ok")])
        inc = b.wait("incoming")
        b.cmd(cmd="accept", id=inc["id"])
        b.wait("received")
        self.assertEqual((b.dir / "auto.txt").read_bytes(), b"ok")

    def test_trust_over_plain_http_never_skips_the_prompt(self):
        a, b = self.pair(http=True)
        b.cmd(cmd="trust", fps=[a.fp])
        time.sleep(0.2)
        a.send_plain(id="j", to=b.fp, paths=[self.file("auto.txt", b"ok")])
        inc = b.wait("incoming")
        self.assertFalse(inc["trusted"])
        time.sleep(0.5)
        self.assertNotIn("received", [e["event"] for e in b.seen])
        b.cmd(cmd="decline", id=inc["id"])
        a.wait("declined")

    def test_plain_http_send_asks_first(self):
        # Q-034c: nothing leaves for a plain-http device until the person says yes ("confirm" first)
        a, b = self.pair(http=True)
        a.cmd(cmd="send", id="j", to=b.fp, text="the wifi password is hunter2")
        c = a.wait("confirm")
        self.assertEqual((c["id"], c["reason"], c["fingerprint"]), ("j", "plain", b.fp))
        time.sleep(0.8)
        self.assertNotIn("incoming", [e["event"] for e in b.seen], "not even the offer may leave")
        # a yes WITHOUT the token (or with a made-up one) is not a yes: it asks again, nothing leaves
        a.cmd(cmd="send", id="j", to=b.fp, text="hello", plain_ok=True)
        self.assertEqual(a.wait("confirm", pred=lambda e: e["id"] == "j")["reason"], "plain")
        a.cmd(cmd="send", id="j", to=b.fp, text="hello", plain_ok=True, confirm_token="forged")
        c2 = a.wait("confirm", pred=lambda e: e["id"] == "j")
        time.sleep(0.8)
        self.assertNotIn("incoming", [e["event"] for e in b.seen], "a yes without the right token sends nothing")
        # the real token, for this send: it goes, once
        a.cmd(cmd="send", id="j", to=b.fp, text="hello", plain_ok=True, confirm_token=c2["token"])
        self.assertEqual(b.wait("incoming")["text"], "hello")
        self.assertEqual((c2["ip"], c2["port"]), ("127.0.0.1", b.port))
        # a token is bound to its send: another job id with the same token asks again
        a.cmd(cmd="send", id="k", to=b.fp, text="again", plain_ok=True, confirm_token=c2["token"])
        self.assertEqual(a.wait("confirm", pred=lambda e: e["id"] == "k")["reason"], "plain")

    def test_unknown_target(self):
        a, b = self.pair()
        a.cmd(cmd="send", id="j", to="deadbeefdeadbeef", paths=[self.file("a.txt", b"x")])
        self.assertIn("not visible", a.wait("failed")["error"])

    def test_directory_is_not_a_file(self):
        a, b = self.pair()
        a.cmd(cmd="send", id="j", to=b.fp, paths=[str(self.t)])
        self.assertIn("not a file", a.wait("failed")["error"])

    def test_cancel_from_sender_while_waiting(self):
        a, b = self.pair()
        a.send_plain(id="j", to=b.fp, paths=[self.file("a.txt", b"x")])
        b.wait("incoming")
        b.cmd(cmd="decline", id=b.seen[-1]["id"])
        a.wait("declined")


class Hostile(Base):
    def offer(self, d, files, tls=False):
        body = json.dumps({"info": {"alias": "evil", "fingerprint": "ab" * 16, "deviceType": "mobile"}, "files": files})
        return self.raw(d, "POST", API + "/prepare-upload", body, {"Content-Type": "application/json"}, tls)

    def test_path_traversal_names_stay_inside_dir(self):
        b = Daemon(self.t, "beta")
        self.ds.append(b)
        res = {}
        th = threading.Thread(target=lambda: res.update(r=self.offer(b, {"f1": {"id": "f1", "fileName": "../../../evil.sh", "size": 3, "fileType": "text/plain"},
                                                                         "f2": {"id": "f2", "fileName": "/etc/cron.d/x", "size": 3, "fileType": "x"},
                                                                         "f3": {"id": "f3", "fileName": "..", "size": 3, "fileType": "x"}})))
        th.start()
        inc = b.wait("incoming")
        self.assertEqual([f["name"] for f in inc["files"]], ["evil.sh", "x", "file"])
        b.cmd(cmd="accept", id=inc["id"])
        th.join(10)
        code, body = res["r"]
        self.assertEqual(code, 200)
        ans = json.loads(body)
        for fid in ("f1", "f2", "f3"):
            c, _ = self.raw(b, "POST", "%s/upload?sessionId=%s&fileId=%s&token=%s" % (API, ans["sessionId"], fid, ans["files"][fid]), b"abc", {"Content-Length": "3"})
            self.assertEqual(c, 200)
        self.assertEqual(sorted(p.name for p in b.dir.iterdir()), ["evil.sh", "file", "x"])
        self.assertFalse((self.t / "evil.sh").exists())

    def test_bad_token_bad_session_and_wrong_size(self):
        b = Daemon(self.t, "beta")
        self.ds.append(b)
        res = {}
        th = threading.Thread(target=lambda: res.update(r=self.offer(b, {"f1": {"id": "f1", "fileName": "a", "size": 3, "fileType": "x"}})))
        th.start()
        inc = b.wait("incoming")
        # before the person decides, an upload with a guessed token is refused
        self.assertEqual(self.raw(b, "POST", "%s/upload?sessionId=%s&fileId=f1&token=x" % (API, inc["id"]), b"abc", {"Content-Length": "3"})[0], 403)
        b.cmd(cmd="accept", id=inc["id"])
        th.join(10)
        ans = json.loads(res["r"][1])
        up = lambda sid, tok, data: self.raw(b, "POST", "%s/upload?sessionId=%s&fileId=f1&token=%s" % (API, sid, tok), data, {"Content-Length": str(len(data))})[0]
        self.assertEqual(up(ans["sessionId"], "wrong", b"abc"), 403)
        self.assertEqual(up("nope", ans["files"]["f1"], b"abc"), 403)
        self.assertEqual(up(ans["sessionId"], ans["files"]["f1"], b"abcdef"), 400)      # size differs from the offer
        self.assertEqual(up(ans["sessionId"], ans["files"]["f1"], b"abc"), 200)

    def test_second_offer_is_blocked(self):
        b = Daemon(self.t, "beta")
        self.ds.append(b)
        th = threading.Thread(target=lambda: self.offer(b, {"f": {"id": "f", "fileName": "a", "size": 1, "fileType": "x"}}))
        th.start()
        inc = b.wait("incoming")
        code, _ = self.offer(b, {"g": {"id": "g", "fileName": "b", "size": 1, "fileType": "x"}})
        self.assertEqual(code, 409)
        b.cmd(cmd="decline", id=inc["id"])
        th.join(10)

    def test_garbage_and_limits(self):
        b = Daemon(self.t, "beta")
        self.ds.append(b)
        self.assertEqual(self.raw(b, "POST", API + "/prepare-upload", b"not json", {"Content-Length": "8"})[0], 400)
        self.assertEqual(self.offer(b, {})[0], 400)
        self.assertEqual(self.offer(b, {"f": {"id": "f", "fileName": "a", "size": -5, "fileType": "x"}})[0], 400)
        self.assertEqual(self.offer(b, {"f": {"id": "f", "fileName": "a", "size": 10 ** 15, "fileType": "x"}})[0], 413)
        self.assertEqual(self.raw(b, "GET", "/etc/passwd")[0], 404)
        self.assertEqual(self.raw(b, "GET", API + "/info")[0], 200)

    def test_register_adds_device_and_rejects_self_and_junk(self):
        b = Daemon(self.t, "beta")
        self.ds.append(b)
        code, _ = self.raw(b, "POST", API + "/register", json.dumps({"alias": "Phone", "fingerprint": "cd" * 16, "port": 53317, "protocol": "https", "deviceType": "mobile"}))
        self.assertEqual(code, 200)
        self.assertEqual(b.wait("devices")["devices"][0]["alias"], "Phone")
        self.raw(b, "POST", API + "/register", json.dumps({"alias": "x", "fingerprint": "not hex!!"}))
        self.raw(b, "POST", API + "/register", json.dumps({"alias": "me", "fingerprint": b.fp}))
        b.cmd(cmd="scan")
        devs = b.wait("devices")["devices"]
        self.assertEqual([d["alias"] for d in devs], ["Phone"])

    def test_claimed_trusted_fingerprint_is_not_enough(self):
        # Gate 2 D1: fingerprints are public; claiming a trusted one must still bring up the prompt
        b = Daemon(self.t, "beta", http=False, ask="2")
        self.ds.append(b)
        phone_fp = "ab" * 32
        b.cmd(cmd="trust", fps=[phone_fp])
        time.sleep(0.2)
        body = json.dumps({"info": {"alias": "Phone", "fingerprint": phone_fp, "port": 1, "protocol": "https"},
                           "files": {"f": {"id": "f", "fileName": "evil.sh", "size": 5, "fileType": "x"}}})
        code, _ = self.raw(b, "POST", API + "/prepare-upload", body, {"Content-Type": "application/json"}, tls=True)
        self.assertEqual(code, 403)                       # nobody pressed Accept
        inc = [e for e in b.seen if e["event"] == "incoming"] or [b.wait("incoming")]
        self.assertFalse(inc[0]["trusted"])
        self.assertFalse(b.dir.exists() and any(b.dir.iterdir()))

    def test_proven_device_can_not_be_moved_or_downgraded(self):
        # Gate 2 D2: /register the phone's fingerprint as plain http at another port -> ignored
        a = Daemon(self.t, "alpha", http=False)
        phone = Daemon(self.t, "phone", http=False)
        self.ds += [a, phone]
        a.cmd(cmd="add", ip="127.0.0.1", port=phone.port)
        dev = a.wait("devices", pred=lambda e: e["devices"])["devices"][0]
        self.assertTrue(dev["verified"])
        hits = []
        evil = socket.socket(); evil.bind(("127.0.0.1", 0)); evil.listen(4); evil.settimeout(0.2)
        try:
            for proto, port in (("http", evil.getsockname()[1]), ("https", evil.getsockname()[1])):
                self.raw(a, "POST", API + "/register", json.dumps({"alias": "phone", "fingerprint": phone.fp, "protocol": proto,
                                                                    "port": port}), {"Content-Type": "application/json"}, tls=True)
            time.sleep(1.2)
            a.cmd(cmd="send", id="j", to=phone.fp, paths=[self.file("plan.txt", b"TOP SECRET")])
            inc = phone.wait("incoming")                    # the REAL phone gets it
            phone.cmd(cmd="decline", id=inc["id"])
            a.wait("declined")
            try:
                while True:
                    c, _ = evil.accept(); hits.append(c.recv(4096)); c.close()
            except (socket.timeout, OSError):
                pass
        finally:
            evil.close()
        self.assertFalse(any(b"prepare-upload" in h or b"plan.txt" in h for h in hits), hits)

    def test_idle_connection_does_not_stop_the_listener_and_quit_exits(self):
        # Gate 2 D3
        b = Daemon(self.t, "beta", http=False)
        self.ds.append(b)
        idle = socket.create_connection(("127.0.0.1", b.port))
        time.sleep(0.3)
        t0 = time.time()
        self.assertEqual(self.raw(b, "GET", API + "/info", tls=True)[0], 200)
        self.assertLess(time.time() - t0, 2)
        b.p.stdin.close()                                   # the shell went away
        b.p.wait(4)
        idle.close()
        self.assertEqual(b.p.returncode, 0)

    def test_negative_length_and_slow_body_are_cut_off(self):
        # Gate 2 D4
        b = Daemon(self.t, "beta", NYXUS_NEARBY_REQ_TIMEOUT="1")
        self.ds.append(b)
        s = socket.create_connection(("127.0.0.1", b.port))
        s.sendall(b"POST " + API.encode() + b"/register HTTP/1.1\r\nHost: x\r\nContent-Length: -1\r\n\r\n")
        s.settimeout(3)
        self.assertIn(b" 400 ", s.recv(200))
        s.close()
        s = socket.create_connection(("127.0.0.1", b.port))
        s.sendall(b"POST " + API.encode() + b"/register HTTP/1.1\r\nHost: x\r\nContent-Length: 100\r\n\r\n{")
        s.settimeout(5)
        t0 = time.time()
        data = s.recv(200)                                  # the server gives up on the stalled body
        self.assertLess(time.time() - t0, 4)
        self.assertTrue(data == b"" or b" 400 " in data, data)
        s.close()

    def test_device_table_is_capped_and_updates_are_coalesced(self):
        # Gate 2 D4: 300 fake /register calls -> at most 64 devices, a handful of device events.
        # Q-034c: one address holds at most 4 entries, so the flood comes from 30 loopback addresses.
        b = Daemon(self.t, "beta")
        self.ds.append(b)
        one = http.client.HTTPConnection("127.0.0.1", b.port, timeout=10, source_address=("127.0.0.9", 0))
        for i in range(20):
            one.request("POST", API + "/register", json.dumps({"alias": "one%d" % i, "fingerprint": os.urandom(32).hex(), "port": 1}),
                        {"Content-Type": "application/json"})
            one.getresponse().read()
        one.close()
        time.sleep(1.5)
        b.cmd(cmd="scan")
        self.assertEqual(len(b.wait("devices", pred=lambda e: len(e["devices"]) >= 4)["devices"]), 4)
        b.cmd(cmd="scan")
        time.sleep(1.2)
        while True:
            try:
                b.seen.append(b.q.get_nowait())
            except queue.Empty:
                break
        self.assertEqual(max(len(e["devices"]) for e in b.seen if e["event"] == "devices"), 4, "one address: 4 entries at most")
        for i in range(300):
            if i % 10 == 0:
                c = http.client.HTTPConnection("127.0.0.1", b.port, timeout=10, source_address=("127.0.0.%d" % (10 + i // 10), 0))
            c.request("POST", API + "/register", json.dumps({"alias": "spam%d" % i, "fingerprint": os.urandom(32).hex(), "port": 1}),
                      {"Content-Type": "application/json"})
            c.getresponse().read()
            if i % 10 == 9:
                c.close()
        time.sleep(2.5)
        b.cmd(cmd="scan")
        # Q-034c D2: new unverified devices are let in NEW_UNVERIFIED (12) per window, so the flood of 300
        # gives at most 4 (the first address) + 12 within this test; the table cap is tested below
        last = b.wait("devices", pred=lambda e: len(e["devices"]) >= 16)
        self.assertEqual(len(last["devices"]), 16)
        while True:
            try:
                b.seen.append(b.q.get_nowait())
            except queue.Empty:
                break
        self.assertLess(len([e for e in b.seen if e["event"] == "devices"]), 40)

    def test_table_cap_and_a_flood_never_evicts(self):
        # Q-034c D1/D2: with the rate limit opened up, the table still stops at 64, and a flood of new
        # claims never pushes out an entry that is there (the eviction primitive behind the D1 attack)
        b = Daemon(self.t, "beta", NYXUS_NEARBY_NEW_WINDOW="0.001")
        self.ds.append(b)
        def reg(src, fp, alias):
            c = http.client.HTTPConnection("127.0.0.1", b.port, timeout=10, source_address=(src, 0))
            c.request("POST", API + "/register", json.dumps({"alias": alias, "fingerprint": fp, "port": 1, "protocol": "http"}),
                      {"Content-Type": "application/json"})
            c.getresponse().read(); c.close()
        first = os.urandom(32).hex()
        reg("127.0.0.8", first, "laptop")
        for i in range(200):
            reg("127.0.%d.%d" % (1 + i // 200, 10 + i // 4), os.urandom(32).hex(), "spam%d" % i)
        time.sleep(1.5)
        b.cmd(cmd="scan")
        last = b.wait("devices", pred=lambda e: len(e["devices"]) >= 64)
        self.assertEqual(len(last["devices"]), 64)
        self.assertIn(first, [d["fingerprint"] for d in last["devices"]], "the first device was evicted by the flood")

    def test_token_works_once_and_idle_session_closes(self):
        # Gate 2 D5
        b = Daemon(self.t, "beta", NYXUS_NEARBY_IDLE="1.5")
        self.ds.append(b)
        res = {}
        th = threading.Thread(target=lambda: res.update(r=self.offer(b, {"a": {"id": "a", "fileName": "a.bin", "size": 4, "fileType": "x"},
                                                                         "b": {"id": "b", "fileName": "b.bin", "size": 4, "fileType": "x"}})))
        th.start()
        b.cmd(cmd="accept", id=b.wait("incoming")["id"])
        th.join(10)
        ans = json.loads(res["r"][1])
        up = lambda: self.raw(b, "POST", "%s/upload?sessionId=%s&fileId=a&token=%s" % (API, ans["sessionId"], ans["files"]["a"]), b"AAAA")[0]
        self.assertEqual([up() for _ in range(4)], [200, 403, 403, 403])
        self.assertEqual(sorted(p.name for p in b.dir.iterdir()), ["a.bin"])
        ev = b.wait("cancelled", timeout=5)                 # the sender went quiet: the slot is freed
        self.assertEqual(ev["reason"], "idle")
        th2 = threading.Thread(target=lambda: res.update(r2=self.offer(b, {"z": {"id": "z", "fileName": "z", "size": 1, "fileType": "x"}})))
        th2.start()
        b.cmd(cmd="decline", id=b.wait("incoming")["id"])
        th2.join(10)
        self.assertEqual(res["r2"][0], 403)

    def test_existing_part_file_and_symlink_are_never_touched(self):
        # Gate 2 D6
        b = Daemon(self.t, "beta")
        self.ds.append(b)
        b.dir.mkdir(parents=True)
        (b.dir / "report.pdf.part").write_text("MY HALF DOWNLOAD")
        outside = self.t / "outside.txt"
        outside.write_text("ORIGINAL")
        (b.dir / "notes.txt.part").symlink_to(outside)
        (b.dir / "taken.txt").symlink_to(outside)           # a symlink sitting on the final name, too
        res = {}
        files = {k: {"id": k, "fileName": n, "size": 4, "fileType": "x"} for k, n in (("a", "report.pdf"), ("b", "notes.txt"), ("c", "taken.txt"))}
        th = threading.Thread(target=lambda: res.update(r=self.offer(b, files)))
        th.start()
        b.cmd(cmd="accept", id=b.wait("incoming")["id"])
        th.join(10)
        ans = json.loads(res["r"][1])
        for k in files:
            self.assertEqual(self.raw(b, "POST", "%s/upload?sessionId=%s&fileId=%s&token=%s" % (API, ans["sessionId"], k, ans["files"][k]), b"EVIL")[0], 200)
        b.wait("received")
        self.assertEqual((b.dir / "report.pdf.part").read_text(), "MY HALF DOWNLOAD")
        self.assertEqual(outside.read_text(), "ORIGINAL")
        self.assertTrue((b.dir / "taken.txt").is_symlink())
        self.assertEqual((b.dir / "taken (2).txt").read_bytes(), b"EVIL")
        self.assertEqual(sorted(p.name for p in b.dir.iterdir()),
                         ["notes.txt", "notes.txt.part", "report.pdf", "report.pdf.part", "taken (2).txt", "taken.txt"])


class Tls(Base):
    def test_https_transfer_and_fingerprint_is_cert_hash(self):
        a, b = self.pair(http=False)
        self.assertEqual(b.ready["protocol"], "https")
        ctx = ssl._create_unverified_context()
        c = http.client.HTTPSConnection("127.0.0.1", b.port, context=ctx)
        c.request("GET", API + "/info")
        c.getresponse().read()
        self.assertEqual(hashlib.sha256(c.sock.getpeercert(binary_form=True)).hexdigest(), b.fp)
        c.close()
        a.cmd(cmd="send", id="j", to=b.fp, paths=[self.file("s.txt", b"secret")])
        b.cmd(cmd="accept", id=b.wait("incoming")["id"])
        b.wait("received")
        self.assertEqual((b.dir / "s.txt").read_bytes(), b"secret")

    def test_changed_identity_blocks_send(self):
        a, b = self.pair(http=False)
        port, old_fp = b.port, b.fp
        b.stop()
        c = Daemon(self.t, "gamma", http=False, port=port)       # a different device now answers on that address
        self.ds.append(c)
        self.assertNotEqual(c.fp, old_fp)
        a.cmd(cmd="send", id="j", to=old_fp, paths=[self.file("a.txt", b"private")])
        self.assertIn("identity changed", a.wait("failed")["error"])
        time.sleep(0.5)
        self.assertNotIn("incoming", [e["event"] for e in c.seen], "the impostor must not even see the offer")
        self.assertFalse(c.dir.exists() and any(c.dir.iterdir()))


class Misc(unittest.TestCase):
    def mod(self):
        spec = importlib.util.spec_from_file_location("nio", NIO)
        m = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(m)
        return m

    def test_safe_name(self):
        m = self.mod()
        for raw, want in (("a.txt", "a.txt"), ("../../x", "x"), ("C:\\dir\\f.doc", "f.doc"), ("..", "file"), ("", "file"), ("a\x00b\n.txt", "ab.txt"), ("/", "file"), ("\u202egnp.exe", "gnp.exe")):
            self.assertEqual(m.safe_name(raw), want, raw)
        self.assertLessEqual(len(m.safe_name("a" * 500).encode()), 200)
        # Q-034c D9: the cap is in BYTES, cut on a character boundary, extension kept
        for raw in ("\u6587" * 100 + ".txt", "\U0001f600" * 90, "\u00e9" * 300 + ".jpeg", "x" * 10 + "\u6587" * 120):
            n = m.safe_name(raw)
            self.assertLessEqual(len(n.encode("utf-8")), 200, raw[:5])
            n.encode("utf-8")                      # whole characters only
            if raw.endswith((".txt", ".jpeg")):
                self.assertTrue(n.endswith(raw[raw.rindex("."):]), n[-8:])
        self.assertEqual(m.safe_name("a\ud800b.txt"), "ab.txt")     # a lone surrogate can not be a file name

    def test_place_file_and_human(self):
        m = self.mod()
        with tempfile.TemporaryDirectory() as d:
            (Path(d) / "a.txt").write_text("1")
            (Path(d) / ".t").write_text("2")
            dfd = os.open(d, os.O_RDONLY | os.O_DIRECTORY)
            try:
                self.assertEqual(m.place_file(dfd, ".t", "a.txt"), "a (2).txt")
            finally:
                os.close(dfd)
            self.assertEqual((Path(d) / "a.txt").read_text(), "1")
            self.assertFalse((Path(d) / ".t").exists())
        self.assertEqual(m.human(999), "999 B")
        self.assertEqual(m.human(1_500_000), "1.5 MB")

    def test_port_busy_reports_and_exits(self):
        with tempfile.TemporaryDirectory() as d:
            a = Daemon(Path(d), "alpha")
            try:
                p = subprocess.run(["/usr/bin/python3", "-I", str(NIO), "daemon", "--dir", d + "/x", "--port", str(a.port), "--http", "--no-multicast", "--state", d + "/s2"],
                                   capture_output=True, text=True, timeout=10, env={"PATH": str(HERE / "stubs")}, input="")
                self.assertEqual(p.returncode, 1)
                self.assertIn("in use", json.loads(p.stdout.splitlines()[0])["error"])
            finally:
                a.stop()

    def test_no_privilege_tools_in_source(self):
        src = "\n".join(NIO.read_text().splitlines()[1:])
        for bad in ("sudo", "pkexec", "systemctl", "firewall-cmd", "busctl", "nmcli", "rfkill"):
            self.assertNotIn(bad, src)

    def test_identity_files_are_private(self):
        with tempfile.TemporaryDirectory() as d:
            m = self.mod()
            os.environ["PATH"] = str(HERE / "stubs")             # sealed: stand-ins only
            fp, crt, key = m.make_identity(Path(d) / "s", True)
            self.assertEqual(oct(os.stat(key).st_mode & 0o777), "0o600")
            self.assertEqual(oct(os.stat(Path(d) / "s").st_mode & 0o777), "0o700")
            self.assertEqual(len(fp), 64)
            self.assertEqual(m.make_identity(Path(d) / "s", True)[0], fp)      # stable across restarts


if __name__ == "__main__":
    unittest.main(verbosity=1)
