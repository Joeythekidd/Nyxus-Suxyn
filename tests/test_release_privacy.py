#!/usr/bin/env python3
"""T-0132: tools/nyxus-release publishes nothing of the person or machine releasing.

  1. The changelog of a package with no earlier release starts at v1.0.0, and drops every subject that names a person,
     account, machine, private word or home path.
  2. makepkg runs in a neutral folder outside any home, with the public PACKAGER.
  3. Every package and the changelog json are unpacked and scanned before anything is copied into the repo folder;
     a hit, or anything that cannot be unpacked or read, refuses the release. --publish scans the whole folder.
  4. After a run that died half way, a rerun puts EVERY package into nyxus.db.
     The database itself does not name the account.
  5. The ways past the first version of the scan (VER-0313), each as a test: a repo folder given as a link, words in
     UTF-16, packed data inside other files, short words, broken names, the word list, an old database entry.
  6. The ways past the second version (VER-0316) and those found after it: the text of a PDF, a word list with commas,
     what stands between packed streams, names written in base64, hex or escapes, and every kind of file the scan cannot
     open to its last byte.
  7. The third review (VER-0325): cursors, WAV and Ogg Vorbis sounds are read, private keys and API tokens are refused,
     .BUILDINFO does not list the programs of the build machine (and pacman still takes the package), a long list of
     findings says how much of it is not shown, and the json has UTC times.
  8. WireGuard keys and JSON web keys (VER-0340): every usual way to write one is refused; public keys, checksums near the
     word key and words about keys pass.

Real makepkg, repo-add and gpg on a tiny fake tree. The key is a throwaway made here; the account, host and family name
are made up (stubs for id, getent and uname); rsync is a stub, so nothing is published. No root, no network.
NYXUS_RELEASE_UNDER_TEST=<file> runs the same checks against another copy of the tool (the old one must fail them).
Exit 0 = all pass.
"""
from __future__ import annotations

import base64
import bz2
import codecs
import hashlib
import gzip
import io
import json
import lzma
import os
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
import threading
import zipfile
import zlib
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
TOOL = Path(os.environ.get("NYXUS_RELEASE_UNDER_TEST", REPO / "tools" / "nyxus-release")).resolve()
ACCOUNT, FAMILY, HOST, PRIVATE = "zzreleaser", "Zzfamilyname", "zz-bakebox", "privapp"
PACKAGER = "Nyxus Suxyn <Nyxus.Suxyn@gmail.com>"
PKGS = {"nyxus-tools": "bin", "nyxus-apps": "opt/nyxus"}
PASS = FAIL = 0
LOCK, OUT = threading.Lock(), threading.local()  # the parts run side by side, each printed as one block


def say(line: str) -> None:
    OUT.lines.append(line)


def check(ok: bool, what: str, detail: object = "") -> None:
    global PASS, FAIL
    with LOCK:
        PASS, FAIL = PASS + bool(ok), FAIL + (not ok)
    say(f"  ok   {what}" if ok else f"FAIL {what}" + (f"\n       {str(detail)[-900:]}" if detail != "" else ""))


def run(*cmd: object, env: dict[str, str] | None = None, cwd: Path | None = None) -> subprocess.CompletedProcess[str]:
    return subprocess.run([str(c) for c in cmd], env=env, cwd=cwd, capture_output=True, text=True, timeout=600)


def must(*cmd: object, **kw: object) -> str:
    r = run(*cmd, **kw)  # type: ignore[arg-type]
    if r.returncode != 0:
        raise RuntimeError(f"{cmd}: {r.stderr}")
    return r.stdout


def write(path: Path, data: str | bytes, mode: int = 0o644) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data if isinstance(data, bytes) else data.encode())
    path.chmod(mode)


class Lab:
    def __init__(self, base: Path) -> None:
        self.base = base
        self.home = base / "home"
        (self.home / "tmp").mkdir(parents=True)
        self.sign = base / "sign"
        self.sign.mkdir(mode=0o700)
        gpg = {"PATH": "/usr/bin:/bin", "GNUPGHOME": str(self.sign)}
        must("gpg", "--batch", "--passphrase", "", "--quick-gen-key", "Throwaway <t@example.invalid>",
             "ed25519", "sign", "never", env=gpg)
        keys = must("gpg", "--batch", "--with-colons", "--list-secret-keys", env=gpg)
        self.fpr = next(x.split(":")[9] for x in keys.splitlines() if x.startswith("fpr:"))
        write(self.sign / "nyxus-signing.conf", f"NYXUS_SIGNING_FPR={self.fpr}\n")
        self.pub = must("gpg", "--batch", "--armor", "--export", self.fpr, env=gpg)
        self.bin = base / "bin"
        write(self.bin / "id", f'#!/bin/sh\n[ "$*" = -un ] && {{ echo {ACCOUNT}; exit 0; }}\nexec /usr/bin/id "$@"\n', 0o755)
        write(self.bin / "getent", f'#!/bin/sh\n[ "$*" = "passwd {ACCOUNT}" ] && {{ echo "{ACCOUNT}:x:1000:1000:${{LAB_GECOS:-Zed {FAMILY}}},,,:{self.home}:/bin/bash"; exit 0; }}\n'
                                   'exec /usr/bin/getent "$@"\n', 0o755)
        write(self.bin / "uname", f'#!/bin/sh\n[ "$*" = -n ] && {{ echo {HOST}; exit 0; }}\nexec /usr/bin/uname "$@"\n', 0o755)
        self.rsync_log = base / "rsync.log"
        write(self.bin / "rsync", f'#!/bin/sh\necho "$@" >>"{self.rsync_log}"\n', 0o755)
        self.n = 0
        self.clock = 1_700_000_000  # commit times, one hour apart

    def fresh(self, name: str) -> Path:
        self.n += 1
        return self.base / f"{name}-{self.n}"

    def git(self, src: Path, *args: str, stdin: str | None = None) -> str:
        self.clock += 3600
        env = {"GIT_AUTHOR_DATE": f"@{self.clock} +0000", "GIT_COMMITTER_DATE": f"@{self.clock} +0000",
               "PATH": "/usr/bin:/bin", "HOME": str(self.home), "GIT_CONFIG_NOSYSTEM": "1",
               "GIT_AUTHOR_NAME": "T", "GIT_AUTHOR_EMAIL": "t@example.invalid",
               "GIT_COMMITTER_NAME": "T", "GIT_COMMITTER_EMAIL": "t@example.invalid"}
        r = subprocess.run(["git", "-C", str(src), *args], env=env, input=stdin, capture_output=True, text=True, timeout=60)
        if r.returncode != 0:
            raise RuntimeError(f"git {args}: {r.stderr}")
        return r.stdout.strip()

    def commit(self, src: Path, subject: str, files: dict[str, str | bytes]) -> None:
        for rel, data in files.items():
            write(src / rel, data)
        self.git(src, "add", "-A")
        self.git(src, "commit", "-qm", subject)

    def source(self, files: dict[str, str | bytes] | None = None, pkgdesc: str = "a tool") -> Path:
        """A tree with two tiny packages. History: one commit, the v1.0.0 snapshot, more. The snapshot is its own root
        and leaves a private folder out, as the published one does, so no commit of the history has its tree."""
        src = self.fresh("src")
        src.mkdir()
        self.git(src, "init", "-q")
        base: dict[str, str | bytes] = {
            "tools/nyxus-release": TOOL.read_bytes(),
            "LICENSE": "GPL\n",
            "packaging/common.sh": (REPO / "packaging" / "common.sh").read_bytes(),
            "packaging/keys/FINGERPRINT": self.fpr + "\n",
            "packaging/keys/nyxus-signing.asc": self.pub,
            "bin/tool": "#!/bin/sh\necho tool\n",
            "opt/nyxus/app.txt": "by Joseph Anthony <Nyxus.Suxyn@gmail.com>, for /home/nyx\n",
        }
        for pkg, path in PKGS.items():
            base[f"packaging/{pkg}/PKGBUILD"] = (
                f'source "${{startdir}}/common.sh"\npkgname={pkg}\npkgver=0\npkgrel=1\npkgdesc="{pkgdesc}"\narch=(any)\n'
                f"license=(GPL)\nchangelog={pkg}.changelog\nsource=(nyxus-src.tar)\nsha256sums=(SKIP)\noptions=(!strip !debug)\n"
                f'package() {{ nyxus_copy_tree {path} "${{pkgdir}}/usr/share/{pkg}"; }}\n')
        base["private/notes"] = "not published\n"
        self.commit(src, "before the release OLDSUBJECT", base)
        public = "".join(x + "\n" for x in self.git(src, "ls-tree", "HEAD").splitlines() if not x.endswith("\tprivate"))
        snap = self.git(src, "commit-tree", self.git(src, "mktree", stdin=public), "-m", "Nyxus Suxyn v1.0.0")
        self.git(src, "tag", "v1.0.0", snap)
        (src / "tools" / "nyxus-release").chmod(0o755)
        self.git(src, "commit", "-qam", "tool: executable")
        self.commit(src, "tool: public fix", {"bin/tool": "#!/bin/sh\necho two\n", "opt/nyxus/two.txt": "two\n", **(files or {})})
        return src

    def release(self, src: Path, repo: Path, *args: str, env: dict[str, str] | None = None,
                only: tuple[str, ...] = tuple(PKGS), path: Path | None = None) -> subprocess.CompletedProcess[str]:
        e = {
            "PATH": (f"{path}:" if path else "") + f"{self.bin}:/usr/bin:/bin", "LANG": "C.UTF-8",
            "HOME": str(self.home), "TMPDIR": str(self.home / "tmp"), "NYXUS_SIGNING_HOME": str(self.sign),
            "NYXUS_BUILD_ROOT": str(self.base / "build"), "NYX_PERSONAL_WORDS": PRIVATE, **(env or {}),
        }
        e = {k: v for k, v in e.items() if v}
        names = [a for p in only for a in ("--only", p)]
        return run("bash", src / "tools" / "nyxus-release", "--repo", repo, *names, *args, env=e, cwd=src)

    def signed(self, path: Path, data: bytes) -> None:
        write(path, data)
        must("gpg", "--batch", "--yes", "--detach-sign", "--local-user", self.fpr, "-o", f"{path}.sig", path,
             env={"PATH": "/usr/bin:/bin", "GNUPGHOME": str(self.sign)})


def pkg_files(repo: Path, pkg: str = "") -> list[Path]:
    return sorted((repo / "x86_64").glob(f"{pkg}*.pkg.tar.zst"))


def member(pkg: Path, name: str) -> bytes:
    r = subprocess.run(["bsdtar", "-xOqf", str(pkg), name], capture_output=True, timeout=60)
    return r.stdout


def in_db(repo: Path) -> set[str]:
    db = repo / "x86_64" / "nyxus.db.tar.gz"
    if not db.exists():
        return set()
    return {x.split("/")[0] for x in must("bsdtar", "-tf", db).splitlines()}


def stems(files: list[Path]) -> set[str]:
    return {f.name.rsplit("-", 1)[0] for f in files}


def refused(r: subprocess.CompletedProcess[str], repo: Path, what: str, want: str) -> None:
    left = [p.name for p in (repo / "x86_64").glob("*")] if (repo / "x86_64").is_dir() else []
    check(r.returncode != 0 and want in r.stderr and not left, f"refused, nothing copied: {what}",
          f"rc={r.returncode} left={left}\n{r.stderr}")


def fake_package(buildinfo: str, files: dict[str, bytes] | None = None) -> bytes:
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode="w") as t:
        for name, data in {".PKGINFO": b"pkgname = x\n", ".BUILDINFO": buildinfo.encode(),
                           ".MTREE": gzip.compress(b"#mtree\n"), **(files or {})}.items():
            info = tarfile.TarInfo(name)
            info.size = len(data)
            t.addfile(info, io.BytesIO(data))
    return subprocess.run(["zstd", "-qc"], input=raw.getvalue(), capture_output=True, check=True).stdout


