#!/usr/bin/env python3
"""T-0038 (PRP-0046, 0047, 0048): retired modes stay out, the Help book describes what ships, nyxus-house ships.

  1. Ten-Foot Mode is gone from Settings, the search index, the strings and Prefs; nothing reads floor_enabled,
     and the arcade session variable is not read by Prefs.
  2. Help: every slug an app's "?" opens is a topic, every "open the app" button in Help.qml belongs to a topic, no
     retired name is in the book, every topic is in a known category, and every `Settings > **Page**` is a real page.
  3. bin/nyxus-house is a system tool: there, executable, in no personal list, and the ship-drift gate has no
     exception for it, so the gate fails if it goes missing.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_p1_auditfix1.py     (exit 0 = PASS)
"""
import json, os, pathlib, re, subprocess, sys, tempfile

repo = pathlib.Path(__file__).resolve().parent.parent
qs = repo / "quickshell"
sys.dont_write_bytecode = True
sys.path.insert(0, str(qs))
import nyxus_help_content as book

bad = []
def ok(cond, msg):
    if not cond: bad.append(msg)
    print(("ok    " if cond else "FAIL  ") + msg)
def read(p): return (repo / p).read_text(encoding="utf-8")

# ---------------------------------------------------------------- 1. Ten-Foot Mode and the arcade hook
prefs = read("quickshell/Prefs.qml")
for f in ("quickshell/Prefs.qml", "quickshell/SetPageDisplay.qml", "quickshell/SettingsIndex.qml"):
    t = re.sub(r"(?m)(^|\s)//.*$", "", re.sub(r"/\*.*?\*/", "", read(f), flags=re.S))      # code only; a comment may say what went
    ok(not re.search(r"ten.?foot|floor_?enabled", t, re.I), "%s: no Ten-Foot Mode and no floor_enabled" % f)
ok('env("NYXUS_ARCADE")' not in prefs, "Prefs does not read NYXUS_ARCADE")
left = [p.name for p in sorted((qs / "i18n").iterdir()) if p.suffix in (".pot", ".po", ".tsv") and re.search(r"ten.?foot", p.read_text(encoding="utf-8"), re.I)]
ok(not left, "i18n: no Ten-Foot string is left (%s)" % left)
ok(not any("nyxus-cards" in read("quickshell/" + f) for f in ("AppWindow.qml", "AppIconRule.qml")), "AppWindow and AppIconRule no longer name nyxus-cards")

# ---------------------------------------------------------------- 2. the Help book
slugs = [t.slug for t in book.TOPICS]
ok(len(slugs) == len(set(slugs)), "Help: no slug is used twice (%d topics)" % len(slugs))
m = re.search(r"function helpSlugFor\(icon\) \{(.*?)\n    \}", read("quickshell/AppWindow.qml"), re.S)
fn = m.group(1) if m else ""
mapped = dict(re.findall(r'"([\w-]+)":\s*"([\w-]+)"', fn))
fallback = re.findall(r'(?:return|:|\|\|)\s*"([a-z][\w-]*)"\s*;', fn)
ok(len(mapped) >= 15 and fallback, "AppWindow.helpSlugFor was read (%d apps, fallback %s)" % (len(mapped), fallback))
missing = sorted(s for s in set(mapped.values()) | set(fallback) if s not in book.BY_SLUG)
ok(not missing, "every slug helpSlugFor can return is a Help topic (missing: %s)" % missing)
want = {"nyxus-weather": "weather-app", "nyxus-viewer": "photos-app", "nyxus-archive": "archive-app", "nyxus-condition": "condition-app"}
ok(all(mapped.get(k) == v for k, v in want.items()), "Weather, Photos, Archive and Condition each open their own page")
help_qml = read("quickshell/Help.qml")
opens = re.findall(r'"([\w-]+)": \["[^"]+", function \(\) \{ Bus\.\w+\(', help_qml)
stray = sorted(s for s in opens if s not in book.BY_SLUG)
ok(len(opens) >= 8 and not stray, "every topic with an Open button in Help.qml is in the book (%d, stray: %s)" % (len(opens), stray))
bus = read("quickshell/Bus.qml")
calls = set(re.findall(r"Bus\.(open\w+)\(", help_qml))
ok(all(re.search(r"(?:signal|function) %s\b" % c, bus) for c in calls), "every Bus opener Help.qml calls exists (%s)" % sorted(calls))

