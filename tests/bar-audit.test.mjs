// Bar widget audit regressions: recorder subscriptions, per-surface extended
// flags, legacy import expansion, PID identity, tooltip title value and the
// custom click target.
import { readFileSync } from "node:fs";
import vm from "node:vm";

const bar = readFileSync(new URL("../BarWidget.qml", import.meta.url), "utf8");
const click = readFileSync(new URL("../ClickTargetRow.qml", import.meta.url), "utf8");
const format = readFileSync(new URL("../lib/Format.qml", import.meta.url), "utf8");
const panel = readFileSync(new URL("../SettingsPanel.qml", import.meta.url), "utf8");

let failures = 0;

function check(label, condition) {
    if (!condition) {
        failures += 1;
        console.error(`FAIL ${label}`);
    }
}

function checkFor(label, text, needle) {
    check(label, text.includes(needle));
}

function checkNotFor(label, text, needle) {
    check(label, !text.includes(needle));
}

function extractFunction(source, name) {
    const start = source.indexOf(`function ${name}(`);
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

function extractPropertyBody(source, name) {
    const start = source.indexOf(`readonly property var ${name}: {`);
    const open = source.indexOf("{", start);

    if (start < 0 || open < 0) {
        throw new Error(`cannot find property ${name}`);
    }

    let depth = 0;

    for (let i = open; i < source.length; i++) {
        if (source[i] === "{") {
            depth += 1;
        } else if (source[i] === "}") {
            depth -= 1;

            if (depth === 0) {
                return source.slice(open + 1, i);
            }
        }
    }

    throw new Error(`cannot close property ${name}`);
}

function extractInlineFunction(source, marker) {
    const start = source.indexOf(marker);
    const fnStart = source.indexOf("function", start);
    const open = source.indexOf("{", fnStart);

    if (start < 0 || fnStart < 0 || open < 0) {
        throw new Error(`cannot find handler ${marker}`);
    }

    let depth = 0;

    for (let i = open; i < source.length; i++) {
        if (source[i] === "{") {
            depth += 1;
        } else if (source[i] === "}") {
            depth -= 1;

            if (depth === 0) {
                return source.slice(fnStart, i + 1);
            }
        }
    }

    throw new Error(`cannot close handler ${marker}`);
}

function extractInlineBody(source, marker) {
    const start = source.indexOf(marker);
    const open = source.indexOf("{", start);

    if (start < 0 || open < 0) {
        throw new Error(`cannot find handler ${marker}`);
    }

    let depth = 0;

    for (let i = open; i < source.length; i++) {
        if (source[i] === "{") {
            depth += 1;
        } else if (source[i] === "}") {
            depth -= 1;

            if (depth === 0) {
                return source.slice(open + 1, i);
            }
        }
    }

    throw new Error(`cannot close handler ${marker}`);
}

function runSync(overrides) {
    const calls = [];
    const metrics = new Proxy({}, {
        get: function (target, name) {
            return function () {
                calls.push([String(name)].concat(Array.prototype.slice.call(arguments)));
            };
        }
    });
    const root = Object.assign({
        desktopExposure: {},
        hoveredSegment: "",
        recordingEnabled: true,
        primaryBar: true,
        recordingModuleOn: function (module) {
            return module !== "packages";
        },
        collects: function () {
            return false;
        },
        extendedFor: function () {
            return false;
        },
        desktopExtendedFor: function () {
            return false;
        },
        desktopModules: [],
        mounts: {},
        wanLookup: false,
        externalPing: false,
        hasPing: false,
        showAlerts: false,
        showPackages: false,
        showGpu: false,
        showDisk: false,
        showNet: false,
        showSwap: false,
        loadOtherSystemd: false,
        desktopLoadOtherSystemd: false,
        swapInRam: false,
        desktopSwapInRam: false,
        desktopLoadTopRam: false,
        desktopLoadTopCpu: false,
        desktopLoadOtherTasks: false
    }, overrides || {});
    const context = vm.createContext({
        root: root,
        Yassm: { SystemMetrics: metrics }
    });

    vm.runInContext(extractFunction(bar, "syncMetricsSubscriptions")
        + "\nsyncMetricsSubscriptions();", context);

    const valueOf = function (name) {
        const found = calls.filter(function (call) {
            return call[0] === name;
        });

        return found.length > 0 ? found[found.length - 1][2] : undefined;
    };

    return { calls: calls, valueOf: valueOf };
}

// M2: a module that is not in recordingModules must never be reported on.
{
    const context = vm.createContext({
        root: {
            recordingModules: { cpu: true, disk: false }
        }
    });

    vm.runInContext(extractFunction(bar, "recordingModuleOn") + "\nthis.fn = recordingModuleOn;", context);

    check("recordingModuleOn refuses a non-recording module", context.fn("packages") === false);
    check("recordingModuleOn defaults a recording module on", context.fn("cpu") === true);
    check("recordingModuleOn honours a stored false", context.fn("disk") === false);
    check("recordingModuleOn refuses an unknown module", context.fn("uptime") === false);
}

// M2/M3: the recorder forces uptime but never the Packages collection.
{
    const result = runSync({});
    const temperature = result.valueOf("setTemperatureUser");

    check("the uptime read follows an active primary-bar recorder", result.valueOf("setUptimeUser") === true);
    check("the recorder never enables the Packages collection", result.valueOf("setPackagesUser") === false);
    check("an enabled recording module still samples", temperature === true);
}

// M1: extended flags are routed per surface through wants().
{
    const desktopOnly = runSync({
        recordingEnabled: false,
        primaryBar: false,
        collects: function (module) {
            return module === "gpu" || module === "net";
        },
        extendedFor: function () {
            return false;
        },
        desktopExtendedFor: function (module) {
            return module === "gpu" || module === "net";
        },
        desktopExposure: { gpu: true, net: true }
    });

    check("desktop GPU extended turns gpu-procs on with the bar switch off",
        desktopOnly.valueOf("setGpuProcUser") === true);
    check("desktop NET extended turns net-procs on with the bar switch off",
        desktopOnly.valueOf("setNetworkProcUser") === true);

    const barExtended = runSync({
        recordingEnabled: false,
        primaryBar: false,
        collects: function (module) {
            return module === "gpu" || module === "net";
        },
        extendedFor: function () {
            return true;
        },
        desktopExtendedFor: function () {
            return false;
        },
        desktopExposure: { gpu: true, net: true },
        hoveredSegment: ""
    });

    check("desktop bubbles with extended off do not run gpu-procs",
        barExtended.valueOf("setGpuProcUser") === false);
    check("desktop bubbles with extended off do not run net-procs",
        barExtended.valueOf("setNetworkProcUser") === false);

    const barHover = runSync({
        recordingEnabled: false,
        primaryBar: false,
        collects: function (module) {
            return module === "gpu" || module === "net";
        },
        extendedFor: function () {
            return true;
        },
        desktopExtendedFor: function () {
            return false;
        },
        desktopExposure: {},
        hoveredSegment: "netDown"
    });

    check("a hovered extended NET bar tooltip runs net-procs",
        barHover.valueOf("setNetworkProcUser") === true);
}

checkFor("bar GPU process sampler uses wants()", bar,
    'metrics.setGpuProcUser(root, wants("gpu", root.hoveredSegment === "gpu"));');
checkFor("bar NET process sampler uses wants()", bar,
    'metrics.setNetworkProcUser(root, wants("net", root.hoveredSegment.indexOf("net") === 0));');
checkFor("bar DISK refresh follows the per-module flag", bar,
    'if ((root.hoveredSegment.indexOf("disk") === 0 && root.extendedFor("disk"))');
checkFor("bar DISK hover reset follows the per-module flag", bar,
    '} else if (hit.key.indexOf("disk") === 0 && root.extendedFor("disk")) {');
checkFor("bar DISK timer follows the per-module flag", bar,
    '|| (root.hoveredSegment.indexOf("disk") === 0 && root.extendedFor("disk"))');
checkNotFor("bar DISK path no longer gates on showExtended", bar,
    'root.hoveredSegment === "disk" && root.showExtended');
checkFor("bar uptime read follows the recorder", bar,
    'metrics.setUptimeUser(root, root.collects("uptime") || (root.recordingEnabled && root.primaryBar));');
checkNotFor("bar Packages collection never follows the recorder", bar, '|| rec("packages")');

// H2/M8: every snapshot parser uses the v4 fields; both tables share a run.
checkFor("bar process snapshot uses the v4 marker", bar, '"--proc-snapshot-v4--"');
checkNotFor("bar process snapshot no longer uses the v3 marker", bar, '"--proc-snapshot-v3--"');
checkNotFor("bar RAM table no longer runs ps", bar, '"ps", "-eo"');
checkNotFor("bar no longer has a separate memory ps process", bar, "memoryTopProcess");
checkNotFor("bar recorder no longer has a separate memory ps process", bar, "recordingPsProcess");
checkFor("bar RAM table is fed by the shared snapshot", bar, "root.applyProcessMemory(procSnapshotOutput.text);");
checkFor("bar recorder RAM table is fed by the shared snapshot", bar, "root.applyRecordingRamSnapshot(recordingProcOutput.text);");

// H2/M8: the CPU snapshot parser reads the v4 row and refuses a truncated one.
{
    const context = vm.createContext({
        root: {},
        cpuWarmupTimer: { restarts: 0, restart: function () { this.restarts += 1; } },
        Yassm: {}
    });

    vm.runInContext(extractFunction(bar, "applyProcSnapshot") + "\nthis.apply = applyProcSnapshot;", context);

    const base = function () {
        return {
            hoveredSegment: "cpu",
            loadTopCpu: false,
            loadOtherTasks: false,
            desktopExposure: {},
            desktopLoadTopCpu: false,
            desktopLoadOtherTasks: false,
            procSnapshotMaxChars: 1048576,
            procSnapshotMaxLines: 8194,
            procSnapshotMaxProcesses: 8192,
            procSnapshotMaxLine: 4096,
            procSnapshotMaxName: 64,
            cpuSnapshot: null,
            cpuSnapshotTime: 0,
            taskCount: 0,
            threadCount: 0
        };
    };
    const good = base();

    good.loadOtherTasks = true;
    context.root = good;
    context.apply("--proc-snapshot-v4--\n"
        + "10\t1000\t1\t2\t40\t20\t2048\tworker name\n"
        + "2\t0\t0\t1\t5\t10\t16\tkthreadd");

    check("the v4 CPU snapshot parses RSS and start time", good.cpuSnapshot !== null
        && good.cpuSnapshot[10].rssKb === 2048 && good.cpuSnapshot[10].starttime === "20"
        && good.cpuSnapshot[10].comm === "worker name");
    check("the v4 CPU snapshot counts userland tasks", good.taskCount === 1 && good.threadCount === 2);
    check("the v4 CPU snapshot records the task and thread histories",
        good.taskHistory.length === 1 && good.taskHistory[0].value === 1
        && good.threadHistory.length === 1 && good.threadHistory[0].value === 2);

    const truncated = base();

    context.root = truncated;
    context.apply("--proc-snapshot-v4--\n10\t1000\t1\t2\t40\t20\t2048");
    check("a truncated v4 CPU snapshot is refused", truncated.cpuSnapshot === null && truncated.taskCount === 0);

    const countsOff = base();

    context.root = countsOff;
    context.apply("--proc-snapshot-v4--\n10\t1000\t1\t2\t40\t20\t2048\tworker");
    check("the count histories stay untouched when Tasks is off",
        countsOff.taskHistory === undefined && countsOff.threadHistory === undefined);

    const oldMarker = base();

    context.root = oldMarker;
    context.apply("--proc-snapshot-v3--\n10\t1000\t1\t2\t40\t20\tworker");
    check("the old v3 CPU snapshot marker is refused", oldMarker.cpuSnapshot === null);

    const capCases = [
        ["a 65-character process name is refused",
            "--proc-snapshot-v4--\n10\t1000\t1\t2\t40\t20\t2048\t" + "n".repeat(65)],
        ["a snapshot over 1 MiB is refused",
            "--proc-snapshot-v4--\n" + "x".repeat(1048576)],
        ["a snapshot over 8194 lines is refused",
            "--proc-snapshot-v4--" + "\n".repeat(8194)],
        ["a snapshot line over 4096 characters is refused",
            "--proc-snapshot-v4--\n10\t1000\t1\t2\t40\t20\t2048\t" + "x".repeat(4100)],
        ["a snapshot with 8193 rows is refused",
            "--proc-snapshot-v4--\n" + Array.from({ length: 8193 }, function (_, index) {
                return (1000 + index) + "\t1000\t1\t1\t1\t1\t1\tw";
            }).join("\n")]
    ];

    for (const capCase of capCases) {
        const capped = base();

        context.root = capped;
        context.apply(capCase[1]);
        check(capCase[0], capped.cpuSnapshot === null && capped.taskCount === 0);
    }
}

// H2: single-PID app rows carry both starttime and starttimes.
{
    const procContext = vm.createContext({
        root: {},
        cpuWarmupTimer: { restarts: 0, restart: function () { this.restarts += 1; } },
        Yassm: { SystemMetrics: { nproc: 4 } }
    });

    vm.runInContext(extractFunction(bar, "sortedPids") + "\n"
        + extractFunction(bar, "applyProcSnapshot") + "\nthis.apply = applyProcSnapshot;", procContext);

    const cpuRoot = {
        hoveredSegment: "cpu",
        loadTopCpu: false,
        loadOtherTasks: false,
        desktopExposure: {},
        desktopLoadTopCpu: false,
        desktopLoadOtherTasks: false,
        procSnapshotMaxChars: 1048576,
        procSnapshotMaxLines: 8194,
        procSnapshotMaxProcesses: 8192,
        procSnapshotMaxLine: 4096,
        procSnapshotMaxName: 64,
        cpuSnapshot: null,
        cpuSnapshotTime: 0,
        taskCount: 0,
        threadCount: 0,
        clkTck: 100,
        refreshInterval: 5,
        processStoreLimit: 30,
        applyUserTotals: function () {},
        processCpu: [],
        processCpuApps: [],
        processCpuPids: []
    };

    procContext.root = cpuRoot;
    procContext.apply("--proc-snapshot-v4--\n10\t1000\t1\t2\t40\t20\t2048\tworker");
    cpuRoot.cpuSnapshotTime -= 1000;
    procContext.apply("--proc-snapshot-v4--\n10\t1000\t1\t2\t60\t20\t2048\tworker");

    const cpuRow = cpuRoot.processCpuApps[0];

    check("a single-PID CPU app row carries starttime and starttimes",
        cpuRow !== undefined && cpuRow.multi === false && cpuRow.pid === 10
        && cpuRow.starttime === "20" && cpuRow.starttimes["10"] === "20");

    const diskContext = vm.createContext({
        root: {},
        diskWarmupTimer: { restarts: 0, restart: function () { this.restarts += 1; } }
    });

    vm.runInContext(extractFunction(bar, "sortedPids") + "\n"
        + extractFunction(bar, "applyDiskIo") + "\nthis.apply = applyDiskIo;", diskContext);

    const diskRoot = {
        diskIoSnapshot: null,
        diskProcesses: [],
        diskApps: [],
        processStoreLimit: 30
    };

    diskContext.root = diskRoot;
    diskContext.apply("10\tworker\t100\t200\t1000\t20\n");
    diskRoot.diskIoSnapshot.time -= 1000;
    diskContext.apply("10\tworker\t150\t200\t1000\t20\n");

    const diskRow = diskRoot.diskApps[0];

    check("a single-PID DISK app row carries starttime and starttimes",
        diskRow !== undefined && diskRow.multi === false && diskRow.pid === 10
        && diskRow.starttime === "20" && diskRow.starttimes["10"] === "20");

    const anonymousRoot = {
        diskIoSnapshot: null,
        diskProcesses: [],
        diskApps: [],
        processStoreLimit: 30
    };

    diskContext.root = anonymousRoot;
    diskContext.apply("12\tworker\t100\t200\t1000\t\n");
    anonymousRoot.diskIoSnapshot.time -= 1000;
    diskContext.apply("12\tworker\t150\t200\t1000\t\n");

    const anonymousRow = anonymousRoot.diskApps[0];

    check("a DISK row with an unreadable start time is kept with an empty starttime",
        anonymousRow !== undefined && anonymousRow.starttime === ""
        && anonymousRow.starttimes["12"] === "");

    // A malformed start time on one row must never reject the whole table.
    const malformedRoot = {
        diskIoSnapshot: null,
        diskProcesses: [],
        diskApps: [],
        processStoreLimit: 30
    };

    diskContext.root = malformedRoot;
    diskContext.apply("13\tworker\t100\t200\t1000\tbad\n14\tother\t10\t20\t1000\t0\n");
    malformedRoot.diskIoSnapshot.time -= 1000;
    diskContext.apply("13\tworker\t150\t200\t1000\tbad\n14\tother\t20\t20\t1000\t0\n");

    const malformedStarts = malformedRoot.diskApps.map(function (row) {
        return row.name + "=" + row.starttime;
    }).sort().join(",");

    check("a malformed DISK start time keeps the row with an empty starttime",
        malformedRoot.diskProcesses.length === 2 && malformedStarts === "other=0,worker=");

    const memoryContext = vm.createContext({
        root: {},
        Yassm: { SystemMetrics: { selfUid: 1000 } }
    });

    vm.runInContext(extractFunction(bar, "sortedPids") + "\n"
        + extractFunction(bar, "memoryProcessRows") + "\n"
        + extractFunction(bar, "applyProcessMemory") + "\nthis.apply = applyProcessMemory;", memoryContext);

    const memoryRoot = {
        procSnapshotMaxChars: 1048576,
        procSnapshotMaxLines: 8194,
        procSnapshotMaxProcesses: 8192,
        procSnapshotMaxLine: 4096,
        procSnapshotMaxName: 64,
        processStoreLimit: 30,
        processMemory: [],
        processMemoryPids: [],
        processMemoryApps: [],
        processMemorySelfKb: 0,
        processMemoryRootKb: 0,
        processMemoryOtherKb: 0,
        applyUserTotals: function () {}
    };

    memoryContext.root = memoryRoot;
    memoryContext.apply("--proc-snapshot-v4--\n21\t1000\t1\t1\t5\t33\t100\tworker");

    const memoryRow = memoryRoot.processMemoryApps[0];

    check("a single-PID RAM app row carries starttime and starttimes",
        memoryRow !== undefined && memoryRow.multi === false && memoryRow.pid === 21
        && memoryRow.starttime === "33" && memoryRow.starttimes["21"] === "33");
}

// M5: legacy keys expand to the modern keys the getters derive.
{
    const context = vm.createContext({});

    vm.runInContext(extractFunction(bar, "expandLegacyImport") + "\nthis.expand = expandLegacyImport;", context);

    const legacy = { percentGreen: 60, refreshInterval: 2 };
    const expanded = context.expand(legacy);

    check("expandLegacyImport copies the input", expanded.percentGreen === 60
        && expanded.refreshInterval === 2 && expanded !== legacy);
    check("expandLegacyImport does not mutate the input", legacy.cpuGreen === undefined);

    for (const family of ["cpu", "memory", "swap", "gpu"]) {
        check(`expandLegacyImport derives ${family}Green`,
            expanded[`${family}Green`] === 60 && expanded.percentGreen === 60);
        check(`expandLegacyImport derives ${family}Orange`,
            expanded[`${family}Orange`] === 61);
        check(`expandLegacyImport derives ${family}Red`,
            expanded[`${family}Red`] === 75);
    }

    const full = context.expand({
        percentGreen: 60,
        rateScale: "linear",
        desktopRateScale: "linear",
        showBattery: true,
        sectionRules: false,
        desktopWorkspace: "3",
        desktopWidget: true,
        desktopModule: "battery",
        desktopCorner: "bottom-left",
        keep: "yes"
    });

    check("expandLegacyImport derives the bar rate scales",
        full.netRateScale === "linear" && full.diskRateScale === "linear");
    check("expandLegacyImport derives the desktop rate scales",
        full.desktopNetRateScale === "linear" && full.desktopDiskRateScale === "linear");
    check("expandLegacyImport derives showPower from showBattery", full.showPower === true);
    check("expandLegacyImport derives sectionRuleStyle from sectionRules", full.sectionRuleStyle === "none");
    check("expandLegacyImport derives desktopWorkspaces from desktopWorkspace in the modern array shape",
        Array.isArray(full.desktopWorkspaces) && full.desktopWorkspaces.length === 1
        && full.desktopWorkspaces[0] === "3");
    const fallbackWorkspace = context.expand({ desktopWorkspace: "not-a-slot" });

    check("expandLegacyImport falls back to the all array for an invalid legacy workspace",
        Array.isArray(fallbackWorkspace.desktopWorkspaces)
        && fallbackWorkspace.desktopWorkspaces.length === 1
        && fallbackWorkspace.desktopWorkspaces[0] === "all");
    check("expandLegacyImport derives desktopWidgets from desktopWidget",
        full.desktopWidgets && full.desktopWidgets.power && full.desktopWidgets.power.corner === "bottom-left");
    check("expandLegacyImport leaves unrelated and legacy keys alone",
        full.keep === "yes" && full.rateScale === "linear" && full.showBattery === true
        && full.sectionRules === false && full.desktopWorkspace === "3" && full.desktopWidget === true);

    const preserved = context.expand({
        percentGreen: 60,
        cpuGreen: 20,
        memoryOrange: 90,
        rateScale: "linear",
        netRateScale: "log",
        diskRateScale: "log",
        desktopRateScale: "linear",
        desktopNetRateScale: "log",
        desktopDiskRateScale: "log",
        showBattery: true,
        showPower: false,
        sectionRules: false,
        sectionRuleStyle: "dashed",
        desktopWorkspace: "3",
        desktopWorkspaces: ["all"],
        desktopWidget: true,
        desktopWidgets: { cpu: { corner: "top-right" } }
    });

    check("expandLegacyImport never overwrites an imported modern threshold",
        preserved.cpuGreen === 20 && preserved.memoryOrange === 90);
    check("expandLegacyImport derives around an imported threshold",
        preserved.cpuOrange === 61 && preserved.memoryRed === 91);
    check("expandLegacyImport never overwrites imported modern settings",
        preserved.netRateScale === "log" && preserved.diskRateScale === "log"
        && preserved.desktopNetRateScale === "log" && preserved.desktopDiskRateScale === "log"
        && preserved.showPower === false && preserved.sectionRuleStyle === "dashed"
        && Array.isArray(preserved.desktopWorkspaces) && preserved.desktopWorkspaces[0] === "all"
        && preserved.desktopWidgets.cpu.corner === "top-right");
}

// H2: process identity is PID + UID + start time; the name is display only
// and "0" is a legitimate start time.
{
    const inspectContext = vm.createContext({
        root: {},
        Yassm: { I18n: { t: function (key) { return key; } } }
    });

    vm.runInContext(extractFunction(bar, "applyPidInspect") + "\nthis.inspect = applyPidInspect;", inspectContext);

    const makeState = function (expectedStart, expectedName) {
        return {
            pidInspectPending: true,
            pidDialogPid: "123",
            pidDialogExpectedUid: 1000,
            pidDialogExpectedName: expectedName === undefined ? "worker" : expectedName,
            pidDialogExpectedStartTime: expectedStart,
            pidDialogUid: -1,
            pidDialogName: "",
            pidDialogStartTime: "",
            pidDialogCommand: "",
            pidDialogError: "",
            shown: 0,
            showPidDialog: function () {
                this.shown += 1;
            }
        };
    };
    const payload = function (starttime, name) {
        return JSON.stringify({
            uid: 1000,
            starttime: starttime,
            name: name === undefined ? "worker" : name,
            command: "worker"
        });
    };
    const refused = function (state) {
        return state.pidDialogError === "pid_dialog.gone"
            && state.pidDialogCommand === "pid_dialog.unavailable"
            && state.pidDialogUid === -1;
    };

    const empty = makeState("");

    inspectContext.root = empty;
    inspectContext.inspect("123", payload("999"));
    check("an empty expected start time is refused as a changed process", refused(empty));

    const nonCanonicalExpected = makeState("0999");

    inspectContext.root = nonCanonicalExpected;
    inspectContext.inspect("123", payload("0999"));
    check("a non-canonical expected start time with leading zeros is refused",
        refused(nonCanonicalExpected));

    const nonCanonicalActual = makeState("999");

    inspectContext.root = nonCanonicalActual;
    inspectContext.inspect("123", payload("0999"));
    check("a non-canonical actual start time with leading zeros is refused",
        refused(nonCanonicalActual));

    const mismatch = makeState("999");

    inspectContext.root = mismatch;
    inspectContext.inspect("123", payload("1000"));
    check("a mismatched start time is refused as a changed process", refused(mismatch));

    const zero = makeState("0");

    inspectContext.root = zero;
    inspectContext.inspect("123", payload("0"));
    check('a "0" start time matches "0" and still identifies PID 1 or a kernel thread',
        zero.pidDialogError === "" && zero.pidDialogCommand === "worker" && zero.pidDialogStartTime === "0");

    const renamed = makeState("999", "worker");

    inspectContext.root = renamed;
    inspectContext.inspect("123", payload("999", "worker\nraw\tname"));
    check("a name mismatch with a matching start time is accepted",
        renamed.pidDialogError === "" && renamed.pidDialogCommand === "worker"
        && renamed.pidDialogStartTime === "999" && renamed.pidDialogName === "worker\nraw\tname");

    const valid = makeState("999");

    inspectContext.root = valid;
    inspectContext.inspect("123", payload("999"));
    check("a matching start time still identifies the process",
        valid.pidDialogError === "" && valid.pidDialogCommand === "worker" && valid.pidDialogStartTime === "999");

    const groupContext = vm.createContext({
        root: {},
        pidGroupInspectProcess: { targetAction: "TERM" },
        Yassm: { I18n: { t: function (key) { return key; } } }
    });

    vm.runInContext(extractFunction(bar, "applyPidGroupInspect") + "\nthis.inspectGroup = applyPidGroupInspect;", groupContext);

    const groupState = function (starts) {
        return {
            pidGroupInspectPending: true,
            pidDialogExpectedUid: 1000,
            pidDialogExpectedName: "worker",
            pidDialogExpectedStarts: starts,
            pidDialogUid: -1,
            pidDialogName: "worker",
            pidDialogStartTime: "",
            pidDialogCommand: "",
            pidDialogError: "",
            pidDialogMembers: [],
            pidDialogPids: [],
            shown: 0,
            showPidDialog: function () {
                this.shown += 1;
            }
        };
    };
    const groupPayload = function (starttime, name) {
        return JSON.stringify({
            uid: 1000,
            members: [{
                pid: 123,
                uid: 1000,
                name: name === undefined ? "worker" : name,
                starttime: starttime,
                command: "worker"
            }]
        });
    };
    const groupRefused = function (state) {
        return state.pidDialogError === "pid_dialog.gone" && state.pidDialogMembers.length === 0;
    };

    const groupEmpty = groupState({});

    groupContext.root = groupEmpty;
    groupContext.inspectGroup("TERM", groupPayload("999"));
    check("a group action without a member start time is refused", groupRefused(groupEmpty));

    const groupNonCanonical = groupState({ 123: "0999" });

    groupContext.root = groupNonCanonical;
    groupContext.inspectGroup("TERM", groupPayload("0999"));
    check("a group action with a non-canonical member start time is refused",
        groupRefused(groupNonCanonical));

    const groupMismatch = groupState({ 123: "999" });

    groupContext.root = groupMismatch;
    groupContext.inspectGroup("TERM", groupPayload("1000"));
    check("a group action with a mismatched member start time is refused", groupRefused(groupMismatch));

    const groupZero = groupState({ 123: "0" });

    groupContext.root = groupZero;
    groupContext.inspectGroup("TERM", groupPayload("0"));
    check('a group action with a "0" member start time matches "0"',
        groupZero.pidDialogError === "" && groupZero.pidDialogMembers.length === 1
        && groupZero.pidDialogMembers[0].starttime === "0");

    const groupRenamed = groupState({ 123: "999" });

    groupContext.root = groupRenamed;
    groupContext.inspectGroup("TERM", groupPayload("999", "worker\nraw\tname"));
    check("a group member name mismatch with a matching start time is accepted",
        groupRenamed.pidDialogError === "" && groupRenamed.pidDialogMembers.length === 1
        && groupRenamed.pidDialogMembers[0].name === "worker\nraw\tname");

    const groupValid = groupState({ 123: "999" });

    groupContext.root = groupValid;
    groupContext.inspectGroup("TERM", groupPayload("999"));
    check("a group action with every member start time still identifies the group",
        groupValid.pidDialogError === "" && groupValid.pidDialogMembers.length === 1);

    const groupPartial = groupState({ 123: "999" });

    groupPartial.pidDialogPids = ["123", "456"];
    groupContext.root = groupPartial;
    groupContext.inspectGroup("TERM", JSON.stringify({
        uid: 1000,
        members: [
            { pid: 123, uid: 1000, name: "worker", starttime: "999", command: "worker" },
            { pid: 456, uid: 1000, name: "worker", starttime: "100", command: "worker" }
        ]
    }));
    check("a group action with a requested PID missing its expected start time is refused whole",
        groupRefused(groupPartial) && groupPartial.pidDialogError === "pid_dialog.gone");

    const groupPartialNonCanonical = groupState({ 123: "999", 456: "0100" });

    groupPartialNonCanonical.pidDialogPids = ["123", "456"];
    groupContext.root = groupPartialNonCanonical;
    groupContext.inspectGroup("TERM", JSON.stringify({
        uid: 1000,
        members: [
            { pid: 123, uid: 1000, name: "worker", starttime: "999", command: "worker" },
            { pid: 456, uid: 1000, name: "worker", starttime: "0100", command: "worker" }
        ]
    }));
    check("a group action with a requested PID holding a non-canonical expected start time is refused whole",
        groupRefused(groupPartialNonCanonical)
        && groupPartialNonCanonical.pidDialogError === "pid_dialog.gone");

    const groupComplete = groupState({ 123: "999", 456: "100" });

    groupComplete.pidDialogPids = ["123", "456"];
    groupContext.root = groupComplete;
    groupContext.inspectGroup("TERM", JSON.stringify({
        uid: 1000,
        members: [
            { pid: 123, uid: 1000, name: "worker", starttime: "999", command: "worker" },
            { pid: 456, uid: 1000, name: "worker", starttime: "100", command: "worker" }
        ]
    }));
    check("a complete multi-member group action still identifies every member",
        groupComplete.pidDialogError === "" && groupComplete.pidDialogMembers.length === 2
        && groupComplete.pidDialogMembers[0].pid === 123 && groupComplete.pidDialogMembers[1].pid === 456);
}

// H2: a group action carrying a partial member spec is refused whole.
{
    const openContext = vm.createContext({
        root: {},
        pidInspectProcess: { running: false },
        pidGroupInspectProcess: { running: false, targetAction: "", command: [] },
        Yassm: { I18n: { t: function (key) { return key; } } }
    });

    vm.runInContext(extractFunction(bar, "openPidGroupDialog") + "\nthis.open = openPidGroupDialog;", openContext);

    const openState = function () {
        return {
            pidPythonPath: "python3",
            pidActionScriptPath: "/tmp/pid-action.py",
            pidDialogMulti: false,
            pidDialogPid: "",
            pidDialogUid: -1,
            pidDialogExpectedUid: -1,
            pidDialogExpectedName: "",
            pidDialogExpectedStartTime: "",
            pidDialogExpectedStarts: {},
            pidDialogName: "",
            pidDialogStartTime: "",
            pidDialogCommand: "",
            pidDialogError: "",
            pidDialogMembers: [],
            pidDialogPids: [],
            pidInspectPending: false,
            pidGroupInspectPending: false,
            shown: 0,
            findAppGroup: function () { return null; },
            showPidDialog: function () {
                this.shown += 1;
            }
        };
    };
    const openRefused = function (state) {
        return state.shown === 0 && state.pidDialogPids.length === 0
            && Object.keys(state.pidDialogExpectedStarts).length === 0
            && state.pidGroupInspectPending === false
            && openContext.pidGroupInspectProcess.running === false;
    };

    const partial = openState();

    openContext.root = partial;
    openContext.pidGroupInspectProcess = { running: false, targetAction: "", command: [] };
    openContext.open("app:cpu:1000:app:10.0%2C20");
    check("a group action with a member lacking a start time does not open the dialog",
        openRefused(partial));

    const partialRaw = openState();

    openContext.root = partialRaw;
    openContext.pidGroupInspectProcess = { running: false, targetAction: "", command: [] };
    openContext.open("app:cpu:1000:app:10.0,20");
    check("a group action with a raw-comma partial spec does not open the dialog",
        openRefused(partialRaw));

    const bare = openState();

    openContext.root = bare;
    openContext.pidGroupInspectProcess = { running: false, targetAction: "", command: [] };
    openContext.open("app:cpu:1000:app:10");
    check("a group action with a bare PID spec does not open the dialog", openRefused(bare));

    const nonCanonical = openState();

    openContext.root = nonCanonical;
    openContext.pidGroupInspectProcess = { running: false, targetAction: "", command: [] };
    openContext.open("app:cpu:1000:app:10.0999");
    check("a group action with a non-canonical member start time does not open the dialog",
        openRefused(nonCanonical));

    const complete = openState();

    openContext.root = complete;
    openContext.pidGroupInspectProcess = { running: false, targetAction: "", command: [] };
    openContext.open("app:cpu:1000:app:10.0%2C20.5");
    check("a complete group action with canonical start times still opens",
        openContext.pidGroupInspectProcess.running === true
        && openContext.pidGroupInspectProcess.command.includes("inspect-group")
        && openContext.pidGroupInspectProcess.command.includes("10")
        && openContext.pidGroupInspectProcess.command.includes("20")
        && complete.pidDialogExpectedStarts["10"] === "0"
        && complete.pidDialogExpectedStarts["20"] === "5"
        && complete.pidDialogPids.length === 2
        && complete.pidGroupInspectPending === true
        && complete.shown === 0);
}

// H2: the signal path needs a canonical start time; "0" is legitimate.
{
    const makeSignal = function (start) {
        return {
            pidDialogStartTime: start,
            pidDialogUid: 1000,
            pidPythonPath: "python3",
            pidActionScriptPath: "/tmp/pid-action.py",
            errors: [],
            setPidDialogError: function (message) {
                this.errors.push(message);
            }
        };
    };
    const signalContext = vm.createContext({
        root: {},
        pidSignalProcess: { running: false },
        Yassm: { I18n: { t: function (key) { return key; } }, SystemMetrics: { selfUid: 1000 } }
    });

    vm.runInContext(extractFunction(bar, "sendPidSignal") + "\nthis.send = sendPidSignal;", signalContext);

    const zero = makeSignal("0");

    signalContext.root = zero;
    signalContext.pidSignalProcess.running = false;
    signalContext.send(123, "TERM");
    check('a "0" start time can signal through the guarded helper',
        signalContext.pidSignalProcess.running === true
        && signalContext.pidSignalProcess.command[7] === "0"
        && zero.errors[zero.errors.length - 1] === "");

    const leading = makeSignal("0999");

    signalContext.root = leading;
    signalContext.pidSignalProcess.running = false;
    signalContext.send(123, "TERM");
    check("a non-canonical start time is refused by the signal path",
        signalContext.pidSignalProcess.running === false
        && leading.errors[leading.errors.length - 1] === "pid_dialog.gone");

    const empty = makeSignal("");

    signalContext.root = empty;
    signalContext.pidSignalProcess.running = false;
    signalContext.send(123, "TERM");
    check("an empty start time is refused by the signal path",
        signalContext.pidSignalProcess.running === false
        && empty.errors[empty.errors.length - 1] === "pid_dialog.gone");
}

// M9: the bar tooltip title value repeats the hovered bar segment reading.
{
    const formatContext = vm.createContext({});

    vm.runInContext(["formatRate", "pad", "roundToTen"].map(function (name) {
        return extractFunction(format, name);
    }).join("\n") + "\nthis.Format = { formatRate: formatRate, pad: pad, roundToTen: roundToTen };", formatContext);

    const Format = formatContext.Format;
    const titleContext = vm.createContext({
        root: {},
        Yassm: {}
    });

    vm.runInContext(extractFunction(bar, "titleValueFor") + "\nthis.titleValueFor = titleValueFor;", titleContext);

    const diskMetrics = { diskPercent: 42, diskReadKib: 0, diskWriteKib: 0 };
    const diskYassm = {
        SystemMetrics: diskMetrics,
        Format: Format
    };
    const makeSegment = function (key, icon, value, suffix, kind, width) {
        const valueText = Format.pad(value, width) + suffix;

        return {
            key: key,
            icon: icon,
            valueText: valueText,
            text: icon + " " + valueText,
            value: value,
            kind: kind
        };
    };
    const diskRoot = {
        paletteMissing: false,
        showDisk: true,
        dataModules: { disk: true },
        diskDisplay: "usage",
        iconDisk: "D",
        barConditionalAllows: function () {
            return true;
        },
        makeSegment: makeSegment,
        desktopModuleValue: function () {
            return "DESKTOP";
        },
        titleValueCache: {}
    };
    const makeDiskEntries = new Function("root", "Yassm", extractPropertyBody(bar, "segmentDiskEntries"));
    const diskEntries = makeDiskEntries(diskRoot, diskYassm);
    const diskSegment = diskEntries["disk"];

    diskRoot.segmentEntry = function (key) {
        return key === "disk" ? diskEntries["disk"] || null : null;
    };
    titleContext.root = diskRoot;
    titleContext.Yassm = diskYassm;

    check("the DISK bar segment reads its rounded usage", diskSegment.valueText.trim() === "40%");
    check("the DISK tooltip title value repeats the bar usage reading",
        titleContext.titleValueFor("disk") === diskSegment.valueText.trim()
        && titleContext.titleValueFor("disk") !== "DESKTOP");

    diskRoot.segmentEntry = function () {
        return null;
    };
    check("a hidden DISK segment keeps its last bar value",
        titleContext.titleValueFor("disk") === diskSegment.valueText.trim()
        && titleContext.titleValueFor("disk") !== "DESKTOP");
    check("a never-seen hidden segment falls back to the desktop value",
        titleContext.titleValueFor("cpu") === "DESKTOP");

    const ioRoot = Object.assign({}, diskRoot, {
        diskDisplay: "io",
        diskSingle: true,
        barConditionalAllows: function () {
            return true;
        }
    });
    const ioWrites = {
        SystemMetrics: { diskReadKib: 2048, diskWriteKib: 8192 },
        Format: Format
    };
    const ioReads = {
        SystemMetrics: { diskReadKib: 16384, diskWriteKib: 1024 },
        Format: Format
    };
    const writeEntries = makeDiskEntries(ioRoot, ioWrites);
    const readEntries = makeDiskEntries(ioRoot, ioReads);

    check("the single DISK I/O segment marks the busier write with a lowercase w",
        writeEntries["disk"].valueText.trim() === "w8.0M/s");
    check("the single DISK I/O segment marks the busier read with a lowercase r",
        readEntries["disk"].valueText.trim() === "r 16M/s");

    const dualRoot = Object.assign({}, ioRoot, { diskSingle: false });

    dualRoot.segmentEntry = function (key) {
        return makeDiskEntries(dualRoot, ioReads)[key] || null;
    };
    titleContext.root = dualRoot;
    const dualEntries = makeDiskEntries(dualRoot, ioReads);

    check("DISK Single off splits reads and writes into two segments",
        dualEntries["disk"] === undefined
        && dualEntries["diskRead"].valueText.trim() === "r 16M/s"
        && dualEntries["diskWrite"].valueText.trim() === "w1.0M/s");
    check("a hovered DISK read segment keeps its own rate",
        titleContext.titleValueFor("diskRead") === "r 16M/s"
        && titleContext.titleValueFor("diskWrite") === "w1.0M/s");
    check("DISK Single defaults on", bar.includes('setting("diskSingle", true)'));

    const netMetrics = {
        hasNetwork: true,
        networkRxKib: 12345,
        networkTxKib: 99999,
        activeWifi: false
    };
    const netYassm = {
        SystemMetrics: netMetrics,
        Format: Format
    };
    const netRoot = {
        paletteMissing: false,
        showNet: true,
        dataModules: { net: true },
        netSingle: false,
        iconNetOff: "x",
        iconWifi: "w",
        iconEthernet: "e",
        barConditionalAllows: function () {
            return true;
        },
        desktopModuleValue: function () {
            return "DESKTOP";
        },
        titleValueCache: {}
    };
    const makeNetEntries = new Function("root", "Yassm", extractPropertyBody(bar, "segmentNetEntries"));
    const netEntries = makeNetEntries(netRoot, netYassm);

    netRoot.segmentEntry = function (key) {
        return Object.prototype.hasOwnProperty.call(netEntries, key) ? netEntries[key] : null;
    };
    titleContext.root = netRoot;
    titleContext.Yassm = netYassm;

    check("the NET download segment reads the download rate without a second arrow",
        netEntries.netDown.valueText.trim() === "12M/s");
    check("the split NET segments keep the link icon (Ethernet when wired)",
        netEntries.netDown.icon === "e" && netEntries.netUp.icon === "e");
    check("the NET upload segment reads the upload rate without a second arrow",
        netEntries.netUp.valueText.trim() === "98M/s");
    check("a hovered netDown uses the download rate, not the busier upload",
        titleContext.titleValueFor("netDown") === netEntries.netDown.valueText.trim()
        && titleContext.titleValueFor("netDown") !== netEntries.netUp.valueText.trim());
    check("a hovered netUp uses the upload rate",
        titleContext.titleValueFor("netUp") === netEntries.netUp.valueText.trim());

    const singleRoot = Object.assign({}, netRoot, {
        netSingle: true,
        titleValueCache: {},
        segmentEntry: function () {
            return null;
        }
    });
    singleRoot.segmentEntry = function (key) {
        const entries = makeNetEntries(singleRoot, netYassm);

        return entries[key] || null;
    };
    titleContext.root = singleRoot;

    const singleEntries = makeNetEntries(singleRoot, netYassm);

    check("the single NET segment uses the busier direction",
        titleContext.titleValueFor("net") === singleEntries.net.valueText.trim() && singleEntries.net.valueText.includes("↑"));

    const iconContext = vm.createContext({ root: {} });

    vm.runInContext(extractFunction(bar, "titleIconFor") + "\nthis.titleIconFor = titleIconFor;", iconContext);
    iconContext.root = {
        desktopTitleIcon: function (key) {
            return "generic:" + key;
        }
    };
    check("the split, offline and combined NET title icons share the link glyph",
        iconContext.titleIconFor("netDown") === "generic:net"
        && iconContext.titleIconFor("netUp") === "generic:net"
        && iconContext.titleIconFor("netOffline") === "generic:net"
        && iconContext.titleIconFor("net") === "generic:net");
}

// B9: choosing Custom with an empty command keeps the previous preset.
{
    const state = {
        clickRow: {
            moduleKey: "cpu",
            pendingCustom: "",
            panel: {
                target: "preset:monitor",
                calls: [],
                clickTarget: function () {
                    return this.target;
                },
                setClickTarget: function (key, value) {
                    this.calls.push([key, value]);
                    this.target = value;
                }
            },
            focusCommand: function () {}
        },
        Yassm: {
            Format: {
                isCommandTarget: function (target) {
                    return target.startsWith("cmd:") || target.startsWith("cmd2:");
                },
                commandPrefix: function (target) {
                    return target.startsWith("cmd2:") ? "cmd2:" : "cmd:";
                }
            }
        },
        Qt: {
            callLater: function () {}
        },
        commandField: {
            forceActiveFocus: function () {}
        },
        text: ""
    };
    const context = vm.createContext(state);

    vm.runInContext("this.onChanged = " + extractInlineFunction(click, "onChanged: function (value)"),
        context);
    vm.runInContext("this.onEditing = function () {" + extractInlineBody(click, "onEditingFinished: {") + "\n};",
        context);

    context.onChanged("custom");
    check("selecting Custom with an empty command keeps the preset target",
        state.clickRow.panel.calls.length === 0 && state.clickRow.panel.target === "preset:monitor"
        && state.clickRow.pendingCustom === "custom");

    context.text = "   ";
    context.onEditing();
    check("leaving the empty custom command still keeps the preset target",
        state.clickRow.panel.calls.length === 0 && state.clickRow.panel.target === "preset:monitor"
        && state.clickRow.pendingCustom === "");

    context.onChanged("custom");
    context.text = "  htop  ";
    context.onEditing();
    check("a non-empty custom command is stored",
        state.clickRow.panel.target === "cmd:htop"
        && state.clickRow.panel.calls.length === 1 && state.clickRow.pendingCustom === "");

    state.clickRow.panel.calls = [];
    state.clickRow.panel.target = "cmd:worker";
    context.onChanged("custom_interactive");
    check("switching an existing command to interactive keeps its command",
        state.clickRow.panel.target === "cmd2:worker" && state.clickRow.pendingCustom === "");

    state.clickRow.panel.calls = [];
    state.clickRow.panel.target = "preset:monitor";
    context.onChanged("custom");
    const presetTail = "preset:monitor".slice("cmd:".length);

    context.text = presetTail;
    context.onEditing();
    check("a pending custom command equal to the old preset tail is still stored with the pending prefix",
        state.clickRow.panel.target === "cmd:" + presetTail
        && state.clickRow.panel.calls.length === 1 && state.clickRow.pendingCustom === "");
}

// Settings opening is kept warm; the Settings gear can show desktop widgets
// on a double click.
{
    const closeBody = extractFunction(bar, "close");
    const reloadBody = extractFunction(bar, "reloadSettingsPanel");
    const openBody = extractFunction(bar, "open");

    checkFor("Closing Settings keeps the panel loaded", bar, "// Keep the hidden panel loaded");
    checkNotFor("Closing Settings no longer unloads the panel", closeBody, "settingsLoader.active = false");
    checkFor("Reloading Settings unloads the panel once", reloadBody,
        "settingsLoader.active = false;\n            Qt.callLater(root.open);");
    checkFor("The settings panel loads with the widget", bar, "active: !root.paletteMissing");
    checkNotFor("No timer delays the settings panel load", bar, "settingsPreloadTimer");
    checkFor("Opening Settings assigns the host only on change", openBody, "if (panel.hostWidget !== root) {");
    checkFor("The Settings double-click option is read from its setting", bar,
        'readonly property bool settingsDoubleClickDesktopWidgets: setting("settingsDoubleClickDesktopWidgets", false) === true');
    checkFor("The Settings double-click option is exported", bar,
        "entry.settingsDoubleClickDesktopWidgets = root.settingsDoubleClickDesktopWidgets;");
    checkFor("The settings widget delay handles the desktop-widget double click", bar,
        "if (isLeft && root.settingsDoubleClickDesktopWidgets) {");
    checkFor("The overlay catches the Settings double click before the global trigger", bar,
        "if (root.settingsDoubleClickDesktopWidgets && root.settingsDesktopClickPending) {");
    checkFor("The show-desktop-widgets preset uses the shared action", bar,
        'if (preset === "desktopWidgets") {\n            root.showDesktopWidgets();\n            return;\n        }');

    const state = { root: {} };
    const context = vm.createContext(state);

    vm.runInContext(extractFunction(bar, "showDesktopWidgets") + "\nthis.show = showDesktopWidgets;", context);

    let dismissed = 0;
    let focus = 0;
    const updates = [];

    state.root = {
        desktopModules: ["cpu"],
        desktopWidgetsVisible: false,
        desktopFocusSlot: 3,
        desktopShownHere: false,
        dismissTooltip: function () { dismissed += 1; },
        updateSetting: function (key, value) { updates.push([key, value]); },
        focusDesktopWorkspace: function (slot) { focus = slot; }
    };
    context.show();
    check("the shared action shows the widgets, closes the bubble and focuses the slot",
        dismissed === 1 && updates.length === 1 && updates[0][0] === "desktopWidgetsVisible"
        && updates[0][1] === true && focus === 3);

    state.root.desktopModules = [];
    dismissed = 0;
    focus = 0;
    updates.length = 0;
    context.show();
    check("without desktop widgets the shared action is inert",
        dismissed === 0 && updates.length === 0 && focus === 0);

    checkFor("Opening Settings activates the loader", openBody,
        "settingsLoader.active = true;");
    checkFor("Opening Settings defers the deps check after the first frame", openBody,
        "panel.panelOpen = true;\n\n        // Context checks can wait for the first frame: the panel is already\n        // on screen, and neither script is needed to paint it.\n        Qt.callLater(function () {\n            Yassm.SystemMetrics.ensureDeps();\n        });");
    checkFor("Opening Settings marks the panel open logically", openBody, "panel.panelOpen = true;");
    checkFor("Closing Settings clears the logical open state", closeBody, "panel.panelOpen = false;");
    checkFor("The Settings surface stays pre-mapped only behind its flag", bar,
        'readonly property bool settingsPreMappedSurface: setting("settingsPreMappedSurface", false) === true');
    checkFor("The preloaded panel receives the temporary pre-map flag", bar,
        "if (panel.preMapped !== root.settingsPreMappedSurface) {\n            panel.preMapped = root.settingsPreMappedSurface;\n        }");
    checkFor("A pre-mapped closed surface has zero opacity", panel,
        "opacity: root.preMapped && !root.panelOpen ? 0 : 1");
    checkFor("The closed pre-mapped surface hides the settings card", panel,
        "// The window itself has no opacity: hide the card (and everything");
    checkFor("A pre-mapped closed surface has an empty input mask", panel,
        "item: root.preMapped && !root.panelOpen ? null : backdrop");
    checkFor("A pre-mapped closed surface takes no keyboard focus", panel,
        "WlrLayershell.keyboardFocus: root.preMapped && !root.panelOpen\n        ? WlrKeyboardFocus.None : WlrKeyboardFocus.OnDemand");
    checkFor("The backdrop only closes an open panel", panel,
        "if (root.panelOpen && root.hostWidget) {\n                root.hostWidget.close();\n            }");
    checkFor("The Settings panel tracks its logical open state", panel,
        "property bool panelOpen: false");
    checkFor("The pre-map flag defaults off", bar, 'setting("settingsPreMappedSurface", false) === true');
    checkFor("The pre-map flag is exported", bar, "entry.settingsPreMappedSurface = root.settingsPreMappedSurface;");
    checkFor("Bar widget rows are created only when the bar section opens", panel,
        'model: root.openSection === "bar" ? root.barWidgetRows : []');
    checkFor("Tooltip option rows are created only when the tooltip section opens", panel,
        'model: root.openSection === "tooltip" ? root.tooltipOptionRows : []');
    checkFor("Sensor rows are created only when the sensors subsection opens", panel,
        'model: root.openSection === "data" && root.openSubsection === "sensors" ? root.detectedSensors : []');
    checkFor("Mount rows are created only when the mounts subsection opens", panel,
        'model: root.openSection === "data" && root.openSubsection === "mounts" ? root.mountOptions : []');
    checkFor("The desktop section is loaded on demand", panel,
        'source: Qt.resolvedUrl("SettingsDesktopSection.qml").toString()');
    checkFor("The desktop section loader follows the open section", panel,
        'active: root.openSection === "desktop"');
    checkFor("The theme role tables load on their subsection", panel,
        'active: root.openSection === "theme" && root.openSubsection === "themeBar"');
    checkFor("The file picker browses only while it is open", panel,
        'folder: root.fileDialogOpen ? root.fileDialogUrl(root.fileDialogDir) : ""');
    checkFor("The preloaded Settings panel gets its host and screen before the click", bar, "onItemChanged: root.prepareSettingsPanel()");
    checkFor("The Settings gear opens on the first click without a timer", bar,
        'if (root.settingsDesktopClickPending && clickAt - root.settingsDesktopClickAt <= 400) {');
    checkNotFor("The Settings gear no longer waits for the single-click timer", bar,
        'root.pendingClickKey = "settings";');
}

// A settings import writes the whole entry once instead of once per key.
{
    const state = { root: {}, calls: [] };
    const context = vm.createContext(state);

    vm.runInContext(extractFunction(bar, "applySettingsBatch") + "\nthis.apply = applySettingsBatch;", context);

    state.root = {
        moduleName: "io.github.jotenakis2.yassm",
        settings: {},
        settingsEntry: function () { return { refreshInterval: 2, cpuGreen: 10 }; },
        bar: {
            shell: {
                updateEntryInline: function (id, entry) { state.calls.push([id, entry]); }
            }
        }
    };

    context.apply({ refreshInterval: 3, cpuGreen: 60 });

    check("the batched settings update rebuilds and writes the entry once",
        state.calls.length === 1 && state.calls[0][0] === "io.github.jotenakis2.yassm"
        && state.calls[0][1].refreshInterval === 3 && state.calls[0][1].cpuGreen === 60
        && state.root.settings === state.calls[0][1]);

    state.calls.length = 0;
    context.apply({});
    check("an empty batch leaves the stored entry untouched", state.calls.length === 0);
}

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("bar audit tests pass");
