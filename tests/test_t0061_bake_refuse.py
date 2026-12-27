#!/usr/bin/env python3
"""T-0061: the image build still refuses an image that holds something of the person baking it, now that no name is written
in the build. iso-builder/bake-refuse.sh works out who is baking; this proves that it finds what it should.

A guard that looks for nothing passes everything, so most checks here come in pairs: a staged root with one thing planted
is refused, for the reason planted, and the same root without it (or with a near miss) passes.

  1. Plants, with a made-up account and host name: home folder in a text file, in a compiled file and as a link target; an
     entry in passwd, group, sysusers.d; a group member; greetd's user; etc/hostname; a word of a private list.
  2. The same for whoever runs this test: nothing is passed in, the guard has to work the account and host out itself.
  3. What must stop the bake instead of passing: no account could be worked out, a list that cannot be read or has a bad
     line, an account name it cannot search for, a part of the root it cannot read.
  4. The tree's own airootfs passes, and the real lines of build-iso.sh stop the bake on a plant and go on without one.
  5. customize_airootfs.sh's two rules that need no name. mkarchiso runs that script inside the image.
  6. tools/bake-iso-container.sh hands the account, the host name and the private list into its container, where the guard
     could not work them out. (podman, id and chown are stand-ins here: no container is started.)

No root, no network; everything planted is in a temporary folder. Exit 0 = all pass.
"""
from __future__ import annotations

import os
import pwd
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
GUARD = REPO / "iso-builder" / "bake-refuse.sh"
BUILD = (REPO / "iso-builder" / "build-iso.sh").read_text(encoding="utf-8")
PROFILE = REPO / "iso-builder" / "profile" / "airootfs"
BAKER, HOST = "zzbaker", "zz-bakebox"
PASS = FAIL = 0


def check(ok: bool, what: str, detail: object = "") -> None:
    global PASS, FAIL
    if ok:
        PASS += 1
        print(f"  ok   {what}")
    else:
        FAIL += 1
        print(f"FAIL {what}" + (f"\n       {detail}" if detail != "" else ""))


