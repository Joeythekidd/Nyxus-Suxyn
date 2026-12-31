#!/usr/bin/env python3
"""T-0334: regression tests for PRP-0473, PRP-0382, PRP-0453, and PRP-0456.

  PRP-0473  Store AppDoors: at() and search() queue via slot.later() instead of dropping while compiling.
  PRP-0382  Media cmd_play: playing index N > 0 on a live mpv never flashes song 0, and _play_in_player
            tracks the old entry by ID even across concurrent playlist mutations.
  PRP-0453  Photos viewer-io.py: images exceeding Pillow's ~179 MP limit (or shrunk by MAX_EDGE conversion)
            are never silently downscaled to 8000 px on save or Replace original.
  PRP-0456  Photos Viewer.qml: a slow editProc completion never wipes active edits on another photo or
            newer edits made on the same photo while the save was running.

Run: python3 -m unittest -v tests/test_t0334_media_photos_doors.py
"""
from __future__ import annotations

import importlib.util
import json
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import wave
from pathlib import Path

sys.dont_write_bytecode = True

REPO = Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
TESTS = REPO / "tests"


def _load_module(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, str(path))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _extract_handler(text: str, target: str) -> str:
    pat = re.compile(r'IpcHandler\s*\{\s*target:\s*"%s"' % re.escape(target))
    m = pat.search(text)
    if not m:
        raise AssertionError(f"IpcHandler for {target!r} not found")
    start = text.index("{", m.start())
    depth = 0
    for i in range(start, len(text)):
        if text[i] == "{":
            depth += 1
        elif text[i] == "}":
            depth -= 1
            if depth == 0:
                return text[start : i + 1]
    raise AssertionError(f"Unbalanced IpcHandler block for {target!r}")


class TestPRP0473StoreAppDoors(unittest.TestCase):
    """PRP-0473: Store at() and search() use slot.later() and pass check-app-doors.py."""

    def test_check_app_doors_passes(self):
        r = subprocess.run(
            [sys.executable, "-I", "-B", str(QS / "scripts" / "check-app-doors.py")],
            capture_output=True,
            text=True,
            timeout=30,
        )
        self.assertEqual(r.returncode, 0, msg=f"stdout={r.stdout}\nstderr={r.stderr}")
        self.assertIn("up to date", r.stdout)

    def test_store_at_and_search_use_later_only(self):
        doors = (QS / "AppDoors.qml").read_text(encoding="utf-8")
        store = _extract_handler(doors, "store")
        self.assertIn(
            'function at(section: string): string { return String(doors.slots.store.later("at", [section], section)); }',
            store,
        )
        self.assertIn(
            'function search(q: string): string { return String(doors.slots.store.later("search", [q], "search")); }',
            store,
        )
        # Existing later/shut/now doors on store stay intact
        self.assertIn('doors.slots.store.later("engage", [], "store")', store)
        self.assertIn('doors.slots.store.later("openFile", [path], "file")', store)
        self.assertIn('doors.slots.store.shut("hidden")', store)
        self.assertIn('doors.slots.store.now("state", [])', store)
        self.assertIn('doors.slots.store.now("checkUpdates", [])', store)

        # Other apps' search() doors were NOT changed to later()
        for other in ("notes", "media", "files", "mail", "viewer"):
            blk = _extract_handler(doors, other)
            self.assertRegex(
                blk,
                r'function search\([^)]*\): string \{ return String\(doors\.slots\.%s\.now\("search"' % other,
                msg=f"{other}.search() must stay slot.now()",
            )

    def test_gen_app_doors_has_targeted_later_force(self):
        gen = (QS / "scripts" / "gen-app-doors.py").read_text(encoding="utf-8")
        self.assertIn("LATER_FORCE", gen)
        self.assertIn('("store", "at"): "section"', gen)
        self.assertIn('("store", "search"): \'"search"\'', gen)


