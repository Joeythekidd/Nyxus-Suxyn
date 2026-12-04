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
ok(clip.classify("#D96B3C")[0] == "color" and clip.classify("#D96B3C")[3]["color"].lower() == "#d96b3c", "hex -> colour")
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
print("PASS", n, "assertions")
