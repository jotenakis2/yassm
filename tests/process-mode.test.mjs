// App mode must aggregate every PID of a process name before applying the
// "Processes shown" limit: a group whose individual PIDs are all below the
// top 30 still surfaces when their sum is large.
import { readFileSync } from "node:fs";
import vm from "node:vm";

const bar = readFileSync(new URL("../BarWidget.qml", import.meta.url), "utf8");
const start = bar.indexOf("    function memoryProcessRows(content) {");
const end = bar.indexOf("    // \"you / root / others\"");

if (start < 0 || end <= start) {
    console.error("FAIL cannot slice the RAM process helpers out of BarWidget.qml");
    process.exit(1);
}

let failures = 0;

function check(label, condition) {
    if (!condition) {
        failures += 1;
        console.error(`FAIL ${label}`);
    }
}

function memoryApi(maxProcesses) {
    const root = {
        maxProcesses: maxProcesses,
        processStoreLimit: maxProcesses,
        procSnapshotMaxChars: 1048576,
        procSnapshotMaxLines: 8194,
        procSnapshotMaxProcesses: 8192,
        procSnapshotMaxLine: 4096,
        procSnapshotMaxName: 64,
        processMemory: [],
        processMemoryPids: [],
        processMemoryApps: [],
        processMemorySelfKb: 0,
        processMemoryRootKb: 0,
        processMemoryOtherKb: 0,
        applyUserTotals: function () {}
    };
    const context = vm.createContext({
        root: root,
        Yassm: { SystemMetrics: { selfUid: 1000 } }
    });

    vm.runInContext(bar.slice(start, end)
        + "\nthis.api = { applyProcessMemory: applyProcessMemory, memoryProcessRows: memoryProcessRows };", context);

    return { root: root, apply: context.api.applyProcessMemory, rows: context.api.memoryProcessRows };
}

const lines = ["--proc-snapshot-v4--"];

// 30 separate apps, each just above the worker PIDs individually.
for (let i = 0; i < 30; i++) {
    lines.push(`${100 + i}\t1000\t1\t1\t5\t${2000 + i}\t100\tapp${i}`);
}

// 35 worker PIDs of 10 KiB each: 350 KiB total, every PID below the 30 apps.
const workerPids = [];

for (let i = 0; i < 35; i++) {
    const pid = 1000 + i;

    workerPids.push(pid);
    lines.push(`${pid}\t1000\t1\t1\t5\t${3000 + i}\t10\tworker`);
}

const { root, apply, rows } = memoryApi(30);

apply(lines.join("\n"));

const topApp = root.processMemoryApps[0];

check("App mode keeps the configured row cap", root.processMemoryApps.length === 30);
check("the aggregated app surfaces above the 30 single rows", topApp !== undefined && topApp.name === "worker");
check("the app sums every PID before the cap", topApp !== undefined && topApp.value === 350);
check("the app carries every member PID", topApp !== undefined && topApp.pids.length === 35
    && topApp.pids.every((pid, index) => pid === workerPids[index]));
check("the app row is marked multi", topApp !== undefined && topApp.multi === true);
check("the multi row has no single PID", topApp !== undefined && topApp.pid === 0);
check("the multi row carries every member start time", topApp !== undefined
    && topApp.starttimes[String(workerPids[0])] === "3000"
    && topApp.starttimes[String(workerPids[34])] === "3034"
    && topApp.starttime === "");

const singleApp = root.processMemoryApps.find((entry) => entry.name === "app0");

check("a single-PID app is not marked multi", singleApp !== undefined && singleApp.multi === false);
check("a single-PID app keeps its PID", singleApp !== undefined && singleApp.pid === 100);
check("a single-PID app carries its start time", singleApp !== undefined && singleApp.starttime === "2000");
check("a single-PID app carries its starttimes map", singleApp !== undefined
    && singleApp.starttimes["100"] === "2000");

const perPidTop = root.processMemoryPids[0];

check("Per-PID mode still lists the largest single PID", perPidTop !== undefined && perPidTop.name === "app0" && perPidTop.value === 100);
check("Per-PID mode keeps the start time", perPidTop !== undefined && perPidTop.starttime === "2000");
check("Per-PID mode stays capped too", root.processMemoryPids.length === 30);

// A comm that originally held a space, a tab and a newline is flattened by
// the snapshot script; the parser accepts the row and keeps rssKb/starttime.
const rawComm = "foo bar\tbaz\nqux";
const flattenedComm = rawComm.replace(/[\t\r\n]/g, " ");
const complex = rows(`--proc-snapshot-v4--\n200\t1000\t1\t1\t5\t777\t2048\t${flattenedComm}\n`);

check("RAM snapshot accepts a flattened comm", complex !== null && complex.length === 1
    && complex[0].name === flattenedComm && complex[0].value === 2048 && complex[0].starttime === "777");

// The parser rejects a truncated v4 row whole and keeps the previous table.
const before = root.processMemoryPids.slice();

apply("--proc-snapshot-v4--\n200\t1000\t1\t1\t5\t777\t2048");

check("a truncated RAM snapshot row is refused", root.processMemoryPids.length === before.length
    && root.processMemoryPids[0].pid === before[0].pid && root.processMemoryPids[0].name === before[0].name);

// The RAM parser shares the snapshot caps with the script.
const name65 = "n".repeat(65);

check("the RAM sweep refuses a 65-character name",
    rows(`--proc-snapshot-v4--\n200\t1000\t1\t1\t5\t777\t2048\t${name65}`) === null);
check("the RAM sweep refuses a snapshot over 1 MiB",
    rows("--proc-snapshot-v4--\n" + "x".repeat(1048576)) === null);
check("the RAM sweep refuses a snapshot over 8194 lines",
    rows("--proc-snapshot-v4--" + "\n".repeat(8194)) === null);
check("the RAM sweep refuses a line over 4096 characters",
    rows("--proc-snapshot-v4--\n200\t1000\t1\t1\t5\t777\t2048\t" + "x".repeat(4100)) === null);
const manyRows = "--proc-snapshot-v4--\n" + Array.from({ length: 8193 }, function (_, index) {
    return (1000 + index) + "\t1000\t1\t1\t1\t1\t1\tw";
}).join("\n");

check("the RAM sweep refuses 8193 rows", rows(manyRows) === null);

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("process mode tests pass");
