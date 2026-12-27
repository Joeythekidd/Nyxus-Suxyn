#!/usr/bin/env python3
"""settings-io.py — the read/write helper behind four Settings pages.

TRK-4300 ("a normal user never needs a terminal"). One file, several verbs,
JSON on stdout, the same shape as the other *-io.py helpers next to it:

    defaults-list                 Apps ▸ default app per role, every MIME type
    defaults-set ROLE APP.desktop   …set ALL types the app declares in the role
    startup-list                  Startup apps: XDG autostart + Hyprland exec-once
    startup-set NAME.desktop on|off   user override in ~/.config/autostart
    startup-apps                  installed apps that could start at login
    startup-add NAME.desktop      copy an installed app's .desktop into autostart
    fonts-list                    fonts installed for this user only
    fonts-install FILE...         copy .ttf/.otf/.ttc/.otc into ~/.local/share/fonts
    fonts-pick-install            open the shell's own file chooser, then install
    fonts-trash FILE              move one user font to the Trash (gio trash)
    pacman-history [N]            the last N pacman transactions from pacman.log
    snapshots-list                root snapshots from /.snapshots/*/info.xml
    drives-list                   labelled drives that are not the system disk
    browse DIR                    open DIR in the shell's Files window
    disks-list                    every disk + partition, removable/system, format eligibility
    disk-mount|disk-unmount DEV   udisksctl, never asks for a password
    disk-eject DISK               unmount everything on it, then power it off
    disk-format-plan DISK         what a format would erase, or why it is refused
    disk-format DISK FS LABEL CONFIRM   FAT32/exFAT/ext4, removable drives only
    binds-list                    live Hyprland binds (0.56 or 0.57) + the user's own
    binds-save < JSON             write the user's binds (json + .conf + .lua), apply live
    binds-apply                   put back user binds the running compositor lacks

Rules this file keeps:
  · Never writes outside the user's home. (Drives: the privileged part is
    udisks2's, always with no-user-interaction, so polkit can refuse but
    can never pop a password dialog.) /etc/xdg/autostart is read, never
    edited — a system entry is switched by a user override of the same name,
    which is what the XDG autostart spec says overrides it.
  · Never deletes. A user file it is about to rewrite is copied first to
    ~/.local/state/nyxus/autostart-backup/; a font is moved to the Trash,
    not unlinked.
  · Every write is read back before it is reported as done.
"""
from __future__ import annotations

import glob
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import nyxus_safe as _safe  # noqa: E402  (a file that can not be read is never written over)

HOME = Path(os.environ.get("HOME") or str(Path.home()))
XDG_CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or (HOME / ".config"))
XDG_DATA = Path(os.environ.get("XDG_DATA_HOME") or (HOME / ".local" / "share"))
DESKTOP = (os.environ.get("XDG_CURRENT_DESKTOP") or "Hyprland").split(":")[0] or "Hyprland"


def out(obj) -> None:
    json.dump(obj, sys.stdout)
    sys.stdout.write("\n")


def run(argv, timeout=20, stdin=None):
    try:
        r = subprocess.run(argv, capture_output=True, text=True, timeout=timeout,
                           stdin=subprocess.DEVNULL if stdin is None else stdin)
        return r.returncode, (r.stdout or ""), (r.stderr or "")
    except FileNotFoundError:
        return 127, "", "%s: not found" % argv[0]
    except subprocess.TimeoutExpired:
        return 124, "", "timed out"
    except Exception as e:  # pragma: no cover
        return 1, "", str(e)


# ── .desktop files ────────────────────────────────────────────────────────

def read_entry(path) -> dict:
    """Unlocalised keys of the [Desktop Entry] group. Empty dict if unreadable."""
    try:
        text = Path(path).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return {}
    d, ingroup = {}, False
    for raw in text.splitlines():
        ln = raw.strip()
        if ln.startswith("[") and ln.endswith("]"):
            ingroup = ln == "[Desktop Entry]"
            continue
        if not ingroup or not ln or ln.startswith("#") or "=" not in ln:
            continue
        k, v = ln.split("=", 1)
        k = k.strip()
        if "[" in k:
            continue
        d.setdefault(k, v.strip())
    return d


def is_true(v) -> bool:
    return str(v or "").strip().lower() == "true"


def split_list(v) -> list:
    return [p.strip() for p in str(v or "").split(";") if p.strip()]


def app_dirs() -> list:
    dirs = [XDG_DATA / "applications"]
    for d in (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":"):
        if d:
            dirs.append(Path(d) / "applications")
    dirs += [XDG_DATA / "flatpak/exports/share/applications",
             Path("/var/lib/flatpak/exports/share/applications")]
    seen, outl = set(), []
    for d in dirs:
        if str(d) not in seen:
            seen.add(str(d))
            outl.append(d)
    return outl


def installed_apps() -> dict:
    """basename -> (path, entry). The user's copy wins over the system's."""
    apps = {}
    for d in app_dirs():
        if not d.is_dir():
            continue
        for p in sorted(d.glob("*.desktop")):
            if p.name in apps:
                continue
            e = read_entry(p)
            if e:
                apps[p.name] = (p, e)
    return apps


def which_exec(name: str) -> bool:
    if not name:
        return True
    if os.path.isabs(name):
        return os.access(name, os.X_OK)
    return shutil.which(name) is not None


# ── defaults ─────────────────────────────────────────────────────────────
# A role is a FAMILY of MIME types. `prefix` takes every type the chosen app
# declares under it; `types` is an explicit list; `exclude` keeps types that
# belong to another role out (text/html is the browser's, not the editor's).

ROLES = [
    {"id": "browser", "title": "Web browser", "mime": "x-scheme-handler/https",
     "types": ["x-scheme-handler/http", "x-scheme-handler/https", "text/html",
               "application/xhtml+xml", "x-scheme-handler/about",
               "x-scheme-handler/unknown"]},
    {"id": "mail", "title": "Email", "mime": "x-scheme-handler/mailto",
     "types": ["x-scheme-handler/mailto", "message/rfc822",
               "application/x-extension-eml"]},
    {"id": "files", "title": "Files", "mime": "inode/directory",
     "types": ["inode/directory"]},
    # Q-011: the terminal has no file type; freedesktop (and KDE/GNOME) keep the
    # chosen one under x-scheme-handler/terminal. Offered apps are the ones
    # whose desktop entry says Categories=TerminalEmulator. Super+Return,
    # "Open terminal here" and the taskbar pin read it through nyxus-default-app.
    {"id": "terminal", "title": "Terminal", "mime": "x-scheme-handler/terminal",
     "types": ["x-scheme-handler/terminal"], "category": "TerminalEmulator"},
    {"id": "photos", "title": "Photos", "mime": "image/jpeg", "prefix": "image/"},
    {"id": "video", "title": "Video", "mime": "video/mp4", "prefix": "video/"},
    {"id": "music", "title": "Music", "mime": "audio/mpeg", "prefix": "audio/"},
    {"id": "pdf", "title": "PDF", "mime": "application/pdf",
     "types": ["application/pdf", "application/x-pdf"]},
    {"id": "text", "title": "Plain text", "mime": "text/plain", "prefix": "text/",
     "exclude": ["text/html", "text/calendar", "text/vcard", "text/x-vcard",
                 "text/directory"]},
]


def role_types(role: dict, declared: list) -> list:
    """The types in this role's family that an app declares (primary first)."""
    fam = []
    for t in declared:
        if t in role.get("exclude", []):
            continue
        if ("prefix" in role and t.startswith(role["prefix"])) or t in role.get("types", []):
            if t not in fam:
                fam.append(t)
    if role["mime"] in declared and role["mime"] in fam:
        fam.remove(role["mime"])
        fam.insert(0, role["mime"])
    return fam


def mimeapps_defaults() -> dict:
    """[Default Applications] from the user's mimeapps.list (first entry per type)."""
    res = {}
    paths = [XDG_CONFIG / ("%s-mimeapps.list" % DESKTOP.lower()), XDG_CONFIG / "mimeapps.list"]
    for d in (os.environ.get("XDG_CONFIG_DIRS") or "/etc/xdg").split(":"):
        if d:
            paths += [Path(d) / ("%s-mimeapps.list" % DESKTOP.lower()), Path(d) / "mimeapps.list"]
    paths.append(XDG_DATA / "applications" / "mimeapps.list")
    for d in (os.environ.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":"):
        if d:
            paths.append(Path(d) / "applications" / "mimeapps.list")
    for p in paths:
        try:
            text = p.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        ingroup = False
        for raw in text.splitlines():
            ln = raw.strip()
            if ln.startswith("["):
                ingroup = ln == "[Default Applications]"
                continue
            if ingroup and "=" in ln:
                k, v = ln.split("=", 1)
                first = split_list(v)[:1]
                if first and k.strip() not in res:
                    res[k.strip()] = first[0]
    return res


def xdg_query(mime: str) -> str:
    rc, so, _ = run(["xdg-mime", "query", "default", mime], timeout=5)
    return so.strip() if rc == 0 else ""


def exec_program(e: dict) -> str:
    """The program an entry starts: basename of the first Exec word (env/sh wrappers skipped)."""
    try:
        words = shlex.split(e.get("Exec") or "")
    except ValueError:
        words = (e.get("Exec") or "").split()
    words = [w for w in words if "=" not in w.split("/")[-1] or w.startswith("/")]
    if words and os.path.basename(words[0]) in ("env", "sh", "bash") and len(words) > 1:
        words = words[1:]
    return os.path.basename(words[0]) if words else ""


def group_value(ids: list, cur: str, label_ids: list) -> str:
    """The one desktop id a program's option stands for. The current default if it is in the
    group; else the shell's own entry (nyxus-*) first, then the one named like the program,
    so switching away and back restores exactly the original command."""
    if cur in ids:
        return cur
    own = sorted(n for n in ids if n.startswith("nyxus-"))
    return (own or sorted(label_ids or ids))[0]


def program_label(grp: list) -> str:
    """The real app name of a group of entries for one program: a specific Name beats a
    generic one ("Ghostty" over a distro's "Terminal")."""
    names = [e.get("Name") for _n, e in grp if e.get("Name")]
    for n in names:
        if n.lower() not in ("terminal", "terminal emulator"):
            return n
    return names[0] if names else grp[0][0].replace(".desktop", "")


