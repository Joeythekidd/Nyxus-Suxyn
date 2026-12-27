#!/usr/bin/env python3
"""T-0178: what a new user sees on the first day.

* Settings Home said "Not connected" on a computer on a cable: SetLive.qml asked for a kind of link ("ethernet") that the
  probe never says. The words the probe can say are read from vitals-io.py here, and every screen may ask only for those.
* The quick panel's Wi-Fi tile said the same on a computer that has no Wi-Fi and is on a cable.
* `nyxus-shader restore` runs at every sign-in and put up a notice "filters off" for people who never used a filter.

The filter tool is the real one, with a throw-away home and stand-ins for hyprctl and notify-send.
"""
import pathlib, re, stat, subprocess, tempfile, unittest

REPO = pathlib.Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"


class FirstStart(unittest.TestCase):
    def test_every_screen_asks_for_a_kind_of_link_the_probe_can_say(self):
        said = re.search(r'k = "(\w+)" if os\.path\.isdir\(d \+ "/wireless"\) else "(\w+)"', (QS / "vitals-io.py").read_text())
        self.assertIsNotNone(said, "the probe's line has changed: read it again")
        asked = {}
        for f in sorted(QS.glob("*.qml")):
            for word in re.findall(r'\.netKind\s*[!=]==?\s*"(\w+)"', f.read_text(encoding="utf-8")):
                asked.setdefault(word, []).append(f.name)
        self.assertIn("SetLive.qml", asked.get("wired", []))
        self.assertEqual({w: f for w, f in asked.items() if w not in said.groups()}, {})

    def test_the_quick_tile_of_a_computer_without_wifi_on_a_cable(self):
        line = next(x for x in (QS / "FlyCard.qml").read_text(encoding="utf-8").splitlines() if 'case "wifi": return' in x and "qsTr" in x)
        self.assertRegex(line, r'return !Sys\.hasWifi && Sys\.netKind === "wired" && !NetWatch\.portal \? qsTr\("Wired"\) : !Sys\.wifiOn')

    def run_tool(self, saved, *args):
        with tempfile.TemporaryDirectory() as t:
            t = pathlib.Path(t)
            (t / "bin").mkdir()
            for name in ("hyprctl", "notify-send"):
                p = t / "bin" / name
                p.write_text(f'#!/bin/sh\nprintf "%s\\n" "{name} $*" >> "{t}/said"\n')
                p.chmod(p.stat().st_mode | stat.S_IXUSR)
            env = {"HOME": str(t), "PATH": f"{t}/bin:/usr/bin:/bin", "XDG_RUNTIME_DIR": str(t), "XDG_STATE_HOME": str(t / ".local/state"),
                   "XDG_CONFIG_HOME": str(t / ".config"), "LANG": "C.UTF-8"}
            if saved:
                subprocess.run(["bash", str(REPO / "bin/nyxus-shader"), saved], env=env, capture_output=True, text=True, timeout=20, check=True)
                (t / "said").write_text("")
            r = subprocess.run(["bash", str(REPO / "bin/nyxus-shader"), *args], env=env, capture_output=True, text=True, timeout=20)
            self.assertEqual(r.returncode, 0, r.stderr)
            log = (t / "said").read_text() if (t / "said").exists() else ""
            return [x for x in log.splitlines() if x.startswith("notify-send")], [x for x in log.splitlines() if x.startswith("hyprctl")]

    def test_signing_in_without_a_filter_says_nothing(self):
        for saved in ("", "off"):
            notes, done = self.run_tool(saved, "restore")
            self.assertEqual(notes, [], f"saved: {saved!r}")
            self.assertTrue(done, "the screen is still set to no filter")

    def test_switching_it_off_by_hand_still_says_so(self):
        notes, _ = self.run_tool("", "off")
        self.assertEqual(len(notes), 1)
        self.assertIn("filters off", notes[0])


if __name__ == "__main__":
    unittest.main(verbosity=2)
