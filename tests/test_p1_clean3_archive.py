#!/usr/bin/env python3
"""T-0041 (P1-Clean3, PRP-0051 A-E + PRP-0042 C-D): the last owner-only tools, Brain, the music-production Start tiles,
ollama on the ISO, the Floor leftovers and four dead skel files left the OS (Owner approval 2026-12-18 4:51 PM EST; every
byte is in ~/.nyxus/personal-apps/archive-clean3-20261218, MANIFEST.sha256 + restore.sh).

Two kinds of leaving, and this test guards both:
  MOVED   to personal/ (the owner's overlay, never staged by the ISO): 9 personal bins and Brain. The files must be in
          personal/ and NOT in bin/, quickshell/ or opt/nyxus/, and nothing shipped may still call them, except the
          one guarded caller named below.
  REMOVED from the tree (Rule 5 token): Floor art/shaders/docs, the ISO arcade copies, swirl-chips, the companion
          stub, the second hot-corners copy, four skel files.
To bring any of it back on purpose, restore it (restore.sh in the archive, or git revert) and drop it from this test.
"""
from __future__ import annotations

import hashlib
import json
import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent

PERSONAL_BINS = ["nyxus-gen-studio", "nyxus-mind", "nyxus-make", "nyxus-bake-watch", "nyxus-sage", "nyxus-studio",
                 "nyxus-keeps-art", "nyxus-mix", "nyxus-bass"]
BRAIN_BINS = ["nyxus-brain", "nyxus-brain-index", "nyxus-brain-pack", "nyxus-chat", "nyxus_tools.py"]
MOVED = ([(f"bin/{b}", f"personal/bin/{b}") for b in PERSONAL_BINS + BRAIN_BINS]
         + [("quickshell/Brain.qml", "personal/quickshell/Brain.qml"),
            ("quickshell/brain-io.py", "personal/quickshell/brain-io.py"),
            ("opt/nyxus/nyxus_brain.py", "personal/opt/nyxus/nyxus_brain.py"),
            ("opt/nyxus/nyxus_brain_core.py", "personal/opt/nyxus/nyxus_brain_core.py")])
REMOVED = (["bin/nyxus-companion", "bin/nyxus_hotcorners.py", "quickshell/floor-scan.py", "quickshell/floor-art",
            "quickshell/shaders/floor.frag", "quickshell/shaders/floor.frag.qsb", "quickshell/shaders/floor_tex.frag",
            "quickshell/shaders/floor_tex.frag.qsb", "tools/gen-controller-art.py", "docs/FLOOR-BUILD.md",
            "docs/FLOOR-LIBRARY.md", "docs/FLOOR-LOOK.md", "hypr/conf.d/blast-hdmi.conf", "opt/nyxus/swirl-chips"]
           + [f"iso-builder/profile/airootfs/usr/local/bin/{b}"
              for b in ("nyxus-arcade-autostart", "nyxus-arcade-start", "blast-from-the-past")]
           + [f"skel/nyxus/{f}" for f in ("quicksettings.toml", "snap.toml", "theme.json", "wallpaper-categories.json")])
MUSIC_TILES = ("Mix", "Drums", "Bass", "Studio")
# programs that left the tree outright: nothing shipped may run them either (nyxus-voiced's "say hi" ran the
# companion stub until T-0041)
REMOVED_PROGS = ["nyxus-companion", "nyxus_hotcorners.py", "floor-scan.py", "nyxus-arcade-autostart",
                 "nyxus-arcade-start", "blast-from-the-past"]
# The one shipped caller of a moved program allowed to remain: the sentry's "Ask Brain" button, which must stay
# behind brain_available() (offered only where Brain is installed).
GUARDED_CALLERS = {"opt/nyxus/nyxus_sentry.py": "nyxus-brain"}
PASS = FAIL = 0