def cmd_defaults_list(_args) -> int:
    if not shutil.which("xdg-mime"):
        out({"ok": False, "error": "xdg-mime is not installed", "roles": []})
        return 0
    apps = installed_apps()
    defaults = mimeapps_defaults()
    rows = []
    for role in ROLES:
        options = []
        cat_groups = {}   # category roles: ONE option per program (first Exec word)
        for name, (_p, e) in apps.items():
            if e.get("Type", "Application") != "Application":
                continue
            declared = split_list(e.get("MimeType"))
            cat = role.get("category")
            if cat:
                if cat not in split_list(e.get("Categories")):
                    continue
            elif role["mime"] not in declared:
                continue
            if is_true(e.get("NoDisplay")) or is_true(e.get("Hidden")):
                continue
            if cat:
                cat_groups.setdefault(exec_program(e), []).append((name, e))
                continue
            fam = role_types(role, declared)
            options.append({"value": name, "label": e.get("Name") or name[:-8],
                            "sub": "%d type%s" % (len(fam), "" if len(fam) == 1 else "s"),
                            "count": len(fam)})
        if role.get("category"):
            cur0 = xdg_query(role["mime"])
            for _prog, grp in cat_groups.items():
                ids = [n for n, _e in grp]
                lab = program_label(grp)
                pref = [n for n, e in grp if e.get("Name") == lab] or ids
                value = group_value(ids, cur0, pref)
                options.append({"value": value, "label": lab, "sub": "", "count": 0})
        options.sort(key=lambda o: o["label"].lower())
        cur = xdg_query(role["mime"])
        cur_label = ""
        cur_types = []
        if cur:
            entry = apps.get(cur, (None, {}))[1]
            cur_label = entry.get("Name") or cur.replace(".desktop", "")
            if role.get("category"):
                cur_label = next((o["label"] for o in options if o["value"] == cur), cur_label)
            cur_types = role_types(role, split_list(entry.get("MimeType")))
            if not any(o["value"] == cur for o in options):
                # A handler that hides itself from menus (NoDisplay) can still
                # be the default; show it rather than a raw file name.
                options.insert(0, {"value": cur, "label": cur_label + " (current)",
                                   "sub": "set now", "count": len(cur_types)})
        covered = sum(1 for t in cur_types if defaults.get(t) == cur)
        rows.append({"id": role["id"], "title": role["title"], "mime": role["mime"],
                     "current": cur, "currentLabel": cur_label,
                     "covered": covered, "total": len(cur_types),
                     "options": options})
    out({"ok": True, "roles": rows})
    return 0


def cmd_defaults_set(args) -> int:
    if len(args) != 2:
        out({"ok": False, "error": "usage: defaults-set ROLE APP.desktop"})
        return 2
    rid, desk = args
    role = next((r for r in ROLES if r["id"] == rid), None)
    if role is None or not re.match(r"^[A-Za-z0-9._@+-]+\.desktop$", desk):
        out({"ok": False, "error": "unknown role or app"})
        return 2
    if not shutil.which("xdg-mime"):
        out({"ok": False, "error": "xdg-mime is not installed"})
        return 1
    apps = installed_apps()
    if desk not in apps:
        out({"ok": False, "error": "%s is not installed" % desk})
        return 1
    types = role_types(role, split_list(apps[desk][1].get("MimeType")))
    if role["mime"] not in types:
        types.insert(0, role["mime"])
    if rid == "browser":
        for t in ("x-scheme-handler/http", "x-scheme-handler/https"):
            if t not in types:
                types.append(t)
    rc, _so, se = run(["xdg-mime", "default", desk] + types, timeout=30)
    if rid == "browser" and shutil.which("xdg-settings"):
        run(["xdg-settings", "set", "default-web-browser", desk], timeout=15)
    verified = [t for t in types if xdg_query(t) == desk]
    ok = rc == 0 and len(verified) == len(types)
    out({"ok": ok, "role": rid, "app": desk,
         "label": (program_label([(n, e) for n, (_p, e) in apps.items()
                                  if exec_program(e) == exec_program(apps[desk][1])])
                   if role.get("category") else (apps[desk][1].get("Name") or desk)),
         "types": types, "verified": len(verified), "total": len(types),
         "error": "" if ok else (se.strip() or "only %d of %d types took"
                                 % (len(verified), len(types)))})
    return 0 if ok else 1


# ── startup apps ─────────────────────────────────────────────────────────

USER_AUTOSTART = XDG_CONFIG / "autostart"
BACKUP_DIR = HOME / ".local" / "state" / "nyxus" / "autostart-backup"


def system_autostart_dirs() -> list:
    dirs = []
    for d in (os.environ.get("XDG_CONFIG_DIRS") or "/etc/xdg").split(":"):
        if d:
            dirs.append(Path(d) / "autostart")
    return dirs


def is_stub(e: dict) -> bool:
    """A 'mask' override: Exec is /bin/true or true, so it starts nothing."""
    ex = (e.get("Exec") or "").strip()
    return ex in ("/bin/true", "true", "/usr/bin/true")


def autostart_state(e: dict) -> dict:
    """What `dex --autostart --environment Hyprland` (the starter this
    desktop runs from hyprland.conf) will do with this entry."""
    only = split_list(e.get("OnlyShowIn"))
    notin = split_list(e.get("NotShowIn"))
    hidden = is_true(e.get("Hidden"))
    gnome_off = str(e.get("X-GNOME-Autostart-enabled", "")).strip().lower() == "false"
    excluded = (bool(only) and DESKTOP not in only) or (DESKTOP in notin)
    tryexec = e.get("TryExec", "")
    missing = bool(tryexec) and not which_exec(tryexec)
    return {"hidden": hidden, "gnomeOff": gnome_off, "excluded": excluded,
            "onlyShowIn": only, "notShowIn": notin, "missing": missing,
            "enabled": not hidden and not excluded and not missing}


def gather_autostart() -> dict:
    sys_entries = {}
    for d in system_autostart_dirs():
        if d.is_dir():
            for p in sorted(d.glob("*.desktop")):
                sys_entries.setdefault(p.name, p)
    user_entries = {}
    if USER_AUTOSTART.is_dir():
        for p in sorted(USER_AUTOSTART.glob("*.desktop")):
            user_entries[p.name] = p
    names = sorted(set(sys_entries) | set(user_entries))
    rows = []
    for n in names:
        up, sp = user_entries.get(n), sys_entries.get(n)
        ue = read_entry(up) if up else {}
        se = read_entry(sp) if sp else {}
        eff = ue if up else se
        st = autostart_state(eff)
        # A stub override's name/comment come from the real entry it masks.
        face = se if (up and sp and is_stub(ue)) else eff
        source = "user" if up and not sp else ("system" if sp and not up else "override")
        reason = ""
        if st["missing"]:
            reason = "Not installed (%s is missing)" % eff.get("TryExec")
        elif st["excluded"]:
            reason = ("Made for %s, not this desktop" % ", ".join(st["onlyShowIn"])
                      if st["onlyShowIn"] else "Set not to start on this desktop")
        elif up and is_stub(ue) and not sp:
            reason = "Starts nothing (a blank stand-in)"
        rows.append({
            "file": n, "name": face.get("Name") or n[:-8],
            "comment": face.get("Comment") or "",
            "icon": face.get("Icon") or "",
            "exec": eff.get("Exec") or "",
            "source": source, "switchable": reason == "",
            "reason": reason, **st,
        })
    rows.sort(key=lambda r: (not r["switchable"], r["name"].lower()))
    return rows


def hypr_conf() -> Path:
    return XDG_CONFIG / "hypr" / "hyprland.conf"


def _strip_comment(line: str) -> str:
    """Hyprland: '#' starts a comment, '##' is a literal '#'."""
    res, i = [], 0
    while i < len(line):
        c = line[i]
        if c == "#":
            if i + 1 < len(line) and line[i + 1] == "#":
                res.append("#")
                i += 2
                continue
            break
        res.append(c)
        i += 1
    return "".join(res).strip()


def _expand(path: str, base: Path) -> list:
    p = os.path.expandvars(os.path.expanduser(path.strip()))
    if not os.path.isabs(p):
        p = str(base / p)
    hits = sorted(glob.glob(p))
    return [Path(h) for h in hits if os.path.isfile(h)]


def hypr_exec_once() -> list:
    seen, found = set(), []

    def walk(path: Path, depth: int):
        if depth > 8 or str(path) in seen:
            return
        seen.add(str(path))
        try:
            lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            return
        for no, raw in enumerate(lines, 1):
            ln = _strip_comment(raw)
            if not ln or "=" not in ln:
                continue
            k, v = ln.split("=", 1)
            k = k.strip()
            if k == "source":
                for p in _expand(v, path.parent):
                    walk(p, depth + 1)
            elif k == "exec-once":
                cmd = v.strip()
                found.append({"command": cmd, "label": friendly(cmd),
                              "file": str(path).replace(str(HOME), "~"), "line": no})

    walk(hypr_conf(), 0)
    return found


SKIP_WORDS = {"sleep", "export", "unset", "[", "[[", "test", "for", "while", "until",
              "if", "fi", "done", "true", ":", "command", "case", "esac", "wait", "grep"}
WRAPPERS = {"exec", "env", "nyxus-wait-bootstrap", "nohup", "setsid", "uwsm", "app", "--"}


