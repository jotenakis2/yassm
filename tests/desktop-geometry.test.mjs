// Tests for lib/DesktopGeometry.js, run by check.sh with node (no dependency).
//
// The library is a QML JavaScript file (.pragma library), which node cannot
// import as a module: its source is evaluated in a VM context and the exported
// functions are read from there.

import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = readFileSync(new URL("../lib/DesktopGeometry.js", import.meta.url), "utf8")
    .replace(/^\.pragma library\s*/, "");

const context = vm.createContext({});

vm.runInContext(`${source}\nthis.api = { rect, covers };`, context);

const { rect, covers } = context.api;

let failures = 0;

function check(label, actual, expected) {
    const ok = JSON.stringify(actual) === JSON.stringify(expected);

    if (!ok) {
        failures += 1;
        console.error(`FAIL ${label}: got ${JSON.stringify(actual)}, want ${JSON.stringify(expected)}`);
    }
}

function checkRect(label, args, expected) {
    check(label, rect.apply(null, args), expected);
}

const screen = { x: 0, y: 0, width: 1728, height: 1117 };

console.log("rect");
checkRect(
    "top-right clears a top bar",
    [screen, [0, 32, 0, 0], "top-right", 16, 87, 66],
    { x: 1625, y: 48, width: 87, height: 66 },
);
checkRect(
    "bottom-left clears left and bottom edges",
    [screen, [48, 32, 0, 24], "bottom-left", 16, 100, 50],
    { x: 64, y: 1027, width: 100, height: 50 },
);
checkRect(
    "top-left clears both edges",
    [screen, [10, 20, 0, 0], "top-left", 5, 20, 10],
    { x: 15, y: 25, width: 20, height: 10 },
);
checkRect(
    "bottom-right clears right and bottom edges",
    [screen, [0, 0, 10, 20], "bottom-right", 5, 100, 50],
    { x: 1613, y: 1042, width: 100, height: 50 },
);
checkRect(
    "offscreen monitor is placed in global coordinates",
    [{ x: 1920, y: 0, width: 2560, height: 1440 }, [0, 0, 0, 0], "top-right", 10, 100, 50],
    { x: 4370, y: 10, width: 100, height: 50 },
);
checkRect(
    "missing edges and size are safe",
    [{ x: 0, y: 0, width: 800, height: 600 }, null, "bottom-right", 0, 40, 30],
    { x: 760, y: 570, width: 40, height: 30 },
);

console.log("covers");
const widget = { x: 100, y: 100, width: 50, height: 50 };

check("larger window covers", covers(widget, 90, 90, 100, 100), true);
check("exact window covers", covers(widget, 100, 100, 50, 50), true);
check("one pixel short on the right", covers(widget, 90, 90, 59, 100), false);
check("one pixel short at the bottom", covers(widget, 90, 90, 100, 59), false);
check("window inside the widget", covers(widget, 110, 110, 10, 10), false);
check("window to the side", covers(widget, 0, 0, 100, 600), false);
check("window below", covers(widget, 0, 150, 800, 600), false);
check("all-covering window", covers(widget, 0, 0, 1728, 1117), true);

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("\n0 failure");
