.pragma library
// AppStageOwn.js (T-0145): what AppStage.Own has already read. One table for the whole shell, so a picture is read
// once: the second place that shows the same thing has its colour in its first frame, and a list that scrolls does
// not read its icons again. A picture with no colour in it is remembered too (""), so it is not asked twice.
var seen = {};

function has(src) { return seen[src] !== undefined; }
function get(src) { return seen[src]; }
function put(src, colour) { seen[src] = colour; }
