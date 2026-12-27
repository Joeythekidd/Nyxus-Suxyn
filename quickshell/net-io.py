#!/usr/bin/env python3
"""net-io.py — the network backend of the shell (Q-034).

One small helper behind the flyout tiles and Settings > Network, so the logic is in one place and
every piece can be tested against stand-in tools:

    net-io.py airplane status | set on|off   [--bt on|off|none]  (the shell reports Bluetooth; see bt_target)
    net-io.py portal   status | open [URI] | stream
    net-io.py hotspot  status | band bg|a | qr
    net-io.py vpn      list | auto NAME yes|no | route NAME all|only | import FILE | tailscale [up|down]
    net-io.py wifi     enterprise-connect                         (JSON payload on stdin; no secrets in argv)

Everything prints ONE JSON document (stream prints one JSON line per change) and exits 0 when the
answer is valid, even when the answer is "no". Real tools (nmcli, rfkill, iw, ip, qrencode,
tailscale, a browser) are found ONLY through PATH, so a test seals PATH to a stand-in directory and
nothing real can be reached. Secrets never travel in argv: the hotspot password is read from nmcli
with `-s -g` and handed back on stdout only for the QR payload, and WPA-Enterprise credentials
arrive on stdin and reach NetworkManager through `nmcli connection edit` stdin.

Environment hooks (tests and the fence): NYXUS_NET_STATE (state dir), NYXUS_PORTAL_FEED (a file
whose lines are connectivity events, replaces D-Bus), NYXUS_PORTAL_BROWSER, NYXUS_NM_CONF (dir that
holds the connectivity-check conf), NYXUS_NET_LEASES (dir of dnsmasq lease files).
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

HOTSPOT = "Nyxus hotspot"
DEFAULT_CHECK_URI = "http://nmcheck.gnome.org/check_network_status.txt"
WG_IFACE_RE = re.compile(r"[^A-Za-z0-9_=+.-]+")


def say(doc) -> int:
    print(json.dumps(doc, sort_keys=True))
    return 0


def which(name: str) -> str | None:
    return shutil.which(name)


def run(argv: list[str], *, timeout: int = 20, stdin: str | None = None):
    """Run a tool found on PATH. Returns (rc, stdout, stderr); rc 127 = tool absent."""
    exe = which(argv[0])
    if exe is None:
        return 127, "", argv[0] + ": not installed"
    env = dict(os.environ, LC_ALL="C", LANG="C")
    if argv[:3] == ["nmcli", "connection", "edit"]:
        env["XDG_CACHE_HOME"] = "/dev/null"      # else nmcli writes every line, the password too, to ~/.cache/nmcli-history
    try:
        p = subprocess.run([exe] + argv[1:], capture_output=True, text=True, timeout=timeout,
                           input=stdin, env=env, check=False)
    except subprocess.TimeoutExpired:
        return 124, "", argv[0] + ": timed out"
    except OSError as e:
        return 126, "", str(e)
    return p.returncode, p.stdout, p.stderr


def state_dir() -> Path:
    d = os.environ.get("NYXUS_NET_STATE")
    if d:
        return Path(d)
    base = os.environ.get("XDG_STATE_HOME") or str(Path.home() / ".local" / "state")
    return Path(base) / "nyxus"


def load_json(p: Path, default):
    try:
        v = json.loads(p.read_text(encoding="utf-8"))
        return v if isinstance(v, type(default)) else default
    except (OSError, ValueError):
        return default


def save_json(p: Path, v) -> None:
    p.parent.mkdir(parents=True, exist_ok=True)
    tmp = p.with_suffix(".tmp")
    tmp.write_text(json.dumps(v, sort_keys=True), encoding="utf-8")
    os.replace(tmp, p)


def nm_split(line: str) -> list[str]:
    """Split one `nmcli -t` line on unescaped colons."""
    out, cur, esc = [], "", False
    for ch in line:
        if esc:
            cur += ch
            esc = False
        elif ch == "\\":
            esc = True
        elif ch == ":":
            out.append(cur)
            cur = ""
        else:
            cur += ch
    out.append(cur)
    return out


# ───────────────────────────── airplane mode ─────────────────────────────
# The three radios a laptop can have: Wi-Fi and mobile broadband (WWAN) go through NetworkManager,
# Bluetooth through rfkill. "On" means EVERY radio this machine has is off; a mix is "partial" and
# is reported as such (the old check only looked at Wi-Fi + Bluetooth and ignored WWAN).

def read_radios(bt: str | None = None) -> dict:
    out = {"wifi": None, "wwan": None, "bt": None, "wifi_hw": True, "wwan_hw": True, "bt_hw": True,
           "wwan_present": False, "nm": True}
    rc, so, _ = run(["nmcli", "-t", "-f", "WIFI-HW,WIFI,WWAN-HW,WWAN", "radio"])
    if rc == 0 and so.strip():
        p = nm_split(so.strip().splitlines()[0])
        if len(p) >= 4:
            out["wifi_hw"] = p[0] == "enabled"
            out["wifi"] = p[1] == "enabled"
            out["wwan_hw"] = p[2] == "enabled"
            out["wwan"] = p[3] == "enabled"
    else:
        out["nm"] = False
    rc, so, _ = run(["nmcli", "-t", "-f", "TYPE", "device"])
    if rc == 0:
        out["wwan_present"] = any(t.strip() in ("gsm", "cdma", "wwan") for t in so.splitlines())
    if bt in ("on", "off"):
        out["bt"] = bt == "on"          # the shell owns Bluetooth (BlueZ adapter): it tells us, we never rfkill it
    elif bt != "none":
        rc, so, _ = run(["rfkill", "list", "bluetooth"])
        if rc == 0 and "Soft blocked" in so:
            out["bt"] = "Soft blocked: no" in so and "Hard blocked: no" in so
            out["bt_hw"] = "Hard blocked: no" in so
    return out


def airplane_view(r: dict, saved: dict) -> dict:
    """What the UI shows. Radios that do not exist (None) never count either way. When NetworkManager
    does not answer, Wi-Fi and mobile data are UNKNOWN, not off: the state is "unknown", never "On"."""
    if not r.get("nm", True):
        return {"mode": "unknown", "radios": {}, "on": False, "hard_blocked": [], "will_restore": [],
                "error": "NetworkManager is not answering, so the radios can not be read."}
    present = {}
    if r["wifi"] is not None:
        present["wifi"] = r["wifi"]
    if r["bt"] is not None:
        present["bt"] = r["bt"]
    if r["wwan"] is not None and r["wwan_present"]:
        present["wwan"] = r["wwan"]
    on_radios = [k for k, v in present.items() if v]
    hard = [k for k, hw in (("wifi", r["wifi_hw"]), ("wwan", r["wwan_hw"]), ("bt", r["bt_hw"]))
            if k in present and not hw]
    if not present:
        mode = "none"
    elif not on_radios:
        mode = "on"
    elif len(on_radios) == len(present):
        mode = "off"
    else:
        mode = "partial"
    return {"mode": mode, "radios": present, "on": mode == "on", "hard_blocked": hard,
            "will_restore": sorted(k for k, v in saved.items() if v and k in present) if mode == "on" else []}


def airplane_status(bt: str | None = None) -> dict:
    r = read_radios(bt)
    return airplane_view(r, load_json(state_dir() / "airplane.json", {}))


def airplane_set(want_on: bool, bt: str | None = None) -> dict:
    sp = state_dir() / "airplane.json"
    r = read_radios(bt)
    view = airplane_view(r, load_json(sp, {}))
    errors = []
    if view["mode"] == "unknown":
        return {"ok": False, **view}
    if view["mode"] == "none":
        return {"ok": False, "error": "This computer has no radio to switch.", **view}
    if want_on:
        # remember what was on so turning airplane mode off brings back exactly that
        if view["mode"] != "on":
            save_json(sp, dict(view["radios"]))
        targets = {k: False for k in view["radios"]}
    else:
        saved = load_json(sp, {})
        if saved and any(saved.values()):
            targets = {k: bool(saved.get(k, False)) for k in view["radios"]}
        else:
            targets = {k: True for k in view["radios"]}
        if not any(targets.values()):
            targets = {k: True for k in view["radios"]}
    for k, v in targets.items():
        if view["radios"].get(k) == v:
            continue
        if k == "bt" and bt in ("on", "off"):
            continue                    # the caller applies it (see bt_target)
        if k in ("wifi", "wwan"):
            rc, _, err = run(["nmcli", "radio", k, "on" if v else "off"])
        else:
            rc, _, err = run(["rfkill", "unblock" if v else "block", "bluetooth"])
        if rc != 0:
            errors.append("%s: %s" % (k, (err or "refused").strip().splitlines()[0] if (err or "").strip() else "refused"))
    after = airplane_view(read_radios(bt), load_json(sp, {}))
    if bt in ("on", "off") and "bt" in targets:
        after["bt_target"] = targets["bt"]
        after["radios"]["bt"] = targets["bt"]            # what it will be once the caller has applied it
        after = airplane_view_fix(after)
    if errors:
        return {"ok": False, "error": "; ".join(errors), **after}
    return {"ok": True, **after}


def airplane_view_fix(v: dict) -> dict:
    on = [k for k, x in v["radios"].items() if x]
    v["mode"] = "on" if not on else ("off" if len(on) == len(v["radios"]) else "partial")
    v["on"] = v["mode"] == "on"
    return v


# ───────────────────────────── captive portal ─────────────────────────────

def check_uri() -> str:
    d = Path(os.environ.get("NYXUS_NM_CONF") or "/etc/NetworkManager")
    files = sorted((d / "conf.d").glob("*.conf")) if (d / "conf.d").is_dir() else []
    files.append(d / "NetworkManager.conf")
    uri = ""
    for f in files:
        try:
            sect = ""
            for line in f.read_text(encoding="utf-8", errors="replace").splitlines():
                s = line.strip()
                if s.startswith("[") and s.endswith("]"):
                    sect = s[1:-1]
                elif sect == "connectivity" and s.startswith("uri="):
                    uri = s[4:].strip()
        except OSError:
            continue
    return uri or DEFAULT_CHECK_URI


def wifi_ssid() -> str:
    rc, so, _ = run(["nmcli", "-t", "-f", "NAME,TYPE", "connection", "show", "--active"])
    if rc != 0:
        return ""
    for line in so.splitlines():
        p = nm_split(line)
        if len(p) >= 2 and p[1] == "802-11-wireless" and p[0] != HOTSPOT:
            rc, s2, _ = run(["nmcli", "-g", "802-11-wireless.ssid", "connection", "show", "id", p[0]])
            return (s2.strip() if rc == 0 and s2.strip() else p[0])
    return ""


PORTAL_WORDS = {"portal": "sign-in required", "full": "online", "limited": "connected, no internet",
                "none": "no connection", "unknown": "unknown"}


def portal_snapshot(conn: str | None = None) -> dict:
    if conn is None:
        rc, so, _ = run(["nmcli", "-t", "-f", "CONNECTIVITY", "general", "status"])
        conn = so.strip().splitlines()[0].strip().lower() if rc == 0 and so.strip() else "unknown"
    return {"state": conn, "portal": conn == "portal", "word": PORTAL_WORDS.get(conn, conn),
            "ssid": wifi_ssid() if conn in ("portal", "limited", "full") else "", "uri": check_uri()}


def browser_cmd(uri: str) -> list[str] | None:
    """A CLEAN browser window: a profile of its own (no cookies, no extensions, no sync), app-style,
    small, so the sign-in page cannot be mistaken for browsing."""
    override = os.environ.get("NYXUS_PORTAL_BROWSER")
    if override:
        return [override, uri]
    prof = Path(os.environ.get("XDG_RUNTIME_DIR") or state_dir()) / "nyxus-portal-profile"
    for name in ("chromium", "chromium-browser", "google-chrome-stable", "google-chrome", "brave"):
        exe = which(name)
        if exe:
            return [exe, "--app=" + uri, "--user-data-dir=" + str(prof), "--no-first-run",
                    "--no-default-browser-check", "--disable-extensions", "--disable-sync",
                    "--window-size=520,720"]
    exe = which("firefox")
    if exe:
        return [exe, "--private-window", uri]
    exe = which("xdg-open")
    if exe:
        return [exe, uri]
    return None


def portal_open(uri: str | None) -> dict:
    uri = uri or check_uri()
    if not re.match(r"^https?://", uri):
        return {"ok": False, "error": "Only a web address can be opened for sign-in.", "uri": uri}
    cmd = browser_cmd(uri)
    if cmd is None:
        return {"ok": False, "error": "No web browser was found to open the sign-in page.", "uri": uri}
    try:
        subprocess.Popen(cmd, start_new_session=True, stdin=subprocess.DEVNULL,
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    except OSError as e:
        return {"ok": False, "error": "The browser would not start: %s" % e, "uri": uri}
    return {"ok": True, "uri": uri, "browser": os.path.basename(cmd[0])}


def _owner_path() -> str | None:
    base = os.environ.get("XDG_RUNTIME_DIR")
    return os.path.join(base, "nyxus", "portal-owner") if base else None


def claim_portal_owner() -> None:
    """Tell the system's own portal watcher that the shell is handling sign-in (it then stays quiet).
    The marker holds "<our pid> <our parent's pid>": the watcher only believes it while this process is
    alive AND still the child of that parent, so a stream orphaned by a shell crash (re-parented to init
    or a subreaper) stops counting even before it notices and exits."""
    owner = _owner_path()
    if not owner:
        return
    try:
        d = os.path.dirname(owner)
        os.makedirs(d, mode=0o700, exist_ok=True)
        tmp = os.path.join(d, "portal-owner.%d" % os.getpid())
        with open(tmp, "w", encoding="utf-8") as f:
            f.write("%d %d" % (os.getpid(), os.getppid()))
        os.replace(tmp, owner)
    except OSError:
        pass


def release_portal_owner() -> None:
    """Take the marker back, but only if it is still ours (a newer stream may have claimed it)."""
    owner = _owner_path()
    if not owner:
        return
    try:
        with open(owner, "r", encoding="utf-8") as f:
            mine = f.read().split()[:1] == [str(os.getpid())]
        if mine:
            os.unlink(owner)
    except OSError:
        pass


_ENDING = []


def _end_stream(code: int = 0) -> None:
    """The shell is gone (stdin closed, stdout broken, SIGTERM from --pdeathsig, SIGHUP): give the
    portal notice back to the system watcher and stop, from whichever thread noticed first."""
    if _ENDING:
        return
    _ENDING.append(code)
    release_portal_owner()
    try:
        sys.stdout.flush()
    except (OSError, ValueError):
        pass
    os._exit(code)


def _watch_parent() -> None:
    """stdin is the pipe from the shell: it reads EOF the moment the shell closes it or dies."""
    import signal
    import threading

    def on_sig(_n, _f):
        _end_stream(0)
    for sig in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, on_sig)

    def reader():
        try:
            while os.read(0, 4096):
                pass
        except OSError:
            pass
        _end_stream(0)
    threading.Thread(target=reader, name="parent-pipe", daemon=True).start()


def _say_line(doc) -> None:
    try:
        print(json.dumps(doc, sort_keys=True), flush=True)
    except (BrokenPipeError, OSError, ValueError):
        _end_stream(0)                            # nobody reads us any more (EPIPE): the shell is gone


def portal_stream() -> int:
    """One JSON line per connectivity change, driven by NetworkManager's own signal (no polling).
    NYXUS_PORTAL_FEED replaces D-Bus with a file of events (one connectivity word per line).
    The stream lives exactly as long as the shell: it ends on stdin EOF, on EPIPE, on SIGTERM (the
    shell starts it through `setpriv --pdeathsig TERM`) and on SIGHUP, and takes its owner marker back."""
    def emit(conn):
        _say_line(portal_snapshot(conn))
    _watch_parent()
    claim_portal_owner()
    feed = os.environ.get("NYXUS_PORTAL_FEED")
    if feed:
        pos = 0
        while True:
            try:
                with open(feed, "r", encoding="utf-8") as f:
                    f.seek(pos)
                    for line in f:
                        if line.endswith("\n"):
                            pos += len(line.encode("utf-8"))
                            w = line.strip().lower()
                            if w == "quit":
                                release_portal_owner()
                                return 0
                            if w:
                                emit(w)
            except OSError:
                pass
            time.sleep(0.25)
    try:
        import gi
        gi.require_version("Gio", "2.0")
        from gi.repository import Gio, GLib
    except (ImportError, ValueError):
        _say_line({"state": "unknown", "portal": False, "error": "python-gobject is missing"})
        release_portal_owner()
        return 1
    words = {0: "unknown", 1: "none", 2: "portal", 3: "limited", 4: "full"}
    try:
        proxy = Gio.DBusProxy.new_for_bus_sync(
            Gio.BusType.SYSTEM, Gio.DBusProxyFlags.NONE, None,
            "org.freedesktop.NetworkManager", "/org/freedesktop/NetworkManager",
            "org.freedesktop.NetworkManager", None)
    except Exception as e:
        _say_line({"state": "unknown", "portal": False, "error": "NetworkManager is not on the bus: %s" % e})
        release_portal_owner()
        return 1

    def cur():
        v = proxy.get_cached_property("Connectivity")
        return words.get(int(v.unpack()) if v is not None else 0, "unknown")

    last = [None]

    def changed(_p, props, _inv):
        keys = list(props.keys()) if hasattr(props, "keys") else []
        if "Connectivity" in keys or "ActiveConnections" in keys:
            snap = portal_snapshot(cur())
            sig = (snap["state"], snap["ssid"])
            if sig != last[0]:
                last[0] = sig
                _say_line(snap)

    proxy.connect("g-properties-changed", changed)
    snap = portal_snapshot(cur())
    last[0] = (snap["state"], snap["ssid"])
    _say_line(snap)
    import signal
    for sig in (signal.SIGTERM, signal.SIGHUP):       # the GLib loop does not run Python handlers by itself
        GLib.unix_signal_add(GLib.PRIORITY_HIGH, sig, lambda *_x: _end_stream(0) or False)
    GLib.MainLoop().run()
    release_portal_owner()
    return 0


# ───────────────────────────── hotspot ─────────────────────────────

def hotspot_profile() -> dict:
    rc, so, _ = run(["nmcli", "-t", "-f", "NAME,TYPE,DEVICE", "connection", "show"])
    info = {"exists": False, "active": False, "device": "", "ssid": "", "band": "", "clients": []}
    if rc != 0:
        return info
    for line in so.splitlines():
        p = nm_split(line)
        if len(p) >= 3 and p[0] == HOTSPOT:
            info["exists"] = True
            info["device"] = p[2]
            info["active"] = p[2] != ""
    if info["exists"]:
        rc, s, _ = run(["nmcli", "-g", "802-11-wireless.ssid,802-11-wireless.band", "connection", "show", "id", HOTSPOT])
        rows = s.splitlines() if rc == 0 else []
        info["ssid"] = rows[0].strip() if rows else ""
        info["band"] = rows[1].strip() if len(rows) > 1 else ""
    return info


def hotspot_clients(dev: str) -> list[dict]:
    if not dev or not re.match(r"^[A-Za-z0-9_.:-]{1,15}$", dev):
        return []
    rc, so, _ = run(["iw", "dev", dev, "station", "dump"])
    macs = {}
    if rc == 0:
        cur = None
        for line in so.splitlines():
            m = re.match(r"^Station ([0-9a-f:]{17}) ", line)
            if m:
                cur = m.group(1).lower()
                macs[cur] = {"mac": cur, "signal": None}
            elif cur and "signal:" in line and "avg" not in line:
                m2 = re.search(r"signal:\s+(-?\d+)", line)
                if m2:
                    macs[cur]["signal"] = int(m2.group(1))
    ips = {}
    rc, so, _ = run(["ip", "-4", "neigh", "show", "dev", dev])
    if rc == 0:
        for line in so.splitlines():
            m = re.match(r"^(\d+\.\d+\.\d+\.\d+)\s+lladdr\s+([0-9a-f:]{17})", line)
            if m:
                ips[m.group(2).lower()] = m.group(1)
    names = {}
    ld = Path(os.environ.get("NYXUS_NET_LEASES") or "/var/lib/NetworkManager")
    try:
        for f in ld.glob("dnsmasq-%s.leases" % dev):
            for line in f.read_text(encoding="utf-8", errors="replace").splitlines():
                p = line.split()
                if len(p) >= 4 and p[3] != "*":
                    names[p[1].lower()] = p[3]
    except OSError:
        pass
    out = []
    for mac, d in sorted(macs.items()):
        d["ip"] = ips.get(mac, "")
        d["name"] = names.get(mac, "")
        out.append(d)
    return out


def hotspot_status() -> dict:
    info = hotspot_profile()
    if info["active"]:
        info["clients"] = hotspot_clients(info["device"])
    info["count"] = len(info["clients"])
    return info


def wifi_qr_payload(ssid: str, psk: str) -> str:
    def esc(s):
        return re.sub(r'([\\;,:"])', r"\\\1", s)
    if psk:
        return "WIFI:T:WPA;S:%s;P:%s;;" % (esc(ssid), esc(psk))
    return "WIFI:T:nopass;S:%s;;" % esc(ssid)


def qr_matrix(payload: str):
    """Rows of 0/1 from qrencode (-t ASCII is two characters per module)."""
    # the payload holds the Wi-Fi password: it goes in on stdin, never in argv (/proc/*/cmdline)
    rc, so, err = run(["qrencode", "-t", "ASCII", "-m", "0", "-l", "M", "-o", "-"], stdin=payload)
    if rc != 0:
        return None, (err.strip() or "qrencode failed") if rc != 127 else "qrencode is not installed"
    rows = []
    lines = so.splitlines()
    while lines and not lines[-1].strip():
        lines.pop()
    for line in lines:
        rows.append([1 if line[i:i + 2] == "##" else 0 for i in range(0, len(line) - 1, 2)])
    return (rows or None), ("" if rows else "qrencode printed nothing")


def hotspot_qr() -> dict:
    info = hotspot_profile()
    if not info["active"]:
        return {"ok": False, "error": "The hotspot is not on."}
    rc, so, _ = run(["nmcli", "-s", "-g", "802-11-wireless-security.psk", "connection", "show", "id", HOTSPOT])
    psk = so.strip() if rc == 0 else ""
    rows, err = qr_matrix(wifi_qr_payload(info["ssid"], psk))
    if rows is None:
        return {"ok": False, "error": err}
    return {"ok": True, "ssid": info["ssid"], "secured": bool(psk), "size": len(rows), "rows": ["".join(map(str, r)) for r in rows]}


def hotspot_band(band: str) -> dict:
    if band not in ("bg", "a", "auto"):
        return {"ok": False, "error": "Band is bg (2.4 GHz), a (5 GHz) or auto."}
    if band == "auto":
        band = ""
    info = hotspot_profile()
    if not info["exists"]:
        return {"ok": False, "error": "Start the hotspot once first."}
    rc, _, err = run(["nmcli", "connection", "modify", "id", HOTSPOT, "802-11-wireless.band", band])
    if rc != 0:
        return {"ok": False, "error": err.strip() or "refused"}
    return {"ok": True, "band": band, "note": "Takes effect the next time the hotspot starts." if info["active"] else ""}


# ───────────────────────────── WPA-Enterprise (802.1X) ─────────────────────────────

EAP_METHODS = ("peap", "ttls", "tls")
PEAP_PHASE2 = ("mschapv2", "gtc", "md5")
TTLS_PHASE2_AUTH = ("mschapv2", "pap", "chap", "mschap")
TTLS_PHASE2_AUTHEAP = ("gtc",)
UUID_PAREN_RE = re.compile(r"\(([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})\)")
NM_EDIT_ERR_RE = re.compile(r"(?im)^\s*error\b")
IFACE_RE = re.compile(r"^[A-Za-z0-9_.:-]{1,15}$")


def _has_ctrl(s: str) -> bool:
    return any(ch in s for ch in ("\n", "\r", "\x00"))


def _redact(msg: str, secrets: list[str]) -> str:
    out = msg
    for sec in secrets:
        if sec:
            out = out.replace(sec, "[redacted]")
    return out


def _first_err(so: str, err: str, fallback: str, secrets: list[str]) -> str:
    for blob in (err, so):
        for line in (blob or "").splitlines():
            s = line.strip()
            if s:
                return _redact(s, secrets)[:300]
    return fallback


def _resolve_cert_path(raw: str, label: str) -> tuple[str, str]:
    s = raw.strip()
    if not s:
        return "", ""
    if _has_ctrl(s):
        return "", "%s path contains invalid control characters." % label
    p = Path(os.path.expanduser(s))
    if not p.is_file():
        return "", "%s file was not found: %s" % (label, s)
    return str(p.resolve()), ""


def _existing_conn_names() -> tuple[set[str] | None, str]:
    rc, so, err = run(["nmcli", "-t", "-f", "NAME", "connection", "show"])
    if rc == 127:
        return None, "nmcli is not installed."
    if rc != 0:
        return set(), ""
    names = set()
    for line in so.splitlines():
        p = nm_split(line)
        if p and p[0]:
            names.add(p[0])
    return names, ""


def wifi_enterprise_connect(payload: dict | None = None) -> dict:
    """Create and bring up a WPA-Enterprise (802.1X) Wi-Fi connection without passing any secret in argv.

    Reads a JSON object from stdin when `payload` is None. Non-secret properties go through
    `nmcli connection add`; secrets (`802-1x.password` or `802-1x.private-key-password`) are written
    exclusively through `nmcli connection edit` stdin (S-10). On any setup or activation failure the
    newly created connection profile is deleted so failed attempts leave no stale profile behind.
    """
    if payload is None:
        raw = sys.stdin.read(65537)
        if len(raw) > 65536:
            return {"ok": False, "error": "The connection request is too large."}
        if not raw.strip():
            return {"ok": False, "error": "No connection details were provided."}
        try:
            payload = json.loads(raw)
        except ValueError:
            return {"ok": False, "error": "Could not read the connection details."}
    if not isinstance(payload, dict):
        return {"ok": False, "error": "Connection details must be a JSON object."}

    ssid = str(payload.get("ssid") or "").strip()
    if not ssid:
        return {"ok": False, "error": "Enter the network name (SSID) first."}
    if _has_ctrl(ssid):
        return {"ok": False, "error": "The network name contains invalid characters."}
    if len(ssid.encode("utf-8")) > 32:
        return {"ok": False, "error": "A Wi-Fi network name can be at most 32 bytes."}

    eap = str(payload.get("eap") or "peap").strip().lower()
    if eap not in EAP_METHODS:
        return {"ok": False, "error": "Unsupported EAP method: %s (expected peap, ttls or tls)." % eap}

    identity = str(payload.get("identity") or "").strip()
    if not identity:
        return {"ok": False, "error": "Enter your username (identity) first."}
    if _has_ctrl(identity):
        return {"ok": False, "error": "The username contains invalid characters."}

    anon_id = str(payload.get("anonymous_identity") or "").strip()
    if anon_id and _has_ctrl(anon_id):
        return {"ok": False, "error": "The anonymous identity contains invalid characters."}

    domain_match = str(payload.get("domain_suffix_match") or "").strip()
    if domain_match and _has_ctrl(domain_match):
        return {"ok": False, "error": "The server domain contains invalid characters."}

    ifname = str(payload.get("ifname") or "").strip()
    if ifname and not IFACE_RE.match(ifname):
        return {"ok": False, "error": "Invalid Wi-Fi interface name."}

    hidden = bool(payload.get("hidden", False))
    verify_ca = bool(payload.get("verify_ca", True))

    ca_cert, err_msg = _resolve_cert_path(str(payload.get("ca_cert") or ""), "CA certificate")
    if err_msg:
        return {"ok": False, "error": err_msg}

    password = str(payload.get("password") or "")
    key_password = str(payload.get("private_key_password") or "")
    secrets = [s for s in (password, key_password) if s]

    props: list[str] = []
    if hidden:
        props += ["802-11-wireless.hidden", "yes"]
    props += [
        "802-11-wireless-security.key-mgmt", "wpa-eap",
        "802-1x.eap", eap,
        "802-1x.identity", identity,
    ]
    if anon_id:
        props += ["802-1x.anonymous-identity", anon_id]
    if domain_match:
        props += ["802-1x.domain-suffix-match", domain_match]

    # Certificate verification: never silently disable TLS verification.
    # Note: in NetworkManager, `system-ca-certs yes` overrides `ca-cert` when the system CA path is
    # a bundle file, so a user-supplied CA cert explicitly disables `system-ca-certs`.
    if ca_cert:
        props += ["802-1x.ca-cert", ca_cert, "802-1x.system-ca-certs", "no"]
    elif verify_ca:
        props += ["802-1x.system-ca-certs", "yes"]
    else:
        props += ["802-1x.system-ca-certs", "no"]

    secret_prop = ""
    secret_val = ""

    if eap in ("peap", "ttls"):
        if not password:
            return {"ok": False, "error": "Enter your password first."}
        if _has_ctrl(password):
            return {"ok": False, "error": "The password cannot contain line breaks or null bytes."}
        phase2 = str(payload.get("phase2") or "mschapv2").strip().lower()
        if eap == "peap":
            if phase2 not in PEAP_PHASE2:
                return {"ok": False, "error": "Unsupported PEAP inner authentication: %s." % phase2}
            props += ["802-1x.phase2-auth", phase2]
        else:
            if phase2 in TTLS_PHASE2_AUTH:
                props += ["802-1x.phase2-auth", phase2]
            elif phase2 in TTLS_PHASE2_AUTHEAP:
                props += ["802-1x.phase2-autheap", phase2]
            else:
                return {"ok": False, "error": "Unsupported TTLS inner authentication: %s." % phase2}
        # Flag 0 (none): store the secret in the profile because Nyxus runs no secret agent (TRK-3114).
        props += ["802-1x.password-flags", "0"]
        secret_prop = "802-1x.password"
        secret_val = password
    else:
        private_key, err_msg = _resolve_cert_path(str(payload.get("private_key") or ""), "Private key")
        if err_msg:
            return {"ok": False, "error": err_msg}
        if not private_key:
            return {"ok": False, "error": "Choose your private key file for EAP-TLS."}
        client_cert, err_msg = _resolve_cert_path(str(payload.get("client_cert") or ""), "Client certificate")
        if err_msg:
            return {"ok": False, "error": err_msg}
        is_pkcs12 = private_key.lower().endswith((".p12", ".pfx"))
        if not client_cert and not is_pkcs12:
            return {"ok": False, "error": "Choose your client certificate file for EAP-TLS (or a .p12/.pfx bundle as the private key)."}
        if client_cert:
            props += ["802-1x.client-cert", client_cert]
        props += ["802-1x.private-key", private_key]
        if key_password:
            if _has_ctrl(key_password):
                return {"ok": False, "error": "The private key password cannot contain line breaks or null bytes."}
            props += ["802-1x.private-key-password-flags", "0"]
            secret_prop = "802-1x.private-key-password"
            secret_val = key_password

    existing, err_msg = _existing_conn_names()
    if existing is None:
        return {"ok": False, "error": err_msg}
    con_name, n = ssid, 1
    while con_name in existing:
        n += 1
        con_name = "%s (%d)" % (ssid, n)

    add_cmd = ["nmcli", "connection", "add", "type", "wifi", "con-name", con_name]
    if ifname:
        add_cmd += ["ifname", ifname]
    add_cmd += ["ssid", ssid, "--"] + props

    rc, so, err = run(add_cmd, timeout=20)
    if rc != 0:
        return {"ok": False, "error": _first_err(so, err, "Could not create the Enterprise Wi-Fi profile.", secrets)}

    m = UUID_PAREN_RE.search(so or "")
    target = ["uuid", m.group(1)] if m else ["id", con_name]

    def cleanup() -> None:
        run(["nmcli", "connection", "delete"] + target, timeout=15)

    if secret_prop:
        # S-10: write the secret only on stdin to `nmcli connection edit`, never in argv.
        # The last "yes": now and then nmcli has not noticed its own save yet when it reads "quit", asks whether to
        # leave without saving, and at the end of the input reports a failure (about 1 in 20 joins were undone here).
        edit_stdin = "set %s %s\nsave persistent\nquit\nyes\n" % (secret_prop, secret_val)
        rc, so, err = run(["nmcli", "connection", "edit"] + target, timeout=20, stdin=edit_stdin)
        if rc != 0 or NM_EDIT_ERR_RE.search((so or "") + "\n" + (err or "")):
            cleanup()
            return {"ok": False, "error": _first_err(so, err, "Could not save the authentication secret.", secrets)}

    up_cmd = ["nmcli", "-w", "30", "connection", "up"] + target
    if ifname:
        up_cmd += ["ifname", ifname]
    rc, so, err = run(up_cmd, timeout=40)
    if rc != 0:
        cleanup()
        return {"ok": False, "error": _first_err(so, err, "Could not join %s · check your credentials and certificate." % ssid, secrets)}

    return {"ok": True, "name": con_name, "ssid": ssid, "eap": eap,
            "note": "Connected to %s." % ssid}


# ───────────────────────────── VPN ─────────────────────────────

def vpn_list() -> dict:
    rc, so, err = run(["nmcli", "-t", "-f", "NAME,UUID,TYPE", "connection", "show"])
    if rc != 0:
        return {"ok": False, "error": (err.strip() or "NetworkManager is not available"), "rows": []}
    rc2, act, _ = run(["nmcli", "-t", "-f", "UUID", "connection", "show", "--active"])
    active = set(x.strip() for x in act.splitlines()) if rc2 == 0 else set()
    rows = []
    for line in so.splitlines():
        p = nm_split(line)
        if len(p) < 3 or p[2] not in ("vpn", "wireguard"):
            continue
        name, uuid, typ = p[0], p[1], p[2]
        row = {"name": name, "uuid": uuid, "type": typ, "active": uuid in active,
               "state": "up" if uuid in active else "down", "autoconnect": False, "route_all": True,
               "endpoint": "", "kind": "wireguard" if typ == "wireguard" else "openvpn"}
        rc3, d, _ = run(["nmcli", "-g", "connection.autoconnect,ipv4.never-default,vpn.service-type,vpn.data,wireguard.peers",
                         "connection", "show", "uuid", uuid])
        lines = d.splitlines() if rc3 == 0 else []
        if lines:
            row["autoconnect"] = (lines[0].strip() == "yes")
            if len(lines) > 1:
                row["route_all"] = (lines[1].strip() != "yes")
            blob = " ".join(lines[2:])
            m = re.search(r"remote\s*=\s*([^,\s]+)", blob)
            if m:
                row["endpoint"] = m.group(1)
            m = re.search(r"endpoint=([^\s,;]+)", blob)
            if m:
                row["endpoint"] = m.group(1)
            if "openvpn" in (lines[2] if len(lines) > 2 else ""):
                row["kind"] = "openvpn"
        rows.append(row)
    return {"ok": True, "rows": rows}


def find_vpn(name: str):
    for r in vpn_list().get("rows", []):
        if r["name"] == name:
            return r
    return None


def vpn_set(name: str, prop: str, val: str, ok_note: str) -> dict:
    row = find_vpn(name)
    if row is None:
        return {"ok": False, "error": "No VPN called %s." % name}
    rc, _, err = run(["nmcli", "connection", "modify", "uuid", row["uuid"], prop, val])
    if rc != 0:
        return {"ok": False, "error": err.strip() or "refused"}
    return {"ok": True, "note": ok_note}


def vpn_validate(text: str):
    """(kind, problem). WireGuard needs [Interface]+PrivateKey and a [Peer]+Endpoint; OpenVPN a remote line."""
    t = text.replace("\r\n", "\n")
    if re.search(r"^\s*\[Interface\]", t, re.M):
        if not re.search(r"^\s*PrivateKey\s*=\s*\S+", t, re.M):
            return "wireguard", "This WireGuard file has no PrivateKey, so it cannot connect."
        if not re.search(r"^\s*\[Peer\]", t, re.M):
            return "wireguard", "This WireGuard file has no [Peer] section."
        if not re.search(r"^\s*Endpoint\s*=\s*\S+", t, re.M):
            return "wireguard", "This WireGuard file has no Endpoint (the server to connect to)."
        return "wireguard", ""
    if re.search(r"^\s*remote\s+\S+", t, re.M) or re.search(r"^\s*client\s*$", t, re.M):
        if not re.search(r"^\s*remote\s+\S+", t, re.M):
            return "openvpn", "This OpenVPN file has no remote line (the server to connect to)."
        return "openvpn", ""
    return "", "This does not look like a WireGuard (.conf) or OpenVPN (.ovpn) file."


# Lines that make a VPN file RUN something. NetworkManager's importers ignore most of them today, but
# Nyxus never passes them on: script hooks are stripped (and the person is told), and a file that
# loads a plugin or pulls in another config is refused.
WG_HOOKS = ("preup", "postup", "predown", "postdown")
OVPN_STRIP = ("up", "down", "route-up", "route-pre-down", "ipchange", "client-connect", "client-disconnect",
              "learn-address", "auth-user-pass-verify", "tls-verify", "script-security", "iproute", "up-restart")
OVPN_REFUSE = ("plugin", "config")
# OpenVPN directives that name a file: a relative path is made absolute against the original file's
# folder, so the private copy we import still finds the ca/cert/key next to the original.
OVPN_FILES = ("ca", "cert", "key", "tls-auth", "tls-crypt", "tls-crypt-v2", "pkcs12", "dh", "crl-verify",
              "extra-certs", "secret", "auth-user-pass", "http-proxy-user-pass")


# Inline blocks OpenVPN knows: their content is data (certificates, keys), not directives. <connection>
# holds directives, so its lines are checked like any other. Any other tag, or a block that never
# closes, is refused: we can not tell what OpenVPN would make of what follows.
OVPN_INLINE_DATA = ("ca", "cert", "key", "tls-auth", "tls-crypt", "tls-crypt-v2", "dh", "extra-certs", "pkcs12",
                    "secret", "crl-verify", "http-proxy-user-pass", "auth-user-pass", "peer-fingerprint")


def ovpn_tokens(line: str) -> list[str]:
    """Split one OpenVPN config line the way OpenVPN does: whitespace separates, "double quotes" group
    (with backslash escapes), 'single quotes' group literally, a backslash escapes the next character."""
    out, cur, i, n, have = [], [], 0, len(line), False
    while i < n:
        ch = line[i]
        if ch == '"':
            have = True
            i += 1
            while i < n and line[i] != '"':
                if line[i] == "\\" and i + 1 < n:
                    i += 1
                cur.append(line[i])
                i += 1
            i += 1
        elif ch == "'":
            have = True
            j = line.find("'", i + 1)
            j = n if j < 0 else j
            cur.append(line[i + 1:j])
            i = j + 1
        elif ch == "\\" and i + 1 < n:
            have = True
            cur.append(line[i + 1])
            i += 2
        elif ch.isspace():
            if have:
                out.append("".join(cur))
                cur, have = [], False
            i += 1
        else:
            have = True
            cur.append(ch)
            i += 1
    if have:
        out.append("".join(cur))
    return out


def ovpn_quote(arg: str) -> str:
    if arg and not re.search(r'[\s"\'\\#;]', arg):
        return arg
    return '"' + arg.replace("\\", "\\\\").replace('"', '\\"') + '"'


def vpn_sanitize(kind: str, text: str, origin: Path):
    """(text, stripped directive names, refusal or ""). Directive names are read the way the VPN tool
    reads them (OpenVPN: quotes and backslashes undone, leading dashes and case ignored), so a quoted
    or escaped "up" is still an up hook. Inline data blocks (<ca>...</ca>) are kept as they are."""
    out, stripped = [], []
    inline = None
    for line in text.replace("\r\n", "\n").split("\n"):
        s = line.strip()
        if kind == "wireguard":
            m = re.match(r"^[\"']?([A-Za-z]+)[\"']?\s*=", s)
            if m and m.group(1).lower() in WG_HOOKS:
                stripped.append(m.group(1))
                continue
            out.append(line)
            continue
        if inline:
            # OpenVPN (read_inline_file) ends the block at the first line that, after leading blanks,
            # STARTS WITH "</tag>" (exact case), whatever follows it. Anything that could read as a close
            # tag one way and as data another (text after it, other case) is refused: the lines after it
            # would be directives to OpenVPN and data to us, or the other way round.
            low = line.lstrip().lower()
            if low.startswith("</%s>" % inline[1]):
                if line.strip() != "</%s>" % inline[0]:
                    return "", stripped, ("This OpenVPN file closes its <%s> block in an unusual way (%s), which OpenVPN "
                                          "and Nyxus could read differently. Ask your VPN provider for a plain profile."
                                          % (inline[0][:40], line.strip()[:40]))
                inline = None
            out.append(line)
            continue
        m = re.match(r"^<\s*(/?)\s*([A-Za-z0-9_-]+)\s*>$", s)
        if not m and s and s[0] not in "#;":
            # a block tag OpenVPN would still see once quotes and comments are undone ("<ca>", <ca> # x)
            t0 = ovpn_tokens(re.split(r"\s[#;]", s, maxsplit=1)[0])
            if t0 and t0[0].startswith("<") and t0[0].endswith(">"):
                return "", stripped, ("This OpenVPN file has a block tag written in an unusual way (%s), so Nyxus can not "
                                      "tell how it would be read. Ask your VPN provider for a plain profile." % s[:40])
        if m:
            if m.group(1) == "" and (s != "<%s>" % m.group(2)):
                return "", stripped, ("This OpenVPN file has a block tag written in an unusual way (%s), so Nyxus can not "
                                      "tell how it would be read. Ask your VPN provider for a plain profile." % s[:40])
            tag = m.group(2).lower()
            if m.group(1):
                if tag == "connection":
                    out.append(line)
                    continue
                return "", stripped, "This OpenVPN file has a stray </%s> tag, so Nyxus can not tell how it would be read." % tag
            if tag == "connection":
                out.append(line)              # its directives follow and are checked line by line
                continue
            if tag not in OVPN_INLINE_DATA:
                return "", stripped, ("This OpenVPN file has an unknown <%s> block, so Nyxus can not tell how the lines "
                                      "after it would be read. Ask your VPN provider for a plain profile." % tag[:40])
            inline = (m.group(2), tag)          # (as written: OpenVPN matches the close tag by exact case, lower)
            out.append(line)
            continue
        if not s or s[0] in "#;":
            out.append(line)
            continue
        toks = ovpn_tokens(s)
        if not toks:
            out.append(line)
            continue
        word = toks[0].strip().lower().lstrip("-")
        if word == "setenv" and len(toks) >= 3 and toks[1] == "opt":
            # OpenVPN reads "setenv opt <directive> ..." as <directive> itself (only its errors become
            # warnings), so "setenv opt up /x" IS an up hook
            word = toks[2].strip().lower().lstrip("-")
        if word in OVPN_REFUSE:
            return "", stripped, ("This OpenVPN file loads a plugin or another file (%s), which Nyxus does not import. "
                                  "Ask your VPN provider for a plain profile." % word)
        if word in OVPN_STRIP:
            stripped.append(word)
            continue
        if word in OVPN_FILES and len(toks) >= 2 and toks[1] != "[inline]":
            arg = toks[1]
            if not arg.startswith("/"):
                arg = str((origin.parent / arg).resolve())
            line = " ".join([word] + [ovpn_quote(arg)] + [ovpn_quote(t) for t in toks[2:]])
        out.append(line)
    if inline:
        return "", stripped, "This OpenVPN file opens a <%s> block that never closes." % inline[0]
    return "\n".join(out), stripped, ""


def vpn_import(path: str) -> dict:
    p = Path(path)
    if not p.is_file():
        return {"ok": False, "error": "That file is not there any more."}
    if p.stat().st_size > 1024 * 1024:
        return {"ok": False, "error": "That file is too big to be a VPN configuration."}
    try:
        text = p.read_text(encoding="utf-8", errors="replace")
    except OSError as e:
        return {"ok": False, "error": "The file could not be read: %s" % e}
    kind, problem = vpn_validate(text)
    if problem:
        return {"ok": False, "error": problem, "kind": kind}
    base = p.stem
    if kind == "wireguard":
        # NetworkManager names the connection and the interface after the file, and a Linux interface
        # name is 15 characters at most, so a long name is shortened on a private copy.
        base = WG_IFACE_RE.sub("-", base).strip("-") or "wg-vpn"
        base = base[:15]
    existing = {r["name"] for r in vpn_list().get("rows", [])}
    name, n = base, 1
    while name in existing:
        n += 1
        name = (base[:12] + "-%d" % n) if kind == "wireguard" else "%s-%d" % (base, n)
    text, stripped, refusal = vpn_sanitize(kind, text, p.resolve())
    if refusal:
        return {"ok": False, "error": refusal, "kind": kind}
    stage = state_dir() / "vpn-import"
    stage.mkdir(parents=True, exist_ok=True)
    os.chmod(stage, 0o700)
    ext = ".conf" if kind == "wireguard" else ".ovpn"
    copy = stage / (name + ext)
    # the copy can hold a private key: created 0600 from the start, and gone again right after the import
    fd = os.open(copy, os.O_WRONLY | os.O_CREAT | os.O_TRUNC | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as fh:
        fh.write(text)
    os.chmod(copy, 0o600)
    try:
        rc, so, err = run(["nmcli", "connection", "import", "type", "wireguard" if kind == "wireguard" else "openvpn", "file", str(copy)], timeout=40)
    finally:
        try:
            copy.unlink()
        except OSError:
            pass
    if rc != 0:
        msg = (err or so).strip().splitlines()
        return {"ok": False, "error": msg[-1] if msg else "NetworkManager refused the file", "kind": kind}
    note = "Imported as %s. Your original file is untouched." % name
    if stripped:
        note += " Left out %d line%s that would run a program (%s): Nyxus never runs scripts from a VPN file." % (
            len(stripped), "" if len(stripped) == 1 else "s", ", ".join(sorted(set(stripped))))
    return {"ok": True, "name": name, "kind": kind, "note": note, "stripped": sorted(set(stripped))}


def tailscale(action: str | None) -> dict:
    if which("tailscale") is None:
        return {"installed": False}
    if action in ("up", "down"):
        rc, _, err = run(["tailscale", action], timeout=40)
        if rc != 0:
            return {"installed": True, "ok": False, "error": err.strip().splitlines()[0] if err.strip() else "refused"}
    rc, so, err = run(["tailscale", "status", "--json"])
    if rc != 0:
        return {"installed": True, "ok": False, "error": (err.strip() or "tailscale is not running")[:200], "running": False}
    try:
        j = json.loads(so)
    except ValueError:
        return {"installed": True, "ok": False, "error": "unreadable status"}
    me = j.get("Self") or {}
    return {"installed": True, "ok": True, "running": j.get("BackendState") == "Running",
            "state": j.get("BackendState", ""), "host": me.get("HostName", ""),
            "ips": me.get("TailscaleIPs", []), "peers": len(j.get("Peer") or {})}


# ───────────────────────────── entry ─────────────────────────────

def main(argv: list[str]) -> int:
    a = argv[1:]
    try:
        bt = None
        if "--bt" in a:
            i = a.index("--bt")
            bt = a[i + 1] if i + 1 < len(a) and a[i + 1] in ("on", "off", "none") else None
            a = a[:i] + a[i + 2:]
        if a[:2] == ["airplane", "status"]:
            return say(airplane_status(bt))
        if a[:2] == ["airplane", "set"] and len(a) == 3 and a[2] in ("on", "off"):
            return say(airplane_set(a[2] == "on", bt))
        if a[:2] == ["portal", "status"]:
            return say(portal_snapshot())
        if a[:2] == ["portal", "open"]:
            return say(portal_open(a[2] if len(a) > 2 else None))
        if a[:2] == ["portal", "stream"]:
            return portal_stream()
        if a[:2] == ["hotspot", "status"]:
            return say(hotspot_status())
        if a[:2] == ["hotspot", "qr"]:
            return say(hotspot_qr())
        if a[:2] == ["hotspot", "band"] and len(a) == 3:
            return say(hotspot_band(a[2]))
        if a[:2] == ["wifi", "enterprise-connect"] and len(a) == 2:
            return say(wifi_enterprise_connect())
        if a[:2] == ["vpn", "list"]:
            return say(vpn_list())
        if a[:2] == ["vpn", "auto"] and len(a) == 4 and a[3] in ("yes", "no"):
            return say(vpn_set(a[2], "connection.autoconnect", a[3],
                               "Connects by itself at login." if a[3] == "yes" else "Connects only when you ask."))
        if a[:2] == ["vpn", "route"] and len(a) == 4 and a[3] in ("all", "only"):
            return say(vpn_set(a[2], "ipv4.never-default", "no" if a[3] == "all" else "yes",
                               "All traffic goes through the VPN." if a[3] == "all" else "Only the VPN's own network goes through it."))
        if a[:2] == ["vpn", "import"] and len(a) == 3:
            return say(vpn_import(a[2]))
        if a[:2] == ["vpn", "tailscale"]:
            return say(tailscale(a[2] if len(a) > 2 else None))
    except Exception as e:  # a helper must answer, never traceback into the UI
        return say({"ok": False, "error": "%s: %s" % (type(e).__name__, e)})
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv))
