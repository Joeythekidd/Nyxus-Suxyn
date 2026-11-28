#!/usr/bin/env python3
"""Store catalog + install for Store.qml. Same catalog as GTK nyxus_store.py.

AUR / Flatpak are real backends, gated by --aur/--no-aur and
--flatpak/--no-flatpak (default both on). Missing helpers are skipped,
never faked.
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

CATALOG = Path.home() / ".config/nyxus/store-catalog.json"
RECO = Path("/usr/share/nyxus/store-recommended.json")
# /opt/nyxus is the developer's own tree and is absent everywhere else.
# Nothing in this file actually imports from it, but it was being inserted
# at sys.path[0], which would shadow any module of the same name that ships
# beside this script. Appended, and only when it exists.
OPT = Path("/opt/nyxus")
if OPT.is_dir() and str(OPT) not in sys.path:
    sys.path.append(str(OPT))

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
AUR_HELPER = shutil.which("paru") or shutil.which("yay")
HAS_FLATPAK = bool(shutil.which("flatpak"))
PKG_HELPER = "/usr/local/libexec/nyxus-pkg-helper"


def _appstream():
    """Shared AppStream catalogue. None if the data package is missing."""
    global _AS
    if _AS is False:
        return None
    if _AS is not None:
        return _AS
    try:
        import nyxus_appstream as appstream
        if not appstream.Catalog.available():
            _AS = False
            return None
        _AS = appstream
        return _AS
    except Exception:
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
        p = Path(f"/usr/share/pixmaps/{n}.png")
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
        except Exception:
            info = None
    if info is not None:
        try:
            ip = info.icon_path()
            if ip is not None:
                icon = str(ip)
        except Exception:
            pass
        urls = list(getattr(info, "screenshots", None) or [])
        if urls:
            try:
                cached = mod.cached_screenshot(urls[0])
                if cached is not None:
                    shot = str(cached)
            except Exception:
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
    except Exception:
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
    return app


def _installed() -> dict[str, str]:
    try:
        r = subprocess.run(["pacman", "-Q"], capture_output=True, text=True, timeout=8)
        out: dict[str, str] = {}
        for line in r.stdout.splitlines():
            parts = line.split()
            if parts:
                out[parts[0]] = parts[1] if len(parts) > 1 else ""
        return out
    except Exception:
        return {}


def _flatpak_installed() -> dict[str, str]:
    if not HAS_FLATPAK:
        return {}
    try:
        r = subprocess.run(
            ["flatpak", "list", "--app", "--columns=application,version"],
            capture_output=True, text=True, timeout=10,
        )
        out: dict[str, str] = {}
        for line in (r.stdout or "").splitlines():
            parts = line.split(maxsplit=1)
            if parts:
                out[parts[0]] = parts[1] if len(parts) > 1 else ""
        return out
    except Exception:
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
            apps.append(_decorate({
                "id": a.get("id"),
                "name": a.get("name"),
                "summary": a.get("summary") or "",
                "pkgs": pkgs,
                "source": src,
                "installed": installed,
            }, inst, fp_inst))
        if apps:
            cats.append({"id": c.get("id"), "name": c.get("name"), "apps": apps})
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
) -> list:
    try:
        doc = json.loads(RECO.read_text())
    except (OSError, json.JSONDecodeError):
        return []
    out = []
    use_fp = bool(include_flatpak and HAS_FLATPAK)
    for a in doc.get("apps") or []:
        pkg = a.get("pacman") or ""
        fid = a.get("flatpak") or ""
        if use_fp and fid:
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


def cmd_catalog(include_aur: bool, include_flatpak: bool) -> None:
    cat = _load_catalog()
    inst = _installed()
    fp_inst = _flatpak_installed() if include_flatpak else {}
    cats, featured = _apps_from_catalog(cat, inst, fp_inst, include_aur, include_flatpak)
    reco = _recommended(inst, fp_inst, include_flatpak)
    json.dump({
        "categories": cats,
        "featured": featured,
        "recommended": reco,
        "installedCount": sum(1 for c in cats for a in c["apps"] if a["installed"]),
        "includeAur": include_aur,
        "includeFlatpak": include_flatpak,
        "hasAurHelper": bool(AUR_HELPER),
        "hasFlatpak": HAS_FLATPAK,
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


def cmd_updates(include_aur: bool, include_flatpak: bool) -> None:
    rows = []
    cmd = ["checkupdates"] if shutil.which("checkupdates") else ["pacman", "-Qu"]
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=25)
        for line in (r.stdout or "").splitlines():
            parts = line.split()
            if len(parts) >= 4 and "->" in parts:
                rows.append(_upd_row(parts[0], parts[1], parts[3], "pacman", "pacman"))
            elif len(parts) >= 1:
                rows.append(_upd_row(parts[0], "", "", "pacman", "pacman"))
    except Exception:
        pass
    if include_aur and AUR_HELPER:
        try:
            r = subprocess.run([AUR_HELPER, "-Qua"], capture_output=True, text=True, timeout=30)
            for line in (r.stdout or "").splitlines():
                parts = line.split()
                if len(parts) >= 4 and "->" in parts:
                    rows.append(_upd_row(parts[0], parts[1], parts[3], "aur", "AUR"))
                elif len(parts) >= 1:
                    rows.append(_upd_row(parts[0], "", "", "aur", "AUR"))
        except Exception:
            pass
    if include_flatpak and HAS_FLATPAK:
        try:
            r = subprocess.run(
                ["flatpak", "remote-ls", "--updates", "--columns=application,version"],
                capture_output=True, text=True, timeout=30,
            )
            for line in (r.stdout or "").splitlines():
                parts = line.split(maxsplit=1)
                if not parts:
                    continue
                ver = parts[1] if len(parts) > 1 else ""
                rows.append(_upd_row(parts[0], "", ver, "flatpak", "flatpak"))
        except Exception:
            pass
    json.dump({"updates": rows}, sys.stdout)


def _bad_pkg(p: str) -> bool:
    return (not p) or p.startswith("-") or "/" in p or "\\" in p or "\n" in p


def _plan(action: str, source: str, pkgs: list[str]) -> list[str]:
    """Command for one Store transaction.

    TRK-4222: the Store used to run the backend to completion and then return a
    single JSON boolean. That is not a transaction UI and it cannot show real
    progress. The line-streaming command below is still intentionally honest:
    pacman/yay/flatpak do not expose one common percentage, so the QML shows an
    indeterminate state plus the backend's own live output rather than a fake
    animated progress number.
    """
    src = (source or "pacman").lower()
    act = (action or "install").lower()
    if act not in ("install", "remove", "upgrade"):
        raise ValueError(f"unknown action {action!r}")
    if act != "upgrade":
        pkgs = [p for p in pkgs if not _bad_pkg(p)]
        if not pkgs:
            raise ValueError("bad package")
    if act == "upgrade":
        if src == "flatpak":
            if not HAS_FLATPAK:
                raise RuntimeError("Flatpak is not installed.")
            return ["flatpak", "update", "-y"]
        if src == "aur":
            if not AUR_HELPER:
                raise RuntimeError("No AUR helper (yay or paru).")
            return [AUR_HELPER, "-Syu", "--noconfirm"]
        return ["pkexec", "pacman", "-Syu", "--noconfirm"]
    if act == "remove":
        if src == "flatpak":
            if not HAS_FLATPAK:
                raise RuntimeError("Flatpak is not installed.")
            return ["flatpak", "uninstall", "-y", *pkgs]
        return ["pkexec", "pacman", "-Rns", "--noconfirm", *pkgs]
    if src == "aur":
        helper = AUR_HELPER
        if not helper:
            raise RuntimeError("No AUR helper (yay or paru).")
        return [helper, "-S", "--needed", "--noconfirm", *pkgs]
    if src == "flatpak":
        if not HAS_FLATPAK:
            raise RuntimeError("Flatpak is not installed.")
        return ["flatpak", "install", "-y", "flathub", *pkgs]
    # The existing privileged pkg-helper (validated names, `pacman -S
    # --needed` only) is what polkit's com.nyxus.pkg.manage action allows;
    # plain `pkexec pacman` stays as the fallback where it is missing.
    if os.access(PKG_HELPER, os.X_OK):
        return ["pkexec", PKG_HELPER, "install", *pkgs]
    return ["pkexec", "pacman", "-S", "--needed", "--noconfirm", *pkgs]


def _emit(event: dict) -> None:
    print(json.dumps(event, ensure_ascii=False), flush=True)


def _upgrade_commands(source: str, include_aur: bool, include_flatpak: bool) -> list[list[str]]:
    src = (source or "all").lower()
    cmds: list[list[str]] = []
    if src in ("all", "pacman", "system"):
        cmds.append(_plan("upgrade", "pacman", []))
    if src in ("all", "aur") and include_aur:
        if AUR_HELPER:
            cmds.append([AUR_HELPER, "-Sua", "--noconfirm"])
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


def cmd_transaction(action: str, source: str, pkgs: list[str], include_aur: bool = True, include_flatpak: bool = True) -> None:
    try:
        commands = _upgrade_commands(source, include_aur, include_flatpak) if action == "upgrade" and (source or "").lower() == "all" else [_plan(action, source, pkgs)]
    except Exception as exc:
        _emit({"event": "done", "ok": False, "error": str(exc)})
        return
    for idx, cmd in enumerate(commands):
        _emit({
            "event": "start",
            "action": action,
            "source": source,
            "command": cmd[0],
            "step": idx + 1,
            "steps": len(commands),
            "indeterminate": True,
            "note": "backend output follows; no synthetic percentage",
        })
        try:
            proc = subprocess.Popen(
                cmd,
                stdout=subprocess.PIPE,
                stderr=subprocess.STDOUT,
                stdin=subprocess.DEVNULL,
                text=True,
                errors="replace",
                bufsize=1,
                env=os.environ.copy(),
            )
        except FileNotFoundError as exc:
            _emit({"event": "done", "ok": False, "error": str(exc)})
            return
        assert proc.stdout is not None
        for line in proc.stdout:
            text = line.rstrip("\r\n")
            if text:
                _emit({"event": "line", "text": text})
        rc = proc.wait()
        if rc != 0:
            _emit({"event": "done", "ok": False, "returncode": rc})
            return
    _emit({"event": "done", "ok": True, "returncode": 0})


def cmd_install(source: str, pkgs: list[str]) -> None:
    try:
        r = subprocess.run(
            _plan("install", source, pkgs),
            capture_output=True, text=True, timeout=600,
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
    r = subprocess.run(
        ["pkexec", "pacman", "-Syu", "--noconfirm"],
        capture_output=True, text=True, timeout=900,
    )
    ok = r.returncode == 0
    err = (r.stderr or r.stdout or "")[-400:]
    if ok and include_aur and AUR_HELPER:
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


def _pacman_search(words: list[str], inst: dict[str, str]) -> tuple[list, str]:
    if not shutil.which("pacman"):
        return [], "pacman is not installed"
    try:
        r = subprocess.run(["pacman", "-Ss", *[_ere_escape(w) for w in words]],
                           capture_output=True, text=True, timeout=20)
    except Exception as exc:
        return [], str(exc)
    rows: list = []
    cur = None
    for line in (r.stdout or "").splitlines():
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


def _flatpak_search(words: list[str], fp_inst: dict[str, str]) -> tuple[list, str]:
    if not HAS_FLATPAK:
        return [], "Flatpak is not installed"
    try:
        r = subprocess.run(["flatpak", "search", "--columns=application,name,description,version,remotes",
                            " ".join(words)], capture_output=True, text=True, timeout=25)
    except Exception as exc:
        return [], str(exc)
    rows = []
    for line in (r.stdout or "").splitlines():
        cols = line.split("\t")
        if len(cols) < 2 or "." not in cols[0]:
            continue
        app = cols[0].strip()
        rows.append({"source": "flatpak", "repo": (cols[4].strip() if len(cols) > 4 else "flathub"),
                     "id": app, "name": cols[1].strip() or app, "pkgs": [app],
                     "summary": cols[2].strip() if len(cols) > 2 else "",
                     "version": cols[3].strip() if len(cols) > 3 else "",
                     "installed": app in fp_inst, "installedVersion": fp_inst.get(app, "")})
    return rows, ""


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
        fp_inst = f_fp_inst.result() if f_fp_inst else {}
        f_fp = ex.submit(_flatpak_search, words, fp_inst) if include_flatpak else None
        pac, pac_err = f_pac.result()
        fp, fp_err = f_fp.result() if f_fp else ([], "")
    cats, _featured = _apps_from_catalog(_load_catalog(), inst, fp_inst, include_aur, include_flatpak)
    catalog = []
    for c in cats:
        for a in c["apps"]:
            hay = " ".join([a.get("name") or "", a.get("summary") or "", a.get("id") or "",
                            " ".join(a.get("pkgs") or []), c.get("name") or ""]).lower()
            if all(w in hay for w in words):
                catalog.append(dict(a, category=c.get("name") or ""))
    in_catalog = {p for a in catalog for p in a.get("pkgs") or []}
    pac = [r for r in pac if r["id"] not in in_catalog]
    fp = [r for r in fp if r["id"] not in in_catalog]
    pac.sort(key=lambda r: (_rank(r, q), r["name"]))
    fp.sort(key=lambda r: (_rank(r, q), r["name"].lower()))
    notes = [n for n in (pac_err, fp_err) if n]
    json.dump({"ok": True, "query": q, "catalog": catalog,
               "pacman": pac[:SEARCH_LIMIT], "pacmanTotal": len(pac),
               "flatpak": fp[:SEARCH_LIMIT], "flatpakTotal": len(fp),
               "flatpakOn": include_flatpak, "notes": notes,
               "helper": PKG_HELPER if os.access(PKG_HELPER, os.X_OK) else ""}, sys.stdout)


def cmd_desktop(source: str, pkgs: list[str]) -> None:
    """The launchable .desktop id of an installed package, if it has one."""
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
    except Exception:
        found = ""
    json.dump({"desktop": found}, sys.stdout)


def _flags(argv: list[str]) -> tuple[bool, bool, list[str]]:
    include_aur = True
    include_flatpak = True
    rest: list[str] = []
    for a in argv:
        if a in ("--aur", "--include-aur"):
            include_aur = True
        elif a == "--no-aur":
            include_aur = False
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
    elif op == "upgrade":
        cmd_upgrade(include_aur, include_flatpak)
    else:
        cmd_catalog(include_aur, include_flatpak)
