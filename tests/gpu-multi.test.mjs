// Multi-GPU state: per-card readings stay independent, the primary card
// mirrors the legacy single-GPU properties, and history follows the primary.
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

const names = [
    "noteGpuSample", "commitGpuState", "syncGpuCards", "applyGpuDetection",
    "applyGpuBusy", "applyGpuMemory", "applyGpuVram", "applyGpuTemperature",
    "applyGpuPower", "applyGpuNvidia", "applyGpuAgx", "clearGpuBusy", "clearGpuMemory", "gpuGate"
];
const metrics = {
    gpuDescriptors: [],
    gpuState: {},
    gpuCards: [],
    gpuPrimaryId: "gpu",
    gpuDetailNonce: 0,
    gpuKind: "none",
    gpuPath: "",
    gpuCommand: "",
    gpuCommandActive: "",
    gpuMemoryPath: "",
    gpuUmaUsedKb: 0,
    gpuUmaMaxKb: 0,
    gpuVramUsedKb: 0,
    gpuVramTotalKb: 0,
    gpuTemperatureC: 0,
    gpuPowerW: 0,
    gpuPowerMw: 0,
    gpu: null,
    gpuHistory: [],
    gpuHistoryLength: 5,
    gpuBusyNs: -1,
    gpuBusyAt: 0,
    gpuEnabled: true,
    gpuMemoryEnabled: true
};
const context = vm.createContext({
    metrics: metrics,
    Qt: { callLater: function () {} },
    Date: Date,
    Number: Number,
    Math: Math,
    Object: Object,
    String: String
});

vm.runInContext(names.map(extractFunction).join("\n") + `\nthis.api = { ${names.join(", ")} };`, context);

const api = context.api;

for (const name of names) {
    metrics[name] = api[name];
}

api.applyGpuDetection({
    kind: "sysfs",
    path: "/sys/card0/gpu_busy_percent",
    command: "",
    memory: "",
    primary: "gpu2",
    cards: [
        {
            id: "gpu", card: "card0", driver: "amdgpu", slot: "0000:03:00.0", name: "iGPU",
            kind: "sysfs", path: "/sys/card0/gpu_busy_percent", command: "", memory: "",
            vramUsed: "/sys/card0/used", vramTotal: "/sys/card0/total", vramTotalBytes: "4294967296",
            temperature: "/sys/hwmon5/temp1_input", power: "/sys/hwmon5/power1_average"
        },
        {
            id: "gpu2", card: "card1", driver: "amdgpu", slot: "0000:04:00.0", name: "dGPU",
            kind: "sysfs", path: "/sys/card1/gpu_busy_percent", command: "", memory: "",
            vramUsed: "/sys/card1/used", vramTotal: "/sys/card1/total", vramTotalBytes: "8589934592",
            temperature: "/sys/hwmon7/temp1_input", power: "/sys/hwmon7/power1_average"
        }
    ]
});

check("both cards are exposed", metrics.gpuCards.length === 2 && metrics.gpuDescriptors.length === 2);
check("primary keeps legacy fields", metrics.gpuPrimaryId === "gpu2" && metrics.gpuPath === "/sys/card1/gpu_busy_percent" && metrics.gpuVramTotalKb === 8388608);

api.applyGpuBusy("gpu2", "73");
api.applyGpuBusy("gpu", "20");

check("per-card busy values stay separate", metrics.gpuCards[0].busy === 20 && metrics.gpuCards[1].busy === 73);
check("primary drives the bar value and graph", metrics.gpu === 73 && metrics.gpuHistory[metrics.gpuHistory.length - 1] === 73);
check("secondary card does not enter the primary graph", metrics.gpuHistory.length === 1);

api.applyGpuVram("gpu2", "used", "1048576");
api.applyGpuVram("gpu2", "total", "8589934592");
api.applyGpuTemperature("gpu2", "45000");
api.applyGpuPower("gpu2", "12000000");
api.applyGpuMemory("gpu2", "user_resident 2048\nkernel_resident 1024\nlimit 10485760\n");

check("VRAM is converted to KiB", metrics.gpuCards[1].vramUsedKb === 1024 && metrics.gpuCards[1].vramTotalKb === 8388608);
check("temperature and power are converted", metrics.gpuCards[1].tempC === 45 && metrics.gpuCards[1].powerW === 12);
check("UMA memory sums user and kernel residents with its limit", metrics.gpuCards[1].umaUsedKb === 3 && metrics.gpuCards[1].umaMaxKb === 10240);
check("legacy primary values follow the primary card", metrics.gpuVramUsedKb === 1024 && metrics.gpuTemperatureC === 45 && metrics.gpuPowerW === 12 && metrics.gpuUmaUsedKb === 3 && metrics.gpuUmaMaxKb === 10240);

api.applyGpuMemory("gpu2", "user_resident 2048\nkernel_resident 1024\nlimit 0\nclient_limit 0\nheld_limit 8061337600\nunreclaimable_limit 10802192384\n");
check("a zero limit falls back to the unreclaimable ceiling", metrics.gpuCards[1].umaMaxKb === 10802192384 / 1024 && metrics.gpuUmaMaxKb === 10802192384 / 1024);

