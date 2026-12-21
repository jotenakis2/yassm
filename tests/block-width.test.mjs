// Tests for the section-rule width of TooltipContent.tooltipBlock().
//
// The desktop columns give every bubble of a stack one width; the block is
// measured on its own lines, so a narrow block (GPU, swap) kept a short rule
// inside a wide bubble. `blockWidthChars` widens it. The functions are plain
// JavaScript inside a QtObject, so they are sliced out of the QML source and
// evaluated with the markers and the model stubbed.

import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = readFileSync(new URL("../TooltipContent.qml", import.meta.url), "utf8");
const sanitizeSource = readFileSync(new URL("../lib/Sanitize.js", import.meta.url), "utf8")
    .replace(/^\.pragma library\s*/, "");
const sanitizeContext = vm.createContext({});

vm.runInContext(`${sanitizeSource}\nthis.api = { clean };`, sanitizeContext);

const Sanitize = sanitizeContext.api;
const marksStart = source.indexOf("    function safeText(");
const blockStart = source.indexOf("    function tooltipBlock(title, body, minWidth) {");
const blockEnd = source.indexOf("    function mountsTooltip(");

if (marksStart < 0 || blockStart < marksStart || blockEnd < blockStart) {
    console.error("FAIL cannot slice tooltipBlock out of TooltipContent.qml");
    process.exit(1);
}

// safeText() through tooltipBlock() includes the process table helpers, so
// the row/header/rule alignment is tested through the shipped functions.
const functions = source.slice(marksStart, blockEnd);
let failures = 0;

function check(label, actual, expected) {
    const ok = String(actual) === String(expected);

    if (!ok) {
        failures += 1;
    }

    console.log(`  ${ok ? "ok  " : "FAIL"} ${label}${ok ? "" : ` (got ${actual}, want ${expected})`}`);
}

const centeredMark = "\u0002";
const normalMark = "\u0013";
const normalEndMark = "\u0014";
const faintMark = "\u0008";
const faintEndMark = "\u0009";
const dimMark = "\u0004";
const dimEndMark = "\u0005";
const smallMark = "\u0006";
const smallEndMark = "\u0007";
const chartMark = "\uE00B";
const plain = (line) => line.replace(/[\u0001-\u0012\u0013\u0014\u0016-\u001F\uE004\uE005]/g, "");
const visible = (line) => plain(line).length;

// Advance of the rendered line, in body cells: the renderer draws small runs
// at 0.78 of a cell, except inside a PID span which renders at body size; an
// astral pair is one cell and markers/actions are invisible.
function advance(text) {
    const source = String(text);
    let cells = 0;
    let small = false;
    let inPid = false;
    let skipAction = false;

    for (let i = 0; i < source.length; i++) {
        const character = source.charAt(i);

        if (character === "\uE006") {
            skipAction = true;
            continue;
        }

        if (character === "\uE007") {
            skipAction = false;
            continue;
        }

        if (skipAction) {
            continue;
        }

        if (character === smallMark) {
            small = true;
            continue;
        }

        if (character === smallEndMark) {
            small = false;
            continue;
        }

        if (character === "\uE000") {
            inPid = true;
            continue;
        }

        if (character === "\uE001") {
            inPid = false;
            continue;
        }

        if (character < " " || (character >= "\uE000" && character <= "\uE00A")) {
            continue;
        }

        if (character >= "\uD800" && character <= "\uDBFF") {
            i += 1;
        }

        cells += small && !inPid ? 0.78 : 1;
    }

    return cells;
}