BANNED = ("Floor", "Home Base", "Wallpaper Studio", "Cabinet", "Ten-Foot")
def text_of(t): return "\n".join(str(getattr(t, a)) for a in ("slug", "title", "category", "summary", "keywords", "body") if hasattr(t, a))
hits = ["%s: %s" % (t.slug, w) for t in book.TOPICS for w in BANNED if re.search(r"\b%s\b" % re.escape(w), text_of(t), re.I)]
ok(all(len(text_of(t)) > 200 for t in book.TOPICS), "the topics' own text was read (not an empty object)")
ok(not hits, "no retired name is in Help (%s)" % hits)
gone = {"homebase", "movies-page", "brain-app", "cards", "apps-small"}
ok(not gone & set(slugs), "the retired topics are gone")
dated = [t.slug for t in book.TOPICS if re.search(r"\b(Nov|November|Dec|December|Oct|October) 20\d\d\b", text_of(t))]
ok(not dated, "no Help topic is dated to a month (%s)" % dated)
nightly = [t.slug for t in book.TOPICS if re.search(r"every night|nightly", t.body + t.summary, re.I)]
ok(not nightly and "until you set it up" in book.BY_SLUG["backups"].body and 'title: qsTr("Back up every day")' in read("quickshell/SetPageBackup.qml"),
   "Help says backups are off until they are switched on, and names the real switch (%s)" % nightly)
ok("whats-new" in book.BY_SLUG and "settings-map" in book.BY_SLUG, "the two topics the shell opens by name are there")
cats = [c if isinstance(c, str) else c[0] for c in book.CATEGORIES]
ok(all(t.category in cats for t in book.TOPICS) and all(any(t.category == c for t in book.TOPICS) for c in cats),
   "every topic is in a known category and no category is empty (%s)" % cats)
titles = set(re.findall(r'title: qsTr\("([^"]+)"\)', read("quickshell/SettingsCatalog.qml")))
named = {(t.slug, re.sub(r"\s+", " ", p)) for t in book.TOPICS for p in re.findall(r"Settings\*{0,2}\s+▸\s+\*\*([^*]+)\*\*", t.body)}
wrong = sorted("%s: %s" % x for x in named if x[1] not in titles)
ok(len(named) > 15 and not wrong, "every `Settings > Page` in Help is a page in Settings (%d, wrong: %s)" % (len(named), wrong))

# ---------------------------------------------------------------- 3. nyxus-house ships
house = repo / "bin/nyxus-house"
ok(house.is_file() and os.access(house, os.X_OK), "bin/nyxus-house is there and executable")
ok("for f in bin/*; do" in read("packaging/nyxus-tools/PKGBUILD"), "the nyxus-tools package takes every file in bin/")
ok('find "${REPO_ROOT}/bin"' in read("iso-builder/build-iso.sh"), "the ISO takes every file in bin/")
ok(re.search(r"^bin nyxus-house\s+install\b", read("tools/root-drift.list"), re.M) is not None, "the installer list carries it (tools/root-drift.list)")
ok(re.search(r"^\S*\s*nyxus-house\b", read("tools/root-scripts.list"), re.M) is None,
   "it is not also in tools/root-scripts.list (install-root-scripts.sh --drifted refuses a name that is in both)")
ok(not (repo / "personal/bin/nyxus-house").exists() and "nyxus-house" not in read("scripts/check-personal.py") + read("scripts/personal-allow.txt"),
   "it is in no personal list")
ok("nyxus-house" not in read("scripts/ship-drift-allow.txt"), "the ship-drift gate has no exception for it")
with tempfile.TemporaryDirectory() as d:
    d = pathlib.Path(d); home = d / "home"; run = d / "run"; home.mkdir(); run.mkdir()
    (d / "map.json").write_text(json.dumps({"home": "HOME", "grid": [["WEB", "HOME"], ["FILES", "DESK"]]}))
    env = {"HOME": str(home), "XDG_RUNTIME_DIR": str(run), "PATH": "/usr/bin", "LANG": "C.UTF-8",
           "NYXUS_STATION_DRY": "1", "NYXUS_STATION_MAP": str(d / "map.json")}
    r = subprocess.run(["bash", str(house), "where"], env=env, capture_output=True, text=True, timeout=30)
    ok(r.returncode == 0 and json.loads(r.stdout or "{}").get("cols") == 2, "it runs in an empty home and reads a room map (rc %d)" % r.returncode)

print("test_p1_auditfix1: %s" % ("PASS" if not bad else "FAIL (%d)" % len(bad)))
sys.exit(1 if bad else 0)
