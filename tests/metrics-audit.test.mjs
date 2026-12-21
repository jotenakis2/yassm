// Tests for the audit fixes in lib/SystemMetrics.qml, run by check.sh with
// node (no dependency). The QML singleton cannot be imported by node, so the
// pure functions under test are sliced out of the source and evaluated in a
// vm context against a metrics stub.
import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = readFileSync(new URL("../lib/SystemMetrics.qml", import.meta.url), "utf8");
let failures = 0;

function check(label, condition) {
    if (!condition) {
        failures += 1;
        console.error(`FAIL ${label}`);
    }
}

function checkEqual(label, actual, expected) {
    const ok = JSON.stringify(actual) === JSON.stringify(expected);

    if (!ok) {
        failures += 1;
        console.error(`FAIL ${label} (got ${JSON.stringify(actual)}, want ${JSON.stringify(expected)})`);
    }
}

function extractFunction(name) {
    const start = source.indexOf(`    function ${name}(`);
    const open = source.indexOf("{", start);

    if (start < 0 || open < 0) {
        throw new Error(`cannot find ${name}`);
    }

    let depth = 0;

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

function sliceAt(marker) {
    const start = source.indexOf(marker);
    const open = source.indexOf("{", start);

    if (start < 0 || open < 0) {
        throw new Error(`cannot find ${marker}`);
    }

    let depth = 0;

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

    throw new Error(`cannot close ${marker}`);
}

function build(names, metrics, extra) {
    const context = vm.createContext(Object.assign({
        metrics: metrics,
        Date: Date,
        Number: Number,
        Math: Math,
        Object: Object,
        String: String,
        JSON: JSON,
        Array: Array
    }, extra || {}));

    vm.runInContext(names.map(extractFunction).join("\n") + `\nthis.api = { ${names.join(", ")} };`, context);

    for (const name of names) {
        metrics[name] = context.api[name];
    }

    return context.api;
}

console.log("GPU gate JSON");
{
    const metrics = { gpuGateInputs: {}, gpuProcEnabled: true };
    const api = build(["gpuGate", "publishGpuGate", "removeGpuGate", "gpuProcGate"], metrics);
    const path = "/sys/class/drm/card1/device";
    const amdPath = "/sys/class/drm/card0/device";

    api.publishGpuGate(path, {
        kind: "nvidia",
        driver: "nvidia",
        controlAuto: true,
        status: "active",
        delayMs: 5000,
        openedAt: 1000
    });

    checkEqual("NVIDIA auto inside the window is allowed with its launch time",
        api.gpuProcGate(1200), { [path]: { a: 1, at: 1200 } });
    checkEqual("NVIDIA auto inside the cooldown is omitted",
        api.gpuProcGate(4000), {});
    checkEqual("NVIDIA auto after the cooldown is omitted until a new window opens",
        api.gpuProcGate(7000), {});
    check("gpuGate still asks for a new window after the cooldown",
        api.gpuGate("nvidia", "nvidia", true, "active", 5000, 1000, 7000).reopen === true);

    api.publishGpuGate(path, {
        kind: "nvidia",
        driver: "nvidia",
        controlAuto: true,
        status: "active",
        delayMs: 5000,
        openedAt: 0
    });
    checkEqual("NVIDIA auto with no window yet is never allowed from cooldown",
        api.gpuProcGate(7000), {});

    api.publishGpuGate(path, {
        kind: "nvidia",
        driver: "nvidia",
        controlAuto: true,
        status: "suspended",
        delayMs: 5000,
        openedAt: 1000
    });
    checkEqual("NVIDIA asleep is reported asleep", api.gpuProcGate(1200), { [path]: { s: 1 } });

    api.publishGpuGate(path, {
        kind: "nvidia",
        driver: "nvidia",
        controlAuto: true,
        status: "resuming",
        delayMs: 5000,
        openedAt: 1000
    });
    checkEqual("NVIDIA auto resuming is refused, not asleep",
        api.gpuGate("nvidia", "nvidia", true, "resuming", 5000, 1000, 1200),
        { allowed: false, reopen: false, asleep: false });
    checkEqual("NVIDIA auto resuming is omitted from the collector gate",
        api.gpuProcGate(1200), {});

    api.publishGpuGate(path, {
        kind: "nvidia",
        driver: "nvidia",
        controlAuto: true,
        status: "unsupported",
        delayMs: 5000,
        openedAt: 0
    });
    checkEqual("NVIDIA unsupported runtime PM is allowed",
        api.gpuProcGate(1200), { [path]: { a: 1, at: 1200 } });

    metrics.gpuGateInputs = {};
    api.publishGpuGate(amdPath, {
        kind: "sysfs",
        driver: "amdgpu",
        controlAuto: false,
        status: "active",
        delayMs: 5000,
        openedAt: 0
    });
    checkEqual("AMD amdgpu with control=on is always allowed",
        api.gpuProcGate(1200), { [amdPath]: { a: 1, at: 1200 } });

    api.publishGpuGate(amdPath, {
        kind: "sysfs",
        driver: "amdgpu",
        controlAuto: true,
        status: "active",
        delayMs: 5000,
        openedAt: 1000
    });
    checkEqual("AMD auto active inside the window is allowed",
        api.gpuProcGate(1200), { [amdPath]: { a: 1, at: 1200 } });
    checkEqual("AMD auto active in the cooldown is omitted",
        api.gpuProcGate(4000), {});
    checkEqual("AMD auto active after the cooldown is omitted until reopened",
        api.gpuProcGate(7000), {});

    api.publishGpuGate(amdPath, {
        kind: "sysfs",
        driver: "amdgpu",
        controlAuto: true,
        status: "suspended",
        delayMs: 5000,
        openedAt: 1000
    });
    checkEqual("AMD auto asleep is reported asleep",
        api.gpuProcGate(1200), { [amdPath]: { s: 1 } });

    api.publishGpuGate(amdPath, {
        kind: "sysfs",
        driver: "amdgpu",
        controlAuto: true,
        status: "resuming",
        delayMs: 5000,
        openedAt: 1000
    });
    checkEqual("AMD auto resuming is refused, not asleep",
        api.gpuGate("sysfs", "amdgpu", true, "resuming", 5000, 1000, 1200),
        { allowed: false, reopen: false, asleep: false });
    checkEqual("AMD auto resuming is omitted from the collector gate",
        api.gpuProcGate(1200), {});

    api.publishGpuGate(amdPath, {
        kind: "sysfs",
        driver: "amdgpu",
        controlAuto: true,
        status: "unsupported",
        delayMs: 5000,
        openedAt: 0
    });
    checkEqual("AMD unsupported runtime PM is allowed",
        api.gpuProcGate(1200), { [amdPath]: { a: 1, at: 1200 } });

    api.publishGpuGate(amdPath, {
        kind: "sysfs",
        driver: "amdgpu",
        controlAuto: false,
        status: "suspended",
        delayMs: 5000,
        openedAt: 1000
    });
    checkEqual("AMD control=on with status suspended is asleep",
        api.gpuProcGate(1200), { [amdPath]: { s: 1 } });

    api.publishGpuGate(amdPath, {
        kind: "sysfs",
        driver: "amdgpu",
        controlAuto: true,
        status: "active",
        delayMs: 5000,
        openedAt: 1000
    });
    api.removeGpuGate(amdPath);
    checkEqual("a removed card entry falls back to cooldown",
        api.gpuProcGate(1200), {});
}

console.log("GPU process merge");
{
    const metrics = { gpuProcessRows: {}, processLimit: 10 };
    const api = build(["validStarttime", "validStarttimes", "applyGpuProcesses"], metrics);

    metrics.gpuProcessRows = {
        "slot-a": [{ name: "oldA", pid: 1, uid: 0, util: 1, memKb: 1, count: 1, pids: [1] }],
        "slot-b": [{ name: "oldB", pid: 2, uid: 0, util: 1, memKb: 1, count: 1, pids: [2] }],
        "slot-c": [{ name: "oldC", pid: 3, uid: 0, util: 1, memKb: 1, count: 1, pids: [3] }],
        "slot-d": [{ name: "oldD", pid: 4, uid: 0, util: 1, memKb: 1, count: 1, pids: [4] }]
    };

    api.applyGpuProcesses(JSON.stringify({
        slots: {
            "slot-a": [{ name: "newA", pid: 7, uid: 0, pids: [7], count: 1, util: 10, memKb: 2, starttimes: { "7": "777" } }],
            "slot-e": [
                { name: "newE", pid: 8, uid: 1000, pids: [8, 9], count: 2, util: 20, memKb: 3, starttimes: { "8": "888", "9": "-5" } },
                { name: "badStart", pid: 10, uid: 1000, pids: [10], count: 1, util: 5, memKb: 1, starttimes: "not-an-object" },
                { name: "zeroStart", pid: 11, uid: 1000, pids: [11], count: 1, util: 5, memKb: 1, starttimes: { "11": "0" } }
            ]
        },
        held: { "slot-b": "cooldown", "slot-c": "asleep", "slot-f": "asleep" }
    }));

    const rows = metrics.gpuProcessRows;
    check("a fresh slot replaces its rows", rows["slot-a"].length === 1 && rows["slot-a"][0].name === "newA");
    check("a cooled-down slot keeps its previous rows", rows["slot-b"].length === 1 && rows["slot-b"][0].name === "oldB");
    check("an asleep slot clears its rows", Array.isArray(rows["slot-c"]) && rows["slot-c"].length === 0);
    check("a slot held asleep with no previous rows is empty", Array.isArray(rows["slot-f"]) && rows["slot-f"].length === 0);
    check("a slot in neither list is dropped", !Object.prototype.hasOwnProperty.call(rows, "slot-d"));
    check("a new slot is added", Array.isArray(rows["slot-e"]) && rows["slot-e"].length === 3);

    const single = rows["slot-a"][0];
    check("a single-PID GPU row gets starttime", single.starttime === "777");
    checkEqual("a single-PID GPU row keeps its starttimes map", single.starttimes, { "7": "777" });

    const multi = rows["slot-e"][0];
    check("a multi-PID GPU row gets its pid starttime", multi.starttime === "888");
    checkEqual("a multi-PID GPU row keeps valid ticks and turns a negative one into empty",
        multi.starttimes, { "8": "888", "9": "" });

    const bad = rows["slot-e"][1];
    check("a non-object starttimes map leaves starttime empty", bad.starttime === "");
    checkEqual("a non-object starttimes map gives an empty entry per pid", bad.starttimes, { "10": "" });

    const zero = rows["slot-e"][2];
    check("a start time of 0 is legitimate", zero.starttime === "0" && zero.starttimes["11"] === "0");

    checkEqual("validStarttimes keeps canonical digits and 0, rejects the rest",
        api.validStarttimes({ "5": "123", "6": "-5", "7": "abc", "8": "0", "9": "0123" }),
        { "5": "123", "6": "", "7": "", "8": "0", "9": "" });
    checkEqual("validStarttimes rejects a non-object", api.validStarttimes("bad"), {});
    check("validStarttime accepts 0", api.validStarttime("0") === "0");
    check("validStarttime accepts canonical digits", api.validStarttime("12345") === "12345");
    check("validStarttime rejects an empty start time", api.validStarttime("") === "");
    check("validStarttime rejects leading zeros", api.validStarttime("0123") === "");
    check("validStarttime rejects garbage", api.validStarttime("12a") === "");
    check("validStarttime rejects a non-string", api.validStarttime(123) === "");

    api.applyGpuProcesses("");
    check("empty output clears everything", Object.keys(metrics.gpuProcessRows).length === 0);

    metrics.gpuProcessRows = { "slot-b": [{ name: "oldB" }] };
    api.applyGpuProcesses("not json");
    check("malformed output clears everything", Object.keys(metrics.gpuProcessRows).length === 0);
}

console.log("systemd counts");
{
    const metrics = { systemdStats: null };
    const api = build(["boundedLines", "applySystemdStats"], metrics);

    api.applySystemdStats("system\t3\t2\t4\t1\nuser\t5\t4\t6\t2\n");
    checkEqual("a good line is parsed",
        metrics.systemdStats,
        {
            system: { serviceActive: 3, serviceRunning: 2, timerActive: 4, timerRunning: 1 },
            user: { serviceActive: 5, serviceRunning: 4, timerActive: 6, timerRunning: 2 }
        });

    api.applySystemdStats("system\t3\t2\t4\t1\nuser\t-1\t-1\t-1\t-1\n");
    checkEqual("a -1 line is stored as unknown",
        metrics.systemdStats.user,
        { serviceActive: -1, serviceRunning: -1, timerActive: -1, timerRunning: -1 });
    checkEqual("the other scope keeps its new reading",
        metrics.systemdStats.system,
        { serviceActive: 3, serviceRunning: 2, timerActive: 4, timerRunning: 1 });

    api.applySystemdStats("system\t7\t6\t8\t5\n");
    checkEqual("a missing scope is unknown, not the previous reading",
        metrics.systemdStats.user,
        { serviceActive: -1, serviceRunning: -1, timerActive: -1, timerRunning: -1 });
    checkEqual("the present scope is updated",
        metrics.systemdStats.system,
        { serviceActive: 7, serviceRunning: 6, timerActive: 8, timerRunning: 5 });

    api.applySystemdStats("");
    checkEqual("empty output makes both scopes unknown",
        metrics.systemdStats.system,
        { serviceActive: -1, serviceRunning: -1, timerActive: -1, timerRunning: -1 });

    const initial = source.slice(source.indexOf("    property var systemdStats: ({"), source.indexOf("    property var networkProcRows: []"));
    check("the initial systemd stats are unknown in both scopes",
        (initial.match(/-1/g) || []).length === 8 && initial.indexOf("serviceActive: 0") < 0);
}

console.log("GPU re-detection");
{
    const metrics = {
        gpuDescriptors: [],
        gpuDescriptorSignature: "",
        gpuGateInputs: {},
        gpuState: {},
        gpuCards: [],
        gpuPrimaryId: "gpu",
        gpuDetailNonce: 0,
        gpuKind: "none",
        gpuPath: "",
        gpuCommand: "",
        gpuCommandActive: "",
        gpuMemoryPath: "",
        gpuUmaUsedKb: 0,
        gpuUmaMaxKb: 0,
        gpuVramUsedKb: 0,
        gpuVramTotalKb: 0,
        gpuTemperatureC: 0,
        gpuPowerW: 0,
        gpuPowerMw: 0,
        gpuBusyNs: -1,
        gpuBusyAt: 0,
        gpuMemoryEnabled: false,
        gpu: null,
        syncGpuCards: function () {}
    };
    const context = vm.createContext({
        metrics: metrics,
        Qt: { callLater: function () {} },
        Date: Date,
        Number: Number,
        Math: Math,
        Object: Object,
        String: String,
        JSON: JSON,
        Array: Array
    });

    vm.runInContext(`${extractFunction("applyGpuDetection")}\nthis.api = { applyGpuDetection };`, context);
    const api = context.api;

    api.applyGpuDetection({
        primary: "gpu",
        cards: [
            {
                id: "gpu", kind: "sysfs", driver: "amdgpu", slot: "0000:03:00.0",
                path: "/sys/class/drm/card0/device/gpu_busy_percent",
                vramTotalBytes: "4294967296", sysfs: "/sys/class/drm/card0/device"
            },
            {
                id: "gpu2", kind: "sysfs", driver: "amdgpu", slot: "0000:04:00.0",
                path: "/sys/class/drm/card1/device/gpu_busy_percent",
                vramTotalBytes: "8589934592", sysfs: "/sys/class/drm/card1/device"
            }
        ]
    });

    const firstTotal = metrics.gpuDescriptors[0].vramTotalKb;
    const secondTotal = metrics.gpuDescriptors[1].vramTotalKb;
    const signature = metrics.gpuDescriptorSignature;
    const published = { "/sys/class/drm/card0/device": { kind: "sysfs" } };

    metrics.gpuGateInputs = published;
    api.applyGpuDetection({
        primary: "gpu",
        cards: [
            {
                id: "gpu", kind: "sysfs", driver: "amdgpu", slot: "0000:03:00.0",
                path: "/sys/class/drm/card0/device/gpu_busy_percent",
                sysfs: "/sys/class/drm/card0/device"
            },
            {
                id: "gpu2", kind: "sysfs", driver: "amdgpu", slot: "0000:04:00.0",
                path: "/sys/class/drm/card1/device/gpu_busy_percent",
                sysfs: "/sys/class/drm/card1/device"
            }
        ]
    });

    check("a re-detection without vramTotalBytes keeps the previous VRAM", firstTotal === 4294967296 / 1024
        && secondTotal === 8589934592 / 1024);
    check("the unchanged topology keeps its signature", metrics.gpuDescriptorSignature === signature);
    check("an unchanged topology does not reset the published gate inputs",
        metrics.gpuGateInputs === published);

    api.applyGpuDetection({
        cards: [
            {
                id: "gpu", kind: "sysfs", driver: "amdgpu", slot: "0000:05:00.0",
                path: "/new/path", sysfs: "/sys/class/drm/card0/device"
            }
        ]
    });

    check("a card at another slot does not inherit the removed card's VRAM",
        metrics.gpuDescriptors[0].vramTotalKb === 0);
    check("a changed descriptor list resets the published gate inputs",
        Object.keys(metrics.gpuGateInputs).length === 0);

    metrics.gpuDescriptors = [{ id: "gpu", slot: "", vramTotalKb: 2048 }];
    metrics.gpuDescriptorSignature = "";
    api.applyGpuDetection({
        cards: [
            {
                id: "gpu", kind: "sysfs", driver: "amdgpu", path: "/only/path",
                sysfs: "/sys/class/drm/card0/device"
            }
        ]
    });
    check("a slotless card matched by id to another slotless card keeps its VRAM",
        metrics.gpuDescriptors[0].vramTotalKb === 2048);
}

console.log("swap device escapes");
{
    const sanitizeSource = readFileSync(new URL("../lib/Sanitize.js", import.meta.url), "utf8")
        .replace(/^\.pragma library\s*/, "");
    const sanitizeContext = vm.createContext({});

    vm.runInContext(`${sanitizeSource}\nthis.Sanitize = { clean };`, sanitizeContext);
    const metrics = { swapDevices: [], zramDevices: [] };
    const api = build(["boundedLines", "applySwapDevices"], metrics, { Sanitize: sanitizeContext.Sanitize });

    api.applySwapDevices([
        "NAME TYPE SIZE USED",
        "\\040space\\011tab\\012nl\\134bs\tpartition\t1024\t0\t0",
        "\\134012\tpartition\t1024\t0\t0"
    ].join("\n"));

    checkEqual("kernel octal escapes decode in one pass",
        metrics.swapDevices.map(function (device) { return device.name; }),
        [" space tab nl\\bs", "\\012"]);
}

console.log("tempHistory bounds");
{
    const metrics = { historyLength: 5, tempHistory: [], cpuHistory: [], loadHistory: [] };
    const api = build(["pushHistory"], metrics);

    api.pushHistory("tempHistory", 105);
    check("105 °C is kept", metrics.tempHistory[metrics.tempHistory.length - 1] === 105);

    api.pushHistory("tempHistory", -5);
    check("-5 °C is kept", metrics.tempHistory[metrics.tempHistory.length - 1] === -5);

    api.pushHistory("tempHistory", -150);
    check("-150 °C is kept", metrics.tempHistory[metrics.tempHistory.length - 1] === -150);

    api.pushHistory("tempHistory", 301);
    check("above 300 °C clamps to 300", metrics.tempHistory[metrics.tempHistory.length - 1] === 300);

    api.pushHistory("tempHistory", -201);
    check("below -200 °C clamps to -200", metrics.tempHistory[metrics.tempHistory.length - 1] === -200);

    api.pushHistory("cpuHistory", 105);
    check("other histories still clamp to 100", metrics.cpuHistory[metrics.cpuHistory.length - 1] === 100);

    api.pushHistory("cpuHistory", -5);
    check("other histories still clamp to 0", metrics.cpuHistory[metrics.cpuHistory.length - 1] === 0);

    api.pushHistory("loadHistory", 120, 150);
    check("the LOAD cap still allows 120 %", metrics.loadHistory[metrics.loadHistory.length - 1] === 120);
}

console.log("network process start times");
{
    const metrics = { networkProcRows: [], networkProcPrevious: {}, networkProcPreviousAt: 0, fastIntervalMs: 2000, processLimit: 10 };
    const api = build(["validStarttime", "validStarttimes", "applyNetworkProcs"], metrics, {
        Date: { now: function () { return 10000; } }
    });

    metrics.networkProcPreviousAt = 9000;
    metrics.networkProcPrevious = {
        "1": { sent: 100, recv: 100 },
        "2": { sent: 100, recv: 100 },
        "3": { sent: 100, recv: 100 },
        "4": { sent: 100, recv: 100 }
    };
    api.applyNetworkProcs(JSON.stringify([
        { inode: "1", pid: 100, uid: 1000, name: "firefox", start: "111", sent: 200, recv: 300, established: true },
        { inode: "2", pid: 200, uid: 1000, name: "firefox", start: "222", sent: 300, recv: 500, established: false },
        { inode: "3", pid: 300, uid: 1000, name: "badstart", start: "-5", sent: 200, recv: 250, established: false },
        { inode: "4", pid: 400, uid: 1000, name: "leadingzero", start: "0123", sent: 200, recv: 250, established: false }
    ]));

    const firefox = metrics.networkProcRows.find(function (row) {
        return row.name === "firefox";
    });
    const bad = metrics.networkProcRows.find(function (row) {
        return row.name === "badstart";
    });
    const leadingZero = metrics.networkProcRows.find(function (row) {
        return row.name === "leadingzero";
    });

    check("grouped network rows carry every pid start time",
        firefox && firefox.pid === 100 && firefox.multi === true
        && firefox.pids.join(",") === "100,200");
    checkEqual("the multi-PID network row keeps its starttimes map",
        firefox ? firefox.starttimes : null, { "100": "111", "200": "222" });
    check("the multi-PID network row carries its own pid starttime",
        firefox && firefox.starttime === "111");
    check("an invalid network start time becomes empty",
        bad && bad.starttime === "" && bad.starttimes["300"] === "");
    check("a leading-zero network start time becomes empty",
        leadingZero && leadingZero.starttime === "" && leadingZero.starttimes["400"] === "");
}

console.log("GPU gate fail-closed and launch wiring");
{
    const finishRead = sliceAt("            function finishRead() {");
    const gateSettled = sliceAt("            function gateSettled(bit, ok) {");
    const requestRead = sliceAt("            function requestRead(mainPart, detailPart) {");
    const publishGate = sliceAt("            function publishGate() {");
    const gateDecision = sliceAt("            // Fallback only: normally the three load handlers above call");

    check("finishRead refuses an incomplete or failed gate request",
        finishRead.indexOf("if (gateAnswered !== 7 || gateFailed) {") >= 0
        && finishRead.indexOf("pendingMain = false;") >= 0
        && finishRead.indexOf("pendingDetails = false;") >= 0);
    check("finishRead evaluates gpuGate after the guard",
        finishRead.indexOf("if (gateAnswered !== 7 || gateFailed) {") < finishRead.indexOf("metrics.gpuGate(cardKind"));
    check("a reopened window starts the GPU collector at once",
        finishRead.indexOf("metrics.gpuProcEnabled && !gpuProcProcess.running") >= 0
        && finishRead.indexOf("metrics.launchGpuProc();") >= 0);
    check("a gate file answer is tracked per file with its success flag",
        source.indexOf("gateSettled(1, true)") >= 0 && source.indexOf("gateSettled(1, false)") >= 0
        && source.indexOf("gateSettled(2, true)") >= 0 && source.indexOf("gateSettled(2, false)") >= 0
        && source.indexOf("gateSettled(4, true)") >= 0 && source.indexOf("gateSettled(4, false)") >= 0);
    check("a duplicate gate answer is ignored for the bit count",
        gateSettled.indexOf("if ((gateAnswered & bit) !== 0) {") >= 0);
    check("a failed gate load is recorded",
        gateSettled.indexOf("if (!ok) {") >= 0 && gateSettled.indexOf("gateFailed = true;") >= 0);
    check("gate pending decrements only while positive",
        gateSettled.indexOf("if (gatePending > 0) {") >= 0);
    check("gate load failures keep the previous gate values",
        source.indexOf("gpuCardDelegate.gateAuto = false;") < 0
        && source.indexOf("gpuCardDelegate.gateStatus = \"\";") < 0
        && source.indexOf("gpuCardDelegate.gateDelayMs = 5000;") < 0);
    check("successful gate loads still populate the gate values",
        source.indexOf("gpuCardDelegate.gateAuto = String(text()).trim() === \"auto\";") >= 0
        && source.indexOf("gpuCardDelegate.gateStatus = String(text()).trim();") >= 0
        && source.indexOf("gpuCardDelegate.gateDelayMs = Number.isFinite(value) && value >= 0 ? value : 5000;") >= 0);
    check("the live gate inputs are published only after all three files answered",
        publishGate.indexOf("if (gateAnswered !== 7 || gateFailed) {") >= 0
        && publishGate.indexOf("metrics.removeGpuGate(sysfsPath)") >= 0
        && publishGate.indexOf("metrics.publishGpuGate(sysfsPath") > publishGate.indexOf("metrics.removeGpuGate(sysfsPath)"));
    check("requestRead resets the three gate request fields before reloading",
        requestRead.indexOf("gateAnswered = 0;") >= 0
        && requestRead.indexOf("gateFailed = false;") >= 0
        && requestRead.indexOf("gatePending = 3;") >= 0
        && requestRead.indexOf("gateAnswered = 0;") < requestRead.indexOf("gateDecision.restart()")
        && requestRead.indexOf("gateFailed = false;") < requestRead.indexOf("gateDecision.restart()")
        && requestRead.indexOf("gatePending = 3;") < requestRead.indexOf("gateDecision.restart()"));
    check("requestRead coalesces a request while a gate load is pending",
        requestRead.indexOf("if (mainPart) {") < requestRead.indexOf("if (gatePending > 0) {")
        && requestRead.indexOf("if (detailPart) {") < requestRead.indexOf("if (gatePending > 0) {")
        && requestRead.indexOf("if (gatePending > 0) {") < requestRead.indexOf("gateAnswered = 0;"));
    check("every collector launch evaluates the gate with Date.now()",
        source.indexOf("JSON.stringify(metrics.gpuProcGate(Date.now()))") >= 0);
    check("the fallback timer drops the pending request and never calls finishRead",
        gateDecision.indexOf("gpuCardDelegate.gatePending > 0") >= 0
        && gateDecision.indexOf("gpuCardDelegate.gatePending = 0;") >= 0
        && gateDecision.indexOf("gpuCardDelegate.pendingMain = false;") >= 0
        && gateDecision.indexOf("gpuCardDelegate.pendingDetails = false;") >= 0
        && gateDecision.indexOf("gpuCardDelegate.finishRead") < 0);
    check("the fallback timer fails the dropped request before publishing",
        gateDecision.indexOf("gpuCardDelegate.gateFailed = true;") >= 0
        && gateDecision.indexOf("gpuCardDelegate.gateFailed = true;") < gateDecision.indexOf("gpuCardDelegate.publishGate();"));
    check("the obsolete gateReady flag is gone", source.indexOf("gateReady") < 0);
}

console.log("GPU gate request race");
{
    const state = {
        cardKind: "sysfs",
        sysfsPath: "/sys/class/drm/card0/device",
        cardDriver: "amdgpu",
        cardId: "gpu",
        gateAuto: true,
        gateStatus: "active",
        gateDelayMs: 5000,
        readOpenedAt: 1000,
        gateAnswered: 0,
        gateFailed: false,
        pendingMain: false,
        pendingDetails: false,
        gatePending: 0
    };
    const calls = {
        restart: 0,
        stop: 0,
        reloads: 0,
        finish: 0,
        removed: 0,
        published: 0
    };
    const context = vm.createContext({
        state: state,
        calls: calls,
        metrics: {
            removeGpuGate: function () { calls.removed += 1; },
            publishGpuGate: function () { calls.published += 1; }
        },
        gateDecision: {
            restart: function () { calls.restart += 1; },
            stop: function () { calls.stop += 1; }
        },
        gateControlFile: { reload: function () { calls.reloads += 1; } },
        gateStatusFile: { reload: function () { calls.reloads += 1; } },
        gateDelayFile: { reload: function () { calls.reloads += 1; } },
        finishRead: function () {
            calls.finish += 1;
            state.gatePending = 0;
        },
        Date: Date,
        Number: Number,
        Math: Math,
        Object: Object,
        String: String,
        JSON: JSON,
        Array: Array
    });

    vm.runInContext(`
        Object.keys(state).forEach(function (key) {
            Object.defineProperty(globalThis, key, {
                get: function () { return state[key]; },
                set: function (value) { state[key] = value; }
            });
        });
    `, context);

    const names = ["gateSettled", "requestRead", "publishGate"];
    vm.runInContext(names.map(extractFunction).join("\n") + `\nthis.api = { ${names.join(", ")} };`, context);
    const api = context.api;

    state.gateAnswered = 1;
    state.gateFailed = false;
    state.gatePending = 2;
    api.gateSettled(1, false);
    check("a duplicate failed gate answer fails the request", state.gateFailed === true);
    check("a duplicate gate answer does not decrement the pending count", state.gatePending === 2);

    state.gateFailed = false;
    api.gateSettled(1, true);
    check("a duplicate successful gate answer does not fail the request", state.gateFailed === false);

    state.gatePending = 3;
    state.gateAnswered = 3;
    state.gateFailed = true;
    state.pendingMain = false;
    state.pendingDetails = false;
    calls.restart = 0;
    calls.reloads = 0;
    api.requestRead(true, false);
    api.requestRead(false, true);
    check("a request while a gate load is pending marks the pending parts",
        state.pendingMain === true && state.pendingDetails === true);
    check("a request while a gate load is pending does not reset its fields",
        state.gatePending === 3 && state.gateAnswered === 3 && state.gateFailed === true);
    check("a request while a gate load is pending does not restart or reload the gate",
        calls.restart === 0 && calls.reloads === 0);

    state.gatePending = 0;
    state.gateAnswered = 7;
    state.gateFailed = false;
    state.pendingMain = false;
    state.pendingDetails = false;
    api.requestRead(true, false);
    check("a request after completion starts a fresh gate load",
        state.gatePending === 3 && state.gateAnswered === 0 && state.gateFailed === false);
    check("a request after completion restarts and reloads the gate files",
        calls.restart === 1 && calls.reloads === 3 && state.pendingMain === true);

    state.gateAnswered = 3;
    state.gateFailed = true;
    state.gatePending = 0;
    calls.removed = 0;
    calls.published = 0;
    api.gateSettled(4, true);
    check("a late successful answer after a timeout cannot republish the card",
        state.gateAnswered === 7 && state.gateFailed === true
        && calls.removed === 1 && calls.published === 0);
}

console.log("network session load race");
{
    const writes = [];
    let clock = 1000;
    const metrics = {
        networkInterface: "eth0",
        networkPrevious: null,
        networkRxKib: 0,
        networkTxKib: 0,
        networkRxSessionKb: 0,
        networkTxSessionKb: 0,
        netSessionSavedRxKb: 0,
        netSessionSavedTxKb: 0,
        netSessionLoaded: false,
        netSessionBaselineApplied: false,
        netSessionEnabled: true,
        netSessionScriptPath: "/scripts/net-session.sh",
        fastIntervalMs: 2000,
        networkEnabled: true,
        pushRateHistory: function () {}
    };
    const api = build(["boundedLines", "applyNetSession", "saveNetSession", "applyNetDev"], metrics, {
        Date: { now: function () { return clock; } },
        Quickshell: { execDetached: function (args) { writes.push(args); } }
    });
    const netDev = function (rx, tx) {
        return "Inter-|   Receive\n face |bytes\n"
            + "  eth0: " + String(rx) + " 0 0 0 0 0 0 0 " + String(tx) + " 0 0 0 0 0 0 0\n";
    };

    api.applyNetDev(netDev(1024, 2048));
    clock = 2000;
    api.applyNetDev(netDev(3072, 4096));

    check("deltas are credited before the saved session is loaded",
        metrics.networkRxSessionKb === 2 && metrics.networkTxSessionKb === 2);

    api.applyNetSession("100 200");
    check("a late load adds the saved baseline without discarding deltas",
        metrics.networkRxSessionKb === 102 && metrics.networkTxSessionKb === 202);
    check("the saved baseline is remembered", metrics.netSessionSavedRxKb === 100 && metrics.netSessionSavedTxKb === 200);

    api.applyNetSession("100 200");
    check("a second session load does not add the baseline again",
        metrics.networkRxSessionKb === 102 && metrics.networkTxSessionKb === 202);

    api.saveNetSession();
    check("the write includes the saved totals and the counted deltas",
        writes.length === 1 && writes[0][5] === "102" && writes[0][6] === "202");

    metrics.networkRxSessionKb = 5;
    metrics.networkTxSessionKb = 7;
    metrics.netSessionSavedRxKb = 0;
    metrics.netSessionSavedTxKb = 0;
    api.applyNetSession("not a number");
    check("a failed load keeps the counted deltas", metrics.networkRxSessionKb === 5 && metrics.networkTxSessionKb === 7);

    metrics.networkEnabled = false;
    api.saveNetSession();
    check("no write happens while network collection is disabled", writes.length === 1);

    metrics.networkEnabled = true;
    metrics.netSessionLoaded = true;
    api.saveNetSession();
    check("a write after a failed load persists the deltas",
        writes.length === 2 && writes[1][5] === "5" && writes[1][6] === "7");

    metrics.netSessionEnabled = false;
    metrics.networkRxSessionKb = 8;
    api.saveNetSession();
    check("the session write does not need a NET tooltip consumer",
        writes.length === 3 && writes[2][5] === "8" && writes[2][6] === "7");

    metrics.netSessionBaselineApplied = false;
    metrics.netSessionLoaded = false;
    metrics.networkRxSessionKb = 3;
    metrics.networkTxSessionKb = 4;
    api.applyNetSession("garbage");
    check("an invalid load does not mark the baseline applied",
        metrics.netSessionBaselineApplied === false && metrics.networkRxSessionKb === 3 && metrics.networkTxSessionKb === 4);
    api.applyNetSession("10 20");
    check("a later valid load is applied once",
        metrics.netSessionBaselineApplied === true && metrics.networkRxSessionKb === 13 && metrics.networkTxSessionKb === 24);
}

console.log("network session flush on last consumer");
{
    const writes = [];
    const metrics = {
        networkEnabled: false,
        networkRxSessionKb: 150,
        networkTxSessionKb: 250,
        netSessionSavedRxKb: 100,
        netSessionSavedTxKb: 200,
        netSessionLoaded: true,
        netSessionUsers: ["bar"],
        netSessionScriptPath: "/scripts/net-session.sh",
        netSessionBaselineApplied: false,
        networkInterface: "eth0",
        networkPrevious: null,
        networkRxKib: 0,
        networkTxKib: 0,
        fastIntervalMs: 2000,
        pushRateHistory: function () {},
        ensureNetSessionLoaded: function () {}
    };

    Object.defineProperty(metrics, "netSessionEnabled", {
        get: function () {
            return metrics.netSessionUsers.length > 0;
        }
    });

    const api = build(["withUser", "setNetSessionUser", "saveNetSession"], metrics, {
        Date: { now: function () { return 1000; } },
        Quickshell: { execDetached: function (args) { writes.push(args); } }
    });

    api.setNetSessionUser("bar", false);
    check("the last NET consumer forces the session flush after collection is off",
        writes.length === 1 && writes[0][5] === "150" && writes[0][6] === "250");
    check("the forced flush updates the saved totals",
        metrics.netSessionSavedRxKb === 150 && metrics.netSessionSavedTxKb === 250);
    check("the last NET consumer is removed", metrics.netSessionUsers.length === 0);

    metrics.networkRxSessionKb = 160;
    metrics.networkTxSessionKb = 260;

    api.setNetSessionUser("bar", false);
    check("releasing an already removed consumer does not flush again", writes.length === 1);

    api.saveNetSession();
    check("the periodic writer still refuses while network collection is off", writes.length === 1);

    api.saveNetSession(true);
    check("a forced write still persists the totals while network collection is off",
        writes.length === 2 && writes[1][5] === "160" && writes[1][6] === "260");
}

console.log("network session persistence wiring");
{
    check("the session write timer follows network collection and the loaded baseline",
        source.indexOf("running: metrics.networkEnabled && metrics.netSessionLoaded") >= 0);
    check("the session writer guards on network collection unless forced",
        source.indexOf("function saveNetSession(force) {") >= 0
        && source.indexOf("if (!metrics.netSessionLoaded || (!metrics.networkEnabled && force !== true)) {") >= 0);
    check("the last NET consumer forces the session flush",
        source.indexOf("if (wasEnabled && !enabled && remaining.length === 0) {") >= 0
        && source.indexOf("metrics.saveNetSession(true);") >= 0);
    check("the periodic session timer writes without forcing",
        source.indexOf("onTriggered: metrics.saveNetSession()") >= 0);
    check("the session baseline is applied only once",
        source.indexOf("if (metrics.netSessionBaselineApplied) {") >= 0
        && source.indexOf("metrics.netSessionBaselineApplied = true;") >= 0);
    check("the NET consumer flag is still published",
        source.indexOf("readonly property bool netSessionEnabled: netSessionUsers.length > 0") >= 0);
}

console.log("shared sanitizer wiring");
{
    check("no copied sanitizer regex remains in SystemMetrics.qml",
        !source.includes("replace(/[\\u0000-\\u001F\\u007F-\\u009F\\uE000-\\uE00F"));
    check("wifi, update names and swap devices use Sanitize.clean",
        (source.match(/Sanitize\.clean\(/g) || []).length >= 3);
    check("the saved session loads as soon as network collection is enabled",
        source.indexOf("if (metrics.networkEnabled && !metrics.netSessionLoaded && !netSessionProcess.running) {") >= 0
        && source.indexOf("metrics.ensureNetSessionLoaded();") >= 0);
}

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("\n0 failure");
