#!/usr/bin/env python3
"""nm-agent.py: the Nyxus network password agent (org.freedesktop.NetworkManager.SecretAgent), audit F8 (T-0108).

Without one, NetworkManager had nobody to ask: a VPN whose password is not saved could not connect at all (an imported
.ovpn file is marked "ask an agent"), and a Wi-Fi password that had changed could only be fixed by forgetting the
network. Shaped like bt-agent.py: the shell (NmAgent.qml) runs this as a long-lived child, it registers with
NetworkManager's AgentManager, asks the shell in JSON lines and holds each D-Bus reply until the person answers.

stdout (one JSON object per line, to the shell). A password is NEVER written there:
  {"ev":"status","registered":bool,"nm":bool}
  {"ev":"request","id":N,"kind":K,"name":..,"user":..,"again":bool,"started":bool,"message":..,"timeout":S,"remember":R,
   "fields":[{"key":..,"label":L,"echo":bool}]}
        K = wifi | enterprise | wired | vpn | broadband
        L = password | wifi | wep | keypass | certpass | group | pin | proxy | code | wgkey (NmAgent.qml words them)
        started = the person just asked for this connection (else it is an automatic one: do not take their keyboard)
        again = what was used before was not accepted;  remember = profile | keyring | no
  {"ev":"refused","id":N,"key":..,"why":"empty|short|long"}    the answer cannot be right; the question stays open
  {"ev":"done","id":N,"result":"accepted|cancelled|timeout|stopped"}    stopped = NetworkManager gave up asking
stdin (one JSON object per line, from the shell):
  {"cmd":"answer","id":N,"values":{key: text}} | {"cmd":"reject","id":N} | {"cmd":"state"} | {"cmd":"quit"}

Where an answer is kept is the connection's own choice (its "-flags"): 0 = NetworkManager saves it in the profile,
1 = this agent keeps it in the keyring (the attributes nm-applet and GNOME use, so they share it), 2 = asked each time.

Only the owner of NetworkManager's bus name may ask; anybody else on the system bus is refused.
NYXUS_NM_AGENT_BUS=<dbus address> selects a private bus (tests); NYXUS_NM_AGENT_TIMEOUT=<s> the answer time
(110: NetworkManager stops waiting at 120).
"""
import json
import os
import re
import shutil
import subprocess
import sys
import threading

import dbus
import dbus.service
import dbus.mainloop.glib
from gi.repository import GLib

NM = "org.freedesktop.NetworkManager"
IFACE = NM + ".SecretAgent"
AGENT_PATH = "/org/freedesktop/NetworkManager/SecretAgent"
MANAGER_PATH = "/org/freedesktop/NetworkManager/AgentManager"
IDENTIFIER = "org.nyxus.NmAgent"
CAP_VPN_HINTS = 1
ALLOW_INTERACTION, REQUEST_NEW, USER_REQUESTED = 0x1, 0x2, 0x4
AGENT_OWNED, NOT_SAVED, NOT_REQUIRED = 1, 2, 4
ANSWER_TIMEOUT = float(os.environ.get("NYXUS_NM_AGENT_TIMEOUT", "110"))
SCHEMA = "org.freedesktop.NetworkManager.Connection"

EAP_PASSWORD = {"peap", "ttls", "fast", "leap", "pwd", "md5"}
# the sign-in name and the secrets each VPN plugin wants when NetworkManager does not name them itself
VPN_USER = {"openvpn": "username", "vpnc": "Xauth username", "l2tp": "user", "pptp": "user", "sstp": "user",
            "strongswan": "user", "fortisslvpn": "user"}
VPN_ASK = {"vpnc": [("IPSec secret", "group"), ("Xauth password", "password")]}
VPN_LABEL = {"cert-pass": "certpass", "http-proxy-password": "proxy", "challenge-response": "code",
             "IPSec secret": "group", "otp": "code", "pin": "pin"}
VPN_OWN_WINDOW = {"openconnect"}          # signs in on a web page of its own: a password box cannot do it


def out(obj):
    try:
        sys.stdout.write(json.dumps(obj, separators=(",", ":")) + "\n")
        sys.stdout.flush()
    except (BrokenPipeError, ValueError):
        GLib.idle_add(lambda: (LOOP.quit(), False)[1])     # the shell is gone: nobody to ask any more


