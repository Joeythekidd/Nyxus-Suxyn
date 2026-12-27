#!/usr/bin/env python3
"""test_p1_a11y1.py: P1-A11y1 (T-0019), the accessibility wiring fixes.

  1. SetPageAccess: one commit runs EVERY applier it names (Reset clears many keys in one commit; the old loop
     returned at the first match, so a reset re-ran mono audio and never told GTK apps or the colour filter).
     The reset list covers every key a control on the page writes.
  2. SidePanel: the flyout's High contrast / Reduce motion also write gsettings, and the on-screen keyboard
     row is a real on/off switch.
  3. Colour vision at sign-in: see tests/test-p1-a11y1.sh, which runs bin/nyxus-session-start itself.
  4. Orca metadata: AppWindow's title-bar buttons are named, focusable Buttons with a press action, and the
     flyout's sliders are named for what they control (it read "vol-mid" and "bright").

The JavaScript bits (appliersFor, chromeKey, the slider names) are cut out of the QML and RUN under node,
so the test checks behaviour, not spelling. Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_p1_a11y1.py
"""
import json
import os
import re
import shutil
import subprocess
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
QS = os.path.join(ROOT, "quickshell")


def read(name):
    with open(os.path.join(QS, name), encoding="utf-8") as f:
        return f.read()


def block(src, start):
    """The text from `start` to its matching close brace (start must contain the opening brace)."""
    i = src.index(start)
    j = src.index("{", i)
    depth = 0
    for k in range(j, len(src)):
        c = src[k]
        if c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                return src[i:k + 1]
    raise AssertionError("unbalanced block at " + start)


NODE = shutil.which("node")


def run_js(code):
    p = subprocess.run([NODE, "-e", code], capture_output=True, text=True, timeout=30)
    if p.returncode != 0:
        raise AssertionError("node failed:\n" + p.stderr)
    return json.loads(p.stdout)


class ResetAppliesEverything(unittest.TestCase):
    src = read("SetPageAccess.qml")

    def test_handler_has_no_early_return(self):
        h = block(self.src, "function onCommitted(keys)")
        self.assertNotIn("return", h, "onCommitted must not stop at the first matching key")
        self.assertIn("page.appliersFor(keys)", h)
        for call in ("page.applyApps()", "monoApply.running = true", "page.applyColourVision()"):
            self.assertIn(call, h)

    @unittest.skipUnless(NODE, "node not installed")
    def test_appliers_for_a_reset_commit(self):
        fn = block(self.src, "function appliersFor(keys)")
        reset = re.search(r"SetResetRow\s*\{.*?keys:\s*(\[.*?\])", self.src, re.S).group(1)
        out = run_js(fn + "\nconsole.log(JSON.stringify(["
                     + "appliersFor(" + reset + "),"
                     + "appliersFor(['mono_audio']),"
                     + "appliersFor(['colour_vision_severity']),"
                     + "appliersFor(['font_scale','sticky_keys']),"
                     + "appliersFor([]), appliersFor(null)]))")
        self.assertEqual(out[0], {"apps": True, "mono": True, "colour": True}, "a reset must run all three")
        self.assertEqual(out[1], {"apps": False, "mono": True, "colour": False})
        self.assertEqual(out[2], {"apps": False, "mono": False, "colour": True})
        self.assertEqual(out[3], {"apps": True, "mono": False, "colour": False})
        self.assertEqual(out[4], {"apps": False, "mono": False, "colour": False})
        self.assertEqual(out[5], {"apps": False, "mono": False, "colour": False})

    def test_reset_list_covers_every_control_key(self):
        reset = set(json.loads(re.search(r"SetResetRow\s*\{.*?keys:\s*(\[.*?\])", self.src, re.S).group(1)))
        controls = set(re.findall(r'\bkey:\s*"([a-z_]+)"', self.src))
        self.assertTrue(controls, "no keyed controls found")
        self.assertEqual(controls - reset, set(), "a control on the page is not reset by Reset")
        self.assertEqual(reset - controls, set(), "Reset names a key no control on the page writes")
        self.assertIn("reduced_transparency", reset)

    def test_colour_commit_before_first_probe_is_held(self):
        fn = block(self.src, "function applyColourVision()")
        self.assertRegex(fn, r"if \(!page\.probed\)\s*\{\s*page\.colourAfterProbe = true;\s*return;")
        # T-0244: the probe's answer comes through Reading.answered (an old or a late one is not used), no longer straight
        # from the collector; what is asked of the handler is the same
        probe = block(self.src, "onAnswered: function (code, text) {\n            var lines")
        self.assertIn("page.colourAfterProbe", probe)
        self.assertLess(probe.index("page.probed = true"), probe.index("page.applyColourVision()"))


