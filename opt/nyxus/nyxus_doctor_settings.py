#!/usr/bin/env python3
# ============================================
# NYXUS SUXYN — doctor, settings half
# Copyright (c) 2026 Joseph A. Sierengowski
# Released under the MIT licence (see LICENSE)
# NYX-J5W-2026-SIERENGOWSKI-LOCKED
# ============================================
"""nyxus_doctor_settings.py — which settings on THIS machine differ from what
the build ships, and which shipped features that makes switched off.

    nyxus-doctor --settings            grouped report, read-only
    nyxus-doctor --settings --json     machine-readable (Settings > System > Health)
    nyxus-doctor --settings --all      also list keys settings.json holds that
                                        Prefs.qml does not read (other Settings
                                        sections — out of scope, not a defect)
    nyxus-doctor --settings --home DIR read another account's store instead of
                                        yours ($HOME) — e.g. the preview HOME

WHY THIS EXISTS (TRK-3596)
---------------------------
The owner reported his bar swirls had vanished. A seat spent a whole night on
it — read the shader, built a nested harness, took captures, measured HSV over
the bar strip. The answer was one boolean: `"swirl_enabled": false` in his
settings store. Nothing in this build could answer "is this feature switched
off" directly; `nyxus-doctor` checked whether daemons were alive, and
`--drift` checks whether FILES match what ships. Neither one opens
`settings.json` and asks what it says. This module does exactly that,
and only that.

THE ONE RULE THAT MATTERS: DEFAULTS ARE DERIVED, NEVER HAND-WRITTEN
--------------------------------------------------------------------
There is no dict of defaults in this file. `shell/Prefs.qml`'s `JsonAdapter`
block is the single source of truth for what a fresh HOME gets — every
`property <type> <name>: <literal>;` line in it IS a default, by construction
(that block exists only to answer "what does the shell see when a key is
absent"). `parse_prefs_defaults()` below reads that file's TEXT at runtime and
extracts exactly those declarations. A hand-typed list would rot the day
someone changes a default in `Prefs.qml` and forgets a second file that says
the same thing — precisely the class of bug this repo has a standing rule
against (AGENTS.md: "a gate must COMPUTE what it asserts"). If `Prefs.qml`
cannot be found or parsed, this tool REFUSES to guess and says so — it does
not fall back to a remembered list.

WHAT COUNTS AS "A FEATURE SWITCHED OFF" VS "A CUSTOMISED VALUE"
-----------------------------------------------------------------
`SettingsStore.qml` removes a key from the file the moment it is set back to
its shipped default (`clearValue`/`clearValues`), and never writes a value
identical to the current default in the first place (`setValue` no-ops on
equality). So a key's mere PRESENCE in `settings.json` means a human, or
something acting for one, touched it on purpose — that is reported as
"touched" even where the value happens to still equal the default (the
shipped default can move after the key was written).

Within the touched set, three buckets, because a doctor that treats twenty
deliberate customisations as twenty alarms trains its reader to stop looking:

  OFF THAT SHIPS ON   a boolean (or a 0/1 "int used as a switch", this
                      codebase's own idiom — see Prefs.qml's `saver_on`
                      comment) whose shipped default is on/1 and whose stored
                      value is off/0. THE ACTIONABLE ROW — this is the shape
                      of bug TRK-3596 was.
  ON THAT SHIPS OFF   the same shape, reversed. Not a problem — somebody
                      opted into something the shipped experience omits — but
                      worth a human's eye if they did not expect it themselves.
  NON-DEFAULT VALUE   anything else that differs (a string, a number, a
                      differently-cased choice): pure information.

A key `settings.json` holds that Prefs.qml never declares is NOT a defect —
this store also belongs to the GTK control center's other sections (Network,
Accounts, mouse/keyboard, …) that the shell does not read at all. Those are
counted, and listed only under `--all`, so they cannot be mistaken for
findings.

WHAT THIS CANNOT TELL YOU
----------------------------
  * A key that differs from default is not proof anyone's EXPERIENCE is
    broken — `swirl_mode` off "paint" just picks a different lawful material.
    Only the on/off bucket claims an actionable finding; the rest is labelled
    information and stays that way even in `--json`.
  * This reads exactly one file. A feature can be dark for reasons this tool
    cannot see at all — a dead process, a missing package, a compositor
    binding — that is `nyxus-doctor`'s health checks and `--drift`'s job.
  * It does not know what "should" be on for THIS user — only what ships for
    a fresh HOME. A machine with twenty deliberate, happy customisations is
    exactly as "loud" here as one with two accidental ones; it is loud on the
    KEYS, not on a guess about whether the human meant it.
  * Nested settings deeper than one level (this build only has one: `power`)
    are not walked generically — if a future default grows a second level of
    nesting, this parses it flat and misses it; a `--json` `"unparsed"` count
    is not produced for that case because none exists to prove it against.
"""
from __future__ import annotations