def _err(name):
    return type(name, (dbus.DBusException,), {"_dbus_error_name": IFACE + "." + name})


NoSecrets, UserCanceled, AgentCanceled, NotAuthorized = (_err(n) for n in
                                                         ("NoSecrets", "UserCanceled", "AgentCanceled", "NotAuthorized"))


def num(v, default=0):
    try:
        return int(str(v))
    except ValueError:
        return default


def pem_locked(path):
    """Is this private key file itself protected with a password?"""
    try:
        with open(path, "rb") as fh:
            head = fh.read(65536)
    except OSError:
        return False
    return path.lower().endswith((".p12", ".pfx")) or b"ENCRYPTED" in head


def field(key, label, flags=0, low=1, high=0, echo=False):
    return {"key": key, "label": label, "flags": flags, "low": low, "high": high, "echo": echo}


def network_name(conn):
    ssid = conn.get("802-11-wireless", {}).get("ssid")
    if ssid:
        text = bytes(bytearray(int(b) for b in ssid)).decode("utf-8", "replace")
        if text.strip():
            return text
    return str(conn.get("connection", {}).get("id", ""))


def wanted(conn, setting, hints, again=False):
    """(kind, user name, message, fields) for one GetSecrets call. No fields = nothing this agent can ask for."""
    s = conn.get(setting, {})
    wifi = "802-11-wireless" in conn
    hints = [str(h) for h in hints]
    if setting == "802-11-wireless-security":
        mgmt = str(s.get("key-mgmt", ""))
        if mgmt == "none":
            return "wifi", "", "", [field("wep-key%d" % num(s.get("wep-tx-keyidx", 0)), "wep", num(s.get("wep-key-flags", 0)), 5, 32)]
        if mgmt == "ieee8021x":
            return "wifi", str(s.get("leap-username", "")), "", [field("leap-password", "password", num(s.get("leap-password-flags", 0)))]
        # WPA2 needs 8 to 63 characters (or 64 hex digits); WPA3 alone takes any length
        low, high = (1, 0) if mgmt == "sae" else (8, 64)
        return "wifi", "", "", [field("psk", "wifi", num(s.get("psk-flags", 0)), low, high)]
    if setting == "802-1x":
        eap = {str(e) for e in s.get("eap", [])}
        known = {"password": "password", "private-key-password": "keypass", "phase2-private-key-password": "keypass", "pin": "pin"}
        keys = [h for h in hints if h in known]
        if not keys:
            keys = ["private-key-password"] if "tls" in eap else ["pin"] if eap & {"sim", "aka"} else ["password"]
        return ("enterprise" if wifi else "wired"), str(s.get("identity", "")), "", \
            [field(k, known[k], num(s.get(k + "-flags", 0))) for k in keys]
    if setting == "wireguard":
        return "vpn", "", "", [field("private-key", "wgkey", num(s.get("private-key-flags", 0)), 44, 44)]
    if setting in ("gsm", "cdma", "pppoe"):
        key = "pin" if setting == "gsm" and "pin" in hints else "password"
        return ("wired" if setting == "pppoe" else "broadband"), str(s.get("username", "")), "", \
            [field(key, key, num(s.get(key + "-flags", 0)))]
    if setting == "vpn":
        return ("vpn",) + vpn_wanted(s, hints, again)
    return "wifi", "", "", []


def vpn_wanted(s, hints, again):
    service = str(s.get("service-type", "")).rsplit(".", 1)[-1]
    data = {str(k): str(v) for k, v in s.get("data", {}).items()}
    have = set() if again else {str(k) for k, v in s.get("secrets", {}).items() if str(v)}
    user = str(s.get("user-name", "") or data.get(VPN_USER.get(service, "user"), ""))
    message, named, echo = "", [], set()
    for h in hints:
        if h.startswith("x-vpn-message:"):
            message = h.split(":", 1)[1].strip()
        elif h.startswith(("x-dynamic-challenge:", "x-dynamic-challenge-echo:")):
            key = h.split(":", 1)[1] or "challenge-response"
            named.append(key)
            if "-echo:" in h:
                echo.add(key)
        elif not h.startswith("x-"):
            named.append(h)
    if service in VPN_OWN_WINDOW:
        return user, message, []
    flags = lambda k: num(data.get(k + "-flags", 0))  # noqa: E731
    if named:
        keys = list(dict.fromkeys(named))
    elif service in VPN_ASK:
        keys = [k for k, _l in VPN_ASK[service]]
    elif service == "openvpn":
        kind = data.get("connection-type", "")
        keys = ["password"] if kind.startswith("password") else []
        if kind in ("tls", "password-tls") and (flags("cert-pass") & (AGENT_OWNED | NOT_SAVED) or pem_locked(data.get("key", ""))):
            keys.append("cert-pass")
        if data.get("http-proxy-username"):
            keys.append("http-proxy-password")
    else:
        keys = ["password"]
    # one that is saved and was not refused need not be asked again; a named one is always wanted
    keys = [k for k in keys if named or (not flags(k) & NOT_REQUIRED and k not in have)]
    return user, message, [field(k, VPN_LABEL.get(k, "password"), flags(k), echo=k in echo) for k in keys]