def friendly(cmd: str, depth: int = 0) -> str:
    """'sh -c "sleep 4; nyxus-sound login"' -> 'nyxus-sound'."""
    if depth > 3:
        return cmd[:40]
    try:
        toks = shlex.split(cmd)
    except ValueError:
        toks = cmd.split()
    while toks and (toks[0] in WRAPPERS or re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", toks[0])):
        toks = toks[1:]
    if not toks:
        return cmd[:40]
    if os.path.basename(toks[0]) in ("sh", "bash") and len(toks) >= 3 and toks[1] == "-c":
        for seg in re.split(r";|&&|\|\||\|", toks[2]):
            s = seg.strip().strip("()").strip()
            s = re.sub(r"^(do|then|else|exec)\s+", "", s)
            # p=$(command -v NAME): what the rest of the line starts as "$p". (Its last bracket is gone by now.)
            found = re.fullmatch(r"\w+=\$\(command -v ([\w.-]+)", s)
            if found:
                return found.group(1)
            first = s.split()[0] if s.split() else ""
            if not s or first in SKIP_WORDS or re.match(r'^[A-Za-z_][A-Za-z0-9_]*=|"?\$\w+"?$', first):
                continue
            return friendly(s, depth + 1)
        return "shell command"
    return os.path.basename(toks[0])


def cmd_startup_list(_args) -> int:
    hyprland_runs_dex = False
    hyp = hypr_exec_once()
    for h in hyp:
        if re.search(r"\bdex\b.*--autostart", h["command"]):
            hyprland_runs_dex = True
    out({"ok": True, "desktop": DESKTOP, "dex": hyprland_runs_dex,
         "dexInstalled": shutil.which("dex") is not None,
         "entries": gather_autostart(), "hypr": hyp,
         "hyprConf": str(hypr_conf()).replace(str(HOME), "~")})
    return 0


def _valid_name(n: str) -> bool:
    return bool(re.match(r"^[A-Za-z0-9._@+-]+\.desktop$", n)) and "/" not in n


def _backup(p: Path) -> None:
    if p.exists():
        BACKUP_DIR.mkdir(parents=True, exist_ok=True)
        stem = "%s.%s" % (p.name, time.strftime("%Y%m%d-%H%M%S"))
        dst, n = BACKUP_DIR / stem, 1
        while dst.exists():
            dst, n = BACKUP_DIR / ("%s-%d" % (stem, n)), n + 1
        shutil.copy2(p, dst)


def _set_keys(text: str, keys: dict) -> str:
    lines = text.splitlines()
    start = next((i for i, l in enumerate(lines) if l.strip() == "[Desktop Entry]"), None)
    if start is None:
        lines = ["[Desktop Entry]"] + lines
        start = 0
    end = next((i for i in range(start + 1, len(lines))
                if lines[i].strip().startswith("[")), len(lines))
    for k, v in keys.items():
        hit = None
        for i in range(start + 1, end):
            if re.match(r"^\s*%s\s*=" % re.escape(k), lines[i]):
                hit = i
                break
        if hit is None:
            lines.insert(end, "%s=%s" % (k, v))
            end += 1
        else:
            lines[hit] = "%s=%s" % (k, v)
    return "\n".join(lines) + "\n"


def _atomic_write(p: Path, text: str) -> None:
    p.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=".nyxus-", suffix=".tmp", dir=str(p.parent))
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(text)
        os.chmod(tmp, 0o600)
        os.replace(tmp, p)
    except OSError:
        os.unlink(tmp)
        raise


def cmd_startup_set(args) -> int:
    if len(args) != 2 or args[1] not in ("on", "off") or not _valid_name(args[0]):
        out({"ok": False, "error": "usage: startup-set NAME.desktop on|off"})
        return 2
    name, want = args[0], args[1] == "on"
    up = USER_AUTOSTART / name
    sp = next((d / name for d in system_autostart_dirs() if (d / name).is_file()), None)
    if not up.is_file() and sp is None:
        out({"ok": False, "error": "no autostart entry called %s" % name})
        return 1
    if up.is_file():
        ue = read_entry(up)
        if want and is_stub(ue) and sp is not None:
            # The user file is a blank stand-in masking the real entry. Turning
            # it on means starting the REAL program, so the override becomes a
            # copy of the system entry (the old file is backed up first).
            base = sp.read_text(encoding="utf-8", errors="replace")
        else:
            base = up.read_text(encoding="utf-8", errors="replace")
    else:
        base = sp.read_text(encoding="utf-8", errors="replace")
    keys = {"Hidden": "false" if want else "true",
            "X-GNOME-Autostart-enabled": "true" if want else "false"}
    new_text = _set_keys(base, keys)
    if want:
        fd, probe = tempfile.mkstemp(suffix=".desktop")
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            f.write(new_text)
        would = autostart_state(read_entry(probe))
        os.unlink(probe)
        if not would["enabled"]:
            out({"ok": False, "file": name, "enabled": False,
                 "error": "this entry cannot start on this desktop, so nothing was written"})
            return 1
    try:
        _backup(up)
        _atomic_write(up, new_text)
    except OSError as e:
        out({"ok": False, "error": str(e)})
        return 1
    st = autostart_state(read_entry(up))
    ok = st["enabled"] == want
    out({"ok": ok, "file": name, "enabled": st["enabled"], "written": str(up),
         "error": "" if ok else "the entry still reads as %s"
                  % ("off" if want else "on")})
    return 0 if ok else 1


def cmd_startup_apps(_args) -> int:
    have = {r["file"] for r in gather_autostart() if r["enabled"]}
    res = []
    for name, (p, e) in installed_apps().items():
        if e.get("Type", "Application") != "Application":
            continue
        if is_true(e.get("NoDisplay")) or is_true(e.get("Hidden")) or not e.get("Exec"):
            continue
        st = autostart_state(e)
        if st["excluded"] or st["missing"] or name in have:
            continue
        res.append({"value": name, "label": e.get("Name") or name[:-8],
                    "sub": (e.get("Comment") or "")[:80]})
    res.sort(key=lambda r: r["label"].lower())
    out({"ok": True, "apps": res})
    return 0


def cmd_startup_add(args) -> int:
    if len(args) != 1 or not _valid_name(args[0]):
        out({"ok": False, "error": "usage: startup-add NAME.desktop"})
        return 2
    name = args[0]
    apps = installed_apps()
    if name not in apps:
        out({"ok": False, "error": "%s is not an installed app" % name})
        return 1
    src = apps[name][0]
    dst = USER_AUTOSTART / name
    try:
        base = (dst if dst.is_file() and not is_stub(read_entry(dst)) else src)\
            .read_text(encoding="utf-8", errors="replace")
        _backup(dst)
        _atomic_write(dst, _set_keys(base, {"Hidden": "false",
                                           "X-GNOME-Autostart-enabled": "true"}))
    except OSError as e:
        out({"ok": False, "error": str(e)})
        return 1
    st = autostart_state(read_entry(dst))
    out({"ok": st["enabled"], "file": name, "enabled": st["enabled"],
         "label": apps[name][1].get("Name") or name,
         "error": "" if st["enabled"] else "copied, but it would not start here"})
    return 0 if st["enabled"] else 1


# ── fonts ────────────────────────────────────────────────────────────────

FONT_EXT = (".ttf", ".otf", ".ttc", ".otc")
USER_FONT_DIRS = [XDG_DATA / "fonts", HOME / ".fonts"]


def font_family(path) -> tuple:
    rc, so, _ = run(["fc-scan", "--format", "%{family[0]}\t%{style[0]}\n", str(path)], timeout=10)
    if rc != 0 or not so.strip():
        return ("", "")
    first = so.strip().splitlines()[0].split("\t")
    return (first[0].strip(), first[1].strip() if len(first) > 1 else "")


def cmd_fonts_list(_args) -> int:
    fonts = []
    for d in USER_FONT_DIRS:
        if not d.is_dir():
            continue
        for p in sorted(d.rglob("*")):
            if p.is_file() and p.suffix.lower() in FONT_EXT:
                fam, style = font_family(p)
                fonts.append({"path": str(p), "file": p.name,
                              "family": fam or p.stem, "style": style,
                              "dir": str(d).replace(str(HOME), "~")})
    out({"ok": True, "fcScan": shutil.which("fc-scan") is not None,
         "fcCache": shutil.which("fc-cache") is not None,
         "gio": shutil.which("gio") is not None,
         "target": str(USER_FONT_DIRS[0]).replace(str(HOME), "~"), "fonts": fonts})
    return 0


def _fc_cache() -> tuple:
    return run(["fc-cache", "-f", str(USER_FONT_DIRS[0])], timeout=120)


def install_fonts(paths: list) -> dict:
    dest = USER_FONT_DIRS[0]
    installed, skipped = [], []
    for raw in paths:
        p = Path(raw)
        if not p.is_file():
            skipped.append({"file": p.name, "why": "not found"})
            continue
        if p.suffix.lower() not in FONT_EXT:
            skipped.append({"file": p.name, "why": "not a .ttf/.otf/.ttc/.otc file"})
            continue
        fam, style = font_family(p)
        if not fam:
            skipped.append({"file": p.name, "why": "fontconfig cannot read it as a font"})
            continue
        try:
            dest.mkdir(parents=True, exist_ok=True)
            target = dest / p.name
            if target.exists():
                skipped.append({"file": p.name, "why": "already installed"})
                continue
            shutil.copy2(p, target)
            installed.append({"file": p.name, "family": fam, "style": style,
                              "path": str(target)})
        except OSError as e:
            skipped.append({"file": p.name, "why": str(e)})
    cache_rc = None
    if installed:
        cache_rc, _so, _se = _fc_cache()
    # Read back: fontconfig must now list each installed file.
    rc, so, _ = run(["fc-list", "--format", "%{file}\n"], timeout=30)
    listed = set(so.splitlines()) if rc == 0 else set()
    for f in installed:
        f["listed"] = f["path"] in listed
    ok = bool(installed) and all(f["listed"] for f in installed)
    return {"ok": ok, "installed": installed, "skipped": skipped,
            "cache": cache_rc, "error": "" if ok or not installed
            else "copied, but fontconfig does not list it yet"}


def cmd_fonts_install(args) -> int:
    if not args:
        out({"ok": False, "error": "no files given", "installed": [], "skipped": []})
        return 2
    res = install_fonts(args)
    out(res)
    return 0 if res["ok"] else 1


def files_ipc(args: list) -> tuple:
    """`qs ipc call files …` on the running shell. If Files is not loaded yet,
    wake it the way nyxus-portal-filechooser does and try once more."""
    rc, so, se = run(["qs", "ipc", "call", "files"] + args, timeout=10)
    if rc != 0 or "Target not found" in so + se:
        run(["qs", "ipc", "call", "nyxus", "files"], timeout=5)
        time.sleep(0.4)
        rc, so, se = run(["qs", "ipc", "call", "files"] + args, timeout=10)
    for _ in range(6):   # Files still compiling just after login: ask again, 6 x 0.5 s
        if so.startswith("pick") or "not found" not in (so + se).lower():
            break
        time.sleep(0.5)
        rc, so, se = run(["qs", "ipc", "call", "files"] + args, timeout=10)
    return rc, so, se


def cmd_browse(args) -> int:
    """Open a folder (a read-only snapshot) in the shell's Files window."""
    if len(args) != 1 or not os.path.isdir(args[0]):
        out({"ok": False, "error": "no such folder"})
        return 1
    if not shutil.which("qs"):
        out({"ok": False, "error": "the Files app is not reachable"})
        return 1
    rc, so, se = files_ipc(["at", args[0]])
    ok = rc == 0 and "Target not found" not in so + se
    out({"ok": ok, "error": "" if ok else (se.strip() or "Files did not answer")})
    return 0 if ok else 1


