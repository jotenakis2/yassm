// Regression tests for the tooltip audit fixes in TooltipContent.qml:
// sanitizer delegation, complete PID identities, systemd unknown counts and
// the single-GPU usage fallback when the graph is not drawn.
//
// The QML builder cannot be imported by node: its plain JavaScript functions
// are sliced out of the source and evaluated in a VM context with the shared
// Sanitize and Graph libraries and stubbed metrics/settings.

import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = readFileSync(new URL("../TooltipContent.qml", import.meta.url), "utf8");
const viewSource = readFileSync(new URL("../TooltipView.qml", import.meta.url), "utf8");
const sanitizeSource = readFileSync(new URL("../lib/Sanitize.js", import.meta.url), "utf8")
    .replace(/^\.pragma library\s*/, "");
const graphSource = readFileSync(new URL("../lib/Graph.js", import.meta.url), "utf8")
    .replace(/^\.pragma library\s*/, "");

const start = source.indexOf("    function content(");
const end = source.lastIndexOf("\n}");

if (start < 0 || end < start) {
    console.error("FAIL cannot slice the functions out of TooltipContent.qml");
    process.exit(1);
}

const functions = source.slice(start, end);
const sanitizeContext = vm.createContext({});

vm.runInContext(`${sanitizeSource}\nthis.api = { clean };`, sanitizeContext);

const Sanitize = sanitizeContext.api;
const graphContext = vm.createContext({});

vm.runInContext(
    `${graphSource}\nthis.api = { historyTrend, trendArrow, rateCeiling, loadScaleCeiling, bucketPeak, bucketPeaks, graphRuler, graphTicks, linePoints, lineSegments, lineSeries };`,
    graphContext,
);

const Graph = graphContext.api;
let failures = 0;

function check(label, actual, expected) {
    const ok = String(actual) === String(expected);

    if (!ok) {
        failures += 1;
    }

    console.log(`  ${ok ? "ok  " : "FAIL"} ${label}${ok ? "" : ` (got ${JSON.stringify(actual)}, want ${JSON.stringify(expected)})`}`);
}

const markers = {
    sectionMark: "\u0001",
    centeredMark: "\u0002",
    boldMark: "\u0003",
    dimMark: "\u0004",
    dimEndMark: "\u0005",
    smallMark: "\u0006",
    smallEndMark: "\u0007",
    faintMark: "\u0008",
    faintEndMark: "\u0009",
    criticalMark: "\u000B",
    criticalEndMark: "\u000C",
    rightMark: "\u000E",
    valueMark: "\u000F",
    valueEndMark: "\u0010",
    headerMark: "\u0011",
    headerEndMark: "\u0012",
    normalMark: "\u0013",
    normalEndMark: "\u0014",
    labelMark: "\u0017",
    labelEndMark: "\u0018",
    packageMark: "\u0019",
    packageEndMark: "\u001A",
    axisMark: "\u0015",
    axisEndMark: "\u0016",
    legendMark: "\uE004",
    legendEndMark: "\uE005",
    plotMark: "\u001B",
    rulerMark: "\u000D",
    coreValueMark: "\u001C",
    coreValueEndMark: "\u001D",
    coreBarMark: "\u001E",
    coreBarEndMark: "\u001F",
    pidMark: "\uE000",
    pidEndMark: "\uE001",
    pidActionMark: "\uE006",
    pidActionEndMark: "\uE007",
    linkMark: "\uE008",
    linkEndMark: "\uE009",
    italicMark: "\uE00A",
    mountMark: "\uE002",
    mountEndMark: "\uE003",
    chartMark: "\uE00B"
};

function stripMarkers(text) {
    return String(text).replace(/[\u0001-\u001F\uE000-\uE00F]/g, "");
}

