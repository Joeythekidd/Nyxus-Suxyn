#!/usr/bin/env python3
# ============================================
# NYXUS SUXYN — doctor, drift half
# Copyright (c) 2026 Joseph A. Sierengowski
# Released under the MIT licence (see LICENSE)
# NYX-J5W-2026-SIERENGOWSKI-LOCKED
# ============================================
"""nyxus_doctor_drift.py — where the RUNNING system differs from what the build ships.

    nyxus-doctor --drift            every divergence check, read-only
    nyxus-doctor --drift --all      also print the rows that are only counted
    nyxus-doctor --drift --json     machine-readable (Settings > System > Health)
    nyxus-doctor --drift --fix      apply the provably-safe subset, after asking
    nyxus-doctor --drift --home DIR check another account's HOME against /etc/skel

WHY THIS EXISTS
---------------
`nyxus-doctor` (TRK-1231) answers "is the desktop working NOW". It cannot
answer "is this machine the machine we ship", and in one session on
2026-08-30 that gap cost five separate wild-goose chases:

  1. Chromium was unreadably transparent. The live ~/.config/hypr/hyprland.conf
     still carried `windowrule = opacity 0.92 0.82` for browsers; the shipped
     copy had pinned them to 1.0 and added Firefox/Thunderbird long before.
  2. Chromium was unthemed. /etc/chromium/policies/managed/nyxus-theme.json
     ships; the file was simply not on the machine.
  3. nyxus-record did nothing: it wraps wf-recorder, which is in
     packages.x86_64 and was not installed.
  4. nyxus-banner had a second committed copy that never got the fix, so the
     change half-shipped.
  5. The running shell was an hour behind shell/ and nothing said so.

Every one was invisible until something broke, and every one sent somebody
hunting a defect that did not exist. This half of the doctor makes the
divergence itself the finding.

DERIVED, NEVER TRANSCRIBED
--------------------------
There is no list of files or packages in this file. There cannot be — a list
somebody has to remember to update is the same failure one level up.

  * the package manifest IS iso-builder/nyx-profile/packages.x86_64, read;
  * what ships where, and which source wins, comes from
    scripts/ship-manifest.py --json, which symbolically executes build-iso.sh
    (~2s). It already knows about the /usr/local/bin restore loop and the
    bake-time heredocs, so this file does not re-derive any of that;
  * the twin set is that same manifest's `drift` blocks, filtered by the two
    exemptions audit.sh gate 18 applies. Gate 18 owns the BASELINE (which
    disagreements are known and accepted); this reports what is true today.

NO FALSE ALARMS — HOW DRIFT IS CLASSIFIED
-----------------------------------------
A doctor that cries wolf gets ignored, and then it is worse than nothing. The
hard part is not finding differences; it is telling "the shipped default moved
and yours is the old one" apart from "you changed this on purpose". Guessing
is not allowed, so this asks git instead:

  for a file that differs, take every line that is in YOUR copy and not in the
  shipped one, and ask whether that exact line ever existed in a committed
  revision of the winning source.

    it did      -> you are running an OLD SHIPPED DEFAULT. Loud, and fixable.
    it did not  -> nobody ever shipped that line, so you wrote it. Quiet.
    both        -> MIXED: an old default plus your own edits. Loud, never
                   auto-fixed, because a merge is a judgement call.
    none at all -> your copy has nothing extra, the ship added settings you do
                   not have. That is BEHIND, and it is provable, so it is loud.

Comment-only and whitespace-only differences are not settings and are not
reported. Without git (a booted ISO, no repo) the question cannot be asked, so
those rows say UNKNOWN rather than pretending.

A missing shipped file is only reported when its PARENT DIRECTORY exists on
this machine. That distinction is the whole difference between signal and
noise: /etc/chromium/policies/managed/ exists and is empty, which means
Chromium is installed and its policy is not — a real defect. /etc/calamares/
does not exist at all, which just means this machine is not a live ISO, and
printing its thirty files would bury the one row that matters. Whole absent
trees are counted and named once, never enumerated by default.

WHAT IT DOES NOT CLAIM
----------------------
  * It does not compare a package's VERSION, only its presence. Version skew
    against the ISO is normal on a rolling system and is already the doctor's
    `pacman` / `updates-age` rows.
  * It cannot see drift in files the image does not ship. If a thing is not in
    the manifest, this is silent about it, by construction.
  * `--fix` never touches a file it cannot prove you did not edit, and never
    runs anything as root. Root fixes are PRINTED for you to run.
"""
from __future__ import annotations

import argparse
import difflib
import io
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

sys.dont_write_bytecode = True

# The HOME whose files are compared against /etc/skel. Normally yours; --home
# points it elsewhere, which is what an administrator checking another account
# needs, and what an agent running inside a caged HOME needs in this tree.
HOME = Path(os.environ.get("HOME") or Path.home())

GREEN, YELLOW, RED, BOLD, DIM, RESET = ("\033[1;32m", "\033[1;33m", "\033[1;31m",
                                        "\033[1m", "\033[2m", "\033[0m")

