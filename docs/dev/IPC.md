# IPC reference

The Nyxus shell is one Quickshell (`qs`) process. Everything outside it (key
bindings, `nyxus-*` launchers, helper scripts, tests) talks to it with
`qs ipc call <target> <function> [args...]`.

This page is **generated** from the `IpcHandler` blocks in `quickshell/`:

    python3 -I scripts/gen-ipc-doc.py quickshell > docs/dev/IPC.md

Regenerate it when you add or change a handler (`scripts/check-ipc-doc.py`,
run by `scripts/check-all.sh`, fails while it is stale). Function lists below are
exactly what is declared; the argument names are the QML parameter names and
every argument is passed on the command line as text. Return type `string`
means the call prints that string; `void` prints nothing.

Conventions you will meet (not enforced by the tooling):

- `ready` answers that the app is loaded; `engage` opens or raises it;
  `dismiss` closes it; `state` returns a JSON snapshot for tests and scripts;
  `at(...)` opens at a page, path or section.
- A call to a target that is not loaded prints `Target not found.`. The
  `nyxus-*` launchers use that to fall back to the `nyxus` target
  (for example `qs ipc call calculator engage`, then `qs ipc call nyxus calculator`).
- Quickshell lists everything live: `qs ipc show`.

**Pitfall:** a function defined only inside an `IpcHandler { }` is private to
that handler object. Calling it as `someId.fn()` from the rest of the file
fails at runtime. Put shared logic at the component root and have the handler
call it. `scripts/check_qml.py` (run by `scripts/check-all.sh`) flags this.

Example:

    qs ipc call nyxus launcher
    qs ipc call files at ~/Pictures
    qs ipc call sysmon state

59 targets.

