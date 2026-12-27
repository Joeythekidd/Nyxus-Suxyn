#!/usr/bin/env python3
"""T-0104: no image, and no system installed from one, may have password files that everybody can read.

mkarchiso drops the staged modes, so /etc/shadow and /etc/gshadow shipped 0644 until profiledef.sh named them.
scripts/check-posture.py works out the final modes before the bake and reads them back from the finished squashfs.
A gate that looks at nothing passes everything, so the checks here come in pairs: a clean tree passes, and the same
tree with one thing wrong is refused, with that path named.

  1. The tree's own profile: passes now, and is refused with the two new entries taken out (and as it was in 9723ab4d).
  2. Made-up staged trees, one fault each.
  3. Made-up `unsquashfs -lls` listings, one fault each.
  4. Inputs that cannot be checked: missing, empty, cut short, unreadable, not a listing.
  5. A tiny real squashfs, filled the way mkarchiso does it, from the old and the new profiledef.sh.
  6. The real lines of build-iso.sh stop the bake on a refusal and on a missing gate, before and after mkarchiso.
  7. nyxus-shadow.conf repairs a made-up root with the real systemd-tmpfiles.

No root, no network. Every password file here is made up. Exit 0 = all pass.
"""
from __future__ import annotations

import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
GATE = REPO / "scripts" / "check-posture.py"
PROFILEDEF = REPO / "iso-builder" / "profile" / "profiledef.sh"
AIROOTFS = REPO / "iso-builder" / "profile" / "airootfs"
CONF = AIROOTFS / "etc" / "tmpfiles.d" / "nyxus-shadow.conf"
BUILD = (REPO / "iso-builder" / "build-iso.sh").read_text(encoding="utf-8")
OLD_COMMIT = "9723ab4d"
PASS = FAIL = SKIP = 0


def check(ok: bool, what: str, detail: object = "") -> None:
    global PASS, FAIL
    if ok:
        PASS += 1
        print(f"  ok   {what}")
    else:
        FAIL += 1
        print(f"FAIL {what}" + (f"\n       {detail}" if detail != "" else ""))


def skip(what: str) -> None:
    global SKIP
    SKIP += 1
    print(f"  SKIP {what}")


def run(*cmd: object, **kw) -> subprocess.CompletedProcess[str]:
    return subprocess.run([str(c) for c in cmd], capture_output=True, text=True, timeout=120, **kw)


def gate(*args: object) -> subprocess.CompletedProcess[str]:
    return run(sys.executable, "-I", GATE, *args)


def passes(r: subprocess.CompletedProcess[str], what: str) -> None:
    check(r.returncode == 0 and "all good" in r.stdout and "FAIL" not in r.stderr, what, r.stdout + r.stderr)


def refused(r: subprocess.CompletedProcess[str], what: str, *names: str) -> None:
    """Refused, for exactly the named reasons: one FAIL line per name and no others."""
    lines = [ln for ln in r.stderr.splitlines() if ln.startswith("FAIL")]
    ok = (r.returncode == 1 and "Traceback" not in r.stderr and "all good" not in r.stdout
          and len(lines) == len(names) and all(any(n in ln for ln in lines) for n in names))
    check(ok, what, f"rc={r.returncode} wanted={names}\n{r.stdout}{r.stderr}")


# ── made-up staged trees ──

GOOD = {
    "/etc/shadow": "0:0:400", "/etc/gshadow": "0:0:400", "/etc/sudoers.d/10-wheel": "0:0:440", "/root": "0:0:750",
    "/etc/ssh/ssh_host_ed25519_key": "0:0:600", "/etc/NetworkManager/system-connections/": "0:0:600",
    "/usr/local/bin/": "0:0:755",
}
FILES = ("etc/shadow", "etc/gshadow", "etc/sudoers.d/10-wheel", "etc/polkit-1/rules.d/50-x.rules", "etc/hostname",
         "etc/ssh/ssh_host_ed25519_key", "etc/ssh/ssh_host_ed25519_key.pub", "etc/ssh/sshd_config.d/10-x.conf",
         "etc/NetworkManager/system-connections/made up.nmconnection", "root/notes", "usr/local/bin/tool",
         "usr/share/polkit-1/actions/x.policy")


def tree(base: Path, name: str, *extra: str) -> Path:
    root = base / name
    for rel in FILES + extra:
        p = root / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text("made up\n")
    return root