def check(cond: bool, msg: str, detail: str = "") -> None:
    global PASS, FAIL
    if cond:
        PASS += 1
        print(f"ok    {msg}")
    else:
        FAIL += 1
        print(f"FAIL  {msg}" + (f": {detail}" if detail else ""))


def code(path: Path) -> str:
    """the file without its comments (# for shell/conf/python, // and /* */ for QML/JS)"""
    t = path.read_text(errors="replace")
    if path.suffix in (".qml", ".js"):
        t = re.sub(r"/\*.*?\*/", "", t, flags=re.S)
        return "\n".join(re.sub(r"(?<![:\"'])//.*$", "", line) for line in t.split("\n"))
    return "\n".join(line for line in t.split("\n") if not line.lstrip().startswith("#"))


def shipped(*globs: str) -> list[Path]:
    out: list[Path] = []
    for g in globs:
        out += [p for p in REPO.glob(g) if p.is_file() and "/tests/" not in "/" + str(p.relative_to(REPO))
                and "__pycache__" not in str(p)]
    return sorted(set(out))


# a moved program named as a command: quoted, or as a bare word in shell (not a substring of a longer name)
CALL = re.compile(r"(?<![\w./-])(" + "|".join(re.escape(b) for b in PERSONAL_BINS + BRAIN_BINS[:4] + REMOVED_PROGS)
                  + r")(?![\w.-])")
# in QML/JS a name is only a CALL where it is launched (exec: / pinExec: / a Process command argv); elsewhere it is a
# lookup key (AppWindow / AppPlate / Tasks map a running window's class "nyxus-brain" to its glyph), which is harmless
_NAMES = "|".join(re.escape(b) for b in PERSONAL_BINS + BRAIN_BINS[:4] + REMOVED_PROGS)
QML_CALL = re.compile(r"(?:\b(?:exec|pinExec)\s*:\s*\"(" + _NAMES + r")[\s\"]"
                      r"|\bcommand\s*:\s*\[[^\]]*\"(" + _NAMES + r")\")", re.S)
IMPORT = re.compile(r"^(?:from\s+(nyxus_tools|nyxus_brain|nyxus_brain_core)\b|import\s+(?:[\w.]+\s*,\s*)*"
                    r"(nyxus_tools|nyxus_brain|nyxus_brain_core)\b)", re.M)


IPC_CALL = re.compile(r"\bqs\s+ipc\s+call\s+([\w-]+)\s+(\w+)")


def ipc_handlers(root: Path) -> dict[str, set[str]]:
    """every `qs ipc call` target the QML tree declares, with the functions directly inside its IpcHandler"""
    out: dict[str, set[str]] = {}
    for f in sorted(root.rglob("*.qml")):
        if f.relative_to(root).parts[0] in ("tests", "pv"):
            continue
        t = re.sub(r"/\*.*?\*/", " ", f.read_text(errors="replace"), flags=re.S)
        t = re.sub(r"(?m)^\s*//.*$", "", t)
        for m in re.finditer(r"IpcHandler\s*\{", t):
            i = j = m.end(); d = 1
            while j < len(t) and d:
                d += (t[j] == "{") - (t[j] == "}"); j += 1
            body = t[i:j - 1]
            tg = re.search(r'target\s*:\s*"([^"]+)"', body)
            if not tg:
                continue
            fns, depth = out.setdefault(tg.group(1), set()), 0
            for k, c in enumerate(body):
                depth += (c == "{") - (c == "}")
                if depth == 0 and body.startswith("function", k) and (k == 0 or not body[k - 1].isalnum()):
                    fm = re.match(r"function\s+(\w+)", body[k:])
                    if fm:
                        fns.add(fm.group(1))
    return out


def dead_ipc_calls(text: str, handlers: dict[str, set[str]]) -> list[str]:
    """`qs ipc call TARGET FN` in a script's code whose target or function the shell does not declare"""
    return [f"{t} {fn}" for t, fn in IPC_CALL.findall(text) if fn not in handlers.get(t, set())]


