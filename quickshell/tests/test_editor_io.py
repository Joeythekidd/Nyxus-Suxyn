#!/usr/bin/env python3
"""python3 tests/test_editor_io.py — editor-io.py: decode/encode round trips, atomic save, conflicts, session buffers, recent."""
import json, os, subprocess, sys, tempfile, time
from pathlib import Path
HERE = Path(__file__).resolve().parent.parent
IO = str(HERE / "editor-io.py")
base = Path(os.environ.get("EDITOR_TEST_DIR") or tempfile.mkdtemp(prefix="edtest-", dir=os.environ.get("TMPDIR")))
env = dict(os.environ, XDG_CONFIG_HOME=str(base / "cfg"), XDG_STATE_HOME=str(base / "state"))
fails = 0; n = 0
def run(*a, stdin=None):
    r = subprocess.run([sys.executable, IO] + list(a), input=stdin, capture_output=True, text=True, env=env)
    return json.loads(r.stdout)
def ok(c, what):
    global fails, n
    n += 1
    if not c: fails += 1; print("FAIL", what)
d = base / "docs"; d.mkdir(parents=True, exist_ok=True)
(d / "crlf.txt").write_bytes(b"one\r\ntwo\r\n")
(d / "latin.txt").write_bytes("caf\xe9\n".encode("latin-1"))
(d / "bom.txt").write_bytes(b"\xef\xbb\xbfhi\n")
(d / "bin.dat").write_bytes(b"\x00\x01\x02abc" * 10)
(d / "u16.txt").write_bytes("hé\n".encode("utf-16"))
r = run("open", str(d / "crlf.txt")); ok(r["ok"] and r["text"] == "one\ntwo\n" and r["eol"] == "crlf", "crlf open")
# a JavaScript number holds integers exactly only up to 2**53: the mtime must survive the round trip through QML
ok(0 < r["mtime"] < 2 ** 53 and float(r["mtime"]) == r["mtime"], "mtime fits a JS number")
r2 = run("save", str(d / "crlf.txt"), json.dumps({"encoding": "utf-8", "eol": "crlf", "mtime": float(r["mtime"])}), stdin="one\ntwo\nthree\n")
ok(r2["ok"] and (d / "crlf.txt").read_bytes() == b"one\r\ntwo\r\nthree\r\n", "crlf kept on save")
r = run("open", str(d / "latin.txt")); ok(r["encoding"] == "latin-1" and r["text"] == "café\n", "latin-1 detect")
r2 = run("save", str(d / "latin.txt"), json.dumps({"encoding": "latin-1", "eol": "lf", "mtime": r["mtime"]}), stdin="café ☃\n")
ok(not r2["ok"] and r2.get("encoding"), "latin-1 cannot hold a snowman -> plain error, file untouched")
ok((d / "latin.txt").read_bytes() == "caf\xe9\n".encode("latin-1"), "latin file untouched after refused save")
r = run("open", str(d / "bom.txt")); ok(r["bom"] and r["text"] == "hi\n", "utf-8 bom")
run("save", str(d / "bom.txt"), json.dumps({"encoding": "utf-8", "bom": True, "eol": "lf", "mtime": r["mtime"]}), stdin="hey\n")
ok((d / "bom.txt").read_bytes() == b"\xef\xbb\xbfhey\n", "bom kept")
r = run("open", str(d / "u16.txt")); ok(r["ok"] and r["encoding"] == "utf-16" and r["text"] == "hé\n", "utf-16 bom")
r = run("open", str(d / "bin.dat")); ok(not r["ok"] and r.get("binary"), "binary refused")
r = run("open", str(d)); ok(not r["ok"], "folder refused")
r = run("open", str(d / "nope.txt")); ok(not r["ok"] and "no longer" in r["error"], "missing file plain error")
# conflict: changed on disk after open
p = d / "c.txt"; p.write_text("a\n"); r = run("open", str(p)); time.sleep(0.02); p.write_text("other program\n")
os.utime(p, ns=(r["mtime"] + 5_000_000, r["mtime"] + 5_000_000))
r2 = run("save", str(p), json.dumps({"mtime": r["mtime"]}), stdin="mine\n"); ok(not r2["ok"] and r2.get("conflict"), "conflict detected")
ok(p.read_text() == "other program\n", "other program's text kept on conflict")
r3 = run("save", str(p), json.dumps({"mtime": r["mtime"], "force": True}), stdin="mine\n"); ok(r3["ok"] and p.read_text() == "mine\n", "force overwrite")
# permissions kept
q = d / "x.sh"; q.write_text("#!/bin/sh\n"); os.chmod(q, 0o750); r = run("open", str(q))
run("save", str(q), json.dumps({"mtime": r["mtime"]}), stdin="#!/bin/sh\necho hi\n"); ok((q.stat().st_mode & 0o777) == 0o750, "mode kept")
# read-only file refused
ro = d / "ro.txt"; ro.write_text("ro\n"); os.chmod(ro, 0o444); r = run("open", str(ro)); ok(r["writable"] is False, "read-only flagged")
r2 = run("save", str(ro), json.dumps({"mtime": r["mtime"]}), stdin="x\n"); ok(not r2["ok"] and "permission" in r2["error"], "read-only save refused")
os.chmod(ro, 0o644)
# new file (Save As to a fresh path)
nf = d / "sub" / "new.txt"; r = run("save", str(nf), "{}", stdin="fresh\n"); ok(r["ok"] and nf.read_text() == "fresh\n", "save as new path (folder made)")
# session buffers
r = run("backup", "t1", stdin="unsaved ✓\n"); ok(r["ok"], "backup")
ok(oct((base / "state/nyxus/editor/buffers").stat().st_mode & 0o777) == "0o700", "buffers folder private")
ok(run("restore", "t1")["text"] == "unsaved ✓\n", "restore live buffer")
run("unbackup", "t1"); r = run("restore", "t1"); ok(r["ok"] and r["from"] == "discarded", "discarded buffer still restorable")
run("setsession", json.dumps({"tabs": [{"id": "t1"}], "current": 0})); ok(run("session")["session"]["current"] == 0, "session round trip")
# prefs + recent
ok(run("prefs")["prefs"]["tabWidth"] == 4, "default prefs"); run("setprefs", json.dumps({"tabWidth": 2, "bogus": 1}))
pr = run("prefs")["prefs"]; ok(pr["tabWidth"] == 2 and "bogus" not in pr, "setprefs merges known keys only")
ok(run("recent")["recent"][0]["path"] == str(nf), "save adds to recent")
run("addrecent", str(p)); rr = run("recent")["recent"]; ok(rr[0]["path"] == str(p) and len([x for x in rr if x["path"] == str(p)]) == 1, "recent dedupe + front")
run("forget", str(p)); ok(all(x["path"] != str(p) for x in run("recent")["recent"]), "forget recent")
run("clearrecent"); ok(run("recent")["recent"] == [], "clear recent")
print(("editor-io: %d/%d FAILED" % (fails, n)) if fails else ("editor-io: %d checks PASS" % n)); sys.exit(1 if fails else 0)
