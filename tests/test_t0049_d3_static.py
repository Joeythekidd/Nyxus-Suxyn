#!/usr/bin/env python3
"""T-0049: the Settings findings of the final audit (T-0042, domain 3) that can be read off the tree.

  F-D3-07  every nyxus-* program the shell starts is on the image: the ISO build's OWN guard is replayed (its
           pipeline is lifted out of iso-builder/build-iso.sh and run against the same two sources the build
           stages /usr/local/bin from), and nyxus-mono-audio, the one that was missing, is checked by name
  F-D3-01  a Settings control's default is the default the shell runs on (the Accent row said "ice", the shell "white")
  F-D3-06  that rule is held by this test, and the two comments that rest on a gate name one that exists
  F-D3-05  scripts/check-settings-index.py at the repo root is no longer a second, disagreeing gate
  PRP-0073 (small): the System Monitor's empty Alerts line calls the app by its one name

On ship ce05028a each part fails (kept as the control log of the ticket).
"""
import hashlib, os, pathlib, re, shutil, subprocess, sys, tempfile

repo = pathlib.Path(__file__).resolve().parent.parent
QS = repo / "quickshell"
bad = 0
def ok(cond, msg):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg)
    if not cond: bad += 1

def text(p): return pathlib.Path(p).read_text(encoding="utf-8", errors="replace")

# ── F-D3-07 ──────────────────────────────────────────────────────────────────────────────────────────────────────────
def spawned() -> None:
    print("F-D3-07: every nyxus-* command the shell starts is on the image")
    iso = text(repo / "iso-builder/build-iso.sh")
    m = re.search(r'done < <\( (\{ grep -rhoE \'command:.*?\} \| sort -u) \)\n'
                  r'if \(\( \$\{#missing_cmds\[@\]\} \)\); then\n\s*die "the shell spawns commands that are not in the image', iso, re.S)
    ok(bool(m), "the build's spawned-command guard is where this test expects it (iso-builder/build-iso.sh)")
    if not m: return
    ok('find "${REPO_ROOT}/bin" -maxdepth 1 -type f -print0' in iso and '"${PROFILE_SRC}/airootfs/usr/local/bin"' in iso,
       "and the image's /usr/local/bin is still filled from repo bin/ (regular files) and the profile seed")
    with tempfile.TemporaryDirectory(prefix="t49s-") as d:
        stage = pathlib.Path(d) / "airootfs/usr/local/bin"; stage.mkdir(parents=True)
        seed = repo / "iso-builder/profile/airootfs/usr/local/bin"
        for src in (seed, repo / "bin"):                       # the build's order: the profile first, repo bin/ over it
            for f in sorted(src.iterdir()) if src.is_dir() else []:
                if f.is_file(): shutil.copy2(f, stage / f.name)
        r = subprocess.run(["bash", "-c", "set -o pipefail; " + m.group(1)], env={"PATH": os.environ.get("PATH", "/usr/bin"), "REPO_ROOT": str(repo), "LC_ALL": "C"},
                           capture_output=True, text=True)
        names = r.stdout.split()
        missing = [n for n in names if not (stage / n).exists()]
        ok(r.returncode == 0 and len(names) >= 30, "the guard's own pipeline runs and finds the commands (%d names, rc %d)" % (len(names), r.returncode))
        ok(not missing, "all %d are staged: %d of %d present%s" % (len(names), len(names) - len(missing), len(names), "" if not missing else "; MISSING " + " ".join(missing)))
    ok("nyxus-mono-audio" in names, "nyxus-mono-audio is one of them (Settings > Accessibility > Mono audio starts it by name)")
    mono = repo / "bin/nyxus-mono-audio"
    ok(mono.is_file() and os.access(mono, os.X_OK) and not (QS / "scripts/nyxus-mono-audio").exists(),
       "it lives in bin/ (the one place the package and the ISO both ship from), executable, with no second copy under quickshell/scripts")
    if mono.is_file():
        r = subprocess.run(["bash", "-n", str(mono)], capture_output=True, text=True)
        u = subprocess.run(["bash", str(mono), "no-such-verb"], capture_output=True, text=True,
                           env={"PATH": os.environ.get("PATH", "/usr/bin"), "HOME": tempfile.gettempdir(), "XDG_STATE_HOME": tempfile.mkdtemp(prefix="t49m-")})
        ok(r.returncode == 0 and u.returncode == 2 and "usage: nyxus-mono-audio on|off|status|apply" in u.stderr, "and it is the helper: it parses and answers a wrong verb with its usage line (rc %d)" % u.returncode)
    inst = text(QS / "scripts/install-a11y-input.sh")
    ok('"$HERE/nyxus-mono-audio"' not in inst and "exec-once = sh -c 'sleep 6; nyxus-mono-audio apply'" in inst,
       "the owner-run installer no longer copies a file that is not beside it, and still adds the login line")
    t = text(QS / "tests/test-mono-audio.sh")
    ok("$HERE/../scripts/nyxus-mono-audio" not in t and "$HERE/../../bin/nyxus-mono-audio" in t, "the helper's own sound test measures the bin/ copy")

