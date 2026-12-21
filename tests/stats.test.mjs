// Tests for lib/Stats.js, run by check.sh with node (no dependency).

import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = readFileSync(new URL("../lib/Stats.js", import.meta.url), "utf8")
    .replace(/^\.pragma library\s*/, "");
const context = vm.createContext({});

vm.runInContext(`${source}\nthis.api = { samplesPerMinute, minuteAverages };`, context);

const { samplesPerMinute, minuteAverages } = context.api;
let failures = 0;

function check(label, actual, expected) {
    const ok = JSON.stringify(actual) === JSON.stringify(expected);

    if (!ok) {
        failures += 1;
    }

    console.log(`  ${ok ? "ok  " : "FAIL"} ${label}${ok ? "" : ` (got ${JSON.stringify(actual)}, want ${JSON.stringify(expected)})`}`);
}

console.log("samples per minute");
check("1 s tick", samplesPerMinute(1000), 60);
check("5 s tick", samplesPerMinute(5000), 12);
check("10 s GPU tick", samplesPerMinute(10000), 6);
check("sub-250 ms tick clamps", samplesPerMinute(100), 240);

console.log("minute buckets");
{
    // Oldest minute first in the ring: 30, 20, then 10 for the newest one.
    const values = [];

    for (let i = 0; i < 60; i++) {
        values.push(30);
    }

    for (let i = 0; i < 60; i++) {
        values.push(20);
    }

    for (let i = 0; i < 60; i++) {
        values.push(10);
    }

    check("most recent minute first", minuteAverages(values, 60, 3), [10, 20, 30]);
    check("older empty minutes stay null", minuteAverages(values, 60, 5), [10, 20, 30, null, null]);
}

console.log("partial ring");
{
    check("a short ring averages what it has", minuteAverages([2, 4, 6], 60, 2), [4, null]);
}

console.log("two series");
{
    check("directions sum per sample", minuteAverages([1, 1], 2, 1, [2, 4]), [4]);
}

console.log("missing samples");
{
    check("non-finite samples do not count", minuteAverages([10, NaN, 20], 3, 1), [15]);
    check("null and empty strings are holes, not zeros", minuteAverages([10, null, "", 20], 4, 1), [15]);
    check("mismatched second series aligns on the newest sample", minuteAverages([1, 1, 1], 3, 1, [9]), [4]);
    check("mismatched primary series also aligns on the newest sample", minuteAverages([9], 2, 2, [1, 1, 1, 1]), [5.5, 1]);
    check("symmetric short second series gives the same buckets", minuteAverages([1, 1, 1, 1], 2, 2, [9]), [5.5, 1]);
    check("a longer primary stays left-aligned under its own buckets", minuteAverages([9, 9, 9], 3, 1, [3]), [10]);
    check("empty ring has no bucket", minuteAverages([], 60, 2), [null, null]);
}

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("\n0 failure");