import argparse
import io
import json
import os
import re
import sys
import time
from pathlib import Path

# WIP-675's rule: CPython drops __pycache__ beside the source it imports,
# airootfs/ is copied wholesale into the image, and verify-profile 13q33
# fails on stray bytecode. Set before anything of ours could be imported.
sys.dont_write_bytecode = True

HOME = Path(os.environ.get("HOME") or Path.home())

GREEN, YELLOW, RED, BOLD, DIM, RESET = ("\033[1;32m", "\033[1;33m", "\033[1;31m",
                                        "\033[1m", "\033[2m", "\033[0m")

results: list[dict] = []


def add(level: str, name: str, detail: str = "", extra: list[str] | None = None) -> None:
    results.append({"level": level, "name": name, "detail": detail, "extra": extra or []})


# ── locating the ground truth ───────────────────────────────────────────
def find_repo() -> Path | None:
    """The build tree, or None. Mirrors nyxus_doctor_drift.py's find_repo —
    duplicated rather than imported, the same way that module duplicates
    HOME/colours/add() from nyxus_doctor.py: each sibling stays runnable on
    its own, out of either twin directory, with no import between them."""
    env = os.environ.get("NYXUS_REPO")
    cands: list[Path] = [Path(env)] if env else []
    here = Path(os.path.realpath(__file__)).resolve()
    cands += list(here.parents)
    cands += [HOME / "Nyxus-Suxyn"]
    for c in cands:
        try:
            if (c / "shell" / "Prefs.qml").is_file() and (c / ".git").exists():
                return c
        except OSError:
            continue
    return None


# ── parsing shell/Prefs.qml's JsonAdapter for its declared defaults ──────
_UNPARSEABLE = object()
# QML property declarations here have NO trailing semicolon (this file's
# style is ASI, like the JS it sits beside) — the `;?` must stay optional.
_PROP_RE = re.compile(r'property\s+(\w+)\s+(\w+)\s*:\s*(.+?);?\s*$')
_NESTED_OPEN_RE = re.compile(r'property\s+JsonObject\s+(\w+)\s*:\s*JsonObject\s*\{\s*$')


def _strip_line_comment(line: str) -> str:
    # Naive `//` strip — correct for this file: every JsonAdapter default is
    # a literal on one line, none of them contain "//" inside a string.
    idx = line.find("//")
    return line[:idx] if idx >= 0 else line


def _coerce_qml_literal(raw: str):
    raw = raw.strip()
    if raw == "true":
        return True
    if raw == "false":
        return False
    if re.fullmatch(r'"[^"]*"', raw):
        return raw[1:-1]
    if re.fullmatch(r'-?\d+', raw):
        return int(raw)
    if re.fullmatch(r'-?\d+\.\d+', raw):
        return float(raw)
    return _UNPARSEABLE


def _parse_adapter_body(lines: list[str], prefix: str = "") -> dict:
    out = {}
    i = 0
    while i < len(lines):
        line = _strip_line_comment(lines[i]).strip()
        if not line:
            i += 1
            continue
        nested = _NESTED_OPEN_RE.match(line)
        if nested:
            name = nested.group(1)
            depth = 1
            j = i + 1
            sub: list[str] = []
            while j < len(lines) and depth > 0:
                raw_line = _strip_line_comment(lines[j])
                depth += raw_line.count("{") - raw_line.count("}")
                if depth > 0:
                    sub.append(raw_line)
                j += 1
            out.update(_parse_adapter_body(sub, prefix + name + "."))
            i = j
            continue
        m = _PROP_RE.match(line)
        if m:
            typ, name, default_raw = m.group(1), m.group(2), m.group(3).strip()
            if typ == "JsonObject":
                i += 1
                continue  # single-line JsonObject default, none exist today
            val = _coerce_qml_literal(default_raw)
            if val is not _UNPARSEABLE:
                out[prefix + name] = {"type": typ, "default": val, "raw": default_raw}
        i += 1
    return out


def parse_prefs_defaults(prefs_path: Path) -> dict:
    """Read shell/Prefs.qml's JsonAdapter block and return
    {dotted_key: {"type": qml_type, "default": python_value, "raw": literal_text}}
    — every entry pulled from the file's own text, not stated here."""
    text = prefs_path.read_text(encoding="utf-8")
    m = re.search(r'JsonAdapter\s*\{', text)
    if not m:
        return {}
    depth = 1
    i = m.end()
    while i < len(text) and depth > 0:
        if text[i] == "{":
            depth += 1
        elif text[i] == "}":
            depth -= 1
        i += 1
    block = text[m.end():i - 1]
    return _parse_adapter_body(block.splitlines())