class Keyring:
    """secret-tool, off the main loop: an unlock prompt may stand there for a minute."""

    def __init__(self):
        self.tool = shutil.which("secret-tool")

    @staticmethod
    def attrs(uuid, setting, key):
        return ["xdg:schema", SCHEMA, "connection-uuid", uuid, "setting-name", setting, "setting-key", key]

    def run(self, argv, text=None):
        try:
            r = subprocess.run([self.tool] + argv, input=text, capture_output=True, text=True, timeout=90)
            return r.returncode, r.stdout
        except (OSError, subprocess.SubprocessError):
            return 1, ""

    def later(self, work, then=None):
        def go():
            res = work()
            if then:
                GLib.idle_add(lambda: (then(res), False)[1])
        threading.Thread(target=go, daemon=True).start()

    def lookup(self, uuid, setting, keys, then):
        def work():
            got = {}
            for k in keys:
                rc, text = self.run(["lookup"] + self.attrs(uuid, setting, k))
                if rc == 0 and text:
                    got[k] = text
            return got
        self.later(work, then)

    def store(self, uuid, name, setting, values):
        if self.tool and values:
            self.later(lambda: [self.run(["store", "--label=Network secret for %s/%s/%s" % (name, setting, k)]
                                         + self.attrs(uuid, setting, k), v) for k, v in values.items()])

    def clear(self, uuid):
        if self.tool and uuid:
            self.later(lambda: self.run(["clear", "xdg:schema", SCHEMA, "connection-uuid", uuid]))


class Pending:
    def __init__(self, rid, conn, path, setting, fields, ok, err):
        self.id, self.conn, self.path, self.setting, self.fields = rid, conn, str(path), str(setting), fields
        self.ok, self.err, self.timer = ok, err, None
        self.uuid = str(conn.get("connection", {}).get("uuid", ""))