# ── F-D3-01 / F-D3-06 ────────────────────────────────────────────────────────────────────────────────────────────────
def block_at(s: str, i: int) -> str:
    """The innermost { ... } that holds position i."""
    depth = 0; a = i
    while a > 0:
        a -= 1
        if s[a] == "}": depth += 1
        elif s[a] == "{":
            if depth == 0: break
            depth -= 1
    depth = 0; b = a
    while b < len(s):
        if s[b] == "{": depth += 1
        elif s[b] == "}":
            depth -= 1
            if depth == 0: break
        b += 1
    return s[a:b + 1]

LITERAL = re.compile(r'^(true|false|-?\d+(?:\.\d+)?|"[^"]*")$')
def norm(v: str) -> str:
    v = v.strip()
    return str(float(v)) if re.fullmatch(r"-?\d+(?:\.\d+)?", v) else v

# A page default that is NOT the adapter's literal, on purpose. Each row says why and is checked below where it can be.
REVIEWED = {
    "lock_scene": "computed on both sides (the theme decides); the adapter holds \"\", a value outside the accepted set",
    "quality_tier": "the adapter holds \"\" = never chosen, which Prefs.qualityTier reads as \"full\", the page's default",
}

def defaults() -> None:
    print("F-D3-01 / F-D3-06: a Settings control's default is the default the shell runs on")
    prefs = text(QS / "Prefs.qml")
    adapter = dict(re.findall(r"(?m)^\s+property (?:bool|int|real|string)\s+([a-z0-9_]+):\s*([^\n/]+?)\s*(?://.*)?$", prefs[prefs.index("JsonAdapter {"):]))
    ok(len(adapter) > 90 and adapter.get("accent_tone") == '"white"', "the adapter's defaults are read (%d keys; accent_tone %s)" % (len(adapter), adapter.get("accent_tone")))
    seen = 0; wrong = []; computed = []
    for f in sorted(QS.glob("SetPage*.qml")):
        s = re.sub(r"//[^\n]*", "", text(f))
        for m in re.finditer(r'\bkey:\s*"([a-z0-9_]+)"', s):
            k = m.group(1)
            d = re.search(r"\bdefaultValue:\s*([^\n;}]+)", block_at(s, m.start()))
            if not d or k not in adapter: continue
            v = d.group(1).strip(); seen += 1
            if not LITERAL.match(v): computed.append((f.name, k, v)); continue
            if norm(v) != norm(adapter[k]) and k not in REVIEWED: wrong.append("%s: %s says %s, the shell runs on %s" % (f.name, k, v, adapter[k]))
    ok(seen >= 30, "the controls with a key the adapter also holds are found (%d)" % seen)
    ok(not wrong, "every one of them states the adapter's default%s" % ("" if not wrong else ": " + "; ".join(wrong)))
    ok({k for _, k, _ in computed} <= set(REVIEWED), "a default that is computed, not a literal, is a reviewed case (%s)" % sorted({k for _, k, _ in computed}))
    # the shape Prefs.qml warns about (its `lockScene` comment): a computed default on the page, and an adapter default that is
    # itself an accepted value, so the shell's own rule for "not set" could never run
    acc = re.search(r"readonly property string lockScene: \(\[([^\]]*)\]", prefs)
    accepted = re.findall(r'"([a-z]+)"', acc.group(1)) if acc else []
    lock = text(QS / "SetPageScreenlock.qml")
    blk = block_at(lock, lock.index('key: "lock_scene"'))
    shown = re.findall(r'value:\s*"([a-z]+)"', blk)
    ok(accepted and adapter.get("lock_scene", "").strip('"') not in accepted, "lock_scene: the adapter's default (%s) is outside the accepted set %s, so the theme's rule answers for a key that is not set" % (adapter.get("lock_scene"), accepted))
    ok(sorted(shown) == sorted(accepted), "lock_scene: the page offers exactly the scenes the shell accepts (%s)" % shown)
    both = lambda t: re.search(r'markTheme === "alien" \? "ocular"\s*:\s*"sky"', t) is not None
    ok(both(prefs) and both(lock), "lock_scene: the page and the shell fall back the same way (alien: ocular, otherwise sky)")
    ok(re.search(r"readonly property string qualityTier: qualityTierSet \? adapter\.quality_tier : \"full\"", prefs) is not None
       and adapter.get("quality_tier") == '""', "quality_tier: not set reads as \"full\" in the shell, which is what the page shows")
    # the comments that rest the rule on a gate must name a file that is there
    for f in ("Prefs.qml", "SetPageScreenlock.qml"):
        s = re.sub(r"-\n\s*//\s*", "-", text(QS / f))            # a name wrapped over two comment lines
        cited = sorted(set(re.findall(r"`((?:scripts|tests)/[A-Za-z0-9_.-]+\.(?:py|sh))`", s)))
        gone = [c for c in cited if not ((repo / c).exists() or (QS / c).exists())]
        ok(cited and not gone, "%s: every gate its comments name exists (%s)%s" % (f, ", ".join(cited), "" if not gone else "; NOT IN THE TREE: " + ", ".join(gone)))

