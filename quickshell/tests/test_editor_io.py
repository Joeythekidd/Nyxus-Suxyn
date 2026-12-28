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
# T-0247: a text that comes cut off (the shell ended in the middle of handing it over) is written nowhere
w = d / "whole.txt"; w.write_text("whole\n"); m = run("open", str(w))["mtime"]
r = run("save", str(w), json.dumps({"mtime": m, "len": 20}), stdin="who"); ok(not r["ok"] and w.read_text() == "whole\n", "a cut-off text is not saved")
run("backup", "t2", "6", stdin="kept ✓"); r = run("backup", "t2", "6", stdin="kep"); ok(not r["ok"] and run("restore", "t2")["text"] == "kept ✓", "a cut-off copy leaves the last good one")
r = run("save", str(w), json.dumps({"mtime": m, "len": len("a🌿b\n") + 1}), stdin="a🌿b\n"); ok(r["ok"] and w.read_text() == "a🌿b\n", "the length counts as the window counts (a leaf is two)")
# T-0247: which version of the file a save is meant for
r = run("save", str(w), json.dumps({"mtime": 0, "check": True}), stdin="x\n"); ok(r.get("conflict") and r.get("mtime") == run("stat", str(w))["files"][str(w)]["mtime"], "no known version is a conflict, with the disk's own")
r = run("save", str(w), json.dumps({"mtime": m, "check": True, "absent": True}), stdin="x\n"); ok(r.get("conflict") and w.read_text() == "a🌿b\n", "'save again' where the file is back is a conflict")
w.unlink(); r = run("save", str(w), json.dumps({"mtime": m, "check": True, "absent": True}), stdin="x\n"); ok(r["ok"] and w.read_text() == "x\n", "'save again' where it is gone saves")
# T-0247: what can not be read is never "gone" or "none"
ok("t2" in run("session").get("kept", []) and "t1" not in run("session").get("kept", []), "the session names the live copies")
run("backup", "t3", stdin=""); r = run("orphans"); ok([x["id"] for x in r["orphans"]] == ["t2"] and r.get("unread") == [], "an empty copy is nothing to bring back")
bd = base / "state/nyxus/editor/buffers"; (bd / "t2.txt").chmod(0); r = run("orphans"); ok(r.get("unread") == ["t2"] and not r["orphans"], "a copy that can not be read is named")
bd.chmod(0); r = run("restore", "t2"); ok(not r["ok"] and not r.get("gone"), "a closed folder is not 'no longer kept'")
ok(not run("orphans")["ok"] and run("session").get("keptBad") is True, "... nor 'nothing there'"); bd.chmod(0o700); (bd / "t2.txt").chmod(0o600)
sj = base / "state/nyxus/editor/session.json"; sj.chmod(0); r = run("session"); ok(r.get("note") and r.get("unread") is True, "a session that is closed to us is not a damaged one"); sj.chmod(0o600)
shut = d / "shut"; shut.mkdir(); (shut / "f.txt").write_text("f\n"); shut.chmod(0); r = run("stat", str(shut / "f.txt"))["files"][str(shut / "f.txt")]; ok(not r["exists"] and r.get("unread"), "a file in a closed folder is not 'deleted'")
r = run("save", str(shut / "f.txt"), json.dumps({"mtime": 5, "check": True}), stdin="x\n"); ok(not r["ok"] and not r.get("gone"), "... also when saving"); shut.chmod(0o700)
# PRP-0501: saving through a symlink updates the target atomically and preserves the symlink
real_dir = d / "dotfiles"; real_dir.mkdir()
real_f = real_dir / "config.conf"; real_f.write_text("old config\n"); os.chmod(real_f, 0o750)
link_f = d / "linked.conf"; os.symlink(real_f, link_f)
r = run("open", str(link_f)); ok(r["ok"] and r["text"] == "old config\n", "symlink open reads target")
r2 = run("save", str(link_f), json.dumps({"mtime": r["mtime"]}), stdin="new config\n")
ok(r2["ok"] and r2["path"] == str(link_f) and r2["name"] == "linked.conf", "symlink save reports link path/name")
ok(link_f.is_symlink() and os.readlink(link_f) == str(real_f), "symlink stays a symlink after save")
ok(real_f.read_text() == "new config\n", "symlink target gets the saved text")
ok((real_f.stat().st_mode & 0o777) == 0o750, "symlink target permissions kept")
# chained relative symlink
rel_link = d / "rel.conf"; os.symlink("linked.conf", rel_link)
r = run("open", str(rel_link))
r2 = run("save", str(rel_link), json.dumps({"mtime": r["mtime"]}), stdin="via chain\n")
ok(r2["ok"] and rel_link.is_symlink() and link_f.is_symlink() and real_f.read_text() == "via chain\n", "chained relative symlink preserves links and updates target")
# conflict check still applies through symlink
time.sleep(0.02); real_f.write_text("external\n")
os.utime(real_f, ns=(r2["mtime"] * 1000 + 5_000_000_000, r2["mtime"] * 1000 + 5_000_000_000))
r3 = run("save", str(link_f), json.dumps({"mtime": r2["mtime"]}), stdin="stale\n")
ok(not r3["ok"] and r3.get("conflict") and link_f.is_symlink() and real_f.read_text() == "external\n", "symlink save detects target conflict")
# read-only symlink target refused
os.chmod(real_f, 0o444); r = run("open", str(link_f))
r2 = run("save", str(link_f), json.dumps({"mtime": r["mtime"]}), stdin="denied\n")
ok(not r2["ok"] and "permission" in r2["error"] and link_f.is_symlink() and real_f.read_text() == "external\n", "read-only symlink target refused")
os.chmod(real_f, 0o644)
# dangling symlink: refused, target not created, link not clobbered
escape_t = d / "never-created" / "escape.txt"
dangling = d / "dangling.txt"; os.symlink(escape_t, dangling)
r = run("save", str(dangling), "{}", stdin="trap\n")
ok(not r["ok"] and dangling.is_symlink() and not escape_t.exists() and not escape_t.parent.exists(), "dangling symlink refused without creating target")
# symlink to directory and symlink loop refused
dir_link = d / "dirlink"; os.symlink(real_dir, dir_link)
r = run("save", str(dir_link), "{}", stdin="x\n")
ok(not r["ok"] and dir_link.is_symlink(), "symlink to folder refused")
loop_a, loop_b = d / "loop_a.txt", d / "loop_b.txt"
os.symlink(loop_b, loop_a); os.symlink(loop_a, loop_b)
r = run("save", str(loop_a), "{}", stdin="x\n")
ok(not r["ok"] and loop_a.is_symlink(), "symlink loop refused")
print(("editor-io: %d/%d FAILED" % (fails, n)) if fails else ("editor-io: %d checks PASS" % n)); sys.exit(1 if fails else 0)