def part1(lab: Lab) -> None:
    say("1. the changelog")
    src = lab.source()
    private = [f"fix for the {FAMILY} laptop", f"{ACCOUNT} tweak", "Zed asked for this", f"sync on {HOST}",
               f"{PRIVATE} hook", "copy to /home/someone/notes", "read ~/notes on start"]
    for i, subject in enumerate(private):
        lab.commit(src, subject, {"bin/tool": f"#!/bin/sh\necho {i}\n"})
    lab.commit(src, "tool: credit Joseph Anthony", {"bin/tool": "#!/bin/sh\necho credit\n"})
    repo = lab.fresh("repo")
    r = lab.release(src, repo, only=("nyxus-tools",))
    check(r.returncode == 0, "the release runs", r.stderr)
    if r.returncode != 0 or not pkg_files(repo):
        return
    for label, text in (("the package's .CHANGELOG", member(pkg_files(repo)[0], ".CHANGELOG").decode()),
                        ("nyxus.changelog.json", (repo / "x86_64" / "nyxus.changelog.json").read_text())):
        check("tool: public fix" in text and "credit Joseph Anthony" in text, f"{label} keeps the public subjects", text)
        check("OLDSUBJECT" not in text, f"{label} starts at the v1.0.0 release (the tag is a snapshot of its own)", text)
        leaked = [s for s in private if s in text]
        check(not leaked, f"{label} drops subjects naming a person, account, machine, private word or home path", leaked)

    # History written by an earlier release is held to the same rule.
    j = repo / "x86_64" / "nyxus.changelog.json"
    data = json.loads(j.read_text())
    data["packages"]["nyxus-tools"]["history"][0]["changes"].append(f"abc1234 2026-01-01 the {FAMILY} desk")
    j.write_text(json.dumps(data))
    lab.commit(src, "tool: later fix", {"bin/tool": "#!/bin/sh\necho later\n"})
    r = lab.release(src, repo, only=("nyxus-tools",))
    text = j.read_text()
    check(r.returncode == 0 and "later fix" in text and FAMILY not in text,
          "a private line in the old history is dropped from the next json", r.stderr)
    newest = member(pkg_files(repo, "nyxus-tools")[-1], ".CHANGELOG").decode() if pkg_files(repo) else ""
    check("later fix" in newest and "public fix" not in newest, "with an earlier release the changelog starts there", newest)


def part1_tag(lab: Lab) -> None:
    # The published repository: the tag is an ancestor.
    src = lab.source()
    lab.git(src, "tag", "-f", "v1.0.0", "HEAD~1")
    repo = lab.fresh("repo")
    r = lab.release(src, repo, only=("nyxus-tools",))
    text = member(pkg_files(repo)[0], ".CHANGELOG").decode() if pkg_files(repo) else ""
    check(r.returncode == 0 and "public fix" in text and "OLDSUBJECT" not in text,
          "a v1.0.0 tag that is an ancestor is where the changelog starts", f"{r.stderr}\n{text}")
    lab.git(src, "tag", "-d", "v1.0.0")
    repo = lab.fresh("repo")
    refused(lab.release(src, repo), repo, "no v1.0.0 tag, so no start for a first changelog", "no v1.0.0 tag")


def part2(lab: Lab) -> None:
    say("2. the build folder and packager")
    src = lab.source()
    repo = lab.fresh("repo")
    r = lab.release(src, repo, env={"NYXUS_BUILD_ROOT": ""})  # the default folder
    check(r.returncode == 0 and len(pkg_files(repo)) == 2, "the release runs with the default build folder", r.stderr)
    for f in pkg_files(repo):
        info = dict(line.split(" = ", 1) for line in member(f, ".BUILDINFO").decode().splitlines() if " = " in line)
        where = (info.get("builddir", ""), info.get("startdir", ""))
        check(all(w.startswith("/var/tmp/nyxus-build/") for w in where), f"{f.name}: built in /var/tmp/nyxus-build", where)
        check(info.get("packager") == PACKAGER and f"packager = {PACKAGER}" in member(f, ".PKGINFO").decode(),
              f"{f.name}: PACKAGER is the public one", info.get("packager"))
    repo = lab.fresh("repo")
    r = lab.release(src, repo, env={"NYXUS_BUILD_ROOT": str(lab.home / "build")})
    refused(r, repo, "a build folder inside a home", "outside every home")


def part3(lab: Lab) -> None:
    say("3. the scan")
    repo = lab.fresh("repo")
    r = lab.release(lab.source(), repo)
    check(r.returncode == 0 and len(pkg_files(repo)) == 2,
          "clean packages pass (public credit, public email and /home/nyx are allowed)", r.stderr)


def part3_plants(lab: Lab, half: int) -> None:
    say(f"3. the scan: something private in a package ({half + 1} of 2)")
    plants: list[tuple[str, dict[str, str | bytes], str]] = [
        ("the surname in a file", {"bin/note": f"by Zed {FAMILY.upper()}\n"}, "name of the account holder"),
        ("the home path in a file", {"bin/note": f"dir={lab.home}/x\n"}, "the home path"),
        ("the account name in a compiled file", {"bin/note": elf(ACCOUNT.encode() + b"\0")}, "the account name"),
        ("a UTF-16 string", {"bin/note": b"\xff\xfe" + f"{FAMILY}".encode("utf-16-le")}, "name of the account holder"),
        ("a word of NYX_PERSONAL_WORDS inside a gzip file", {"bin/note.gz": gzip.compress(f"{PRIVATE}\n".encode())}, "NYX_PERSONAL_WORDS"),
        ("a file name", {f"bin/{ACCOUNT}.conf": "x\n"}, "the account name"),
        ("a packed file that cannot be read", {"bin/broken.gz": b"\x1f\x8b\x08\x00broken"}, "cannot be unpacked or read"),
    ]
    for what, files, want in plants[half::2]:
        repo = lab.fresh("repo")
        refused(lab.release(lab.source(files), repo, only=("nyxus-tools",)), repo, what, want)


def part3_first(lab: Lab) -> None:
    part3_plants(lab, 0)


def part3_second(lab: Lab) -> None:
    part3_plants(lab, 1)


def part3_words(lab: Lab) -> None:
    say("3b. the scan: names")
    # A full name of one word: the public credit's own first name is not a secret, any other word is searched for.
    src = lab.source({"bin/towns": "St. Joseph\tMissouri\n"})
    lab.commit(src, "Joseph asked for this", {"bin/tool": "#!/bin/sh\necho asked\n"})
    repo = lab.fresh("repo")
    r = lab.release(src, repo, env={"LAB_GECOS": "Joseph"})
    newest = member(pkg_files(repo, "nyxus-tools")[0], ".CHANGELOG").decode() if pkg_files(repo, "nyxus-tools") else ""
    check(r.returncode == 0 and "put the family name in NYX_PERSONAL_WORDS" in r.stdout and "asked for this" not in newest,
          "a first name alone does not refuse a town list, is dropped from subjects, and is warned about", f"{r.stderr}\n{newest}")
    repo = lab.fresh("repo")
    refused(lab.release(lab.source({"bin/note": f"{FAMILY}\n"}), repo, env={"LAB_GECOS": FAMILY}), repo,
            "a full name of one private word", "name of the account holder")
    repo = lab.fresh("repo")
    refused(lab.release(lab.source(pkgdesc=f"tool of {FAMILY}"), repo), repo, "the .PKGINFO", ".PKGINFO")
    repo = lab.fresh("repo")
    refused(lab.release(lab.source(), repo, env={"NYX_PERSONAL_WORDS": "a||b"}), repo,
            "a word list that would match everything", "NYX_PERSONAL_WORDS")


def part3_json(lab: Lab) -> None:
    say("3c. the scan: the json")
    # The changelog json: a private word somewhere the subject filter does not rewrite.
    src = lab.source()
    for what, text, want in (("the changelog json", json.dumps({"packages": {}, "note": FAMILY}), "nyxus.changelog.json holds"),
                             ("a changelog json that cannot be read", "{ not json", "cannot be read")):
        repo = lab.fresh("repo")
        j = repo / "x86_64" / "nyxus.changelog.json"
        write(j, text)
        r = lab.release(src, repo)
        check(r.returncode != 0 and want in r.stderr and not pkg_files(repo) and j.read_text() == text
              and not in_db(repo), f"refused, nothing copied: {what}", f"rc={r.returncode}\n{r.stderr}")


def part3_before(lab: Lab) -> None:
    say("3d. the scan: packages from before")
    src = lab.source()
    # Packages already in the repo go into the database, so they are scanned too.
    good = lab.fresh("repo")
    lab.release(src, good)
    names = {f.name for f in pkg_files(good)}
    for what, data, want in (("a package in the repo from before, with a home path", fake_package(f"builddir = {lab.home}/b\n"), "the home path"),
                             ("a package in the repo that cannot be unpacked", b"not a package", "cannot be unpacked or read"),
                             ("a package in the repo cut short", None, "cannot be unpacked or read")):
        repo = lab.fresh("repo")
        for name in sorted(n for n in names if n.startswith("nyxus-apps")):
            lab.signed(repo / "x86_64" / name, data if data is not None else (good / "x86_64" / name).read_bytes()[:200])
        before = sorted(p.name for p in (repo / "x86_64").iterdir())
        r = lab.release(src, repo)
        check(r.returncode != 0 and want in r.stderr and sorted(p.name for p in (repo / "x86_64").iterdir()) == before,
              f"refused, nothing copied: {what}", f"rc={r.returncode}\n{r.stderr}")


def part3_publish(lab: Lab) -> None:
    say("3e. the scan: the whole folder before --publish")
    src = lab.source()
    good = lab.fresh("repo")
    lab.release(src, good)
    # --publish sends the whole folder, so an old file left in it stops the publish.
    lab.rsync_log.unlink(missing_ok=True)
    remote = {"NYXUS_REPO_HOST": "nowhere:repo"}
    r = lab.release(src, good, "--publish", env=remote)
    check(r.returncode == 0 and lab.rsync_log.exists(), "a clean folder is published (rsync is a stub)", r.stderr)
    lab.rsync_log.unlink(missing_ok=True)
    lab.signed(good / "x86_64" / "nyxus-apps-0.1-1-any.pkg.tar.zst", fake_package(f"startdir = {lab.home}/b\n"))
    r = lab.release(src, good, "--publish", env=remote)
    check(r.returncode != 0 and "nothing was published" in r.stderr and not lab.rsync_log.exists(),
          "an old package with a home path stops --publish before rsync", f"rc={r.returncode}\n{r.stderr}")


def part4(lab: Lab) -> None:
    say("4. a rerun after a run that died half way")
    src = lab.source()
    good = lab.fresh("repo")
    lab.release(src, good)
    both = stems(pkg_files(good))
    check(len(both) == 2 and in_db(good) == both, "a whole run puts both packages in the database", in_db(good))

    # Died after copying the first package: it is in the folder, not in the database.
    repo = lab.fresh("repo")
    (repo / "x86_64").mkdir(parents=True)
    for f in (good / "x86_64").glob("nyxus-tools-*.pkg.tar.zst*"):
        shutil.copy(f, repo / "x86_64")
    r = lab.release(src, repo)
    check(r.returncode == 0 and in_db(repo) == stems(pkg_files(repo)) and len(in_db(repo)) == 2,
          "the rerun puts the copied package and the new one in the database", f"{in_db(repo)}\n{r.stderr}")
    j = repo / "x86_64" / "nyxus.changelog.json"
    entries = json.loads(j.read_text())["packages"] if j.exists() else {}
    check(set(entries) == set(PKGS) and any("public fix" in c for c in entries["nyxus-tools"]["history"][0]["changes"]),
          "and both are in the changelog json, with their changes", entries)

    # Died at repo-add: everything copied, no database.
    stub = lab.base / "die"
    write(stub / "repo-add", "#!/bin/sh\nexit 1\n", 0o755)
    repo = lab.fresh("repo")
    r = lab.release(src, repo, path=stub)
    check(r.returncode != 0 and len(pkg_files(repo)) == 2 and not in_db(repo), "a run whose repo-add dies", r.stderr)
    r = lab.release(src, repo)
    check(r.returncode == 0 and in_db(repo) == stems(pkg_files(repo)) and len(in_db(repo)) == 2,
          "the rerun puts every package in the database", f"{in_db(repo)}\n{r.stderr}")

    # The same with --only for one of them: the other one in the folder is not left out.
    repo2 = lab.fresh("repo")
    shutil.copytree(good / "x86_64", repo2 / "x86_64", symlinks=True)
    for f in (repo2 / "x86_64").glob("nyxus.*"):
        f.unlink()
    r = lab.release(src, repo2, only=("nyxus-apps",))
    check(r.returncode == 0 and in_db(repo2) == both, "--only still completes the database", f"{in_db(repo2)}\n{r.stderr}")

    # A package file without its signature is not trusted and not overwritten: the next pkgrel is built.
    repo3 = lab.fresh("repo")
    (repo3 / "x86_64").mkdir(parents=True)
    half = next(f for f in pkg_files(good, "nyxus-tools"))
    write(repo3 / "x86_64" / half.name, half.read_bytes()[:100])
    r = lab.release(src, repo3, only=("nyxus-tools",))
    second = half.name.replace("-1-any", "-2-any")
    check(r.returncode == 0 and (repo3 / "x86_64" / second).exists() and in_db(repo3) == {second.rsplit("-", 1)[0]}
          and (repo3 / "x86_64" / half.name).stat().st_size == 100,
          "an unsigned half-copied file is left as it is and pkgrel 2 is built", f"{in_db(repo3)}\n{r.stderr}")


def zipped(text: bytes, method: int = zipfile.ZIP_DEFLATED) -> bytes:
    raw = io.BytesIO()
    with zipfile.ZipFile(raw, "w", method) as z:
        z.writestr("a.txt", text)
    return raw.getvalue()


def png(kind: bytes, payload: bytes, pixels: bytes = b"\0\0") -> bytes:
    def chunk(name: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + name + data + struct.pack(">I", zlib.crc32(name + data))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 0, 0, 0, 0)) + chunk(kind, payload)
            + chunk(b"IDAT", zlib.compress(pixels)) + chunk(b"IEND", b""))


