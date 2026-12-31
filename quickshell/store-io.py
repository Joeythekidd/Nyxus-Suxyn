#!/usr/bin/env python3
"""Store catalog + install for Store.qml. Same catalog as GTK nyxus_store.py.

AUR / Flatpak are real backends, gated by --aur/--no-aur and
--flatpak/--no-flatpak (default both on). Missing helpers are skipped,
never faked.
"""
from __future__ import annotations

# ── SAFE IMPORTS (Q-021c D12: X1, X1b) ─────────────────────────────────────
# Nothing below is ever imported from a folder this user can write to.
#   * `python3 store-io.py` puts this file's own folder first on the import
#     path, and this file used to insert it itself as well. A file planted
#     there (pathlib.py, json.py, ...) then ran inside store-io BEFORE any
#     seal existed (X1). Run as a program, store-io now drops that folder,
#     the current folder and every other folder this user can write to from
#     the import path before it imports anything (python3 -I / -P, done here
#     so it holds however the Store or a test starts this file).
#   * The helper modules that ship beside this file (nyxus_rootbin,
#     nyxus_safe) are loaded from exactly those files, by path: each is
#     opened once without following a link, must be a plain file that nobody
#     can change who could not change this file too, and the bytes that were
#     checked are the bytes that run. No import-path search, no cached
#     byte-code (X1b).
# `os` and `sys` are part of the interpreter's own start-up (frozen in), so
# these two lines never search the import path either.
import os
import sys

_HERE = os.path.dirname(os.path.realpath(__file__))


def _user_can_write(path: str) -> bool:
    """Could this user change what is in the folder `path`? (its owner, or a
    write bit for anyone, or plain write access). A folder that cannot be
    looked at counts as writable: it is dropped, never trusted."""
    try:
        st = os.stat(path)
    except OSError:
        return True
    return st.st_uid == os.geteuid() or bool(st.st_mode & 0o022) or os.access(path, os.W_OK)


def _isolated_path(entries: list) -> list:
    """The import path without this file's folder, the current folder and
    every folder this user can write to. The interpreter's own library stays
    whatever its owner (a Python installed in the home folder is trusted as
    much as the interpreter that is already running it)."""
    own = {os.path.realpath(p) for p in (sys.base_prefix, sys.base_exec_prefix) if p}
    keep = []
    for entry in entries:
        rp = os.path.realpath(entry) if entry else ""
        if not rp or rp == _HERE:
            continue
        if _user_can_write(rp) and not any(rp == o or rp.startswith(o.rstrip("/") + "/") for o in own if o != "/"):
            continue
        keep.append(entry)
    return keep


if __name__ == "__main__":
    sys.path[:] = _isolated_path(sys.path)


def _load_beside(name: str, folder: str = _HERE):
    """Import the helper module `name` from exactly <folder>/<name>.py (see
    SAFE IMPORTS above). Raises ImportError in plain words."""
    path = os.path.join(folder, name + ".py")
    known = sys.modules.get(name)
    if known is not None and os.path.realpath(getattr(known, "__file__", None) or "") == path:
        return known                                # this very file is loaded already
    try:
        me = os.stat(os.path.realpath(__file__))
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC)
    except OSError as e:
        raise ImportError(f"{path} cannot be opened ({e.strerror})") from None
    try:
        st = os.fstat(fd)
        if (st.st_mode & 0o170000) != 0o100000:
            raise ImportError(f"{path} is not a plain file")
        # trusted exactly as much as this file: the same owner and no write bit this file lacks,
        # or a file that is not this user's to change at all (root's copy in /opt/nyxus)
        same = st.st_uid == me.st_uid and not (st.st_mode & 0o022 & ~me.st_mode)
        fixed = st.st_uid != os.geteuid() and not (st.st_mode & 0o022)
        if not (same or fixed):
            raise ImportError(f"{path} can be changed by someone who cannot change store-io.py (owner id {st.st_uid})")
        chunks = []
        while True:
            chunk = os.read(fd, 1 << 16)
            if not chunk:
                break
            chunks.append(chunk)
    finally:
        os.close(fd)
    mod = type(sys)(name)
    mod.__file__ = path
    code = compile(b"".join(chunks), path, "exec", dont_inherit=True)
    shadowed = sys.modules.get(name)                # someone else's module of this name: left alone afterwards
    sys.modules[name] = mod                         # dataclasses and friends look the module up while it loads
    try:
        exec(code, mod.__dict__)
    except BaseException:
        sys.modules.pop(name, None)
        if shadowed is not None:
            sys.modules[name] = shadowed
        raise
    if shadowed is not None:
        sys.modules[name] = shadowed
    return mod


import hashlib  # noqa: E402
import json  # noqa: E402
import re as _re  # noqa: E402
import shutil  # noqa: E402
import stat  # noqa: E402
import struct  # noqa: E402
import subprocess  # noqa: E402
import tempfile  # noqa: E402
import time as _time  # noqa: E402
from pathlib import Path  # noqa: E402

_rootbin_mod = _load_beside("nyxus_rootbin")
ROOT_PATH, RootBinError, rootbin = _rootbin_mod.ROOT_PATH, _rootbin_mod.RootBinError, _rootbin_mod.rootbin
try:
    log_exc = _load_beside("nyxus_safe").log_exc
except Exception:                   # a Store without the helper still works, just without the log
    def log_exc(where, exc=None):
        return f"{type(exc).__name__}: {exc}" if exc else "unknown error"

CATALOG = Path.home() / ".config/nyxus/store-catalog.json"
RECO = Path("/usr/share/nyxus/store-recommended.json")
# /opt/nyxus (the Nyxus library folder; the developer's own tree on a build
# machine) is never put on the import path: there it is a folder its owner
# can write to. The one module the Store takes from it, nyxus_appstream, is
# loaded by its exact path like the helpers beside this file (see _appstream).
OPT = Path("/opt/nyxus")

# Theme-icon aliases when AppStream is keyed on a different package name.
THEME_ALIAS = {
    "spotify-launcher": "spotify",
    "obs-studio": "obs",
    "telegram-desktop": "telegram",
    "signal-desktop": "signal-desktop",
    "libreoffice-fresh": "libreoffice",
    "code": "code",
}

_AS = None
def _root_or_empty(name: str) -> str:
    try:
        return rootbin(name)
    except RootBinError:
        return ""


def _aur_helper() -> str:
    # the helper itself runs as the user, but it then asks pkexec for root; name it absolutely
    # (root-owned folders only) so a planted ~/.local/bin/paru is never the one we start.
    return _root_or_empty("paru") or _root_or_empty("yay")


AUR_HELPER = _aur_helper()
HAS_FLATPAK = bool(shutil.which("flatpak"))
PKG_HELPER = "/usr/local/libexec/nyxus-pkg-helper"
# Ship audit M-13: the fixed-verb system-update helper (polkit com.nyxus.updater.upgrade,
# auth_admin). Root never runs a bare `pkexec pacman` from the Store any more: that was
# com.nyxus.updater.helper = /usr/bin/pacman at auth_admin_keep (any root command).
UPDATER_HELPER = "/usr/local/libexec/nyxus-updater-helper"
# What the Store says when the package helper is too old for a verb (M-13: no fallback).
NEEDS_PKG_HELPER = ("This needs the newer package helper (nyxus-pkg-helper), which is not installed on this "
                    "computer yet. Nothing was changed and no password was asked.")
# The ONE system updater (TRK-1282): snapshot -> pacman -Syu (incl. the signed
# [nyxus] channel) -> self-check. Settings > Updates and the daily
# nyxus-autoupdate.timer both go through it, so the Store does too.
# S-1: never shutil.which() for something that will run as root; only a root-owned copy counts.
NYXUS_UPDATE = _root_or_empty("nyxus-update")
AUTOUPDATE_LOG = Path(os.environ.get("STORE_AUTOUPDATE_LOG") or "/var/log/nyxus-autoupdate.log")
LOCAL_PKG = _re.compile(r"^/[^\0\n]+\.pkg\.tar(\.(zst|xz|gz|bz2))?$")


# S-3: the AUR is community code that builds as the user and installs as root. The Store
# therefore never runs an AUR build unattended by default:
#   * AUR_UNATTENDED (Settings > Store > "Expert: build AUR packages without review",
#     default OFF) is the only way to skip the review, and the only way AUR joins "Update all".
#   * otherwise an AUR install/update needs --reviewed=<sha256> of the PKGBUILD the person
#     was shown (`store-io pkgbuild <pkg>`); the hash is re-checked right before the build, so
#     a recipe that changed after the review is refused. Only then is the helper's own
#     (non-interactive) review step skipped, because the review already happened in the Store.
AUR_UNATTENDED = False
AUR_REVIEWED = ""


def _local_sig_required(conf: str = "/etc/pacman.conf") -> bool:
    """pacman's [options] LocalFileSigLevel names Required (sec-sigs, Q-032)."""
    section = ""
    try:
        lines = Path(os.environ.get("NYXUS_PACMAN_CONF", conf)).read_text(errors="replace").splitlines()
    except OSError:
        return False
    req = False
    for raw in lines:
        ln = raw.split("#", 1)[0].strip()
        if ln.startswith("["):
            section = ln
        elif section == "[options]" and _re.match(r"LocalFileSigLevel\s*=", ln):
            req = "Required" in ln.split("=", 1)[1].split()
    return req


def _aur_sign() -> tuple[list[str], list[str]]:
    """(command prefix, helper flags) that sign a REVIEWED AUR build with this computer's own
    build key (sec-sigs; Q-032 fix round 1, D3 + D4).

    Only a build the person reviewed on the Store's sheet (AUR_REVIEWED = the PKGBUILD's sha256)
    is signed. The helper runs nyxus-pkgsign-makepkg in place of makepkg: it refuses any PKGBUILD
    but the reviewed one (exact bytes on the first makepkg call; later only makepkg's own pkgver()
    update of that pristine copy), builds with the person's own environment (GNUPGHOME untouched, so the
    developers' source signatures - validpgpkeys - are checked against the person's own keyring)
    and signs the package files afterwards with the key's own keyring. --rebuild: a package file
    left over from an earlier, unreviewed build is never what gets installed.
    pacman's LocalFileSigLevel = Required refuses an unsigned package file, so a build that could
    not be signed is refused BEFORE it starts, in words."""
    if not _local_sig_required():
        return ([], [])             # pacman takes unsigned package files here: nothing to sign for
    if not AUR_REVIEWED:
        raise RuntimeError("This computer only installs signed package files, and only builds you "
                           "reviewed in the Store are signed. Turn off “build AUR packages without "
                           "review” in Settings > Store and install it from its page, one at a time.")
    # stub mode (fence proofs): the signing tools are stand-ins too, so a reviewed AUR build runs the
    # real command line under the kernel seal instead of being refused before it starts
    _pick = _rb_or_empty if STUB else _root_or_empty
    tool, wrap = _pick("nyxus-pkgsign"), _pick("nyxus-pkgsign-makepkg")
    ok = False
    if tool and wrap:
        try:
            ok = subprocess.run([tool, "fingerprint"], capture_output=True, text=True, timeout=20,
                                stdin=subprocess.DEVNULL).returncode == 0
        except Exception:
            ok = False
    if ok:
        # NYXUS_PKGSIGN_RUN: a fresh id for this one transaction, so the wrapper's pristine copy of the
        # reviewed PKGBUILD (pinned on the helper's first makepkg call) can never come from an older run
        return ([_rb("env") if STUB else rootbin("env"), "NYXUS_PKGSIGN_REVIEWED=" + AUR_REVIEWED, "NYXUS_PKGSIGN_RUN=" + os.urandom(16).hex()],
                ["--makepkg", wrap, "--rebuild"])
    raise RuntimeError("This computer only installs signed package files, and the key that signs "
                       "packages built here is not set up yet. Run `nyxus-pkgsign init` once, "
                       "then ask an administrator to trust it (Settings > Store shows how).")



def _aur_cmd(*args: str) -> list[str]:
    """The AUR helper command; a reviewed build is signed (see _aur_sign)."""
    prefix, sign = _aur_sign()
    return [*prefix, AUR_HELPER, *args[:1], *_aur_flags(), *sign, *args[1:]]



def _aur_flags() -> list[str]:
    """Flags for the AUR helper on a closed stdin; polkit (pkexec) instead of a terminal sudo."""
    if not AUR_HELPER:
        return []
    pk = _rb("pkexec")
    if os.path.basename(AUR_HELPER) == "paru":
        return ["--noconfirm", "--skipreview", "--sudo", pk]
    return ["--noconfirm", "--answerdiff", "None", "--answerclean", "None", "--sudo", pk]


# Q-032c (N1; fix round D1): the review fingerprint is the PLAIN sha256 of the PKGBUILD's raw bytes,
# exactly as AUR serves them (no text decoding, so a CRLF file hashes alike everywhere). The sheet
# shows it as "SHA-256", and that is what it is. Nothing is left out of it any more: a VCS package's
# own pkgver()/pkgver= update during the build is checked by nyxus-pkgsign-makepkg against the
# pristine reviewed copy it pins on the helper's first makepkg call (see `nyxus-pkgsign check`).
def review_sha(raw: bytes) -> str:
    """The review fingerprint of a PKGBUILD's raw bytes: their plain sha256."""
    return hashlib.sha256(raw).hexdigest()


def _strip_gp_header(out: bytes, pkg: str) -> bytes:
    """yay -Gp prints "\\n\\n# <pkg>\\n\\n" before the PKGBUILD; the build clone has the file
    without it. Drop exactly that header so the Store hashes the same bytes the build uses."""
    head = b"\n\n# " + pkg.encode() + b"\n\n"
    return out[len(head):] if out.startswith(head) else out


def _pkgbuild(pkg: str) -> tuple[bytes, str]:
    """(raw PKGBUILD bytes, error) for an AUR package, fetched without building anything."""
    if MOCK:   # test mode: the build script comes from the fixture ("pkgbuild": {pkg: text}); nothing is fetched
        text = (_fix().get("pkgbuild") or {}).get(pkg, "")
        return (text.encode(), "") if text else (b"", "no build script for %s in the fixture" % pkg)
    if not AUR_HELPER:
        return b"", "No AUR helper (yay or paru)."
    if _bad_pkg(pkg):
        return b"", "bad package name"
    try:
        r = subprocess.run([AUR_HELPER, "-Gp", pkg], capture_output=True, timeout=40,
                           stdin=subprocess.DEVNULL, env=dict(os.environ, PATH=ROOT_PATH, LC_ALL="C"))
    except Exception as exc:
        return b"", str(exc)
    if r.returncode != 0 or not r.stdout.strip():
        return b"", (r.stderr.decode("utf-8", "replace") or "could not fetch the build script").strip()[-300:]
    return _strip_gp_header(r.stdout, pkg), ""


def _aur_gate(pkgs: list[str]) -> None:
    """Raise unless an AUR build is allowed: expert switch, or the reviewed hash matches now."""
    if AUR_UNATTENDED:
        return
    if len(pkgs) != 1:
        raise RuntimeError("AUR packages are installed one at a time, so each build script can be reviewed.")
    if not AUR_REVIEWED:
        raise RuntimeError("Review the build script first (it has not been shown yet).")
    raw, err = _pkgbuild(pkgs[0])
    if err:
        raise RuntimeError("Could not re-check the build script: " + err)
    if review_sha(raw) != AUR_REVIEWED:
        raise RuntimeError("The build script changed after you reviewed it. Nothing was built; review it again.")

# ── TEST MODES ───────────────────────────────────────────────────────────
# A marker file, never set on a real machine:  ~/.config/nyxus/store-mock
#   "dry"  : real read-only queries (search, info, installed, updates) but a
#            transaction (install / remove / update / clean) is only SIMULATED.
#   "mock" : everything comes from store-mock.json beside this script, and
#            simulated transactions are remembered in a small overlay so the
#            Store can be driven through install -> installed -> remove offline.
#   "stub" : (Q-021, fence proofs) the mock data for browsing, but every
#            transaction runs the REAL code path — the same command list,
#            output streaming, error explanation and after-check — against
#            stand-ins in $STORE_STUB_DIR (pkexec, pacman, nyxus-pkg-helper,
#            nyxus-update, ...). A stand-in runs as the user, so this mode
#            can only ever run LESS as root than the real one, never more.
# Nothing in any mode ever runs pkexec / pacman / flatpak / the AUR helper
# to change the system. The Store shows a banner while one is on.
MARK = Path.home() / ".config/nyxus/store-mock"
STATE_DIR = Path.home() / ".cache/nyxus"
STATE = STATE_DIR / "store-state.json"
OVERLAY = STATE_DIR / "store-mock-overlay.json"
FIXTURE = Path(os.environ.get("STORE_FIXTURE") or Path(__file__).resolve().with_name("store-mock.json"))


def _mode() -> str:
    # STORE_MODE (env) wins over the marker file, so a test harness can force a
    # mode without writing into anyone's ~/.config.
    t = (os.environ.get("STORE_MODE") or "").strip().lower()
    if not t:
        try:
            t = MARK.read_text().strip().lower()
        except OSError:
            return ""
    return "mock" if t.startswith("mock") else ("dry" if t.startswith("dry") else ("stub" if t.startswith("stub") else ""))


MODE = _mode()
STUB = MODE == "stub"
MOCK = MODE in ("mock", "stub")
DRY = MODE in ("mock", "dry")
STUB_DIR = os.environ.get("STORE_STUB_DIR", "") if STUB else ""
# the logs the Store reads (read-only); a test points them at sample files
PACMAN_LOG = Path(os.environ.get("STORE_PACMAN_LOG") or "/var/log/pacman.log")
_FIX = None


def _fix() -> dict:
    global _FIX
    if _FIX is None:
        try:
            _FIX = json.loads(FIXTURE.read_text())
        except (OSError, json.JSONDecodeError):
            _FIX = {}
    return _FIX


def _overlay() -> dict:
    try:
        return json.loads(OVERLAY.read_text())
    except (OSError, json.JSONDecodeError):
        return {"add": {}, "del": [], "fadd": {}, "fdel": [], "upd": []}


def _save_overlay(o: dict) -> None:
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    OVERLAY.write_text(json.dumps(o))


if MOCK:
    AUR_HELPER = "/usr/bin/paru"
    HAS_FLATPAK = True
    # test hook (fence proofs): read the catalog from STORE_CATALOG instead of ~/.config/nyxus
    if os.environ.get("STORE_CATALOG"):
        CATALOG = Path(os.environ["STORE_CATALOG"])


# ── SEALED PATH (stub mode; incident 12-04 07:46) ─────────────────────────
# A unit test once left /usr/bin on the stand-ins' PATH, found the REAL
# paccache and trimmed a real package cache (paccache calls sudo by name, and
# sudo was passwordless). So in stub mode this whole process, and everything
# it starts, sees ONLY:
#   $STORE_STUB_DIR    the stand-ins (pkexec, pacman, nyxus-pkg-helper, ...)
#   $STORE_STUB_TOOLS  optional: a folder of plain harmless tools (sh, python3,
#                      cat, date, ...) the stand-ins need, usually symlinks
# The ambient PATH is thrown away. A tools folder that holds (or links to) any
# privileged / package / system tool below is refused, and then NOTHING runs.
DANGEROUS = frozenset((
    "sudo", "sudoedit", "sudo-rs", "pkexec", "run0", "doas", "su", "runuser", "setpriv", "capsh", "machinectl", "systemd-run",
    "pacman", "pacman-key", "paccache", "makepkg", "paru", "yay", "pikaur", "trizen", "flatpak", "snap",
    "systemctl", "snapper", "btrfs", "mkinitcpio", "dracut", "bootctl", "efibootmgr", "reboot", "shutdown", "poweroff",
    "halt", "firewall-cmd", "nft", "iptables", "rfkill", "nmcli", "bluetoothctl", "busctl", "gdbus", "dbus-send",
    "timedatectl", "hostnamectl", "localectl", "loginctl", "mount", "umount", "dd", "wipefs", "fdisk", "parted",
    "nyxus-update", "nyxus-pkg-helper", "nyxus-update-helper", "nyxus-undo", "nyxus-backup-helper",
))


def _dangerous(name: str) -> bool:
    n = os.path.basename(name)
    return n in DANGEROUS or n.startswith(("grub-", "mkfs", "nyxus-")) or n.endswith("-helper")


STUB_TOOLS = os.environ.get("STORE_STUB_TOOLS", "") if STUB else ""


# system folders: never a stand-in folder (they hold the real tools)
_SYSTEM_DIRS = ("/usr", "/bin", "/sbin", "/lib", "/lib64", "/etc", "/opt", "/boot", "/var", "/root", "/srv", "/snap")


def _is_system_dir(rp: str) -> bool:
    return rp == "/" or any(rp == d or rp.startswith(d + "/") for d in _SYSTEM_DIRS)


def _privileged_file(rp: str) -> str:
    """Why the file at real path rp is not a plain file of our own ('' when
    it is): set-user/group-id, or owned by anyone else (root included; in a
    user namespace an unmapped real root file shows as the overflow id)."""
    try:
        st = os.stat(rp)
    except OSError as e:
        return f"cannot be checked ({e.strerror})"
    if st.st_mode & 0o6000:
        return "is set-user-id or set-group-id"
    if st.st_uid != os.geteuid():
        return f"is not owned by this user (owner id {st.st_uid})"
    return ""


def _real_root() -> bool:
    """True when this process is root of the INITIAL user namespace (the real
    root, not a mapped one): stub mode never runs there."""
    if os.geteuid() != 0:
        return False
    try:
        with open("/proc/self/uid_map") as fh:
            return any(l.split()[:3] == ["0", "0", "4294967295"] for l in fh)
    except OSError:
        return True


# ── KERNEL SEAL (stub mode; Q-021c D10b + D12) ─────────────────────────────
# THE INVARIANT. In stub mode every program store-io starts, and everything
# those programs start in turn, runs under the restrictions below. The kernel
# puts them on before the program's first instruction, nothing inside can
# take them off again, and when any one of them cannot be set up, NOTHING
# runs at all (store-io answers with an ordinary `done` error).
#
#   1. no_new_privs. No set-user-id or file-capability program (sudo, pkexec,
#      su, doas ...) gains anything, however it is started or loaded.
#   2. Landlock, execve. The kernel executes ONLY the vetted stand-ins and
#      tools and their interpreters, each allowed through the very file that
#      was checked (a later swap or link is a different file: refused).
#   3. Landlock, changing files (D12). Opening a file for writing, creating,
#      truncating, renaming, linking and removing work ONLY beneath the work
#      folders named in STORE_STUB_WRITE, each of them vetted (see
#      _vet_write_folder), plus writing to /dev/null. Everything else is
#      read-only to it: store-io's own folder, the stand-ins and tools, every
#      home folder's .config / .local / .cache (Hyprland and shell configs,
#      autostart entries, systemd user units, ~/.local/bin), /run/user, /tmp.
#      So nothing it leaves behind is ever run, imported or reloaded by a
#      program outside the seal.
#   4. Landlock, devices (D12, X3). No ioctl on any device file it opens, and
#      no device opened for writing but /dev/null: /dev/uinput cannot make a
#      keyboard that types into the session.
#   5. Landlock, signals (X6; needs Landlock version 6, Linux 6.12). It can
#      signal only programs under its own seal: not store-io, not the shell,
#      not the compositor. On an older kernel (version 5) the seal is still
#      put on and this one line does not hold; STUB_SEAL says which.
#   6. seccomp. No socket at all (polkit, D-Bus, systemd, the network), no
#      io_uring, no ptrace or reading/writing another process, no typing
#      into a terminal (TIOCSTI, TIOCLINUX).
#   7. Its PATH is exactly the vetted real folders.
#
# What the seal does NOT promise (said exactly; verifier notes X4, X5):
#   * "Only vetted CODE runs" is not promised, only "the kernel executes only
#     vetted FILES". A vetted interpreter runs whatever script it is handed,
#     the vetted ELF loader can map another program without an execve, and a
#     program copied into a memfd can be executed from there. All of that
#     code runs inside the same seal and gains nothing (lines 1 to 7 hold for
#     it): a set-user-id program started that way is ordinary user code.
#   * Reading is not restricted: it can read what the user can read.
#   * The kernel's Landlock does not cover chmod, chown, timestamps or
#     extended attributes, so it can change those on the user's own files
#     (never their content, name or place). access(2) is not covered either:
#     `test -w FILE` still answers "writable" for a file whose every write
#     the kernel then refuses.
#   * A work folder is the harness's own promise: what a stand-in leaves
#     there must only ever be READ by the harness, never run.
#   * Nothing beyond lines 1 to 7. System V shared memory and semaphores,
#     file locks and the kernel keyring, for example, are not restricted.
#
# Why the kernel and not only path checks: rounds 1 and 2 showed that every
# check on a path STRING can be outflanked by another spelling of the same
# place (a ':' in a folder, a link whose real path holds one, a link added
# after the check, a stand-in that names /usr/bin/sudo itself), and round 3
# that a seal on execve alone is walked around by WRITING a file some
# unsealed program runs next. The kernel checks every execve, every write,
# every socket() of the whole process tree, by file and not by name.
_PR_SET_NO_NEW_PRIVS, _PR_SET_SECCOMP, _SECCOMP_MODE_FILTER = 38, 22, 2
_NR_LL_CREATE, _NR_LL_ADD, _NR_LL_RESTRICT = 444, 445, 446      # the same number on every architecture
_LL_RULE_PATH_BENEATH, _LL_VERSION = 1, 1
# Landlock file rights (include/uapi/linux/landlock.h)
_LL_EXECUTE, _LL_WRITE_FILE = 1 << 0, 1 << 1
_LL_REMOVE_DIR, _LL_REMOVE_FILE = 1 << 4, 1 << 5
_LL_MAKE_CHAR, _LL_MAKE_DIR, _LL_MAKE_REG, _LL_MAKE_SOCK = 1 << 6, 1 << 7, 1 << 8, 1 << 9
_LL_MAKE_FIFO, _LL_MAKE_BLOCK, _LL_MAKE_SYM = 1 << 10, 1 << 11, 1 << 12
_LL_REFER = 1 << 13             # Landlock version 2: rename or link into another folder
_LL_TRUNCATE = 1 << 14          # version 3
_LL_IOCTL_DEV = 1 << 15         # version 5
_LL_SCOPE_ABSTRACT_UNIX, _LL_SCOPE_SIGNAL = 1 << 0, 1 << 1      # version 6
# The oldest Landlock the seal accepts. Below version 3 a file can still be
# truncated by name, below 5 a device can still be driven by ioctl: either
# would leave line 3 or 4 of the invariant open, so nothing runs there.
_LL_ABI_NEEDED = 5
_LL_ABI_SIGNALS = 6
# every right that changes the file tree: all of them are handled (so denied
# everywhere) and only the harmless ones are given back beneath a work folder
_LL_CHANGES = (_LL_WRITE_FILE | _LL_REMOVE_DIR | _LL_REMOVE_FILE | _LL_MAKE_CHAR | _LL_MAKE_DIR | _LL_MAKE_REG
               | _LL_MAKE_SOCK | _LL_MAKE_FIFO | _LL_MAKE_BLOCK | _LL_MAKE_SYM | _LL_REFER | _LL_TRUNCATE)
