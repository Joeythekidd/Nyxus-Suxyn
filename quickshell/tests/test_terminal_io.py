"""Unit tests for terminal-io.py (Q-022). Run: python3 -m unittest tests/test_terminal_io.py"""
import importlib.util
import json
import os
import tempfile
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(os.path.dirname(HERE), "terminal-io.py")


def load(home):
    os.environ["HOME"] = home
    os.environ["XDG_CONFIG_HOME"] = os.path.join(home, ".config")
    os.environ["XDG_DATA_HOME"] = os.path.join(home, ".local", "share")
    os.environ["NYXUS_TERM_NO_RELOAD"] = "1"
    os.environ["NYXUS_TERM_NO_VALIDATE"] = "1"
    spec = importlib.util.spec_from_file_location("terminal_io", SRC)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


class T(unittest.TestCase):
    def setUp(self):
        self.d = tempfile.TemporaryDirectory()
        self.m = load(self.d.name)

    def tearDown(self):
        self.d.cleanup()

    def test_defaults_render(self):
        t = self.m.render_user_conf({})
        self.assertIn("font-family = JetBrains Mono Nerd Font", t)
        self.assertIn("font-size = 12", t)
        self.assertIn("background-opacity = 0.88\n", t)
        self.assertIn("cursor-style = block\n", t)
        self.assertNotIn("shell-integration-features", t)
        self.assertIn("window-padding-x = 16", t)
        self.assertNotIn("cursor-style-blink", t)

    def test_clamp_and_garbage(self):
        s = self.m.normalise({"term_font_size": 900, "term_opacity": "abc", "term_cursor": "evil",
                              "term_font": "A\nB\nconfig-file = /etc/x", "term_confirm_close": "yes"})
        self.assertEqual(s["term_font_size"], 32)
        self.assertEqual(s["term_opacity"], 88)
        self.assertEqual(s["term_cursor"], "auto")
        self.assertNotIn("\n", s["term_font"])        # one config line: no injected keys
        self.assertTrue(s["term_confirm_close"])

    def test_copy_on_select_values_are_ghostty_words(self):
        for k, want in (("off", "none"), ("primary", "primary"), ("clipboard", "clipboard"), ("both", "both")):
            self.assertIn("copy-on-select = %s\n" % want, self.m.render_user_conf({"term_copy_on_select": k}))

    def test_a_chosen_cursor_is_at_the_prompt_too(self):
        off = "shell-integration-features = no-cursor\n"
        for k in ("block", "bar", "underline", "block_hollow"):
            t = self.m.render_user_conf({"term_cursor": k})
            self.assertIn("cursor-style = %s\n" % k, t)
            self.assertIn(off, t)
        self.assertIn(off, self.m.render_profile_conf(self.m.clean_profile({"name": "C", "cursor": "bar"})))
        self.assertNotIn(off, self.m.render_profile_conf(self.m.clean_profile({"name": "C"})))

    def test_opacity_nobody_chose_is_the_one_of_the_base_config(self):
        d = os.path.join(self.d.name, ".config", "ghostty")
        os.makedirs(d)
        for text, want in (("background-opacity         = 1.0\n", 100), ("# background-opacity = 0.5\n", 100),
                           ("background-opacity = 0.88\n", 88), ("background-opacity = 0.1\n", 30)):
            with open(os.path.join(d, "config"), "w") as f:
                f.write(text)
            self.assertEqual(self.m.normalise({})["term_opacity"], want, text)
            self.assertEqual(self.m.normalise({"term_opacity": 70})["term_opacity"], 70)     # a choice always wins

    def test_opacity_values(self):
        self.assertEqual(self.m._opacity(100), "1")
        self.assertEqual(self.m._opacity(85), "0.85")
        self.assertEqual(self.m._opacity(30), "0.3")

    def test_apply_writes_conf(self):
        r = self.m.apply_settings({"term_font_size": 15, "term_tab_bar": "always", "term_cursor_blink": "off"})
        t = open(r["conf"]).read()
        self.assertIn("font-size = 15", t)
        self.assertIn("window-show-tab-bar = always", t)
        self.assertIn("cursor-style-blink = false", t)

    def test_profile_roundtrip_and_files(self):
        p, _ = self.m.profile_save({"name": "Server Room", "size": 14, "opacity": 90, "accent": "copper",
                                 "command": "ssh box", "cwd": "~/work"})
        self.assertEqual(p["id"], "server-room")
        conf = open(self.m.conf_path("server-room")).read()
        self.assertIn("font-size = 14", conf)
        self.assertIn("background-opacity = 0.9", conf)
        self.assertIn("cursor-color = #9D3A6F", conf)      # saved as copper before 2.0: wine now (T-0209)
        self.assertIn("command = ssh box", conf)
        self.assertIn("title = Server Room", conf)
        dt = os.path.join(self.m.APPS, "nyxus-terminal-server-room.desktop")
        self.assertIn("Exec=nyxus-terminal --profile server-room", open(dt).read())
        self.assertEqual(self.m.launch_args("server-room")[0], "--gtk-single-instance=false")

    def test_desktop_entry_failure_does_not_lose_the_profile(self):
        os.makedirs(self.m.TDIR)
        os.makedirs(os.path.dirname(self.m.APPS), exist_ok=True)
        open(self.m.APPS, "w").close()          # a FILE where the applications directory should be
        p, warn = self.m.profile_save({"name": "Solo"})
        self.assertIn("Start entry", warn)
        self.assertEqual([q["id"] for q in self.m.load_profiles()], ["solo"])
        self.assertTrue(os.path.isfile(self.m.conf_path("solo")))

    def test_default_profile_is_builtin(self):
        self.assertEqual(self.m.launch_args("default"), [])
        with self.assertRaises(ValueError):
            self.m.profile_save({"name": "Default"})
        with self.assertRaises(ValueError):
            self.m.profile_save({"name": ""})
        with self.assertRaises(ValueError):
            self.m.conf_path("nope")

    def test_delete_only_ours(self):
        self.m.profile_save({"name": "One"})
        foreign = os.path.join(self.m.APPS, "nyxus-terminal-foreign.desktop")
        open(foreign, "w").write("[Desktop Entry]\nName=not ours\n")
        keep = os.path.join(self.m.PROFILE_DIR, "one.conf")
        self.assertTrue(os.path.exists(keep))
        self.m.profile_delete("one")
        self.assertTrue(os.path.exists(keep))        # a running terminal still has it on its command line
        self.assertFalse(os.path.exists(os.path.join(self.m.APPS, "nyxus-terminal-one.desktop")))
        self.assertTrue(os.path.exists(foreign))
        self.assertEqual(self.m.load_profiles(), [])

    def test_limit_twelve(self):
        for i in range(12):
            self.m.profile_save({"name": "P%d" % i})
        with self.assertRaises(ValueError):
            self.m.profile_save({"name": "P99"})
        self.m.profile_save({"name": "P3", "size": 20})           # an update still works

    def test_default_profile_rides_on_user_conf(self):
        self.m.profile_save({"name": "Big", "size": 20, "command": "fish"})
        t = open(self.m.apply_settings({"term_default_profile": "big"})["conf"]).read()
        self.assertIn("font-size = 20", t.split("GENERATED profile")[1])
        self.assertNotIn("title =", t)
        t2 = open(self.m.apply_settings({"term_default_profile": "gone"})["conf"]).read()
        self.assertNotIn("command = fish", t2)

    def test_read_settings_file(self):
        os.makedirs(self.m.NX)
        json.dump({"term_font_size": 18, "other": 1}, open(self.m.SETTINGS, "w"))
        self.assertEqual(self.m.read_settings()["term_font_size"], 18)

    def test_corrupt_profiles_ignored(self):
        os.makedirs(self.m.TDIR)
        open(self.m.PROFILES_JSON, "w").write("{not json")
        self.assertEqual(self.m.load_profiles(), [])


    def test_font_choice_replaces_the_list(self):
        """ghostty font-family is a list: the empty value must come right before the chosen font."""
        t = self.m.render_user_conf({"term_font": "DejaVu Sans Mono"})
        self.assertIn('font-family = ""\nfont-family = DejaVu Sans Mono\n', t)
        p, _ = self.m.profile_save({"name": "Mono", "font": "Liberation Mono"})
        conf = open(self.m.conf_path("mono")).read()
        self.assertIn('font-family = ""\nfont-family = Liberation Mono\n', conf)
        self.assertNotIn('font-family = ""', self.m.render_profile_conf(self.m.clean_profile({"name": "NoFont"})))

    def test_colours_of_before_2_0(self):
        """An old name is read as today's colour. It is no loss: the next save sets no copy aside and tells nobody."""
        told = []
        self.m._safe.tell = lambda *a: told.append(a)
        os.makedirs(os.path.dirname(self.m.PROFILES_JSON), exist_ok=True)
        old = [dict(self.m.clean_profile({"name": n}), accent=n) for n in ("ice", "copper", "violet", "green")]
        with open(self.m.PROFILES_JSON, "w") as f:
            json.dump(old, f)
        want = ["white", "wine", "wine", "green"]
        self.assertEqual([p["accent"] for p in self.m.load_profiles()], want)
        before = set(os.listdir(os.path.dirname(self.m.PROFILES_JSON)))
        self.assertEqual([p["accent"] for p in self.m.load_profiles(change=True)], want)
        self.assertEqual((told, set(os.listdir(os.path.dirname(self.m.PROFILES_JSON))) - before), ([], set()))
        os.makedirs(self.m.PROFILE_DIR, exist_ok=True)
        with open(os.path.join(self.m.PROFILE_DIR, "copper.conf"), "w") as f:
            f.write("cursor-color = #D96B3C\n")                     # the file 1.0 wrote for it
        with open(self.m.launch_args("copper")[1].split("=", 1)[1]) as f:
            self.assertIn("cursor-color = #9D3A6F\n", f.read())
        for bad in ("pink", 7, None, ["ice"], {}):
            self.assertEqual(self.m.clean_profile({"name": "B", "accent": bad})["accent"], "")

    def test_wine_selection_is_the_theme_token(self):
        conf = self.m.render_profile_conf(self.m.clean_profile({"name": "C", "accent": "wine"}))
        self.assertIn("selection-background = #701848\n", conf)
        conf = self.m.render_profile_conf(self.m.clean_profile({"name": "I", "accent": "ice"}))
        self.assertNotIn("selection-background", conf)

    def test_unchanged_apply_leaves_file_and_terminals_alone(self):
        r1 = self.m.apply_settings({"term_font_size": 14})
        st = os.stat(r1["conf"])
        r2 = self.m.apply_settings({"term_font_size": 14})
        self.assertTrue(r1["changed"])
        self.assertFalse(r2["changed"])
        self.assertEqual(r2["reloaded"], 0)
        self.assertEqual(os.stat(r2["conf"]).st_ino, st.st_ino)       # not rewritten
        self.assertTrue(self.m.apply_settings({"term_font_size": 15})["changed"])

    def test_ghostty_show_config_uses_only_the_chosen_font(self):
        """Ask ghostty itself (when installed): with a base config naming another font, the chosen
        font is the ONLY font-family left."""
        import shutil
        import subprocess
        gh = shutil.which("ghostty")
        if not gh:
            self.skipTest("ghostty not installed")
        gdir = os.path.join(self.d.name, ".config", "ghostty")
        os.makedirs(gdir, exist_ok=True)
        r = self.m.apply_settings({"term_font": "DejaVu Sans Mono"})
        with open(os.path.join(gdir, "config"), "w") as f:
            f.write("font-family = JetBrains Mono Nerd Font\nconfig-file = ?%s\n" % r["conf"])
        stub = os.path.join(self.d.name, "stub")           # sealed PATH: ghostty only
        os.makedirs(stub)
        os.symlink(gh, os.path.join(stub, "ghostty"))
        env = {"HOME": self.d.name, "XDG_CONFIG_HOME": os.path.join(self.d.name, ".config"), "PATH": stub}
        out = subprocess.run([gh, "+show-config"], env=env, capture_output=True, text=True, timeout=30).stdout
        fams = [l for l in out.splitlines() if l.startswith("font-family = ")]
        self.assertEqual(fams, ["font-family = DejaVu Sans Mono"], out[:400])

if __name__ == "__main__":
    unittest.main()
