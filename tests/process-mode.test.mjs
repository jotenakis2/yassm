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

    vm.runInContext(bar.slice(start, end) + "\nthis.api = { applyProcessMemory: applyProcessMemory };", context);

    return { root: root, apply: context.api.applyProcessMemory };
}

const lines = [];

// 30 separate apps, each just above the worker PIDs individually.
for (let i = 0; i < 30; i++) {
    lines.push(`1000 ${100 + i} 1 app${i} 100`);
}

// 35 worker PIDs of 10 KiB each: 350 KiB total, every PID below the 30 apps.
const workerPids = [];

for (let i = 0; i < 35; i++) {
    const pid = 1000 + i;

    workerPids.push(pid);
    lines.push(`1000 ${pid} 1 worker 10`);
}

const { root, apply } = memoryApi(30);

apply(lines.join("\n"));

const topApp = root.processMemoryApps[0];

check("App mode keeps the configured row cap", root.processMemoryApps.length === 30);
check("the aggregated app surfaces above the 30 single rows", topApp !== undefined && topApp.name === "worker");
check("the app sums every PID before the cap", topApp !== undefined && topApp.value === 350);
check("the app carries every member PID", topApp !== undefined && topApp.pids.length === 35
    && topApp.pids.every((pid, index) => pid === workerPids[index]));
check("the app row is marked multi", topApp !== undefined && topApp.multi === true);
check("the multi row has no single PID", topApp !== undefined && topApp.pid === 0);

const singleApp = root.processMemoryApps.find((entry) => entry.name === "app0");

check("a single-PID app is not marked multi", singleApp !== undefined && singleApp.multi === false);
check("a single-PID app keeps its PID", singleApp !== undefined && singleApp.pid === 100);

const perPidTop = root.processMemoryPids[0];

check("Per-PID mode still lists the largest single PID", perPidTop !== undefined && perPidTop.name === "app0" && perPidTop.value === 100);
check("Per-PID mode stays capped too", root.processMemoryPids.length === 30);

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("process mode tests pass");
