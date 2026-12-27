#!/usr/bin/env python3
"""polkit-io.py — read-only facts for the Nyxus password prompt (PolkitSheet.qml, audit B1, 2026-12-02).

    polkit-io.py info ACTION_ID [MESSAGE]   -> one JSON line: what is asking and what it will run
    polkit-io.py who NAME                   -> one JSON line: real name + account picture of NAME

Never writes, never talks to D-Bus, never asks for anything. Everything comes from:
  * the action's own .policy file in /usr/share/polkit-1/actions (description, vendor, exec.path),
  * polkit's own message, which names the program pkexec is about to run,
  * /proc (the waiting pkexec: its arguments, and the program that started it),
  * /etc/passwd via pwd, ~/.face and /var/lib/AccountsService/icons/NAME.
The polkit agent API in Quickshell 0.3.2 does not hand the prompt the caller's details (the
`polkit.subject-pid` detail), so "Requested by" is read from /proc and is labelled as such. It is
display-only: the decision is still polkitd's, the password still goes to PAM.

WHAT MAY BE SHOWN (T-0096 / D6). Any program of this user can ask for a password, and it chooses its own
process name and arguments. So a name a program gave itself is never shown as a fact:
  * the title ("Allow X to make changes?") comes from the action id or its installed policy, never from a
    process;
  * the program is the one the policy names, or the one in polkit's message. Its arguments are added only
    when every waiting pkexec that is running it agrees on them;
  * "Requested by" is the real file of the program that started pkexec (/proc/PID/exe, which the kernel
    writes), or nothing when that is not certain;
  * every character that could hide, reorder or restyle text is written out, "\\n" for a line break
    (shown()). Nothing is cut off without saying so.
"""
import glob
import json
import os
import pwd
import re
import shlex
import sys
import xml.etree.ElementTree as ET

ACTIONS_DIR = os.environ.get("NYXUS_POLKIT_ACTIONS", "/usr/share/polkit-1/actions")

PROC = "/proc"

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
# Programs that only start another one. When pkexec was started by one of these, the program above it is named as well.
WRAPPERS = {"/usr/bin/" + n for n in ("bash", "dash", "env", "nice", "nohup", "setsid", "sh", "timeout", "zsh")}
LONGEST = 4000      # characters of a command line that are shown; beyond it the middle is left out, and that is said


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


def shown(text):
    """TEXT as one line in which nothing can pretend to be something else.

    Line breaks, terminal colours (ESC), characters that change the reading direction, zero-width and other
    invisible ones, and spaces that are not the ordinary space are written as \\n, \\x1b, \\u202e. So is "<",
    because the prompt's labels would take <b> or <img> as styling. Letters of every language stay.
    """
    out = []
    for i, ch in enumerate(text):
        if ch == "\\":
            out.append("\\\\")
        elif not ch.isprintable() or ch == "<" or text.startswith("&lt;", i):
            n = ord(ch)
            out.append({"\n": "\\n", "\r": "\\r", "\t": "\\t"}.get(ch)
                       or ("\\x%02x" % n if n < 0x100 else "\\u%04x" % n if n < 0x10000 else "\\U%08x" % n))
        else:
            out.append(ch)
    line = "".join(out)
    if len(line) > LONGEST:
        gone = len(line) - LONGEST
        line = "%s [... %d characters are not shown ...] %s" % (line[:LONGEST - 1000], gone, line[-1000:])
    return line


def _cmdline(pid):
    try:
        with open("%s/%d/cmdline" % (PROC, pid), "rb") as f:
            raw = f.read()
    except OSError:
        return []
    # surrogateescape: a byte that is not UTF-8 stays visible in shown()
    return raw.removesuffix(b"\0").decode("utf-8", "surrogateescape").split("\0") if raw else []


