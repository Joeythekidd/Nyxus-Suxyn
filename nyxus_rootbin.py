#!/usr/bin/env python3
"""nyxus_rootbin -- absolute, root-owned paths for every privileged call (audit S-1).

pkexec / sudo / run0 resolve a bare program name through the CALLER's PATH, and
that PATH starts with folders the user can write (~/.local/bin, ~/.npm-global/bin).
Anything that ends up running as root must therefore be named by an absolute path
that only root can change. `rootbin("pacman")` returns that path, or raises
RootBinError with a plain-words message; it never falls back to shutil.which().

A file qualifies when it lives in one of ROOT_DIRS, is a regular file (after
resolving symlinks), is owned by root and is not writable by group or others; the
directory it is in must meet the same test. (Inside a user-namespace sandbox root
shows up as an unmapped id; an unmapped owner is never the current user, so it
counts as root there.)

Pure standard library.
"""
from __future__ import annotations

import os
import stat

ROOT_DIRS = ("/usr/local/sbin", "/usr/local/bin", "/usr/bin", "/usr/sbin")
ROOT_PATH = ":".join(ROOT_DIRS)


class RootBinError(RuntimeError):
    pass


def _mapped_uids() -> list[tuple[int, int]]:
    try:
        rows = []
        for ln in open("/proc/self/uid_map"):
            a = ln.split()
            if len(a) == 3:
                rows.append((int(a[1]), int(a[2])))   # (id outside, count)
        return rows
    except (OSError, ValueError):
        return []


def _is_root_uid(uid: int) -> bool:
    if uid == 0:
        return True
    # unmapped owner inside a sandbox namespace == someone other than me
    for first, count in _mapped_uids():
        if first <= uid < first + count:
            return False
    return uid != os.getuid()


def _root_only(path: str, want_dir: bool = False) -> bool:
    try:
        st = os.stat(path)
    except OSError:
        return False
    if want_dir != stat.S_ISDIR(st.st_mode):
        return False
    return _is_root_uid(st.st_uid) and not (st.st_mode & (stat.S_IWGRP | stat.S_IWOTH))


def check(path: str) -> str:
    """Return the real absolute path if it is root-owned and not group/world-writable."""
    if not os.path.isabs(path):
        raise RootBinError("Refusing to run %r as administrator: it is not an absolute path." % path)
    real = os.path.realpath(path)
    for p, d in ((path, False), (real, False), (os.path.dirname(real), True)):
        if not _root_only(p, d):
            raise RootBinError(
                "Refusing to run %s as administrator: it (or its folder) is not owned by root "
                "or can be changed by a normal user." % path)
    return path


def rootbin(name: str) -> str:
    """Absolute root-owned path of a program, searched ONLY in ROOT_DIRS."""
    if "/" in name:
        return check(name)
    for d in ROOT_DIRS:
        p = os.path.join(d, name)
        if os.path.lexists(p):
            try:
                return check(p)
            except RootBinError:
                continue
    raise RootBinError("%s was not found in a root-owned folder (%s), so it will not be run as administrator." % (name, ROOT_PATH))


def env() -> dict:
    """Environment for a process that will elevate: PATH limited to root-owned folders."""
    e = dict(os.environ)
    e["PATH"] = ROOT_PATH
    return e