| Target | Defined in | Functions |
|---|---|---|
| `alttab` | `quickshell/shell.qml` | `next()`, `prev()`, `nextApp()`, `prevApp()`, `sticky()`, `nextAt(t:string)`, `prevAt(t:string)`, `nextAppAt(t:string)`, `prevAppAt(t:string)`, `stickyAt(t:string)`, `release()`, `commit()`, `cancel()`, `state()` |
| `apppolicy` | `quickshell/AppPolicy.qml` | `status()`, `squeeze()`, `relax()`, `pass()` |
| `archive` | `quickshell/AppDoors.qml`, `quickshell/Archive.qml` | `ready()`, `engage()`, `at(path:string)`, `dismiss()`, `compress(paths:string)`, `extract(path:string, mode:string)`, `state()`, `click(i:int, mods:string)`, `key(name:string, mods:string)`, `type(text:string)`, `menu(i:int)`, `band(y1:real, y2:real)`, `open(i:int)`, `go(dir:string)`, `sort(key:string)`, `sheetOpen(name:string)`, `cancel()` |
| `autodnd` | `quickshell/Sys.qml` | `check()`, `state()` |
| `away` | `quickshell/AwayWatch.qml` | `state()`, `testAudible(on:bool)` |
| `barseam` | `quickshell/BarSeam.qml` | `nyxSpeak(on:string)`, `nyxVoice(level:string)`, `nyxPreview(seconds:string)`, `nyxState()`, `state()`, `deep()` |
| `btpair` | `quickshell/BtPair.qml` | `state()`, `enable()`, `disable()`, `sheet()` |
| `calculator` | `quickshell/AppDoors.qml`, `quickshell/Calculator.qml` | `ready()`, `engage()`, `dismiss()`, `datestate()`, `graphstate()`, `graphset(it:string)`, `graphview(x:string, y:string, ppu:string)`, `press(k:string)`, `back()`, `copy()`, `paste()`, `reuse(raw:string)`, `refreshRates()`, `ratesNow()`, `cat(id:string)`, `mode(m:string)`, `state()`, `dump()`, `menuitems()`, `menucall(i:string)`, `pastetext(s:string)`, `clear()`, `base(b:string)`, `word(w:string)`, `shift(k:string)`, `flip(i:string)`, `bits(on:string)`, `type(s:string)`, `panel(on:string)`, `tape()`, `useEntry(i:string)`, `editEntry(i:string)` |
| `calendar` | `quickshell/AppDoors.qml`, `quickshell/CalendarApp.qml` | `ready()`, `engage()`, `dismiss()`, `importIcs(path:string)`, `zones()`, `newEvent(title:string)`, `setTitle(t:string)`, `esc()`, `askDelete(title:string)`, `answer(id:string)`, `printstate()`, `state()`, `where()`, `key(name:string, mods:string)`, `wheel(steps:int)`, `dayMenuRows()`, `eventMenuRows(i:int)`, `dblclick()`, `setView(v:string)`, `openExportSheet(scope:string, id:string)`, `openImportSheet(path:string)`, `openSubSheet(id:string)`, `unsubFirst()`, `refreshFirstSub()`, `subState()`, `openCalendarSheet(id:string)`, `openSettings()`, `closeSheets()`, `quick(text:string)`, `quickPreviewOf(text:string)`, `quickState()`, `undo()`, `undoState()`, `syncAlertsNow()`, `alertState()`, `ringing()`, `upcomingList()`, `yearState()`, `openEditor(title:string)`, `calendarsList()` |
| `clipboard` | `quickshell/Clipboard.qml` | `ready()`, `state()`, `filter(k:string)`, `find(q:string)` |
| `clockapp` | `quickshell/AppDoors.qml`, `quickshell/ClockApp.qml` | `ready()`, `engage()`, `dismiss()`, `page(name:string)`, `state()` |
| `condition` | `quickshell/AppDoors.qml`, `quickshell/Condition.qml` | `ready()`, `engage()`, `dismiss()`, `at(page:string)`, `state()` |
| `diskguard` | `quickshell/DiskGuardian.qml` | `inject(pct:string)`, `check()`, `forget()`, `state()` |
| `editor` | `quickshell/AppDoors.qml`, `quickshell/Editor.qml` | `ready()`, `engage()`, `at(path:string)`, `newdoc()`, `dismiss()`, `type(text:string)`, `key(name:string, mods:string)`, `find(q:string)`, `replaceall(q:string, r:string)`, `gotoline(n:string)`, `setpref(k:string, v:string)`, `save()`, `tab(i:int)`, `closetab(i:int)`, `state()`, `text()`, `menu(which:string)`, `answer(id:string)` |
| `files` | `quickshell/AppDoors.qml`, `quickshell/Files.qml` | `ready()`, `engage()`, `at(path:string)`, `tab(path:string)`, `search(q:string)`, `dismiss()`, `pickx(outPath:string, spec:string)`, `pick(outPath:string, startDir:string, multiple:string)`, `printstate()`, `askconnect()`, `connectstate()`, `printpath(p:string)`, `pickcancel(outPath:string)`, `pickstate()`, `state()`, `select(path:string)`, `sheet(kind:string, path:string)`, `menurows(kind:string, path:string)`, `menu(kind:string, path:string)`, `key(name:string, mods:string, text:string)`, `band(x1:real, y1:real, x2:real, y2:real, mode:string)`, `grid(on:string)`, `mode(m:string)`, `split(on:string)`, `preview(on:string)`, `clip(op:string)`, `pastein(dest:string)`, `answer(what:string)`, `side(kind:string, path:string, act:string)`, `dropbm(path:string)`, `view(hidden:string, sort:string)`, `undo()`, `redo()` |
| `hardware` | `quickshell/AppDoors.qml`, `quickshell/Hardware.qml` | `ready()`, `engage()`, `dismiss()` |
| `help` | `quickshell/AppDoors.qml`, `quickshell/Help.qml` | `ready()`, `engage()`, `at(slug:string)`, `dismiss()`, `state()` |
| `house` | `quickshell/Station.qml` | `walk(dir:string)`, `carry()`, `jump(ws:int)`, `go(room:string)`, `shelf(n:int)`, `shelfIn(room:string, n:int)`, `carrystate(addr:string)`, `arrive(room:string, label:string, dir:string)`, `bump(dir:string)`, `map(action:string)`, `reload()`, `where()`, `ready()` |
| `lock` | `quickshell/lock-shell.qml`, `quickshell/shell.qml` | `ready()`, `engage()`, `release()`, `state()`, `role()` |
| `mail` | `quickshell/AppDoors.qml`, `quickshell/Mail.qml` | `ready()`, `engage()`, `dismiss()`, `reload()`, `compose(url:string)`, `openeml(path:string)`, `folder(name:string)`, `account(i:int)`, `select(i:int)`, `setfilter(f:string)`, `search(q:string)`, `serversearch(q:string)`, `setsheet(s:string)`, `setpref(k:string, v:string)`, `key(name:string, mods:string)`, `answer(id:string)`, `setup(name:string, addr:string, pw:string)`, `setupnext()`, `setupstep(st:string)`, `setupservers(ih:string, ip:string, sh:string, sp:string, sec:string)`, `setupclient(c:string)`, `signin()`, `setpass(pw:string)`, `composeset(field:string, v:string)`, `composestate()`, `send(when:string)`, `undo()`, `undomove()`, `closecompose()`, `act(what:string, arg:string)`, `menu(which:string)`, `menurun(which:string, path:string)`, `bench(frames:int)`, `benchresult()`, `state()` |
| `media` | `quickshell/AppDoors.qml`, `quickshell/Media.qml` | `ready()`, `engage()`, `at(key:string)`, `dismiss()`, `mini(on:string)`, `state()`, `seek(f:string)`, `volume(v:string)`, `add(paths:string)`, `drop(paths:string)`, `play(paths:string)`, `go(p:string)`, `search(q:string)`, `answer(id:string)`, `loop()`, `shuffle(on:string)` |
| `menu` | `quickshell/ContextMenu.qml` | `ready()`, `close()`, `state()`, `key(name:string)`, `desktop(x:int, y:int)`, `icon(x:int, y:int, path:string, kind:string)` |
| `modes` | `quickshell/Sys.qml` | `set(which:string, action:string)`, `state()`, `announce(summary:string)` |
| `nearby` | `quickshell/NearbyShare.qml` | `state()`, `enable(on:string)`, `scan()`, `add(addr:string)`, `sendText(fp:string, text:string)`, `accept()`, `decline()`, `menu()`, `confirmSend(yes:string)`, `trust(fp:string, on:string)` |
| `net` | `quickshell/NetWatch.qml` | `state()`, `portalOpen()`, `airplane(on:string)`, `refresh()` |
| `netpass` | `quickshell/NmAgent.qml` | `state()`, `enable()`, `disable()`, `sheet()` |
| `notes` | `quickshell/AppDoors.qml`, `quickshell/Notes.qml` | `ready()`, `engage()`, `focuseditor()`, `reload()`, `pending()`, `dismiss()`, `at(path:string)`, `state()`, `step(d:int)`, `printstate()`, `picture(path:string)`, `pickpicture()`, `attach(path:string)`, `media()`, `view(scope:string, key:string)`, `search(q:string)`, `menu(i:int)` |
| `nyxus` | `quickshell/shell.qml` | `ping()`, `reload()`, `launcher()` -> void, `release()`, `condition()` -> void, `flyout()` -> void, `flyoutAt(section:string)` -> void, `flyoutGeom()`, `power()` -> void, `taskview()` -> void, `barHold()`, `nightlight(state:string)`, `pulldown()`, `clock()` -> void, `emoji()` -> void, `closeAll()` -> void, `minimize()` -> void, `settings()` -> void, `settingsAt(key:string)` -> void, `notes()`, `calculator()`, `media()`, `files()`, `store()`, `reader()`, `editor()`, `mail()`, `calendar()`, `viewer()`, `archive()`, `weather()`, `clockapp()`, `calculatorClose()`, `clockappClose()`, `screenshot()`, `help()`, `keys()`, `hardware()`, `sysmon()` |
| `osd` | `quickshell/Osd.qml` | `say(glyph:string, text:string)` -> void, `show(glyph:string, text:string)` -> void, `capslock()` -> void, `capsshow(on:bool)` -> void, `numlock()` -> void, `numshow(on:bool)` -> void, `layout()` -> void, `layoutshow(name:string)` -> void, `kbdlight()` -> void, `kbdshow(pct:int)` -> void, `track()` -> void, `trackshow(glyph:string, text:string)` -> void |
| `phonehub` | `quickshell/PhoneHub.qml` | `state()`, `open(udid:string)`, `sheet(kind:string, udid:string)`, `refreshNow()`, `trustAsk(udid:string)`, `act(verb:string, udid:string)` |
| `polkit` | `quickshell/PolkitSheet.qml` | `state()`, `takeover()`, `release()`, `demo(kind:string)`, `demoCaps(on:string)`, `details()`, `dismiss()`, `withdraw()` |
| `printerwatch` | `quickshell/PrinterWatch.qml` | `state()` |
| `project` | `quickshell/SidePanel.qml` | `menu()`, `mode(m:string)`, `probe()`, `state()` |
| `qmlsettings` | `quickshell/AppDoors.qml`, `quickshell/Settings.qml` | `ready()`, `audit()`, `focus()`, `engage()`, `at(key:string)`, `dismiss()`, `state()`, `scroll(y:int)` |
| `quicklook` | `quickshell/Launcher.qml` | `preview(what:string)`, `hide()`, `state()` |
| `reader` | `quickshell/AppDoors.qml`, `quickshell/Reader.qml` | `ready()`, `engage()`, `at(path:string)`, `dismiss()`, `formsave()`, `formstate()`, `library()`, `printstate()`, `state()`, `key(name:string, mods:string)`, `menu()` |
| `recovery` | `quickshell/shell.qml` | `state()`, `crash(path:string)` |
| `reminders` | `quickshell/Reminders.qml` | `snooze(minutes:int)`, `dismiss()`, `ringing()`, `timer(seconds:int)`, `alarm(at:int)` |
| `screensaver` | `quickshell/Screensaver.qml` | `engage()`, `hide()`, `state()`, `ready()`, `preview(style:string)`, `getStyle()`, `styles()` |
| `screenshot` | `quickshell/AppDoors.qml`, `quickshell/Screenshot.qml` | `ready()`, `engage()`, `region()`, `window()`, `screen()`, `last()`, `text()`, `scroll()`, `scrollregion(geom:string)`, `scrollstop()`, `ocr(path:string)`, `colour()`, `delayed(mode:string, secs:int)`, `cancel()`, `annotate(path:string)`, `pin(path:string)`, `dismiss()`, `state()` |
| `security` | `quickshell/SecurityScreen.qml` | `open()`, `close()`, `passwdLive(on:bool)`, `state()` |
| `session` | `quickshell/SessionEnd.qml` | `request(id:string)`, `state()`, `cancel()`, `dismiss()`, `powerkey()` |
| `start` | `quickshell/Launcher.qml` | `state()`, `view(name:string)`, `run()`, `search(text:string)`, `key(name:string)`, `movePin(from:int, to:int)`, `hide()`, `greetings()` |
| `sticky` | `quickshell/Widgets.qml` | `focusNote()`, `caret()`, `peek()`, `enter(s:string)`, `toggle(i:int)`, `save()`, `saveState()`, `tear(name:string, x:int, y:int)`, `putback(name:string)`, `newpage(name:string)`, `select(name:string)`, `addto(name:string, line:string)`, `deskcaret(name:string)`, `deskset(name:string, key:string, value:string)`, `desk()` |
| `store` | `quickshell/AppDoors.qml`, `quickshell/Store.qml` | `ready()`, `engage()`, `at(section:string)`, `dismiss()`, `search(q:string)`, `openFile(path:string)`, `checkUpdates()`, `askUpdateAll()`, `askInstall(id:string, action:string)`, `askUninstall(id:string)`, `askUpdate(id:string)`, `answer(id:string)`, `askUndo()`, `sheet()`, `tx()`, `fix()`, `cancel()`, `retry()`, `net()`, `showMore()`, `where(name:string)`, `focus()`, `lastUpdate()`, `key(name:string)`, `state()` |
| `sysmon` | `quickshell/AppDoors.qml`, `quickshell/Sysmon.qml` | `ready()`, `engage()`, `dismiss()`, `tab(id:string)`, `range(secs:string)`, `selectPid(pid:string)`, `askAction(kind:string)`, `sortBy(k:string)`, `view(v:string)`, `filter(q:string)`, `procState()`, `answer(id:string)`, `state()`, `pause(on:string)` |
| `toasts` | `quickshell/Toasts.qml` | `state()`, `dismissNewest()`, `demo(summary:string, body:string, reply:int)`, `system(summary:string, body:string)`, `dismissAll()` |
| `tour` | `quickshell/Tour.qml` | `ready()`, `open()`, `show()`, `hide()`, `go(i:string)`, `state()` |
| `updatereport` | `quickshell/UpdateReport.qml` | `replay(path:string)`, `forget()`, `state()` |
| `updatewatch` | `quickshell/UpdateWatch.qml` | `check()`, `now()`, `tonight()`, `later()`, `cancel()`, `updateend(id:string)`, `setcount(n:int)`, `state()` |
| `usb` | `quickshell/UsbWatch.qml` | `listDevices()`, `ejectDev(path:string)`, `unmountDev(path:string)`, `ready()` |
| `viewer` | `quickshell/AppDoors.qml`, `quickshell/Viewer.qml` | `ready()`, `engage()`, `library(section:string)`, `search(text:string)`, `at(path:string)`, `dismiss()`, `state()`, `key(name:string)`, `undo()`, `redo()`, `editdepth()`, `adjust(kv:string)`, `click()`, `menu()`, `printstate()`, `ask()`, `unask()`, `mode(name:string)` |
| `wallpaper` | `quickshell/SetPageWallpaper.qml` | `preview(path:string)`, `apply(path:string)`, `state()` |
| `weather` | `quickshell/AppDoors.qml`, `quickshell/Weather.qml` | `ready()`, `engage()`, `dismiss()`, `refresh()`, `view(v:string)`, `place(name:string)`, `state()` |
| `welcome` | `quickshell/Welcome.qml` | `ready()`, `open()`, `show()`, `hide()`, `go(i:string)`, `next()`, `state()` |
| `widgets` | `quickshell/Widgets.qml` | `state()`, `scroll(y:int)`, `size(slug:string, v:string)`, `face(v:string)`, `secondsHand(v:string)`, `clockAt(when:string)`, `sweepAt(t:string)`, `menuRows(slug:string)` |
| `winbar` | `quickshell/shell.qml` | `status()`, `why()`, `menu()`, `mode(cls:string, m:string)`, `enable(on:string)`, `rmb(down:string)`, `poke()` |
| `winctl` | `quickshell/shell.qml` | `status()`, `dump()`, `sync()`, `save()`, `forget()` |
| `winsnap` | `quickshell/shell.qml` | `key(dir:string)`, `keyAt(dir:string, t:string)`, `zone(z:string)`, `layouts()`, `layoutsState()`, `lmb(down:string)`, `preview()` |
