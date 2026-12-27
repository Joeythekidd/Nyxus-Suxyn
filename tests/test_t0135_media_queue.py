#!/usr/bin/env python3
"""T-0135, Media: the queue.

  PRP-0254  several songs taken out of Up Next at once: the right ones go, whatever order the helper's jobs end in.
  PRP-0344  a removal or a drag asked for before the list has caught up takes the songs that were chosen, not the row numbers.
  VER-0323  the menu of a row acts on the song it was opened on, also when the list has caught up while it stood open;
  PRP-0354  "Play now" too;
  PRP-0358  and of a song that is in the queue twice, it is the copy that was chosen. Is it gone, nothing else is touched.
  VER-0331  Enter in Up Next plays the chosen song or, when that is gone, nothing; also when the list was reached with Tab.
  VER-0343  also when the page was changed before, or the list is made anew for another reason; the mark is never lost on the way.
  PRP-0382  a song chosen while the player runs starts that song, not the first one of its list.
  VER-r5-1  a chosen song that cannot be opened never brings the old one back, with or without repeat.
  PRP-0255  Up Next knows every song of a long queue (it stopped at 800), and a window that has the list does not get it again.

The window's own functions run under node on the model of test_files_media_polish.py; the real media-io.py runs in a home of
its own against the fence's stand-in player (a queue and a clock, no sound).
Run: python3 -B tests/test_t0135_media_queue.py          T135_TREE=<checkout> tests another tree"""
import itertools
import json
import os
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

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "quickshell", "tests"))
import test_files_media_polish as F  # noqa: E402

STANDIN = os.path.join(F.QS, "scripts/fence/standins/mpv")
if os.environ.get("T135_TREE"):
    F.QS = os.path.join(os.environ["T135_TREE"], "quickshell")
MIME = "/music/%05d.mp3"