def scanner(lab: Lab) -> Path:
    """The scan itself, taken out of the tool, so that many small cases do not each need a makepkg run."""
    text = TOOL.read_text()
    start = text.index("<<'PY'\n", text.index('cat >"${PRIVACY}"')) + 6
    path = lab.fresh("privacy.py")
    write(path, text[start:text.index("\nPY\n", start) + 1])
    return path


# ── small files of the kinds a package may hold ──
def elf(payload: bytes, behind: bytes = b"") -> bytes:
    """A 64-bit program with one part, and the list of its parts."""
    names = b"\0.rodata\0.shstrtab\0"
    at = 64 + len(payload) + len(names)

    def part(name: int, kind: int, start: int, size: int) -> bytes:
        return struct.pack("<IIQQQQIIQQ", name, kind, 0, 0, start, size, 0, 0, 1, 0)

    return (b"\x7fELF\2\1\1" + bytes(9) + struct.pack("<HHIQQQIHHHHHH", 3, 62, 1, 0, 0, at, 0, 64, 56, 0, 64, 3, 2) + payload + names
            + bytes(64) + part(1, 1, 64, len(payload)) + part(9, 3, 64 + len(payload), len(names)) + behind)


def font(name: bytes) -> bytes:
    raw = name.decode().encode("utf-16-be")
    table = struct.pack(">HHH6H", 0, 1, 18, 3, 1, 1033, 1, len(raw), 0) + raw
    return b"\0\1\0\0" + struct.pack(">HHHH", 1, 16, 0, 0) + struct.pack(">4sIII", b"name", 0, 28, len(table)) + table


def translation(text: bytes) -> bytes:
    raw = text.decode().encode("utf-16-be")
    body = b"\3" + struct.pack(">I", len(raw)) + raw + b"\1"
    return bytes.fromhex("3cb86418caef9c95cd211cbf60a1bddd") + b"\x69" + struct.pack(">I", len(body)) + body


def picture(kind: bytes, note: bytes) -> bytes:
    """A JPEG or WebP with a note in it. The scan reads its parts, it does not draw it."""
    if kind == b"webp":
        chunks = b"WEBPVP8 " + struct.pack("<I", 4) + b"abcd" + b"EXIF" + struct.pack("<I", len(note)) + note + b"\0" * (len(note) & 1)
        return b"RIFF" + struct.pack("<I", len(chunks)) + chunks
    return (b"\xff\xd8\xff\xfe" + struct.pack(">H", len(note) + 2) + note + b"\xff\xda" + struct.pack(">H", 8) + b"\1\1\0\0\x3f\0"
            + b"\x12\xff\0\x34\xff\xd9")


def extension(lab: Lab, text: bytes, head: bytes = b"", ident: bytes = b"", behind: bytes = b"") -> bytes:
    """A browser extension (CRX3) with one file, signed with a throwaway key."""
    pem = lab.base / "extension.pem"
    if not pem.exists():
        must("openssl", "genrsa", "-out", pem, "2048")
    key = subprocess.run(["openssl", "rsa", "-in", pem, "-pubout", "-outform", "DER"], capture_output=True, check=True).stdout
    about, body = b"\x0a\x10" + (ident or hashlib.sha256(key).digest()[:16]), zipped(text)
    signed = b"CRX3 SignedData\0" + struct.pack("<I", len(about)) + about + body
    signature = subprocess.run(["openssl", "dgst", "-sha256", "-sign", pem], input=signed, capture_output=True, check=True).stdout
    head = b"\x12\xac\x04\x0a\xa6\x02" + key + b"\x12\x80\x02" + signature + b"\x82\xf1\x04\x12" + about + head
    return b"Cr24" + struct.pack("<II", 3, len(head)) + head + body + behind


def cursor(note: bytes = b"", pixels: bytes = b"\x10\x20\x30\xff" * 4, behind: bytes = b"", between: bytes = b"", kind: int = 0xFFFD0002) -> bytes:
    """An X11 cursor of 2 x 2 pixels, with a comment when there is a note."""
    parts = [(0xFFFE0001, 1, struct.pack("<5I", 20, 0xFFFE0001, 1, 1, len(note)) + note)] if note else []
    parts.append((kind, 24, struct.pack("<9I", 36, kind, 24, 1, 2, 2, 0, 0, 0) + pixels))
    at, toc, body = 16 + 12 * len(parts), b"", b""
    for what, sub, data in parts:
        toc += struct.pack("<3I", what, sub, at + len(body))
        body += data + between
    return b"Xcur" + struct.pack("<3I", 16, 0x10000, len(parts)) + toc + body + behind


def riff(name: bytes, body: bytes) -> bytes:
    return name + struct.pack("<I", len(body)) + body + b"\0" * (len(body) & 1)


def wav(*more: bytes, code: int = 1, samples: bytes = b"\1\0\2\0" * 9) -> bytes:
    body = b"WAVE" + riff(b"fmt ", struct.pack("<HHIIHH", code, 2, 48000, 192000, 4, 16)) + b"".join(more) + riff(b"data", samples)
    return b"RIFF" + struct.pack("<I", len(body)) + body


def wav_note(text: bytes) -> bytes:
    return riff(b"LIST", b"INFO" + riff(b"IART", text + b"\0"))


def ogg_sum(page: bytes) -> int:
    """The checksum of an Ogg page, bit by bit as its specification says."""
    crc = 0
    for byte in page:
        crc ^= byte << 24
        for _ in range(8):
            crc = (crc << 1 ^ (0x04C11DB7 if crc >> 31 else 0)) & 0xFFFFFFFF
    return crc


def ogg_pages(packets: list[bytes], serial: int = 7, room: int = 255) -> bytes:
    """Packets cut up into pages of at most `room` pieces; the first packet has a page of its own."""
    lace = [(i, len(p[at:at + 255]), p[at:at + 255]) for i, p in enumerate(packets) for at in range(0, len(p) + 1, 255)]
    pages = [lace[:1]] + [lace[i:i + room] for i in range(1, len(lace), room)]
    out, cut = b"", False
    for n, page in enumerate(pages):
        flags = cut | (not n) << 1 | (n == len(pages) - 1) << 2
        head = b"OggS\0" + struct.pack("<BQII", flags, n, serial, n)
        rest = bytes([len(page)]) + bytes(size for _, size, _ in page) + b"".join(piece for _, _, piece in page)
        out += head + struct.pack("<I", ogg_sum(head + bytes(4) + rest)) + rest
        cut = page[-1][1] == 255
    return out


def vorbis(*notes: bytes, maker: bytes = b"Lavf", sound: bytes = b"\0sound", end: bytes = b"\1", first: bytes = b"\1vorbis", **kw: int) -> bytes:
    """An Ogg Vorbis file as far as the scan reads it: nobody can play it."""
    told = b"\3vorbis" + b"".join(struct.pack("<I", len(x)) + x for x in (maker,)) + struct.pack("<I", len(notes))
    told += b"".join(struct.pack("<I", len(x)) + x for x in notes) + end
    return ogg_pages([first + bytes(23), told, b"\5vorbis" + bytes(9), sound], **kw)


def jwk(key: dict[str, str], indent: int | None = None) -> bytes:
    return json.dumps(key, indent=indent).encode()


def nested(text: str, times: int) -> str:
    """Json in json in json: the text as a string in an object, so many times over."""
    for _ in range(times):
        text = json.dumps({"file": text})
    return text


# The second round (VER-0340). @ stands for a made-up WireGuard key, % for 22 characters of a made-up JSON web key.
WIREGUARD = (
    # no = or : between the name and the key
    "option private_key '@'", "option preshared_key '@'", "set interfaces wireguard wg0 private-key '@'", '#define WG_PRIVATE_KEY "@"',
    "<PrivateKey>@</PrivateKey>", '<key name="PrivateKey" type="string">@</key>',
    # more than one mark, or a type, between them
    'privateKey := "@"', "'private_key' => '@',", 'static const char wg_private_key[] = "@";', 'const privateKey: string = "@";',
    'const PRIVATE_KEY: &str = "@";', "privateKey = `@`", "private_key: >-\n    @\n", "private_key: |\n    @\n", 'cfg["private_key"] = "@"',
    # the name written another way
    "pre_shared_key = @", "PreSharedKey = @", "Pre-shared key: @", "Private key: @", "  private key: @", "WG_PRIVATE_KEY_1=@", "PRIVATE_KEY_WG0=@",
    "WG_PRIVKEY=@", "privKey: '@'", "WG_PSK=@", "wireguard_psk: @", "PSK_WG0=@", "wg0.private.key=@", "PRESHAREDKEY=@", "private\\_key: @",
    # behind other keys
    "PublicKey = @\nPresharedKey = @", "PublicKey = @\nPrivateKey = @", "public key: @\n  private key: @\n  listening port: 51820",
    "sha256 = @\nprivate_key = @",
    # a peer in the name of a secret key, or in front of it (VER-0349)
    "WG_PRIVATE_KEY_PEER=@", "option private_key_peer '@'", "private.key.peer = @", "Private key of the peer: @", "preshared key for peer @",
    "wg set wg0 peer aB3 preshared-key @", "wg set wg0 private-key <(echo @) peer aB3", "[wireguard-peer.aB3]\npreshared-key=@",
    # a secret key right behind the word peer (VER-0352)
    "# Private key of this peer:\n@\n", "Private key of this peer: @", "private key of each peer: @", "private key of my peer: @", "private key of a peer: @",
    "private key of second peer: @", "preshared key for remote peer: @", "preshared key for this peer = @", "# preshared key for this peer\n@\n",
    "preshared key with peer: @", "| preshared key with peer: | @ |", "preshared key per peer: @", "private key to peer: @", "private key from peer: @",
    "private key des peer: @", "preshared key between server and peer: @", "Preshared key peer: @", "PresharedKey peer: @", "PRIVATE KEY PEER: @",
    "private key peer @", "preshared-key peer @", "wg psk peer: @", "wireguard_psk peer: @", "private key - peer: @", "private key, peer: @",
    "wg-private-key/peer: @", "# preshared key shared with peer\n@\n",
    # the name of the secret key has no value of its own, so the one behind peer is its value
    "preshared_keys:\n  peer: @\n", '{"presharedKeys": {"peer": "@"}}', "private_key: {server: x, peer: '@'}", '{"type": "private key", "peer": "@"}',
    "Private key\npeer: @", "private key: see below\npeer: @", "private key: server, peer: @", "PRIVATE_KEY=\nPEER=@", "[private-key]\npeer = @",
    "the private-key used by the peer @", "private-key and/or peer @", "private-key ./wg.key\npeer @", "private.key peer @", "WG_PRIVATE_KEY[peer]=@",
    "private key: (hidden)\npreshared key:\n  peer: @", "private-key-wireguard-peer.@")
WEB_KEYS = (
    # a shared key of 128, 192 and 256 bits
    '{"kty":"oct","k":"%","alg":"A128GCM"}', '{"k":"%","kty":"oct"}', '{"kty":"oct","k":"%aB3_aB3_aB"}', '{"kty":"oct","k":"%%"}',
    # its names quoted in another way, or not
    "{'kty': 'oct', 'k': '%'}", "{'kty': 'RSA', 'n': 'aB3', 'd': '%%'}", 'const key = {kty: "OKP", crv: "Ed25519", d: "%%"};', "{kty:'EC',d:`%%`}",
    "key:\n  kty: EC\n  crv: P-256\n  d: %%\n", "- d: %%\n  kty: RSA\n", "kty: RSA\nd: >-\n  %%\n", "jwk.JWK(kty='oct', k='%')", "['kty' => 'oct', 'k' => '%']",
    'kty = "OKP"\nd = "%%"\n',
    # with an object, or a lot, between them
    '{"kty":"EC","ext":{"a":{"b":1}},"d":"%%"}', '{"d":"%%","ext":{"a":{}},"kty":"EC"}', '{"kty":"RSA","x5c":["' + "aB3/" * 6000 + '"],"d":"%%"}',
    '{"kty":"RSA","kid":"a}b","d":"%%"}', '{"keys":[{"kty":"EC","x":"aB3"},{"kty":"EC","x":"aB3","d":"%%"}]}',
    # at the end of a sentence, or with code behind its quotes (VER-0349)
    "kty: oct, k: %.\n", 'jwk = {"kty": "oct", "k": "%".strip()}')