# Findings, in the shape nyxus_doctor.py already renders and serialises.
results: list[dict] = []
# Everything --fix could act on, built while the checks run. Nothing here is
# applied unless --fix is given AND the operator says yes.
fixplan: list[dict] = []


def add(level: str, name: str, detail: str = "", fix: str = "",
        if_ignored: str = "", extra: list[str] | None = None) -> None:
    results.append({"level": level, "name": name, "detail": detail, "fix": fix,
                    "if_ignored": if_ignored, "extra": extra or []})


# ── locating the ground truth ───────────────────────────────────────────
def find_repo() -> Path | None:
    """The build tree, or None on a machine that does not carry one.

    A booted ISO has no repo and must still get a report, so every caller of
    this treats None as "skip, and say which checks were skipped" — never as
    an error.
    """
    env = os.environ.get("NYXUS_REPO")
    cands: list[Path] = [Path(env)] if env else []
    here = Path(os.path.realpath(__file__)).resolve()
    cands += list(here.parents)
    cands += [HOME / "Nyxus-Suxyn"]
    for c in cands:
        try:
            if (c / "iso-builder" / "build-iso.sh").is_file() and (c / ".git").exists():
                return c
        except OSError:
            continue
    return None


def sh(cmd, timeout=120, cwd=None):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, cwd=cwd)
        return r.returncode, r.stdout or "", r.stderr or ""
    except FileNotFoundError:
        return 127, "", f"{cmd[0]}: not found"
    except subprocess.TimeoutExpired:
        return 124, "", f"{cmd[0]}: timed out"


def load_manifest(repo: Path | None) -> tuple[dict | None, str]:
    """scripts/ship-manifest.py --json, or (None, why-not)."""
    if repo is None:
        return None, "no build tree on this machine"
    sm = repo / "scripts" / "ship-manifest.py"
    if not sm.is_file():
        return None, f"{sm} is missing"
    rc, out, err = sh([sys.executable, str(sm), "--json"], timeout=600, cwd=str(repo))
    if rc != 0:
        tail = (err.strip().splitlines() or [""])[-1]
        return None, f"ship-manifest.py exited {rc}: {tail[:160]}"
    try:
        return json.loads(out), ""
    except ValueError as exc:
        return None, f"ship-manifest.py --json did not parse ({exc})"


# ── 1. packages ─────────────────────────────────────────────────────────
def packages_manifest(repo: Path | None) -> tuple[Path | None, str]:
    """The package list, from the repo or from the copy the image installs.

    /usr/share/nyxus/packages.x86_64 exists so this check survives on a
    machine with no build tree — an installed system or a booted ISO. It is
    the same file; build-iso.sh installs it.
    """
    if repo is not None:
        p = repo / "iso-builder" / "nyx-profile" / "packages.x86_64"
        if p.is_file():
            return p, str(p)
    p = Path("/usr/share/nyxus/packages.x86_64")
    if p.is_file():
        return p, str(p)
    return None, ""


def check_packages(repo: Path | None) -> None:
    man, where = packages_manifest(repo)
    if man is None:
        add("skip", "packages",
            "no packages.x86_64 — neither a build tree nor /usr/share/nyxus/packages.x86_64",
            fix="run this from the build tree, or reinstall the image's /usr/share/nyxus")
        return
    if not shutil.which("pacman"):
        add("skip", "packages", "pacman is not on PATH; cannot ask what is installed")
        return

    # Sections come from the manifest's own headers. Grouping matters because
    # some sections are hardware-conditional (three GPU vendors, all shipped)
    # or live-ISO-only (the installer), and the owner needs to see WHICH block
    # is short before deciding whether he cares. Deciding that here, with a
    # built-in list of exceptions, is exactly the thing that rots.
    section = "(unsectioned)"
    order: list[str] = []
    of: dict[str, str] = {}
    total = 0
    for raw in man.read_text(errors="replace").splitlines():
        line = raw.strip()
        if line.startswith("#"):
            m = re.match(r"^#\s*[-─—]{2,}\s*(.*?)\s*[-─—]*\s*$", line)
            if m and m.group(1):
                section = m.group(1)
            continue
        if not line:
            continue
        total += 1
        if line not in of:
            of[line] = section
            order.append(line)

    # `pacman -T` and not `pacman -Q`: -T resolves provides and virtual
    # packages, so a name satisfied by a different provider is NOT reported.
    # -Q would have called every such package missing. This check exists to be
    # believed, so it uses the query that is right rather than the one that is
    # obvious.
    rc, out, err = sh(["pacman", "-T"] + order, timeout=180)
    # 0 = everything satisfied, 127 = "some targets are unsatisfied", which is
    # the ANSWER here and not a failure. Treating a non-zero exit as an error
    # made this row read `pacman -T failed (127)` on a machine that was missing
    # 136 packages — the one case the check exists for.
    if rc not in (0, 127):
        add("skip", "packages", f"pacman -T failed ({rc}): {(err.strip() or out.strip())[:120]}")
        return
    missing = [p for p in out.split() if p]
    if not missing:
        add("ok", "packages", f"all {total} packages in {where} are installed")
        return

    bysec: dict[str, list[str]] = {}
    for p in missing:
        bysec.setdefault(of.get(p, "(unsectioned)"), []).append(p)
    lines = [f"{len(v):>4} missing  ·  {k}   ({' '.join(v)})"
             for k, v in sorted(bysec.items(), key=lambda kv: -len(kv[1]))]
    add("warn", "packages",
        f"{len(missing)} of {total} shipped packages are not installed, across "
        f"{len(bysec)} section(s) of {where}",
        fix="sudo pacman -S --needed " + " ".join(missing),
        if_ignored="a feature that depends on one of these fails at the moment you "
                   "reach for it, and looks like a bug in the feature",
        extra=lines)
    # Root, so it is printed and never run — same rule as the fix line above.
    # It lives in the plan so --fix has something honest to say about packages
    # instead of silently having no opinion.
    fixplan.append({"kind": "root-command",
                    "why": f"{len(missing)} shipped packages missing",
                    "cmd": "sudo pacman -S --needed " + " ".join(missing)})