function build(blockWidthChars, ruleStyle, historySeconds) {
    const context = vm.createContext({
        ctx: { sectionRuleStyle: ruleStyle || "dashed" },
        model: { blockWidthChars: blockWidthChars },
        Sanitize: Sanitize,
        sectionMark: "\u0001",
        centeredMark: centeredMark,
        boldMark: "\u0003",
        faintMark: faintMark,
        faintEndMark: faintEndMark,
        dimMark: dimMark,
        dimEndMark: dimEndMark,
        smallMark: smallMark,
        smallEndMark: smallEndMark,
        criticalMark: "\u000B",
        criticalEndMark: "\u000C",
        pidMark: "\uE000",
        pidEndMark: "\uE001",
        pidActionMark: "\uE006",
        pidActionEndMark: "\uE007",
        linkMark: "\uE008",
        linkEndMark: "\uE009",
        mountMark: "\uE002",
        mountEndMark: "\uE003",
        chartMark: "\uE00B",
        rightMark: "\u000E",
        plotMark: "\u001B",
        rulerMark: "\u000D",
        axisMark: "\u0015",
        axisEndMark: "\u0016",
        legendMark: "\uE004",
        legendEndMark: "\uE005",
        normalMark: "\u0013",
        normalEndMark: "\u0014",
        valueMark: "\u000F",
        valueEndMark: "\u0010",
        headerMark: "\u0011",
        headerEndMark: "\u0012",
        labelMark: "\u0017",
        labelEndMark: "\u0018",
        packageMark: "\u0019",
        packageEndMark: "\u001A",
        coreValueMark: "\u001C",
        coreValueEndMark: "\u001D",
        coreBarMark: "\u001E",
        coreBarEndMark: "\u001F",
        italicMark: "\uE00A",
        Yassm: {
            ThemePalette: { smallRatio: 0.78 },
            SystemMetrics: {
                historySeconds: historySeconds || 300,
                userName: function () { return "mbanjieu"; },
                accountCpuPercent: function (value) { return Number(value) || 0; }
            },
            I18n: {
                t: function (key) {
                    const strings = {
                        "row.pid": "PID",
                        "row.process": "Process",
                        "row.user": "User",
                        "title.cpu": "CPU"
                    };

                    return strings[key] === undefined ? key : strings[key];
                }
            },
            Format: {
                formatKib: function (value) { return String(value) + " KiB"; }
            }
        }
    });

    vm.runInContext(`${functions}\nthis.api = { tooltipBlock, visibleCells, processTable, appendTableHeader, appendTableRows, spreadCells, linesFloor, pidField };`, context);

    const tooltipBlock = context.api.tooltipBlock;
    tooltipBlock.visibleCells = context.api.visibleCells;
    tooltipBlock.api = context.api;

    return tooltipBlock;
}

// A narrow block as the GPU bubble builds it on the desktop: a graph section
// title (not a braille glyph, or the line reads as the plot) over the plot.
const graphLine = "⣿".repeat(30);
const narrowBody = `${centeredMark}\uF0A1 tendance ↘\n${graphLine}`;

console.log("marker width");
{
    // The private-use PID markers are layout metadata, not visible cells: a
    // width probe that counts them feeds the extra cells back into the next
    // measurement and grows the DISK tooltip forever.
    const measure = build(0).visibleCells;
    const pidLine = `\uE000  12345\uE001`;

    check("visibleCells ignores the PID markers", measure(pidLine), 7);
    check("visibleCells ignores the mountpoint markers", measure("\uE002/boot\uE003"), 5);
    check("visibleCells ignores the full private-use run range", measure("\uE005/boot\uE000"), 5);
    check("visibleCells ignores the hidden PID action payload", measure("\uE006app:cpu:1000:firefox\uE007\uE000  multi\uE001"), 7);
    check("visibleCells ignores a linked WAN run", measure("\uE008\uE006wan:203.0.113.7\uE007  203.0.113.7\uE009"), 13);
    check("visibleCells keeps control markers invisible", measure("\u0004abc\u0005"), 3);
    check("visibleCells reads the reserved chart width, not its payload", measure(`\uE00B${42}:${JSON.stringify({ rows: [{ label: "CPU", values: [1, 2, 3] }] })}`), 42);
    check("a 22-char small badge rounds up from 17.16 cells", measure("\u0006" + "x".repeat(22) + "\u0007"), 18);
    check("small marks inside a PID span count whole cells", measure("\uE000\u0006" + " ".repeat(7) + "\u0007\uE001"), 7);

    const api = build(0).api;

    check("linesFloor weighs small runs at the small ratio", api.linesFloor(["\u0006" + "x".repeat(22) + "\u0007"]), 18);
    check("linesFloor counts PID span cells whole", api.linesFloor(["\uE000\u0006" + " ".repeat(7) + "\u0007\uE001"]), 7);
}

console.log("structured chart width");
{
    const chartLine = `\uE00B48:${JSON.stringify({ rows: [{ label: "CPU", values: [1, 2, 3, 4] }], minutes: 5 })}`;
    const block = build(0);
    const lines = block("Load", `chart\n${chartLine}`).split("\n");

    check("the chart payload does not widen the bubble", block.visibleCells(lines[2]), 48);
    check("the chart line stays intact", lines[2].startsWith("\uE00B48:"), true);
}

