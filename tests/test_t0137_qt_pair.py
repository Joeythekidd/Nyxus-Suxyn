#!/usr/bin/env python3
"""T-0137 (PRP-0116): the bake stops when the image's quickshell was built for another Qt than the image has.

Runs the real lines of iso-builder/build-iso.sh, cut out between their section markers, with a stand-in chroot.
"""
import pathlib, re, shutil, subprocess, sys

REPO = pathlib.Path(__file__).resolve().parent.parent
BUILD = (REPO / "iso-builder/build-iso.sh").read_text(encoding="utf-8")
STUBS = 'set -euo pipefail\ndie() { echo "DIE: $*"; exit 9; }\nlog() { echo "LOG: $*"; }\n'
bad = 0


def ok(cond, msg, got=""):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg + ("" if cond or got == "" else f"\n         got: {got}"))
    bad += 0 if cond else 1


def block(start, end):
    if start not in BUILD:
        return ""
    a = BUILD.index(start)
    return BUILD[a:BUILD.index(end, a)]


def bash(code, **env):
    r = subprocess.run(["bash", "-c", STUBS + code], env={"PATH": "/usr/bin:/bin", "LANG": "C.UTF-8", **env}, capture_output=True, text=True)
    return r.returncode, r.stdout + r.stderr


# ── quickshell and Qt ───────────────────────────────────────────────────────────
pair = block("# ══ QUICKSHELL AND QT ARE ONE PAIR", "# ══ THE LOCAL CHANNEL'S PROGRAMS MUST LINK")
ok(bool(pair), "the build checks which Qt the image's quickshell was built for")
if pair:
    ok(BUILD.index("# ══ QUICKSHELL AND QT ARE ONE PAIR") > BUILD.index('_AIROOTFS="${WORKDIR}/work/x86_64/airootfs"'), "in the finished image, before it is signed")
    ok("NYXUS_ALLOW_QT_PATCH_MISMATCH" in re.search(r"sudo --preserve-env=(\S+)", BUILD).group(1), "the exception reaches the build through its own sudo")
    # what quickshell 0.3.2 prints; `chroot DIR env -i /usr/bin/qs …` is stood in for by a function
    say = "quickshell 0.3.2, revision abc, distributed by: Arch Linux\\nBuild configuration:\\n    CMake Version: 4\\nRuntime:\\n  Qt: %s (built against %s)\\n"
    guard = lambda run, built, **e: bash(f"chroot() {{ printf '{say % (run, built)}'; }}\n" + pair, _AIROOTFS="/x", **e)
    rc, out = guard("6.12.1", "6.12.1")
    ok(rc == 0 and "6.12.1" in out, "the same Qt passes", out)
    rc, out = guard("6.12.1", "6.12.0")
    ok(rc == 9 and "6.12.0" in out and "docs/ISO.md" in out, "the 2026-12-19 pair (built for 6.12.0, runs on 6.12.1) stops the bake", out)
    rc, out = guard("6.12.1", "6.12.0", NYXUS_ALLOW_QT_PATCH_MISMATCH="6.12.0:6.12.1")
    ok(rc == 0 and "WARNING" in out, "naming both versions lets a test image through, with a warning", out)
    ok(guard("6.12.2", "6.12.0", NYXUS_ALLOW_QT_PATCH_MISMATCH="6.12.0:6.12.1")[0] == 9, "but only that pair")
    ok(guard("6.13.0", "6.12.1", NYXUS_ALLOW_QT_PATCH_MISMATCH="6.12.1:6.13.0")[0] == 9, "and never another minor version")
    ok(bash("chroot() { echo 'quickshell 9'; }\n" + pair, _AIROOTFS="/x")[0] == 9, "an answer it cannot read stops the bake")
    ok(bash("chroot() { echo 'error while loading shared libraries'; return 127; }\n" + pair, _AIROOTFS="/x")[0] == 9, "a quickshell that does not start stops the bake")
    if shutil.which("qs", path="/usr/bin"):
        real = subprocess.run(["/usr/bin/env", "-i", "/usr/bin/qs", "--version", "-v"], capture_output=True, text=True)
        ok(re.search(r"(?m)^\s*Qt: [\d.]+ \(built against [\d.]+\)", real.stdout + real.stderr) is not None, "a real quickshell still words it that way", real.stdout + real.stderr)
print(f"\n{bad} failed" if bad else "\nall passed")
sys.exit(1 if bad else 0)
