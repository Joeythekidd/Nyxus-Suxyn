#!/usr/bin/env python3
"""startfind.py - the search helper behind Start (audit C1; search v2, W2-16) and the shared Quick Look (W2-17).

  startfind.py q <query>      JSON: {"files":[...],"dirs":[...],"total":N,"state":"ok|building|none"}
                              (an entry found through a typing mistake carries "near": true)
  startfind.py c <query>      look INSIDE text documents: {"files":[{..., "line":N, "text":"..."}],"state":"ok|partial|none"}
  startfind.py ensure [SEC]   rebuild in the background when the index is older than SEC (default 300)
  startfind.py build          rebuild now (nice 19, idle IO) - used by `ensure` and by the resident
  startfind.py resident       stay, and keep the index up to date by itself (Start runs this; one per person)
  startfind.py used <key>     remember that <key> ("@file:/path", "@desk:id" ...) was opened. Start asks this only when
                              the person has turned it on (setting `start_learns`, off by default)
  startfind.py forget [key]   forget one entry, or everything (the file is removed)
  startfind.py look <path> [page]   what Quick Look shows for a PDF page (a PNG made by pdftoppm) or a text file

The index is one text file of absolute paths under $HOME (folders end in "/"), written atomically
to ~/.cache/nyxus/startfind/index.txt. It skips every dot-entry (so .cache, .local/share/Trash,
.git ...), node_modules, __pycache__ and a Cargo `target`. A query that starts with "." searches
dot-entries too, live and capped (they are not in the index).

The resident is told by the kernel (inotify) when something is made in, or moved into, a folder of the index, and a
second later the new name is in fresh.txt next to it; searches read both files. A folder that is new is watched as well.
Watches cost kernel memory, so there are at most WATCHES of them, the person's own folders and the shallow ones first.
What they can not cover (deeper folders, names that are gone) a new crawl does, when the computer is idle. It does not
poll: with nothing going on it wakes twice a minute to see whether the shell that started it is still there.

Ranking: the whole name, then its start, the start of a word in it, inside it, and last only the folders above it;
equal matches go by what was opened often and lately (when that is on), then by how near the home folder they are.
When fewer than FEW names match, names with a small typing mistake (one, or two in a long word) are added, ordered by
the number of mistakes and by the share of three-letter pieces (trigrams) they have in common with the query.

Searching inside documents happens only when it is asked for. It reads plain text under Documents, Desktop, Downloads,
Notes and Projects, keeps nothing, and leaves out dot-entries and files that look like keys or passwords.
What this writes: the index, the list of what was opened (~/.local/state/nyxus/start-usage.json, readable by its
owner only) and Quick Look's page pictures (in the session's own runtime folder). Nothing leaves the machine.
"""
import ctypes, errno, fcntl, hashlib, heapq, json, os, re, select, shutil, signal, stat, struct, subprocess, sys, tempfile, time

HOME = os.path.expanduser("~")
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.join(HOME, ".cache"), "nyxus", "startfind")
IDX = os.path.join(CACHE, "index.txt")
FRESH = os.path.join(CACHE, "fresh.txt")            # what the resident saw appear since the index was made
LOCK = os.path.join(CACHE, "build.lock")
RESIDENT = os.path.join(CACHE, "resident.lock")     # held while a resident runs; says "full" when it watches every folder
SKIP = {"node_modules", "__pycache__", ".git", ".cache"}
OUT_FILES = 12
OUT_DIRS = 8
CAP = 20000         # lines read per kind of match: a word that is in every other path must not hold Start up
FEW = 5             # fewer names than this: also look for names with a typing mistake
HOMELY = ("documents", "desktop", "downloads", "pictures", "music", "videos", "projects")

USAGE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.join(HOME, ".local", "state"), "nyxus", "start-usage.json")
HALF_LIFE = 14 * 86400.0
USAGE_MAX = 400

INSIDE = ("Documents", "Desktop", "Downloads", "Notes", "Projects")
TEXT_EXT = ("txt md markdown rst org tex csv tsv log json yaml yml toml ini conf cfg xml html htm css js ts jsx tsx qml py sh "
            "bash fish c h cpp hpp cc rs go java kt rb php pl lua sql srt vtt ics vcf").split()
SECRET = re.compile(r"(^\.|secret|passw|credential|token|private.?key|^id_(rsa|dsa|ecdsa|ed25519)|recovery.?(code|key)|"
                    r"kubeconfig|root-cred|wallet|seed.?phrase)", re.I)
