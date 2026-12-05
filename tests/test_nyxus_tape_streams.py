"""ls-tape-no-ui-sounds: the tape taps the PLAYER's own stream and never a UI-sound stream."""
import importlib.machinery, importlib.util, pathlib, unittest

SRC = pathlib.Path(__file__).resolve().parent.parent / "bin" / "nyxus-tape"
spec = importlib.util.spec_from_loader("nyxus_tape", importlib.machinery.SourceFileLoader("nyxus_tape", str(SRC)))
tape = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tape)


def block(idx, app, name, role="", sink=7):
    r = '\n\t\tmedia.role = "%s"' % role if role else ""
    return ('%d\n\tSink: %d\n\tVolume: front-left: 65536 / 100%% / 0.00 dB\n\tProperties:\n'
            '\t\tapplication.name = "%s"\n\t\tmedia.name = "%s"%s\n' % (idx, sink, app, name, r))


class T(unittest.TestCase):
    def test_ui_streams_detected(self):
        for b in (block(1, "pw-play", "/usr/share/sounds/nyxus/stereo/volume.wav"),
                  block(2, "paplay", "volume.oga"),
                  block(7, "mpv", "/usr/share/sounds/x.wav"),
                  block(8, "mpv", "/data/u/.local/share/sounds/x.oga"),
                  block(3, "nyxus-sound", "x"),
                  block(4, "quickshell", "x"),
                  block(5, "Anything", "x", role="event"),
                  block(6, "Anything", "audio-volume-change")):
            self.assertTrue(tape.is_ui_stream(b), b)

    def test_player_not_ui(self):
        for b in (block(1, "Firefox", "Playback"), block(2, "Chromium", "Audio Stream", role="music"),
                  block(3, "mpv", "Some Song"),
                  block(4, "mpv", "song.ogg"), block(5, "mpv", "/srv/music/a/track.wav"),
                  block(6, "Lollypop", "x.oga"), block(7, "mpv", "/srv/Sounds/mix/a.ogg")):
            self.assertFalse(tape.is_ui_stream(b), b)

    def test_player_chosen_while_ui_sounds_play(self):
        # a UI tick, then the song, then another tick: only the song's index may be tapped
        bl = [block(11, "pw-play", "/usr/share/sounds/nyxus/stereo/volume.wav"),
              block(12, "Firefox", "Playback"),
              block(13, "paplay", "toggle.wav")]
        tape.run = lambda cmd, timeout=5.0: "7\talsa_output.test\tx\n"
        self.assertEqual(tape.player_stream(bl)[0], "12")
        self.assertEqual(tape.player_stream([bl[0], bl[2]])[0], "")   # only UI sounds: capture nothing


if __name__ == "__main__":
    unittest.main()