class TestPRP0382MediaPlayIndexRace(unittest.TestCase):
    """PRP-0382: cmd_play starts requested index N > 0 cleanly without flashing song 0."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory(
            prefix="t334m-", dir=None if len(tempfile.gettempdir()) < 50 else "/tmp"
        )
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        for d in ("run", ".cache/nyxus", ".local/share/nyxus/media"):
            (self.home / d).mkdir(parents=True, exist_ok=True)
        self.sock = self.home / ".cache/nyxus/media.sock"
        self.env = {
            "HOME": str(self.home),
            "PATH": "/usr/bin",
            "XDG_RUNTIME_DIR": str(self.home / "run"),
            "LANG": "C.UTF-8",
            "NYXUS_MEDIA_NO_MPRIS": "1",
            "NYXUS_MEDIA_AO": "null",
            "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent",
            "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent",
            "PYTHONDONTWRITEBYTECODE": "1",
        }

    def _run_play(self, req: dict) -> dict:
        r = subprocess.run(
            [sys.executable, "-I", "-B", str(QS / "media-io.py"), "play"],
            input=json.dumps(req),
            capture_output=True,
            text=True,
            timeout=30,
            cwd=str(self.home),
            env=self.env,
        )
        self.assertEqual(r.returncode, 0, msg=r.stderr[-600:])
        return json.loads(r.stdout)

    def _ask_mpv(self, *cmd):
        with socket.socket(socket.AF_UNIX) as s:
            s.settimeout(5)
            s.connect(str(self.sock))
            s.sendall((json.dumps({"command": list(cmd), "request_id": 1}) + "\n").encode())
            for line in s.makefile():
                m = json.loads(line)
                if m.get("request_id") == 1:
                    return m.get("data")
        return None

    def test_real_mpv_starts_requested_index_without_flashing_song_0(self):
        if not shutil.which("mpv", path="/usr/bin"):
            self.skipTest("mpv is not installed")
        songs = [str(self.home / f"{i:02d}.wav") for i in range(12)]
        for p in songs:
            with wave.open(p, "wb") as fh:
                fh.setnchannels(1)
                fh.setsampwidth(1)
                fh.setframerate(8000)
                fh.writeframes(b"\x80" * 8000 * 15)

        self.assertTrue(self._run_play({"paths": songs, "start": 0})["ok"])
        pid = self._ask_mpv("get_property", "pid")
        self.addCleanup(lambda: os.kill(pid, signal.SIGKILL) if pid else None)

        events: list[int] = []
        ls = socket.socket(socket.AF_UNIX)
        self.addCleanup(ls.close)
        ls.connect(str(self.sock))
        ls.sendall(b'{"command": ["get_property", "pid"], "request_id": 1}\n')
        fh = ls.makefile()
        fh.readline()

        def listen():
            try:
                for line in fh:
                    m = json.loads(line)
                    if m.get("event") == "start-file":
                        events.append(m["playlist_entry_id"])
            except (OSError, ValueError):
                pass

        threading.Thread(target=listen, daemon=True).start()

        # Cycle across indices 1..11 (including paused and stopped states): song 0 must never start
        for idx, paused, stopped in (
            (5, False, False),
            (11, False, False),
            (2, True, False),
            (9, False, False),
            (7, False, True),
            (1, False, False),
            (10, True, False),
            (4, False, False),
        ):
            if stopped:
                self._ask_mpv("stop")
                time.sleep(0.05)
            elif paused:
                self._ask_mpv("set_property", "pause", True)
            events.clear()
            res = self._run_play({"paths": songs, "start": idx})
            self.assertTrue(res.get("ok"), msg=f"idx={idx}: {res}")
            self.assertEqual(res.get("via"), "ipc")
            time.sleep(0.06)
            rows = self._ask_mpv("get_property", "playlist")
            playing = [i for i, r in enumerate(rows) if r.get("playing")]
            self.assertEqual(playing, [idx], msg=f"expected index {idx}, got {playing}")
            self.assertEqual(
                events,
                [rows[idx]["id"]],
                msg=f"idx={idx}: unexpected start-file events {events} (wanted only [{rows[idx]['id']}])",
            )

    def test_play_in_player_locates_old_by_id_if_entry_appended_concurrently(self):
        """If another IPC command appended an entry right after loadlist, _play_in_player
        must still move & remove `old` by ID instead of deleting the newly appended song."""
        mio = _load_module("media_io_t334", QS / "media-io.py")
        mio.CACHE = self.home / ".cache/nyxus"
        mio.SOCK = self.sock
        mio.PLAYLIST = mio.CACHE / "media-queue.m3u8"
        new_songs = [f"/music/{i}.mp3" for i in range(5)]
        mio.PLAYLIST.write_text("#EXTM3U\n" + "\n".join(new_songs) + "\n")

        # Fake mpv IPC server that injects an extra song at the end right when loadlist runs
        state = {
            "playlist": [{"filename": "/music/old.mp3", "id": 42}],
            "pos": 0,
            "playing_pos": 0,
            "next_id": 100,
            "cmds": [],
        }

        srv = socket.socket(socket.AF_UNIX)
        srv.bind(str(self.sock))
        srv.listen(4)
        self.addCleanup(srv.close)

        def serve():
            try:
                conn, _ = srv.accept()
            except OSError:
                return
            with conn, conn.makefile("rw", encoding="utf-8") as f:
                for line in f:
                    req = json.loads(line)
                    cmd = req["command"]
                    rid = req["request_id"]
                    op = cmd[0]
                    state["cmds"].append(cmd)
                    err = "success"
                    data = None
                    if op == "get_property":
                        prop = cmd[1]
                        if prop == "pid":
                            data = 9999
                        elif prop == "playlist-count":
                            data = len(state["playlist"])
                        elif prop == "playlist-pos":
                            data = state["pos"]
                        elif prop == "playlist-playing-pos":
                            data = state["playing_pos"]
                        elif prop == "idle-active":
                            data = False
                        elif prop == "playlist":
                            data = list(state["playlist"])
                        elif prop.startswith("playlist/") and prop.endswith("/id"):
                            idx = int(prop.split("/")[1])
                            if 0 <= idx < len(state["playlist"]):
                                data = state["playlist"][idx]["id"]
                            else:
                                err = "property not found"
                    elif op == "playlist-clear":
                        state["playlist"] = [state["playlist"][state["pos"]]]
                        state["pos"] = 0
                    elif op == "loadlist":
                        inserted = []
                        for p in new_songs:
                            state["next_id"] += 1
                            inserted.append({"filename": p, "id": state["next_id"]})
                        # Insert at 0, AND simulate a concurrent ctl append at the very end!
                        state["next_id"] += 1
                        extra = {"filename": "/music/concurrent_append.mp3", "id": state["next_id"]}
                        state["playlist"] = inserted + state["playlist"] + [extra]
                        state["pos"] += len(inserted)
                    elif op == "playlist-move":
                        src, dst = int(cmd[1]), int(cmd[2])
                        item = state["playlist"].pop(src)
                        if dst > src:
                            dst -= 1
                        state["playlist"].insert(dst, item)
                        if state["pos"] == src:
                            state["pos"] = dst
                    elif op == "playlist-remove":
                        idx = int(cmd[1])
                        state["playlist"].pop(idx)
                        if state["pos"] == idx:
                            state["playing_pos"] = idx
                    elif op == "playlist-play-index":
                        state["pos"] = int(cmd[1])
                        state["playing_pos"] = int(cmd[1])
                    f.write(json.dumps({"request_id": rid, "error": err, "data": data}) + "\n")
                    f.flush()

        t = threading.Thread(target=serve, daemon=True)
        t.start()

        why = mio._play_in_player(3)
        t.join(timeout=5)
        self.assertEqual(why, "")
        names = [e["filename"] for e in state["playlist"]]
        self.assertNotIn("/music/old.mp3", names, "old track must be removed")
        self.assertIn("/music/concurrent_append.mp3", names, "concurrently appended track must NOT be deleted")
        self.assertEqual(state["playing_pos"], 3)
        self.assertEqual(names[3], "/music/3.mp3")


class TestPRP0453HugeImageDownscaleGuard(unittest.TestCase):
    """PRP-0453: viewer-io.py refuses silent >179 MP / MAX_EDGE downscale on save & Replace."""

    @classmethod
    def setUpClass(cls):
        cls._tmp = tempfile.TemporaryDirectory(prefix="t334v-")
        cls.work = Path(cls._tmp.name)
        cls.huge = cls.work / "huge_200mp.jpg"
        from PIL import Image

        # Create a real 16320 x 12240 (~200 MP > 179 MP Pillow DecompressionBombError threshold) JPEG
        prev = Image.MAX_IMAGE_PIXELS
        Image.MAX_IMAGE_PIXELS = None
        try:
            Image.new("RGB", (16320, 12240), (40, 80, 120)).save(cls.huge, "JPEG", quality=10)
        finally:
            Image.MAX_IMAGE_PIXELS = prev
        cls.huge_bytes = cls.huge.read_bytes()

    @classmethod
    def tearDownClass(cls):
        cls._tmp.cleanup()

    def _run_vio(self, *args, home: Path, stdin_text: str = "") -> dict:
        env = {
            **os.environ,
            "HOME": str(home),
            "XDG_CACHE_HOME": str(home / ".cache"),
            "XDG_CONFIG_HOME": str(home / ".config"),
            "XDG_DATA_HOME": str(home / ".local/share"),
            "PYTHONDONTWRITEBYTECODE": "1",
        }
        r = subprocess.run(
            [sys.executable, "-I", "-B", str(QS / "viewer-io.py"), *map(str, args)],
            input=stdin_text,
            capture_output=True,
            text=True,
            timeout=120,
            env=env,
        )
        self.assertEqual(r.returncode, 0, msg=f"rc={r.returncode}\nstdout={r.stdout}\nstderr={r.stderr}")
        return json.loads(r.stdout)

    def test_replace_refuses_silent_downscale_and_keeps_original(self):
        with tempfile.TemporaryDirectory(prefix="t334-rep-") as d:
            home = Path(d)
            pic = home / "photo200mp.jpg"
            shutil.copy2(self.huge, pic)
            res = self._run_vio("edit", str(pic), json.dumps({"bright": 0.1}), "replace", home=home)
            self.assertFalse(res.get("ok"), msg=f"Replace on 200 MP must refuse silent downscale: {res}")
            self.assertTrue(res.get("downscaleRefused"), msg=res)
            self.assertIn("8000", res.get("error", ""))
            self.assertIn("untouched", res.get("error", "").lower())
            # Original must be byte-for-byte intact and never moved to Trash
            self.assertTrue(pic.is_file())
            self.assertEqual(pic.read_bytes(), self.huge_bytes)

    def test_copy_without_resize_refuses_silent_downscale(self):
        with tempfile.TemporaryDirectory(prefix="t334-cpy-") as d:
            home = Path(d)
            pic = home / "photo200mp.jpg"
            shutil.copy2(self.huge, pic)
            res = self._run_vio("edit", str(pic), json.dumps({"bright": 0.1}), "copy", home=home)
            self.assertFalse(res.get("ok"), msg=f"Copy without resize must refuse silent 8000px shrink: {res}")
            self.assertTrue(res.get("downscaleRefused"), msg=res)
            self.assertIn("8000", res.get("error", ""))
            self.assertEqual(sorted(p.name for p in home.glob("*.jpg")), ["photo200mp.jpg"])

    def test_copy_with_explicit_resize_and_preview_hist_still_work(self):
        if not shutil.which("magick"):
            self.skipTest("ImageMagick (magick) is not installed")
        with tempfile.TemporaryDirectory(prefix="t334-exp-") as d:
            home = Path(d)
            pic = home / "photo200mp.jpg"
            shutil.copy2(self.huge, pic)

            # Preview histogram still safely uses bounded conversion
            hist = self._run_vio("hist", str(pic), home=home)
            self.assertTrue(hist.get("ok"), msg=hist)

            # Explicit copy with resize <= MAX_EDGE succeeds at the requested size and flags downscaled
            res = self._run_vio(
                "edit", str(pic), json.dumps({"resize": 1600, "format": "jpg"}), "copy", home=home
            )
            self.assertTrue(res.get("ok"), msg=res)
            self.assertTrue(res.get("downscaled"), msg=res)
            self.assertEqual((res.get("width"), res.get("height")), (1600, 1200))
            self.assertEqual(pic.read_bytes(), self.huge_bytes)

            # Explicit allow_downscale on replace MUST still be refused (never silently destroy original)
            rep = self._run_vio(
                "edit",
                str(pic),
                json.dumps({"resize": 1600, "allow_downscale": True}),
                "replace",
                home=home,
            )
            self.assertFalse(rep.get("ok"), msg=rep)
            self.assertTrue(rep.get("downscaleRefused"), msg=rep)
            self.assertEqual(pic.read_bytes(), self.huge_bytes)

    def test_fallback_conversion_shrink_is_caught_on_non_pil_raster(self):
        """A non-PIL raster (e.g. >8000 px HEIC/AVIF) converted through _convert at MAX_EDGE
        is detected via _identify and refused on replace/copy unless explicitly resized."""
        from PIL import Image

        vio = _load_module("viewer_io_t334", QS / "viewer-io.py")
        with tempfile.TemporaryDirectory(prefix="t334-fb-") as d:
            home = Path(d)
            vio.CACHE = home / ".cache"
            vio.CONFIG = home / ".config/nyxus/viewer.json"
            fake_heic = home / "pano.heic"
            fake_heic.write_bytes(b"not-pil-readable-heic-stub")

            def fake_convert(_p: Path, out: Path, thumb: int = 0) -> str:
                out.parent.mkdir(parents=True, exist_ok=True)
                Image.new("RGB", (8000, 4000), (90, 90, 90)).save(out, "PNG")
                return ""

            vio._convert = fake_convert
            vio._identify = lambda _p: (12000, 6000, {})
            trashed = []
            vio._to_trash = lambda p: (trashed.append(p), ("", "x"))[1]

            r_rep = vio._edit_one(fake_heic, {}, "replace")
            self.assertFalse(r_rep.get("ok"), msg=r_rep)
            self.assertTrue(r_rep.get("downscaleRefused"), msg=r_rep)
            self.assertEqual(trashed, [], "Original must NEVER be trashed when downscale is refused")

            r_cpy = vio._edit_one(fake_heic, {}, "copy")
            self.assertFalse(r_cpy.get("ok"), msg=r_cpy)
            self.assertTrue(r_cpy.get("downscaleRefused"), msg=r_cpy)

            r_sized = vio._edit_one(fake_heic, {"resize": 1000, "format": "png"}, "copy")
            self.assertTrue(r_sized.get("ok"), msg=r_sized)
            self.assertTrue(r_sized.get("downscaled"), msg=r_sized)
            self.assertEqual((r_sized.get("width"), r_sized.get("height")), (1000, 500))


class TestPRP0456ViewerSlowSaveRace(unittest.TestCase):
    """PRP-0456: Viewer.qml tracks save path + edit generation so slow saves never wipe active edits."""

    def test_viewer_qml_static_guards(self):
        vw = (QS / "Viewer.qml").read_text(encoding="utf-8")
        self.assertIn("property int editGen:", vw)
        self.assertIn("property string savePath:", vw)
        self.assertIn("property string saveSig:", vw)
        self.assertIn("property int saveGen:", vw)
        self.assertIn("editProc.savePath = win.current;", vw)
        self.assertIn("editProc.saveGen = win.editGen;", vw)
        self.assertIn("win.editGen === editProc.saveGen", vw)
        self.assertIn("win.editSnapshot() === editProc.saveSig", vw)
        self.assertIn("var orig = editProc.savePath || win.current;", vw)

    def test_real_viewer_slow_save_preserves_other_photo_and_newer_edits(self):
        """Runs the real Viewer.qml off-screen in Quickshell with a slowed viewer-io.py edit helper:
          1. Save A, switch to B and edit B -> A's save finishes -> B's edit, undo stack & mode stay intact.
          2. Save A, change exposure & add a markup box on A while saving -> A's save finishes -> newer edits stay intact.
          3. Save A with no changes during save -> normal completion resets sliders and exits edit mode.
        """
        sys.path.insert(0, str(TESTS))
        import test_audit_pack_data_safety as A
        from PIL import Image

        qs_bin = A.real("qs")
        if not qs_bin:
            self.skipTest("Quickshell (qs) is not installed")
        A.TREE["qs"] = qs_bin

        body = r"""
    Viewer { id: pg; Component.onCompleted: Bus.viewerOpen = true }
    property string pics: Quickshell.env("HOME") + "/Pictures/"
    function shows(name) { return function () { return pg.currentName === name && pg.imgW > 0 && pg.viewLoaded; }; }
    function snap() {
        return {
            busy: pg.editBusy,
            mode: pg.mode,
            name: pg.currentName,
            expo: Math.round(pg.ed.expo * 100) / 100,
            marks: pg.ed.marks.length,
            undo: pg.undoDepth,
            dirty: pg.editDirty,
            notice: pg.notice,
            files: pg.files.length
        };
    }
    property var plan: [
        // Case 1: Save A (slow), switch to B and edit B while A is still saving
        [400, function () { pg.openPath(root.pics + "a.png"); }],
        [root.shows("a.png"), function () { pg.setMode("edit"); pg.ed.expo = 0.25; pg.histCommit(); pg.saveEdit("copy", ""); }, 4],
        [150, function () {
            root.say("c1_saving", root.snap());
            // Discard A's edit check cleanly by resetting & moving to B, then edit B while A saves
            pg.ed.reset(); pg.setMode("view");
            pg.go(pg.files.indexOf(root.pics + "b.png"));
        }],
        [root.shows("b.png"), function () {
            pg.setMode("edit");
            pg.ed.expo = -0.45;
            pg.histCommit();
            root.say("c1_before_done", root.snap());
        }, 4],
        [function () { return !pg.editBusy; }, function () { root.say("c1_after_done", root.snap()); }, 8],

        // Case 2: Save A (slow), then change exposure AND draw a box on A while A is still saving
        [200, function () { pg.ed.reset(); pg.setMode("view"); pg.openPath(root.pics + "a.png"); }],
        [root.shows("a.png"), function () {
            pg.setMode("edit");
            pg.ed.expo = 0.20;
            pg.histCommit();
            pg.saveEdit("copy", "");
        }, 4],
        [150, function () {
            pg.ed.expo = 0.60;
            pg.ed.addMark({ type: "rect", x1: 10, y1: 10, x2: 120, y2: 90, color: "#ff0000", w: 4, fill: false });
            pg.histCommit();
            root.say("c2_before_done", root.snap());
        }],
        [function () { return !pg.editBusy; }, function () { root.say("c2_after_done", root.snap()); }, 8],

        // Case 3: Normal save on A with no changes during save -> resets & returns to view mode
        [200, function () { pg.ed.reset(); pg.setMode("view"); pg.openPath(root.pics + "a.png"); }],
        [root.shows("a.png"), function () {
            pg.setMode("edit");
            pg.ed.expo = 0.35;
            pg.histCommit();
            pg.saveEdit("copy", "");
        }, 4],
        [function () { return !pg.editBusy; }, function () { root.say("c3_after_done", root.snap()); Qt.quit(); }, 8]
    ]