class FlyoutReachesApps(unittest.TestCase):
    src = read("SidePanel.qml")

    def test_switches_write_gsettings(self):
        hc = block(self.src, "function setHighContrast(on)")
        rm = block(self.src, "function setReducedMotion(on)")
        self.assertIn('SettingsStore.setValue("high_contrast", on)', hc)
        self.assertIn('"org.gnome.desktop.a11y.interface", "high-contrast", on ? "true" : "false"', hc)
        self.assertIn('SettingsStore.setValue("reduced_motion", on)', rm)
        # reduce motion ON = animations OFF
        self.assertIn('"org.gnome.desktop.interface", "enable-animations", on ? "false" : "true"', rm)
        menu = block(self.src, "function showAccessMenu()")
        self.assertIn("root.setHighContrast(!hc)", menu)
        self.assertIn("root.setReducedMotion(!rm)", menu)
        self.assertNotIn('SettingsStore.setValue("high_contrast"', menu, "the menu must go through the setter")

    def test_gsettings_call_shape(self):
        fn = block(self.src, "function a11yToApps(schema, key, value)")
        # sh -c SCRIPT $0 $1 $2 $3: the "sh" placeholder keeps schema in $1
        self.assertRegex(fn, r"""'command -v gsettings >/dev/null 2>&1 \|\| exit 0; exec gsettings set "\$1" "\$2" "\$3"',\s*"sh", schema, key, value\]""")

    @unittest.skipUnless(shutil.which("sh"), "no sh")
    def test_gsettings_script_runs_with_a_stub(self):
        import tempfile
        fn = block(self.src, "function a11yToApps(schema, key, value)")
        script = re.search(r"'(command -v gsettings[^']*)'", fn).group(1)
        with tempfile.TemporaryDirectory() as d:
            log = os.path.join(d, "log")
            stub = os.path.join(d, "gsettings")
            with open(stub, "w") as f:
                f.write('#!/bin/sh\nprintf "%s|" "$@" >> "' + log + '"\n')
            os.chmod(stub, 0o755)
            env = dict(os.environ, PATH=d + ":/usr/bin:/bin")
            subprocess.run(["sh", "-c", script, "sh", "org.gnome.desktop.a11y.interface", "high-contrast", "true"],
                           env=env, check=True, timeout=10)
            with open(log) as f:
                self.assertEqual(f.read(), "set|org.gnome.desktop.a11y.interface|high-contrast|true|")
            # no gsettings at all: a clean no-op, exit 0
            env2 = dict(os.environ, PATH=os.path.join(d, "empty"))
            r = subprocess.run(["/bin/sh", "-c", script, "sh", "a", "b", "c"], env=env2, timeout=10)
            self.assertEqual(r.returncode, 0)

    def test_osk_is_a_real_switch(self):
        menu = block(self.src, "function showAccessMenu()")
        self.assertIn("if (root.oskHere)", menu, "no keyboard row on a machine without squeekboard")
        self.assertIn('qsTr("On-screen keyboard: on")', menu)
        self.assertIn("root.setOsk(!osk)", menu)
        osk = block(self.src, "function setOsk(on)")
        self.assertIn("pkill -x squeekboard", osk)
        self.assertIn("setsid -f squeekboard", osk)
        self.assertIn("[ $? -le 1 ]", osk, "pkill 1 (nothing running) is not a failure")
        opener = block(self.src, "function openAccessMenu()")
        self.assertIn("accessProbe.running = true", opener)


