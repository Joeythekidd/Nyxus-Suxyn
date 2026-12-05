"""sec-sigs (Q-032, fix round 1): the Store signs ONLY a reviewed AUR build, through
nyxus-pkgsign-makepkg (the person's own GNUPGHOME is never replaced, D3), refuses an
unreviewed build when pacman requires signatures (D4), and says a package file has no
signature BEFORE asking for a password (D8).

Q-032c: the review fingerprint is taken over the same raw PKGBUILD bytes the build uses (N1:
yay -Gp's header dropped, bytes not text, so CRLF hashes alike), lets makepkg's own pkgver=/pkgrel=
rewrite of a pkgver() package through and nothing else (N2), and the line count is right (N4).
The fixtures in tests/fixtures/aur-yay-bin are REAL: yay 13's `yay -Gp yay-bin` output (header
included) and the PKGBUILD of the AUR clone yay builds from. _pkgbuild is NOT mocked here: a
stand-in helper prints those exact bytes, so a header or text-mode mismatch can not hide."""
import importlib.util
import os
import pathlib
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(HERE))
spec = importlib.util.spec_from_file_location("sio_store", HERE / "store-io.py")
sio = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sio)
SHA = "ab" * 32
TMP = os.environ.get("TMPDIR")


def _conf(level: str) -> str:
    fd, path = tempfile.mkstemp(prefix="pacman-", suffix=".conf", dir=TMP)
    with os.fdopen(fd, "w") as f:
        f.write("[options]\nSigLevel = Required DatabaseOptional\n" + level + "\n[core]\nLocalFileSigLevel = Optional\n")
    return path


def _with(level: str, tools: dict, fn, reviewed: str = SHA):
    conf = _conf(level)
    old_env = os.environ.get("NYXUS_PACMAN_CONF")
    old_root, old_helper, old_rev = sio._root_or_empty, sio.AUR_HELPER, sio.AUR_REVIEWED
    os.environ["NYXUS_PACMAN_CONF"] = conf
    sio._root_or_empty = lambda name: tools[name] if name in tools else old_root(name)
    sio.AUR_HELPER = "/usr/bin/yay"
    sio.AUR_REVIEWED = reviewed
    try:
        return fn()
    finally:
        sio._root_or_empty, sio.AUR_HELPER, sio.AUR_REVIEWED = old_root, old_helper, old_rev
        if old_env is None:
            os.environ.pop("NYXUS_PACMAN_CONF", None)
        else:
            os.environ["NYXUS_PACMAN_CONF"] = old_env
        os.unlink(conf)


def _fake_tool(code: int = 0) -> str:
    fd, path = tempfile.mkstemp(prefix="pkgsign-", dir=TMP)
    with os.fdopen(fd, "w") as f:
        f.write("#!/bin/sh\n[ \"$1\" = fingerprint ] || exit 2\necho ABCDEF\nexit " + str(code) + "\n")
    os.chmod(path, 0o755)
    return path


def _raises(fn, words: str) -> None:
    try:
        fn()
    except RuntimeError as e:
        assert words in str(e), e
    else:
        raise AssertionError("expected a refusal containing %r" % words)


def test_section_matters():
    # only [options] counts; a repo section's LocalFileSigLevel is not the global one
    assert _with("LocalFileSigLevel = Required", {}, lambda: sio._local_sig_required())
    assert not _with("LocalFileSigLevel = Optional", {}, lambda: sio._local_sig_required())
    assert not _with("#LocalFileSigLevel = Required", {}, lambda: sio._local_sig_required())


def test_reviewed_build_signed_by_wrapper():
    tool = _fake_tool()
    try:
        cmd = _with("LocalFileSigLevel = Required",
                    {"nyxus-pkgsign": tool, "nyxus-pkgsign-makepkg": "/usr/local/bin/nyxus-pkgsign-makepkg"},
                    lambda: sio._aur_cmd("-S", "--needed", "foo"))
    finally:
        os.unlink(tool)
    assert cmd[0].endswith("/env") and cmd[1] == "NYXUS_PKGSIGN_REVIEWED=" + SHA, cmd
    assert cmd[2] == "/usr/bin/yay" and cmd[3] == "-S", cmd
    i = cmd.index("--makepkg")
    assert cmd[i + 1] == "/usr/local/bin/nyxus-pkgsign-makepkg" and "--rebuild" in cmd, cmd
    assert cmd[-2:] == ["--needed", "foo"], cmd
    assert not any("GNUPGHOME" in c or c == "--sign" for c in cmd), "D3: the build must keep the person's own GNUPGHOME"
    assert "--sudo" in cmd and "--noconfirm" in cmd


def test_unreviewed_refused_when_required():
    tool = _fake_tool()
    try:
        _raises(lambda: _with("LocalFileSigLevel = Required",
                              {"nyxus-pkgsign": tool, "nyxus-pkgsign-makepkg": "/w"},
                              lambda: sio._aur_cmd("-Sua"), reviewed=""), "only builds you reviewed")
    finally:
        os.unlink(tool)