# ── F-D3-05 ──────────────────────────────────────────────────────────────────────────────────────────────────────────
def root_gate() -> None:
    print("F-D3-05: one settings-index gate, not two")
    env = {"PATH": os.environ.get("PATH", "/usr/bin"), "PYTHONDONTWRITEBYTECODE": "1", "LANG": "C.UTF-8"}
    def gate(p, *a): return subprocess.run([sys.executable, "-B", str(p), *a], capture_output=True, text=True, env=env)
    real, root = gate(QS / "scripts/check-settings-index.py"), gate(repo / "scripts/check-settings-index.py")
    ok(real.returncode == 0, "the gate check-all runs passes on this tree (rc %d)" % real.returncode)
    ok(root.returncode == real.returncode and root.stdout == real.stdout,
       "the repo-root path gives the same answer, word for word (rc %d: %s)" % (root.returncode, (root.stdout.strip().splitlines() or ["no output"])[-1][:90]))
    a, b = gate(QS / "scripts/check-settings-index.py", "--key", "appearance"), gate(repo / "scripts/check-settings-index.py", "--key", "appearance")
    ok(a.returncode == b.returncode and a.stdout == b.stdout and len(a.stdout) > 40,
       "arguments go through to it too (--key appearance: the same %d lines, rc %d and %d)" % (len(a.stdout.splitlines()), a.returncode, b.returncode))
    rep = gate(repo / "scripts/repair-settings-index.py")
    ok(rep.returncode == 0 and "added (missing): 0" in rep.stdout, "the repair tool beside it, which imports that path, still runs and finds nothing to repair (rc %d)" % rep.returncode)
    old = repo / "docs/history/check-settings-index-root-twin-1219.py.txt"
    sha = hashlib.sha256(old.read_bytes()).hexdigest() if old.is_file() else "no file"
    ok(sha == "7c381ed1bdaab294db48a3c103032a17dc9efad0108e7dc7262982320e85e212", "the old copy was archived byte for byte, not deleted (sha256 %s)" % sha[:16])
    note = repo / "docs/history/check-settings-index-root-twin-1219.md"
    ok(note.is_file() and "cp docs/history/check-settings-index-root-twin-1219.py.txt scripts/check-settings-index.py" in text(note) and sha in text(note),
       "and the note beside it says how to put it back")

# ── PRP-0073, the small part ─────────────────────────────────────────────────────────────────────────────────────────
def one_name() -> None:
    print("PRP-0073 (small): the System Monitor's empty Alerts line uses the app's one name")
    s = text(QS / "sysmon/SmOverview.qml")
    ok("No alerts this session. System Monitor watches CPU above" in s and ". Monitor watches" not in s, "it says \"System Monitor watches ...\"")
    for lang in ("es", "fr"):
        rows = [l for l in text(QS / "i18n" / (lang + ".tsv")).split("\n") if l.startswith("No alerts this session.")]
        ok(len(rows) == 1 and rows[0].startswith("No alerts this session. System Monitor watches") and len(rows[0].split("\t")) == 2 and rows[0].count("%") >= 10,
           "%s: the translation follows the new sentence (one row, placeholders kept)" % lang)

spawned(); defaults(); root_gate(); one_name()
print("\ntest_t0049_d3_static: %s" % ("PASS" if bad == 0 else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