class Agent(dbus.service.Object):
    def __init__(self, bus):
        super().__init__(bus, AGENT_PATH)
        self.bus, self.next_id, self.pending = bus, 1, {}
        self.registered = self.nm_up = False
        self.nm_owner, self.reg_timer, self.reg_wait = "", None, 2
        self.keyring = Keyring()

    # ---- NetworkManager's side ------------------------------------------------------------
    def allowed(self, sender, err=None):
        if self.nm_owner and str(sender) == self.nm_owner:
            return True
        e = NotAuthorized("only NetworkManager may ask")
        if err is None:
            raise e
        err(e)
        return False

    @dbus.service.method(IFACE, in_signature="a{sa{sv}}osasu", out_signature="a{sa{sv}}", sender_keyword="sender",
                         async_callbacks=("ok", "err"))
    def GetSecrets(self, connection, connection_path, setting_name, hints, flags, ok, err, sender=None):
        if not self.allowed(sender, err):
            return
        setting, flags = str(setting_name), int(flags)
        kind, user, message, fields = wanted(connection, setting, hints, bool(flags & REQUEST_NEW))
        if not fields:
            err(NoSecrets("nothing to ask for"))
            return
        for p in list(self.pending.values()):          # asked again for the same thing: the old question is over
            if p.path == str(connection_path) and p.setting == setting:
                self.close(p.id, "stopped", AgentCanceled("asked again"))
        p = Pending(self.next_id, connection, connection_path, setting, fields, ok, err)
        self.next_id += 1
        self.pending[p.id] = p
        facts = {"kind": kind, "user": user, "message": message, "again": bool(flags & REQUEST_NEW),
                 "started": bool(flags & USER_REQUESTED)}
        mine = [f["key"] for f in fields if f["flags"] & AGENT_OWNED]
        if self.keyring.tool and p.uuid and len(mine) == len(fields) and not flags & REQUEST_NEW:
            self.keyring.lookup(p.uuid, setting, mine, lambda got: self.looked(p, got, facts, flags))
        else:
            self.looked(p, {}, facts, flags)

    def looked(self, p, got, facts, flags):
        if p.id not in self.pending:
            return                                     # cancelled while the keyring was busy
        if len(got) == len(p.fields):
            self.reply(p, got, quiet=True)
        elif not flags & ALLOW_INTERACTION:
            self.close(p.id, "", NoSecrets("not saved"), quiet=True)
        else:
            self.ask(p, facts)

    def ask(self, p, facts):
        fl = [f["flags"] for f in p.fields]
        remember = "no" if any(f & NOT_SAVED for f in fl) else "profile" if not any(f & AGENT_OWNED for f in fl) \
            else "keyring" if self.keyring.tool else "no"
        p.timer = GLib.timeout_add(int(ANSWER_TIMEOUT * 1000), self.on_timeout, p.id)
        out({"ev": "request", "id": p.id, "name": network_name(p.conn), "timeout": ANSWER_TIMEOUT, "remember": remember,
             "fields": [{k: f[k] for k in ("key", "label", "echo")} for f in p.fields], **facts})

    @dbus.service.method(IFACE, in_signature="os", out_signature="", sender_keyword="sender")
    def CancelGetSecrets(self, connection_path, setting_name, sender=None):
        self.allowed(sender)
        for p in list(self.pending.values()):
            if p.path == str(connection_path) and p.setting == str(setting_name):
                self.close(p.id, "stopped", AgentCanceled("NetworkManager stopped asking"))

    @dbus.service.method(IFACE, in_signature="a{sa{sv}}o", out_signature="", sender_keyword="sender")
    def SaveSecrets(self, connection, connection_path, sender=None):
        self.allowed(sender)
        c = connection.get("connection", {})
        for setting, s in connection.items():
            values, flags = (s.get("secrets", {}), s.get("data", {})) if setting == "vpn" else (s, s)
            keep = {str(k): str(v) for k, v in values.items()
                    if isinstance(v, str) and str(v) and num(flags.get(str(k) + "-flags", 0)) & AGENT_OWNED}
            self.keyring.store(str(c.get("uuid", "")), str(c.get("id", "")), str(setting), keep)

    @dbus.service.method(IFACE, in_signature="a{sa{sv}}o", out_signature="", sender_keyword="sender")
    def DeleteSecrets(self, connection, connection_path, sender=None):
        self.allowed(sender)
        self.keyring.clear(str(connection.get("connection", {}).get("uuid", "")))

    # ---- answers ---------------------------------------------------------------------------
    def close(self, rid, result, error=None, value=None, quiet=False):
        p = self.pending.pop(rid, None)
        if p is None:
            return
        if p.timer:
            GLib.source_remove(p.timer)
        if error is not None:
            p.err(error)
        else:
            p.ok(value)
        if not quiet and p.timer:                      # only a question the shell has seen has an end to show
            out({"ev": "done", "id": rid, "result": result})

    def reply(self, p, values, quiet=False):
        if p.setting == "vpn":
            inner = {"secrets": dbus.Dictionary(values, signature="ss")}
        else:
            inner = {k: dbus.String(v, variant_level=1) for k, v in values.items()}
        self.close(p.id, "accepted", value=dbus.Dictionary({p.setting: dbus.Dictionary(inner, signature="sv")},
                                                           signature="sa{sv}"), quiet=quiet)

    def on_timeout(self, rid):
        p = self.pending.pop(rid, None)
        if p:
            p.err(UserCanceled("no answer in time"))
            out({"ev": "done", "id": rid, "result": "timeout"})
        return False

    def answer(self, p, values):
        got = {}
        for f in p.fields:
            v = values.get(f["key"])
            v = v if isinstance(v, str) else ""
            n = len(v.encode("utf-8"))
            why = "empty" if not v else "short" if n < f["low"] else "long" if f["high"] and n > f["high"] else ""
            if f["label"] == "wifi" and n == 64 and f["high"] and not re.fullmatch(r"[0-9A-Fa-f]{64}", v):
                why = "long"                           # 64 characters are only a WPA key when they are hex digits
            if why:
                out({"ev": "refused", "id": p.id, "key": f["key"], "why": why})
                return
            got[f["key"]] = v
        name = str(p.conn.get("connection", {}).get("id", ""))
        self.keyring.store(p.uuid, name, p.setting, {f["key"]: got[f["key"]] for f in p.fields
                                                     if f["flags"] & AGENT_OWNED and not f["flags"] & NOT_SAVED})
        self.reply(p, got)

    def command(self, c):
        cmd, p = c.get("cmd"), self.pending.get(c.get("id"))
        if cmd == "state":
            self.status()
        elif cmd == "quit":
            LOOP.quit()
        elif p is None:
            return                                     # answered a moment too late
        elif cmd == "answer":
            self.answer(p, c.get("values") if isinstance(c.get("values"), dict) else {})
        elif cmd == "reject":
            self.close(p.id, "cancelled", UserCanceled("the person said no"))

    # ---- registration ----------------------------------------------------------------------
    def status(self):
        out({"ev": "status", "registered": self.registered, "nm": self.nm_up})

    def manager(self):
        return dbus.Interface(self.bus.get_object(NM, MANAGER_PATH, introspect=False), NM + ".AgentManager")

    def schedule_register(self, ms=0):
        if self.reg_timer:
            GLib.source_remove(self.reg_timer)
        self.reg_timer = GLib.timeout_add(ms, self.register)

    def register(self):
        self.reg_timer = None
        if not self.nm_up or self.registered:
            return False

        def good():
            self.registered, self.reg_wait = True, 2
            self.status()

        def bad(e):
            # NetworkManager only takes agents from an active session: try again, less and less often
            print("register: %s" % e.get_dbus_name(), file=sys.stderr, flush=True)
            self.reg_wait = min(60, self.reg_wait * 2)
            self.schedule_register(self.reg_wait * 1000)
        self.manager().RegisterWithCapabilities(IDENTIFIER, dbus.UInt32(CAP_VPN_HINTS), reply_handler=good, error_handler=bad)
        return False

    def unregister(self):
        for rid in list(self.pending):
            self.close(rid, "stopped", AgentCanceled("the agent is closing"))
        if self.registered:
            self.registered = False
            try:
                self.manager().Unregister(timeout=2)
            except dbus.DBusException:
                pass

    def on_nm_owner(self, owner):
        self.nm_owner, self.nm_up, self.registered = str(owner), bool(owner), False
        for rid in list(self.pending):
            self.close(rid, "stopped", AgentCanceled("NetworkManager went away"))
        self.status()
        if self.nm_up:
            self.schedule_register()