function createHarness() {
    const ctx = {
        compact: false,
        sectionRuleStyle: "dashed",
        showGraphs: false,
        showExtended: false,
        desktop: false,
        graphWidthChars: 0,
        graphRows: 4,
        graphScale: "percentage",
        extendedModules: {},
        sensorNames: {},
        mounts: {},
        mountsWidth: 0,
        setMountsWidth: function () {},
        iconAlert: "!",
        iconBatteryEmpty: "B",
        iconBatteryFull: "B",
        iconCpu: "C",
        iconDisk: "D",
        iconEthernet: "E",
        iconFan: "f",
        iconGhost: "g",
        iconGraph: "T",
        iconGpu: "G",
        iconLoadHigh: "L",
        iconMemory: "M",
        iconPackageUpdate: "p",
        iconProc: "P",
        iconServer: "R",
        iconSwap: "S",
        iconTemp: "t",
        iconUptime: "U",
        iconUser: "U",
        iconWifi: "W",
        iconVpn: "V",
        iconZip: "Z"
    };
    const metrics = {
        ensureUserNames: function () {},
        ensureSelfUid: function () {},
        ensureDeps: function () {},
        ensureInstallDate: function () {},
        historySeconds: 300,
        historyLength: 100,
        gpuHistoryLength: 100,
        gpuSampleInterval: 1000,
        fastIntervalMs: 1000,
        gpuCards: [],
        gpu: null,
        gpuHistory: [],
        gpuPowerW: 0,
        gpuKind: "",
        gpuTemperatureC: 0,
        gpuVramTotalKb: 0,
        gpuVramUsedKb: 0,
        gpuMemoryPath: "",
        gpuUmaUsedKb: 0,
        gpuUmaMaxKb: 0,
        gpuPrimaryId: "",
        gpuProcessRows: {},
        load1: 0,
        load5: 0,
        load15: 0,
        nproc: 4,
        cpuPercent: 0,
        memoryPercent: 0,
        swapPercent: 0,
        diskReadKib: 0,
        diskWriteKib: 0,
        networkRxKib: 0,
        networkTxKib: 0,
        hasSwap: false,
        hasPowerRail: false,
        loadHistory: [],
        cpuHistory: [],
        memoryHistory: [],
        swapHistory: [],
        systemdStats: {},
        swapDevices: [],
        swapTotalKb: 0,
        swapUsedKb: 0,
        zramStats: {},
        hasZswap: false,
        vpnInterface: "",
        vpnKind: "",
        missingDeps: [],
        kernelVersion: "7.3.0-test",
        omarchyVersion: "4.6.0-test",
        waylandVersion: "1.26.0",
        hyprlandVersion: "0.57.2",
        quickshellVersion: "0.3.2",
        ensureSystemVersions: function () {},
        accountCpuPercent: function (value) { return Number(value) || 0; },
        temperatures: [],
        fans: []
    };
    const model = {
        ctx: ctx,
        smallRatio: 0.78,
        blockWidthChars: 0,
        chartCache: { next: 1, entries: {} }
    };
    const translations = {
        "title.gpu": "GPU",
        "title.load": "Load",
        "title.swap": "Swap",
        "title.cpu": "CPU",
        "title.ram": "RAM",
        "title.disk": "Disk",
        "title.net": "NET",
        "gpu.usage": "Usage",
        "common.unavailable": "n/a",
        "head.data": "Data",
        "head.trend": "Trend",
        "head.io": "io",
        "head.interface": "interface",
        "graph.max": "max",
        "graph.ago": "%1 ago",
        "graph.now": "now",
        "common.cum": "cum",
        "net.lan": "LAN",
        "net.wan": "WAN",
        "net.vpn": "VPN",
        "title.packages": "Packages",
        "packages.pacman": "pacman",
        "packages.flatpak": "flatpak",
        "packages.mise": "mise",
        "packages.plugins": "plugins",
        "packages.user": "user",
        "packages.system": "system",
        "packages.explicit": "explicit",
        "packages.total": "total",
        "packages.enabled": "enabled",
        "packages.foreign": "foreign",
        "packages.updates": "updates",
        "packages.last_update": "last update",
        "common.unknown": "unknown",
        "settings.version": "Version",
        "settings.recording_on": "Recorder ON",
        "settings.recording_off": "Recorder OFF",
        "settings.system": "System",
        "group.you": "you",
        "group.root": "root",
        "group.others": "others",
        "head.systemd": "Systemd",
        "systemd.services": "services",
        "systemd.timers": "timers",
        "systemd.active": "active",
        "systemd.running": "running",
        "systemd.user_short": "user",
        "module.load": "Load",
        "head.other_metrics": "Other metrics",
        "head.disk": "Disk",
        "head.memory": "RAM",
        "head.zram": "zram",
        "head.zswap": "zswap"
    };
    const Yassm = {
        I18n: {
            t: function (key) {
                return translations[key] === undefined ? key : translations[key];
            },
            tf: function (key, values) {
                let text = Yassm.I18n.t(key);

                for (let i = 0; i < values.length; i++) {
                    text = text.replace(new RegExp("%" + (i + 1), "g"), String(values[i]));
                }

                return text;
            },
            plural: function (key, count) {
                return String(count);
            }
        },
        Format: {
            formatKib: function (value) { return String(Math.round(Number(value) || 0)) + " KiB"; },
            formatKibAsGib: function (value) { return String(Math.round(Number(value) || 0)) + " GiB"; },
            snapSwapKb: function (value) { return Number(value) || 0; },
            formatRateField: function (value) { return String(Math.round(Number(value) || 0)).padStart(3, " ") + " KiB/s"; },
            formatRate: function (value) { return String(Math.round(Number(value) || 0)); },
            formatRateLong: function (value) { return String(Math.round(Number(value) || 0)); },
            formatLoad: function (value) { return (Number(value) || 0).toFixed(2); },
            cleanSensorName: function (value) { return String(value); },
            formatDuration: function (value) { return String(value); },
            formatBand: function (value) { return String(value); },
            formatSessionCell: function (value, label) { return "(" + label + " " + Math.round(Number(value) || 0) + ")"; },
            formatSessionCompact: function (value, label) { return label + " " + Math.round(Number(value) || 0); },
            countryFlag: function () { return ""; },
            roundToTen: function (value) { return value; },
            roundSize: function (value) { return String(Math.round(Number(value) || 0)); }
        },
        SystemMetrics: metrics,
        Sensors: {
            displayName: function (names, key, fallback) { return String(fallback); },
            isHidden: function () { return false; },
            hiddenIndex: function () { return {}; }
        }
    };
    const context = vm.createContext({
        ...markers,
        Sanitize: Sanitize,
        Graph: Graph,
        ctx: ctx,
        model: model,
        blockWidthChars: 0,
        Yassm: Yassm,
        Qt: {
            callLater: function (callback) { callback(); }
        }
    });

    vm.runInContext(
        `${functions}\nthis.api = { safeText, rowPidField, content, swapRows, systemdCountText, brailleGraph, graphScaleText, insertGraph, visibleCells, linesFloor, netProcessTable, diskProcessTable, processTable, pidField, userSummaryLine, pressureLine };`,
        context,
    );

    return {
        api: context.api,
        ctx: ctx,
        metrics: metrics,
        yassm: Yassm
    };
}

console.log("safeText delegates to the shared sanitizer");
{
    const { safeText } = createHarness().api;

    check("drops U+2028 line separator", safeText("foo\u2028bar"), "foo bar");
    check("drops U+200B zero width space", safeText("foo\u200Bbar"), "foo bar");
    check("drops U+FEFF byte order mark", safeText("\uFEFFfoo"), " foo");
    check("drops a tag character", safeText("foo" + String.fromCodePoint(0xE0020) + "bar"), "foo bar");
    check("keeps a normal name untouched", safeText("Firefox Web Content"), "Firefox Web Content");
}

