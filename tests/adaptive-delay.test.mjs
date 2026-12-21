// Tests for the sustained adaptive-colour delay in BarWidget.qml, run by
// check.sh with node (no dependency). The QML functions are sliced out and
// evaluated against a stub root with a controllable clock.

import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = readFileSync(new URL("../BarWidget.qml", import.meta.url), "utf8");
const start = source.indexOf("    function adaptiveColorSignature(color) {");
const end = source.indexOf("    // Adaptive colours can target the values", start);

if (start < 0 || end < start) {
    console.error("FAIL cannot slice the adaptive-colour delay functions out of BarWidget.qml");
    process.exit(1);
}

const code = source.slice(start, end);
const names = [
    "adaptiveColorSignature", "barAdaptiveHasWaiting", "clearBarAdaptivePending",
    "tickBarAdaptiveDelays", "adaptiveDelayedColor"
];
let now = 1000000;
const root = {
    showColorsDelay: 5,
    barAdaptivePending: {},
    barAdaptiveLastTick: 0,
    barAdaptiveDelayActive: false
};
const context = vm.createContext({ root: root, Date: { now: function () { return now; } }, Object: Object, Math: Math, Number: Number, String: String, console: console });

vm.runInContext(`${code}\nthis.api = { ${names.join(", ")} };`, context);

for (const name of names) {
    root[name] = context.api[name];
}

const red = { r: 1, g: 0, b: 0, a: 1 };
const blue = { r: 0, g: 0, b: 1, a: 1 };
let failures = 0;

function check(label, condition) {
    if (!condition) {
        failures += 1;
        console.error(`FAIL ${label}`);
    }
}

check("a delayed colour waits before applying", root.adaptiveDelayedColor("value:cpu", red) === null);
check("the shared timer is armed", root.barAdaptiveDelayActive === true);

now += 2000;
root.tickBarAdaptiveDelays();
check("the colour is still withheld before its delay", root.adaptiveDelayedColor("value:cpu", red) === null);

now += 4000;
root.tickBarAdaptiveDelays();
check("the colour applies once the state has held", root.adaptiveDelayedColor("value:cpu", red) === red);
check("the timer stops when no colour is waiting", root.barAdaptiveDelayActive === false);

check("a normal state drops the adaptive colour at once", root.adaptiveDelayedColor("value:cpu", null) === null);
check("a new state starts waiting from zero", root.adaptiveDelayedColor("value:cpu", red) === null);

root.showColorsDelay = 0;
check("a zero delay applies immediately", root.adaptiveDelayedColor("value:cpu", red) === red);

root.showColorsDelay = 5;
root.clearBarAdaptivePending();
now += 6000;
root.adaptiveDelayedColor("icon:cpu", red);
now += 6000;
root.tickBarAdaptiveDelays();
check("a ready colour is shown", root.adaptiveDelayedColor("icon:cpu", red) === red);
check("a colour change waits again", root.adaptiveDelayedColor("icon:cpu", blue) === null);
now += 6000;
root.tickBarAdaptiveDelays();
check("the replacement colour applies after its delay", root.adaptiveDelayedColor("icon:cpu", blue) === blue);

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("\n0 failure");
