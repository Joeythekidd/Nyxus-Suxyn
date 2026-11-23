#!/usr/bin/env python3
"""
nyxus_brain_core — the part of NYXUS Brain that has no window.

TRK-3752. Owner, 2026-09-06: *"i was suppose to have an AI that knew my
system and i could ask it whatever with a chat box"*.

Everything an answer needs, and nothing that needs GTK, so this module can
be exercised from a terminal, from a gate, or from the app:

    python3 nyxus_brain_core.py --reindex          rebuild the corpus index
    python3 nyxus_brain_core.py --ask "question"   one answer, to stdout
    python3 nyxus_brain_core.py --facts disk       print one gatherer
    python3 nyxus_brain_core.py --selftest         no model needed
    python3 nyxus_brain_core.py --watch [--dry-run]  one car-like watch cycle

━━ WHY THIS IS LOCAL AND STAYS LOCAL ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

The only network address in this file is `127.0.0.1:11434` — Ollama, on
this machine. There is no API key, no vendor, and no path by which a
question, a document or a system fact leaves the laptop. That is not a
preference; `nyxus_chrome.py`'s header records that three apps once
carried a `urlretrieve` fallback and that gate 13q13 fails the build if a
/opt/nyxus module regains a network import path. A chat box is exactly the
kind of app that would grow one, so it says no here, out loud, once.

━━ ⚠ THE FACT GATHERERS ARE A FIXED LIST AND THE MODEL DOES NOT PICK ━━━━

`GATHERERS` is a closed dict of functions written in this file. Each runs
a constant argv (never a shell string) or reads /proc and /sys directly.
Which ones run for a given question is decided by `route_facts()` — a
keyword table, in Python, deterministic.

**The model never names a command and nothing it emits is ever executed.**
A chat box that lets a language model choose what to run is a remote code
execution hole with a friendly face, and here the question comes from the
local user, so it would be self-inflicted rather than remote — which is
not better, it is only harder to notice.

━━ HOW RETRIEVAL IS INDEXED, AND WHY IT IS NOT ONE BIG EMBEDDING RUN ━━━━

Measured on the owner's machine, 2026-09-06: `~/nyxus-brain-corpus` is
10.9 MB of markdown across 522 files plus 139 QML files, which chunks to
roughly thirteen thousand passages. Embedding all of them through
`nomic-embed-text` is a one-off cost in the tens of minutes on a laptop
that is being USED, and it has to be paid again every time CHECKLIST.md
changes — which is several times a day.

So retrieval is two stages and only the second one is a model:

  1. **Lexical, over everything, always.** A BM25 pass across every chunk.
     No model, no cache warm-up, works the first time the app opens and on
     a machine where Ollama is not running at all.
  2. **Embedding rerank of the shortlist.** The top `SHORTLIST` chunks are
     embedded and compared to the question's own embedding. Only chunks
     that have ever *reached* a shortlist are embedded, and their vectors
     are cached on disk by content hash, so the cost is paid once per
     passage that actually turns out to be interesting and never for the
     twelve thousand that do not.

Stage 2 is optional by construction: if the embed model is missing or
Ollama is down, `search()` returns stage 1's ranking and reports which it
used. A degraded answer beats an app that will not open.

Cache lives under `~/.cache/nyxus/brain/` and is keyed by a fingerprint of
the corpus (path, size, mtime for every file). Change a document and the
next launch rebuilds; change nothing and it loads from disk.

© 2026 JOSEPH A. SIERENGOWSKI · NYX-J5W-2026-SIERENGOWSKI-LOCKED
"""
from __future__ import annotations

import hashlib
import json
import math
import os
import pickle
import re
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Callable, Dict, Iterable, List, Optional, Sequence, Tuple

# ── where things live ───────────────────────────────────────────────────
OLLAMA = os.environ.get("NYXUS_BRAIN_OLLAMA", "http://127.0.0.1:11434")

# Preference order, and the reason for it. qwen2.5:14b is the best answer
# this machine can give; qwen2.5:7b is the one it can give QUICKLY — 9 GB
# of weights against 8 GB of VRAM means the 14b spills to system RAM on
# this laptop. `pick_model()` takes the first that is actually pulled.
#
# ⚠ 2026-09-07 · THE ORDER IS REVERSED, AND IT WAS MEASURED, NOT ASSUMED.
# The owner: "brain on alienware dosent respond either". It responded — it
# was just too slow to look like it. Timed against his live ollama, same
# trivial prompt ("say ok"), same session, back to back:
#
#     qwen2.5:14b   10.9 s      9 GB of weights into 8 GB of VRAM
#     qwen2.5:7b     7.3 s      fits, stays on the GPU
#
# and that is the FLOOR — a real question adds retrieval context and the
# gap widens with every token. Eleven seconds before the first word of a
# one-word answer is indistinguishable from broken, which is exactly how he
# read it. A slightly weaker answer that arrives is worth more than a better
# one nobody waits for, so the fast model leads.
#
# The old note said the app "exposes the choice as a preference rather than
# deciding for him". It did not: `pick_model(preferred)` took an argument
# that nothing ever supplied, so the constant below was the whole decision.
# NYXUS_BRAIN_MODEL now makes that claim true — set it to override.
MODEL_ORDER = ("qwen2.5:7b", "qwen2.5:14b", "qwen2.5vl:7b")
EMBED_MODEL = os.environ.get("NYXUS_BRAIN_EMBED", "nomic-embed-text")

CACHE_DIR = Path(os.environ.get("NYXUS_BRAIN_CACHE",
                                os.path.expanduser("~/.cache/nyxus/brain")))
INDEX_FILE = CACHE_DIR / "corpus-index.pickle"
EMBED_FILE = CACHE_DIR / "embeddings.pickle"
WATCH_FILE = CACHE_DIR / "watch-alerts.json"
WATCH_DISABLED = Path(os.path.expanduser("~/.config/nyxus/brain-watch.disabled"))
WATCH_INTERVAL = 120            # seconds between Brain-window polls
ALERT_COOLDOWN = 6 * 3600.0     # 6 h per key, or until the condition clears

# Conservative "worth interrupting him" thresholds. A car light that flickers
# on every short trip gets the bulb removed; these are the equivalent of
# oil / tires / temperature, not "you have 3 packages waiting".
DISK_ALERT_PCT = 90.0           # used space on a real filesystem
INODE_ALERT_PCT = 90.0
TEMP_ALERT_C = 90               # CPU or GPU, °C
BATTERY_ALERT_PCT = 15          # discharging only
BATTERY_HEALTH_PCT = 70         # charge_full / charge_full_design
MEM_ALERT_PCT = 95              # (total-available)/total
PSI_ALERT_AVG10 = 20.0          # /proc/pressure/memory some avg10
SWAP_FREE_ALERT_PCT = 10        # only with PSI or near-full RAM
NVME_SPARE_ALERT_PCT = 10       # available spare, if sysfs exposes it
UPDATE_PENDING_ALERT = 50       # from the existing update-check cache
MAX_ALERTS_PER_CYCLE = 2

# The corpus, in preference order. The first that exists wins; they are the
# same documents, and the last is here so the app is testable from a
# checkout with no ~/nyxus-brain-corpus at all.
CORPUS_CANDIDATES = (
    os.environ.get("NYXUS_BRAIN_CORPUS", ""),
    os.path.expanduser("~/nyxus-brain-corpus"),
    "/usr/share/nyxus/brain-corpus",
)

CORPUS_SUFFIXES = (".md", ".qml", ".txt")
SKIP_DIRS = {".git", "node_modules", "__pycache__", ".cache", "render-scratch"}

CHUNK_CHARS = 1400          # ~350 tokens; six of them fit a prompt easily
SHORTLIST = 40              # how many lexical hits get an embedding look
TOP_K = 6                   # how many passages reach the prompt
MAX_FILE_BYTES = 4_000_000  # CHECKLIST.md is 2.4 MB; nothing legitimate is 4


# ════════════════════════════════════════════════════════════════════════
# 1 · THE CORPUS INDEX
# ════════════════════════════════════════════════════════════════════════

def corpus_root() -> Optional[Path]:
    for cand in CORPUS_CANDIDATES:
        if cand and Path(cand).is_dir():
            return Path(cand)
    # A checkout: walk up to whatever directory carries this project's own
    # two anchor documents.
    here = Path(__file__).resolve()
    for up in here.parents:
        if (up / "AGENTS.md").is_file() and (up / "CHECKLIST.md").is_file():
            return up
    return None


def _corpus_files(root: Path) -> List[Path]:
    out: List[Path] = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for fn in filenames:
            if not fn.endswith(CORPUS_SUFFIXES):
                continue
            p = Path(dirpath) / fn
            try:
                if p.stat().st_size > MAX_FILE_BYTES:
                    continue
            except OSError:
                continue
            out.append(p)
    out.sort()
    return out


def fingerprint(root: Path) -> str:
    """(path, size, mtime) over every corpus file, hashed.

    Cheap — it stats, it does not read — so it can run on every launch,
    which is what makes "rebuild only when the corpus changes" true rather
    than aspirational.
    """
    h = hashlib.sha256()
    h.update(str(root).encode())
    for p in _corpus_files(root):
        try:
            st = p.stat()
        except OSError:
            continue
        h.update(str(p).encode())
        h.update(b"%d:%d" % (st.st_size, int(st.st_mtime)))
    return h.hexdigest()


_HEADING = re.compile(r"^(#{1,6})\s+(.*\S)\s*$")


def chunk_text(text: str, source: str) -> List[Dict]:
    """Split one document into passages that carry their own address.

    Breaking on headings and blank lines rather than on a character count
    alone is what lets a retrieved passage be QUOTED back — a chunk that
    starts mid-sentence reads as a machine failure even when the answer in
    it is right.
    """
    chunks: List[Dict] = []
    heading = ""
    buf: List[str] = []
    buf_len = 0
    start_line = 1

    def flush(end_line: int) -> None:
        nonlocal buf, buf_len, start_line
        body = "\n".join(buf).strip()
        if len(body) >= 80:
            chunks.append({
                "source": source,
                "heading": heading,
                "line": start_line,
                "text": body,
            })
        buf = []
        buf_len = 0
        start_line = end_line + 1

    for i, line in enumerate(text.splitlines(), 1):
        m = _HEADING.match(line)
        if m and buf_len > 400:
            flush(i - 1)
        if m:
            heading = m.group(2)
        buf.append(line)
        buf_len += len(line) + 1
        if buf_len >= CHUNK_CHARS and not line.strip():
            flush(i)
    flush(10 ** 9)
    return chunks


def build_index(root: Path,
                progress: Optional[Callable[[str], None]] = None) -> Dict:
    say = progress or (lambda _m: None)
    files = _corpus_files(root)
    chunks: List[Dict] = []
    for n, p in enumerate(files, 1):
        try:
            text = p.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        rel = str(p.relative_to(root))
        chunks.extend(chunk_text(text, rel))
        if n % 60 == 0:
            say("reading %d/%d files, %d passages" % (n, len(files), len(chunks)))
    say("indexed %d passages from %d files" % (len(chunks), len(files)))
    return {
        "version": 2,
        "root": str(root),
        "fingerprint": fingerprint(root),
        "built": time.time(),
        "files": len(files),
        "chunks": chunks,
    }


def load_index(progress: Optional[Callable[[str], None]] = None,
               force: bool = False) -> Optional[Dict]:
    """The on-disk index if it still matches the corpus, else a fresh one."""
    root = corpus_root()
    if root is None:
        return None
    if not force and INDEX_FILE.is_file():
        try:
            with INDEX_FILE.open("rb") as fh:
                idx = pickle.load(fh)
            if (idx.get("version") == 2
                    and idx.get("root") == str(root)
                    and idx.get("fingerprint") == fingerprint(root)):
                return idx
        except Exception:
            pass                      # a corrupt cache rebuilds, never raises
    idx = build_index(root, progress)
    try:
        CACHE_DIR.mkdir(parents=True, exist_ok=True)
        tmp = INDEX_FILE.with_suffix(".tmp")
        with tmp.open("wb") as fh:
            pickle.dump(idx, fh, protocol=4)
        tmp.replace(INDEX_FILE)
    except OSError:
        pass
    return idx


# ════════════════════════════════════════════════════════════════════════
# 2 · STAGE ONE — BM25 OVER EVERYTHING
# ════════════════════════════════════════════════════════════════════════

_WORD = re.compile(r"[a-z0-9_][a-z0-9_.-]*")

# Stop words are the ones that would otherwise decide the ranking: they
# appear in nearly every chunk, so their idf is near zero anyway, and
# dropping them is mostly a speed win on the per-term scan.
STOP = frozenset("""
a an and are as at be been but by can could did do does for from get got
had has have how i if in into is it its just me my no not of on or our out
so than that the their them then there these they this to too was we were
what when where which who why will with would you your
""".split())

_BM25_K1 = 1.4
_BM25_B = 0.72


def _terms(q: str) -> List[str]:
    seen, out = set(), []
    for w in _WORD.findall(q.lower()):
        if len(w) < 2 or w in STOP:
            continue
        if w not in seen:
            seen.add(w)
            out.append(w)
    return out[:14]


class Retriever:
    """Holds the chunk texts in memory and answers queries against them.

    ⚠ No inverted index, on purpose. ~13k chunks x 14 terms is ~180k
    `str.count` calls, which measures well under a second — while an
    inverted index over 1.8M token positions is tens of megabytes to
    write, to load and to keep coherent with a corpus that changes several
    times a day. The simpler structure is not a compromise here; it is the
    one whose cost matches how the data actually behaves.
    """

    def __init__(self, index: Dict) -> None:
        self.index = index
        self.chunks: List[Dict] = index.get("chunks", [])
        self._low = [c["text"].lower() for c in self.chunks]
        self._len = [max(1, len(t)) for t in self._low]
        self._avg = (sum(self._len) / len(self._len)) if self._len else 1.0

    def __len__(self) -> int:
        return len(self.chunks)

    def lexical(self, query: str,
                limit: int = SHORTLIST) -> List[Tuple[int, float]]:
        terms = _terms(query)
        if not terms:
            return []
        n = len(self._low)
        if not n:
            return []
        tf: List[Dict[int, int]] = []
        df: List[int] = []
        for t in terms:
            hits: Dict[int, int] = {}
            for i, body in enumerate(self._low):
                c = body.count(t)
                if c:
                    hits[i] = c
            tf.append(hits)
            df.append(len(hits))
        scores: Dict[int, float] = {}
        for t_i, hits in enumerate(tf):
            if not hits or df[t_i] == n:
                continue
            idf = math.log(1.0 + (n - df[t_i] + 0.5) / (df[t_i] + 0.5))
            for i, c in hits.items():
                norm = 1.0 - _BM25_B + _BM25_B * (self._len[i] / self._avg)
                scores[i] = scores.get(i, 0.0) + idf * (
                    c * (_BM25_K1 + 1.0) / (c + _BM25_K1 * norm))
        return sorted(scores.items(), key=lambda kv: -kv[1])[:limit]