console.log("rowPidField needs a complete identity");
{
    const { rowPidField } = createHarness().api;
    const complete = rowPidField({
        pid: 1234,
        uid: 1000,
        starttime: "5678",
        actionName: "firefox"
    }, 7);

    check("complete single row carries an action", complete.indexOf("\uE006") >= 0, true);
    check("complete single row keeps the action format", complete.indexOf("pid:1234:1000:5678:firefox") >= 0, true);

    const missing = rowPidField({
        pid: 1234,
        uid: 1000,
        starttime: "",
        actionName: "firefox"
    }, 7);

    check("a row without start time has no action marks", missing.indexOf("\uE006") < 0 && missing.indexOf("\uE007") < 0, true);
    check("a row without start time still renders its PID", missing.indexOf("1234") >= 0, true);
    check("a row without start time has no hidden action", missing.indexOf("pid:") < 0, true);

    const completeGroup = rowPidField({
        multi: true,
        multiCount: 2,
        pids: [10, 20],
        starttimes: { "10": "111", "20": "222" },
        uid: 1000,
        actionSource: "net",
        actionName: "app"
    }, 7);

    check("a complete group carries an action", completeGroup.indexOf("\uE006") >= 0, true);
    check("a complete group keeps every start time", completeGroup.indexOf("app:net:1000:app:10.111%2C20.222") >= 0, true);

    const partialGroup = rowPidField({
        multi: true,
        multiCount: 2,
        pids: [10, 20],
        starttimes: { "10": "111" },
        uid: 1000,
        actionSource: "net",
        actionName: "app"
    }, 7);

    check("a group missing one start time has no action marks", partialGroup.indexOf("\uE006") < 0 && partialGroup.indexOf("\uE007") < 0, true);
    check("a group missing one start time keeps its label", partialGroup.indexOf("(x2)") >= 0, true);
    check("a group missing one start time has no hidden action", partialGroup.indexOf("app:") < 0, true);

    const zero = rowPidField({
        pid: 1,
        uid: 0,
        starttime: "0",
        actionName: "kernel"
    }, 7);

    check("a zero start time carries an action", zero.indexOf("\uE006") >= 0 && zero.indexOf("\uE007") >= 0, true);
    check("a zero start time keeps the action format", zero.indexOf("pid:1:0:0:kernel") >= 0, true);

    const zeroGroup = rowPidField({
        multi: true,
        multiCount: 2,
        pids: [10, 20],
        starttimes: { "10": "0", "20": "222" },
        uid: 1000,
        actionSource: "net",
        actionName: "app"
    }, 7);

    check("a group with a zero start time carries an action", zeroGroup.indexOf("\uE006") >= 0, true);
    check("a group with a zero start time keeps the action format", zeroGroup.indexOf("app:net:1000:app:10.0%2C20.222") >= 0, true);

    const mapOnly = rowPidField({
        pid: 4321,
        uid: 1000,
        starttimes: { "4321": "999" },
        actionName: "bash"
    }, 7);

    check("a single row with only starttimes carries an action", mapOnly.indexOf("pid:4321:1000:999:bash") >= 0, true);

    const emptyFallback = rowPidField({
        pid: 4321,
        uid: 1000,
        starttime: "",
        starttimes: { "4321": "999" },
        actionName: "bash"
    }, 7);

    check("an empty starttime falls back to starttimes", emptyFallback.indexOf("pid:4321:1000:999:bash") >= 0, true);

    for (const bad of ["00123", "", undefined, "-5"]) {
        const row = {
            pid: 1234,
            uid: 1000,
            actionName: "firefox"
        };

        if (bad !== undefined) {
            row.starttime = bad;
        }

        const text = rowPidField(row, 7);
        const label = JSON.stringify(bad) === undefined ? "missing" : JSON.stringify(bad);

        check(`single start ${label} has no action marks`, text.indexOf("\uE006") < 0 && text.indexOf("\uE007") < 0, true);
        check(`single start ${label} has no hidden action`, text.indexOf("pid:") < 0, true);
    }

    const badGroups = [
        { label: "leading zero", starttimes: { "10": "00123", "20": "222" } },
        { label: "empty", starttimes: { "10": "", "20": "222" } },
        { label: "missing", starttimes: { "10": "111" } },
        { label: "negative", starttimes: { "10": "-5", "20": "222" } }
    ];

    for (const group of badGroups) {
        const text = rowPidField({
            multi: true,
            multiCount: 2,
            pids: [10, 20],
            starttimes: group.starttimes,
            uid: 1000,
            actionSource: "net",
            actionName: "app"
        }, 7);

        check(`group start ${group.label} has no action marks`, text.indexOf("\uE006") < 0 && text.indexOf("\uE007") < 0, true);
        check(`group start ${group.label} has no hidden action`, text.indexOf("app:") < 0, true);
        check(`group start ${group.label} keeps its label`, text.indexOf("(x2)") >= 0, true);
    }
}

console.log("plain PID rows are not clickable");
{
    check("PID clicks require a complete action", viewSource.indexOf('root.pidClickEnabled && runPid && runAction !== ""') >= 0, true);
    check("PID clicks only send the action", viewSource.indexOf("root.pidClicked(runAction);") >= 0
        && viewSource.indexOf('root.pidClicked(runAction !== "" ? runAction : runText.trim())') < 0, true);
    check("PID runs render at the body size", viewSource.indexOf("font.pixelSize: runSmall && !runPid ? Style.font.body * 0.78 : Style.font.body") >= 0, true);
    check("PID runs sit on the body baseline", viewSource.indexOf("y: runSmall && !runPid ? root.smallBaselineOffset : 0") >= 0, true);
    check("PID runs keep the small colour role", viewSource.indexOf(': runPid ? Yassm.Roles.color("small", root.surface)') >= 0, true);
}

