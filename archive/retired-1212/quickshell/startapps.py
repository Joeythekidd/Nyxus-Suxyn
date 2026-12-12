#!/usr/bin/env python3
"""startapps.py - which Start launchers point at a program this machine does not have (start-allapps).

  startapps.py dead [BIN ...]
      JSON {"missing": [BIN, ...], "deadIds": [desktop id, ...]}
      missing  the BINs that are not here: an absolute path must be an executable file, a bare name must
               be on PATH (this process's PATH, the one Start launches with).
      deadIds  every installed .desktop entry whose TryExec= program is not here, by desktop id WITHOUT the
               ".desktop" suffix (the id Quickshell's DesktopEntries gives: "Asphalt Legends", "vendor-app"). The applications/ folders
               of XDG_DATA_HOME, then XDG_DATA_DIRS, are read in that order and the FIRST file for an id wins
               (as the desktop-entry spec says), so a user's own copy without TryExec is never written off
               because of a system copy that has one.

Start (Launcher.qml) runs this once at load, when the installed-app list changes (an install or a removal
rewrites the applications folders) and at most every ten minutes on open: never a PATH scan per keystroke
or per open. Read only: nothing is run, written or deleted.
"""
import json, os, shutil, sys

APP_DEPTH = 3       # applications/<vendor>/<sub>/x.desktop is as deep as real packages go


def found(prog):
    prog = str(prog or "").strip()
    if not prog:
        return True                 # nothing named: nothing to hide for
    if "/" in prog:
        return os.path.isfile(prog) and os.access(prog, os.X_OK)
    return shutil.which(prog) is not None


def app_dirs(env=None):
    env = os.environ if env is None else env
    home = env.get("HOME") or os.path.expanduser("~")
    first = env.get("XDG_DATA_HOME") or os.path.join(home, ".local", "share")
    rest = (env.get("XDG_DATA_DIRS") or "/usr/local/share:/usr/share").split(":")
    out, seen = [], set()
    for d in [first] + rest:
        if not d:
            continue
        a = os.path.join(d, "applications")
        if a not in seen and os.path.isdir(a):
            seen.add(a)
            out.append(a)
    return out


def try_exec(path):
    """TryExec= of the [Desktop Entry] group, '' when there is none; None for a Hidden entry or an unreadable file."""
    grp, tx = "", ""
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            for ln in f:
                s = ln.strip()
                if s.startswith("["):
                    if grp == "Desktop Entry":
                        break
                    grp = s[1:-1] if s.endswith("]") else ""
                elif grp == "Desktop Entry":
                    if s.startswith("TryExec="):
                        tx = s[8:].strip()
                    elif s.replace(" ", "").lower() == "hidden=true":
                        return None
    except OSError:
        return None
    return tx


def desktop_files(adir):
    base = adir.rstrip("/") + "/"
    for root, dirs, files in os.walk(adir):
        if root[len(base):].count("/") >= APP_DEPTH - 1:
            dirs[:] = []
        dirs.sort()
        for n in sorted(files):
            if n.endswith(".desktop"):
                p = os.path.join(root, n)
                yield p[len(base):-len(".desktop")].replace("/", "-"), p


def dead_ids(env=None):
    seen, dead = set(), []
    for adir in app_dirs(env):
        for did, p in desktop_files(adir):
            if did in seen:
                continue
            seen.add(did)
            tx = try_exec(p)
            if tx and not found(tx):
                dead.append(did)
    return dead


def main(argv):
    if not argv or argv[0] != "dead":
        print(__doc__.strip(), file=sys.stderr)
        return 2
    bins, seen = [], set()
    for b in argv[1:]:
        if b and b not in seen:
            seen.add(b)
            bins.append(b)
    print(json.dumps({"missing": [b for b in bins if not found(b)], "deadIds": dead_ids()}))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
