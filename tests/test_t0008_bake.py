#!/usr/bin/env python3
"""T-0008 (P0-7d): what the release bake needs from the tree, checked without root and without a bake.

Where it can, this runs the REAL lines of iso-builder/build-iso.sh (cut out between their own section markers) against
scratch folders with `die`/`log` stand-ins, instead of reading them: the branch-name stamping, the local channel check,
the new-account skeleton and the staged files. The bake's whole guard run is iso-builder's job (and the T-0042
bake-preflight tool's, see the T-0008 submission); this file pins each T-0008 change so it cannot slip back.
"""
import hashlib, io, os, pathlib, re, shutil, subprocess, sys, tarfile, tempfile

import yaml

REPO = pathlib.Path(__file__).resolve().parent.parent
BUILD = (REPO / "iso-builder/build-iso.sh").read_text(encoding="utf-8")
PROFILE = REPO / "iso-builder/profile"
bad = 0


def ok(cond, msg, got=""):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg + ("" if cond or got == "" else f"\n         got: {got}"))
    if not cond:
        bad += 1


def block(start, end):
    """The build's own lines from the line holding `start` up to (not including) the line holding `end`."""
    a = BUILD.index(start)
    a = BUILD.rindex("\n", 0, a) + 1
    return BUILD[a:BUILD.index(end, a)]


STUBS = 'die() { echo "DIE: $*"; exit 9; }\nlog() { echo "build-iso: $*"; }\n'


def bash(code, **env):
    e = {"PATH": "/usr/bin:/bin", "LANG": "C.UTF-8", **{k: str(v) for k, v in env.items()}}
    return subprocess.run(["bash", "-c", "set -euo pipefail\n" + STUBS + code], env=e, capture_output=True, text=True)


# ── the branch name goes into the image literally (F-D1-11) ─────────────────────
fn = re.search(r"(?m)^sed_lit\(\) \{.*\}$", BUILD)
ok(fn is not None and "sed_lit" in block("stamp() {", "# THE GUARD USED TO READ"), "stamp() passes every value through sed_lit")
for name in ("ship/main-1217", "work/opus-t0008", "a&b", "back\\slash", "x|y,z#w", "main"):
    r = bash(fn.group(0) + '\nprintf "branch: @GIT_BRANCH@\\n" | sed -e "s/@GIT_BRANCH@/$(sed_lit "$B")/g"', B=name)
    ok(r.returncode == 0 and r.stdout == f"branch: {name}\n", f"branch {name!r} is stamped as it is", r.stdout + r.stderr)

# ── the build record says whether the SOURCE matched its commit, staged changes included ──
ok("git_dirty        = ${GIT_DIRTY}" in BUILD and "diff --quiet 2>/dev/null" not in BUILD, "the record's git_dirty is read once, before the bake")
stampblk = block('GIT_COMMIT="unknown"', "# `pacman -Q x")
with tempfile.TemporaryDirectory(prefix="t0008-git-") as t:
    g = ["git", "-C", t, "-c", "user.email=t@t", "-c", "user.name=t"]
    subprocess.run(g + ["init", "-q"], check=True)
    (pathlib.Path(t) / "f").write_text("a\n")
    subprocess.run(g + ["add", "f"], check=True)
    subprocess.run(g + ["commit", "-q", "-m", "x"], check=True)

    def dirty():
        r = bash(stampblk + '\necho "dirty=$GIT_DIRTY"', REPO_ROOT=t)
        return r.stdout.strip().splitlines()[-1] if r.returncode == 0 and r.stdout.strip() else r.stdout + r.stderr

    ok(dirty() == "dirty=no", "a clean tree is recorded as clean", dirty())
    (pathlib.Path(t) / "f").write_text("b\n")
    subprocess.run(g + ["add", "f"], check=True)
    ok(dirty() == "dirty=YES", "a STAGED change is recorded as dirty (it was called clean)", dirty())
    subprocess.run(g + ["reset", "-q"], check=True)
    ok(dirty() == "dirty=YES", "an unstaged change is recorded as dirty", dirty())
with tempfile.TemporaryDirectory(prefix="t0008-nogit-") as t:
    r = bash(stampblk + '\necho "dirty=$GIT_DIRTY"', REPO_ROOT=t)
    ok(r.stdout.strip().endswith("dirty=unknown"), "no repository: the record says unknown, not clean", r.stdout + r.stderr)

# ── the local channel: the player this tree gives, and every package's sha256 (F-D5-09, F-D1-08) ──
CH = REPO / "tools/build-nyxus-channel.sh"
r = subprocess.run(["bash", str(CH), "--version-of", "nyxus-media"], capture_output=True, text=True)
ver = r.stdout.strip()
ok(r.returncode == 0 and re.fullmatch(r"\d+\.\d{8}", ver), "build-nyxus-channel.sh --version-of nyxus-media prints <commits>.<date>", r.stdout + r.stderr)
for a in ([], [""], ["nyxus-nothing"]):
    r = subprocess.run(["bash", str(CH), "--version-of", *a], capture_output=True, text=True)
    ok(r.returncode == 2, f"--version-of {a} is refused", r.returncode)