console.log("temperature graph signed scale");
{
    const harness = createHarness();
    const { brailleGraph, graphScaleText, insertGraph } = harness.api;
    const ctx = harness.ctx;

    ctx.showGraphs = true;
    ctx.graphScale = "auto";
    ctx.graphWidthChars = 35;

    const negative = brailleGraph([-5, -3, -1], 4, 35, 0, false, undefined, undefined, 100, false, false, true);
    const lower = Array.from(negative).slice(Math.floor(negative.length / 2)).join("");

    check("negative-only graph top is 0", negative.topValue, 0);
    check("negative-only graph peak is -1", negative.peakValue, -1);
    check("negative-only graph floor is -10", negative.floorValue, -10);
    check("negative-only graph draws non-blank glyphs in the lower half", /[\u2801-\u28FF]/.test(lower), true);
    check("scale text renders 0 °C", graphScaleText(negative.topValue, "\u00B0C").trim(), "0 °C");
    check("peak text renders -1 °C", graphScaleText(negative.peakValue, "\u00B0C").trim(), "-1 °C");
    check("non-temperature zero stays empty", graphScaleText(0, "%"), "");
    check("non-temperature negative stays empty", graphScaleText(-1, "%"), "");

    const negativeLines = [];

    insertGraph(negativeLines, 0, [-5, -3, -1], "Sensors", 0, false, undefined, undefined, 100, "\u00B0C");
    const negativeText = negativeLines.map(stripMarkers).join("\n");

    check("negative-only caption shows the zero scale", negativeText.indexOf("0 °C") >= 0, true);
    check("negative-only caption shows the negative peak", negativeText.indexOf("max -1 °C") >= 0, true);

    ctx.graphScale = "percentage";

    const absolute = brailleGraph([105, 106, 107], 10, 35, 100, false, undefined, undefined, 3, false, false, true);
    const absoluteRows = Array.from(absolute).map(stripMarkers);

    check("above-100 absolute top grows to 110", absolute.topValue, 110);
    check("above-100 absolute peak stays 107", absolute.peakValue, 107);
    check("above-100 absolute rows are not all fully saturated", absoluteRows.some(function (row) {
        return row.indexOf("\u28FF") < 0;
    }), true);

    const absoluteLines = [];

    insertGraph(absoluteLines, 0, [105, 106, 107], "Sensors", 100, false, undefined, undefined, 3, "\u00B0C");
    const absoluteText = absoluteLines.map(stripMarkers).join("\n");

    check("absolute caption shows 110 °C", absoluteText.indexOf("110 °C") >= 0, true);
    check("absolute caption shows max 107 °C", absoluteText.indexOf("max 107 °C") >= 0, true);

    ctx.graphScale = "auto";

    const mixed = brailleGraph([-5, 20], 4, 35, 0, false, undefined, undefined, 2, false, false, true);

    check("mixed negative/positive history floor is -10", mixed.floorValue, -10);
    check("mixed negative/positive history top is 20", mixed.topValue, 20);

    ctx.graphScale = "percentage";

    const zeroForced = brailleGraph([-5, 20], 4, 35, 0, false, undefined, undefined, 2, false, false, true);

    check("a non-positive forced scale uses the signed auto scale", zeroForced.floorValue, -10);
    check("a non-positive forced scale keeps the signed auto top", zeroForced.topValue, 20);

    ctx.graphScale = "auto";

    const positive = brailleGraph([20, 40, 60], 4, 35, 0, false, undefined, undefined, 3, false, false, true);

    check("a positive-only history keeps its top", positive.topValue, 60);
    check("a positive-only history keeps its floor", positive.floorValue, 0);
}

console.log("systemd unknown counts");
{
    const harness = createHarness();
    const { content, systemdCountText } = harness.api;

    harness.ctx.loadOtherSystemd = true;
    harness.ctx.loadStats = false;
    harness.metrics.systemdStats = {
        system: { serviceActive: -1, serviceRunning: 0, timerActive: 3, timerRunning: -1 },
        user: { serviceActive: -1, serviceRunning: 1, timerActive: 0, timerRunning: -1 }
    };

    const unknown = content("load", false);
    const cleanLines = function (lines) {
        return lines.map(function (line) {
            return stripMarkers(line.text.replace(/\uE006[^\uE007]*\uE007/g, ""));
        });
    };
    const unknownText = cleanLines(unknown.lines).join("\n");

    check("unknown systemd count renders as --", unknownText.indexOf("active -- (--)") >= 0, true);
    check("unknown systemd count never leaks -1", unknownText.indexOf("-1") >= 0, false);
    check("a real zero systemd count stays zero", unknownText.indexOf("running  0") >= 0, true);
    check("systemdCountText maps -1 to --", systemdCountText(-1), "--");
    check("systemdCountText keeps a real zero", systemdCountText(0), "0");

    harness.metrics.systemdStats = {
        system: { serviceActive: 0, serviceRunning: 0, timerActive: 0, timerRunning: 0 },
        user: { serviceActive: 0, serviceRunning: 0, timerActive: 0, timerRunning: 0 }
    };

    const zero = content("load", false);
    const zeroText = cleanLines(zero.lines).join("\n");
    const rawTexts = zero.lines.map(function (line) {
        return line.text;
    });
    const rawService = rawTexts.filter(function (text) {
        return text.indexOf("services") >= 0 && text.indexOf("active") >= 0;
    })[0] || "";
    const rawTimer = rawTexts.filter(function (text) {
        return text.indexOf("timers") >= 0 && text.indexOf("active") >= 0;
    })[0] || "";
    const rawUserHeader = rawTexts.filter(function (text) {
        return text.indexOf("\u0006user\u0007") >= 0;
    })[0] || "";

    check("all real zero counts render as 0", zeroText.indexOf("active 0 (0)") >= 0, true);
    check("all real running zeros render as 0", zeroText.indexOf("running 0 (0)") >= 0, true);
    check("the systemd values carry system and user actions for both states",
        rawService.indexOf("systemd:system:service:active") >= 0
        && rawService.indexOf("systemd:user:service:active") >= 0
        && rawService.indexOf("systemd:system:service:running") >= 0
        && rawService.indexOf("systemd:user:service:running") >= 0
        && rawTimer.indexOf("systemd:system:timer:active") >= 0
        && rawTimer.indexOf("systemd:user:timer:running") >= 0,
        true);
    check("a small user label sits over each user count", (rawUserHeader.match(/\u0006user\u0007/g) || []).length === 2, true);
    harness.ctx.desktop = true;
    const desktopSystemd = content("load", false);
    check("desktop systemd counts carry no links",
        desktopSystemd.lines.every(function (line) {
            return line.text.indexOf("systemd:") < 0;
        }),
        true);
    harness.ctx.desktop = false;
}