@F.needs_node
class Window(F.MediaWindow):
    NEW = ("queueRemove", "moveRow", "ctlInLine", "ctlAtRows", "placesNow", "takeQueue", "queueMove", "playQueueIndex", "trackMenu", "addToPlaylistItems",
           "queueBack", "queueRefill")
    FUNCS = F.MediaWindow.FUNCS + tuple(n for n in NEW if "function %s(" % n in F.read("Media.qml"))
    # `named`: the player has a name of its own for each place in its queue, as mpv does; without, a song is known by its path
    PLAYER = """
        win.sel = {}; win.selAnchor = -1; win.qPaths = []; win.qIds = []; win.qSig = ""; MARKS
        let named = true, count = 0;
        const fresh = n => Array.from({ length: n }, () => "7." + ++count), called = () => named ? player.ids : [];
        const sig = () => player.list.concat(called()).join();
        const catchUp = () => win.takeQueue({ alive: true, queueSig: sig(), playlist: player.list.slice(), ids: called().slice() });
        // what the window shows and what the player has: the same list, until a job changes the player's
        const shown = list => { player.list = list.slice(); player.ids = fresh(list.length); player.played = null; catchUp(); };
        const goesIn = (i, songs) => { player.list.splice(i, 0, ...songs); player.ids.splice(i, 0, ...fresh(songs.length)); };
        const goesOut = i => { player.ids.splice(i, 1); return player.list.splice(i, 1)[0]; };
        const place = x => { const [n, id] = String(x).split("@"); return id === undefined ? Number(n) : player.ids.indexOf(id); };
        const changes = () => jobs.filter(j => j.command[2] !== "status").length;
        const end = job => { const [verb, how, ...rest] = job.command.slice(2);
            if (verb === "status") { const st = { alive: true, queueSig: sig() };
                if (how !== "have=" + sig()) { st.playlist = player.list.slice(); st.ids = called().slice(); }
                job.starts(); job.says(JSON.stringify(st)); job.ends(); return; }
            const at = /^(remove-index|move|play-index)$/.test(how) ? rest.map(place) : [];
            if (how === "remove-index") at.filter(i => i >= 0).sort((a, b) => b - a).forEach(goesOut);
            if (how === "move" && at[0] >= 0 && at[1] >= 0) { const id = player.ids.splice(at[0], 1)[0]; player.list.splice(at[1], 0, player.list.splice(at[0], 1)[0]); player.ids.splice(at[1], 0, id); }
            if (how === "play-index" && at[0] >= 0) player.played = [player.list[at[0]], at[0]];
            if (how === "append") player.ids.push(...fresh(rest.length));
            if (how === "insert-next") player.ids.splice(player.at + 1, 0, ...fresh(rest.length));
            if (how === "clear") player.ids = player.ids.slice(player.at, player.at + 1);
            finish(job);
            if (verb === "play") player.ids = fresh(player.list.length); };
        // jobs that are under way together end in any order: here the last one first
        const endAll = () => { let most = 0; while (open().length) { most = Math.max(most, open().length); end(open()[open().length - 1]); } return most; };
        // the menu of row `i` with the rows `rows` selected, as MediaTracks opens it
        let menu = null; win.stubTrack = p => ({ path: p, title: p }); win.menuAt = (x, y, title, rows) => { menu = rows; };
        const opens = (i, rows) => { win.trackMenu((rows || [i]).map(r => win.qPaths[r]), { mode: "queue", list: "", rows: rows || [i], index: i }, 0, 0); };
        const picks = label => { menu.find(r => r.label === label).action(); };
    """

    PLAYER = PLAYER.replace("MARKS", "win.qMarked = { paths: [], ids: [] }; win.byHand = []; win.queueMoved = () => {};")

    def test_the_right_songs_go(self):
        q = [F.song(i) for i in range(12)]
        got = self.run_js(self.PLAYER + "shown(Q); win.queueRemove([4, 2, 3, 9, 5, 8, 7, 6]); const most = endAll(); show([player.list, most, win.jobsOn]);", Q=q)
        self.assertEqual(got, [[q[0], q[1], q[10], q[11]], 1, 0], "rows 2 to 9 of 12; never two jobs at the same time")

    def test_many_songs_go_in_few_jobs(self):
        q = [F.song(i) for i in range(1000)]
        got = self.run_js(self.PLAYER + "shown(Q); win.queueRemove(Q.map((_, i) => i).filter(i => i % 2)); endAll(); show([player.list, changes()]);", Q=q)
        self.assertEqual(got[0], q[::2])
        self.assertEqual(got[1], 3, "500 songs, 200 at a time")

    def test_a_removal_waits_for_songs_that_are_going_in(self):
        q = [F.song(i) for i in range(6)]
        got = self.run_js(self.PLAYER + """shown(Q.slice(0, 4)); player.at = 0; win.addToQueue(Q.slice(4)); win.queueRemove([1]); win.moveRow("queue", "", 3, 1);
            endAll(); show([player.list, said.length]);""", Q=q)
        self.assertEqual(got, [[q[0], q[3], q[2], q[4], q[5]], 2], "added, then one out (each says so), then the drag: the song that was dragged, to where it was dropped")

    UNDO = "const undo = []; win.say = (x, back) => { said.push(x); undo.push(back); }; "

    def test_undo_puts_the_songs_back_where_they_were(self):
        """T-0258: a song taken out of Up next, and a list that was cleared, come back with one press."""
        q = [F.song(i) for i in range(8)]
        for named in ("named = true; ", "named = false; "):
            for out in ([2], [0, 5], [7], [1, 2, 3, 6], [6, 1]):
                got = self.run_js(self.PLAYER + self.UNDO + named + "shown(Q); player.at = 4; win.queueRemove(OUT); endAll(); const less = player.list.length; undo[0](); endAll(); show([less, player.list, win.jobsOn]);",
                                  Q=q, OUT=out)
                self.assertEqual(got, [8 - len(out), q, 0], named + str(out))
            for at in (0, 3, 7):
                got = self.run_js(self.PLAYER + self.UNDO + named + "shown(Q); player.at = win.qIndex = AT; win.queueClear(); endAll(); const less = player.list.slice(); undo[0](); endAll(); show([less, player.list, win.jobsOn]);",
                                  Q=q, AT=at)
                self.assertEqual(got, [[q[at]], q, 0], named + "cleared while song %d played" % at)

    def test_undo_moves_nothing_that_came_in_since(self):
        q, new = [F.song(i) for i in range(6)], [F.song(i, "New") for i in range(2)]
        got = self.run_js(self.PLAYER + self.UNDO + "shown(Q); player.at = 0; win.queueRemove([2]); endAll(); undo[0](); end(open()[0]); goesIn(6, NEW); endAll(); show(player.list);", Q=q, NEW=new)
        self.assertEqual(got, q[:2] + q[3:] + [q[2]] + new, "somebody else put songs behind it: it stays at the end instead of taking a wrong place")

    def test_the_songs_that_were_chosen_go(self):
        """PRP-0344: the window still shows the list from before the job under way."""
        q = [F.song(i) for i in range(6)]
        new = [F.song(i, "New") for i in range(450)]
        for names, (what, code, want) in itertools.product(("named = true; ", "named = false; "), (
                ("behind Play next", "win.playNext(NEW.slice(0, 2)); win.queueRemove([3]);", q[:1] + new[:2] + [q[1], q[2], q[4], q[5]]),
                ("behind a long Play next", "win.playNext(NEW); win.queueRemove([1, 5]);", q[:1] + new + q[2:5]),
                ("two, one after the other", "win.queueRemove([2]); win.queueRemove([5]);", [q[0], q[1], q[3], q[4]]),
                ("the same one twice", "win.queueRemove([2]); win.queueRemove([2]);", q[:2] + q[3:]),
                ("a drag, then a removal", 'win.moveRow("queue", "", 5, 1); win.queueRemove([1]);', [q[0], q[5], q[2], q[3], q[4]]),
                ("a removal, then a drag down", 'win.queueRemove([1]); win.moveRow("queue", "", 2, 4);', [q[0], q[3], q[4], q[2], q[5]]),
                ("a drag to a song that is gone", 'win.queueRemove([4]); win.moveRow("queue", "", 1, 4);', [q[0], q[2], q[3], q[1], q[5]]),
                ("two drags that cross", 'win.moveRow("queue", "", 3, 1); win.moveRow("queue", "", 1, 3);', [q[0], q[3], q[1], q[2], q[4], q[5]]),
                ("a song that is gone is not dragged", 'win.queueRemove([3]); win.moveRow("queue", "", 3, 1);', q[:3] + q[4:]),
                ("changed by someone else", "goesIn(0, [NEW[0]]); win.queueRemove([0]);", new[:1] + q[1:]),
                ("nothing changed", "win.queueRemove([0, 5]);", q[1:5]))):
            got = self.run_js(self.PLAYER + names + "shown(Q); player.at = 0; " + code + " const most = endAll(); show([player.list, most, win.jobsOn, win.lines.player.length]);", Q=q, NEW=new)
            self.assertEqual(got, [want, 1, 0, 0], names + what)

    def test_a_song_that_is_in_the_queue_twice(self):
        a, b, c, d = (F.song(i) for i in range(4))
        for names, (what, code, want) in itertools.product(("named = true; ", "named = false; "), (
                ("one more of it goes in before", "win.playNext([Q[0]]); win.queueRemove([2]);", [a, a, b, c, d]),
                ("both go, one after the other", "win.queueRemove([0]); win.queueRemove([2]);", [b, c, d]),
                ("the other one stays", "win.queueRemove([1]); win.queueRemove([2]);", [a, c, d]))):
            got = self.run_js(self.PLAYER + names + "shown(Q); player.at = 0; " + code + " endAll(); show(player.list);", Q=[a, b, a, c, d])
            self.assertEqual(got, want, names + what)

    def test_the_copy_that_was_chosen_goes(self):
        """PRP-0358: by its path alone, one copy is as good as another. Told apart here by the player's names."""
        a, b, c = (F.song(i) for i in range(3))
        for what, code, want in (
                ("the same copy twice", "win.queueRemove([0]); win.queueRemove([0]);", [2, 3, 4]),
                ("two drags, then a copy", 'win.moveRow("queue", "", 3, 0); win.moveRow("queue", "", 1, 3); win.queueRemove([2]);', [1, 2, 4]),
                ("a copy that someone else took out", "goesOut(0); goesIn(3, [Q[1]]); win.queueRemove([0]);", [2, 3, 4, 5]),
                ("the menu of a copy that moved", 'opens(2); win.moveRow("queue", "", 2, 0); endAll(); catchUp(); picks("Remove from Up Next");', [1, 2, 4])):
            got = self.run_js(self.PLAYER + "shown(Q); player.at = 0; " + code + " endAll(); show(player.ids);", Q=[a, b, a, c])
            self.assertEqual(sorted(got), ["7.%d" % i for i in want], what)

    # what happens to the queue A-F while the menu of D stands open, and then the list on screen catches up
    MEANWHILE = (("a removal", "win.queueRemove([1]);", lambda q: [q[0], q[2], q[3], q[4], q[5]]),
                 ("Play next", "win.playNext(NEW);", lambda q: [q[0], "/n1", "/n2"] + q[1:]),
                 ("a drag", 'win.moveRow("queue", "", 3, 0);', lambda q: [q[3], q[0], q[1], q[2], q[4], q[5]]),
                 ("someone else", "goesIn(0, NEW);", lambda q: ["/n1", "/n2"] + q),
                 ("it is taken out", "win.queueRemove([3]);", lambda q: q[:3] + q[4:]),
                 ("nothing", "", lambda q: list(q)))

    def menu_cases(self):
        q = [F.song(i) for i in range(6)]
        for names, order, (what, code, now) in itertools.product(("named = true; ", "named = false; "), ("before", "after"), self.MEANWHILE):
            # opened before the change was asked for, or just after it, on a list that has not caught up
            js = self.PLAYER + names + "shown(Q); player.at = 0; " + ("opens(3); " + code if order == "before" else code + " opens(3);") + " endAll(); catchUp(); "
            yield "%smenu %s: %s" % (names, order, what), js, q, now(q)

    def test_the_menu_removes_the_song_it_was_opened_on(self):
        """VER-0323: the row numbers of an open menu were looked up in the list that had caught up."""
        for what, js, q, now in self.menu_cases():
            got = self.run_js(js + 'picks("Remove from Up Next"); endAll(); show([player.list, win.jobsOn, win.lines.player.length]);', Q=q, NEW=["/n1", "/n2"])
            self.assertEqual(got, [[p for p in now if p != q[3]], 0, 0], what)

    def test_play_now_plays_the_song_it_was_opened_on(self):
        """PRP-0354."""
        for what, js, q, now in self.menu_cases():
            got = self.run_js(js + 'picks("Play now"); endAll(); show([player.played, player.list, win.jobsOn]);', Q=q, NEW=["/n1", "/n2"])
            self.assertEqual(got, [[q[3], now.index(q[3])] if q[3] in now else None, now, 0], what)

    def test_play_now_on_a_list_that_has_not_caught_up(self):
        q = [F.song(i) for i in range(6)]
        for names, (what, code, want) in itertools.product(("named = true; ", "named = false; "), (
                ("behind Play next", "win.playNext(NEW); win.playQueueIndex(3);", [q[3], 5]),
                ("behind a removal", "win.queueRemove([1]); win.playQueueIndex(3);", [q[3], 2]),
                ("of a song that is going out", "win.queueRemove([3]); win.playQueueIndex(3);", None),
                ("nothing changed", "win.playQueueIndex(3);", [q[3], 3]))):
            got = self.run_js(self.PLAYER + names + "shown(Q); player.at = 0; " + code + " endAll(); show(player.played);", Q=q, NEW=["/n1", "/n2"])
            self.assertEqual(got, want, names + what)

    def test_play_now_from_a_saved_session(self):
        q = [F.song(i) for i in range(6)]
        for what, left, want in (("as it was", q, [q, 3]), ("it has changed", q[1:], [q[1:], 2]), ("the song is gone", q[:3], [[], 0])):
            got = self.run_js("""win.viaIpc = false; win.hasSession = true; win.sel = {}; win.selAnchor = -1; win.qMarked = { paths: [], ids: [] }; win.byHand = []; win.queueMoved = () => {}; const takes = paths => win.takeQueue({ alive: false, session: { queueSig: paths.join(), paths } });
                """ + self.PLAYER.split("// the menu of row")[1].split("\n", 1)[1] + """takes(Q); opens(3); takes(LEFT); picks("Play now"); finishAll(); show([player.list, player.at]);""", Q=q, LEFT=left)
            self.assertEqual(got, want, what)

    def test_several_songs_from_the_menu(self):
        q = [F.song(i) for i in range(6)]
        got = self.run_js(self.PLAYER + """shown(Q); player.at = 0; opens(4, [2, 3, 4]); win.queueRemove([0, 3]); endAll(); catchUp();
            picks("Remove from Up Next"); endAll(); show(player.list);""", Q=q)
        self.assertEqual(got, [q[1], q[5]], "one of the three was gone already: the other two, and no more")

    def test_nothing_goes_when_the_queue_changes_at_the_last_moment(self):
        """Someone else changes it after the player said where the songs are: the job names the song, not just the row."""
        q = [F.song(i) for i in range(6)]
        for what, code, want in (("removal", "win.queueRemove([3]);", [["/n1"] + q[:3] + q[4:], None]), ("Play now", "win.playQueueIndex(3);", [["/n1"] + q, [q[3], 4]])):
            got = self.run_js(self.PLAYER + "shown(Q); player.at = 0; " + code + """ end(open()[0]); goesIn(0, ["/n1"]); endAll(); show([player.list, player.played]);""", Q=q)
            self.assertEqual(got, want, what)

    def test_the_marked_row_goes_with_its_song(self):
        """Enter plays the marked row, and Delete takes it when no song is selected."""
        q = [F.song(i) for i in range(6)]
        for what, code, want in (
                ("songs go in before it", "clicks(3); goesIn(0, NEW);", [5, 5]),
                ("one goes out before it", "clicks(3); goesOut(1);", [2, 2]),
                ("its song goes", "clicks(3); goesOut(3);", [-2, -1]),
                ("its song goes, and it was not selected any more", 'clicks(3); press("Escape"); goesOut(3);', [-2, -1]),
                ("taken out by hand", "clicks(3); win.queueRemove([3]); endAll();", [3, -1]),
                ("taken out by hand with others", "clicks(3); win.queueRemove([1, 3]); endAll();", [2, -1]),
                ("the last one, by hand", "clicks(5); win.queueRemove([5]); endAll();", [4, -1]),
                ("the rows of another page are selected", "clicks(3); win.curTable = { mode: 'library' }; goesIn(0, NEW);", [5, 3])):
            got = self.run_js(self.table() + "shown(Q); player.at = 0; " + code + " catchUp(); show([tbl.cursor, win.selAnchor]);", Q=q, NEW=["/n1", "/n2"])
            with self.subTest(what):
                self.assertEqual(got, want)

    def table(self, mode="queue"):
        """The table of MediaTracks.qml on the window's list: its own functions and keys, its rows a binding."""
        s = F.read("MediaTracks.qml")
        lv = next(b for b in F.objects(s, "ListView") if F.prop(b, "id") == "lv")
        names = tuple(n for n in ("showNow", "selectedRows", "clickRow", "selectAll", "moveCursor", "activate", "removeSelected", "follow") if "function %s(" % n in s)
        return self.PLAYER + """
            Qt.callLater = f => f(); win.viewSig = ""; win.hasSession = false; const lv = { positionViewAtIndex() {}, height: 400, contentHeight: 400 }, ListView = {};
            const tbl = { app: win, mode: "%s", listName: "", rows: [], cursor: -1, rowH: 40, _keepY: 0, _keepSig: "", goneSong: "" };
            %s
            Object.assign(tbl, { %s });
            win.queueMoved = move => { if (tbl.follow) tbl.follow(move); };
            const rowsChanged = () => %s, onKeys = ev => %s, press = (...keys) => keys.forEach(k => onKeys({ key: "Key_" + k, modifiers: 0 }));
            const modeChanged = () => { %s; };
            let songs = []; Object.defineProperty(win, "qPaths", { get: () => songs, set(v) { songs = v; tbl.rows = v.map(path => ({ path })); rowsChanged(); } });
            // the keys come to the list with a click, or with Tab: then only the list itself can tell
            const tabbed = () => { const activeFocus = true; %s; }, clicks = (i, mods) => { win.curTable = tbl; tbl.clickRow(i, mods || 0); };
            const saved = paths => { win.viaIpc = false; win.hasSession = true; win.takeQueue({ alive: false, session: { queueSig: paths.join(), paths } }); };
            const plays = () => { press("Return"); endAll(); return player.played || (player.playing ? [player.list[player.at], player.at] : null); };
            """ % (mode, "\n".join(F.func(s, n) for n in names), ", ".join(names), F.handler(s, "onRowsChanged"),
                   F.braces(lv, lv.index("{", lv.index("Keys.onPressed:"))),
                   F.handler(s, "onModeChanged") if "onModeChanged" in s else "", F.handler(lv, "onActiveFocusChanged") if "onActiveFocusChanged" in lv else "")

    def test_enter_plays_the_chosen_song_or_nothing(self):
        """VER-0331: with the chosen song gone, Enter played the first song and broke off the one that plays."""
        q = [F.song(i) for i in range(6)]
        for names, (what, code, want) in itertools.product(("named = true; ", "named = false; "), (
                ("nothing changed", "clicks(3);", [q[3], 3]),
                ("one goes out before it", "clicks(3); goesOut(1); catchUp();", [q[3], 2]),
                ("it is gone", "clicks(3); goesOut(3); catchUp();", None),
                ("it is gone, and then one more", "clicks(3); goesOut(3); catchUp(); goesOut(0); catchUp();", None),
                ("it is gone, the list has not caught up", "clicks(3); goesOut(3);", None),
                ("it is gone, then Esc", 'clicks(3); goesOut(3); catchUp(); press("Escape");', None),
                ("it is gone, then Down", 'clicks(3); goesOut(3); catchUp(); press("Down");', [q[0], 0]),
                ("one of two that were chosen is gone", "clicks(1); clicks(3, Qt.ControlModifier); goesOut(3); catchUp();", None),
                ("Clear", "clicks(3); win.queueClear(); endAll(); catchUp();", None),
                ("Clear, and it is the one that plays", "clicks(5); win.queueClear(); endAll(); catchUp();", [q[5], 0]),
                ("a restart, saved with it", "clicks(3); saved(Q.slice(1));", [q[3], 2]),
                ("a restart, saved without it", "clicks(3); saved(Q.filter((_, i) => i !== 3));", None),
                ("a restart, for a moment without a list", "clicks(3); saved([]); saved(Q);", [q[3], 3]),
                ("the same, and it is not in the new one", "clicks(3); saved([]); saved(Q.slice(0, 3));", None),
                ("another player with the same songs", "clicks(3); shown(Q);", [q[3], 3]),
                ("another player without it", "clicks(3); shown(Q.slice(0, 3));", None),
                ("taken out with Delete: the next one", 'clicks(3); press("Delete"); endAll(); catchUp();', [q[4], 3]),
                ("nothing was chosen: the top", "win.curTable = tbl;", [q[0], 0]))):
            got = self.run_js(self.table() + names + "shown(Q); player.at = 5; " + code + " show(plays());", Q=q)
            with self.subTest(names + what):
                self.assertEqual(got, want)

    def test_enter_when_one_of_two_copies_is_gone(self):
        a, b, c, d = (F.song(i) for i in range(4))
        for what, code, want in (("the chosen one", "goesOut(2); catchUp();", None), ("the chosen one, then Esc", 'goesOut(2); catchUp(); press("Escape");', None),
                                 ("the other one", "goesOut(0); catchUp();", [a, 1])):
            got = self.run_js(self.table() + "shown(Q); player.at = 4; clicks(2); " + code + " show(plays());", Q=[a, b, a, c, d])
            with self.subTest(what):
                self.assertEqual(got, want)

    # what may stand between the last list and the change that comes: another page was opened, a heart was given, the player was away
    BEFORE = (("nothing", "", ""), ("another page", "win.viewSig = 'queue||';", ""), ("another page, while a row is marked", "", "win.viewSig = 'now||';"),
              ("the rows are made anew", "win.viewSig = 'queue||';", "rowsChanged();"),
              ("there are no rows for a moment", "win.viewSig = 'queue||';", "const all = tbl.rows; tbl.rows = []; rowsChanged(); press('Return', 'Delete', 'Menu'); tbl.rows = all; rowsChanged();"),
              ("the player has no list for a moment", "", "win.takeQueue({ alive: true, queueSig: '', playlist: [], ids: [] }); press('Return', 'Delete', 'Menu');"))

    def test_the_mark_is_not_lost(self):
        """VER-0343: the first new rows after a change of the page took the mark away before it was looked at."""
        a, b, c, d, e, f = q = [F.song(i) for i in range(6)]
        two = [a, b, a, c, d, e]
        for (when, first, then), (what, songs, i, code, want) in itertools.product(self.BEFORE, (
                ("it goes", q, 3, "goesOut(3); catchUp();", None),
                ("it goes, then Esc", q, 3, "goesOut(3); catchUp(); press('Escape');", None),
                ("Esc, then it goes", q, 3, "press('Escape'); goesOut(3); catchUp();", None),
                ("the second copy goes", two, 2, "goesOut(2); catchUp();", None),
                ("the first copy goes", two, 2, "goesOut(0); catchUp();", [a, 1]),
                ("nothing goes, Esc", two, 2, "press('Escape'); catchUp();", [a, 2]),
                ("Delete", q, 3, "if (!win.qPaths.length) catchUp(); press('Delete'); endAll(); catchUp();", [e, 3]),
                ("one before it goes", q, 3, "goesOut(1); catchUp();", [d, 2]),
                ("two changes, one after the other", q, 3, "goesOut(1); catchUp(); goesOut(2); catchUp();", None),
                ("two changes at once", q, 3, "goesOut(3); goesOut(1); catchUp();", None),
                ("it moves, and one goes", q, 3, "goesOut(3); goesIn(0, [Q[3]]); goesOut(2); catchUp();", [d, 0]),
                ("it goes and comes back in", q, 3, "goesOut(3); catchUp(); goesIn(1, [Q[3]]); catchUp();", [d, 1]),
                ("one copy goes, one more comes in", two, 2, "goesOut(2); catchUp(); goesIn(4, [Q[0]]); catchUp();", [a, 4]),
                ("it goes, Esc, and it comes back in", q, 3, "goesOut(3); catchUp(); press('Escape'); goesIn(1, [Q[3]]); catchUp();", None),
                ("another player with the same songs", two, 2, "shown(Q);", [a, 2]),
                ("another player without it, then Esc", q, 3, "shown(Q.slice(0, 3)); press('Escape');", None))):
            got = self.run_js(self.table() + "shown(Q); player.at = 5; " + first + " clicks(%d); " % i + then + " " + code + " show(plays());", Q=songs)
            with self.subTest("%s; %s" % (when, what)):
                self.assertEqual(got, want)

    def test_a_table_that_becomes_up_next_has_no_mark(self):
        """One table serves the songs, the lists and Up Next, one after the other: a mark in the songs is none in Up Next."""
        got = self.run_js(self.table("library") + "tbl.rows = Q.map(path => ({ path })); rowsChanged(); clicks(4); win.sel = {}; tbl.mode = 'queue'; modeChanged(); shown(Q); player.at = 5; show(plays());",
                          Q=[F.song(i) for i in range(6)])
        self.assertEqual(got, [F.song(0), 0], "nothing was chosen: the top")
        got = self.run_js(self.table() + "shown(Q); clicks(3); win.sel = {}; win.viewSig = 'songs||'; tbl.rows = Q.map(path => ({ path })); rowsChanged(); tbl.mode = 'library'; modeChanged(); show(tbl.cursor);",
                          Q=[F.song(i) for i in range(6)])
        self.assertEqual(got, -1, "and back, with the new rows there before the new mode")

    def test_every_table_follows(self):
        """Now Playing and Songs > Up Next show the same list, each with a mark of its own, seen or not."""
        s = F.read("MediaTracks.qml")
        self.assertRegex(s, r"Connections \{ target: tbl\.app; function onQueueMoved\(move\) \{ tbl\.follow\(move\); \} \}")
        got = self.run_js(self.table() + """const other = Object.assign({}, tbl, { rows: [], cursor: -1 }), one = win.queueMoved; tbl.cursor = 1;
            shown(Q); clicks(3); other.cursor = 4; win.queueMoved = m => { one(m); const c = tbl.cursor; tbl.cursor = other.cursor; tbl.follow(m); other.cursor = tbl.cursor; tbl.cursor = c; };
            goesOut(0); catchUp(); const a = [tbl.cursor, other.cursor]; goesOut(3); catchUp(); show([a, [tbl.cursor, other.cursor]]);""", Q=[F.song(i) for i in range(6)])
        self.assertEqual(got, [[2, 3], [2, -2]])

    def test_enter_in_a_list_reached_with_tab(self):
        """VER-0331: only a click told the window which list has the keys, and the mark did not go along with its song."""
        q = [F.song(i) for i in range(6)]
        for what, code, want in (("one goes out before it", "goesOut(1);", [q[3], 2]), ("songs go in before it", "goesIn(0, ['/n1']);", [q[3], 4]), ("it is gone", "goesOut(3);", None)):
            got = self.run_js(self.table() + 'shown(Q); player.at = 5; tabbed(); press("Down", "Down", "Down", "Down"); ' + code + " catchUp(); show(plays());", Q=q)
            with self.subTest(what):
                self.assertEqual(got, want)

    def test_enter_in_another_list_is_as_it_was(self):
        got = self.run_js(self.table("library") + """shown(Q); win.sel = { "/not here": true }; const hit = []; win.playRows = (rows, i) => hit.push(i);
            press("Return"); clicks(1); press("Enter"); show(hit);""", Q=[F.song(i) for i in range(3)])
        self.assertEqual(got, [0, 1])

    def test_what_comes_next_still_waits_its_turn(self):
        q = [F.song(i) for i in range(1000)]
        got = self.run_js(self.PLAYER + """shown(Q); player.at = 0; win.queueRemove(Q.map((_, i) => i).filter(i => i % 2)); win.addToQueue(["/last.mp3"]); endAll();
            const order = jobs.map(j => j.command[3].replace(/^have=.*/, "") || "look");
            shown(Q); win.queueRemove([1]); win.playPaths(["/new.mp3"], 0); endAll(); const played = player.list;
            shown(Q); win.queueRemove([1]); open()[0].ends(); endAll(); show([order, played, player.list.length, win.lines.player.length, win.jobsOn]);""", Q=q)
        self.assertEqual(got[0], ["look", "remove-index", "remove-index", "remove-index", "append"], "all of a removal, then the next")
        self.assertEqual(got[1], ["/new.mp3"], "a new queue is not touched by a removal from the old one")
        self.assertEqual(got[2:], [1000, 0, 0], "the player did not say where the songs are: none goes, and the line moves on")

    def test_the_list_is_kept_until_it_changes(self):
        got = self.run_js(self.PLAYER + """win.qPaths = []; win.qSig = ""; const out = [], take = j => { win.takeQueue(j); out.push([win.qPaths.slice(), win.qSig]); };
            take({ alive: true, queueSig: "a", playlist: ["/1", "/2"] }); take({ alive: true, queueSig: "a" }); take({ alive: true, queueSig: "b" });
            take({ alive: false, session: { queueSig: "c", paths: ["/3"] } }); take({ alive: false }); show(out);""")
        self.assertEqual(got, [[["/1", "/2"], "a"], [["/1", "/2"], "a"], [["/1", "/2"], ""], [["/3"], "c"], [["/3"], ""]],
                         "the same name: kept; another one without its songs: asked for in full the next time")


