// Mount deduplication: one row per filesystem (size:used:fstype), root and
// shortest mountpoint win, checked aliases are kept, tiny unselected mounts
// are filtered, and oversized findmnt output is refused whole.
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

const metrics = { mountSelection: {} };
const context = vm.createContext({
    metrics: metrics,
    Number: Number,
    Math: Math,
    Object: Object,
    String: String
});

vm.runInContext(
    ["boundedLines", "unescapeMount", "parseMounts"].map(extractFunction).join("\n")
        + "\nthis.api = { boundedLines, parseMounts };",
    context
);

metrics.boundedLines = context.api.boundedLines;
const parse = context.api.parseMounts;

const GiB = 1024 * 1024 * 1024;
const lines = [
    "/mnt/bind /dev/sda1 ext4 100000000000 50000000000 50000000000",
    "/data /dev/sda1 ext4 100000000000 50000000000 50000000000",
    "/ /dev/sda1 ext4 100000000000 50000000000 50000000000",
    "/boot /dev/sda3 ext4 2000000000 100000000 1900000000",
    "/mnt/long /dev/sdd1 ext4 5000000000 1000000000 4000000000",
    "/srv /dev/sdd1 ext4 5000000000 1000000000 4000000000",
    "/extra /dev/sdd2 ext4 5000000000 1000000000 4000000000",
    "/tiny /dev/sdb1 ext4 500000000 100000000 400000000",
    "/run/user/1000 /dev/sdc1 ext4 1000000000 100000000 900000000",
    "/proc proc proc 1000000000 0 1000000000"
].join("\n");

let list = parse(lines);

check("filesystem aliases are deduplicated", list.length === 4);
check("root wins over its aliases", list.some((row) => row.target === "/") && !list.some((row) => row.target === "/data"));
check("shortest path wins inside a group", list.some((row) => row.target === "/srv") && !list.some((row) => row.target === "/mnt/long"));
check("distinct devices with identical usage are kept", list.some((row) => row.target === "/extra"));

metrics.mountSelection = { "/mnt/bind": true, "/tiny": true };
list = parse(lines);

check("checked aliases are added back", list.some((row) => row.target === "/mnt/bind"));
check("checked tiny mounts are kept", list.some((row) => row.target === "/tiny"));
check("unselected tiny mounts stay out", !list.some((row) => row.target === "/mnt/bind-long"));
check("runtime and pseudo mounts stay out", !list.some((row) => row.target.startsWith("/run/user/") || row.target === "/proc"));

metrics.mountSelection = {};
list = parse(lines);

check("root is kept even if it is the shortest path", list.some((row) => row.target === "/"));
check("oversized findmnt output is refused", parse("x".repeat(600000)) === null);

const efiLines = [
    "/ /dev/nvme0n1p2 ext4 100000000000 50000000000 50000000000",
    "/boot/efi /dev/nvme0n1p1 vfat 1046396928 288022528 758374400",
    "/tiny /dev/sdb1 ext4 500000000 100000000 400000000"
].join("\n");
const efiList = parse(efiLines);

check("a sub-1GiB EFI partition stays listed unselected", efiList.some((row) => row.target === "/boot/efi"));
check("other tiny mounts are still filtered", !efiList.some((row) => row.target === "/tiny"));

if (failures > 0) {
    process.exit(1);
}

console.log("mount tests pass");