console.log("other metrics carry the window peak and its age");
{
    const harness = createHarness();
    const { content } = harness.api;
    const ctx = harness.ctx;
    const metrics = harness.metrics;

    ctx.loadOtherCpu = true;
    ctx.loadOtherGpu = true;
    ctx.loadOtherRam = true;
    ctx.loadOtherSwap = true;
    ctx.loadOtherTasks = true;
    ctx.taskCount = 134;
    ctx.threadCount = 715;
    metrics.fastIntervalMs = 60000;
    metrics.gpuSampleInterval = 60000;
    metrics.cpuPercent = 10;
    metrics.cpuHistory = [10, 45, 20, 15, 10];
    metrics.gpu = 0;
    metrics.gpuHistory = [5, 80, 10, 0, 2, 1];
    metrics.memoryPercent = 42;
    metrics.memoryHistory = [30, 50, 42];
    metrics.hasSwap = true;
    metrics.swapPercent = 0;
    metrics.swapHistory = [3, 70, 5, 0];
    const historyNow = Date.now();

    ctx.taskHistory = [
        { value: 999, at: historyNow - 600000 },
        { value: 120, at: historyNow - 240000 },
        { value: 150, at: historyNow - 180000 },
        { value: 134, at: historyNow - 60000 }
    ];
    ctx.threadHistory = [
        { value: 700, at: historyNow - 240000 },
        { value: 800, at: historyNow - 120000 },
        { value: 715, at: historyNow - 60000 }
    ];

    const peaks = content("load", false);
    const peaksText = peaks.lines.map(function (line) {
        return stripMarkers(line.text);
    }).join("\n");

    check("a stale task peak outside the window is ignored", peaksText.indexOf("max 999") < 0, true);

    const peakLines = peaks.lines.map(function (line) {
        return stripMarkers(line.text);
    }).filter(function (line) {
        return line.indexOf("(max") >= 0;
    });

    check("CPU shows its peak and age", peaksText.indexOf("10% (max 45% 3min ago)") >= 0, true);
    check("GPU shows its peak and age", peaksText.indexOf("0% (max 80% 4min ago)") >= 0, true);
    check("RAM shows its peak and age", peaksText.indexOf("42% (max 50% 1min ago)") >= 0, true);
    check("Swap shows its peak and age", peaksText.indexOf("0% (max 70% 2min ago)") >= 0, true);
    check("Tasks shows its peak and age", peaksText.indexOf("134 (max 150 3min ago)") >= 0, true);
    check("Threads shows its peak and age", peaksText.indexOf("715 (max 800 2min ago)") >= 0, true);
    check("the peak parentheses share one column",
        peakLines.length === 6
        && peakLines.every(function (line) {
            return line.indexOf("(") === peakLines[0].indexOf("(")
                && line.indexOf(")") === peakLines[0].indexOf(")");
        }),
        true);
    check("Tasks and Threads are not clickable without psim",
        peaks.lines.every(function (line) {
            return line.text.indexOf("psim:") < 0;
        }),
        true);

    ctx.hasPsim = true;
    const linked = content("load", false);
    const linkedRaw = linked.lines.map(function (line) {
        return line.text;
    });
    const linkedText = linkedRaw.map(function (text) {
        return stripMarkers(text.replace(/\uE006[^\uE007]*\uE007/g, ""));
    }).join("\n");

    check("Tasks carries the psim action when psim is found",
        linkedRaw.some(function (text) {
            return text.indexOf("psim:open") >= 0 && text.indexOf("134") >= 0
                && (text.match(/psim:open/g) || []).length === 2;
        }),
        true);
    check("Threads carries the psim threads action when psim is found",
        linkedRaw.some(function (text) {
            return text.indexOf("psim:threads") >= 0 && text.indexOf("715") >= 0
                && text.indexOf("psim:open") < 0
                && (text.match(/psim:threads/g) || []).length === 2;
        }),
        true);
    check("CPU carries the psim cpu action on label and value when psim is found",
        linkedRaw.some(function (text) {
            return text.indexOf("psim:cpu") >= 0 && text.indexOf("10%") >= 0
                && (text.match(/psim:cpu/g) || []).length === 2;
        }),
        true);
    check("RAM carries the psim mem action on label and value when psim is found",
        linkedRaw.some(function (text) {
            return text.indexOf("psim:mem") >= 0 && text.indexOf("42%") >= 0
                && (text.match(/psim:mem/g) || []).length === 2;
        }),
        true);
    check("GPU and Swap have no psim action",
        linkedRaw.filter(function (text) {
            return text.indexOf("GPU") >= 0 || text.indexOf("Swap") >= 0;
        }).every(function (text) {
            return text.indexOf("psim:") < 0;
        }),
        true);
    ctx.desktop = true;
    const desktopLinked = content("load", false);
    check("desktop Other metrics carry no psim links",
        desktopLinked.lines.every(function (line) {
            return line.text.indexOf("psim:") < 0;
        }),
        true);
    ctx.desktop = false;
    check("the Tasks link keeps the aligned value", linkedText.indexOf("134 (max 150 3min ago)") >= 0, true);
    check("the Threads link keeps the aligned value", linkedText.indexOf("715 (max 800 2min ago)") >= 0, true);
    ctx.hasPsim = false;

    metrics.cpuHistory = [10, 45, 100];
    const current = content("load", false);
    const currentText = current.lines.map(function (line) {
        return stripMarkers(line.text);
    }).join("\n");

    check("a peak reached at the newest sample reads now", currentText.indexOf("10% (max 100%") >= 0 && currentText.indexOf("now)") >= 0, true);
}

console.log("single GPU usage row follows the graph");
{
    const harness = createHarness();
    const { content } = harness.api;
    const ctx = harness.ctx;
    const metrics = harness.metrics;

    metrics.gpu = 37;
    metrics.gpuHistory = [12, 34];
    ctx.showExtended = false;
    ctx.showGraphs = false;

    const off = content("gpu", false);
    const offText = off.lines.map(function (line) {
        return line.text;
    }).join("\n");

    check("graphs off keeps the usage row", offText.indexOf("Usage") >= 0, true);
    check("graphs off shows the usage value", offText.indexOf("37%") >= 0, true);
    check("graphs off does not leave the tooltip empty", off.lines.length > 0, true);

    ctx.showGraphs = true;
    metrics.gpuHistory = [12];

    const short = content("gpu", false);
    const shortText = short.lines.map(function (line) {
        return line.text;
    }).join("\n");

    check("fewer than two samples keeps the usage row", shortText.indexOf("Usage") >= 0, true);

    metrics.gpuHistory = [12, 34];
    ctx.graphWidthChars = 30;

    const drawn = content("gpu", false);
    const drawnText = drawn.lines.map(function (line) {
        return line.text;
    }).join("\n");

    check("a drawn graph drops the duplicate usage row", drawnText.indexOf("Usage") >= 0, false);
    check("the GPU graph is actually drawn", drawn.lines.some(function (line) {
        return /[\u2800-\u28FF]/.test(line.text);
    }), true);

    ctx.desktop = true;
    ctx.showGraphs = false;
    metrics.gpuHistory = [12, 34];

    const desktopOff = content("gpu", false);
    const desktopOffText = desktopOff.lines.map(function (line) {
        return line.text;
    }).join("\n");

    check("desktop without a graph does not duplicate the title usage", desktopOffText.indexOf("Usage") < 0, true);
}