def profiledef(base: Path, name: str, changes: dict[str, str | None] | None = None) -> Path:
    entries = {**GOOD, **(changes or {})}
    p = base / f"{name}.sh"
    p.write_text("#!/usr/bin/env bash\nfile_permissions=(\n  # a note (with brackets)\n" + "".join(
        f'  ["{k}"]="{v}"\n' for k, v in entries.items() if v is not None) + ")\n")
    return p


def test_real_profile(tmp: Path) -> None:
    print("1. the tree's own profile")
    passes(gate(PROFILEDEF, AIROOTFS), "the profile passes")
    text = PROFILEDEF.read_text()
    without, n = re.subn(r'^\s*\["/etc/g?shadow"\]="0:0:400"\n', "", text, flags=re.M)
    check(n == 2, "profiledef.sh has shadow and gshadow as 0:0:400", n)
    old = tmp / "without.sh"
    old.write_text(without)
    refused(gate(old, AIROOTFS), "refused without the two entries", "/etc/shadow is 0644", "/etc/gshadow is 0644")
    git = run("git", "-C", REPO, "show", f"{OLD_COMMIT}:iso-builder/profile/profiledef.sh")
    if git.returncode == 0:
        old.write_text(git.stdout)
        refused(gate(old, AIROOTFS), f"refused as it was in {OLD_COMMIT}", "/etc/shadow is 0644", "/etc/gshadow is 0644")
    else:
        skip(f"{OLD_COMMIT} is not in this checkout: {git.stderr.strip()}")


def test_staged(tmp: Path) -> None:
    print("2. made-up staged trees")
    root = tree(tmp, "clean")
    passes(gate(profiledef(tmp, "good"), root), "a clean tree passes")
    # the staged mode must not count: mkarchiso throws it away
    (root / "etc/shadow").chmod(0o600)
    refused(gate(profiledef(tmp, "p", {"/etc/shadow": None}), root), "a staged 0600 does not help", "/etc/shadow is 0644")
    for what, change, *names in (
        ("shadow readable by its group", {"/etc/shadow": "0:0:640"}, "/etc/shadow is 0640"),
        ("shadow owned by an account", {"/etc/shadow": "1000:0:400"}, "/etc/shadow is 0400 1000:root"),
        ("gshadow not listed", {"/etc/gshadow": None}, "/etc/gshadow is 0644"),
        ("a sudoers file for everybody", {"/etc/sudoers.d/10-wheel": None}, "/etc/sudoers.d/10-wheel is 0644"),
        ("a sudoers file of another group", {"/etc/sudoers.d/10-wheel": "0:10:440"}, "/etc/sudoers.d/10-wheel is 0440 root:10"),
        ("a polkit rule its group can write", {"/etc/polkit-1/rules.d/50-x.rules": "0:0:664"}, "/etc/polkit-1/rules.d/50-x.rules is 0664"),
        ("a polkit action everybody can write", {"/usr/share/polkit-1/actions/x.policy": "0:0:646"}, "x.policy is 0646"),
        ("an ssh host key not listed", {"/etc/ssh/ssh_host_ed25519_key": None}, "/etc/ssh/ssh_host_ed25519_key is 0644"),
        ("sshd config everybody can write", {"/etc/ssh/sshd_config.d/10-x.conf": "0:0:666"}, "10-x.conf is 0666"),
        ("a network connection not listed", {"/etc/NetworkManager/system-connections/": None}, "made up.nmconnection is 0644"),
        ("/root open to everybody", {"/root": None}, "/root is 0755"),
        ("a file in /root owned by an account", {"/root/notes": "1000:1000:644"}, "/root/notes is 0644 1000:1000"),
        ("a directory above them that others can write", {"/etc": "0:0:777"}, "/etc is 0777"),
        # two entries for one path: mkarchiso's order is not fixed, so the unsafe one counts
        ("a wide entry over a safe one", {"/etc/sudoers.d/": "0:0:755"}, "/etc/sudoers.d/10-wheel is 0755"),
        ("an entry mkarchiso cannot use", {"/etc/shadow": "0:0"}, '["/etc/shadow"]="0:0"'),
        ("an entry without a leading slash", {"etc/shadow": "0:0:400"}, '["etc/shadow"]'),
    ):
        refused(gate(profiledef(tmp, "p", change), root), what, *names)
    good = profiledef(tmp, "good")
    link = tree(tmp, "link")
    (link / "etc/shadow").unlink()
    (link / "etc/shadow").symlink_to("hostname")
    refused(gate(good, link), "shadow as a symlink", "/etc/shadow is a symlink")
    link = tree(tmp, "linkdir", "opt/rules/x.rules")
    (link / "etc/ssh/more").symlink_to("/opt/rules")
    refused(gate(good, link), "a symlink to a directory nobody checked", "/etc/ssh/more is a symlink")
    backup = tree(tmp, "backup", "etc/shadow-")
    refused(gate(good, backup), "a shadow- backup not listed", "/etc/shadow- is 0644")
    quoted = tmp / "quoted.sh"
    quoted.write_text(good.read_text() + "# file_permissions=()\nfile_permissions[/etc/shadow]='0:0:644'\n")
    refused(gate(quoted, root), "an entry changed after the array", "/etc/shadow is 0644")