def _ids(pid):
    """(parent pid, real uid, effective uid), as the kernel reports them, or None."""
    found = {}
    try:
        with open("%s/%d/status" % (PROC, pid), encoding="utf-8", errors="replace") as f:
            for line in f:
                key, _, rest = line.partition(":")
                if key in ("PPid", "Uid"):
                    found[key] = [int(n) for n in rest.split()]
        return found["PPid"][0], found["Uid"][0], found["Uid"][1]
    except (OSError, KeyError, ValueError, IndexError):
        return None


def _program_of(argv):
    """[program, its arguments...] of a pkexec command line."""
    i = 1
    while i < len(argv) and argv[i].startswith("-"):
        i += 2 if argv[i] in PKEXEC_OPTS_WITH_ARG else 1
    return argv[i:]


def program_from_message(message):
    """The absolute path in pkexec's "Authentication is needed to run `/path' as the super user", or ""."""
    m = re.search(r"[`'\u2018\u201c](/.+)['\u2019\u201d]\s+as\b", message or "", re.S)
    return m.group(1) if m else ""


def _same_program(typed, path):
    """Is TYPED (what pkexec was given) the program at PATH (what polkit says will run)?"""
    if typed == path:
        return True
    # pkexec looks a bare name up in PATH and polkit's message has the result
    return "/" not in typed and typed == os.path.basename(path)


def _started_by(pid):
    """[(pid, real file)] of process PID and, past WRAPPERS, of what started it. Ends where nothing certain is known:
    systemd takes over a process whose starter has ended, so it says nothing about who asked."""
    chain = []
    while pid > 1 and len(chain) < 8:
        try:
            exe = os.readlink("%s/%d/exe" % (PROC, pid))
        except OSError:
            break
        if os.path.basename(exe) == "systemd":
            break
        chain.append((pid, exe))
        ids = _ids(pid)
        if exe not in WRAPPERS or ids is None:
            break
        pid = ids[0]
    return chain


def pkexec_requester(program):
    """The pkexec that is waiting to run PROGRAM: {"command_line", "parent_pid", "parent_name"}, each only if certain.

    Which process is it? Not "the one called pkexec": everybody can name a process that. pkexec belongs to root and
    was started by somebody else (setuid), and a program cannot give itself that. Other setuid programs can be started
    with made-up arguments though, so when the ones that fit do not all say the same, nothing of it is shown.
    """
    if not program:
        return {}
    fits = []
    for d in os.listdir(PROC):
        ids = _ids(int(d)) if d.isdigit() else None
        if ids is None or ids[2] != 0 or ids[1] == 0:
            continue
        run = _program_of(_cmdline(int(d)))
        if run and _same_program(run[0], program):
            fits.append((int(d), ids[0], run[1:]))
    if not fits or any(f[2] != fits[0][2] for f in fits):
        return {}
    out = {"program": shown(program),
           "command_line": shown(" ".join([shlex.quote(program)] + [shlex.quote(a) for a in fits[0][2]]))}
    chain = _started_by(fits[0][1]) if len({f[1] for f in fits}) == 1 else []
    if chain:
        names = [shown(exe) for _pid, exe in reversed(chain)]
        out.update(pid=fits[0][0], parent_pid=chain[-1][0],
                   parent_name=names[0] + (" (through %s)" % ", ".join(names[1:]) if names[1:] else ""))
    return out


def service_name(action_id):
    best = ("", None)
    for pre, name in SERVICE_BY_PREFIX:
        if action_id.startswith(pre) and len(pre) > len(best[0]):
            best = (pre, name)
    return best[1]


def cmd_info(action_id, message):
    facts = action_facts(action_id)
    program = ""
    if action_id == "org.freedesktop.policykit.exec" or facts.get("exec_path"):
        program = facts.get("exec_path") or program_from_message(message)
    req = pkexec_requester(program)
    svc = service_name(action_id)
    # None: an action this list does not know, so whoever installed the policy names it. "" (plain pkexec): nobody can.
    app = facts.get("vendor", "") if svc is None else svc
    return {"action_id": action_id, "action": {k: shown(v) for k, v in facts.items()},
            "requester": req, "app": shown(app),
            "program": req.get("command_line") or shown(program)}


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