console.log("swap device names are sanitized");
{
    const harness = createHarness();
    const { swapRows } = harness.api;

    harness.metrics.swapDevices = [
        { name: "/dev/swap\u2028\uE000one", usedKb: 10, sizeKb: 100, zram: false }
    ];
    harness.metrics.swapTotalKb = 100;
    harness.metrics.swapUsedKb = 10;

    const rows = swapRows(harness.ctx, true, false, 0);
    const text = rows.join("\n");

    check("no line separator or protocol marker survives in a swap name", text.indexOf("\u2028") < 0 && text.indexOf("\uE000") < 0, true);
    check("the swap name stays readable", stripMarkers(text).indexOf("swap  one") >= 0, true);
}

console.log("swap compression badges look the same on the bar and desktop");
{
    const harness = createHarness();

    harness.metrics.swapDevices = [
        { name: "/dev/zram0", usedKb: 2097152, sizeKb: 16777216, zram: true }
    ];
    harness.metrics.zramStats = { zram0: { memKb: 610 } };
    harness.metrics.swapTotalKb = 16777216;
    harness.metrics.swapUsedKb = 2097152;
    harness.metrics.hasZswap = true;
    harness.metrics.zswapCompressedKb = 2048;

    const barRows = harness.api.swapRows(harness.ctx, false, false, 40);
    const desktopCtx = Object.assign({}, harness.ctx, { desktop: true });
    const desktopRows = harness.api.swapRows(desktopCtx, false, false, 40);
    const barLine = barRows[0];

    check("desktop RAM swap badges match the bar tooltip line", desktopRows[0], barLine);
    check("compression badges wrap zram and zswap in the small type",
        barLine.indexOf(markers.smallMark + "zram (610 KiB)  zswap (2048 KiB)" + markers.smallEndMark) >= 0, true);
    check("no full-width dim run wraps the badges", barLine.indexOf(markers.dimMark) < 0, true);
}

console.log("PID column is left-aligned and only as wide as its content");
{
    const { processTable, rowPidField, pidField } = createHarness().api;
    const value = function () {
        return "1.0%";
    };
    const entries = [
        { pid: 65960, name: "brave" },
        { pid: 1677, name: "quickshell" },
        { multi: true, multiCount: 15, pids: [], name: "brave" }
    ];
    const table = processTable(entries, false, 10, value, false, "", 15);
    const cells = table.rows.map(function (row) {
        return stripMarkers(rowPidField(row, table.pidWidth));
    });

    check("the PID column is seven cells wide", table.pidWidth, 7);
    check("a five-digit PID fits the column", cells[0], "65960  ");
    check("a four-digit PID keeps the same left edge", cells[1], "1677   ");
    check("a group label keeps the same left edge", cells[2], "(x15)  ");
    check("an empty PID cell keeps the column width", stripMarkers(pidField(0, table.pidWidth)), "       ");

    const wide = processTable([{ pid: 1234567, name: "x" }], false, 10, value, false, "", 15);

    check("a seven-digit PID fits the same column", wide.pidWidth, 7);
    check("a seven-digit PID keeps its left edge", stripMarkers(pidField(1234567, wide.pidWidth)), "1234567");
    check("five-, six- and seven-digit PIDs keep the same table width", processTable([{ pid: 100000, name: "x" }], false, 10, value, false, "", 15).rowWidth === processTable([{ pid: 99999, name: "x" }], false, 10, value, false, "", 15).rowWidth && processTable([{ pid: 1234567, name: "x" }], false, 10, value, false, "", 15).rowWidth === processTable([{ pid: 99999, name: "x" }], false, 10, value, false, "", 15).rowWidth, true);
}

console.log("usage rows spread their three groups across the bubble");
{
    const { userSummaryLine } = createHarness().api;
    const line = userSummaryLine(47.4, 1.2, 0.3, false, false, 44);

    check("the usage row fills its target width", line.length, 44);
    check("the usage row starts at the left edge", line.indexOf("you"), 0);
    check("the usage row ends at the right edge", line.endsWith("0.3%"), true);
    check("the usage row keeps the three labels in order", line.indexOf("you") < line.indexOf("root") && line.indexOf("root") < line.indexOf("others"), true);
    check("the usage row keeps one label-value pair together", line.indexOf("you ") >= 0 && line.indexOf("root ") >= 0 && line.indexOf("others ") >= 0, true);
}

console.log("CPU pressure row spreads its three groups across the bubble");
{
    const { pressureLine } = createHarness().api;
    const line = stripMarkers(pressureLine(1.1, 1.4, 3.4, 44));

    check("the pressure row fills its target width", line.length, 44);
    check("the pressure row starts at the left edge", line.indexOf("10s"), 0);
    check("the pressure row ends at the right edge", line.endsWith("3.4%"), true);
    check("the pressure row keeps its intervals in order", line.indexOf("10s") < line.indexOf("60s") && line.indexOf("60s") < line.indexOf("300s"), true);
}

console.log("settings tooltip lists the system versions");
{
    const harness = createHarness();
    const { content } = harness.api;

    harness.ctx.pluginVersion = "2.5.99";
    harness.ctx.recordingEnabled = false;

    const block = content("settings", false);
    const text = [block.title].concat(block.lines.map(function (line) {
        return stripMarkers(line.text);
    })).join("\n");

    check("the settings title stays YASSM", block.title, "YASSM");
    check("the settings tooltip keeps the plugin version", text.indexOf("Version 2.5.99") >= 0, true);
    check("the settings tooltip shows the System heading", text.indexOf("System") >= 0 && text.indexOf("System :") < 0, true);
    check("the settings tooltip lists kernel", text.indexOf("kernel       7.3.0-test") >= 0 || /kernel\s+7\.3\.0-test/.test(text), true);
    check("the settings tooltip lists omarchy", text.indexOf("4.6.0-test") >= 0, true);
    check("the settings tooltip lists wayland", /wayland\s+1\.26\.0/.test(text), true);
    check("the settings tooltip lists hyprland", text.indexOf("hyprland     0.57.2") >= 0 || /hyprland\s+0\.57\.2/.test(text), true);
    check("the settings tooltip lists quickshell", text.indexOf("quickshell   0.3.2") >= 0 || /quickshell\s+0\.3\.2/.test(text), true);
}