_LL_HANDLED = _LL_EXECUTE | _LL_CHANGES | _LL_IOCTL_DEV
# beneath a work folder: plain files, folders, links and FIFOs; never a device node or a socket
_LL_WORK = (_LL_WRITE_FILE | _LL_REMOVE_DIR | _LL_REMOVE_FILE | _LL_MAKE_DIR | _LL_MAKE_REG | _LL_MAKE_FIFO
            | _LL_MAKE_SYM | _LL_REFER | _LL_TRUNCATE)
_LL_NULL = _LL_WRITE_FILE | _LL_TRUNCATE        # /dev/null: written to, nothing else
# x86_64 syscalls the seal refuses (EPERM): sockets (D-Bus/polkit/systemd/sudo's
# own channels), io_uring (it can open and connect sockets itself), tracing or
# reading other processes, and taking another process's open files.
_SECCOMP_DENY = (41,    # socket
                 42,    # connect (a socket handed down from outside)
                 101,   # ptrace
                 310,   # process_vm_readv
                 311,   # process_vm_writev
                 425,   # io_uring_setup
                 438)   # pidfd_getfd
_SECCOMP_DENY_IOCTL = (0x5412, 0x541C)      # TIOCSTI (type into a terminal), TIOCLINUX
_AUDIT_ARCH_X86_64 = 0xC000003E


def _seccomp_program() -> bytes:
    """The classic-BPF filter (struct sock_filter[]): any other architecture
    or the x32 ABI is refused outright; the calls above get EPERM."""
    LD, JEQ, JGE, RET = 0x20, 0x15, 0x35, 0x06
    ALLOW, DENY, KILL = 0x7FFF0000, 0x00050000 | 1, 0x80000000
    prog: list[tuple[int, int, int, int]] = []
    jumps: list[tuple[int, str, str]] = []         # (index, jt label, jf label)

    def op(code, k, jt="", jf=""):
        if jt or jf:
            jumps.append((len(prog), jt, jf))
        prog.append((code, 0, 0, k))

    op(LD, 4)                                       # seccomp_data.arch
    op(JEQ, _AUDIT_ARCH_X86_64, "", "kill")
    op(LD, 0)                                       # seccomp_data.nr
    op(JGE, 0x40000000, "deny", "")                 # x32 ABI: never
    for nr in _SECCOMP_DENY:
        op(JEQ, nr, "deny", "")
    op(JEQ, 16, "", "allow")                        # ioctl: look at the request
    op(LD, 24)                                      # seccomp_data.args[1] (low half)
    for req in _SECCOMP_DENY_IOCTL:
        op(JEQ, req, "deny", "")
    labels = {"allow": len(prog)}
    prog.append((RET, 0, 0, ALLOW))
    labels["deny"] = len(prog)
    prog.append((RET, 0, 0, DENY))
    labels["kill"] = len(prog)
    prog.append((RET, 0, 0, KILL))
    for i, jt, jf in jumps:
        code, _, _, k = prog[i]
        prog[i] = (code, labels[jt] - i - 1 if jt else 0, labels[jf] - i - 1 if jf else 0, k)
    return b"".join(struct.pack("<HBBI", *ins) for ins in prog)


def _elf_interp(head: bytes, fd: int) -> str:
    """PT_INTERP of a 64-bit little-endian ELF (the dynamic loader the kernel
    also opens for execution), '' for a static one. Anything else: ValueError."""
    if head[4:6] != b"\x02\x01":
        raise ValueError("not a 64-bit little-endian program")
    phoff, = struct.unpack_from("<Q", head, 32)
    phentsize, phnum = struct.unpack_from("<HH", head, 54)
    for i in range(min(phnum, 64)):
        ph = os.pread(fd, 56, phoff + i * phentsize)
        if len(ph) == 56 and struct.unpack_from("<I", ph, 0)[0] == 3:
            off, = struct.unpack_from("<Q", ph, 8)
            size, = struct.unpack_from("<Q", ph, 32)
            return os.pread(fd, min(size, 4096), off).split(b"\0", 1)[0].decode("utf-8", "strict")
    return ""


def _vet_exec(path: str, stand_in: bool, seen: dict, depth: int = 0) -> str:
    """Open ONE file a stub-mode child may execute and check that very open
    file ('' = fine; the fd then goes into seen and becomes a Landlock rule,
    so what was checked is exactly what may run: a later swap or link is a
    different file and is refused by the kernel). Its interpreter (#! line,
    or the ELF loader) is vetted the same way, since the kernel executes it too."""
    if depth > 4:
        return f"{path}: too many interpreters in a row"
    rp = os.path.realpath(path)
    if _dangerous(path) or _dangerous(rp):
        return f"{path} is a privileged or package tool ({rp})"
    try:
        fd = os.open(rp, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC)
    except OSError as e:
        return f"{path} cannot be opened ({e.strerror})"
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode):
            return f"{path} is not a plain file"
        if st.st_mode & 0o6000:
            return f"{path} is set-user-id or set-group-id"
        if stand_in and st.st_uid != os.geteuid():
            return f"the stand-in {path} is not owned by this user (owner id {st.st_uid})"
        try:
            os.getxattr(fd, "security.capability")
            return f"{path} carries file capabilities"
        except OSError:
            pass                                    # none (ENODATA) or not supported: fine
        key = (st.st_dev, st.st_ino)
        if key in seen:
            return ""
        head = os.pread(fd, 4096, 0)
        seen[key] = fd
        fd = -1
    finally:
        if fd >= 0:
            os.close(fd)
    if head.startswith(b"#!"):
        words = head[2:].split(b"\n", 1)[0].split()
        if not words or not words[0].startswith(b"/"):
            return f"{path}: its #! line names no absolute interpreter"
        return _vet_exec(os.fsdecode(words[0]), False, seen, depth + 1)
    if head.startswith(b"\x7fELF"):
        try:
            interp = _elf_interp(head, seen[key])
        except (ValueError, UnicodeDecodeError, struct.error, OSError) as e:
            return f"{path}: its program header cannot be read ({e})"
        return _vet_exec(interp, False, seen, depth + 1) if interp else ""
    return ""                                       # not executable by the kernel at all: harmless


def _landlock_abi() -> int:
    """This kernel's Landlock version; raises OSError when it has none or
    one too old for the seal (fail closed, in words)."""
    import ctypes
    import errno
    libc = ctypes.CDLL(None, use_errno=True)
    sc = libc.syscall
    sc.restype = ctypes.c_long
    L = ctypes.c_long
    abi = sc(L(_NR_LL_CREATE), L(0), L(0), L(_LL_VERSION))
    if abi < 1:
        raise OSError(ctypes.get_errno() or errno.ENOSYS, "Landlock is not available in this kernel")
    if abi < _LL_ABI_NEEDED:
        raise OSError(errno.ENOSYS, f"this kernel has Landlock version {abi} and the seal needs version "
                                    f"{_LL_ABI_NEEDED} (Linux 6.10) to refuse writes, truncation and device ioctls")
    return int(abi)


def _landlock(fds, write_fds=(), null_fd: int = -1, abi: int = 0) -> int:
    """The Landlock rule set of the seal. It handles execve, every right that
    changes the file tree and device ioctls, so each of them is refused
    everywhere, and gives back: execve for these open files only (`fds`),
    changes beneath these open work folders only (`write_fds`), writing to
    this open /dev/null (`null_fd`). From Landlock version 6 it also keeps
    signals (and abstract unix sockets) inside the seal. Returns the rule-set
    fd (close-on-exec); raises OSError."""
    import ctypes
    import errno
    abi = abi or _landlock_abi()
    if abi < _LL_ABI_NEEDED:
        raise OSError(errno.ENOSYS, f"Landlock version {abi} is too old for the seal (needs {_LL_ABI_NEEDED})")
    libc = ctypes.CDLL(None, use_errno=True)
    sc = libc.syscall
    sc.restype = ctypes.c_long
    L = ctypes.c_long
    if abi >= _LL_ABI_SIGNALS:
        # struct landlock_ruleset_attr { u64 handled_access_fs, handled_access_net, scoped; }
        raw = struct.pack("<QQQ", _LL_HANDLED, 0, _LL_SCOPE_SIGNAL | _LL_SCOPE_ABSTRACT_UNIX)
    else:
        raw = struct.pack("<QQ", _LL_HANDLED, 0)
    attr = ctypes.create_string_buffer(raw, len(raw))
    rs = sc(L(_NR_LL_CREATE), L(ctypes.addressof(attr)), L(len(raw)), L(0))
    if rs < 0:
        raise OSError(ctypes.get_errno(), "landlock_create_ruleset")
    rules = [(fd, _LL_EXECUTE) for fd in fds] + [(fd, _LL_WORK) for fd in write_fds]
    if null_fd >= 0:
        rules.append((null_fd, _LL_NULL))
    for fd, rights in rules:
        pb = ctypes.create_string_buffer(struct.pack("<Qi", rights, fd))          # packed: 12 bytes
        if sc(L(_NR_LL_ADD), L(rs), L(_LL_RULE_PATH_BENEATH), L(ctypes.addressof(pb)), L(0)) != 0:
            e = ctypes.get_errno()
            os.close(rs)
            raise OSError(e, "landlock_add_rule")
    return rs


class _KernelSeal:
    """What every stub-mode child applies to itself between fork and exec."""

    def __init__(self, ruleset: int, abi: int = 0, writes: tuple = ()):
        import ctypes
        self.ct = ctypes
        self.libc = ctypes.CDLL(None, use_errno=True)
        self.libc.prctl.argtypes = [ctypes.c_int, ctypes.c_ulong, ctypes.c_ulong, ctypes.c_ulong, ctypes.c_ulong]
        self.libc.syscall.restype = ctypes.c_long
        self.ruleset = ruleset
        self.abi = abi                              # the kernel's Landlock version the rule set was built for
        self.signals = abi >= _LL_ABI_SIGNALS       # line 5 of the invariant holds
        self.writes = tuple(writes)                 # the vetted work folders (real paths)
        filt = _seccomp_program()
        self.filt = ctypes.create_string_buffer(filt, len(filt))
        # struct sock_fprog { unsigned short len; struct sock_filter *filter; }
        self.fprog = ctypes.create_string_buffer(struct.pack("<HxxxxxxQ", len(filt) // 8, ctypes.addressof(self.filt)))

    def __call__(self) -> None:
        ct, libc = self.ct, self.libc
        if libc.prctl(_PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) != 0:
            raise OSError(ct.get_errno(), "no_new_privs was refused")
        if libc.syscall(ct.c_long(_NR_LL_RESTRICT), ct.c_long(self.ruleset), ct.c_long(0)) != 0:
            raise OSError(ct.get_errno(), "landlock_restrict_self was refused")
        if libc.prctl(_PR_SET_SECCOMP, _SECCOMP_MODE_FILTER, ct.addressof(self.fprog), 0, 0) != 0:
            raise OSError(ct.get_errno(), "the seccomp filter was refused")


# ── WORK FOLDERS (stub mode; Q-021c D12) ────────────────────────────────────
# STORE_STUB_WRITE names the ONLY folders a sealed program may change files
# in (':' between several; unset or empty = none at all, only /dev/null can
# be written). A folder qualifies only when the harness made it for exactly
# this: it holds the marker file below, it is this user's own, and it keeps
# clear of everything an unsealed program would run, import or reload.
STUB_WRITE_MARK = ".nyxus-stub-work"
_WRITE_MAX = 8
# never a work folder, nor anything beneath them: the real tools and data, device, kernel and
# runtime trees (/run/user holds the session's sockets and systemd's transient user units)
_WRITE_SYSTEM = _SYSTEM_DIRS + ("/dev", "/proc", "/sys", "/run")
# of EVERY home folder (the one store-io runs with and the account's real one): configs that are
# reloaded or autostarted, ~/.local/bin and user units, caches that hold compiled code, keys
_WRITE_HOME_KEEP = (".config", ".local", ".cache", ".ssh", ".gnupg")


def _within(path: str, top: str) -> bool:
    """path is top itself or lies beneath it (both real, absolute paths)."""
    return path == top or path.startswith(top.rstrip("/") + "/")


def _home_folders() -> list:
    """Every home folder that matters, as real paths: the one this process
    runs with ($HOME) and the account's own, also when this is a user
    namespace where the account shows under another id."""
    import pwd
    ids = {os.getuid(), os.geteuid()}
    try:
        with open("/proc/self/uid_map") as fh:
            for ln in fh:
                a = ln.split()
                if len(a) == 3:
                    inside, outside, count = int(a[0]), int(a[1]), int(a[2])
                    ids.update(outside + (u - inside) for u in tuple(ids) if inside <= u < inside + count)
    except (OSError, ValueError):
        pass
    found = [os.environ.get("HOME", ""), os.path.expanduser("~")]
    for u in sorted(ids):
        try:
            found.append(pwd.getpwuid(u).pw_dir)
        except KeyError:
            pass
    out = []
    for h in found:
        rp = os.path.realpath(h) if h and os.path.isabs(h) else ""
        if rp and rp != "/" and rp not in out:
            out.append(rp)
    return out


def _mounts_beneath(rp: str) -> str:
    """The first mount point strictly beneath rp ('' = none): what is mounted
    there is some other folder, which the checks on rp never saw."""
    try:
        with open("/proc/self/mountinfo") as fh:
            for ln in fh:
                a = ln.split(" ")
                if len(a) > 4:
                    mp = _re.sub(r"\\([0-7]{3})", lambda m: chr(int(m.group(1), 8)), a[4])
                    if mp != rp and _within(mp, rp):
                        return mp
    except OSError as e:
        return f"(the mount table cannot be read: {e.strerror})"
    return ""


# filesystems whose files ARE other folders' files (overlay's upper folder, a FUSE program's, a share's):
# a work folder on one could be a guarded folder under another name, so none is ever a work folder
_WRITE_RELAY_FS = ("overlay", "aufs", "fuse", "fuseblk", "nfs", "nfs4", "cifs", "smb3", "9p", "virtiofs", "ceph", "sshfs")


def _mount_rows() -> list:
    """/proc/self/mountinfo as [(mount id, device, the mount's root inside
    its filesystem, mount point, filesystem type)]. Raises OSError when it
    cannot be read."""
    def plain(s: str) -> str:
        return _re.sub(r"\\([0-7]{3})", lambda m: chr(int(m.group(1), 8)), s)
    rows = []
    with open("/proc/self/mountinfo") as fh:
        for ln in fh:
            a = ln.split(" ")
            if len(a) > 4 and "-" in a[6:]:
                rows.append((a[0], a[2], plain(a[3]), plain(a[4]), a[a.index("-", 6) + 1]))
    return rows


def _fs_place(fd: int, rp: str, rows: list) -> tuple[str, str, str]:
    """(device, path from the top of its own filesystem, filesystem type) of the open file fd,
    whose real path is rp. Q-021d D13: every name of one folder (its path, a
    bind mount of it or of a folder above it) has this ONE place; the mount
    the open file sits on is the kernel's own (fdinfo mnt_id), and its root
    column says which folder of the filesystem is shown there. Raises OSError
    when the place cannot be told."""
    import errno
    mnt = ""
    with open(f"/proc/self/fdinfo/{fd}") as fh:
        for ln in fh:
            if ln.startswith("mnt_id:"):
                mnt = ln.split()[1]
    for mid, dev, root, mp, kind in rows:
        if mid == mnt and root.startswith("/") and not root.endswith("//deleted") and _within(rp, mp):
            rest = rp[len(mp):] if mp != "/" else rp
            return dev, (root.rstrip("/") + "/" + rest.strip("/")).rstrip("/") or "/", kind
    raise OSError(errno.ESTALE, f"where {rp} lies in its filesystem cannot be told")


def _guard_place(path: str, rows: list) -> tuple[set, tuple, list]:
    """(ids, place, inner) of one folder a work folder must stay apart from:
    the (device, inode) of that folder and of every folder above it, its
    place (see _fs_place), and the place of every mount beneath it (in this
    mount namespace those show inside it). A folder that is not there, or
    that cannot be searched, counts through its nearest parent that can be
    opened, plus the names that are missing."""
    import errno
    rp, missing = os.path.realpath(path), []
    while True:
        try:
            fd = os.open(rp, os.O_PATH | os.O_DIRECTORY | os.O_CLOEXEC)
            break
        except OSError as e:
            if e.errno not in (errno.ENOENT, errno.ENOTDIR, errno.EACCES) or rp == "/":
                raise
            missing.insert(0, os.path.basename(rp))
            rp = os.path.dirname(rp)
    try:
        real = os.readlink(f"/proc/self/fd/{fd}")
        if not real.startswith("/") or real.endswith(" (deleted)"):
            raise OSError(errno.ESTALE, f"the real path of {path} cannot be told")
        dev, fsp, _kind = _fs_place(fd, real, rows)
        ids, cur = set(), real
        st = os.fstat(fd)
        ids.add((st.st_dev, st.st_ino))
        while cur != "/":                        # the real path's parents ARE its '..' chain
            cur = os.path.dirname(cur)
            st = os.stat(cur)
            ids.add((st.st_dev, st.st_ino))
    finally:
        os.close(fd)
    full = os.path.join(real, *missing)
    place = (dev, (fsp.rstrip("/") + "/" + "/".join(missing)).rstrip("/") or "/") if missing else (dev, fsp)
    inner = [(d, root) for _mid, d, root, mp, _kind in rows if root.startswith("/") and _within(mp, full)]
    return ids, place, inner


def _apart_by_identity(fd: int, rp: str, st, apart: list) -> str:
    """Q-021d D13: the work-folder checks before this one compare PATHS, and a
    bind mount gives a folder a second path (round 4: an alias of store-io's
    own folder, of the kit above it, of ~/.config/hypr). This compares the
    folders THEMSELVES: the work folder must not be, or hold, any guarded
    folder (its (device, inode) is not one of a guarded folder's or of the
    folders above it, and its place in its filesystem holds no guarded
    place), and must not lie in one that is guarded both ways (its place is
    not beneath a guarded place). For a folder guarded both ways, what is
    mounted beneath it counts as part of it: the work folder must neither
    lie in nor hold the folder shown there. '' = apart."""
    name = "STORE_STUB_WRITE"
    guards = [(what, p, True) for what, p in apart if p]
    for home in _home_folders():
        guards.append(("a home folder", home, False))     # beneath one is fine (the kit's own fake HOME)
        guards += [(f"{os.path.join(home, keep)}, which programs outside the seal run or reload",
                    os.path.join(home, keep), True) for keep in _WRITE_HOME_KEEP]
    for var in ("XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME", "XDG_RUNTIME_DIR"):
        x = os.environ.get(var, "")
        if x and os.path.isabs(x) and os.path.realpath(x) != "/":
            guards.append((f"${var}", x, True))
    # where the next python3 start (store-io's own, unsealed) reads code before store-io's first line
    # (PYTHONHOME may be prefix:exec_prefix)
    py = [x for v in ("PYTHONPATH", "PYTHONHOME") for x in os.environ.get(v, "").split(os.pathsep)]
    py += [os.environ.get(v, "") for v in ("PYTHONUSERBASE", "PYTHONPYCACHEPREFIX")]
    guards += [("a folder python3 reads code from before store-io starts", os.path.abspath(x), True)
               for x in py if x and os.path.realpath(os.path.abspath(x)) != "/"]
    guards += [("a system folder", d, True) for d in _WRITE_SYSTEM]
    try:
        rows = _mount_rows()
        wdev, wfs, kind = _fs_place(fd, rp, rows)
        if kind.split(".")[0] in _WRITE_RELAY_FS:
            return (f"{name}: {rp} is on a {kind} filesystem, which hands writes on to other folders "
                    f"(they cannot be told apart from the guarded ones)")
        for what, path, both_ways in guards:
            ids, (dev, fsp), inner = _guard_place(path, rows)
            if (st.st_dev, st.st_ino) in ids:
                return f"{name}: {rp} is or holds {what} ({path}) under another name (a bind mount)"
            for d, p in ((dev, fsp), *(inner if both_ways else ())):
                if d == wdev and _within(p, wfs):
                    return f"{name}: {rp} is or holds {what} ({path}) under another name (a bind mount)"
                if both_ways and d == wdev and _within(wfs, p):
                    return f"{name}: {rp} lies in {what} ({path}) under another name (a bind mount)"
    except OSError as e:
        return f"{name}: whether {rp} is a guarded folder under another name cannot be told ({e.strerror or e})"
    return ""


def _vet_write_folder(raw: str, apart: list) -> tuple[str, int, str]:
    """(problem, open folder, real path) of one STORE_STUB_WRITE entry. The
    folder is opened ONCE and every check looks at that open folder (its real
    path is the kernel's own, read back from the open file), and that same
    open folder becomes the Landlock rule: what was checked is what is
    writable, whatever a link or a rename does afterwards. `apart` is
    [(what, real path)]: folders it must not be, hold, or lie in. Each
    guarded folder is compared by its path AND by identity, so a second
    name for it (a bind mount, Q-021d D13) is refused too."""
    name = "STORE_STUB_WRITE"
    if not raw or any(c in raw for c in "\0\n") or not os.path.isabs(raw):
        return f"{name} must name absolute folders (':' between them, none empty): {raw!r}", -1, ""
    try:
        fd = os.open(raw, os.O_PATH | os.O_DIRECTORY | os.O_CLOEXEC)
    except OSError as e:
        return f"{name}: {raw} is not a folder that can be opened ({e.strerror})", -1, ""
    why = ""
    try:
        st = os.fstat(fd)
        rp = os.readlink(f"/proc/self/fd/{fd}")
        if not rp.startswith("/") or rp.endswith(" (deleted)") or os.stat(rp).st_ino != st.st_ino:
            why = f"{name}: the real path of {raw} cannot be told"
        elif rp == "/" or any(_within(rp, d) for d in _WRITE_SYSTEM):
            why = f"{name}: {rp} is a system folder"
        elif st.st_uid != os.geteuid():
            why = f"{name}: {rp} is not owned by this user (owner id {st.st_uid})"
        if not why:
            try:
                mk = os.stat(STUB_WRITE_MARK, dir_fd=fd, follow_symlinks=False)
                if not stat.S_ISREG(mk.st_mode) or mk.st_uid != os.geteuid():
                    why = f"{name}: the marker {STUB_WRITE_MARK} in {rp} is not a plain file of this user"
            except OSError:
                why = (f"{name}: {rp} is not marked as a work folder (the harness creates an empty file "
                       f"{STUB_WRITE_MARK} in a folder it made for the stand-ins to write in)")
        for what, other in apart if not why else ():
            if other and (_within(rp, other) or _within(other, rp)):
                why = f"{name}: {rp} overlaps {what} ({other})"
                break
        for home in _home_folders() if not why else ():
            if _within(home, rp):
                why = f"{name}: {rp} holds a home folder ({home})"
                break
            for keep in _WRITE_HOME_KEEP:
                if _within(rp, os.path.join(home, keep)):
                    why = f"{name}: {rp} lies in {os.path.join(home, keep)}, which programs outside the seal run or reload"
                    break
            if why:
                break
        for var in ("XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME", "XDG_RUNTIME_DIR") if not why else ():
            x = os.environ.get(var, "")
            x = os.path.realpath(x) if x and os.path.isabs(x) else ""
            if x and x != "/" and (_within(rp, x) or _within(x, rp)):
                why = f"{name}: {rp} overlaps ${var} ({x})"
                break
        if not why:
            mp = _mounts_beneath(rp)
            if mp:
                why = f"{name}: {rp} holds a mount point ({mp})"
        if not why:
            why = _apart_by_identity(fd, rp, st, apart)
    except OSError as e:
        why = f"{name}: {raw} cannot be checked ({e.strerror})"
    if why:
        os.close(fd)
        return why, -1, ""
    return "", fd, rp


def _dev_null() -> int:
    """/dev/null, opened once and checked to be the null device itself."""
    import errno
    fd = os.open("/dev/null", os.O_PATH | os.O_NOFOLLOW | os.O_CLOEXEC)
    st = os.fstat(fd)
    if not stat.S_ISCHR(st.st_mode) or st.st_rdev != os.makedev(1, 3):
        os.close(fd)
        raise OSError(errno.ENODEV, "/dev/null is not the null device")
    return fd


def _stub_folder(name: str, raw: str) -> tuple[str, str]:
    """(problem, real path) of one stub folder. Q-021c D10 + D10b: the value
    AND its real path (a link may lead to a folder whose name, or whose
    parent's name, holds a ':') must each be ONE plain absolute folder: no
    ':' (the PATH separator), no NUL or newline, not empty."""
    if not raw or any(c in raw for c in ":\0\n"):
        return f"{name} must be one plain folder (no ':' and not empty)", ""
    if not os.path.isabs(raw) or not os.path.isdir(raw):
        return f"{name} is not an existing absolute folder", ""
    rp = os.path.realpath(raw)
    if not rp or any(c in rp for c in ":\0\n"):
        return f"{name} must be one plain folder: its real path {rp!r} holds a ':'", ""
    if _is_system_dir(rp):
        return f"{name} is a system folder ({rp})", ""
    return "", rp


def _stub_seal() -> tuple[str, str, str, object]:
    """(problem, stand-in folder, tools folder, kernel seal), each a REAL path.
    problem '' = sealed. Q-021c N1: EVERY entry of the stand-in folder is
    checked, whatever its name: it must be a file of our own that lives in
    that folder (a link may only point at another stand-in there), never a
    link out to a real tool (`elevate -> /usr/bin/sudo`), never root's or
    anyone else's, never set-user-id; the folder is ours and not a system
    folder. Every check reads the REAL folders, and only they go on PATH.
    D12: the work folders of STORE_STUB_WRITE are vetted here too and end up
    in the seal (seal.writes); nothing else is writable under it."""
    if _real_root():
        return "stub mode never runs as the real root", "", "", None
    if os.uname().machine != "x86_64":
        return "stub mode is sealed by the kernel on x86_64 only", "", "", None
    why, sd = _stub_folder("STORE_STUB_DIR", STUB_DIR)
    if why:
        return why, "", "", None
    why = _privileged_file(sd)
    if why:
        return f"STORE_STUB_DIR {why} ({sd})", "", "", None
    td = ""
    if "STORE_STUB_TOOLS" in os.environ:
        why, td = _stub_folder("STORE_STUB_TOOLS", STUB_TOOLS)
        if why:
            return why, "", "", None
        if td == sd:
            return "STORE_STUB_TOOLS is not a separate folder", "", "", None
    seen: dict = {}
    wfds: list = []
    nfd = -1
    try:
        abi = _landlock_abi()                       # no Landlock, or one too old: nothing runs
        writes = []
        raw_w = os.environ.get("STORE_STUB_WRITE", "")
        pieces = raw_w.split(":") if raw_w else []
        if len(pieces) > _WRITE_MAX:
            return f"STORE_STUB_WRITE names more than {_WRITE_MAX} folders", "", "", None
        apart = [("store-io's own folder", _HERE),
                 ("the folder store-io is started from", os.path.realpath(os.path.dirname(os.path.abspath(__file__)))),
                 ("the stand-in folder", sd), ("the tools folder", td)]
        for piece in pieces:
            why, wfd, wrp = _vet_write_folder(piece, apart)
            if why:
                return why, "", "", None
            wfds.append(wfd)
            writes.append(wrp)
        nfd = _dev_null()
        for n in sorted(os.listdir(sd)):
            rp = os.path.realpath(os.path.join(sd, n))
            if os.path.dirname(rp) != sd:
                kind = "a privileged or package tool" if _dangerous(rp) else "another file"
                return f"the stand-in {n} in STORE_STUB_DIR points outside it, at {kind} ({rp})", "", "", None
            if os.path.isdir(rp):
                return f"STORE_STUB_DIR holds a folder: {n}", "", "", None
            why = _privileged_file(rp)
            if why:
                return f"the stand-in {n} in STORE_STUB_DIR {why}", "", "", None
            if os.access(rp, os.X_OK):
                # a stand-in may be NAMED like a real tool (that is its job): the name check is for tools only
                why = _vet_stand_in(rp, seen)
                if why:
                    return f"STORE_STUB_DIR: {why}", "", "", None
        for n in sorted(os.listdir(td)) if td else ():
            rp = os.path.realpath(os.path.join(td, n))
            if _dangerous(n) or _dangerous(rp):
                return f"STORE_STUB_TOOLS holds a privileged or package tool: {n} -> {rp}", "", "", None
            if os.path.isdir(rp):
                return f"STORE_STUB_TOOLS holds a folder: {n}", "", "", None
            try:
                if os.stat(rp).st_mode & 0o6000:
                    return f"STORE_STUB_TOOLS holds a set-user-id tool: {n} -> {rp}", "", "", None
            except OSError as e:
                return f"STORE_STUB_TOOLS entry {n} cannot be checked ({e.strerror})", "", "", None
            why = _vet_exec(os.path.join(td, n), False, seen)
            if why:
                return f"STORE_STUB_TOOLS: {why}", "", "", None
        seal = _KernelSeal(_landlock(seen.values(), wfds, nfd, abi), abi, writes)
    except OSError as e:
        return f"the kernel seal could not be set up ({e})", "", "", None
    finally:
        for fd in (*seen.values(), *wfds, nfd):
            if fd >= 0:
                os.close(fd)
    return "", sd, td, seal


def _vet_stand_in(rp: str, seen: dict) -> str:
    """A stand-in: our own plain file in the stand-in folder (any name), and
    its interpreter chain vetted like a tool."""
    try:
        fd = os.open(rp, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC)
    except OSError as e:
        return f"the stand-in {os.path.basename(rp)} cannot be opened ({e.strerror})"
    try:
        st = os.fstat(fd)
        if not stat.S_ISREG(st.st_mode) or st.st_mode & 0o6000 or st.st_uid != os.geteuid():
            return f"the stand-in {os.path.basename(rp)} is not a plain file of this user"
        key = (st.st_dev, st.st_ino)
        if key in seen:
            return ""
        head = os.pread(fd, 4096, 0)
        seen[key] = fd
        fd = -1
    finally:
        if fd >= 0:
            os.close(fd)
    if head.startswith(b"#!"):
        words = head[2:].split(b"\n", 1)[0].split()
        if not words or not words[0].startswith(b"/"):
            return f"the stand-in {os.path.basename(rp)}: its #! line names no absolute interpreter"
        return _vet_exec(os.fsdecode(words[0]), False, seen, 1)
    if head.startswith(b"\x7fELF"):
        try:
            interp = _elf_interp(head, seen[key])
        except (ValueError, UnicodeDecodeError, struct.error, OSError) as e:
            return f"the stand-in {os.path.basename(rp)}: its program header cannot be read ({e})"
        return _vet_exec(interp, False, seen, 1) if interp else ""
    return ""


if STUB:
    STUB_PROBLEM, _SD, _TD, _KSEAL = _stub_seal()
    # from here on the stub folders ARE their vetted real paths (never the raw strings)
    STUB_DIR, STUB_TOOLS = (_SD, _TD) if not STUB_PROBLEM else ("", "")
    _entries = [d for d in (STUB_DIR, STUB_TOOLS) if d]
    STUB_PATH = ":".join(_entries)
    # the structural half of the invariant, asserted rather than assumed: PATH splits into
    # exactly the vetted folders, each absolute, none empty, none a system folder
    if STUB_PATH and (STUB_PATH.split(":") != _entries
                      or not all(os.path.isabs(e) and not _is_system_dir(e) for e in _entries)):
        STUB_PROBLEM, STUB_DIR, STUB_TOOLS, STUB_PATH, _KSEAL = "the sealed PATH did not split into its folders", "", "", "", None
    # the AUR helper is a stand-in too (it would otherwise be a real binary)
    AUR_HELPER = os.path.join(STUB_DIR, "paru") if STUB_DIR and os.access(os.path.join(STUB_DIR, "paru"), os.X_OK) else ""
    # every subprocess of this process (shutil.which, bare names, the
    # stand-ins' own children) resolves on the sealed PATH only
    os.environ["PATH"] = STUB_PATH or "/nonexistent"
    # what the seal of this run holds, for `store-io mode` and the tests: the kernel's Landlock
    # version, whether signals stay inside the seal (version 6+), and the vetted work folders
    STUB_WRITE = list(_KSEAL.writes) if _KSEAL is not None else []
    STUB_SEAL = ({"landlock": _KSEAL.abi, "signals": _KSEAL.signals, "write": STUB_WRITE} if _KSEAL is not None
                 else {"landlock": 0, "signals": False, "write": []})
else:
    STUB_PROBLEM, STUB_PATH, _KSEAL, STUB_WRITE, STUB_SEAL = "", "", None, [], {}


def _stub_env() -> dict:
    """The environment a stub-mode command runs in: the sealed PATH, nothing
    else on it, and the helpers' program hooks pointed at the stand-ins."""
    if STUB_PROBLEM:
        raise RuntimeError("stub mode refused to run anything: " + STUB_PROBLEM)
    return dict(os.environ, PATH=STUB_PATH, LC_ALL="C", LANG="C",
                NYXUS_PKG_PACMAN=os.path.join(STUB_DIR, "pacman"), NYXUS_PKG_PACCACHE=os.path.join(STUB_DIR, "paccache"))


def _stub_allowed(head: str) -> bool:
    """Stub mode: may this program run? A stand-in in STORE_STUB_DIR, or a
    plain tool in STORE_STUB_TOOLS that is not (and does not link to) a
    privileged / package tool. Anything else, absolute real paths included,
    is refused. (A first, friendly check: the kernel seal is what holds.)"""
    if STUB_PROBLEM or not STUB_DIR or _KSEAL is None:
        return False
    if "/" not in head:
        head = shutil.which(head, path=STUB_PATH) or ""
        if not head:
            return False
    head = os.path.abspath(head)
    rp = os.path.realpath(head)
    if os.path.dirname(rp) == STUB_DIR:
        return os.access(rp, os.X_OK)
    if STUB_TOOLS and os.path.dirname(head) == STUB_TOOLS:
        return not _dangerous(head) and not _dangerous(rp) and os.access(head, os.X_OK)
    return False


def _stub_guard(cmd: list[str]) -> list[str]:
    """Stub mode: the command of a transaction must BE a stand-in. A bare
    name is resolved in STORE_STUB_DIR; anything else is refused."""
    if not STUB:
        return cmd
    if STUB_PROBLEM:
        raise RuntimeError("stub mode refused to run anything: " + STUB_PROBLEM)
    head = cmd[0]
    if "/" not in head:
        head = os.path.join(STUB_DIR, head)
    if not STUB_DIR or os.path.dirname(os.path.realpath(head)) != STUB_DIR or not os.access(head, os.X_OK):
        raise RuntimeError(f"stub mode refused a real program: {cmd[0]}")
    return [head, *cmd[1:]]


if STUB:
    # Belt and braces: in stub mode EVERY program this process starts (the
    # read-only queries included) goes through _stub_allowed AND puts the
    # kernel seal on itself before it executes anything, so no code path can
    # reach a real tool by an absolute path either.
    class _SealedPopen(subprocess.Popen):
        def __init__(self, args, *a, **kw):
            argv = [args] if isinstance(args, (str, bytes)) else list(args)
            head = str(kw.get("executable") or (argv[0] if argv else ""))
            if kw.get("shell") or not _stub_allowed(head) or a:
                raise PermissionError(1, f"stub mode refused a real program: {head}")
            env = kw.get("env")
            if env is not None and env.get("PATH") != STUB_PATH:
                kw["env"] = dict(env, PATH=STUB_PATH)
            theirs = kw.get("preexec_fn")
            # the child tells why its seal failed through this pipe (preexec_fn itself can only
            # say "an exception occurred"); close_fds shuts it in the child before the program runs
            rfd, wfd = os.pipe()

            def _sealed_child(seal=_KSEAL, theirs=theirs, wfd=wfd):
                try:
                    seal()              # no_new_privs + Landlock + seccomp: cannot be undone below
                except BaseException as e:
                    try:
                        os.write(wfd, (getattr(e, "strerror", "") or str(e)).encode("utf-8", "replace")[:300])
                    except OSError:
                        pass
                    raise
                if theirs is not None:
                    theirs()
            kw["preexec_fn"] = _sealed_child
            kw["close_fds"] = True
            kw.setdefault("stdin", subprocess.DEVNULL)      # never store-io's own stdin (a terminal, say)
            try:
                super().__init__(args, **kw)
            except subprocess.SubprocessError:
                # the seal could not be put on AFTER the fork (Q-021c r3 note): the child stopped
                # before it ran anything. An ordinary refusal (an OSError), so every caller reports
                # it the way it reports any program that could not be started: a `done` event.
                os.close(wfd)
                wfd = -1
                try:
                    why = os.read(rfd, 400).decode("utf-8", "replace")
                except OSError:
                    why = ""
                raise PermissionError(1, "stub mode refused to run anything: the kernel seal could not be put on "
                                         f"{os.path.basename(head)} ({why or 'the program could not be prepared'})") from None
            finally:
                for fd in (rfd, wfd):
                    if fd >= 0:
                        os.close(fd)

    subprocess.Popen = _SealedPopen     # subprocess.run / check_output use it too


def _rb(name: str) -> str:
    """The program a transaction runs: rootbin() (absolute, root-owned), or
    in stub mode the stand-in of the same name in $STORE_STUB_DIR."""
    if STUB:
        if STUB_PROBLEM:
            raise RuntimeError("stub mode refused to run anything: " + STUB_PROBLEM)
        p = os.path.join(STUB_DIR, os.path.basename(name))
        if not STUB_DIR or not os.access(p, os.X_OK):
            raise RuntimeError(f"stub mode: no stand-in for {os.path.basename(name)} in STORE_STUB_DIR")
        return p
    return rootbin(name)


def _rb_or_empty(name: str) -> str:
    try:
        return _rb(name)
    except (RuntimeError, RootBinError):
        return ""


def _nyxus_update() -> str:
    return _rb_or_empty("nyxus-update") if STUB else NYXUS_UPDATE


def _no_verb() -> RuntimeError:
    """The refusal when the package helper cannot do a verb (M-13: no pkexec pacman
    fallback). A missing or untrusted helper (or a refused stub seal) says that first."""
    _rb(PKG_HELPER)
    return RuntimeError(NEEDS_PKG_HELPER)


def _helper_verbs() -> set[str]:
    """What the installed nyxus-pkg-helper can do. Its `# verbs:` line says
    so; an older copy without that line knows install/remove/update only.
    Missing (or not root-owned) = nothing: the Store then REFUSES in words
    (M-13: no fallback to a bare pkexec pacman)."""
    path = _rb_or_empty(PKG_HELPER)
    if not path:
        return set()
    try:
        with open(path, errors="replace") as fh:
            head = fh.read(8192)
    except OSError:
        return set()
    for line in head.splitlines():
        if line.startswith("# verbs:"):
            return set(line.split(":", 1)[1].split())
    return {"install", "remove", "update"}


def _update_knows(flag: str) -> bool:
    """Does the installed nyxus-update accept `flag`? (read, never run)"""
    nu = _nyxus_update()
    try:
        with open(nu, errors="replace") as fh:
            return f"{flag})" in fh.read()
    except (OSError, TypeError):
        return False


ROLLBACK_EXPECT = ""


def _run(cmd: list[str], timeout: int = 20) -> str:
    """stdout of a read-only query, in English, never raising."""
    env = dict(os.environ, LC_ALL="C", LANG="C")
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env=env, errors="replace")
        return r.stdout or ""
    except Exception as _e:
        log_exc("store run", _e)
        return ""


def _run_ex(cmd: list[str], timeout: int = 20, ok_rc: tuple = (0,)) -> tuple[str, str]:
    """(stdout, why-it-failed) of a read-only query: "" as the reason means it answered. A command that
    exits non-zero with nothing on stdout, times out, or cannot start is a failure, never an empty list."""
    env = dict(os.environ, LC_ALL="C", LANG="C")
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env=env, errors="replace")
    except subprocess.TimeoutExpired:
        return "", "%s did not answer in time (it may be busy)" % os.path.basename(cmd[0])
    except Exception as _e:
        log_exc("store run", _e)
        return "", "%s could not run (%s)" % (os.path.basename(cmd[0]), str(_e).split(": ", 1)[-1])
    out = r.stdout or ""
    stderr_err = any(ln.strip().lower().startswith("error:") for ln in (r.stderr or "").splitlines())
    if (r.returncode not in ok_rc or (r.returncode != 0 and stderr_err)) and not out.strip():
        err = (r.stderr or "").strip().splitlines()
        return "", "%s failed: %s" % (os.path.basename(cmd[0]), err[-1] if err else "exit %d" % r.returncode)
    return out, ""