api.applyGpuMemory("gpu2", "user_resident 2048\nkernel_resident 1024\nlimit 10485760\nunreclaimable_limit 10802192384\n");
check("a reported limit still wins over the unreclaimable ceiling", metrics.gpuCards[1].umaMaxKb === 10240);

api.applyGpuMemory("gpu2", "user_resident 2048\nkernel_resident 1024\nlimit 0\n");
check("no ceiling at all reads as unavailable", metrics.gpuCards[1].umaMaxKb === 0);

api.applyGpuBusy("gpu", "99");
check("secondary update leaves the primary value alone", metrics.gpu === 73 && metrics.gpuCards[0].busy === 99);

api.applyGpuDetection({
    kind: "none",
    cards: [
        { id: "gpu", kind: "none", path: "", command: "", memory: "", vramTotalBytes: "100" },
        { id: "gpu2", kind: "sysfs", path: "/b", command: "", memory: "", vramTotalBytes: "1000" }
    ]
});

check("QML primary selection falls back to the largest VRAM when missing", metrics.gpuPrimaryId === "gpu2" && metrics.gpuPath === "/b" && metrics.gpuCards.length === 2);

// nvidia-smi multi-field line: utilization, used MiB, total MiB, temp, power.
api.applyGpuNvidia("gpu2", "42, 1024, 8192, 61, 95.5");

check("nvidia-smi fills every reading", metrics.gpuCards[1].busy === 42
    && metrics.gpuCards[1].vramUsedKb === 1024 * 1024
    && metrics.gpuCards[1].vramTotalKb === 8192 * 1024
    && metrics.gpuCards[1].tempC === 61
    && metrics.gpuCards[1].powerW === 95.5);

api.applyGpuDetection({
    kind: "agx",
    primary: "gpu",
    cards: [{ id: "gpu", name: "Apple", kind: "agx", path: "/agx", command: "", memory: "/mem", vramTotalBytes: "0" }]
});
api.applyGpuAgx("gpu", "busy_ns 1000\npower_mw 2500\ntemperature_raw 21117\ntemperature_scale 8\n");
api.applyGpuAgx("gpu", "busy_ns 2000\npower_mw 2500\ntemperature_raw 2501\ntemperature_scale 1\n");

check("agx power is kept in watts", metrics.gpuCards[0].powerW === 2.5);
check("agx temperature uses the sample's raw and scale", Math.abs(metrics.gpuCards[0].tempC - 2501 / 64) < 1e-9
    && metrics.gpuTemperatureC === metrics.gpuCards[0].tempC);

api.applyGpuAgx("gpu", "busy_ns 2000\npower_mw 2500\ntemperature_raw 21117\ntemperature_scale 0\n");
check("agx temperature rejects a missing scale", metrics.gpuCards[0].tempC === 0 && metrics.gpuTemperatureC === 0);

api.clearGpuBusy("gpu");
check("a failed AGX read clears busy and power", metrics.gpu === null && metrics.gpuCards[0].busy === null && metrics.gpuCards[0].powerW === 0);

// Runtime-PM gate: shared 500 ms window, cooldown, NVIDIA asleep rest.
{
    const start = 10000;
    check("always-on NVIDIA is read every tick", api.gpuGate("nvidia", "nvidia", false, "active", 5000, 0, start).allowed === true);
    check("a suspended NVIDIA card is never queried", api.gpuGate("nvidia", "nvidia", true, "suspended", 5000, start, start + 1000).allowed === false
        && api.gpuGate("nvidia", "nvidia", true, "suspended", 5000, start, start + 1000).asleep === true);
    const first = api.gpuGate("nvidia", "nvidia", true, "active", 5000, 0, start);
    check("a fresh NVIDIA window opens", first.allowed === true && first.reopen === true);
    check("the same pass shares the window", api.gpuGate("nvidia", "nvidia", true, "active", 5000, start, start + 100).allowed === true);
    check("the cooldown leaves the card alone", api.gpuGate("nvidia", "nvidia", true, "active", 5000, start, start + 5999).allowed === false);
    check("the card is queried after the cooldown", api.gpuGate("nvidia", "nvidia", true, "active", 5000, start, start + 6000).reopen === true);
    check("an always-on amdgpu is not gated", api.gpuGate("sysfs", "amdgpu", false, "active", 5000, start, start + 1000).allowed === true);
    check("an awake auto amdgpu is gated", api.gpuGate("sysfs", "amdgpu", true, "active", 5000, start, start + 3000).allowed === false);
    const amdAsleep = api.gpuGate("sysfs", "amdgpu", true, "suspended", 5000, start, start + 3000);
    check("a suspended amdgpu is skipped", amdAsleep.allowed === false && amdAsleep.asleep === true);
    check("agx is never runtime-gated", api.gpuGate("agx", "apple", true, "active", 5000, start, start + 3000).allowed === true);
}

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("gpu multi tests pass");