def cmd_fonts_pick_install(_args) -> int:
    """Open Files in pick mode (the same IPC nyxus-portal-filechooser uses),
    wait for the choice, then install it. Cancel is not an error."""
    if not shutil.which("qs"):
        out({"ok": False, "error": "the file chooser is not available", "installed": [],
             "skipped": []})
        return 1
    tmpdir = Path(tempfile.mkdtemp(prefix="nyxus-fontpick-"))
    res_file = tmpdir / "result"
    start = str(HOME / "Downloads") if (HOME / "Downloads").is_dir() else str(HOME)
    try:
        rc, so, se = files_ipc(["pick", str(res_file), start, "1"])
        if rc != 0 or "pick" not in so:
            out({"ok": False, "error": "the file chooser did not open", "installed": [],
                 "skipped": []})
            return 1
        deadline = time.time() + 600
        while time.time() < deadline:
            time.sleep(0.25)
            if res_file.is_file() and res_file.stat().st_size > 0:
                break
        else:
            out({"ok": False, "cancelled": True, "error": "", "installed": [], "skipped": []})
            return 0
        text = res_file.read_text(encoding="utf-8", errors="replace").strip()
    finally:
        try:
            if res_file.exists():
                res_file.unlink()
            tmpdir.rmdir()
        except OSError:
            pass
    if text == "__CANCEL__" or not text:
        out({"ok": False, "cancelled": True, "error": "", "installed": [], "skipped": []})
        return 0
    res = install_fonts([ln.strip() for ln in text.splitlines() if ln.strip()])
    out(res)
    return 0 if res["ok"] else 1


def cmd_fonts_trash(args) -> int:
    if len(args) != 1:
        out({"ok": False, "error": "usage: fonts-trash FILE"})
        return 2
    p = Path(args[0]).resolve()
    inside = any(str(p).startswith(str(d.resolve()) + os.sep) for d in USER_FONT_DIRS if d.exists())
    if not inside or p.suffix.lower() not in FONT_EXT or not p.is_file():
        out({"ok": False, "error": "only fonts you installed yourself can be removed here"})
        return 1
    if not shutil.which("gio"):
        out({"ok": False, "error": "gio is not installed, so nothing can go to the Trash"})
        return 1
    rc, _so, se = run(["gio", "trash", str(p)], timeout=30)
    if rc != 0 or p.exists():
        out({"ok": False, "error": se.strip() or "the file is still there"})
        return 1
    _fc_cache()
    out({"ok": True, "file": p.name})
    return 0


# ── pacman history ───────────────────────────────────────────────────────

LOG_RE = re.compile(r"^\[([^\]]+)\] \[ALPM\] (.*)$")
ACT_RE = re.compile(r"^(upgraded|installed|removed|downgraded|reinstalled) (\S+) \((.*)\)$")


def cmd_pacman_history(args) -> int:
    n = 30
    if args and args[0].isdigit():
        n = max(1, min(200, int(args[0])))
    path = Path(os.environ.get("NYXUS_PACMAN_LOG") or "/var/log/pacman.log")
    try:
        # The log is append-only and can be large; the tail is enough.
        size = path.stat().st_size
        with path.open("rb") as f:
            f.seek(max(0, size - 4 * 1024 * 1024))
            text = f.read().decode("utf-8", errors="replace")
    except OSError as e:
        out({"ok": False, "error": "cannot read %s: %s" % (path, e.strerror), "transactions": []})
        return 0
    txs, cur = [], None
    for raw in text.splitlines():
        m = LOG_RE.match(raw)
        if not m:
            continue
        when, msg = m.group(1), m.group(2)
        if msg == "transaction started":
            cur = {"when": when, "upgraded": [], "installed": [], "removed": [],
                   "downgraded": [], "reinstalled": [], "complete": False}
            continue
        if cur is None:
            continue
        if msg in ("transaction completed", "transaction failed", "transaction interrupted"):
            cur["complete"] = msg == "transaction completed"
            cur["status"] = msg.split(" ", 1)[1]
            txs.append(cur)
            cur = None
            continue
        a = ACT_RE.match(msg)
        if a:
            cur[a.group(1)].append({"name": a.group(2), "versions": a.group(3)})
    if cur is not None and any(cur[k] for k in ("upgraded", "installed", "removed",
                                                 "downgraded", "reinstalled")):
        cur["status"] = "unfinished"
        txs.append(cur)
    txs = [t for t in txs if any(t[k] for k in ("upgraded", "installed", "removed",
                                                 "downgraded", "reinstalled"))]
    txs = txs[-n:][::-1]
    out({"ok": True, "log": str(path), "transactions": txs})
    return 0


# ── system snapshots (read straight from /.snapshots) ────────────────────
# snapper refuses `list` to anyone outside ALLOW_USERS, but the root
# config's /.snapshots/N/info.xml files are world-readable on this layout,
# so the list needs no password. Dates in info.xml are UTC; shown local.

def _xml_field(text: str, tag: str) -> str:
    m = re.search(r"<%s>(.*?)</%s>" % (tag, tag), text, re.S)
    if not m:
        return ""
    v = m.group(1).strip()
    return (v.replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", '"')
             .replace("&apos;", "'").replace("&amp;", "&"))


def cmd_snapshots_list(_args) -> int:
    from datetime import datetime, timezone
    root = Path(os.environ.get("NYXUS_SNAP_DIR") or "/.snapshots")
    grub_cfg = Path("/boot/grub/grub-btrfs.cfg")
    try:
        grub_text = grub_cfg.read_text(encoding="utf-8", errors="replace")
    except OSError:
        grub_text = ""
    snaps = []
    try:
        names = os.listdir(root)
    except OSError as e:
        out({"ok": False, "readable": False, "error": e.strerror or str(e), "snapshots": []})
        return 0
    for n in names:
        if not n.isdigit():
            continue
        info = root / n / "info.xml"
        try:
            text = info.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        raw = _xml_field(text, "date")
        local = raw
        try:
            dt = datetime.strptime(raw, "%Y-%m-%d %H:%M:%S").replace(tzinfo=timezone.utc)
            local = dt.astimezone().strftime("%Y-%m-%d %H:%M")
        except ValueError:
            pass
        pre = _xml_field(text, "pre_num")
        snaps.append({
            "num": int(n), "type": _xml_field(text, "type") or "single",
            "date": local, "description": _xml_field(text, "description"),
            "cleanup": _xml_field(text, "cleanup"),
            "important": "important=yes" in _xml_field(text, "userdata"),
            "pre": int(pre) if pre.isdigit() else 0,
            "path": str(root / n / "snapshot"),
            "browsable": os.access(root / n / "snapshot", os.R_OK | os.X_OK),
            "bootable": ("@snapshots/%s/snapshot" % n) in grub_text,
        })
    snaps.sort(key=lambda x: x["num"], reverse=True)
    out({"ok": True, "readable": True, "grubBtrfs": bool(grub_text),
         "latest": snaps[0]["num"] if snaps else 0, "snapshots": snaps})
    return 0


def cmd_drives_list(_args) -> int:
    """Labelled filesystems NOT on the disk this system runs from."""
    rc, so, _ = run(["lsblk", "-J", "-o", "NAME,LABEL,MOUNTPOINT,FSTYPE,SIZE,TYPE,PKNAME,HOTPLUG"],
                    timeout=10)
    if rc != 0:
        out({"ok": False, "drives": []})
        return 0
    rc2, src, _ = run(["findmnt", "-no", "SOURCE", "/"], timeout=5)
    root_dev = re.sub(r"\[.*\]$", "", src.strip()).replace("/dev/", "")
    flat = []

    def walk(nodes, disk):
        for d in nodes or []:
            top = disk or d.get("name")
            flat.append((top, d))
            walk(d.get("children"), top)

    walk(json.loads(so).get("blockdevices"), None)
    sys_disks = {top for top, d in flat if d.get("name") == root_dev}
    drives = []
    for top, d in flat:
        if top in sys_disks or not d.get("label") or d.get("fstype") in (None, "swap"):
            continue
        if str(d.get("name", "")).startswith("zram"):
            continue
        drives.append({"value": d["label"], "label": d["label"],
                       "sub": "%s · %s%s" % (d.get("size") or "?", d.get("fstype"),
                                             " · plugged in" if d.get("hotplug") else ""),
                       "mounted": d.get("mountpoint") or ""})
    out({"ok": True, "drives": drives})
    return 0


# ══ DRIVES (Settings ▸ System ▸ Drives) ═══════════════════════════════════
# Every disk and partition, mount / unmount / eject, and FORMAT for a
# removable drive. Privileged work goes through udisks2 (udisksctl, and the
# UDisks2 D-Bus Format call for the one thing udisksctl has no verb for), and
# EVERY call carries no-user-interaction: if polkit would want a password the
# call fails with "not authorized" instead of opening a dialog. udisks' own
# polkit defaults let the active local user modify/mount/power off removable
# media and nothing else, so the policy is the second gate behind ours.
#
# FORMAT REFUSES, and re-checks here no matter what the page said:
#   · any disk that holds a mounted system path (/, /home, /boot, /boot/efi,
#     /efi, /usr, /var) or an active swap, anywhere in its tree (LUKS/LVM too)
#   · any disk that is not removable (lsblk RM or HOTPLUG) or that udisks
#     itself flags HintSystem
#   · read-only, loop, zram, ram, rom and md devices
#   · a disk with anything still mounted (unmount it first, on purpose)
#   · a confirmation that is not exactly the device name (e.g. "sdb")
#
# Test hooks (scratch only, never set by the shell):
#   NYXUS_DRIVES_LSBLK=<file>  read the device tree from this lsblk -J file
#                              instead of the machine. While it is set every
#                              privileged call is DRY-RUN (printed, not run),
#                              except a "device" whose path is a regular file
#                              the user owns (a scratch disk image), which is
#                              formatted for real with mkfs — no privileges.
#   NYXUS_DRIVES_DRYRUN=1      print the privileged commands instead of running

SYSTEM_MOUNTS = ("/", "/home", "/boot", "/boot/efi", "/efi", "/usr", "/var")
FORMAT_TYPES = {
    # fs: (udisks type, MBR partition type, label max length, mkfs for an image)
    "fat32": ("vfat", "0x0c", 11, ["mkfs.vfat", "-F", "32", "-n"]),
    "exfat": ("exfat", "0x07", 15, ["mkfs.exfat", "-L"]),
    "ext4": ("ext4", "0x83", 16, ["mkfs.ext4", "-F", "-q", "-L"]),
}
LSBLK_COLS = ("NAME,PATH,TYPE,RM,HOTPLUG,RO,SIZE,FSTYPE,FSVER,LABEL,UUID,"
              "MOUNTPOINTS,FSUSED,FSAVAIL,MODEL,VENDOR,TRAN,PKNAME")


def _drives_fake() -> str:
    return os.environ.get("NYXUS_DRIVES_LSBLK", "")


def _drives_dry() -> bool:
    return os.environ.get("NYXUS_DRIVES_DRYRUN") == "1" or bool(_drives_fake())