NOT_PRIVATE = (
    # public keys, also right behind the name of a private one
    "PublicKey = @", "public_key: @", "WG_PUBKEY=@", "pub: @", "# PrivateKey is on the server\nPublicKey = @", "private key: (hidden)\n\npeer: @", "[wireguard-peer.@]",
    # the public key of a peer behind the name of a private one (VER-0349)
    "wg set wg0 listen-port 51820 private-key /etc/wireguard/private.key peer @ allowed-ips 10.0.0.2/32",
    "wg set wg0 \\\n    private-key /etc/wireguard/private.key \\\n    peer @ \\\n    allowed-ips 10.0.0.2/32\n",
    "wg set wg0 private-key /etc/wireguard/private.key peer \\\n    @\n", "wg set wg0 private-key ./private.key peer '@'",
    "wg set wg0 peer @ preshared-key /etc/wireguard/psk peer @ allowed-ips 10.0.0.3/32",
    "[wireguard]\nprivate-key-flags=1\n\n[wireguard-peer.@]\nallowed-ips=10.0.0.2/32;\n",
    "[wireguard-peer.@]\npreshared-key-flags=1\n\n[wireguard-peer.@]\n", "{privateKeyFile: 'wg.key', peer: '@'}",
    "wg set wg0 private-key <(wg genkey) peer @", 'wg set wg0 private-key "$KEY" listen-port 51820 peer "@"', "wg set wg0 private-key ~/wg/private peer\t@",
    "  private key: (hidden)\n  listening port: 51820\n\npeer: @\n", "  preshared key: (hidden)\r\n\r\npeer: @\r\n", '{"private_key": "", "peer": "@"}',
    "private_key_file: /etc/wireguard/wg0.key\npeer: @\n", 'PRIVATE_KEY=$(cat /etc/wireguard/private.key)\nPEER="@"\n', 'privateKeyFile = "/run/wg.key"; peer = "@";',
    "PrivateKey = <hidden>\npublicKey: '@'", "trusted-public-keys = cache.example.org-1:@",
    # checksums near the word key
    '"node_modules/private-key": {"version": "1.0.0", "integrity": "sha256-@"}', 'pname = "private-key"; hash = "sha256-@";', 'pname = "private-key"; sha256 = "@";',
    '"private-key": {"locked": {"narHash": "sha256-@"}}', "example.org/private-key v1.0.0 h1:@", "example.org/private-key v1.0.0/go.mod h1:@", 'privateKeyHash = "@"', "private_key.pem sha256/@",
    '"preshared-key": {"checksum": "@"}',
    # no name, a name far away, a value of another length
    "@", "token: @", "psk=@", "private key" + " and so on" * 6 + ": @", "PrivateKey = aB3@", "PrivateKey = @=", "PrivateKey = @aB3", "PrivateKey = " + "aB3" * 14,
    "private: @", "secret_key = @", "wg0\t@\t@\t51820\toff",
    # words about keys
    "Keep the private key in /etc/wireguard/private.key, and the preshared key next to it.", "private_key = load_key(path)", "PrivateKey = <your private key>",
    # JSON web keys that are public, or no key, or parts of two objects
    '{"kty":"RSA","n":"%%","e":"AQAB"}', "{kty: 'EC', x: '%%', y: '%%'}", "kty: OKP\nx: %%\n", '{"kty":"oct","k":"short"}', '{"kty":"EC","k":"%"}', '{"kty":"oct","kid":"%%"}', '{"kty":"AKP","d":"%%"}', '{"crv":"Ed25519","d":"%%"}',
    # program code that makes or reads one (VER-0349)
    '{ kty: "oct", k: arrayBufferToBase64Url(raw), alg: "A256GCM" }', 'if jwk["kty"] == "oct":\n    k = base64url_decode_to_bytes(jwk["k"])\n',
    '{kty: "oct", k: sharedSecretEncodingHelper.encode(raw)}', '{kty: "oct", k: exportedSharedSecretKeys[0]}',
    '{"keys":[{"kty":"EC","x":"%%"}],"d":"%%"}', '{"a":{"d":"%%"},"b":{"kty":"RSA","n":"%%"}}', 'The "kty" member is "oct" and "k" holds the key.')


def rc4(key: bytes, data: bytes) -> bytes:
    s, j, out = list(range(256)), 0, bytearray()
    for i in range(256):
        j = (j + s[i] + key[i % len(key)]) & 255
        s[i], s[j] = s[j], s[i]
    i = j = 0
    for c in data:
        i = (i + 1) & 255
        j = (j + s[i]) & 255
        s[i], s[j] = s[j], s[i]
        out.append(c ^ s[(s[i] + s[j]) & 255])
    return bytes(out)


def pdf(show: bytes, how: str = "85", info: bytes = b"", more: bytes = b"", catalog: bytes = b"", lock: bool = False) -> bytes:
    """A PDF of one page. `show` is the code that draws its text, packed as the shipped guide is (ASCII85 over zlib)."""
    code = b"BT /F1 12 Tf 50 700 Td " + show + b" ET"
    ident = bytes(range(16))
    owner, may = bytes(range(32)), -4
    pad = bytes.fromhex("28bf4e5e4e758a4164004e56fffa01082e2e00b6d0683e802f0ca9fe6453697a")
    key = hashlib.md5(pad + owner + struct.pack("<i", may) + ident).digest()[:5]
    packed, names = code, b""
    if how in ("85", "hex", "flate"):
        packed, names = zlib.compress(code), b"/FlateDecode"
    if how == "85":
        packed, names = base64.a85encode(packed) + b"~>", b"/ASCII85Decode " + names
    if how == "hex":
        packed, names = packed.hex().encode() + b">", b"/ASCIIHexDecode " + names
    if how == "lzw":
        names = b"/LZWDecode"
    if lock:
        packed = rc4(hashlib.md5(key + b"\4\0\0\0\0").digest()[:10], packed)
    objects = [b"<</Type/Catalog/Pages 2 0 R" + catalog + b">>", b"<</Type/Pages/Kids[3 0 R]/Count 1>>",
               b"<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Contents 4 0 R/Resources<</Font<</F1 5 0 R>>>>>>",
               b"<</Length %d/Filter[%s]>>stream\n" % (len(packed), names) + packed + b"\nendstream",
               b"<</Type/Font/Subtype/Type1/BaseFont/Helvetica/Encoding/WinAnsiEncoding>>", b"<<" + info + b">>"]
    if more:
        objects.append(more)
    if lock:
        objects.append(b"<</Filter/Standard/V 1/R 2/O<" + owner.hex().encode() + b">/U<" + rc4(key, pad).hex().encode() + b">/P -4>>")
    out, at = b"%PDF-1.4\n%\xe2\xe3\xcf\xd3\n", []
    for n, o in enumerate(objects, 1):
        at.append(len(out))
        out += b"%d 0 obj\n" % n + o + b"\nendobj\n"
    table = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(at) + 1) + b"".join(b"%010d 00000 n \n" % a for a in at)
    return (out + b"trailer\n<</Size %d/Root 1 0 R/Info 6 0 R/ID[<%s><%s>]" % (len(at) + 1, ident.hex().encode(), ident.hex().encode())
            + (b"/Encrypt %d 0 R" % len(objects) if lock else b"") + b">>\nstartxref\n%d\n%%%%EOF\n" % table)


def gz_named(name: bytes = b"", extra: bytes = b"", body: bytes = b"hi") -> bytes:
    pack = zlib.compressobj(9, 8, -15)
    return (b"\x1f\x8b\x08" + bytes([(8 if name else 0) | (4 if extra else 0)]) + b"\0\0\0\0\0\3" + (struct.pack("<H", len(extra)) + extra if extra else b"")
            + (name + b"\0" if name else b"") + pack.compress(body) + pack.flush() + struct.pack("<II", zlib.crc32(body), len(body)))


def zst(data: bytes) -> bytes:
    return subprocess.run(["zstd", "-qc"], input=data, capture_output=True, check=True).stdout


def behind_the_name(text: bytes) -> bytes:
    """A tar whose name field holds something behind the NUL that ends the name."""
    raw = io.BytesIO()
    with tarfile.open(fileobj=raw, mode="w", format=tarfile.USTAR_FORMAT) as t:
        t.addfile(tarfile.TarInfo("note"))
    head = bytearray(raw.getvalue())
    head[20:20 + len(text)] = text
    head[148:156] = b" " * 8
    head[148:156] = b"%06o\0 " % sum(head[:512])
    return bytes(head)


def left_out(text: bytes) -> bytes:
    """A zip of two members whose directory names only the second."""
    first = zipped(text)
    local = first[:first.index(b"PK\1\2")]
    second = bytearray(zipped(text))
    start, end = second.index(b"PK\1\2"), second.index(b"PK\5\6")
    second[start + 42:start + 46] = struct.pack("<I", len(local))
    second[end + 16:end + 20] = struct.pack("<I", start + len(local))
    return local + bytes(second)


# Runs many scans in one process, each in a child of its own with its own environment: starting Python for each is slow.
RUNNER = '''
import json, os, sys, traceback, types
code = compile(open(sys.argv[1]).read(), "privacy.py", "exec")
jobs = json.load(open(sys.argv[2]))
def go(argv, env, err):
    fd = os.open(err, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    os.dup2(fd, 2)
    sys.stderr = os.fdopen(2, "w")
    os.environ.clear()
    os.environ.update(env)
    sys.argv = ["privacy.py", *argv]
    rc = 0
    try:
        main = sys.modules["__main__"] = types.ModuleType("__main__")  # the scan sends work to processes of its own
        exec(code, main.__dict__)
    except SystemExit as e:
        rc = e.code or 0
    except BaseException:
        traceback.print_exc()
        rc = 99
    sys.stdout.flush()
    sys.stderr.flush()
    os._exit(rc)
running, rcs = {}, {}
for n, job in enumerate(jobs):
    if len(running) >= 8:
        pid, status = os.wait()
        rcs[running.pop(pid)] = os.waitstatus_to_exitcode(status)
    pid = os.fork()
    if not pid:
        go(*job)
    running[pid] = n
while running:
    pid, status = os.wait()
    rcs[running.pop(pid)] = os.waitstatus_to_exitcode(status)
print(json.dumps([rcs[n] for n in range(len(jobs))]))
'''

FOUND, SHUT, FINE = "private text is found", "refused, it cannot be opened", "passes"
Case = tuple[str, dict[str, bytes], dict[str, str], str]


def scan_cases(lab: Lab, cases: list[Case]) -> None:
    """Each case is a folder of files, searched as --publish searches the repo folder."""
    privacy = scanner(lab)
    env = {"PATH": "/usr/bin:/bin", "LANG": "C.UTF-8", "NYX_SCAN_ACCOUNT": ACCOUNT, "NYX_SCAN_GECOS": f"Zed {FAMILY}",
           "NYX_SCAN_HOMES": str(lab.home), "NYX_SCAN_HOSTS": HOST, "NYX_PERSONAL_WORDS": PRIVATE}
    jobs = []
    for _, files, extra, _ in cases:
        folder = lab.fresh("case")
        for name, data in files.items():
            write(folder / name, data)
        jobs.append((["scan", str(folder)], {**env, **extra}, f"{folder}.err"))
    runner, listed = lab.fresh("runner.py"), lab.fresh("jobs.json")
    write(runner, RUNNER)
    write(listed, json.dumps(jobs))
    codes = json.loads(must("python3", "-I", runner, privacy, listed, env={"PATH": "/usr/bin:/bin", "LANG": "C.UTF-8"}))
    for (what, _, _, want), rc, job in zip(cases, codes, jobs):
        said = Path(job[2]).read_text()
        ok = {FOUND: rc in (1, 2) and " holds " in said, SHUT: rc == 2 and "cannot be unpacked or read" in said and " holds " not in said,
              FINE: rc == 0}[want]
        check(ok and "Traceback" not in said, f"{want}: {what}", f"rc={rc} {said}")


