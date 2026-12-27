#!/usr/bin/env python3
"""Refuse to ship an image whose sensitive files the wrong people can open.

mkarchiso drops every mode and owner in the staged airootfs. Files land
root:root 0644 and directories 0755, and only the `file_permissions` array in
profiledef.sh changes that (scripts/check-exec-bits.py has the long version).
/etc/shadow and /etc/gshadow were not in the array, so the 2026.12.20 image
carried them, and the backups made from them, readable by every account:

    -rw-r--r-- root/root  1176  squashfs-root/etc/shadow
    -rw-r--r-- root/root  1156  squashfs-root/etc/gshadow

The installer copies modes as they are and usermod keeps the mode it finds,
so every installed system got the same.

Two modes:

  check-posture.py <profiledef.sh> <staged-airootfs>
      before mkarchiso: works out the mode and owner each sensitive path will
      have. Where several file_permissions entries cover one path mkarchiso
      applies them in no fixed order, so every one of them has to be safe.

  check-posture.py --image <listing>
      after mkarchiso: reads what `unsquashfs -lls airootfs.sfs` printed.

What is checked, always with owner root:

  secret   nobody but the owner has any access: shadow, gshadow and their
           backups, opasswd, ssh host private keys, NetworkManager connections
  guarded  nothing for others, no write for the group: sudoers, sudoers.d/*,
           /root
  config   no write for group or others: polkit rules and actions, the rest of
           /etc/ssh, /etc/NetworkManager and /root, and every directory above
           any path in this list

An input that is missing, empty, unreadable or not understood is a failure.
Exit 0 = safe, 1 = not safe or not checkable, 2 = wrong arguments.
"""
from __future__ import annotations

import os
import posixpath
import re
import stat
import subprocess
import sys
from pathlib import Path
from typing import NamedTuple

# What mkarchiso's `cp --no-preserve=ownership,mode` leaves behind.
DEFAULT_FILE_MODE = 0o644
DEFAULT_DIR_MODE = 0o755

SECRET = ("secret", 0o077)
GUARDED = ("guarded", 0o027)
CONFIG = ("config", 0o022)

SECRET_RE = re.compile(
    r"/etc/g?shadow(?:[-.+~].*)?"
    r"|/etc/security/opasswd(?:[-.+~].*)?"
    r"|/etc/ssh/ssh_host_.*(?<!\.pub)"
    r"|/etc/.*\.nmconnection"
    r"|/(?:etc|usr/lib)/NetworkManager/system-connections/.*", re.S)
GUARDED_RE = re.compile(r"/etc/sudoers(?:[-.+~].*)?|/etc/sudoers\.d/.*", re.S)
CONFIG_TREES = (
    "/etc/sudoers.d", "/etc/ssh", "/etc/polkit-1", "/etc/NetworkManager",
    "/usr/lib/NetworkManager/system-connections",
    "/usr/share/polkit-1", "/usr/local/share/polkit-1", "/root",
)

REQUIRED_STAGED = ("/etc/shadow", "/etc/gshadow")
REQUIRED_IMAGE = ("/etc/shadow", "/etc/gshadow", "/etc/sudoers", "/root")


class Unreadable(Exception):
    """The input cannot be checked, which counts as a failure."""


class Perm(NamedTuple):
    uid: str
    gid: str
    mode: int
    source: str     # where it comes from, for the message


class Node(NamedTuple):
    kind: str       # "f", "d", "l" or another ls type letter
    perms: list[Perm]
    target: str     # symlinks only


def show(text: object) -> str:
    """Printable even when a file name is not valid UTF-8."""
    return str(text).encode("utf-8", "backslashreplace").decode("utf-8")


def rule_for(path: str, kind: str) -> tuple[str, int] | None:
    if kind != "d":
        if SECRET_RE.fullmatch(path):
            return SECRET
        if GUARDED_RE.fullmatch(path):
            return GUARDED
    if path == "/root":
        return GUARDED
    if any(path == t or path.startswith(t + "/") for t in CONFIG_TREES):
        return CONFIG
    return None


# ── the staged tree ──────────────────────────────────────────────────────

