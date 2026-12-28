#!/usr/bin/env python3
"""media-mpris.py SOCK — the MPRIS face of the Media app's own player.

WHY (app/media, 2026-11-30)
  Media plays through a headless mpv on a private IPC socket. The bar's fog
  lyrics and beat, the docked Media pop, the lock-screen strip, the flyout card
  and the keyboard media keys all find players through MPRIS. mpv only speaks
  MPRIS through the mpv-mpris plugin, which the Alienware has
  (/etc/mpv/scripts/mpris.so) and the MSI does not -- so on the MSI none of
  those surfaces could see or pause Media's music, and the app's own lyrics and
  art (which come from MediaSource, i.e. MPRIS) were blank for its own songs.

  This bridge is that plugin, written for Media: one process per player, on
  the session bus as org.mpris.MediaPlayer2.nyxus_media, with the library's
  own title / album / cover / rating for each song. It also keeps two records
  Media needs and mpv cannot keep: finished listens (play counts, history)
  and the session (the queue and position, so Media can resume it).

  And it watches the ends of the queue (T-0279): when the last song has ended it asks media-io.py to go on with more of the
  library; Next and Previous with nowhere to go are media-io.py's too, so the bar, the media keys and the lock screen do what
  the window does. A song that cannot be played is named, and when the drive with the music is gone the queue rests where it
  was instead of running through to its end.

  It starts with the player (media-io.py play) and exits when the player
  does. Media's mpv is started with --load-scripts=no, so there is never a
  second MPRIS copy of the same player.

SAFETY
  It sends mpv the same commands the Media window already sends. It writes
  only Media's own files (session.json; play counts via `media-io.py played`).
"""
from __future__ import annotations

import fcntl
import hashlib
import json
import os
import socket
import subprocess
import sys
import time
from pathlib import Path
from urllib.parse import quote

import gi
gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

SOCK = Path(sys.argv[1]) if len(sys.argv) > 1 else Path.home() / ".cache/nyxus/media.sock"
CACHE = SOCK.parent
PIDF = CACHE / "media-mpris.pid"
IO = Path(__file__).resolve().with_name("media-io.py")
DATA = Path.home() / ".local/share/nyxus/media"
LIB = DATA / "library.json"
STATS = DATA / "stats.json"
SESSION = DATA / "session.json"            # the queue; written when its songs or their order change
SESSION_AT = DATA / "session-at.json"      # the place in it; written each few seconds
CFG = Path.home() / ".config/nyxus/media.json"
NAME = "org.mpris.MediaPlayer2.nyxus_media"
OBJ = "/org/mpris/MediaPlayer2"
ROOT_IF = "org.mpris.MediaPlayer2"
PLAYER_IF = "org.mpris.MediaPlayer2.Player"
NO_TRACK = "/org/mpris/MediaPlayer2/TrackList/NoTrack"
VOL_MAX = 100

XML = """
<node>
  <interface name="org.mpris.MediaPlayer2">
    <method name="Raise"/>
    <method name="Quit"/>
    <property name="CanQuit" type="b" access="read"/>
    <property name="CanRaise" type="b" access="read"/>
    <property name="CanSetFullscreen" type="b" access="read"/>
    <property name="Fullscreen" type="b" access="read"/>
    <property name="HasTrackList" type="b" access="read"/>
    <property name="Identity" type="s" access="read"/>
    <property name="DesktopEntry" type="s" access="read"/>
    <property name="SupportedUriSchemes" type="as" access="read"/>
    <property name="SupportedMimeTypes" type="as" access="read"/>
  </interface>
  <interface name="org.mpris.MediaPlayer2.Player">
    <method name="Next"/>
    <method name="Previous"/>
    <method name="Pause"/>
    <method name="PlayPause"/>
    <method name="Stop"/>
    <method name="Play"/>
    <method name="Seek"><arg direction="in" name="Offset" type="x"/></method>
    <method name="SetPosition">
      <arg direction="in" name="TrackId" type="o"/>
      <arg direction="in" name="Position" type="x"/>
    </method>
    <method name="OpenUri"><arg direction="in" name="Uri" type="s"/></method>
    <signal name="Seeked"><arg name="Position" type="x"/></signal>
    <property name="PlaybackStatus" type="s" access="read"/>
    <property name="LoopStatus" type="s" access="readwrite"/>
    <property name="Rate" type="d" access="readwrite"/>
    <property name="Shuffle" type="b" access="readwrite"/>
    <property name="Metadata" type="a{sv}" access="read"/>
    <property name="Volume" type="d" access="readwrite"/>
    <property name="Position" type="x" access="read"/>
    <property name="MinimumRate" type="d" access="read"/>
    <property name="MaximumRate" type="d" access="read"/>
    <property name="CanGoNext" type="b" access="read"/>
    <property name="CanGoPrevious" type="b" access="read"/>
    <property name="CanPlay" type="b" access="read"/>
    <property name="CanPause" type="b" access="read"/>
    <property name="CanSeek" type="b" access="read"/>
    <property name="CanControl" type="b" access="read"/>
  </interface>
</node>
"""

