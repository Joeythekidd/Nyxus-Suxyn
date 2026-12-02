#!/usr/bin/env python3
"""polkit-io.py — read-only facts for the Nyxus password prompt (PolkitSheet.qml, audit B1, 2026-12-02).

    polkit-io.py info ACTION_ID [MESSAGE]   -> one JSON line: what is asking and what it will run
    polkit-io.py who NAME                   -> one JSON line: real name + account picture of NAME

Never writes, never talks to D-Bus, never asks for anything. Everything comes from:
  * the action's own .policy file in /usr/share/polkit-1/actions (description, vendor, exec.path),
  * /proc (the newest `pkexec` process: its program and the app that started it),
  * /etc/passwd via pwd, ~/.face and /var/lib/AccountsService/icons/NAME.
The polkit agent API in Quickshell 0.3.2 does not hand the prompt the caller's details (the
`polkit.subject-pid` detail), so "Requested by" is read from /proc and is labelled as such. It is
display-only: the decision is still polkitd's, the password still goes to PAM.
"""
import glob
import json
import os
import pwd
import sys
import time
import xml.etree.ElementTree as ET

ACTIONS_DIR = os.environ.get("NYXUS_POLKIT_ACTIONS", "/usr/share/polkit-1/actions")

# Friendly names for the programs that ask most often. Key = the basename of the requesting
# process's program (interpreter scripts: the script's basename).
KNOWN_APPS = {
    "nyxus_settings.py": "Nyxus Settings",
    "nyxus-settings": "Nyxus Settings",
    "quickshell": "Nyxus",
    "qs": "Nyxus",
    "store-io.py": "Nyxus Store",
    "hardware-io.py": "Nyxus Hardware",
    "settings-io.py": "Nyxus Settings",
    "calamares": "Nyxus Installer",
    "gparted": "GParted",
    "timeshift-launcher": "Timeshift",
    "timeshift-gtk": "Timeshift",
    "pamac-manager": "Software",
    "ghostty": "Terminal",
    "kitty": "Terminal",
    "alacritty": "Terminal",
    "foot": "Terminal",
    "bash": "Terminal",
    "zsh": "Terminal",
    "fish": "Terminal",
    "sh": "a script",
    "systemd": "the system",
}
# When polkit is asked by a D-Bus service (no pkexec process), the action id says which part of the
# system is asking. Longest prefix wins.
SERVICE_BY_PREFIX = [
    ("org.freedesktop.udisks2.", "Disks"),
    ("org.freedesktop.systemd1.", "System services"),
    ("org.freedesktop.login1.", "Power and sessions"),
    ("org.freedesktop.NetworkManager.", "Network"),
    ("org.freedesktop.packagekit.", "Software updates"),
    ("org.freedesktop.Flatpak.", "Flatpak"),
    ("org.freedesktop.fwupd.", "Firmware updates"),
    ("org.freedesktop.timedate1.", "Date and time"),
    ("org.freedesktop.hostname1.", "Computer name"),
    ("org.freedesktop.locale1.", "Language and region"),
    ("org.freedesktop.accounts.", "Users and accounts"),
    ("org.freedesktop.home1.", "Home directories"),
    ("org.freedesktop.machine1.", "Virtual machines"),
    ("org.freedesktop.ModemManager1.", "Mobile broadband"),
    ("org.freedesktop.color-manager.", "Colour profiles"),
    ("org.fedoraproject.FirewallD1", "Firewall"),
    ("org.bluez.", "Bluetooth"),
    ("net.reactivated.fprint.", "Fingerprint reader"),
    ("org.debian.pcsc-lite.", "Smart cards"),
    ("io.snapcraft.", "Snap packages"),
    ("com.nyxus.settings.", "Nyxus Settings"),
    ("com.nyxus.account", "Nyxus Settings · Account"),
    ("com.nyxus.backup", "Nyxus Backup"),
    ("com.nyxus.firewall", "Nyxus Firewall"),
    ("com.nyxus.hwcaps", "Nyxus Hardware"),
    ("com.nyxus.install", "Nyxus Installer"),
    ("com.nyxus.login", "Nyxus Settings · Login screen"),
    ("com.nyxus.parental", "Nyxus Parental controls"),
    ("com.nyxus.pkg", "Nyxus Store"),
    ("com.nyxus.plymouth", "Nyxus Settings · Boot screen"),
    ("com.nyxus.sound", "Nyxus Sound"),
    ("com.nyxus.update", "Nyxus Updates"),
    ("com.nyxus.usbwatch", "Nyxus USB"),
    ("com.nyxus.widevine", "Nyxus Media"),
    ("com.nyxus.", "Nyxus"),
    ("dev.nyxus.", "Nyxus"),
    ("org.freedesktop.policykit.exec", ""),     # pkexec: the program itself is the answer
]