def _state() -> dict:
    try:
        return json.loads(STATE.read_text())
    except (OSError, json.JSONDecodeError):
        return {}


def _set_state(**kw) -> None:
    st = _state()
    st.update(kw)
    try:
        STATE_DIR.mkdir(parents=True, exist_ok=True)
        STATE.write_text(json.dumps(st))
    except OSError:
        pass


def _appstream():
    """Shared AppStream catalogue. None if the data package is missing."""
    global _AS
    if _AS is False:
        return None
    if _AS is not None:
        return _AS
    try:
        appstream = _load_beside("nyxus_appstream", str(OPT))
        if not appstream.Catalog.available():
            _AS = False
            return None
        _AS = appstream
        return _AS
    except Exception as _e:
        log_exc("store appstream", _e)
        _AS = False
        return None


def _theme_icon(pkg: str) -> str:
    names = [pkg]
    stem = pkg.split("-")[0]
    if stem and stem not in names:
        names.append(stem)
    alias = THEME_ALIAS.get(pkg)
    if alias and alias not in names:
        names.append(alias)
    for n in names:
        for size in ("128x128", "64x64", "48x48"):
            p = Path(f"/usr/share/icons/hicolor/{size}/apps/{n}.png")
            if p.is_file():
                return str(p)
        for size in ("64x64", "48x48", "128x128"):
            p = Path(f"/usr/share/icons/Papirus/{size}/apps/{n}.svg")
            if p.is_file():
                return str(p)
        p = Path(f"/usr/share/icons/hicolor/scalable/apps/{n}.svg")
        if p.is_file():
            return str(p)
        for ext in ("png", "svg"):
            p = Path(f"/usr/share/pixmaps/{n}.{ext}")
            if p.is_file():
                return str(p)
        for base in ("/var/lib/flatpak/exports/share/icons/hicolor", os.path.expanduser("~/.local/share/flatpak/exports/share/icons/hicolor")):
            for size in ("128x128", "scalable", "256x256", "64x64"):
                for ext in ("png", "svg"):
                    p = Path(f"{base}/{size}/apps/{n}.{ext}")
                    if p.is_file():
                        return str(p)
    return ""


def _art_for(pkg: str) -> tuple[str, str, str]:
    """(icon_path, shot_path, kind) — local files only. No network."""
    icon = ""
    shot = ""
    mod = _appstream()
    info = None
    if mod is not None:
        try:
            cat = mod.catalog()
            info = cat.get(pkg)
            if info is None:
                stem = pkg.split("-")[0]
                if stem != pkg:
                    info = cat.get(stem)
        except Exception as _e:
            log_exc("store appstream info", _e)
            info = None
    if info is not None:
        try:
            ip = info.icon_path()
            if ip is not None:
                icon = str(ip)
        except Exception as _e:
            log_exc("store appstream", _e)
            pass
        urls = list(getattr(info, "screenshots", None) or [])
        if urls:
            try:
                cached = mod.cached_screenshot(urls[0])
                if cached is not None:
                    shot = str(cached)
            except Exception as _e:
                log_exc("store appstream shot", _e)
                pass
    # The AppStream catalog on this machine ships ONLY .jxl icons, which Qt cannot decode, so
    # every card drew blank. Skip those and fall back to the theme's PNG/SVG icon.
    if icon.lower().endswith((".jxl", ".jp2", ".avif", ".heic")):
        icon = ""
    if not icon:
        icon = _theme_icon(pkg)
    kind = "shot" if shot else ("icon" if icon else "")
    return icon, shot, kind


def _appstream_repo(pkg: str) -> str:
    mod = _appstream()
    if mod is None:
        return ""
    try:
        info = mod.catalog().get(pkg)
        if info is None:
            return ""
        return str(getattr(info, "repo", "") or "")
    except Exception as _e:
        log_exc("store appstream repo", _e)
        return ""


def _decorate(app: dict, inst: dict[str, str], fp_inst: dict[str, str] | None = None) -> dict:
    art_pkg = app.get("id") or (app.get("pkgs") or [""])[0] or ""
    icon, shot, kind = _art_for(art_pkg)
    app["icon"] = icon
    app["shot"] = shot
    app["art"] = shot or icon
    app["artKind"] = kind
    src = (app.get("source") or "pacman").lower()
    repo = str(app.get("repo") or "")
    if not repo:
        if src == "aur":
            repo = "AUR"
        elif src == "flatpak":
            repo = "flatpak"
        else:
            repo = _appstream_repo(art_pkg) or "pacman"
    app["repo"] = repo
    ver = str(app.get("version") or "")
    if not ver:
        if src == "flatpak" and fp_inst is not None:
            pkg0 = (app.get("pkgs") or [""])[0] or ""
            ver = fp_inst.get(pkg0, "") or fp_inst.get(art_pkg, "")
        else:
            ver = inst.get(art_pkg, "")
            if not ver:
                for p in app.get("pkgs") or []:
                    if p in inst:
                        ver = inst[p]
                        break
    app["version"] = ver
    if src in ("flatpak", "flathub") and "verified" not in app:
        pkg0 = (app.get("pkgs") or [""])[0] or ""
        app["verified"] = bool(_flathub_verified(pkg0) or (art_pkg and _flathub_verified(art_pkg)))
    return app


INSTALLED_ERR = ""      # why the installed-apps map is empty, shown by the Store


FLATPAK_ERR = ""


def _installed() -> dict[str, str]:
    if MOCK:
        base = dict(_fix().get("installed") or {})
        ov = _overlay()
        base.update(ov.get("add") or {})
        for n in ov.get("del") or []:
            base.pop(n, None)
        return base
    global INSTALLED_ERR
    try:
        r = subprocess.run(["pacman", "-Q"], capture_output=True, text=True, timeout=20)
        if r.returncode != 0 and not (r.stdout or "").strip():
            raise RuntimeError((r.stderr or "").strip().splitlines()[-1] if (r.stderr or "").strip() else f"pacman exited {r.returncode}")
        out: dict[str, str] = {}
        for line in r.stdout.splitlines():
            parts = line.split()
            if parts:
                out[parts[0]] = parts[1] if len(parts) > 1 else ""
        INSTALLED_ERR = ""
        return out
    except subprocess.TimeoutExpired as e:
        log_exc("store installed-map", e)
        INSTALLED_ERR = "pacman did not answer in time (it may be busy with an update)"
    except Exception as e:
        INSTALLED_ERR = log_exc("store installed-map", e).split(": ", 1)[-1]
    return {}


def _flatpak_installed() -> dict[str, str]:
    if MOCK:
        base = dict(_fix().get("flatpak_installed") or {})
        ov = _overlay()
        base.update(ov.get("fadd") or {})
        for n in ov.get("fdel") or []:
            base.pop(n, None)
        return base
    global FLATPAK_ERR
    if not HAS_FLATPAK:
        return {}
    try:
        r = subprocess.run(
            ["flatpak", "list", "--app", "--columns=application,version"],
            capture_output=True, text=True, timeout=10,
        )
        if r.returncode != 0 and not (r.stdout or "").strip():
            err = (r.stderr or "").strip().splitlines()
            raise RuntimeError(err[-1] if err else "flatpak exited %d" % r.returncode)
        FLATPAK_ERR = ""
        out: dict[str, str] = {}
        for line in (r.stdout or "").splitlines():
            parts = line.split(maxsplit=1)
            if parts:
                out[parts[0]] = parts[1] if len(parts) > 1 else ""
        return out
    except Exception as e:
        FLATPAK_ERR = "flatpak could not list its apps (%s)" % str(log_exc("store flatpak-installed", e)).split(": ", 1)[-1]
        return {}


def _keep_source(source: str, include_aur: bool, include_flatpak: bool) -> bool:
    s = (source or "pacman").lower()
    if s == "aur" and not include_aur:
        return False
    if s in ("flatpak", "flathub") and not include_flatpak:
        return False
    return True


# Shipped next to this script. QA 2026-11-20: a machine with no
# ~/.config/nyxus/store-catalog.json (the MSI) got an empty Store, Featured
# included. The user's file still wins when it exists.
CATALOG_DEFAULT = Path(__file__).resolve().with_name("store-catalog.default.json")


def _load_catalog() -> dict:
    for path in (CATALOG, CATALOG_DEFAULT):
        try:
            return json.loads(path.read_text())
        except (OSError, json.JSONDecodeError):
            continue
    return {"featured": [], "categories": []}


def _apps_from_catalog(
    cat: dict,
    inst: dict[str, str],
    fp_inst: dict[str, str],
    include_aur: bool,
    include_flatpak: bool,
) -> tuple[list, list]:
    cats = []
    for c in cat.get("categories") or []:
        apps = []
        for a in c.get("apps") or []:
            src = a.get("source") or "pacman"
            if not _keep_source(src, include_aur, include_flatpak):
                continue
            pkgs = list(a.get("pkgs") or [a.get("id")])
            if src == "flatpak":
                installed = all(p in fp_inst for p in pkgs) if pkgs else False
            else:
                installed = all(p in inst for p in pkgs) if pkgs else False
            # other sources the same app is offered from (details page picker);
            # an app installed from its alternative counts as installed
            alts = []
            for al in a.get("alt") or []:
                asrc = (al.get("source") or "").lower()
                if not asrc or not _keep_source(asrc, include_aur, include_flatpak):
                    continue
                apk = list(al.get("pkgs") or [])
                ainst = bool(apk) and all(p in (fp_inst if asrc == "flatpak" else inst) for p in apk)
                alt_row = {"source": asrc, "pkgs": apk, "installed": ainst,
                           "version": (fp_inst if asrc == "flatpak" else inst).get(apk[0], "") if apk else ""}
                if asrc in ("flatpak", "flathub"):
                    alt_row["verified"] = bool(apk and _flathub_verified(apk[0]))
                alts.append(alt_row)
            via = ""
            if not installed:
                for al in alts:
                    if al["installed"]:
                        via = al["source"]
            apps.append(_decorate({
                "id": a.get("id"),
                "name": a.get("name"),
                "summary": a.get("summary") or "",
                "pkgs": pkgs,
                "source": src,
                "installed": installed,
                "keywords": a.get("keywords") or "",
                "alt": alts,
                "installedVia": via,
            }, inst, fp_inst))
        if apps:
            cats.append({"id": c.get("id"), "name": c.get("name"), "icon": c.get("icon") or "", "search": c.get("search") or "", "apps": apps})
    featured_ids = list(cat.get("featured") or [])
    featured = []
    for fid in featured_ids:
        for c in cats:
            for a in c["apps"]:
                if a["id"] == fid:
                    featured.append(a)
    return cats, featured