@unittest.skipUnless(NODE, "node not installed")
class OrcaNames(unittest.TestCase):
    def test_slider_names(self):
        src = read("FlyCard.qml")
        sl = block(src, "component SliderLine: Item")
        kind = re.search(r"readonly property string kind: (.*?)\n\s*readonly property string label", sl, re.S).group(1)
        label = re.search(r"readonly property string label: (.*?)\n", sl).group(1)
        js = ("function qsTr(s){var o={s:s,toString:function(){return this.s;}};"
              "o.arg=function(a){return qsTr(this.s.replace(/%\\d/, String(a)));};return o;}\n"
              "function name(icon, who){ var sl={icon:icon, who:who||''}; sl.kind=String(" + kind + "); "
              "return String(" + label + "); }\n"
              "console.log(JSON.stringify(['vol-mid','vol-low','vol-high','vol-muted','bright','sun','mic','sound']"
              ".map(function(i){return name(i);}).concat([name('vol-mid','Firefox')])))")
        out = run_js(js)
        self.assertEqual(out[:8], ["Volume", "Volume", "Volume", "Volume", "Brightness", "Brightness", "Microphone", "Volume"])
        self.assertEqual(out[8], "Volume for Firefox")
        for raw in ("vol-mid", "bright"):
            self.assertNotIn(raw, out)

    def test_mute_glyph_and_header_buttons(self):
        src = read("FlyCard.qml")
        sl = block(src, "component SliderLine: Item")
        self.assertIn("activeFocusOnTab: sl.iconTaps", sl)
        self.assertIn("Accessible.ignored: !sl.iconTaps", sl)
        self.assertIn('qsTr("Unmute %1").arg(sl.who)', sl)
        self.assertIn("who: Sys.streamLabel(ap.modelData)", src)
        pw = block(src, "SmoothRect { id: pw;")
        for want in ("Accessible.role: Accessible.Button", 'Accessible.name: qsTr("Power")',
                     "Accessible.onPressAction", "Keys.onEnterPressed"):
            self.assertIn(want, pw)
        who = block(src, "Item {\n            id: who")
        for want in ("activeFocusOnTab: true", "Accessible.role: Accessible.Button", "Accessible.onPressAction: who.open()",
                     "FocusRing"):
            self.assertIn(want, who)


class WindowChrome(unittest.TestCase):
    src = read("AppWindow.qml")

    def test_every_title_button_is_a_named_button(self):
        for bid, name in (("helpBtn", 'qsTr("Help")'), ("minBtn", 'qsTr("Minimise")'),
                          ("maxBtn", 'win.maximised ? qsTr("Restore") : qsTr("Maximise")'), ("closeBtn", 'qsTr("Close")')):
            b = block(self.src, "Item {\n                    id: " + bid)
            self.assertIn("Accessible.role: Accessible.Button", b, bid)
            self.assertIn("Accessible.name: " + name, b, bid)
            self.assertIn("Accessible.focusable: true", b, bid)
            self.assertIn("Accessible.onPressAction:", b, bid)
            self.assertIn("activeFocusOnTab:", b, bid)
            self.assertIn("FocusRing { anchors.fill: parent; radius: Theme.r1; active: " + bid + ".activeFocus }", b, bid)
            self.assertIn("Keys.onPressed: function (ev) { win.chromeKey(ev,", b, bid)
        self.assertIn("activeFocusOnTab: helpBtn.visible", self.src, "a hidden Help button must not take Tab")

    @unittest.skipUnless(NODE, "node not installed")
    def test_chrome_keys(self):
        fn = block(self.src, "function chromeKey(ev, act)")
        js = ("var Qt={Key_Space:32,Key_Return:16777220,Key_Enter:16777221,Key_W:87,Key_Q:81,Key_Escape:16777216,"
              "Key_F1:16777264,Key_A:65,ControlModifier:0x04000000};\n"
              "var log=[]; var win={escCloses:true,helpVisible:true,dismiss:function(){log.push('dismiss');},"
              "openHelp:function(){log.push('help');}};\n" + fn + "\n"
              "function k(key,mod){var e={key:key,modifiers:mod||0,accepted:false};"
              "chromeKey(e,function(){log.push('act');});return e.accepted;}\n"
              "var r=[k(Qt.Key_Space),k(Qt.Key_Return),k(Qt.Key_Enter),k(Qt.Key_W,Qt.ControlModifier),"
              "k(Qt.Key_Escape),k(Qt.Key_F1),k(Qt.Key_A),k(Qt.Key_W)];\n"
              "win.escCloses=false; r.push(k(Qt.Key_Escape));\n"
              "console.log(JSON.stringify({r:r,log:log}));")
        out = run_js(js)
        self.assertEqual(out["r"], [True, True, True, True, True, True, False, False, False])
        self.assertEqual(out["log"], ["act", "act", "act", "dismiss", "dismiss", "help"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
