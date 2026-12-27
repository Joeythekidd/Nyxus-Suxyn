#!/usr/bin/env python3
"""Nyxus Browser engine (Q-022): Settings > Apps > Browser and the `nyxus-chromium` wrapper.

The browser is Chromium. It keeps its own passwords (its local password manager, encrypted by the
browser itself); Nyxus never reads, copies or syncs them. What Nyxus does is choose the launch flags
the wrapper adds, and report which system policies are in force.

  flags -> ~/.config/nyxus/browser/flags   (one flag per line, read by bin/nyxus-chromium; the password
           store is written only when chosen by hand, and the wrapper still refuses the browser's own
           file whenever saved passwords are encrypted by the system keyring)
  theme -> <chromium user-data>/External Extensions/<id>.json   (Chromium cannot load a THEME from
           the command line; an external extension is its supported way. Removing the file makes the
           browser uninstall the theme at its next start, so the switch is reversible.)

Commands (one JSON object on stdout):
  state                      settings, resulting flags, policies in force, theme found, browser version
  apply [--settings JSON]    write the flags file from the settings (JSON given, else settings.json)
  look                       only the theme and new-tab entries, as the saved switches say (nyxus-chromium)
  flags [--settings JSON]    print the flags, one per line, writing nothing
"""
import glob
import json
import os
import subprocess
import sys
import tempfile

HOME = os.path.expanduser("~")
CFG = os.environ.get("XDG_CONFIG_HOME") or os.path.join(HOME, ".config")
DATA = os.environ.get("XDG_DATA_HOME") or os.path.join(HOME, ".local", "share")
NX = os.path.join(CFG, "nyxus")
FLAGS = os.path.join(NX, "browser", "flags")
SETTINGS = os.path.join(NX, "settings.json")
POLICY_DIR = os.environ.get("NYXUS_CHROMIUM_POLICY_DIR", "/etc/chromium/policies/managed")
CHROMIUM_DATA = os.path.join(CFG, "chromium")
NEWTAB_DIRS = [os.environ.get("NYXUS_CHROMIUM_NEWTAB", ""), os.path.join(DATA, "nyxus", "chromium-newtab"),
               "/usr/share/nyxus/chromium-newtab", "/opt/nyxus/share/chromium-newtab"]
THEME_DIRS = [os.environ.get("NYXUS_CHROMIUM_THEME", ""), os.path.join(DATA, "nyxus", "chromium-theme"),
              "/usr/share/nyxus/chromium-theme", "/opt/nyxus/share/chromium-theme"]

DEFAULTS = {
    "br_dark_ui": (True, "bool", None),          # Chromium's own menus and dialogs dark
    "br_dark_pages": (False, "bool", None),      # force dark on pages that have no dark mode (opt-in)
    "br_theme": (True, "bool", None),            # the Nyxus theme: black glass, white text, dark wine
    "br_password_store": ("auto", "str", ("auto", "keyring", "basic")),   # auto = decided by nyxus-chromium at every launch
    "br_newtab": ("nyxus", "str", ("nyxus", "default")),             # the themed new-tab page
    "br_startup": ("newtab", "str", ("newtab", "restore")),
    "br_wayland": (True, "bool", None),
}


def normalise(raw):
    raw = raw if isinstance(raw, dict) else {}
    out = {}
    for k, (d, kind, allowed) in DEFAULTS.items():
        v = raw.get(k, d)
        if kind == "bool":
            v = v if isinstance(v, bool) else str(v).lower() in ("1", "true", "yes", "on")
        else:
            v = str(v)
            if allowed and v not in allowed:
                v = d
        out[k] = v
    return out


def read_settings():
    try:
        with open(SETTINGS, encoding="utf-8") as f:
            return normalise(json.load(f))
    except (OSError, ValueError):
        return normalise({})


def _pack_dir(dirs, crx, idfile):
    for d in dirs:
        if d and all(os.path.isfile(os.path.join(d, n)) for n in (crx, idfile, "manifest.json")):
            return d
    return ""


def theme_dir():
    """A directory holding the packed theme: nyxus-theme.crx + theme.id + manifest.json."""
    return _pack_dir(THEME_DIRS, "nyxus-theme.crx", "theme.id")


def newtab_dir():
    """A directory holding the packed new-tab page: nyxus-newtab.crx + newtab.id + manifest.json."""
    return _pack_dir(NEWTAB_DIRS, "nyxus-newtab.crx", "newtab.id")