def _recommended(
    inst: dict[str, str],
    fp_inst: dict[str, str],
    include_flatpak: bool,
    cats: list | None = None,
    cat: dict | None = None,
) -> list:
    try:
        doc = {"apps": _fix().get("recommended") or []} if (MOCK and _fix().get("recommended")) else json.loads(RECO.read_text())
    except (OSError, json.JSONDecodeError):
        doc = None
    if doc is None:
        # No system list (/usr/share/nyxus/store-recommended.json): the
        # catalog's own picks, each with the reason it is recommended.
        by_id = {a["id"]: a for c in (cats or []) for a in c["apps"]}
        out = []
        for r in (cat or {}).get("recommended") or []:
            a = by_id.get(r.get("id"))
            if a:
                out.append(dict(a, summary=r.get("why") or a.get("summary") or "", why=r.get("why") or ""))
        return out
    out = []
    use_fp = bool(include_flatpak and HAS_FLATPAK)
    for a in doc.get("apps") or []:
        pkg = a.get("pacman") or ""
        fid = a.get("flatpak") or ""
        # already installed from the Arch repositories: recommend that copy (Open), never a second one from Flathub
        if use_fp and fid and not (pkg and pkg in inst):
            out.append(_decorate({
                "id": pkg or fid,
                "name": a.get("name") or pkg or fid,
                "summary": a.get("why") or "",
                "pkgs": [fid],
                "source": "flatpak",
                "repo": "flatpak",
                "installed": fid in fp_inst,
                "version": fp_inst.get(fid, ""),
            }, inst, fp_inst))
            continue
        if not pkg:
            continue
        out.append(_decorate({
            "id": pkg,
            "name": a.get("name") or pkg,
            "summary": a.get("why") or "",
            "pkgs": [pkg],
            "source": "pacman",
            "installed": pkg in inst,
        }, inst, fp_inst))
    return out


def _repo_meta(names: list[str]) -> dict[str, dict]:
    """Version, repo, sizes and one-line description of repo packages, one call."""
    if MOCK:
        return dict(_fix().get("repo_meta") or {})
    names = [n for n in names if not _bad_pkg(n)]
    out: dict[str, dict] = {}
    if not names:
        return out
    for b in _parse_blocks(_run(["pacman", "-Si", *names], 25)):
        n = b.get("Name")
        if n:
            out[n] = {"version": b.get("Version", ""), "repo": b.get("Repository", ""), "dl": _bytes(b.get("Download Size", "")),
                      "isize": _bytes(b.get("Installed Size", "")), "desc": b.get("Description", "")}
    return out


def cmd_catalog(include_aur: bool, include_flatpak: bool) -> None:
    cat = _load_catalog()
    inst = _installed()
    fp_inst = _flatpak_installed() if include_flatpak else {}
    cats, featured = _apps_from_catalog(cat, inst, fp_inst, include_aur, include_flatpak)
    reco = _recommended(inst, fp_inst, include_flatpak, cats, cat)
    by_id = {a["id"]: a for c in cats for a in c["apps"]}
    collections = []
    for col in cat.get("collections") or []:
        ids = [i for i in col.get("apps") or [] if i in by_id]
        if ids:
            collections.append({"id": col.get("id") or "", "name": col.get("name") or "", "blurb": col.get("blurb") or "",
                                "apps": ids, "installed": sum(1 for i in ids if by_id[i]["installed"] or by_id[i].get("installedVia"))})
    meta = _repo_meta([p for c in cats for a in c["apps"] if a.get("source") == "pacman" for p in a.get("pkgs") or []]
                      + [p for a in reco if a.get("source") == "pacman" for p in a.get("pkgs") or []])
    for lst in ([a for c in cats for a in c["apps"]] + featured + reco):
        m = meta.get((lst.get("pkgs") or [""])[0])
        if m and lst.get("source") == "pacman":
            lst["dlSize"], lst["instSize"] = m["dl"], m["isize"]
            if not lst.get("version"):
                lst["availVersion"] = m["version"]
            if lst.get("repo") in ("", "pacman"):
                lst["repo"] = m["repo"] or lst.get("repo")
    for c in cats:
        for a in c["apps"]:
            a["category"] = c.get("name") or ""
            a["categoryId"] = c.get("id") or ""
    json.dump({"mode": MODE, "lastChecked": _state().get("checked", 0),
               "aurHelperName": os.path.basename(AUR_HELPER) if AUR_HELPER else "",
        "categories": cats,
        "featured": featured,
        "recommended": reco,
        "collections": collections,
        "catalogApps": len(by_id),
        "installedCount": sum(1 for c in cats for a in c["apps"] if a["installed"]),
        "includeAur": include_aur,
        "includeFlatpak": include_flatpak,
        "hasAurHelper": bool(AUR_HELPER),
        "hasFlatpak": HAS_FLATPAK,
        "installedError": INSTALLED_ERR or FLATPAK_ERR,
    }, sys.stdout)


def _upd_row(name: str, frm: str, to: str, source: str, repo: str) -> dict:
    return {
        "id": name,
        "name": name,
        "from": frm,
        "to": to,
        "version": to or frm,
        "pkgs": [name],
        "source": source,
        "repo": repo,
    }


_RESTART = ("linux", "systemd", "glibc", "nvidia", "mesa", "dbus", "hyprland", "wayland", "xorg-server", "grub", "intel-ucode", "amd-ucode")


def _needs_restart(name: str) -> bool:
    """A package whose new version only takes effect after a restart."""
    n = name.lower()
    for k in _RESTART:
        if n == k or n.startswith(k + "-"):
            return True
    return n.startswith("linux") and not n.startswith("linux-api") or n.startswith("nvidia")


def _list_cmd(cmd: list[str], timeout: int, label: str, errors: list[str], ok_codes=(0, 1, 2)) -> list[str]:
    """Run an update-listing command. Returns its lines; a timeout, a missing tool or an error
    exit is logged and appended to `errors` in plain words, never turned into an empty list."""
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, env=dict(os.environ, LC_ALL="C"))
    except subprocess.TimeoutExpired as e:
        log_exc(f"store updates {label}", e)
        errors.append(f"{label} did not answer in {timeout} seconds")
        return []
    except OSError as e:
        errors.append(f"{label}: {log_exc(f'store updates {label}', e)}")
        return []
    err = (r.stderr or "").strip()
    out = (r.stdout or "").strip()
    # checkupdates / pacman -Qu / paru -Qua exit 1 or 2 with no output for "nothing to update";
    # an exit with no output AND a message on stderr is a real failure
    if r.returncode not in ok_codes or (r.returncode != 0 and not out and err):
        why = err.splitlines()[-1] if err else f"exit code {r.returncode}"
        log_exc(f"store updates {label}", RuntimeError(why))
        errors.append(f"{label}: {why}")
        return []
    return (r.stdout or "").splitlines()


# ── online or not (APP-store finish) ──────────────────────────────────────
# Read from the kernel's routing tables only: no packet is sent and no socket
# is opened, so asking is free and works in every test mode. A computer with
# no default route cannot reach a mirror, Flathub or the AUR. Test modes: the
# stand-ins' marker file $STUB_STATE/offline (the stub pacman fails the same
# way), or STORE_OFFLINE=1.
def _offline_marker() -> bool:
    if os.environ.get("STORE_OFFLINE") == "1":
        return True
    st = os.environ.get("STUB_STATE", "")
    return bool(MOCK and st and os.path.exists(os.path.join(st, "offline")))


def _net() -> dict:
    if MOCK:
        off = _offline_marker()
        return {"online": not off, "why": "no network connection (test mode marker)" if off else ""}
    routes = 0
    try:
        for line in Path("/proc/net/route").read_text().splitlines()[1:]:
            f = line.split()
            if len(f) > 3 and f[0] != "lo" and f[1] == "00000000" and (int(f[3], 16) & 1):
                routes += 1
    except (OSError, ValueError):
        pass
    try:
        for line in Path("/proc/net/ipv6_route").read_text().splitlines():
            f = line.split()
            if len(f) >= 10 and f[0] == "0" * 32 and f[1] == "00" and f[9] != "lo":
                routes += 1
    except (OSError, ValueError):
        pass
    return {"online": routes > 0, "why": "" if routes else "no network connection (no default route)"}


def cmd_net() -> None:
    json.dump(dict(_net(), ok=True), sys.stdout)


OFFLINE_SAY = "This computer is offline, so nothing could be checked. Connect to the internet, then try again."


def cmd_updates(include_aur: bool, include_flatpak: bool) -> None:
    errors: list[str] = []
    rows = []
    if MOCK and _offline_marker():
        # the same honest answer a real check gives offline: no list, no "up to date", no new stamp
        json.dump({"updates": [], "checked": 0, "errors": [OFFLINE_SAY], "ok": False, "offline": True}, sys.stdout)
        return
    if MOCK:
        rows = [dict(r) for r in (_fix().get("updates") or []) if r.get("id") not in (_overlay().get("upd") or [])]
        for r in rows:
            if (r.get("source") or "").lower() in ("flatpak", "flathub") and "verified" not in r:
                r["verified"] = _flathub_verified(r.get("id") or "")
        _set_state(checked=int(_time.time()))
        json.dump({"updates": rows, "checked": int(_time.time()), "totalDownload": sum(r.get("dlSize", 0) for r in rows)}, sys.stdout)
        return
    nyx_names: set[str] = set()
    got = False
    if NYXUS_UPDATE:
        # the same pending list Settings > Updates and the daily timer use:
        # checkupdates on a private db, plus the signed [nyxus] channel
        try:
            j = json.loads(_run([NYXUS_UPDATE, "--json"], 60) or "{}")
            for u in j.get("arch") or []:
                rows.append(_upd_row(u.get("name", ""), u.get("from", ""), u.get("to", ""), "pacman", "pacman"))
            for u in j.get("nyxus") or []:
                rows.append(_upd_row(u.get("name", ""), u.get("from", ""), u.get("to", ""), "pacman", "nyxus"))
                nyx_names.add(u.get("name", ""))
            rows = [r for r in rows if r["id"]]
            got = "arch" in j
            if j.get("error"):          # nyxus-update could not list the pending updates: say so, never "up to date"
                errors.append(str(j["error"]))
                got = True
        except (json.JSONDecodeError, AttributeError) as e:
            log_exc("store updates nyxus-update", e)
            got = False
    if not got:
        cmd = ["checkupdates"] if shutil.which("checkupdates") else ["pacman", "-Qu"]
        for line in _list_cmd(cmd, 40, "pacman", errors):
            parts = line.split()
            if len(parts) >= 4 and "->" in parts:
                rows.append(_upd_row(parts[0], parts[1], parts[3], "pacman", "pacman"))
            elif len(parts) >= 1:
                rows.append(_upd_row(parts[0], "", "", "pacman", "pacman"))
    # sizes and the repo each came from, in one query
    meta = _repo_meta([r["id"] for r in rows if r["source"] == "pacman"])
    inst_sz = {}
    if rows:
        for blk in _parse_blocks(_run(["pacman", "-Qi", *[r["id"] for r in rows]], 15)):
            inst_sz[blk.get("Name")] = _bytes(blk.get("Installed Size", ""))
    dmap = _desktop_map_cached()
    for r in rows:
        m = meta.get(r["id"])
        if m:
            r["repo"] = m["repo"] or r["repo"]
            r["dlSize"] = m["dl"]
            r["instSize"] = m["isize"]
            r["oldSize"] = inst_sz.get(r["id"], 0)
            r["desc"] = m["desc"]
        r["restart"] = _needs_restart(r["id"])
        r["nyxus"] = r["id"] in nyx_names
        d = dmap.get(r["id"]) or {}
        if d:
            r["label"] = d.get("name") or ""
            r["isApp"] = True
            r["icon"] = d.get("iconPath") or ""
    if include_aur and AUR_HELPER:
        for line in _list_cmd([AUR_HELPER, "-Qua"], 30, "AUR", errors):
            parts = line.split()
            if len(parts) >= 4 and "->" in parts:
                rows.append(_upd_row(parts[0], parts[1], parts[3], "aur", "AUR"))
            elif len(parts) >= 1:
                rows.append(_upd_row(parts[0], "", "", "aur", "AUR"))
    if include_flatpak and HAS_FLATPAK:
        for line in _list_cmd(["flatpak", "remote-ls", "--updates", "--columns=application,name,version,download-size,installed-size"],
                              30, "Flathub", errors, ok_codes=(0,)):
            c = line.split("\t")
            if not c or not c[0].strip():
                continue
            row = _upd_row(c[0].strip(), "", c[2].strip() if len(c) > 2 else "", "flatpak", "flatpak")
            row["label"] = c[1].strip() if len(c) > 1 else ""
            row["dlSize"] = _bytes(c[3]) if len(c) > 3 else 0
            row["instSize"] = _bytes(c[4]) if len(c) > 4 else 0
            row["verified"] = _flathub_verified(row["id"])
            rows.append(row)
    now = int(_time.time())
    if not errors:               # a check that failed is not a check: do not stamp "last checked"
        _set_state(checked=now)
    json.dump({"updates": rows, "checked": now, "errors": errors, "ok": not errors,
               "totalDownload": sum(r.get("dlSize", 0) for r in rows)}, sys.stdout)


def _bad_pkg(p: str) -> bool:
    return (not p) or p.startswith("-") or "/" in p or "\\" in p or "\n" in p


# What this computer needs to start, sign in, get online and be repaired (audit C3). The Store never uninstalls these, by
# name or as "a part only it needed". The kernels and Nyxus's own packages go by their beginning.
PROTECTED = frozenset(("base", "linux", "linux-firmware", "mkinitcpio", "grub", "systemd", "greetd", "hyprland", "quickshell", "networkmanager",
                       "pipewire", "polkit", "cryptsetup", "btrfs-progs", "snapper", "pacman", "glibc"))
PROTECTED_PREFIX = ("linux-", "nyxus-")


# Where pacman keeps the package lists. A fresh install has none until its first system update.
SYNC_DIR = "/var/lib/pacman/sync"
FRESH_WORDS = ("This computer has no package lists yet: update the system first, then install this. "
               "Nothing was changed and no password was asked.")


def _fresh_system() -> bool:
    """No package lists yet (audit C2). The first install used to run a bare `pacman -Syu` then, past the Hyprland and
    Qt checks and the snapshots of nyxus-update. A folder that cannot be read is not called fresh: the helper decides."""
    try:
        return not any(n.endswith(".db") for n in os.listdir(SYNC_DIR))
    except FileNotFoundError:
        return True
    except OSError:
        return False


def _is_protected(name: str) -> bool:
    return name in PROTECTED or name.startswith(PROTECTED_PREFIX) or _re.sub(r"-(git|bin)$", "", name) in PROTECTED


_HOLDPKG_NAMED_RE = _re.compile(r"(?m)^(?:::\s*|warning:\s*)?(\S+)\s+is designated as a HoldPkg")


def _pacman_conf_without_holdpkg(conf: str = "") -> str:
    """Temporary copy of pacman.conf with only `HoldPkg` lines stripped, solely for read-only
    `pacman -Rsp --print-format` dependency dry-runs (PRP-0308). Never used for real removal."""
    src = conf or os.environ.get("NYXUS_PACMAN_CONF") or "/etc/pacman.conf"
    try:
        raw_lines = Path(src).read_text(errors="replace").splitlines()
    except OSError:
        raw_lines = ["[options]", "Architecture = auto"]
    filtered = [ln for ln in raw_lines if not _re.match(r"^\s*HoldPkg\b", ln)]
    fd, path = tempfile.mkstemp(prefix="nyxus-store-pac-", suffix=".conf")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            fh.write("\n".join(filtered) + "\n")
    except OSError:
        try:
            os.unlink(path)
        except OSError:
            pass
        raise
    return path


def _removal_set(pkgs: list[str]) -> tuple[list[str], str]:
    """(every package `pacman -Rs` would take, why pacman would refuse). Asks pacman and changes nothing."""
    out, why = "", ""
    env = dict(os.environ, LC_ALL="C", LANG="C")
    conf = os.environ.get("NYXUS_PACMAN_CONF", "")
    cmd = ["pacman", *(("--config", conf) if conf else ()), "-Rsp", "--print-format", "%n|%v", *pkgs]
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=25,
                           stdin=subprocess.DEVNULL, env=env, errors="replace")
        out = r.stdout or ""
        if r.returncode != 0:
            combined = out + "\n" + (r.stderr or "")
            said = [ln for ln in combined.splitlines() if ln.strip()]
            breaks = [ln for ln in said if "breaks dependency" in ln]
            if not breaks and _re.search(r"HoldPkg|designated as a HoldPkg", combined):
                # PRP-0308: pacman -Rsp exits 1 with "HoldPkg was found in target list" (and no
                # package list) when a HoldPkg package is pulled in. Re-run the READ-ONLY -Rsp
                # query without HoldPkg so we learn the exact pulled-along set and give an honest
                # refusal before pkexec ever asks for a password. Actual removal still uses the
                # real /etc/pacman.conf with HoldPkg intact.
                names: list[str] = []
                tmp_conf = ""
                try:
                    tmp_conf = _pacman_conf_without_holdpkg(conf)
                    r2 = subprocess.run(["pacman", "--config", tmp_conf, "-Rsp", "--print-format", "%n|%v", *pkgs],
                                        capture_output=True, text=True, timeout=25,
                                        stdin=subprocess.DEVNULL, env=env, errors="replace")
                    if r2.returncode == 0:
                        names = [ln.split("|")[0] for ln in (r2.stdout or "").splitlines() if "|" in ln]
                except (OSError, subprocess.TimeoutExpired):
                    names = []
                finally:
                    if tmp_conf:
                        try:
                            os.unlink(tmp_conf)
                        except OSError:
                            pass
                if not names:
                    held_named = _HOLDPKG_NAMED_RE.findall(combined)
                    if held_named:
                        names = list(dict.fromkeys([*pkgs, *held_named]))
                if names and any(_is_protected(n) for n in names):
                    return names, ""
                why = _explain("remove", said, r.returncode)["error"] if said else "It cannot be uninstalled."
                return names, why
            why = _explain("remove", breaks[:1] or said, r.returncode)["error"] if said else "It cannot be uninstalled."
            return [], why
    except subprocess.TimeoutExpired:
        raise RuntimeError("The package manager did not answer in time, so it is not known what else would be uninstalled. Nothing was changed.") from None
    except OSError as exc:
        raise RuntimeError(f"The package manager could not be asked what else would be uninstalled ({exc.strerror or exc}). Nothing was changed.") from None
    return [ln.split("|")[0] for ln in out.splitlines() if "|" in ln], ""


def _refuse_protected(pkgs: list[str]) -> None:
    """Raises when uninstalling these would take a protected package, named or pulled along (audit C3)."""
    hit = [p for p in pkgs if _is_protected(p)]
    if hit:
        raise RuntimeError(_protected_words(hit, []))
    if not MOCK:        # the stand-in package managers of the tests cannot be asked without changing something
        names, why = _removal_set(pkgs)
        also = [n for n in names if _is_protected(n)]
        if also:
            raise RuntimeError(_protected_words(also, pkgs))
        if why and "HoldPkg" in why:
            raise RuntimeError(why)


def _protected_words(hit: list[str], pkgs: list[str]) -> str:
    who = ", ".join(hit[:4]) + ("…" if len(hit) > 4 else "")
    if pkgs:
        return f"Uninstalling {', '.join(pkgs[:3])}{'…' if len(pkgs) > 3 else ''} would take {who} along, which this computer needs to start and work. Nothing was changed."
    return f"This computer needs {who} to start and work, so the Store does not uninstall {'it' if len(hit) == 1 else 'them'}. Nothing was changed."


def _plan(action: str, source: str, pkgs: list[str]) -> list[str]:
    """Command for one Store transaction (see TRK-4222 note in git history:
    pacman/yay/flatpak share no common percentage; the QML reads the step
    counter the backends print, or stays indeterminate)."""
    src = (source or "pacman").lower()
    act = (action or "install").lower()
    if act not in ("install", "remove", "upgrade", "update", "orphans", "cache", "local", "rollback", "appstream",
                   "downgrade"):
        raise ValueError(f"unknown action {action!r}")
    if act == "downgrade":
        # upd-rollback (Settings > Updates, "Undo last update"): put the versions from before the last update
        # back from the package cache, in ONE pacman -U transaction, through nyxus-pkg-helper downgrade-files
        # (it checks every file sits in the cache with its .sig, and hands pacman root-owned copies).
        # Never a fallback to pkexec pacman: without the verb, nothing runs.
        files = [p for p in pkgs if p.startswith("/") and LOCAL_PKG.match(p) and os.path.isfile(p)
                 and os.path.isfile(p + ".sig")]
        if not files or len(files) != len(pkgs):
            raise ValueError("only package files from the cache, each with its signature, can be put back")
        if "downgrade-files" not in _helper_verbs():
            raise RuntimeError("Putting the earlier versions back needs the newer package helper, which is not "
                               "installed on this computer yet. Nothing was changed and no password was asked.")
        return [_rb("pkexec"), _rb(PKG_HELPER), "downgrade-files", *files]
    if act == "local":
        # a package file the user dropped on / opened with the Store
        refs = [p for p in pkgs if p.endswith(".flatpakref") and p.startswith("/") and os.path.isfile(p)]
        if refs:
            if not HAS_FLATPAK:
                raise RuntimeError("Flatpak is not installed.")
            return ["flatpak", "install", "-y", "--noninteractive", "--from", refs[0]]
        files = [p for p in pkgs if LOCAL_PKG.match(p) and os.path.isfile(p)]
        if not files:
            raise ValueError("not a package file (.pkg.tar.zst or .flatpakref)")
        # Q-032 D8: with LocalFileSigLevel = Required pacman refuses a file without a signature -
        # but only AFTER the password. Say so first, and ask for nothing.
        unsigned = [p for p in files if not os.path.isfile(p + ".sig")]
        if unsigned and _local_sig_required():
            raise RuntimeError("%s has no signature (no %s beside it), and this computer installs only "
                               "signed package files. Nothing was installed and no password was asked. Get "
                               "the file together with its .sig from where it came from, or install the "
                               "app from the Store." % (os.path.basename(unsigned[0]),
                                                        os.path.basename(unsigned[0]) + ".sig"))
        # Q-021 D3: the helper checks the file and hands pacman a root-owned copy (with its .sig)
        if "install-file" in _helper_verbs():
            return [_rb("pkexec"), _rb(PKG_HELPER), "install-file", files[0]]
        raise _no_verb()

    if act == "appstream":
        # Flathub's app catalog (names, descriptions, screenshots): metadata
        # only, nothing is installed
        if not HAS_FLATPAK:
            raise RuntimeError("Flatpak is not installed.")
        return ["flatpak", "update", "--appstream", "--noninteractive"]
    if act == "rollback":
        # Undo the last system update: nyxus-update finds its own pre/post
        # snapshot pair and reverts between them (polkit, one prompt); it
        # refuses in plain words when there is no pair to revert.
        nu = _nyxus_update()
        if not nu:
            raise RuntimeError("Undo needs nyxus-update, which is not on this computer.")
        # --expect pins the update the person was shown (Q-021): if another
        # update landed since, the helper refuses (23) instead of undoing it
        # and WITHOUT that pin nothing runs (Q-021 D5): the helper would pick
        # the newest pair it finds, which may be a different update
        if not _re.fullmatch(r"\d+\.\.\d+", ROLLBACK_EXPECT or ""):
            raise RuntimeError("Undo was refused: it needs the snapshot pair of the update you were shown, and none was given. Nothing was changed.")
        if not _update_knows("--expect"):
            raise RuntimeError("Undo was refused: the installed nyxus-update cannot be told which update to undo, so it could undo a different one. Nothing was changed.")
        return [nu, "--rollback", "--expect", ROLLBACK_EXPECT, "--yes"]
    if act not in ("upgrade", "cache", "appstream"):
        pkgs = [p for p in pkgs if not _bad_pkg(p)]
        if not pkgs:
            raise ValueError("bad package")
    if act == "orphans" or (act == "remove" and src not in ("flatpak", "flathub")):
        _refuse_protected(pkgs)
    # Root goes through ONE fixed, validating binary: nyxus-pkg-helper
    # (polkit com.nyxus.pkg.manage), or for the system upgrade nyxus-update /
    # nyxus-updater-helper. When the installed helper predates a verb the Store
    # refuses in words (ship audit M-13): the old fallback, pkexec pacman, was
    # polkit com.nyxus.updater.helper = /usr/bin/pacman at auth_admin_keep.
    verbs = _helper_verbs()
    if act == "cache":
        if "clean-cache" in verbs:
            return [_rb("pkexec"), _rb(PKG_HELPER), "clean-cache"]
        raise _no_verb()
    if act == "orphans":
        # -Rs, not -Rns: changed config files are kept as .pacsave
        if "remove-deps" in verbs:
            return [_rb("pkexec"), _rb(PKG_HELPER), "remove-deps", *pkgs]
        raise _no_verb()
    if act == "update":
        if src in ("flatpak", "flathub"):
            if not HAS_FLATPAK:
                raise RuntimeError("Flatpak is not installed.")
            return ["flatpak", "update", "-y", "--noninteractive", *pkgs]
        if src == "aur":
            if not AUR_HELPER:
                raise RuntimeError("No AUR helper (yay or paru).")
            _aur_gate(pkgs)
            return _aur_cmd("-S", *pkgs)
        # Arch does not support partial upgrades: one repo package alone
        # would be built against libraries this machine does not have yet.
        raise RuntimeError("Packages from the official repositories update together (Arch does not support updating just one). Use Update system.")
    if act == "upgrade":
        if src == "flatpak":
            if not HAS_FLATPAK:
                raise RuntimeError("Flatpak is not installed.")
            return ["flatpak", "update", "-y", "--noninteractive"]
        if src == "aur":
            if not AUR_HELPER:
                raise RuntimeError("No AUR helper (yay or paru).")
            if not AUR_UNATTENDED:
                raise RuntimeError("AUR packages are updated one at a time so each build script can be reviewed.")
            return _aur_cmd("-Sua")
        nu = _nyxus_update()
        if nu:
            # one polkit prompt; snapshots + the [nyxus] channel + self-check
            return [_rb("pkexec"), nu, "--yes"]
        if "update" in verbs:
            return [_rb("pkexec"), _rb(PKG_HELPER), "update"]
        if _rb_or_empty(UPDATER_HELPER):
            return [_rb("pkexec"), _rb(UPDATER_HELPER), "upgrade", "--noconfirm"]
        raise _no_verb()
    if act == "remove":
        if src in ("flatpak", "flathub"):
            if not HAS_FLATPAK:
                raise RuntimeError("Flatpak is not installed.")
            return ["flatpak", "uninstall", "-y", "--noninteractive", *pkgs]
        # -Rs: remove it and the dependencies nothing else needs; changed
        # config files are kept as .pacsave (never -n, which deletes them)
        if "remove-deps" in verbs:
            return [_rb("pkexec"), _rb(PKG_HELPER), "remove-deps", *pkgs]
        raise _no_verb()
    if src == "aur":
        helper = AUR_HELPER
        if not helper:
            raise RuntimeError("No AUR helper (yay or paru).")
        _aur_gate(pkgs)
        return _aur_cmd("-S", "--needed", *pkgs)
    if src in ("flatpak", "flathub"):
        if not HAS_FLATPAK:
            raise RuntimeError("Flatpak is not installed.")
        return ["flatpak", "install", "-y", "--noninteractive", "flathub", *pkgs]
    if "install" in verbs:
        if not MOCK and _fresh_system():
            raise RuntimeError(FRESH_WORDS)
        return [_rb("pkexec"), _rb(PKG_HELPER), "install", *pkgs]
    raise _no_verb()