def on_stdin(fd, cond, state, buf=[b""]):  # noqa: B006
    data = os.read(fd.fileno(), 65536) if cond & GLib.IO_IN else b""
    if not data:
        LOOP.quit()
        return False
    buf[0] += data
    while b"\n" in buf[0]:
        line, buf[0] = buf[0].split(b"\n", 1)
        if not line.strip():
            continue
        try:
            c = json.loads(line.decode("utf-8", "replace"))
            if state["agent"] is not None:
                state["agent"].command(c)
            elif c.get("cmd") == "quit":
                LOOP.quit()
            else:
                out({"ev": "status", "registered": False, "nm": False})
        except (ValueError, AttributeError, TypeError):
            out({"ev": "error", "msg": "bad command line"})
    return True


def main():
    global LOOP
    dbus.mainloop.glib.DBusGMainLoop(set_as_default=True)
    LOOP = GLib.MainLoop()
    state = {"agent": None}

    def attach():
        if state["agent"] is not None:
            return False
        try:
            addr = os.environ.get("NYXUS_NM_AGENT_BUS", "")
            bus = dbus.bus.BusConnection(addr) if addr else dbus.SystemBus()
        except dbus.DBusException:
            return True                                # the bus is not there yet: try again
        state["agent"] = Agent(bus)
        bus.watch_name_owner(NM, state["agent"].on_nm_owner)
        return False

    GLib.io_add_watch(sys.stdin, GLib.IO_IN | GLib.IO_HUP, on_stdin, state)
    if attach():
        GLib.timeout_add(2000, attach)
    try:
        LOOP.run()
    except KeyboardInterrupt:
        pass
    if state["agent"] is not None:
        state["agent"].unregister()


LOOP = None

if __name__ == "__main__":
    main()