# observe ids -> mpv property names
OBS = {1: "pause", 2: "path", 3: "metadata", 4: "duration", 5: "playlist-pos",
       6: "playlist-count", 7: "loop-file", 8: "loop-playlist", 9: "volume",
       10: "idle-active", 11: "media-title", 12: "speed", 13: "playlist"}
REQ_POS, REQ_SEEKED = 901, 902


def _read_json(p: Path, default):
    try:
        v = json.loads(p.read_text())
    except (OSError, ValueError):
        return default
    return v if isinstance(v, type(default)) else default


class Bridge:
    at, rest = 0, 0.0            # the song heard last, by its place, and how far, for a queue that came to rest
    entry = None                 # the player's name for the song it opened last
    reason = ""                  # why the last song ended
    heard = False                # a song played since the queue went on the last time
    good = ("", 0, 0.0)          # the last song that really played: path, place, how far
    gone = False                 # the music went away under the player

    def __init__(self) -> None:
        self.st: dict = {}
        self.lib: dict = {}
        self.lib_mtime = 0.0
        self.stats: dict = {}
        self.stats_mtime = 0.0
        self.buf = b""
        self.seeking = False
        self.cur_path = ""
        self.cur_pos = 0.0
        self.cur_eof = False
        self.last_session = 0.0
        self.saved_list = ""
        self.bad: list[str] = []               # songs that could not be played, until they are told
        self.loop = GLib.MainLoop()
        self.sock = socket.socket(socket.AF_UNIX)
        for _ in range(60):
            try:
                self.sock.connect(str(SOCK))
                break
            except OSError:
                time.sleep(0.1)
        else:
            sys.exit(0)
        self.sock.setblocking(False)
        self.bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        node = Gio.DBusNodeInfo.new_for_xml(XML)
        self.ifaces = {i.name: i for i in node.interfaces}
        for iname in (ROOT_IF, PLAYER_IF):
            self.bus.register_object(OBJ, self.ifaces[iname], self.on_call, self.on_get, self.on_set)
        r = self.bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                               "RequestName", GLib.Variant("(su)", (NAME, 4)), GLib.VariantType("(u)"),
                               Gio.DBusCallFlags.NONE, -1, None)
        if r.unpack()[0] not in (1, 4):      # 1 primary owner, 4 already ours
            sys.exit(0)
        for i, prop in OBS.items():
            self.send(["observe_property", i, prop])
        GLib.io_add_watch(self.sock.fileno(), GLib.PRIORITY_DEFAULT,
                          GLib.IO_IN | GLib.IO_HUP | GLib.IO_ERR, self.on_sock)
        GLib.timeout_add(300, lambda: self.tick() and False)
        GLib.timeout_add_seconds(2, self.tick)

    # ── mpv side ────────────────────────────────────────────────────────────
    def send(self, cmd: list, rid: int | None = None) -> None:
        msg = {"command": cmd}
        if rid is not None:
            msg["request_id"] = rid
        try:
            self.sock.sendall((json.dumps(msg) + "\n").encode())
        except OSError:
            self.quit()

    def ask(self, prop: str):
        """One synchronous read on a fresh connection (Position is pulled)."""
        try:
            s = socket.socket(socket.AF_UNIX)
            s.settimeout(0.4)
            s.connect(str(SOCK))
            s.sendall((json.dumps({"command": ["get_property", prop], "request_id": 7}) + "\n").encode())
            buf = b""
            t0 = time.time()
            while time.time() - t0 < 0.5:
                chunk = s.recv(65536)
                if not chunk:
                    break
                buf += chunk
                for line in buf.split(b"\n"):
                    try:
                        m = json.loads(line)
                    except ValueError:
                        continue
                    if m.get("request_id") == 7:
                        s.close()
                        return m.get("data") if m.get("error") == "success" else None
            s.close()
        except OSError:
            return None
        return None

    def on_sock(self, fd, cond):
        if cond & (GLib.IO_HUP | GLib.IO_ERR):
            self.quit()
            return False
        try:
            chunk = self.sock.recv(262144)
        except BlockingIOError:
            return True
        except OSError:
            self.quit()
            return False
        if not chunk:
            self.quit()
            return False
        self.buf += chunk
        while b"\n" in self.buf:
            line, self.buf = self.buf.split(b"\n", 1)
            try:
                m = json.loads(line)
            except ValueError:
                continue
            self.on_msg(m)
        return True

    def on_msg(self, m: dict) -> None:
        ev = m.get("event")
        if ev == "property-change":
            name = m.get("name")
            old = self.st.get(name)
            self.st[name] = m.get("data")
            if name == "playlist-pos" and isinstance(m.get("data"), int) and m["data"] >= 0 and not self.gone:
                self.at, self.rest = m["data"], 0.0
            if name == "path" and m.get("data") != old:
                self.track_changed(old)
            self.emit_for(name)
            if name == "idle-active" and m.get("data") is True:
                self.came_to_rest()
        elif ev == "start-file":
            self.entry = m.get("playlist_entry_id")
        elif ev == "file-loaded":
            self.heard, self.gone = True, False
            i, path = self.where(self.entry)
            self.good = (path, i, 0.0)
        elif ev == "seek":
            self.seeking = True
        elif ev == "playback-restart" and self.seeking:
            self.seeking = False
            self.send(["get_property", "time-pos"], REQ_SEEKED)
        elif ev == "end-file":
            self.reason = str(m.get("reason") or "")
            if self.reason == "eof":
                self.cur_eof = True
            elif self.reason == "error":
                self.failed(m.get("playlist_entry_id"))
        elif ev == "shutdown":
            self.quit()
        elif m.get("request_id") == REQ_POS:
            if m.get("error") == "success" and m.get("data") is not None:
                self.cur_pos = float(m["data"])
                if self.cur_path:              # also for a song that began before this program did
                    self.heard, self.good = True, (self.cur_path, self.at, self.cur_pos)
        elif m.get("request_id") == REQ_SEEKED:
            if m.get("error") == "success" and m.get("data") is not None:
                self.cur_pos = float(m["data"])
                self.bus.emit_signal(None, OBJ, PLAYER_IF, "Seeked",
                                     GLib.Variant("(x)", (int(self.cur_pos * 1e6),)))

    def tick(self) -> bool:
        if self.st.get("path") and not self.st.get("pause"):
            self.send(["get_property", "time-pos"], REQ_POS)
            if time.time() - self.last_session > 10:
                self.save_session()
        return True

    # ── the ends of the queue, and songs that cannot be played ──────────────
    def came_to_rest(self) -> None:
        """Nothing plays any more. After the last song it goes on; a queue that was stopped or taken away stays as it is."""
        if self.reason in ("eof", "error") and self.heard and not self.gone:
            self.heard = False
            self.ctl("on", "tell")
        self.save_session()

    def where(self, entry) -> tuple[int, str]:
        """The place and the file of what the player calls `entry`."""
        return next(((i, str(e.get("filename") or "")) for i, e in enumerate(self.st.get("playlist") or [])
                     if isinstance(e, dict) and e.get("id") == entry), (self.at, self.cur_path))

    def failed(self, entry) -> None:
        first, path = self.where(entry)
        if self.gone or not path:
            return
        if not self.bad:
            GLib.timeout_add(900, self.say_bad)
        self.bad.append(path)
        if self.drive_gone(path):
            was, at, pos = self.good
            self.gone = True
            self.at, self.rest = (at, pos) if was and not os.path.exists(was) else (first, 0.0)
            self.send(["stop", "keep-playlist"])

    @staticmethod
    def drive_gone(path: str) -> bool:
        """Not only this song is not there: the music folder it was in is not, or is empty (a drive that is not plugged in)."""
        if "://" in path or os.path.exists(path):
            return False
        roots = [os.path.expanduser(str(d)).rstrip("/") for d in _read_json(CFG, {}).get("folders") or [] if d]
        # the one it is in; else the folder right under the home (~/Music in whatever language), else its own
        home = str(Path.home())
        root = next((d for d in roots if path.startswith(d + "/")), "/".join(path.split("/")[:home.count("/") + 2]) if path.startswith(home + "/") else os.path.dirname(path))
        try:
            return not os.listdir(root)
        except OSError:
            return True

    def say_bad(self) -> bool:
        bad, self.bad = self.bad, []
        if self.gone:
            text = "The music is not there any more. Is its drive plugged in?"
        elif len(bad) > 1:
            text = f"{len(bad)} songs could not be played: {'their files are gone' if not any(os.path.exists(p) for p in bad) else 'their files are gone or damaged'}."
        else:
            name = bad[0] if "://" in bad[0] else f"“{self.record(bad[0]).get('title') or Path(bad[0]).stem}”"
            text = f"{name} could not be played: " + ("the station does not answer." if "://" in bad[0] else
                                                       "its file is damaged, or no music." if os.path.exists(bad[0]) else "its file is not there any more.")
        self.word(text)
        return False

    @staticmethod
    def word(text: str) -> None:
        try:
            subprocess.Popen(["notify-send", "-a", "Media", "-i", "nyxus-media", "-t", "6000", "Media", text], stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL, start_new_session=True)
        except OSError:
            pass

    def did(self, *cmds: list):
        """The player's answers to these commands on a connection of their own, in one go: [(it did it, data)], or None."""
        try:
            with socket.socket(socket.AF_UNIX) as s:
                s.settimeout(0.6)
                s.connect(str(SOCK))
                s.sendall("".join(json.dumps({"command": c, "request_id": i + 1}) + "\n" for i, c in enumerate(cmds)).encode())
                out, buf = {}, b""
                while len(out) < len(cmds):
                    chunk = s.recv(65536)
                    if not chunk:
                        return None
                    buf += chunk
                    *lines, buf = buf.split(b"\n")
                    for m in map(json.loads, filter(None, lines)):
                        if m.get("request_id"):
                            out[m["request_id"]] = (m.get("error") == "success", m.get("data"))
                return [out[i + 1] for i in range(len(cmds))]
        except (OSError, ValueError):
            return None

    # ── records Media keeps ─────────────────────────────────────────────────
    def finish(self, path: str) -> None:
        if not path:
            return
        args = [sys.executable, "-I", str(IO), "played", path, f"{self.cur_pos:.1f}"]
        if self.cur_eof:
            args.append("eof")
        try:
            subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             stdin=subprocess.DEVNULL, start_new_session=True)
        except OSError:
            pass

    def track_changed(self, old: str | None) -> None:
        if old and old == self.cur_path:
            self.finish(old)
        self.cur_path = str(self.st.get("path") or "")
        self.cur_pos = 0.0
        self.cur_eof = False
        self.save_session()

    def save_session(self) -> None:
        pl = self.st.get("playlist") or []
        paths = [str(e.get("filename") or "") for e in pl if isinstance(e, dict)]
        if not paths:
            return
        self.last_session = time.time()
        # The whole queue is kept (T-0169: the first 5,000 of 30,000 with the place in all of them resumed another song), and so it
        # is written only when it is another one: 4 MB every ten seconds would be over a gigabyte an hour.
        name = hashlib.sha1("\n".join(paths).encode("utf-8", "surrogatepass")).hexdigest()
        now = self.st.get("playlist-pos")
        quiet = self.gone or self.st.get("idle-active") or not isinstance(now, int) or now < 0      # at rest: the song heard last, from its start
        at = {"list": name, "index": max(0, min(self.at if quiet else now, len(paths) - 1)), "pos": round(self.rest if quiet else self.cur_pos, 1), "t": int(time.time())}
        try:
            DATA.mkdir(parents=True, exist_ok=True)
            if name != self.saved_list or not SESSION.exists():
                self.write(SESSION, {"paths": paths, **at})
                self.saved_list = name
            self.write(SESSION_AT, at)
        except OSError:
            pass

    @staticmethod
    def write(path: Path, doc: dict) -> None:
        tmp = path.with_name(f".{path.stem}.{os.getpid()}.tmp")
        tmp.write_text(json.dumps(doc))
        tmp.replace(path)

    # ── MPRIS side ──────────────────────────────────────────────────────────
    def record(self, path: str) -> dict:
        try:
            mt = LIB.stat().st_mtime
        except OSError:
            mt = 0
        if mt != self.lib_mtime:
            self.lib = _read_json(LIB, {})
            self.lib_mtime = mt
        try:
            smt = STATS.stat().st_mtime
        except OSError:
            smt = 0
        if smt != self.stats_mtime:
            self.stats = _read_json(STATS, {})
            self.stats_mtime = smt
        rec = dict(self.lib.get(path) or {})
        s = self.stats.get(path) or {}
        rec.update({k: v for k, v in (s.get("edit") or {}).items() if v})
        rec["_rating"] = int(s.get("rating") or 0)
        rec["_plays"] = int(s.get("plays") or 0)
        rec["_loved"] = bool(s.get("loved"))
        return rec

    def metadata(self) -> dict:
        path = str(self.st.get("path") or "")
        if not path or self.st.get("idle-active"):
            return {"mpris:trackid": GLib.Variant("o", NO_TRACK)}
        rec = self.record(path)
        md = self.st.get("metadata") or {}
        low = {str(k).lower(): v for k, v in md.items()} if isinstance(md, dict) else {}
        title = rec.get("title") or low.get("title") or low.get("icy-title") or self.st.get("media-title") or Path(path).stem
        artist = rec.get("artist") or low.get("artist") or low.get("icy-name") or ""
        album = rec.get("album") or low.get("album") or ""
        idx = int(self.st.get("playlist-pos") or 0)
        out = {
            "mpris:trackid": GLib.Variant("o", f"/org/nyxus/media/track/{max(0, idx)}"),
            "xesam:title": GLib.Variant("s", str(title)),
            "xesam:url": GLib.Variant("s", path if "://" in path else "file://" + quote(path)),
        }
        if artist:
            out["xesam:artist"] = GLib.Variant("as", [str(artist)])
        if album:
            out["xesam:album"] = GLib.Variant("s", str(album))
        if rec.get("albumArtist"):
            out["xesam:albumArtist"] = GLib.Variant("as", [str(rec["albumArtist"])])
        if rec.get("genre"):
            out["xesam:genre"] = GLib.Variant("as", [str(rec["genre"])])
        if rec.get("track"):
            out["xesam:trackNumber"] = GLib.Variant("i", int(rec["track"]))
        if rec.get("disc"):
            out["xesam:discNumber"] = GLib.Variant("i", int(rec["disc"]))
        dur = self.st.get("duration") or rec.get("duration") or 0
        if dur:
            out["mpris:length"] = GLib.Variant("x", int(float(dur) * 1e6))
        art = str(rec.get("art") or "")
        if art and Path(art).is_file():
            out["mpris:artUrl"] = GLib.Variant("s", "file://" + quote(art))
        if rec.get("_rating"):
            out["xesam:userRating"] = GLib.Variant("d", rec["_rating"] / 5.0)
        out["xesam:useCount"] = GLib.Variant("i", rec.get("_plays") or 0)
        return out

    def status(self) -> str:
        if not self.st.get("path") or self.st.get("idle-active"):
            return "Stopped"
        return "Paused" if self.st.get("pause") else "Playing"

    def loop_status(self) -> str:
        if self.st.get("loop-file") in ("inf", True, "yes"):
            return "Track"
        if self.st.get("loop-playlist") in ("inf", True, "yes", "force"):
            return "Playlist"
        return "None"

    def prop(self, iface: str, name: str):
        if iface == ROOT_IF:
            return {
                "CanQuit": GLib.Variant("b", True), "CanRaise": GLib.Variant("b", True),
                "CanSetFullscreen": GLib.Variant("b", False), "Fullscreen": GLib.Variant("b", False),
                "HasTrackList": GLib.Variant("b", False), "Identity": GLib.Variant("s", "Media"),
                "DesktopEntry": GLib.Variant("s", "nyxus-media"),
                "SupportedUriSchemes": GLib.Variant("as", ["file", "http", "https"]),
                "SupportedMimeTypes": GLib.Variant("as", [
                    "audio/mpeg", "audio/flac", "audio/x-flac", "audio/ogg", "audio/opus", "audio/mp4",
                    "audio/aac", "audio/x-wav", "audio/x-aiff", "audio/x-ape", "audio/x-wavpack"]),
            }.get(name)
        cnt = int(self.st.get("playlist-count") or 0)
        loaded = bool(self.st.get("path")) and not self.st.get("idle-active")
        if name == "Position":
            v = self.ask("time-pos") if loaded else 0
            return GLib.Variant("x", int(float(v or 0) * 1e6))
        cfg = _read_json(CFG, {})
        return {
            "PlaybackStatus": GLib.Variant("s", self.status()),
            "LoopStatus": GLib.Variant("s", self.loop_status()),
            "Rate": GLib.Variant("d", float(self.st.get("speed") or 1.0)),
            "Shuffle": GLib.Variant("b", bool(cfg.get("shuffle"))),
            "Metadata": GLib.Variant("a{sv}", self.metadata()),
            "Volume": GLib.Variant("d", float(self.st.get("volume") or 0) / 100.0),
            "MinimumRate": GLib.Variant("d", 0.5), "MaximumRate": GLib.Variant("d", 2.0),
            # also at the last and the first song: it goes on with more of the library, or the press is answered with a word
            "CanGoNext": GLib.Variant("b", loaded or cnt > 0),
            "CanGoPrevious": GLib.Variant("b", loaded or cnt > 0),
            "CanPlay": GLib.Variant("b", cnt > 0), "CanPause": GLib.Variant("b", loaded),
            "CanSeek": GLib.Variant("b", loaded and float(self.st.get("duration") or 0) > 0),
            "CanControl": GLib.Variant("b", True),
        }.get(name)

    def on_get(self, conn, sender, path, iface, name):
        return self.prop(iface, name)

    def ctl(self, *args: str) -> None:
        try:
            subprocess.Popen([sys.executable, "-I", str(IO), "ctl", *args], stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, stdin=subprocess.DEVNULL, start_new_session=True)
        except OSError:
            pass

    def on_set(self, conn, sender, path, iface, name, value):
        v = value.unpack()
        if name == "LoopStatus":
            self.send(["set_property", "loop-file", "inf" if v == "Track" else "no"])
            self.send(["set_property", "loop-playlist", "inf" if v == "Playlist" else "no"])
        elif name == "Rate":
            self.ctl("speed", f"{max(0.5, min(2.0, float(v))):g}")
        elif name == "Shuffle":
            self.ctl("shuffle", "on" if v else "off")
        elif name == "Volume":
            self.ctl("volume", str(int(round(max(0.0, min(1.0, float(v))) * VOL_MAX))))
        return True

    def on_call(self, conn, sender, path, iface, method, params, inv):
        a = params.unpack() if params is not None else ()
        if method == "Raise":
            try:
                subprocess.Popen(["qs", "ipc", "call", "media", "engage"], stdout=subprocess.DEVNULL,
                                 stderr=subprocess.DEVNULL, start_new_session=True)
            except OSError:
                pass
        elif method == "Quit":
            self.send(["quit"])
        elif method == "Next":
            r = self.did(["playlist-next", "weak"])
            if r and not r[0][0]:
                self.ctl("next", "tell")
        elif method == "Previous":
            # Like every desktop player: past 3 s, back to the start of this song.
            pos = self.ask("time-pos") or 0
            if float(pos) > 3:
                self.send(["seek", 0, "absolute"])
            else:
                self.ctl("prev", "tell")
        elif method == "Pause":
            self.send(["set_property", "pause", True])
        elif method in ("Play", "PlayPause") and self.st.get("idle-active") and self.st.get("playlist-count"):
            self.ctl("play", "tell")
        elif method == "Play":
            self.send(["set_property", "pause", False])
        elif method == "PlayPause":
            self.send(["cycle", "pause"])
        elif method == "Stop":
            self.send(["stop"])
        elif method == "Seek":
            self.send(["seek", a[0] / 1e6, "relative"])
        elif method == "SetPosition":
            want = f"/org/nyxus/media/track/{int(self.st.get('playlist-pos') or 0)}"
            if a[0] == want and a[1] >= 0:
                self.send(["seek", a[1] / 1e6, "absolute"])
        elif method == "OpenUri":
            uri = str(a[0])
            self.send(["loadfile", uri, "append-play"])
        inv.return_value(None)

    def emit_for(self, mpv_name: str) -> None:
        names = {
            "pause": ["PlaybackStatus", "CanPause"],
            "idle-active": ["PlaybackStatus", "Metadata", "CanPause", "CanSeek", "CanGoNext", "CanGoPrevious"],
            "path": ["Metadata", "PlaybackStatus", "CanSeek", "CanGoNext", "CanGoPrevious"],
            "metadata": ["Metadata"], "media-title": ["Metadata"],
            "duration": ["Metadata", "CanSeek"],
            "playlist-pos": ["Metadata", "CanGoNext", "CanGoPrevious"],
            "playlist-count": ["CanGoNext", "CanGoPrevious", "CanPlay"],
            "loop-file": ["LoopStatus"], "loop-playlist": ["LoopStatus", "CanGoNext", "CanGoPrevious"],
            "volume": ["Volume"], "speed": ["Rate"],
        }.get(mpv_name)
        if not names:
            return
        changed = {}
        for n in names:
            v = self.prop(PLAYER_IF, n)
            if v is not None:
                changed[n] = v
        self.bus.emit_signal(None, OBJ, "org.freedesktop.DBus.Properties", "PropertiesChanged",
                             GLib.Variant("(sa{sv}as)", (PLAYER_IF, changed, [])))
        if mpv_name == "pause" and self.st.get("pause"):
            self.save_session()

    def quit(self) -> None:
        if self.loop.is_running():
            self.finish(self.cur_path)
            self.save_session()
            self.loop.quit()

    def run(self) -> None:
        self.loop.run()


def main() -> None:
    CACHE.mkdir(parents=True, exist_ok=True)
    lock = open(PIDF.with_suffix(".lock"), "a")
    try:
        fcntl.flock(lock.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        return                                   # a bridge already runs
    PIDF.write_text(str(os.getpid()))
    try:
        Bridge().run()
    finally:
        try:
            if PIDF.read_text().strip() == str(os.getpid()):
                PIDF.unlink()
        except OSError:
            pass


if __name__ == "__main__":
    main()
