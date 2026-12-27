#!/usr/bin/env python3
"""test_final_audit_clean_tree.py — T-0042 final audit, domain 6 (rows D6-012, D6-013, D6-014).

Three facts about the tree that held at ship ce05028a on Dec 19, 2026, and that no gate held until now:

  1. NO DEAD SHELL TYPE. Every quickshell/Name.qml is named by at least one other product file.
  2. NO BACKUP FILE IS TRACKED: *.bak, *.orig, *.rej, *.old, *.swp, *~ (test_repo_clean.py guards backup
     folders and bytecode; this guards single files).
  3. NO NEW TOOL THAT NOTHING STARTS. A file in bin/ has to be named by some other product file. The tools
     nothing named on Dec 19 are listed in UNCALLED with what each is (audit finding F-D6-07). A tool that
     joins them fails this test: give it a caller, or list it here with its reason. An entry that has gained
     a caller, or has left bin/, only prints a note, so wiring or archiving one never needs this file changed.

"Named" means the name stands in a text with no letter, digit or underscore on either side, as `grep -w` reads
it. Not counted as naming: tests, .md files, docs/, archive/, legacy/, personal/, ledger-src/, the translation
catalogues, tools/root-scripts.list, the ship-drift lists and the image profile's own copies of bin/.

Reads the tree and writes nothing. Usage: python3 tests/test_final_audit_clean_tree.py [TREE]
"""
import os
import re
import subprocess
import sys

ROOT = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

NOT_A_USE = ("archive/", "legacy/", "personal/", "ledger-src/", "docs/", "tests/", "quickshell/tests/",
             "quickshell/i18n/", "iso-builder/profile/airootfs/usr/local/bin/", "scripts/ship-drift",
             "tools/root-scripts.list")
BACKUP = re.compile(r"\.(bak|orig|rej|old|swp)$|~$|\.bak[-.]")
WORD = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")

# bin/ tools that no product file named at ship ce05028a (F-D6-07), and what each is.
UNCALLED = {
    "nyxus-accessibility": "the keyboard way to the screen reader and the on-screen keyboard; no key runs it",
    "nyxus-usbwatch-event": "written for a udev rule that is not in the tree",
    "nyxus-pdf-thumbnailer": "no thumbnailer entry names it",
    "nyxus-locale-fallback": "written for the installer; no installer module names it",
    "nyxus-passwords": "a launcher with no desktop entry",
    "nyxus-distrobox-helper": "served the retired GTK Settings",
    "nyxus-whispers": "an overlay nothing starts",
    "nyxus-dream": "a hidden extra in the violet of the summer; its key went with T-0208, it still runs when typed",
    "nyxus-rotate-walls": "a wallpaper rotator nothing starts",
    "nyxus-fan-cycle": "a fan-key helper; no bind names it",
    "nyxus-iso-boottest": "developer tool: boots a built ISO in qemu",
    "nyxus-vm-keys": "developer tool: types into a VM",
    "nyxus-measure-boot": "developer tool: boot-time collector",
    "nyxus-boot-smooth-apply": "owner-run installer",
    "nyxus-plymouth-install": "owner-run installer",
    "nyxus-stage-system-walls": "owner-run repair tool",
    "nyxus-voice-install": "owner-run installer",
    "nyxus-restore-point": "meant to be typed: restore points from a terminal",
    "nyxus-clean-mode": "meant to be typed: keyboard and touchpad off while you wipe them (W2-07); no button runs it yet",
    "nyxus-shieldd": "the live guardian; nothing starts it until the owner decides on its systemd unit (docs/SHIELD-DAEMON.md)",
}

PASS = FAIL = 0


def check(cond, msg, detail=""):
    global PASS, FAIL
    if cond:
        PASS += 1
        print("ok    " + msg)
    else:
        FAIL += 1
        print("FAIL  " + msg + (("\n      " + detail) if detail else ""))


def tree_files():
    """(files, tracked): the tracked files when git answers; every file of a plain archive otherwise."""
    r = subprocess.run(["git", "-C", ROOT, "ls-files", "-z"], capture_output=True)
    if r.returncode == 0 and r.stdout:
        return [f for f in r.stdout.decode("utf-8", "replace").split("\0") if f], True
    out = []
    for dp, dns, fns in os.walk(ROOT):
        dns[:] = [d for d in dns if d != ".git"]
        out += [os.path.relpath(os.path.join(dp, f), ROOT) for f in fns]
    return out, not os.path.exists(os.path.join(ROOT, ".git"))


def read_product(files):
    """path -> text, for every file that can name another one."""
    texts = {}
    for f in files:
        if f.startswith(NOT_A_USE) or f.endswith(".md"):
            continue
        p = os.path.join(ROOT, f)
        try:
            if os.path.islink(p) or os.path.getsize(p) > 2_000_000:
                continue
            raw = open(p, "rb").read()
        except OSError:
            continue
        if b"\0" in raw[:4096]:
            continue
        texts[f] = raw.decode("utf-8", "ignore")
    return texts


def main():
    files, tracked = tree_files()
    check(os.path.isfile(os.path.join(ROOT, "quickshell", "shell.qml")), "this is a Nyxus tree (quickshell/shell.qml)", ROOT)
    texts = read_product(files)
    index = {}
    for f, t in texts.items():
        for w in set(WORD.findall(t)):
            index.setdefault(w, set()).add(f)

    # 1. no dead shell type
    types = [f for f in files if re.fullmatch(r"quickshell/[A-Z][A-Za-z0-9_]*\.qml", f)]
    dead = sorted(f for f in types if not (index.get(os.path.basename(f)[:-4], set()) - {f}))
    check(len(types) > 100, "the shell's top-level types were found (%d)" % len(types))
    check(not dead, "every top-level shell type is named by another product file",
          "named by nothing: " + ", ".join(dead) + "  (use it, or git mv it to archive/)")

    # 2. no backup file tracked
    if tracked:
        baks = sorted(f for f in files if BACKUP.search(f))
        check(not baks, "no backup file is tracked", ", ".join(baks[:20]))
    else:
        print("note  backup-file check left out: git did not list this checkout, so untracked files cannot be told apart")

    # 3. no new tool that nothing starts
    tools = sorted(os.path.basename(f) for f in files if re.fullmatch(r"bin/[^/]+", f))
    check(len(tools) > 100, "the tools in bin/ were found (%d)" % len(tools))
    uncalled = []
    for name in tools:
        own = {"bin/" + name, "quickshell/bin/" + name}
        words = WORD.findall(name)
        cands = set.intersection(*(index.get(w, set()) for w in words)) - own if words else set()
        rx = re.compile(r"(?<![A-Za-z0-9_])" + re.escape(name) + r"(?![A-Za-z0-9_])")
        if not any(rx.search(texts[f]) for f in cands):
            uncalled.append(name)
    new = [n for n in uncalled if n not in UNCALLED]
    check(not new, "no tool in bin/ that nothing names, beyond the %d listed in this file" % len(UNCALLED),
          "new: " + ", ".join(new) + "  (give each a caller, or list it in UNCALLED with its reason)")
    for n in sorted(set(UNCALLED) - set(uncalled)):
        print("note  %s is listed in UNCALLED and %s: its entry can go" % (n, "has a caller now" if n in tools else "has left bin/"))

    print("test_final_audit_clean_tree: %s (%d ok)" % ("PASS" if not FAIL else "FAIL (%d)" % FAIL, PASS))
    return 0 if not FAIL else 1


if __name__ == "__main__":
    sys.exit(main())