# ── made-up listings ──

LISTING = """\
drwxr-xr-x root/root               100 2026-12-20 12:10 squashfs-root
drwxr-xr-x root/root               100 2026-12-20 12:10 squashfs-root/dev
crw-rw-rw- root/root             1,  3 2026-12-20 12:10 squashfs-root/dev/null
drwxr-xr-x root/root               100 2026-12-20 12:10 squashfs-root/etc
-rw------- root/root                20 2026-12-20 12:10 squashfs-root/etc/gshadow
-rw------- root/root                20 2026-12-20 12:10 squashfs-root/etc/gshadow-
drwxr-xr-x root/root                20 2026-12-20 12:10 squashfs-root/etc/polkit-1
drwxr-x--- root/polkitd             20 2026-12-20 12:10 squashfs-root/etc/polkit-1/rules.d
-rw-r--r-- root/root                20 2026-12-20 12:10 squashfs-root/etc/polkit-1/rules.d/50-x.rules
-r-------- root/root                20 2026-12-20 12:10 squashfs-root/etc/shadow
-r-------- 0/0                      20 2026-12-20 12:10 squashfs-root/etc/shadow-
drwxr-xr-x root/root                20 2026-12-20 12:10 squashfs-root/etc/ssh
lrwxrwxrwx root/root                20 2026-12-20 12:10 squashfs-root/etc/ssh/20-x.conf -> ../../usr/lib/20-x.conf
lrwxrwxrwx root/root                20 2026-12-20 12:10 squashfs-root/etc/ssh/30-x.conf -> /not/here
-rw-r--r-- root/root                20 2026-12-20 12:10 squashfs-root/etc/ssh/sshd_config
-r--r----- root/root                20 2026-12-20 12:10 squashfs-root/etc/sudoers
drwxr-xr-x root/root                20 2026-12-20 12:10 squashfs-root/etc/sudoers.d
-r--r----- root/root                20 2026-12-20 12:10 squashfs-root/etc/sudoers.d/10-wheel
drwxr-xr-x 1000/1000                20 2026-12-20 12:10 squashfs-root/home/a name with  spaces
drwxr-x--- root/root                20 2026-12-20 12:10 squashfs-root/root
drwxr-xr-x root/root                20 2026-12-20 12:10 squashfs-root/usr
drwxr-xr-x root/root                20 2026-12-20 12:10 squashfs-root/usr/lib
-rw-r--r-- root/root                20 2026-12-20 12:10 squashfs-root/usr/lib/20-x.conf
-rwsr-xr-x root/root                20 2026-12-20 12:10 squashfs-root/usr/lib/suid
"""


