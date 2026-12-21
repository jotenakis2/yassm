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
    `${source}\nthis.api = { historyTrend, trendArrow, rateCeiling, loadScaleCeiling, bucketPeak, bucketPeaks, graphRuler, graphTicks, linePoints, lineSegments, lineSeries };`,
    context,
);

const { historyTrend, trendArrow, rateCeiling, loadScaleCeiling, bucketPeak, bucketPeaks, graphRuler, graphTicks, linePoints, lineSegments, lineSeries } = context.api;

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
check("missing older history stays steady", historyTrend(new Array(60).fill(null).concat(new Array(6).fill(50)), 6), 0);
check("null holes are not zero samples", historyTrend([10, null, 10, 10, null, 10], 6), 0);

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

console.log("load ceiling");
check("stays at 100 under the capacity", loadScaleCeiling(99.9, 100), 100);
check("steps to 120 at 100 %", loadScaleCeiling(100, 100), 120);
check("steps to 120 above 100 %", loadScaleCeiling(119.9, 100), 120);
check("steps to 150 at 120 %", loadScaleCeiling(120, 100), 150);
check("steps straight to 150 past 120 %", loadScaleCeiling(140, 120), 150);
check("stays at 120 between 100 and 120", loadScaleCeiling(110, 120), 120);
check("never falls back from 120", loadScaleCeiling(0, 120), 120);
check("never falls back from 150", loadScaleCeiling(0, 150), 150);
check("never passes 150", loadScaleCeiling(999, 150), 150);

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
    const ticks = graphTicks(36);
    const columns = [...ticks].map((glyph, index) => (glyph === " " ? -1 : index)).filter((index) => index >= 0);

    check("tick row is the plot width", ticks.length, 36);
    check("five intervals, ends included", columns.length, 6);
    check("the left tick is centred", ticks.startsWith("╵"), true);
    check("the right tick is centred", ticks.endsWith("╵"), true);
    check("every interval is seven cells", columns.map((value, index) => (index === 0 ? 0 : value - columns[index - 1])).join(","), "0,7,7,7,7,7");
}

console.log("ruler");
{
    const ruler = graphRuler(36);

    check("width", ruler.length, 36);
    check("starts at -5m", ruler.startsWith("-5m"), true);
    check("ends at 0m", ruler.endsWith("0m"), true);
    check("four interior ticks", (ruler.match(/╵/g) || []).length, 4);
    check("ticks are evenly spaced", ruler.indexOf("╵", 1), 7);
}

console.log("longer windows");
{
    // Five intervals is what a 35-cell plot spaces evenly; ten minute ticks
    // land on 3.4-cell steps and visibly jitter.
    const ticks = graphTicks(36);

    check("the tick row is the plot width", ticks.length, 36);
    check("five intervals, ends included", (ticks.match(/[╵▏▕]/g) || []).length, 6);
    check("the left tick is centred", ticks.startsWith("╵"), true);
    check("the right tick is centred", ticks.endsWith("╵"), true);
    check("the interior ticks sit on even steps", ticks.indexOf("╵", 1), 7);

    const ten = graphRuler(36, 10);

    check("10 min starts at -10m", ten.startsWith("-10m"), true);
    check("10 min ends at 0m", ten.endsWith("0m"), true);
    check("10 min leaves a blank after the label", ten[4], " ");
    check("10 min keeps the four even ticks", (ten.match(/╵/g) || []).length, 4);
    check("10 min ticks use the five-minute rhythm", ten.indexOf("╵", 1), 7);

    const fifteen = graphRuler(36, 15);

    check("15 min starts at -15m", fifteen.startsWith("-15m"), true);
    check("15 min keeps the same four ticks", (fifteen.match(/╵/g) || []).length, 4);
    check("15 min leaves a blank after the label", fifteen[4], " ");
}

console.log("line points");
{
    check("empty series has no points", linePoints([], 100, 30).length, 0);
    check("all-null series has no points", linePoints([null, undefined, NaN], 100, 30).length, 0);

    const rising = linePoints([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10], 100, 40, 0.1);

    check("one point per sample", rising.length, 11);
    check("horizontal span is the requested width", rising[0].x, 0);
    check("the last point reaches the right edge", rising[10].x, 100);
    check("the first point is at the bottom (padded)", rising[0].y > 30, true);
    check("the last point is near the top (padded)", rising[10].y < 10, true);
    check("a rising series goes up", rising[10].y < rising[0].y, true);

    const gaps = linePoints([1, null, 3], 100, 20, 0);

    check("a null gap stays null", gaps[1], null);
    check("points around a gap keep the x grid", gaps[2].x, 100);

    const flat = linePoints(new Array(20).fill(42), 100, 20, 0.1);

    check("a flat series is centered", Math.round(flat[0].y), 10);
    check("every flat point is at the same height", flat.every((point) => Math.round(point.y) === 10), true);

    const single = linePoints([5], 100, 20, 0.1);

    check("a single sample sits at the left", single.length === 1 && single[0].x === 0, true);
}

console.log("line segments");
{
    check("empty series has no segments", lineSegments([], 100, 30).length, 0);
    const flat = lineSegments(new Array(100).fill(5), 100, 20, 0.1, 10);

    check("segments are capped at the requested count", flat.length <= 10 && flat.length > 0, true);
    check("a flat line has horizontal segments", flat.every((s) => Math.abs(s.angle) < 0.001), true);
    check("a flat line has positive length", flat.every((s) => s.length > 0), true);

    const rising = lineSegments([0, 1, 2, 3, 4, 5], 100, 40, 0.1, 5);

    check("a rising line goes up (negative angle)", rising.length > 0 && rising.every((s) => s.angle < 0), true);
    check("capped at four segments for five sampled points", rising.length, 4);

    const gap = lineSegments([1, null, null, 3], 100, 20, 0.1, 4);

    check("a gap splits the line", gap.length < 3, true);

    const partial = lineSeries([null, null, null, 50, 60], 100, 20, 0.1, 5);

    check("leading nulls leave the left of the line empty", partial.segments.length > 0 && partial.segments[0].x > 40, true);

    // A one-sample spike is averaged into its time bucket instead of blinking
    // in and out as the history shifts past the bucket boundaries. The scale
    // follows the averaged curve, not the hidden raw spike.
    const spikes = [new Array(600).fill(0), new Array(600).fill(0), new Array(600).fill(0)];

    spikes[0][400] = 100;
    spikes[1][405] = 100;
    spikes[2][411] = 100;

    for (let k = 0; k < spikes.length; k++) {
        const series = lineSeries(spikes[k], 100, 20, 0.1, 50);

        check(`spike ${k} keeps a smoothed range below the raw peak`, series.max !== null && series.max > 0 && series.max < 100, true);
        check(`spike ${k} still draws its bucket`, series.segments.length > 0, true);
    }
}

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("\n0 failure");
