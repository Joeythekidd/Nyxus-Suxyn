// VitalsModel.js - the VITALS card's data model (pure: no QML, no I/O, no colours).
//
// WHAT FEEDS IT. Two sources, both already on the machine:
//   · Sys.qml - the 2 s vitals tick the card has always read: CPU / RAM / hottest-temp / network-%
//     history (Sys.hist*, 36 samples = 72 s), the readings (memText, diskText, temps, fans).
//   · sysmon-io.py `snapshot` - the backend the Hardware app already runs (per-core CPU, per-process
//     CPU + memory, disk read/write, network down/up, GPU util + memory + power, swap, load, PSI).
//     Widgets.qml asks it once every 3 s while the card is on screen and hands every reply to
//     ingest(); 24 samples x 3 s = the same 72 s window Sys keeps.
// build() turns both into ONE view object the face draws; the face never computes anything.
//
// Every number that is absent stays absent (a missing row is left out, never drawn as a 0).
.pragma library

var CAP_SYS = 36;    // Sys.histCap
var CAP_SNAP = 24;   // 24 x 3 s = 72 s, the span of Sys.histCap x 2 s

function num(v) { var n = Number(v); return (v === null || v === undefined || isNaN(n)) ? null : n; }
function clamp01(v) { return Math.max(0, Math.min(1, v)); }

function push(arr, v, cap) {
    if (v === null || v === undefined) return arr || [];
    var next = (arr || []).slice();
    next.push(v);
    if (next.length > cap) next.splice(0, next.length - cap);
    return next;
}

// one snapshot reply -> the next history object (a new object, so a binding sees the change)
function ingest(h, j) {
    h = h || {};
    var g = j && j.gpu && j.gpu.present ? j.gpu : null;
    var gAwake = g && !g.asleep && !g.sleeping;
    var d = j && j.disk ? j.disk : {}, n = j && j.net ? j.net : {}, m = j && j.mem ? j.mem : {};
    var t = j && j.temps ? j.temps : {};
    return {
        gpu:   push(h.gpu,   g ? num(g.utilPct) : null, CAP_SNAP),
        gpuT:  push(h.gpuT,  gAwake ? num(g.tempC) : null, CAP_SNAP),
        cpuT:  push(h.cpuT,  num(t.cpuC), CAP_SNAP),
        swap:  push(h.swap,  m.swapTotalKb > 0 ? num(m.swapPct) : null, CAP_SNAP),
        rx:    push(h.rx,    num(n.rxBps), CAP_SNAP),
        tx:    push(h.tx,    num(n.txBps), CAP_SNAP),
        dr:    push(h.dr,    num(d.rBps), CAP_SNAP),
        dw:    push(h.dw,    num(d.wBps), CAP_SNAP)
    };
}

function fmtRate(bps) {
    var r = Math.max(0, bps || 0);
    if (r >= 1048576) return (r / 1048576).toFixed(r >= 10485760 ? 0 : 1) + " MB/s";
    if (r >= 1024) return Math.round(r / 1024) + " KB/s";
    return Math.round(r) + " B/s";
}
function fmtKb(kb) {
    var k = Math.max(0, kb || 0);
    if (k >= 1048576) return (k / 1048576).toFixed(1) + " GiB";
    if (k >= 1024) return Math.round(k / 1024) + " MiB";
    return Math.round(k) + " KiB";
}
function fmtMb(mb) { return fmtKb((mb || 0) * 1024); }

function maxOf(a) { var m = 0; for (var i = 0; i < a.length; i++) if (a[i] > m) m = a[i]; return m; }
function scaled(a, top) { var o = []; for (var i = 0; i < a.length; i++) o.push(clamp01(a[i] / top)); return o; }
function last(a) { return a.length ? a[a.length - 1] : 0; }

// Busiest real drive (excluding zram, which is compressed RAM), or null when unread.
function driveBusy(disk) {
    var devs = disk && Array.isArray(disk.devices) ? disk.devices : null;
    if (!devs) return null;
    var m = null;
    for (var i = 0; i < devs.length; i++) {
        var d = devs[i];
        if (!d || String(d.name || "").indexOf("zram") === 0) continue;
        var b = num(d.busyPct);
        if (b !== null) m = m === null ? b : Math.max(m, b);
    }
    return m;
}

// 0 rest, 1 near the limit, 2 at it. The thresholds are the ones the first desktop widgets (the owner approved) and the Start
// rail already use for the same reading: load 75 / 90, temperature 75 / 85 (Sys.tempNear / tempLimit), case 65 / 75.
function band(v, near, limit) { return v >= limit ? 2 : (v >= near ? 1 : 0); }
function tempBand(c) { return band(c, 75, 85); }