PKEXEC_OPTS_WITH_ARG = {"--user", "-u"}


def _text(el):
    return (el.text or "").strip() if el is not None else ""


def _pick_lang(elems):
    """the untranslated (no xml:lang) element wins; the user's language next if it is present."""
    lang = (os.environ.get("LANG", "") or "").split(".")[0]
    plain, local = None, None
    for e in elems:
        l = e.get("{http://www.w3.org/XML/1998/namespace}lang")
        if not l and plain is None:
            plain = e
        elif l and lang and (l == lang or l == lang.split("_")[0]) and local is None:
            local = e
    return _text(local if local is not None else plain)


def action_facts(action_id):
    """the <action> block for ACTION_ID from the installed .policy files ({} if not found)."""
    for path in sorted(glob.glob(os.path.join(ACTIONS_DIR, "*.policy"))):
        try:
            root = ET.parse(path).getroot()
        except (ET.ParseError, OSError):
            continue
        for act in root.iter("action"):
            if act.get("id") != action_id:
                continue
            ann = {}
            for a in act.findall("annotate"):
                ann[a.get("key", "")] = _text(a)
            defaults = act.find("defaults")
            return {
                "policy_file": os.path.basename(path),
                "vendor": _text(root.find("vendor")) or _text(act.find("vendor")),
                "vendor_url": _text(root.find("vendor_url")) or _text(act.find("vendor_url")),
                "description": _pick_lang(act.findall("description")),
                "policy_message": _pick_lang(act.findall("message")),
                "exec_path": ann.get("org.freedesktop.policykit.exec.path", ""),
                "allow_active": _text(defaults.find("allow_active")) if defaults is not None else "",
            }
    return {}


def _read(path, binary=False):
    try:
        with open(path, "rb" if binary else "r") as f:
            return f.read()
    except OSError:
        return b"" if binary else ""


def _cmdline(pid):
    raw = _read("/proc/%d/cmdline" % pid, binary=True)
    return [a.decode("utf-8", "replace") for a in raw.split(b"\0") if a]


def _stat(pid):
    """(comm, ppid, start_ticks) from /proc/PID/stat, or None."""
    s = _read("/proc/%d/stat" % pid)
    if not s:
        return None
    r = s.rfind(")")
    comm = s[s.find("(") + 1:r]
    rest = s[r + 2:].split()
    try:
        return comm, int(rest[1]), int(rest[19])
    except (IndexError, ValueError):
        return None


def _boot_time():
    for line in _read("/proc/stat").splitlines():
        if line.startswith("btime "):
            return int(line.split()[1])
    return 0


def _app_name(argv, comm):
    """a person's name for a process: the known table, else the program's basename, capitalised."""
    cands = []
    if argv:
        cands.append(os.path.basename(argv[0]))
        # an interpreter running a script: the script names the app
        if os.path.basename(argv[0]).startswith(("python", "perl", "ruby", "node", "bash", "sh")):
            for a in argv[1:]:
                if not a.startswith("-"):
                    cands.insert(0, os.path.basename(a))
                    break
    cands.append(comm)
    for c in cands:
        if c in KNOWN_APPS:
            return KNOWN_APPS[c]
    base = cands[0] if cands else comm
    base = base.rsplit(".", 1)[0] if base.endswith((".py", ".sh")) else base
    return base[:1].upper() + base[1:] if base else ""