def _ext_file(d, idfile):
    with open(os.path.join(d, idfile), encoding="utf-8") as f:
        tid = f.read().strip()
    if len(tid) != 32 or not tid.isalpha() or not tid.islower():
        raise ValueError("bad extension id")
    return os.path.join(CHROMIUM_DATA, "External Extensions", tid + ".json")


def theme_ext_file(d):
    return _ext_file(d, "theme.id")


# An extension's id is made from its signing key. The keys of 1.0 were throw-away ones, so when the colours changed
# (T-0208, 2026-12-24) both got a new id. Without this an updated desktop would keep the old entry beside the new one:
# two themes, two new-tab pages. Taking the entry away makes Chromium uninstall the old one at its next start.
RETIRED = {"theme.id": ("dmkibbohdadhbpaklbdhmggckfjddkmh",), "newtab.id": ("aaekdedidmdhbpnhngoaagikhlmghina",)}


def _drop_retired(d, idfile, crx):
    """Withdraw the entry of an id we used before. Only when it is ours: it names our own packed file."""
    now = _ext_file(d, idfile)
    for old in RETIRED.get(idfile, ()):
        path = os.path.join(CHROMIUM_DATA, "External Extensions", old + ".json")
        if path == now:
            continue
        try:
            with open(path, encoding="utf-8") as f:
                doc = json.load(f)
            if isinstance(doc, dict) and os.path.basename(str(doc.get("external_crx", ""))) == crx:
                os.unlink(path)
        except (OSError, ValueError):
            pass


def _sync_ext(d, idfile, crx, on):
    """Register (or withdraw) a packed extension. Touches ONLY our own <id>.json in External Extensions."""
    if not d:
        return "missing"
    _drop_retired(d, idfile, crx)
    path = _ext_file(d, idfile)
    if not on:
        try:
            os.unlink(path)
            return "removed"
        except FileNotFoundError:
            return "off"
    with open(os.path.join(d, "manifest.json"), encoding="utf-8") as f:
        ver = str(json.load(f).get("version", "1.0"))
    doc = json.dumps({"external_crx": os.path.join(d, crx), "external_version": ver}, indent=1) + "\n"
    try:
        if open(path, encoding="utf-8").read() == doc:
            return "on"
    except OSError:
        pass
    _atomic_write(path, doc)
    return "on"


def sync_theme(on):
    return _sync_ext(theme_dir(), "theme.id", "nyxus-theme.crx", on)


def sync_newtab(on):
    return _sync_ext(newtab_dir(), "newtab.id", "nyxus-newtab.crx", on)


def keyring_answers():
    """True when a Secret Service (the system keyring) answers. Reads nothing: it asks for an item
    that cannot exist, so 'not found' means the service is there and any other failure means it is not."""
    if os.environ.get("NYXUS_KEYRING") in ("up", "down"):
        return os.environ["NYXUS_KEYRING"] == "up"
    try:
        r = subprocess.run(["secret-tool", "lookup", "nyxus-probe", "none"], capture_output=True, text=True, timeout=4)
    except (OSError, subprocess.SubprocessError):
        return False
    return r.returncode == 1 and not r.stderr.strip()


# The password files of every browser profile. Chromium keeps saved logins in "Login Data" and the
# account store in "Login Data For Account"; a write-ahead log or rollback journal can hold rows
# that are not in the main file yet.
LOGIN_FILES = ("Login Data", "Login Data For Account")
SIDE_FILES = ("-wal", "-journal")
PROTECTED = ("keyring", "unknown")   # stores that must never be put on the browser's own file


def _profile_dirs():
    out = []
    d = os.path.join(CHROMIUM_DATA, "Default")
    if os.path.lexists(d):
        out.append(d)
    out += sorted(glob.glob(os.path.join(glob.escape(CHROMIUM_DATA), "Profile *")))
    return out


def _raw_has_v11(paths):
    """True/False when every file could be read; None when one could not."""
    for p in paths:
        try:
            with open(p, "rb") as f:
                if b"v11" in f.read():
                    return True
        except OSError:
            return None
    return False