def part5(lab: Lab) -> None:
    say("5. the scan itself: ways to hide a name")
    name = FAMILY.encode()
    line = f"{FAMILY}, {lab.home}/x, {PRIVATE}\n".encode()
    many = (FAMILY + " made this\n").encode() * 20
    noise = b"".join(hashlib.sha256(b"%d" % i).digest() for i in range(400))  # looks packed, is nothing
    qsb = b"\0\0\0\0" + b"QSB" + f"// {lab.home}/shaders by {FAMILY}".encode()
    shader = struct.pack(">I", len(qsb)) + zlib.compress(qsb, 9)
    bad_sum = zlib.compress(many)[:-4] + b"\0\0\0\0"
    lzma1 = lzma.compress(many, format=lzma.FORMAT_ALONE)
    archive = zipped(many)
    short = {"NYX_PERSONAL_WORDS": "zqx"}
    garden = {"NYX_PERSONAL_WORDS": "secret garden"}
    dark = bytes(range(33, 127)) * 40 + b" zqx "  # dark pixels look like text
    accent = {"NYX_SCAN_GECOS": "Zed M\u00fcllerzz"}
    cases: list[Case] = [
        ("nothing private", {"f": b"by Joseph Anthony\n"}, {}, FINE),
        # From the first review (VER-0313).
        ("a listed word as UTF-16LE", {"f": PRIVATE.encode("utf-16-le")}, {}, FOUND),
        ("a listed word as UTF-16BE", {"f": PRIVATE.encode("utf-16-be")}, {}, FOUND),
        ("a listed word in a UTF-16 text file", {"f": f"hello {PRIVATE} there\n".encode("utf-16")}, {}, FOUND),
        ("a clean UTF-16 text file", {"f": "hello there\n".encode("utf-16")}, {}, FINE),
        ("a compiled shader (4-byte length, then zlib)", {"f.frag.qsb": shader}, {}, FOUND),
        ("a clean compiled shader", {"f.frag.qsb": b"\0\0\0\3" + zlib.compress(b"abc")}, {}, FINE),
        ("a compiled shader that cannot be unpacked", {"f.frag.qsb": b"\0\0\0\3not packed"}, {}, SHUT),
        ("a zlib stream", {"f": zlib.compress(many)}, {}, FOUND),
        ("a zlib stream deep in a program, fast level", {"f": elf(bytes(3000) + zlib.compress(many, 1) + bytes(9))}, {}, FOUND),
        ("a zlib stream with a wrong checksum in a program", {"f": elf(b"x" * 9 + bad_sum)}, {}, FOUND),
        ("a zlib stream cut short", {"f": zlib.compress(noise[:3000] + many + noise[3000:6000])[:-1500]}, {}, FOUND),
        ("a gzip stream deep in a file", {"f": b"#!/bin/sh\n" + gzip.compress(many)}, {}, FOUND),
        ("an xz stream deep in a file", {"f": b"#!/bin/sh\n" + lzma.compress(many)}, {}, FOUND),
        ("a bzip2 stream deep in a file", {"f": b"#!/bin/sh\n" + bz2.compress(many)}, {}, FOUND),
        ("PNG zTXt", {"f.png": png(b"zTXt", b"Author\0\0" + zlib.compress(many))}, {}, FOUND),
        ("PNG iTXt, packed", {"f.png": png(b"iTXt", b"Author\0\1\0\0\0" + zlib.compress(many))}, {}, FOUND),
        ("PNG iCCP", {"f.png": png(b"iCCP", b"profile\0\0" + zlib.compress(many))}, {}, FOUND),
        ("a .lzma file", {"f.lzma": lzma1}, {}, FOUND),
        (".lzma data under another name", {"f.bin": lzma1}, {}, FOUND),
        ("a .lzma file cut short", {"f.lzma": lzma.compress(b"clean" * 900, format=lzma.FORMAT_ALONE)[:-9]}, {}, SHUT),
        ("a zipapp (a zip behind a script line)", {"f.pyz": b"#!/usr/bin/env python3\n" + archive}, {}, FOUND),
        ("a clean zipapp", {"f.pyz": b"#!/usr/bin/env python3\n" + zipped(b"clean\n")}, {}, FINE),
        ("a zip in the middle of a file", {"f": b"x" * 99 + archive + b"y" * 70000}, {}, FOUND),
        ("a zip whose directory is cut off", {"f": b"x" + archive[:archive.index(b"PK\1\2")]}, {}, FOUND),
        ("text after a zip", {"f.zip": zipped(b"clean") + many}, {}, FOUND),
        ("text after an xz stream", {"f.xz": lzma.compress(noise[:600]) + name}, {}, FOUND),
        ("a file packed in a way it cannot open", {"f.7z": b"7z\xbc\xaf\x27\x1c" + bytes(40)}, {}, SHUT),
        ("a short account name, a string of a program", {"f": elf(b"\0\0zqb\0")},
         {"NYX_SCAN_ACCOUNT": "zqb", "NYX_SCAN_HOMES": "/home/zqb"}, FOUND),
        ("a short word on a line of a file with a NUL", {"f": b"a\0b\nzqx\n"}, short, FOUND),
        ("a short word behind a length, as Qt writes it", {"f": elf(b"\1\2\0\0\0Qzqx made this\0")}, short, FOUND),
        ("a short word is not found inside a longer one", {"f": elf(b"a\0b\nzqxy azqx\n")}, short, FINE),
        ("three bytes in the noise of a program", {"f": elf(b"\0" + bytes(range(128, 200)) + b"\xf9zqx\xfa" + bytes(range(128, 200)))}, short, FINE),
        ("a short word in the pixels of a picture is chance", {"f.png": png(b"tEXt", b"a\0b", dark)}, short, FINE),
        ("words on lines of their own", {"f": b"uses privapp\n"}, {"NYX_PERSONAL_WORDS": f"\n{PRIVATE}\n\nother word\n"}, FOUND),
        ("| and newlines mixed", {"f": b"uses privapp\n"}, {"NYX_PERSONAL_WORDS": f"one|two\nthree | {PRIVATE}\n"}, FOUND),
        ("a phrase wrapped over a line", {"f": b"# my secret\n# garden app\n"}, garden, FOUND),
        ("a name hyphenated over a line", {"f": b"by Zzfamily-\n  name.\n"}, {}, FOUND),
        ("a name broken over a line", {"f": b"Zzfamily\r\nname\n"}, {}, FOUND),
        ("a name with a hyphen in it", {"f": b"by Zz-familyname\n"}, {}, FOUND),
        ("a dot in a word is a dot", {"f": b"zz-bakeboxxlan\n"}, {"NYX_PERSONAL_WORDS": "zz-bakebox.lan"}, FINE),
        ("a name with an accent, escaped", {"f.json": json.dumps({"note": "M\u00fcllerzz"}).encode()}, accent, FOUND),
        # From the second review (VER-0316): PDF.
        ("the page text of a PDF, ASCII85 over zlib", {"f.pdf": pdf(b"(ask " + name + b") Tj")}, {}, FOUND),
        ("the page text of a PDF, hex over zlib", {"f.pdf": pdf(b"(ask " + name + b") Tj", "hex")}, {}, FOUND),
        ("a clean PDF", {"f.pdf": pdf(b"(by Joseph Anthony) Tj")}, {}, FINE),
        ("a PDF under another name", {"f": pdf(b"(ask " + name + b") Tj")}, {}, FOUND),
        ("a PDF page that places a name in pieces", {"f.pdf": pdf(b"[(Zzfa) -20 (milyn) 15 (ame)] TJ")}, {}, FOUND),
        ("a PDF page with a name in hex", {"f.pdf": pdf(b"<" + name.hex().encode() + b"> Tj")}, {}, FOUND),
        ("a PDF page with letters set wide apart", {"f.pdf": pdf(b"30 Tc (" + name + b") Tj")}, {}, FOUND),
        ("the author of a PDF, UTF-16 in hex", {"f.pdf": pdf(b"(x) Tj", info=b"/Author<FEFF" + FAMILY.encode("utf-16-be").hex().encode() + b">")}, {}, FOUND),
        ("the author of a PDF, in escapes", {"f.pdf": pdf(b"(x) Tj", info=b"/Author(\\132zfamily\\156ame)")}, {}, FOUND),
        ("a note in a PDF that is not on the page", {"f.pdf": pdf(b"(x) Tj", more=b"<</Contents<" + name.hex().encode() + b">>>")}, {}, FOUND),
        ("text outside the page of a PDF, in the codes of its font",
         {"f.pdf": pdf(b"(clean) Tj 0 9000 Td <" + bytes(c ^ 0x80 for c in name).hex().encode() + b"> Tj", more=(lambda x: b"<</Length %d>>stream\n" % len(x) + x + b"\nendstream")(
             b"begincmap\n1 beginbfrange\n<80> <ff> <0000>\nendbfrange\nendcmap"))}, {}, FOUND),
        ("a file in a PDF", {"f.pdf": pdf(b"(x) Tj", more=b"<</Type/EmbeddedFile/Filter/FlateDecode/Length %d>>stream\n" % len(zlib.compress(archive))
                                         + zlib.compress(archive) + b"\nendstream")}, {}, FOUND),
        ("an encrypted PDF anybody can open", {"f.pdf": pdf(b"(clean) Tj", lock=True)}, {}, SHUT),
        ("a damaged PDF", {"f.pdf": b"%PDF-1.4\nnothing here\n"}, {}, SHUT),
        ("a PDF cut short", {"f.pdf": pdf(b"(clean) Tj")[:-300]}, {}, SHUT),
        ("a PDF packed in a way it cannot open", {"f.pdf": pdf(b"(clean) Tj", "lzw")}, {}, SHUT),
        ("a PDF with an older version of itself in it", {"f.pdf": pdf(b"(clean) Tj") + b"trailer\n<<>>\nstartxref\n9\n%%EOF\n"}, {}, SHUT),
        ("a PDF with a page that is not shown", {"f.pdf": pdf(b"(clean) Tj", more=b"<</Type/Page>>")}, {}, SHUT),
        ("a PDF with layers that can be hidden", {"f.pdf": pdf(b"(clean) Tj", catalog=b"/OCProperties<<>>")}, {}, SHUT),
        ("no pdftotext for a clean PDF", {"f.pdf": pdf(b"(clean) Tj")}, {"PATH": "/nowhere"}, SHUT),
        # The word list.
        ("words separated by a comma", {"f": b"uses privapp\n"}, {"NYX_PERSONAL_WORDS": f"otherword,{PRIVATE}"}, FOUND),
        ("words separated by a semicolon and a space", {"f": b"uses privapp\n"}, {"NYX_PERSONAL_WORDS": f"{PRIVATE}; otherword"}, FOUND),
        ("a space stays in a phrase", {"f": b"a garden, not secret\n"}, garden, FINE),
        ("a phrase written as one word", {"f": b"import SecretGarden\n"}, garden, FOUND),
        ("a phrase with an underscore, in a program", {"f": elf(b"\0lib_secret_garden\0")}, garden, FOUND),
        # What is packed, and what stands around it.
        ("the header of a second gzip member", {"f.gz": gz_named(body=noise[:3000]) + gz_named(name + b".txt")}, {}, FOUND),
        ("a short name in the header of a second gzip member", {"f.gz": gz_named(body=noise[:3000]) + gz_named(b"zqx.txt")}, short, FOUND),
        ("behind a long extra field of a gzip header", {"f.gz": gz_named(b"d/" + name, b"ab" + struct.pack("<H", 400) + b"z" * 400)}, {}, FOUND),
        ("far into the extra field of a gzip header", {"f.gz": gz_named(extra=b"ab" + struct.pack("<H", 600) + (b"z" * 500 + b" " + name).ljust(600))}, {}, FOUND),
        ("a skipped zstd frame after the first one", {"f.zst": zst(noise[:3000]) + struct.pack("<II", 0x184D2A50, len(line)) + line}, {}, FOUND),
        ("a skipped zstd frame that cannot be read", {"f.zst": zst(b"hi") + struct.pack("<II", 0x184D2A53, 3000) + noise[:3000]}, {}, SHUT),
        ("a clean file of two zstd frames", {"f.zst": zst(b"hi\n") + zst(b"there\n")}, {}, FINE),
        ("behind the name in a tar header", {"f.tar.gz": gzip.compress(behind_the_name(name))}, {}, FOUND),
        (".lzma data in the middle of a program", {"f": elf(b"abc\0" + lzma1 + bytes(50))}, {}, FOUND),
        ("7z data in the middle of a program", {"f": elf(b"stub\0" + b"7z\xbc\xaf\x27\x1c\0\4" + noise[:900])}, {}, SHUT),
        ("lzip data in the middle of a program", {"f": elf(b"stub\0" + b"LZIP\x01\x0c" + noise[:900])}, {}, SHUT),
        ("lz4 data in the middle of a program", {"f": elf(b"stub\0" + b"\x04\x22\x4d\x18\x64\x40\xa7" + noise[:900])}, {}, SHUT),
        ("raw deflate data in a program", {"f": elf(b"stub\0" + zlib.compress(noise)[2:-4])}, {}, SHUT),
        ("something behind the end of a program", {"f": elf(b"stub\0", b"hsqs" + noise[:500])}, {}, SHUT),
        ("a small damaged zlib stream in a program", {"f": elf(b"a\0" + zlib.compress(noise[:200] + line + noise[200:500])[:-150] + bytes(9))}, {}, FOUND),
        ("a member a zip's directory leaves out", {"f.zip": left_out(b"clean\n")}, {}, SHUT),
        # Files of a kind the scan does not know, whatever is in them.
        ("a file of no known kind", {"f": b"\1\2\3" + noise[:99]}, {}, SHUT),
        ("raw deflate data", {"f": zlib.compress(many)[2:-4]}, {}, SHUT),
        ("an unknown file in a gzip file", {"f.gz": gzip.compress(b"\1\2\3" + noise[:99])}, {}, SHUT),
        ("a database file", {"f.db": b"SQLite format 3\0" + bytes(99)}, {}, SHUT),
        ("a WOFF2 font", {"f.woff2": b"wOF2\0\1\0\0" + noise[:99]}, {}, SHUT),
        ("text in an old 8-bit code", {"f": "gr\u00fc\u00dfe\n".encode("latin-1")}, {}, SHUT),
        ("a PNG with a chunk nobody knows", {"f.png": png(b"zzZz", noise[:99])}, {}, SHUT),
        ("a PNG with something behind its end", {"f.png": png(b"tEXt", b"a\0b") + noise[:99]}, {}, SHUT),
        ("PostScript", {"f.ps": b"%!PS-Adobe-3.0\n"}, {}, SHUT),
        # Names in the parts of files that are known.
        ("a clean program, JPEG, WebP, font and translation", {"a": elf(b"\0abc\0"), "b": picture(b"jpeg", b"hi"), "c": picture(b"webp", b"hi"),
                                                               "d": font(b"Free"), "e": translation(b"Close")}, {}, FINE),
        ("a note in a JPEG", {"f.jpg": picture(b"jpeg", b"by " + name)}, {}, FOUND),
        ("a UTF-16 note in a WebP picture", {"f.webp": picture(b"webp", b"UNICODE\0" + FAMILY.encode("utf-16-le"))}, {}, FOUND),
        ("the name table of a font", {"f.ttf": font(name)}, {}, FOUND),
        ("a string of a Qt translation, short word", {"f.qm": translation(b"by zqx")}, short, FOUND),
        ("an Exif note ImageMagick wrote into a PNG as hex", {"f.png": png(b"zTXt", b"Raw profile type exif\0\0" + zlib.compress(b"\nexif\n  40\n" + line.hex().encode()))}, {}, FOUND),
        ("UTF-32 strings in a program", {"f": elf(FAMILY.encode("utf-32-le"))}, {}, FOUND),
        ("an 8-bit name in a program", {"f": elf(b"\0by " + "M\u00fcllerzz".encode("latin-1") + b"\0")}, accent, FOUND),
        ("a name without its accent", {"f": b"by Muellerzz\n"}, accent, FOUND),
        ("the start of a name in machine code", {"f": elf(b"\x48\xb8Zzfamily\x48\x89\x04\x24\xc7\x44\x24\x08name")}, {}, FOUND),
        # The same letters written another way.
        ("a name in base64", {"f": b"key: " + base64.b64encode(b"user=" + name) + b"\n"}, {}, FOUND),
        ("a gzip file in base64, on wrapped lines", {"f": base64.encodebytes(gzip.compress(noise[:200] + line))}, {}, FOUND),
        ("a gzip file in base64, in the strings of a script",
         {"f.py": b"x = (" + b"\n     ".join(b"b'%s'" % x for x in base64.encodebytes(gzip.compress(noise[:200] + line)).splitlines()) + b")\n"}, {}, FOUND),
        ("a picture in an SVG", {"f.svg": b"<image href='data:image/png;base64," + base64.b64encode(png(b"zTXt", b"Author\0\0" + zlib.compress(line * 9))) + b"'/>"}, {}, FOUND),
        ("a name in hex", {"f": b"id " + name.hex().encode() + b"\n"}, {}, FOUND),
        ("a name as a list of bytes", {"f.c": b"char x[] = {" + b", ".join(b"0x%02x" % c for c in name) + b"};\n"}, {}, FOUND),
        ("a name with escapes of C", {"f": b'"Zz\\x66amily\\156ame"\n'}, {}, FOUND),
        ("a name with an escape of the web", {"f": b"%5Azfamilyname\n"}, {}, FOUND),
        ("a name with an escape of HTML", {"f": b"Zz&#102;amilyname\n"}, {}, FOUND),
        ("a name in quoted-printable", {"f": b"by Zzfamil=\nyn=61me\n"}, {}, FOUND),
        ("a name with a zero-width space", {"f": "Zzfamily\u200bname\n".encode()}, {}, FOUND),
        ("a name with a ligature", {"f": "Zz\ufb01sher\n".encode()}, {"NYX_SCAN_GECOS": "Zed Zzfisher"}, FOUND),
        ("a name with markup in it", {"f.html": b"<b>Zzfamily</b>name\n"}, {}, FOUND),
        ("a phrase over two strings", {"f.po": b'msgid "my secret "\n"garden"\n'}, garden, FOUND),
        ("a name broken in comments", {"f.sql": b"-- by Zzfamily-\n-- name\n"}, {}, FOUND),
        ("a full name with Jr. behind it", {"f": b"by " + name + b"\n"}, {"NYX_SCAN_GECOS": f"Zed {FAMILY} Jr."}, FOUND),
        ("ROT13 is no way anybody writes a name", {"f": codecs.encode(FAMILY, "rot13").encode()}, {}, FINE),
    ]
    scan_cases(lab, cases)