# ── 2/3. config drift and missing installs ──────────────────────────────
_COMMENT = re.compile(r"^\s*(#|//|;|/\*|\*/|\*\s)")


def settings_lines(text: str) -> list[str]:
    """Lines that could BE a setting: no blanks, no comments.

    A file whose only difference is a comment or a blank line has no drift a
    reader can act on, and reporting it is how a doctor teaches people to
    ignore it.
    """
    out = []
    for ln in text.splitlines():
        if not ln.strip() or _COMMENT.match(ln):
            continue
        out.append(ln.rstrip())
    return out


def is_text(b: bytes) -> bool:
    if b"\0" in b[:8192]:
        return False
    try:
        b.decode("utf-8")
        return True
    except UnicodeDecodeError:
        return False


_HIST_CACHE: dict[str, list[tuple[str, bytes]] | None] = {}
HIST_MAX_REVS = 400


def history_blobs(repo: Path, relsrc: str) -> list[tuple[str, bytes]] | None:
    """Every committed version of this source file, newest first, or None.

    ONE `git cat-file --batch` for the whole history of a file, not one
    `git show` per revision. The obvious loop took 120s+ on this tree because
    the drifting set is dozens of files with dozens of revisions each, and a
    doctor nobody waits for is a doctor nobody runs.
    """
    if relsrc in _HIST_CACHE:
        return _HIST_CACHE[relsrc]
    rc, out, _ = sh(["git", "-C", str(repo), "rev-list", f"-{HIST_MAX_REVS}",
                     "HEAD", "--", relsrc], timeout=120)
    if rc != 0:
        _HIST_CACHE[relsrc] = None
        return None
    revs = out.split()
    if not revs:
        _HIST_CACHE[relsrc] = []
        return []
    spec = "".join(f"{r}:{relsrc}\n" for r in revs).encode()
    try:
        p = subprocess.run(["git", "-C", str(repo), "cat-file", "--batch"],
                           input=spec, capture_output=True, timeout=300)
    except (subprocess.TimeoutExpired, OSError):
        _HIST_CACHE[relsrc] = None
        return None
    if p.returncode != 0:
        _HIST_CACHE[relsrc] = None
        return None
    # `<sha> <type> <size>\n<size bytes>\n`, or `<spec> missing\n` for a
    # revision in which the path did not exist. Sizes are authoritative, so
    # the content is never re-scanned for a delimiter that could be inside it.
    buf, pos, i, blobs = p.stdout, 0, 0, []
    while pos < len(buf) and i < len(revs):
        nl = buf.find(b"\n", pos)
        if nl < 0:
            break
        header = buf[pos:nl].decode(errors="replace").split()
        pos = nl + 1
        if len(header) >= 2 and header[-1] == "missing":
            i += 1
            continue
        if len(header) != 3:
            break
        size = int(header[2])
        blobs.append((revs[i], buf[pos:pos + size]))
        pos += size + 1
        i += 1
    _HIST_CACHE[relsrc] = blobs
    return blobs


def history_lines(repo: Path, relsrc: str) -> set[str] | None:
    """Every settings line this source file has ever carried.

    This is the whole discriminator. If a line in the live file was ever a
    line in a committed revision of the file that ships, then the shipped
    default moved and the live copy is simply old. If it never was, the live
    copy is the operator's own writing and is none of our business.
    """
    blobs = history_blobs(repo, relsrc)
    if blobs is None:
        return None
    seen: set[str] = set()
    for _rev, b in blobs:
        if not is_text(b):
            continue
        for ln in b.decode("utf-8", "replace").splitlines():
            if ln.strip() and not _COMMENT.match(ln):
                seen.add(ln.rstrip())
    return seen