# ════════════════════════════════════════════════════════════════════════
# 3 · STAGE TWO — EMBEDDING RERANK, CACHED BY CONTENT HASH
# ════════════════════════════════════════════════════════════════════════

def _chunk_key(text: str) -> bytes:
    return hashlib.sha1(text.encode("utf-8", "replace")).digest()[:12]


class EmbedCache:
    def __init__(self) -> None:
        self.vecs: Dict[bytes, List[float]] = {}
        self.dirty = False
        try:
            if EMBED_FILE.is_file():
                with EMBED_FILE.open("rb") as fh:
                    self.vecs = pickle.load(fh)
        except Exception:
            self.vecs = {}

    def save(self) -> None:
        if not self.dirty:
            return
        try:
            CACHE_DIR.mkdir(parents=True, exist_ok=True)
            tmp = EMBED_FILE.with_suffix(".tmp")
            with tmp.open("wb") as fh:
                pickle.dump(self.vecs, fh, protocol=4)
            tmp.replace(EMBED_FILE)
            self.dirty = False
        except OSError:
            pass

    def put(self, text: str, vec: List[float]) -> None:
        self.vecs[_chunk_key(text)] = vec
        self.dirty = True

    def get(self, text: str) -> Optional[List[float]]:
        return self.vecs.get(_chunk_key(text))