INSIDE_SECS = 5.0
OUT_INSIDE = 12

_child = None


def _stopped(_sig, _frame):
    """Start stops an older search when the box moves on: the program it had started must not go on alone."""
    if _child is not None:
        try: _child.kill()
        except OSError: pass
    os._exit(143)


def _run(cmd, cap, secs):
    """The first `cap` lines a program prints, within `secs`; (lines, all of them?)."""
    global _child
    end = time.monotonic() + secs
    p = _child = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    guard = None
    try:
        signal.signal(signal.SIGALRM, lambda *_: p.kill())
        signal.setitimer(signal.ITIMER_REAL, max(0.05, secs))
        guard = True
        lines, whole = [], True
        for raw in p.stdout:
            lines.append(raw.decode("utf-8", "surrogateescape").rstrip("\n"))
            if len(lines) >= cap:
                whole = False
                break
        return lines, whole and time.monotonic() < end
    finally:
        if guard:
            signal.setitimer(signal.ITIMER_REAL, 0)
        p.kill()
        p.stdout.close()
        p.wait()
        _child = None


def build():
    os.makedirs(CACHE, exist_ok=True)
    began = time.time()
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
                try:
                    for raw in p.stdout:
                        line = raw.decode("utf-8", "surrogateescape")
                        out.write(line)
                        n += 1
                finally:
                    if sys.exc_info()[0]: p.kill()       # told to stop: fd must not go on alone
                    p.wait()
            else:
                for dp, dns, fns in os.walk(HOME, followlinks=False):
                    dns[:] = [d for d in dns if not d.startswith(".") and d not in SKIP]
                    for d in dns:
                        out.write(os.path.join(dp, d) + "/\n"); n += 1
                    for f in fns:
                        if not f.startswith("."):
                            out.write(os.path.join(dp, f) + "\n"); n += 1
        os.utime(tmp, (began, began))        # as old as its first line: what appeared while it was made is newer
        os.replace(tmp, IDX)
    finally:
        for p in (tmp, LOCK):
            try: os.unlink(p)
            except OSError: pass


def age():
    try: return time.time() - os.path.getmtime(IDX)
    except OSError: return None


def watched():
    """Is a resident running that watches every folder of the index?"""
    try:
        with open(RESIDENT) as f:
            try:
                fcntl.flock(f, fcntl.LOCK_SH | fcntl.LOCK_NB)
            except BlockingIOError:
                return f.read(4) == "full"
    except OSError:
        pass
    return False


def _quiet(cmd):
    """`cmd`, out of everybody's way."""
    if shutil.which("ionice"): cmd = ["ionice", "-c3"] + cmd
    if shutil.which("nice"): cmd = ["nice", "-n", "19"] + cmd
    return cmd


def ensure(maxage):
    a = age()
    if a is not None and (a < maxage or (a < 4 * CRAWL and watched())):
        return False
    try:
        if time.time() - os.path.getmtime(LOCK) < 600:
            return False                       # already building
    except OSError:
        pass
    os.makedirs(CACHE, exist_ok=True)
    subprocess.Popen(_quiet([sys.executable, os.path.abspath(__file__), "build"]), stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                     start_new_session=True)
    return True


# -- the resident: new files are found by themselves ----------------------------------------------------------------
CRAWL = 1800.0          # a new crawl after this long, longer for a very large index (see `Resident.every`)
WATCHES = 32768         # at most this many folders, and never more than half of what the kernel gives one person
FRESH_MAX = 20000       # more new names than this at once (a restore, a big checkout): crawl instead of listing them
SETTLE = 1.0            # new names are written this long after the first: most temporary files are gone again by then
IN_CREATE, IN_MOVED_FROM, IN_MOVED_TO, IN_ISDIR = 0x100, 0x40, 0x80, 0x40000000
IN_IGNORED, IN_Q_OVERFLOW = 0x8000, 0x4000
IN_WATCH = IN_CREATE | IN_MOVED_FROM | IN_MOVED_TO | 0x01000000 | 0x02000000      # | ONLYDIR | DONT_FOLLOW


def _skipped(name):
    return name.startswith(b".") or b"\n" in name or os.fsdecode(name) in SKIP