console.log("natural width");
{
    const lines = build(0)("GPU", narrowBody).split("\n");

    check("keeps the block width", visible(lines[1]), 30);
    check("draws a rule", lines[1].indexOf("╌") >= 0, true);
    check("rule leaves the label whole", plain(lines[1]).indexOf("\uF0A1 tendance ↘"), 9);
}

console.log("shared desktop width");
{
    const lines = build(40)("GPU", narrowBody).split("\n");

    check("rule fills the shared width", visible(lines[1]), 40);
    check("label stays centred", plain(lines[1]).indexOf("\uF0A1 tendance ↘"), 14);
    check("left rule is drawn", lines[1].startsWith(centeredMark + normalMark + faintMark + "╌"), true);
    check("right rule is drawn", lines[1].endsWith(faintEndMark + normalEndMark), true);
}

console.log("narrower than the block");
{
    const lines = build(5)("GPU", narrowBody).split("\n");

    check("natural width wins", visible(lines[1]), 30);
}

console.log("rules disabled");
{
    const lines = build(40, "none")("GPU", narrowBody).split("\n");

    check("no rule character", plain(lines[1]).indexOf("╌"), -1);
    check("still padded to the width", visible(lines[1]), 40);
}

console.log("minute ruler");
{
    const ticks = "╵" + " ".repeat(34) + "╵";
    const ruler = `${centeredMark}\u0015${ticks}\u0016`;
    const lines = build(44)("GPU", `${centeredMark}\uF0A1 tendance ↘\n${ruler}`).split("\n");
    const text = plain(lines[2]);

    check("no rule on the axis", text.indexOf("╌"), -1);
    check("scale label sits beside the first tick", text.indexOf("-5m"), 1);
    check("one space between the label and first tick", text[5], "╵");
    check("one space between the last tick and zero", text.lastIndexOf("0"), 42);
    check("the last tick is one cell before zero", text[40], "╵");
    check("ticks stay on the plot", (text.match(/╵/g) || []).length, 2);
    check("axis keeps its own type", lines[2].includes("\u0015") && lines[2].includes("\u0016"), true);
}

console.log("narrow graph block");
{
    const ticks = "╵" + " ".repeat(34) + "╵";
    const ruler = `${centeredMark}\u0015${ticks}\u0016`;
    const lines = build(36)("GPU", `${centeredMark}\uF0A1 tendance ↘\n${ruler}`).split("\n");
    const text = plain(lines[2]);

    check("the block reserves the ruler margins", text.lastIndexOf("0"), 42);
    check("the label sits beside the first tick", text.indexOf("-5m"), 1);
    check("the plot keeps its width", (text.match(/╵/g) || []).length, 2);
}

console.log("wide block ruler");
{
    // A wider bubble (tables, process rows) must not leave the time labels
    // stranded at the block margins: they follow the plot ticks, one space
    // from each end tick.
    const ticks = "╵" + " ".repeat(34) + "╵";
    const ruler = `${centeredMark}\u0015${ticks}\u0016`;
    const lines = build(80)("GPU", `${centeredMark}\uF0A1 tendance ↘\n${ruler}`).split("\n");
    const text = plain(lines[2]);
    const label = text.indexOf("-5m");
    const firstTick = text.indexOf("╵");

    check("label does not stick to the block margin", label > 1, true);
    check("still exactly one space from the first tick", firstTick - (label + 3), 1);
    check("zero is exactly one space from the last tick", text.lastIndexOf("0") - text.lastIndexOf("╵"), 2);
}

console.log("longer window label");
{
    // A ten-minute label is one cell longer than "-5m": the block grows by
    // two cells so the label keeps its blank cell and the first tick.
    const ticks = "\u2575" + "  " + "\u2575" + " ".repeat(31) + "\u2575";
    const ruler = `${centeredMark}\u0015${ticks}\u0016`;
    const lines = build(44, undefined, 600)("GPU", `${centeredMark}\uF0A1 tendance \u2198\n${ruler}`).split("\n");
    const text = plain(lines[2]);

    check("ten-minute label sits beside the first tick", text.indexOf("-10m"), 1);
    check("ten-minute label leaves one blank cell", text[5], " ");
    check("the first tick is kept", text[6], "\u2575");
    check("the next tick keeps the five-minute rhythm", text[9], "\u2575");
    check("zero follows the last tick by one space", text.lastIndexOf("0"), 43);
    check("the block grows by two cells for the longer label", text.length, 47);
}