def test_required_without_key_refuses():
    tool = _fake_tool(1)
    try:
        _raises(lambda: _with("LocalFileSigLevel = Required", {"nyxus-pkgsign": tool, "nyxus-pkgsign-makepkg": "/w"},
                              lambda: sio._aur_cmd("-S", "foo")), "not set up yet")
        _raises(lambda: _with("LocalFileSigLevel = Required", {"nyxus-pkgsign": "", "nyxus-pkgsign-makepkg": ""},
                              lambda: sio._aur_cmd("-S", "foo")), "not set up yet")
    finally:
        os.unlink(tool)


def test_optional_unsigned():
    cmd = _with("LocalFileSigLevel = Optional", {}, lambda: sio._aur_cmd("-Sua"), reviewed="")
    assert cmd[0] == "/usr/bin/yay" and "--makepkg" not in cmd, cmd


def test_local_file_without_sig_refused_before_password():
    d = tempfile.mkdtemp(dir=TMP)
    pkg = os.path.join(d, "foo-1-1-any.pkg.tar.zst")
    open(pkg, "wb").close()
    try:
        _raises(lambda: _with("LocalFileSigLevel = Required", {}, lambda: sio._plan("local", "pacman", [pkg])),
                "no signature")
        cmd = _with("LocalFileSigLevel = Optional", {}, lambda: sio._plan("local", "pacman", [pkg]))
        assert cmd[-1] == pkg and "-U" in cmd, cmd
        open(pkg + ".sig", "wb").close()
        cmd = _with("LocalFileSigLevel = Required", {}, lambda: sio._plan("local", "pacman", [pkg]))
        assert cmd[-1] == pkg and "-U" in cmd, cmd
    finally:
        for f in (pkg, pkg + ".sig"):
            if os.path.exists(f):
                os.unlink(f)
        os.rmdir(d)


FIX = HERE / "tests" / "fixtures" / "aur-yay-bin"
# sha256 of the AUR clone's PKGBUILD (= aur.archlinux.org/cgit/aur.git/plain/PKGBUILD?h=yay-bin)
CLONE_SHA = "62756f781697fae06bfa6edbc3b8b0b04b3bf3f579bd8d5d99512074009f1a26"
# sha256 of the whole `yay -Gp yay-bin` output, header included: the old, wrong fingerprint (N1)
GP_SHA = "851614c47d1fb374f1292a64fbb923c00b5d0ce98734c91fc34108e84b63d4cb"


def _helper_printing(data: bytes) -> tuple[str, str]:
    """A stand-in AUR helper that prints DATA for `-Gp <pkg>` (and fails otherwise)."""
    d = tempfile.mkdtemp(prefix="gp-", dir=TMP)
    out = os.path.join(d, "out")
    with open(out, "wb") as f:
        f.write(data)
    helper = os.path.join(d, "yay")
    with open(helper, "w") as f:
        f.write("#!/bin/sh\n[ \"$1\" = -Gp ] || exit 9\nexec cat '%s'\n" % out)
    os.chmod(helper, 0o755)
    return helper, d


def _with_helper(data: bytes, fn):
    helper, d = _helper_printing(data)
    old = (sio.AUR_HELPER, sio.MOCK)
    sio.AUR_HELPER, sio.MOCK = helper, False
    try:
        return fn()
    finally:
        sio.AUR_HELPER, sio.MOCK = old
        for f in os.listdir(d):
            os.unlink(os.path.join(d, f))
        os.rmdir(d)


def _cmd_json(pkg: str) -> dict:
    import io
    import json
    old_out, old_run = sys.stdout, sio._run
    buf = io.StringIO()
    sys.stdout, sio._run = buf, (lambda *a, **k: "")     # no -Si dependency lookup
    try:
        sio.cmd_pkgbuild(pkg)
    finally:
        sys.stdout, sio._run = old_out, old_run
    return json.loads(buf.getvalue())


def test_n1_real_yay_gp_matches_clone():
    gp, clone = (FIX / "yay-Gp.out").read_bytes(), (FIX / "PKGBUILD").read_bytes()
    assert gp.startswith(b"\n\n# yay-bin\n\n") and gp.endswith(clone), "fixture is not yay 13's -Gp shape"
    assert sio.review_sha(clone) == CLONE_SHA
    raw, err = _with_helper(gp, lambda: sio._pkgbuild("yay-bin"))
    assert not err and raw == clone, (err, raw[:40])
    j = _with_helper(gp, lambda: _cmd_json("yay-bin"))
    assert j["ok"] and j["sha256"] == CLONE_SHA != GP_SHA, j["sha256"]
    assert j["lines"] == clone.count(b"\n") == 42, j["lines"]          # N4: no extra line for the last newline
    assert j["text"] == clone.decode()
    # the gate before the build re-fetches and accepts exactly that fingerprint
    old = sio.AUR_REVIEWED
    try:
        sio.AUR_REVIEWED = CLONE_SHA
        _with_helper(gp, lambda: sio._aur_gate(["yay-bin"]))
        sio.AUR_REVIEWED = GP_SHA
        _raises(lambda: _with_helper(gp, lambda: sio._aur_gate(["yay-bin"])), "changed after you reviewed")
    finally:
        sio.AUR_REVIEWED = old
    # another package's header is not dropped (only yay's exact one for this name)
    raw, _ = _with_helper(gp, lambda: sio._pkgbuild("yay"))
    assert raw == gp