ok(re.search(r'(?m)^CHANNEL="\$\{1:-/var/tmp/nyxus-channel\}"', CH.read_text()) and "/var/tmp/nyxus-channel" in BUILD,
   "the channel builder and the build use the same default folder, /var/tmp/nyxus-channel")
chan = block("# ══ WHAT THE CHANNEL HOLDS", "# ══ THE EXEC BITS")


def channel(pkgs):
    d = pathlib.Path(tempfile.mkdtemp(prefix="t0008-ch-"))
    (d / "ch/x86_64").mkdir(parents=True)
    (d / "stage/airootfs/etc").mkdir(parents=True)
    (d / "stage/airootfs/etc/nyxus-build").write_text("stamp\n")
    for p in pkgs:
        (d / "ch/x86_64" / p).write_bytes(p.encode())
    return d


d = channel([f"nyxus-media-{ver}-1-x86_64.pkg.tar.zst", "calamares-3.4.2-2-x86_64.pkg.tar.zst", f"nyxus-media-{ver}-1-x86_64.pkg.tar.zst.sig"])
r = bash(chan, REPO_ROOT=REPO, NYXUS_CHANNEL=d / "ch", WORKDIR=d, STAGE=d / "stage")
stamp = (d / "stage/airootfs/etc/nyxus-build").read_text()
ok(r.returncode == 0 and f"nyxus-media {ver} is the version this tree gives" in r.stdout, "a channel with this tree's player passes", r.stdout + r.stderr)
ok("calamares-3.4.2-2-x86_64.pkg.tar.zst" in stamp and ".sig" not in stamp and len(re.findall(r"(?m)^  [0-9a-f]{64}  ", stamp)) == 2,
   "every channel package (not its .sig) is in the image's /etc/nyxus-build with its sha256", stamp)
ok("can be written by someone other than root" in r.stdout, "a channel folder the user can write is named in a warning", r.stdout)
shutil.rmtree(d)
d = channel(["nyxus-media-1.20200101-1-x86_64.pkg.tar.zst"])
r = bash(chan, REPO_ROOT=REPO, NYXUS_CHANNEL=d / "ch", WORKDIR=d, STAGE=d / "stage")
ok(r.returncode == 9 and "built from other source" in r.stdout and "nyxus-media-1.20200101" in r.stdout + r.stderr,
   "a channel whose player is another version stops the bake, by name", r.stdout + r.stderr)
shutil.rmtree(d)

# ── every ELF file a channel package installs must load in the built image (T-0008 Phase B) ──
# The eef728b0 bake verified and signed, and its installer could not start: the channel's calamares was built
# against libkpmcore.so.13 and the image had .so.14. These run the guard's own lines; `chroot` answers the way
# ldd answers inside an image, decided by a marker in the file (each file starts with a real ELF header).
link = block("# ══ THE LOCAL CHANNEL'S PROGRAMS MUST LINK", "# ══ THE INSTALLER'S FILESYSTEM NAMES")
LDD = r"""
chroot() {
  [[ $# -eq 5 && "$2 $3 $4" == "/usr/bin/env -i /usr/bin/ldd" && -f "$1$5" ]] || { echo "unexpected: chroot $*"; return 99; }
  if grep -q STATIC_ELF "$1$5"; then printf '\tnot a dynamic executable\n'; return 1; fi
  if grep -q LDD_CRASH "$1$5"; then printf 'ldd: exited with unknown exit code (139)\n'; return 1; fi
  printf '\tlinux-vdso.so.1 (0x00007ffc00000000)\n'
  if grep -q NEEDS_KPMCORE13 "$1$5"; then printf '\tlibkpmcore.so.13 => not found\n'; fi
  printf '\tlibc.so.6 => /usr/lib/libc.so.6 (0x00007f0000000000)\n'
}
"""
ELF = pathlib.Path("/usr/bin/true").read_bytes()


def linkcase(pkgs, channel_dir=True):
    """pkgs: {package file: {path: bytes (in the package and the image) | None (packaged, not in the image) | "dir" | "link"}}"""
    d = pathlib.Path(tempfile.mkdtemp(prefix="t0008-ln-"))
    (d / "ch/x86_64").mkdir(parents=True)
    air = d / "air"
    for name, files in pkgs.items():
        with tarfile.open(d / "ch/x86_64" / name, "w:gz") as tf:
            for path, data in {".PKGINFO": b"pkgname = x\n", **files}.items():
                ti = tarfile.TarInfo(path)
                if data == "dir":
                    ti.type = tarfile.DIRTYPE
                    tf.addfile(ti)
                    (air / path).mkdir(parents=True, exist_ok=True)
                    continue
                if data == "link":
                    ti.type, ti.linkname = tarfile.SYMTYPE, "wlogout"
                    tf.addfile(ti)
                    (air / path).parent.mkdir(parents=True, exist_ok=True)
                    (air / path).symlink_to("wlogout")
                    continue
                blob = data if isinstance(data, bytes) else b"x"
                ti.size = len(blob)
                tf.addfile(ti, io.BytesIO(blob))
                if data is not None and not path.startswith("."):
                    (air / path).parent.mkdir(parents=True, exist_ok=True)
                    (air / path).write_bytes(blob)
        (d / "ch/x86_64" / (name + ".sig")).write_bytes(b"not an archive: the guard must not list a signature")
    r = bash(LDD + link, NYXUS_CHANNEL=d / ("ch" if channel_dir else "nowhere"), _AIROOTFS=air)
    shutil.rmtree(d)
    return r