# ── reading the store, and walking a dotted key into it ──────────────────
def load_store(path: Path):
    """(doc, error). doc is {} if the file does not exist — that is a fresh
    HOME, not a defect. error is set only for a file that exists and does not
    parse, and the caller must not treat {} as "matches defaults" in that case."""
    if not path.is_file():
        return {}, None
    try:
        return json.loads(path.read_text(encoding="utf-8")), None
    except Exception as e:
        return {}, str(e)


def get_dotted(doc: dict, dotted_key: str):
    node = doc
    for part in dotted_key.split("."):
        if not isinstance(node, dict) or part not in node:
            return None, False
        node = node[part]
    return node, True


def is_boolish(v) -> bool:
    return isinstance(v, bool) or (isinstance(v, int) and v in (0, 1))


def as_bool(v) -> bool:
    return bool(v) if isinstance(v, bool) else v == 1


def values_equal(a, b) -> bool:
    if isinstance(a, bool) or isinstance(b, bool):
        return bool(a) is bool(b) if (isinstance(a, bool) and isinstance(b, bool)) else a is b
    if isinstance(a, (int, float)) and isinstance(b, (int, float)):
        return float(a) == float(b)
    return a == b


def top_level_key(dotted: str) -> str:
    return dotted.split(".", 1)[0]


# ── the check itself ──────────────────────────────────────────────────────
def check_settings(defaults: dict, doc: dict, store_path: Path, store_err: str | None,
                    show_all: bool) -> None:
    if store_err:
        add("fail", "settings.json", f"{store_path} exists and is not valid JSON: {store_err}")
        return

    off_that_ships_on: list[tuple[str, dict, object]] = []
    on_that_ships_off: list[tuple[str, dict, object]] = []
    nondefault: list[tuple[str, dict, object]] = []
    touched = 0
    untouched = 0

    for key, meta in sorted(defaults.items()):
        val, present = get_dotted(doc, key)
        if not present:
            untouched += 1
            continue
        touched += 1
        if values_equal(val, meta["default"]):
            continue  # present but matches — a stale write, not a finding
        if is_boolish(meta["default"]) and is_boolish(val):
            if as_bool(meta["default"]) and not as_bool(val):
                off_that_ships_on.append((key, meta, val))
            elif not as_bool(meta["default"]) and as_bool(val):
                on_that_ships_off.append((key, meta, val))
            else:
                nondefault.append((key, meta, val))
        else:
            nondefault.append((key, meta, val))

    add("ok" if not off_that_ships_on else "info", "store-path", str(store_path))
    add("ok", "defaults-source", f"{len(defaults)} keys derived from shell/Prefs.qml's JsonAdapter")
    add("ok" if untouched or touched else "ok", "touched",
        f"{touched} of {len(defaults)} shipped keys are PRESENT in the store "
        f"(affirmatively set at some point) — {untouched} never touched, pure default")

    for key, meta, val in off_that_ships_on:
        add("warn", key,
            f"OFF, ships ON — default {meta['raw']}, stored {json.dumps(val)} in {store_path}",
            extra=[f"a shipped feature is switched off on this machine"])

    for key, meta, val in on_that_ships_off:
        add("info", key,
            f"ON, ships OFF — default {meta['raw']}, stored {json.dumps(val)} in {store_path}")

    for key, meta, val in nondefault:
        add("info", key,
            f"non-default value — default {meta['raw']}, stored {json.dumps(val)} in {store_path}")

    if show_all:
        modeled = set(defaults.keys())
        unmodeled_top = set()
        for k, v in doc.items():
            if k in ("schema_version",):
                continue
            if k in modeled:
                continue
            if any(top_level_key(mk) == k for mk in modeled):
                # a nested key like "power" is modeled at a dotted depth —
                # not unmodeled just because the bare top-level name is not.
                continue
            unmodeled_top.add(k)
        if unmodeled_top:
            add("skip", "not-modeled",
                f"{len(unmodeled_top)} top-level keys in {store_path} that shell/Prefs.qml "
                "does not read — other Settings sections (Network, Accounts, mouse/keyboard, "
                "…), out of scope for this check, not a defect",
                extra=sorted(unmodeled_top))
    else:
        modeled = set(defaults.keys())
        unmodeled_count = sum(
            1 for k in doc if k != "schema_version" and k not in modeled
            and not any(top_level_key(mk) == k for mk in modeled)
        )
        if unmodeled_count:
            add("skip", "not-modeled",
                f"{unmodeled_count} keys in {store_path} outside shell/Prefs.qml's scope "
                "(pass --all to list them)")