console.log("graph legend caption");
{
    const caption = `${centeredMark}\uE00435 W${" ".repeat(22)}max 33 W\uE005`;
    const lines = build(40)("POWER", caption).split("\n");
    const text = plain(lines[1]);

    check("the scale starts at the block edge", text.indexOf("35 W"), 0);
    check("the legend line reaches the block width", visible(lines[1]), 40);
}

console.log("plain lines");
{
    const lines = build(40)("GPU", `${centeredMark}\uF0A1 tendance ↘\nshort`).split("\n");

    check("body line padded with NBSP", visible(lines[2]), 40);
    check("trailing NBSP stripped by parseContent, not here", lines[2].trimEnd().length, 5);
}

console.log("process table alignment");
{
    // The PID column is drawn in whole cells (body size inside pidMark): the
    // header, a one-digit PID, a five-digit PID, a multi-PID row, the kernel
    // PID cell and the rule must all advance on the same integer column grid,
    // both in the bar and in the desktop compact table.
    const entries = [
        { pid: 7, uid: 1000, starttime: "111", name: "init", value: 0, pids: [7], multi: false },
        { pid: 54321, uid: 1000, starttime: "222", name: "worker", value: 0, pids: [54321], multi: false },
        {
            pid: 10,
            uid: 1000,
            starttimes: { "10": "111", "20": "222" },
            name: "app",
            value: 0,
            pids: [10, 20],
            multi: true,
            multiCount: 2
        }
    ];
    const configs = [
        { label: "bar", nameWidth: 15, valueWidth: 7 },
        { label: "desktop compact", nameWidth: 9, valueWidth: 8 }
    ];

    for (const config of configs) {
        const block = build(0);
        const api = block.api;
        const table = api.processTable(entries, false, config.valueWidth, function () { return "1.0%"; }, true, "cpu", config.nameWidth);
        const body = [`${centeredMark}\uF0A1 PROC`];

        api.appendTableHeader(body, table, config.nameWidth, config.valueWidth, "CPU", table.rowWidth);
        api.appendTableRows(body, table, config.nameWidth, config.valueWidth, table.rowWidth);
        body.push(api.spreadCells("Total", "1.0%".padStart(config.valueWidth), table.rowWidth));

        const lines = block("CPU", body.join("\n")).split("\n");
        const ruleWidth = table.rowWidth;
        const sameWidth = function (line) {
            return Math.abs(advance(line) - ruleWidth) < 1e-9;
        };

        check(`${config.label}: the rule has the table width`, block.visibleCells(lines[1]), ruleWidth);
        check(`${config.label}: the rule advance matches rowWidth`, sameWidth(lines[1]), true);
        check(`${config.label}: the rule is drawn`, lines[1].indexOf("╌") >= 0, true);
        check(`${config.label}: the header advance matches rowWidth`, sameWidth(lines[2]), true);
        check(`${config.label}: the one-digit PID row is present`, lines[3].indexOf("7") >= 0, true);
        check(`${config.label}: the one-digit PID row advance matches rowWidth`, sameWidth(lines[3]), true);
        check(`${config.label}: the five-digit PID row is present`, lines[4].indexOf("54321") >= 0, true);
        check(`${config.label}: the five-digit PID row advance matches rowWidth`, sameWidth(lines[4]), true);
        check(`${config.label}: the multi-PID row is present`, lines[5].indexOf("(x2)") >= 0, true);
        check(`${config.label}: the multi-PID row advance matches rowWidth`, sameWidth(lines[5]), true);

        for (let i = 0; i < lines.length; i++) {
            check(`${config.label}: line ${i} ends on the rule column`, block.visibleCells(lines[i]), ruleWidth);
        }

        check(`${config.label}: the kernel PID cell keeps whole-cell width`, advance(api.pidField(0, table.pidWidth)), table.pidWidth);
        check(`${config.label}: the kernel PID cell advances the column`, advance(api.pidField(0, table.pidWidth) + "  " + "kernel".padEnd(config.nameWidth) + "  " + "0.0%".padStart(config.valueWidth)), table.pidWidth + 2 + config.nameWidth + 2 + config.valueWidth);
    }
}

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("\n0 failure");