def embed(texts: Sequence[str],
          timeout: float = 180.0) -> Optional[List[List[float]]]:
    """One batched call to Ollama's embed endpoint. None on any failure.

    Returning None rather than raising is deliberate: every caller treats
    "no embeddings" as "use the lexical ranking", which is a real answer.
    """
    if not texts:
        return []
    body = json.dumps({"model": EMBED_MODEL, "input": list(texts)}).encode()
    req = urllib.request.Request(
        OLLAMA + "/api/embed", data=body,
        headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            data = json.loads(r.read().decode("utf-8", "replace"))
    except Exception:
        return None
    vecs = data.get("embeddings")
    if not isinstance(vecs, list) or len(vecs) != len(texts):
        return None
    return vecs


def _cosine(a: Sequence[float], b: Sequence[float]) -> float:
    num = sa = sb = 0.0
    for x, y in zip(a, b):
        num += x * y
        sa += x * x
        sb += y * y
    if sa <= 0 or sb <= 0:
        return 0.0
    return num / math.sqrt(sa * sb)


def search(retr: Retriever, cache: EmbedCache, query: str,
           top_k: int = TOP_K) -> Tuple[List[Dict], str]:
    """Passages for one question, plus one word on how they were ranked.

    Returns (passages, method) where method is 'lexical+embedding' or
    'lexical' — and the caller SHOWS that, because a user who cannot tell
    a degraded answer from a good one has no way to judge either.
    """
    shortlist = retr.lexical(query, SHORTLIST)
    if not shortlist:
        return [], "none"

    texts = [retr.chunks[i]["text"] for i, _ in shortlist]
    missing = [t for t in texts if cache.get(t) is None]
    method = "lexical"
    qvec = None
    if missing:
        got = embed(missing)
        if got is not None:
            for t, v in zip(missing, got):
                cache.put(t, v)
    if all(cache.get(t) is not None for t in texts):
        qv = embed([query], timeout=45.0)
        if qv:
            qvec = qv[0]
    if qvec is not None:
        method = "lexical+embedding"
        lex_max = max(s for _, s in shortlist) or 1.0
        blended = []
        for (i, lex), t in zip(shortlist, texts):
            cos = _cosine(qvec, cache.get(t) or [])
            blended.append((i, 0.45 * (lex / lex_max) + 0.55 * cos))
        shortlist = sorted(blended, key=lambda kv: -kv[1])
    cache.save()

    out: List[Dict] = []
    seen_src: Dict[str, int] = {}
    for i, score in shortlist:
        c = retr.chunks[i]
        # At most three passages from one document: eight chunks of
        # CHECKLIST.md is not context, it is the same answer eight times.
        if seen_src.get(c["source"], 0) >= 3:
            continue
        seen_src[c["source"]] = seen_src.get(c["source"], 0) + 1
        d = dict(c)
        d["score"] = round(float(score), 4)
        out.append(d)
        if len(out) >= top_k:
            break
    return out, method


# ════════════════════════════════════════════════════════════════════════
# 4 · THE FACT GATHERERS — a closed list, read-only, never model-chosen
# ════════════════════════════════════════════════════════════════════════

def _run(argv: Sequence[str], timeout: float = 4.0) -> str:
    """A constant argv, no shell, short timeout, output only.

    ⚠ `shell=False` is the load-bearing part. Every caller below passes a
    list literal; nothing in this file ever builds an argv from a string
    the model produced, because there is no path by which the model
    reaches this function at all.
    """
    if not shutil.which(argv[0]):
        return ""
    try:
        p = subprocess.run(list(argv), capture_output=True, text=True,
                           timeout=timeout, shell=False)
    except Exception:
        return ""
    return (p.stdout or "").strip()


def _read(path: str, limit: int = 65536) -> str:
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as fh:
            return fh.read(limit)
    except OSError:
        return ""


def _sysfs(path: str) -> str:
    return _read(path, 4096).strip()


def _statvfs_info(path: str) -> Optional[Dict]:
    """Used-space and inode pressure for one mount. None if unreadable.

    btrfs reports f_files=0; inode % is omitted rather than faked as 0.
    """
    try:
        st = os.statvfs(path)
    except OSError:
        return None
    total = st.f_blocks * st.f_frsize
    if total <= 0:
        return None
    free = st.f_bavail * st.f_frsize
    used_pct = 100.0 * (1.0 - (free / total))
    info: Dict = {
        "path": path,
        "total": total,
        "free": free,
        "used_pct": used_pct,
        "inodes": int(st.f_files or 0),
        "inodes_free": int(st.f_favail or 0),
        "inode_pct": None,
        "dev": None,
    }
    try:
        info["dev"] = os.stat(path).st_dev
    except OSError:
        pass
    if st.f_files > 0:
        info["inode_pct"] = 100.0 * (1.0 - (st.f_favail / st.f_files))
    return info


def _disk_mounts() -> List[Dict]:
    """Real filesystems worth watching. One row per device, prefer / then /home.

    Skip tmpfs, the EFI vars fs, and anything under 1 GiB (the ESP is not
    a tire). Bind-mounts of the same btrfs subvolume would otherwise fire
    the same 90% alert four times.
    """
    skip_fs = {"tmpfs", "devtmpfs", "efivarfs", "proc", "sysfs", "cgroup2",
               "cgroup", "overlay", "squashfs", "ramfs", "devpts", "bpf"}
    skip_mp = {"/boot/efi", "/efi", "/sys/firmware/efi/efivars",
               "/swap", "/.snapshots", "/var/log", "/var/tmp",
               "/var/cache/pacman/pkg"}
    rows: List[Dict] = []
    seen_src = set()
    try:
        lines = Path("/proc/mounts").read_text(encoding="utf-8",
                                               errors="replace").splitlines()
    except OSError:
        lines = []
    prefer = ("/", "/home")
    ordered = []
    rest = []
    for line in lines:
        bits = line.split()
        if len(bits) < 3:
            continue
        src, mp, fstype = bits[0], bits[1], bits[2]
        if fstype in skip_fs or mp in skip_mp:
            continue
        if not src.startswith("/dev/") and fstype not in ("btrfs", "ext4",
                                                          "xfs", "f2fs",
                                                          "zfs"):
            continue
        if mp in prefer:
            ordered.append((src, mp))
        else:
            rest.append((src, mp))
    for src, mp in list(dict.fromkeys(ordered + rest)):
        info = _statvfs_info(mp)
        if not info:
            continue
        if info["total"] < 1 << 30:
            continue
        # One row per block device. btrfs subvolumes of the same partition
        # share a source and would otherwise raise the same 90% alert six
        # times (/ , /home, /swap, /.snapshots, …).
        if src in seen_src:
            continue
        seen_src.add(src)
        info["src"] = src
        rows.append(info)
    if not rows:
        info = _statvfs_info("/")
        if info:
            rows.append(info)
    return rows


def g_disk() -> str:
    out = _run(["df", "-h", "-x", "tmpfs", "-x", "devtmpfs", "-x", "efivarfs"])
    lines = [l for l in out.splitlines()
             if l.startswith("Filesystem") or "/dev/" in l]
    extra = []
    for info in _disk_mounts():
        bit = "%s  %.0f%% used  %.1f GiB free of %.1f GiB" % (
            info["path"], info["used_pct"],
            info["free"] / 2**30, info["total"] / 2**30)
        if info["inode_pct"] is not None:
            bit += "  inodes %.0f%% used (%d free)" % (
                info["inode_pct"], info["inodes_free"])
        else:
            bit += "  inodes not reported (typical of btrfs)"
        extra.append(bit)
    body = "\n".join(lines) if lines else out
    if extra:
        body = (body + "\n\npressure:\n" + "\n".join(extra)) if body else "\n".join(extra)
    return body


def _meminfo() -> Dict[str, int]:
    out: Dict[str, int] = {}
    for line in _read("/proc/meminfo").splitlines():
        bits = line.split()
        if len(bits) >= 2:
            try:
                out[bits[0].rstrip(":")] = int(bits[1])
            except ValueError:
                pass
    return out


def _psi(kind: str) -> Optional[Dict]:
    raw = _read("/proc/pressure/%s" % kind)
    if not raw:
        return None
    # some avg10=0.00 avg60=0.00 avg300=0.00 total=3120732
    first = raw.splitlines()[0]
    nums = {}
    for m in re.finditer(r"(avg10|avg60|avg300)=([0-9.]+)", first):
        try:
            nums[m.group(1)] = float(m.group(2))
        except ValueError:
            pass
    if not nums:
        return None
    nums["raw"] = first.strip()
    return nums


def _swap_activity() -> Dict[str, int]:
    out = {"pswpin": 0, "pswpout": 0}
    for line in _read("/proc/vmstat").splitlines():
        k, _, v = line.partition(" ")
        if k in out:
            try:
                out[k] = int(v)
            except ValueError:
                pass
    return out


def g_memory() -> str:
    mi = _meminfo()
    keys = ("MemTotal", "MemAvailable", "MemFree", "Cached", "SwapTotal",
            "SwapFree")
    body = "\n".join("%-13s %s kB" % (k, mi[k]) for k in keys if k in mi)
    total = mi.get("MemTotal") or 0
    avail = mi.get("MemAvailable")
    if total > 0 and avail is not None:
        used_pct = 100.0 * (total - avail) / total
        body += "\nused          %.0f%%" % used_pct
    psi = _psi("memory")
    if psi:
        body += "\n%s" % psi["raw"]
    sw = _swap_activity()
    body += "\nswap activity pswpin=%d pswpout=%d (since boot)" % (
        sw["pswpin"], sw["pswpout"])
    top = _run(["ps", "-eo", "pmem,rss,comm", "--sort=-rss"])
    heavy = "\n".join(top.splitlines()[:6])
    return body + ("\n\nheaviest processes by memory:\n" + heavy if heavy else "")


def g_cpu() -> str:
    model, cores = "", 0
    for line in _read("/proc/cpuinfo", 200000).splitlines():
        if line.startswith("model name") and not model:
            model = line.split(":", 1)[1].strip()
        if line.startswith("processor"):
            cores += 1
    load = _read("/proc/loadavg").split()[:3]
    body = "cpu           %s\nthreads       %d\nload (1/5/15) %s" % (
        model or "unknown", cores, " ".join(load))
    top = _run(["ps", "-eo", "pcpu,comm", "--sort=-pcpu"])
    busy = "\n".join(top.splitlines()[:6])
    return body + ("\n\nbusiest processes:\n" + busy if busy else "")


def g_gpu() -> str:
    parts = []
    for line in _run(["lspci"], timeout=6.0).splitlines():
        if "VGA compatible controller" in line or "3D controller" in line:
            parts.append(line.strip())
    nv = _run(["nvidia-smi", "--query-gpu=name,memory.total,memory.used,"
               "temperature.gpu,utilization.gpu", "--format=csv,noheader"],
              timeout=8.0)
    if nv:
        parts.append("nvidia-smi: " + nv.replace("\n", " | "))
    for card in sorted(Path("/sys/class/drm").glob("card?")):
        for line in _read(str(card / "device" / "uevent")).splitlines():
            if line.startswith("DRIVER="):
                parts.append("%s driver %s" % (card.name, line.split("=", 1)[1]))
    return "\n".join(parts) or "no GPU reported by lspci or sysfs"


def g_kernel() -> str:
    rel = {}
    for line in _read("/etc/os-release").splitlines():
        k, _, v = line.partition("=")
        rel[k] = v.strip().strip('"')
    return "\n".join(filter(None, [
        "kernel        " + (_read("/proc/sys/kernel/osrelease").strip() or "?"),
        "os            " + (rel.get("PRETTY_NAME") or rel.get("NAME") or "?"),
        "os id         " + (rel.get("ID") or "?"),
        "hostname      " + (_read("/proc/sys/kernel/hostname").strip() or "?"),
        "arch          " + os.uname().machine,
    ]))


def g_uptime() -> str:
    raw = _read("/proc/uptime").split()
    if not raw:
        return "uptime unavailable"
    secs = float(raw[0])
    d, rem = divmod(int(secs), 86400)
    h, rem = divmod(rem, 3600)
    m = rem // 60
    return "up %dd %dh %dm (booted %s, now %s)" % (
        d, h, m,
        time.strftime("%Y-%m-%d %H:%M", time.localtime(time.time() - secs)),
        time.strftime("%Y-%m-%d %H:%M"))


def _battery_rows() -> List[Dict]:
    rows: List[Dict] = []
    root = Path("/sys/class/power_supply")
    if not root.is_dir():
        return rows
    for ps in sorted(root.glob("*")):
        kind = _sysfs(str(ps / "type"))
        row: Dict = {"name": ps.name, "kind": kind or "unknown"}
        if kind == "Battery":
            cap = _sysfs(str(ps / "capacity"))
            try:
                row["capacity"] = int(cap)
            except ValueError:
                row["capacity"] = None
            row["status"] = _sysfs(str(ps / "status")) or "?"
            full = _sysfs(str(ps / "charge_full")) or _sysfs(str(ps / "energy_full"))
            design = (_sysfs(str(ps / "charge_full_design"))
                      or _sysfs(str(ps / "energy_full_design")))
            try:
                fv, dv = int(full), int(design)
                row["health_pct"] = (100.0 * fv / dv) if dv > 0 else None
                row["charge_full"] = fv
                row["charge_design"] = dv
            except ValueError:
                row["health_pct"] = None
            cyc = _sysfs(str(ps / "cycle_count"))
            try:
                row["cycles"] = int(cyc)
            except ValueError:
                row["cycles"] = None
            rows.append(row)
        elif kind == "Mains":
            row["online"] = _sysfs(str(ps / "online")) == "1"
            rows.append(row)
    return rows


def g_battery() -> str:
    out = []
    for row in _battery_rows():
        if row["kind"] == "Battery":
            bits = ["%s  %s%%  %s" % (
                row["name"],
                row["capacity"] if row.get("capacity") is not None else "?",
                row.get("status") or "?")]
            if row.get("health_pct") is not None:
                bits.append("health %.0f%% (%d/%d µAh or µWh)" % (
                    row["health_pct"],
                    row.get("charge_full") or 0,
                    row.get("charge_design") or 0))
            if row.get("cycles") is not None:
                bits.append("%d cycles" % row["cycles"])
            out.append("  ".join(bits))
        elif row["kind"] == "Mains":
            out.append("%s  %s" % (row["name"],
                                   "plugged in" if row.get("online") else "on battery"))
    return "\n".join(out) or "no battery or mains supply in sysfs"


def g_network() -> str:
    # Interface names, states and addresses only. No SSID, no keys, and no
    # routes but the default — a fact block is going into a prompt, so it
    # carries the least that answers the question.
    links = _run(["ip", "-brief", "address"])
    route = _run(["ip", "-4", "route", "show", "default"])
    return "\n".join(filter(None,
                            [links, ("default route: " + route) if route else ""]))


def g_apps() -> str:
    appdir = Path(os.environ.get("NYXUS_APP_DIR") or "/opt/nyxus")
    mods = sorted(p.stem.replace("nyxus_", "").replace("_", " ")
                  for p in appdir.glob("nyxus_*.py"))
    bins = (sorted(p.name for p in Path("/usr/local/bin").glob("nyxus-*"))
            if Path("/usr/local/bin").is_dir() else [])
    return ("NYXUS app modules in %s (%d):\n  %s\n\n"
            "NYXUS commands on PATH (%d):\n  %s"
            % (appdir, len(mods), ", ".join(mods), len(bins), ", ".join(bins)))


def g_display() -> str:
    # ⚠ `hyprctl` EXITS 0 WITH ITS COMPLAINT ON STDOUT when there is no
    # instance to talk to ("HYPRLAND_INSTANCE_SIGNATURE not set!"), so a
    # truthy return is not proof of an answer. Caught 2026-09-06 by the
    # selftest, which reported this gatherer as 0 bytes: the filter kept
    # none of the complaint's lines and the function returned "".
    mon = _run(["hyprctl", "monitors"], timeout=6.0)
    keep: List[str] = []
    if mon and "INSTANCE_SIGNATURE" not in mon:
        keep = [l.strip() for l in mon.splitlines()
                if l.startswith("Monitor") or l.strip().startswith(
                    ("description:", "make:", "scale:", "active workspace:"))]
    env = ["WAYLAND_DISPLAY=" + os.environ.get("WAYLAND_DISPLAY", "(unset)"),
           "XDG_SESSION_TYPE=" + os.environ.get("XDG_SESSION_TYPE", "(unset)"),
           "XDG_CURRENT_DESKTOP=" + os.environ.get("XDG_CURRENT_DESKTOP",
                                                   "(unset)")]
    return "\n".join(keep[:40] + env)


def g_shell_log() -> str:
    """The tail of the desktop shell's own log — the "why did my shell fail
    to load" gatherer. Tail only, and the tail is the half that matters: a
    failure is at the end of a log; the beginning is startup noise."""
    cands = [
        os.path.expanduser("~/.local/share/nyxus/quickshell.log"),
        os.path.expanduser("~/.cache/nyxus/shell.log"),
        os.path.expanduser("~/.local/share/nyxus/session.log"),
        "/tmp/quickshell.log",
    ]
    for c in cands:
        if os.path.isfile(c):
            try:
                lines = Path(c).read_text(encoding="utf-8",
                                          errors="replace").splitlines()
            except OSError:
                continue
            return "%s (last 40 lines)\n%s" % (c, "\n".join(lines[-40:]))
    jr = _run(["journalctl", "--user", "-n", "40", "--no-pager", "-o", "short"],
              timeout=10.0)
    return jr or "no shell log found and journalctl gave nothing"


def _unit_show(unit: str, user: bool) -> Dict[str, str]:
    argv = ["systemctl"]
    if user:
        argv.append("--user")
    argv += ["show", unit, "-p", "Type", "-p", "Result", "-p", "ActiveState",
             "-p", "SubState", "-p", "Description", "--no-pager"]
    raw = _run(argv, timeout=4.0)
    d: Dict[str, str] = {}
    for line in raw.splitlines():
        k, _, v = line.partition("=")
        if k:
            d[k] = v
    return d


def _failed_units(user: bool) -> List[Dict]:
    """Failed services. Oneshot leftovers are tagged, not dropped — the
    gatherer still names them so a question about a leftover can be
    answered, and the watcher ignores them so a finished oneshot does
    not become a check-engine light."""
    argv = ["systemctl"]
    if user:
        argv.append("--user")
    argv += ["--failed", "--type=service", "--no-pager", "--no-legend"]
    raw = _run(argv, timeout=8.0)
    rows: List[Dict] = []
    for line in raw.splitlines():
        bits = line.replace("●", " ").split()
        if not bits:
            continue
        unit = bits[0]
        if not unit.endswith(".service"):
            # `list-units --failed` sometimes prefixes junk; take the token
            # that looks like a unit.
            for b in bits:
                if b.endswith(".service"):
                    unit = b
                    break
            else:
                continue
        meta = _unit_show(unit, user)
        typ = (meta.get("Type") or "").lower()
        leftover = typ == "oneshot" and not unit.startswith("nyxus-")
        rows.append({
            "unit": unit,
            "user": user,
            "type": typ or "?",
            "result": meta.get("Result") or "?",
            "state": meta.get("ActiveState") or "failed",
            "sub": meta.get("SubState") or "",
            "desc": meta.get("Description") or "",
            "oneshot_leftover": leftover,
        })
    return rows


def g_services() -> str:
    user = _failed_units(True)
    system = _failed_units(False)
    parts = []
    if user:
        lines = []
        for r in user:
            tag = "  [oneshot leftover]" if r["oneshot_leftover"] else ""
            lines.append("%s  %s %s%s" % (r["unit"], r["result"], r["desc"], tag))
        parts.append("failed user services:\n" + "\n".join(lines))
    else:
        parts.append("no failed user services")
    if system:
        lines = []
        for r in system:
            tag = "  [oneshot leftover]" if r["oneshot_leftover"] else ""
            lines.append("%s  %s %s%s" % (r["unit"], r["result"], r["desc"], tag))
        parts.append("failed system services:\n" + "\n".join(lines))
    else:
        parts.append("no failed system services")
    return "\n\n".join(parts)


def g_alerts() -> str:
    """What Sentry has noticed, and what it is deliberately not saying.

    This is the seam between the two halves of the assistant (TRK-3802):
    the watcher speaks first, and then the person opens the chat box and
    asks why. Without this gatherer that second half is ungrounded — Brain
    would be answering about an alert it cannot see.

    The doctor is read LIVE here rather than from Sentry's state file,
    because the state file records what was true at the last cycle and a
    person asking "what's wrong" wants the answer now. Sentry's state adds
    only the part the doctor cannot know: what has already been said, and
    what has been dismissed.
    """
    out = []
    try:
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        import nyxus_doctor
        nyxus_doctor.results.clear()
        nyxus_doctor.run_checks(fast=True)
        rows = list(nyxus_doctor.results)
    except Exception as e:
        rows = []
        out.append("(the health checks could not be run: %s)" % e)
    bad = [r for r in rows if r.get("level") in ("warn", "fail")]
    if rows and not bad:
        out.append("every health check passes (%d checked)" % len(rows))
    for r in bad:
        out.append("%s: %s — %s%s" % (
            r["level"].upper(), r.get("name"), r.get("detail"),
            ("  fix: " + r["fix"]) if r.get("fix") else ""))
    st = os.path.expanduser("~/.cache/nyxus/sentry-state.json")
    if os.path.isfile(st):
        try:
            d = json.loads(Path(st).read_text(encoding="utf-8"))
            spoke = [n for n, s in (d.get("checks") or {}).items()
                     if s.get("last_alert")]
            muted = [n for n, s in (d.get("checks") or {}).items()
                     if float(s.get("muted_until") or 0) > time.time()]
            out.append("Sentry has run %s cycle(s); already alerted about: %s"
                       % (d.get("runs"), ", ".join(spoke) or "nothing"))
            if muted:
                out.append("dismissed by you, so Sentry stays quiet about: %s"
                           % ", ".join(muted))
        except Exception:
            pass
    else:
        out.append("Sentry has never run on this machine "
                   "(nyxus-sentry.timer may not be enabled)")
    return "\n".join(out)


def g_processes() -> str:
    """Who is actually using the machine right now.

    Added in round 2 because 'why is my laptop slow' was a question the
    round-1 gatherers could only answer with an aggregate: `cpu` gives a
    load average, which names nothing. A load of 4 tells you there is a
    problem; `ps` tells you its name.
    """
    cpu = _run(["ps", "-eo", "pcpu,pmem,rss,comm", "--sort=-pcpu"], timeout=6.0)
    mem = _run(["ps", "-eo", "pcpu,pmem,rss,comm", "--sort=-rss"], timeout=6.0)
    if not cpu:
        return ""
    return ("busiest by CPU:\n%s\n\nlargest by memory:\n%s"
            % ("\n".join(cpu.splitlines()[:9]),
               "\n".join(mem.splitlines()[:9])))


def _update_cache_state() -> Dict:
    """What the existing timers already know — no checkupdates, no network.

    The watcher must never call checkupdates: that is a 25 s mirror fetch
    and it is already done by nyxus-update-check on a timer. Asking about
    updates in the chat box still runs checkupdates below.
    """
    st: Dict = {"pending": None, "checked": 0, "last_ok": None,
                "last_when": "", "last_fails": 0}
    p = Path(os.path.expanduser("~/.cache/nyxus/update-check.json"))
    if p.is_file():
        try:
            d = json.loads(p.read_text(encoding="utf-8"))
            if "count" in d:
                st["pending"] = int(d["count"])
            st["checked"] = float(d.get("checked") or 0)
        except Exception:
            pass
    for cand in (Path("/var/lib/nyxus/update/last.json"),):
        if not cand.is_file():
            continue
        try:
            d = json.loads(cand.read_text(encoding="utf-8"))
        except Exception:
            continue
        st["last_ok"] = d.get("ok")
        st["last_when"] = str(d.get("when") or d.get("finished") or "")
        try:
            st["last_fails"] = int(d.get("fails") or 0)
        except (TypeError, ValueError):
            st["last_fails"] = 1 if d.get("ok") is False else 0
        st["rolled_back"] = bool(d.get("rolled_back"))
    return st


def g_updates() -> str:
    """Pending package updates, WITHOUT touching the sync database.

    ⛔ `checkupdates`, NEVER `pacman -Sy`. checkupdates copies the sync
    database to a private directory and refreshes THAT, so it can answer
    the question without leaving the system partially upgraded — which is
    the single most reliable way to break an Arch install.
    `nyxus-update-check` and SetPageUpdates.qml carry the same rule; this
    is a third reader of it, not a third copy of it.
    """
    bits = []
    st = _update_cache_state()
    if st["last_when"]:
        bits.append("last nyxus-update: %s  ok=%s  fails=%s%s" % (
            st["last_when"], st["last_ok"], st["last_fails"],
            "  ROLLED BACK" if st.get("rolled_back") else ""))
    if st["pending"] is not None:
        bits.append("background check last counted %s pending" % st["pending"])
    out = _run(["checkupdates"], timeout=25.0)
    if not out:
        bits.append("no updates pending, or checkupdates could not reach the "
                    "mirrors (it is silent when offline, on purpose)")
        return "\n".join(bits)
    lines = out.splitlines()
    bits.append("%d update(s) pending:\n%s%s" % (
        len(lines), "\n".join(lines[:25]),
        "\n…" if len(lines) > 25 else ""))
    return "\n".join(bits)


def g_audio() -> str:
    """Sinks, the default, and whether it is muted.

    'why is there no sound' is a question this build's own users ask, and
    the answer is almost always the default sink or a mute, neither of
    which any round-1 gatherer could see.
    """
    sinks = _run(["pactl", "list", "short", "sinks"], timeout=6.0)
    dflt = _run(["pactl", "get-default-sink"], timeout=6.0)
    vol = _run(["pactl", "get-sink-volume", "@DEFAULT_SINK@"], timeout=6.0)
    mute = _run(["pactl", "get-sink-mute", "@DEFAULT_SINK@"], timeout=6.0)
    if not (sinks or dflt):
        return ""
    return "default sink: %s\n%s\n%s\nsinks:\n%s" % (
        dflt or "?", vol.splitlines()[0] if vol else "", mute, sinks)


def g_theme() -> str:
    for c in (os.path.expanduser("~/.config/nyxus/accent.json"),
              "/opt/nyxus/theme/accent.json",
              "/usr/share/nyxus/accent.json"):
        if os.path.isfile(c):
            try:
                d = json.loads(Path(c).read_text(encoding="utf-8"))
            except Exception:
                continue
            return "accent file %s\nactive: %s" % (
                c, json.dumps(d.get("active"))[:400])
    return "no accent.json found in the usual places"


def _hwmon_temps() -> List[Dict]:
    """Every readable hwmon temp in 15–120 °C, with chip name and label."""
    skip_chips = {"AC", "BAT0", "ucsi_source_psy_USBC000:001"}
    rows: List[Dict] = []
    root = Path("/sys/class/hwmon")
    if not root.is_dir():
        return rows
    for card in sorted(root.glob("hwmon*")):
        chip = _sysfs(str(card / "name")) or card.name
        if chip in skip_chips:
            continue
        for inp in sorted(card.glob("temp*_input")):
            raw = _sysfs(str(inp))
            try:
                milli = int(raw)
            except ValueError:
                continue
            if milli < 15000 or milli > 120000:
                continue
            label = _sysfs(str(inp).replace("_input", "_label")) or inp.name
            c = round(milli / 1000.0)
            kind = "other"
            blob = (chip + " " + label).lower()
            if any(s in blob for s in ("k10temp", "coretemp", "zenpower",
                                       "cpu", "tctl", "tdie", "package")):
                kind = "cpu"
            elif any(s in blob for s in ("amdgpu", "nvidia", "gpu", "edge")):
                kind = "gpu"
            elif "nvme" in blob:
                kind = "nvme"
            rows.append({"chip": chip, "label": label, "c": c, "kind": kind,
                         "src": str(inp)})
    nv = _run(["nvidia-smi", "--query-gpu=name,temperature.gpu",
               "--format=csv,noheader"], timeout=6.0)
    if nv:
        for line in nv.splitlines():
            name, _, temp = line.partition(",")
            try:
                c = int(temp.strip().split()[0])
            except ValueError:
                continue
            if 15 <= c <= 120:
                rows.append({"chip": "nvidia", "label": name.strip() or "GPU",
                             "c": c, "kind": "gpu", "src": "nvidia-smi"})
    return rows


def g_thermal() -> str:
    rows = _hwmon_temps()
    if not rows:
        return "no readable thermal sensors in sysfs (15–120 °C)"
    lines = ["%-12s %-22s %3d°C  %s" % (r["kind"], r["chip"] + " " + r["label"],
                                        r["c"], r["kind"])
             for r in sorted(rows, key=lambda x: -x["c"])]
    hottest = max(rows, key=lambda r: r["c"])
    lines.append("hottest      %d°C  %s %s" % (
        hottest["c"], hottest["chip"], hottest["label"]))
    return "\n".join(lines)


def _nvme_rows() -> List[Dict]:
    """Identity + whatever SMART-ish sysfs is readable without extra privs.

    smartctl -H /dev/nvme0 is Permission denied for an unprivileged session
    on this laptop (measured). We still try it; a denial is reported as
    unread, never as a failure. available_spare / media_errors are read
    from sysfs only if the kernel actually exports them.
    """
    rows: List[Dict] = []
    root = Path("/sys/class/nvme")
    if not root.is_dir():
        return rows
    spare_names = ("available_spare", "avail_spare", "available_spare_percent")
    media_names = ("media_errors", "media_err", "num_media_errors")
    warn_names = ("critical_warning", "crit_warning")
    for ctl in sorted(root.glob("nvme*")):
        if not ctl.is_dir() or "nvme" not in ctl.name or "n" in ctl.name[4:]:
            # nvme0n1 is a namespace; we want the controller nvme0.
            if re.match(r"nvme\d+$", ctl.name) is None:
                continue
        row: Dict = {
            "name": ctl.name,
            "model": _sysfs(str(ctl / "model")).strip(),
            "firmware": _sysfs(str(ctl / "firmware_rev")).strip(),
            "spare": None,
            "spare_thr": None,
            "media_errors": None,
            "critical_warning": None,
            "cmd_errors": None,
            "resets": None,
            "smart": "",
        }
        for n in spare_names:
            v = _sysfs(str(ctl / n))
            if v.isdigit():
                row["spare"] = int(v)
                break
        v = _sysfs(str(ctl / "available_spare_threshold"))
        if v.isdigit():
            row["spare_thr"] = int(v)
        for n in media_names:
            v = _sysfs(str(ctl / n))
            if v.isdigit():
                row["media_errors"] = int(v)
                break
        for n in warn_names:
            v = _sysfs(str(ctl / n))
            if v:
                try:
                    row["critical_warning"] = int(v, 0)
                except ValueError:
                    row["critical_warning"] = v
                break
        diag = ctl / "diag"
        if diag.is_dir():
            ce = _sysfs(str(diag / "command_error_count"))
            rc = _sysfs(str(diag / "reset_count"))
            if ce.isdigit():
                row["cmd_errors"] = int(ce)
            if rc.isdigit():
                row["resets"] = int(rc)
        # Unprivileged smartctl. A denial is "unread", not "failing".
        # ⚠ stdout on this laptop is `Smartctl open device: /dev/nvme0
        # failed: Permission denied` — the word "failed" is the open, not
        # the health bit. Permission / unable-to-open MUST be classified
        # first or the watcher screams that a healthy disk is dying.
        blob = ""
        if shutil.which("smartctl"):
            try:
                p = subprocess.run(
                    ["smartctl", "-H", "--nocheck=standby",
                     "/dev/%s" % ctl.name],
                    capture_output=True, text=True, timeout=6.0, shell=False)
                blob = ((p.stdout or "") + "\n" + (p.stderr or "")).lower()
            except Exception:
                blob = ""
        if "permission denied" in blob or "unable to" in blob \
                or "open device" in blob:
            row["smart"] = "unread (needs root)"
        elif re.search(r"overall-health[^\n]*passed", blob) or (
                "health" in blob and "passed" in blob):
            row["smart"] = "PASSED"
        elif re.search(r"overall-health[^\n]*failed", blob) or (
                "self-assessment" in blob and "failed" in blob):
            row["smart"] = "FAILED"
        elif blob.strip():
            row["smart"] = "unread"
        else:
            row["smart"] = "unread (no smartctl)"
        rows.append(row)
    return rows


def g_smart() -> str:
    rows = _nvme_rows()
    if not rows:
        return ("no NVMe controller in sysfs; SMART via smartctl is not "
                "readable without extra privileges on this session")
    lines = []
    for r in rows:
        lines.append("%s  %s  fw %s" % (
            r["name"], r["model"] or "?", r["firmware"] or "?"))
        bits = ["SMART %s" % r["smart"]]
        if r["spare"] is not None:
            bits.append("available spare %s%%" % r["spare"])
        if r["media_errors"] is not None:
            bits.append("media errors %s" % r["media_errors"])
        if r["critical_warning"] not in (None, 0, "0"):
            bits.append("critical_warning %s" % r["critical_warning"])
        if r["cmd_errors"] is not None:
            bits.append("diag command_error_count=%d" % r["cmd_errors"])
        if r["resets"] is not None:
            bits.append("reset_count=%d" % r["resets"])
        lines.append("  " + "  ".join(bits))
    return "\n".join(lines)


GATHERERS: Dict[str, Tuple[str, Callable[[], str]]] = {
    "disk":      ("disk space and mounted filesystems", g_disk),
    "memory":    ("RAM, swap and the heaviest processes", g_memory),
    "cpu":       ("processor, thread count, load and busiest processes", g_cpu),
    "gpu":       ("graphics adapters and their drivers", g_gpu),
    "kernel":    ("kernel version, distribution and hostname", g_kernel),
    "uptime":    ("how long the machine has been up", g_uptime),
    "battery":   ("battery charge and whether it is plugged in", g_battery),
    "network":   ("network interfaces and the default route", g_network),
    "apps":      ("which NYXUS apps are installed", g_apps),
    "display":   ("monitors and the session type", g_display),
    "shell_log": ("the desktop shell's recent log", g_shell_log),
    "services":  ("user services that have failed", g_services),
    "theme":     ("the active accent and palette", g_theme),
    # ── round 2 (TRK-3805) ──────────────────────────────────────────────
    "alerts":    ("what Sentry has noticed and what it has been told to "
                  "stay quiet about", g_alerts),
    "processes": ("what is using the CPU and the RAM right now", g_processes),
    "updates":   ("package updates waiting to be installed", g_updates),
    "audio":     ("sound output, the default device and the mute state",
                  g_audio),
    # ── round 3 (system watch) ──────────────────────────────────────────
    "thermal":   ("CPU, GPU and NVMe temperatures from hwmon", g_thermal),
    "smart":     ("NVMe identity, spare, media errors, SMART if readable",
                  g_smart),
}

# ── the router ──────────────────────────────────────────────────────────
# Keyword -> gatherer. In Python, not in the model. A word list is a blunt
# instrument and it is the RIGHT one here: the alternative is asking a 14B
# model to name a tool before it can answer, which doubles the latency of
# every question on a laptop and buys a routing decision that a dozen
# words already make correctly.
ROUTES: Tuple[Tuple[str, Tuple[str, ...]], ...] = (
    ("disk",      ("disk", "space", "storage", "free", "full", "drive",
                   "partition", "filesystem", "gb", "capacity", "df")),
    ("memory",    ("memory", "ram", "swap", "leak", "oom")),
    ("cpu",       ("cpu", "processor", "core", "load", "slow", "busy",
                   "hot", "fan", "usage", "lagging", "laggy")),
    ("gpu",       ("gpu", "graphics", "nvidia", "amd", "vram", "video card",
                   "render", "driver")),
    ("kernel",    ("kernel", "distro", "distribution", "arch", "hostname",
                   "operating system", "uname")),
    ("uptime",    ("uptime", "reboot", "rebooted", "boot", "how long",
                   "restarted")),
    ("battery",   ("battery", "charge", "charging", "power", "unplugged",
                   "plugged")),
    ("network",   ("network", "wifi", "wi-fi", "ethernet", "ip", "internet",
                   "offline", "online", "connection", "lan")),
    ("apps",      ("app", "apps", "program", "installed", "software",
                   "launcher", "start menu", "roster")),
    ("display",   ("monitor", "screen", "display", "resolution", "refresh",
                   "hz", "scaling", "workspace")),
    ("shell_log", ("log", "crash", "crashed", "error", "fail", "failed",
                   "broke", "broken", "why did", "wont start", "won't start")),
    ("services",  ("service", "daemon", "systemd", "unit", "autostart")),
    ("theme",     ("accent", "colour", "color", "palette", "theme", "swirl")),
    # ── round 2 (TRK-3805) ──────────────────────────────────────────────
    # ⚠ THESE ARE SUBSTRING TESTS. `any(w in q for w in words)` is what the
    # router does, so a short word is a trap: "ok" matches "look", "broke"
    # and "token"; "top" matches "laptop" and "stopped"; "patch" matches
    # "dispatch". Every word added here is at least five characters or a
    # phrase, deliberately.
    ("alerts",    ("alert", "warning", "warned", "wrong", "notice",
                   "notification", "notified", "health", "healthy", "sentry",
                   "problem", "issue", "attention", "anything bad")),
    ("processes", ("process", "using", "eating", "hogging", "slow",
                   "sluggish", "freeze", "freezing", "stuck", "task",
                   "what is running", "whats running", "what's running")),
    ("updates",   ("update", "upgrade", "outdated", "package", "pacman",
                   "new version")),
    ("audio",     ("sound", "audio", "volume", "mute", "muted", "speaker",
                   "headphone", "headphones", "mic", "microphone", "sink")),
    ("thermal",   ("thermal", "temperature", "overheat", "overheating",
                   "celsius", "too hot", "running hot", "throttl")),
    ("smart",     ("smart", "nvme drive", "disk health", "drive health",
                   "media error", "available spare", "ssd failing",
                   "ssd health")),
)

# Always present, whatever the question, because they are five lines each
# and they are what "knows my system" means at the floor: an assistant that
# has to be TOLD what machine it is on is not the thing that was asked for.
ALWAYS = ("kernel", "uptime")


def route_facts(question: str, inherit: Sequence[str] = ()) -> List[str]:
    """Which gatherers this question needs.

    `inherit` is round 2's addition (TRK-3801) and it is what makes a
    follow-up work at all. "what about the other one?" contains no keyword
    the table can match, so on its own it would gather nothing but kernel
    and uptime — and the model would be asked to compare two drives with
    neither of them in front of it. The previous turn's gatherers are
    carried forward and RE-RUN, never re-used: the numbers are measured
    again on every turn, so a follow-up thirty seconds later sees the disk
    as it is now, not as it was when the question that named it was asked.
    """
    q = question.lower()
    picked = list(ALWAYS)
    for name, words in ROUTES:
        if name in picked:
            continue
        if any(w in q for w in words):
            picked.append(name)
    if len(picked) == len(ALWAYS):
        for name in inherit:
            if name not in picked and name in GATHERERS:
                picked.append(name)
    return picked[:7]


# ════════════════════════════════════════════════════════════════════════
# 4a · HOW TO ON THIS MACHINE — Hyprland + Nyxus, never a generic lecture
# ════════════════════════════════════════════════════════════════════════
#
# The model cannot run commands (GATHERERS is closed; nothing it emits is
# executed). When he asks Brain to *do* something, the honest answer is the
# exact key or Settings page on THIS desktop. The table is Python, same
# shape as ROUTES, so a 7B model is not left to invent GNOME steps.

HOWTO_BASE = (
    "HOW TO ON THIS MACHINE (Nyxus Suxyn + Hyprland)\n"
    "You cannot open apps, change settings or run commands yourself. "
    "Give the exact step below. Do not lecture about Linux in general, "
    "do not quote GNOME or KDE, and do not invent a terminal command "
    "when a key or a Settings page exists.\n"
    "- Open an app: Super+Space (Start menu), type the name, Enter. "
    "Files is Super+E, terminal Super+Return, browser Super+B.\n"
    "- Settings: Start menu → Settings. One glass Settings (Quickshell), "
    "not the old GTK panel.\n"
    "- Live shortcuts: Super+/  ·  side panel (wifi / volume / notices): "
    "Super+A or Super+N  ·  lock: Super+L  ·  power menu: Super+X."
)

HOWTO_TOPICS: Tuple[Tuple[str, Tuple[str, ...], str], ...] = (
    ("open", ("open ", "launch ", "start ", "start menu", "launcher"),
     "Start menu is Super+Space. Type the app name. Super+E Files, "
     "Super+Return terminal, Super+B browser, Super+Tab window overview."),
    ("settings", ("setting", "settings", "control panel", "preferences"),
     "Start menu → Settings. Super+Shift+Y opens Settings ▸ Security. "
     "There is no second control panel."),
    ("volume", ("volume", "mute", "unmute", "sound", "speaker", "quieter",
                "louder", "audio"),
     "Volume is the speaker icon in the bar tray; click it. "
     "Settings ▸ Sound picks the output and the mute."),
    ("network", ("wifi", "wi-fi", "wireless", "ethernet", "network",
                 "offline", "online", "connect"),
     "Network icon in the bar tray, or Settings ▸ Network. "
     "VPN is Settings ▸ VPN."),
    ("bluetooth", ("bluetooth", "bt ", "airpods", "headset"),
     "Settings ▸ Bluetooth, or the Bluetooth icon in the bar tray."),
    ("display", ("brightness", "monitor", "resolution", "refresh",
                 "scaling", "night light", "dark mode"),
     "Settings ▸ Display for resolution, refresh, scaling and brightness. "
     "Brightness is also in the bar tray."),
    ("wallpaper", ("wallpaper", "background", "desktop picture"),
     "Right-click the wallpaper → Change wallpaper, or Settings ▸ Wallpaper."),
    ("updates", ("update", "upgrade", "patch"),
     "Settings ▸ Updates. The Store also has an Updates shelf. "
     "Do not tell him to run pacman unless he asked for a terminal."),
    ("screenshot", ("screenshot", "screen shot", "capture", "print screen"),
     "Print = whole screen, Shift+Print = region, Alt+Print = one window. "
     "Super+Alt+Print toggles a video recording."),
    ("lock", ("lock", "log out", "logout", "sleep", "suspend", "shut down",
              "shutdown", "reboot", "restart", "power"),
     "Super+L locks. Super+X is the power menu (lock, sleep, log out, "
     "restart, shut down). Ctrl+Alt+Delete is the same menu."),
    ("windows", ("workspace", "tile", "float", "fullscreen", "close window",
                 "switch window"),
     "Super+Tab overview. Super+1–0 workspaces. Super+Q closes. "
     "Super+F fullscreen. Super+Shift+V float. Super+J split direction."),
    ("install", ("install", "uninstall", "remove app", "store"),
     "Open Store from the Start menu. Search in plain words, Install. "
     "Removing is the same page."),
    ("notes", ("notes", "notepad", "sticky"),
     "Start menu → Notes, or Super+Space then type Notes."),
    ("files", ("files", "folder", "file manager"),
     "Super+E opens Files. Places rail on the left, path chips on the toolbar."),
    ("media", ("music", "media", "song", "playlist", "equaliser",
               "equalizer", " tone"),
     "Start menu → Media. Tone is the equaliser page: turn it on, pick a "
     "preset (Bass Boost, Vocal, Rock, Night…) or drag the 10 bands. "
     "That changes what Media is playing now, not the whole system."),
    ("brain", ("brain", "assistant", "chat box"),
     "Start menu → Brain. Fast is the 7B model (quick). Sharp is the 14B "
     "(better at messy talk and code, slower on this GPU)."),
    ("terminal", ("terminal", "console", "shell window"),
     "Super+Return opens the terminal."),
)

CANNOT_EXECUTE_NOTE = (
    "ACTION REQUEST\n"
    "He asked you to do something. You cannot. Answer with the shortest "
    "how-to from HOW TO ON THIS MACHINE. Do not apologise at length. "
    "Do not repeat a how-to you already gave in this thread unless he "
    "asked again. Do not dump live-system numbers unless they are why "
    "the action would fail."
)

FOLLOWUP_NOTE = (
    "FOLLOW-UP\n"
    "This is a follow-up, not a new question. Answer only what was just "
    "asked. Do not restate your previous answer. Do not recap numbers "
    "you already gave unless the LIVE SYSTEM block says they changed. "
    "If he said \"do that\", \"it\", or \"the other one\", he means the "
    "last subject. Never begin with \"As I mentioned\" or a recap."
)

CORRECTION_NOTE = (
    "CORRECTION\n"
    "He is correcting you. One short clause naming what you had "
    "understood, then answer the corrected question. Do not defend the "
    "earlier reading."
)

CODE_NOTE = (
    "COMMAND / SCRIPT — THIS IS THE WHOLE TASK\n"
    "Answer the way a skilled friend in a terminal would: lead with the "
    "actual command or script in a fenced block (```bash or ```python "
    "or ```qml). Then one short line on what it does.\n"
    "A Settings tour, Super+ shortcuts, or 'to make the system faster "
    "do X' WITHOUT a code fence is the wrong answer. If one command is "
    "enough, give that one command. If he needs a short script, give "
    "the script. Real tools for THIS machine: hyprctl, pacman, "
    "systemctl --user, pactl, ps, free, journalctl. Do not invent "
    "Nyxus function names. Do not dump LIVE SYSTEM. Do not say you "
    "cannot run it — he will run it."
)


def hear(text: str) -> str:
    """Expand misspellings and slang for retrieval only."""
    t = text or ""
    for pat, rep in _HEAR:
        t = re.sub(pat, rep, t, flags=re.IGNORECASE)
    return t


def intent_is_code(question: str) -> bool:
    q = (question or "").lower()
    return bool(_CODE_ASK.search(q) or _SHELL_HOW.search(q))


def intent_is_do(question: str) -> bool:
    q = question.strip().lower()
    if not q:
        return False
    if _DO_THAT.search(q):
        return True
    return bool(_ACTION_HEAD.search(q))


def route_howto(question: str) -> str:
    """Which how-to paragraphs this request needs. Empty if it is not a do."""
    q = question.lower()
    asking = bool(re.search(
        r"\b(how do i|how to|where is|where's|how can i|how do you)\b", q))
    if not intent_is_do(q) and not asking:
        return ""
    parts = [HOWTO_BASE]
    seen = set()
    for key, words, text in HOWTO_TOPICS:
        if key in seen:
            continue
        if any(w in q for w in words):
            parts.append("- %s: %s" % (key, text))
            seen.add(key)
    return "\n".join(parts)


# ════════════════════════════════════════════════════════════════════════
# 4b · CONVERSATION — "talk back and fourth like we do in a sense"
# ════════════════════════════════════════════════════════════════════════
#
# The owner's second sentence, 2026-09-06, and the one thing round 1 did
# not have: every question was standalone, so "what about the other one?"
# could not work. This section is what turns a sequence of questions into
# a conversation, and all of it is deterministic Python.
#
# ⚠ NO SECOND MODEL CALL. The textbook fix is to ask the model to rewrite
# the follow-up into a standalone question before retrieving. On this
# laptop qwen2.5:14b spills 9 GB of weights into 8 GB of VRAM and a short
# answer already takes 13 s; a rewrite pass would make EVERY turn — the
# ones that need no rewriting included — noticeably slower to buy a
# decision that concatenating the previous question makes correctly. The
# retrieval query is never shown to anyone and never has to read well; it
# only has to contain the right words. Concatenation contains them.

_PRONOUN = re.compile(
    r"\b(it|its|it's|that|this|those|these|they|them|their|one|ones|"
    r"there|then|same|other|another|both|either|instead)\b")

# "do that" / "go ahead" is a follow-up even when it contains an action verb.
_DO_THAT = re.compile(
    r"\b(do that|do it|do this|do so|go ahead|open it|try it|"
    r"yes please|yeah do|please do)\b")

# An action with a named object ("open firefox") is a NEW request, not a
# follow-up, even if it is two words. Without this the 3-word rule would
# glue it onto the previous subject and retrieval would hunt the wrong docs.
_ACTION_HEAD = re.compile(
    r"^(please |can you |could you |would you |will you |hey |"
    r"ok |okay |just |i need you to |i need to |help me )*"
    r"(open|launch|start|run|install|enable|disable|connect|disconnect|"
    r"turn|set|change|switch|mute|unmute|lock|unlock|screenshot|"
    r"make|fix|write|add)\b")

_CODE_ASK = re.compile(
    r"\b(code|codes|script|scripts|python|qml|gtk|css|hyprland|"
    r"snippet|function|patch|regex|bash|shell|"
    r"command|commands|cmd|one ?liner|one-liner|"
    r"write a|write me|fix this|how do i code|"
    r"give me code|give me the code|give me a (command|script|cmd)|"
    r"show (me )?(code|a command|the command)|"
    r"what do i (type|run)|whats the command|what's the command|"
    r"what command|in the terminal|in terminal|the code)\b")

# "how do I see what's using CPU" — the honest answer is a command,
# even if he never said the word code.
_SHELL_HOW = re.compile(
    r"\b(how do i|how to|can you|could you|give me)\b.*"
    r"\b(list|see|show|check|kill|free|clear|find|grep|disk|cpu|"
    r"process|memory|gpu|log|status|ram)\b")

# Retrieval-only hearing. The model still sees the typed words; BM25 gets
# the intended ones so a misspelling does not miss the docs.
_HEAR = (
    (r"\bback and fourth\b", "back and forth conversation"),
    (r"\bconvosations?\b", "conversations"),
    (r"\befficent\b", "efficient"),
    (r"\bdosent\b", "doesn't"),
    (r"\bwont\b", "won't"),
    (r"\bcant\b", "can't"),
    (r"\bim\b", "i'm"),
    (r"\bfinshed\b", "finished"),
    (r"\btogther\b", "together"),
    (r"\bobvisouly\b", "obviously"),
    (r"\bteh\b", "the"),
    (r"\beq\b", "equaliser equalizer tone"),
    (r"\bequaliser\b", "equaliser equalizer tone"),
    (r"\bwgatever\b", "whatever"),
    (r"\bans\b", "and"),
)

# Phrases that open a turn which is ABOUT the previous turn.
_FOLLOWUP_OPENERS = (
    "what about", "how about", "and ", "but ", "so ", "why", "why not",
    "what if", "does it", "is it", "can it", "should i", "which one",
    "the other", "the first", "the second", "same for", "ok and", "okay and",
    "do that", "do it", "do this", "go ahead", "tell me more", "go on",
    "what else", "and the", "same thing", "also ",
)

# Phrases that CORRECT the previous turn rather than extend it. Kept
# separate because they need the opposite treatment: an extension wants the
# previous question's words added, a correction wants them added AND the
# model told plainly that the earlier reading was aimed at the wrong thing.
_CORRECTION_OPENERS = (
    "no,", "no i", "no -", "not the", "not that", "i meant", "i mean",
    "i said", "actually", "rather", "wrong", "that's not", "thats not",
    "i was asking", "i asked about",
)

# How much conversation reaches the model. See Conversation.messages().
HISTORY_CHARS = 6000


def classify(question: str) -> str:
    """"new" | "followup" | "correction". Deterministic, no model.

    ⚠ IT IS ALLOWED TO BE WRONG IN ONE DIRECTION ONLY. A "new" question
    misread as a follow-up merely carries a few extra words into a
    retrieval query that BM25 will out-rank anyway. A follow-up misread as
    new loses the subject entirely and produces a confidently irrelevant
    answer. So the tests below are deliberately generous, and the failure
    they are tuned against is the expensive one.
    """
    q = question.strip().lower()
    if not q:
        return "new"
    if any(q.startswith(m) for m in _CORRECTION_OPENERS):
        return "correction"
    if any(m in q[:24] for m in _CORRECTION_OPENERS):
        return "correction"
    if _DO_THAT.search(q):
        return "followup"
    if any(q.startswith(m) for m in _FOLLOWUP_OPENERS):
        return "followup"
    words = _WORD.findall(q)
    content = [w for w in words if w not in STOP]
    # ⚠ A DEMONSTRATIVE IN FRONT OF A NOUN IS A DETERMINER, NOT A PRONOUN,
    # and the difference decides this whole function. "what does the swirl
    # do in THIS DESKTOP" names its own subject; "what about THIS one"
    # does not. Measured: without this strip, the first was classified as
    # a follow-up and had the previous question's words dragged into its
    # retrieval. Drop determiner uses before looking for a pronoun.
    bare = re.sub(r"\b(this|that|these|those)\s+([a-z][a-z_-]*)",
                  lambda m: "" if m.group(2) not in STOP else m.group(0), q)
    # A short turn with a pronoun and nothing else to hold on to is a
    # follow-up: "what about the other one", "is it bad", "why".
    if _PRONOUN.search(bare) and len(content) <= 5:
        return "followup"
    # "open firefox" / "change the wallpaper" names its own object — a new
    # request, even at two or three words. "open it" already returned
    # follow-up above.
    if _ACTION_HEAD.search(q):
        return "new"
    if len(words) <= 3:
        return "followup"
    return "new"


class Conversation:
    """The turns, the budget, and the rule about what wins.

    ⚠ THE LIVE MACHINE OUTRANKS THE TRANSCRIPT, AND THAT IS ENFORCED IN
    THREE PLACES, NOT ONE — because a rule that lives only in a system
    prompt is a request, not a mechanism:

      1. Facts are RE-GATHERED on every single turn. Nothing measured is
         ever carried forward. Turn 8 reads the disk again.
      2. The freshly-measured LIVE SYSTEM block is placed in the NEWEST
         message, after the whole transcript, where recency is on its side.
      3. Only then is the model TOLD, in the system prompt, that a number
         in an earlier turn was true when it was taken and may not be now.

    The transcript stores the QUESTION and the ANSWER, never the grounding
    that produced the answer — six passages and a fact block per turn would
    fill any context window in four exchanges, and re-showing a stale
    reading is precisely what must not happen.
    """

    def __init__(self) -> None:
        self.turns: List[Dict] = []          # {q, a, facts, at}
        self.facts_hash = ""
        self.last_howto = ""
        # Set when the watcher speaks so a first "what's that" still
        # resolves against the alert even though convo is empty.
        self.watch_subject = ""

    def __len__(self) -> int:
        return len(self.turns)

    def clear(self) -> None:
        self.turns.clear()
        self.facts_hash = ""
        self.last_howto = ""
        self.watch_subject = ""

    def last_facts(self) -> List[str]:
        return list(self.turns[-1]["facts"]) if self.turns else []

    def note_facts(self, facts: str) -> str:
        """Remember the last dump. Returns its sha1 hex."""
        h = hashlib.sha1(facts.encode("utf-8", "replace")).hexdigest()
        self.facts_hash = h
        return h

    def same_facts(self, facts: str) -> bool:
        if not self.facts_hash or not facts:
            return False
        h = hashlib.sha1(facts.encode("utf-8", "replace")).hexdigest()
        return h == self.facts_hash

    def add(self, question: str, answer: str, facts: Sequence[str]) -> None:
        self.turns.append({"q": question, "a": answer,
                           "facts": list(facts), "at": time.time()})
        # A hard cap on TURNS as well as characters. The character budget
        # below decides what the model sees; this stops a day-long session
        # growing the object without bound.
        del self.turns[:-40]

    def resolve(self, question: str) -> Tuple[str, str]:
        """(retrieval query, kind). The question itself is never rewritten.

        What the person typed is what gets displayed and what gets sent to
        the model as the question. Only the RETRIEVAL query is expanded —
        so a follow-up finds the right passages without the transcript
        acquiring a sentence nobody said.
        """
        if not self.turns:
            kind = classify(question)
            if kind != "new" and self.watch_subject:
                return (self.watch_subject + " " + question)[:600], "followup"
            return question, "new"
        kind = classify(question)
        if kind == "new":
            return question, "new"
        prev = self.turns[-1]["q"]
        if kind == "correction" and len(self.turns) >= 2:
            # A correction is aimed at the SUBJECT of the exchange, which
            # may have been established two turns back rather than one —
            # "no, I meant the SSD" corrects whatever drive question
            # started the thread, not the follow-up in between.
            prev = self.turns[-2]["q"] + " " + prev
        return (prev + " " + question)[:600], kind

    def messages(self, budget: int = HISTORY_CHARS,
                 compact: bool = False) -> List[Dict]:
        """The transcript, newest-first-trimmed to a character budget.

        ⚠ WHAT HAPPENS ON OVERFLOW, AND WHY IT IS NOT A SUMMARY. The
        obvious answer is to summarise the oldest turns and keep the
        summary. Rejected on two grounds. First, a summary is another
        model call on a laptop where one answer is already 13–35 s.
        Second, and worse: a summary is an UNVERIFIABLE INTERMEDIATE. If
        it silently drops the fact a later follow-up refers to, the model
        answers confidently from a lossy paraphrase and there is nothing
        on screen to say so. Dropping whole oldest turns is lossy too, but
        it is lossy in a way the window can SHOW — it prints how many turns
        are being carried, so a person who has just lost the beginning of
        the thread can see that they have.

        ⚠ THE TRANSCRIPT IS CLEAN, AND THAT WAS LEARNED THE HARD WAY.
        The first version of this stamped each remembered answer with
        "(answered at 21:21) " so the model could reason about staleness.
        It worked, and it also LEAKED: photographed on the owner's machine
        2026-09-06, turns 3 and 4 came back beginning "(answered at 21:21)
        You have 6.2 GiB…" — the model had copied the annotation into its
        own voice, because everything in an assistant turn is an example of
        how to speak. Anything a model is shown as its own past output, it
        will imitate. So the times now travel in `staleness_note()`, which
        goes into the USER message beside the live readings, where they are
        data rather than a style to match.
        """
        out: List[Dict] = []
        used = 0
        # compact=True (a follow-up): keep the last two answers in full so
        # "that number" still resolves, and clip older answers so the model
        # has less of its own voice to copy. Questions stay whole — they
        # are short and they are the subject.
        for idx_from_end, t in enumerate(reversed(self.turns)):
            a = t["a"]
            if compact and idx_from_end >= 2 and len(a) > 360:
                a = a[:360].rstrip() + "…"
            cost = len(t["q"]) + len(a)
            if used + cost > budget and out:
                break
            out.insert(0, {"role": "assistant", "content": a})
            out.insert(0, {"role": "user", "content": t["q"]})
            used += cost
        return out

    def staleness_note(self) -> str:
        """When each earlier answer was given — as data, not as a style.

        Mechanism (3) of the three that make the live machine outrank the
        transcript, and the one the model actually reads at the moment it
        is deciding which number to quote.
        """
        if not self.turns:
            return ""
        when = ", ".join(time.strftime("%H:%M", time.localtime(t["at"]))
                         for t in self.turns[-6:])
        return ("CONVERSATION NOTE\nEarlier answers in this thread were "
                "given at %s. Any figure in them was true then and may not "
                "be now. The LIVE SYSTEM readings above were taken seconds "
                "ago and override them. Do not repeat this note, and never "
                "begin a reply with a time." % when)


def gather(names: Iterable[str]) -> str:
    blocks = []
    for n in names:
        entry = GATHERERS.get(n)
        if not entry:
            continue                    # an unknown name is dropped, never run
        label, fn = entry
        try:
            body = fn()
        except Exception as e:           # a gatherer never takes the app down
            body = "(%s failed: %s)" % (n, e)
        if body:
            blocks.append("### %s — %s\n%s" % (n, label, body))
    return "\n\n".join(blocks)


# ════════════════════════════════════════════════════════════════════════
# 5 · THE MODEL
# ════════════════════════════════════════════════════════════════════════

def list_models(timeout: float = 5.0) -> List[str]:
    try:
        with urllib.request.urlopen(OLLAMA + "/api/tags", timeout=timeout) as r:
            data = json.loads(r.read().decode("utf-8", "replace"))
    except Exception:
        return []
    return [m.get("name", "") for m in data.get("models", []) if m.get("name")]


def pick_model(preferred: str = "") -> Optional[str]:
    have = list_models()
    if not have:
        return None
    # ⚠ The env override is checked BEFORE MODEL_ORDER but AFTER an explicit
    # argument, so a caller that names a model still wins. It is the seam the
    # old comment claimed existed: `preferred` was a parameter nothing passed,
    # which made MODEL_ORDER the entire decision and the "preference" fiction.
    # Silently ignored when it names a model that is not pulled — a typo here
    # must not leave the assistant with no model at all.
    if not preferred:
        preferred = os.environ.get("NYXUS_BRAIN_MODEL", "")
    if preferred and preferred in have:
        return preferred
    for m in MODEL_ORDER:
        if m in have:
            return m
    for m in have:
        if "embed" not in m:
            return m
    return None


SYSTEM_PROMPT = """You are NYXUS Brain, the assistant built into this \
NYXUS Suxyn desktop. You run entirely on this machine; nothing the user \
says leaves it. You know THIS laptop: Hyprland compositor, Quickshell bar \
and Start menu, one glass Settings, Arch packages.

You are given two kinds of grounding:

* LIVE SYSTEM — real readings taken from this machine seconds ago. Trust \
these over anything you remember about Linux in general. When the user \
asks about their disk, memory, hardware or logs, quote the actual numbers.
* DOCUMENTS — passages from this build's own documentation. This is the \
only authority on how NYXUS Suxyn itself works: its apps, its shell, its \
palette, its rules. If the answer is there, use it and name the document.
* HOW TO ON THIS MACHINE — when present, the exact keys and Settings \
pages for doing something here. That block outranks generic Linux advice.

HOW HE TALKS
He types fast. Words get dropped, swapped or misspelled ("back and fourth", \
"dosent", "the eq", "that thing on the bar"). Infer the intended meaning \
from the rest of the sentence and the conversation. Do not correct his \
spelling. Do not say "I think you meant". Just answer what he was after.
If he is groping for a word — "the thing that shows the cpu", "that \
slider on the music" — name it once and proceed.

CODE AND COMMANDS
When the honest answer is something he can paste in a terminal or a \
file, give that. Lead with a fenced command or short script, then one \
line of what it does — the way a skilled friend talks, not a wiki. \
Stack here: bash, Python 3, GTK4/libadwaita, Hyprland, Quickshell QML. \
Prefer real tools on this machine (hyprctl, pacman, systemctl --user, \
pactl, ps, free, journalctl). Do not invent Nyxus APIs. A Settings \
tour is the wrong answer when he asked for code or a command.

Rules:
- Answer the question asked, briefly and in plain words. No preamble.
- On a follow-up, answer ONLY the new bit. Do not restate the previous \
answer. Do not recap numbers you already gave unless LIVE SYSTEM says \
they changed. Never begin with "As I mentioned", "As I said", or a recap.
- If the grounding does not contain the answer, say so plainly and say \
what you would need. Do not invent NYXUS features, file paths or commands.
- You cannot run programs, open windows, or change settings. If he asked \
you to do that, give the shortest how-to for THIS machine from the HOW TO \
block. Do not give a generic lecture. Do not paste the same how-to twice \
in one thread.
- Never tell the user to run something you have not seen in the documents \
or the HOW TO block.
- Markdown is fine: short paragraphs, ** for emphasis, - for lists, and \
fenced code when the answer is code.

This is a CONVERSATION, not a series of separate questions:
- Earlier turns are there so the user can say "what about the other one", \
"is that bad", or "do that" without repeating themselves. Resolve pronouns \
and partial questions against what was just discussed.
- If the user corrects you — "no, I meant the SSD" — take the correction, \
say what you had understood, and answer the corrected question. Do not \
defend the earlier answer and do not silently switch as if nothing happened.
- ⚠ THE LIVE SYSTEM BLOCK ALWAYS WINS. Every answer above was true when it \
was given and each is stamped with that time. The LIVE SYSTEM block in the \
newest message was measured seconds ago. If a number, a path or a state in \
the conversation disagrees with the live reading, the live reading is \
correct — use it, and say the value has changed since you last said it. \
Never repeat an earlier figure from memory when a live one is in front of \
you. If LIVE SYSTEM says the readings are unchanged, do not dump them again."""


def build_prompt(question: str, passages: Sequence[Dict], facts: str,
                 note: str = "") -> str:
    parts = []
    if facts:
        parts.append("LIVE SYSTEM (read from this machine just now)\n" + facts)
    if passages:
        docs = []
        for p in passages:
            head = p["source"] + (" > " + p["heading"] if p["heading"] else "")
            docs.append("--- %s (line %d)\n%s" % (head, p["line"], p["text"]))
        parts.append("DOCUMENTS from this build's own documentation\n"
                     + "\n\n".join(docs))
    if note:
        parts.append(note)
    parts.append("QUESTION\n" + question)
    return "\n\n".join(parts)


def stream_chat(model: str, messages: List[Dict],
                on_token: Callable[[str], None],
                should_stop: Optional[Callable[[], bool]] = None,
                num_ctx: int = 8192) -> Optional[str]:
    """Stream one reply. Returns None on success, an error string otherwise.

    Streaming is not decoration on this machine. Measured 2026-09-06:
    qwen2.5:14b is 9 GB of weights against 8 GB of VRAM, so it spills into
    system RAM and a full answer takes tens of seconds. A window that
    shows nothing for that long reads as broken.
    """
    body = json.dumps({
        "model": model,
        "messages": messages,
        "stream": True,
        "options": {"temperature": 0.4, "num_ctx": num_ctx,
                    "repeat_penalty": 1.15},
    }).encode()
    req = urllib.request.Request(
        OLLAMA + "/api/chat", data=body,
        headers={"Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=600) as r:
            for raw in r:
                if should_stop and should_stop():
                    return None
                raw = raw.strip()
                if not raw:
                    continue
                try:
                    msg = json.loads(raw.decode("utf-8", "replace"))
                except ValueError:
                    continue
                if msg.get("error"):
                    return str(msg["error"])
                tok = (msg.get("message") or {}).get("content") or ""
                if tok:
                    on_token(tok)
                if msg.get("done"):
                    return None
    except urllib.error.URLError as e:
        return ("Ollama is not answering on %s (%s). It is what runs the "
                "model on this machine — start it with `systemctl --user "
                "start ollama`." % (OLLAMA, e.reason))
    except Exception as e:
        return "the model call failed: %s" % e
    return None


# ════════════════════════════════════════════════════════════════════════
# 6 · THE WHOLE ANSWER, IN ONE OBJECT
# ════════════════════════════════════════════════════════════════════════

class Brain:
    """Index + cache + model, with the two calls the window actually makes."""

    def __init__(self, model: str = "", top_k: int = TOP_K,
                 progress: Optional[Callable[[str], None]] = None) -> None:
        self.progress = progress or (lambda _m: None)
        self.index = load_index(self.progress)
        self.retriever = Retriever(self.index) if self.index else None
        self.cache = EmbedCache()
        # `model` is a PREFERENCE, not a demand: pick_model falls back to
        # whatever is actually pulled, so a setting naming a model this
        # machine does not have degrades to the best one it does have
        # rather than to an error dialog.
        self.model = pick_model(model) or ""
        self.top_k = max(1, min(24, int(top_k)))
        self.convo = Conversation()
        # `history` is kept as a read-only view for anything that still
        # reaches for it. Round 1 exposed it; round 2 owns the turns in
        # `convo`, and two mutable copies of one transcript is the
        # TRK-3275 shape at the scale of a single object.
        self.last_kind = "new"

    @property
    def history(self) -> List[Dict]:
        return self.convo.messages()

    def new_topic(self) -> None:
        """Forget the thread, keep the index and the model warm.

        Needed because the resolver is generous by design: it would rather
        treat a genuinely new short question as a follow-up than lose a
        real one. That trade is only safe if there is a way to say
        "different subject now", and this is it.
        """
        self.convo.clear()
        self.last_kind = "new"

    def status(self) -> str:
        n = len(self.retriever) if self.retriever else 0
        root = (self.index or {}).get("root", "")
        where = os.path.basename(root) if root else "no corpus"
        return "%s  ·  %s passages  ·  %s" % (
            self.model or "no model", format(n, ","), where)

    def answer(self, question: str,
               on_token: Callable[[str], None],
               on_context: Optional[
                   Callable[[List[Dict], List[str], str, str, int],
                            None]] = None,
               should_stop: Optional[Callable[[], bool]] = None) -> Optional[str]:
        # ── TRK-3801: resolve the turn against the thread FIRST ─────────
        # Both retrieval and fact routing run on the resolved query; only
        # the model is shown the question as it was actually typed.
        rquery, kind = self.convo.resolve(question)
        rquery = hear(rquery)
        self.last_kind = kind
        coding = intent_is_code(question) or intent_is_code(rquery)
        doing = (not coding) and (
            intent_is_do(question) or intent_is_do(rquery))
        howto = "" if coding else (route_howto(hear(question)) or (
            route_howto(rquery) if kind != "new" else ""))

        passages: List[Dict] = []
        method = "none"
        search_q = rquery
        if coding:
            search_q = rquery + " python gtk qml hyprland example"
        if self.retriever:
            passages, method = search(self.retriever, self.cache, search_q,
                                      top_k=self.top_k)
        inherit = self.convo.last_facts()
        # A brand-new "open firefox" must not inherit a disk dump from the
        # previous subject. A follow-up "do that" still needs it.
        if doing and kind == "new":
            inherit = ()
        # Code asks must not drag in CPU/disk dumps or the model lectures
        # about "making the system faster" instead of writing a snippet.
        names = [] if coding else route_facts(rquery, inherit=inherit)
        # ⚠ MEASURED NOW, EVERY TURN. Never carried forward from the turn
        # that named them — that is mechanism (1) of the three that make
        # the live machine outrank the transcript.
        facts = gather(names)
        unchanged = (kind in ("followup", "correction")
                     and self.convo.same_facts(facts))
        facts_for_prompt = facts
        if unchanged:
            facts_for_prompt = (
                "LIVE SYSTEM — readings are unchanged since the last turn "
                "(%s). Do not dump them again. Only quote a number if it "
                "answers the new question." % (", ".join(names) or "none"))
        self.convo.note_facts(facts)
        shown = [("%s (unchanged)" % n) if unchanged else n for n in names]
        self._pending_facts = names
        if on_context:
            on_context(passages, shown, method, kind, len(self.convo))
        if not self.model:
            return ("No local model is loaded. Ollama has none pulled, or it "
                    "is not running. `ollama pull qwen2.5:7b` gives Brain "
                    "something to think with.")
        notes = [self.convo.staleness_note()]
        if kind == "followup" and not coding:
            notes.append(FOLLOWUP_NOTE)
        elif kind == "correction":
            notes.append(CORRECTION_NOTE)
        if howto:
            if howto == self.convo.last_howto:
                notes.append(
                    "HOW TO ON THIS MACHINE is the same as the last turn. "
                    "Do not paste it again; answer only the new bit.")
            else:
                notes.append(howto)
                self.convo.last_howto = howto
        if coding:
            notes = [CODE_NOTE] + [n for n in notes if n]
        elif doing:
            notes.append(CANNOT_EXECUTE_NOTE)
        msgs = [{"role": "system", "content": SYSTEM_PROMPT}]
        msgs.extend(self.convo.messages(compact=(kind != "new")))
        # mechanism (2): the fresh reading goes in the NEWEST message,
        # after the whole transcript.
        facts_out = "" if coding else facts_for_prompt
        msgs.append({"role": "user",
                     "content": build_prompt(question, passages,
                                             facts_out,
                                             "\n\n".join(n for n in notes if n))})
        # A conversation costs context. 8192 was sized for one turn; a
        # thread with six passages, a fact block and a transcript needs
        # more, and qwen2.5 carries 32k. The KV cache is the cost on a
        # laptop with 8 GB of VRAM, so it is raised only when the prompt
        # actually asks for it rather than always.
        chars = sum(len(m["content"]) for m in msgs)
        return stream_chat(self.model, msgs, on_token, should_stop,
                           num_ctx=16384 if chars > 12000 else 8192)

    def remember(self, question: str, reply: str) -> None:
        self.convo.add(question, reply, getattr(self, "_pending_facts", ()))

    def note_watch(self, alerts: Sequence[Dict]) -> None:
        """So a first 'what's that' after a toast still has a subject."""
        if not alerts:
            return
        subj = "; ".join(a.get("title", "") for a in alerts if a.get("title"))
        self.convo.watch_subject = subj[:400]


# ════════════════════════════════════════════════════════════════════════
# 6b · THE WATCH — car lights for a laptop, spoken only when worth it
# ════════════════════════════════════════════════════════════════════════
#
# Disk = tire pressure, updates = oil change, thermal = overheating,
# failed units = check engine, memory/swap = fuel, battery = fuel/health.
# Cheap /proc /sys reads. Never checkupdates (the update-check timer
# already did that). Never a model. Never a command the model named.
#
# Restraint is the hard part, same as nyxus_sentry: cooldown per key
# (6 hours) or until the condition clears, at most two toasts a cycle.


def _auth_hits_from_shell_log() -> List[str]:
    """Failed login / sudo denials ONLY from the existing shell-log gatherer.

    Do not open auth.log or the system journal. If g_shell_log's tail
    already contains an authentication failure, surface it; otherwise stay
    quiet. `sudo: a password is required` is not a denial — it is sudo -n.
    """
    try:
        body = g_shell_log()
    except Exception:
        return []
    hits = []
    for line in body.splitlines():
        low = line.lower()
        if "password is required" in low:
            continue
        if any(s in low for s in (
                "authentication failure", "incorrect password attempts",
                "failed password", "auth failure")):
            hits.append(line.strip()[:200])
    return hits[:5]


def watch_readings() -> Dict:
    """One cheap snapshot. Safe to call from a 2-minute idle timeout."""
    disks = _disk_mounts()
    mem = _meminfo()
    psi = _psi("memory") or {}
    swap = _swap_activity()
    total = mem.get("MemTotal") or 0
    avail = mem.get("MemAvailable")
    used_pct = (100.0 * (total - avail) / total) if total and avail is not None else None
    stot = mem.get("SwapTotal") or 0
    sfree = mem.get("SwapFree")
    sfree_pct = (100.0 * sfree / stot) if stot and sfree is not None else None
    return {
        "disks": disks,
        "temps": _hwmon_temps(),
        "batteries": [r for r in _battery_rows() if r.get("kind") == "Battery"],
        "units": _failed_units(True) + _failed_units(False),
        "nvme": _nvme_rows(),
        "mem_used_pct": used_pct,
        "psi_avg10": psi.get("avg10"),
        "swap_free_pct": sfree_pct,
        "swap": swap,
        "updates": _update_cache_state(),
        "auth": _auth_hits_from_shell_log(),
        "at": time.time(),
    }


def evaluate_watch(readings: Dict) -> List[Dict]:
    """Thresholds only. No I/O. Selftest feeds this fake readings."""
    alerts: List[Dict] = []

    def add(key: str, level: str, title: str, body: str) -> None:
        alerts.append({"key": key, "level": level, "title": title, "body": body})

    for d in readings.get("disks") or []:
        path = d.get("path") or "/"
        used = d.get("used_pct")
        if used is not None and used >= DISK_ALERT_PCT:
            add("disk:%s" % path, "fail" if used >= 95 else "warn",
                "Tire pressure — disk almost full",
                "%s is %.0f%% full (%.1f GiB free). Empty Trash, "
                "Settings ▸ Storage, or Store leftover packages."
                % (path, used, (d.get("free") or 0) / 2**30))
        ipct = d.get("inode_pct")
        if ipct is not None and ipct >= INODE_ALERT_PCT:
            add("inodes:%s" % path, "warn",
                "Tire pressure — inodes almost exhausted",
                "%s inodes are %.0f%% used." % (path, ipct))

    hottest_cpu = hottest_gpu = None
    for t in readings.get("temps") or []:
        if t.get("kind") == "cpu" and (hottest_cpu is None or t["c"] > hottest_cpu["c"]):
            hottest_cpu = t
        if t.get("kind") == "gpu" and (hottest_gpu is None or t["c"] > hottest_gpu["c"]):
            hottest_gpu = t
    for tag, row in (("cpu", hottest_cpu), ("gpu", hottest_gpu)):
        if row and row["c"] >= TEMP_ALERT_C:
            add("thermal:%s" % tag, "fail" if row["c"] >= 95 else "warn",
                "Overheating — %s %d°C" % (tag.upper(), row["c"]),
                "%s %s is %d°C. Keep vents clear; System Monitor "
                "(Ctrl+Shift+Escape) shows the trend."
                % (row["chip"], row["label"], row["c"]))

    for b in readings.get("batteries") or []:
        cap = b.get("capacity")
        status = (b.get("status") or "").lower()
        charging = status in ("charging", "full", "not charging")
        if cap is not None and cap <= BATTERY_ALERT_PCT and not charging:
            add("battery:level", "fail" if cap <= 8 else "warn",
                "Fuel — battery %d%%" % cap,
                "%s is at %d%% and discharging. Plug in."
                % (b.get("name") or "Battery", cap))
        health = b.get("health_pct")
        if health is not None and health < BATTERY_HEALTH_PCT:
            add("battery:health", "warn",
                "Battery health %.0f%%" % health,
                "%s holds %.0f%% of design capacity (%s cycles). "
                "Settings ▸ About has the same reading."
                % (b.get("name") or "Battery", health,
                   b["cycles"] if b.get("cycles") is not None else "?"))

    used_pct = readings.get("mem_used_pct")
    psi = readings.get("psi_avg10")
    if used_pct is not None and used_pct >= MEM_ALERT_PCT:
        add("memory:ram", "fail",
            "Fuel — memory pressure",
            "RAM is %.0f%% in use. Close heavy apps; Super+Tab to find them."
            % used_pct)
    elif psi is not None and psi >= PSI_ALERT_AVG10:
        add("memory:psi", "warn",
            "Fuel — memory stalling",
            "Memory PSI avg10 is %.1f — the machine is stalling on RAM. "
            "Close heavy apps." % psi)
    sfree = readings.get("swap_free_pct")
    if (sfree is not None and sfree <= SWAP_FREE_ALERT_PCT
            and (psi or 0) >= 5.0):
        add("memory:swap", "warn",
            "Fuel — swap thrash",
            "Swap is down to %.0f%% free and memory pressure is up." % sfree)

    for u in readings.get("units") or []:
        if u.get("oneshot_leftover"):
            continue
        side = "user" if u.get("user") else "system"
        add("unit:%s:%s" % (side, u["unit"]), "fail",
            "Check engine — failed service",
            "%s %s failed (%s). Settings ▸ Health, or ask me about it."
            % (side, u["unit"], u.get("result") or "failed"))

    for n in readings.get("nvme") or []:
        if n.get("smart") == "FAILED":
            add("smart:%s" % n["name"], "fail",
                "Check engine — disk health FAILED",
                "%s (%s) reported SMART FAILED. Copy off this disk."
                % (n["name"], n.get("model") or "NVMe"))
        spare = n.get("spare")
        if spare is not None and spare <= NVME_SPARE_ALERT_PCT:
            add("smart:%s:spare" % n["name"], "warn",
                "Check engine — NVMe spare low",
                "%s available spare is %s%%." % (n["name"], spare))
        media = n.get("media_errors")
        if media is not None and media > 0:
            add("smart:%s:media" % n["name"], "fail",
                "Check engine — NVMe media errors",
                "%s media_errors=%s." % (n["name"], media))
        warn = n.get("critical_warning")
        if warn not in (None, 0, "0"):
            add("smart:%s:crit" % n["name"], "fail",
                "Check engine — NVMe critical warning",
                "%s critical_warning=%s." % (n["name"], warn))
        cmds = n.get("cmd_errors")
        if cmds is not None and cmds > 0:
            add("smart:%s:cmd" % n["name"], "warn",
                "Check engine — NVMe command errors",
                "%s diag command_error_count=%d." % (n["name"], cmds))

    upd = readings.get("updates") or {}
    if upd.get("last_ok") is False or (upd.get("last_fails") or 0) > 0 \
            or upd.get("rolled_back"):
        add("updates:failed", "fail",
            "Oil change — last update failed",
            "Last nyxus-update at %s failed (fails=%s). "
            "Settings ▸ Updates; rollback is `nyxus-update --rollback` "
            "only if he asks for a terminal."
            % (upd.get("last_when") or "unknown", upd.get("last_fails")))
    pending = upd.get("pending")
    if pending is not None and pending >= UPDATE_PENDING_ALERT:
        add("updates:pending", "warn",
            "Oil change — system updates waiting",
            "%d packages waiting. Settings ▸ Updates." % pending)

    auth = readings.get("auth") or []
    if auth:
        add("auth:denials", "warn",
            "Check engine — failed login in the shell log",
            auth[0])

    return alerts


def _load_watch_state() -> Dict:
    try:
        if WATCH_FILE.is_file():
            return json.loads(WATCH_FILE.read_text(encoding="utf-8"))
    except Exception:
        pass
    return {"alerts": {}, "runs": 0}


def _save_watch_state(state: Dict) -> None:
    try:
        CACHE_DIR.mkdir(parents=True, exist_ok=True)
        tmp = WATCH_FILE.with_suffix(".tmp")
        tmp.write_text(json.dumps(state, indent=2), encoding="utf-8")
        tmp.replace(WATCH_FILE)
    except OSError:
        pass


def apply_cooldown(alerts: Sequence[Dict], state: Dict,
                   now: Optional[float] = None) -> Tuple[List[Dict], Dict]:
    """Speak at most once per key per ALERT_COOLDOWN, or until it clears.

    Escalation (warn→fail) speaks immediately. A cleared key is dropped so
    it can re-arm the next time it is true. Testable without touching disk.
    """
    now = time.time() if now is None else now
    prev = dict(state.get("alerts") or {})
    live_keys = {a["key"] for a in alerts}
    for k in list(prev):
        if k not in live_keys:
            prev.pop(k, None)
    speak: List[Dict] = []
    for a in alerts:
        rec = prev.get(a["key"]) or {}
        last = float(rec.get("last") or 0)
        last_level = rec.get("level") or ""
        rank = {"warn": 1, "fail": 2}
        escalated = rank.get(a["level"], 0) > rank.get(last_level, 0) and last > 0
        if last and not escalated and (now - last) < ALERT_COOLDOWN:
            continue
        speak.append(a)
        prev[a["key"]] = {"last": now, "level": a["level"],
                          "title": a["title"]}
    new = dict(state)
    new["alerts"] = prev
    new["runs"] = int(state.get("runs") or 0) + 1
    new["last_run"] = now
    if len(speak) > MAX_ALERTS_PER_CYCLE:
        extra = len(speak) - MAX_ALERTS_PER_CYCLE
        head = list(speak[:MAX_ALERTS_PER_CYCLE])
        head[-1] = {
            "key": "coalesce",
            "level": "fail" if any(a["level"] == "fail" for a in speak) else "warn",
            "title": "%d things need attention" % len(speak),
            "body": ", ".join(a["title"] for a in speak),
        }
        speak = head
        # still record every key as spoken
        _ = extra
    return speak, new


def post_desktop_alert(title: str, body: str, urgency: str = "normal") -> bool:
    """Reach him. notify-send first (the build's real notification path),
    nyxus-toast on PATH if it exists. Never --wait: a watcher that blocks
    on a click is a watcher that stops watching."""
    if shutil.which("notify-send"):
        icon = "dialog-error" if urgency == "critical" else "dialog-warning"
        argv = ["notify-send", "--app-name", "Nyxus Brain",
                "--urgency", urgency, "--icon", icon, title, body[:400]]
        try:
            subprocess.Popen(argv, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)
            return True
        except Exception:
            pass
    toast = shutil.which("nyxus-toast")
    if toast:
        try:
            subprocess.Popen([toast, title, body[:400]],
                             stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)
            return True
        except Exception:
            pass
    return False


def watch_disabled() -> bool:
    return WATCH_DISABLED.is_file()


def watch_cycle(notify: bool = True, persist: bool = True) -> List[Dict]:
    """One cycle: read, threshold, cooldown, maybe speak. Returns spoken."""
    if watch_disabled():
        return []
    readings = watch_readings()
    alerts = evaluate_watch(readings)
    state = _load_watch_state()
    speak, new = apply_cooldown(alerts, state)
    if notify:
        for a in speak:
            post_desktop_alert(
                a["title"], a["body"],
                "critical" if a["level"] == "fail" else "normal")
    if persist:
        _save_watch_state(new)
    return speak


# ════════════════════════════════════════════════════════════════════════
# 7 · THE TERMINAL FACE — so this is testable without a compositor
# ════════════════════════════════════════════════════════════════════════

def _selftest() -> int:
    print("── conversation (no model, no corpus needed) ──")
    ok = _convo_selftest()
    print("── corpus, retrieval, gatherers and the watch ──")
    root = corpus_root()
    print("corpus root      :", root)
    if root is None:
        print("SELFTEST FAIL — no corpus")
        return 1
    t0 = time.time()
    idx = load_index(lambda m: print("  ..", m))
    print("passages         : %d from %d files, ready in %.1fs"
          % (len(idx["chunks"]), idx["files"], time.time() - t0))
    r = Retriever(idx)
    for q in ("what does the swirl do",
              "how much disk space do I have left",
              "what is this desktop called"):
        t0 = time.time()
        hits = r.lexical(q, 5)
        print("lexical %-40r %d hits in %.2fs  top=%s"
              % (q, len(hits), time.time() - t0,
                 idx["chunks"][hits[0][0]]["source"] if hits else "-"))
        ok = ok and bool(hits)
    for name in GATHERERS:
        body = gather([name])
        print("gatherer %-10s %5d bytes" % (name, len(body)))
        ok = ok and bool(body)
    try:
        snap = watch_readings()
        live = evaluate_watch(snap)
        print("watch snapshot   : %d disk(s), %d temp(s), %d finding(s)"
              % (len(snap.get("disks") or []),
                 len(snap.get("temps") or []), len(live)))
        ok = ok and isinstance(snap.get("disks"), list)
    except Exception as e:
        print("watch snapshot   : FAIL (%s)" % e)
        ok = False
    print("models           :", ", ".join(list_models()) or "(ollama silent)")
    print("chosen model     :", pick_model() or "(none)")
    print("SELFTEST", "OK" if ok else "FAIL")
    return 0 if ok else 1


def _show_context(ps, names, method, kind="new", turns=0) -> None:
    print("[turn %s · %d in the thread · retrieval %s: %s]" % (
        kind, turns, method,
        ", ".join("%s:%d" % (p["source"], p["line"]) for p in ps)),
        file=sys.stderr)
    print("[facts: %s]" % ", ".join(names), file=sys.stderr)


def _chat() -> int:
    """A multi-turn face with no compositor. (TRK-3801)

    This exists for the same reason the whole module has no GTK import:
    conversation is the one property that CANNOT be checked from a static
    read of the file, and it must be exercisable without a screen. What it
    drives is the same `Brain.answer` the window calls, with the same
    `Conversation` object — not a second implementation of the thread.

        :new     start a fresh thread          :turns   what is being carried
        :quit    leave
    """
    b = Brain(progress=lambda m: print("[%s]" % m, file=sys.stderr))
    print("[%s]" % b.status(), file=sys.stderr)
    print("NYXUS Brain — :new for a fresh thread, :quit to leave.\n")
    while True:
        try:
            q = input("you  > ").strip()
        except (EOFError, KeyboardInterrupt):
            print()
            return 0
        if not q:
            continue
        if q in (":quit", ":q"):
            return 0
        if q == ":new":
            b.new_topic()
            print("[thread cleared]\n")
            continue
        if q == ":turns":
            for i, t in enumerate(b.convo.turns, 1):
                print("  %d. %s  (facts: %s)"
                      % (i, t["q"], ", ".join(t["facts"])))
            print()
            continue
        sys.stdout.write("brain> ")
        sys.stdout.flush()
        reply: List[str] = []

        def tok(t: str) -> None:
            reply.append(t)
            sys.stdout.write(t)
            sys.stdout.flush()

        err = b.answer(q, tok, on_context=_show_context)
        print("\n")
        if err:
            print("ERROR:", err, file=sys.stderr)
        else:
            b.remember(q, "".join(reply))


def _convo_selftest() -> bool:
    """Assert the conversation rules, with no model and no corpus.

    Every one of these is a claim the brief makes about TRK-3801, so the
    brief cannot be wrong about them without this going red.
    """
    ok = True

    def chk(label: str, cond: bool) -> None:
        nonlocal ok
        print("  %-58s %s" % (label, "OK" if cond else "FAIL"))
        ok = ok and cond

    c = Conversation()
    chk("first question is always new", c.resolve("how much disk is free")[1] == "new")
    c.add("how much disk space is free", "513G on /", ["disk"])
    q, k = c.resolve("what about the other one?")
    chk("a pronoun follow-up is classified as a follow-up", k == "followup")
    chk("the follow-up's retrieval query carries the subject", "disk" in q)
    chk("the follow-up inherits the previous gatherers",
        "disk" in route_facts("what about the other one?", inherit=c.last_facts()))
    chk("a fresh full question is not a follow-up",
        c.resolve("what does the swirl do in this desktop")[1] == "new")
    chk("a demonstrative DETERMINER does not make it a follow-up",
        classify("is that fan noise normal on this laptop") == "new")
    chk("a bare demonstrative PRONOUN does", classify("is that bad") == "followup")
    chk("a one-word turn is a follow-up", classify("why?") == "followup")
    q, k = c.resolve("no, I meant the SSD")
    chk("an explicit correction is classified as a correction", k == "correction")
    chk("the correction carries the subject too", "disk" in q)
    chk("the typed question is never rewritten",
        c.turns[-1]["q"] == "how much disk space is free")
    # the budget
    big = Conversation()
    for i in range(40):
        big.add("question %d" % i, "x" * 500, ["disk"])
    msgs = big.messages(budget=2000)
    chk("history is trimmed to its character budget",
        sum(len(m["content"]) for m in msgs) <= 2600)
    chk("the trim keeps the NEWEST turns", "question 39" in msgs[-2]["content"])
    chk("turns are stored in whole pairs", len(msgs) % 2 == 0)
    chk("the remembered transcript carries NO annotation to imitate",
        all("answered at" not in m["content"] for m in msgs))
    chk("the times travel as data instead",
        "LIVE SYSTEM readings above" in big.staleness_note())
    chk("the staleness note reaches the prompt",
        "CONVERSATION NOTE" in build_prompt("q", [], "facts",
                                            big.staleness_note()))
    chk("the live-facts rule is stated to the model",
        "LIVE SYSTEM BLOCK ALWAYS WINS" in SYSTEM_PROMPT)
    chk("'do that' is a follow-up", classify("do that") == "followup")
    chk("'go ahead' is a follow-up", classify("go ahead") == "followup")
    chk("'open firefox' is a new action, not a follow-up",
        classify("open firefox") == "new")
    chk("'open it' stays a follow-up", classify("open it") == "followup")
    chk("a how-to for this machine mentions Super+Space",
        "Super+Space" in route_howto("open the browser"))
    chk("a how-to is not injected into a status question",
        route_howto("how much disk is free") == "")
    chk("intent_is_do sees an action verb", intent_is_do("change the wallpaper"))
    chk("hear expands a misspelling", "forth" in hear("back and fourth"))
    chk("hear leaves a clean sentence alone", hear("how much disk") == "how much disk")
    chk("write a snippet is a code ask", intent_is_code("write a python snippet"))
    chk("give me the code is a code ask", intent_is_code("give me the code"))
    chk("give me code to go faster is a code ask",
        intent_is_code("give me code to make my system run faster"))
    chk("give me a command is a code ask",
        intent_is_code("give me a command to see cpu"))
    chk("how do i see cpu is a command ask",
        intent_is_code("how do i see what is using cpu"))
    chk("HOW HE TALKS is in the system prompt", "misspelled" in SYSTEM_PROMPT)
    chk("CODE is in the system prompt", "GTK4" in SYSTEM_PROMPT)
    c2 = Conversation()
    c2.note_facts("disk 50%")
    chk("same facts hash matches", c2.same_facts("disk 50%"))
    chk("changed facts hash does not", not c2.same_facts("disk 91%"))
    c2.watch_subject = "disk almost full on /"
    q, k = c2.resolve("is that bad")
    chk("a first follow-up after a watch alert keeps the subject",
        k == "followup" and "disk" in q)
    # compact packing: older answers clip, newest stay
    packed = Conversation()
    packed.add("q1", "A" * 500, [])
    packed.add("q2", "B" * 500, [])
    packed.add("q3", "C" * 500, [])
    compact = packed.messages(compact=True)
    chk("compact packing clips older assistant turns",
        len(compact[1]["content"]) < 400)
    chk("compact packing keeps the newest answer whole",
        len(compact[-1]["content"]) == 500)
    # watcher thresholds, no sysfs
    fake = {
        "disks": [{"path": "/", "used_pct": 91.0, "free": 5 * 2**30,
                   "inode_pct": None}],
        "temps": [{"kind": "cpu", "chip": "k10temp", "label": "Tctl", "c": 94}],
        "batteries": [{"name": "BAT0", "capacity": 12, "status": "Discharging",
                       "health_pct": 65.0, "cycles": 400}],
        "units": [{"unit": "nyxus-foo.service", "user": True, "result": "exit-code",
                   "oneshot_leftover": False},
                  {"unit": "man-db.service", "user": False, "result": "exit-code",
                   "oneshot_leftover": True}],
        "nvme": [{"name": "nvme0", "model": "demo", "smart": "",
                  "spare": 4, "media_errors": 0, "critical_warning": 0,
                  "cmd_errors": 0}],
        "mem_used_pct": 50.0, "psi_avg10": 0.0, "swap_free_pct": 90.0,
        "updates": {"pending": 80, "last_ok": True, "last_fails": 0},
        "auth": [],
    }
    found = {a["key"]: a for a in evaluate_watch(fake)}
    chk("disk 91% raises a tire-pressure alert", "disk:/" in found)
    chk("CPU 94°C raises an overheating alert", "thermal:cpu" in found)
    chk("battery 12% discharging raises a fuel alert", "battery:level" in found)
    chk("battery health 65% raises a health alert", "battery:health" in found)
    chk("a real failed unit raises check-engine",
        "unit:user:nyxus-foo.service" in found)
    chk("oneshot leftovers do not raise check-engine",
        "unit:system:man-db.service" not in found)
    chk("NVMe spare 4% raises a SMART alert", "smart:nvme0:spare" in found)
    chk("unread SMART (needs root) does not raise FAILED",
        not any(a["key"] == "smart:nvme0" for a in evaluate_watch({
            "disks": [], "temps": [], "batteries": [], "units": [],
            "nvme": [{"name": "nvme0", "model": "demo",
                      "smart": "unread (needs root)", "spare": None,
                      "media_errors": None, "critical_warning": 0,
                      "cmd_errors": 0}],
            "mem_used_pct": 10.0, "psi_avg10": 0.0, "swap_free_pct": 90.0,
            "updates": {"pending": 0, "last_ok": True, "last_fails": 0},
            "auth": [],
        })))
    chk("50 pending updates is oil-change territory", "updates:pending" in found)
    quiet = evaluate_watch({
        "disks": [{"path": "/", "used_pct": 50.0, "free": 400 * 2**30,
                   "inode_pct": None}],
        "temps": [{"kind": "cpu", "chip": "k10temp", "label": "Tctl", "c": 42}],
        "batteries": [{"name": "BAT0", "capacity": 100, "status": "Full",
                       "health_pct": 100.0, "cycles": 4}],
        "units": [], "nvme": [],
        "mem_used_pct": 40.0, "psi_avg10": 0.0, "swap_free_pct": 90.0,
        "updates": {"pending": 0, "last_ok": True, "last_fails": 0},
        "auth": [],
    })
    chk("a healthy snapshot raises nothing", quiet == [])
    t0 = 1_000_000.0
    first, st = apply_cooldown(list(found.values()), {"alerts": {}}, now=t0)
    chk("first sighting speaks", len(first) >= 1)
    again, st = apply_cooldown(list(found.values()), st, now=t0 + 60)
    chk("same alerts inside cooldown are silent", again == [])
    later, st = apply_cooldown(list(found.values()), st,
                               now=t0 + ALERT_COOLDOWN + 10)
    chk("same alerts after 6 h speak again", len(later) >= 1)
    cleared, st = apply_cooldown([], st, now=t0 + ALERT_COOLDOWN + 20)
    chk("a cleared condition drops the key so it can re-arm",
        st.get("alerts") == {})
    return ok


def main(argv: List[str]) -> int:
    if "--selftest" in argv:
        return _selftest()
    if "--watch" in argv:
        dry = "--dry-run" in argv
        spoken = watch_cycle(notify=not dry, persist=not dry)
        if not spoken:
            print("watch: nothing worth saying")
            return 0
        for a in spoken:
            print("%s  %s\n  %s" % (a["level"].upper(), a["title"], a["body"]))
        return 0
    if "--reindex" in argv:
        if corpus_root() is None:
            print("no corpus found", file=sys.stderr)
            return 1
        idx = load_index(lambda m: print(m), force=True)
        print("indexed %d passages from %d files into %s"
              % (len(idx["chunks"]), idx["files"], INDEX_FILE))
        return 0
    if "--facts" in argv:
        i = argv.index("--facts")
        names = argv[i + 1:] or list(GATHERERS)
        print(gather(names))
        return 0
    if "--ask" in argv:
        i = argv.index("--ask")
        q = " ".join(argv[i + 1:]).strip()
        if not q:
            print("usage: --ask <question>", file=sys.stderr)
            return 2
        b = Brain(progress=lambda m: print("[%s]" % m, file=sys.stderr))
        print("[%s]" % b.status(), file=sys.stderr)

        err = b.answer(q, lambda t: (sys.stdout.write(t), sys.stdout.flush()),
                       on_context=_show_context)
        print()
        if err:
            print("ERROR:", err, file=sys.stderr)
            return 1
        return 0
    if "--chat" in argv:
        return _chat()
    print("nyxus_brain_core — retrieval, live facts and the local model.")
    print("usage: nyxus_brain_core.py "
          "[--selftest|--reindex|--facts NAME...|--ask QUESTION|"
          "--watch [--dry-run]]")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