class Home(unittest.TestCase):
    """The real media-io.py in a home of its own: no bus, no sound."""
    def setUp(self):
        # the player's socket lies in this home, and the path of a socket may have 107 letters
        tmp = tempfile.TemporaryDirectory(prefix="t135m-", dir=None if len(tempfile.gettempdir()) < 50 else "/tmp")
        self.addCleanup(tmp.cleanup)
        self.home = tmp.name
        self.data = os.path.join(self.home, ".local/share/nyxus/media")
        self.stats = os.path.join(self.data, "stats.json")
        for d in ("run", ".cache/nyxus", ".local/share/nyxus/media"):
            os.makedirs(os.path.join(self.home, d))
        self.env = {"HOME": self.home, "PATH": "/usr/bin", "XDG_RUNTIME_DIR": os.path.join(self.home, "run"), "LANG": "C.UTF-8", "NYXUS_MEDIA_NO_MPRIS": "1",
                    "NYXUS_MEDIA_AO": "null", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent",
                    "PYTHONDONTWRITEBYTECODE": "1"}

    def io(self, *args):
        r = subprocess.run([sys.executable, "-I", "-B", os.path.join(F.QS, "media-io.py"), *map(str, args)], capture_output=True, text=True, timeout=60, cwd=self.home, env=self.env,
                           stdin=subprocess.DEVNULL)
        try:
            return json.loads(r.stdout)
        except ValueError:
            return {"stdout": r.stdout[-300:], "stderr": r.stderr[-600:]}


