// node tests/test_vitals_model.js - VitalsModel.js is a QML `.pragma library`; load it in a vm context.
const fs = require("fs"), vm = require("vm"), path = require("path"), assert = require("assert");
const ctx = {}; vm.createContext(ctx);
vm.runInContext(fs.readFileSync(path.join(__dirname, "..", "VitalsModel.js"), "utf8").replace(/^\.pragma.*$/m, ""), ctx);
let n = 0; const ok = (c, m) => { assert.ok(c, m); n++; };
const snap = { cpu: { cores: [10, 50, 90, 5], load: [1.2, 1.0, 0.8], threads: 400 }, mem: { totalKb: 16e6, swapTotalKb: 8e6, swapUsedKb: 1e6, swapPct: 12 },
  gpu: { present: true, utilPct: 40, tempC: 60, memTotalMb: 8192, memUsedMb: 1000, powerW: 22 }, disk: { rBps: 2e6, wBps: 1e5 }, net: { rxBps: 3e5, txBps: 4e4 },
  temps: { cpuC: 70 }, nproc: 200, procs: [ { name: "alpha", cpu: 40, rssKb: 3e5 }, { name: "alpha", cpu: 10, rssKb: 2e5 }, { name: "beta", cpu: 5, rssKb: 9e5 } ] };
let h = {}; for (let i = 0; i < 5; i++) h = ctx.ingest(h, snap);
const sys = { cpuPercent: 44, cpuHist: [10, 20, 44], memPercent: 55, memHist: [50, 55], tempHist: [60, 70, 73], tempC: 73, hasTemp: true, diskPercent: 30, diskText: "8 / 20" };
const v = ctx.build({ snap: snap, hist: h, sys: sys });
ok(v.graphs.length >= 5, "graphs: processor, memory, network, disk, thermals");
for (const g of v.graphs) {
  ok(/^scale /.test(g.top), "axis note is a labelled range, not a bare number: " + g.id + " -> " + g.top);
  ok(!/^\d+\s?(%|°C)$/.test(g.top), "no bare 100% / 100C: " + g.id);
}
ok(v.graphs.find(g => g.id === "temp").top === "scale 30–100°C", "thermal axis states its 30-100 C range");
ok(v.topCpu[0].name === "alpha \u00d72" && v.topCpu[0].val === "50%", "same-named processes are summed (alpha 50 > beta 5)");
ok(v.inBand === true, "state light green when nothing is hot");
ok(ctx.build({ snap: snap, hist: h, sys: Object.assign({}, sys, { tempC: 90 }) }).inBand === false, "hot sensor turns the light off");
const empty = ctx.build({ snap: null, hist: {}, sys: {} });
ok(empty.live === false && empty.topCpu.length === 0, "no snapshot: empty top lists, not live (nothing drawn as a 0)");
ok(ctx.fmtRate(1572864) === "1.5 MB/s" && ctx.fmtKb(2097152) === "2.0 GiB", "formatters");
ok(ctx.rateTop(70000, 65536) === 75000 || ctx.rateTop(70000, 65536) > 70000 - 1, "rate axis ceiling above the peak");

// PRP-0516 / T-0309: io stall readout caps kernel io some10 by real drive busy % (excluding zram)
const findStat = (view, prefix) => view.stats.find(s => s.k.indexOf(prefix) === 0);
const withPsi = (ioSome, devices, cpuSome = 1.2) => ctx.build({
  snap: Object.assign({}, snap, {
    disk: Object.assign({}, snap.disk, devices === undefined ? {} : { devices }),
    psi: { available: true, cpu: { some10: cpuSome }, io: { some10: ioSome } }
  }),
  hist: h, sys: sys
});
let st = findStat(withPsi(48.7, [{ name: "nvme0n1", busyPct: 0.4 }]), "Stall");
ok(st && st.k === "Stall cpu\u00b7io" && st.v === "1.2 \u00b7 0.4 %", "idle drive caps io_uring some10: " + JSON.stringify(st));
st = findStat(withPsi(62.4, [{ name: "nvme0n1", busyPct: 95.0 }], 5.0), "Stall");
ok(st && st.k === "Stall cpu\u00b7io" && st.v === "5.0 \u00b7 62.4 %", "genuine storage stall preserved: " + JSON.stringify(st));
st = findStat(withPsi(90.0, [{ name: "nvme0n1", busyPct: 50.0 }], 2.0), "Stall");
ok(st && st.k === "Stall cpu\u00b7io" && st.v === "2.0 \u00b7 50.0 %", "io stall capped at busiest real drive share: " + JSON.stringify(st));
st = findStat(withPsi(90.0, [{ name: "nvme0n1", busyPct: 0.0 }, { name: "zram0", busyPct: 100.0 }]), "Stall");
ok(st && st.k === "Stall cpu\u00b7io" && st.v === "1.2 \u00b7 0.0 %", "zram excluded from driveBusy: " + JSON.stringify(st));
st = findStat(withPsi(92.0, [{ name: "nvme0n1", busyPct: 100.0, rBps: 0, wBps: 0 }], 0.5), "Stall");
ok(st && st.k === "Stall cpu\u00b7io" && st.v === "0.5 \u00b7 92.0 %", "hung drive (100% busy, 0 B/s) still reports stall: " + JSON.stringify(st));
st = findStat(withPsi(88.0, [{ name: "zram0", busyPct: 100.0 }]), "Stall");
ok(st && st.k === "Stall cpu" && st.v === "1.2 %", "zram-only devices: no io stall claimed: " + JSON.stringify(st));
st = findStat(withPsi(88.0, undefined), "Stall");
ok(st && st.k === "Stall cpu" && st.v === "1.2 %", "missing disk.devices: no raw io_uring stall claimed: " + JSON.stringify(st));

console.log("PASS " + n + " assertions");
