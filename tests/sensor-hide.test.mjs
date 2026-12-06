// Tests for the sensor hiding rule in TooltipContent.sensorIsHidden().
//
// The panel lists sensors by label, and one label can sit at several sysfs
// paths (an audio codec that comes and goes, a renumbered hwmon). The rule is
// sliced out of the QML source and evaluated with a stub `ctx`.

import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = readFileSync(new URL("../TooltipContent.qml", import.meta.url), "utf8");
const start = source.indexOf("    function sensorIsHidden(key, name) {");
const end = source.indexOf("    function sensorDisplayName(");

if (start < 0 || end < start) {
    console.error("FAIL cannot slice sensorIsHidden out of TooltipContent.qml");
    process.exit(1);
}

const body = source.slice(start, end);
let failures = 0;

function check(label, actual, expected) {
    const ok = String(actual) === String(expected);

    if (!ok) {
        failures += 1;
    }

    console.log(`  ${ok ? "ok  " : "FAIL"} ${label}${ok ? "" : ` (got ${actual}, want ${expected})`}`);
}

function build(hiddenSensors) {
    const context = vm.createContext({ ctx: { hiddenSensors: hiddenSensors } });

    vm.runInContext(`${body}\nthis.api = { sensorIsHidden };`, context);

    return context.api.sensorIsHidden;
}

const hidden = [
    "hwmon/hwmon6/temp1_input|tas2764",
    "hwmon/hwmon2/temp9_input|SoC Die Temperature",
    "legacy-entry-without-a-separator"
];

console.log("exact path");
{
    const isHidden = build(hidden);

    check("the saved path is hidden", isHidden("hwmon/hwmon6/temp1_input", "tas2764"), true);
    check("a legacy entry matches its own path", isHidden("legacy-entry-without-a-separator"), true);
}

console.log("same label, another path");
{
    const isHidden = build(hidden);

    // The bug: the codec came back on hwmon5/hwmon10 with the same label, and
    // a path-only match left it visible.
    check("a new path of a hidden label is hidden", isHidden("hwmon/hwmon5/temp1_input", "tas2764"), true);
    check("a vanished path still hides its label", isHidden("hwmon/hwmon11/temp1_input", "SoC Die Temperature"), true);
}

console.log("other sensors");
{
    const isHidden = build(hidden);

    check("another label stays visible", isHidden("hwmon/hwmon2/temp4_input", "WiFi/BT Module Temp"), false);
    check("a fan label stays visible", isHidden("hwmon/hwmon2/fan1_input", "Fan 1"), false);
}

console.log("no label");
{
    const isHidden = build(hidden);

    check("only the stored key can hide it", isHidden("hwmon/hwmon5/temp1_input|tas2764"), false);
    check("the stored key still hides", isHidden("hwmon/hwmon6/temp1_input|tas2764"), true);
}

console.log("empty setting");
{
    const isHidden = build([]);

    check("nothing is hidden", isHidden("hwmon/hwmon6/temp1_input", "tas2764"), false);
}

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("\n0 failure");