class Player:
    """A player's queue at the other end of the socket, with a name for each place as mpv has. No sound, no songs."""
    def __init__(self, sock, songs, pid=4021):
        self.songs, self.ids, self.pid, self.did, self.count = list(songs), list(range(1, len(songs) + 1)), pid, [], len(songs)
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.bind(sock)
        self.sock.listen(8)
        threading.Thread(target=self.serve, daemon=True).start()

    def serve(self):
        while True:
            try:
                conn, _ = self.sock.accept()
            except OSError:
                return
            with conn, conn.makefile("rw", encoding="utf-8") as fh:
                for line in fh:
                    m = json.loads(line)
                    fh.write(json.dumps({"data": self.do(*m["command"]), "request_id": m["request_id"], "error": "success"}) + "\n")
                    fh.flush()

    def do(self, op, *a):
        if op == "get_property":
            return {"pid": self.pid, "playlist": [{"filename": p, "id": i} for p, i in zip(self.songs, self.ids)], "playlist-count": len(self.songs), "playlist-pos": 0}.get(a[0])
        self.did.append([op, *a])
        if op == "playlist-remove":
            del self.songs[a[0]], self.ids[a[0]]

    def goes_in(self, i, song):
        self.count += 1
        self.songs.insert(i, song)
        self.ids.insert(i, self.count)


