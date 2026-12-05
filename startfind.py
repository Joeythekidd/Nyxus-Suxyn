#!/usr/bin/env python3
"""startfind.py - the whole-home file index behind Start search (audit C1).

  startfind.py q <query>      JSON: {"files":[...],"dirs":[...],"total":N,"state":"ok|building|none"}
  startfind.py ensure [SEC]   rebuild in the background when the index is older than SEC (default 300)
  startfind.py build          rebuild now (nice 19, idle IO) - used by the timer and by `ensure`
  startfind.py stat           JSON: {"count":N,"age":SEC|null,"building":bool,"files":bool,"hidden":bool,"exclude":[...]}

Settings > Privacy & security > Search (set-coverage-1205) owns three keys in ~/.config/nyxus/settings.json,
read here on every call (a missing key is the shipped default):
  search_files   (bool, true)  Start looks in your files at all; false answers every query with state "off"
  search_hidden  (bool, true)  a query that starts with "." also searches hidden entries
  search_exclude (list, [])    folders left out: never written to the index, and dropped from every answer

The index is one text file of absolute paths under $HOME (folders end in "/"), written atomically
to ~/.cache/nyxus/startfind/index.txt. It skips every dot-entry (so .cache, .local/share/Trash,
.git ...), node_modules, __pycache__ and a Cargo `target`. A query that starts with "." searches
dot-entries too, live and capped (they are not in the index). Nothing here writes outside the
cache directory, and nothing is ever deleted.
"""
import json, os, re, shutil, subprocess, sys, time

HOME = os.path.expanduser("~")
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.join(HOME, ".cache"), "nyxus", "startfind")
IDX = os.path.join(CACHE, "index.txt")
LOCK = os.path.join(CACHE, "build.lock")
SKIP = {"node_modules", "__pycache__", ".git", ".cache"}
SETTINGS = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(HOME, ".config"), "nyxus", "settings.json")
MAX_FILES = 60      # candidates examined per query after ranking
OUT_FILES = 12
OUT_DIRS = 8


def prefs():
    """the three Search keys, defaults filled in; an unreadable file is the defaults (never an error)."""
    try:
        with open(SETTINGS, encoding="utf-8") as f:
            d = json.load(f)
    except (OSError, ValueError):
        d = {}
    if not isinstance(d, dict):
        d = {}
    ex = d.get("search_exclude", [])
    out = []
    for p in ex if isinstance(ex, list) else []:
        p = os.path.expanduser(str(p)).rstrip("/")
        if p.startswith("/") and p not in out:
            out.append(p)
    return {"files": d.get("search_files", True) is not False,
            "hidden": d.get("search_hidden", True) is not False,
            "exclude": out}


def excluded(path, ex):
    """True when path (a line of the index: folders end in "/") is one of the left-out folders or inside one."""
    p = path.rstrip("\n")
    for e in ex:
        if p == e or p == e + "/" or p.startswith(e + "/"):
            return True
    return False


def build():
    pr = prefs()
    if not pr["files"]:
        return                                 # file search is off: nothing is indexed
    os.makedirs(CACHE, exist_ok=True)
    ex = pr["exclude"]
    # one build at a time
    try:
        if time.time() - os.path.getmtime(LOCK) < 600:
            return
    except OSError:
        pass
    open(LOCK, "w").write(str(os.getpid()))
    tmp = IDX + ".%d.tmp" % os.getpid()
    n = 0
    try:
        fd = shutil.which("fd")
        with open(tmp, "w", encoding="utf-8", errors="surrogateescape") as out:
            if fd:
                cmd = [fd, "--no-ignore", "--type", "f", "--type", "d", "--type", "l", "--absolute-path",
                       "--exclude", "node_modules", "--exclude", "__pycache__", "--exclude", ".git",
                       ".", HOME]
                p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
                for raw in p.stdout:
                    line = raw.decode("utf-8", "surrogateescape")
                    if ex and excluded(line, ex):
                        continue
                    out.write(line)
                    n += 1
                p.wait()
            else:
                for dp, dns, fns in os.walk(HOME, followlinks=False):
                    dns[:] = [d for d in dns if not d.startswith(".") and d not in SKIP
                              and not (ex and excluded(os.path.join(dp, d), ex))]
                    for d in dns:
                        out.write(os.path.join(dp, d) + "/\n"); n += 1
                    for f in fns:
                        if not f.startswith("."):
                            out.write(os.path.join(dp, f) + "\n"); n += 1
        os.replace(tmp, IDX)
    finally:
        for p in (tmp, LOCK):
            try: os.unlink(p)
            except OSError: pass


def age():
    try: return time.time() - os.path.getmtime(IDX)
    except OSError: return None


def ensure(maxage):
    if not prefs()["files"]:
        return False
    a = age()
    if a is not None and a < maxage:
        return False
    try:
        if time.time() - os.path.getmtime(LOCK) < 600:
            return False                       # already building
    except OSError:
        pass
    os.makedirs(CACHE, exist_ok=True)
    cmd = [sys.executable, os.path.abspath(__file__), "build"]
    if shutil.which("ionice"): cmd = ["ionice", "-c3"] + cmd
    if shutil.which("nice"): cmd = ["nice", "-n", "19"] + cmd
    subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                     start_new_session=True)
    return True