def part5_kinds(lab: Lab) -> None:
    say("5b. the scan itself: cursors, sounds, keys, tokens, the build record")
    name = FAMILY.encode()
    many = (FAMILY + " made this\n").encode() * 20
    short = {"NYX_PERSONAL_WORDS": "zqx"}
    wg = base64.b64encode(bytes(range(32)))
    slashed = base64.b64encode(b"\xff" * 9 + bytes(range(23))).decode()  # a key that starts with ////
    web = "aB3_" * 5 + "aB"
    cases: list[Case] = [
        # From the third review (VER-0325).
        ("a clean cursor, WAV and Ogg Vorbis sound", {"left_ptr": cursor(), "noted": cursor(b"by Joseph Anthony"), "a.wav": wav(),
                                                      "b.wav": wav(wav_note(b"Joseph Anthony"), riff(b"fact", bytes(4))),
                                                      "c.oga": vorbis(b"encoder=Lavc"), "d.oga": vorbis(b"TITLE=" + b"la " * 900, room=3)}, {}, FINE),
        ("the comment of a cursor", {"left_ptr": cursor(b"by " + name)}, {}, FOUND),
        ("the comment of a cursor, short word", {"left_ptr": cursor(b"by zqx")}, short, FOUND),
        ("the comment of a cursor, in base64", {"left_ptr": cursor(base64.b64encode(b"user=" + name))}, {}, FOUND),
        ("a gzip file in the comment of a cursor", {"left_ptr": cursor(gzip.compress(many))}, {}, FOUND),
        ("a cursor with something behind its end", {"left_ptr": cursor(behind=b"more")}, {}, SHUT),
        ("a cursor with something between its parts", {"left_ptr": cursor(b"note", between=b"more")}, {}, SHUT),
        ("a cursor with a part nobody knows", {"left_ptr": cursor(kind=0xFFFD0003)}, {}, SHUT),
        ("a cursor cut short", {"left_ptr": cursor()[:-3]}, {}, SHUT),
        ("a note in a WAV sound", {"a.wav": wav(wav_note(b"by " + name))}, {}, FOUND),
        ("a note in a WAV sound, short word", {"a.wav": wav(wav_note(b"by zqx"))}, short, FOUND),
        ("a UTF-16 note in a WAV sound", {"a.wav": wav(wav_note(FAMILY.encode("utf-16-le")))}, {}, FOUND),
        ("a gzip file among the samples of a WAV sound", {"a.wav": wav(samples=(bytes(40) + gzip.compress(many)).ljust(400, b"\0"))}, {}, FOUND),
        ("a WAV sound with a part nobody knows", {"a.wav": wav(riff(b"zzzz", b"note"))}, {}, SHUT),
        ("a WAV sound with a list that is no list of texts", {"a.wav": wav(riff(b"LIST", b"adtlnote"))}, {}, SHUT),
        ("a WAV sound with something behind its end", {"a.wav": wav() + b"more"}, {}, SHUT),
        ("a WAV sound that is packed", {"a.wav": wav(code=0x55)}, {}, SHUT),
        ("a WAV sound cut short", {"a.wav": wav()[:-3]}, {}, SHUT),
        ("a note in an Ogg sound", {"a.oga": vorbis(b"ARTIST=" + name)}, {}, FOUND),
        ("a note in an Ogg sound, short word", {"a.oga": vorbis(b"TITLE=x", b"ARTIST=zqx")}, short, FOUND),
        ("a note in an Ogg sound, in base64", {"a.oga": vorbis(b"NOTE=" + base64.b64encode(b"user=" + name))}, {}, FOUND),
        ("the maker of an Ogg sound", {"a.oga": vorbis(maker=b"made by " + name)}, {}, FOUND),
        ("a note cut in two by the pages of an Ogg sound", {"a.oga": vorbis(b"N=" + b"x " * 113 + name + b" y" * 99, room=1)}, {}, FOUND),
        ("an Ogg sound with a picture in its notes", {"a.oga": vorbis(b"metadata_block_picture=AAAA")}, {}, SHUT),
        ("something behind the notes of an Ogg sound", {"a.oga": vorbis(end=b"\1more")}, {}, SHUT),
        ("an Ogg sound with something behind its end", {"a.oga": vorbis() + b"more"}, {}, SHUT),
        ("a second sound in an Ogg file", {"a.oga": vorbis() + vorbis(serial=8)}, {}, SHUT),
        ("an Ogg sound with a byte changed", {"a.oga": vorbis().replace(b"sound", b"sOund")}, {}, SHUT),
        ("an Ogg sound cut short", {"a.oga": vorbis(room=1)[:-(28 + 6)]}, {}, SHUT),
        ("an Ogg file that is Opus", {"a.opus": vorbis(first=b"OpusHead")}, {}, SHUT),
        ("a GIF, an MP3, an MP4 and a WebM", {"a.gif": b"GIF89a" + bytes(20), "b.mp3": b"ID3" + bytes(20), "c.mp4": b"\0\0\0\x20ftypisom" + bytes(20),
                                              "d.webm": b"\x1aE\xdf\xa3" + bytes(20)}, {}, SHUT),
        # Browser extensions (T-0234).
        ("a clean browser extension", {"a.crx": extension(lab, b"clean\n")}, {}, FINE),
        ("a name in a browser extension", {"a.crx": extension(lab, many)}, {}, FOUND),
        ("a browser extension with a byte changed", {"a.crx": extension(lab, b"clean\n")[:-1] + b"\1"}, {}, SHUT),
        ("a browser extension with something behind its end", {"a.crx": extension(lab, b"clean\n", behind=b"more")}, {}, SHUT),
        ("a browser extension with more in its head", {"a.crx": extension(lab, b"clean\n", head=b"\x1a\4more")}, {}, SHUT),
        ("a browser extension with another id", {"a.crx": extension(lab, b"clean\n", ident=b"sixteen letters.")}, {}, SHUT),
        # Keys and tokens, whoever they belong to.
        *((f"a private key: {what}", {"f": b"note\n" + begin + b"\nAAAA\n"}, {}, FOUND) for what, begin in (
            ("gpg", b"-----BEGIN PGP PRIVATE KEY" + b" BLOCK-----"), ("ssh", b"-----BEGIN OPENSSH PRIVATE" + b" KEY-----"),
            ("RSA", b"-----BEGIN RSA PRIVATE" + b" KEY-----"), ("PKCS 8", b"-----BEGIN PRIVATE" + b" KEY-----"),
            ("PKCS 8 with a password", b"-----BEGIN ENCRYPTED PRIVATE" + b" KEY-----"), ("PuTTY", b"PuTTY-User-Key" + b"-File-3: ssh-ed25519"),
            ("the store of gpg", b"(21:protected-private" + b"-key(3:ecc"), ("ssh without its first line", b"b3BlbnNzaC1r" + b"ZXktdjEAAAAA"))),
        ("a private key in a program", {"f": elf(b"\0-----BEGIN PRIVATE" + b" KEY-----\nAAAA\0")}, {}, FOUND),
        ("a private key in a program, UTF-16", {"f": elf("\0-----BEGIN PRIVATE KEY-----\n".encode("utf-16-le"))}, {}, FOUND),
        ("a private key in base64", {"f": base64.b64encode(b"-----BEGIN EC PRIVATE" + b" KEY-----\nAAAA")}, {}, FOUND),
        ("a private key in a string of json", {"f": json.dumps({"k": "-----BEGIN PRIVATE" + " KEY-----\nAAAA\n"}).encode()}, {}, FOUND),
        ("a private key in a gzip file", {"f.gz": gzip.compress(b"-----BEGIN PRIVATE" + b" KEY-----\nAAAA")}, {}, FOUND),
        ("a gpg private key that is not text", {"f.gpg": b"\x94\x05\x04abcd"}, {}, SHUT),
        ("a public key, and code that looks for private ones", {"a": b"-----BEGIN PGP PUBLIC KEY BLOCK-----\nAAAA\n", "b": b'r"-----BEGIN [^-]*(?:PRIVATE KEY|TOKEN)"\n',
                                                                "c": b"Keep your private key safe.\n"}, {}, FINE),
        *((f"an API token: {start}", {"f": b"key = '" + (start + rest).encode() + b"'\n"}, {}, FOUND) for start, rest in (
            ("ghp_", "aB3" * 12), ("github_pat_", "aB3_" * 20), ("glpat-", "aB3-" * 5), ("AKIA", "ABCD2345" * 2), ("sk-ant-", "api03-" + "aB3" * 9),
            ("sk-proj-", "aB3" * 9), ("sk-", "aB3" * 16), ("xoxb-", "123456-" * 4), ("AIza", "aB3_x" * 7), ("npm_", "aB3" * 12), ("hf_", "aB" * 17),
            ("tskey-", "auth-aB3aB3aB3"), ("12345678:AA", "aB3" * 11), ("https://hooks.slack.com/services/", "T01/B01/aB3"),
            ("eyJ", "hbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3OCJ9." + "aB3" * 9))),
        # The rest of the fourth review (VER-0329). Made up here: no line of this file has the shape of a key.
        *((f"a private key without a first line: {what}", {"f": data}, {}, FOUND) for what, data in (
            ("age, the newer form", b"# created\nAGE-SECRET" + b"-KEY-PQ-1" + b"QPZRY9X8GF" * 6 + b"\n"), ("age, the older form", b"AGE-SECRET" + b"-KEY-1" + b"QPZRY9X8GF" * 6),
            ("WireGuard", b"[Interface]\nPrivate" + b"Key = " + wg + b"\n"), ("WireGuard, shared", b"[Peer]\nPreshared" + b"Key=" + wg + b"\n"),
            ("WireGuard, NetworkManager", b"private" + b"-key=" + wg + b"\n"), ("WireGuard, a variable", b"WIREGUARD_PRIVATE" + b"_KEY='" + wg + b"'\n"),
            ("a JSON web key", jwk({"kty": "OKP", "crv": "Ed25519", "x": "aB3" * 14, "d": "aB3_" * 11})),
            ("a JSON web key, d first", jwk({"d": "aB3_" * 11, "kty": "EC", "x": "aB3" * 14}, indent=2)),
            ("a shared JSON web key", jwk({"kty": "oct", "k": "aB3_" * 11})),
            ("a JSON web key in a string of json", json.dumps({"key": jwk({"kty": "RSA", "n": "aB3" * 99, "d": "aB3" * 99}).decode()}).encode()))),
        ("a public WireGuard key, a public JSON web key, and words about keys", {"a": b"[Peer]\nPublicKey = " + wg + b"\n", "b": jwk({"kty": "OKP", "x": "aB3" * 14}),
            "c": b"PrivateKey = <your key>\nprivate_key = load(path)\n", "d": b'{"d": "M' + b"10h20v30" * 9 + b'z"} {"kty": "none"}\n'}, {}, FINE),
        *((f"an API token right behind {what}", {"f": b'{"a": "x' + mark + b"ghp" + b"_" + b"aB3" * 12 + b'"}\n'}, {}, FOUND) for what, mark in (
            ("an escaped line end", b"\\n"), ("an escaped tab", b"\\t"), ("a line end escaped twice", b"\\\\n"), ("a line end as a number", b"\\u000a"), ("an escaped NUL", b"\\0"))),
        ("a listed short word right behind an escaped line end", {"f": b'{"a": "x\\nzqx"}\n'}, {"NYX_PERSONAL_WORDS": "zqx"}, FOUND),
        ("a listed short word right behind an escaped tab, in a program", {"f": elf(b"\0by\\tzqx made this\0")}, {"NYX_PERSONAL_WORDS": "zqx"}, FOUND),
        ("a longer word that ends in a listed one, with a backslash further on", {"f": b"nzqx \\n anzqx\n"}, {"NYX_PERSONAL_WORDS": "zqx"}, FINE),
        # The second round (VER-0340): as many ways to write a key as people use, each a file of its own.
        *((f"a WireGuard key: {form!r}", {"f": form.replace("@", wg.decode()).encode()}, {}, FOUND) for form in WIREGUARD),
        *((f"a JSON web key: {form[:90]!r}", {"f": form.replace("%", web).encode()}, {}, FOUND) for form in WEB_KEYS),
        *((f"no private key: {form[:90]!r}", {"f": form.replace("%", web).replace("@", wg.decode()).encode()}, {}, FINE) for form in NOT_PRIVATE),
        *((f"{what}, json in json {n} times", {"f": nested(text, n).encode()}, {}, FOUND) for n in (1, 2, 3) for what, text in (
            ("a WireGuard key", json.dumps({"privateKey": wg.decode()})), ("a WireGuard file", f"[Interface]\nPrivateKey = {wg.decode()}\n"),
            ("a WireGuard key with its slashes escaped", json.dumps({"privateKey": slashed}).replace("/", "\\/")),
            ("a JSON web key", jwk({"kty": "RSA", "n": "aB3" * 99, "d": "aB3" * 99}, indent=1).decode()), ("a shared JSON web key", "kty: oct\nk: " + web),
            ("an API token", json.dumps({"a": "\nghp" + "_" + "aB3" * 12})), ("an age key", "x\nAGE-SECRET" + "-KEY-1" + "QPZRY9X8GF" * 6))),
        *((f"an API token right behind {what}", {"f": b"echo '" + mark + b"ghp" + b"_" + b"aB3" * 12 + b"'\n"}, {}, FOUND) for what, mark in (
            ("a terminal colour", b"\\033[31m"), ("a colour with its real first byte", b"\x1b[1;31m"), ("the end of a colour", b"\\e[m"), ("a colour of 256", b"\\x1b[38;5;208m"),
            ("\\s", b"\\s"), ("\\c", b"\\c"), ("\\N", b"\\N"))),
        ("a Telegram token right behind a colour", {"f": b"\\033[31m" + b"123456789" + b":AA" + b"aB3" * 11 + b"\n"}, {}, FOUND),
        # The third round (VER-0349): in the address of a bot the token stands right behind the word bot.
        *((f"a Telegram token in an address: {form!r}", {"f": form.replace("@", "123456789" + ":AA" + "aB3" * 11).encode()}, {}, FOUND) for form in (
            "https://api.telegram.org/bot@/sendMessage", "https://api.telegram.org/file/bot@/photos/file_1.jpg", 'curl -s "https://api.telegram.org/bot@/getMe"\n',
            'curl -s "https://api.telegram.org/bot${TG_TOKEN:-@}/getMe"\n', '{"url": "https:\\/\\/api.telegram.org\\/bot@\\/getMe"}')),
        ("the address of a Telegram bot without its token", {"f": b"https://api.telegram.org/bot<token>/getMe https://api.telegram.org/bot${TG_TOKEN}/getMe\n"
                                                                  b"https://api.telegram.org/bot123456789" + b":AAshort/getMe\n"}, {}, FINE),
        ("a word that ends in the start of a token", {"f": b"item" + b"ghp" + b"_" + b"aB3" * 12 + b" 31m-ta" + b"sk-" + b"aB3" * 16 + b"\n"}, {}, FINE),
        *((f"a listed word whose first letter follows a backslash and whose second is a code, in {what}", {"f": data}, {"NYX_PERSONAL_WORDS": "nolan"}, FOUND) for what, data in (
            ("a text", b"C:\\n%6flan\n"), ("a program", elf(b"\0at C:\\n%6flan here\0")))),
        ("words that look a little like tokens", {"f": b"task-" + b"a" * 60 + b" disk-by-partuuid sk-SK npm_config_cache ghp_short AIzawa 12:AA eyJ.eyJ\n"}, {}, FINE),
        ("an address of the network, once it is listed", {"f": b"ssh 192.0.2.7\n"}, {"NYX_PERSONAL_WORDS": "192.0.2.7"}, FOUND),
        ("a private e-mail address, once it is listed", {"f": b"to: zz.top@example.invalid\n"}, {"NYX_PERSONAL_WORDS": "nas.lan, zz.top@example.invalid"}, FOUND),
        # The build record.
        ("a package that lists the programs of the build machine", {"x-1-1-any.pkg.tar.zst": fake_package("installed = zlib-1-1-x86_64\ninstalled = secret-tool-1-1-any\n")}, {}, FOUND),
        ("a package that lists what it needs", {"x-1-1-any.pkg.tar.zst": fake_package("installed = qt6-base-6.1-1-x86_64\ninstalled = cmake-4-1-x86_64\n", {
            ".PKGINFO": b"pkgname = x\ndepend = qt6-base>=6.1\nmakedepend = cmake\n"})}, {}, FINE),
    ]
    scan_cases(lab, cases)


