"""sec-sigs (Q-032, fix round 1): the Store signs ONLY a reviewed AUR build, through
nyxus-pkgsign-makepkg (the person's own GNUPGHOME is never replaced, D3), refuses an
unreviewed build when pacman requires signatures (D4), and says a package file has no
signature BEFORE asking for a password (D8).

Q-032c: the review fingerprint is taken over the same raw PKGBUILD bytes the build uses (N1:
yay -Gp's header dropped, bytes not text, so CRLF hashes alike) and the line count is right (N4).
Fix round (D1): the fingerprint is the PLAIN sha256 for every package (no regex leaves anything out
of it); makepkg's own pkgver() rewrite is checked by nyxus-pkgsign against the pristine copy the
wrapper pins on the first makepkg call, inside one Store transaction (NYXUS_PKGSIGN_RUN, fresh
for every transaction).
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
    import re
    assert re.fullmatch(r"NYXUS_PKGSIGN_RUN=[0-9a-f]{32}", cmd[2]), cmd       # D1: one id per transaction
    tool = _fake_tool()
    try:
        again = _with("LocalFileSigLevel = Required",
                      {"nyxus-pkgsign": tool, "nyxus-pkgsign-makepkg": "/usr/local/bin/nyxus-pkgsign-makepkg"},
                      lambda: sio._aur_cmd("-S", "--needed", "foo"))
    finally:
        os.unlink(tool)
    assert again[2] != cmd[2], "D1: the transaction id must be fresh every time"
    cmd = cmd[:2] + cmd[3:]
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
        # M-13 (12-12 code): a package file goes ONLY through nyxus-pkg-helper install-file; there is no pacman -U
        # fallback any more. The helper's verbs are stubbed, so the result never depends on what is installed here.
        old_verbs = sio._helper_verbs
        try:
            sio._helper_verbs = lambda: {"install-file"}
            cmd = _with("LocalFileSigLevel = Optional", {}, lambda: sio._plan("local", "pacman", [pkg]))
            assert cmd[-2:] == ["install-file", pkg] and "-U" not in cmd, cmd
            open(pkg + ".sig", "wb").close()
            cmd = _with("LocalFileSigLevel = Required", {}, lambda: sio._plan("local", "pacman", [pkg]))
            assert cmd[-2:] == ["install-file", pkg] and "-U" not in cmd, cmd
            # without the verb nothing runs: a plain-words refusal, never a root pacman
            sio._helper_verbs = lambda: set()
            _raises(lambda: _with("LocalFileSigLevel = Required", {}, lambda: sio._plan("local", "pacman", [pkg])),
                    "needs the newer package helper")
        finally:
            sio._helper_verbs = old_verbs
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


def test_d1_fingerprint_is_plain_sha256():
    """Fix round D1: nothing is left out of the fingerprint, also not for a pkgver() package, and no
    detection regex is left in the Store (the round-1 hidden-text attacks turned it on)."""
    import hashlib
    hidden = VCS.replace(b"pkgver() { echo 1.0.r9.gdef; }\n", b"_about=\"\npkgver() is not needed\n\"\n")
    for raw in (VCS, VCS.rstrip(b"\n"), VCS.replace(b"\n", b"\r\n"), hidden, b""):
        assert sio.review_sha(raw) == hashlib.sha256(raw).hexdigest(), raw[:40]
    for raw in (VCS, hidden):
        changed = raw.replace(b"pkgver=1.0.r3.gabc", b"pkgver=0.9", 1)
        assert sio.review_sha(changed) != sio.review_sha(raw), "a pkgver= change kept the fingerprint"
    assert not hasattr(sio, "_PKGVER_FN") and not hasattr(sio, "_MAKEPKG_LINE")
    # the gate before the build: a pkgver= edit after the review is refused for a VCS package too
    gp = b"\n\n# foo-git\n\n"
    old = sio.AUR_REVIEWED
    try:
        sio.AUR_REVIEWED = sio.review_sha(VCS)
        _with_helper(gp + VCS, lambda: sio._aur_gate(["foo-git"]))
        _raises(lambda: _with_helper(gp + VCS.replace(b"pkgver=1.0.r3.gabc", b"pkgver=0.9"),
                                     lambda: sio._aur_gate(["foo-git"])), "changed after you reviewed")
    finally:
        sio.AUR_REVIEWED = old


if __name__ == "__main__":
    test_section_matters(); test_reviewed_build_signed_by_wrapper(); test_unreviewed_refused_when_required()
    test_required_without_key_refuses(); test_optional_unsigned(); test_local_file_without_sig_refused_before_password()
    test_n1_real_yay_gp_matches_clone(); test_n1_crlf_bytes_not_text(); test_n4_line_count()
    test_d1_fingerprint_is_plain_sha256()
    print("ok: store aur signing (10 tests)")
