#!/usr/bin/env python3
"""Enforce iso-builder/required-commands.txt.

Three checks, in the order they matter:

  1. DECLARED   Every hard-tier command's package appears in packages.x86_64,
                or is the `base` meta-package (which is itself listed and hard-
                depends on coreutils, systemd and util-linux).

  2. NO DRIFT   Every third-party command the QML spawns is named in the
                manifest. This is the check with a future: it fails the day
                somebody adds a new Process without declaring what it needs,
                instead of three months later on a stranger's machine.

  3. VENDORED   No Python helper imports a module that only exists in the
                developer's /opt/nyxus. Calendar and Help both did, and both
                crashed on import everywhere else.

  4. PRESENT    (--local) Every hard and base command resolves on PATH here.
                Not run during the ISO build, because the build host is not
                the image.

Exit status is 1 if any enforced check fails, so build-iso.sh can gate on it.
"""

from __future__ import annotations

import argparse
import ast
import importlib.util
import os
import re
import shutil
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
MANIFEST = REPO / "iso-builder" / "required-commands.txt"
PACKAGES = REPO / "iso-builder" / "packages.x86_64"
QML_DIR = REPO / "quickshell"

TIERS = {"hard", "base", "optional"}

# Spawning one of these means "run a shell", not "depend on a program".
# What the shell then runs is covered by the manifest on its own merits.
SHELL_WRAPPERS = {"sh", "bash", "env", "true", "test", "exec"}


class Entry:
    __slots__ = ("command", "package", "tier", "note", "line")

    def __init__(self, command, package, tier, note, line):
        self.command = command
        self.package = package
        self.tier = tier
        self.note = note
        self.line = line


def load_manifest(path: Path) -> list[Entry]:
    entries: list[Entry] = []
    seen: dict[str, int] = {}
    problems: list[str] = []

    for n, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split(None, 3)
        if len(parts) < 4:
            problems.append(f"{path.name}:{n}: needs 4 fields, got {len(parts)}: {line!r}")
            continue
        command, package, tier, note = parts
        if tier not in TIERS:
            problems.append(f"{path.name}:{n}: unknown tier {tier!r} (want one of {sorted(TIERS)})")
            continue
        if command in seen:
            problems.append(f"{path.name}:{n}: {command!r} already declared on line {seen[command]}")
            continue
        seen[command] = n
        entries.append(Entry(command, package, tier, note, n))

    if problems:
        for p in problems:
            print(f"  manifest: {p}", file=sys.stderr)
        raise SystemExit(1)
    return entries


def load_packages(path: Path) -> set[str]:
    out = set()
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.split("#", 1)[0].strip()
        if line:
            out.add(line)
    return out


def split_elements(body: str) -> list[str]:
    """Split an array body on its top-level commas.

    Elements are not always string literals. `"PATH=" + env("X") + ":" + ...`
    is one element built from four pieces, and an earlier version of this
    scanner harvested every quoted run inside it — which made `NYXUS_BIN_DIR`
    look like a program being launched. Respect nesting and quoting instead.
    """
    out: list[str] = []
    depth = 0
    quote = ""
    current: list[str] = []
    i = 0
    while i < len(body):
        ch = body[i]
        if quote:
            if ch == "\\":
                current.append(body[i:i + 2])
                i += 2
                continue
            if ch == quote:
                quote = ""
        elif ch in "\"'":
            quote = ch
        elif ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        elif ch == "," and depth == 0:
            out.append("".join(current).strip())
            current = []
            i += 1
            continue
        current.append(ch)
        i += 1
    tail = "".join(current).strip()
    if tail:
        out.append(tail)
    return out


def scan_qml(qml_dir: Path) -> dict[str, set[str]]:
    """Commands launched from `command: [...]` arrays, mapped to their files.

    `env` is a wrapper: `command: ["env", "FOO=1", "real-tool"]` really depends
    on real-tool, so step past any leading wrapper and VAR=VALUE assignments.
    """
    found: dict[str, set[str]] = {}
    array_re = re.compile(r"command:\s*\[(.*?)\]", re.S)
    literal_re = re.compile(r'^"([^"]*)"$')

    for path in sorted(qml_dir.rglob("*.qml")):
        text = path.read_text(encoding="utf-8", errors="replace")
        for match in array_re.finditer(text):
            for element in split_elements(match.group(1)):
                literal = literal_re.match(element)
                if not literal:
                    # A computed element. If it begins with `"VAR=` it is an
                    # environment assignment for `env`; otherwise the program
                    # name is decided at runtime and cannot be resolved here.
                    if re.match(r'^"[A-Za-z_][A-Za-z0-9_]*=', element):
                        continue
                    break
                tok = literal.group(1)
                base = os.path.basename(tok)
                if "=" in tok or tok.startswith("-"):
                    continue
                if base in SHELL_WRAPPERS:
                    # `sh -c "..."` hides its payload in a string we do not
                    # parse; stop rather than guess at a pipeline.
                    if base in ("sh", "bash"):
                        break
                    continue
                found.setdefault(base, set()).add(str(path.relative_to(REPO)))
                break
    return found