class Resident:
    """Paths are bytes in here: a name need not be text."""

    def __init__(self):
        self.libc = ctypes.CDLL(None, use_errno=True)
        self.fd = self.libc.inotify_init1(os.O_NONBLOCK | os.O_CLOEXEC)
        if self.fd < 0:
            raise OSError(ctypes.get_errno(), "inotify_init1")
        try:
            with open("/proc/sys/fs/inotify/max_user_watches") as f: self.most = min(WATCHES, int(f.read()) // 2)
        except (OSError, ValueError):
            self.most = min(WATCHES, 4096)
        self.home = os.fsencode(HOME)
        self.path, self.wd = {}, {}          # watch -> folder, folder -> watch
        self.fresh = {}                      # line -> when it was seen
        self.new = {}                        # lines not written yet
        self.since = 0.0                     # when the first of those came
        self.full = False
        self.index = None                    # which index file `sync` has seen
        self.child = None                    # a crawl that is running
        self.tried = 0.0                     # when the last one was started
        self.asked = None                    # since when one is wanted before its time (names were missed)
        self.last = 0.0                      # the last event

    # .. folders ..
    def watch(self, d, most):
        if d in self.wd:
            return True
        if len(self.wd) >= most:
            self.full = False
            return False
        wd = self.libc.inotify_add_watch(self.fd, d, IN_WATCH)
        if wd < 0:
            if ctypes.get_errno() == errno.ENOSPC:       # other programs have used them up: be content with these
                self.most = len(self.wd)
            if ctypes.get_errno() not in (errno.ENOENT, errno.ENOTDIR):
                self.full = False
            return False
        old = self.path.get(wd)
        if old is not None:                              # the same folder under its new name
            self.wd.pop(old, None)
        self.path[wd], self.wd[d] = d, wd
        return True

    def unwatch(self, d):
        """A folder was moved away: it and what is in it have other names now, or none."""
        under = d + b"/"
        for p in [p for p in self.wd if p == d or p.startswith(under)]:
            wd = self.wd.pop(p)
            self.path.pop(wd, None)
            self.libc.inotify_rm_watch(self.fd, wd)

    def adopt(self, top, since=None):
        """Watch a folder and note what is in it. With `since` it was in the index: only what came there after that."""
        todo = [top]
        while todo and len(self.fresh) < FRESH_MAX:
            d = todo.pop()
            self.watch(d, self.most)                     # first, so that nothing made from now on is missed
            try:
                with os.scandir(d) as it: found = list(it)
            except OSError:
                continue
            for e in found:
                if _skipped(e.name):
                    continue
                try:
                    if since is not None and d == top and e.stat(follow_symlinks=False).st_ctime < since:
                        continue
                    isdir = e.is_dir(follow_symlinks=False)
                except OSError:
                    continue
                self.note(e.path, isdir)
                if isdir:
                    todo.append(e.path)

    # .. names ..
    def note(self, path, isdir):
        line, now = path + (b"/" if isdir else b""), time.time()
        if line not in self.fresh:
            if len(self.fresh) >= FRESH_MAX:
                self.asked = self.asked or time.monotonic()
                return
            if not self.new:
                self.since = time.monotonic()
            self.new[line] = now
        self.fresh[line] = now

    def flush(self):
        seen, self.new, lines = self.new, {}, []
        for ln in seen:
            if os.path.lexists(ln.rstrip(b"/")): lines.append(ln)
            else: self.fresh.pop(ln, None)               # gone again: it is new when it comes back
        if lines:
            with open(FRESH, "ab") as f: f.write(b"\n".join(lines) + b"\n")

    def sync(self):
        """There is another index: forget the names it has, and watch its folders."""
        st = os.stat(IDX)
        self.index, made = (st.st_ino, st.st_mtime_ns), st.st_mtime - 2.0
        self.fresh = {ln: t for ln, t in self.fresh.items() if t >= made and os.path.lexists(ln.rstrip(b"/"))}
        self.new, self.asked = {}, None
        n = 0

        def folders():
            nonlocal n
            yield self.home
            with open(IDX, "rb") as f:
                for ln in f:
                    if ln.endswith(b"/\n"):
                        n += 1
                        yield ln[:-2]

        def order(d):
            rel = d[len(self.home) + 1:]
            return (0 if os.fsdecode(rel.split(b"/", 1)[0]).lower() in HOMELY else 1 if rel else -1, rel.count(b"/"))
        # a quarter is kept for folders that are made later
        room = self.most * 3 // 4
        best = heapq.nsmallest(room, folders(), key=order)
        self.full = n < room
        for d in best:
            if not self.watch(d, self.most):
                continue
            try:
                if os.lstat(d).st_mtime >= made:         # something came or went since the crawl passed here
                    self.adopt(d, made)
            except OSError: pass
        self.new = {}
        tmp = FRESH + ".tmp"
        with open(tmp, "wb") as f: f.writelines(ln + b"\n" for ln in self.fresh)
        os.replace(tmp, FRESH)
        self.say()

    def say(self):
        self.lock.seek(0)
        self.lock.truncate()
        self.lock.write("full" if self.full else "part")
        self.lock.flush()

    # .. what the kernel says ..
    def read(self):
        for _ in range(64):                              # then write down what there is, however much is going on
            try: buf = os.read(self.fd, 1 << 18)
            except BlockingIOError: return
            self.last, at, was = time.monotonic(), 0, self.full
            while at < len(buf):
                wd, mask, _, size = struct.unpack_from("iIII", buf, at)
                name = buf[at + 16:at + 16 + size].rstrip(b"\0")
                at += 16 + size
                if mask & IN_Q_OVERFLOW:
                    self.asked = self.asked or time.monotonic()
                elif mask & IN_IGNORED:                  # the folder is gone
                    d = self.path.pop(wd, None)
                    if d is not None and self.wd.get(d) == wd: del self.wd[d]
                elif wd in self.path and name and not _skipped(name):
                    p = self.path[wd] + b"/" + name
                    if mask & IN_MOVED_FROM:
                        if mask & IN_ISDIR: self.unwatch(p)
                    else:
                        self.note(p, bool(mask & IN_ISDIR))
                        if mask & IN_ISDIR: self.adopt(p)
            if self.full != was:
                self.say()

    # .. the crawl ..
    def every(self):
        """How often to crawl: a large index is a large file to write, so less often (at most every six hours)."""
        try: size = os.path.getsize(IDX)
        except OSError: size = 0
        return min(max(CRAWL, 21600.0), CRAWL * max(1.0, size / 32e6))

    def crawl(self):
        """Start one when it is time and the computer has nothing better to do."""
        now, a = time.monotonic(), age()
        if self.child:
            if self.child.poll() is None: return
            self.child = None
        if self.tried and now - self.tried < min(CRAWL, 600.0):
            return
        if a is not None:
            late = 1.0 + (now - self.asked) / min(CRAWL, 300.0) if self.asked else a / self.every()      # 2 = do not wait for a quiet moment
            idle = os.getloadavg()[0] < (os.cpu_count() or 1) / 2.0 and now - self.last > min(20.0, CRAWL)
            if late < 1.0 or (not idle and late < 2.0):
                return
        self.tried = now
        self.child = subprocess.Popen(_quiet([sys.executable, os.path.abspath(__file__), "build"]), stdin=subprocess.DEVNULL,
                                      stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    def run(self, lock, parent):
        self.lock = lock
        self.say()
        try:
            while os.getppid() == parent:                # the shell that started it is there
                try:
                    st = os.stat(IDX)
                    if (st.st_ino, st.st_mtime_ns) != self.index: self.sync()
                except FileNotFoundError: pass
                self.crawl()
                wait = 0.5 if self.child else 30.0
                if self.new:
                    wait = min(wait, max(0.0, self.since + SETTLE - time.monotonic()))
                if select.select([self.fd], [], [], min(wait, max(0.2, CRAWL)))[0]:
                    self.read()
                if self.new and time.monotonic() - self.since >= SETTLE:
                    self.flush()
        finally:
            if self.child and self.child.poll() is None:
                self.child.terminate()
                self.child.wait()


def resident():
    parent = os.getppid()
    os.makedirs(CACHE, exist_ok=True)
    os.nice(19)
    lock = open(RESIDENT, "a+")
    for _ in range(50):                                  # a shell that restarts: the one before it needs a moment to go
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            break
        except BlockingIOError:
            time.sleep(0.2)
    else:
        return 0                                         # another shell of this person has one
    Resident().run(lock, parent)
    return 0


def _leave(_sig, _frame):
    sys.exit(143)                                        # and tidy up on the way


def squash(text):
    return re.sub(r"[\s._\-()\[\]]+", "", text)


def score(path, words, isdir):
    """Lower is better. None = no match. (how well, how deep, how long)"""
    p = path[:-1] if isdir else path
    low = p.lower()
    for w in words:
        if w not in low:
            return None
    base = low.rsplit("/", 1)[-1]
    stem = base.rsplit(".", 1)[0] if base.rfind(".") > 0 else base
    s = 0
    for w in words:
        i = base.find(w)
        if i < 0: s += 6                     # only the folder part matched
        elif base == w or stem == w: s += 0
        elif i == 0: s += 1
        elif re.search(r"[\s._\-(\[]" + re.escape(w), base): s += 2
        else: s += 3
    if len(words) > 1 and squash(stem) == "".join(words):
        s = 0                                # "annual report" is Annual-Report.pdf, whole
    return (s,) + _place(p, low, base)


def _place(p, low, base):
    rel = low[len(HOME) + 1:] if low.startswith(HOME.lower() + "/") else low
    return (p.count("/") - (1 if rel.split("/", 1)[0] in HOMELY else 0), len(base))


# -- names with a typing mistake -----------------------------------------------------------------------------------
def trigrams(word):
    w = "  " + word + " "
    return {w[i:i + 3] for i in range(len(w) - 2)}


def alike(a, b):
    """The share of trigrams two words have in common, 0 to 1."""
    x, y = trigrams(a), trigrams(b)
    return 2.0 * len(x & y) / (len(x) + len(y))


def distance(a, b, most):
    """Typing mistakes between two words (a letter wrong, missing, extra, or two swapped); most + 1 = too many."""
    if abs(len(a) - len(b)) > most:
        return most + 1
    before, prev = None, list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        row = [i]
        for j, cb in enumerate(b, 1):
            v = min(prev[j] + 1, row[j - 1] + 1, prev[j - 1] + (ca != cb))
            if i > 1 and j > 1 and ca == b[j - 2] and a[i - 2] == cb:
                v = min(v, before[j - 2] + 1)
            row.append(v)
        if min(row) > most and (i < 2 or min(prev) > most):
            return most + 1
        before, prev = prev, row
    return min(prev[-1], most + 1)


def mistakes(word):
    return 0 if len(word) < 4 else (1 if len(word) < 8 else 2)


def one_off(w):
    """Every way to write `w` with at most one mistake, as pieces of a pattern."""
    e, out = re.escape, [re.escape(w)]
    for i in range(len(w)):
        out.append(e(w[:i]) + "[^/]?" + e(w[i + 1:]))              # a wrong letter, or one missing
        out.append(e(w[:i]) + "[^/]" + e(w[i:]))                    # one too many
        if i + 1 < len(w) and w[i] != w[i + 1]:
            out.append(e(w[:i] + w[i + 1] + w[i] + w[i + 2:]))      # two swapped
    return out


def slip_pattern(w):
    """What a name must contain to be `w` with a mistake; in a long word one in each half (two swapped letters across the
    middle are one in each half too)."""
    if mistakes(w) < 2:
        return "(?:" + "|".join(dict.fromkeys(one_off(w))) + ")[^/]*/?$"
    h = len(w) // 2
    return "(?:" + "|".join(dict.fromkeys(one_off(w[:h]))) + ")(?:" + "|".join(dict.fromkeys(one_off(w[h:]))) + ")[^/]*/?$"


def slip(name, word):
    """(mistakes, 1 - trigram share) of the word in `name` nearest to `word`; None when none is near enough."""
    most, best = mistakes(word), None
    for t in re.findall(r"[^\W_]+", name):
        # what was typed may be the start of a longer word ("wallpp" for wallpaper)
        for c in {t, t[:len(word)], t[:len(word) + 1]} if len(t) > len(word) else {t}:
            d = distance(word, c, most)
            if d <= most:
                v = (d + (0 if c == t else 0.5), 1.0 - alike(word, t))
                if best is None or v < best:
                    best = v
    return best


def fuzzy(words, seen):
    """Names that are near what was typed, best first, without those already found."""
    key = max(words, key=len)
    if not mistakes(key):
        return []
    lines, _ = _lines(slip_pattern(key), CAP)
    out = []
    for ln in dict.fromkeys(lines):
        if ln in seen:
            continue
        isdir = ln.endswith("/")
        p = ln[:-1] if isdir else ln
        low = p.lower()
        base = low.rsplit("/", 1)[-1]
        total, off = 0.0, 0.0
        for w in words:
            v = (0, 0.0) if w in base else slip(base, w) if mistakes(w) else None
            if v is None:
                if w not in low:
                    break
                v = (1, 0.5)                 # in a folder above it
            total += v[0]
            off += v[1]
        else:
            out.append(((10 + total, round(off, 3)) + _place(p, low, base), ln, isdir))
    out.sort(key=lambda t: t[0])
    return out


def _index():
    """The files to search: what is new first."""
    return [p for p in (FRESH, IDX) if p == IDX or os.path.exists(p)]


def _lines(pattern, cap, fixed=False):
    """Lines of the index that match, at most `cap`: rg when it is there, else grep."""
    rg = shutil.which("rg")
    if rg:
        cmd = [rg, "--no-config", "-j1", "-a", "-i", "-N", "--no-filename", "--color=never"] \
            + (["--no-unicode"] if pattern.isascii() else []) + (["-F"] if fixed else []) + ["-e", pattern] + _index()
    elif shutil.which("grep"):
        cmd = ["grep", "-a", "-i", "-h", "-F" if fixed else "-E", "-e", pattern.replace("(?:", "(")] + _index()
    else:
        rx = re.compile(re.escape(pattern) if fixed else pattern, re.I)
        out = []
        for p in _index():
            with open(p, encoding="utf-8", errors="surrogateescape") as f:
                for ln in f:
                    if rx.search(ln.rstrip("\n")):
                        out.append(ln.rstrip("\n"))
                        if len(out) >= cap:
                            return out, False
        return out, True
    return _run(cmd, cap, 8)


def matches(words):
    """Candidate lines for the words, the best kinds of match first, and how many there are in all."""
    key = max(words, key=len)
    lines, whole = _lines(key, CAP, True)
    if whole:
        return lines, None
    # A word this common: do not rank whatever came first in the index, ask for the good matches by themselves.
    k = re.escape(key)
    got = dict.fromkeys(lines)
    for pat in ("/%s(\\.[^/.]*)?/?$" % k, "/%s[^/]*/?$" % k, "[ ._(\\[-]%s[^/]*/?$" % k, "%s[^/]*/?$" % k):
        got.update(dict.fromkeys(_lines(pat, CAP)[0]))
    return list(got), count(words)


def count(words):
    """How many paths hold every word."""
    rg = shutil.which("rg") or shutil.which("grep")
    if not rg:
        return None
    src = None
    procs = []
    for n, w in enumerate(sorted(words, key=len, reverse=True)):
        last = n == len(words) - 1
        cmd = [rg, "-a", "-i", "-F", "--no-filename"] + (["-c"] if last else []) + ["-e", w] + (_index() if n == 0 else ["-"])
        p = subprocess.Popen(cmd, stdin=src or subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        if src:
            src.close()
        src = p.stdout
        procs.append(p)
    try:
        return sum(int(x) for x in procs[-1].communicate(timeout=8)[0].split())      # one number for each file
    except (ValueError, subprocess.TimeoutExpired):
        return None
    finally:
        for p in procs:
            if p.poll() is None: p.kill()
            p.wait()


# -- what was opened (only when the person turned it on) ------------------------------------------------------------
def usage():
    try:
        with open(USAGE, encoding="utf-8") as f:
            d = json.load(f)
        return {str(k): (float(v[0]), float(v[1])) for k, v in d["items"].items()}
    except (OSError, ValueError, KeyError, TypeError, IndexError, AttributeError):
        return {}


def warmth(entry, now=None):
    """Often and lately: each opening counts 1 and is worth half as much every two weeks."""
    return entry[0] * 0.5 ** (max(0.0, (now or time.time()) - entry[1]) / HALF_LIFE) if entry else 0.0


def _write_usage(change):
    os.makedirs(os.path.dirname(USAGE), exist_ok=True)
    fd = os.open(USAGE + ".lock", os.O_CREAT | os.O_RDWR | os.O_CLOEXEC, 0o600)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX)
        items = usage()
        change(items)
        if not items:
            try: os.unlink(USAGE)
            except FileNotFoundError: pass
            return
        keep = sorted(items.items(), key=lambda kv: -warmth(kv[1]))[:USAGE_MAX]
        t, tmp = tempfile.mkstemp(prefix=".start-usage.", dir=os.path.dirname(USAGE))     # 0600
        try:
            with os.fdopen(t, "w", encoding="utf-8") as f:
                json.dump({"v": 1, "items": {k: [round(v[0], 4), int(v[1])] for k, v in keep}}, f)
            os.replace(tmp, USAGE)
        except BaseException:
            os.unlink(tmp)
            raise
    finally:
        os.close(fd)


def used(key):
    if not re.match(r"@?[\w./:-]", key) or key.startswith(("@run:", "@web:", "@filesearch:", "@content:")) or len(key) > 1024 \
            or "/." in key.replace(HOME + "/", "/", 1):
        return {"ok": False}                 # a command line, a web search or a hidden file is never written down
    now = time.time()
    _write_usage(lambda it: it.__setitem__(key, (warmth(it.get(key), now) + 1.0, now)))
    return {"ok": True}


def forget(key):
    _write_usage(lambda it: it.pop(key, None) if key else it.clear())
    return {"ok": True}


# -- inside documents ------------------------------------------------------------------------------------------------
def inside(q):
    q = " ".join(q.split())
    roots = [os.path.join(HOME, d) for d in INSIDE if os.path.isdir(os.path.join(HOME, d)) and not os.path.islink(os.path.join(HOME, d))]
    rg = shutil.which("rg")
    if len(q) < 3 or not roots or not rg:
        return {"files": [], "state": "none" if not rg else "ok"}
    cmd = [rg, "--no-config", "-i", "-F", "-n", "-m", "1", "--no-heading", "--with-filename", "--null", "--color=never", "--no-messages",
           "--max-filesize", "4M", "--max-columns", "400", "--max-columns-preview", "--one-file-system"]
    for e in TEXT_EXT:
        cmd += ["--iglob", "*." + e]
    for d in ("node_modules", "__pycache__", "target", "venv", "build", "dist"):
        cmd += ["--iglob", "!**/" + d + "/**"]          # after the kinds of file: the last one that fits decides
    lines, whole = _run(cmd + ["-e", q, "--"] + roots, 400, INSIDE_SECS)
    files = []
    for ln in lines:
        path, _, rest = ln.partition("\0")
        no, _, text = rest.partition(":")
        rel = os.path.relpath(path, HOME)
        if not no.isdigit() or any(SECRET.search(part) for part in rel.split(os.sep)):
            continue
        try: st = os.stat(path)
        except OSError: continue
        text = " ".join(text.split())
        i = text.lower().find(q.lower())
        if i > 40:
            text = "\u2026" + text[i - 30:]
        files.append({"name": os.path.basename(path), "path": path, "dir": os.path.dirname(path), "mtime": int(st.st_mtime),
                      "size": st.st_size, "line": int(no), "text": text[:160]})
    files.sort(key=lambda f: -f["mtime"])
    return {"files": files[:OUT_INSIDE], "total": len(files), "state": "ok" if whole else "partial"}


# -- Quick Look: one page of a PDF, or the text of a file ------------------------------------------------------------
LOOK_TEXT = 64 * 1024
LOOK_KEEP = 40


def _look_dir():
    base = os.environ.get("XDG_RUNTIME_DIR")
    d = os.path.join(base, "nyxus-quicklook") if base and os.path.isdir(base) else os.path.join(CACHE, "quicklook")
    os.makedirs(d, mode=0o700, exist_ok=True)
    return d


def _pages(path):
    r = subprocess.run(["pdfinfo", path], capture_output=True, timeout=8)
    m = re.search(rb"^Pages:\s+(\d+)", r.stdout, re.M)
    return int(m.group(1)) if m else 0, b"ncorrect password" in r.stderr


def look(path, page):
    path = os.path.abspath(path)
    try:
        st = os.stat(path)
        if not stat.S_ISREG(st.st_mode):
            return {"ok": True, "kind": "none"}
        with open(path, "rb") as f:
            head = f.read(LOOK_TEXT + 1)
    except OSError as e:
        return {"ok": False, "kind": "none", "error": e.strerror or "The file cannot be read."}
    if head[:1024].find(b"%PDF-") < 0:
        if b"\0" in head[:4096]:
            return {"ok": True, "kind": "none"}
        return {"ok": True, "kind": "text", "text": head[:LOOK_TEXT].decode("utf-8", "replace"), "cut": len(head) > LOOK_TEXT}
    if not shutil.which("pdftoppm") or not shutil.which("pdfinfo"):
        return {"ok": False, "kind": "pdf", "error": "No PDF renderer is installed (poppler)."}
    try:
        pages, locked = _pages(path)
        if not pages:
            return {"ok": False, "kind": "pdf", "error": "This PDF is locked with a password." if locked else "This PDF cannot be read."}
        page = max(1, min(pages, page))
        d = _look_dir()
        name = hashlib.sha256(("%s|%d|%d|%d" % (path, st.st_mtime_ns, st.st_size, page)).encode("utf-8", "surrogateescape")).hexdigest()[:32]
        png = os.path.join(d, name + ".png")
        if not os.path.exists(png):
            tmp = os.path.join(d, "%s.%d" % (name, os.getpid()))
            r = subprocess.run(["pdftoppm", "-f", str(page), "-l", str(page), "-scale-to", "1600", "-png", "-singlefile", path, tmp],
                               capture_output=True, timeout=20)
            if r.returncode or not os.path.exists(tmp + ".png"):
                return {"ok": False, "kind": "pdf", "pages": pages, "page": page, "error": "This page cannot be shown."}
            os.replace(tmp + ".png", png)
        else:
            os.utime(png)
        old = sorted((os.path.join(d, n) for n in os.listdir(d) if re.fullmatch(r"[0-9a-f]{32}\.png", n)), key=os.path.getmtime)
        for n in old[:-LOOK_KEEP]:
            os.unlink(n)
        return {"ok": True, "kind": "pdf", "pages": pages, "page": page, "src": png}
    except (OSError, subprocess.TimeoutExpired):
        return {"ok": False, "kind": "pdf", "error": "This PDF takes too long to show."}


def hidden_hits(query):
    fd = shutil.which("fd")
    if not fd:
        return []
    q = query.strip()
    cmd = [fd, "-H", "--no-ignore", "--absolute-path", "-i", "--max-results", "300",
           "-E", ".cache", "-E", "Trash", "-E", ".git", "-E", "node_modules", "-E", ".local/share", "--", re.escape(q), HOME]
    return _run(cmd, 300, 6)[0]


def query(q):
    q = q.strip()
    words = [w for w in q.lower().split() if w]
    if not words:
        return {"files": [], "dirs": [], "total": 0, "state": "ok"}
    total = None
    hidden = q.startswith(".")
    try:
        if hidden:
            words = [q.lower()]
            lines = hidden_hits(q)
        else:
            a = age()
            if a is None:
                ensure(0)
                return {"files": [], "dirs": [], "total": 0, "state": "building"}
            if a > 900:
                ensure(900)
            lines, total = matches(words)
    except (OSError, subprocess.SubprocessError):
        return {"files": [], "dirs": [], "total": 0, "state": "none"}
    warm = {k[6:]: warmth(v) for k, v in usage().items() if k.startswith("@file:")}
    scored = []
    for ln in dict.fromkeys(lines):          # a name can be in the index and among the new ones
        if not ln:
            continue
        isdir = ln.endswith("/")
        sc = score(ln, words, isdir)
        if sc is None:
            continue
        w = warm.get(ln[:-1] if isdir else ln, 0.0) if warm else 0.0
        # opened often: ahead of its equals, and past a slightly better match, never past a whole name
        scored.append(((sc[0] - (1.5 if w >= 2.5 and sc[0] > 1 else 0), -round(w, 2)) + sc[1:], ln, isdir))
    if total is None:
        total = len(scored)
    scored.sort(key=lambda t: t[0])
    names = sum(1 for t in scored[:FEW] if t[0][0] < 6)
    near = []
    if not hidden and names < FEW:
        try: near = fuzzy(words, {t[1] for t in scored})
        except (OSError, subprocess.SubprocessError): near = []
        if near and not names:               # the name that was meant goes before files that are only in such a folder
            scored = near[:OUT_FILES] + scored
        else:
            scored += near[:OUT_FILES]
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
        row = {"name": os.path.basename(path), "path": path, "dir": os.path.dirname(path),
               "mtime": int(st.st_mtime), "size": st.st_size}
        if sc[0] >= 10:
            row["near"] = True
        bucket.append(row)
    return {"files": files, "dirs": dirs, "total": total, "state": "ok"}


def main(a):
    cmd = a[0] if a else ""
    if cmd == "build":
        signal.signal(signal.SIGTERM, _leave)
        build()
    elif cmd == "resident":
        signal.signal(signal.SIGTERM, _leave)
        return resident()
    elif cmd == "ensure":
        ensure(float(a[1]) if len(a) > 1 else 300)
    elif cmd in ("q", "c"):
        signal.signal(signal.SIGTERM, _stopped)
        print(json.dumps((query if cmd == "q" else inside)(" ".join(a[1:])), ensure_ascii=True))
    elif cmd == "used" and len(a) == 2:
        print(json.dumps(used(a[1])))
    elif cmd == "forget" and len(a) <= 2:
        print(json.dumps(forget(a[1] if len(a) == 2 else "")))
    elif cmd == "look" and len(a) in (2, 3):
        print(json.dumps(look(a[1], int(a[2]) if len(a) == 3 and a[2].isdigit() else 1), ensure_ascii=True))
    else:
        print(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
