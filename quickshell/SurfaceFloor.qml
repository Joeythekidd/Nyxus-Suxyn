// SurfaceFloor — the ONE token floor every floating surface sits on.
//
// Direction A, floor mode "token": an opaque ground of Theme.elevated at
// Theme.floorAlpha, with NO sky crop. Widgets are the exception and stay
// floorless: nothing but wallpaper is ever behind a widget, so they keep the
// canonical no-floor ruling (Widgets.qml:665-700).
//
// Floating surfaces (Start, flyout, menus, toasts, OSDs, dialogs, power menu)
// sit over APP WINDOWS, which would read through. Before this existed they
// used SkyBehind — the screen-aligned sky crop — which is floor mode "b", and
// is why the wallpaper brushed through the Start panel.
//
// CutRect, not Rectangle: this floor is opaque and sits UNDER the paint, so a
// rounded Rectangle under a chamfered pane leaves an opaque notch at every
// corner. At cut 0 CutRect draws exactly what Rectangle drew.
import QtQuick

CutRect {
    id: floor
    property int cornerRadius: Theme.r3
    anchors.fill: parent
    z: -1                                  // under every painted layer, over nothing
    radius: cornerRadius
    color: Theme.soften(Theme.elevated, Theme.floorAlpha)
}
