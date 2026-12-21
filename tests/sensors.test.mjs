// Tests for lib/Sensors.js, run by check.sh with node (no dependency).
//
// The library is a QML JavaScript file (.pragma library), which node cannot
// import as a module: its source is evaluated in a VM context.

import { readFileSync } from "node:fs";
import vm from "node:vm";

const sanitizeSource = readFileSync(new URL("../lib/Sanitize.js", import.meta.url), "utf8")
    .replace(/^\.pragma library\s*/, "");
const source = readFileSync(new URL("../lib/Sensors.js", import.meta.url), "utf8")
    .replace(/^\.pragma library\s*/, "")
    .replace(/^\.import "Sanitize\.js" as Sanitize\s*$/m, "");

const context = vm.createContext({});

vm.runInContext(`${sanitizeSource}\nthis.Sanitize = { clean };`, context);
vm.runInContext(
    `${source}\nthis.api = { sanitize, hiddenIndex, isHidden, displayName, keyKnown };`,
    context,
);

const { sanitize, hiddenIndex, isHidden, displayName, keyKnown } = context.api;

let failures = 0;

function check(label, actual, expected) {
    const ok = String(actual) === String(expected);

    if (!ok) {
        failures += 1;
    }

    console.log(`  ${ok ? "ok  " : "FAIL"} ${label}${ok ? "" : ` (got ${actual}, want ${expected})`}`);
}

const hidden = [
    "hwmon/hwmon6/temp1_input|tas2764",
    "hwmon/hwmon2/temp9_input|SoC Die Temperature",
    "legacy-entry-without-a-separator"
];

console.log("sanitize");
{
    check("plain text still trims", sanitize("  NAND Flash  "), "NAND Flash");
    check("line separator is neutralised", sanitize("bad\u2028name"), "bad name");
    check("zero width space is neutralised", sanitize("bad\u200Bname"), "bad name");
    check("byte order mark is neutralised", sanitize("\uFEFFbad"), "bad");
    check("tag character is neutralised", sanitize("bad\u{E0061}name"), "bad name");
    check("controls and markers become spaces", sanitize("a\u0007\uE000\uE00Bb"), "a   b");
}

console.log("hiding");
{
    const index = hiddenIndex(hidden);

    check("the saved path is hidden", isHidden(index, "hwmon/hwmon6/temp1_input", "tas2764"), true);
    check("a legacy entry matches its own path", isHidden(index, "legacy-entry-without-a-separator"), true);
    // The regression: the codec came back on hwmon5/hwmon10 with the same
    // label, and a path-only match left it visible.
    check("a new path of a hidden label is hidden", isHidden(index, "hwmon/hwmon5/temp1_input", "tas2764"), true);
    check("a vanished path still hides its label", isHidden(index, "hwmon/hwmon11/temp1_input", "SoC Die Temperature"), true);
    check("another label stays visible", isHidden(index, "hwmon/hwmon2/temp4_input", "WiFi/BT Module Temp"), false);
    check("a fan label stays visible", isHidden(index, "hwmon/hwmon2/fan1_input", "Fan 1"), false);
    check("no label: only the stored key hides", isHidden(index, "hwmon/hwmon5/temp1_input|tas2764"), false);
    check("no label: the stored key hides", isHidden(index, "hwmon/hwmon6/temp1_input|tas2764"), true);
    check("an empty setting hides nothing", isHidden(hiddenIndex([]), "hwmon/hwmon6/temp1_input", "tas2764"), false);
    check("a missing index hides nothing", isHidden(null, "a|b", "b"), false);
}

console.log("display name");
{
    const names = {
        "hwmon/hwmon2/temp9_input|SoC Die Temperature": "SoC",
        "hwmon/hwmon6/temp1_input|tas2764": "Ampli HP"
    };

    check("exact key", displayName(names, "hwmon/hwmon2/temp9_input|SoC Die Temperature", "SoC Die Temperature"), "SoC");
    check("a renumbered path keeps the name", displayName(names, "hwmon/hwmon5/temp1_input|tas2764", "tas2764"), "Ampli HP");
    check("untouched fallback", displayName(names, "x|y", "NAND Flash Temperature"), "NAND Flash Temperature");
    check("control characters are neutralised", displayName({}, "x|y", "bad\u0007name\nhere"), "bad name here");
    check("private-use tooltip markers are neutralised", displayName({}, "x|y", "bad\uE000name\uE00B"), "bad name");
    check("the name is capped", displayName({}, "x|y", "abcdefghijklmnopqrstuvwxyz0123456789").length, 30);
}

console.log("known keys");
{
    const rows = [{ key: "a|A" }, { key: "b|B" }];

    check("a live key is known", keyKnown("a|A", rows), true);
    check("a dead key is not", keyKnown("c|C", rows), false);
    check("an empty list knows nothing", keyKnown("a|A", []), false);
}

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("\n0 failure");