class Names(Home):
    """media-io.py and the player's names for the places in its queue."""
    def setUp(self):
        super().setUp()
        self.q = [MIME % i for i in (0, 1, 0, 2, 3)]
        self.player = Player(os.path.join(self.home, ".cache/nyxus/media.sock"), self.q)
        self.addCleanup(self.player.sock.close)

    def test_status_names_the_places(self):
        st = self.io("status")
        self.assertEqual((st["playlist"], st.get("ids")), (self.q, ["4021.%d" % i for i in range(1, 6)]))
        self.assertNotIn("ids", self.io("status", "have=" + st["queueSig"]))
        self.player.ids[0], self.player.ids[2] = self.player.ids[2], self.player.ids[0]
        again = self.io("status", "have=" + st["queueSig"])
        self.assertEqual((again.get("playlist"), again.get("ids", [])[:3]), (self.q, ["4021.3", "4021.2", "4021.1"]), "two copies changed places: another list")

    def test_a_place_with_a_name_is_where_the_song_is_now(self):
        self.player.goes_in(0, MIME % 9)
        for args, want in ((("play-index", "2@4021.3"), [["playlist-play-index", 3]]),
                           (("move", "0@4021.1", "3@4021.4"), [["playlist-move", 1, 5]]),
                           (("remove-index", "3@4021.4", "0@4021.1"), [["playlist-remove", 4], ["playlist-remove", 1]]),
                           (("play-index", "0"), [["playlist-play-index", 0]])):
            self.player.did.clear()
            self.assertEqual(self.io("ctl", *args), {"ok": True}, args)
            self.assertEqual(self.player.did, want, args)

    def test_a_song_that_is_gone_is_left_alone(self):
        for args in (("play-index", "1@4021.77"), ("remove-index", "1@4021.77"), ("move", "1@4021.77", "0@4021.1"), ("move", "0@4021.1", "1@4021.77"),
                     ("remove-index", "1@999.2")):                     # 999: another player's, which counted from 1 too
            self.assertEqual(self.io("ctl", *args), {"ok": True}, args)
            self.assertEqual((self.player.did, self.player.songs), ([], self.q), args)
        self.assertEqual(self.io("ctl", "remove-index", "1@4021.77", "3@4021.4"), {"ok": True})
        self.assertEqual(self.player.did, [["playlist-remove", 3]], "one is gone, the other one goes")

    def test_no_player(self):
        self.player.sock.close()
        os.unlink(os.path.join(self.home, ".cache/nyxus/media.sock"))
        for op in ("play-index", "remove-index"):
            self.assertIn("Nothing is playing", self.io("ctl", op, "1@4021.2").get("error", ""), op)