def whole_file_ever_shipped(repo: Path, relsrc: str, live: bytes) -> str | None:
    """The revision whose content is EXACTLY this live file, if there is one.

    Per-line history is enough to REPORT ("this line is an old default"). It
    is not enough to overwrite somebody's file, because a file can hold an old
    default and a hand edit at once. --fix uses this stricter test: the live
    copy must be, byte for byte, a version this build once shipped. Then
    replacing it provably destroys nothing.
    """
    for rev, b in history_blobs(repo, relsrc) or []:
        if b == live:
            return rev
    return None


# Pairing is quadratic in the number of differing lines, and a file with five
# hundred of them cost minutes here before this cap existed. But the cap has to
# be generous: a flat 40-a-side cut the browser-opacity line — the one that
# started all of this — out of hyprland.conf's report entirely, because it was
# the 50th stale line in the file. So the budget is on the WORK, not on either
# list, and only shrinks the lists when the product would actually be slow.
MAX_PAIR_WORK = 60_000


def _pair_budget(mine: list[str], theirs: list[str]) -> tuple[list[str], list[str]]:
    if len(mine) * len(theirs) <= MAX_PAIR_WORK or not mine or not theirs:
        return mine, theirs
    scale = (MAX_PAIR_WORK / (len(mine) * len(theirs))) ** 0.5
    return mine[:max(1, int(len(mine) * scale))], theirs[:max(1, int(len(theirs) * scale))]


def pair_up(mine: list[str], theirs: list[str]) -> list[tuple[str, str]]:
    """Match each of my lines to the shipped line it most resembles, best first.

    "the files differ" is not a report. This is what turns a diff into
    `shipped: opacity 1.0 1.0 …` / `yours: opacity 0.92 0.82 …`, which is the
    differing SETTING and not merely the differing file.

    ORDER IS THE WHOLE VALUE. Only the first few pairs are ever printed, and
    the first version of this printed them in file order: the browser-opacity
    line that started all of this came out 53rd, under six unrelated
    `exec-once` lines the aligner had guessed at. A pair where both halves are
    clearly the SAME setting with a different value is the one a reader can
    act on, so pairs sort by how confident the match is and the unmatched
    leftovers go last.
    """
    mine, theirs = _pair_budget(mine, theirs)
    scored: list[tuple[float, str, str]] = []
    pool = list(theirs)
    for m in mine:
        best, ratio = None, 0.0
        for t in pool:
            r = difflib.SequenceMatcher(None, m, t).ratio()
            if r > ratio:
                best, ratio = t, r
        if best is not None and ratio >= 0.5:
            pool.remove(best)
            scored.append((ratio, best, m))
        else:
            scored.append((-1.0, "(not in the shipped file)", m))
    for t in pool:
        scored.append((-2.0, t, "(you do not have this line)"))
    scored.sort(key=lambda x: -x[0])
    return [(s, y) for _r, s, y in scored]


def classify(repo: Path | None, relsrc: str, ship: bytes, live: bytes) -> dict:
    if not (is_text(ship) and is_text(live)):
        return {"verdict": "binary", "pairs": [], "n": 1}
    s = settings_lines(ship.decode("utf-8", "replace"))
    l = settings_lines(live.decode("utf-8", "replace"))
    # A settings file is not fifty thousand lines long. Something that big is
    # generated data, and diffing it line by line buys a reader nothing while
    # costing minutes. Say so rather than hanging.
    if max(len(s), len(l)) > 20000:
        return {"verdict": "toolarge", "pairs": [], "n": abs(len(s) - len(l))}
    sm = difflib.SequenceMatcher(None, s, l, autojunk=False)
    ship_only: list[str] = []
    live_only: list[str] = []
    for tag, i1, i2, j1, j2 in sm.get_opcodes():
        if tag in ("replace", "delete"):
            ship_only += s[i1:i2]
        if tag in ("replace", "insert"):
            live_only += l[j1:j2]
    # Structural scraps — `}`, `]`, `)`, a lone `fi` — are not settings, and
    # they poison the history test: a bare `}` has appeared in every revision
    # of every braced file ever committed, so any block containing one would
    # be called an old shipped default on that evidence alone. They stay in
    # the diff (dropping them would splice unrelated blocks together) and out
    # of the verdict.
    ship_only = [x for x in ship_only if len(x.strip()) >= 4]
    live_only = [x for x in live_only if len(x.strip()) >= 4]
    if not ship_only and not live_only:
        return {"verdict": "cosmetic", "pairs": [], "n": 0}
    hist = history_lines(repo, relsrc) if repo is not None else None
    if hist is None:
        return {"verdict": "unknown", "pairs": pair_up(live_only, ship_only),
                "n": len(ship_only) + len(live_only)}
    stale = [x for x in live_only if x in hist]
    local = [x for x in live_only if x not in hist]
    if not live_only:
        verdict = "behind"          # the ship grew settings this copy lacks
    elif stale and not local:
        verdict = "stale"
    elif local and not stale:
        verdict = "local"
    else:
        verdict = "mixed"
    # In a MIXED file only the STALE lines are ours to talk about. The local
    # ones are the operator's own writing; pairing them up would fill the
    # printed rows with lines that are not a finding and push the ones that
    # are off the bottom.
    mine = stale if verdict == "mixed" else live_only
    return {"verdict": verdict, "pairs": pair_up(mine, ship_only),
            "n": len(ship_only) + len(live_only),
            "stale": len(stale), "local": len(local)}