WL = {"wlogout-1.2.2-0-x86_64.pkg.tar.gz": {"usr/bin/": "dir", "usr/bin/wlogout": ELF, "usr/bin/wlogout-static": ELF + b"STATIC_ELF",
                                           "usr/bin/wl": "link", "usr/share/wlogout/layout": b"{ text }\n", "usr/share/doc/wlogout/README": None}}
r = linkcase(WL)
ok(r.returncode == 0 and "local channel: all 2 ELF files of its packages resolve in the built image" in r.stdout,
   "a channel whose programs all load passes (static ELF counted, link, text, unpacked file and .sig skipped)", r.stdout + r.stderr)
r = linkcase({**WL, "calamares-3.4.2-2-x86_64.pkg.tar.gz": {"usr/bin/calamares": ELF + b"NEEDS_KPMCORE13", "usr/lib/libcalamares.so.3.4.2": ELF}})
ok(r.returncode == 9 and "DIE: a local channel package cannot load in the built image" in r.stdout
   and "/usr/bin/calamares (calamares-3.4.2-2-x86_64.pkg.tar.gz):\n\tlibkpmcore.so.13 => not found" in r.stderr
   and "libcalamares.so.3.4.2" not in r.stderr,
   "the eef728b0 installer (a library the image does not have) stops the bake, naming the file, its package and the library", r.stdout + r.stderr)
r = linkcase({**WL, "nyxus-media-1-1-x86_64.pkg.tar.gz": {"usr/bin/nyxus-media": ELF + b"LDD_CRASH"}})
ok(r.returncode == 9 and "/usr/bin/nyxus-media: ldd failed: ldd: exited with unknown exit code (139)" in r.stderr,
   "a program ldd cannot read stops the bake too", r.stdout + r.stderr)
r = linkcase({"wlogout-1.2.2-0-x86_64.pkg.tar.gz": {"usr/bin/wlogout": None}})
ok(r.returncode == 9 and "checked nothing" in r.stdout, "a check that found no program to check stops the bake instead of passing", r.stdout + r.stderr)
r = linkcase(WL, channel_dir=False)
ok(r.returncode == 9 and "the channel link check could not run" in r.stdout, "no channel folder stops the bake instead of passing", r.stdout + r.stderr)
ok(BUILD.index("# ══ THE LOCAL CHANNEL'S PROGRAMS MUST LINK") > BUILD.index("pinned Hyprland 0.56.2: every ELF resolves"),
   "the channel check runs on the built airootfs, after the pinned Hyprland check")

# ── the channel's packages win over Arch's: it goes ahead of [core] (T-0008 Phase B) ──
chan = BUILD[BUILD.index('NYXUS_CHANNEL="${NYXUS_CHANNEL:-/var/tmp/nyxus-channel}"'):BUILD.index("# Fail here, by name")]
with tempfile.TemporaryDirectory(prefix="t0008-co-") as t:
    t = pathlib.Path(t)
    (t / "ch/x86_64").mkdir(parents=True)
    (t / "ch/x86_64/nyxus-channel.db.tar.gz").write_bytes(b"")
    (t / "stage").mkdir()
    conf = t / "stage/pacman.conf"
    conf.write_text((PROFILE / "pacman.conf").read_text())
    runs = [bash(chan, NYXUS_CHANNEL=t / "ch", STAGE=t / "stage") for _ in range(2)]
    text = conf.read_text()
    heads = re.findall(r"(?m)^\[([a-z-]+)\]$", text)
    ok(all(r.returncode == 0 for r in runs) and heads[:3] == ["options", "nyxus-channel", "core"] and heads.count("nyxus-channel") == 1,
       "the staged pacman.conf lists the local channel right after [options], ahead of [core], once even if the step runs twice",
       [r.stdout + r.stderr for r in runs] + [heads])
    ok(f"[nyxus-channel]\nSigLevel = Optional TrustAll\nServer = file://{t}/ch/$arch\n" in text, "the channel section points at the channel folder", text[-400:])
    conf.write_text((PROFILE / "pacman.conf").read_text() + "\n[nyxus-channel]\nServer = file:///elsewhere/$arch\n")
    r = bash(chan, NYXUS_CHANNEL=t / "ch", STAGE=t / "stage")
    ok(r.returncode == 9 and "the local channel is not the first repo in the staged pacman.conf (first: [core])" in r.stdout,
       "a channel section already sitting after [core] stops the bake (Arch's kpmcore would win)", r.stdout + r.stderr)
    conf.write_text("[options]\n[core]\nInclude = /etc/pacman.d/mirrorlist\n")
    r = bash(chan, NYXUS_CHANNEL=t / "none", STAGE=t / "stage")
    ok(r.returncode == 0 and "no local channel at" in r.stdout and conf.read_text() == "[options]\n[core]\nInclude = /etc/pacman.d/mirrorlist\n",
       "no channel: the staged pacman.conf is left alone", r.stdout + r.stderr)