def test_listing(tmp: Path) -> None:
    print("3. made-up listings")
    f = tmp / "listing"

    def image(text: str) -> subprocess.CompletedProcess[str]:
        f.write_text(text)
        return gate("--image", f)

    passes(image(LISTING), "a clean listing passes")
    for what, path, new, name in (
        ("shadow for everybody", "/etc/shadow", "-rw-r--r-- root/root", "/etc/shadow is 0644"),
        ("a gshadow- backup for everybody", "/etc/gshadow-", "-rw-r--r-- root/root", "/etc/gshadow- is 0644"),
        ("shadow readable by its group", "/etc/shadow", "-rw-r----- root/root", "/etc/shadow is 0640"),
        ("shadow owned by an account", "/etc/shadow", "-rw------- nyx/root", "/etc/shadow is 0600 nyx:root"),
        ("sudoers for everybody", "/etc/sudoers", "-r--r--r-- root/root", "/etc/sudoers is 0444"),
        ("a sudoers drop-in its group can write", "/etc/sudoers.d/10-wheel", "-rw-rw---- root/root", "10-wheel is 0660"),
        ("a polkit rule others can write", "/etc/polkit-1/rules.d/50-x.rules", "-rw-r--rw- root/root", "50-x.rules is 0646"),
        ("sshd_config its group can write", "/etc/ssh/sshd_config", "-rw-rw-r-- root/root", "sshd_config is 0664"),
        ("the target of a config symlink", "/usr/lib/20-x.conf", "-rw-rw-rw- root/root", "/usr/lib/20-x.conf is 0666"),
        ("/root for everybody", "/root", "drwxr-xr-x root/root", "/root is 0755"),
        ("the top directory others can write", "", "drwxrwxrwt root/root", "/ is 1777"),
    ):
        bad, n = re.subn(rf"^\S+ \S+(?= .* squashfs-root{re.escape(path)}$)", new, LISTING, flags=re.M)
        check(n == 1, f"(the plant for: {what})", n)
        refused(image(bad), what, name)
    key = "-rw-r--r-- root/root 20 2026-12-20 12:10 squashfs-root/etc/ssh/ssh_host_rsa_key\n"
    refused(image(LISTING + key), "an ssh host key for everybody", "ssh_host_rsa_key is 0644")
    for gone in ("/etc/shadow", "/etc/gshadow", "/etc/sudoers"):
        cut = "".join(ln for ln in LISTING.splitlines(True) if not ln.endswith(f"squashfs-root{gone}\n"))
        refused(image(cut), f"a listing without {gone}", f"{gone} is not there")

    print("4. inputs that cannot be checked")
    refused(image(""), "an empty listing", "is empty")
    refused(image("\n\n"), "a listing of blank lines", "is empty")
    refused(image("FATAL ERROR: cannot open\n"), "an error message instead of a listing", "line 1 is not")
    refused(image(LISTING[:-9]), "a listing cut in the middle of a line", "stops in the middle")
    refused(image(LISTING + "???\n"), "a line that is not understood", "is not an")
    refused(gate("--image", tmp / "nowhere"), "no listing file", "nowhere")
    refused(gate("--image", tmp), "a directory instead of a listing", "cannot read the listing")
    root, good = tree(tmp, "inputs"), profiledef(tmp, "good")
    (tmp / "empty").mkdir()
    refused(gate(good, tmp / "empty"), "an empty staged tree", "/etc/shadow is not there", "/etc/gshadow is not there")
    refused(gate(good, tmp / "nowhere"), "no staged tree", "is not a directory")
    refused(gate(tmp / "nowhere.sh", root), "no profiledef.sh", "is not a file")
    for what, text, name in (("an empty profiledef.sh", "", "declares no file_permissions"),
                             ("a profiledef.sh bash cannot read", "file_permissions=(\n", "bash cannot read")):
        (tmp / "broken.sh").write_text(text)
        refused(gate(tmp / "broken.sh", root), what, name)
    if os.geteuid() == 0:
        skip("a directory that cannot be read (root reads everything)")
    else:
        (root / "etc/sudoers.d").chmod(0)
        refused(gate(good, root), "a staged directory that cannot be read", "cannot read the staged tree")
        (root / "etc/sudoers.d").chmod(0o755)
    for args in ((), ("--image",), ("--what", "x"), (good, root, "x")):
        check(gate(*args).returncode == 2, f"{len(args)} wrong argument(s) are refused")


# What mkarchiso 92 does in _make_custom_airootfs, without the ownership (mksquashfs -all-root gives that).
REPLAY = """set -euo pipefail
declare -A file_permissions=(); . "$1"
cp -af --no-preserve=ownership,mode -- "$2/." "$3"
for f in "${!file_permissions[@]}"; do
    [[ -e "$3$f" ]] || continue
    IFS=: read -ra p <<<"${file_permissions[$f]}"
    if [[ "${f: -1}" == / ]]; then chmod -fR -- "${p[2]}" "$3$f"; else chmod -f -- "${p[2]}" "$3$f"; fi
done
[[ -e "$3/etc/sudoers" ]] || install -m440 /dev/null "$3/etc/sudoers"
"""