def part5_folder(lab: Lab) -> None:
    say("5c. the scan itself: long lists, links, word lists")
    # A long list says that it was cut.
    env = {"PATH": "/usr/bin:/bin", "LANG": "C.UTF-8", "NYX_SCAN_ACCOUNT": ACCOUNT, "NYX_SCAN_GECOS": f"Zed {FAMILY}",
           "NYX_SCAN_HOMES": str(lab.home), "NYX_SCAN_HOSTS": HOST, "NYX_PERSONAL_WORDS": PRIVATE}
    privacy = scanner(lab)
    for count, want in ((60, 0), (67, 7)):
        folder = lab.fresh("many")
        for i in range(count):
            write(folder / f"n{i}", FAMILY)
        said = run("python3", "-I", privacy, "scan", folder, env=env).stderr
        check(said.count(" holds ") == 60 and (f"and {want} more" in said if want else " more" not in said), f"{count} findings: 60 are shown, and how many are not", said)

    # The real pictures, cursors, sounds, fonts and browser extensions of this tree: nothing honest is refused.
    kinds = [REPO / d for d in ("icons", "sounds", "fonts", "chromium") if (REPO / d).is_dir()]
    r = run("python3", "-I", privacy, "scan", *kinds, env=env)
    check(bool(kinds) and r.returncode == 0, f"every file under {', '.join(k.name for k in kinds)} passes", r.stderr)

    # A folder given as a link is searched, as rsync DIR/ sends what is in it.
    real = lab.fresh("folder")
    write(real / "x86_64" / "note", FAMILY)
    link = lab.fresh("link")
    link.symlink_to(real)
    check(run("python3", "-I", privacy, "scan", link, env=env).returncode == 1, "refused: a folder behind a link")
    for what, words in (("quotes", f'"{PRIVATE}"'), ("a tab between words", f"one\t{PRIVATE}"), ("a dash in front", f"- {PRIVATE}")):
        r = run("python3", "-I", privacy, "words", env={**env, "NYX_PERSONAL_WORDS": words})
        check(r.returncode == 2 and "not part of a word" in r.stderr, f"a word list that would match nothing is refused: {what}", r.stderr)


def part6(lab: Lab) -> None:
    say("6. whole releases that got past the first two scans")
    pub = {"NYXUS_REPO_HOST": "nowhere:repo"}

    def published() -> bool:
        sent = lab.rsync_log.exists()
        lab.rsync_log.unlink(missing_ok=True)
        return sent

    published()
    src = lab.source()
    real = lab.fresh("real")
    lab.signed(real / "x86_64" / "nyxus-apps-0.1-1-any.pkg.tar.zst", fake_package(f"startdir = {lab.home}/b\n"))
    link = lab.fresh("repo-link")
    link.symlink_to(real)
    r = lab.release(src, link, "--publish", env=pub)
    check(r.returncode != 0 and "nothing was published" in r.stderr and not published(),
          "an old leaking package is refused when --repo is a link to its folder", f"rc={r.returncode}\n{r.stderr}")
    clean = lab.fresh("clean")
    clean.mkdir()
    link = lab.fresh("repo-link")
    link.symlink_to(clean)
    r = lab.release(src, link, "--publish", env=pub)
    sent = lab.rsync_log.read_text() if lab.rsync_log.exists() else ""
    check(r.returncode == 0 and f"{clean}/ " in sent and str(link) not in sent and published(),
          "a clean folder behind a link is published by its real path", f"{sent}\n{r.stderr}")

    repo = lab.fresh("repo")
    r = lab.release(lab.source({"bin/note": b"x\0" + PRIVATE.encode("utf-16-le") + b"\0\0"}), repo, "--publish", env=pub)
    refused(r, repo, "a listed word as UTF-16", "NYX_PERSONAL_WORDS")
    check(not published(), "and nothing was published")


def part6_database(lab: Lab) -> None:
    say("6c. whole releases: old entries in the database")
    # The database: an old entry that --only would leave in it, signed again.
    src = lab.source(pkgdesc=f"tool of {FAMILY}")
    repo = lab.fresh("repo")
    r = lab.release(src, repo, env={"LAB_GECOS": "Zed Otherperson"})
    db = repo / "x86_64" / "nyxus.db.tar.gz"
    check(r.returncode == 0 and FAMILY in must("bsdtar", "-xOf", db), "a database with a private description, from before", r.stderr)
    lab.commit(src, "packaging: plain description", {
        f"packaging/{p}/PKGBUILD": (src / f"packaging/{p}/PKGBUILD").read_text().replace(FAMILY, "nobody") for p in PKGS})
    before = {p.name: p.read_bytes() for p in (repo / "x86_64").iterdir()}
    r = lab.release(src, repo, only=("nyxus-tools",))
    check(r.returncode != 0 and "old entries" in r.stderr and {p.name: p.read_bytes() for p in (repo / "x86_64").iterdir()} == before,
          "--only does not sign a database again that keeps an old private entry", f"rc={r.returncode}\n{r.stderr}")
    r = lab.release(src, repo)
    check(r.returncode == 0 and FAMILY not in must("bsdtar", "-xOf", db), "releasing both packages replaces the entries", r.stderr)
    r = lab.release(src, repo, only=("nyxus-tools",))
    check(r.returncode == 0, "and --only works again after that", r.stderr)


def part6_owner(lab: Lab) -> None:
    say("6d. whole releases: who owns the files of the database")
    pub = {"NYXUS_REPO_HOST": "nowhere:repo"}
    # The database archives say who owns their files. The account is a made-up one everywhere else in this test, so here
    # the release runs as the account that is really running it.
    src = lab.source()
    repo = lab.fresh("repo")
    me = lab.fresh("me")
    for tool in ("id", "getent"):
        write(me / tool, f'#!/bin/sh\nexec /usr/bin/{tool} "$@"\n', 0o755)
    r = lab.release(src, repo, "--publish", env=pub, path=me)
    check(r.returncode == 0 and lab.rsync_log.exists(), "a clean release of the account really running it is published", r.stderr)
    owners = set()
    for f in (repo / "x86_64").glob("nyxus.*.tar.gz"):
        with tarfile.open(f) as t:
            owners |= {(m.uname, m.gname, m.uid, m.gid) for m in t}
    check(owners == {("root", "root", 0, 0)}, "the database archives do not name the account", len(owners))