def scan_python_imports(qml_dir: Path) -> list[str]:
    """Unguarded module-level imports in the shell's Python helpers.

    calendar-io.py and help-io.py used to import nyxus_agenda and
    nyxus_help_content from /opt/nyxus — a tree on the developer's machine
    that no part of this repository installs. Both raised ModuleNotFoundError
    before their first line of work on every other machine, so Calendar and
    Help were dead on arrival and only ever worked for the one person who
    could not see them fail.

    Only *module-level, unguarded* imports count, and that distinction is the
    whole point of parsing instead of grepping. `nyxus_agenda` reaches for
    `nyxus_appkit` and `store-io.py` for `nyxus_appstream`, but both sit inside
    `try: ... except Exception:` with a real fallback — that is a feature
    politely standing down, not a crash. A regex flagged them, and flagged the
    word "the" out of a docstring besides.

    A module counts as shipped if it is stdlib, sits beside the helper, or is
    importable from a genuinely installed package. Anything resolving only
    under /opt/nyxus is treated as absent, because the question this answers is
    what a stranger's machine has.
    """
    problems: list[str] = []
    stdlib = getattr(sys, "stdlib_module_names", frozenset())
    local = {p.stem for p in qml_dir.glob("*.py")}

    for path in sorted(qml_dir.glob("*.py")):
        try:
            tree = ast.parse(path.read_text(encoding="utf-8", errors="replace"))
        except SyntaxError as exc:
            problems.append(f"{path.relative_to(REPO)}: will not parse: {exc}")
            continue

        names: list[str] = []
        for node in tree.body:  # module level only — not inside def/try/if
            if isinstance(node, ast.Import):
                names += [a.name.split(".")[0] for a in node.names]
            elif isinstance(node, ast.ImportFrom) and node.level == 0 and node.module:
                names.append(node.module.split(".")[0])

        for name in names:
            if name in stdlib or name in local or name == "__future__":
                continue
            try:
                spec = importlib.util.find_spec(name)
            except (ImportError, ValueError, ModuleNotFoundError):
                spec = None
            origin = getattr(spec, "origin", None) or ""
            if spec is None:
                problems.append(
                    f"{path.relative_to(REPO)}: imports {name!r} at module level, "
                    f"which is not stdlib, not shipped beside it, and not installed")
            elif origin.startswith("/opt/nyxus"):
                problems.append(
                    f"{path.relative_to(REPO)}: imports {name!r} at module level, "
                    f"which resolves only under /opt/nyxus — absent on every other "
                    f"machine, so this helper crashes on import there")
    return problems


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--local", action="store_true",
                    help="also require every hard/base command on this machine's PATH")
    ap.add_argument("--list", action="store_true", help="print the manifest and exit")
    args = ap.parse_args()

    for required in (MANIFEST, PACKAGES, QML_DIR):
        if not required.exists():
            print(f"check-deps: missing {required}", file=sys.stderr)
            return 1

    entries = load_manifest(MANIFEST)
    packages = load_packages(PACKAGES)
    by_command = {e.command: e for e in entries}

    if args.list:
        width = max(len(e.command) for e in entries)
        for tier in ("hard", "base", "optional"):
            group = [e for e in entries if e.tier == tier]
            print(f"\n{tier} ({len(group)})")
            for e in group:
                print(f"  {e.command:<{width}}  {e.package:<22}  {e.note}")
        return 0

    failures: list[str] = []
    warnings: list[str] = []

    # 1. declared
    if "base" not in packages:
        failures.append("packages.x86_64 does not list `base`; the base-tier "
                        "commands have nothing guaranteeing them")
    for e in entries:
        if e.tier == "optional":
            continue
        if e.package == "base":
            continue
        if e.package not in packages:
            failures.append(f"{e.command}: needs {e.package}, which is not in "
                            f"packages.x86_64 (required-commands.txt:{e.line})")

    # 2. no drift
    for command, files in sorted(scan_qml(QML_DIR).items()):
        if command.startswith("nyxus-") or command.startswith("blast-"):
            continue  # build-iso.sh's spawned-command guard owns these
        if command not in by_command:
            where = ", ".join(sorted(files)[:3])
            failures.append(f"{command}: spawned by {where} but not declared in "
                            f"required-commands.txt")

    # 3. nothing imports out of /opt/nyxus
    failures.extend(scan_python_imports(QML_DIR))

    # 4. present
    if args.local:
        for e in entries:
            if e.tier == "optional":
                continue
            if shutil.which(e.command) is None:
                failures.append(f"{e.command}: not on PATH (provided by {e.package})")
        for e in entries:
            if e.tier == "optional" and shutil.which(e.command) is None:
                warnings.append(f"{e.command}: absent; {e.note}")

    for w in warnings:
        print(f"check-deps: note: {w}")

    if failures:
        print(f"\ncheck-deps: {len(failures)} problem(s):", file=sys.stderr)
        for f in failures:
            print(f"  - {f}", file=sys.stderr)
        return 1

    hard = sum(1 for e in entries if e.tier == "hard")
    base = sum(1 for e in entries if e.tier == "base")
    opt = sum(1 for e in entries if e.tier == "optional")
    print(f"check-deps: ok — {hard} hard, {base} base, {opt} optional "
          f"commands declared and packaged")
    return 0


if __name__ == "__main__":
    sys.exit(main())
