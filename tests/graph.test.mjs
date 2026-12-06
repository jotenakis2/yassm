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
    `${source}\nthis.api = { historyTrend, trendArrow, bucketPeak, graphRuler };`,
    context,
);

const { historyTrend, trendArrow, bucketPeak, graphRuler } = context.api;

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
check("falling", historyTrend(series(180, (i) => 180 - i), 60), -1);
check("flat", historyTrend(series(180, () => 30), 60), 0);
check("too short", historyTrend([1, 2, 3], 60), 0);
check("empty", historyTrend([], 60), 0);
check("relative threshold on a quiet disk", historyTrend(series(120, (i) => (i < 60 ? 1.0 : 1.05)), 60), 0);
check("clear rise on a quiet disk", historyTrend(series(120, (i) => (i < 60 ? 1 : 2)), 60), 1);
check("last minute only", historyTrend(series(180, (i) => (i < 120 ? 50 : 0.5)), 60), -1);
check("30-sample GPU cadence uses one minute", historyTrend(series(30, (i) => i), 6), 1);
check("short history still compares its minute", historyTrend(series(12, (i) => i), 6), 1);

console.log("arrow");
check("up", trendArrow(1), "↗");
check("down", trendArrow(-1), "↘");
check("steady", trendArrow(0), "→");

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

console.log("ruler");
{
    const ruler = graphRuler(35);

    check("width", ruler.length, 35);
    check("starts at -5m", ruler.startsWith("-5m"), true);
    check("ends at 0m", ruler.endsWith("0m"), true);
    check("one tick per minute", (ruler.match(/╵/g) || []).length, 4);
    check("ticks are evenly spaced", ruler.indexOf("╵", 1), 7);
}

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("\n0 failure");