def score(path, words, isdir):
    """Lower is better. None = no match."""
    p = path[:-1] if isdir else path
    low = p.lower()
    base = low.rsplit("/", 1)[-1]
    for w in words:
        if w not in low:
            return None
    s = 0
    for w in words:
        if base == w or base.rsplit(".", 1)[0] == w: s += 0
        elif base.startswith(w): s += 1
        elif re.search(r"[\s._\-(\[]" + re.escape(w), base): s += 2
        elif w in base: s += 3
        else: s += 6                     # only the folder part matched
    depth = p.count("/")
    pen = 0
    rel = low[len(HOME) + 1:] if low.startswith(HOME.lower() + "/") else low
    if rel.split("/", 1)[0] in ("documents", "desktop", "downloads", "pictures", "music", "videos", "projects"):
        pen -= 1
    return (s, depth + pen, len(base))


def hidden_hits(query):
    fd = shutil.which("fd")
    if not fd:
        return []
    q = query.strip()
    cmd = [fd, "-H", "--no-ignore", "--absolute-path", "-i", "--max-results", "300",
           "-E", ".cache", "-E", "Trash", "-E", ".git", "-E", "node_modules", "-E", ".local/share", "--", re.escape(q), HOME]
    try:
        r = subprocess.run(cmd, capture_output=True, timeout=6)
    except Exception:
        return []
    return r.stdout.decode("utf-8", "surrogateescape").splitlines()


def stat():
    pr = prefs()
    count = 0
    try:
        with open(IDX, "rb") as f:
            for _ in f:
                count += 1
    except OSError:
        count = 0
    a = age()
    try:
        building = time.time() - os.path.getmtime(LOCK) < 600
    except OSError:
        building = False
    return {"count": count, "age": None if a is None else int(a), "building": building,
            "files": pr["files"], "hidden": pr["hidden"], "exclude": pr["exclude"]}


def query(q):
    q = q.strip()
    words = [w for w in q.lower().split() if w]
    if not words:
        return {"files": [], "dirs": [], "total": 0, "state": "ok"}
    pr = prefs()
    if not pr["files"]:
        return {"files": [], "dirs": [], "total": 0, "state": "off"}
    ex = pr["exclude"]
    lines = None
    state = "ok"
    if q.startswith(".") and not pr["hidden"]:
        return {"files": [], "dirs": [], "total": 0, "state": "ok"}
    if q.startswith("."):
        lines = hidden_hits(q)
        words = [q.lower()]
    else:
        a = age()
        if a is None:
            ensure(0)
            return {"files": [], "dirs": [], "total": 0, "state": "building"}
        if a > 900:
            ensure(900)
        key0 = max(words, key=len)
        try:
            if shutil.which("grep"):          # C-speed prefilter on the longest word
                r = subprocess.run(["grep", "-a", "-i", "-F", "--", key0, IDX], capture_output=True, timeout=10)
                lines = r.stdout.decode("utf-8", "surrogateescape").split("\n")
            else:
                with open(IDX, encoding="utf-8", errors="surrogateescape") as f:
                    lines = f.read().split("\n")
        except (OSError, subprocess.SubprocessError):
            return {"files": [], "dirs": [], "total": 0, "state": "none"}
    # a cheap pre-filter on the first (longest) word before scoring
    key = max(words, key=len)
    scored = []
    total = 0
    for ln in lines:
        if not ln:
            continue
        if key not in ln.lower():
            continue
        if ex and excluded(ln, ex):
            continue
        isdir = ln.endswith("/")
        sc = score(ln, words, isdir)
        if sc is None:
            continue
        total += 1
        scored.append((sc, ln, isdir))
    scored.sort(key=lambda t: t[0])
    files, dirs = [], []
    for sc, ln, isdir in scored:
        if len(files) >= OUT_FILES and len(dirs) >= OUT_DIRS:
            break
        path = ln[:-1] if isdir else ln
        bucket = dirs if isdir else files
        if len(bucket) >= (OUT_DIRS if isdir else OUT_FILES):
            continue
        try:
            st = os.stat(path)               # a file deleted since the index was built is dropped
        except OSError:
            continue
        bucket.append({"name": os.path.basename(path), "path": path, "dir": os.path.dirname(path),
                       "mtime": int(st.st_mtime), "size": st.st_size})
    return {"files": files, "dirs": dirs, "total": total, "state": state}


def main(a):
    cmd = a[0] if a else ""
    if cmd == "build":
        build()
    elif cmd == "ensure":
        ensure(float(a[1]) if len(a) > 1 else 300)
    elif cmd == "q":
        print(json.dumps(query(" ".join(a[1:])), ensure_ascii=True))
    elif cmd == "stat":
        print(json.dumps(stat(), ensure_ascii=True))
    else:
        print(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