# ── Calamares expands $word itself: an installer command uses no shell variable (T-0008 Phase B) ──
varg = block("# ── NO SHELL VARIABLES IN AN INSTALLER COMMAND", "# ══ THE INSTALLER'S PACKAGE")
MODS = PROFILE / "airootfs/etc/calamares/modules"


def varcase(files):
    with tempfile.TemporaryDirectory(prefix="t0008-cv-") as t:
        mods = pathlib.Path(t) / "etc/calamares/modules"
        mods.mkdir(parents=True)
        for name, text in files.items():
            (mods / name).write_text(text)
        return bash(varg, ROOT=t)


r = varcase({p.name: p.read_text() for p in MODS.glob("shellprocess*.conf")})
ok(r.returncode == 0 and "no shellprocess command uses a name Calamares does not define" in r.stdout
   and len(list(MODS.glob("shellprocess*.conf"))) >= 5, "every shellprocess command in the profile uses only names Calamares defines", r.stdout + r.stderr)
r = varcase({"shellprocess.conf": """---
dontChroot: false
script:
  - command: "bash -c '/usr/local/bin/nyxus-hwsetup; rc=$?; [ $rc = 0 ] || echo rc=${rc}; true'"
  - "cp $ROOT/a ${ROOT}/b; echo $USER $LANG ${gs[username]} $$ $$rc $? $(date) ${}"
  - command: |
      bash -c 'true
      # a block-scalar line is command text, not a comment: $1
      exit 0'
environment:
  - "HOME=$HOME"
"""})
names = re.findall(r"^shellprocess\.conf: \$(\S+) in:", r.stderr, re.M)
ok(r.returncode == 9 and "a Calamares shellprocess command uses a name Calamares does not define" in r.stdout and names == ["rc", "rc", "1", "HOME"],
   "the 2026-12-19 failure ($rc, ${rc}), a positional $1 on a '#' line of a block scalar and an environment $HOME stop the bake; "
   "ROOT, USER, LANG, gs[...], $$, the escaped $$rc, $?, $(...) and ${} pass", r.stdout + r.stderr)
r = varcase({"shellprocess.conf": "script: [\n"})
ok(r.returncode == 9 and "cannot be read as YAML" in r.stderr, "a config Calamares could not read stops the bake too", r.stdout + r.stderr)
init = yaml.safe_load((MODS / "shellprocess_initramfs.conf").read_text())
hw = [c["command"] for c in init["script"] if isinstance(c, dict) and "nyxus-hwsetup" in c.get("command", "")]
ok(len(hw) == 1, "one nyxus-hwsetup step at install time")
with tempfile.TemporaryDirectory(prefix="t0008-hw-") as t:
    for rc, said in ((0, ""), (10, ""), (3, "nyxus-hwsetup rc=3")):
        stub = pathlib.Path(t) / f"hw{rc}"
        stub.write_text(f"#!/bin/sh\nexit {rc}\n")
        stub.chmod(0o755)
        r = subprocess.run(["/bin/sh", "-c", hw[0].replace("/usr/local/bin/nyxus-hwsetup", str(stub))], capture_output=True, text=True)
        ok(r.returncode == 0 and r.stdout.strip() == said,
           f"nyxus-hwsetup exit {rc}: the install goes on and the log says {said or 'nothing'}", (r.returncode, r.stdout, r.stderr))

# ── the installer's kpmcore names filesystems the way Calamares 3.4 compares them (T-0008 Phase B) ──
kpmg = block("# ══ THE INSTALLER'S FILESYSTEM NAMES", "# ══ THE LOGIN SCREEN'S PICTURES")
for ver, want_rc, want in (("26.08.3-1", 0, "installer: kpmcore 26.08.3 names filesystems the way Calamares 3.4 compares them"),
                           ("26.12.0-1", 9, "DIE: the image has kpmcore 26.12.0, whose filesystem ids"),
                           ("27.04.1-1", 9, "DIE: the image has kpmcore 27.04.1, whose filesystem ids"),
                           ("", 9, "DIE: kpmcore is not in the built image")):
    stub = ('pacman() { [[ "$*" == "--dbpath /air/var/lib/pacman -Q kpmcore" ]] || { echo "unexpected: pacman $*"; return 99; }; '
            + (f'echo "kpmcore {ver}"; }}\n' if ver else 'echo "error: package \'kpmcore\' was not found" >&2; return 1; }\n'))
    r = bash(stub + kpmg, _AIROOTFS="/air", NYXUS_CHANNEL="/var/tmp/nyxus-channel")
    ok(r.returncode == want_rc and want in r.stdout and "unexpected" not in r.stdout
       and (want_rc == 0 or not ver or "kpmcore-26.08.3-1 package and its .sig" in r.stdout),
       f"kpmcore {ver or 'missing'} in the built image: " + ("passes" if want_rc == 0 else "stops the bake, saying what to put back"), r.stdout + r.stderr)