def _human(n) -> str:
    try:
        n = float(n)
    except (TypeError, ValueError):
        return ""
    for unit in ("B", "KB", "MB", "GB", "TB", "PB"):
        if n < 1000 or unit == "PB":
            return ("%.0f %s" if unit == "B" or n >= 100 else "%.1f %s") % (n, unit)
        n /= 1000.0
    return ""


def _lsblk_tree() -> tuple:
    fake = _drives_fake()
    if fake:
        try:
            return True, json.loads(Path(fake).read_text()).get("blockdevices") or []
        except (OSError, ValueError) as e:
            return False, str(e)
    rc, so, se = run(["lsblk", "-J", "-b", "-o", LSBLK_COLS], timeout=10)
    if rc != 0:
        return False, (se or so).strip() or "lsblk failed"
    try:
        return True, json.loads(so).get("blockdevices") or []
    except ValueError as e:
        return False, str(e)


def _active_swaps() -> set:
    if _drives_fake():
        return set()
    out_ = set()
    try:
        for ln in Path("/proc/swaps").read_text().splitlines()[1:]:
            if ln.split():
                out_.add(os.path.realpath(ln.split()[0]))
    except OSError:
        pass
    return out_


def _mounts_of(node: dict) -> list:
    m = node.get("mountpoints")
    if m is None and node.get("mountpoint"):
        m = [node.get("mountpoint")]
    return [x for x in (m or []) if x]


def _descendants(node: dict):
    yield node
    for c in node.get("children") or []:
        yield from _descendants(c)


def _udisks_hint_system(path: str):
    """True/False from `udisksctl info`, None when it cannot say."""
    if _drives_fake():
        return None
    rc, so, _ = run(["udisksctl", "info", "-b", path], timeout=8)
    if rc != 0:
        return None
    m = re.search(r"^\s*HintSystem:\s*(\w+)", so, re.M)
    return None if not m else m.group(1).lower() == "true"


def _disk_view(d: dict, swaps: set) -> dict:
    name = str(d.get("name") or "")
    path = str(d.get("path") or ("/dev/" + name))
    dtype = str(d.get("type") or "")
    removable = bool(d.get("rm")) or bool(d.get("hotplug"))
    sys_why, mounted = [], []
    for n in _descendants(d):
        for mp in _mounts_of(n):
            mounted.append({"dev": n.get("name"), "at": mp})
            if mp in SYSTEM_MOUNTS:
                sys_why.append(mp)
            if mp == "[SWAP]":
                sys_why.append("swap")
        npath = os.path.realpath(str(n.get("path") or ("/dev/" + str(n.get("name")))))
        if npath in swaps and "swap" not in sys_why:
            sys_why.append("swap")
    parts = []
    for c in d.get("children") or []:
        cm = [mp for n in _descendants(c) for mp in _mounts_of(n)]
        parts.append({
            "name": c.get("name"), "path": c.get("path") or "/dev/" + str(c.get("name")),
            "type": c.get("type") or "", "fstype": c.get("fstype") or "",
            "label": c.get("label") or "", "uuid": c.get("uuid") or "",
            "size": c.get("size") or 0, "sizeText": _human(c.get("size")),
            "used": c.get("fsused") or 0, "usedText": _human(c.get("fsused")) if c.get("fsused") else "",
            "mounts": cm, "mounted": bool(cm),
            "system": any(mp in SYSTEM_MOUNTS or mp == "[SWAP]" for mp in cm),
        })
    # a disk with a filesystem straight on it (superfloppy) shows as one part
    if not parts and d.get("fstype"):
        cm = _mounts_of(d)
        parts.append({
            "name": name, "path": path, "type": dtype, "fstype": d.get("fstype") or "",
            "label": d.get("label") or "", "uuid": d.get("uuid") or "",
            "size": d.get("size") or 0, "sizeText": _human(d.get("size")),
            "used": d.get("fsused") or 0, "usedText": _human(d.get("fsused")) if d.get("fsused") else "",
            "mounts": cm, "mounted": bool(cm),
            "system": any(mp in SYSTEM_MOUNTS or mp == "[SWAP]" for mp in cm),
        })
    model = " ".join(x for x in (str(d.get("vendor") or "").strip(),
                                 str(d.get("model") or "").strip()) if x).strip()
    return {
        "name": name, "path": path, "type": dtype, "model": model or name,
        "tran": d.get("tran") or "", "size": d.get("size") or 0,
        "sizeText": _human(d.get("size")), "removable": removable,
        "rm": bool(d.get("rm")), "hotplug": bool(d.get("hotplug")),
        "ro": bool(d.get("ro")), "system": bool(sys_why),
        "systemWhy": sorted(set(sys_why)), "mounted": mounted, "parts": parts,
    }


def _format_refusals(v: dict, check_udisks: bool = True) -> list:
    why = []
    if v["type"] != "disk" or re.match(r"^(loop|zram|ram|sr|md)\d", v["name"]):
        why.append("%s is not a physical drive (%s)" % (v["name"], "virtual" if v["type"] == "disk" else v["type"] or "?"))
    if v["system"]:
        why.append("%s holds this system (%s)" % (v["name"], ", ".join(v["systemWhy"])))
    if not v["removable"]:
        why.append("%s is not removable — only USB sticks, SD cards and other "
                   "removable drives can be formatted here" % v["name"])
    if v["ro"]:
        why.append("%s is read-only" % v["name"])
    if not v["size"]:
        why.append("%s has no media in it" % v["name"])
    if v["mounted"] and not v["system"]:
        why.append("Something on %s is still open (%s) — unmount it first"
                   % (v["name"], ", ".join(m["at"] for m in v["mounted"])))
    if check_udisks and not why and _udisks_hint_system(v["path"]) is True:
        why.append("udisks marks %s as a system disk" % v["name"])
    return why


def cmd_disks_list(_args) -> int:
    ok, tree = _lsblk_tree()
    if not ok:
        out({"ok": False, "error": tree, "disks": []})
        return 0
    swaps = _active_swaps()
    disks = []
    for d in tree:
        v = _disk_view(d, swaps)
        if re.match(r"^(zram|ram)\d", v["name"]):
            continue   # compressed RAM swap, not a drive
        if v["name"].startswith("loop") and not v["mounted"]:
            continue   # an unused loop slot is not a drive anyone means
        why = _format_refusals(v, check_udisks=False)
        v["formatOk"] = not why
        v["formatWhy"] = why
        disks.append(v)
    # the disk the system runs from first, then built-in, then removable
    disks.sort(key=lambda v: (0 if v["system"] else 1 if not v["removable"] else 2, v["name"]))
    out({"ok": True, "dryRun": _drives_dry(), "fake": bool(_drives_fake()),
         "udisksctl": bool(shutil.which("udisksctl")) or bool(_drives_fake()),
         "types": [{"value": k, "label": {"fat32": "FAT32", "exfat": "exFAT", "ext4": "ext4"}[k],
                    "labelMax": FORMAT_TYPES[k][2]} for k in ("fat32", "exfat", "ext4")],
         "disks": disks})
    return 0


def _find_disk(dev: str):
    """(disk view, node) for a /dev path or bare name; a partition maps to its disk."""
    ok, tree = _lsblk_tree()
    if not ok:
        return None, None, tree
    want = dev.replace("/dev/", "")
    swaps = _active_swaps()
    for d in tree:
        for n in _descendants(d):
            if n.get("name") == want or n.get("path") == dev:
                return _disk_view(d, swaps), n, ""
    return None, None, "no such device: %s" % dev


def _priv(argv: list) -> tuple:
    """Run a privileged (udisks) command, or describe it in dry-run mode."""
    if _drives_dry():
        return 0, "DRY-RUN: " + " ".join(shlex.quote(a) for a in argv), ""
    return run(argv, timeout=120)


def _udisks_err(se: str, so: str) -> str:
    t = (se or so or "").strip()
    if "NotAuthorized" in t or "not authorized" in t.lower():
        return "Not allowed without an administrator — udisks only lets you change removable drives"
    t = re.sub(r"^Error \w+ [^:]*:\s*", "", t)
    t = re.sub(r"GDBus\.Error:[\w.]+:\s*", "", t)
    return t.splitlines()[-1][:300] if t else "failed"


def cmd_disk_mount(args) -> int:
    return _mount_verb(args, "mount")


def cmd_disk_unmount(args) -> int:
    return _mount_verb(args, "unmount")


def _mount_verb(args, verb) -> int:
    if len(args) != 1 or not args[0].startswith("/dev/") or ".." in args[0]:
        out({"ok": False, "error": "usage: disk-%s /dev/NAME" % verb})
        return 0
    v, node, err = _find_disk(args[0])
    if v is None:
        out({"ok": False, "error": err})
        return 0
    mounts = _mounts_of(node)
    if verb == "unmount" and any(m in SYSTEM_MOUNTS or m == "[SWAP]" for m in mounts):
        out({"ok": False, "error": "%s is part of the running system and stays mounted" % node.get("name")})
        return 0
    rc, so, se = _priv(["udisksctl", verb, "--no-user-interaction", "-b", args[0]])
    out({"ok": rc == 0, "output": so.strip(), "error": "" if rc == 0 else _udisks_err(se, so),
         "dryRun": _drives_dry()})
    return 0


def cmd_disk_eject(args) -> int:
    """Unmount everything on the disk, then power it off (safe to pull)."""
    if len(args) != 1 or not args[0].startswith("/dev/") or ".." in args[0]:
        out({"ok": False, "error": "usage: disk-eject /dev/NAME"})
        return 0
    v, _node, err = _find_disk(args[0])
    if v is None:
        out({"ok": False, "error": err})
        return 0
    if v["system"]:
        out({"ok": False, "error": "%s holds this system (%s) and cannot be ejected"
             % (v["name"], ", ".join(v["systemWhy"]))})
        return 0
    if not v["removable"]:
        out({"ok": False, "error": "%s is not a removable drive" % v["name"]})
        return 0
    log = []
    for p in v["parts"]:
        if p["mounted"]:
            rc, so, se = _priv(["udisksctl", "unmount", "--no-user-interaction", "-b", p["path"]])
            log.append(so.strip())
            if rc != 0:
                out({"ok": False, "error": _udisks_err(se, so), "log": log})
                return 0
    rc, so, se = _priv(["udisksctl", "power-off", "--no-user-interaction", "-b", v["path"]])
    log.append(so.strip())
    out({"ok": rc == 0, "error": "" if rc == 0 else _udisks_err(se, so), "log": log,
         "dryRun": _drives_dry()})
    return 0