def roster(launcher: str) -> str:
    """the shippedRoster array literal of Launcher.qml (comments stripped)"""
    m = re.search(r"shippedRoster\s*:\s*\[(.*?)\n    \]", launcher, re.S)
    return m.group(1) if m else ""


def main() -> int:
    # ── the files themselves ───────────────────────────────────────────────────────────────────────
    left = [a for a, _ in MOVED if (REPO / a).exists()]
    check(not left, f"the {len(MOVED)} moved files are gone from bin/, quickshell/ and opt/nyxus/", ", ".join(left))
    missing = [b for _, b in MOVED if not (REPO / b).is_file()]
    check(not missing, f"the {len(MOVED)} moved files are in personal/", ", ".join(missing))
    back = [p for p in REMOVED if (REPO / p).exists()]
    check(not back, f"the {len(REMOVED)} removed paths are not in the repo", ", ".join(back))

    # ── nothing shipped still calls a moved program or imports a moved module ──────────────────────────────────
    callers = []
    for p in shipped("bin/*", "quickshell/*.qml", "quickshell/*.js", "quickshell/*.py", "quickshell/scripts/*",
                     "opt/nyxus/*.py", "hypr/**/*.conf", "applications/*.desktop", "systemd/**/*",
                     "iso-builder/profile/airootfs/usr/local/bin/*", "iso-builder/profile/airootfs/etc/**/*"):
        rel = str(p.relative_to(REPO))
        pat = QML_CALL if p.suffix in (".qml", ".js") else CALL
        for m in pat.finditer(code(p)):
            name = next(g for g in m.groups() if g)
            if GUARDED_CALLERS.get(rel) == name:
                continue
            callers.append(f"{rel}: {name}")
    check(not callers, "no shipped file calls a program that moved to personal/ or was removed", "; ".join(sorted(set(callers))))
    imports = [f"{p.relative_to(REPO)}: {m.group(1) or m.group(2)}"
               for p in shipped("bin/*", "opt/nyxus/*.py", "quickshell/*.py") for m in IMPORT.finditer(code(p))]
    check(not imports, "no shipped Python imports nyxus_tools / nyxus_brain / nyxus_brain_core", "; ".join(imports))

    sentry = code(REPO / "opt" / "nyxus" / "nyxus_sentry.py")
    check(re.search(r"if ask and brain_available\(\):\s*\n\s*argv \+= \[\"-A\", \"brain=Ask Brain\"\]", sentry)
          is not None and "def brain_available()" in sentry,
          "the sentry offers \"Ask Brain\" only where Brain is installed (brain_available())")

    # ── the shell: no Brain window, door or IPC; no music-production tiles ─────────────────────────────────────────
    shell = code(REPO / "quickshell" / "shell.qml")
    check("Brain.qml" not in shell and not re.search(r"\bbrain\s*:\s*brainSlot\b", shell),
          "shell.qml builds no Brain AppSlot and hands AppDoors no brain slot")
    check(re.search(r"function\s+brain\s*\(", shell) is None, "shell.qml's app IPC has no brain() door")
    check(re.search(r"^Brain\s", (REPO / "quickshell" / "qmldir").read_text(), re.M) is None, "qmldir declares no Brain type")
    check(not re.search(r'target:\s*"brain"', code(REPO / "quickshell" / "AppDoors.qml")),
          "AppDoors.qml (generated) has no brain door")
    check("Brain.qml" not in (REPO / "tests" / "qs-loadtest.apps").read_text(), "the load test no longer loads Brain.qml")

    launcher = code(REPO / "quickshell" / "Launcher.qml")
    ros = roster(launcher)
    check(bool(ros), "Launcher.qml's shippedRoster is found")
    tiles = [t for t in MUSIC_TILES if re.search(r'qsTr\("' + t + r'"\)', ros)]
    check(not tiles, "the shipped Start roster has no Mix / Drums / Bass / Studio tile", ", ".join(tiles))
    execs = [e for e in ("nyxus-mix", "nyxus-bass", "hydrogen", "ardour9", "@brain", "nyxus-brain") if f'"{e}"' in ros]
    check(not execs, "no shipped tile runs a music-production program or Brain", ", ".join(execs))
    check(re.search(r"\bneeds\s*:", ros) is None, "no shipped tile declares `needs` (only launcher-extras rows may)")
    check('cmd === "@brain"' not in launcher, "the launcher no longer routes @brain to a window that is not built")

    # ── the owner keeps them: personal/config/launcher-extras.json + install.sh ────────────────────────────────────
    extras_p = REPO / "personal" / "config" / "launcher-extras.json"
    try:
        extras = json.loads(extras_p.read_text())
    except (OSError, ValueError) as e:
        extras = []
        check(False, "personal/config/launcher-extras.json is a JSON list", str(e))
    names = {r.get("name"): r for r in extras if isinstance(r, dict)}
    check(all(t in names for t in MUSIC_TILES) and names.get("Brain", {}).get("needs") == "brain",
          "personal/config/launcher-extras.json carries Mix, Drums, Bass, Studio and a needs:brain Brain row")
    check(all(isinstance(r, dict) and r.get("name") and r.get("exec") for r in extras),
          "every extras row has the name and exec Launcher.qml requires")
    inst = (REPO / "personal" / "install.sh").read_text()
    check("config/launcher-extras.json" in inst and "extras_merge" in inst,
          "personal/install.sh installs (or merges into) the owner's launcher-extras.json")

    # ── the ISO: no ollama, no arcade command, no chmod of one ───────────────────────────────────────────────────────
    pk = [l.strip() for l in (REPO / "iso-builder" / "packages.x86_64").read_text().split("\n")]
    check("ollama" not in pk, "iso-builder/packages.x86_64 installs no ollama")
    svc = code(REPO / "iso-builder" / "profile" / "airootfs" / "etc" / "calamares" / "modules" / "services-systemd.conf")
    check("ollama" not in svc, "Calamares enables no ollama unit")
    bi = (REPO / "iso-builder" / "build-iso.sh").read_text()
    check(all(n in bi for n in ("blast-from-the-past", "nyxus-arcade-autostart", "nyxus-arcade-start"))
          and "an archived arcade command is on the image" in bi,
          "build-iso.sh fails the bake if an archived arcade command is staged")
    cz = code(REPO / "iso-builder" / "profile" / "airootfs" / "root" / "customize_airootfs.sh")
    check("blast-from-the-past" not in cz, "customize_airootfs.sh no longer chmods blast-from-the-past")

    # ── the bookkeeping that named the removed files ─────────────────────────────────────────────────────────────────
    harvest = (REPO / "tools" / "harvest.list").read_text()
    stale = [f for f in ("quicksettings.toml", "snap.toml", "/theme.json", "wallpaper-categories.json")
             if re.search(r"skel/nyxus" + ("" if f.startswith("/") else "/") + re.escape(f), harvest)]
    check(not stale, "tools/harvest.list harvests none of the four removed skel files", ", ".join(stale))
    assets = (REPO / "scripts" / "check-assets.py").read_text()
    check("floor-art" not in assets and "swirl-chips" not in assets, "check-assets.py keeps no rule for removed art")
    index = (REPO / "docs" / "index.html").read_text()
    check("FLOOR-LOOK.md" not in index, "docs/index.html links no removed Floor doc")
    bin_nyxus = code(REPO / "bin" / "nyxus")
    check('"brain"' not in bin_nyxus and "exec nyxus-brain" not in bin_nyxus, "`nyxus brain` no longer execs a moved program")

    # ── self-checks: the patterns catch what they are meant to ─────────────────────────────────────────────────────
    check(bool(CALL.search('exec: "nyxus-mix"')) and bool(CALL.search("exec nyxus-chat --x"))
          and not CALL.search("nyxus-mixer") and not CALL.search("/opt/nyxus-studio/x") and not CALL.search("nyxus-brainy"),
          "self-check: the call pattern catches a moved command, not a look-alike or a path")
    check(bool(CALL.search('["nyxus-companion", "nudge", "wave"]')) and not CALL.search("nyxus-companion-x"),
          "self-check: the call pattern catches a removed command (the old voiced \"say hi\" argv)")
    check(bool(IMPORT.search("import os, nyxus_tools\n")) and bool(IMPORT.search("from nyxus_brain_core import X\n"))
          and not IMPORT.search("    import nyxus_tools\n") and not IMPORT.search("import nyxus_toolsx\n"),
          "self-check: the import pattern catches a top-level moved module, not a guarded or look-alike one")
    check(bool(QML_CALL.search('{ exec: "nyxus-mix", cat: "media" }'))
          and bool(QML_CALL.search('command: ["sh", "-c", "x", "nyxus-chat"]'))
          and not QML_CALL.search('"nyxus-brain": "brain", "nyxus-cards": "card"'),
          "self-check: the QML pattern catches a launch, not a class-to-glyph lookup key")
    check(roster('    readonly property var shippedRoster: [\n        { name: qsTr("Mix") },\n    ]\n')
          .count('qsTr("Mix")') == 1, "self-check: the roster extractor finds the shippedRoster array")

    # ── the owner's overlay still works against this shell (Stage 1, cycle 1: nyxus-brain called the removed
    #    `brain` IPC target and opened nothing) ──────────────────────────────────────────────────────────────────
    handlers = ipc_handlers(REPO / "quickshell")
    dead = [f"{p.relative_to(REPO)}: qs ipc call {c}" for p in sorted((REPO / "personal" / "bin").iterdir())
            if p.is_file() for c in dead_ipc_calls(code(p), handlers)]
    check(not dead, "no personal/bin script calls a `qs ipc call` target or function the shell no longer declares",
          "; ".join(dead))
    brain = code(REPO / "personal" / "bin" / "nyxus-brain")
    check(re.search(r'^exec python3 "\$\{ENGINE\}" "\$@"$', brain, re.M) is not None and "qs ipc" not in brain,
          "nyxus-brain runs the engine itself for every face (bare, --ask-window, --ask ...), not a shell IPC door")
    refresh = (REPO / "personal" / "root" / "nyxus-brain-refresh.sh").read_text()
    body = re.search(r"cat <<'NYXUS_BRAIN_EOF'\n(.*?)NYXUS_BRAIN_EOF\n", refresh, re.S)
    pin = re.search(r"^NEW_SHA=([0-9a-f]{64})$", refresh, re.M)
    launcher = (REPO / "personal" / "bin" / "nyxus-brain").read_text()
    check(bool(body and pin) and body.group(1) == launcher and pin.group(1) == hashlib.sha256(launcher.encode()).hexdigest(),
          "the staged root refresh embeds exactly personal/bin/nyxus-brain, pinned by its SHA-256")
    check(all(f"  {m})" in refresh for m in ("--dry-run", "--apply", "--undo")) and "sudo" not in refresh.split("set -euo")[1]
          .replace("needs root (sudo)", ""), "the root refresh has --dry-run / --apply / --undo and runs no sudo itself")
    docs_ipc = (REPO / "docs" / "dev" / "IPC.md").read_text()
    check("| `brain` |" not in docs_ipc and "`brain()`" not in docs_ipc, "docs/dev/IPC.md no longer lists the brain target or nyxus.brain()")
    check(dead_ipc_calls('out="$(qs ipc call brain engage)"; qs ipc call nyxus brain; qs ipc call nyxus ping', handlers)
          == ["brain engage", "nyxus brain"] and "ping" in handlers.get("nyxus", set()),
          "self-check: the IPC cross-check flags the old nyxus-brain calls and passes a declared one")

    print(f"test_p1_clean3_archive: {'PASS' if not FAIL else f'FAIL ({FAIL})'} ({PASS} ok)")
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
