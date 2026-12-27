#!/usr/bin/env python3
"""T-0137 (PRP-0092): every picture the system opens by name is in the image.

Runs the real lines of iso-builder/build-iso.sh, cut out between their section markers, against scratch folders.
"""
import os, pathlib, re, shutil, subprocess, sys, tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
BUILD = (REPO / "iso-builder/build-iso.sh").read_text(encoding="utf-8")
STUBS = 'set -euo pipefail\ndie() { echo "DIE: $*"; exit 9; }\nlog() { echo "LOG: $*"; }\n'
TMP = pathlib.Path(tempfile.mkdtemp(prefix="t0137-pics-", dir=os.environ.get("TMPDIR")))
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


# ── pictures ────────────────────────────────────────────────────────────────────
pics = block("# ── the pictures the system opens by name", "# A value as sed's replacement text") \
    or block('if [[ -f "${REPO_ROOT}/hypr/walls/nyxus-login-wall.png" ]]', "# A value as sed's replacement text")
NAMED = {}                       # picture → who opens it; read here on its own, not with the build's grep
for d in ("bin", "libexec", "opt", "quickshell", "wlogout", "iso-builder/profile/airootfs"):
    for f in (REPO / d).rglob("*"):
        if f.is_file() and not {"archive", "tests", "__pycache__"} & set(f.relative_to(REPO).parts):
            for n in re.findall(rb"/usr/share/backgrounds/nyxus/([\w.-]+\.(?:png|jpe?g|webp))", f.read_bytes()):
                NAMED.setdefault(n.decode(), str(f.relative_to(REPO)))
ok(len(NAMED) >= 5, "the code names pictures in /usr/share/backgrounds/nyxus", NAMED)
rc, out = bash(pics, REPO_ROOT=str(REPO), STAGE=str(TMP / "stage"))
ok(rc == 0, "the build's picture step runs", out)
there = TMP / "stage/airootfs/usr/share/backgrounds/nyxus"
for n, who in sorted(NAMED.items()):
    f = there / n
    ok(f.is_file() and f.read_bytes() == (REPO / "hypr/walls" / n).read_bytes() and f.stat().st_mode & 0o777 == 0o644, f"{n} is in the image, readable by everybody ({who})")
ok({p.name for p in there.glob("*")} == set(NAMED), "and nothing nobody opens by name (they are 2 to 6 MB each)", sorted(p.name for p in there.glob("*")))
CHECK = REPO / "iso-builder/check-picture.py"
fake = TMP / "repo"
(fake / "bin").mkdir(parents=True); (fake / "hypr/walls").mkdir(parents=True)
GOOD = (REPO / "hypr/walls/nyxus-login-wall.png").read_bytes()
(fake / "iso-builder").mkdir()
if CHECK.is_file():
    shutil.copy(CHECK, fake / "iso-builder")
(fake / "hypr/walls/nyxus-login-wall.png").write_bytes(GOOD)
(fake / "bin/x").write_text('W="/usr/share/backgrounds/nyxus/never-drawn.png"\n')
rc, out = bash(pics, REPO_ROOT=str(fake), STAGE=str(TMP / "s2"))
ok(rc == 9 and "never-drawn.png" in out, "a name without a picture stops the bake", out)

# ── what is in them (VER-0322 S3) ───────────────────────────────────────────────
JPG = min((p for p in (REPO / "hypr/walls").rglob("*.jp*g")), key=lambda p: p.stat().st_size, default=None)
flip = bytearray(GOOD)
flip[len(flip) // 2] ^= 0xFF
damaged = {"empty": b"", "a text": b"this is no picture\n", "half a picture": GOOD[:len(GOOD) // 2], "without its last part": GOOD[:-12],
           "one wrong byte": bytes(flip), "only the first bytes": GOOD[:8]}
if JPG:
    damaged["a JPEG by another name"] = JPG.read_bytes()
for what, data in damaged.items():
    (fake / "hypr/walls/never-drawn.png").write_bytes(data)
    rc, out = bash(pics, REPO_ROOT=str(fake), STAGE=str(TMP / "s3"))
    ok(rc == 9 and "never-drawn.png" in out and "no picture" in out and not (TMP / "s3/airootfs/usr/share/backgrounds/nyxus/never-drawn.png").exists(), f"{what}: stops the bake", (rc, out))
(fake / "hypr/walls/never-drawn.png").write_bytes(GOOD)
rc, out = bash(pics, REPO_ROOT=str(fake), STAGE=str(TMP / "s4"))
ok(rc == 9 and "nyxus-login-wall.png" in out and "was not staged" in out, "whole pictures pass, and the login wall is still asked for by name", out)
if CHECK.is_file():
    judge = lambda *p: subprocess.run([str(CHECK), *map(str, p)], capture_output=True, text=True)
    tracked = subprocess.run(["git", "-C", str(REPO), "ls-files", "-z", "*.png", "*.jpg", "*.jpeg", "*.webp"], capture_output=True, text=True).stdout.split("\0")
    real = [REPO / t for t in tracked if t and (REPO / t).is_file()] or \
        [f for f in (REPO / "hypr/walls").rglob("*") if f.suffix in (".png", ".jpg", ".webp")]        # an exported copy has no list
    r = judge(*real)
    ok(r.returncode == 0 and len(real) >= 10, f"none of the {len(real)} pictures in this repo is refused", r.stdout[:600])
    if JPG:
        for what, data in (("cut", JPG.read_bytes()[:-5000]), ("without its end", JPG.read_bytes()[:-2]), ("only the first bytes", JPG.read_bytes()[:300])):
            (TMP / "x.jpg").write_bytes(data)
            ok(judge(TMP / "x.jpg").returncode == 1, f"a JPEG {what} is refused")

shutil.rmtree(TMP)
print(f"\n{bad} failed" if bad else "\nall passed")
sys.exit(1 if bad else 0)