def _plan_for(dev: str) -> dict:
    v, node, err = _find_disk(dev)
    if v is None:
        return {"ok": False, "eligible": False, "error": err, "reasons": [err]}
    if node.get("name") != v["name"]:
        reasons = ["%s is a partition — format the whole drive (%s) instead"
                   % (node.get("name"), v["name"])]
    else:
        reasons = _format_refusals(v)
    erase = []
    for p in v["parts"]:
        bits = [p["name"]]
        if p["label"]:
            bits.append("“%s”" % p["label"])
        bits.append(p["fstype"] or "no filesystem")
        bits.append(p["sizeText"])
        if p["usedText"]:
            bits.append("%s used" % p["usedText"])
        erase.append({"name": p["name"], "label": p["label"], "fstype": p["fstype"],
                      "sizeText": p["sizeText"], "usedText": p["usedText"],
                      "text": " · ".join(b for b in bits if b)})
    return {"ok": True, "eligible": not reasons, "reasons": reasons,
            "disk": {"name": v["name"], "path": v["path"], "model": v["model"],
                     "sizeText": v["sizeText"], "tran": v["tran"]},
            "erase": erase, "confirmWord": v["name"], "dryRun": _drives_dry()}


def cmd_disk_format_plan(args) -> int:
    if len(args) != 1:
        out({"ok": False, "error": "usage: disk-format-plan /dev/NAME"})
        return 0
    out(_plan_for(args[0]))
    return 0


def _valid_label(fs: str, label: str) -> str:
    if label == "":
        return ""
    if "\n" in label or "\x00" in label or label.startswith("-"):
        return "That name has characters a drive name cannot hold"
    if fs == "fat32":
        if len(label) > 11:
            return "FAT32 names are at most 11 characters"
        if re.search(r'[*?.,;:/\\|+=<>\[\]"]', label) or not label.isascii():
            return "FAT32 names cannot use * ? . , ; : / \\ | + = < > [ ] \" or accents"
    elif fs == "exfat":
        if len(label) > 15:
            return "exFAT names are at most 15 characters"
        if re.search(r'[*?/\\|<>:"]', label):
            return "exFAT names cannot use * ? / \\ | < > : \""
    elif len(label.encode("utf-8")) > 16:
        return "ext4 names are at most 16 bytes"
    return ""


def cmd_disk_format(args) -> int:
    """disk-format /dev/NAME fat32|exfat|ext4 LABEL CONFIRM"""
    if len(args) != 4:
        out({"ok": False, "error": "usage: disk-format /dev/NAME fat32|exfat|ext4 LABEL CONFIRM"})
        return 0
    dev, fs, label, confirm = args
    if fs not in FORMAT_TYPES:
        out({"ok": False, "error": "unknown filesystem %r" % fs})
        return 0
    plan = _plan_for(dev)
    if not plan.get("eligible"):
        out({"ok": False, "refused": True, "error": "; ".join(plan.get("reasons") or ["refused"])})
        return 0
    if confirm.strip() != plan["confirmWord"]:
        out({"ok": False, "refused": True,
             "error": "Type the device name exactly (%s) to confirm" % plan["confirmWord"]})
        return 0
    bad = _valid_label(fs, label)
    if bad:
        out({"ok": False, "refused": True, "error": bad})
        return 0
    if fs == "fat32":
        label = label.upper()
    udt, ptype, _mx, mkfs = FORMAT_TYPES[fs]
    path = plan["disk"]["path"]

    # A scratch disk image (test hook only): plain mkfs, no privileges.
    if _drives_fake() and os.path.isfile(path) and not os.path.islink(path):
        if os.stat(path).st_uid != os.getuid():
            out({"ok": False, "refused": True, "error": "image is not yours"})
            return 0
        argv = (mkfs + [label, path]) if label else (mkfs[:-1] + [path])
        rc, so, se = run(argv, timeout=120)
        out({"ok": rc == 0, "image": True, "command": argv,
             "error": "" if rc == 0 else (se or so).strip()[-300:]})
        return 0

    obj = "/org/freedesktop/UDisks2/block_devices/" + re.sub(r"[^A-Za-z0-9_]", "_", plan["disk"]["name"])
    noui = "'auth.no_user_interaction': <true>"
    lbl = label.replace("\\", "\\\\").replace("'", "\\'")
    fopts = "{%s, 'label': <'%s'>%s}" % (noui, lbl, ", 'take-ownership': <true>" if fs == "ext4" else "")
    steps = [
        ["gdbus", "call", "--system", "--dest", "org.freedesktop.UDisks2", "--object-path", obj,
         "--method", "org.freedesktop.UDisks2.Block.Format", "dos", "{%s}" % noui],
        ["gdbus", "call", "--system", "--dest", "org.freedesktop.UDisks2", "--object-path", obj,
         "--method", "org.freedesktop.UDisks2.PartitionTable.CreatePartitionAndFormat",
         "0", "0", ptype, "", "{%s}" % noui, udt, fopts],
    ]
    log = []
    for st in steps:
        rc, so, se = _priv(st)
        log.append(so.strip())
        if rc != 0:
            out({"ok": False, "error": _udisks_err(se, so), "log": log})
            return 0
    out({"ok": True, "dryRun": _drives_dry(), "log": log,
         "result": "%s is now one %s partition%s" % (plan["disk"]["name"], fs.upper() if fs != "exfat" else "exFAT",
                                                     (" named %s" % label) if label else "")})
    return 0


# ══ KEYBOARD SHORTCUTS (Settings ▸ Devices ▸ Keyboard shortcuts) ══════════
# Reads the LIVE binds (`hyprctl binds -j`) and keeps the user's own binds in
# files of their own, never in the main config:
#
#   ~/.config/nyxus/user-binds.json                  the source of truth
#   ~/.config/hypr/conf.d/nyxus-user-binds.conf      generated, Hyprland 0.56
#   ~/.config/hypr/lua/nyxus/nyxus-user-binds.lua    generated, Hyprland 0.57
#
# Both generated files are written on every save, so switching between the
# 0.56 and the 0.57 session keeps the same shortcuts. A file is only READ by
# Hyprland if the main config includes it (`source = …` on 0.56,
# `require("nyxus.nyxus-user-binds")` on 0.57); this helper never adds that
# line. `linked` reports whether it is there. Either way every save is also
# applied to the running compositor (keyword bind/unbind on 0.56, `hyprctl
# eval hl.bind/hl.unbind` on 0.57), and `binds-apply` — run by the shell at
# start and after every config reload — puts back any user bind the
# compositor does not have, so an unlinked file still behaves.
#
# Conflicts are refused: a user bind may not take a chord that a system bind
# or another user bind already holds (0.56 would fire both; 0.57 refuses a
# second bind of a chord in its config).

BINDS_JSON = XDG_CONFIG / "nyxus" / "user-binds.json"
BINDS_CONF = XDG_CONFIG / "hypr" / "conf.d" / "nyxus-user-binds.conf"
BINDS_LUA = XDG_CONFIG / "hypr" / "lua" / "nyxus" / "nyxus-user-binds.lua"
BINDS_BACKUP = HOME / ".local" / "state" / "nyxus" / "user-binds-backup"
MODBITS = (("SUPER", 64), ("CTRL", 4), ("ALT", 8), ("SHIFT", 1),
           ("CAPS", 2), ("MOD2", 16), ("MOD3", 32), ("MOD5", 128))
MOD_ALIAS = {"SUPER": "SUPER", "WIN": "SUPER", "LOGO": "SUPER", "MOD4": "SUPER",
             "CTRL": "CTRL", "CONTROL": "CTRL", "ALT": "ALT", "MOD1": "ALT",
             "SHIFT": "SHIFT", "CAPS": "CAPS", "MOD2": "MOD2", "MOD3": "MOD3", "MOD5": "MOD5"}
USER_ACTIONS = ("exec", "workspace", "movetoworkspace", "killactive",
                "togglefloating", "fullscreen")
BIND_HEADER = ("GENERATED by Settings ▸ Keyboard shortcuts from "
               "~/.config/nyxus/user-binds.json. Edit there (or in Settings), "
               "not here: the next save rewrites this file.")


def _hyprctl(*a, timeout=8):
    return run(["hyprctl", *a], timeout=timeout)


def _hypr_info() -> dict:
    """Which Hyprland answers, and which config file it was started with."""
    rc, so, _ = _hyprctl("version", "-j")
    ver, lua = "", os.environ.get("NYXUS_HYPR_LUA") == "1"
    if rc == 0:
        try:
            j = json.loads(so)
            ver = str(j.get("version") or j.get("tag") or j.get("branch") or "").lstrip("v")
        except ValueError:
            pass
    m = re.match(r"^(\d+)\.(\d+)", ver)
    if m:
        lua = int(m.group(1)) > 0 or int(m.group(2)) >= 57
    cfg = ""
    his = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "")
    rt = os.environ.get("XDG_RUNTIME_DIR") or "/run/user/%d" % os.getuid()
    try:
        pid = Path(rt, "hypr", his, "hyprland.lock").read_text().split()[0]
        argv = Path("/proc", pid, "cmdline").read_bytes().split(b"\0")
        for i, a in enumerate(argv):
            if a in (b"-c", b"--config") and i + 1 < len(argv):
                cfg = os.path.expanduser(argv[i + 1].decode())
    except (OSError, IndexError):
        pass
    if not cfg:
        cfg = str(XDG_CONFIG / "hypr" / ("lua/init.lua" if lua else "hyprland.conf"))
    return {"running": rc == 0, "version": ver, "lua": lua, "config": cfg}


def _norm_mods(mods) -> list:
    outm = []
    for t in mods:
        t = MOD_ALIAS.get(str(t).strip().upper(), "")
        if t and t not in outm:
            outm.append(t)
    return [n for n, _b in MODBITS if n in outm]


def _modmask(mods) -> int:
    bits = dict(MODBITS)
    return sum(bits[m] for m in _norm_mods(mods))


def _mods_of(mask: int) -> list:
    return [n for n, b in MODBITS if mask & b]


def _pretty_key(k: str) -> str:
    names = {"return": "Enter", "escape": "Esc", "space": "Space", "tab": "Tab",
             "print": "Print", "delete": "Delete", "backspace": "Backspace",
             "left": "←", "right": "→", "up": "↑", "down": "↓",
             "mouse:272": "Left click", "mouse:273": "Right click",
             "mouse:274": "Middle click", "mouse_down": "Wheel down", "mouse_up": "Wheel up"}
    return names.get(k.lower(), k if len(k) != 1 else k.upper())


def _chord_text(mods: list, key: str) -> str:
    return " + ".join([m.capitalize() if m not in ("CTRL",) else "Ctrl" for m in mods]
                      + [_pretty_key(key)])


def _chord_id(mask: int, key: str) -> str:
    return "%d:%s" % (mask, key.strip().lower())


