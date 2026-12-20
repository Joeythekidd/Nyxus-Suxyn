# Writing a Nyxus app

How a first-party app is put together, using **Weather**
(`quickshell/Weather.qml` + `quickshell/weather-io.py`) as the worked example.
Read `docs/design/NYXUS-DESIGN-GUIDE.md` first: it is the rulebook for how the
app must look and behave. This page is the plumbing.

## 1. The five parts of an app

| Part | Weather's file | Job |
|---|---|---|
| The window | `quickshell/Weather.qml` | An `AppWindow` filled with the app's UI |
| A helper | `quickshell/weather-io.py` | Does the slow or privileged work (network, files, parsing) and answers in JSON |
| A switch | `Bus.weatherOpen` in `quickshell/Bus.qml` | The single flag that says "this app is open" |
| IPC | `IpcHandler { target: "weather" }` inside `Weather.qml` | Lets scripts and tests drive the app |
| Registration | `qmldir`, `shell.qml`, `SettingsCatalog.qml` | Makes the type known, instantiates it, gives it a Settings page |

## 2. The window: `AppWindow` and the kit

```qml
import Quickshell
import Quickshell.Io
import QtQuick
import "./appkit"
import QtQuick.Layouts

AppWindow {
    id: win

    titleText: qsTr("Weather")
    iconName: "nyxus-weather"          // also picks the Help page and the remembered window size
    subtitleText: qsTr("Search for a city")
    open: Bus.weatherOpen               // the window is visible when this is true
    onDismissed: Bus.weatherOpen = false
    implicitWidth: 1020
    implicitHeight: 780
    minimumSize: Qt.size(820, 600)      // the smallest size at which every control still fits

    // ... your UI goes here as the default content
}
```

What `AppWindow` gives you for free (do not rebuild any of it): the glass
floor and chrome; minimise, maximise, close; a "?" button and F1 that open
Help at `helpSlug` (default derived from `iconName`; set `helpSlug: ""` to
hide it); double-click the header to maximise; right-click the header for the
window menu; snap layouts; Esc-to-close for viewers; remembered size per app
in `~/.config/nyxus/winsize-<key>.json` (`sizeKey`, default the icon name).

Choices that are yours:

- **Document or working app?** If Esc inside the app means "cancel this field,
  deselect, close a sheet", the window must not close on a stray Esc. Set
  `escCloses: false`, or add the icon name to `escKeeps` in `AppWindow.qml`
  (Notes, Files, Calendar and Reader are there already).
- **Navigation:** use `AppRail` with `AppNav` entries for a left rail (Weather
  has Places, Add a place, Units), `AppSeg` for "pick one" toolbars, `AppBar`
  for a toolbar.
- **Content:** build rows and sections from the `Set*` controls
  (`SetRow`, `SetCard`, `SetSwitch`, `SetChoice`, `SetSlider`, `SetField`,
  `SetButton`, `SetChip`, `SetEmpty`, `SetBanner`).
- **Questions:** an `AskSheet` (in `quickshell/appkit/`) for any
  confirmation; mark the destructive choice `danger: true` so it asks twice.
- **Menus:** a `MenuCard` for context menus (build the entries with
  `MenuModel.js`).
- **Tooltips:** a `KitTip` in every icon-only button.
- **Colours, sizes, durations:** only from `Theme` (see the design guide).

### The empty/error/loading trio

Each page has all three; `SetEmpty` and `SetBanner` are the building blocks:

```qml
SetEmpty {
    visible: !win.hasPlace
    icon: "search"
    title: qsTr("No places yet")
    text: qsTr("Search for a city to see its forecast.")
}
```

## 3. The helper: the `*-io.py` pattern

QML is for UI. Anything that touches the network, parses files, runs several
tools or takes more than a few milliseconds goes in a Python helper next to
the QML, named `<app>-io.py` (`weather-io.py`, `clip-io.py`, `calendar-io.py`,
`archive-io.py`, `clock-io.py`, `brain-io.py`, `arcade-io.py`, ...).

The contract:

- **One command per invocation:** `python3 weather-io.py <op> [args...]`. The
  module docstring lists every op and what it prints.
- **One JSON line on stdout** per answer (`{"ok": true, ...}` or
  `{"ok": false, "error": "plain words"}`). Never print a traceback for an
  expected failure; the QML will show the `error` text.