def read_file_permissions(profiledef: Path) -> dict[str, str]:
    """The array as mkarchiso gets it: by letting bash read the file."""
    if not profiledef.is_file():
        raise Unreadable(f"{profiledef} is not a file")
    code = ('set -eu; declare -A file_permissions=(); . "$1" >&2; '
            'for k in "${!file_permissions[@]}"; do '
            'printf "%s\\0%s\\0" "$k" "${file_permissions[$k]}"; done')
    env = {k: v for k, v in os.environ.items() if k != "BASH_ENV"}
    done = subprocess.run(
        ["bash", "--noprofile", "--norc", "-c", code, "bash",
         str(profiledef.resolve())],
        capture_output=True, env=env, stdin=subprocess.DEVNULL, timeout=60)
    if done.returncode != 0:
        raise Unreadable(f"bash cannot read {profiledef}: "
                         + done.stderr.decode("utf-8", "replace").strip())
    parts = done.stdout.decode("utf-8", "surrogateescape").split("\0")[:-1]
    entries = dict(zip(parts[::2], parts[1::2]))
    if not entries:
        raise Unreadable(f"{profiledef} declares no file_permissions, so "
                         "every file would ship 0644")
    return entries


def parse_entries(raw: dict[str, str]) -> list[tuple[str, bool, Perm]]:
    """[(path, recursive, permission)] for every file_permissions entry."""
    out = []
    for key, value in sorted(raw.items()):
        shown = f'["{key}"]="{value}"'
        m = re.fullmatch(r"([\w.-]+):([\w.-]+):([0-7]{3,4})", value)
        if not m or not key.startswith("/"):
            raise Unreadable(f"file_permissions entry {shown} is not "
                             '["/path"]="uid:gid:octal mode"')
        uid, gid = ("0" if v == "root" else v for v in m.group(1, 2))
        path = "/" + posixpath.normpath(key).strip("/")
        out.append((path, key.endswith("/"),
                    Perm(uid, gid, int(m.group(3), 8), shown)))
    return out


def staged_nodes(profiledef: Path, root: Path) -> dict[str, Node]:
    entries = parse_entries(read_file_permissions(profiledef))
    print(f"    ok    posture   {len(entries)} file_permissions entries")
    if not root.is_dir():
        raise Unreadable(f"{root} is not a directory")

    def refuse(err: OSError) -> None:
        raise Unreadable(f"cannot read the staged tree: {err}")

    nodes: dict[str, Node] = {}

    def add(path: str, real: str) -> None:
        st = os.lstat(real)
        kind = ("l" if stat.S_ISLNK(st.st_mode)
                else "d" if stat.S_ISDIR(st.st_mode) else "f")
        perms = [p for base, recursive, p in entries
                 if path == base
                 or (recursive and path.startswith(base.rstrip("/") + "/"))]
        if not perms:
            mode = DEFAULT_DIR_MODE if kind == "d" else DEFAULT_FILE_MODE
            perms = [Perm("0", "0", mode, "no file_permissions entry")]
        nodes[path] = Node(kind, perms,
                           os.readlink(real) if kind == "l" else "")

    add("/", str(root.resolve()))
    for here, dirs, files in os.walk(root, onerror=refuse):
        rel = os.path.relpath(here, root)
        base = "/" if rel == "." else f"/{rel}/"
        for name in dirs + files:
            add(base + name, os.path.join(here, name))
    return nodes


# ── the finished image ───────────────────────────────────────────────────

LINE_RE = re.compile(
    r"([-dlcbps])([-r][-w][-xsS][-r][-w][-xsS][-r][-w][-xtT]) "
    r"([^\s/]+)/(\S+) +(?:\d+|\d+, *\d+) "
    r"\d{4}-\d\d-\d\d \d\d:\d\d (.+)", re.S)


def mode_from_text(text: str) -> int:
    mode = 0
    for i, ch in enumerate(text):
        if ch not in "-ST":
            mode |= 0o400 >> i
        if ch in "sStT":
            mode |= {2: 0o4000, 5: 0o2000, 8: 0o1000}[i]
    return mode


def image_nodes(listing: Path) -> dict[str, Node]:
    try:
        text = listing.read_bytes().decode("utf-8", "surrogateescape")
    except OSError as err:
        raise Unreadable(f"cannot read the listing: {err}") from err
    if not text.strip():
        raise Unreadable(f"{listing} is empty")
    if not text.endswith("\n"):
        raise Unreadable(f"{listing} stops in the middle of a line")

    nodes: dict[str, Node] = {}
    top = None
    for number, line in enumerate(text.split("\n")[:-1], 1):
        m = LINE_RE.fullmatch(line)
        if not m:
            raise Unreadable(f"{listing} line {number} is not an "
                             f"`unsquashfs -lls` line: {line[:200]!r}")
        kind, bits, uid, gid, name = m.groups()
        target = ""
        if kind == "l":
            name, _, target = name.partition(" -> ")
        if top is None:     # the first line is the root of the image
            top = name
            path = "/"
        elif name.startswith(top + "/"):
            path = name[len(top):]
        else:
            raise Unreadable(f"{listing} line {number} is outside {top}: "
                             f"{name[:200]!r}")
        if path in nodes:
            raise Unreadable(f"{listing} lists {path} twice")
        perm = Perm("0" if uid == "root" else uid, "0" if gid == "root" else gid,
                    mode_from_text(bits), "in the finished image")
        nodes[path] = Node("f" if kind == "-" else kind, [perm], target)
    return nodes


