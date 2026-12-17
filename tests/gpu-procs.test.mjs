// Per-process GPU collection: DRM fdinfo engine/resident counters with state
// differencing, plus nvidia-smi pmon mapping by normalized PCI slot.
import { spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const script = fileURLToPath(new URL("../scripts/gpu-procs.py", import.meta.url));
const root = mkdtempSync(join(tmpdir(), "yassm-gpuprocs-"));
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

function run() {
    return spawnSync("/usr/bin/python3", ["-I", script], {
        encoding: "utf8",
        env: Object.assign({}, process.env, {
            YASSM_SYSFS_ROOT: root,
            YASSM_PROC_ROOT: join(root, "proc"),
            XDG_STATE_HOME: join(root, "state"),
            PATH: join(root, "bin") + ":" + process.env.PATH
        })
    });
}

try {
    // AMD card 0000:03:00.0
    write(join(root, "sys/class/drm/card0/device/uevent"), "PCI_SLOT_NAME=0000:03:00.0\n");
    write(join(root, "sys/class/drm/card0/device/vendor"), "0x1002\n");

    // NVIDIA card 0000:04:00.0 with a fake nvidia-smi.
    write(join(root, "sys/class/drm/card1/device/uevent"), "PCI_SLOT_NAME=0000:04:00.0\n");
    write(join(root, "sys/class/drm/card1/device/vendor"), "0x10de\n");

    const fakeNvidia = `#!/bin/sh
if [ "$1" = "--query-gpu=index,pci.bus_id" ]; then
  printf '0, 00000000:04:00.0\\n'
else
  printf '# gpu pid sm fb command\\n'
  printf '0 4321 24.5 128 chrome\\n'
fi
`;
    const bin = join(root, "bin");
    write(join(bin, "nvidia-smi"), fakeNvidia);
    chmodSync(join(bin, "nvidia-smi"), 0o755);

    // One AMD client in /proc/1234/fdinfo/5.
    write(join(root, "proc/1234/comm"), "firefox\n");
    mkdirSync(join(root, "proc/1234/fd"), { recursive: true });
    symlinkSync("/dev/dri/renderD128", join(root, "proc/1234/fd/5"));

    const fdinfo = (busy, total) => `drm-client-id: 7
drm-pdev: 0000:03:00.0
drm-resident-vram: 12 KiB
drm-cycles-gfx: ${busy}
drm-total-cycles-gfx: ${total}
`;

    write(join(root, "proc/1234/fdinfo/5"), fdinfo(500, 1000));

    const first = run();
    check("gpu-procs first fixture run succeeds", first.status === 0);
    const firstData = JSON.parse(first.stdout);
    const firstRows = firstData.slots["0000:03:00.0"] || [];
    check("DRM client is attributed to its process", firstRows.some((row) => row.name === "firefox" && row.memKb === 12));
    check("NVIDIA pmon row is attributed by slot", (firstData.slots["0000:04:00.0"] || []).some((row) => row.name === "chrome" && row.util === 24.5 && row.memKb === 128 * 1024));

    write(join(root, "proc/1234/fdinfo/5"), fdinfo(800, 2000));
    const second = run();
    check("gpu-procs second fixture run succeeds", second.status === 0);
    const secondData = JSON.parse(second.stdout);
    const secondRows = secondData.slots["0000:03:00.0"] || [];
    check("DRM engine cycles compute utilization", secondRows.some((row) => row.name === "firefox" && row.util === 30));

    // A suspended NVIDIA card is never queried and corrupted state is repaired.
    const stateFile = join(root, "state/yassm/gpu-procs-state.json");
    write(stateFile, JSON.stringify({
        at: 1,
        clients: { "0000:03:00.0:7": { gfx: { busy: "corrupt", total: null, capacity: 1 } } }
    }));
    write(join(root, "sys/class/drm/card1/device/power/runtime_status"), "suspended\n");
    const third = run();
    check("gpu-procs recovers from a corrupt state file", third.status === 0);
    const thirdData = JSON.parse(third.stdout);
    check("a suspended NVIDIA card is not queried", !(thirdData.slots["0000:04:00.0"] || []).length);
    check("DRM collection still works after state repair", (thirdData.slots["0000:03:00.0"] || []).some((row) => row.name === "firefox"));
    const repaired = JSON.parse(readFileSync(stateFile, "utf8"));
    check("the corrupt state was rewritten", repaired.clients["0000:03:00.0:7"].gfx.busy !== "corrupt");
} finally {
    rmSync(root, { recursive: true, force: true });
}

if (failures > 0) {
    process.exit(1);
}

console.log("gpu process tests pass");
