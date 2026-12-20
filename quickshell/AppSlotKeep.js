// The registry of every AppSlot (AppSlot.qml): AppPolicy.qml walks it when the shell's memory is under pressure.
// (perf-memory-keep-1213: this file used to say which ONE closed app lingers; now every closed app stays built until the
// policy in AppPolicy.qml lets it go.)
.pragma library

var slots = [];

function add(slot) { if (slots.indexOf(slot) < 0) slots.push(slot); }
function forget(slot) { var i = slots.indexOf(slot); if (i >= 0) slots.splice(i, 1); }