def _lua_chord(spec: str):
    parts = [p.strip() for p in spec.split("+") if p.strip()]
    if not parts:
        return None
    mods = _norm_mods([p for p in parts[:-1]])
    return _chord_id(_modmask(mods), parts[-1])


def _lua_bind_sources(cfg: str) -> dict:
    """chord -> [Lua dispatcher text] from the config tree (0.57's `binds -j`
    does not say what a Lua bind does, only `HL.Dispatcher(exec_cmd)`)."""
    found = {}
    root = Path(cfg).parent
    try:
        files = [p for p in root.rglob("*.lua") if ".bak" not in p.name][:400]
    except OSError:
        files = []
    rx = re.compile(r'^\s*hl\.bind\(\s*"([^"]+)"\s*,\s*(.+?)\)\s*$')
    for f in files:
        try:
            lines = f.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            continue
        for ln in lines:
            m = rx.match(ln)
            if not m:
                continue
            cid = _lua_chord(m.group(1))
            if cid:
                expr = re.sub(r",\s*\{[^{}]*\}\s*$", "", m.group(2).strip())
                found.setdefault(cid, []).append(expr)
    return found


def _lua_expr_text(expr: str) -> str:
    m = re.match(r'^hl\.dsp\.exec_cmd\("((?:[^"\\]|\\.)*)"\)', expr)
    if m:
        return "Run: " + m.group(1).replace('\\"', '"').replace("\\\\", "\\")
    m = re.match(r"^hl\.dsp\.([\w.]+)\((.*)\)$", expr)
    if m:
        return (m.group(1).replace(".", " ") + " " + m.group(2)).strip()
    return expr[:120]


def _bind_group(b: dict, text: str) -> str:
    if b.get("user"):
        return "Your shortcuts"
    key, d, a = b["key"], b["dispatcher"], text.lower()
    if b.get("mouse") or key.startswith("mouse"):
        return "Mouse"
    if key.lower() == "print" or re.search(r"screenshot|grim|capture|record", a):
        return "Screenshots & recording"
    if key.startswith("XF86"):
        return "Media & hardware keys"
    if re.search(r"workspace|special", d + " " + a):
        return "Workspaces"
    if d in ("exit",) or re.search(r"\block\b|power|logout|hyprlock", a):
        return "Session"
    if d in ("exec", "exec_cmd"):
        return "Apps & commands"
    return "Windows & focus"


def _binds_shape(d) -> bool:
    return isinstance(d, list) or isinstance(d, dict) and isinstance(d.get("binds") or [], list)


def _load_user_binds(change: bool = False) -> list:
    """The person's own shortcuts, by nyxus_safe's rules (T-0151). `change`: a save follows, so a damaged file is set
    aside now, and a copy is kept of one with entries that are no shortcuts."""
    d, note = _safe.read_json(BINDS_JSON, validate=_binds_shape, look=not change)
    rows = (d.get("binds") if isinstance(d, dict) else d) or []
    good = [b for b in rows if isinstance(b, dict) and isinstance(b.get("mods") or [], list)]
    if change and good != rows:
        note = _safe.keep_copy(BINDS_JSON)
    if change and note:
        _safe.tell("Keyboard shortcuts", note)
    return good


def _clean_label(s: str) -> str:
    return re.sub(r"\s+", " ", str(s or "").replace(",", " ")).strip()[:60]


def _validate_user_bind(b: dict) -> tuple:
    """(normalised bind, error text)"""
    mods = _norm_mods(b.get("mods") or [])
    key = str(b.get("key") or "").strip()
    act = str(b.get("action") or "")
    arg = str(b.get("arg") or "").strip()
    if not re.match(r"^(code:\d{1,3}|[A-Za-z0-9_]{1,32})$", key):
        return None, "“%s” is not a key Hyprland knows (use names like T, F9, Return, Print)" % key
    if act not in USER_ACTIONS:
        return None, "unknown action %r" % act
    if "\n" in arg or "\r" in arg or "\x00" in arg:
        return None, "the command cannot span lines"
    if act == "exec" and not arg:
        return None, "Run a command needs a command"
    if act in ("workspace", "movetoworkspace") and not re.match(r"^(-?\d{1,3}|[A-Za-z][\w-]{0,30})$", arg):
        return None, "a workspace is a number (1–10) or a short name"
    if act in ("killactive", "togglefloating", "fullscreen"):
        arg = ""
    label = _clean_label(b.get("label")) or _user_action_text(act, arg)
    bid = str(b.get("id") or "") or "u%d" % int(time.time() * 1000)
    if not re.match(r"^[A-Za-z0-9_-]{1,40}$", bid):
        return None, "bad id"
    return {"id": bid, "mods": mods, "key": key, "action": act, "arg": arg,
            "label": label, "enabled": b.get("enabled", True) is not False}, ""


def _user_action_text(act: str, arg: str) -> str:
    return {"exec": "Run %s" % arg, "workspace": "Go to workspace %s" % arg,
            "movetoworkspace": "Move window to workspace %s" % arg,
            "killactive": "Close window", "togglefloating": "Float or tile window",
            "fullscreen": "Fullscreen"}.get(act, act)


def _luastr(s: str) -> str:
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


def _lua_ws(a: str) -> str:
    return a if re.match(r"^-?\d+$", a) else _luastr(a)


def _lua_dsp(b: dict) -> str:
    a, act = b["arg"], b["action"]
    return {
        "exec": "hl.dsp.exec_cmd(%s)" % _luastr(a),
        "workspace": "hl.dsp.focus({ workspace = %s })" % _lua_ws(a),
        "movetoworkspace": "hl.dsp.window.move({ workspace = %s })" % _lua_ws(a),
        "killactive": "hl.dsp.window.close()",
        "togglefloating": 'hl.dsp.window.float({ action = "toggle" })',
        "fullscreen": 'hl.dsp.window.fullscreen({ mode = "fullscreen" })',
    }[act]


def _lua_spec(b: dict) -> str:
    return " + ".join(b["mods"] + [b["key"]])


def _lua_line(b: dict) -> str:
    return "hl.bind(%s, %s, { description = %s })" % (_luastr(_lua_spec(b)), _lua_dsp(b),
                                                       _luastr(b["label"]))


def _conf_value(b: dict) -> str:
    return "%s, %s, %s, %s, %s" % (" ".join(b["mods"]), b["key"], b["label"], b["action"], b["arg"])


def _render_conf(binds: list) -> str:
    lines = ["# " + BIND_HEADER,
             "# Include from hyprland.conf with:",
             "#   source = ~/.config/hypr/conf.d/nyxus-user-binds.conf", ""]
    for b in binds:
        lines.append(("" if b["enabled"] else "# disabled: ") + "bindd = " + _conf_value(b))
    return "\n".join(lines) + "\n"


def _render_lua(binds: list) -> str:
    lines = ["-- " + BIND_HEADER,
             "-- Include from lua/init.lua with:",
             '--   require("nyxus.nyxus-user-binds")', ""]
    for b in binds:
        lines.append(("" if b["enabled"] else "-- disabled: ") + _lua_line(b))
    return "\n".join(lines) + "\n"


def _binds_linked(info: dict) -> bool:
    cfg = Path(info["config"])
    if info["lua"]:
        rx = re.compile(r'^\s*(?!--).*(require\s*\(?\s*["\']nyxus\.nyxus-user-binds["\']'
                        r'|dofile\s*\(.*nyxus-user-binds\.lua)')
        try:
            files = [p for p in cfg.parent.rglob("*.lua") if ".bak" not in p.name][:400]
        except OSError:
            files = []
        for f in files:
            if f.name == "nyxus-user-binds.lua":
                continue
            try:
                if any(rx.match(l) for l in f.read_text(errors="replace").splitlines()):
                    return True
            except OSError:
                pass
        return False
    seen = set()

    def walk(p: Path, depth: int) -> bool:
        if depth > 8 or str(p) in seen:
            return False
        seen.add(str(p))
        try:
            lines = p.read_text(encoding="utf-8", errors="replace").splitlines()
        except OSError:
            return False
        for raw in lines:
            ln = _strip_comment(raw)
            if "=" not in ln:
                continue
            k, v = ln.split("=", 1)
            if k.strip() != "source":
                continue
            for q in _expand(v, p.parent):
                if q.resolve() == BINDS_CONF.resolve():
                    return True
                if walk(q, depth + 1):
                    return True
        return False

    return walk(cfg, 0)


def _live_binds() -> tuple:
    rc, so, se = _hyprctl("binds", "-j")
    if rc != 0:
        return False, (se or so).strip() or "hyprctl is not answering"
    try:
        return True, json.loads(so)
    except ValueError as e:
        return False, str(e)


def _is_user_live(lb: dict, ub: dict) -> bool:
    return (lb.get("submap", "") == ""
            and _chord_id(lb.get("modmask", 0), lb.get("key", "")) == _chord_id(_modmask(ub["mods"]), ub["key"])
            and str(lb.get("description") or "") == ub["label"])


def _clashes(rows: list) -> list:
    """Chords that really do two things. Not a clash: a bind that passes the key on (the shell's watchers), press
    against release, and a shell shortcut's own second line for when the shell is down (`$nyxKeysUp || ...` beside
    the `global, nyxus:` bind, which runs nothing while the shell is up)."""
    chords = {}
    for r in rows:
        if r["submap"] == "" and not r["mouse"] and not r["observer"]:
            chords.setdefault((r["cid"], r["release"]), []).append(r)
    found = []
    for (cid, _), v in chords.items():
        # 0.56 says `global` + `nyxus:x`, a Lua config `global "nyxus:x"`
        if any(x["dispatcher"] == "global" and "nyxus:" in (x["arg"] + x["action"]) for x in v):
            v = [x for x in v if "nyxus-keys" not in x["action"]]
        if len(v) > 1:
            found.append({"chord": v[0]["chord"], "cid": cid, "rows": [x["action"] for x in v]})
    return found


