// RAPL CPU power: path discovery from powercap, first-sample baseline, wrap
// around max_energy_range_uj, and refusal of tiny/long windows.
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import vm from "node:vm";

const script = fileURLToPath(new URL("../scripts/power-rails.sh", import.meta.url));
const source = readFileSync(new URL("../lib/SystemMetrics.qml", import.meta.url), "utf8");
let failures = 0;

function check(label, condition) {
    if (!condition) {
        failures += 1;
        console.error(`FAIL ${label}`);
    }
}

function write(path, text) {
    mkdirSync(join(path, ".."), { recursive: true });
    writeFileSync(path, text);
}

const root = mkdtempSync(join(tmpdir(), "yassm-rapl-"));

try {
    write(join(root, "sys/class/powercap/intel-rapl:0/energy_uj"), "1000\n");
    write(join(root, "sys/class/powercap/intel-rapl:0/max_energy_range_uj"), "100000000\n");

    const out = spawnSync("bash", [script], {
        encoding: "utf8",
        env: Object.assign({}, process.env, { YASSM_SYSFS_ROOT: root })
    });

    check("power-rails fixture succeeds", out.status === 0);

    const raplLine = out.stdout.split("\n").find((line) => line.startsWith("rapl\t"));

    check("power-rails discovers the RAPL package", raplLine !== undefined
        && raplLine.endsWith("intel-rapl:0/energy_uj\t" + join(root, "sys/class/powercap/intel-rapl:0/max_energy_range_uj")));
} finally {
    rmSync(root, { recursive: true, force: true });
}

function extractFunction(name) {
    const start = source.indexOf(`    function ${name}(`);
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

let now = 1000;
const metrics = {
    powerRailPaths: {},
    raplPowerW: 0,
    raplMaxUj: 0,
    raplEnergyPrevUj: -1,
    raplEnergyPrevAt: 0,
    raplMeasured: false
};
const context = vm.createContext({
    metrics: metrics,
    Date: { now: function () { return now; } },
    Number: Number,
    Math: Math,
    Object: Object,
    String: String,
    JSON: JSON
});

vm.runInContext(
    ["boundedLines", "applyPowerRails", "applyRaplMax", "applyRaplEnergy"].map(extractFunction).join("\n")
        + "\nthis.api = { boundedLines, applyPowerRails, applyRaplMax, applyRaplEnergy };",
    context
);

const api = context.api;
metrics.boundedLines = api.boundedLines;

api.applyPowerRails("total\t/sys/rail\nrapl\t/sys/energy_uj\t/sys/max_uj\n");

check("power rails keep the RAPL pair", metrics.powerRailPaths.rapl === "/sys/energy_uj" && metrics.powerRailPaths.raplMax === "/sys/max_uj");
check("power rails keep the other rails", metrics.powerRailPaths.total === "/sys/rail");

api.applyRaplMax("100000000\n");
api.applyRaplEnergy("90000000\n");

check("the first RAPL sample is only a baseline", metrics.raplMeasured === false && metrics.raplPowerW === 0);

now = 2000;
api.applyRaplEnergy("10000000\n");

check("counter wrap-around computes the remaining energy", Math.round(metrics.raplPowerW) === 20 && metrics.raplMeasured === true);

now = 3000;
api.applyRaplEnergy("20000000\n");

check("a normal delta computes power", Math.round(metrics.raplPowerW) === 10);

now = 3100;
api.applyRaplEnergy("25000000\n");

check("a sub-250 ms window keeps the last reading", Math.round(metrics.raplPowerW) === 10);

now = 65000;
api.applyRaplEnergy("95000000\n");

check("a long gap resets the measurement", metrics.raplMeasured === false && metrics.raplPowerW === 0);

if (failures > 0) {
    process.exit(1);
}

console.log("power RAPL tests pass");