# ── SCOPE, and why it is not "everything" ───────────────────────────────
# The image writes /etc/nyxus-build at bake time. Its presence is the one
# honest way to ask "did a NYXUS image put this filesystem here".
#
#   present  — the image owns the whole tree, so compare the whole tree.
#   absent   — the machine was assembled by hand (the owner's dev box is one:
#              he runs the scripts straight out of the repo via PATH and never
#              installed them). Then /usr, /opt, /var and /root were never the
#              image's to write, and reporting them is not a finding, it is
#              573 rows of noise on this very machine. They are counted and
#              named once, and --all still prints them.
#
# /etc and the HOME-vs-skel pair are compared EITHER WAY: configuration and
# policy are the image's business on any machine calling itself NYXUS, and a
# HOME diverges from its skel no matter how the machine was built. That is
# what keeps the missing Chromium policy visible on a box the ISO never
# touched — which is exactly where it was found.
IMAGE_STAMP = Path("/etc/nyxus-build")


def check_config(repo: Path | None, man: dict | None, why: str, show_all: bool) -> None:
    if man is None:
        add("skip", "config-drift", f"skipped — {why}",
            fix="run from the build tree, or "
                "NYXUS_REPO=/path/to/Nyxus-Suxyn nyxus-doctor --drift")
        add("skip", "missing-installs", f"skipped — {why}")
        return
    assert repo is not None

    rows: dict[str, list[str]] = {"stale": [], "behind": [], "mixed": [], "local": [],
                                  "cosmetic": [], "binary": [], "unknown": [], "toolarge": []}
    missing: list[str] = []
    absent_trees: dict[str, int] = {}
    payload: list[str] = []
    compared = 0
    image_installed = IMAGE_STAMP.exists()

    for e in man.get("entries") or []:
        if e.get("kind") != "file":
            continue
        dest = e.get("dest") or ""
        src = ((e.get("wins") or {}).get("source")) or ""
        if not src or src.startswith("GENERATED") or src.startswith("symlink"):
            continue                       # written at bake time; nothing to compare
        sp = repo / src
        if not sp.is_file():
            continue
        # /etc/skel is the seed for a HOME, so its live counterpart is the
        # operator's HOME, not /etc/skel. On a machine whose user predates a
        # skel change, THAT is where the drift lives — case 1 of the five.
        if dest.startswith("/etc/skel/"):
            live = HOME / dest[len("/etc/skel/"):]
            klass = "home"
        else:
            live = Path(dest)
            klass = "system"
            if not image_installed and not dest.startswith("/etc/"):
                payload.append(f"{live}   <- {src}")
                continue

        if not live.exists():
            # Report a missing file only where its neighbours are present. An
            # empty-but-present directory means the subsystem IS installed and
            # our file is not: a defect. A directory that does not exist at all
            # means the subsystem is not on this machine, which is not drift
            # and must not be printed thirty times.
            if live.parent.is_dir():
                missing.append(f"{live}   <- {src}")
            else:
                anc = live.parent
                while anc != anc.parent and not anc.parent.is_dir():
                    anc = anc.parent
                absent_trees[str(anc)] = absent_trees.get(str(anc), 0) + 1
            continue
        try:
            lb = live.read_bytes()
        except OSError as exc:
            rows["unknown"].append(f"{live}   ({exc.__class__.__name__}: unreadable)")
            continue
        sb = sp.read_bytes()
        compared += 1
        if sb == lb:
            continue
        c = classify(repo, src, sb, lb)
        v = c["verdict"]
        head = f"{live}   <- {src}"
        if v in ("stale", "behind", "mixed"):
            head += (f"   [{c.get('stale', 0)} old-default line(s), "
                     f"{c.get('local', 0)} of your own]")
        if v in ("stale", "behind", "mixed", "unknown"):
            body = [head]
            # Six pairs, best match first. A file can legitimately hold seventy
            # drifted settings, and printing them all turns the report into the
            # diff it exists to replace — so the tail is a command, not a wall.
            for shipped, yours in c["pairs"][:6]:
                body.append(f"        shipped: {shipped[:150]}")
                body.append(f"        yours  : {yours[:150]}")
            if len(c["pairs"]) > 6:
                body.append(f"        … {len(c['pairs']) - 6} more: "
                            f"diff -u {sp} {live}")
            rows[v].append("\n".join(body))
        else:
            rows[v].append(head)

        if v in ("stale", "behind") and klass == "home":
            rev = whole_file_ever_shipped(repo, src, lb) if v == "stale" else None
            if rev or v == "behind":
                fixplan.append({
                    "kind": "home-file", "dest": str(live), "src": str(sp),
                    "why": ("your copy is exactly revision " + rev[:8] + ", a version this "
                            "build once shipped — nothing of yours is in it") if rev else
                           "the shipped file grew settings your copy does not have"})

    for v in ("stale", "behind", "mixed"):
        if rows[v]:
            what = {
                "stale": "your copy is an OLD SHIPPED DEFAULT — every differing line was "
                         "shipped at some point, none of it is yours",
                "behind": "the shipped file GREW settings your copy does not have",
                "mixed": "an old shipped default AND your own edits in one file — never "
                         "auto-merged, this one is a judgement call",
            }[v]
            add("warn", f"drift-{v}", f"{len(rows[v])} file(s): {what}",
                fix=("nyxus-doctor --drift --fix   (prints its plan and asks first)"
                     if v != "mixed" else
                     "diff the pairs above and decide; --fix will not touch a MIXED file"),
                if_ignored="the machine keeps behaving like the build it was, not the build "
                           "it is, and the next bug hunt is for a defect nobody has",
                extra=rows[v])
    if rows["unknown"]:
        add("info", "drift-unknown",
            f"{len(rows['unknown'])} file(s) differ and git could not say whose change it was",
            extra=rows["unknown"] if show_all else rows["unknown"][:5])
    quiet = len(rows["local"]) + len(rows["cosmetic"]) + len(rows["binary"]) + len(rows["toolarge"])
    if quiet:
        add("ok", "drift-yours",
            f"{len(rows['local'])} file(s) differ only in lines nobody ever shipped (yours, "
            f"left alone), {len(rows['cosmetic'])} in comments/whitespace only, "
            f"{len(rows['binary'])} binary, {len(rows['toolarge'])} too large to diff usefully",
            extra=(rows["local"] + rows["cosmetic"] + rows["binary"] + rows["toolarge"])
                  if show_all else [])
    if not any(rows[v] for v in ("stale", "behind", "mixed")):
        add("ok", "config-drift",
            f"{compared} shipped file(s) compared; none is an old default")

    if missing:
        add("warn", "missing-installs",
            f"{len(missing)} file(s) the image installs are absent here, in directories that "
            f"DO exist — the feature is installed and its file is not",
            fix="nyxus-doctor --drift --fix prints the exact command for each; the /etc "
                "ones need root and are never run for you",
            if_ignored="the feature silently does nothing, and looks broken rather than absent",
            extra=missing)
        for m in missing:
            dst, rel = m.split("   <- ")
            if dst.startswith(str(HOME) + os.sep):
                fixplan.append({"kind": "home-file", "dest": dst, "src": str(repo / rel),
                                "why": "shipped file absent from your HOME"})
            else:
                fixplan.append({"kind": "root-command", "why": f"{dst} is not installed",
                                "cmd": f"sudo install -Dm644 {repo / rel} {dst}"})
    else:
        add("ok", "missing-installs", "every shipped file whose directory exists is present")

    if payload:
        add("info", "payload-out-of-scope",
            f"{len(payload)} shipped file(s) under /usr, /opt, /var and /root were NOT "
            f"compared: {IMAGE_STAMP} is absent, so no NYXUS image installed this "
            f"filesystem and never put them there. /etc and your HOME were compared "
            f"either way",
            extra=payload if show_all else [])

    if absent_trees:
        tl = [f"{n:>4} file(s)  ·  {d}"
              for d, n in sorted(absent_trees.items(), key=lambda kv: -kv[1])]
        add("info", "absent-subsystems",
            f"{sum(absent_trees.values())} shipped file(s) under {len(absent_trees)} "
            f"director(ies) that do not exist here at all — not drift, this machine simply "
            f"does not carry those subsystems",
            extra=tl if show_all else tl[:8])