ok(BUILD.index("# ══ THE INSTALLER'S FILESYSTEM NAMES") > BUILD.index("# ══ THE LOCAL CHANNEL'S PROGRAMS MUST LINK"),
   "the kpmcore check reads the built airootfs, after the channel link check")

# ── the login screen's pictures decode in the image we built: qt6-imageformats (T-0008 Phase B) ──
# Measured: without libqwebp.so the installed greeter never showed its card (it waits for earth.webp), so no sign-in.
picg = block("# ══ THE LOGIN SCREEN'S PICTURES", "# ══ PUBLISHING")


def piccase(files, plugins, greeter=True):
    with tempfile.TemporaryDirectory() as t:
        air = pathlib.Path(t) / "air"
        (air / "etc/skel").mkdir(parents=True)
        (air / "usr/share/nyxus/quickshell").mkdir(parents=True)
        if greeter:
            (air / "usr/share/nyxus-greeter").mkdir(parents=True)
        for f in files:
            (air / f).parent.mkdir(parents=True, exist_ok=True)
            (air / f).write_bytes(b"x")
        (air / "usr/lib/qt6/plugins/imageformats").mkdir(parents=True)
        for p in plugins:
            (air / "usr/lib/qt6/plugins/imageformats" / p).write_bytes(b"x")
        return bash(picg, _AIROOTFS=air)


EARTHS = ["usr/share/nyxus-greeter/earth.webp", "usr/share/nyxus-greeter/stars.png",
          "usr/share/nyxus/quickshell/greeter/earth.webp"]
r = piccase(EARTHS, ["libqgif.so", "libqjpeg.so", "libqsvg.so"])
ok(r.returncode == 9 and "DIE: the image ships pictures Qt cannot decode without qt6-imageformats" in r.stdout
   and "/usr/share/nyxus-greeter/earth.webp needs libqwebp.so" in r.stderr
   and "/usr/share/nyxus/quickshell/greeter/earth.webp needs libqwebp.so" in r.stderr and "stars.png" not in r.stderr,
   "the greeter's earth.webp without Qt's WebP decoder stops the bake, naming each picture", r.stdout + r.stderr)
r = piccase(EARTHS, ["libqgif.so", "libqjpeg.so", "libqwebp.so"])
ok(r.returncode == 0 and "login screen: 2 WebP/TIFF/TGA/ICNS/WBMP picture(s)" in r.stdout and r.stderr == "",
   "with libqwebp.so in the image the same pictures pass", r.stdout + r.stderr)
r = piccase(["etc/skel/Pictures/Scan.TIFF", "usr/share/nyxus-greeter/earth.webp"], ["libqwebp.so"])
ok(r.returncode == 9 and "/etc/skel/Pictures/Scan.TIFF needs libqtiff.so" in r.stderr and "earth.webp" not in r.stderr,
   "an upper-case .TIFF needs the TIFF decoder", r.stdout + r.stderr)
r = piccase(["usr/share/nyxus-greeter/a.png", "etc/skel/b.jpg", "etc/skel/c.svg", "etc/skel/d.gif"], [])
ok(r.returncode == 0 and "login screen: 0 WebP/TIFF/TGA/ICNS/WBMP picture(s)" in r.stdout,
   "pictures qt6-base and qt6-svg read need no extra decoder", r.stdout + r.stderr)
r = piccase(["etc/skel/x.webp"], ["libqwebp.so"], greeter=False)
ok(r.returncode == 9 and "the login screen's picture check could not run" in r.stdout,
   "an image without the greeter's folder stops the bake instead of passing", r.stdout + r.stderr)
PKGS = (REPO / "iso-builder/packages.x86_64").read_text(encoding="utf-8")
ok(re.search(r"(?m)^qt6-imageformats$", PKGS) is not None, "packages.x86_64 installs qt6-imageformats")
GREETER = (REPO / "quickshell/greeter/Greeter.qml").read_text(encoding="utf-8")
ok((REPO / "quickshell/greeter/earth.webp").is_file() and 'Qt.resolvedUrl("earth.webp")' in GREETER
   and re.search(r"go:.*earth\.status === Image\.Ready", GREETER) is not None,
   "the greeter ships earth.webp and its card waits for it (what this guard protects)")
ok(BUILD.index("# ══ THE INSTALLER'S FILESYSTEM NAMES") < BUILD.index("# ══ THE LOGIN SCREEN'S PICTURES") < BUILD.index("# ══ PUBLISHING"),
   "the picture check reads the built airootfs, before anything is published")

