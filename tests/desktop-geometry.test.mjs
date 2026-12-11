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

vm.runInContext(`${source}\nthis.api = { rect, covers, stackExtent, fitScale, workspaceVisible };`, context);

const { rect, covers, stackExtent, fitScale, workspaceVisible } = context.api;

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
    "top-center is centred in the available width",
    [screen, [0, 32, 0, 0], "top-center", 16, 100, 50],
    { x: 814, y: 48, width: 100, height: 50 },
);
checkRect(
    "bottom-center clears right and left edges",
    [screen, [12, 0, 20, 24], "bottom-center", 8, 100, 50],
    { x: 810, y: 1035, width: 100, height: 50 },
);
checkRect(
    "middle-left is centred vertically",
    [screen, [0, 32, 0, 0], "middle-left", 10, 100, 50],
    { x: 10, y: 550, width: 100, height: 50 },
);
checkRect(
    "middle-right clears the right edge and is centred vertically",
    [screen, [0, 0, 10, 20], "middle-right", 5, 100, 50],
    { x: 1613, y: 524, width: 100, height: 50 },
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

console.log("stackExtent");
check(
    "a column sums heights and keeps one width",
    stackExtent("vertical", [100, 100], [50, 30], 8),
    { width: 100, height: 88 },
);
check(
    "a column with one bubble has no gap",
    stackExtent("vertical", [100], [50], 8),
    { width: 100, height: 50 },
);
check(
    "a row sums widths and keeps one height",
    stackExtent("horizontal", [100, 80, 60], [50, 50, 50], 4),
    { width: 248, height: 50 },
);
check(
    "a row with one bubble has no gap",
    stackExtent("horizontal", [100], [50], 8),
    { width: 100, height: 50 },
);
check("an empty stack has no size", stackExtent("vertical", [], [], 8), { width: 0, height: 0 });
check(
    "a missing size is zero, not NaN",
    stackExtent("horizontal", [null, 40], [undefined, 10], 2),
    { width: 42, height: 10 },
);

console.log("workspaceVisible");
check("all shows every slot", workspaceVisible("all", 3), true);
check("a single slot matches", workspaceVisible("3", 3), true);
check("a single slot hides the others", workspaceVisible("3", 2), false);
check("a list matches one slot", workspaceVisible(["1", "3"], 3), true);
check("a list hides the others", workspaceVisible(["1", "3"], 2), false);
check("all inside a list wins", workspaceVisible(["all"], 2), true);
check("an empty list shows every slot", workspaceVisible([], 4), true);
check("an unknown value falls back to every slot", workspaceVisible("x", 4), true);
check("an unknown list falls back to every slot", workspaceVisible(["x"], 4), true);
check("undefined shows every slot", workspaceVisible(undefined, 4), true);

console.log("fitScale");
check("a stack that fits keeps its size", fitScale(800, 600, 400, 300), 1);
check("a tall stack shrinks", fitScale(800, 600, 400, 1200), 0.5);
check("a wide stack shrinks", fitScale(800, 600, 1600, 300), 0.5);
check("both limits use the smallest", fitScale(800, 600, 1600, 1200), 0.5);
check("zero sizes do not divide by zero", fitScale(800, 600, 0, 0), 1);

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("\n0 failure");