def bash(code: str, *args: object, env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    base = {"PATH": "/usr/bin:/bin", "LANG": "C.UTF-8", "TMPDIR": tempfile.gettempdir()}
    return subprocess.run(["bash", "-c", "set -euo pipefail\n" + code, "bash", *map(str, args)],
                          env={**base, **(env or {})}, capture_output=True, text=True, timeout=120)


def scan(root: Path, tree: Path, stub: str = "", **env: str) -> subprocess.CompletedProcess[str]:
    return bash(f'. "$1"\n{stub}\nnyx_bake_refuse_scan "$2" "$3"', GUARD, root, tree, env=env)


def clean_root(base: Path, name: str) -> Path:
    """A small staged root with the files the guard reads, as the image has them."""
    root = base / name
    for rel, text in {
        "etc/hostname": "suxyn\n",
        "etc/passwd": "root:x:0:0::/root:/bin/bash\nnyx:x:1000:1000::/home/nyx:/bin/bash\n",
        "etc/group": "root:x:0:root\nwheel:x:998:nyx\n",
        "etc/greetd/config.toml": '[default_session]\nuser = "greeter"\n[initial_session]\nuser = "nyx"\n',
        "etc/sysusers.d/nyxus-live.conf": 'u nyx 1000 "Nyxus live user" /home/nyx /usr/bin/bash\nm nyx wheel\n',
        "usr/local/bin/tool": "#!/bin/sh\necho /home/nyx/.config\n",
    }.items():
        p = root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8")
    return root


def main() -> int:
    tmp = Path(tempfile.mkdtemp(prefix="t0061-"))
    try:
        run_all(tmp)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    print(f"test_t0061_bake_refuse: {'PASS' if not FAIL else f'FAIL ({FAIL})'} ({PASS} ok)")
    return 1 if FAIL else 0


def run_all(tmp: Path) -> None:
    tree = tmp / "tree"
    tree.mkdir()
    who = {"SUDO_USER": BAKER, "USER": "root", "LOGNAME": "root", "NYX_BAKE_HOST": HOST}
    words = tmp / "refuse.list"
    words.write_text("# private\nZzfamily\nZz Lake Town   # where\n", encoding="utf-8")
    listed = {**who, "NYX_BAKE_REFUSE_FILE": str(words)}

    r = scan(clean_root(tmp, "clean"), tree, **listed)
    check(r.returncode == 0 and r.stdout == "" and r.stderr == "", "a staged root with nothing of the baker passes, and says nothing", r)

    # 1. One plant at a time. (path, text, how, what the guard must say, env)
    n = 0

    def case(what: str, rel: str, text: str | bytes, want: str | None, env: dict[str, str], append: bool = False) -> None:
        nonlocal n
        n += 1
        root = clean_root(tmp, f"case{n}")
        p = root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        data = text if isinstance(text, bytes) else text.encode()
        p.write_bytes((p.read_bytes() if append else b"") + data)
        run = scan(root, tree, **env)
        if want is None:
            check(run.returncode == 0 and run.stdout == "", f"passes: {what}", run)
        else:
            check(run.returncode == 1 and run.stdout.strip().splitlines() == [want], f"refused: {what}", run)

    home = "holds a path into the home folder of a baking account"
    case("/home/<baker>/… in a text file outside the folders the old guard read", "usr/share/x/notes.conf", f"dir=/home/{BAKER}/Nyxus\n", f"usr/share/x/notes.conf {home}", who)
    case("/home/<baker> at the end of a line", "etc/x.conf", f"dir=/home/{BAKER}\n", f"etc/x.conf {home}", who)
    case("/home/<baker>/… inside a compiled file", "usr/bin/prog", b"\x7fELF\0\0" + f"/home/{BAKER}/src/main.c".encode() + b"\0\xff", f"usr/bin/prog {home}", who)
    case("the same after a byte that is not UTF-8", "etc/latin.conf", b"caf\xe9 " + f"/home/{BAKER}/x\n".encode(), f"etc/latin.conf {home}", who)
    case("another account whose name only begins the same", "etc/x.conf", f"dir=/home/{BAKER}2/x /home/{BAKER}-old/y\n", None, who)
    case("the baker's entry in etc/passwd", "etc/passwd", f"{BAKER}:x:1000:1000::/srv:/bin/bash\n", "etc/passwd has an entry for a baking account", who, True)
    case("the baker's entry in etc/shadow", "etc/shadow", f"{BAKER}:!*:20000::::::\n", "etc/shadow has an entry for a baking account", who)
    case("the baker's group in etc/group", "etc/group", f"{BAKER}:x:1000:\n", "etc/group has an entry for a baking account", who, True)
    case("the baker as a member of a group", "etc/group", f"video:x:985:nyx,{BAKER}\n", "etc/group lists a baking account as a member", who, True)
    case("an account whose name only begins the same", "etc/passwd", f"{BAKER}2:x:1001:1001::/srv:/bin/bash\n", None, who, True)
    case("a sysusers.d line that makes the baker's account", "etc/sysusers.d/x.conf", f'u {BAKER} 1000 "x"\n', "etc/sysusers.d/x.conf creates or names a baking account", who)
    case("greetd logging the baker in", "etc/greetd/config.toml", f'[initial_session]\nuser = "{BAKER}"\n', "etc/greetd/config.toml sets a baking account as its user", who)
    case("this machine's host name in etc/hostname", "etc/hostname", HOST.upper() + "\n", "etc/hostname is the host name of the machine doing the bake", who)
    case("the first part of a full host name", "etc/hostname", HOST + "\n", "etc/hostname is the host name of the machine doing the bake", {**who, "NYX_BAKE_HOST": HOST + ".lan"})
    case("a host name made of the account name", "etc/hostname", f"{BAKER}-laptop\n", "etc/hostname holds the name of a baking account", who)
    case("a word of the private list, in another letter case", "usr/share/doc/a.txt", "by J. ZZFAMILY, 2026\n", "usr/share/doc/a.txt holds a word of the private list", listed)
    case("a phrase of the private list", "usr/share/doc/a.txt", "weather for zz lake town\n", "usr/share/doc/a.txt holds a word of the private list", listed)
    case("a word that only contains a listed one, and the list's comments", "usr/share/doc/a.txt", "Zzfamilyname private where\n", None, listed)
    case("a word of NYX_PERSONAL_WORDS", "usr/share/doc/a.txt", "zzother\n", "usr/share/doc/a.txt holds a word of the private list", {**who, "NYX_PERSONAL_WORDS": "zzthing|zzother"})

    # A weather location. These are made-up coordinates (a point in the South Pacific).
    place = tmp / "place.list"
    place.write_text("-12.345\n-98.765  # longitude\n", encoding="utf-8")
    at = {**who, "NYX_BAKE_REFUSE_FILE": str(place)}
    number = "holds a number of the private list"
    case("a listed latitude", "etc/skel/.config/weather.json", '{"lat": -12.345}\n', f"etc/skel/.config/weather.json {number}", at)
    case("a listed longitude with more decimals", "etc/skel/.config/weather.json", '{"lon":-98.76543}\n', f"etc/skel/.config/weather.json {number}", at)
    case("the same without its sign, in a link", "usr/share/x.txt", "https://example.org/?q=12.345N,98.765W\n", f"usr/share/x.txt {number}", at)
    case("a listed number written as a search pattern", "root/x.sh", "grep -E '12\\.345|-98\\.765' /etc\n", f"root/x.sh {number}", at)
    case("numbers that only end the same, and versions", "usr/share/x.txt", "112.345 1.98.765 12.346 12,345 98.76\n", None, at)

    root = clean_root(tmp, "link")
    (root / "etc/y.conf").symlink_to(f"/home/{BAKER}/Nyxus/y.conf")
    r = scan(root, tree, **who)
    check(r.returncode == 1 and r.stdout.strip() == "etc/y.conf is a link into the home folder of a baking account", "refused: a link that points into the baker's home", r)
    root = clean_root(tmp, "homedir")
    (root / "home" / BAKER).mkdir(parents=True)
    r = scan(root, tree, **who)
    check(r.returncode == 1 and r.stdout.strip() == "home/<account> exists for a baking account", "refused: a home folder for the baker", r)

    # 2. Nobody passes the names in: the guard works them out.
    me = pwd.getpwuid(os.getuid()).pw_name
    if me in ("root", "nyx", "greeter", "nobody") or not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9._-]*", me):
        print(f"  note run as {me}: the checks for the account running this test are skipped")
    else:
        root = clean_root(tmp, "me")
        (root / "etc/z.conf").write_text(f"x=/home/{me}/y\n", encoding="utf-8")
        r = scan(root, tree)
        check(r.returncode == 1 and r.stdout.strip() == f"etc/z.conf {home}", "refused with no variable set: the home path of the account running this", r)
        r = scan(root, tree, stub="id() { echo root; }; getent() { return 2; }", USER="root", LOGNAME="root")
        check(r.returncode == 1 and r.stdout.strip() == f"etc/z.conf {home}", "the owner of the source tree is enough to know the baker (a bake started as root)", r)
    kernel = Path("/proc/sys/kernel/hostname").read_text(encoding="utf-8").strip().lower()
    if kernel in ("", "localhost", "(none)", "suxyn"):
        print("  note this machine has no host name of its own: that check is skipped")
    else:
        root = clean_root(tmp, "myhost")
        (root / "etc/hostname").write_text(kernel + "\n", encoding="utf-8")
        r = scan(root, tree, SUDO_USER=BAKER)
        check(r.returncode == 1 and "etc/hostname is the host name of the machine doing the bake" in r.stdout, "refused with no variable set: this machine's own host name", r)

    # 3. Not knowing is not passing.
    nobody = 'id() { echo root; }; stat() { echo root; }; getent() { return 2; }'
    root = clean_root(tmp, "unknown")
    r = scan(root, tree, stub=nobody, USER="root")
    check(r.returncode == 2 and "could not work out who is baking" in r.stdout, "no account to look for stops the bake", r)
    r = scan(root, tree, stub=nobody, USER="root", NYX_BAKE_ANONYMOUS="1")
    check(r.returncode == 0, "NYX_BAKE_ANONYMOUS=1 says that is intended", r)
    r = scan(root, tree, **{**who, "SUDO_USER": "zz baker"})
    check(r.returncode == 2 and "cannot be searched for" in r.stdout and "zz baker" not in r.stdout + r.stderr, "an account name it cannot search for stops the bake", r)
    r = scan(root, tree, **{**who, "NYX_BAKE_REFUSE_FILE": str(tmp / "missing.list")})
    check(r.returncode == 2 and "cannot be read" in r.stderr, "a list that was named but is not there stops the bake", r)
    bad = tmp / "bad.list"
    bad.write_text("fine word\n(a|b)+\n", encoding="utf-8")
    r = scan(root, tree, **{**who, "NYX_BAKE_REFUSE_FILE": str(bad)})
    check(r.returncode == 2 and "line 2 is not a plain word" in r.stderr and "(a|b)" not in r.stderr, "a list line it cannot use stops the bake, by line number", r)
    if os.getuid() != 0:
        shut = root / "etc/shut.conf"
        shut.write_text("x\n", encoding="utf-8")
        shut.chmod(0)
        r = scan(root, tree, **who)
        check(r.returncode == 2 and "could not be read" in r.stdout, "a staged file it cannot read stops the bake", r)
        shut.chmod(0o600)
    r = bash('. "$1"; nyx_bake_refuse_summary "$2"', GUARD, tree, env=listed)
    count = re.fullmatch(r"bake-refuse: looking for (\d+) baking account\(s\), (\d+) host name\(s\) of this machine, (\d+) entry\(ies\) of the private list\n", r.stdout)
    check(bool(count) and int(count[1]) >= 1 and int(count[2]) >= 1 and count[3] == "2" and BAKER not in r.stdout and HOST not in r.stdout,
          "the line for the bake log gives counts and no names", r)

    # 4. The tree, and the build's own lines.
    r = scan(PROFILE, REPO, SUDO_USER=BAKER)
    check(r.returncode == 0, "the tree's own airootfs passes", r)
    a, b = BUILD.index("# Nothing of the person or the machine doing this bake"), BUILD.index('if [[ -d "${ROOT}/etc/NetworkManager/system-connections" ]]')
    lines = 'die() { echo "DIE: $*"; exit 9; }\nlog() { echo "build-iso: $*"; }\nSCRIPT_DIR=$1 REPO_ROOT=$2 ROOT=$3\n' + BUILD[a:b] + '\necho WENT-ON\n'
    r = bash(lines, REPO / "iso-builder", tree, clean_root(tmp, "wired"), env=who)
    check(r.returncode == 0 and r.stdout.endswith("nothing of the baking account or machine is in the staged image\nWENT-ON\n"), "build-iso.sh goes on when the staged root is clean", r)
    for label, rel, text in (("home path", "opt/a.conf", f"/home/{BAKER}/x\n"), ("host name", "etc/hostname", HOST + "\n"), ("account", "etc/passwd", f"{BAKER}:x:1000:1000::/:/bin/sh\n")):
        root = clean_root(tmp, f"wired-{label.replace(' ', '')}")
        (root / rel).parent.mkdir(parents=True, exist_ok=True)
        (root / rel).write_text(text, encoding="utf-8")
        r = bash(lines, REPO / "iso-builder", tree, root, env=who)
        check(r.returncode == 9 and "DIE: the staged image was refused" in r.stdout and f"build-iso:   {rel} " in r.stderr and "WENT-ON" not in r.stdout,
              f"build-iso.sh stops on a planted {label} and names the file", r)
    r = bash(lines, tmp, tree, clean_root(tmp, "noguard"), env=who)
    check(r.returncode != 0 and "WENT-ON" not in r.stdout, "build-iso.sh stops if the guard's file is missing", r)
    check(a < BUILD.index('mkarchiso -v -w "${WORKDIR}/work"') and BUILD.count("nyx_bake_refuse_scan") == 1, "the guard runs before mkarchiso")

    # 5. Two rules mkarchiso runs inside the image, tried here on files instead of on this machine.
    src = (PROFILE / "root" / "customize_airootfs.sh").read_text(encoding="utf-8")
    rules = src[src.index("# Two rules that need no name"):src.index("if [[ -d /etc/NetworkManager/system-connections ]]")]
    for label, hostname, passwd, want in (("the image's own", "suxyn\n", "nyx:x:1000:1000::/:/bin/sh\nnobody:x:65534:65534::/:/x\n", 0),
                                          ("another host name", "zz\n", "nyx:x:1000:1000::/:/bin/sh\n", 1),
                                          ("another person's account", "suxyn\n", "nyx:x:1000:1000::/:/bin/sh\nzz:x:1001:1001::/:/bin/sh\n", 1)):
        (tmp / "h").write_text(hostname, encoding="utf-8")
        (tmp / "p").write_text(passwd, encoding="utf-8")
        r = bash("say() { echo \"$*\"; }\n" + rules.replace("/etc/hostname", str(tmp / "h")).replace("/etc/passwd", str(tmp / "p")))
        check(r.returncode == want and ("FATAL" in r.stdout) == bool(want), f"customize_airootfs.sh: {label} {'is refused' if want else 'passes'}", r)

    # 6. The container bake.
    box, stubs = tmp / "box", tmp / "stubs"
    (box / "tools").mkdir(parents=True)
    stubs.mkdir()
    shutil.copy2(REPO / "tools" / "bake-iso-container.sh", box / "tools")
    for name, text in {"id": "echo 0", "chown": ":", "podman": 'printf "%s\\n" "$@" > "$PODMAN_ARGS"'}.items():
        (stubs / name).write_text(f"#!/bin/sh\n{text}\n", encoding="utf-8")
        (stubs / name).chmod(0o755)
    args = tmp / "podman-args"
    cenv = {"PATH": f"{stubs}:/usr/bin:/bin", "PODMAN_ARGS": str(args), "SUDO_USER": BAKER, "NYX_BAKE_REFUSE_FILE": str(words)}
    r = bash('bash "$1"', box / "tools" / "bake-iso-container.sh", env=cenv)
    got = args.read_text(encoding="utf-8").splitlines() if args.is_file() else []
    passed = dict(a.split("=", 1) for i, a in enumerate(got) if got[i - 1] == "--env")
    check(r.returncode == 0 and passed.get("SUDO_USER") == BAKER and passed.get("NYX_BAKE_HOST", "").lower() == kernel and f"{words}:/bake-refuse.list:ro" in got
          and passed.get("NYX_BAKE_REFUSE_FILE") == "/bake-refuse.list", "the container bake hands in the account, the host name and the private list", (r, got))
    image = next((i for i, a in enumerate(got) if "archlinux" in a), -1)
    check(image > max((i for i, a in enumerate(got) if a in ("--env", "-v")), default=99), "and does so before the image name, where podman reads its options", got)
    inside = 'id() { echo root; }; stat() { echo UNKNOWN; }; getent() { return 2; }'
    root = clean_root(tmp, "inside")
    (root / "etc/z.conf").write_text(f"x=/home/{BAKER}/y zzfamily\n", encoding="utf-8")
    r = scan(root, tree, stub=inside, **{**passed, "NYX_BAKE_REFUSE_FILE": str(words)})
    check(r.returncode == 1 and r.stdout.splitlines() == [f"etc/z.conf {home}", "etc/z.conf holds a word of the private list"], "with those, the guard refuses a plant in a container that knows no such user", r)
    r = scan(root, tree, stub=inside)
    check(r.returncode == 2, "without them it stops the bake instead of passing", r)
    args.unlink(missing_ok=True)
    r = bash('bash "$1"', box / "tools" / "bake-iso-container.sh", env={**cenv, "NYX_BAKE_REFUSE_FILE": str(tmp / "missing.list")})
    check(r.returncode == 1 and not args.exists(), "a named list that is not there stops it before the container starts", r)


if __name__ == "__main__":
    sys.exit(main())