"""
        with tempfile.TemporaryDirectory(prefix="t334-qml-") as tree_tmp:
            A.TREE["dir"] = Path(tree_tmp) / "quickshell"
            shutil.copytree(
                QS,
                A.TREE["dir"],
                ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"),
            )
            with A.room("t334v") as w:
                A.link(w, "python3")
                real_py = (w / "bin/python3").resolve()
                (w / "bin/python3").unlink()
                # Delay viewer-io.py edit calls by 1.4 s so Case 1 & Case 2 reliably mutate state mid-save
                (w / "bin/python3").write_text(
                    '#!/bin/bash\n'
                    'if [ "$2" = "edit" ]; then /usr/bin/sleep 1.4; fi\n'
                    'exec %s "$@"\n' % real_py
                )
                (w / "bin/python3").chmod(0o755)
                pics = w / "h/Pictures"
                pics.mkdir()
                Image.new("RGB", (320, 200), (180, 60, 60)).save(pics / "a.png")
                Image.new("RGB", (320, 200), (60, 60, 180)).save(pics / "b.png")

                rows, log = A.qml(w, "t334_save_race", body, secs=60)
                saved_copies = sorted(p.name for p in pics.glob("a (edited*.png"))

        for step in ("c1_saving", "c1_before_done", "c1_after_done", "c2_before_done", "c2_after_done", "c3_after_done"):
            self.assertIn(step, rows, msg=f"missing step {step}\n{log[-1500:]}")

        # Case 1: switching to B and editing B while A saves must NOT lose B's edit or jump to A's copy
        self.assertTrue(rows["c1_saving"]["busy"])
        self.assertTrue(rows["c1_before_done"]["busy"], "A's save must still be running while editing B")
        c1 = rows["c1_after_done"]
        self.assertFalse(c1["busy"])
        self.assertEqual(c1["name"], "b.png", msg=f"must stay on b.png: {c1}")
        self.assertEqual(c1["mode"], "edit", msg=f"must stay in edit mode on b.png: {c1}")
        self.assertEqual(c1["expo"], -0.45, msg=f"B's exposure must be preserved: {c1}")
        self.assertGreaterEqual(c1["undo"], 1, msg=f"B's undo stack must be preserved: {c1}")

        # Case 2: newer edits on A during A's save must NOT be wiped
        self.assertTrue(rows["c2_before_done"]["busy"], "A's save must still be running during newer edits")
        c2 = rows["c2_after_done"]
        self.assertFalse(c2["busy"])
        self.assertEqual(c2["name"], "a.png", msg=f"must stay on a.png: {c2}")
        self.assertEqual(c2["mode"], "edit", msg=f"must stay in edit mode on a.png: {c2}")
        self.assertEqual(c2["expo"], 0.6, msg=f"newer exposure on A must be preserved: {c2}")
        self.assertEqual(c2["marks"], 1, msg=f"box drawn on A during save must be preserved: {c2}")
        self.assertGreaterEqual(c2["undo"], 1, msg=f"undo stack on A must be preserved: {c2}")

        # Case 3: normal unchanged save resets sliders, exits edit mode, and opens the copy
        c3 = rows["c3_after_done"]
        self.assertFalse(c3["busy"])
        self.assertEqual(c3["mode"], "view", msg=f"normal save must return to view mode: {c3}")
        self.assertEqual(c3["expo"], 0.0, msg=f"normal save must reset sliders: {c3}")
        self.assertIn("a (edited", c3["name"], msg=f"normal save must open the new copy: {c3}")

        # All 3 copies were written to disk
        self.assertEqual(len(saved_copies), 3, msg=f"expected 3 saved copies, got {saved_copies}")


if __name__ == "__main__":
    unittest.main()
