pragma Singleton

// Portable stand-in for the shell's Beat singleton.
//
// The real Beat is fed by nyxus-beat-engine over a socket and carries the whole
// analysis surface (bass/mid/air/bpm/downbeat/...). MediaViz reads exactly one
// member of it -- spectrum -- so that is all this shim provides.
//
// ⛔ The owner ruling in quickshell/Beat.qml (2026-08-19) applies here too:
// idle is genuinely still. With no analyser attached there is no signal, so
// spectrum stays flat. It is NOT filled with synthetic motion to make the
// visualiser look busy -- a bar that moves without audio is a lie about the
// audio. A host that has a real analyser assigns into `spectrum`.

import QtQuick

QtObject {
    // 64 log-spaced magnitude bins, 0..1, matching the shell engine's layout.
    property var spectrum: new Array(64).fill(0)

    readonly property bool live: {
        for (let i = 0; i < spectrum.length; i++)
            if (spectrum[i] > 0.001)
                return true;
        return false;
    }
}