def cmd_binds_list(_args) -> int:
    info = _hypr_info()
    users = _load_user_binds()
    ok, live = _live_binds() if info["running"] else (False, "Hyprland is not running")
    lua_src = _lua_bind_sources(info["config"]) if info["lua"] else {}
    rows, nth = [], {}
    if ok:
        for lb in live:
            mask, key = int(lb.get("modmask") or 0), str(lb.get("key") or "")
            if not key and lb.get("keycode"):
                key = "code:%s" % lb.get("keycode")
            disp = str(lb.get("dispatcher") or "")
            m = re.match(r"^HL\.Dispatcher\((.*)\)$", disp)
            dname = m.group(1) if m else disp
            cid = _chord_id(mask, key)
            user = next((u for u in users if u.get("enabled", True) and _is_user_live(lb, u)), None)
            if m:
                # the i-th live bind of a chord is the i-th hl.bind of it in the files
                srcs = lua_src.get(cid) or []
                i = nth.get(cid, 0)
                nth[cid] = i + 1
                text = (_lua_expr_text(srcs[min(i, len(srcs) - 1)]) if srcs
                        else dname.replace("_", " "))
            elif disp == "exec":
                text = "Run: " + str(lb.get("arg") or "")
            else:
                text = (disp + " " + str(lb.get("arg") or "")).strip()
            row = {"chord": _chord_text(_mods_of(mask), key), "cid": cid, "mods": _mods_of(mask),
                   "key": key, "dispatcher": dname, "arg": "" if m else str(lb.get("arg") or ""),
                   "action": text, "description": str(lb.get("description") or ""),
                   "submap": str(lb.get("submap") or ""), "mouse": bool(lb.get("mouse")),
                   "locked": bool(lb.get("locked")), "release": bool(lb.get("release")),
                   "repeat": bool(lb.get("repeat")), "observer": bool(lb.get("non_consuming")),
                   "user": user["id"] if user else ""}
            row["group"] = _bind_group(row, text)
            rows.append(row)
    conflicts = _clashes(rows)
    for u in users:
        u["chord"] = _chord_text(_norm_mods(u.get("mods") or []), str(u.get("key") or ""))
        u["cid"] = _chord_id(_modmask(u.get("mods") or []), str(u.get("key") or ""))
        u["live"] = any(r["user"] == u.get("id") for r in rows)
        u["actionText"] = _user_action_text(u.get("action", ""), u.get("arg", ""))
    why = _safe.unreadable(BINDS_JSON)
    if why:
        _safe.tell("Keyboard shortcuts", why)
    out({"ok": ok, "error": "" if ok else live, "unread": why, "version": info["version"], "lua": info["lua"],
         "config": info["config"].replace(str(HOME), "~"),
         "userFile": str(BINDS_LUA if info["lua"] else BINDS_CONF).replace(str(HOME), "~"),
         "includeLine": ('require("nyxus.nyxus-user-binds")' if info["lua"]
                         else "source = ~/.config/hypr/conf.d/nyxus-user-binds.conf"),
         "linked": _binds_linked(info), "binds": rows, "user": users, "conflicts": conflicts,
         "actions": [{"value": a, "label": _user_action_text(a, "…").replace(" …", "")}
                     for a in USER_ACTIONS]})
    return 0


def _bind_now(info: dict, b: dict) -> tuple:
    if info["lua"]:
        return _hyprctl("eval", _lua_line(b))
    return _hyprctl("keyword", "bindd", _conf_value(b))


def _unbind_now(info: dict, b: dict) -> tuple:
    if info["lua"]:
        return _hyprctl("eval", "hl.unbind(%s)" % _luastr(_lua_spec(b)))
    return _hyprctl("keyword", "unbind", "%s, %s" % (" ".join(b["mods"]), b["key"]))


def _apply_live(info: dict, old: list, new: list) -> dict:
    """Make the running compositor match `new` for the user's binds."""
    rep = {"bound": 0, "unbound": 0, "skipped": [], "errors": []}
    if not info["running"]:
        rep["errors"].append("Hyprland is not running; saved for next start")
        return rep
    ok, live = _live_binds()
    if not ok:
        rep["errors"].append(live)
        return rep
    sig = lambda b: (_chord_id(_modmask(b["mods"]), b["key"]), b["action"], b["arg"], b["label"])
    keep = {sig(b) for b in new if b["enabled"]}
    for b in old:
        if not b.get("enabled", True) or sig(b) in keep:
            continue
        cid = _chord_id(_modmask(b["mods"]), b["key"])
        on_chord = [lb for lb in live if lb.get("submap", "") == ""
                    and _chord_id(lb.get("modmask", 0), lb.get("key", "")) == cid]
        if not on_chord:
            continue
        if not all(_is_user_live(lb, b) for lb in on_chord):
            # unbind is per chord: never take a system bind down with ours
            rep["skipped"].append("%s is shared with a system bind; left alone"
                                  % _chord_text(b["mods"], b["key"]))
            continue
        rc, so, se = _unbind_now(info, b)
        if rc == 0 and "error" not in so.lower():
            rep["unbound"] += 1
        else:
            rep["errors"].append((se or so).strip()[:200])
    ok, live = _live_binds()
    for b in new:
        if not b["enabled"]:
            continue
        if ok and any(_is_user_live(lb, b) for lb in live):
            continue
        rc, so, se = _bind_now(info, b)
        if rc == 0 and "error" not in so.lower():
            rep["bound"] += 1
        else:
            rep["errors"].append((se or so).strip()[:200])
    return rep


def _bind_conflicts(new: list, old: list) -> list:
    errs, seen = [], {}
    for b in new:
        if not b["enabled"]:
            continue
        cid = _chord_id(_modmask(b["mods"]), b["key"])
        if cid in seen:
            errs.append("%s is used twice: “%s” and “%s”"
                        % (_chord_text(b["mods"], b["key"]), seen[cid], b["label"]))
        seen[cid] = b["label"]
    ok, live = _live_binds()
    if not ok:
        return errs
    lua_src = {}
    for lb in live:
        if lb.get("submap", "") != "":
            continue
        cid = _chord_id(lb.get("modmask", 0), lb.get("key", ""))
        if cid not in seen:
            continue
        if any(_is_user_live(lb, o) for o in old if o.get("enabled", True)):
            continue
        what = str(lb.get("description") or "")
        if not what:
            disp = str(lb.get("dispatcher") or "")
            if disp.startswith("HL.Dispatcher("):
                if not lua_src:
                    lua_src = _lua_bind_sources(_hypr_info()["config"]) or {"": []}
                srcs = lua_src.get(cid) or []
                what = _lua_expr_text(srcs[0]) if srcs else disp[14:-1]
            else:
                what = ("Run: " + str(lb.get("arg"))) if disp == "exec" else (disp + " " + str(lb.get("arg") or "")).strip()
        errs.append("%s already does “%s”" % (_chord_text(_mods_of(lb.get("modmask", 0)), lb.get("key", "")), what))
    return errs


def _backup_binds() -> None:
    for p in (BINDS_JSON, BINDS_CONF, BINDS_LUA):
        if p.exists():
            BINDS_BACKUP.mkdir(parents=True, exist_ok=True)
            stem = "%s.%s" % (p.name, time.strftime("%Y%m%d-%H%M%S"))
            dst, n = BINDS_BACKUP / stem, 1
            while dst.exists():
                dst, n = BINDS_BACKUP / ("%s-%d" % (stem, n)), n + 1
            shutil.copy2(p, dst)


def cmd_binds_save(args) -> int:
    """binds-save  (the WHOLE user list as JSON on stdin, or as argv[0])"""
    try:
        raw = args[0] if args else sys.stdin.read()
        lst = json.loads(raw)
        if isinstance(lst, dict):
            lst = lst.get("binds") or []
    except ValueError as e:
        out({"ok": False, "error": "bad JSON: %s" % e})
        return 0
    new, ids = [], set()
    for b in lst:
        nb, err = _validate_user_bind(b if isinstance(b, dict) else {})
        if err:
            out({"ok": False, "refused": True, "error": err})
            return 0
        if nb["id"] in ids:
            nb["id"] = nb["id"] + "x%d" % len(ids)
        ids.add(nb["id"])
        new.append(nb)
    with _safe.locked(BINDS_JSON):
        why = _safe.unreadable(BINDS_JSON)
        if why:
            out({"ok": False, "refused": True, "error": why})
            return 0
        old = [o for o in (_validate_user_bind(b)[0] for b in _load_user_binds()) if o]
        conf = _bind_conflicts(new, old)
        if conf:
            out({"ok": False, "refused": True, "conflicts": conf, "error": conf[0]})
            return 0
        try:
            _backup_binds()
            _load_user_binds(change=True)
            why = _safe.write_json(BINDS_JSON, {"version": 1, "binds": new}, indent=2, mode=0o600, validate=_binds_shape)
            if not why:
                _atomic_write(BINDS_CONF, _render_conf(new))
                _atomic_write(BINDS_LUA, _render_lua(new))
        except OSError as e:
            why = "%s: %s" % (e.filename or "the shortcuts", e.strerror or e)
        if why:
            out({"ok": False, "error": why})
            return 0
    # read back before reporting success
    back = json.loads(BINDS_JSON.read_text()).get("binds")
    if back != new:
        out({"ok": False, "error": "saved file did not read back the same"})
        return 0
    info = _hypr_info()
    rep = _apply_live(info, old, new)
    out({"ok": True, "saved": len(new), "live": rep, "linked": _binds_linked(info)})
    return 0


def cmd_binds_apply(_args) -> int:
    """Put back any enabled user bind the running compositor lacks (idempotent)."""
    binds = [o for o in (_validate_user_bind(b)[0] for b in _load_user_binds()) if o]
    if not binds:
        out({"ok": True, "bound": 0})
        return 0
    info = _hypr_info()
    rep = _apply_live(info, [], binds)
    out({"ok": not rep["errors"], "bound": rep["bound"], "errors": rep["errors"]})
    return 0


VERBS = {
    "defaults-list": cmd_defaults_list,
    "defaults-set": cmd_defaults_set,
    "startup-list": cmd_startup_list,
    "startup-set": cmd_startup_set,
    "startup-apps": cmd_startup_apps,
    "startup-add": cmd_startup_add,
    "fonts-list": cmd_fonts_list,
    "fonts-install": cmd_fonts_install,
    "fonts-pick-install": cmd_fonts_pick_install,
    "fonts-trash": cmd_fonts_trash,
    "browse": cmd_browse,
    "pacman-history": cmd_pacman_history,
    "snapshots-list": cmd_snapshots_list,
    "drives-list": cmd_drives_list,
    "disks-list": cmd_disks_list,
    "disk-mount": cmd_disk_mount,
    "disk-unmount": cmd_disk_unmount,
    "disk-eject": cmd_disk_eject,
    "disk-format-plan": cmd_disk_format_plan,
    "disk-format": cmd_disk_format,
    "binds-list": cmd_binds_list,
    "binds-save": cmd_binds_save,
    "binds-apply": cmd_binds_apply,
}


def main(argv) -> int:
    if len(argv) < 2 or argv[1] not in VERBS:
        sys.stderr.write("usage: settings-io.py {%s} …\n" % "|".join(VERBS))
        return 2
    return VERBS[argv[1]](argv[2:])


if __name__ == "__main__":
    sys.exit(main(sys.argv))