def _emit(event: dict) -> None:
    """One line for the Store. When nobody reads any more (the shell has gone) the job goes on without a word (audit C4)."""
    try:
        print(json.dumps(event, ensure_ascii=False), flush=True)
    except BrokenPipeError:
        null = os.open(os.devnull, os.O_WRONLY)
        os.dup2(null, 1)            # what is still in the buffer, and every later line, goes nowhere
        os.close(null)


_MFD_NOEXEC_SEAL = 0x8        # linux/memfd.h (kernel 6.3); this Python has no name for it


def _job_file() -> tuple[int, int]:
    """(write end, read end) for what a job prints: a file without a name, not a pipe (audit C4). Quickshell kills this
    helper (SIGKILL) when it exits or reloads. With a pipe the package manager then lost its reader and died of its next
    line, halfway through a transaction; into a file it just goes on to the end.
    The file lives in memory, so a full or read-only /tmp does not stop an install. Where the kernel will not make one, it
    is a temporary file. Both ends share one file position: read with os.pread only."""
    try:
        fd = os.memfd_create("nyxus-store-job", os.MFD_CLOEXEC | _MFD_NOEXEC_SEAL)
    except OSError:
        fd, path = tempfile.mkstemp(prefix="nyxus-store-job-")
        os.unlink(path)
    try:
        return fd, os.dup(fd)
    except OSError:
        os.close(fd)
        raise


def _follow(proc: subprocess.Popen, rd: int):
    """The lines the job writes, as it writes them, until it has ended."""
    buf, pos = b"", 0
    while True:
        ended = proc.poll() is not None         # asked BEFORE reading: what it wrote until then is all there
        chunk = os.pread(rd, 65536, pos)        # never os.read: that would move the place the job writes at
        if chunk:
            pos += len(chunk)
            *lines, buf = _re.split(rb"\r\n|\r|\n", buf + chunk)
            for ln in lines:
                yield ln.decode("utf-8", "replace")
        elif ended:
            break
        else:
            _time.sleep(0.05)
    if buf:
        yield buf.decode("utf-8", "replace")


def _upgrade_commands(source: str, include_aur: bool, include_flatpak: bool) -> list[list[str]]:
    src = (source or "all").lower()
    cmds: list[list[str]] = []
    if src in ("all", "pacman", "system"):
        cmds.append(_plan("upgrade", "pacman", []))
    if src in ("all", "aur") and include_aur and (AUR_UNATTENDED or src == "aur"):
        # "Update all" never includes the AUR unless the expert switch is on (S-3)
        if AUR_HELPER:
            cmds.append(_plan("upgrade", "aur", []))
    if src in ("all", "flatpak") and include_flatpak:
        cmds.append(_plan("upgrade", "flatpak", []))
    if not cmds:
        raise RuntimeError("No enabled update backend.")
    return cmds


def cmd_plan(action: str, source: str, pkgs: list[str], include_aur: bool = True, include_flatpak: bool = True) -> None:
    try:
        if action == "upgrade" and (source or "").lower() == "all":
            commands = _upgrade_commands(source, include_aur, include_flatpak)
        else:
            commands = [_plan(action, source, pkgs)]
    except Exception as exc:
        json.dump({"ok": False, "error": str(exc)}, sys.stdout)
        return
    json.dump({"ok": True, "command": commands[0], "commands": commands}, sys.stdout)


_PROG_STEP = _re.compile(r"^\((\s*\d+)/(\s*\d+)\)\s*(.*)$")
_PROG_PCT = _re.compile(r"(\d{1,3})\s?%")


def _progress_of(text: str) -> dict | None:
    """The step counter pacman/yay print, '(3/12) installing foo', or a
    flatpak/curl percentage. Anything else is no progress: never invented."""
    m = _PROG_STEP.match(text.strip())
    if m:
        return {"event": "progress", "n": int(m.group(1)), "m": int(m.group(2)), "label": m.group(3)[:80]}
    m = _PROG_PCT.search(text)
    if m and int(m.group(1)) <= 100:
        return {"event": "progress", "pct": int(m.group(1)), "label": text.strip()[:80]}
    return None


def _apply_overlay(action: str, source: str, pkgs: list[str]) -> None:
    """MOCK only: remember what a simulated transaction 'did'."""
    ov = _overlay()
    meta = _fix().get("repo_meta") or {}
    fp = source in ("flatpak", "flathub")
    for p in pkgs:
        if action == "install":
            if fp:
                ov["fadd"][p] = "latest"
                ov["fdel"] = [x for x in ov.get("fdel", []) if x != p]
            else:
                ov["add"][p] = (meta.get(p) or {}).get("version", "1.0-1")
                ov["del"] = [x for x in ov.get("del", []) if x != p]
        elif action == "remove":
            if fp:
                ov["fdel"] = ov.get("fdel", []) + [p]
                ov["fadd"].pop(p, None)
            else:
                ov["del"] = ov.get("del", []) + [p]
                ov["add"].pop(p, None)
        elif action in ("update", "upgrade"):
            ov["upd"] = ov.get("upd", []) + ([p] if p else [])
    if action == "upgrade":
        ov["upd"] = [u["id"] for u in (_fix().get("updates") or [])]
    if action == "local":
        for f in pkgs:
            m = _re.match(r"^(.+)-[^-]+-[^-]+-[^-]+\.pkg\.tar", os.path.basename(f))
            if m:
                ov["add"][m.group(1)] = "local"
        pkgs = [os.path.basename(f) for f in pkgs]
    if action == "orphans":
        ov["orphansGone"] = True
    if action == "cache":
        ov["cleaned"] = True
    ov.setdefault("history", [])
    kind = {"install": "installed", "remove": "removed", "update": "upgraded", "upgrade": "upgraded", "orphans": "removed", "local": "installed"}.get(action, "")
    if kind:
        for p in (pkgs or [u["id"] for u in (_fix().get("updates") or [])]):
            ov["history"].insert(0, {"ts": int(_time.time()), "kind": kind, "name": p, "from": "", "to": "", "source": "flatpak" if fp else "pacman"})
    _save_overlay(ov)


def _simulate(action: str, source: str, cmd: list[str], pkgs: list[str]) -> int:
    """DRY / MOCK: print what the real backend would print, run nothing."""
    names = pkgs or [u["id"] for u in (_fix().get("updates") or [])][:6] or ["system"]
    n = max(3, len(names) * 2)
    verb = {"install": "installing", "remove": "removing", "update": "upgrading", "upgrade": "upgrading", "orphans": "removing", "cache": "cleaning"}.get(action, action)
    _emit({"event": "line", "text": "[dry run] " + " ".join(cmd)})
    for i in range(1, n + 1):
        _time.sleep(float(os.environ.get("STORE_SIM_DELAY", "0.6")))
        nm = names[(i - 1) % len(names)]
        _emit({"event": "line", "text": f"({i}/{n}) {verb} {nm}..."})
        _emit({"event": "progress", "n": i, "m": n, "label": f"{verb} {nm}"})
    if MOCK:
        _apply_overlay(action, source, pkgs)
    return 0


# ── honest results (Q-021) ────────────────────────────────────────────────
# A failure is said in plain words, with the backend's own line under it and,
# when there is one, the ONE thing that fixes it ("fix" = a Store action the
# window offers as a button). Matched on the output pacman / flatpak / the
# helpers really print, in English (LC_ALL=C), newest line first.
_EXPLAIN = (
    (r"has no package lists yet: update the system first", "This computer has no package lists yet: update the system first, then install this. Nothing was changed.", "upgrade"),
    (r"target not found: (\S+)", "{0} is not in this computer's package lists. They may be out of date: update the system first, then try again.", "upgrade"),
    # offline FIRST: real pacman puts both on one line ("failed retrieving
    # file 'core.db' from m : Could not resolve host: m"), and offline is the
    # cause; "update the system first" would fail the same way (Q-021 D6)
    (r"[Cc]ould not resolve host|Couldn't resolve host|Temporary failure in name resolution|Network is unreachable|Connection timed out|Failed to connect|Could not connect|No address associated|Resolving timed out", "This computer is offline, so nothing could be downloaded. Nothing was changed. Connect to the internet, then try again.", "retry"),
    (r"failed retrieving file|error 404|The requested URL returned error", "A package could not be downloaded. The package lists are probably out of date (or the mirror is down): update the system first, then try again.", "upgrade"),
    (r"unable to lock database|database is locked|db\.lck", "Another install or update is running right now (the package manager is busy). Wait for it to finish, then try again.", "retry"),
    (r"exists in filesystem", "A file this package brings is already on the computer and belongs to something else. Nothing was installed.", ""),
    (r"are in conflict|conflicting dependencies", "It conflicts with a program that is already installed. Nothing was changed.", ""),
    (r"removing (\S+) breaks dependency .*required by (\S+)", "{1} needs {0}, so it cannot be uninstalled on its own. Nothing was removed.", ""),
    (r"(\S+) is designated as a HoldPkg", "{0} is protected as a HoldPkg in pacman.conf, so it cannot be uninstalled here. Nothing was changed.", ""),
    (r"HoldPkg was found in target list", "Uninstalling this would remove a protected HoldPkg package listed in pacman.conf, so it was refused. Nothing was changed.", ""),
    (r"could not satisfy dependencies|unable to satisfy dependency", "Something it needs (or something that needs it) cannot be satisfied. Nothing was changed.", "upgrade"),
    # disk full (Q-021 D4): pacman's own pre-check stops before anything is
    # touched; "No space left on device" can come partway through unpacking,
    # after the transaction started, so it must not claim nothing changed
    (r"not enough free disk space", "There is not enough free disk space. pacman checked before starting, so nothing was changed. Free some space (cleaning up the package cache helps), then try again.", "cache"),
    (r"No space left on device", "The disk filled up while it was working, so it stopped partway: some packages may already be changed and others not. Free some space (cleaning up the package cache helps), then run the system update so everything matches again.", "cache"),
    # APP-store finish: the three signature/hash failures each get their own words and their own fix
    (r"required key missing from keyring|key .* could not be looked up|unknown public key|signature from .* is unknown trust",
     "The key that signed this package is not among this computer's trusted keys, so it was refused and nothing was installed. Update the system first (it brings the newest keys), then try again.", "upgrade"),
    (r"invalid or corrupted package|signature from .* is (invalid|marginal trust)|checksum|is corrupted",
     "The downloaded package did not match its signature: the file was damaged or changed on the way. It was not installed and the bad copy was thrown away. Try again to download it fresh; if it keeps failing, the mirror may be broken, so update the system first.", "retry"),
    # Q-032c: the reviewed-build check (nyxus-pkgsign-makepkg) and the signing step
    (r"was not built: its build script is not the one you reviewed",
     "The build script changed after you reviewed it, so nothing was built or installed. Review the new script before trying again.", "review"),
    (r"signing failed \(nyxus-pkgsign|pacman will refuse the unsigned files",
     "It was built, but it could not be signed with this computer's build key, so pacman would refuse it. Nothing was installed. Settings > Store shows how to set the key up.", ""),
    (r"target not found|was not found|No remote refs found|Nothing matches", "That package was not found in its source. Nothing was changed.", ""),
    (r"nyxus-pkg-helper: invalid package name: (\S+)", "{0} is not a valid package name, so it was refused before anything ran.", ""),
    (r"nyxus-pkg-helper: not a package file", "That file is not a package file the Store can install.", ""),
    (r"you cannot perform this operation unless you are root", "The package manager was started without administrator rights. Nothing was changed.", ""),
)
# nyxus-update --rollback: the helper's and nyxus-undo's own exit codes
_ROLLBACK_RC = {
    13: "There is no update with a snapshot pair to undo. Nothing was changed. Settings > System > Recovery lists the restore points.",
    14: "The last update did not finish, so it cannot be undone as one change. Nothing was changed. A full restore of the snapshot before it is in Settings > System > Recovery.",
    10: "Undo needs the btrfs install, and this system does not have it. Nothing was changed.",
    11: "snapper is not installed, so there is no snapshot to undo with. Nothing was changed.",
    12: "snapper has no configuration for the system volume. Nothing was changed.",
    15: "The last update changed the kernel and /boot is outside the system snapshot, so undoing it could leave the computer unbootable. It was refused; nothing was changed.",
    16: "The last update changed the kernel and mkinitcpio is missing, so the boot image could not be rebuilt. It was refused; nothing was changed.",
    18: "The safety snapshot before the undo could not be taken, so NOTHING was reverted.",
    19: "snapper could not revert the update. The safety snapshot taken just before is the way back; see the log below.",
    20: "The update was reverted, but the boot image could not be rebuilt. Do not restart until it is fixed; the log below says why.",
    21: "The snapshot pair of that update no longer exists (it was cleaned up). Nothing was changed.",
    22: "A full rollback was refused: the last self-check did not fail boot-critically. Nothing was changed.",
    23: "The last update is not the one you were shown: the undo tool found a different one. Nothing was changed. Look again to see the update that is last now.",
}


# the one button each rollback refusal offers (Q-021 D7): "lookagain" re-reads
# the history and shows the update that is really the last one now;
# "recovery" opens Settings > System > Recovery (full restore, restore points)
_ROLLBACK_FIX = {13: "recovery", 14: "recovery", 15: "recovery", 16: "recovery", 18: "retry", 19: "recovery",
                 20: "recovery", 21: "recovery", 22: "recovery", 23: "lookagain"}


def _explain(action: str, lines: list[str], rc: int) -> dict:
    """The plain-words reason a transaction failed, the backend's own line,
    and the one fix the window can offer. Never invents success."""
    if rc in (126, 127):
        return {"error": "The password was cancelled or not accepted. Nothing was changed.", "fix": "retry", "detail": ""}
    if action == "rollback" and rc in _ROLLBACK_RC:
        last = next((l for l in reversed(lines) if l.strip()), "")
        return {"error": _ROLLBACK_RC[rc], "fix": _ROLLBACK_FIX.get(rc, ""), "detail": last}
    for line in reversed(lines[-200:]):
        for pat, text, fix in _EXPLAIN:
            m = _re.search(pat, line)
            if m:
                return {"error": text.format(*m.groups()) if m.groups() else text, "fix": fix, "detail": line.strip()[:300]}
    last = next((l for l in reversed(lines) if l.strip() and not l.startswith("::")), "")
    return {"error": f"It did not finish (error {rc}). Nothing is claimed; the last thing it said is below.", "fix": "retry",
            "detail": last.strip()[:300]}


def _local_name(path: str) -> str:
    m = _re.match(r"^(.+)-[^-]+-[^-]+-[^-]+\.pkg\.tar", os.path.basename(path))
    return m.group(1) if m else ""


def _verify(action: str, source: str, pkgs: list[str], unknown: str = "") -> str:
    """After a backend says 0: is the system really in the promised state?
    Returns "" when it is, else the sentence to show. Never a fake success.
    `unknown` is returned when the check itself could not be made (default "": a backend that said 0 stays trusted;
    a caller that must not guess, like _after_stop, passes a marker and reports that honestly)."""
    src = (source or "pacman").lower()
    if action not in ("install", "remove", "local", "orphans"):
        return ""
    names = [_local_name(p) for p in pkgs] if action == "local" else list(pkgs)
    names = [n for n in names if n and not n.endswith(".flatpakref")]
    if not names:
        return unknown
    want = action != "remove" and action != "orphans"
    if src in ("flatpak", "flathub"):
        if not HAS_FLATPAK:
            return unknown
        miss = []
        for n in names:
            try:
                r = subprocess.run(_stub_guard(["flatpak", "info", n]), capture_output=True, text=True, timeout=20,
                                   env=_stub_env() if STUB else dict(os.environ, LC_ALL="C"))
                there = r.returncode == 0
                if not there and "not installed" not in (r.stderr or "").lower():
                    return unknown          # flatpak itself failed (installation unreadable, ...): not "not there"
            except Exception:
                return unknown
            if there != want:
                miss.append(n)
    else:
        pac = _rb_or_empty("pacman") if STUB else (shutil.which("pacman") or "")
        if not pac:
            return unknown
        try:
            r = subprocess.run([pac, "-Q", *names], capture_output=True, text=True, timeout=20,
                               env=_stub_env() if STUB else dict(os.environ, LC_ALL="C"))
        except Exception:
            return unknown
        bad = [ln for ln in (r.stderr or "").splitlines() if ln.strip().lower().startswith("error:") and "was not found" not in ln]
        if bad or (r.returncode not in (0, 1)):
            return unknown          # pacman itself failed (database, lock, ...): that is not "not installed"
        present = {ln.split()[0] for ln in (r.stdout or "").splitlines() if ln.strip()}
        miss = [n for n in names if (n in present) != want]
    if not miss:
        return ""
    who = ", ".join(miss[:4]) + ("…" if len(miss) > 4 else "")
    if want:
        return f"The package manager said it finished, but {who} is not installed. It is not reported as done; the log below shows what happened."
    return f"The package manager said it finished, but {who} is still installed. It is not reported as done; the log below shows what happened."


def _after_stop(action: str, source: str, pkgs: list[str], rc: int) -> dict:
    """What a stopped job really left behind (APP-store finish): checked the same way a success is,
    so a stop is never reported as "nothing changed" when the package manager had already finished."""
    if action in ("install", "local", "remove", "orphans"):
        chk = _verify(action, source, pkgs, unknown="?")      # "" = the system is in the promised state, "?" = could not check
        if chk == "?":
            return {"error": "Stopped. Whether it had finished could not be checked: look under Installed.", "fix": "retry"}
        reached = not chk
        if action in ("install", "local"):
            return ({"error": "It had already finished when you pressed Cancel: it is installed.", "stoppedLate": True} if reached
                    else {"error": "Stopped. It is not installed (checked after the stop).", "fix": "retry"})
        return ({"error": "It had already finished when you pressed Cancel: it is uninstalled.", "stoppedLate": True} if reached
                else {"error": "Stopped. It is still installed (checked after the stop).", "fix": "retry"})
    if action in ("upgrade", "update"):
        return {"error": "Stopped partway. Some packages may already be updated: run the system update again so everything matches.", "fix": "upgrade"}
    return {"error": "Stopped.", "fix": "retry"}


def cmd_transaction(action: str, source: str, pkgs: list[str], include_aur: bool = True, include_flatpak: bool = True) -> None:
    import signal
    try:
        commands = _upgrade_commands(source, include_aur, include_flatpak) if action == "upgrade" and (source or "").lower() == "all" else [_plan(action, source, pkgs)]
    except Exception as exc:
        msg = str(exc)
        # the recipe changed after the review (its sha256 no longer matches): the one fix is to review it again
        fix = "review" if ("changed after you reviewed" in msg or "Review the build script first" in msg) else "upgrade" if msg == FRESH_WORDS else ""
        _emit({"event": "done", "ok": False, "error": msg, "fix": fix, "detail": ""})
        return
    # started: a step of this job has been handed to the package manager. From then on a stop is never answered with
    # "nothing was changed" from memory (PRP-0060): the loop below looks at what is really there first.
    state = {"proc": None, "cancel": False, "started": False}

    def _on_term(_sig, _frm):
        p = state["proc"]
        if p is not None and p.poll() is None:
            try:
                # the job runs in its own process group: stop it and everything it started
                os.killpg(p.pid, signal.SIGTERM)
                state["cancel"] = True
            except PermissionError:
                # it already runs as root (after the password): a user cannot stop it, so it is NOT
                # reported as stopped; the real result is reported when it finishes
                _emit({"event": "cancel-refused", "text": "It is already working with administrator rights and cannot be stopped safely now. It will finish by itself, and the result is shown when it does."})
            except OSError:
                state["cancel"] = True
        elif state["started"]:
            # between two steps, or just as one is starting or has ended: no next step starts, and the result is checked
            state["cancel"] = True
        else:
            _emit({"event": "done", "ok": False, "cancelled": True, "error": "Stopped before anything ran. Nothing was changed."})
            os._exit(0)

    signal.signal(signal.SIGTERM, _on_term)
    signal.signal(signal.SIGINT, _on_term)
    try:
        commands = [_stub_guard(c) for c in commands]
    except RuntimeError as exc:
        _emit({"event": "done", "ok": False, "error": str(exc)})
        return
    for idx, cmd in enumerate(commands):
        if state["cancel"]:
            _emit(dict({"event": "done", "ok": False, "cancelled": True}, **_after_stop(action, source, pkgs, 0)))
            return
        _emit({
            "event": "start", "action": action, "source": source, "command": cmd[0], "step": idx + 1, "steps": len(commands),
            "indeterminate": True, "dry": DRY, "note": "backend output follows; no synthetic percentage",
        })
        if DRY:
            rc = _simulate(action, source, cmd, pkgs)
            if state["cancel"]:
                _emit({"event": "done", "ok": False, "cancelled": True, "error": "Cancelled."})
                return
            continue
        env = _stub_env() if STUB else dict(os.environ, PATH=ROOT_PATH, LC_ALL="C", LANG="C")
        if state["cancel"]:
            _emit(dict({"event": "done", "ok": False, "cancelled": True}, **_after_stop(action, source, pkgs, 0)))
            return
        state["started"] = True
        rd = -1
        try:
            wr, rd = _job_file()
            try:
                proc = subprocess.Popen(cmd, stdout=wr, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL, env=env, start_new_session=True)
            finally:
                os.close(wr)
        except OSError as exc:
            if rd >= 0:
                os.close(rd)
            _emit({"event": "done", "ok": False, "error": f"It could not be started: {exc.strerror or exc}."
                   + (" The steps before it did run." if idx else " Nothing was changed."), "fix": ""})
            return
        state["proc"] = proc
        if state["cancel"] and proc.poll() is None:      # the stop came while this step was being started
            _on_term(signal.SIGTERM, None)
        seen: list[str] = []
        for text in _follow(proc, rd):
            if text:
                seen.append(text)
                if len(seen) > 400:
                    del seen[:100]
                _emit({"event": "line", "text": text})
                pr = _progress_of(text)
                if pr:
                    _emit(pr)
        os.close(rd)
        rc = proc.wait()
        if state["cancel"]:
            _emit(dict({"event": "done", "ok": False, "cancelled": True, "returncode": rc}, **_after_stop(action, source, pkgs, rc)))
            return
        if rc != 0:
            _emit(dict({"event": "done", "ok": False, "returncode": rc}, **_explain(action, seen, rc)))
            return
    # the backend said 0: check the promise before saying so
    bad = "" if DRY else _verify(action, source, pkgs)
    if bad:
        _emit({"event": "done", "ok": False, "returncode": 0, "verified": False, "error": bad, "fix": "retry", "detail": ""})
        return
    if STUB:
        _apply_overlay(action, source, pkgs)     # the mock catalogue follows what the stand-in did
    _emit({"event": "done", "ok": True, "returncode": 0, "dry": DRY,
           "verified": not DRY and action in ("install", "remove", "local", "orphans")})


def cmd_install(source: str, pkgs: list[str]) -> None:
    if STUB:                    # the old one-shot ops have no stand-in path: transaction is the tested one
        json.dump({"ok": False, "error": "stub mode: use `transaction`"}, sys.stdout)
        return
    if DRY:
        json.dump({"ok": True, "pkg": " ".join(pkgs), "error": "", "dry": True}, sys.stdout)
        return
    try:
        r = subprocess.run(
            _plan("install", source, pkgs),
            capture_output=True, text=True, timeout=600, env=dict(os.environ, PATH=ROOT_PATH),
        )
    except Exception as exc:
        json.dump({"ok": False, "error": str(exc)}, sys.stdout)
        return
    json.dump({
        "ok": r.returncode == 0,
        "pkg": " ".join(pkgs),
        "error": (r.stderr or r.stdout or "")[-400:],
    }, sys.stdout)


def cmd_upgrade(include_aur: bool, include_flatpak: bool) -> None:
    if STUB:                    # the old one-shot ops have no stand-in path: transaction is the tested one
        json.dump({"ok": False, "error": "stub mode: use `transaction`"}, sys.stdout)
        return
    if DRY:
        json.dump({"ok": True, "error": "", "dry": True}, sys.stdout)
        return
    try:                        # M-13: the fixed-verb helper, never a bare pkexec pacman
        argv = [rootbin("pkexec"), rootbin(UPDATER_HELPER), "upgrade", "--noconfirm"]
    except RootBinError:
        json.dump({"ok": False, "error": "The system update helper is not installed on this computer. "
                                         "Nothing was changed and no password was asked."}, sys.stdout)
        return
    r = subprocess.run(argv, capture_output=True, text=True, timeout=900, env=dict(os.environ, PATH=ROOT_PATH))
    ok = r.returncode == 0
    err = (r.stderr or r.stdout or "")[-400:]
    if ok and include_aur and AUR_HELPER and AUR_UNATTENDED:
        r2 = subprocess.run(
            [AUR_HELPER, "-Syu", "--noconfirm"],
            capture_output=True, text=True, timeout=900,
        )
        ok = r2.returncode == 0
        if not ok:
            err = (r2.stderr or r2.stdout or "")[-400:]
    if ok and include_flatpak and HAS_FLATPAK:
        r3 = subprocess.run(
            ["flatpak", "update", "-y"],
            capture_output=True, text=True, timeout=900,
        )
        ok = r3.returncode == 0
        if not ok:
            err = (r3.stderr or r3.stdout or "")[-400:]
    json.dump({"ok": ok, "error": err}, sys.stdout)


# ── full search (Settings ▸ Apps ▸ Store search) ─────────────────────────
# The curated catalog first (it has the friendly names), then everything the
# package backends know: `pacman -Ss` and, when Flatpak is on, `flatpak
# search`. Both backends run at once; a slow or missing one is reported as
# such and never blocks the other. Installed state comes from `pacman -Q` /
# `flatpak list`, the same as the catalog view.
SEARCH_LIMIT = 60


def _ere_escape(word: str) -> str:
    return "".join("\\" + c if c in ".^$*+?()[]{}|\\" else c for c in word)


