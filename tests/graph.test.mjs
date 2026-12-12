// Tests for lib/Graph.js, run by check.sh with node (no dependency).
//
// The library is a QML JavaScript file (.pragma library), which node cannot
// import as a module: its source is evaluated in a VM context and the exported
// functions are read from there.

import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = readFileSync(new URL("../lib/Graph.js", import.meta.url), "utf8")
    .replace(/^\.pragma library\s*/, "");

const context = vm.createContext({});

vm.runInContext(
    `${source}\nthis.api = { historyTrend, trendArrow, rateCeiling, bucketPeak, bucketPeaks, graphRuler, graphTicks };`,
    context,
);

const { historyTrend, trendArrow, rateCeiling, bucketPeak, bucketPeaks, graphRuler, graphTicks } = context.api;

let failures = 0;

function check(label, actual, expected) {
    const ok = String(actual) === String(expected);

    if (!ok) {
        failures += 1;
    }

    console.log(`  ${ok ? "ok  " : "FAIL"} ${label}${ok ? "" : ` (got ${actual}, want ${expected})`}`);
}

const series = (count, fn) => Array.from({ length: count }, (_, index) => fn(index));

console.log("trend");
check("rising", historyTrend(series(180, (i) => i), 60), 1);
check("falling", historyTrend(series(180, (i) => 180 - i), 60), -2);
check("flat", historyTrend(series(180, () => 30), 60), 0);
check("too short", historyTrend([1, 2, 3], 60), 0);
check("empty", historyTrend([], 60), 0);
check("relative threshold on a quiet disk", historyTrend(series(120, (i) => (i < 60 ? 1.0 : 1.05)), 60), 0);
check("under a tenth stays steady", historyTrend(series(120, (i) => (i < 60 ? 100 : 109)), 60), 0);
check("a tenth is a normal rise", historyTrend(series(120, (i) => (i < 60 ? 100 : 112)), 60), 1);
check("moderate rise stays single", historyTrend(series(120, (i) => (i < 60 ? 100 : 115)), 60), 1);
check("moderate fall stays single", historyTrend(series(120, (i) => (i < 60 ? 115 : 100)), 60), -1);
check("fast fall doubles", historyTrend(series(120, (i) => (i < 60 ? 200 : 100)), 60), -2);
check("fast rise doubles", historyTrend(series(120, (i) => (i < 60 ? 100 : 250)), 60), 2);
check("high threshold is half the average", historyTrend(series(120, (i) => (i < 60 ? 100 : 190)), 60), 1);
check("clear rise on a quiet disk", historyTrend(series(120, (i) => (i < 60 ? 1 : 2)), 60), 2);
check("last minute only", historyTrend(series(180, (i) => (i < 120 ? 50 : 0.5)), 60), -2);
check("30-sample GPU cadence uses one minute", historyTrend(series(30, (i) => i), 6), 1);
check("short history still compares its minute", historyTrend(series(12, (i) => i), 6), 2);
check("idle rate stays steady", historyTrend(series(120, (i) => (i < 60 ? 5 : 10)), 60, 1000), 0);
check("30 to 60 KiB/s is still under the dead band", historyTrend(series(120, (i) => (i < 60 ? 30 : 60)), 60, 1000), 0);
check("10 to 60 KiB/s is still under the dead band", historyTrend(series(120, (i) => (i < 60 ? 10 : 60)), 60, 1000), 0);
check("500 to 900 KiB/s is still under the dead band", historyTrend(series(120, (i) => (i < 60 ? 500 : 900)), 60, 1000), 0);
check("900 to 1100 KiB/s crosses into a normal rise", historyTrend(series(120, (i) => (i < 60 ? 900 : 1100)), 60, 1000), 1);
check("700 to 1100 KiB/s is a normal rise", historyTrend(series(120, (i) => (i < 60 ? 700 : 1100)), 60, 1000), 1);
check("500 to 1000 KiB/s is a fast rise", historyTrend(series(120, (i) => (i < 60 ? 500 : 1000)), 60, 1000), 2);
check("1200 to 600 KiB/s is a fast fall", historyTrend(series(120, (i) => (i < 60 ? 1200 : 600)), 60, 1000), -2);
check("1000 to 2000 KiB/s is a fast rise", historyTrend(series(120, (i) => (i < 60 ? 1000 : 2000)), 60, 1000), 2);

