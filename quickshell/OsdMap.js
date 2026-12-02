.pragma library
// OsdMap: which glyph, readout and silenced flag the OSD shows for a kind and a state. Osd.qml calls it
// (and the harness drives the same functions), so the mapping that ships is the mapping that is tested.
function glyph(kind, muted, volume, micMuted, bright) {
    if (kind === "brightness")
        return "sun";   // SetGlyph has no "brightness" name (it drew the gear); "sun" is the house glyph
    if (kind === "mic")
        return micMuted ? "mic-off" : "mic";
    if (muted)
        return "vol-muted";                // the struck speaker (red)
    if (volume <= 0.004)
        return "sound-low";                // 0% unmuted: SetIcons has no bare-speaker name yet (wanted: "vol-zero"), so the lowest rung, not the struck glyph
    return volume < 0.34 ? "vol-low" : (volume < 0.67 ? "vol-mid" : "vol-high");
}
function readout(kind, muted, volume, micMuted, bright) {
    if (kind === "message")
        return "";
    if (kind === "brightness")
        return Math.round(bright * 100) + "%";
    if (kind === "mic")
        return micMuted ? "OFF" : "ON";
    return muted ? "\u2014" : Math.round(volume * 100) + "%";
}
function silenced(kind, muted, micMuted) {
    return (kind === "volume" && muted) || (kind === "mic" && micMuted);
}