def _mock_pool(kind: str, words: list[str]) -> list:
    out = []
    for r in _fix().get("pool") or []:
        if r.get("source") != kind:
            continue
        hay = " ".join([r.get("name", ""), r.get("id", ""), r.get("summary", "")]).lower()
        if all(w in hay for w in words):
            out.append(dict(r))
    return out


def _pacman_search(words: list[str], inst: dict[str, str]) -> tuple[list, str]:
    if MOCK:
        rows = _mock_pool("pacman", words)
        for r in rows:
            r["installed"] = r["id"] in inst
            r["installedVersion"] = inst.get(r["id"], "")
        return rows, ""
    if not shutil.which("pacman"):
        return [], "pacman is not installed"
    # exit 1 with no words is "no match"; with an error line it is a database that could not be read (T-0243)
    txt, err = _run_ex(["pacman", "-Ss", *[_ere_escape(w) for w in words]], 20, ok_rc=(0, 1))
    if err:
        return [], err
    rows: list = []
    cur = None
    for line in txt.splitlines():
        if line and not line[0].isspace():
            parts = line.split()
            repo, _, name = parts[0].partition("/")
            cur = {"source": "pacman", "repo": repo, "id": name, "name": name,
                   "pkgs": [name], "version": parts[1] if len(parts) > 1 else "",
                   "summary": "", "installed": name in inst,
                   "installedVersion": inst.get(name, "")}
            rows.append(cur)
        elif cur is not None:
            cur["summary"] = (cur["summary"] + " " + line.strip()).strip()
    return rows, ""


def _aur_search(words: list[str], inst: dict[str, str]) -> tuple[list, str]:
    if MOCK and _offline_marker():
        return [], "AUR: not searched, this computer is offline"
    if MOCK:
        rows = _mock_pool("aur", words)
        for r in rows:
            r["installed"] = r["id"] in inst
            r["installedVersion"] = inst.get(r["id"], "")
        return rows, ""
    if not AUR_HELPER:
        return [], ""
    txt, err = _run_ex([AUR_HELPER, "-Ssa", *words], 30, ok_rc=(0, 1))
    if err:
        return [], "AUR: " + err
    rows: list = []
    cur = None
    for line in txt.splitlines():
        if line and not line[0].isspace():
            m = _re.match(r"^aur/(\S+)\s+(\S+)(.*)$", line)
            if not m:
                cur = None
                continue
            tail = m.group(3)
            pv = _re.search(r"[(\[]\+(\d+)\s+~?([\d.]+)[)\]]", tail)
            cur = {"source": "aur", "repo": "AUR", "id": m.group(1), "name": m.group(1), "pkgs": [m.group(1)],
                   "version": m.group(2), "summary": "", "installed": m.group(1) in inst, "installedVersion": inst.get(m.group(1), ""),
                   "votes": int(pv.group(1)) if pv else 0, "popularity": float(pv.group(2)) if pv else 0.0,
                   "outOfDate": "out-of-date" in tail.lower() or "Out-of-date" in tail}
            rows.append(cur)
        elif cur is not None:
            cur["summary"] = (cur["summary"] + " " + line.strip()).strip()
    return rows, ""


def _flatpak_search(words: list[str], fp_inst: dict[str, str]) -> tuple[list, str]:
    if MOCK and _offline_marker():
        return [], "Flathub: only apps already known on this computer were searched (offline)"
    if MOCK:
        rows = _mock_pool("flatpak", words)
        for r in rows:
            r["installed"] = r["id"] in fp_inst
            r["installedVersion"] = fp_inst.get(r["id"], "")
            if "verified" not in r:
                r["verified"] = _flathub_verified(r["id"])
        return rows, ""
    if not HAS_FLATPAK:
        return [], "Flatpak is not installed"
    found, err = _run_ex(["flatpak", "search", "--columns=application,name,description,version,remotes",
                          " ".join(words)], 25)
    if err:
        return [], err
    rows = []
    for line in found.splitlines():
        cols = line.split("\t")
        if len(cols) < 2 or "." not in cols[0]:
            continue
        app = cols[0].strip()
        repo = cols[4].strip() if len(cols) > 4 else "flathub"
        is_flathub = "flathub" in [x.strip().lower() for x in repo.split(",")]
        rows.append({"source": "flatpak", "repo": repo,
                     "id": app, "name": cols[1].strip() or app, "pkgs": [app],
                     "summary": cols[2].strip() if len(cols) > 2 else "",
                     "version": cols[3].strip() if len(cols) > 3 else "",
                     "installed": app in fp_inst, "installedVersion": fp_inst.get(app, ""),
                     "verified": is_flathub and _flathub_verified(app)})
    if not rows and not _flathub_catalog():
        # `flatpak search` reads the remote's AppStream data, which flatpak
        # only downloads on an update; a fresh machine has none and finds
        # nothing. The remote's cached summary (remote-ls --cached) has the
        # id, name and description of every app, offline: search that.
        for remote in [l.split("\t")[0].strip() for l in _run(["flatpak", "remotes", "--columns=name"], 8).splitlines() if l.strip()]:
            txt = _run(["flatpak", "remote-ls", remote, "--app", "--cached", "--columns=application,name,description,version"], 15)
            for line in txt.splitlines():
                cols = line.split("\t")
                if len(cols) < 2:
                    continue
                hay = " ".join(cols[:3]).lower()
                if not all(w in hay for w in words):
                    continue
                app = cols[0].strip()
                rows.append({"source": "flatpak", "repo": remote, "id": app, "name": cols[1].strip() or app, "pkgs": [app],
                             "summary": cols[2].strip() if len(cols) > 2 else "", "version": cols[3].strip() if len(cols) > 3 else "",
                             "installed": app in fp_inst, "installedVersion": fp_inst.get(app, ""), "namesOnly": True,
                             "verified": remote.lower() == "flathub" and _flathub_verified(app)})
    return rows, ""


def _flathub_catalog() -> bool:
    """Is Flathub's AppStream catalog on disk (search, names, descriptions)?"""
    if MOCK:
        return bool(_fix().get("flathubCatalog", True))
    return any(os.path.exists(p) for p in _FLATHUB_AS_FILES)


def _rank(row: dict, q: str) -> int:
    n, i = (row.get("name") or "").lower(), (row.get("id") or "").lower()
    if q in (n, i):
        return 0
    if n.startswith(q) or i.startswith(q):
        return 1
    if q in n or q in i:
        return 2
    return 3


def cmd_search(query: str, include_aur: bool, include_flatpak: bool) -> None:
    from concurrent.futures import ThreadPoolExecutor
    q = " ".join(query.split()).lower()
    words = [w for w in q.split(" ") if w and not w.startswith("-")][:6]
    if not words:
        json.dump({"ok": True, "query": q, "catalog": [], "pacman": [], "flatpak": [],
                   "notes": []}, sys.stdout)
        return
    inst = _installed()
    with ThreadPoolExecutor(max_workers=3) as ex:
        f_fp_inst = ex.submit(_flatpak_installed) if include_flatpak else None
        f_pac = ex.submit(_pacman_search, words, inst)
        f_aur = ex.submit(_aur_search, words, inst) if (include_aur and AUR_HELPER) else None
        fp_inst = f_fp_inst.result() if f_fp_inst else {}
        f_fp = ex.submit(_flatpak_search, words, fp_inst) if include_flatpak else None
        pac, pac_err = f_pac.result()
        aur, aur_err = f_aur.result() if f_aur else ([], "")
        fp, fp_err = f_fp.result() if f_fp else ([], "")
    cats, _featured = _apps_from_catalog(_load_catalog(), inst, fp_inst, include_aur, include_flatpak)
    catalog = []
    for c in cats:
        for a in c["apps"]:
            hay = " ".join([a.get("name") or "", a.get("summary") or "", a.get("id") or "", a.get("keywords") or "",
                            " ".join(a.get("pkgs") or []), c.get("name") or ""]).lower()
            if all(w in hay for w in words):
                catalog.append(dict(a, category=c.get("name") or ""))
    in_catalog = {p for a in catalog for p in a.get("pkgs") or []}
    pac = [r for r in pac if r["id"] not in in_catalog]
    fp = [r for r in fp if r["id"] not in in_catalog]
    aur = [r for r in aur if r["id"] not in in_catalog]
    aur.sort(key=lambda r: (_rank(r, q), -r.get("popularity", 0), r["name"]))
    pac.sort(key=lambda r: (_rank(r, q), r["name"]))
    fp.sort(key=lambda r: (_rank(r, q), r["name"].lower()))
    notes = [n for n in (pac_err, fp_err, aur_err) if n]
    json.dump({"ok": True, "query": q, "catalog": catalog,
               "pacman": pac[:SEARCH_LIMIT], "pacmanTotal": len(pac),
               "flatpak": fp[:SEARCH_LIMIT], "flatpakTotal": len(fp),
               "aur": aur[:SEARCH_LIMIT], "aurTotal": len(aur),
               "flatpakOn": include_flatpak, "notes": notes,
               # T-0243: which source's number is not a number, and why what is installed is not known
               "failed": {"pacman": bool(pac_err), "flatpak": bool(fp_err), "aur": bool(aur_err)},
               "installedError": "" if MOCK else INSTALLED_ERR, "flatpakError": "" if MOCK or not include_flatpak else FLATPAK_ERR, "flathubCatalog": (not include_flatpak) or (not HAS_FLATPAK) or _flathub_catalog(),
               "helper": PKG_HELPER if os.access(PKG_HELPER, os.X_OK) else ""}, sys.stdout)


def cmd_desktop(source: str, pkgs: list[str]) -> None:
    """The launchable .desktop id of an installed package, if it has one."""
    if MOCK:
        json.dump({"desktop": (pkgs[0] + ".desktop") if pkgs else ""}, sys.stdout)
        return
    import re
    ok = re.compile(r"^[A-Za-z0-9@._+-]+$")
    found = ""
    src = (source or "pacman").lower()
    cands: list[str] = []
    try:
        if src in ("flatpak", "flathub"):
            for p in pkgs:
                if ok.match(p):
                    cands.append(p + ".desktop")
        else:
            for p in pkgs:
                if not ok.match(p):
                    continue
                r = subprocess.run(["pacman", "-Ql", p], capture_output=True, text=True, timeout=8)
                for line in r.stdout.splitlines():
                    path = line.split(" ", 1)[-1].strip()
                    if path.startswith("/usr/share/applications/") and path.endswith(".desktop"):
                        cands.append(os.path.basename(path))
        base = (pkgs[0] if pkgs else "").lower()
        cands.sort(key=lambda c: (base not in c.lower(), c))   # the package's own entry first
        dirs = ["/usr/share/applications", "/var/lib/flatpak/exports/share/applications",
                os.path.expanduser("~/.local/share/flatpak/exports/share/applications")]
        for c in cands:
            for d in dirs:
                f = os.path.join(d, c)
                if os.path.isfile(f):
                    txt = open(f, errors="replace").read()
                    if re.search(r"^NoDisplay=true", txt, re.M) or re.search(r"^Type=(?!Application)", txt, re.M):
                        continue
                    found = c
                    break
            if found:
                break
    except Exception as _e:
        log_exc("store desktop", _e)
        found = ""
    json.dump({"desktop": found}, sys.stdout)


# ═══ SOFTWARE-CENTRE OPERATIONS (2026-11-30) ═══════════════════════════════
# info / preview / installed / history / news / sources / shots, and the
# parsers they share. Every one is READ-ONLY. Transactions stay in
# cmd_transaction (which honours DRY / MOCK).
_UNITS = {"b": 1, "kb": 1000, "mb": 1000 ** 2, "gb": 1000 ** 3, "kib": 1024, "mib": 1024 ** 2, "gib": 1024 ** 3,
          "k": 1024, "m": 1024 ** 2, "g": 1024 ** 3}


def _bytes(txt: str) -> int:
    m = _re.match(r"\s*([\d.,]+)\s*([A-Za-z]*)", txt or "")
    if not m:
        return 0
    try:
        n = float(m.group(1).replace(",", ""))
    except ValueError:
        return 0
    return int(n * _UNITS.get((m.group(2) or "b").lower(), 1))


def _split_list(v: str) -> list[str]:
    v = (v or "").strip()
    if not v or v == "None":
        return []
    return [x for x in _re.split(r"\s{2,}", v) if x]


def _parse_blocks(text: str) -> list[dict]:
    """`pacman -Si/-Qi` (and paru/yay -Si) output: blocks of `Key : value`,
    wrapped values continue on indented lines."""
    blocks, cur, key = [], {}, None
    for line in text.splitlines():
        if not line.strip():
            if cur:
                blocks.append(cur)
            cur, key = {}, None
            continue
        m = _re.match(r"^([A-Za-z][A-Za-z ]*?)\s*:\s?(.*)$", line)
        if m and not line[0].isspace():
            key = m.group(1).strip()
            cur[key] = m.group(2).strip()
        elif key is not None:
            sep = "\n" if key in ("Optional Deps",) else "  "
            cur[key] = (cur[key] + sep + line.strip()).strip()
    if cur:
        blocks.append(cur)
    return blocks


def _parse_when(txt: str) -> int:
    t = _re.sub(r"\s+([A-Z]{2,5}|[+-]\d{4})$", "", (txt or "").strip())
    for f in ("%a %d %b %Y %I:%M:%S %p", "%a %b %d %H:%M:%S %Y", "%Y-%m-%d %H:%M:%S", "%a %d %b %Y %H:%M:%S"):
        try:
            return int(_time.mktime(_time.strptime(t, f)))
        except ValueError:
            continue
    return 0


def _norm_info(b: dict, source: str) -> dict:
    opt = []
    for line in (b.get("Optional Deps") or "").split("\n"):
        line = line.strip().replace("[installed]", "").strip()
        if line:
            name, _, why = line.partition(":")
            opt.append({"name": name.strip(), "why": why.strip()})
    return {
        "name": b.get("Name", ""), "version": b.get("Version", ""),
        "repo": b.get("Repository", "") or ("AUR" if source == "aur" else source),
        "desc": b.get("Description", ""), "url": b.get("URL", ""),
        "licenses": _split_list(b.get("Licenses", "")), "groups": _split_list(b.get("Groups", "")),
        "depends": _split_list(b.get("Depends On", "")), "optdepends": opt,
        "requiredBy": _split_list(b.get("Required By", "")), "optionalFor": _split_list(b.get("Optional For", "")),
        "conflicts": _split_list(b.get("Conflicts With", "")), "provides": _split_list(b.get("Provides", "")),
        "packager": b.get("Packager", ""), "arch": b.get("Architecture", ""),
        "buildDate": _parse_when(b.get("Build Date", "")), "installDate": _parse_when(b.get("Install Date", "")),
        "reason": ("explicit" if "Explicitly" in b.get("Install Reason", "") else
                   "dependency" if "dependency" in b.get("Install Reason", "") else ""),
        "downloadSize": _bytes(b.get("Download Size", "")), "installedSize": _bytes(b.get("Installed Size", "")),
        "votes": int(b["Votes"]) if (b.get("Votes") or "").isdigit() else 0,
        "popularity": float(b["Popularity"]) if _re.match(r"^[\d.]+$", b.get("Popularity", "") or "") else 0.0,
        "maintainer": b.get("Maintainer", ""), "outOfDate": b.get("Out-of-date", "") not in ("", "No", "None"),
        "validatedBy": _split_list(b.get("Validated By", "")),
        "lastModified": _parse_when(b.get("Last Modified", "")),
    }


# AppStream (archlinux-appstream-data / flathub): the long description,
# screenshots and homepage the package databases do not carry.
_FLATHUB_AS_FILES = [
    "/var/lib/flatpak/appstream/flathub/x86_64/active/appstream.xml.gz",
    os.path.expanduser("~/.local/share/flatpak/appstream/flathub/x86_64/active/appstream.xml.gz"),
]
_AS_FILES = ["/usr/share/swcatalog/xml/extra.xml.gz", "/usr/share/swcatalog/xml/core.xml.gz",
             "/usr/share/swcatalog/xml/multilib.xml.gz", "/usr/share/swcatalog/xml/archlinux-extra.xml.gz",
             *_FLATHUB_AS_FILES]
_FLATHUB_VERIFIED_RE = _re.compile(
    r"""<value\b[^>]*\bkey=['"]flathub::verification::verified['"][^>]*>\s*true\s*</value>"""
)
_FLATHUB_ID_RE = _re.compile(r"<id>([^<]+)</id>")
_FLATHUB_BUNDLE_RE = _re.compile(r"""<bundle\b[^>]*\btype=['"]flatpak['"][^>]*>\s*app/([^/<\s]+)/""")
_FLATHUB_VERIFIED_MEM: tuple[str, frozenset[str]] | None = None


def _flathub_verified_set() -> frozenset[str]:
    """App IDs Flathub marks verified in its cached AppStream catalog (PRP-0181).
    Cached in memory and on disk keyed by each catalog file's (path, mtime, size); read-only, no network."""
    global _FLATHUB_VERIFIED_MEM
    sig_parts: list[str] = []
    present: list[str] = []
    for p in _FLATHUB_AS_FILES:
        try:
            st = os.stat(p)
        except OSError:
            continue
        present.append(p)
        sig_parts.append(f"{p}:{st.st_mtime_ns}:{st.st_size}")
    if not present:
        return frozenset()
    key = "|".join(sig_parts)
    if _FLATHUB_VERIFIED_MEM is not None and _FLATHUB_VERIFIED_MEM[0] == key:
        return _FLATHUB_VERIFIED_MEM[1]
    cache = STATE_DIR / "store-flathub-verified.json"
    try:
        c = json.loads(cache.read_text(encoding="utf-8"))
        if isinstance(c, dict) and c.get("key") == key and isinstance(c.get("ids"), list):
            got = frozenset(str(x) for x in c["ids"] if isinstance(x, str))
            _FLATHUB_VERIFIED_MEM = (key, got)
            return got
    except (OSError, ValueError):
        pass
    import gzip
    import zlib
    found: set[str] = set()
    for p in present:
        try:
            with gzip.open(p, "rt", encoding="utf-8", errors="replace") as fh:
                text = fh.read()
        except (OSError, EOFError, zlib.error):
            continue
        for m in _FLATHUB_VERIFIED_RE.finditer(text):
            s = text.rfind("<component", 0, m.start())
            if s < 0 or "</component>" in text[s:m.start()]:
                continue
            e = text.find("</component>", m.end())
            comp = text[s:e] if e > s else text[s:m.end()]
            mi = _FLATHUB_ID_RE.search(comp)
            if mi:
                cid = mi.group(1).strip()
                if cid:
                    found.add(cid)
            for mb in _FLATHUB_BUNDLE_RE.finditer(comp):
                bid = mb.group(1).strip()
                if bid:
                    found.add(bid)
    got = frozenset(found)
    _FLATHUB_VERIFIED_MEM = (key, got)
    tmp = ""
    try:
        STATE_DIR.mkdir(parents=True, exist_ok=True)
        fd, tmp = tempfile.mkstemp(prefix=".store-flathub-verified.", dir=str(STATE_DIR))
        try:
            fh = os.fdopen(fd, "w", encoding="utf-8")
        except BaseException:
            os.close(fd)
            raise
        with fh:
            json.dump({"key": key, "ids": sorted(got)}, fh)
        os.replace(tmp, cache)
        tmp = ""
    except OSError:
        pass
    finally:
        if tmp:
            try:
                os.unlink(tmp)
            except OSError:
                pass
    return got


def _flathub_verified(app_id: str) -> bool:
    """True when Flathub's AppStream data marks `app_id` as verified (PRP-0181)."""
    if not app_id:
        return False
    if MOCK:
        as_doc = (_fix().get("appstream") or {}).get(app_id) or {}
        return bool((as_doc.get("ratings") or {}).get("verified") is True)
    return app_id in _flathub_verified_set()


def _as_component(key: str, by: str = "pkgname") -> str:
    """The raw <component> text whose <pkgname> (or <id>) is `key`."""
    import gzip
    if not key or not _re.match(r"^[A-Za-z0-9@._+-]+$", key):
        return ""
    needle = f"<{by}>{key}</{by}>"
    for f in _AS_FILES:
        try:
            with gzip.open(f, "rt", errors="replace") as fh:
                t = fh.read()
        except OSError:
            continue
        i = t.find(needle)
        if i < 0:
            continue
        s = t.rfind("<component", 0, i)
        e = t.find("</component>", i)
        if s >= 0 and e > s:
            return t[s:e + 12]
    return ""


def _as_parse(comp: str) -> dict:
    if not comp:
        return {}
    import xml.etree.ElementTree as ET
    c = _re.sub(r"\s*<(name|summary|developer_name|caption|p|li)\b[^>]*xml:lang[^>]*>.*?</\1>", "", comp, flags=_re.S)
    c = _re.sub(r"<provides>.*?</provides>", "", c, flags=_re.S)
    try:
        root = ET.fromstring(c)
    except ET.ParseError:
        return {}
    # Translations: AppStream also tags whole <description> blocks (and the
    # ones inside <release>) with xml:lang. Keep only the untranslated text.
    xl = "{http://www.w3.org/XML/1998/namespace}lang"

    def _strip(e):
        for ch in list(e):
            if ch.get(xl) not in (None, "", "C", "en", "en_US", "en-US", "en_GB"):
                e.remove(ch)
            else:
                _strip(ch)
    _strip(root)

    def txt(tag):
        e = root.find(tag)
        return (e.text or "").strip() if e is not None else ""
    desc = []
    d = root.find("description")
    if d is not None:
        for ch in d:
            if ch.tag == "p":
                desc.append(" ".join("".join(ch.itertext()).split()))
            elif ch.tag in ("ul", "ol"):
                for li in ch:
                    desc.append("•  " + " ".join("".join(li.itertext()).split()))
    shots = []
    for sh in root.iter("screenshot"):
        best, bw = "", 0
        for im in sh.findall("image"):
            w = int(im.get("width") or 0)
            u = (im.text or "").strip()
            if u and (w >= bw and w <= 1400 or not best):
                best, bw = u, w
        cap = sh.find("caption")
        if best:
            shots.append({"url": best, "caption": (cap.text or "").strip() if cap is not None else ""})
    urls = {u.get("type"): (u.text or "").strip() for u in root.findall("url")}
    # <releases>: the app's own release notes, newest first (the changelog)
    releases = []
    rel = root.find("releases")
    if rel is not None:
        for r in rel.findall("release")[:12]:
            ts = 0
            if (r.get("timestamp") or "").isdigit():
                ts = int(r.get("timestamp"))
            elif r.get("date"):
                try:
                    ts = int(_time.mktime(_time.strptime(r.get("date")[:10], "%Y-%m-%d")))
                except ValueError:
                    ts = 0
            notes = []
            d2 = r.find("description")
            if d2 is not None:
                for ch in d2:
                    if ch.tag == "p":
                        notes.append(" ".join("".join(ch.itertext()).split()))
                    elif ch.tag in ("ul", "ol"):
                        for li in ch:
                            notes.append("•  " + " ".join("".join(li.itertext()).split()))
            releases.append({"version": r.get("version") or "", "ts": ts, "type": r.get("type") or "stable",
                             "notes": [n for n in notes if n][:14]})
    content = []
    cr = root.find("content_rating")
    lvl_of = {"none": 0, "mild": 1, "moderate": 2, "intense": 3}
    age_lvl = 0
    if cr is not None:
        for at in cr.findall("content_attribute"):
            v = (at.text or "").strip()
            if v not in ("", "none"):
                content.append(at.get("id") or "")
                age_lvl = max(age_lvl, lvl_of.get(v, 1))
    # Ratings / reviews: ONLY what the cached AppStream file carries (no network). Distro catalogs and
    # Flathub's do not ship star ratings; <review> elements (ODRS) are read when a catalog has them.
    revs = []
    for rv in root.iter("review"):
        try:
            rt = int(rv.get("rating") or 0)
        except ValueError:
            rt = 0
        sm = rv.find("summary")
        ds = rv.find("description")
        rn = rv.find("reviewer_name")
        if rt > 0:
            revs.append({"rating": max(0, min(100, rt)),
                         "summary": (sm.text or "").strip() if sm is not None else "",
                         "text": " ".join("".join(ds.itertext()).split())[:280] if ds is not None else "",
                         "who": (rn.text or "").strip() if rn is not None else "",
                         "date": rv.get("date") or ""})
    custom = {}
    for v in root.iter("value"):
        k = v.get("key") or ""
        if k.startswith("flathub::verification::"):
            custom[k.split("::")[-1]] = (v.text or "").strip()
    ratings = {
        "count": len(revs),
        "avg": round(sum(r["rating"] for r in revs) / len(revs) / 20.0, 1) if revs else None,
        "reviews": revs[:3],
        "ageLevel": age_lvl, "ageHas": cr is not None,
        "verified": custom.get("verified") == "true",
        "verifiedBy": custom.get("login_name") or custom.get("website") or "",
        "releaseCount": len(releases),
    }
    return {
        "releases": releases, "contentRating": content, "ratings": ratings,
        "keywords": [(k.text or "").strip() for k in root.iter("keyword")][:12],
        "id": txt("id"), "name": txt("name"), "summary": txt("summary"), "description": desc,
        "license": txt("project_license"), "developer": txt("developer_name") or
        (root.find("developer/name").text if root.find("developer/name") is not None else ""),
        "homepage": urls.get("homepage", ""), "bugtracker": urls.get("bugtracker", ""), "donation": urls.get("donation", ""),
        "categories": [(x.text or "").strip() for x in root.iter("category")], "screenshots": shots,
    }


def _as_for(pkg: str, source: str) -> dict:
    if MOCK:
        return dict((_fix().get("appstream") or {}).get(pkg) or {})
    comp = _as_component(pkg, "id") if source in ("flatpak", "flathub") else _as_component(pkg)
    return _as_parse(comp)


# ── Flatpak sandbox permissions, in plain words (APP-store finish) ─────────
# From the app's own metadata ([Context] + bus policies): `flatpak info
# --show-permissions` when installed, else the remote's metadata. Each row says
# what the app may reach and how much that matters (high = outside its sandbox).
_FS_WORDS = {"home": "your whole home folder", "host": "every file on this computer", "host-os": "the system's programs and libraries",
             "host-etc": "the system's settings (/etc)", "xdg-download": "your Downloads folder", "xdg-documents": "your Documents folder",
             "xdg-music": "your Music folder", "xdg-pictures": "your Pictures folder", "xdg-videos": "your Videos folder",
             "xdg-desktop": "your Desktop folder", "xdg-config": "your settings folder (~/.config)", "xdg-run": "the session's runtime folder"}