# ── 4. twins ────────────────────────────────────────────────────────────
AIROOT = "iso-builder/nyx-profile/airootfs"


def check_twins(man: dict | None, why: str) -> None:
    """Committed files with two copies that disagree — the nyxus-banner class.

    The twin set and the two exemptions are audit.sh gate 18's, not a second
    answer: GENERATED sources are written at bake time and have nothing to
    compare, and a /usr/local/bin destination whose winner is its own airootfs
    copy IS the restore loop, where the committed copy deliberately wins. Gate
    18 keeps the BASELINE of accepted disagreements; a doctor on somebody's
    machine reports what is true today and leaves the policy to the gate.
    """
    if man is None:
        add("skip", "twins", f"skipped — {why}")
        return
    found: list[str] = []
    for e in man.get("entries") or []:
        dr = e.get("drift") or {}
        twins = dr.get("twins") or []
        if not twins:
            continue
        dest = e.get("dest") or ""
        win = dr.get("winner") or ""
        restore = dest.startswith("/usr/local/bin/") and win == AIROOT + dest
        for t in twins:
            src = t.get("source") or ""
            if src.startswith("GENERATED") or restore:
                continue
            if t.get("differs"):
                found.append(f"{dest}\n        ships  : {win}\n        ignored: {src}")
    if found:
        add("warn", "twins",
            f"{len(found)} shipped file(s) have a second committed copy that disagrees — a "
            f"fix landed in one and not the other, so it half-shipped",
            fix="diff -u the two paths above and make them agree; audit.sh 18 holds the "
                "baseline of the ones already ruled on",
            if_ignored="you edit the copy that does not ship and nothing changes on the image",
            extra=found)
    else:
        add("ok", "twins", "every twinned file the bake ships agrees with its copy")