- **Exit code 0** on a handled result, even if `ok` is false; non-zero only
  for a crash.
- **No state in the process.** Persist in the app's own files
  (`~/.config/nyxus/<app>.json`, `~/.cache/nyxus/`, `~/.local/state/nyxus/`)
  and read them back on the next call. Weather caches every forecast per
  place and unit, so the window opens at once and works offline.
- **Safe by default:** never overwrite a user file without a new name or a
  confirmation (Clipboard's `save` writes a new file and never overwrites);
  destructive ops are separate, named ops that the QML only calls after an
  `AskSheet`.
- **Standard library first.** If you import a module, it must exist on a
  stock install (not only in a developer's `/opt/nyxus`); `check-deps.py`
  flags helpers that import a developer-only module.
- Resolve the helper path from the QML file, never hard-code it:
  `Quickshell.shellPath("weather-io.py")`, or
  `decodeURIComponent(String(Qt.resolvedUrl("clip-io.py")).replace(/^file:\/\//, ""))`.

Calling it from QML with a `Process`:

```qml
Process {
    id: wxProc
    running: false
    command: ["python3", win.io(), "deepshow"]
    stdout: StdioCollector {
        onStreamFinished: {
            try { win.wx = JSON.parse(String(this.text).trim().split("\n").pop()); }
            catch (e) { win.wx = ({ ok: false, error: qsTr("Weather could not be read") }); }
        }
    }
}
```

Rules for processes:

- Parse defensively (`try/catch`, take the last line); a helper that fails
  must never leave the window blank.
- Run one helper call at a time per queue if order matters (Clipboard
  queues them: output **and** exit before the next).
- If the result is announced to the user, use `Run.cmd(argv, onOk, onFail)`
  instead of a bare `Process`/`execDetached` so a missing tool or failure is
  reported truthfully (the design guide, 4.7).
- Any third-party command you spawn must be listed in
  `iso-builder/required-commands.txt` (see `PACKAGING.md`).

## 4. The open flag and IPC

An in-shell app is **always instantiated**; opening it only flips its `open`
flag, which costs nothing while hidden.

1. `quickshell/Bus.qml` gets the flag and helpers:

   ```qml
   property bool weatherOpen: false
   function openWeather()   { weatherOpen = true; }
   function toggleWeather() { weatherOpen = !weatherOpen; }
   ```

2. `quickshell/shell.qml` instantiates it (`Weather {}`) and, in the
   `nyxus` IpcHandler, exposes `function weather(): string { Bus.openWeather(); return "weather"; }`.

3. The app declares its own handler. Keep the conventional set
   (`ready`, `engage`, `dismiss`, `state`) and add whatever tests need:

   ```qml
   IpcHandler {
       target: "weather"
       function ready(): string { return "ready"; }
       function engage(): string { Bus.weatherOpen = true; return "weather"; }
       function dismiss(): string { Bus.weatherOpen = false; return "hidden"; }
       function refresh(): string { win.refresh(); return "refreshing"; }
       function state(): string {
           return JSON.stringify({ open: win.visible, place: win.where, view: win.view });
       }
   }
   ```

   `state()` returning a JSON snapshot is what makes the app testable in the
   fence: a test can drive the UI and then read what the app thinks is true.

4. A launcher in `bin/` (`nyxus-<app>`) calls `qs ipc call <app> engage` and,
   if that prints `Target not found.`, falls back to `qs ipc call nyxus <app>`
   (see `bin/nyxus-calculator`).

Add the handler to the table with `python3 -I scripts/gen-ipc-doc.py
quickshell > docs/dev/IPC.md`.

### The pitfall: functions inside `IpcHandler`

> A function defined **only inside** an `IpcHandler { }` belongs to that
> handler object and is invisible to the rest of the file.

This fails at runtime, and the fence cannot show it, because the code path
(a `Connections`, a `Timer`, another handler) is not exercised:

```qml
IpcHandler {
    target: "weather"
    function refresh(): string { fetchAll(); return "ok"; }   // calls the helper below
    function fetchAll() { ... }                               // WRONG: lives here only
}
Timer { onTriggered: ipc.fetchAll() }                         // "ipc.fetchAll is not a function"
```

Define shared logic at the **component root** (`function fetchAll()` on
`win`) and make the handler a thin call into it, as `Weather.qml` does
(`win.refresh()`, `win.setView(v)`, `win.activate(name)`).
`scripts/check_qml.py`, which `scripts/check-all.sh` runs, finds this.

## 5. Settings: `Prefs`, `SettingsStore`, `SettingsSchema`

- **Read** a setting through `Prefs` (read-only, a typed property per key,
  e.g. `Prefs.reducedMotion`, `Prefs.uiFontSize`). Add a property there when
  the shell needs a new key.
- **Write** only through `SettingsStore`
  (`quickshell/SettingsStore.qml`), the one writer of
  `~/.config/nyxus/settings.json`. It reads the whole file as text, changes
  one key and writes the whole document back, so a key it has never heard of
  survives every save:

  ```qml
  SettingsStore.setValue("clock_24h", !Prefs.clock24h);
  SettingsStore.setValues({ key_a: a, key_b: b });   // several keys, one write
  var v = SettingsStore.value("disk_snooze", {});
  SettingsStore.clearValue("some_key");
  ```

  Never write `settings.json` yourself, and never use a `JsonAdapter` write
  for it (it would drop unknown keys). Controls can bind straight to a key:
  `SetSwitch { key: "clock_24h"; defaultValue: false }`.
- **Schema:** `quickshell/SettingsSchema.js` carries `schema_version`, the
  migrations and the per-key rules (a value outside a rule is dropped, not
  rewritten). If you add a key with a limited set of legal values, add a rule
  there (a table between the two marker comments; no comments inside it).
  The file header says a python twin, `scripts/gen-settings-schema.py`,
  must be changed in the same commit; that script is not present in this
  tree, so check the header and the maintainer before changing a rule kind.
  Do not edit old migrations; append a new one.
- **Per-app files:** state that belongs only to the app (places, history,
  pins) lives in the app's own file, written by its helper, not in
  `settings.json`.
- **A Settings page for the app:** if the user would reasonably tune
  something, add a page. A page is `SetPage<Name>.qml` built from `SetCard` /
  `SetRow` and the `Set*` controls; add it to `qmldir`
  (`SetPageWeather 1.0 SetPageWeather.qml`) and to the list in
  `quickshell/SettingsCatalog.qml`:

  ```qml
  { key: "app-weather", title: qsTr("Weather"),
    blurb: qsTr("Units, location and the live sky"),
    cat: "apps", module: 6, page: "SetPageWeather.qml",
    group: "Nyxus apps",
    keywords: "weather,fahrenheit,celsius,units,forecast" },
```

  `keywords` feeds Settings search. The page key never changes once shipped:
  deep links and stored state depend on it.

## 6. Registering the app

1. **`quickshell/qmldir`:** add `Weather       1.0 Weather.qml`. A type that
   is used from another directory but not in `qmldir` loads as
   "X is not a type"; `scripts/check_qml.py` checks this. Singletons are
   declared `singleton Run 1.0 Run.qml` and must start with `pragma Singleton`.
2. **`quickshell/shell.qml`:** instantiate `Weather {}` with the other apps
   and add the `nyxus` IPC function.
3. **`quickshell/Bus.qml`:** the open flag and helpers.
4. **Launcher:** `bin/nyxus-<app>`; and the app's entry in the launcher /
   Start (follow an existing app).
5. **Help:** a Help page for the app and an entry in `helpSlugFor` in
   `AppWindow.qml` so F1 lands on it.
6. **i18n:** wrap strings in `qsTr`; new strings flow into
   `quickshell/i18n/nyxus-shell.pot`.
7. **Settings:** the page above, if the app has tunable behaviour.
8. **Dependencies:** `iso-builder/required-commands.txt` for any new command.
9. **Reload:** a new type needs a full shell restart (`nyxus-shell-restart`),
   not just a file save. Test it by cold-loading in the fence.

## 7. Acceptance: when is the app done?

Work through the checklist at the end of the design guide. In short:
layered look and tokens only; every state designed; keyboard, right-click,
drag-and-drop and undo where a person would try them; destructive actions
ask first; messages are real results; names and tooltips; `qsTr` and `%n`;
reduce motion and high contrast respected; fully featured, not minimal; then
`scripts/check-all.sh`, a cold load, and the interactions **proven by use**
in the fence (not by reading the code).
