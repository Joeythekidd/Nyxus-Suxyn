// BUILD PACE (settings-freeze-1212, 2026-12-12). Keeps the frame clock running while something big is being built in the
// background (an asynchronous Loader).
// WHY: quickshell builds asynchronous Loaders a few ms per frame only while Qt's animation driver runs. When nothing is
// animating at that moment it posts its next slice straight to the end of the event queue, and the event queue takes posted
// events before timers and frames: so the slices ran back to back and the whole shell stood still (bar swirls stopped) for
// as long as the page took to build. One running animation puts it on the frame clock, and the rest of the shell keeps moving
// in between. Nothing is drawn and nothing runs while `on` is false.
// USE: BuildPace { on: someLoader.status === Loader.Loading }
import QtQuick

QtObject {                                  // not an Item: an extra child would shift the wear seeds of its neighbours (MbPool)
    id: pace
    property bool on: false
    property int want: 0                    // CardLoaders still waiting (BuildPace { id: p; on: p.want > 0 })
    property real beat: 0
    property bool up: false                 // the clock is really ticking: start MANY Loaders on this, not on `on`. Each one that starts
    onBeatChanged: if (pace.on) pace.up = true      // before the first tick queues a slice of its own, and those run back to back
    onOnChanged: if (!pace.on) pace.up = false
    NumberAnimation on beat { running: pace.on; loops: Animation.Infinite; from: 0; to: 1; duration: 1000 }
}