def pkexec_requester(message):
    """the newest pkexec started in the last 2 minutes (preferring the one whose program is
    named in polkit's own message): its program + the app that started it."""
    hz = os.sysconf("SC_CLK_TCK") or 100
    boot = _boot_time()
    now = time.time()
    best = None
    for d in os.listdir("/proc"):
        if not d.isdigit():
            continue
        pid = int(d)
        st = _stat(pid)
        if not st or st[0] != "pkexec":
            continue
        started = boot + st[2] / hz
        if now - started > 120:
            continue
        argv = _cmdline(pid)
        prog = []
        i = 1
        while i < len(argv):
            a = argv[i]
            if a in PKEXEC_OPTS_WITH_ARG:
                i += 2
                continue
            if a.startswith("-") and not prog:
                i += 1
                continue
            prog = argv[i:]
            break
        named = bool(prog) and bool(message) and prog[0] in message
        score = (1 if named else 0, started)
        if best is None or score > best[0]:
            best = (score, pid, st[1], prog)
    if best is None:
        return {}
    _, pid, ppid, prog = best
    pst = _stat(ppid)
    pargv = _cmdline(ppid)
    # a `sh -c` wrapper between the app and pkexec: name the app above it
    if pst and pst[0] in ("sh", "bash", "dash") and len(pargv) > 1 and pargv[1] == "-c":
        gp = _stat(pst[1])
        if gp:
            ppid, pst, pargv = pst[1], gp, _cmdline(pst[1])
    return {
        "pid": pid,
        "program": prog[0] if prog else "",
        "command_line": " ".join(prog)[:400],
        "parent_pid": ppid,
        "parent_name": _app_name(pargv, pst[0] if pst else ""),
        "parent_cmd": " ".join(pargv)[:240],
    }


def service_name(action_id):
    best = ("", None)
    for pre, name in SERVICE_BY_PREFIX:
        if action_id.startswith(pre) and len(pre) > len(best[0]):
            best = (pre, name)
    return best[1]


def cmd_info(action_id, message):
    facts = action_facts(action_id)
    out = {"action_id": action_id, "action": facts}
    req = pkexec_requester(message) if action_id == "org.freedesktop.policykit.exec" or facts.get("exec_path") else {}
    out["requester"] = req
    svc = service_name(action_id)
    if req.get("parent_name"):
        app = req["parent_name"]
    elif svc:
        app = svc
    elif svc is None and facts.get("vendor"):
        app = facts["vendor"]
    else:
        app = ""
    out["app"] = app
    out["program"] = req.get("command_line") or facts.get("exec_path", "")
    return out


def cmd_who(name):
    out = {"name": name, "real": "", "avatar": "", "uid": -1}
    try:
        pw = pwd.getpwnam(name)
        out["uid"] = pw.pw_uid
        out["real"] = pw.pw_gecos.split(",")[0].strip()
        home = pw.pw_dir
    except KeyError:
        home = ""
    cands = []
    if home and os.getuid() == out["uid"]:
        cands.append(os.path.join(home, ".face"))
    cands.append("/var/lib/AccountsService/icons/" + name)
    if home:
        cands.append(os.path.join(home, ".face"))
    for c in cands:
        try:
            if os.path.isfile(c) and os.access(c, os.R_OK) and os.path.getsize(c) > 0:
                out["avatar"] = c
                break
        except OSError:
            pass
    return out


def main(argv):
    if len(argv) >= 3 and argv[1] == "info":
        print(json.dumps(cmd_info(argv[2], argv[3] if len(argv) > 3 else "")))
        return 0
    if len(argv) >= 3 and argv[1] == "who":
        print(json.dumps(cmd_who(argv[2])))
        return 0
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