console.log("missing flatpak mutes its package rows");
{
    const harness = createHarness();
    const { content } = harness.api;
    const ctx = harness.ctx;
    const metrics = harness.metrics;

    Object.assign(metrics, {
        pacmanExplicit: 100,
        pacmanTotal: 250,
        pacmanForeign: 2,
        flatpakUser: 3,
        flatpakSystem: 4,
        miseUser: 5,
        miseSystem: 6,
        omarchyPluginsEnabled: 1,
        omarchyPluginsTotal: 2,
        updatesPacman: 2,
        updatesFlatpak: 2,
        updatesMise: 0,
        updateDate: "2026-12-01"
    });
    ctx.showExtended = false;

    const flatpakLines = function (block) {
        return block.lines.filter(function (line) {
            return stripMarkers(line.text).trim().indexOf("flatpak") === 0;
        });
    };
    const pacmanLines = function (block) {
        return block.lines.filter(function (line) {
            return stripMarkers(line.text).trim().indexOf("pacman") === 0;
        });
    };

    metrics.missingDeps = [];
    const present = content("packages", false);

    check("an installed flatpak keeps two readable rows", flatpakLines(present).length, 2);
    check("a present flatpak is not muted", flatpakLines(present).some(function (line) {
        return line.text.indexOf(markers.dimMark) >= 0;
    }), false);

    metrics.missingDeps = [{ kind: "optional", name: "flatpak", purpose: "flatpak package counts" }];
    const missing = content("packages", false);

    check("both flatpak rows are muted when the command is absent", flatpakLines(missing).length === 2 && flatpakLines(missing).every(function (line) {
        return line.text.startsWith(markers.dimMark) && line.text.endsWith(markers.dimEndMark);
    }), true);
    check("the other package rows stay unmuted", pacmanLines(missing).every(function (line) {
        return line.text.indexOf(markers.dimMark) < 0;
    }), true);
}

console.log("desktop process names use the room up to the graph edge");
{
    const harness = createHarness();
    const { content } = harness.api;
    const ctx = harness.ctx;
    const longName = "a-very-long-process-name";
    const row = function (pid) {
        return { pid: pid, name: longName, value: 10, uid: 1000, starttime: "123" };
    };

    harness.metrics.accountCpuPercent = function (value) {
        return Number(value) || 0;
    };
    harness.metrics.userName = function () {
        return "mbanjieu";
    };
    ctx.processCpuPids = [row(1677)];
    ctx.processCpu = [row(1677)];
    ctx.processCpuSelf = 0;
    ctx.processCpuRoot = 0;
    ctx.processCpuOther = 0;
    ctx.showGraphs = true;
    ctx.graphWidthChars = 46;

    const nameIn = function (block) {
        const text = block.lines.map(function (line) {
            // The hidden click action repeats the name: drop it first.
            return stripMarkers(line.text.replace(/\uE006[^\uE007]*\uE007/g, ""));
        }).join("\n");
        const start = text.indexOf("a-very");

        return start < 0 ? "" : text.slice(start).split(/\s+/)[0];
    };

    const barName = nameIn(content("cpu", true));

    ctx.desktop = true;
    const desktopName = nameIn(content("cpu", true));
    ctx.showGraphs = false;
    const noGraphName = nameIn(content("cpu", true));

    check("the bar tooltip cuts the name at 15 cells", barName, "a-very-long-pr…");
    check("the desktop name column grows towards the graph edge", desktopName.length > barName.length, true);
    check("the desktop name column stays within the graph block", desktopName, longName);
    check("a desktop without graphs keeps the 9-cell name", noGraphName, "a-very-l…");

    ctx.showExtended = true;
    harness.metrics.kernelPercent = 1.2;
    ctx.desktop = false;
    ctx.hasPsim = false;
    const kernelRawOff = content("cpu", true).lines.map(function (line) {
        return line.text;
    });
    check("the CPU kernel row is plain without psim",
        kernelRawOff.some(function (text) {
            return text.indexOf("kernel") >= 0 && text.indexOf("1.2%") >= 0;
        }) && kernelRawOff.every(function (text) {
            return text.indexOf("psim:kernel") < 0;
        }),
        true);
    ctx.hasPsim = true;
    const kernelRawOn = content("cpu", true).lines.map(function (line) {
        return line.text;
    });
    const kernelLine = kernelRawOn.filter(function (text) {
        return text.indexOf("psim:kernel") >= 0;
    })[0] || "";
    const kernelText = stripMarkers(kernelLine.replace(/\uE006[^\uE007]*\uE007/g, ""));
    check("the CPU kernel row links label and value to psim",
        (kernelLine.match(/psim:kernel/g) || []).length === 2
        && kernelText.indexOf("kernel") >= 0 && kernelText.indexOf("1.2%") >= 0,
        true);
    ctx.desktop = true;
    check("the desktop CPU kernel row carries no psim link",
        content("cpu", true).lines.every(function (line) {
            return line.text.indexOf("psim:kernel") < 0;
        }),
        true);
    ctx.desktop = false;
    ctx.hasPsim = false;
}