def _perm_items(meta: str) -> list[dict]:
    sec, ctx, bus = "", {}, []
    for raw in meta.splitlines():
        ln = raw.strip()
        if ln.startswith("[") and ln.endswith("]"):
            sec = ln[1:-1]
            continue
        if "=" not in ln:
            continue
        k, v = ln.split("=", 1)
        if sec == "Context":
            ctx[k.strip()] = [x for x in v.split(";") if x]
        elif sec in ("Session Bus Policy", "System Bus Policy") and v.strip() in ("talk", "own"):
            bus.append((sec.startswith("System"), k.strip()))
    out = []
    shared, sockets, devices = ctx.get("shared", []), ctx.get("sockets", []), ctx.get("devices", [])
    if "network" in shared:
        out.append({"id": "network", "label": "Network access", "risk": "high"})
    if "x11" in sockets and "fallback-x11" not in sockets:
        out.append({"id": "x11", "label": "Draws through X11 (can see other X11 windows and keystrokes)", "risk": "high"})
    if "pulseaudio" in sockets:
        out.append({"id": "audio", "label": "Plays and can record sound (PulseAudio)", "risk": "medium"})
    if "ssh-auth" in sockets:
        out.append({"id": "ssh-auth", "label": "Uses your SSH keys (ssh-agent)", "risk": "high"})
    if "cups" in sockets:
        out.append({"id": "cups", "label": "Prints", "risk": "low"})
    if "pcsc" in sockets:
        out.append({"id": "pcsc", "label": "Smart cards", "risk": "medium"})
    if "all" in devices:
        out.append({"id": "devices:all", "label": "All devices (camera, microphone, USB, game pads)", "risk": "high"})
    elif "dri" in devices:
        out.append({"id": "devices:dri", "label": "Graphics acceleration (GPU)", "risk": "low"})
    for fs in ctx.get("filesystems", []):
        neg = fs.startswith("!")
        if neg:
            continue
        path, _, mode = fs.partition(":")
        base = path.split("/", 1)[0]
        what = _FS_WORDS.get(base) or ("the folder " + path)
        rw = "reads" if mode == "ro" else ("reads and writes" if mode in ("", "rw") else mode)
        risk = "high" if base in ("home", "host", "host-os", "host-etc") and mode != "ro" else "medium"
        out.append({"id": "fs:" + fs, "label": f"{rw.capitalize()} {what}", "risk": risk})
    for system, name in bus:
        if name.startswith("org.freedesktop.Flatpak") or name == "org.freedesktop.portal.*":
            out.append({"id": "bus:" + name, "label": "Can start programs outside its sandbox (" + name + ")", "risk": "high"})
        elif system:
            out.append({"id": "bus:" + name, "label": "Talks to a system service (" + name + ")", "risk": "medium"})
        elif name.startswith("org.mpris."):
            out.append({"id": "bus:" + name, "label": "Media controls (MPRIS)", "risk": "low"})
        else:
            out.append({"id": "bus:" + name, "label": "Talks to " + name, "risk": "low"})
    return out


def _flatpak_permissions(app: str, installed: bool) -> dict:
    meta = _run(["flatpak", "info", "--show-permissions", app], 10) if installed else ""
    if not meta.strip():
        meta = _run(["flatpak", "remote-info", "--show-metadata", "flathub", app], 25)
    if not meta.strip():
        return {"sandboxed": True, "known": False, "items": []}
    return {"sandboxed": True, "known": True, "items": _perm_items(meta)}


def cmd_info(source: str, pkg: str) -> None:
    src = (source or "pacman").lower()
    if _bad_pkg(pkg):
        json.dump({"ok": False, "error": "bad package"}, sys.stdout)
        return
    out: dict = {}
    if MOCK:
        out = dict((_fix().get("info") or {}).get(pkg) or {})
        if not out:
            out = {"name": pkg, "version": "", "repo": src, "desc": ""}
        out["installed"] = pkg in _installed() or pkg in _flatpak_installed()
    elif src in ("pacman", "aur"):
        helper = [AUR_HELPER] if (src == "aur" and AUR_HELPER) else ["pacman"]
        bl = _parse_blocks(_run(helper + ["-Si", pkg], 25))
        out = _norm_info(bl[0], src) if bl else {"name": pkg, "version": "", "repo": src}
        ql = _parse_blocks(_run(["pacman", "-Qi", pkg], 10))
        if ql:
            q = _norm_info(ql[0], src)
            out["installed"] = True
            out["installedVersion"] = q["version"]
            out["installDate"] = q["installDate"]
            out["reason"] = q["reason"]
            out["installedSize"] = q["installedSize"] or out.get("installedSize", 0)
            out["requiredBy"] = q["requiredBy"] or out.get("requiredBy", [])
            out["optionalFor"] = q["optionalFor"]
            out["validatedBy"] = q.get("validatedBy") or []      # how pacman checked it when it was installed
            if not bl:
                out.update({k: v for k, v in q.items() if v and k not in ("installed",)})
        else:
            out["installed"] = False
    elif src in ("flatpak", "flathub"):
        txt = _run(["flatpak", "remote-info", "flathub", pkg], 25) if HAS_FLATPAK else ""
        kv = {}
        for line in txt.splitlines():
            m = _re.match(r"^\s*([A-Za-z ]+):\s*(.*)$", line)
            if m:
                kv[m.group(1).strip()] = m.group(2).strip()
        head = (txt.splitlines() or [""])[0]
        # "Name - summary" only when Flathub's catalog is on disk; else the first line is "ID: …"
        title, _, summ = ("", "", "") if _re.match(r"^\s*ID:", head) else head.partition(" - ")
        out = {"name": title.strip() or pkg, "version": kv.get("Version", ""), "repo": "flathub", "desc": summ.strip(),
               "licenses": [kv["License"]] if kv.get("License") else [],
               "downloadSize": _bytes(kv.get("Download Size", "") or kv.get("Download", "")),
               "installedSize": _bytes(kv.get("Installed Size", "") or kv.get("Installed", "")),
               "runtime": kv.get("Runtime", ""), "branch": kv.get("Branch", ""), "ref": kv.get("Ref", ""),
               "buildDate": _parse_when(kv.get("Date", "")), "subject": kv.get("Subject", "")}
        inst = _flatpak_installed()
        out["installed"] = pkg in inst
        if pkg in inst:
            out["installedVersion"] = inst[pkg]
            li = _run(["flatpak", "info", pkg], 10)
            for line in li.splitlines():
                m = _re.match(r"^\s*([A-Za-z ]+):\s*(.*)$", line)
                if m and m.group(1).strip() == "Installed":
                    out["installedSize"] = _bytes(m.group(2))
        if HAS_FLATPAK:
            out["permissions"] = _flatpak_permissions(pkg, pkg in inst)
    a = _as_for(pkg, src)
    if not out.get("version") and (a.get("releases") or []):
        out["version"] = a["releases"][0].get("version", "")
    out["appstream"] = a
    if src in ("flatpak", "flathub"):
        out["verified"] = bool(((a.get("ratings") or {}).get("verified") is True) or _flathub_verified(pkg))
    out["ok"] = True
    out["source"] = src
    out["pkg"] = pkg
    json.dump(out, sys.stdout)


def cmd_preview(action: str, source: str, pkgs: list[str]) -> None:
    """What a transaction WOULD do, before it is asked for: the extra packages
    it pulls in, the download and the disk. Read-only (pacman -p)."""
    src = (source or "pacman").lower()
    if action == "local":
        # a dropped package FILE: what it is, before anything is asked
        refs = [p for p in pkgs if p.endswith(".flatpakref") and os.path.isfile(p)]
        if refs:
            kv = {}
            try:
                for line in open(refs[0], errors="replace"):
                    k, _, v = line.partition("=")
                    kv[k.strip()] = v.strip()
            except OSError:
                pass
            json.dump({"ok": bool(kv.get("Name")), "error": "" if kv.get("Name") else "That .flatpakref names no app.",
                       "items": [{"name": kv.get("Name", ""), "version": kv.get("Branch", ""), "download": 0, "installed": 0,
                                  "repo": kv.get("Url", ""), "desc": kv.get("Title", ""), "file": refs[0]}],
                       "count": 1, "download": 0, "installed": 0, "flatpakref": True}, sys.stdout)
            return
        files = [p for p in pkgs if LOCAL_PKG.match(p) and os.path.isfile(p)]
        if not files:
            json.dump({"ok": False, "error": "Not a package file (.pkg.tar.zst or .flatpakref)."}, sys.stdout)
            return
        if MOCK:
            fx = (_fix().get("preview") or {}).get("local") or {}
            json.dump(dict({"ok": True, "items": [], "download": 0, "installed": 0, "count": 1}, **fx), sys.stdout)
            return
        items = []
        for f in files:
            b = _parse_blocks(_run(["pacman", "-Qip", f], 15))
            if b:
                ni = _norm_info(b[0], "local")
                items.append({"name": ni["name"], "version": ni["version"], "download": 0, "installed": ni["installedSize"],
                              "repo": "local file", "desc": ni["desc"], "depends": ni["depends"], "file": f,
                              "packager": ni["packager"], "replaces": b[0].get("Replaces", "")})
        json.dump({"ok": bool(items), "error": "" if items else "pacman could not read that file.", "items": items,
                   "count": len(items), "download": 0, "installed": sum(i["installed"] for i in items)}, sys.stdout)
        return
    pkgs = [p for p in pkgs if not _bad_pkg(p)]
    if not pkgs:
        json.dump({"ok": False, "error": "bad package"}, sys.stdout)
        return
    items: list[dict] = []
    err = ""
    if MOCK:
        fx = (_fix().get("preview") or {}).get(action + ":" + pkgs[0]) or (_fix().get("preview") or {}).get(action) or {}
        if not fx:
            # a package the fixture never previewed (e.g. one "installed" by a simulated
            # transaction): its own size from the fixture's package details
            items = []
            for p in pkgs:
                i = (_fix().get("info") or {}).get(p) or {}
                m = (_fix().get("repo_meta") or {}).get(p) or {}
                items.append({"name": p, "version": i.get("version") or m.get("version", ""), "download": 0 if action == "remove" else (i.get("downloadSize") or m.get("dl", 0)),
                              "installed": i.get("installedSize") or m.get("isize", 0), "repo": i.get("repo", "")})
            fx = {"items": items, "count": len(items), "download": sum(x["download"] for x in items), "installed": sum(x["installed"] for x in items)}
        guard = {"protected": [n for n in dict.fromkeys([*pkgs, *[i.get("name", "") for i in fx.get("items") or []]]) if _is_protected(n)]} \
            if action == "remove" and src not in ("flatpak", "flathub") else {}
        json.dump(dict({"ok": True, "items": [], "download": 0, "installed": 0, "count": len(pkgs)}, **fx, **guard), sys.stdout)
        return
    protected: list[str] = []
    if src == "pacman" and action == "install":
        out = _run(["pacman", "-Sp", "--needed", "--print-format", "%n|%v|%s|%r", *pkgs], 25)
        for line in out.splitlines():
            p = line.split("|")
            if len(p) >= 4:
                items.append({"name": p[0], "version": p[1], "download": int(p[2] or 0), "repo": p[3]})
        if items:
            blocks = _parse_blocks(_run(["pacman", "-Si", *[i["name"] for i in items]], 25))
            sizes = {b.get("Name"): _bytes(b.get("Installed Size", "")) for b in blocks}
            for i in items:
                i["installed"] = sizes.get(i["name"], 0)
        else:
            err = "Nothing new to install (already present or not found)."
    elif src in ("pacman", "aur") and action == "remove":
        try:
            names, err = _removal_set(pkgs)
        except RuntimeError as exc:
            names, err = [], str(exc)
        protected = [n for n in dict.fromkeys([*pkgs, *names]) if _is_protected(n)]
        if names:
            blocks = _parse_blocks(_run(["pacman", "-Qi", *names], 15))
            sizes = {b.get("Name"): (_bytes(b.get("Installed Size", "")), b.get("Version", "")) for b in blocks}
            for n in names:
                items.append({"name": n, "version": sizes.get(n, (0, ""))[1], "download": 0, "installed": sizes.get(n, (0, ""))[0], "repo": ""})
        elif not err:
            err = "It cannot be uninstalled."
    elif src in ("flatpak", "flathub"):
        for p in pkgs:
            ri = _run(["flatpak", "remote-info", "flathub", p], 25) if action == "install" else _run(["flatpak", "info", p], 10)
            dl = _re.search(r"Download Size:\s*(.+)", ri) or _re.search(r"Download:\s*(.+)", ri)
            ins = _re.search(r"Installed Size:\s*(.+)", ri) or _re.search(r"Installed:\s*(.+)", ri)
            rt = _re.search(r"Runtime:\s*(\S+)", ri)
            items.append({"name": p, "version": "", "download": _bytes(dl.group(1)) if dl else 0,
                          "installed": _bytes(ins.group(1)) if ins else 0, "repo": "flathub"})
            if rt and action == "install":
                have = rt.group(1).split("/")[0] in _run(["flatpak", "list", "--runtime", "--columns=application"], 10).split()
                if not have:
                    items.append({"name": rt.group(1), "version": "runtime", "download": 0, "installed": 0, "repo": "flathub",
                                  "note": "shared runtime, downloaded once"})
    else:
        info = _parse_blocks(_run([AUR_HELPER or "true", "-Si", pkgs[0]], 25))
        if info:
            ni = _norm_info(info[0], "aur")
            items.append({"name": ni["name"], "version": ni["version"], "download": 0, "installed": ni["installedSize"], "repo": "AUR"})
    json.dump({"ok": not err, "error": err, "items": items, "count": len(items), "protected": protected,
               "download": sum(i.get("download", 0) for i in items),
               "installed": sum(i.get("installed", 0) for i in items)}, sys.stdout)


# ── desktop entries -> the apps that are installed ──
def _desktop_map() -> dict[str, dict]:
    """package -> {name, icon, desktop} for every package that ships a visible
    launcher; one `pacman -Qo` for all of them."""
    import glob
    files = sorted(glob.glob("/usr/share/applications/*.desktop"))
    meta: dict[str, dict] = {}
    for f in files:
        try:
            txt = open(f, errors="replace").read()
        except OSError:
            continue
        if _re.search(r"^NoDisplay=true", txt, _re.M) or _re.search(r"^Hidden=true", txt, _re.M):
            continue
        if not _re.search(r"^Type=Application", txt, _re.M):
            continue
        nm = _re.search(r"^Name=(.+)$", txt, _re.M)
        ic = _re.search(r"^Icon=(.+)$", txt, _re.M)
        meta[f] = {"name": nm.group(1).strip() if nm else "", "icon": ic.group(1).strip() if ic else "",
                   "desktop": os.path.basename(f)}
    out: dict[str, dict] = {}
    if not meta:
        return out
    txt = _run(["pacman", "-Qo", *meta.keys()], 20)
    for line in txt.splitlines():
        m = _re.match(r"^(\S+) is owned by (\S+) ", line)
        if m and m.group(1) in meta and m.group(2) not in out:
            out[m.group(2)] = meta[m.group(1)]
    return out


def _desktop_map_cached() -> dict[str, dict]:
    """_desktop_map(), cached until a package is installed/removed or a
    launcher changes (mtime of the local db and the applications dir)."""
    if MOCK:
        return {r["id"]: {"name": r.get("name", ""), "desktop": r.get("desktop", ""), "iconPath": r.get("icon", "")}
                for r in (_fix().get("installed_rows") or []) if r.get("isApp")}
    try:
        key = f"{os.stat('/var/lib/pacman/local').st_mtime_ns}:{os.stat('/usr/share/applications').st_mtime_ns}"
    except OSError:
        key = ""
    cache = STATE_DIR / "store-desktop-map.json"
    try:
        c = json.loads(cache.read_text())
        if key and c.get("key") == key:
            return c.get("map") or {}
    except (OSError, json.JSONDecodeError):
        pass
    m = _desktop_map()
    for v in m.values():
        ic = v.get("icon") or ""
        v["iconPath"] = ic if (ic.startswith("/") and os.path.isfile(ic)) else _theme_icon(ic)
    try:
        STATE_DIR.mkdir(parents=True, exist_ok=True)
        cache.write_text(json.dumps({"key": key, "map": m}))
    except OSError:
        pass
    return m


def cmd_changelog(source: str, pkg: str) -> None:
    """What changed: the app's AppStream release notes, the package's own
    changelog (pacman -Qc), the verified [nyxus] channel changelog, the
    Flatpak commit log, and where the full packaging history lives."""
    src = (source or "pacman").lower()
    if _bad_pkg(pkg):
        json.dump({"ok": False, "error": "bad package"}, sys.stdout)
        return
    if MOCK:
        d = dict((_fix().get("changelog") or {}).get(pkg) or {})
        d.setdefault("releases", ((_fix().get("appstream") or {}).get(pkg) or {}).get("releases") or [])
        d.update({"ok": True, "pkg": pkg, "source": src})
        d.setdefault("links", _changelog_links(src, pkg))
        json.dump(d, sys.stdout)
        return
    out: dict = {"ok": True, "pkg": pkg, "source": src, "releases": [], "packageLog": [], "commits": [], "nyxus": []}
    out["releases"] = (_as_for(pkg, src) or {}).get("releases") or []
    if src in ("pacman", "aur"):
        txt = _run(["pacman", "-Qc", pkg], 8)
        lines = [l.rstrip() for l in txt.splitlines() if l.strip() and not l.startswith("Changelog for")]
        out["packageLog"] = lines[:60]
        if NYXUS_UPDATE:
            try:
                j = json.loads(_run([NYXUS_UPDATE, "--changelog", "--json"], 30) or "{}")
                out["nyxus"] = [p for p in (j.get("packages") or []) if (p.get("name") or p.get("pkg")) == pkg]
                out["nyxusVerified"] = bool(j.get("verified"))
            except (json.JSONDecodeError, AttributeError):
                pass
    elif src in ("flatpak", "flathub") and HAS_FLATPAK:
        txt = _run(["flatpak", "remote-info", "--log", "flathub", pkg], 25)
        cur = {}
        for line in txt.splitlines():
            m = _re.match(r"^\s*(Commit|Subject|Date):\s*(.*)$", line)
            if not m:
                continue
            if m.group(1) == "Commit" and cur:
                out["commits"].append(cur)
                cur = {}
            cur[m.group(1).lower()] = m.group(2).strip()
        if cur:
            out["commits"].append(cur)
        out["commits"] = out["commits"][:12]
    out["links"] = _changelog_links(src, pkg)
    json.dump(out, sys.stdout)


def _changelog_links(src: str, pkg: str) -> list[dict]:
    if src == "aur":
        return [{"label": "AUR package page", "url": f"https://aur.archlinux.org/packages/{pkg}"},
                {"label": "PKGBUILD history", "url": f"https://aur.archlinux.org/cgit/aur.git/log/?h={pkg}"}]
    if src in ("flatpak", "flathub"):
        return [{"label": "Flathub page", "url": f"https://flathub.org/apps/{pkg}"}]
    return [{"label": "Package page", "url": f"https://archlinux.org/packages/?q={pkg}"},
            {"label": "Packaging history", "url": f"https://gitlab.archlinux.org/archlinux/packaging/packages/{pkg}/-/commits/main"}]


_AU_START = _re.compile(r"^===== (\d{4}-\d\d-\d\d \d\d:\d\d:\d\d) nyxus-autoupdate start =====")
_AU_SENT = _re.compile(r"^sent: \[auto-update [^\]]*\] (.*)$")


def _blocks_of(lines: list[str]) -> list[dict]:
    """Runs of the machine-local nyxus-autoupdate (the Alienware's): one block
    per "===== <time> nyxus-autoupdate start =====". The result is the phone
    message it sent (or its plain status line); the snapshots are snap-pac's
    "==> root: N" pair around the pacman run. (The ISO's script writes one
    RESULT line per run instead; the loop after this reads those.)"""
    out = []
    cur = None

    def close():
        if cur and (cur["text"] or cur["kind"]):
            if len(cur["snaps"]) >= 2:
                cur["snapshots"] = [cur["snaps"][0], cur["snaps"][-1]]
            cur.pop("snaps", None)
            out.append(cur)
    for raw in lines:
        line = raw.strip()
        m = _AU_START.match(line)
        if m:
            close()
            try:
                ts = int(_time.mktime(_time.strptime(m.group(1), "%Y-%m-%d %H:%M:%S")))
            except ValueError:
                ts = 0
            cur = {"ts": ts, "kind": "", "text": "", "selfcheck": "", "snapshots": [], "snaps": []}
            continue
        if cur is None:
            continue
        sm = _re.match(r"^==> root: (\d+)$", line)
        if sm:
            cur["snaps"].append(int(sm.group(1)))
            continue
        msg = ""
        sm = _AU_SENT.match(line)
        if sm:
            msg = sm.group(1)
        elif line in ("nothing to update", "only the held Qt set is pending — nothing to update"):
            cur["kind"], cur["text"] = cur["kind"] or "NONE", cur["text"] or "nothing to update"
            continue
        elif line.startswith("on battery") or line.startswith("pacman busy"):
            cur["kind"], cur["text"] = "SKIP", line
            continue
        if not msg:
            continue
        up = msg.upper()
        if msg.startswith("updated "):
            cur["kind"], cur["text"] = "OK", msg
        elif up.startswith("UPDATE FAILED") or up.startswith("FAILED"):
            cur["kind"], cur["text"] = "FAIL", msg
        elif up.startswith("SKIPPED"):
            cur["kind"], cur["text"] = "SKIP", msg
        elif up.startswith("WARNING"):
            cur["kind"], cur["text"] = "WARN", msg
        elif not cur["text"]:
            cur["kind"], cur["text"] = "NOTE", msg      # a held-back notice, when nothing else is said
    close()
    return out


def _autoupdate() -> dict:
    """The daily nyxus-autoupdate.timer: schedule, next/last run and the last
    RESULT lines of its log (one per run). The Store works WITH it: it shows
    it and links to Settings > Updates; it never edits the schedule."""
    if MOCK and not STUB:
        return dict(_fix().get("autoupdate") or {"present": False}, ok=True)
    if STUB:                    # the timer from the sample data, the runs from the real-format log
        out = dict(_fix().get("autoupdate") or {"present": True, "enabled": "enabled"})
        out.pop("runs", None)
    else:
        out = _timer_info()
    if not out.get("present"):
        return out
    if not STUB:
        cal = _run(["systemctl", "show", "nyxus-autoupdate.timer", "-p", "TimersCalendar"], 6)
        m = _re.search(r"OnCalendar=([^;]+?)\s*;", cal)
        out["calendar"] = m.group(1).strip() if m else ""
    runs = []
    try:
        with open(AUTOUPDATE_LOG, errors="replace") as fh:
            tail = fh.readlines()[-4000:]
        runs.extend(_blocks_of(tail))
        for line in tail:
            m = _re.match(r"^RESULT (\d{4}-\d\d-\d\d \d\d:\d\d:\d\d) (\S+?):?\s+(.*)$", line.strip())
            if not m:
                continue
            try:
                ts = int(_time.mktime(_time.strptime(m.group(1), "%Y-%m-%d %H:%M:%S")))
            except ValueError:
                ts = 0
            kind = m.group(2).rstrip(":")
            text = m.group(3)
            if kind == "DRY-RUN":
                text = text.split(":", 1)[-1].strip()
            sc = "failed" if "Self-check FAILED" in text else ("passed" if "Self-check" in text else "")
            snaps = _re.search(r"snapshots (\d+),(\d+)", text)
            runs.append({"ts": ts, "kind": kind, "text": text, "selfcheck": sc,
                         "snapshots": [int(snaps.group(1)), int(snaps.group(2))] if snaps else []})
    except OSError:
        out["logUnreadable"] = True
    runs.sort(key=lambda r: r["ts"])
    out["runs"] = runs[-10:][::-1]
    out["log"] = str(AUTOUPDATE_LOG)
    return out


# ── the LAST UPDATE, read from pacman.log (Q-021) ──────────────────────────
# What "Undo last update" would revert, shown BEFORE anyone is asked for a
# password: the newest pacman SYSTEM UPGRADE (a command with -S...u or
# --sysupgrade — the daily automatic update runs `pacman -Su`, nyxus-update
# runs `pacman -Syu`), every package it changed, and the snapshot pair
# snap-pac took around it (its "==> root: N" lines before the transaction
# and after it). The root helper finds the same pair from snapper itself and
# is handed it with --expect, so what is shown is what is undone.
_RUN_RE = _re.compile(r"^\[(\S+)\] \[PACMAN\] Running '(.*)'\s*$")
_SNAP_RE = _re.compile(r"^\[(\S+)\] \[ALPM-SCRIPTLET\] ==> root: (\d+)\s*$")
_TX_RE = _re.compile(r"^\[(\S+)\] \[ALPM\] transaction (started|completed|interrupted|failed)")


def _is_upgrade_cmd(cmd: str) -> bool:
    t = cmd.split()
    if not t or os.path.basename(t[0]) != "pacman":
        return False
    return any(a == "--sysupgrade" or (_re.fullmatch(r"-[A-Za-z]+", a) and "S" in a and "u" in a) for a in t[1:])


def _log_ts(raw: str) -> int:
    from datetime import datetime
    try:
        return int(datetime.strptime(raw, "%Y-%m-%dT%H:%M:%S%z").timestamp())
    except ValueError:
        return 0


def _last_update(lines: list[str]) -> dict:
    """The newest system upgrade in pacman.log lines -> a dict (see above)."""
    runs = [i for i, l in enumerate(lines) if _RUN_RE.match(l)]
    for k in range(len(runs) - 1, -1, -1):
        i = runs[k]
        m = _RUN_RE.match(lines[i])
        if not _is_upgrade_cmd(m.group(2)):
            continue
        end = runs[k + 1] if k + 1 < len(runs) else len(lines)
        out = {"found": True, "ts": _log_ts(m.group(1)), "command": m.group(2), "pre": 0, "post": 0,
               "status": "", "upgraded": [], "installed": [], "removed": [], "downgraded": [], "reinstalled": []}
        started = False
        for l in lines[i + 1:end]:
            t = _TX_RE.match(l)
            if t:
                if t.group(2) == "started":
                    started = True
                else:
                    out["status"] = t.group(2)
                continue
            sm = _SNAP_RE.match(l)
            if sm:
                if not started and not out["pre"]:
                    out["pre"] = int(sm.group(2))
                elif out["status"] and not out["post"]:
                    out["post"] = int(sm.group(2))
                continue
            lm = _LOG_RE.match(l)
            if lm:
                ver = lm.group(4)
                frm, to = ("", ver)
                if "->" in ver:
                    frm, _, to = [x.strip() for x in ver.partition("->")]
                out[lm.group(2)].append({"name": lm.group(3), "from": frm, "to": to})
        if not started:
            continue        # a sync that changed nothing ("there is nothing to do") is not an update
        out["count"] = sum(len(out[k2]) for k2 in ("upgraded", "installed", "removed", "downgraded", "reinstalled"))
        out["pair"] = f"{out['pre']}..{out['post']}" if out["pre"] and out["post"] else ""
        out["kernel"] = any(p["name"] in ("linux", "linux-lts", "linux-zen", "linux-hardened") or p["name"].startswith("nvidia")
                            for p in out["upgraded"] + out["downgraded"])
        return out
    return {"found": False}


