"""sec-sigs (Q-032, fix round 1): the Store signs ONLY a reviewed AUR build, through
nyxus-pkgsign-makepkg (the person's own GNUPGHOME is never replaced, D3), refuses an
unreviewed build when pacman requires signatures (D4), and says a package file has no
signature BEFORE asking for a password (D8)."""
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


if __name__ == "__main__":
    test_section_matters(); test_reviewed_build_signed_by_wrapper(); test_unreviewed_refused_when_required()
    test_required_without_key_refuses(); test_optional_unsigned(); test_local_file_without_sig_refused_before_password()
    print("ok: store aur signing (6 tests)")