console.log("arrow");
check("up", trendArrow(1), "↗");
check("down", trendArrow(-1), "↘");
check("fast up", trendArrow(2), "↑");
check("fast down", trendArrow(-2), "↓");
check("steady", trendArrow(0), "→");

console.log("rate ceiling");
check("idle floor", rateCeiling(0), 128);
check("below the floor", rateCeiling(50), 128);
check("on a power of two", rateCeiling(1024), 1024);
check("just above a power of two", rateCeiling(1025), 2048);
check("between two powers", rateCeiling(900), 1024);
check("a small burst", rateCeiling(300), 512);

console.log("bucket");
{
    const values = new Array(300).fill(0);
    values[137] = 100;

    let found = 0;

    for (let column = 0; column < 70; column++) {
        const peak = bucketPeak(values, values, column, 300, 70, false);

        if (peak.total === 100) {
            found += 1;
        }
    }

    check("a one-sample spike fills one column", found, 1);
}

{
    const values = new Array(300).fill(4);
    const other = new Array(300).fill(1);
    const peak = bucketPeak(values, other, 10, 300, 70, true);

    check("stacked: total", peak.total, 4);
    check("stacked: first series", peak.down, 3);
}

console.log("bucket peaks");
check("down and up peaks are independent", JSON.stringify(bucketPeaks([1, 5, 2], [0, 3, 4], 0, 3, 1)), JSON.stringify({ down: 5, up: 4 }));
check("a missing series reads zero", JSON.stringify(bucketPeaks([2], undefined, 0, 1, 1)), JSON.stringify({ down: 2, up: 0 }));

console.log("ticks");
{
    const ticks = graphTicks(35);

    check("tick row is the plot width", ticks.length, 35);
    check("one tick per minute, ends included", (ticks.match(/[╵▏▕]/g) || []).length, 6);
    check("the left tick hugs the plot's left edge", ticks.startsWith("▏"), true);
    check("the right tick hugs the plot's right edge", ticks.endsWith("▕"), true);
    check("interior ticks stay centred", (ticks.match(/╵/g) || []).length, 4);
}

console.log("ruler");
{
    const ruler = graphRuler(35);

    check("width", ruler.length, 35);
    check("starts at -5m", ruler.startsWith("-5m"), true);
    check("ends at 0m", ruler.endsWith("0m"), true);
    check("one tick per minute", (ruler.match(/╵/g) || []).length, 4);
    check("ticks are evenly spaced", ruler.indexOf("╵", 1), 7);
}

console.log("longer windows");
{
    const ticks = graphTicks(35, 15);

    check("15 min tick row is the plot width", ticks.length, 35);
    check("15 min keeps all sixteen ticks", (ticks.match(/[╵▏▕]/g) || []).length, 16);
    check("15 min keeps the left edge tick", ticks.startsWith("▏"), true);
    check("15 min keeps the right edge tick", ticks.endsWith("▕"), true);

    const ten = graphRuler(35, 10);

    check("10 min starts at -10m", ten.startsWith("-10m"), true);
    check("10 min ends at 0m", ten.endsWith("0m"), true);
    check("10 min leaves a blank after the label", ten[4], " ");
    check("10 min keeps the ticks that fit", (ten.match(/╵/g) || []).length, 8);

    const fifteen = graphRuler(35, 15);

    check("15 min starts at -15m", fifteen.startsWith("-15m"), true);
    check("15 min keeps the ticks the labels leave free", (fifteen.match(/╵/g) || []).length, 12);
}

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("\n0 failure");