# ── 5. the live shell ───────────────────────────────────────────────────
def check_live_shell() -> None:
    """Is the running qs older than the shell source under it?

    mtime versus process start is enough, and it needs no repo: the shell the
    compositor actually loaded is named in quickshell's own instance lock, so
    this is true even for a shell that lives somewhere the build tree does not.
    """
    uid = os.getuid()
    run = Path(f"/run/user/{uid}/quickshell/by-pid")
    inst = None
    if run.is_dir():
        for d in sorted(run.iterdir()):
            if not d.name.isdigit() or not (d / "instance.lock").is_file():
                continue
            if not Path(f"/proc/{d.name}").exists():
                continue
            try:
                cl = Path(f"/proc/{d.name}/cmdline").read_bytes().split(b"\0")[0]
            except OSError:
                continue
            if os.path.basename(cl.decode(errors="replace")) not in ("qs", "quickshell"):
                continue
            inst = d
            break
    if inst is None:
        add("skip", "live-shell", "no running qs found for this user; nothing to compare")
        return
    pid = int(inst.name)
    raw = (inst / "instance.lock").read_bytes().replace(b"\x00", b"")
    m = re.search(rb"(/[\x20-\x7e]+\.qml)", raw)
    if not m:
        add("skip", "live-shell",
            f"qs pid {pid} is up but its instance lock names no config path")
        return
    root = Path(m.group(1).decode()).parent
    try:
        started = os.stat(f"/proc/{pid}").st_mtime
    except OSError:
        add("skip", "live-shell", f"qs pid {pid} vanished mid-check")
        return
    newest, newest_p = 0.0, None
    for dirpath, dirnames, filenames in os.walk(root, followlinks=True):
        dirnames[:] = [d for d in dirnames if d not in (".git", "__pycache__")]
        for f in filenames:
            p = os.path.join(dirpath, f)
            try:
                t = os.stat(p).st_mtime
            except OSError:
                continue
            if t > newest:
                newest, newest_p = t, p
    if newest_p is None:
        add("skip", "live-shell", f"{root} has no files to date")
        return
    lag = newest - started
    fmt = "%H:%M:%S"
    if lag > 2:
        add("warn", "live-shell",
            f"qs pid {pid} started {time.strftime(fmt, time.localtime(started))} but {root} "
            f"changed at {time.strftime(fmt, time.localtime(newest))} — "
            f"{int(lag // 60)}m later. The running shell predates its own source: {newest_p}",
            fix=f"systemctl --user restart nyxus-shell.service   (or: kill -TERM {pid})",
            if_ignored="you test a fix that is not loaded, and conclude the fix does not work")
    else:
        add("ok", "live-shell", f"qs pid {pid} is newer than everything in {root}")


# ── --fix ───────────────────────────────────────────────────────────────
def do_fix(assume_yes: bool) -> int:
    """Apply only the provably-safe subset, and only after saying what it will do.

    Safe means: the file is under HOME (no root, nobody else's machine), and
    either it does not exist, or its current bytes are exactly a revision this
    build once shipped — so nothing the operator wrote can be lost. Every other
    finding is printed as a command for a human to run.
    """
    home_ops = [f for f in fixplan if f["kind"] == "home-file"]
    root_ops = [f for f in fixplan if f["kind"] == "root-command"]
    if not home_ops and not root_ops:
        print("\n  nothing to fix.\n")
        return 0
    print("\n  " + BOLD + "PLAN" + RESET)
    if home_ops:
        print("\n  these files under your HOME would be replaced (a timestamped\n"
              "  .nyxus-bak copy is kept beside each one):\n")
        for f in home_ops:
            print(f"    {f['dest']}")
            print(f"        from: {f['src']}")
            print(f"        why : {f['why']}")
    if root_ops:
        print("\n  these need root and will NOT be run — copy them out:\n")
        for f in root_ops:
            print(f"    # {f['why']}")
            print(f"    {f['cmd']}")
    if not home_ops:
        print("\n  nothing to apply automatically.\n")
        return 0
    if not assume_yes:
        if not sys.stdin.isatty():
            print("\n  not a terminal and --yes was not given; nothing applied.\n")
            return 0
        try:
            ans = input("\n  apply the HOME changes above? [y/N] ").strip().lower()
        except EOFError:
            ans = ""
        if ans not in ("y", "yes"):
            print("  nothing applied.\n")
            return 0
    stamp = time.strftime("%Y%m%d-%H%M%S")
    n = 0
    for f in home_ops:
        d, s = Path(f["dest"]), Path(f["src"])
        try:
            d.parent.mkdir(parents=True, exist_ok=True)
            if d.exists():
                shutil.copy2(d, d.with_name(d.name + f".nyxus-bak-{stamp}"))
            shutil.copyfile(s, d)
            n += 1
            print(f"  applied  {d}")
        except OSError as exc:
            print(f"  FAILED   {d}: {exc}")
    print(f"\n  {n} file(s) applied. Restart whatever reads them "
          f"(hyprctl reload / systemctl --user restart nyxus-shell.service).\n")
    return 0