def test_squashfs(tmp: Path) -> None:
    print("5. a tiny real squashfs")
    if not (shutil.which("mksquashfs") and shutil.which("unsquashfs")):
        skip("mksquashfs/unsquashfs are not installed")
        return
    old = tmp / "sq-old.sh"
    old.write_text(re.sub(r'^\s*\["/etc/g?shadow"\].*\n', "", PROFILEDEF.read_text(), flags=re.M))
    staged = tmp / "sq-staged"
    (staged / "etc/sudoers.d").mkdir(parents=True)
    (staged / "root").mkdir()
    for rel in ("etc/shadow", "etc/gshadow", "etc/sudoers.d/10-wheel", "etc/sudoers.d/99-nyxus-live"):
        (staged / rel).write_text("made up\n")
        (staged / rel).chmod(0o600)
    for name, prof in (("old", old), ("new", PROFILEDEF)):
        root, sfs = tmp / f"sq-{name}", tmp / f"{name}.sfs"
        root.mkdir()
        r = run("bash", "-c", REPLAY, "bash", prof, staged, root)
        m = run("mksquashfs", root, sfs, "-all-root", "-noappend", "-no-progress", "-quiet", "-root-mode", "0755")
        ls = run("unsquashfs", "-lls", sfs)
        if r.returncode or m.returncode or ls.returncode:
            check(False, f"the {name} squashfs is made and listed", r.stderr + m.stderr + ls.stderr)
            continue
        listing = tmp / f"{name}.lls"
        listing.write_text(ls.stdout)
        # the staged check has to say the same as the finished one
        for how, result in (("staged", gate(prof, staged)), ("finished", gate("--image", listing))):
            if name == "old":
                refused(result, f"old profiledef.sh, {how}: refused", "/etc/shadow is 0644", "/etc/gshadow is 0644")
            else:
                passes(result, f"new profiledef.sh, {how}: passes")


def block(start: str, end: str) -> str:
    check(BUILD.count(start) == 1, f"build-iso.sh has one line starting {start[:40]!r}", BUILD.count(start))
    a = BUILD.index(start)
    return BUILD[a:BUILD.index(end, a)]