# ── the channel builder indexes a channel that holds a signed package (T-0008 Phase B) ──
CHB = (REPO / "tools/build-nyxus-channel.sh").read_text()
a = CHB.index('log "indexing the channel"')
index = CHB[a:CHB.index('|| die "repo-add failed"\n', a) + len('|| die "repo-add failed"\n')]
with tempfile.TemporaryDirectory(prefix="t0008-ix-") as t:
    t = pathlib.Path(t)
    for name, ver in (("calamares", "3.4.2-2"), ("kpmcore", "26.08.3-1"), ("wlogout", "1.2.2-0")):
        with tarfile.open(t / f"{name}-{ver}-x86_64.pkg.tar.gz", "w:gz") as tf:
            info = f"pkgname = {name}\npkgbase = {name}\npkgver = {ver}\npkgdesc = test\narch = x86_64\nsize = 1\n".encode()
            ti = tarfile.TarInfo(".PKGINFO")
            ti.size = len(info)
            tf.addfile(ti, io.BytesIO(info))
    (t / "kpmcore-26.08.3-1-x86_64.pkg.tar.gz.sig").write_bytes(b"\x89\x01\x33binary detached signature")
    r = bash(index, ARCHDIR=t, DBNAME="nyxus-channel")
    db = subprocess.run(["bsdtar", "-xOf", str(t / "nyxus-channel.db.tar.gz")], capture_output=True, text=True).stdout if r.returncode == 0 else ""
    names = re.findall(r"%NAME%\n(\S+)", db)
    ok(r.returncode == 0 and sorted(names) == ["calamares", "kpmcore", "wlogout"],
       "a channel holding kpmcore and its .sig is indexed (the signature is not handed to repo-add as a package)", (r.stdout + r.stderr, names))
    ok(re.search(r"%NAME%\nkpmcore\n(?:.*\n)*?%PGPSIG%\n\S+", db) is not None and db.count("%PGPSIG%") == 1,
       "kpmcore's signature is in the channel database, so pacstrap checks it; the unsigned packages carry none", db[:300])
ok(CHB.count("repo-add --include-sigs ") == 2 and "repo-add \"" not in CHB, "both repo-add calls include the signatures beside the packages")

# ── the channel chroot root is 755 so makechrootpkg -U nyxbuild can traverse it (T-0323) ──
ch_mk = CHB.index('CHROOT="$(mktemp -d ')
ch_end = CHB.index("cleanup() {", ch_mk)
ch_init = CHB[ch_mk:ch_end]
ok(re.search(r'(?m)^chmod 755 "\$\{CHROOT\}"\s*$', ch_init) is not None,
   "build-nyxus-channel.sh opens CHROOT to 755 right after mktemp -d (so nyxbuild can read CHROOT/build/etc/makepkg.conf)")
with tempfile.TemporaryDirectory(prefix="t0323-chroot-") as t:
    r = bash(ch_init + '\nstat -c "%a" "${CHROOT}"\nrm -rf -- "${CHROOT}"\n', TMPDIR=t)
    ok(r.returncode == 0 and r.stdout.strip() == "755",
       "the channel builder's CHROOT directory actually gets mode 755 at runtime (not mktemp -d's 700)", r.stdout + r.stderr)

# ── a new account (F-D5-11, F-D2-03, F-D4-01, F-D6-06) and the staged files (F-D3-16, F-D1-06, F-D3-15) ──
stage_code = block("# ══ A NEW ACCOUNT STARTS THE WAY", 'if [[ -d "${REPO_ROOT}/systemd/user" ]]')
with tempfile.TemporaryDirectory(prefix="t0008-st-") as t:
    st = pathlib.Path(t)
    r = bash(stage_code, REPO_ROOT=REPO, STAGE=st)
    a = st / "airootfs"
    ok(r.returncode == 0, "the staging lines run", r.stdout + r.stderr)
    for f in ("org.kde.kdeconnect.daemon.desktop", "blueman.desktop", "nm-applet.desktop"):
        p = a / "etc/skel/.config/autostart" / f
        ok(p.is_file() and "Hidden=true" in p.read_text().splitlines(), f"a new account does not autostart {f}")
    svc = a / "etc/skel/.local/share/dbus-1/services/org.knopwob.dunst.service"
    ok(svc.is_file() and "Name=org.freedesktop.Notifications" in svc.read_text() and "Exec=/usr/local/bin/nyxus-notify-activate" in svc.read_text()
       and (REPO / "bin/nyxus-notify-activate").is_file(), "a notification before the shell is up waits for it (dunst's name, nyxus-notify-activate)")
    loc = a / "usr/local/lib/nyxus/nyxus_location.py"
    ok(loc.is_file() and loc.read_bytes() == (REPO / "quickshell/nyxus_location.py").read_bytes() and "/usr/local/lib/nyxus" in (REPO / "bin/nyxus-autotz").read_text(),
       "the location helper is where nyxus-autotz (root) loads it")
    ok((a / "etc/plymouth/plymouthd.conf").read_text() == "[Daemon]\nTheme=nyxus-earth\n"
       and (a / "usr/share/plymouth/themes/nyxus-earth/nyxus-earth.plymouth").is_file(), "the Nyxus Earth boot animation is staged and named")
    pol = sorted(p.name for p in (a / "etc/chromium/policies/managed").iterdir())
    ok(pol == sorted(p.name for p in (REPO / "chromium/policies").glob("*.json")) and len(pol) == 4, "the browser's four managed policies are staged", pol)
    ok((a / "usr/share/nyxus/chromium-theme/manifest.json").is_file() and (a / "usr/share/nyxus/chromium-newtab/manifest.json").is_file()
       and "/usr/share/nyxus/chromium-theme" in (REPO / "quickshell/browser-io.py").read_text(), "the Nyxus theme and new tab page are where the browser helper looks")
