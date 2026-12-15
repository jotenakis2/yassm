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
const marksStart = source.indexOf("    function visibleCells(");
const marksEnd = source.indexOf("    function userSummaryLine(");
const blockStart = source.indexOf("    function tooltipBlock(title, body, minWidth) {");
const blockEnd = source.indexOf("    function mountsTooltip(");

if (marksStart < 0 || marksEnd < marksStart || blockStart < 0 || blockEnd < blockStart) {
    console.error("FAIL cannot slice tooltipBlock out of TooltipContent.qml");
    process.exit(1);
}

const functions = source.slice(marksStart, marksEnd) + source.slice(blockStart, blockEnd);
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
const plain = (line) => line.replace(/[\u0001-\u0012\u0013\u0014\u0016-\u001F]/g, "");
const visible = (line) => plain(line).length;

function build(blockWidthChars, ruleStyle, historySeconds) {
    const context = vm.createContext({
        ctx: { sectionRuleStyle: ruleStyle || "dashed" },
        model: { blockWidthChars: blockWidthChars },
        centeredMark: centeredMark,
        faintMark: faintMark,
        faintEndMark: faintEndMark,
        dimMark: dimMark,
        dimEndMark: dimEndMark,
        smallMark: smallMark,
        smallEndMark: smallEndMark,
        pidMark: "\uE000",
        pidEndMark: "\uE001",
        rightMark: "\u000E",
        plotMark: "\u001B",
        rulerMark: "\u000D",
        axisMark: "\u0015",
        axisEndMark: "\u0016",
        normalMark: "\u0013",
        normalEndMark: "\u0014",
        Yassm: { ThemePalette: { smallRatio: 0.78 }, SystemMetrics: { historySeconds: historySeconds || 300 } }
    });

    vm.runInContext(`${functions}\nthis.api = { tooltipBlock };`, context);

    return context.api.tooltipBlock;
}

// A narrow block as the GPU bubble builds it on the desktop: a graph section
// title (not a braille glyph, or the line reads as the plot) over the plot.
const graphLine = "⣿".repeat(30);
const narrowBody = `${centeredMark}\uF0A1 tendance ↘\n${graphLine}`;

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

    check("no rule on the axis", plain(lines[2]).indexOf("╌"), -1);
    check("scale label starts in the margin", plain(lines[2]).indexOf("-5m"), 1);
    check("zero label ends in the margin", plain(lines[2]).endsWith("0"), true);
    check("ticks stay on the plot", (plain(lines[2]).match(/╵/g) || []).length, 2);
    check("axis keeps its own type", lines[2].includes("\u0015") && lines[2].includes("\u0016"), true);
}

console.log("narrow graph block");
{
    // The bar CPU bubble is only as wide as its content; the ruler still
    // keeps its labels in the margins, like the desktop bubble.
    const ticks = "╵" + " ".repeat(34) + "╵";
    const ruler = `${centeredMark}\u0015${ticks}\u0016`;
    const lines = build(36)("GPU", `${centeredMark}\uF0A1 tendance ↘\n${ruler}`).split("\n");
    const text = plain(lines[2]);

    check("the block reserves the ruler margins", text.lastIndexOf("0"), 44);
    check("the label sits in the margin", text.indexOf("-5m"), 1);
    check("the plot keeps its width", (text.match(/╵/g) || []).length, 2);
}

console.log("longer window label");
{
    // A ten-minute label is one cell longer than "-5m": the block grows by
    // two cells so the label keeps its blank cell and the first tick.
    const ticks = "\u2575" + "  " + "\u2575" + " ".repeat(31) + "\u2575";
    const ruler = `${centeredMark}\u0015${ticks}\u0016`;
    const lines = build(44, undefined, 600)("GPU", `${centeredMark}\uF0A1 tendance \u2198\n${ruler}`).split("\n");
    const text = plain(lines[2]);

    check("ten-minute label starts at the block edge", text.indexOf("-10m"), 1);
    check("ten-minute label leaves a blank cell", text[5], " ");
    check("the first tick is kept", text[6], "\u2575");
    check("the next tick keeps the five-minute rhythm", text[9], "\u2575");
    check("the block grows by two cells for the longer label", text.lastIndexOf("0"), 46);
}

console.log("plain lines");
{
    const lines = build(40)("GPU", `${centeredMark}\uF0A1 tendance ↘\nshort`).split("\n");

    check("body line padded with NBSP", visible(lines[2]), 40);
    check("trailing NBSP stripped by parseContent, not here", lines[2].trimEnd().length, 5);
}

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("\n0 failure");