def test_build(tmp: Path) -> None:
    print("6. build-iso.sh")
    before = block('_posturechk="${REPO_ROOT}/', 'log "mkarchiso  work=')
    after = block('_sfs="${WORKDIR}/work/iso/', "# ══ DNS IN THE IMAGE")
    bake = BUILD.index('\nmkarchiso -v -w ')
    check(BUILD.index("PRIVATE overlay applied") < BUILD.index(before) < bake, "the staged check is after the overlay and before mkarchiso")
    check(bake < BUILD.index(after) < BUILD.index("# ══ PUBLISHING"), "the finished check is after mkarchiso and before publishing")
    fake = tmp / "repo"
    (fake / "scripts").mkdir(parents=True)
    shutil.copy2(GATE, fake / "scripts/check-posture.py")
    stage = tmp / "stage"
    stage.mkdir()
    tree(stage, "airootfs")
    sfs = tmp / "work/iso/suxyn/x86_64/airootfs.sfs"
    sfs.parent.mkdir(parents=True)
    sfs.write_text("stands in for the image\n")
    tools = tmp / "tools"
    tools.mkdir()
    for t in ("bash", "python3", "env"):
        (tools / t).symlink_to(shutil.which(t))
    stub = tools / "unsquashfs"

    def build(code: str) -> subprocess.CompletedProcess[str]:
        pre = 'set -euo pipefail\nlog() { echo "$*"; }\ndie() { echo "DIE $*" >&2; exit 1; }\n'
        return run("bash", "-c", pre + '_posturechk="${REPO_ROOT}/scripts/check-posture.py"\n' + code + "\necho WENT-ON",
                   env={"PATH": str(tools), "REPO_ROOT": str(fake), "STAGE": str(stage), "WORKDIR": str(tmp)})

    def unsquashfs(listing: str, rc: int = 0) -> None:
        (tmp / "stub.txt").write_text(listing)
        stub.write_text(f'#!{shutil.which("bash")}\n[[ "$1 $2" == "-lls {sfs}" ]] || exit 9\n'
                        f'printf "%s" "$(<"{tmp}/stub.txt")"$\'\\n\'\nexit {rc}\n')
        stub.chmod(0o755)

    def goes_on(code: str, what: str) -> None:
        r = build(code)
        check(r.returncode == 0 and "WENT-ON" in r.stdout, what, r.stdout + r.stderr)

    def stops(code: str, what: str, why: str) -> None:
        r = build(code)
        check(r.returncode == 1 and "WENT-ON" not in r.stdout and "DIE" in r.stderr and why in r.stderr, what, r.stdout + r.stderr)

    good, bad = profiledef(tmp, "b-good").read_text(), profiledef(tmp, "b-bad", {"/etc/shadow": None}).read_text()
    (stage / "profiledef.sh").write_text(good)
    stops(before, "no unsquashfs stops the bake before it starts", "unsquashfs (squashfs-tools) is missing")
    unsquashfs(LISTING)
    goes_on(before, "a clean stage goes on")
    goes_on(after, "a clean image goes on")
    (stage / "profiledef.sh").write_text(bad)
    stops(before, "a staged fault stops the bake", "/etc/shadow is 0644")
    unsquashfs(LISTING.replace("-r--------", "-r--r--r--"))
    stops(after, "a fault in the finished image stops the bake", "/etc/shadow is 0444")
    unsquashfs(LISTING, 1)
    stops(after, "unsquashfs failing stops the bake", "could not list")
    unsquashfs("")
    stops(after, "an empty listing stops the bake", "FAIL")
    unsquashfs(LISTING)
    (stage / "profiledef.sh").write_text(good)
    (fake / "scripts/check-posture.py").chmod(0o644)
    stops(before, "a gate that is not executable stops the bake", "missing or not executable")
    stops(after, "the same after mkarchiso", "DIE")
    (fake / "scripts/check-posture.py").unlink()
    stops(before, "a missing gate stops the bake", "missing or not executable")
    sfs.unlink()
    stops(after, "a missing image stops the bake", "no finished image")
    check(os.access(GATE, os.X_OK), "scripts/check-posture.py is executable")


def test_tmpfiles(tmp: Path) -> None:
    print("7. nyxus-shadow.conf")
    rules = [ln.split() for ln in CONF.read_text().splitlines() if ln.strip() and not ln.startswith("#")]
    want = [["z", f"/etc/{n}", "0600", "root", "root", "-"] for n in ("shadow", "gshadow", "shadow-", "gshadow-")]
    check(rules == want, "four z rules, 0600 root root", rules)
    if not shutil.which("systemd-tmpfiles") or run("unshare", "-r", "true").returncode:
        skip("systemd-tmpfiles or an unprivileged user namespace is not available")
        return
    root = tmp / "installed"
    (root / "etc/tmpfiles.d").mkdir(parents=True)
    shutil.copy(CONF, root / "etc/tmpfiles.d")
    (root / "etc/passwd").write_text("root:x:0:0::/root:/bin/sh\n")
    (root / "etc/group").write_text("root:x:0:\n")
    for n in ("shadow", "gshadow", "shadow-"):      # gshadow- is left out: it must not be created
        (root / "etc" / n).write_text(f"made up {n}\n")
        (root / "etc" / n).chmod(0o644)
    r = run("unshare", "-r", "systemd-tmpfiles", f"--root={root}", "--create")
    modes = {n: (root / "etc" / n).stat().st_mode & 0o7777 for n in ("shadow", "gshadow", "shadow-")}
    check(r.returncode == 0 and set(modes.values()) == {0o600}, "0644 files become 0600", (modes, r.stderr))
    check(all((root / "etc" / n).read_text() == f"made up {n}\n" for n in modes), "their contents are untouched")
    check(not (root / "etc/gshadow-").exists(), "a file that is not there is not created")
    check((root / "etc/passwd").stat().st_mode & 0o044 == 0o044, "passwd stays readable")


def main() -> int:
    os.umask(0o022)
    for test in (test_real_profile, test_staged, test_listing, test_squashfs, test_build, test_tmpfiles):
        with tempfile.TemporaryDirectory(prefix="posture-") as d:
            test(Path(d))
    print(f"\n{PASS} passed, {FAIL} failed, {SKIP} skipped")
    return 1 if FAIL else 0


if __name__ == "__main__":
    raise SystemExit(main())
