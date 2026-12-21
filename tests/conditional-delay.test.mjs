// Tests for the sustained conditional-display delay in BarWidget.qml, run by
// check.sh with node (no dependency). The QML functions are sliced out and
// evaluated against a stub root with a controllable clock.

import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = readFileSync(new URL("../BarWidget.qml", import.meta.url), "utf8");
const start = source.indexOf("    function barConditional(module) {");
const end = source.indexOf("    // Short module name", start);

if (start < 0 || end < start) {
    console.error("FAIL cannot slice the conditional-display functions out of BarWidget.qml");
    process.exit(1);
}

const code = source.slice(start, end).replace(/root\.copyMap\(([^)]*)\)/g, "Object.assign({}, $1)");
const names = [
    "barConditional", "barConditionalEnabled", "barConditionalCompare", "barConditionalThreshold",
    "barConditionalDelay", "setBarConditional", "setBarConditionalEnabled", "setBarConditionalCompare",
    "setBarConditionalThreshold", "setBarConditionalDelay", "barConditionalHasWaiting",
    "clearBarConditionalPending", "tickBarConditionalDelays", "barConditionalPinned", "barConditionalAllows", "copyConditionalMap"
];
let now = 1000000;
const root = {
    barConditionalModules: { cpu: { enabled: true, compare: "gt", threshold: 50, delay: 5 } },
    barConditionalPending: {},
    barConditionalLastTick: 0,
    barConditionalDelayActive: false,
    tooltipPinned: false,
    hoveredSegment: "",
    updateSetting: function (name, value) {
        this[name] = value;
    }
};
const context = vm.createContext({ root: root, Date: { now: function () { return now; } }, Object: Object, Math: Math, Number: Number, String: String, console: console });

vm.runInContext(`${code}\nthis.api = { ${names.join(", ")} };`, context);

for (const name of names) {
    root[name] = context.api[name];
}

let failures = 0;

function check(label, condition) {
    if (!condition) {
        failures += 1;
        console.error(`FAIL ${label}`);
    }
}

check("a delayed rule waits before showing", root.barConditionalAllows("cpu", 60) === false);
check("the shared timer is armed", root.barConditionalDelayActive === true);

now += 2000;
root.tickBarConditionalDelays();
check("the rule is still hidden before its delay", root.barConditionalAllows("cpu", 60) === false);

now += 4000;
root.tickBarConditionalDelays();
check("the rule shows once the delay has elapsed", root.barConditionalAllows("cpu", 60) === true);
check("the timer stops when no rule is waiting", root.barConditionalDelayActive === false);
check("the shown rule stays visible", root.barConditionalAllows("cpu", 60) === true);

check("a broken criterion hides at once", root.barConditionalAllows("cpu", 20) === false);
now += 1000;
check("the criterion must be sustained again from zero", root.barConditionalAllows("cpu", 60) === false);

root.setBarConditionalDelay("cpu", 0);
check("a zero delay shows immediately", root.barConditionalAllows("cpu", 60) === true);
check("the delay is stored with the rule", root.barConditionalDelay("cpu") === 0);

root.barConditionalModules.net = { enabled: true, compare: "gt", threshold: 5, delay: 5 };
now += 100;
check("NET directions keep independent delays: down starts", root.barConditionalAllows("net", 10, "netDown") === false);
check("NET directions keep independent delays: up starts", root.barConditionalAllows("net", 10, "netUp") === false);
now += 6000;
root.tickBarConditionalDelays();
check("NET down becomes visible", root.barConditionalAllows("net", 10, "netDown") === true);
check("NET up becomes visible", root.barConditionalAllows("net", 10, "netUp") === true);

console.log("pinned tooltip");
{
    root.barConditionalModules.cpu = { enabled: true, compare: "gt", threshold: 50, delay: 5 };
    root.tooltipPinned = true;
    root.hoveredSegment = "cpu";
    check("a pinned tooltip keeps its segment visible while the criterion is false", root.barConditionalAllows("cpu", 20) === true);
    root.tooltipPinned = false;
    check("unpinning hides the segment while the criterion is still false", root.barConditionalAllows("cpu", 20) === false);

    root.barConditionalModules.net = { enabled: true, compare: "gt", threshold: 5, delay: 5 };
    root.tooltipPinned = true;
    root.hoveredSegment = "netDown";
    check("the pinned NET slot stays visible", root.barConditionalAllows("net", 1, "netDown") === true);
    check("the other NET slot still follows its criterion", root.barConditionalAllows("net", 1, "netUp") === false);
    root.hoveredSegment = "";
    root.tooltipPinned = false;
}

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("\n0 failure");