class Chosen(Home):
    """PRP-0382, with the real mpv: a home of its own, a null output, songs of silence."""
    def setUp(self):
        super().setUp()
        if not shutil.which("mpv", path="/usr/bin"):
            self.skipTest("mpv is not installed")
        self.sock = os.path.join(self.home, ".cache/nyxus/media.sock")
        self.songs = [os.path.join(self.home, "%02d.wav" % i) for i in range(12)]
        for p in self.songs:
            with wave.open(p, "wb") as fh:
                fh.setnchannels(1), fh.setsampwidth(1), fh.setframerate(8000), fh.writeframes(b"\x80" * 8000 * 60)
        self.addCleanup(self.end)

    def end(self):
        try:
            os.kill(self.pid, signal.SIGKILL)
        except (AttributeError, ProcessLookupError):
            pass

    def play(self, **req):
        r = subprocess.run([sys.executable, "-I", "-B", os.path.join(F.QS, "media-io.py"), "play"], input=json.dumps(req), capture_output=True, text=True, timeout=30, cwd=self.home, env=self.env)
        self.assertEqual(r.returncode, 0, r.stderr[-600:])
        return json.loads(r.stdout)

    def ask(self, *cmd):
        with socket.socket(socket.AF_UNIX) as s:
            s.settimeout(5)
            s.connect(self.sock)
            s.sendall(json.dumps({"command": cmd, "request_id": 1}).encode() + b"\n")
            for line in s.makefile():
                m = json.loads(line)
                if m.get("request_id") == 1:
                    return m.get("data")

    def begin(self, songs=None):
        self.assertTrue(self.play(paths=songs or self.songs, start=0)["ok"])
        self.pid = self.ask("get_property", "pid")

    def heard(self):
        """What the player starts from now on, one song after the other."""
        s = socket.socket(socket.AF_UNIX)
        self.addCleanup(s.close)
        s.connect(self.sock)
        s.sendall(b'{"command": ["get_property", "pid"], "request_id": 1}\n')
        out, fh = [], s.makefile()
        fh.readline()

        def listen():
            try:
                for line in fh:
                    m = json.loads(line)
                    if m.get("event") == "start-file":
                        out.append(m["playlist_entry_id"])
            except (OSError, ValueError):
                pass
        threading.Thread(target=listen, daemon=True).start()
        return out

    def now(self):
        time.sleep(0.1)
        rows = self.ask("get_property", "playlist")
        return [r["filename"] for r in rows], [i for i, r in enumerate(rows) if r.get("playing")], rows

    def test_the_song_that_was_chosen_starts(self):
        self.begin()
        for paused, shuffled, i in ((0, 0, 7), (0, 0, 3), (1, 0, 11), (0, 0, 0), (0, 1, 5), (1, 1, 0), (0, 0, 9), (0, 0, 9)):
            self.ask("set_property", "pause", bool(paused))
            if shuffled:
                self.ask("playlist-shuffle")
            heard = self.heard()
            self.assertEqual(self.play(paths=self.songs, start=i)["ok"], True)
            names, playing, rows = self.now()
            self.assertEqual((names, playing, self.ask("get_property", "pause")), (self.songs, [i], False))
            self.assertEqual(heard, [rows[i]["id"]], "no other song is started on the way")

    def test_with_shuffle_the_chosen_song_is_first(self):
        self.begin()
        self.play(paths=self.songs, start=6, shuffle=True)
        names, playing, _ = self.now()
        self.assertEqual((names[0], playing, sorted(names)), (self.songs[6], [0], self.songs))

    def test_after_a_stop_and_after_the_end(self):
        self.begin()
        for how in (["stop"], ["playlist-play-index", "none"]):
            self.ask(*how)
            self.play(paths=self.songs, start=4)
            self.assertEqual(self.now()[:2], (self.songs, [4]), how)

    def test_a_long_list(self):
        long = [self.songs[i % 12] for i in range(5000)]
        self.begin(long)
        for i in (4321, 2, 4999):
            heard = self.heard()
            self.assertTrue(self.play(paths=long, start=i)["ok"])
            names, playing, rows = self.now()
            self.assertEqual((names == long, playing, heard), (True, [i], [rows[i]["id"]]))

    def test_two_choices_one_after_the_other(self):
        self.begin()
        a, b = self.songs[:6], self.songs[6:]
        for k in range(4):
            jobs = []
            for paths, start in ((a, 1 + k), (b, 5 - k)):
                p = subprocess.Popen([sys.executable, "-I", "-B", os.path.join(F.QS, "media-io.py"), "play", json.dumps({"paths": paths, "start": start})], stdout=subprocess.PIPE, cwd=self.home, env=self.env)
                jobs.append(p)
                time.sleep(0.15)
            for p in jobs:
                self.assertTrue(json.loads(p.communicate(timeout=30)[0])["ok"])
            self.assertEqual(self.now()[:2], (b, [5 - k]), "the last one wins")

    def slowly(self, after=0.15, meanwhile=None):
        """Puts a slow line between media-io.py and the player: each answer comes `after` seconds late, so that whatever can
        happen between two steps does happen. meanwhile(command): called before the answer goes on."""
        behind = self.sock + ".real"
        os.rename(self.sock, behind)
        srv = socket.socket(socket.AF_UNIX)
        srv.bind(self.sock)
        srv.listen(4)

        def serve():
            while True:
                try:
                    conn, _ = srv.accept()
                except OSError:
                    return
                threading.Thread(target=one, args=(conn,), daemon=True).start()

        def one(conn):
            try:
                with conn, conn.makefile("rb") as asks, socket.socket(socket.AF_UNIX) as s:
                    s.connect(behind)
                    answers = s.makefile("rb")
                    for line in asks:
                        s.sendall(line)
                        while True:
                            got = answers.readline()
                            if not got:
                                return
                            if json.loads(got).get("request_id"):
                                break
                        if meanwhile:
                            meanwhile(json.loads(line)["command"])
                        time.sleep(after)
                        conn.sendall(got)
            except OSError:
                pass
        threading.Thread(target=serve, daemon=True).start()

        def direct():
            srv.close()
            os.replace(behind, self.sock)
        return direct

    def test_a_song_that_cannot_be_opened_never_brings_the_old_one_back(self):
        gone, station = os.path.join(self.home, "gone.wav"), "http://127.0.0.1:9/x"
        self.begin()
        for repeat in ("no", "inf"):
            for paused in (False, True):
                for what, paths, start in (("alone", [gone], 0), ("a station that refuses", [station], 0), ("last of its list", self.songs[:3] + [gone], 3),
                                           ("first of its list", [gone] + self.songs[:3], 0), ("the last three", self.songs[:2] + [gone] * 3, 2))[:1 if paused else 5]:
                    with self.subTest(what, repeat=repeat, paused=paused):
                        self.ask("set_property", "loop-playlist", "no")
                        self.play(paths=self.songs[4:5], start=0)
                        self.now()
                        self.ask("set_property", "loop-playlist", repeat)
                        self.ask("set_property", "pause", paused)
                        old, heard = self.now()[2][0]["id"], self.heard()
                        direct = self.slowly()
                        try:
                            got = self.play(paths=paths, start=start)
                        finally:
                            direct()
                        self.assertEqual((got.get("ok"), got.get("error")), (True, None))
                        for _ in range(100):                          # a station that refuses is tried in a second way first
                            names, playing, rows = self.now()
                            if playing != [start]:
                                break
                        self.assertNotIn(old, heard, "the old song started again")
                        self.assertEqual(names, paths, "and it is not in Up Next")
                        self.assertEqual(heard[0], rows[start]["id"], "the chosen one was tried first")
                        goes_on = [i for i, p in enumerate(paths) if p in self.songs and (i > start or repeat == "inf")]
                        self.assertEqual(playing, goes_on[:1], "then what comes after it in its own list, or nothing")

    def test_the_old_song_ends_on_the_way(self):
        self.begin()
        for repeat in ("no", "inf"):
            for step in ("playlist-clear", "loadlist", "playlist-move"):
                for start in (0, 5):
                    with self.subTest(step, repeat=repeat, start=start):
                        self.ask("set_property", "loop-playlist", "no")
                        self.play(paths=self.songs[8:9], start=0)
                        self.now()
                        self.ask("set_property", "loop-playlist", repeat)

                        def end(cmd):
                            if cmd[0] == step:
                                with socket.socket(socket.AF_UNIX) as s:
                                    s.connect(self.sock + ".real")
                                    s.sendall(b'{"command": ["seek", 100, "absolute-percent"], "request_id": 1}\n')
                                    s.recv(1)
                                    time.sleep(0.3)
                        direct = self.slowly(0.01, end)
                        try:
                            self.assertTrue(self.play(paths=self.songs[:6], start=start)["ok"])
                        finally:
                            direct()
                        self.assertEqual(self.now()[:2], (self.songs[:6], [start]))

    def test_a_player_that_hangs(self):
        self.begin()
        os.kill(self.pid, signal.SIGSTOP)
        try:
            t = time.monotonic()
            got = self.play(paths=self.songs[:3], start=2)
            took = time.monotonic() - t
        finally:
            os.kill(self.pid, signal.SIGCONT)
        self.assertEqual(got, {"ok": False, "error": "The player does not answer. Try again in a moment."})
        self.assertLess(took, 12)
        self.assertEqual(self.now()[:2], (self.songs, [0]), "and it does nothing of it later")
        self.assertTrue(self.play(paths=self.songs, start=8)["ok"])
        self.assertEqual(self.now()[:2], (self.songs, [8]))

    def test_a_player_that_is_gone(self):
        self.begin()
        self.end()
        self.assertEqual(self.play(paths=self.songs, start=8).get("via"), "mpv", "a new one")
        self.pid = self.ask("get_property", "pid")
        self.assertEqual(self.now()[:2], (self.songs, [8]))