def _scan_file(src):
    """(v11 count, v10 count) of one password file, or None when it cannot be read with certainty.
    Only the 3-byte prefix of each entry is read; a password is never decrypted, kept or printed."""
    import shutil
    import sqlite3
    sides = [src + s for s in SIDE_FILES if os.path.lexists(src + s)]
    tmp = tempfile.mkdtemp(prefix="ld-")
    try:
        cp = os.path.join(tmp, "ld.db")
        shutil.copyfile(src, cp)
        for s in sides:
            shutil.copyfile(s, cp + s[len(src):])
        con = sqlite3.connect(cp)
        try:
            rows = dict((bytes(r[0]), r[1]) for r in
                        con.execute("select substr(password_value,1,3), count(*) from logins group by 1"))
        finally:
            con.close()
        v11, v10 = rows.get(b"v11", 0), rows.get(b"v10", 0)
        if not v11 and _raw_has_v11([src] + sides) is not False:
            # the launcher looks for the bytes "v11" anywhere in the file (it has no sqlite); when it
            # would find them, or the file cannot be read again, this side does not claim otherwise
            return None
        return v11, v10
    except (OSError, sqlite3.Error):
        # A torn copy, a bad header or a file that cannot be copied: look for the prefix bytes in
        # place. Found = keyring; anything else stays UNKNOWN (never "no passwords").
        raw = _raw_has_v11([src] + sides)
        return (1, 0) if raw else None
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def profile_scan():
    """{"store": keyring|basic|none|unknown, "v11": n, "v10": n}.
    keyring = at least one entry is encrypted by the system keyring (v11). unknown = a profile folder
    or password file could not be read: it is treated exactly like keyring everywhere. basic = only
    entries written by the browser's own store (v10). none = readable, nothing saved (or no profile)."""
    v11 = v10 = 0
    unknown = False
    if os.path.lexists(CHROMIUM_DATA) and not os.access(CHROMIUM_DATA, os.R_OK | os.X_OK):
        return {"store": "unknown", "v11": 0, "v10": 0}
    for d in _profile_dirs():
        if not os.access(d, os.R_OK | os.X_OK):
            unknown = True
            continue
        for name in LOGIN_FILES:
            src = os.path.join(d, name)
            if not os.path.lexists(src):
                continue
            r = _scan_file(src) if os.path.isfile(src) else None
            if r is None:
                unknown = True
            else:
                v11 += r[0]
                v10 += r[1]
    store = "keyring" if v11 else ("unknown" if unknown else ("basic" if v10 else "none"))
    return {"store": store, "v11": v11, "v10": v10}


def profile_store():
    return profile_scan()["store"]


def effective_store(choice, have=None):
    """The store the browser gets if it starts NOW: 'gnome-libsecret' or 'basic'. This mirrors the
    launch-time decision in bin/nyxus-chromium, which is the one that counts.
      * Saved passwords encrypted by the keyring (or a password file that cannot be read) always
        get the keyring, whatever was chosen: the browser's own file cannot read them.
      * Automatic uses the keyring when one answers. Only with no keyring answering AND nothing to
        protect does it use the browser's own file, for that one run. Chromium on Linux reads
        entries saved by its own file (v10) under the keyring store too, so nothing is lost when
        the keyring comes back.
      * System keyring is always the keyring; Browser's own file is honoured only when no saved
        password needs the keyring."""
    have = have or profile_store()
    if have in PROTECTED:
        return "gnome-libsecret"
    if choice == "basic":
        return "basic"
    if choice == "keyring" or keyring_answers():
        return "gnome-libsecret"
    return "basic"


def store_flag(choice, have=None):
    """The --password-store line for the FLAGS FILE, or None. Automatic writes none: the wrapper
    decides at every launch, so a temporary fallback can never become permanent."""
    if choice == "keyring":
        return "--password-store=gnome-libsecret"
    if choice == "basic":
        have = have or profile_store()
        return "--password-store=" + ("gnome-libsecret" if have in PROTECTED else "basic")
    return None


def flags_for(s, have=None):
    s = normalise(s)
    f = []
    if s["br_dark_ui"]:
        f.append("--force-dark-mode")
    feats = []
    if s["br_dark_ui"]:
        feats.append("WebUIDarkMode")
    if s["br_dark_pages"]:
        feats.append("WebContentsForceDark")
    if feats:
        f.append("--enable-features=" + ",".join(feats))
    sf = store_flag(s["br_password_store"], have)
    if sf:
        f.append(sf)
    if s["br_wayland"]:
        f.append("--ozone-platform-hint=auto")
    if s["br_startup"] == "restore":
        f.append("--restore-last-session")
    return f