// a rate axis: the next "round" ceiling above the peak, never below a floor (so idle is not a full-height line)
function rateTop(peak, floor) {
    var top = Math.max(floor, peak), steps = [1, 1.5, 2, 3, 5, 7.5, 10], mag = Math.pow(10, Math.floor(Math.log(top) / Math.LN10));
    for (var i = 0; i < steps.length; i++) if (steps[i] * mag >= top) return steps[i] * mag;
    return 10 * mag;
}

// processes of the same name are one consumer ("chrome x 14"), summed
function groupProcs(procs) {
    var by = {}, out = [];
    for (var i = 0; i < procs.length; i++) {
        var p = procs[i], k = p.name || "?";
        if (!by[k]) { by[k] = { name: k, cpu: 0, rssKb: 0, n: 0 }; out.push(by[k]); }
        by[k].cpu += Number(p.cpu) || 0;
        by[k].rssKb += Number(p.rssKb) || 0;
        by[k].n += 1;
    }
    return out;
}
function label(g) { return g.n > 1 ? g.name + " \u00d7" + g.n : g.name; }

function topLists(snap, memTotalKb) {
    var empty = { cpu: [], mem: [] };
    if (!snap || !snap.procs || snap.procs.length === 0) return empty;
    var g = groupProcs(snap.procs);
    var byCpu = g.slice().sort(function (a, b) { return b.cpu - a.cpu || b.rssKb - a.rssKb; }).slice(0, 3);
    var byMem = g.slice().sort(function (a, b) { return b.rssKb - a.rssKb; }).slice(0, 3);
    var cpuTop = Math.max(100, byCpu.length ? byCpu[0].cpu : 0);
    var tot = memTotalKb > 0 ? memTotalKb : Math.max(1, byMem.length ? byMem[0].rssKb * 4 : 1);
    return {
        cpu: byCpu.map(function (r) { return { name: label(r), val: (r.cpu >= 10 ? Math.round(r.cpu) : r.cpu.toFixed(1)) + "%", frac: clamp01(r.cpu / cpuTop) }; }),
        mem: byMem.map(function (r) { return { name: label(r), val: fmtKb(r.rssKb), frac: clamp01(r.rssKb / tot) }; })
    };
}

// The chart's axis note. It is a RANGE ("scale 0-100%"), never a bare "100%" / "100 C": a bare top-of-axis
// number sat in the corner of the chart and read as a measurement (S04-26: "THERMALS 100C / MEMORY 100%").
function scaleOf(range) { return "scale " + range; }