class Queue(Home):
    def player(self, songs, at=0):
        lst = os.path.join(self.home, "q.m3u8")
        with open(lst, "w", encoding="utf-8") as fh:
            fh.write("\n".join(["#EXTM3U"] + songs) + "\n")
        sock = os.path.join(self.home, ".cache/nyxus/media.sock")
        p = subprocess.Popen([sys.executable, "-B", STANDIN, "--input-ipc-server=" + sock, "--playlist-start=%d" % at, lst], env=self.env, cwd=self.home,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.addCleanup(p.wait)
        self.addCleanup(p.kill)
        for _ in range(100):
            if os.path.exists(sock) and self.io("status").get("alive"):
                return
            time.sleep(0.05)
        self.fail("the stand-in player did not start")

    def test_one_job_takes_out_many(self):
        q = [MIME % i for i in range(12)]
        self.player(q)
        self.assertEqual(self.io("ctl", "remove-index", 9, 8, 2, 3, 4, 5, 6, 7), {"ok": True})
        self.assertEqual(self.io("status")["playlist"], [q[0], q[1], q[10], q[11]])
        self.assertFalse(self.io("ctl", "remove-index").get("ok"), "no number")
        self.assertFalse(self.io("ctl", "remove-index", "1", "x").get("ok"), "not a number: nothing goes")
        self.assertEqual(len(self.io("status")["playlist"]), 4)

    def test_a_long_queue_is_whole(self):
        q = [MIME % i for i in range(6000)]
        self.player(q, 5000)
        st = self.io("status")
        self.assertEqual((st["count"], st["index"], len(st["playlist"])), (6000, 5000, 6000))
        self.assertEqual(st["playlist"], q, "999 songs come after this one, and each has its name")
        again = self.io("status", "have=" + st["queueSig"])
        self.assertNotIn("playlist", again, "a window that has them does not get them again")
        self.assertEqual((again["count"], again["index"], again["queueSig"]), (6000, 5000, st["queueSig"]))
        self.io("ctl", "remove-index", 5999)
        self.assertEqual(self.io("status", "full", "have=" + st["queueSig"])["playlist"], q[:-1], "and after a change it does")

    def test_a_long_session_is_whole(self):
        q = [MIME % i for i in range(3000)]
        with open(os.path.join(self.data, "session.json"), "w", encoding="utf-8") as fh:
            json.dump({"paths": q, "index": 2500, "pos": 3.0}, fh)
        ses = self.io("status")["session"]
        self.assertEqual((ses["count"], ses["index"], ses["paths"]), (3000, 2500, q))
        self.assertNotIn("paths", self.io("status", "have=" + ses["queueSig"])["session"])

if __name__ == "__main__":
    unittest.main()