console.log("NET tooltip follows Single and split directions");
{
    const harness = createHarness();
    const { content, netProcessTable } = harness.api;
    const ctx = harness.ctx;
    const metrics = harness.metrics;

    Object.assign(metrics, {
        hasNetwork: true,
        activeWifi: false,
        ifaceIpv4: "10.0.0.2",
        wanIp: "203.0.113.5",
        networkRxKib: 12,
        networkTxKib: 340,
        networkRxSessionKb: 1,
        networkTxSessionKb: 2,
        netRxHistory: [1, 1, 1],
        netTxHistory: [1000, 1000, 1000],
        networkProcRows: [{ pid: 4321, name: "curl", rxKib: 12, txKib: 340 }]
    });
    ctx.showGraphs = false;
    ctx.showExtended = false;
    ctx.netPlot = "stacked";
    ctx.hasPing = false;

    const textOf = function (block) {
        return [block.title].concat(block.lines.map(function (line) {
            return stripMarkers(line.text);
        })).join("\n");
    };

    const single = content("net", false);
    const singleText = textOf(single);

    check("the merged NET tooltip keeps the plain NET title", single.title, "NET");
    check("the merged NET tooltip carries both directions", singleText.indexOf("12 KiB/s") >= 0 && singleText.indexOf("340 KiB/s") >= 0, true);

    const down = content("netDown", false);
    const downText = textOf(down);

    check("the split download tooltip is titled NET ↓", down.title, "NET ↓");
    check("the split download tooltip shows the download reading", downText.indexOf("12 KiB/s") >= 0, true);
    check("the split download tooltip drops the upload reading", downText.indexOf("340 KiB/s") < 0 && downText.indexOf("↑") < 0, true);

    const up = content("netUp", false);
    const upText = textOf(up);

    check("the split upload tooltip is titled NET ↑", up.title, "NET ↑");
    check("the split upload tooltip shows the upload reading", upText.indexOf("340 KiB/s") >= 0, true);
    check("the split upload tooltip drops the download reading", upText.indexOf("12 KiB/s") < 0 && upText.indexOf("↓") < 0, true);

    ctx.showGraphs = true;
    ctx.graphWidthChars = 30;
    ctx.netPlot = "mirror";

    const mirror = content("net", false);
    const mirrorText = textOf(mirror);
    const downGraph = textOf(content("netDown", false));
    const upGraph = textOf(content("netUp", false));

    check("the merged mirrored plot keeps its two signed peaks", (mirrorText.match(/max/g) || []).length, 2);
    check("a split direction ignores the mirror setting and draws one peak", (downGraph.match(/max/g) || []).length, 1);
    check("the split upload tooltip plots the upload history", upGraph.indexOf("max 1000iB/s") >= 0, true);
    check("the split download tooltip plots the download history", downGraph.indexOf("max 1iB/s") >= 0 && downGraph.indexOf("max 1000iB/s") < 0, true);

    ctx.showGraphs = false;
    ctx.showExtended = true;

    const downExtended = textOf(content("netDown", false));

    check("the extended split download tooltip lists only its direction column", downExtended.indexOf("↓") >= 0 && downExtended.indexOf("↑") < 0, true);

    metrics.vpnInterface = "proton0";
    metrics.vpnKind = "WG";
    const vpnExtended = textOf(content("net", false));

    check("the extended NET interface lists the VPN tunnel and kind", /VPN\s+proton0 \(WG\)/.test(vpnExtended), true);
    check("the VPN switches the interface heading icon to the shield", /V interface/.test(vpnExtended), true);
    metrics.vpnInterface = "";
    metrics.vpnKind = "";
    const noVpnExtended = textOf(content("net", false));

    check("no VPN row appears without a tunnel", /VPN\s/.test(noVpnExtended), false);

    const bothTable = netProcessTable(metrics.networkProcRows, "");
    const downTable = netProcessTable(metrics.networkProcRows, "down");
    const upTable = netProcessTable(metrics.networkProcRows, "up");

    check("the split process table narrows to one direction column", downTable.valueWidth === 11 && upTable.valueWidth === 11 && bothTable.valueWidth === 24, true);
    check("the split download table reads the rx column only", downTable.rows[0].value.trim(), "12 KiB/s");
    check("the split upload table reads the tx column only", upTable.rows[0].value.trim(), "340 KiB/s");
}

console.log("DISK Single split segments");
{
    const harness = createHarness();
    const { content, diskProcessTable } = harness.api;
    const ctx = harness.ctx;
    const metrics = harness.metrics;

    metrics.mounts = [{ target: "/", totalBytes: 100 * 1073741824, usedBytes: 40 * 1073741824, percent: 40 }];
    metrics.networkMounts = [];
    metrics.diskReadKib = 12;
    metrics.diskWriteKib = 340;
    metrics.diskReadHistory = [1, 1, 1];
    metrics.diskWriteHistory = [1000, 1000, 1000];
    metrics.diskIoDevices = [{ name: "nvme0n1", readKib: 12, writeKib: 340, busyPercent: 5 }];
    ctx.mounts = { "/": true };
    ctx.showGraphs = false;
    ctx.showExtended = false;
    ctx.desktop = false;
    ctx.diskPlot = "stacked";
    ctx.diskRateScale = "log";

    const textOf = function (block) {
        return [block.title].concat(block.lines.map(function (line) {
            return stripMarkers(line.text);
        })).join("\n");
    };

    const single = content("disk", false);
    const read = content("diskRead", false);
    const write = content("diskWrite", false);

    check("the merged DISK tooltip keeps the plain DISK title", single.title, "DISK");
    check("the split read tooltip is titled DISK R", read.title, "DISK R");
    check("the split write tooltip is titled DISK W", write.title, "DISK W");
    check("the split read tooltip shows the read reading",
        textOf(read).indexOf("12 KiB/s") >= 0 && textOf(read).indexOf("340 KiB/s") < 0,
        true);
    check("the split write tooltip shows the write reading",
        textOf(write).indexOf("340 KiB/s") >= 0 && textOf(write).indexOf("12 KiB/s") < 0,
        true);

    ctx.showGraphs = true;
    ctx.graphWidthChars = 30;
    ctx.diskPlot = "mirror";

    const mirror = content("disk", false);
    const readGraph = textOf(content("diskRead", false));
    const writeGraph = textOf(content("diskWrite", false));

    check("the merged mirrored DISK plot keeps its two peaks", (textOf(mirror).match(/max/g) || []).length, 2);
    check("a split DISK direction ignores the mirror setting and draws one peak",
        (readGraph.match(/max/g) || []).length === 1 && (writeGraph.match(/max/g) || []).length === 1,
        true);
    check("the split read tooltip plots the read history", readGraph.indexOf("max 1iB/s") >= 0 && readGraph.indexOf("max 1000iB/s") < 0, true);
    check("the split write tooltip plots the write history", writeGraph.indexOf("max 1000iB/s") >= 0, true);

    ctx.showGraphs = false;
    ctx.showExtended = true;
    const readExtended = textOf(content("diskRead", false));
    const writeExtended = textOf(content("diskWrite", false));

    check("the extended split read tooltip lists only its rate column",
        readExtended.indexOf("12 KiB/s") >= 0 && readExtended.indexOf("340 KiB/s") < 0,
        true);
    check("the extended split write tooltip lists only its rate column",
        writeExtended.indexOf("340 KiB/s") >= 0 && writeExtended.indexOf("12 KiB/s") < 0,
        true);

    const entry = { pid: 4321, name: "dd", read: 12 * 1024, write: 340 * 1024 };
    const bothTable = diskProcessTable([entry], {}, "");
    const readTable = diskProcessTable([entry], {}, "read");
    const writeTable = diskProcessTable([entry], {}, "write");

    check("the split DISK process table narrows to one direction column",
        readTable.valueWidth === 12 && writeTable.valueWidth === 12 && bothTable.valueWidth === 26,
        true);
    check("the split DISK read table reads the read value", readTable.rows[0].value.trim(), "12 KiB/s");
    check("the split DISK write table reads the write value", writeTable.rows[0].value.trim(), "340 KiB/s");
}

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("\n0 failure");
