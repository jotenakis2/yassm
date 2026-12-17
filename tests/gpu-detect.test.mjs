// GPU discovery fixture: two PCI cards with hwmon matched by PCI_SLOT_NAME,
// a display-only DRM node skipped, and the largest-VRAM card selected primary.
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const script = fileURLToPath(new URL("../scripts/detect-gpu.sh", import.meta.url));
const root = mkdtempSync(join(tmpdir(), "yassm-gpu-"));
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

try {
    write(join(root, "sys/class/drm/card0/device/uevent"), "DRIVER=amdgpu\nPCI_SLOT_NAME=0000:03:00.0\nPCI_ID=1002:164e\n");
    write(join(root, "sys/class/drm/card0/device/gpu_busy_percent"), "12\n");
    write(join(root, "sys/class/drm/card0/device/mem_info_vram_used"), "1048576\n");
    write(join(root, "sys/class/drm/card0/device/mem_info_vram_total"), "4294967296\n");

    write(join(root, "sys/class/drm/card1/device/uevent"), "DRIVER=amdgpu\nPCI_SLOT_NAME=0000:04:00.0\nPCI_ID=1002:9999\n");
    write(join(root, "sys/class/drm/card1/device/gpu_busy_percent"), "55\n");
    write(join(root, "sys/class/drm/card1/device/mem_info_vram_used"), "524288\n");
    write(join(root, "sys/class/drm/card1/device/mem_info_vram_total"), "8589934592\n");
    write(join(root, "sys/class/drm/card2/device/uevent"), "DRIVER=display-only\nPCI_ID=1002:0001\n");

    // The class hwmon order is intentionally the reverse of the card order:
    // matching must use PCI_SLOT_NAME, not enumeration order.
    write(join(root, "sys/class/hwmon/hwmon5/device/uevent"), "PCI_SLOT_NAME=0000:03:00.0\n");
    write(join(root, "sys/class/hwmon/hwmon5/temp1_input"), "45000\n");
    write(join(root, "sys/class/hwmon/hwmon5/power1_input"), "12000000\n");
    write(join(root, "sys/class/hwmon/hwmon7/device/uevent"), "PCI_SLOT_NAME=0000:04:00.0\n");
    write(join(root, "sys/class/hwmon/hwmon7/temp1_input"), "50000\n");
    write(join(root, "sys/class/hwmon/hwmon7/power1_average"), "25000000\n");

    write(join(root, "pci.ids"), "1002  Advanced Micro Devices, Inc. [AMD/ATI]\n\t164e  Test iGPU\n\t9999  Test dGPU\n");

    const out = spawnSync("bash", [script], {
        encoding: "utf8",
        env: Object.assign({}, process.env, { YASSM_SYSFS_ROOT: root, YASSM_PCI_IDS: join(root, "pci.ids") })
    });

    check("detect-gpu fixture succeeds", out.status === 0);

    const data = JSON.parse(out.stdout);
    const cards = data.cards || [];

    check("all real cards are listed", cards.length === 2);
    check("display-only DRM node is skipped", cards.every((card) => card.card !== "card2"));
    check("largest VRAM card is primary", data.primary === "gpu2" && data.kind === "sysfs" && data.path.endsWith("card1/device/gpu_busy_percent"));
    check("second card gets gpu2 id", cards[1] && cards[1].id === "gpu2");
    check("pci.ids names are resolved", cards[0].name === "Test iGPU" && cards[1].name === "Test dGPU");
    check("hwmon is matched by PCI slot", cards[0].temperature.endsWith("hwmon5/temp1_input") && cards[1].temperature.endsWith("hwmon7/temp1_input"));
    check("power1_average wins over power1_input", cards[0].power.endsWith("hwmon5/power1_input") && cards[1].power.endsWith("hwmon7/power1_average"));
    check("vram descriptors are exported", cards[1].vramTotalBytes === "8589934592" && cards[1].vramUsed.endsWith("card1/device/mem_info_vram_used"));
} finally {
    rmSync(root, { recursive: true, force: true });
}

if (failures > 0) {
    process.exit(1);
}

console.log("gpu detect fixture tests pass");
