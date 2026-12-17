// Fake/ignored block devices (for example Apple's special NVMe namespaces)
// are marked from udev/sysfs without touching the process table.
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const script = fileURLToPath(new URL("../scripts/disk-devices.sh", import.meta.url));
const root = mkdtempSync(join(tmpdir(), "yassm-disks-"));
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
    const diskstats = [
        " 259 0 nvme0n1 1 0 2 0 3 0 4 0 0 0 0 0 0 0 0 0 0",
        " 259 1 nvme0n1p1 1 0 2 0 3 0 4 0 0 0 0 0 0 0 0 0 0",
        " 259 8 nvme0n2 1 0 2 0 3 0 4 0 0 0 0 0 0 0 0 0 0",
        " 259 9 nvme0n3 1 0 2 0 3 0 4 0 0 0 0 0 0 0 0 0 0",
        " 259 16 sda 1 0 2 0 3 0 4 0 0 0 0 0 0 0 0 0 0",
        " 259 17 sda1 1 0 2 0 3 0 4 0 0 0 0 0 0 0 0 0 0"
    ].join("\n");

    write(join(root, "proc/diskstats"), diskstats);
    write(join(root, "sys/block/nvme0n1/hidden"), "0\n");
    write(join(root, "sys/block/nvme0n2/hidden"), "1\n");
    write(join(root, "sys/block/nvme0n3/hidden"), "0\n");
    write(join(root, "udev/b259:0"), "E:ID_MODEL=APPLE\n");
    write(join(root, "udev/b259:8"), "E:UDISKS_IGNORE=1\nE:SYSTEMD_READY=0\n");
    write(join(root, "udev/b259:9"), "E:UDISKS_IGNORE=1\nE:SYSTEMD_READY=0\n");
    write(join(root, "udev/b259:16"), "E:ID_MODEL=USB DISK\n");

    const out = spawnSync("bash", [script], {
        encoding: "utf8",
        env: Object.assign({}, process.env, {
            YASSM_SYSFS_ROOT: root,
            YASSM_UDEV_ROOT: join(root, "udev"),
            YASSM_DISKSTATS: join(root, "proc/diskstats")
        })
    });

    check("disk filter fixture succeeds", out.status === 0);

    const rows = Object.fromEntries(out.stdout.trim().split("\n").map((line) => line.split("\t")));

    check("real whole disks are kept", rows.nvme0n1 === "0" && rows.sda === "0");
    check("Apple fake namespaces are marked", rows.nvme0n2 === "1" && rows.nvme0n3 === "1");
    check("sysfs hidden=1 is honoured", out.stdout.includes("nvme0n2\t1"));
    check("partitions are not listed", !out.stdout.includes("nvme0n1p1") && !out.stdout.includes("sda1"));
} finally {
    rmSync(root, { recursive: true, force: true });
}

if (failures > 0) {
    process.exit(1);
}

console.log("disk filter tests pass");