def policies():
    """What the system policy files say. Underscore keys are comments."""
    out = []
    for path in sorted(glob.glob(os.path.join(POLICY_DIR, "*.json"))):
        try:
            with open(path, encoding="utf-8") as fh:
                doc = json.load(fh)
        except (OSError, ValueError):
            out.append({"file": os.path.basename(path), "error": True, "keys": {}})
            continue
        out.append({"file": os.path.basename(path), "error": False,
                    "keys": {k: v for k, v in doc.items() if not k.startswith("_")}})
    return out


def merged_policy():
    m = {}
    for p in policies():
        m.update(p["keys"])
    return m


def _atomic_write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".tmp-")
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(tmp, path)


def apply_settings(s):
    scan = profile_scan()
    f = flags_for(s, scan["store"])
    _atomic_write(FLAGS, "# GENERATED by Settings > Apps > Browser (browser-io.py)\n"
                         "# No --password-store line means Automatic: nyxus-chromium decides it at every launch.\n"
                  + "\n".join(f) + "\n")
    n = normalise(s)
    theme = sync_theme(n["br_theme"])
    newtab = sync_newtab(n["br_newtab"] == "nyxus")
    return {"ok": True, "flags": f, "file": FLAGS, "theme": theme, "newtab": newtab,
            "basic_refused": n["br_password_store"] == "basic" and scan["store"] in PROTECTED}


def apply_look():
    """The theme and new-tab entries only, for the launcher. Writes no flags file, so it can not change
    how passwords are stored. A settings file that is there but can not be read raises: guessing the
    defaults could bring back a theme somebody switched off."""
    try:
        with open(SETTINGS, encoding="utf-8") as f:
            s = normalise(json.load(f))
    except FileNotFoundError:
        s = normalise({})
    return {"ok": True, "theme": sync_theme(s["br_theme"]), "newtab": sync_newtab(s["br_newtab"] == "nyxus")}


def version():
    try:
        r = subprocess.run(["chromium", "--version"], capture_output=True, text=True, timeout=10)
        return r.stdout.strip().replace("Chromium ", "").split(" ")[0] if r.returncode == 0 else ""
    except (OSError, subprocess.SubprocessError):
        return ""


def default_browser():
    try:
        r = subprocess.run(["xdg-mime", "query", "default", "x-scheme-handler/https"],
                           capture_output=True, text=True, timeout=5)
        return r.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return ""


def state():
    s = read_settings()
    pol = merged_policy()
    scan = profile_scan()
    choice = s["br_password_store"]
    return {"ok": True, "settings": s, "flags": flags_for(s, scan["store"]), "policies": policies(),
            "https_only": pol.get("HttpsOnlyMode") == "force_enabled",
            "safe_browsing": bool(pol.get("SafeBrowsingEnabled")),
            "password_manager": pol.get("PasswordManagerEnabled", True) is not False,
            "leak_check": bool(pol.get("PasswordLeakDetectionEnabled", False)),
            "frame_colour": str(pol.get("BrowserThemeColor", "")),
            "theme": theme_dir(), "newtab": newtab_dir(),
            "keyring_ok": keyring_answers(), "profile_store": scan["store"],
            "saved_keyring": scan["v11"], "saved_own": scan["v10"],
            "store_now": effective_store(choice, scan["store"]),
            "basic_refused": choice == "basic" and scan["store"] in PROTECTED,
            "version": version(), "default": default_browser()}


def main(argv):
    cmd = argv[0] if argv else "state"
    given = None
    if "--settings" in argv:
        try:
            given = json.loads(argv[argv.index("--settings") + 1])
        except (ValueError, IndexError):
            print(json.dumps({"ok": False, "error": "bad --settings"}))
            return 1
    try:
        if cmd == "state":
            out = state()
        elif cmd == "look":
            out = apply_look()
        elif cmd == "apply":
            out = apply_settings(given if given is not None else read_settings())
        elif cmd == "flags":
            print("\n".join(flags_for(given if given is not None else read_settings())))
            return 0
        else:
            raise ValueError("unknown command %s" % cmd)
    except (ValueError, OSError) as e:
        print(json.dumps({"ok": False, "error": str(e) or e.__class__.__name__}))
        return 1
    print(json.dumps(out))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
