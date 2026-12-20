#!/usr/bin/env python3
"""Condition I/O — the WATCHING half of the system, read-only.

Commands (each prints one JSON document):
  updates            pending packages (nyxus-update --json, else checkupdates) + restart-needed flags
  history [DAYS]     what pacman installed / upgraded / removed, grouped by transaction (pacman.log)
  health [full]      nyxus-doctor --json [--fast unless "full"]
  backup             nyxus-backup status --json + snapshot visibility + the backup log tail
  protection         nyxus-hemera status/vault/history/defs (all --json)
  reliability [DAYS] a Reliability-Monitor timeline: boots, crashes (coredumps), failed units,
                     error-level journal lines per day, updates per day, unclean shutdowns
  crash PID          coredumpctl info for one crash (first 80 lines)
  security           firewall / AppArmor / DNS / MAC randomisation (nyxus-secure), Secure Boot, TPM,
                     disk encryption, listening ports, SSH, kernel taint, CPU mitigations, auto-update timer
  journal DAY        the error-level journal lines of one day (YYYY-MM-DD), newest first, max 300

Nothing here changes the system. Anything that CONFIGURES lives in Settings (the owner's ruling
for this surface: Condition watches and links, Settings configures).
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import time
from datetime import datetime, timedelta
from pathlib import Path

HOME = Path.home()


def _out(o) -> None:
    json.dump(o, sys.stdout, separators=(",", ":"), default=str)
    sys.stdout.write("\n")


def _run(cmd, timeout=20):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except Exception:
        return None


def _read(p) -> str:
    try:
        return Path(p).read_text().strip()
    except OSError:
        return ""


def _json_of(cmd, timeout=30):
    if not shutil.which(cmd[0]):
        return None, "%s is not installed" % cmd[0]
    r = _run(cmd, timeout)
    if r is None:
        return None, "%s did not answer in %d s" % (cmd[0], timeout)
    try:
        return json.loads(r.stdout), ""
    except ValueError:
        return None, (r.stderr or r.stdout or "no output").strip().splitlines()[-1:][0] if (r.stderr or r.stdout) else "no output"


# ── updates ─────────────────────────────────────────────────────────────
_RESTART = re.compile(r"^(linux(-lts|-zen|-hardened)?|linux-firmware.*|nvidia.*|systemd|glibc|mesa|lib32-mesa|"
                      r"qt6-base|quickshell|hyprland|pipewire|wireplumber|dbus.*|intel-ucode|amd-ucode)$")


def updates() -> dict:
    doc, err = _json_of(["nyxus-update", "--json"], timeout=120)
    rows = []
    if doc is not None:
        for src in ("nyxus", "arch"):
            for p in doc.get(src) or []:
                rows.append({"name": p.get("name"), "from": p.get("from"), "to": p.get("to"), "source": src})
    elif shutil.which("checkupdates"):
        r = _run(["checkupdates"], 120)
        for line in ((r.stdout if r else "") or "").splitlines():
            m = re.match(r"^(\S+)\s+(\S+)\s+->\s+(\S+)", line)
            if m:
                rows.append({"name": m.group(1), "from": m.group(2), "to": m.group(3), "source": "arch"})
        err = "" if r is not None else err
    else:
        return {"ok": False, "error": err or "no update checker"}
    for r in rows:
        r["restart"] = bool(_RESTART.match(r["name"] or ""))
        r["kind"] = "major" if (r["from"] or "").split(".")[0].split(":")[-1] != (r["to"] or "").split(".")[0].split(":")[-1] else "minor"
    rel = os.uname().release
    pending_kernel = not Path("/usr/lib/modules/%s/modules.dep" % rel).exists()
    last = ""
    try:
        for line in reversed(Path("/var/log/pacman.log").read_text(errors="replace").splitlines()):
            if "starting full system upgrade" in line or "[ALPM] upgraded" in line:
                last = line[1:line.index("]")]
                break
    except OSError:
        pass
    timer = _run(["systemctl", "is-enabled", "nyxus-autoupdate.timer"], 5)
    nxt = _run(["systemctl", "show", "nyxus-autoupdate.timer", "-p", "NextElapseUSecRealtime", "--value"], 5)
    return {"ok": True, "count": len(rows), "packages": rows, "restart_needed": any(r["restart"] for r in rows),
            "kernel_restart_pending": pending_kernel, "running_kernel": rel, "last_upgrade": last,
            "channel": bool(doc and doc.get("channel")), "nyxus_count": len((doc or {}).get("nyxus") or []),
            "autoupdate": (timer.stdout.strip() if timer else "") or "unknown",
            "autoupdate_next": (nxt.stdout.strip() if nxt else ""), "checked": time.time()}


def history(days: int = 60) -> dict:
    since = datetime.now() - timedelta(days=days)
    tx, cur = [], None
    try:
        lines = Path("/var/log/pacman.log").read_text(errors="replace").splitlines()
    except OSError as e:
        return {"ok": False, "error": str(e)}
    for line in lines:
        m = re.match(r"^\[(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})[^\]]*\] \[(\w+)\] (.*)$", line)
        if not m:
            continue
        try:
            when = datetime.strptime(m.group(1), "%Y-%m-%dT%H:%M:%S")
        except ValueError:
            continue
        if when < since:
            continue
        src, msg = m.group(2), m.group(3)
        if src == "ALPM" and msg == "transaction started":
            cur = {"when": when.isoformat(timespec="minutes"), "upgraded": [], "installed": [], "removed": [], "downgraded": []}
            continue
        if src == "ALPM" and msg in ("transaction completed", "transaction failed"):
            if cur and (cur["upgraded"] or cur["installed"] or cur["removed"] or cur["downgraded"]):
                cur["ok"] = msg == "transaction completed"
                tx.append(cur)
            cur = None
            continue
        if src == "ALPM" and cur is not None:
            a = re.match(r"^(upgraded|installed|removed|downgraded) (\S+) \((.*)\)$", msg)
            if a:
                cur[a.group(1)].append({"name": a.group(2), "ver": a.group(3)})
        if src == "PACMAN" and msg.startswith("Running '") and cur is not None:
            cur["cmd"] = msg[9:-1]
    tx.reverse()
    return {"ok": True, "days": days, "transactions": tx[:400],
            "total_upgraded": sum(len(t["upgraded"]) for t in tx)}


_NOTABLE = [
    (re.compile(r"^linux(-lts|-zen|-hardened)?$"), "Kernel"), (re.compile(r"^nvidia.*"), "NVIDIA driver"),
    (re.compile(r"^(lib32-)?mesa$"), "Mesa graphics"), (re.compile(r"^quickshell.*"), "Quickshell"),
    (re.compile(r"^hyprland$"), "Hyprland"), (re.compile(r"^(systemd|glibc)$"), "System core"),
    (re.compile(r"^(pipewire|wireplumber)$"), "Sound"), (re.compile(r"^qt6-base$"), "Qt"),
    (re.compile(r"^(linux-firmware|amd-ucode|intel-ucode)$"), "Firmware"), (re.compile(r"^(firefox|chromium|thunderbird)$"), "Browser / mail"),
    (re.compile(r"^nyxus.*"), "Nyxus"),
]


def lastupdate(log: str = "/var/log/pacman.log", gap_min: int = 60) -> dict:
    """The newest update as ONE card: the latest pacman transaction that upgraded something plus any that
    ran in the hour before it (the nightly run does Nyxus first and Arch second). Read-only."""
    since = (datetime.now() - timedelta(days=45)).isoformat(timespec="minutes")
    try:
        lines = Path(log).read_text(errors="replace").splitlines()
    except OSError as e:
        return {"ok": False, "error": str(e)}
    tx, cur = [], None
    for line in lines:
        m = re.match(r"^\[(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})[^\]]*\] \[(\w+)\] (.*)$", line)
        if not m or m.group(1) < since:
            continue
        src, msg = m.group(2), m.group(3)
        if src == "ALPM" and msg == "transaction started":
            cur = {"when": m.group(1), "up": [], "new": [], "gone": []}
        elif src == "ALPM" and msg in ("transaction completed", "transaction failed"):
            if cur and msg == "transaction completed" and (cur["up"] or cur["new"]):
                tx.append(cur)
            cur = None
        elif src == "ALPM" and cur is not None:
            a = re.match(r"^(upgraded|installed|removed) (\S+) \((.*)\)$", msg)
            if a:
                key = {"upgraded": "up", "installed": "new", "removed": "gone"}[a.group(1)]
                v = a.group(3).split(" -> ")
                cur[key].append({"name": a.group(2), "from": v[0] if len(v) > 1 else "", "to": v[-1]})
    ups = [t for t in tx if t["up"]]
    if not ups:
        return {"ok": True, "found": False}
    last = ups[-1]
    cutoff = datetime.fromisoformat(last["when"]) - timedelta(minutes=gap_min)
    group = [t for t in ups if datetime.fromisoformat(t["when"]) >= cutoff]
    pk = {}
    for t in group:
        for p_ in t["up"]:
            pk.setdefault(p_["name"], p_)
    pkgs = list(pk.values())
    notable = []
    for p_ in pkgs:
        for rx, why in _NOTABLE:
            if rx.match(p_["name"]):
                notable.append({"name": p_["name"], "from": p_["from"], "to": p_["to"], "why": why})
                break
    restart = [p_["name"] for p_ in pkgs if _RESTART.match(p_["name"])]
    rel = os.uname().release
    kernel_pending = any(re.match(r"^linux(-lts|-zen|-hardened)?$", p_["name"]) for p_ in pkgs) and \
        not Path("/usr/lib/modules/%s/modules.dep" % rel).exists()
    return {"ok": True, "found": True, "when": last["when"], "count": len(pkgs), "installed": sum(len(t["new"]) for t in group),
            "removed": sum(len(t["gone"]) for t in group), "packages": pkgs, "notable": notable,
            "restart_needed": bool(restart), "restart_for": restart[:8], "kernel_restart_pending": kernel_pending}


def health(full: bool) -> dict:
    cmd = ["nyxus-doctor", "--json"] + ([] if full else ["--fast"])
    doc, err = _json_of(cmd, timeout=180 if full else 60)
    if doc is None:
        return {"ok": False, "error": err}
    doc["ok"] = True
    doc["full"] = full
    return doc


def backup() -> dict:
    doc, err = _json_of(["nyxus-backup", "status", "--json"], 30)
    out = {"ok": True, "status": doc, "error": err}
    snaps = []
    if shutil.which("snapper"):
        for cfg in ("root", "home"):
            r = _run(["snapper", "-c", cfg, "--jsonout", "list"], 15)
            try:
                j = json.loads(r.stdout) if r else {}
                for s in j.get(cfg, []):
                    if s.get("number") == 0:
                        continue
                    snaps.append({"config": cfg, "number": s.get("number"), "date": s.get("date"), "type": s.get("type"),
                                  "description": s.get("description") or "", "cleanup": s.get("cleanup") or "",
                                  "userdata": s.get("userdata") or {}})
            except (ValueError, AttributeError):
                out["snapshots_error"] = ((r.stdout or r.stderr) if r else "snapper did not answer").strip()[:200]
    out["snapshots"] = snaps
    if not snaps and "snapshots_error" in out and "permission" in out["snapshots_error"].lower():
        out["snapshots_error"] = "Listing snapshots needs administrator rights on this machine."
    log = Path((doc or {}).get("log") or (HOME / ".cache/nyxus/backup.log"))
    try:
        out["log_tail"] = log.read_text(errors="replace").splitlines()[-40:]
    except OSError:
        out["log_tail"] = []
    return out


def protection() -> dict:
    st, e1 = _json_of(["nyxus-hemera", "status", "--json"], 30)
    vault, e2 = _json_of(["nyxus-hemera", "vault", "list", "--json"], 30)
    hist, e3 = _json_of(["nyxus-hemera", "history", "--json", "--limit", "200"], 30)
    defs, e4 = _json_of(["nyxus-hemera", "defs", "--json"], 30)
    if st is None:
        return {"ok": False, "error": e1}
    return {"ok": True, "status": st, "vault": vault if isinstance(vault, list) else (vault or {}).get("items", []) if vault else [],
            "history": hist or [], "defs": defs or st.get("definitions") or {}, "errors": [x for x in (e2, e3, e4) if x]}


# ── reliability ─────────────────────────────────────────────────────────
def reliability(days: int = 14) -> dict:
    since = datetime.now() - timedelta(days=days)
    ev = []
    # boots and how each one ended
    r = _run(["journalctl", "--list-boots", "--no-pager", "-o", "json"], 20)
    boots = []
    try:
        boots = json.loads(r.stdout) if r and r.stdout.strip().startswith("[") else []
    except ValueError:
        boots = []
    if not boots and r is not None:
        for line in (r.stdout or "").splitlines()[1:]:
            p = line.split()
            if len(p) >= 4:
                boots.append({"index": int(p[0]) if p[0].lstrip("-").isdigit() else 0, "boot_id": p[1]})
    for b in boots:
        fe = b.get("first_entry")
        if fe:
            t = datetime.fromtimestamp(int(fe) / 1e6)
            if t >= since:
                ev.append({"t": t.isoformat(timespec="seconds"), "kind": "boot", "level": 0, "title": "Started up",
                           "detail": "boot %s" % str(b.get("boot_id", ""))[:12]})
    # crashes
    r = _run(["coredumpctl", "list", "--json=short", "--no-pager", "--since", since.strftime("%Y-%m-%d %H:%M:%S")], 20)
    try:
        cores = json.loads(r.stdout) if r and r.stdout.strip() else []
    except ValueError:
        cores = []
    sig = {6: "SIGABRT", 11: "SIGSEGV", 7: "SIGBUS", 4: "SIGILL", 8: "SIGFPE", 5: "SIGTRAP", 31: "SIGSYS"}
    for c in cores:
        t = datetime.fromtimestamp(int(c.get("time", 0)) / 1e6)
        exe = c.get("exe") or "?"
        ev.append({"t": t.isoformat(timespec="seconds"), "kind": "crash", "level": 2, "title": "%s stopped working" % os.path.basename(exe),
                   "detail": "%s · %s · pid %s" % (exe, sig.get(c.get("sig"), "signal %s" % c.get("sig")), c.get("pid")),
                   "pid": c.get("pid"), "exe": exe})
    # failed units (system + user) right now
    failed = []
    for scope in ([], ["--user"]):
        r = _run(["systemctl"] + scope + ["--failed", "--no-legend", "--plain", "--no-pager"], 10)
        for line in ((r.stdout if r else "") or "").splitlines():
            p = line.split(None, 4)
            if p:
                failed.append({"unit": p[0], "scope": "user" if scope else "system", "desc": p[4] if len(p) > 4 else ""})
    # error-level journal lines per day (this machine's own errors)
    perday = {}
    r = _run(["journalctl", "-p", "3", "--since", since.strftime("%Y-%m-%d %H:%M:%S"), "-o", "short-iso", "--no-pager", "-q"], 40)
    for line in ((r.stdout if r else "") or "").splitlines():
        if len(line) >= 10 and line[4] == "-" and line[7] == "-":
            perday[line[:10]] = perday.get(line[:10], 0) + 1
    # kernel warnings / oopses
    r = _run(["journalctl", "-k", "-p", "2", "--since", since.strftime("%Y-%m-%d %H:%M:%S"), "-o", "short-iso", "--no-pager", "-q"], 20)
    for line in ((r.stdout if r else "") or "").splitlines()[:50]:
        m = re.match(r"^(\S+)\s+\S+\s+kernel: (.*)$", line)
        if m:
            ev.append({"t": m.group(1)[:19], "kind": "kernel", "level": 2, "title": "Kernel critical message", "detail": m.group(2)[:300]})
    # updates per day
    h = history(days)
    for t in h.get("transactions", []):
        n = len(t["upgraded"]) + len(t["installed"]) + len(t["removed"]) + len(t["downgraded"])
        ev.append({"t": t["when"], "kind": "update", "level": 0 if t.get("ok", True) else 1,
                   "title": "%d package%s changed" % (n, "" if n == 1 else "s"),
                   "detail": ", ".join(x["name"] for x in (t["upgraded"] + t["installed"] + t["removed"])[:12]) + (" …" if n > 12 else "")})
    ev.sort(key=lambda e: e["t"], reverse=True)
    # one stability index per day, Reliability-Monitor style: 10 minus weighted problems, floor 1
    daysl = []
    for i in range(days - 1, -1, -1):
        d = (datetime.now() - timedelta(days=i)).strftime("%Y-%m-%d")
        crashes = sum(1 for e in ev if e["kind"] == "crash" and e["t"].startswith(d))
        kern = sum(1 for e in ev if e["kind"] == "kernel" and e["t"].startswith(d))
        errs = perday.get(d, 0)
        upd = sum(1 for e in ev if e["kind"] == "update" and e["t"].startswith(d))
        score = max(1.0, 10.0 - 1.5 * min(crashes, 4) - 2.0 * min(kern, 2) - min(errs / 40.0, 2.0))
        daysl.append({"day": d, "crashes": crashes, "kernel": kern, "errors": errs, "updates": upd, "score": round(score, 1)})
    return {"ok": True, "days": daysl, "events": ev[:600], "failed_units": failed,
            "journal_persistent": Path("/var/log/journal").is_dir(), "boots_kept": len(boots)}


def crash(pid: str) -> dict:
    if not str(pid).isdigit():
        return {"ok": False, "error": "bad pid"}
    r = _run(["coredumpctl", "info", str(pid), "--no-pager"], 30)
    if not r or r.returncode != 0:
        return {"ok": False, "error": ((r.stderr if r else "") or "no record").strip()[:300]}
    return {"ok": True, "pid": int(pid), "lines": r.stdout.splitlines()[:80]}


def journal_day(day: str) -> dict:
    if not re.match(r"^\d{4}-\d{2}-\d{2}$", day or ""):
        return {"ok": False, "error": "bad day"}
    r = _run(["journalctl", "-p", "3", "--since", day + " 00:00:00", "--until", day + " 23:59:59",
              "-o", "short-iso", "--no-pager", "-q", "-r", "-n", "300"], 40)
    lines = ((r.stdout if r else "") or "").splitlines()
    return {"ok": True, "day": day, "lines": lines}


# ── security posture ────────────────────────────────────────────────────
def security() -> dict:
    out = {"ok": True, "items": []}
    add = lambda key, label, state, level, detail="", where="": out["items"].append(
        {"key": key, "label": label, "state": state, "level": level, "detail": detail, "settings": where})
    sec = {}
    if shutil.which("nyxus-secure"):
        r = _run(["nyxus-secure", "status"], 15)
        for line in ((r.stdout if r else "") or "").splitlines():
            k, _, v = line.partition("=")
            sec[k.strip()] = v.strip()
    fw = sec.get("firewall", "")
    add("firewall", "Firewall", fw or "unknown", 0 if fw == "on" else (2 if fw == "off" else 1),
        "Blocks connections nobody on this machine asked for." if fw == "on" else "Inbound connections are not filtered.", "firewall")
    aa = sec.get("apparmor", "")
    add("apparmor", "App confinement (AppArmor)", aa or "unknown", 0 if aa == "on" else 1,
        "Limits what each confined program may touch." if aa == "on" else "Programs run without per-app limits.", "security")
    dns = sec.get("dns", "")
    add("dns", "Encrypted DNS", dns or "unknown", 0 if dns == "on" else 1,
        "Name lookups are encrypted." if dns == "on" else "Name lookups travel unencrypted.", "privacy")
    mac = sec.get("macrandom", "")
    add("mac", "Private Wi-Fi address", mac or "unknown", 0 if mac == "on" else -1,
        "A different hardware address per network." if mac == "on" else "The same Wi-Fi address on every network.", "privacy")
    sb = None
    for v in Path("/sys/firmware/efi/efivars").glob("SecureBoot-*") if Path("/sys/firmware/efi/efivars").is_dir() else []:
        try:
            sb = v.read_bytes()[-1] == 1
        except OSError:
            pass
    add("secureboot", "Secure Boot", {True: "on", False: "off", None: "unknown"}[sb], 0 if sb else 1,
        "Only signed boot code may start." if sb else "The firmware will start unsigned boot code.", "secboot")
    tpm = Path("/sys/class/tpm/tpm0")
    add("tpm", "Security chip (TPM)", ("v" + _read(tpm / "tpm_version_major")) if tpm.exists() else "absent", 0 if tpm.exists() else 1,
        "Present for disk keys and measured boot." if tpm.exists() else "No TPM was found.", "")
    r = _run(["lsblk", "-J", "-o", "NAME,TYPE,FSTYPE,MOUNTPOINT"], 10)
    enc = False
    try:
        def walk(ns):
            global_enc = False
            for n in ns:
                if n.get("fstype") == "crypto_LUKS" or n.get("type") == "crypt":
                    global_enc = True
                if walk(n.get("children") or []):
                    global_enc = True
            return global_enc
        enc = walk(json.loads(r.stdout).get("blockdevices", [])) if r else False
    except ValueError:
        pass
    add("encryption", "Disk encryption", "on" if enc else "off", 0 if enc else 1,
        "The disk is unreadable without the passphrase." if enc else "Anyone holding the drive can read it.", "")
    ports = []
    r = _run(["ss", "-tulnH"], 10)
    for line in ((r.stdout if r else "") or "").splitlines():
        p = line.split()
        if len(p) >= 5:
            local = p[4]
            host, _, port = local.rpartition(":")
            loop = host.startswith("127.") or host in ("[::1]", "::1") or host.startswith("[::ffff:127.")
            ports.append({"proto": p[0], "addr": host, "port": port, "local_only": loop})
    open_ext = sorted({(x["proto"], x["port"]) for x in ports if not x["local_only"]})
    add("ports", "Listening to the network", "%d port%s" % (len(open_ext), "" if len(open_ext) == 1 else "s"),
        0 if not open_ext else -1, ", ".join("%s %s" % (a, b) for a, b in open_ext[:16]) or "Nothing listens beyond this machine.", "firewall")
    ssh = _run(["systemctl", "is-active", "sshd"], 5)
    sshs = (ssh.stdout.strip() if ssh else "") or "unknown"
    add("ssh", "Remote login (SSH)", sshs, -1 if sshs == "active" else 0,
        "Other machines can sign in with a key or password." if sshs == "active" else "No one can sign in remotely.", "sharing")
    taint = int(_read("/proc/sys/kernel/tainted") or 0)
    add("taint", "Kernel integrity", "tainted" if taint else "clean", -1 if taint and not (taint & ~0x3001) else (1 if taint else 0),
        "Third-party or unsigned drivers are loaded." if taint else "Only signed, in-tree drivers are loaded.", "")
    vul = []
    vd = Path("/sys/devices/system/cpu/vulnerabilities")
    for v in sorted(vd.iterdir()) if vd.is_dir() else []:
        s = _read(v)
        if s.lower().startswith("vulnerable"):
            vul.append(v.name.replace("_", " "))
    add("cpu", "CPU attack mitigations", "all on" if not vul else "%d open" % len(vul), 0 if not vul else 1,
        "Every known CPU attack the kernel can mitigate is mitigated." if not vul else "Not mitigated: " + ", ".join(vul), "")
    au = _run(["systemctl", "is-enabled", "nyxus-autoupdate.timer"], 5)
    aus = (au.stdout.strip() if au else "") or "unknown"
    add("autoupdate", "Automatic updates", "on" if aus == "enabled" else aus, 0 if aus == "enabled" else 1,
        "Checked and applied every day, with a snapshot first." if aus == "enabled" else "Updates wait for you.", "updates")
    out["ports"] = ports
    out["secure"] = sec
    return out


def main(argv) -> int:
    cmd = argv[1] if len(argv) > 1 else "updates"
    arg = argv[2] if len(argv) > 2 else ""
    if cmd == "updates":
        _out(updates())
    elif cmd == "lastupdate":
        _out(lastupdate(arg) if arg else lastupdate())
    elif cmd == "history":
        _out(history(int(arg) if arg.isdigit() else 60))
    elif cmd == "health":
        _out(health(arg == "full"))
    elif cmd == "backup":
        _out(backup())
    elif cmd == "protection":
        _out(protection())
    elif cmd == "reliability":
        _out(reliability(int(arg) if arg.isdigit() else 14))
    elif cmd == "crash":
        _out(crash(arg))
    elif cmd == "journal":
        _out(journal_day(arg))
    elif cmd == "security":
        _out(security())
    else:
        _out({"ok": False, "error": "unknown command"})
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