def cmd_lastupdate() -> None:
    if MOCK and not STUB:
        json.dump(dict(_fix().get("lastUpdate") or {"found": False}, ok=True), sys.stdout)
        return
    try:
        with open(PACMAN_LOG, errors="replace") as fh:
            lines = fh.readlines()[-60000:]
    except OSError as e:
        json.dump({"ok": False, "found": False, "error": f"Could not read {PACMAN_LOG}: {e.strerror}"}, sys.stdout)
        return
    out = _last_update([l.rstrip("\n") for l in lines])
    out["ok"] = True
    out["canExpect"] = _update_knows("--expect")
    out["undoTool"] = bool(_nyxus_update())
    # may the Store offer "Undo this update"? Only when what is shown is
    # exactly what would be undone (Q-021 D5): a finished update, its own
    # snapper pair, and an undo tool that can be pinned to that pair.
    if out.get("found"):
        out["undo"] = ("unfinished" if out["status"] != "completed" else "nopair" if not out["pair"]
                       else "notool" if not out["undoTool"] else "oldtool" if not out["canExpect"] else "ok")
    json.dump(out, sys.stdout)


def cmd_autoupdate() -> None:
    json.dump(dict(_autoupdate(), ok=True), sys.stdout)


def _unneeded(names: list[str]) -> list[str]:
    """pacman's list of packages nothing needs, without the ones the Store never uninstalls: nothing "needs" snapper or grub."""
    return [n for n in names if not _is_protected(n)]


def cmd_installed(include_aur: bool, include_flatpak: bool) -> None:
    rows: list[dict] = []
    fp_warn = ""
    if MOCK:
        fx = _fix()
        inst = _installed()
        for r in fx.get("installed_rows") or []:
            if r.get("source") == "flatpak":
                if r["id"] in _flatpak_installed():
                    rows.append(dict(r, verified=bool(r["verified"]) if "verified" in r else _flathub_verified(r["id"])))
            elif r["id"] in inst:
                rows.append(dict(r, version=inst[r["id"]]))
        ov = _overlay()
        for n, ver in (ov.get("add") or {}).items():
            if not any(r["id"] == n for r in rows):
                meta = (fx.get("repo_meta") or {}).get(n) or {}
                rows.append({"id": n, "name": meta.get("name") or n, "pkgs": [n], "source": "pacman", "repo": meta.get("repo", "extra"),
                             "version": ver, "size": meta.get("isize", 0), "date": int(_time.time()), "reason": "explicit",
                             "isApp": True, "summary": meta.get("desc", ""), "desktop": n + ".desktop", "icon": _theme_icon(n)})
        rows = [dict(r, protected=r.get("source") != "flatpak" and _is_protected(r["id"])) for r in rows]
        json.dump({"ok": True, "installed": rows, "orphans": _unneeded(fx.get("orphans") or [])}, sys.stdout)
        return
    qi, qi_err = _run_ex(["pacman", "-Qi"], 40)
    if qi_err:
        # never "ok, nothing installed": the page says what went wrong and offers Try again
        json.dump({"ok": False, "installed": [], "orphans": [], "error": qi_err}, sys.stdout)
        return
    blocks = _parse_blocks(qi)
    if not blocks:
        json.dump({"ok": False, "installed": [], "orphans": [], "error": "pacman gave no package list"}, sys.stdout)
        return
    foreign = set(_run(["pacman", "-Qmq"], 15).split())
    orph_txt, orph_err = _run_ex(["pacman", "-Qdtq"], 15, ok_rc=(0, 1))
    orphans = _unneeded(orph_txt.split())
    repomap: dict[str, str] = {}
    for line in _run(["pacman", "-Sl"], 25).splitlines():
        p = line.split()
        if len(p) >= 2:
            repomap[p[1]] = p[0]
    dmap = _desktop_map_cached()
    for b in blocks:
        n = b.get("Name", "")
        if not n:
            continue
        is_foreign = n in foreign
        if is_foreign and not include_aur:
            continue
        dm = dmap.get(n) or {}
        icon = dm.get("iconPath") or ""
        if not icon:
            icon = _theme_icon(n)
        rows.append({
            "id": n, "name": dm.get("name") or n, "pkgs": [n], "source": "aur" if is_foreign else "pacman",
            "repo": "AUR" if is_foreign else repomap.get(n, "local"), "version": b.get("Version", ""),
            "size": _bytes(b.get("Installed Size", "")), "date": _parse_when(b.get("Install Date", "")),
            "reason": "explicit" if "Explicitly" in b.get("Install Reason", "") else "dependency",
            "isApp": bool(dm), "summary": b.get("Description", ""), "desktop": dm.get("desktop", ""), "icon": icon,
            "orphan": n in orphans, "requiredByCount": len(_split_list(b.get("Required By", ""))),
            "protected": _is_protected(n),
        })
    if include_flatpak and HAS_FLATPAK:
        txt, fp_err = _run_ex(["flatpak", "list", "--app", "--columns=application,name,version,size,origin,installation,description"], 15)
        if fp_err:
            fp_warn = fp_err
        for line in txt.splitlines():
            c = line.split("\t")
            if len(c) < 2:
                continue
            app_id = c[0].strip()
            origin = c[4].strip() if len(c) > 4 else "flathub"
            rows.append({"id": app_id, "name": c[1].strip() or app_id, "pkgs": [app_id], "source": "flatpak",
                         "repo": origin, "version": c[2].strip() if len(c) > 2 else "",
                         "size": _bytes(c[3]) if len(c) > 3 else 0, "date": 0, "reason": "explicit", "isApp": True,
                         "summary": c[6].strip() if len(c) > 6 else "", "desktop": app_id + ".desktop",
                         "icon": _theme_icon(app_id.split(".")[-1].lower()), "orphan": False,
                         "verified": origin.lower() == "flathub" and _flathub_verified(app_id)})
    json.dump({"ok": True, "installed": rows, "orphans": orphans, "orphansError": orph_err, "flatpakError": fp_warn}, sys.stdout)


# ── history (pacman.log + flatpak history) ──
_LOG_RE = _re.compile(r"^\[(\d{4}-\d\d-\d\dT[\d:]+[+-]\d{4})\] \[ALPM\] (installed|upgraded|removed|downgraded|reinstalled) (\S+) \((.+?)\)")


def cmd_history(limit: int = 400) -> None:
    if MOCK:
        h = _fix().get("history") or []
        ov = _overlay()
        extra = ov.get("history") or []
        json.dump({"ok": True, "events": (extra + h)[:limit], "lastFullUpgrade": (_fix().get("lastFullUpgrade") or 0)}, sys.stdout)
        return
    ev: list[dict] = []
    last_full = 0
    fp_hist_err = ""
    try:
        with open(PACMAN_LOG, errors="replace") as fh:
            lines = fh.readlines()
    except OSError as e:
        # an unreadable log is not "no changes in this period"
        json.dump({"ok": False, "events": [], "lastFullUpgrade": 0,
                   "error": "the package log could not be read (%s)" % (e.strerror or type(e).__name__)}, sys.stdout)
        return
    from datetime import datetime
    for line in lines[-60000:]:
        if "Running 'pacman -Syu" in line or "Running 'pacman -Su" in line:
            m = _re.match(r"^\[(\S+)\]", line)
            if m:
                try:
                    last_full = int(datetime.strptime(m.group(1), "%Y-%m-%dT%H:%M:%S%z").timestamp())
                except ValueError:
                    pass
        m = _LOG_RE.match(line)
        if not m:
            continue
        try:
            ts = int(datetime.strptime(m.group(1), "%Y-%m-%dT%H:%M:%S%z").timestamp())
        except ValueError:
            continue
        ver = m.group(4)
        frm, to = ("", ver)
        if "->" in ver:
            frm, _, to = [x.strip() for x in ver.partition("->")]
        ev.append({"ts": ts, "kind": m.group(2), "name": m.group(3), "from": frm, "to": to, "source": "pacman"})
    if HAS_FLATPAK:
        txt, fh_err = _run_ex(["flatpak", "history", "--columns=time,change,application,branch"], 10)
        if fh_err:
            fp_hist_err = fh_err
        for line in txt.splitlines():
            c = line.split("\t")
            if len(c) < 3:
                continue
            try:
                ts = int(datetime.strptime(c[0].strip(), "%Y-%m-%d %H:%M:%S").timestamp())
            except ValueError:
                continue
            kind = {"deploy": "installed", "uninstall": "removed", "install": "installed", "update": "upgraded"}.get(c[1].strip().lower(), c[1].strip().lower())
            ev.append({"ts": ts, "kind": kind, "name": c[2].strip(), "from": "", "to": c[3].strip() if len(c) > 3 else "", "source": "flatpak"})
    ev.sort(key=lambda e: -e["ts"])
    json.dump({"ok": True, "events": ev[:limit], "lastFullUpgrade": last_full, "flatpakError": fp_hist_err}, sys.stdout)


# ── Arch news ──
NEWS_URL = "https://archlinux.org/feeds/news/"


def cmd_news() -> None:
    if MOCK:
        json.dump(dict({"ok": True, "items": [], "stale": False}, **(_fix().get("news") or {})), sys.stdout)
        return
    cache = STATE_DIR / "store-news.json"
    items, fetched, stale = [], 0, False
    try:
        c = json.loads(cache.read_text())
        items, fetched = c.get("items") or [], c.get("fetched") or 0
    except (OSError, json.JSONDecodeError):
        pass
    if _time.time() - fetched > 6 * 3600:
        try:
            import urllib.request
            import xml.etree.ElementTree as ET
            from email.utils import parsedate_to_datetime
            req = urllib.request.Request(NEWS_URL, headers={"User-Agent": "nyxus-store"})
            with urllib.request.urlopen(req, timeout=6) as r:
                root = ET.fromstring(r.read())
            new = []
            for it in root.iter("item"):
                d = it.findtext("description") or ""
                d = _re.sub(r"<[^>]+>", " ", d)
                d = " ".join(d.replace("&nbsp;", " ").replace("&amp;", "&").replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", '"').split())
                try:
                    ts = int(parsedate_to_datetime(it.findtext("pubDate") or "").timestamp())
                except Exception:
                    ts = 0
                new.append({"title": (it.findtext("title") or "").strip(), "link": (it.findtext("link") or "").strip(),
                            "ts": ts, "text": d[:700]})
            if new:
                items, fetched = new[:10], int(_time.time())
                STATE_DIR.mkdir(parents=True, exist_ok=True)
                cache.write_text(json.dumps({"items": items, "fetched": fetched}))
        except Exception as _e:
            log_exc("store news", _e)
            stale = True
    json.dump({"ok": True, "items": items, "fetched": fetched, "stale": stale}, sys.stdout)


# ── sources, schedule, upkeep ──
def _timer_info() -> dict:
    out = {"present": False, "ok": True}
    t = _run(["systemctl", "show", "nyxus-autoupdate.timer", "-p", "LoadState,ActiveState,UnitFileState,NextElapseUSecRealtime,LastTriggerUSec",
              "--timestamp=unix"], 6)
    s = _run(["systemctl", "show", "nyxus-autoupdate.service", "-p", "Result,ExecMainStatus,ExecMainExitTimestamp,ActiveState",
              "--timestamp=unix"], 6)
    kv = {}
    for line in (t + s).splitlines():
        k, _, v = line.partition("=")
        kv[k] = v.strip()
    if not kv.get("LoadState") and not kv.get("ActiveState"):
        # systemctl answered nothing: that is "could not check", not "none"
        out["unknown"] = True
        return out
    if kv.get("LoadState") == "not-found":
        return out

    def ts(v):
        return int(v[1:]) if v.startswith("@") and v[1:].isdigit() else 0
    out.update({"present": True, "active": kv.get("ActiveState") == "active", "enabled": kv.get("UnitFileState", ""),
                "next": ts(kv.get("NextElapseUSecRealtime", "")), "last": ts(kv.get("LastTriggerUSec", "")),
                "result": kv.get("Result", ""), "running": kv.get("ActiveState") == "activating"})
    return out


def cmd_sources(include_aur: bool, include_flatpak: bool) -> None:
    if MOCK:
        d = dict(_fix().get("sources") or {})
        d.update({"ok": True, "mode": MODE, "lastChecked": _state().get("checked", 0) or (_fix().get("sources") or {}).get("lastChecked", 0)})
        ov = _overlay()
        if ov.get("cleaned"):
            d["cacheBytes"] = 0
        if ov.get("orphansGone"):
            d["orphans"] = []
        d["autoupdate"] = _autoupdate()
        json.dump(d, sys.stdout)
        return
    repos = []
    try:
        names = [m.group(1) for m in (_re.match(r"^\[([A-Za-z0-9_.-]+)\]", l) for l in open("/etc/pacman.conf")) if m and m.group(1) != "options"]
    except OSError:
        names = []
    counts: dict[str, int] = {}
    sl, sl_err = _run_ex(["pacman", "-Sl"], 25)
    if sl_err:
        # not "0 packages in every repository": say what failed
        json.dump({"ok": False, "error": sl_err}, sys.stdout)
        return
    for line in sl.splitlines():
        p = line.split()
        if p:
            counts[p[0]] = counts.get(p[0], 0) + 1
    for n in names:
        db = Path(f"/var/lib/pacman/sync/{n}.db")
        repos.append({"name": n, "packages": counts.get(n, 0), "synced": int(db.stat().st_mtime) if db.exists() else 0})
    helper = {}
    if AUR_HELPER:
        v = _run([AUR_HELPER, "--version"], 5).splitlines()
        helper = {"path": AUR_HELPER, "name": os.path.basename(AUR_HELPER), "version": v[0].strip() if v else ""}
    remotes = []
    fp_rem_err = ""
    if HAS_FLATPAK:
        rem, rem_err = _run_ex(["flatpak", "remotes", "--columns=name,url,options"], 8)
        if rem_err:
            fp_rem_err = rem_err          # the rest of the page still works: say it, do not hide the page
        for line in rem.splitlines():
            c = line.split("\t")
            if c and c[0].strip():
                n_txt, n_err = _run_ex(["flatpak", "remote-ls", "--app", "--cached", "--columns=application", c[0].strip()], 10)
                if n_err and not fp_rem_err:
                    fp_rem_err = "%s: %s" % (c[0].strip(), n_err)
                n = n_txt.split()
                remotes.append({"name": c[0].strip(), "url": c[1].strip() if len(c) > 1 else "", "options": c[2].strip() if len(c) > 2 else "",
                                "apps": len(n), "appsError": bool(n_err)})
    orph_txt, orph_err = _run_ex(["pacman", "-Qdtq"], 15, ok_rc=(0, 1))     # 1 + nothing printed = no unneeded packages
    orph = _unneeded(orph_txt.split())
    cache_b = 0
    try:
        for f in os.scandir("/var/cache/pacman/pkg"):
            try:
                cache_b += f.stat().st_size
            except OSError:
                pass
    except OSError:
        pass
    du = shutil.disk_usage("/")
    json.dump({"ok": True, "mode": MODE, "repos": repos, "aurHelper": helper, "flatpakRemotes": remotes, "flatpakError": fp_rem_err, "hasFlatpak": HAS_FLATPAK,
               "appstream": any(os.path.exists(f) for f in _AS_FILES[:4]), "flathubCatalog": _flathub_catalog(),
               "orphans": orph, "orphansError": orph_err, "cacheBytes": cache_b, "diskFree": du.free, "diskTotal": du.total,
               "autoupdate": _autoupdate(), "nyxusUpdate": bool(NYXUS_UPDATE), "lastChecked": _state().get("checked", 0), "paccache": bool(shutil.which("paccache"))}, sys.stdout)


def _shot_file(u: str) -> Path:
    import hashlib
    ext = os.path.splitext(u.split("?")[0])[1].lower()
    if ext not in (".png", ".jpg", ".jpeg", ".webp"):
        ext = ".png"
    return STATE_DIR / "store-shots" / (hashlib.sha1(u.encode()).hexdigest()[:20] + ext)


def _flathub_shots(app_id: str) -> list[dict]:
    """Flathub's own screenshot list for an app id (online; the answer is kept a week, so a second look is offline)."""
    import time
    import urllib.request
    if not _re.match(r"^[A-Za-z0-9_.-]+\.[A-Za-z0-9_.-]+$", app_id or ""):
        return []
    d = STATE_DIR / "store-shots"
    f = d / ("api-" + app_id + ".json")
    data = None
    try:
        if f.exists() and time.time() - f.stat().st_mtime < 7 * 86400:
            data = json.loads(f.read_text())
    except (OSError, ValueError):
        data = None
    if data is None:
        try:
            req = urllib.request.Request("https://flathub.org/api/v2/appstream/" + app_id, headers={"User-Agent": "nyxus-store"})
            with urllib.request.urlopen(req, timeout=6) as r:
                data = json.loads(r.read(4 * 1024 * 1024))
            d.mkdir(parents=True, exist_ok=True)
            f.write_text(json.dumps({"screenshots": data.get("screenshots") or []}))
        except Exception as _e:
            log_exc("store flathub api", _e)
            try:
                data = json.loads(f.read_text())          # stale beats nothing
            except (OSError, ValueError):
                return []
    out = []
    for sh in (data.get("screenshots") or [])[:8]:
        cands = []
        for sz in sh.get("sizes") or []:
            try:
                w = int(sz.get("width") or 0)
            except (TypeError, ValueError):
                w = 0
            u = str(sz.get("src") or "")
            if u.startswith("https://"):
                cands.append((w, u))
        ok_ = [c for c in cands if 0 < c[0] <= 1400]
        best = max(ok_)[1] if ok_ else (min(cands)[1] if cands else "")
        if best:
            out.append({"url": best, "caption": str(sh.get("caption") or "")})
    return out


def cmd_shots(source: str, pkg: str) -> None:
    """The screenshots to show: AppStream's (offline, from the catalogue on disk), else Flathub's list when online.
    Nothing is downloaded here: each entry carries {url, path} where `path` is set only when the picture is already
    cached, and the page asks for the rest one at a time (`shot <url>`) as they scroll into view."""
    src = (source or "pacman").lower()
    if MOCK:
        shots = list((_fix().get("shots") or {}).get(pkg) or [])
        json.dump({"ok": True, "shots": shots}, sys.stdout)
        return
    a = _as_for(pkg, src)
    found = [x for x in (a.get("screenshots") or [])[:8] if str(x.get("url", "")).startswith("https://")]
    origin = "appstream"
    if not found and (src in ("flatpak", "flathub") or "." in pkg):
        found = _flathub_shots(pkg)
        origin = "flathub"
    shots = []
    for x in found:
        f = _shot_file(x["url"])
        shots.append({"url": x["url"], "path": str(f) if f.exists() else "", "caption": x.get("caption", "")})
    json.dump({"ok": True, "shots": shots, "origin": origin if shots else ""}, sys.stdout)


def cmd_shot(url: str) -> None:
    """Download ONE screenshot into the cache (https only, 8 MB cap, must really be an image). -> {ok, path}"""
    import urllib.request
    if not url.startswith("https://") or len(url) > 600:
        json.dump({"ok": False, "error": "not an https address"}, sys.stdout)
        return
    f = _shot_file(url)
    if not f.exists():
        try:
            f.parent.mkdir(parents=True, exist_ok=True)
            req = urllib.request.Request(url, headers={"User-Agent": "nyxus-store"})
            with urllib.request.urlopen(req, timeout=10) as r:
                data = r.read(8 * 1024 * 1024 + 1)
            if len(data) > 8 * 1024 * 1024:
                raise ValueError("too large")
            if not (data[:8] == b"\x89PNG\r\n\x1a\n" or data[:2] == b"\xff\xd8" or (data[:4] == b"RIFF" and data[8:12] == b"WEBP")):
                raise ValueError("not a picture")
            tmp = f.with_suffix(f.suffix + ".part")
            tmp.write_bytes(data)
            os.replace(tmp, f)
        except Exception as _e:
            log_exc("store shot", _e)
            json.dump({"ok": False, "error": "could not load the picture"}, sys.stdout)
            return
    json.dump({"ok": True, "path": str(f)}, sys.stdout)


def cmd_pkgbuild(pkg: str) -> None:
    """The AUR build script, for the review step. Nothing is built."""
    raw, err = _pkgbuild(pkg)
    if err:
        json.dump({"ok": False, "error": err}, sys.stdout)
        return
    text = raw.decode("utf-8", "replace")
    deps = []
    out = _run([AUR_HELPER, "-Si", pkg], 25)
    for b in _parse_blocks(out):
        for k in ("Depends On", "Make Deps", "Check Deps"):
            for d in (b.get(k, "") or "").split():
                n = _re.split(r"[<>=:]", d)[0]
                if n and n != "None" and n not in deps:
                    deps.append(n)
    aur_deps = [d for d in deps if not _bad_pkg(d) and subprocess.run(["pacman", "-Si", d], capture_output=True).returncode != 0
                and subprocess.run(["pacman", "-Qi", d], capture_output=True).returncode != 0]
    # N4: a last line that ends in a newline is not one more line
    lines = text.count("\n") + (1 if text and not text.endswith("\n") else 0)
    json.dump({"ok": True, "pkg": pkg, "sha256": review_sha(raw),
               "lines": lines, "text": text[:60000], "truncated": len(text) > 60000,
               "aurDeps": aur_deps}, sys.stdout)


def _flags(argv: list[str]) -> tuple[bool, bool, list[str]]:
    global AUR_UNATTENDED, AUR_REVIEWED, ROLLBACK_EXPECT, SEARCH_LIMIT
    include_aur = False
    include_flatpak = True
    rest: list[str] = []
    for a in argv:
        if a in ("--aur", "--include-aur"):
            include_aur = True
        elif a == "--no-aur":
            include_aur = False
        elif a == "--aur-unattended":
            AUR_UNATTENDED = True
        elif a.startswith("--expect="):
            ROLLBACK_EXPECT = a.split("=", 1)[1].strip()
        elif a.startswith("--limit="):
            v = a.split("=", 1)[1]
            SEARCH_LIMIT = max(1, min(5000, int(v))) if v.isdigit() else SEARCH_LIMIT
        elif a.startswith("--reviewed="):
            AUR_REVIEWED = a.split("=", 1)[1].strip().lower()
        elif a in ("--flatpak", "--include-flatpak"):
            include_flatpak = True
        elif a == "--no-flatpak":
            include_flatpak = False
        else:
            rest.append(a)
    return include_aur, include_flatpak, rest


if __name__ == "__main__":
    include_aur, include_flatpak, argv = _flags(sys.argv[1:])
    op = argv[0] if argv else "catalog"
    if op == "plan":
        if len(argv) >= 3:
            cmd_plan(argv[1], argv[2], argv[3:], include_aur, include_flatpak)
        else:
            json.dump({"ok": False, "error": "usage: plan <install|remove|upgrade> <source> [pkg...]"}, sys.stdout)
    elif op == "transaction":
        if len(argv) >= 3:
            cmd_transaction(argv[1], argv[2], argv[3:], include_aur, include_flatpak)
        elif len(argv) >= 2:
            cmd_transaction(argv[1], "all", [], include_aur, include_flatpak)
        else:
            _emit({"event": "done", "ok": False, "error": "usage: transaction <action> <source> [pkg...]"})
    elif op == "install":
        if len(argv) > 2:
            cmd_install(argv[1], argv[2:])
        elif len(argv) > 1:
            cmd_install("pacman", argv[1:])
        else:
            json.dump({"ok": False, "error": "bad package"}, sys.stdout)
    elif op == "search":
        cmd_search(" ".join(argv[1:]), include_aur, include_flatpak)
    elif op == "desktop":
        cmd_desktop(argv[1] if len(argv) > 1 else "pacman", argv[2:])
    elif op == "updates":
        cmd_updates(include_aur, include_flatpak)
    elif op == "info":
        cmd_info(argv[1] if len(argv) > 1 else "pacman", argv[2] if len(argv) > 2 else "")
    elif op == "preview":
        cmd_preview(argv[1] if len(argv) > 1 else "install", argv[2] if len(argv) > 2 else "pacman", argv[3:])
    elif op == "installed":
        cmd_installed(include_aur, include_flatpak)
    elif op == "history":
        cmd_history(int(argv[1]) if len(argv) > 1 and argv[1].isdigit() else 400)
    elif op == "news":
        cmd_news()
    elif op == "sources":
        cmd_sources(include_aur, include_flatpak)
    elif op == "shots":
        cmd_shots(argv[1] if len(argv) > 1 else "pacman", argv[2] if len(argv) > 2 else "")
    elif op == "shot":
        cmd_shot(argv[1] if len(argv) > 1 else "")
    elif op == "changelog":
        cmd_changelog(argv[1] if len(argv) > 1 else "pacman", argv[2] if len(argv) > 2 else "")
    elif op == "autoupdate":
        cmd_autoupdate()
    elif op == "net":
        cmd_net()
    elif op == "lastupdate":
        cmd_lastupdate()
    elif op == "mode":
        json.dump({"mode": MODE, "dry": DRY, "stub": STUB, "nyxusUpdate": _nyxus_update(), "helperVerbs": sorted(_helper_verbs()), "aurHelper": AUR_HELPER or "", "flatpak": HAS_FLATPAK,
                   "seal": STUB_SEAL, "sealProblem": STUB_PROBLEM}, sys.stdout)
    elif op == "pkgbuild":
        cmd_pkgbuild(argv[1] if len(argv) > 1 else "")
    elif op == "upgrade":
        cmd_upgrade(include_aur, include_flatpak)
    else:
        cmd_catalog(include_aur, include_flatpak)