// s = { snap, hist, sys }  (see the header). Returns the view the face draws.
function build(s) {
    var snap = s.snap || null, h = s.hist || {}, sys = s.sys || {};
    var cpu = snap && snap.cpu ? snap.cpu : {}, mem = snap && snap.mem ? snap.mem : {};
    var gpu = snap && snap.gpu && snap.gpu.present ? snap.gpu : null;
    var disk = snap && snap.disk ? snap.disk : {}, net = snap && snap.net ? snap.net : {};
    var graphs = [];

    // ── processor: CPU (Sys) and GPU (snapshot) on one 0..100 axis, with the cores under it ──
    var cpuH = sys.cpuHist || [], cpuNow = sys.cpuPercent !== undefined ? sys.cpuPercent : last(cpuH);
    var comp = { id: "compute", title: "Processor", top: scaleOf("0\u2013100%"), series: [], legend: [] };
    comp.series.push({ tone: 0, area: true, cap: CAP_SYS, pts: scaled(cpuH, 100) });
    comp.legend.push({ tone: 0, text: "CPU " + Math.round(cpuNow) + "%", band: band(cpuNow, 75, 90) });
    if (gpu && h.gpu && h.gpu.length > 1) {
        comp.series.push({ tone: 1, area: false, cap: CAP_SNAP, pts: scaled(h.gpu, 100) });
        comp.legend.push({ tone: 1, text: "GPU " + Math.round(last(h.gpu)) + "%", band: band(last(h.gpu), 75, 90) });
    }
    if (cpu.cores && cpu.cores.length > 0) {
        var cs = [], busiest = 0;
        for (var c = 0; c < cpu.cores.length; c++) { cs.push(clamp01(cpu.cores[c] / 100)); busiest = Math.max(busiest, cpu.cores[c]); }
        comp.cores = cs;
        comp.note = cs.length + " cores";
    }
    graphs.push(comp);

    // ── memory: RAM (Sys) and swap (snapshot) ──
    var ram = { id: "memory", title: "Memory", top: scaleOf("0\u2013100%"), series: [], legend: [] };
    ram.series.push({ tone: 0, area: true, cap: CAP_SYS, pts: scaled(sys.memHist || [], 100) });
    ram.legend.push({ tone: 0, text: sys.memText ? sys.memText : "RAM " + Math.round(sys.memPercent || 0) + "%", band: band(sys.memPercent || 0, 75, 90) });
    if (h.swap && h.swap.length > 1 && maxOf(h.swap) > 0) {
        ram.series.push({ tone: 1, area: false, cap: CAP_SNAP, pts: scaled(h.swap, 100) });
        ram.legend.push({ tone: 1, text: "swap " + Math.round(last(h.swap)) + "%" });
    }
    graphs.push(ram);

    // ── network: true down / up when the snapshot has them, else Sys's relative history ──
    if (h.rx && h.rx.length > 1) {
        var nTop = rateTop(Math.max(maxOf(h.rx), maxOf(h.tx || [])), 65536);
        graphs.push({ id: "net", title: "Network", note: sys.linkDetail || "", top: scaleOf("0\u2013" + fmtRate(nTop)), legend: [
            { tone: 0, text: "\u2193 " + fmtRate(last(h.rx)) }, { tone: 1, text: "\u2191 " + fmtRate(last(h.tx || [])) } ],
            series: [ { tone: 0, area: true, cap: CAP_SNAP, pts: scaled(h.rx, nTop) },
                      { tone: 1, area: false, cap: CAP_SNAP, pts: scaled(h.tx || [], nTop) } ] });
    } else if (sys.hasNet && (sys.netHist || []).length > 1) {
        graphs.push({ id: "net", title: "Network", note: sys.linkDetail || "", top: "recent peak", legend: [ { tone: 0, text: sys.netText || "" } ],
            series: [ { tone: 0, area: true, cap: CAP_SYS, pts: scaled(sys.netHist, 100) } ] });
    }

    // ── disk: read / write throughput ──
    if (h.dr && h.dr.length > 1) {
        var dTop = rateTop(Math.max(maxOf(h.dr), maxOf(h.dw || [])), 1048576);
        graphs.push({ id: "disk", title: "Disk", top: scaleOf("0\u2013" + fmtRate(dTop)), legend: [
            { tone: 0, text: "read " + fmtRate(last(h.dr)) }, { tone: 1, text: "write " + fmtRate(last(h.dw || [])) } ],
            series: [ { tone: 0, area: true, cap: CAP_SNAP, pts: scaled(h.dr, dTop) },
                      { tone: 1, area: false, cap: CAP_SNAP, pts: scaled(h.dw || [], dTop) } ] });
    }

    // ── temperature: 30..100 C, the hottest sensor (Sys) with CPU and GPU (snapshot) ──
    var tH = sys.tempHist || [];
    if (tH.length > 1 || (h.cpuT && h.cpuT.length > 1)) {
        var ax = function (a) { var o = []; for (var i = 0; i < a.length; i++) o.push(clamp01((a[i] - 30) / 70)); return o; };
        var tg = { id: "temp", title: "Thermals", top: scaleOf("30\u2013100\u00b0C"), series: [], legend: [] };
        if (tH.length > 1) tg.series.push({ tone: 2, area: false, cap: CAP_SYS, pts: ax(tH) });
        if (h.cpuT && h.cpuT.length > 1) {
            tg.series.push({ tone: 0, area: true, cap: CAP_SNAP, pts: ax(h.cpuT) });
            tg.legend.push({ tone: 0, text: "CPU " + Math.round(last(h.cpuT)) + "\u00b0", band: tempBand(last(h.cpuT)) });
        }
        // PRP-0399 / T-0344: never show a stale historical GPU temperature when the current reading
        // is absent (e.g. a sleeping dGPU with tempC === null).
        var gpuTempNow = (gpu && !gpu.asleep && !gpu.sleeping) ? num(gpu.tempC) : null;
        if (gpuTempNow !== null && h.gpuT && h.gpuT.length > 1) {
            tg.series.push({ tone: 1, area: false, cap: CAP_SNAP, pts: ax(h.gpuT) });
            tg.legend.push({ tone: 1, text: "GPU " + Math.round(gpuTempNow) + "\u00b0", band: tempBand(gpuTempNow) });
        }
        if (tH.length > 1) tg.legend.push({ tone: 2, text: "max " + Math.round(last(tH)) + "\u00b0", band: tempBand(last(tH)) });
        graphs.push(tg);
    }

    // ── battery: the history the Alienware card keeps (one sample per percent change, up to 36) ──
    if (sys.hasBattery && (sys.histBat || []).length > 1 && maxOf(sys.histBat) - Math.min.apply(null, sys.histBat) >= 2)
        graphs.push({ id: "battery", title: "Battery", top: scaleOf("0\u2013100%"), note: "per change", legend: [ { tone: 0, text: sys.batteryText || (Math.round(last(sys.histBat)) + "%") } ],
            series: [ { tone: 0, area: true, cap: CAP_SYS, pts: scaled(sys.histBat, 100) } ] });

    // ── the machine rows (a meter each; the band picks the colour) ──
    var rows = [];
    if (sys.diskText) rows.push({ label: "Storage", val: sys.diskText, v: clamp01((sys.diskPercent || 0) / 100), band: band(sys.diskPercent || 0, 75, 90) });
    if (sys.cpuFanRpm > 0) rows.push({ label: "CPU fan", val: sys.cpuFanRpm + " rpm", v: sys.cpuFanBar, band: sys.cpuFanBand || 0, warm: true });
    if (sys.gpuFanRpm > 0) rows.push({ label: "GPU fan", val: sys.gpuFanRpm + " rpm", v: sys.gpuFanBar, band: sys.gpuFanBand || 0, warm: true });
    if (sys.hasBattery) rows.push({ label: sys.batteryCharging ? "Charging" : "Battery", val: (sys.batteryText || (sys.batteryPercent + "%")).replace(" remaining", ""), v: clamp01(sys.batteryPercent / 100),
        band: sys.batteryCharging ? 0 : band(-sys.batteryPercent, -20, -10) });

    // ── the state light: green while nothing measured is hot (the Alienware card's rule, to the number) ──
    var inBand = (sys.cpuPercent || 0) < 90 && (sys.memPercent || 0) < 90 && (sys.diskPercent || 0) < 90
        && !(sys.hasGpu && sys.gpuPercent >= 90) && !(sys.hasTemp && sys.tempC >= 85)
        && !(sys.hasBattery && !sys.batteryCharging && sys.batteryPercent <= 15);

    // ── the small facts ──
    var stats = [];
    if (cpu.load && cpu.load.length === 3)
        stats.push({ k: "Load", v: cpu.load[0].toFixed(1) + " \u00b7 " + cpu.load[1].toFixed(1) + " \u00b7 " + cpu.load[2].toFixed(1) });
    if (snap && snap.nproc) stats.push({ k: "Tasks", v: snap.nproc + (cpu.threads ? " \u00b7 " + cpu.threads + " thr" : "") });
    if (mem.swapTotalKb > 0) stats.push({ k: "Swap", v: fmtKb(mem.swapUsedKb) + " / " + fmtKb(mem.swapTotalKb) });
    if (gpu && gpu.memTotalMb > 0 && gpu.memUsedMb !== null) stats.push({ k: "VRAM", v: fmtMb(gpu.memUsedMb) + " / " + fmtMb(gpu.memTotalMb) });
    if (gpu && gpu.powerW !== null && gpu.powerW !== undefined) stats.push({ k: "GPU power", v: Math.round(gpu.powerW) + " W" });
    if (net.conns && net.conns.available) stats.push({ k: "Sockets", v: net.conns.established + " open" });
    if (snap && snap.psi && snap.psi.available) {
        var ps = snap.psi;
        var cpuS = ps.cpu ? num(ps.cpu.some10) : null;
        var ioRaw = ps.io ? num(ps.io.some10) : null;
        var db = driveBusy(disk);
        var ioS = (ioRaw !== null && db !== null) ? Math.min(ioRaw, db) : null;
        if (cpuS !== null && ioS !== null)
            stats.push({ k: "Stall cpu\u00b7io", v: cpuS.toFixed(1) + " \u00b7 " + ioS.toFixed(1) + " %" });
        else if (cpuS !== null)
            stats.push({ k: "Stall cpu", v: cpuS.toFixed(1) + " %" });
        else if (ioS !== null)
            stats.push({ k: "Stall io", v: ioS.toFixed(1) + " %" });
    }

    var temps = [["RAM", sys.memTempC, 75, 85], ["Case", sys.caseTempC, 65, 75]];
    for (var t = 0; t < temps.length; t++)
        if (temps[t][1] > 0) stats.push({ k: temps[t][0] + " temp", v: temps[t][1] + "\u00b0C", band: band(temps[t][1], temps[t][2], temps[t][3]) });
    if (sys.soundText) stats.push({ k: "Sound", v: sys.soundText + (sys.soundMuted ? " (muted)" : "") });
    if (sys.btText) stats.push({ k: "Bluetooth", v: sys.btText });

    var tops = topLists(snap, mem.totalKb);
    return { graphs: graphs, rows: rows, stats: stats, topCpu: tops.cpu, topMem: tops.mem, inBand: inBand, up: sys.uptimeText || "", live: snap !== null };
}

// the one line "Copy readings" adds to the existing ones: the top consumer
function copyExtra(view) {
    var o = [];
    if (view && view.topCpu && view.topCpu.length) o.push("top CPU " + view.topCpu[0].name + " " + view.topCpu[0].val);
    if (view && view.topMem && view.topMem.length) o.push("top RAM " + view.topMem[0].name + " " + view.topMem[0].val);
    return o;
}
