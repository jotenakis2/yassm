// Tests for the graph-history restore in lib/SystemMetrics.qml, run by check.sh
// with node (no dependency).
//
// SystemMetrics is a QML singleton, so node cannot import it: the three restore
// functions are sliced out of the source and evaluated against a stub `metrics`
// object shaped like the singleton properties they touch.

import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = readFileSync(new URL("../lib/SystemMetrics.qml", import.meta.url), "utf8");
const graphSource = readFileSync(new URL("../lib/Graph.js", import.meta.url), "utf8")
    .replace(/^\.pragma library\s*/, "");
const start = source.indexOf("    function restoreSeries(values, length, gap) {");
const end = source.indexOf("    function applyCpuTimes(content) {");

if (start < 0 || end < start) {
    console.error("FAIL cannot slice the restore functions out of SystemMetrics.qml");
    process.exit(1);
}

const functions = source.slice(start, end);
let failures = 0;

function check(label, actual, expected) {
    const ok = String(actual) === String(expected);

    if (!ok) {
        failures += 1;
    }

    console.log(`  ${ok ? "ok  " : "FAIL"} ${label}${ok ? "" : ` (got ${actual}, want ${expected})`}`);
}

function freshMetrics(bootId) {
    return {
        bootId: bootId,
        pendingHistory: null,
        historySeconds: 300,
        historyLength: 300,
        fastIntervalMs: 1000,
        gpuSampleInterval: 10000,
        gpuHistoryLength: 30,
        gpuHistory: [],
        cpuHistory: [],
        memoryHistory: [],
        loadHistory: [],
        loadGraphScale: 100,
        diskReadHistory: [],
        diskWriteHistory: [],
        netRxHistory: [],
        netTxHistory: [],
        tempHistory: [],
        powerOutHistory: [],
        powerInHistory: [],
        swapHistory: []
    };
}

function load(metrics) {
    const context = vm.createContext({
        metrics: metrics,
        Date: Date,
        historySeconds: metrics.historySeconds,
        historyLength: metrics.historyLength,
        fastIntervalMs: metrics.fastIntervalMs,
        gpuSampleInterval: metrics.gpuSampleInterval,
        gpuHistoryLength: metrics.gpuHistoryLength
    });

    vm.runInContext(`${graphSource}\nvar Graph = { loadScaleCeiling };\n${functions}\nthis.api = { restoreSeries, restoreHistories, applyPendingHistory };`, context);

    // The QML singleton calls its own functions through `metrics`, so the stub
    // needs them too.
    metrics.restoreSeries = context.api.restoreSeries;
    metrics.restoreHistories = context.api.restoreHistories;
    metrics.applyPendingHistory = context.api.applyPendingHistory;

    return context.api;
}

const series = (value) => ({ cpu: [value], memory: [value], load: [value] });

console.log("same boot");
{
    const metrics = freshMetrics("boot-a");
    const api = load(metrics);

    api.restoreHistories({ savedAt: Date.now(), boot: "boot-a", series: series(42) });

    check("series restored", metrics.cpuHistory.length, 300);
    check("newest sample on the right", metrics.cpuHistory[299], 42);
    check("missing history stays empty, not zero", metrics.cpuHistory[0], null);
    check("no zero padding before the first sample", metrics.cpuHistory.filter(function (value) {
        return value === 0;
    }).length, 0);
    check("history consumed", metrics.pendingHistory, null);
}

console.log("sticky load frame");
{
    const metrics = freshMetrics("boot-a");
    const api = load(metrics);

    api.restoreHistories({ savedAt: Date.now(), boot: "boot-a", series: { load: [120] } });
    check("a restored 120 % peak sets the 150 % frame", metrics.loadGraphScale, 150);
    api.restoreHistories({ savedAt: Date.now(), boot: "boot-a", series: { load: [20] } });
    check("a later quiet restore keeps the frame", metrics.loadGraphScale, 150);
}

console.log("outage");
{
    const metrics = freshMetrics("boot-a");
    const api = load(metrics);

    // A full window saved twenty seconds ago: the shell was down for a while.
    // The outage is a rest, not a drop to zero.
    const window = [];

    for (let i = 1; i <= 300; i++) {
        window.push(1 + (i % 99));
    }

    api.restoreHistories({ savedAt: Date.now() - 20000, boot: "boot-a", series: { cpu: window } });

    check("the newest sample survives the outage", metrics.cpuHistory[299], 4);
    check("the outage repeats the last sample", metrics.cpuHistory.slice(-20).filter(function (value) {
        return value === 4;
    }).length, 20);
    check("the outage holds no zero", metrics.cpuHistory.filter(function (value) {
        return value === 0;
    }).length, 0);
}

console.log("other boot");
{
    const metrics = freshMetrics("boot-b");
    const api = load(metrics);

    api.restoreHistories({ savedAt: Date.now(), boot: "boot-a", series: series(42) });

    check("series ignored", metrics.cpuHistory.length, 0);
    check("nothing left pending", metrics.pendingHistory, null);
}

console.log("file without a boot id");
{
    const metrics = freshMetrics("boot-a");
    const api = load(metrics);

    api.restoreHistories({ savedAt: Date.now(), series: series(42) });

    check("series ignored", metrics.cpuHistory.length, 0);
}

console.log("boot id not loaded yet");
{
    const metrics = freshMetrics("");
    const api = load(metrics);

    api.restoreHistories({ savedAt: Date.now(), boot: "boot-a", series: series(42) });

    check("series left empty", metrics.cpuHistory.length, 0);
    check("file held aside", metrics.pendingHistory !== null, true);

    api.applyPendingHistory();

    check("still empty while the id is unknown", metrics.cpuHistory.length, 0);

    metrics.bootId = "boot-a";
    api.applyPendingHistory();

    check("restored once the id matches", metrics.cpuHistory[299], 42);
}

console.log("stale file");
{
    const metrics = freshMetrics("boot-a");
    const api = load(metrics);

    api.restoreHistories({ savedAt: Date.now() - 301000, boot: "boot-a", series: series(42) });

    check("series ignored", metrics.cpuHistory.length, 0);
}

console.log("oversized series");
{
    const metrics = freshMetrics("boot-a");
    const api = load(metrics);
    const huge = new Array(20000).fill(7);

    api.restoreHistories({ savedAt: Date.now(), boot: "boot-a", series: { cpu: huge } });

    check("keeps the ring length", metrics.cpuHistory.length, 300);
    check("keeps the newest samples", metrics.cpuHistory[299], 7);
}

console.log("temperature history bounds");
{
    const metrics = freshMetrics("boot-a");
    const api = load(metrics);

    api.restoreHistories({ savedAt: Date.now(), boot: "boot-a", series: { temp: [-201, -150] } });

    check("a -150 °C reading is restored", metrics.tempHistory[299], -150);
    check("a -201 °C reading is rejected", metrics.tempHistory.indexOf(-201), -1);
}

console.log("gpu");
{
    const metrics = freshMetrics("boot-a");
    const api = load(metrics);

    api.restoreHistories({ savedAt: Date.now(), boot: "boot-a", gpu: [71], gpuIntervalMs: 10000 });

    check("gpu restored", metrics.gpuHistory.length, metrics.gpuHistoryLength);
    check("gpu newest sample on the right", metrics.gpuHistory[metrics.gpuHistoryLength - 1], 71);
}

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("\n0 failure");