def test_n1_crlf_bytes_not_text():
    clone = (FIX / "PKGBUILD").read_bytes().replace(b"\n", b"\r\n")
    j = _with_helper(b"\n\n# yay-bin\n\n" + clone, lambda: _cmd_json("yay-bin"))
    import hashlib
    assert j["sha256"] == hashlib.sha256(clone).hexdigest() != CLONE_SHA, j["sha256"]
    assert j["lines"] == 42, j["lines"]


def test_n4_line_count():
    for body, n in ((b"a\nb\nc\n", 3), (b"a\nb\nc", 3), (b"one", 1), (b"\n", 1)):
        j = _with_helper(b"\n\n# p\n\n" + body, lambda: _cmd_json("p"))
        assert j["lines"] == n, (body, j["lines"])


VCS = (b"pkgname=foo-git\npkgver=1.0.r3.gabc\npkgrel=2\narch=(any)\nsource=(git+https://example.invalid/foo)\n"
       b"sha256sums=(SKIP)\npkgver() { echo 1.0.r9.gdef; }\npackage() { true; }\n")


def _makepkg_rewrite(raw: bytes, ver: bytes) -> bytes:
    """What pacman's update_pkgver does: mapfile + ${l/#pkgver=*([^ ])/pkgver=V} + pkgrel=1 + printf '%s\\n'."""
    import re
    lines = raw.split(b"\n")
    if lines[-1] == b"":
        lines.pop()
    out = [re.sub(rb"^pkgrel=[^ ]*", b"pkgrel=1", re.sub(rb"^pkgver=[^ ]*", b"pkgver=" + ver, ln)) for ln in lines]
    return b"\n".join(out) + b"\n"


def test_n2_vcs_rewrite_passes_hostile_fails():
    import hashlib
    rev = sio.review_sha(VCS)
    assert rev != hashlib.sha256(VCS).hexdigest()
    after = _makepkg_rewrite(VCS, b"1.0.r9.gdef")
    assert b"pkgver=1.0.r9.gdef\npkgrel=1\n" in after
    assert sio.review_sha(after) == rev
    # comment after the value, quoted values, CRLF, missing last newline: still the same review
    for a, b in ((b"pkgver=1.0 # vcs\n", b"pkgver=2 # vcs\n"), (b"pkgver='1.0'\n", b"pkgver=2\n"),
                 (b"pkgver=1.0\r\n", b"pkgver=2\n")):
        assert sio.review_sha(VCS.replace(b"pkgver=1.0.r3.gabc\n", a)) == sio.review_sha(VCS.replace(b"pkgver=1.0.r3.gabc\n", b)), a
    assert sio.review_sha(VCS.rstrip(b"\n")) == rev
    # anything else on such a line, or anywhere else, still fails
    for bad in (b"pkgver=1.0.r9.gdef;curl${IFS}x|sh\n", b"pkgver=1.0.r9.gdef ;curl x|sh\n", b"pkgver=$(curl x)\n",
                b"pkgver=1.0.r9.gdef\ncurl x|sh\n", b"pkgver='1';curl x\n", b"pkgver=\"1\"x\n", b"pkgver=1&&x\n",
                b"pkgver=1\npkgver=2\n"):
        assert sio.review_sha(after.replace(b"pkgver=1.0.r9.gdef\n", bad)) != rev, bad
    assert sio.review_sha(after.replace(b"pkgrel=1\n", b"pkgrel=1;x\n")) != rev
    assert sio.review_sha(after.replace(b"true", b"curl x|sh")) != rev
    # without a pkgver() function nothing is left out: plain sha256, a pkgver change fails
    plain = VCS.replace(b"pkgver() { echo 1.0.r9.gdef; }\n", b"")
    assert sio.review_sha(plain) == hashlib.sha256(plain).hexdigest()
    assert sio.review_sha(plain.replace(b"pkgver=1.0.r3.gabc", b"pkgver=9")) != sio.review_sha(plain)
    # the masked form can not be produced by a plain file of other bytes (domain prefix)
    assert sio.review_sha(VCS) != hashlib.sha256(b"nyxus-review-vcs-1\n" + VCS).hexdigest()


if __name__ == "__main__":
    test_section_matters(); test_reviewed_build_signed_by_wrapper(); test_unreviewed_refused_when_required()
    test_required_without_key_refuses(); test_optional_unsigned(); test_local_file_without_sig_refused_before_password()
    test_n1_real_yay_gp_matches_clone(); test_n1_crlf_bytes_not_text(); test_n4_line_count()
    test_n2_vcs_rewrite_passes_hostile_fails()
    print("ok: store aur signing (10 tests)")
