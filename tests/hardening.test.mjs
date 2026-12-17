// Bounded pseudo-file parsing: oversized, truncated or malformed samples are
// refused whole so the previous values and baselines stay untouched.
import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = readFileSync(new URL("../lib/SystemMetrics.qml", import.meta.url), "utf8");

function extractFunction(name) {
    const start = source.indexOf(`    function ${name}(`);
    const open = source.indexOf("{", start);
    let depth = 0;

    if (start < 0 || open < 0) {
        throw new Error(`cannot find ${name}`);
    }

    for (let i = open; i < source.length; i++) {
        if (source[i] === "{") {
            depth += 1;
        } else if (source[i] === "}") {
            depth -= 1;

            if (depth === 0) {
                return source.slice(start, i + 1);
            }
        }
    }

    throw new Error(`cannot close ${name}`);
}

let failures = 0;

function check(label, condition) {
    if (!condition) {
        failures += 1;
        console.error(`FAIL ${label}`);
    }
}

function build(names, metrics) {
    const context = vm.createContext({
        metrics: metrics,
        Graph: { loadScaleCeiling: function (sample, scale) { return Math.max(scale, sample); } }
    });
    const code = names.map(extractFunction).join("\n") + `\nthis.api = { ${names.join(", ")} };`;

    vm.runInContext(code, context);

    return context.api;
}

// boundedLines is the common gate for every FileView parser.
{
    const metrics = {};
    const api = build(["boundedLines"], metrics);

    metrics.boundedLines = api.boundedLines;
    check("boundedLines accepts a normal snapshot", api.boundedLines("a\nb", 16, 4, 8) !== null);
    check("boundedLines rejects an oversized payload", api.boundedLines("x".repeat(17), 16, 4, 8) === null);
    check("boundedLines rejects too many lines", api.boundedLines("a\nb\nc\nd\ne", 64, 4, 8) === null);
    check("boundedLines rejects a long line", api.boundedLines("123456789", 64, 4, 8) === null);
}

// /proc/stat: dense cores only, malformed samples preserve the baseline.
{
    const metrics = {
        nproc: 2,
        cpuPercent: 12,
        kernelPercent: 3,
        previousCpuTimes: { idle: 10, kernel: 2, total: 20 },
        previousCoreTimes: [{ idle: 5, total: 10 }, { idle: 5, total: 10 }],
        corePercents: [1, 2],
        pushHistory: function () {},
        updateAlertStates: function () {}
    };
    const api = build(["boundedLines", "applyCpuTimes"], metrics);

    metrics.boundedLines = api.boundedLines;
    metrics.pushHistory = function () {};
    metrics.updateAlertStates = function () {};

    api.applyCpuTimes("cpu 20 0 2 30 0 0 0 0 0 0\ncpu0 10 0 1 15 0 0 0 0 0 0\ncpu1 10 0 1 15 0 0 0 0 0 0\nintr 1 2 3\n");

    check("a valid /proc/stat advances CPU", metrics.cpuPercent === 37.5);
    check("a valid /proc/stat keeps dense cores", metrics.corePercents.length === 2 && metrics.corePercents[0] === 37.5);

    const previous = metrics.previousCpuTimes;

    api.applyCpuTimes("cpu 999 0 0 1\ncpu0 1 1\ncpu2 1 1\n");

    check("a sparse core index is refused", metrics.previousCpuTimes === previous && metrics.cpuPercent === 37.5);
    check("a malformed /proc/stat is refused", (() => {
        const before = metrics.previousCpuTimes;

        api.applyCpuTimes("cpu nope 0 0 0\ncpu0 1 1 1 1\n");

        return metrics.previousCpuTimes === before && metrics.cpuPercent === 37.5;
    })());
    check("an oversized /proc/stat is refused", (() => {
        const before = metrics.previousCpuTimes;

        api.applyCpuTimes("cpu 1 2 3 4\n" + "x".repeat(1048577));

        return metrics.previousCpuTimes === before;
    })());
}

// /proc/loadavg: non-finite or negative values are refused.
{
    const metrics = {
        load1: 0.5,
        load5: 0.4,
        load15: 0.3,
        loadPercent: 5,
        loadGraphScale: 100,
        pushHistory: function () {},
        updateAlertStates: function () {}
    };
    const api = build(["boundedLines", "applyLoad"], metrics);

    metrics.boundedLines = api.boundedLines;
    api.applyLoad("1.25 0.75 0.50 1/234 5678\n");

    check("a valid loadavg updates the values", metrics.load1 === 1.25 && metrics.load5 === 0.75 && metrics.load15 === 0.5);
    api.applyLoad("-1 2 3\n");

    check("a negative loadavg is refused", metrics.load1 === 1.25 && metrics.load5 === 0.75);
    api.applyLoad("NaN 2 3\n");

    check("a non-finite loadavg is refused", metrics.load1 === 1.25);
    api.applyLoad("1 2 3\n" + "x".repeat(5000));

    check("an oversized loadavg is refused", metrics.load1 === 1.25);
}

// PSI: malformed fields are ignored only as missing readings, never parsed as NaN.
{
    const metrics = {};
    const api = build(["boundedLines", "applyPressure"], metrics);

    metrics.boundedLines = api.boundedLines;

    const ok = api.applyPressure("some avg10=1.25 avg60=0.50 avg300=0.10 total=123\nfull avg10=0.00 avg60=0.00 avg300=0.00 total=0\n");

    check("valid PSI values parse", ok !== null && ok.some.avg10 === 1.25 && ok.full.avg300 === 0);
    check("invalid PSI values are not parsed as numbers", api.applyPressure("some avg10=NaN avg60=.. avg300=1e9 total=1\n").some.avg10 === 0);
    check("an oversized PSI sample is refused", api.applyPressure("x".repeat(40000)) === null);
}

// Disk I/O: an oversized sample is refused before touching the previous baseline.
{
    const metrics = {
        diskReadKib: 4,
        diskWriteKib: 5,
        diskIoPrevious: { sda: { read: 1, write: 1 } },
        diskIoPreviousTime: 100,
        pushRateHistory: function () {}
    };
    const api = build(["boundedLines", "applyDiskIo"], metrics);

    metrics.boundedLines = api.boundedLines;
    metrics.pushRateHistory = function () {};

    api.applyDiskIo("x".repeat(1100000));

    check("an oversized diskstats is refused", metrics.diskReadKib === 4 && metrics.diskWriteKib === 5);
    api.applyDiskIo("   8    0 sda 1 0 2 0\n");

    check("a truncated diskstats is refused", metrics.diskReadKib === 4 && metrics.diskWriteKib === 5 && metrics.diskIoPrevious.sda.read === 1);
}

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("hardening tests pass");
