// Per-disk I/O: rates and % busy come from /proc/diskstats deltas, are clamped,
// survive a single counter rewind, and malformed samples leave the previous
// readings and baseline untouched.
import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = readFileSync(new URL("../lib/SystemMetrics.qml", import.meta.url), "utf8");
let failures = 0;

function check(label, condition) {
    if (!condition) {
        failures += 1;
        console.error(`FAIL ${label}`);
    }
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
    diskReadKib: 0,
    diskWriteKib: 0,
    diskIoDevices: [],
    diskDeviceStatus: { sda: "real", nvme0n1: "real" },
    diskIoPrevious: null,
    diskIoPreviousTime: 0,
    pushRateHistory: function () {}
};
const context = vm.createContext({
    metrics: metrics,
    Date: { now: function () { return now; } },
    Number: Number,
    Math: Math,
    Object: Object,
    String: String
});

vm.runInContext(
    ["boundedLines", "applyDiskIo"].map(extractFunction).join("\n")
        + "\nthis.api = { boundedLines, applyDiskIo };",
    context
);
metrics.boundedLines = context.api.boundedLines;

function line(name, readSectors, writeSectors, ioMs) {
    return `8 0 ${name} 10 0 ${readSectors} 0 5 0 ${writeSectors} 0 0 ${ioMs} 0`;
}

function sample(sdaRead, sdaWrite, sdaIo, nvmeRead, nvmeIo) {
    return [
        line("sda", sdaRead, sdaWrite, sdaIo),
        line("nvme0n1", nvmeRead, 0, nvmeIo),
        "8 1 sda1 1 0 10 0 1 0 10 0 0 5 0"
    ].join("\n");
}

context.api.applyDiskIo(sample(100, 50, 100, 100, 100));

check("first sample is only a baseline", metrics.diskIoPrevious !== null && metrics.diskIoDevices.length === 0);

now = 2000;
context.api.applyDiskIo(sample(2148, 1074, 600, 4196, 1100));

check("two whole disks are listed", metrics.diskIoDevices.length === 2);
check("devices are sorted by name", metrics.diskIoDevices[0].name === "nvme0n1" && metrics.diskIoDevices[1].name === "sda");
check("per-disk read rate uses sectors / elapsed", metrics.diskIoDevices[1].readKib === 1024 && metrics.diskIoDevices[0].readKib === 2048);
check("per-disk write rate uses sectors / elapsed", metrics.diskIoDevices[1].writeKib === 512);
check("busy percent uses io_ticks over elapsed ms", Math.round(metrics.diskIoDevices[1].busyPercent) === 50 && metrics.diskIoDevices[0].busyPercent === 100);
check("aggregate rates remain the sum of disks", metrics.diskReadKib === 3072 && metrics.diskWriteKib === 512);

now = 3000;
context.api.applyDiskIo(sample(2148, 1074, 100, 4196, 2600));

check("busy percent is clamped to 100", metrics.diskIoDevices[0].busyPercent === 100);
check("a rewound io_ticks counter yields zero busy", metrics.diskIoDevices[1].busyPercent === 0);

const previousDevices = metrics.diskIoDevices;
const previousBaseline = metrics.diskIoPrevious;

now = 4000;
context.api.applyDiskIo("8 0 sda 1 0 2 0\n");

check("malformed diskstats is refused whole", metrics.diskIoDevices === previousDevices && metrics.diskIoPrevious === previousBaseline);

now = 5000;
metrics.diskDeviceStatus = { sda: "fake", nvme0n1: "real" };
context.api.applyDiskIo(sample(2196, 1098, 700, 4196, 2700));

check("fake/ignored block devices are filtered out", metrics.diskIoDevices.length === 1 && metrics.diskIoDevices[0].name === "nvme0n1");

if (failures > 0) {
    process.exit(1);
}

console.log("disk device tests pass");