# ── the rules ────────────────────────────────────────────────────────────

def resolve(nodes: dict[str, Node], path: str) -> str | None:
    """Follow symlinks inside the tree; None if the target is not in it."""
    todo = [p for p in path.split("/") if p]
    at = "/"
    hops = 0
    while todo:
        part = todo.pop(0)
        if part == ".":
            continue
        if part == "..":
            at = posixpath.dirname(at)
            continue
        step = posixpath.join(at, part)
        node = nodes.get(step)
        if node is None:
            return None
        if node.kind == "l":
            hops += 1
            if hops > 40:
                return None
            if node.target.startswith("/"):
                at = "/"
            todo = [p for p in node.target.split("/") if p] + todo
            continue
        at = step
    return at


def faults(path: str, node: Node, rule: tuple[str, int]) -> list[str]:
    name, forbidden = rule
    out = []
    for p in node.perms:
        wrong = []
        if p.uid != "0":
            wrong.append("is not owned by root")
        extra = p.mode & forbidden
        if extra & 0o004:
            wrong.append("can be read by every account")
        if extra & 0o002:
            wrong.append("can be written by every account")
        if extra & 0o040:
            wrong.append("can be read by its group")
        if extra & 0o020:
            wrong.append("can be written by its group")
        if extra & 0o011 and not extra & 0o066:
            wrong.append("is open to group or others")
        if name == "guarded" and p.gid != "0" and p.mode & 0o070:
            wrong.append("is open to a group other than root")
        if wrong:
            owner = ":".join("root" if v == "0" else v for v in (p.uid, p.gid))
            out.append(f"{path} is {p.mode:04o} {owner} ({p.source}): "
                       + ", ".join(wrong))
    return out


def check(nodes: dict[str, Node], required: tuple[str, ...]) -> list[str]:
    bad = [f"{path} is not there, so this is not a whole image and nothing "
           "about it is proven" for path in required if path not in nodes]
    todo: dict[str, tuple[str, int]] = {}

    def want(path: str, rule: tuple[str, int]) -> None:
        if path not in todo or rule[1] > todo[path][1]:
            todo[path] = rule
        while path != "/":
            path = posixpath.dirname(path)
            todo.setdefault(path, CONFIG)

    for path, node in nodes.items():
        rule = rule_for(path, node.kind)
        if rule is None:
            continue
        if node.kind != "l":
            want(path, rule)
            continue
        end = resolve(nodes, path)
        if rule is SECRET:
            bad.append(f"{path} is a symlink to {node.target}; a password or "
                       "key file has to be a file of its own")
        elif end is None:
            print(show(f"    note  posture   {path} -> {node.target} is not "
                       "in this tree; nothing to check"))
        elif nodes[end].kind == "d":
            bad.append(f"{path} is a symlink to the directory {node.target}, "
                       "so what is in it was not checked")
        else:
            want(end, rule)

    counts = {"secret": 0, "guarded": 0, "config": 0}
    for path, rule in sorted(todo.items()):
        node = nodes.get(path)
        if node is None:
            bad.append(f"{path} is missing although files below it are listed")
            continue
        if node.kind == "l":
            bad.append(f"{path} is a symlink where a directory was expected")
            continue
        counts[rule[0]] += 1
        bad += faults(path, node, rule)
    print("    ok    posture   examined "
          + ", ".join(f"{n} {k}" for k, n in counts.items()) + " paths")
    return bad


def main(argv: list[str]) -> int:
    if len(argv) != 2 or (argv[0].startswith("-") and argv[0] != "--image"):
        print(__doc__, file=sys.stderr)
        print("error: expected <profiledef.sh> <staged-airootfs>, or "
              "--image <listing>", file=sys.stderr)
        return 2
    try:
        if argv[0] == "--image":
            bad = check(image_nodes(Path(argv[1])), REQUIRED_IMAGE)
        else:
            bad = check(staged_nodes(Path(argv[0]), Path(argv[1])),
                        REQUIRED_STAGED)
    except (Unreadable, OSError, subprocess.SubprocessError) as err:
        bad = [str(err)]
    if bad:
        sys.stdout.flush()
        print("", file=sys.stderr)
        for line in bad:
            print(show(f"FAIL  posture   {line}"), file=sys.stderr)
        return 1
    print("  posture check — all good")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