ok("{i18n/loader,tests,archive}" in (REPO / "packaging/nyxus-shell/PKGBUILD").read_text() and "for _d in tests archive" in BUILD,
   "quickshell/tests and quickshell/archive do not reach the image or the package (tests/test_t0159_system_desktop.py looks)")
ok("41_nyxus_text" not in re.sub(r"(?m)^\s*#.*$", "", BUILD), "the text-boot GRUB entry, which cannot start an encrypted install, is not staged")

# ── pacman: [nyxus] first, package files signed, the key made at first boot (F-D5-02) ──
conf = (PROFILE / "airootfs/etc/pacman.conf").read_text()
heads = re.findall(r"(?m)^#?\[([a-z-]+)\]$", conf)
ok(heads[:4] == ["options", "nyxus", "nyxus-testing", "core"], "[nyxus] and [nyxus-testing] come before [core] and [extra]", heads)
ok(all(re.search(r"(?m)^LocalFileSigLevel = Required$", f.read_text()) for f in (PROFILE / "pacman.conf", PROFILE / "airootfs/etc/pacman.conf")),
   "LocalFileSigLevel = Required in both pacman.conf files")
if shutil.which("pacman-conf"):
    with tempfile.TemporaryDirectory() as t:
        c = pathlib.Path(t) / "pacman.conf"
        c.write_text(conf)
        on = block("    sed -i -e 's|^#\\[nyxus\\]$|[nyxus]|'", "    grep -q '^\\[nyxus\\]$'")
        r = bash(on.replace("${STAGE}/airootfs/etc/pacman.conf", str(c)), NYXUS_CHANNEL_SERVER="https://example.invalid/nyxus/$arch")
        repos = subprocess.run(["pacman-conf", "--config", str(c), "--repo-list"], capture_output=True, text=True).stdout.split()
        ok(r.returncode == 0 and repos == ["nyxus", "core", "extra", "multilib"], "with the channel switched on, pacman asks [nyxus] first", repos)
fb = PROFILE / "airootfs/etc/nyxus-firstboot.d/07-pkgsign.sh"
src = fb.read_text()
mode = subprocess.run(["git", "-C", str(REPO), "ls-files", "-s", str(fb)], capture_output=True, text=True).stdout.split()[:1]
ok(mode in (["100755"], []) and os.access(fb, os.X_OK) and subprocess.run(["bash", "-n", str(fb)]).returncode == 0,
   "first boot's signing-key step is an executable shell script")
ok("/run/archiso" in src and "nyxus-pkgsign\" init" not in src and '"${TOOL}" init' in src and "pacman-key --add" in src and "pacman-key --lsign-key" in src
   and "runuser -u" in src and "2>/dev/null" not in src, "it makes each account's key as that account and has pacman trust it; not on the live USB")

# ── the installer says when the security baseline failed (F-D5-03) ─────────────
sp = yaml.safe_load((PROFILE / "airootfs/etc/calamares/modules/shellprocess.conf").read_text())
cmd = [c["command"] for c in sp["script"] if isinstance(c, dict) and "nyxus-secure apply" in c.get("command", "")]
ok(len(cmd) == 1, "one firewall/AppArmor baseline step")
with tempfile.TemporaryDirectory() as t:
    t = pathlib.Path(t)
    for name, rc in (("fail", 7), ("ok", 0)):
        (t / name).write_text(f"#!/bin/bash\nexit {rc}\n")
        (t / name).chmod(0o755)
    for name in ("fail", "ok"):
        c = cmd[0].replace("/usr/local/bin/nyxus-secure", str(t / name)).replace("/var/lib/nyxus", str(t / "state"))
        r = subprocess.run(["bash", "-c", c], capture_output=True, text=True)
        m = t / "state/security-baseline-failed"
        if name == "fail":
            ok(r.returncode == 0 and m.is_file() and "exit=7" in m.read_text(), "a failed baseline leaves a marker and the install goes on", r.stdout + r.stderr)
        else:
            ok(r.returncode == 0 and not m.exists(), "a baseline that works clears an old marker")