# ── rendering — same shape as nyxus_doctor_drift.py ───────────────────────
def summary() -> dict:
    return {"ok": sum(1 for r in results if r["level"] == "ok"),
            "warn": sum(1 for r in results if r["level"] == "warn"),
            "info": sum(1 for r in results if r["level"] == "info"),
            "skip": sum(1 for r in results if r["level"] == "skip"),
            "fail": sum(1 for r in results if r["level"] == "fail")}


def as_json() -> dict:
    s = summary()
    return {"generated": time.strftime("%Y-%m-%dT%H:%M:%S"), "host": os.uname().nodename,
            "summary": s, "exit": 1 if (s["warn"] or s["fail"]) else 0, "checks": results}


def as_text(color: bool) -> str:
    def c(s, code):
        return f"{code}{s}{RESET}" if color else s
    buf = io.StringIO()
    w = buf.write
    w("\n" + c("  NYXUS DOCTOR · SETTINGS — what differs from shipped defaults, "
               "and what that switches off", BOLD) + "\n\n")
    for r in results:
        mark = {"ok": c("OK  ", GREEN), "warn": c("WARN", YELLOW),
                "info": c("info", DIM), "skip": c("skip", DIM)}.get(r["level"], c("FAIL", RED))
        w(f"  {mark}  {r['name']:<24} {r['detail']}\n")
        for x in r.get("extra") or []:
            w(f"        {x}\n")
    s = summary()
    w("\n  " + c(f"{s['warn']} feature(s) switched OFF that ship ON", YELLOW if s["warn"] else DIM)
      + "   " + c(f"{s['info']} informational difference(s)", DIM)
      + "   " + c(f"{s['skip']} out-of-scope note(s)", DIM) + "\n")
    if s["fail"]:
        w(c("  the settings store could not be read — see the FAIL row above.\n", RED))
    elif s["warn"]:
        w(c("  this is the actionable class: a shipped feature is off on this machine.\n", YELLOW))
    else:
        w(c("  nothing this machine has customised turns a shipped feature off.\n", GREEN))
    w("\n")
    return buf.getvalue()


def run(argv=None) -> int:
    ap = argparse.ArgumentParser(
        prog="nyxus-doctor --settings",
        description="which settings differ from shipped defaults, and which features that switches off")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--all", action="store_true",
                    help="also list keys the store holds that Prefs.qml does not read")
    ap.add_argument("--home", metavar="DIR",
                    help="read this HOME's store instead of yours ($HOME)")
    ap.add_argument("--no-color", action="store_true")
    a = ap.parse_args(argv)

    global HOME
    if a.home:
        HOME = Path(a.home).expanduser()
        if not HOME.is_dir():
            print(f"nyxus-doctor --settings: {HOME} is not a directory", file=sys.stderr)
            return 2

    store_path = HOME / ".config" / "nyxus" / "settings.json"

    repo = find_repo()
    if repo is None:
        add("fail", "defaults-source",
            "no build tree found — refusing to guess Prefs.qml's defaults from memory "
            "(set NYXUS_REPO=/path/to/Nyxus-Suxyn)")
        if a.json:
            print(json.dumps(as_json(), indent=2))
        else:
            print(as_text(not a.no_color and sys.stdout.isatty()), end="")
        return 2

    prefs_path = repo / "shell" / "Prefs.qml"
    try:
        defaults = parse_prefs_defaults(prefs_path)
    except Exception as e:
        add("fail", "defaults-source", f"could not parse {prefs_path}: {e}")
        if a.json:
            print(json.dumps(as_json(), indent=2))
        else:
            print(as_text(not a.no_color and sys.stdout.isatty()), end="")
        return 2
    if not defaults:
        add("fail", "defaults-source", f"parsed {prefs_path} but found no JsonAdapter properties "
                                        "— the file's shape changed; this parser needs updating, "
                                        "not a hand-written list")
        if a.json:
            print(json.dumps(as_json(), indent=2))
        else:
            print(as_text(not a.no_color and sys.stdout.isatty()), end="")
        return 2

    doc, err = load_store(store_path)
    check_settings(defaults, doc, store_path, err, a.all)

    if a.json:
        print(json.dumps(as_json(), indent=2))
    else:
        print(as_text(not a.no_color and sys.stdout.isatty()), end="")
    s = summary()
    return 1 if (s["warn"] or s["fail"]) else 0


if __name__ == "__main__":
    sys.exit(run())
