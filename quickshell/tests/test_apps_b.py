"""Q-039b logic tests: Clipboard (kind detection, 0600 files), Help (search), Sysmon (signal guard + really ending a child).
Run: python3 tests/test_apps_b.py   (no real data: temp HOME, sample strings only)"""
import importlib.util, io, json, os, pathlib, stat, subprocess, sys, tempfile, contextlib, time

ROOT = pathlib.Path(__file__).resolve().parent.parent
TMP = tempfile.mkdtemp(prefix="appsb-")
os.environ["HOME"] = TMP
os.environ["XDG_CACHE_HOME"] = TMP + "/.cache"
os.environ["XDG_STATE_HOME"] = TMP + "/.local/state"


def load(name, fn):
    s = importlib.util.spec_from_file_location(name, ROOT / fn)
    m = importlib.util.module_from_spec(s)
    sys.path.insert(0, str(ROOT))
    s.loader.exec_module(m)
    return m


def captured(fn, *a):
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf):
        fn(*a)
    return json.loads(buf.getvalue())


n = 0
def ok(c, m):
    global n
    assert c, m
    n += 1

# ── Clipboard ──
clip = load("clip", "clip-io.py")
ok(clip.classify("https://example.test/x")[0] == "link", "url -> link")
SAMPLE_HEX = "#" + "%02X%02X%02X" % (1, 2, 3)   # arbitrary test data, not a design colour
ok(clip.classify(SAMPLE_HEX)[0] == "color" and clip.classify(SAMPLE_HEX)[3]["color"].lower() == SAMPLE_HEX.lower(), "hex -> colour")
ok(clip.classify("[[ binary data 640x360 png ]]")[0] == "image", "cliphist image preview -> image")
ok(clip.classify("grocery list: milk, eggs")[0] == "text", "plain text")
ok(clip.classify("def f(x):\n    return x")[0] == "code", "code")
pins = pathlib.Path(TMP) / "pins" / "pins.json"
clip.PIN_FILE = pins
clip.save_pins([{"key": "k1", "text": "sample"}])
ok(stat.S_IMODE(pins.stat().st_mode) == 0o600, "pins.json is written 0600")
ok(clip.load_pins()[0]["key"] == "k1", "pins round-trip")
d = pathlib.Path(TMP) / ".cache" / "cliphist"; d.mkdir(parents=True)
(d / "db").write_bytes(b"x"); os.chmod(d / "db", 0o644); os.chmod(d, 0o755)
clip.CACHE = pathlib.Path(TMP) / ".cache"
clip._harden()
ok(stat.S_IMODE((d / "db").stat().st_mode) == 0o600 and stat.S_IMODE(d.stat().st_mode) == 0o700, "harden re-secures an old 0644 db to 0600/0700")

# ── Help ──
hp = load("hp", "help-io.py")
r = captured(hp.cmd_search, "")
ok(r["hits"] == [], "empty query -> no hits")
r = captured(hp.cmd_search, "wifi")
ok(r["ok"] and r["total"] >= 1 and all("slug" in h and "title" in h for h in r["hits"]), "search finds pages for 'wifi'")
r2 = captured(hp.cmd_search, "wifi zzqqxx")
ok(r2["total"] == 0, "every word must match (a nonsense word -> 0 hits)")
ok(captured(hp.cmd_search, "SHORTCUTS")["total"] >= 1, "case-insensitive")
first = captured(hp.cmd_list) if hasattr(hp, "cmd_list") else None

# ── Sysmon signal guard ──
sm = load("sm", "sysmon-io.py")
ok(sm._signal("1", "KILL")["error"] == "refused", "pid 1 refused")
ok(sm._signal("0", "TERM")["error"] == "refused", "pid 0 refused")
ok(sm._signal("abc", "TERM")["error"] == "bad pid", "bad pid")
ok(sm._signal("999999", "FOO")["error"] == "bad signal", "bad signal")
p = subprocess.Popen(["sleep", "60"])
res = sm._signal(str(p.pid), "TERM")
ok(res["ok"], "TERM delivered to our own child")
ok(p.wait(timeout=5) == -15, "child really ended by SIGTERM")
p = subprocess.Popen(["sleep", "60"])
ok(sm._signal(str(p.pid), "KILL")["ok"] and p.wait(timeout=5) == -9, "KILL ends the child")
ok(sm._signal(str(p.pid), "TERM")["error"] == "gone", "already gone reported, not crashed")
# exports: owner-only files, every process (no 600 cap)
for kind in ("json", "csv"):
    out = sm._export(kind, TMP + "/exp")
    ok(out["ok"] and (os.stat(out["path"]).st_mode & 0o777) == 0o600, "export %s written 0600" % kind)
ok(out["rows"] >= 1, "export lists processes")
src = (ROOT / "sysmon-io.py").read_text()
ok("cap=600" not in src, "export has no 600-process cap")
hq = TMP + "/hist"
sys.stdin = io.StringIO("t,cpu\n1,2\n")
oh = sm._export_history(hq)
ok(oh["ok"] and (os.stat(oh["path"]).st_mode & 0o777) == 0o600, "history export 0600")
# Help: spacer before each heading but the first; win.body untouched
hq = (ROOT / "Help.qml").read_text()
ok("readonly property string shownBody" in hq and "text: win.shownBody" in hq, "Help shows shownBody")
# Clipboard: every action follows what is VISIBLE (no hidden-entry Copy / Pin / Trash after a no-match search)
cq = (ROOT / "Clipboard.qml").read_text()
ok("readonly property string actRef: win.curEntry ? win.cur : \"\"" in cq, "actRef is empty unless the entry is visible")
fn = lambda name: cq.split("function " + name, 1)[1].split("\n    function ", 1)[0]
for name in ("copyCurrent", "pasteCurrent", "targets", "deleteKey", "saveCurrent"):
    body = fn(name)
    ok("win.cur." not in body and "win.cur," not in body and "[win.cur]" not in body, name + " never reads the raw cur")
ok("enabled: win.cur.length" not in cq, "header Copy / Pin / Trash gate on actRef, not cur")
ok("win.copyRef(win.cur," not in cq, "no direct copyRef on the raw cur")
print("PASS", n, "assertions")
