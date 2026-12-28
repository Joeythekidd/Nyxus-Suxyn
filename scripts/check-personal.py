#!/usr/bin/env python3
"""check-personal.py [--root REPO] - public-tree gate: no personal strings in the PRODUCT tree.

Scans every git-tracked file under REPO except:
  * the owner overlay (personal/) and per-machine dirs (machines/) - personal by design;
  * internal planning / evidence trees that are not product (listed in SKIP below);
  * lines matched by scripts/personal-allow.txt (path-glob <TAB> regex <TAB> reason).
Patterns: owner name, home paths, device names, tailnet addresses, the owner's private words from
personal/tools/personal-words.txt (one regex per line; not published), and whatever NYX_PERSONAL_WORDS adds. Exit 0 = clean, 1 = findings.
"""
import argparse, fnmatch, os, re, subprocess, sys

# Words too personal to list in a public file (a town, a family name, the baker's account) come from the environment, as
# one regex. The account name is also guarded without it: tests/test_t0060_credit.py reads the whole tree for it.
def private_words():
    f = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "personal", "tools", "personal-words.txt")
    try:
        with open(f, encoding="utf-8") as fh:
            return [ln.strip() for ln in fh if ln.strip() and not ln.startswith("#")]
    except FileNotFoundError:   # the public tree has no personal/ folder
        return []


PAT = re.compile("|".join([os.environ.get("NYX_PERSONAL_WORDS") or r"(?!)"] + private_words()) + r"|joseph|\bmsi:|\b100\.(?:6[4-9]|[7-9]\d|1[01]\d|12[0-7])\.\d+\.\d+", re.I)
# Machine / nickname words: a DEFAULT or user-visible string naming one of the owner's machines is a finding;
# a code comment saying where something was measured is narrative and is not.
SOFT = re.compile(r"\bmsi\b|\bideapad\b|\balienware\b|\bjoey", re.I)
# The owner's own statement of what Nyxus was installed and measured on (Dec 28, 2026): the product names of the laptops may stand on these
# public pages. Nowhere else, and PAT (names, addresses, private words) still holds there.
HARDWARE_PAGES = {"README.md", "docs/index.html", "docs/built/index.html", "docs/details/index.html", "docs/news/index.html",
                  "docs/help/index.html", "docs/PICTURES.md", "docs/TEST-MATRIX.md", "docs/ASSET-MANIFEST.md", "docs/ASSET-LICENCES.md"}
HARDWARE = re.compile(r"\bmsi\b|\bideapad\b|\balienware\b", re.I)
COMMENT = re.compile(r"^\s*(#|//|\*|/\*|\"\"\"|<!--)")
SKIP = ("personal/", "machines/", ".preview-home/", "REDESIGN/", "archive/", "ledger-src/", "quickshell/i18n/",
        "LEDGER.md", "HEAD_REPORT.md", "HEAD_AGENT_BRIEF.md", "COMPLETE_OS_PLAN.md", "RESUME_STATE.md", "MAINTAINING.md",
        "scripts/check-personal.py", "scripts/personal-allow.txt", "BRIEF_", "SYSTEM_AUDIT.md", "REDESIGN_", "AUDIT.md",
        "docs/AUDIT-", "docs/BRANCH-REVIEW", "docs/RELEASE-CHECKLIST.md",
        "docs/PACKAGED-DESKTOP-PROPOSAL.md", "docs/history/",
        "docs/internal/AUDIT-", "docs/internal/BRANCH-REVIEW", "LICENSE")
# The public credit (T-0060) and the header marker are the only lines that may say "joseph". The family name is not
# excused any more: PAT finds it, so a file that brings it back fails here (tests/test_t0060_credit.py reads the whole tree).
COPYRIGHT = re.compile(r"Joseph(?: |&nbsp;)Anthony|NYX-J5W", re.I)


def main():
    ap = argparse.ArgumentParser(); ap.add_argument("--root", default=os.path.join(os.path.dirname(__file__), ".."))
    root = os.path.abspath(ap.parse_args().root)
    allow = []
    with open(os.path.join(root, "scripts", "personal-allow.txt"), encoding="utf-8") as fh:
        for ln in fh:
            if ln.strip() and not ln.startswith("#"):
                g, rx, *_ = ln.rstrip("\n").split("\t")
                allow.append((g, re.compile(rx, re.I)))
    r = subprocess.run(["git", "-C", root, "ls-files", "-z"], capture_output=True)
    if r.returncode == 0 and r.stdout:
        files = r.stdout.decode().split("\0")
    else:  # a plain archive without .git
        files = [os.path.relpath(os.path.join(d, n), root) for d, _, ns in os.walk(root) for n in ns]
    bad = 0
    for f in files:
        if not f or f.startswith(SKIP) or f.endswith((".png", ".svg", ".qsb", ".ttf", ".otf", ".wav", ".ogg", ".mp3", ".jpg", ".webp", ".gz", ".xz", ".tsv", ".po", ".pot", ".qm")):
            continue
        try:
            text = open(os.path.join(root, f), encoding="utf-8", errors="strict").read()
        except (UnicodeDecodeError, OSError):
            continue
        for n, line in enumerate(text.split("\n"), 1):
            soft = HARDWARE.sub("", line) if f in HARDWARE_PAGES else line
            hit = PAT.search(line) or (SOFT.search(soft) and not COMMENT.match(line))
            if hit and not COPYRIGHT.search(line) \
               and not any(fnmatch.fnmatch(f, g) and rx.search(line) for g, rx in allow):
                bad += 1
                print("%s:%d: %s" % (f, n, line.strip()[:140]))
    print("check-personal: %s (%d finding(s))" % ("FAIL" if bad else "PASS", bad))
    return 1 if bad else 0


sys.exit(main())
