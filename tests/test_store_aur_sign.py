"""sec-sigs (Q-032): the Store signs AUR builds with this computer's build key, and with
pacman's LocalFileSigLevel = Required refuses to start a build it could not sign."""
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


def _conf(level: str) -> str:
    fd, path = tempfile.mkstemp(prefix="pacman-", suffix=".conf", dir=os.environ.get("TMPDIR"))
    with os.fdopen(fd, "w") as f:
        f.write("[options]\nSigLevel = Required DatabaseOptional\n" + level + "\n[core]\nLocalFileSigLevel = Optional\n")
    return path


def _with(level: str, tool: str, fn):
    conf = _conf(level)
    old_env = os.environ.get("NYXUS_PACMAN_CONF")
    old_root, old_helper = sio._root_or_empty, sio.AUR_HELPER
    os.environ["NYXUS_PACMAN_CONF"] = conf
    sio._root_or_empty = lambda name: tool if name == "nyxus-pkgsign" else old_root(name)
    sio.AUR_HELPER = "/usr/bin/yay"
    try:
        return fn()
    finally:
        sio._root_or_empty, sio.AUR_HELPER = old_root, old_helper
        if old_env is None:
            os.environ.pop("NYXUS_PACMAN_CONF", None)
        else:
            os.environ["NYXUS_PACMAN_CONF"] = old_env
        os.unlink(conf)


def _fake_tool(lines: str, code: int = 0) -> str:
    fd, path = tempfile.mkstemp(prefix="pkgsign-", dir=os.environ.get("TMPDIR"))
    with os.fdopen(fd, "w") as f:
        f.write("#!/bin/sh\n[ \"$1\" = env ] || exit 2\nprintf '%s' '" + lines + "'\nexit " + str(code) + "\n")
    os.chmod(path, 0o755)
    return path


def test_section_matters():
    # only [options] counts; a repo section's LocalFileSigLevel is not the global one
    assert _with("LocalFileSigLevel = Required", "", lambda: sio._local_sig_required())
    assert not _with("LocalFileSigLevel = Optional", "", lambda: sio._local_sig_required())
    assert not _with("#LocalFileSigLevel = Required", "", lambda: sio._local_sig_required())


def test_signed_command():
    tool = _fake_tool("GNUPGHOME=/k/gnupg\nGPGKEY=ABCDEF\n")
    try:
        cmd = _with("LocalFileSigLevel = Required", tool, lambda: sio._aur_cmd("-S", "--needed", "foo"))
    finally:
        os.unlink(tool)
    assert cmd[0].endswith("/env") and cmd[1] == "GNUPGHOME=/k/gnupg" and cmd[2] == "GPGKEY=ABCDEF", cmd
    assert cmd[3] == "/usr/bin/yay" and cmd[4] == "-S", cmd
    i = cmd.index("--mflags")
    assert cmd[i + 1] == "--sign" and cmd[-2:] == ["--needed", "foo"], cmd
    assert "--sudo" in cmd and "--noconfirm" in cmd


def test_required_without_key_refuses():
    tool = _fake_tool("", 1)
    try:
        try:
            _with("LocalFileSigLevel = Required", tool, lambda: sio._aur_cmd("-S", "foo"))
        except RuntimeError as e:
            assert "signed package files" in str(e)
        else:
            raise AssertionError("an unsigned AUR build was planned under Required")
    finally:
        os.unlink(tool)


def test_optional_without_key_unsigned():
    cmd = _with("LocalFileSigLevel = Optional", "", lambda: sio._aur_cmd("-Sua"))
    assert cmd[0] == "/usr/bin/yay" and "--mflags" not in cmd, cmd


if __name__ == "__main__":
    test_section_matters(); test_signed_command(); test_required_without_key_refuses(); test_optional_without_key_unsigned()
    print("ok: store aur signing (4 tests)")