def part6_words(lab: Lab) -> None:
    say("6b. whole releases: the word list, and a package that is a link")
    pub = {"NYXUS_REPO_HOST": "nowhere:repo"}

    def published() -> bool:
        sent = lab.rsync_log.exists()
        lab.rsync_log.unlink(missing_ok=True)
        return sent

    src = lab.source()
    # The word list.
    for sep in (",", "; "):
        repo = lab.fresh("repo")
        r = lab.release(lab.source({"bin/note": f"by {FAMILY} for {PRIVATE}\n"}), repo, "--publish", only=("nyxus-tools",),
                        env={**pub, "LAB_GECOS": "Zed", "NYX_PERSONAL_WORDS": sep.join((FAMILY, PRIVATE))})
        refused(r, repo, f"a word list separated by {sep!r}", "holds a word of NYX_PERSONAL_WORDS")
        check("2 word(s) of NYX_PERSONAL_WORDS (0 of them" in r.stdout and FAMILY not in r.stdout + r.stderr and PRIVATE not in r.stdout + r.stderr,
              "and the release says how many words it looks for, not which", r.stdout)
        check(not published(), "and nothing was published")
    for what, words in (("no word list", ""), ("a word list of nothing but separators", " \n|,;\n ")):
        repo = lab.fresh("repo")
        r = lab.release(src, repo, "--publish", env={**pub, "NYX_PERSONAL_WORDS": words})
        check(r.returncode != 0 and "--publish needs NYX_PERSONAL_WORDS" in r.stderr and not repo.exists() and not published(),
              f"--publish is refused before anything is built: {what}", f"rc={r.returncode}\n{r.stderr}")
    repo = lab.fresh("repo")
    r = lab.release(src, repo, env={"NYX_PERSONAL_WORDS": ""})
    check(r.returncode == 0 and "NYX_PERSONAL_WORDS is not set" in r.stdout, "without --publish an empty list is a note", r.stderr)
    for what, words in (("a broken pattern", "("), ("a pattern, which would be looked for letter by letter", "priv.*app")):
        repo = lab.fresh("repo")
        refused(lab.release(src, repo, env={"NYX_PERSONAL_WORDS": words}), repo, f"{what} as a word", "write plain words")
    repo = lab.fresh("repo")
    refused(lab.release(lab.source({"bin/note": f"{PRIVATE}\n"}), repo, env={"NYX_PERSONAL_WORDS": f"otherword\n{PRIVATE}\n"}),
            repo, "a word of a list with one word on each line", "NYX_PERSONAL_WORDS")

    # A current package that is a link: repo-add reads what it points to, so that is what is searched.
    src = lab.source()
    good = lab.fresh("repo")
    lab.release(src, good)
    if pkg_files(good, "nyxus-apps"):
        n = pkg_files(good, "nyxus-apps")[0].name
        away = lab.fresh("elsewhere")
        lab.signed(away / n, fake_package(f"startdir = {lab.home}/b\n"))
        repo = lab.fresh("repo")
        (repo / "x86_64").mkdir(parents=True)
        for f in (n, f"{n}.sig"):
            (repo / "x86_64" / f).symlink_to(away / f)
        r = lab.release(src, repo)
        check(r.returncode != 0 and ".BUILDINFO holds the home path" in r.stderr and not pkg_files(repo, "nyxus-tools"),
              "refused, nothing copied: a package in the repo that is a link to a leaking one", f"rc={r.returncode}\n{r.stderr}")


def part7(lab: Lab) -> None:
    say("7. the user guide, and the tools that read a PDF")
    pub = {"NYXUS_REPO_HOST": "nowhere:repo"}
    # The guide as it is really made, with one more line in it.
    tree = lab.fresh("guide")
    guide = (REPO / "docs" / "USER-GUIDE.md").read_text()
    write(tree / "docs" / "USER-GUIDE.md", f"{guide}\n\nQuestions: ask {FAMILY}, whose files are in {lab.home}/{PRIVATE}.\n")
    write(tree / "quickshell" / "firstrun-guide.py", (REPO / "quickshell" / "firstrun-guide.py").read_bytes())
    made = run("python3", tree / "quickshell" / "firstrun-guide.py")
    if made.returncode:
        say("  note python-reportlab or the Inter font is not here: the guide could not be made, part 5 has other PDFs")
    else:
        data = (tree / "quickshell" / "firstrun-user-guide.pdf").read_bytes()
        repo = lab.fresh("repo")
        r = lab.release(lab.source({"bin/guide.pdf": data}), repo, "--publish", env=pub, only=("nyxus-tools",))
        refused(r, repo, "a line with a private name in the user guide PDF", "PDF text) holds")
        check(not lab.rsync_log.exists(), "and nothing was published")
    repo = lab.fresh("repo")
    r = lab.release(lab.source({"bin/guide.pdf": (REPO / "quickshell" / "firstrun-user-guide.pdf").read_bytes()}), repo, only=("nyxus-tools",))
    check(r.returncode == 0 and len(pkg_files(repo)) == 1, "the guide that is shipped passes", r.stderr)

    repo = lab.fresh("repo")
    two = gzip.compress(os.urandom(300)) + gz_named(FAMILY.encode() + b".txt")
    r = lab.release(lab.source({"bin/note.gz": two}), repo, "--publish", env=pub, only=("nyxus-tools",))
    refused(r, repo, "a name in the header of a second gzip member", "name of the account holder")
    check(not lab.rsync_log.exists(), "and nothing was published")
    repo = lab.fresh("repo")
    r = lab.release(lab.source({"bin/note": b"\1\2\3" + bytes(range(256))}), repo, "--publish", env=pub, only=("nyxus-tools",))
    refused(r, repo, "a file of a kind the scan does not know", "a kind of file the scan does not know")

    # Without one of the PDF tools there is no release at all.
    src = lab.source()
    for tool in ("pdftotext", "pdfinfo"):
        most = lab.fresh("most")
        most.mkdir()
        for f in Path("/usr/bin").iterdir():
            if f.name != tool:
                (most / f.name).symlink_to(f)
        repo = lab.fresh("repo")
        r = lab.release(src, repo, env={"PATH": f"{lab.bin}:{most}"}, only=("nyxus-tools",))
        check(r.returncode != 0 and f"{tool} is not installed" in r.stderr and not repo.exists(), f"no release without {tool}", r.stderr)


def part8(lab: Lab) -> None:
    say("8. the build record, and what pacman says to such a package")
    src = lab.source()
    (src / "packaging/nyxus-tools/PKGBUILD").write_text((src / "packaging/nyxus-tools/PKGBUILD").read_text().replace(
        "license=(GPL)", "license=(GPL)\ndepends=('bash>=5' 'sh')\nmakedepends=(git zz-not-installed)"))
    write(src / "packaging/nyxus-apps/skel/.config/a.conf", "a folder beside the PKGBUILD, as nyxus-desktop-defaults has\n")
    lab.git(src, "add", "-A")
    lab.git(src, "commit", "-qam", "packaging: dependencies")
    repo = lab.fresh("repo")
    r = lab.release(src, repo)
    check(r.returncode == 0 and len(pkg_files(repo)) == 2, "the release runs", r.stderr)
    for pkg, want in (("nyxus-tools", ["bash", "git"]), ("nyxus-apps", [])):
        for f in pkg_files(repo, pkg):
            record = member(f, ".BUILDINFO").decode()
            listed = [x.split(" = ")[1] for x in record.splitlines() if x.startswith("installed = ")]
            have = ["{}-{}-{}".format(*must("bash", "-c", f"LC_ALL=C pacman -Qi {n} | sed -n 's/^\\(Name\\|Version\\|Architecture\\) *: //p'").split()) for n in want]
            check(listed == have and "\nbuildtool = makepkg" in record, f"{pkg}: .BUILDINFO names only the declared build dependencies", record)
    # A person's own makepkg.conf is read, but its PACMAN does not bring the long list back (VER-0329).
    write(lab.home / ".makepkg.conf", "PACMAN=/usr/bin/pacman\nBUILDENV=(!distcc !color !ccache !check !sign)\n")
    own = lab.fresh("repo")
    r = lab.release(src, own, only=("nyxus-tools",))
    (lab.home / ".makepkg.conf").unlink()
    record = member(pkg_files(own)[0], ".BUILDINFO").decode() if r.returncode == 0 else r.stderr
    check("\nbuildenv = !check\n" in record and [x.split("-")[0] for x in record.splitlines() if x.startswith("installed = ")] == ["installed = bash", "installed = git"],
          "also with PACMAN= in the person's own makepkg.conf, which is still read", record)
    # The json has the time of the world, not of the machine.
    made = json.loads((repo / "x86_64" / "nyxus.changelog.json").read_text())["generated"]
    check(made.endswith("+00:00"), "the json has its time in UTC", made)
    far = lab.fresh("repo")
    r = lab.release(src, far, env={"TZ": "Asia/Kathmandu"}, only=("nyxus-apps",))
    made = json.loads((far / "x86_64" / "nyxus.changelog.json").read_text())["generated"] if r.returncode == 0 else r.stderr
    check(made.endswith("+00:00"), "also on a machine with another time zone", made)

    # pacman, in a root of its own: it checks the signed database and packages, installs them, and checks every file.
    root, ring = lab.fresh("root"), lab.fresh("ring")
    for d in ("var/lib/pacman", "cache", "hooks"):
        (root / d).mkdir(parents=True)
    ring.mkdir(mode=0o700)
    gpg = {"PATH": "/usr/bin:/bin", "GNUPGHOME": str(ring)}
    must("gpg", "--batch", "--import", src / "packaging/keys/nyxus-signing.asc", env=gpg)
    subprocess.run(["gpg", "--batch", "--import-ownertrust"], input=f"{lab.fpr}:6:\n", text=True, env=gpg, capture_output=True, check=True)
    conf = lab.fresh("pacman.conf")
    write(conf, f"[options]\nArchitecture = auto\nSigLevel = Required DatabaseRequired\nDisableSandbox\n[nyxus]\nServer = file://{repo}/x86_64\n")

    def pacman(*args: str) -> subprocess.CompletedProcess[str]:
        return run("fakeroot", "--", "pacman", "--config", conf, "--root", root, "--dbpath", root / "var/lib/pacman", "--gpgdir", ring, "--cachedir",
                   root / "cache", "--hookdir", root / "hooks", "--logfile", root / "log", "--noconfirm", *args, env={"PATH": "/usr/bin:/bin", "LANG": "C.UTF-8"})
    r = pacman("-Sydd", *PKGS)
    check(r.returncode == 0 and (root / "usr/share/nyxus-tools/tool").exists(), "pacman takes both packages out of the signed database", r.stdout + r.stderr)
    r = pacman("-Qkk", *PKGS)
    check(r.returncode == 0 and r.stdout.count(" 0 altered files") == 2, "and finds every file as its .MTREE says", r.stdout + r.stderr)
    for f in pkg_files(repo, "nyxus-tools"):
        broken = lab.fresh("bad") / f.name
        write(broken, f.read_bytes()[:-1] + b"\0")
        shutil.copy(f"{f}.sig", f"{broken}.sig")
        r = pacman("-Udd", str(broken))
        check(r.returncode != 0 and "signature" in r.stderr and "invalid" in r.stderr, "and refuses a package that was changed after it was signed", r.stdout + r.stderr)
    run("gpgconf", "--homedir", ring, "--kill", "all")


def one_part(part: Callable[[Lab], None]) -> list[str]:
    """One part in a lab of its own."""
    OUT.lines = []
    # Outside every home, as the tool demands of its build folder.
    base = Path(tempfile.mkdtemp(prefix="t0132-", dir="/var/tmp"))
    try:
        try:
            part(Lab(base))
        except Exception as e:  # an old tool can leave nothing to look at
            check(False, f"{part.__name__} could not finish", repr(e))
        finally:
            run("gpgconf", "--homedir", base / "sign", "--kill", "all")  # only the agent of the throwaway key
    finally:
        shutil.rmtree(base, ignore_errors=True)
    return OUT.lines


def main() -> int:
    parts = {p.__name__: p for p in (part1, part1_tag, part2, part3, part3_first, part3_second, part3_words, part3_json, part3_before, part3_publish, part4, part5, part5_kinds, part5_folder, part6, part6_words, part6_database, part6_owner, part7, part8)}
    asked = sys.argv[1:] or list(parts)  # names of parts, to run only those
    with ThreadPoolExecutor(len(parts)) as pool:
        for lines in pool.map(one_part, [parts[name] for name in asked]):
            print("\n".join(lines), flush=True)
    print(f"test_release_privacy: {'PASS' if not FAIL else f'FAIL ({FAIL})'} ({PASS} ok)")
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