# ── the bake's guard stops of the T-0042 audit (F-D1-01, -02, -03) ─────────────
ok((REPO / "bin/nyxus-hwcaps").read_bytes() == (PROFILE / "airootfs/usr/local/bin/nyxus-hwcaps").read_bytes(), "the profile's nyxus-hwcaps is bin/nyxus-hwcaps")
de = (REPO / "applications/nyxus-launcher.desktop").read_text()
ok("Exec=nyxus-launcher\n" in de and "TryExec=nyxus-launcher\n" in de and (REPO / "bin/nyxus-launcher").is_file(), "the launcher entry runs the staged bin/ door, not qs")
ok(not re.search(r"/opt/nyxus/\w+\.py", (PROFILE / "airootfs/etc/nyxus-firstboot.d/04-welcome.sh").read_text()), "04-welcome.sh names no retired payload path")

# ── test runs leave the login screen's look alone (PRP-0102) ──────────────────
rt = (REPO / "scripts/run-tests.sh").read_text()
ok('NYXUS_LOOK_SOCK="$xdir/no-nyxus-look.sock"' in rt and 'NYXUS_LOOK_FILE="$home/no-look-state/look"' in rt, "run-tests.sh points the look socket and file at nothing")
wrap = re.search(r"printf '#!/bin/sh\\nNYXUS_LOOK_SOCK=.*\n.*> \"\$BASE/trip/nyxus-publish-look\"; chmod \+x \"\$BASE/trip/nyxus-publish-look\"", rt)
ok(wrap is not None, "run-tests.sh puts a nyxus-publish-look on PATH that points the socket and file at nothing, whatever env a test builds")
if wrap:
    with tempfile.TemporaryDirectory(prefix="t0008-pl-") as t:
        (pathlib.Path(t) / "trip").mkdir()
        r = bash('BASE="$T"; ROOT="$R"\n' + wrap.group(0) + '\nNYXUS_LOOK_SOCK=/run/nyxus-look.sock NYXUS_LOOK_FILE=/var/lib/nyxus/look sh -n "$BASE/trip/nyxus-publish-look" && '
                 'grep -c "no-look-state/look\\|no-nyxus-look.sock" "$BASE/trip/nyxus-publish-look"', T=t, R=REPO)
        ok(r.returncode == 0 and r.stdout.strip() == "1", "the stand-in is valid sh and overrides both (the caller's own values lose)", r.stdout + r.stderr)
for f in ("tests/test_t0050_live.py", "tests/test_p1t8_bar_live_stage.py", "tests/test_bar_swirl_t0057.py", "tests/test_t0049_d3_live.py", "tests/test_p1_live_reset.py"):
    s = (REPO / f).read_text()
    ok('"NYXUS_LOOK_SOCK": str(work / "no-look.sock")' in s and '"NYXUS_LOOK_FILE": str(work / "no-look-state" / "look")' in s, f"{f}: the headless shell cannot reach the look helper")


# ── the pinned Hyprland brings the libraries Arch has moved on from (T-0062) ────
# The 2026-12-20 bake stopped after 15 minutes: Arch had moved libdisplay-info to .so.4 and the pin needs .so.3. The
# build's own check needs a built image; this holds what can be held in the tree.
PIN = REPO / "opt/hyprland-0.56.2"
listed = dict(reversed(ln.split("  ", 1)) for ln in (PIN / "SHA256SUMS").read_text().splitlines())
real = {str(f.relative_to(PIN)): f for d in ("bin", "lib") for f in (PIN / d).iterdir() if not f.is_symlink()}
ok(listed.keys() == real.keys(), "SHA256SUMS lists every pinned program and library, and nothing else", listed.keys() ^ real.keys())
ok(all(hashlib.sha256(f.read_bytes()).hexdigest() == listed.get(n) for n, f in real.items()), "every pinned file has its recorded sha256")
links = [f for f in (PIN / "lib").iterdir() if f.is_symlink()]
ok(all("/" not in os.readlink(f) and f.is_file() for f in links), "every link in the pin's lib/ leads to a file beside it", links)
if shutil.which("readelf"):
    dyn = {n: subprocess.run(["readelf", "-dW", str(f)], capture_output=True, text=True, env={"PATH": "/usr/bin", "LC_ALL": "C"}).stdout for n, f in real.items()}
    sonames = {n: re.findall(r"\(SONAME\).*\[(.+)\]", d) for n, d in dyn.items() if n.startswith("lib/")}
    ok(all(v and (PIN / "lib" / v[0]).is_file() for v in sonames.values()), "every bundled library can be found by the name programs ask for", sonames)
    needed = {x for d in dyn.values() for x in re.findall(r"\(NEEDED\).*\[(.+)\]", d)}
    gone = {"libdisplay-info.so.3", "libjxl.so.0.12"}    # Arch ships .so.4 and .so.0.13
    ok(gone <= needed and all((PIN / "lib" / g).is_file() for g in gone), "the libraries the pin needs and Arch no longer ships are bundled", gone - needed)
else:
    print("  note no readelf (binutils): the pin's library names were not checked")
ok("The libdisplay-info Contributors" in (REPO / "LICENSE").read_text(), "the bundled libdisplay-info has its MIT notice in LICENSE")

print("\ntest_t0008_bake: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
