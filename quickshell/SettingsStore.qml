pragma Singleton
// Nyxus Suxyn — the settings STORE. The one place the shell writes a setting.
//
// ── why this file exists, and why it is not Prefs.qml ────────────────────
// `Prefs.qml` is READ-ONLY on purpose, and its header says why: it declares a
// JsonAdapter holding only the handful of keys the shell reads, and a
// `writeAdapter()` on that adapter serialises *the declared properties only* —
// so saving one toggle would silently delete the other forty-odd sections'
// settings. That rule (WIP-108, "one writer") was correct for as long as the
// GTK control center was the only thing that ever wrote the file.
//
// The Master Settings surface is a writer. So it needs a writer that cannot
// lose a key it has never heard of, and that is the whole design here:
//
//   READ    the file as TEXT, parse the WHOLE document into `doc`
//   MODIFY  one key in that whole document
//   WRITE   the whole document back
//
// Nothing is ever reconstructed from a schema, so a key written by the GTK app,
// by a future module, or by a hand-edit survives every save this file makes.
// That is the difference between a merge and an overwrite, and it is the only
// reason two writers on one file is safe.
//
// ── the loop that this file must not enter ───────────────────────────────
// `watchChanges` fires on OUR OWN write as well as on someone else's. Reloading
// there is not merely wasteful: a save is debounced, so between `setValue()`
// and the flush there is a window in which `doc` holds edits the file does not.
// A reload landing in that window would throw them away and the switch would
// visibly snap back under the user's finger. `_dirty` closes the window —
// while we owe the file a write, we do not accept one from it.
//
// ── the directory ────────────────────────────────────────────────────────
// A fresh HOME has no `~/.config/nyxus` at all. `setText()` on a path whose
// parent does not exist fails, and it fails quietly enough to look like "the
// toggle did nothing". One `mkdir -p`, once, on the first save of a session.
//
// ── the schema (TRK-1260) ────────────────────────────────────────────────
// The file carries `schema_version`. `SettingsSchema.js` owns the number and
// the ordered migration table; this file only RUNS it, on every successful
// load: a document behind the current schema is backed up to
// `settings.json.bak-<from>` FIRST (synchronously — a migration that cannot
// back up does not run), then migrated and written back. A missing key reads
// as schema 1. The table is idempotent, so the reload our own write triggers
// finds nothing to do and writes nothing — the loop the header above warns
// about stays closed. `migrationDryRun()` lists what a migration would do and
// changes nothing; the Reset page (SetPageReset.qml) has the button for it.
//
// ── reset (TRK-1261) ────────────────────────────────────────────────────
// `clearValues(keys)` is a page's Reset row: the keys go, in one write, so
// each falls back to the shipped default. `resetAll()` backs the whole file
// up to `settings.json.bak-reset-<stamp>` and writes a fresh document that
// holds nothing but `schema_version`. Both remove rather than write defaults
// — see `clearValue()` for why that is the only reset that stays correct
// when a shipped default moves.
//
// ── a damaged file (audit A10, 2026-12-21) ───────────────────────────────
// A file that is not JSON used to be a warning and no more: the next switch
// anyone flipped, or the shell itself, wrote the defaults plus that one key
// over the only copy of everything the user had set. Now, while `blocked`:
//   · the damaged bytes are copied to `settings.json.corrupt-<stamp>` first;
//   · NOTHING writes the file. Changes are kept in memory (`doc` and
//     `_pendingValues`), so they show, and are saved once the block is gone;
//   · a notification asks: "Start fresh (keeps a copy)" = `startFresh()`, or
//     "Retry" = `retry()`. The same two functions are there for a page.
// It also ends by itself when a good file appears (repaired by hand, or put
// back from a backup): the watcher loads it and the changes go on top.
//
// ── who changed that? (W2-25, 2026-12-22) ────────────────────────────────
// Every change that reaches the file is written down in
// `~/.local/state/nyxus/settings-history.json` (0600, 90 days, at most 2 MB):
// when, which key, the old and the new value, and who. "Who" is the QML file
// that called the setter, "reset", "migration", "undo", or "outside" when the
// file was changed by something else; which program that was, the file can not
// say. A secret-like key, or a very big value, is noted without its value.
// `undoChange(id)` puts one key back, also after a restart, and refuses with a
// reason when that would not be true: the key has changed again since, or it
// only works together with a command its own Settings page runs (`pageFor`).
// Condition > Changes shows the list. Setting `settings_history` false = off,
// and off empties it. One process keeps the list, the main shell: see `historian`.
import Quickshell
import Quickshell.Io
import QtQuick
import "SettingsSchema.js" as Schema