# ── output ──────────────────────────────────────────────────────────────
def summary() -> dict:
    return {"ok": sum(1 for r in results if r["level"] == "ok"),
            "warn": sum(1 for r in results if r["level"] == "warn"),
            "info": sum(1 for r in results if r["level"] == "info"),
            "skip": sum(1 for r in results if r["level"] == "skip"),
            "fail": sum(1 for r in results if r["level"] == "fail")}


def as_json() -> dict:
    s = summary()
    return {"generated": time.strftime("%Y-%m-%dT%H:%M:%S"), "host": os.uname().nodename,
            "home": str(HOME), "summary": s, "exit": 1 if (s["warn"] or s["fail"]) else 0,
            "checks": results}


def as_text(color: bool) -> str:
    def c(s, code):
        return f"{code}{s}{RESET}" if color else s
    buf = io.StringIO()
    w = buf.write
    w("\n" + c("  NYXUS DOCTOR · DRIFT — this machine against what the build ships", BOLD) + "\n\n")
    for r in results:
        mark = {"ok": c("OK  ", GREEN), "warn": c("WARN", YELLOW),
                "info": c("note", DIM), "skip": c("skip", DIM)}.get(r["level"], c("FAIL", RED))
        w(f"  {mark}  {r['name']:<19} {r['detail']}\n")
        for x in r.get("extra") or []:
            for i, ln in enumerate(str(x).splitlines()):
                w(f"        {ln}\n" if i == 0 else f"{ln}\n")
        if r["fix"] and r["level"] != "ok":
            w(f"        {c('fix: ' + r['fix'], DIM)}\n")
        if r.get("if_ignored") and r["level"] not in ("ok", "info", "skip"):
            w(f"        {c('if you wait: ' + r['if_ignored'], DIM)}\n")
    s = summary()
    w("\n  " + c(f"{s['ok']} OK", GREEN) + "   " + c(f"{s['warn']} WARN", YELLOW)
      + "   " + c(f"{s['info']} note", DIM) + "   " + c(f"{s['skip']} skipped", DIM) + "\n")
    if s["skip"]:
        w(c("  the skipped rows say why: a booted ISO carries no build tree and cannot\n"
            "  answer the questions that need one.\n", DIM))
    if s["warn"]:
        w(c("  this machine is not the machine the image builds.\n", YELLOW))
    else:
        w(c("  nothing on this machine has drifted from what ships.\n", GREEN))
    w("\n")
    return buf.getvalue()


def run(argv=None) -> int:
    ap = argparse.ArgumentParser(
        prog="nyxus-doctor --drift",
        description="where this machine differs from what the build ships")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--all", action="store_true", help="print the rows that are only counted")
    ap.add_argument("--fix", action="store_true",
                    help="apply the provably-safe subset, after printing the plan and asking")
    ap.add_argument("--yes", action="store_true", help="with --fix, do not ask")
    ap.add_argument("--home", metavar="DIR",
                    help="compare this HOME against /etc/skel instead of yours")
    ap.add_argument("--no-color", action="store_true")
    a = ap.parse_args(argv)

    if a.home:
        global HOME
        HOME = Path(a.home).expanduser()
        if not HOME.is_dir():
            print(f"nyxus-doctor --drift: {HOME} is not a directory", file=sys.stderr)
            return 2

    repo = find_repo()
    man, why = load_manifest(repo)
    if repo is None:
        add("skip", "build-tree",
            "no build tree found — package, config, missing-install and twin checks need one",
            fix="NYXUS_REPO=/path/to/Nyxus-Suxyn nyxus-doctor --drift")
    else:
        add("ok", "build-tree", str(repo))

    check_packages(repo)
    check_config(repo, man, why, a.all)
    check_twins(man, why)
    check_live_shell()

    if a.json:
        print(json.dumps(as_json(), indent=2))
    else:
        print(as_text(not a.no_color and sys.stdout.isatty()), end="")
    if a.fix:
        do_fix(a.yes)
    s = summary()
    return 1 if (s["warn"] or s["fail"]) else 0


if __name__ == "__main__":
    sys.exit(run())