Singleton {
    id: store

    // The same file `Prefs.qml` watches and the GTK control center owns.
    // One file: the shell, the control center and this surface all describe
    // the same machine, so they must not each keep their own truth.
    readonly property string dir:  Quickshell.env("HOME") + "/.config/nyxus"

    // proc-isolation (2026-12-05): the lock screen runs as its own Quickshell instance
    // (lock-shell.qml, NYXUS_SHELL_ROLE=lock) and loads this store to READ its few settings.
    // That instance is never a writer: no migration write, no backup, no save. The main shell
    // stays the one writer, and the lock instance follows its writes through the file watch.
    readonly property bool readOnly: Quickshell.env("NYXUS_SHELL_ROLE") === "lock"
    readonly property string path: dir + "/settings.json"

    // The whole parsed document. Read it through `value()`; do not mutate it
    // in place from outside — QML will not see a property change on an
    // in-place edit of a JS object, so the UI would not follow.
    property var doc: ({})

    // True once the file has been read (or confirmed absent). Until then a
    // page should show the defaults it would show for a fresh install, not
    // a spinner — this file is a few kB on local disk.
    property bool loaded: false

    // We owe the file a write. Also the flag that keeps the watcher from
    // reloading over unflushed edits — see the header.
    property bool dirty: false

    // Human-facing save state, for the footer strip in Settings.qml. Empty
    // string means "nothing to say", which is the resting state.
    property string status: ""

    // Non-empty if the last load found something that is not JSON. The file is
    // NOT overwritten in that case (see "a damaged file" in the header):
    // silently replacing a corrupt settings file destroys the only copy of
    // everything the user configured, and the same decision is already made
    // and written down in the reminders singleton.
    //
    // (That sentence deliberately does not spell the reminder store's filename.
    // The `13pr3` gate in `verify-profile.sh` scans every shell file for
    // `Reminders.<member>` to catch a surface calling a member the store does
    // not define — but it scans the raw text, comments included, so the file's
    // own NAME in a sentence reads to it as a call to a member called "qml"
    // and fails the gate. That is `AGENTS.md`'s "a gate you can satisfy with a
    // comment is not a gate" from the other direction: a gate a comment can
    // BREAK. Logged as a checklist row rather than patched here, because the
    // gate belongs to whoever owns WIP-103/108.)
    property string parseError: ""

    // The file on disk can not be used, so it is not written either.
    readonly property bool blocked: store.parseError !== ""
    // Where the damaged file was copied to ("" = no copy (yet)).
    property string corruptCopy: ""

    // ── schema state, for the Reset page and the log ────────────────────
    // The schema this shell writes. `schemaVersion` is what the loaded file
    // claims (1 until a file with the key is read); they differ only in the
    // moment between a load and the migration write that follows it, or when
    // a NEWER file than this shell knows is found — that one is left alone.
    readonly property int schemaCurrent: Schema.CURRENT
    property int schemaVersion: 1
    // Path of the last backup this session wrote ("" if none). A migration
    // or a full reset that could not back up did not happen, and says so in
    // `status`.
    property string lastBackup: ""

    // Emitted after every successful commit, with the keys that changed. The
    // shell mostly does not need this — `Prefs.qml` is watching the file and
    // will re-read it anyway — but a page that has to run a command as well as
    // save a value (a cursor theme, say) hangs that off this.
    signal committed(var keys)

    // ── reading ─────────────────────────────────────────────────────────
    // `fallback` is returned for a key that is absent, for a key whose value
    // is null, and for every key at all before the first load completes. That
    // last one matters: a page binding `checked: SettingsStore.value(k, true)`
    // must not flicker off and back on during startup.
    function value(key, fallback) {
        if (!store.doc)
            return fallback;
        var v = store.doc[key];
        return (v === undefined || v === null) ? fallback : v;
    }

    function boolValue(key, fallback) {
        var v = store.value(key, fallback);
        return v === true || v === "true" || v === 1;
    }

    function numberValue(key, fallback) {
        var v = Number(store.value(key, fallback));
        return isNaN(v) ? fallback : v;
    }

    function stringValue(key, fallback) {
        var v = store.value(key, fallback);
        return v === undefined || v === null ? fallback : String(v);
    }

    // ── writing ─────────────────────────────────────────────────────────
    // Reassigns `doc` rather than mutating it, because QML's change signal is
    // on the PROPERTY, not on the object graph underneath it: an in-place
    // `doc[key] = v` updates the data and leaves every binding in the window
    // showing the old value. Copying a settings document is a few dozen keys
    // and happens on a click, so the cost is not worth a subtler mechanism.
    function setValue(key, v) {
        var next = {};
        for (var k in store.doc)
            next[k] = store.doc[k];
        if (next[key] === v)
            return;                     // no write, no debounce, no churn
        next[key] = v;
        store.doc = next;
        store._remember(key, v, store._caller());
        store.dirty = true;
        store.status = "Saving…";
        saveTimer.restart();
    }

    // Several keys, one write. A page that changes a pair of related values
    // (a font family and its size) should not produce two file writes and two
    // reload storms in the rest of the shell.
    function setValues(obj) {
        var next = {};
        for (var k in store.doc)
            next[k] = store.doc[k];
        var touched = false;
        for (var j in obj) {
            if (next[j] === obj[j])
                continue;
            next[j] = obj[j];
            store._remember(j, obj[j], store._caller());
            touched = true;
        }
        if (!touched)
            return;
        store.doc = next;
        store.dirty = true;
        store.status = "Saving…";
        saveTimer.restart();
    }

    // Remove a key entirely, so it falls back to the shipped default. This is
    // what a "Reset" button does, and it is NOT the same as writing the default
    // value: a written default is a decision the user made and a future change
    // to the shipped default would not reach them.
    function clearValue(key) {
        if (!store.doc || store.doc[key] === undefined)
            return;
        var next = {};
        for (var k in store.doc)
            if (k !== key)
                next[k] = store.doc[k];
        store.doc = next;
        store._remember(key, store._deletedMark, store._caller());
        store.dirty = true;
        store.status = "Saving…";
        saveTimer.restart();
    }

    // Several keys, one removal, one write — a page's Reset row (TRK-1261).
    // Keys that are not in the document are skipped, so resetting a page that
    // is already at its defaults costs no write.
    function clearValues(keys) {
        if (!store.doc)
            return;
        var next = {};
        for (var k in store.doc)
            next[k] = store.doc[k];
        var touched = false;
        for (var i = 0; i < keys.length; ++i) {
            if (next[keys[i]] === undefined)
                continue;
            delete next[keys[i]];
            store._remember(keys[i], store._deletedMark, store._caller());
            touched = true;
        }
        if (!touched)
            return;
        store.doc = next;
        store.dirty = true;
        store.status = "Saving…";
        saveTimer.restart();
    }

    // Everything back to the shipped defaults (TRK-1261). Backup FIRST, from
    // the text on disk, to `settings.json.bak-reset-<stamp>`; if that write
    // fails nothing else happens and `status` says so. Then the document
    // becomes `{ schema_version: CURRENT }` and is written at once — not
    // debounced, because the next thing the user does is look at the page.
    // The GTK control center shares this file, so its sections go too; the
    // Reset page says that in words before the button is armed.
    function resetAll() {
        if (store._unreadable) {            // no text to back up: the file itself is kept, under another name
            store._moveAside(store.resetAll);
            return;
        }
        var onDisk = "";
        try { onDisk = String(file.text()); } catch (e) { onDisk = ""; }
        if (onDisk !== "") {
            var stamp = Qt.formatDateTime(new Date(), "yyyyMMdd-HHmmss");
            if (!store._backup(onDisk, "bak-reset-" + stamp)) {
                store.status = "Not reset — the backup could not be written";
                return;
            }
        }
        store._unblock();                   // a full reset is the user's own answer to a damaged file too
        for (var k in store.doc)
            if (k !== Schema.VERSION_KEY)
                store._remember(k, store._deletedMark, "reset");
        var fresh = {};
        fresh[Schema.VERSION_KEY] = Schema.CURRENT;
        store._remember(Schema.VERSION_KEY, Schema.CURRENT, "reset");
        store.doc = fresh;
        store.schemaVersion = Schema.CURRENT;
        store.dirty = true;
        store.status = "Saving…";
        saveTimer.stop();
        store._write();
    }

    // What a migration of the CURRENT document would do, as text, and nothing
    // else. Also logged, so `qs log` carries it.
    function migrationDryRun() {
        var lines = [];
        Schema.dryRun(store.doc, function (s) { lines.push(s); });
        for (var i = 0; i < lines.length; ++i)
            console.info("SettingsStore: " + lines[i]);
        return lines.join("\n");
    }

    // Write `text` to `<path>.<suffix>`, blocking, and report whether it
    // landed. The backup FileView has `blockWrites` on, so `setText` returns
    // after the file is on disk and `saved` / `saveFailed` have fired; nothing
    // that depends on the backup runs before the answer is known.
    // `text` null: the bytes of the file as they are, which a damaged file
    // needs (as text, a byte that is not UTF-8 would come out as a "?").
    function _backup(text, suffix) {
        store._backupState = "";
        backupFile.path = store.path + "." + suffix;
        if (text === null)
            backupFile.setData(file.data());
        else
            backupFile.setText(text);
        backupFile.waitForJob();
        if (store._backupState !== "ok") {
            console.warn("SettingsStore: backup to " + backupFile.path
                         + " did not land (" + (store._backupState || "no answer")
                         + ") — refusing to touch " + store.path);
            return false;
        }
        store.lastBackup = backupFile.path;
        console.info("SettingsStore: backed up " + store.path + " to " + backupFile.path);
        return true;
    }
    property string _backupState: ""

    FileView {
        id: backupFile
        // Path is set per backup; the preload of a not-yet-existing backup
        // is not an error and must not print.
        printErrors: false
        blockWrites: true
        onSaved: store._backupState = "ok"
        onSaveFailed: (error) => { store._backupState = "failed: " + error; }
    }

    // ── a damaged file: the two answers ─────────────────────────────────
    // A new file from what this shell still knows: whatever it had read before
    // the file broke, and every change made since. Never without the copy.
    function startFresh() {
        if (!store.blocked || store.readOnly)
            return;
        if (store._unreadable) {
            store._moveAside(store._writeFresh);
            return;
        }
        if (store.corruptCopy === "" && !store._keepDamaged()) {
            store.status = qsTr("Nothing was changed: the copy of the damaged settings file could not be written.");
            return;
        }
        store._writeFresh();
    }

    // Read the file again, for someone who has just repaired it.
    function retry() {
        if (!store.blocked)
            return;
        store._confirming = true;
        file.reload();
    }

    function _writeFresh() {
        store._unblock();
        store.dirty = true;
        store.status = "Saving…";
        saveTimer.stop();
        store._write();
    }

    property bool _unreadable: false        // not even readable (permissions): there is nothing to copy, it is moved aside instead
    property bool _confirming: false        // this load is the second look
    property string _damagedText: ""        // what `corruptCopy` is a copy of

    // The load found something that is not a settings document. The block is on from the first line. After the
    // start the file is looked at once more, half a second later, before it is called damaged: a program that writes
    // it in place is caught in the middle now and then, and that is no reason for a copy and a question.
    function _damaged(why) {
        var sure = !store.loaded || store._confirming || store._unreadable;
        store._confirming = false;
        store.parseError = why;
        console.warn("SettingsStore: " + store.path + " is not usable (" + why + "). Nothing is written to it until it can "
                     + "be read again or the user chooses to start fresh; changes are kept in memory.");
        if (store.readOnly)
            return;
        if (!sure) {
            settleTimer.restart();
            return;
        }
        if (!store._unreadable && (store.corruptCopy === "" || store._damagedText !== String(file.text())))
            store._keepDamaged();
        askTimer.restart();
    }

    function _keepDamaged() {
        store.corruptCopy = store._backup(null, "corrupt-" + store._stamp()) ? store.lastBackup : "";
        store._damagedText = store.corruptCopy !== "" ? String(file.text()) : "";
        return store.corruptCopy !== "";
    }

    function _stamp() { return Qt.formatDateTime(new Date(), "yyyyMMdd-HHmmss-zzz"); }

    function _unblock() {
        store._confirming = false;
        store._unreadable = false;
        store.corruptCopy = "";
        store._damagedText = "";
        settleTimer.stop();
        askTimer.stop();
        if (askProc.running)
            askProc.signal(2);              // SIGINT: notify-send takes its question off the screen
        store.parseError = "";
    }

    // A change that can not be written now. It is not lost: `doc` has it, and so has `_pendingValues`.
    function _hold() {
        store.status = qsTr("Kept for now, not saved: the settings file is damaged.");
        if (!askProc.running && !askTimer.running && Date.now() - store._askedAt > 600000)
            askTimer.restart();             // the question was closed without an answer: again, at most every ten minutes
    }

    function _moveAside(then) {
        if (moveProc.running)
            return;
        moveProc.then = then;
        moveProc.command = ["sh", "-c", "mv -n -- \"$1\" \"$2\" && ! [ -e \"$1\" ] && echo moved", "sh",
                            store.path, store.path + ".corrupt-" + store._stamp()];
        moveProc.running = true;
    }

    Process {
        id: moveProc
        property var then: null
        stdout: StdioCollector {
            onStreamFinished: {
                if (String(this.text).trim() !== "moved") {
                    store.status = qsTr("Nothing was changed: the damaged settings file could not be moved aside.");
                    return;
                }
                store.lastBackup = String(moveProc.command[5]);
                store._unblock();
                moveProc.then();
            }
        }
    }

    Timer {
        id: settleTimer
        interval: 500
        onTriggered: store.retry()
    }

    // The question. notify-send waits for the answer and prints the name of the button. A few seconds late on
    // purpose: at login this file is read before the shell has started to take notifications.
    property real _askedAt: 0
    Timer {
        id: askTimer
        interval: 4000
        onTriggered: {
            if (!store.blocked || askProc.running)
                return;
            store._askedAt = Date.now();
            askProc.running = true;
        }
    }
    Process {
        id: askProc
        command: ["notify-send", "-a", "Settings", "-u", "critical",
                  "-A", "fresh=" + qsTr("Start fresh (keeps a copy)"), "-A", "retry=" + qsTr("Retry"),
                  qsTr("Your settings file can not be read"),
                  (store.corruptCopy !== "" ? qsTr("A copy is kept as %1.").arg(store.corruptCopy) + " " : "")
                  + qsTr("Nothing is written to the file until you choose. Changes you make now are kept for this session only.")]
        stdout: StdioCollector {
            onStreamFinished: {
                var answer = String(this.text).trim();
                if (answer === "fresh")
                    store.startFresh();
                else if (answer === "retry")
                    store.retry();
            }
        }
    }

    // Write now rather than at the end of the debounce. The window's close
    // handler calls this so that closing Settings a tenth of a second after a
    // click cannot lose that click.
    function flush() {
        if (store.dirty)
            store._write();
    }

    // ── the pending set, and the race it exists to close ────────────────
    // Not just WHICH keys changed since the last write, but what they were
    // changed TO. That extra half is not bookkeeping — it is the fix for a
    // real race, found by testing the write path rather than by reading it:
    //
    //   The file loads ASYNCHRONOUSLY. `onLoaded` assigns `doc` from the file.
    //   A change made in the window between the store being constructed and
    //   the load completing — a click in the first second, or on a slow disk,
    //   or when the shell is reloaded with Settings already open — was
    //   therefore OVERWRITTEN by the file, silently, and the control snapped
    //   back with no error anywhere.
    //
    //   `dirty` already stopped the WATCHER from doing that (see the header),
    //   but the first load is not the watcher and went straight past it.
    //
    // So the load now merges: the file is the base, and anything not yet
    // written is re-applied on top of it. Proven by making it happen —
    // `_write_probe` set before the load completed survived it.
    property var _pendingValues: ({})

    // A deletion is a pending change too, and `undefined` cannot represent it
    // because that is also what an absent key reads as. A unique object can.
    readonly property var _deletedMark: ({ __deleted: true })

    property var _by: ({})                  // key -> who made the pending change (see "who changed that?")
    function _remember(key, v, by) {
        store._by[key] = by;
        var p = {};
        for (var k in store._pendingValues)
            p[k] = store._pendingValues[k];
        p[key] = v;
        store._pendingValues = p;
    }

    function _pendingKeys() {
        var out = [];
        for (var k in store._pendingValues)
            out.push(k);
        return out;
    }

    // Set for exactly as long as it takes our own write to come back round as
    // a file-change notification.
    property bool _mkdirDone: false

    Timer {
        id: saveTimer
        // Long enough that dragging a slider is one write rather than sixty,
        // short enough that letting go of it feels immediate. The same 260 ms
        // the rest of the build calls `durBase` — this is a UI latency, so it
        // comes off the motion scale rather than being a number of its own.
        interval: Theme.durBase
        repeat: false
        onTriggered: store._write()
    }

    // The directory, once per session, before the first write of that session.
    // `mkdir -p` on a path that already exists is a success and a no-op, so
    // there is nothing to check first.
    //
    // Completion is taken from `runningChanged`, not from `exited`. Quickshell's
    // `exited` signal carries a `QProcess::ExitStatus`, a type the QML type
    // system cannot resolve, so ANY handler for it — even one that ignores the
    // parameter — makes qmllint report that it cannot compile the handler. No
    // other file in this shell subscribes to `exited`, and adding the first
    // instance of a warning class is how a lint gate stops being read. What is
    // actually wanted here is "mkdir has finished", which is `running` going
    // false, and the diagnosis is better taken from stderr than from a number.
    Process {
        id: mkdirProc
        command: ["mkdir", "-p", store.dir]

        stderr: StdioCollector {
            onStreamFinished: {
                if (String(this.text).trim() !== "")
                    console.warn("SettingsStore: could not create " + store.dir
                                 + " — " + String(this.text).trim()
                                 + ". A save will not persist until that path "
                                 + "is writable.");
            }
        }

        onRunningChanged: {
            if (mkdirProc.running)
                return;
            // Marked done even on failure, deliberately: retrying mkdir before
            // every write would turn a permissions problem into a subprocess
            // per click. The write below will fail loudly instead, once.
            store._mkdirDone = true;
            store._writeNow();
        }
    }

    function _write() {
        // The lock instance never writes (see `readOnly`). Drop the pending set so the file
        // watch keeps following the main shell's writes instead of guarding a write that will
        // never happen.
        if (store.readOnly) {
            store.dirty = false;
            store._pendingValues = ({});
            store.status = "";
            return;
        }
        // Not before the file has been read once: only then is it known that
        // there is no damaged file (or a whole one) under this write.
        if (!store.loaded) {
            saveTimer.restart();
            return;
        }
        // First write of the session goes the long way round, through mkdir.
        // Every later one is direct: the directory does not stop existing.
        if (!store._mkdirDone) {
            if (!mkdirProc.running)
                mkdirProc.running = true;
            return;
        }
        store._writeNow();
    }

    function _writeNow() {
        // The one door to the file, so the one place the block has to hold.
        if (store.blocked) {
            store._hold();
            return;
        }
        // A document with no schema_version at all is a FRESH file (or one
        // whose migration could not back up — see onLoaded). Stamp the schema
        // this shell writes. Only when ABSENT: a file at a newer schema than
        // this shell knows keeps its number, because stamping CURRENT over it
        // would be a lie the next shell acts on.
        if (store.doc && store.doc[Schema.VERSION_KEY] === undefined) {
            var stamped = {};
            for (var sk in store.doc)
                stamped[sk] = store.doc[sk];
            stamped[Schema.VERSION_KEY] = Schema.CURRENT;
            store.doc = stamped;
            store.schemaVersion = Schema.CURRENT;
        }
        var text;
        try {
            // Two-space indent and a trailing newline, so the file stays
            // something a person can open and read, and so a diff of it is a
            // diff of the setting that changed rather than of one long line.
            text = JSON.stringify(store.doc, null, 2) + "\n";
        } catch (e) {
            store.status = "Not saved — " + e;
            console.warn("SettingsStore: refusing to write unserialisable "
                         + "document: " + e);
            store.dirty = false;
            return;
        }
        file.setText(text);
        var keys = store._pendingKeys();
        store._journal(keys);
        store._pendingValues = ({});
        store._by = ({});
        store.dirty = false;
        store.status = "Saved";
        statusClear.restart();
        store.committed(keys);
    }

    // "Saved" is a confirmation, not a state. It says its piece and goes.
    Timer {
        id: statusClear
        interval: 1800
        repeat: false
        onTriggered: if (!store.dirty) store.status = ""
    }

    FileView {
        id: file
        path: store.path
        watchChanges: true

        // A fresh install has no settings.json until the first save. That is
        // the designed first-run state, not an error, and it must not print.
        printErrors: false

        // See the header: while we owe the file a write, the file does not get
        // to tell us what the settings are. A blocked write is not on its way:
        // then a repaired file must get in, and the load below merges.
        onFileChanged: if (!store.dirty || store.blocked) file.reload()

        onLoaded: {
            try {
                var parsed = JSON.parse(file.text());
                // A JSON document that is not an object — `[]`, `3`, `"x"` —
                // is as unusable as a syntax error and is handled the same
                // way: keep what we have, say so, overwrite nothing.
                if (parsed === null || typeof parsed !== "object"
                        || Array.isArray(parsed))
                    throw new Error("top level is not an object");

                if (store._saved === null)
                    store._firstLook(parsed);
                else
                    outsideTimer.restart();

                // MERGE, never replace — the file is the base and anything
                // still owed to it is re-applied on top. See the note on
                // `_pendingValues` for the race this closes and how it was
                // found. With nothing pending this is exactly `doc = parsed`,
                // which is the overwhelmingly common case.
                if (store.dirty) {
                    for (var k in store._pendingValues) {
                        if (store._pendingValues[k] === store._deletedMark)
                            delete parsed[k];
                        else
                            parsed[k] = store._pendingValues[k];
                    }
                }
                const wasBlocked = store.blocked;
                store._unblock();

                // ── migrate (TRK-1260) ───────────────────────────────
                // Pure table walk first; the file is touched only if it
                // says so, and only after the backup is on disk.
                var mig = Schema.migrate(parsed);
                store.schemaVersion = mig.from;
                if (mig.needed && !store.readOnly) {
                    var raw = "";
                    try { raw = String(file.text()); } catch (e2) { raw = ""; }
                    if (store._backup(raw, "bak-" + mig.from)) {
                        // Every change is owed to the file, so the merge on
                        // a concurrent load re-applies it (see _pendingValues).
                        for (var c = 0; c < mig.changes.length; ++c) {
                            var ch = mig.changes[c];
                            if (ch.action === "set")
                                store._remember(ch.key, mig.doc[ch.key], "migration");
                            else
                                store._remember(ch.key, store._deletedMark, "migration");
                            if (ch.action === "rename")
                                store._remember(ch.to, mig.doc[ch.to], "migration");
                        }
                        parsed = mig.doc;
                        store.schemaVersion = mig.to;
                        console.info("SettingsStore: migrated " + store.path
                                    + " schema " + mig.from + " -> " + mig.to
                                    + " (" + mig.changes.length + " change(s); backup "
                                    + store.lastBackup + ")");
                        // The directory exists — the file was just read from it.
                        store._mkdirDone = true;
                        store.dirty = true;
                        store.status = "Saving…";
                        saveTimer.stop();
                        store.doc = parsed;
                        store._write();
                    } else {
                        // No backup, no migration. Prefs.qml coerces the same
                        // rules at read time, so the shell still wears the
                        // defaults; the file is simply left as it was.
                        store.status = "Settings file not migrated — backup failed";
                        store.doc = parsed;
                    }
                } else {
                    store.doc = parsed;
                    if (wasBlocked && store.dirty)
                        saveTimer.restart();     // the changes that had to wait
                }
            } catch (e) {
                store._unreadable = false;
                store._damaged(String(e));
            }
            store.loaded = true;
        }

        onLoadFailed: (error) => {
            // The overwhelmingly common cause is "no file yet": run on the
            // shipped defaults and let a save create the file. Anything else
            // (a permission problem on someone's restored home directory) is
            // a file that is there and that we know nothing about: a save
            // would replace it, so it is blocked like a damaged one.
            if (error === FileViewError.FileNotFound) {
                const wasBlocked = store.blocked;
                store._unblock();
                if (store._saved === null)
                    store._firstLook({});
                if (wasBlocked && store.dirty)
                    saveTimer.restart();         // the damaged file is gone: the changes that had to wait
            } else {
                store._unreadable = true;
                store._damaged(FileViewError.toString(error));
            }
            store.loaded = true;
        }
    }

    // audit G1 (2026-12-02): Log out / Restart / Shut down — write any pending change NOW, before the
    // session-end flow asks windows to close (SessionEnd.qml, Bus.sessionEnding)
    Connections {
        target: Bus
        function onSessionEnding() { store.flush(); }
    }

    // ── who changed that? ───────────────────────────────────────────────
    // The main shell, and only it, keeps the history. Other instances load this store as well (`nyxus-clipboard app`
    // runs Clipboard.qml as its own qs): one of those would take the main shell's writes for "outside" and save its own
    // list over the real one. So it is off until asked for, and shell.qml alone asks, once, as it starts. Not told by the
    // path or the shell id: the supervisor's safe copy of the shell (shell-lkg) has another path and the real tree's id.
    property bool historian: false
    function enableHistory() {
        if (!store.readOnly)
            store.historian = true;
    }
    readonly property string historyPath: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/nyxus/settings-history.json"
    readonly property bool recording: store.boolValue("settings_history", true)
    // Oldest first: { id, t, key, old, new, by, schema }. `old` or `new` absent = the key was not set (the shipped default).
    // hidden: the values were not written down. away: found at start, so it happened at some time before t.
    property var history: []
    property bool historyReady: false

    property var _saved: null               // key -> its value in the file, as JSON; null until the file has been read
    property var _first: null               // the same, as the first look found it
    readonly property int _mergeMs: 60000   // a slider that is dragged, or a switch tried twice, is one change

    // The shell's own memory, not anybody's setting: positions, "already told", what a list was sorted by.
    function _quiet(key) {
        return key === Schema.VERSION_KEY || /^(settings_history$|restart_|update_report_|disk_|swirl_preview|help_|audio_app_)|_(sort|desc|cols|span|seen|sig|page)$/.test(key);
    }
    function _secret(key, json) {
        return /pass(word|wd|phrase)|secret|token|credential|api_?key/i.test(key) && /^["[{]/.test(json || "");
    }
    // The settings that need a command as well: their own page runs it. Writing only the file would say one thing and do another.
    function pageFor(key) {
        return /^(ui_font_|font_)/.test(key) ? "fonts" : /^cursor_/.test(key) ? "cursor" : /^br_/.test(key) ? "app-browser"
             : /^(colour_vision_|mono_audio|high_contrast|reduced_motion)/.test(key) ? "access" : /^display_brightness/.test(key) ? "display"
             : key === "phone_link_enabled" ? "phone" : key === "updates_autocheck" ? "updates" : "";
    }

    // The QML file that called the setter: the first one on the call stack that is neither this store nor a plain control.
    function _caller() {
        var files = String(new Error().stack || "").split("\n").map(function (l) { const m = /([A-Za-z0-9_]+)\.qml/.exec(l); return m ? m[1] : ""; })
                    .filter(function (f) { return f !== "" && f !== "SettingsStore"; });
        for (let i = 0; i < files.length; ++i)
            if (!/^Set(Switch|Slider|Choice|Segment|Row|Button|Field|Stepper|Combo|Live)/.test(files[i]))
                return files[i];
        return files.length > 0 ? "Settings" : "";
    }
    function _strings(doc) {
        var out = {};
        for (var k in doc)
            out[k] = JSON.stringify(doc[k]);
        return out;
    }
    function _firstLook(parsed) {
        store._saved = store._strings(parsed);
        store._first = store._strings(parsed);
        store._sinceLastTime();
    }
    function _journal(keys) {
        if (!store.historian)
            return;
        if (store._saved === null) {            // started on a damaged file: what was there before is not known
            store._saved = store._strings(store.doc);
            return;
        }
        for (let i = 0; i < keys.length; ++i)
            store._note(keys[i], store._by[keys[i]] || "", false);
        store._historySave();
    }
    function _note(key, by, away) {
        var now = JSON.stringify(store.doc[key]), before = store._saved[key];
        if (now === before)
            return;
        if (now === undefined)
            delete store._saved[key];
        else
            store._saved[key] = now;
        if (store.recording && !store._quiet(key))
            store._add(key, before, now, by, away);
    }
    function _add(key, before, now, by, away) {
        var t = Date.now(), list = store.history.slice();
        for (let i = list.length - 1; i >= 0 && t - list[i].t < store._mergeMs; --i) {
            const last = list[i];
            if (last.key !== key)
                continue;
            if (last.by !== by || last.hidden || JSON.stringify(last.new) !== before)
                break;
            list.splice(i, 1);
            before = JSON.stringify(last.old);
            break;
        }
        store._historyDirty = true;
        if (before !== now) {
            const e = { id: t.toString(36) + "-" + Math.floor(Math.random() * 1e9).toString(36), t: t, key: key, by: by, schema: Schema.CURRENT };
            if (away)
                e.away = true;
            if (store._secret(key, before) || store._secret(key, now) || (before || "").length > 4000 || (now || "").length > 4000) {
                e.hidden = true;
            } else {
                if (before !== undefined) e.old = JSON.parse(before);
                if (now !== undefined) e.new = JSON.parse(now);
            }
            list.push(e);
        }
        store.history = list;
    }
    // Something else wrote the file while the shell was running. Looked at a moment after the load, so that one of our
    // own writes that is still on its way is not taken for it.
    Timer {
        id: outsideTimer
        interval: 1000
        onTriggered: {
            if (!store.historian || store.blocked || store._saved === null)
                return;
            if (store.dirty) {
                outsideTimer.restart();
                return;
            }
            for (const k of Object.keys(Object.assign({}, store._saved, store.doc)))
                store._note(k, "outside", false);
            store._historySave();
        }
    }
    // The same for the time the shell was not running: a key is no longer what its last entry says.
    function _sinceLastTime() {
        if (!store.historian || !store.historyReady || store._first === null)
            return;
        var first = store._first, seen = {}, on = first["settings_history"];
        store._first = null;
        // Turned off while the shell was not running. Asked of the file: at the first look `doc`, and so `recording`, is not set yet.
        if (["true", '"true"', "1", "null", undefined].indexOf(on) < 0) {      // as boolValue() reads it
            if (store._historyKept || store.history.length > 0)
                store.clearHistory();
            return;
        }
        var past = store._loadedHistory;
        for (let i = past.length - 1; i >= 0; --i) {
            const e = past[i], was = JSON.stringify(e.new);
            if (seen[e.key])
                continue;
            seen[e.key] = true;
            if (!e.hidden && was !== first[e.key])
                store._add(e.key, was, first[e.key], "outside", true);
        }
        store._historySave();
    }

    // Is this the change that made the key what it is now?
    function isCurrent(e) {
        for (let i = store.history.length - 1; i >= 0; --i)
            if (store.history[i].key === e.key)
                return store.history[i].id === e.id && !e.hidden && JSON.stringify(store.doc[e.key]) === JSON.stringify(e.new);
        return false;
    }
    // Put one key back. "" when it is done, else why not.
    function undoChange(id) {
        var e = null;
        for (let i = 0; i < store.history.length; ++i)
            if (store.history[i].id === id)
                e = store.history[i];
        if (!e)
            return qsTr("That change is no longer in the history.");
        if (store.readOnly || store.blocked)
            return qsTr("The settings file can not be written now.");
        if (e.hidden)
            return qsTr("The old value was not written down, so it can not be put back.");
        if (!store.isCurrent(e))
            return qsTr("It has changed again since. Undo the newest change first.");
        if (store.pageFor(e.key) !== "")
            return qsTr("This one is changed on its own Settings page.");
        var old = e.old;
        if (old !== undefined && e.schema !== Schema.CURRENT) {
            const was = {};
            was[Schema.VERSION_KEY] = e.schema;
            was[e.key] = old;
            const m = Schema.migrate(was);
            old = m.needed ? m.doc[e.key] : old;
            if (old === undefined)
                return qsTr("This version of Nyxus no longer knows that value.");
        }
        if (old === undefined)
            store.clearValue(e.key);
        else
            store.setValue(e.key, old);
        store._by[e.key] = "undo";
        store.flush();
        return "";
    }
    function clearHistory() {
        if (!store.historian)
            return;
        store.history = [];
        store._historyDirty = true;
        store._historySave();
    }
    onRecordingChanged: if (store.loaded && !store.recording && store.history.length > 0) store.clearHistory()

    property var _loadedHistory: []
    property bool _historyKept: false       // the file had something in it at the start, readable or not
    property bool _historyDirty: false
    property bool _historyMade: false       // the file exists, readable by its owner only
    function _historySave() {
        if (!store._historyDirty || !store.historyReady || !store.historian)
            return;
        if (!store._historyMade) {
            if (!historyMake.running)
                historyMake.running = true;
            return;
        }
        store._historyDirty = false;
        var oldest = Date.now() - 90 * 86400000;
        var keep = store.history.filter(function (e) { return e.t > oldest; });
        var text = JSON.stringify(keep);
        while (text.length > 2000000) {
            keep = keep.slice(Math.ceil(keep.length / 4));
            text = JSON.stringify(keep);
        }
        store.history = keep;
        historyFile.setText(text + "\n");
    }
    Process {
        id: historyMake
        command: ["sh", "-c", 'umask 077; mkdir -p "${1%/*}" && { [ -e "$1" ] || : > "$1"; }', "sh", store.historyPath]
        stderr: StdioCollector {
            onStreamFinished: {
                const why = String(this.text).trim();
                if (why !== "")
                    console.warn("SettingsStore: the settings history can not be kept: " + why);
            }
        }
        onRunningChanged: {
            if (historyMake.running)
                return;
            store._historyMade = true;
            store._historySave();
        }
    }
    FileView {
        id: historyFile
        path: store.historian ? store.historyPath : ""
        printErrors: false
        onLoaded: {
            var past = [], text = String(historyFile.text());
            store._historyKept = !/^\s*(\[\s*\])?\s*$/.test(text);
            try {
                past = JSON.parse(text || "[]").filter(function (e) { return e && typeof e.key === "string" && typeof e.t === "number"; });
            } catch (e) {
                console.warn("SettingsStore: " + store.historyPath + " can not be read (" + e + "); the history starts again.");
            }
            store._historyLoaded(past);
        }
        onLoadFailed: store._historyLoaded([])
    }
    function _historyLoaded(past) {
        if (!store.historian || store.historyReady)
            return;
        store._loadedHistory = past;
        store.history = past.concat(store.history);
        store.historyReady = true;
        store._sinceLastTime();
        store._historySave();
    }
}
