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

    function detect(extraEnv = {}) {
        return spawnSync("bash", [script], {
            encoding: "utf8",
            timeout: 10000,
            env: Object.assign(
                {},
                process.env,
                { YASSM_SYSFS_ROOT: root, YASSM_PCI_IDS: join(root, "pci.ids") },
                extraEnv
            )
        });
    }

    function detectBytes(extraEnv = {}) {
        return spawnSync("bash", [script], {
            timeout: 10000,
            env: Object.assign(
                {},
                process.env,
                { YASSM_SYSFS_ROOT: root, YASSM_PCI_IDS: join(root, "pci.ids") },
                extraEnv
            )
        });
    }

    // A suspended runtime-PM card must not have mem_info_vram_total read.
    write(join(root, "sys/class/drm/card0/device/power/runtime_status"), "suspended\n");
    let out2 = detect();
    check("suspended detect-gpu run succeeds", out2.status === 0);
    let data2 = JSON.parse(out2.stdout);
    check("suspended card reports no vramTotalBytes", data2.cards[0].vramTotalBytes === "0");
    check("suspended card keeps its vramTotal path", data2.cards[0].vramTotal.endsWith("card0/device/mem_info_vram_total"));
    check("active sibling card still reports its vramTotalBytes", data2.cards[1].vramTotalBytes === "8589934592");

    write(join(root, "sys/class/drm/card0/device/power/runtime_status"), "suspending\n");
    out2 = detect();
    check(
        "suspending card also reports no vramTotalBytes",
        out2.status === 0 && JSON.parse(out2.stdout).cards[0].vramTotalBytes === "0"
    );

    write(join(root, "sys/class/drm/card0/device/power/runtime_status"), "active\n");
    out2 = detect();
    check(
        "active card reads mem_info_vram_total again",
        out2.status === 0 && JSON.parse(out2.stdout).cards[0].vramTotalBytes === "4294967296"
    );

    // json_escape neutralises C1 controls, bidi controls and E000-E00F markers.
    write(join(root, "pci.ids"), "1002  Advanced Micro Devices, Inc. [AMD/ATI]\n\t164e  Bad\u0085\u202e\uE001Name\n\t9999  Test dGPU\n");
    const escapedOut = detect();
    check("escaped GPU detection run succeeds", escapedOut.status === 0);
    const escapedData = JSON.parse(escapedOut.stdout);
    check(
        "GPU name has C1, bidi and private-use markers replaced by spaces",
        escapedData.cards[0].name === "Bad   Name"
    );
    check(
        "GPU JSON output contains no raw C1/bidi/private-use marker bytes",
        !escapedOut.stdout.includes("\u0085") && !escapedOut.stdout.includes("\u202e") && !escapedOut.stdout.includes("\uE001")
    );

    // An uppercase PCI_SLOT_NAME is lowercased so it matches Python's slot.
    write(join(root, "sys/class/drm/card0/device/uevent"), "DRIVER=amdgpu\nPCI_SLOT_NAME=0000:0A:00.0\nPCI_ID=1002:164e\n");
    write(join(root, "sys/class/drm/card1/device/uevent"), "DRIVER=amdgpu\nPCI_SLOT_NAME=0000:04:00.0\nPCI_ID=1002:9999\n");
    write(join(root, "sys/class/hwmon/hwmon5/device/uevent"), "PCI_SLOT_NAME=0000:0A:00.0\n");
    write(join(root, "sys/class/hwmon/hwmon7/device/uevent"), "PCI_SLOT_NAME=0000:04:00.0\n");
    const upperOut = detect();

    check("uppercase PCI_SLOT_NAME run succeeds", upperOut.status === 0);
    const upperData = JSON.parse(upperOut.stdout);

    check(
        "uppercase PCI slot is lowercased in the descriptor",
        upperData.cards[0].slot === "0000:0a:00.0"
    );
    check(
        "uppercase PCI slot still matches its hwmon",
        upperData.cards[0].temperature.endsWith("hwmon5/temp1_input")
    );

    // Every format character from Sanitize.js becomes one space, including
    // astral format characters and lone-surrogate bytes. The 64-byte name cap
    // splits the full Unicode set into chunks that each fit one descriptor.
    function rangeChars(first, last) {
        let text = "";

        for (let point = first; point <= last; point += 1) {
            text += String.fromCodePoint(point);
        }

        return text;
    }

    const extraChars = rangeChars(0x0600, 0x0605)
        + String.fromCodePoint(0x06dd, 0x070f)
        + rangeChars(0x0890, 0x0891)
        + String.fromCodePoint(0x08e2, 0x110bd, 0x110cd)
        + rangeChars(0x13430, 0x1343f)
        + rangeChars(0x1bca0, 0x1bca3)
        + rangeChars(0x1d173, 0x1d17a);
    const chunks = [];
    let chunk = "";

    for (const character of extraChars) {
        if (Buffer.byteLength(chunk + character, "utf8") > 56) {
            chunks.push(chunk);
            chunk = "";
        }
        chunk += character;
    }
    if (chunk !== "") {
        chunks.push(chunk);
    }

    const formatCases = chunks.map((text) => ({
        label: "format characters",
        ids: Buffer.from(
            "1002  Advanced Micro Devices, Inc. [AMD/ATI]\n\t164e  A" + text + "Z\n\t9999  Test dGPU\n"
        ),
        expected: "A" + " ".repeat(Array.from(text).length) + "Z",
        raw: text
    }));
    formatCases.push({
        label: "lone-surrogate bytes",
        ids: Buffer.concat([
            Buffer.from("1002  Advanced Micro Devices, Inc. [AMD/ATI]\n\t164e  A"),
            Buffer.from([0xed, 0xa0, 0x80, 0xed, 0xbf, 0xbf]),
            Buffer.from("Z\n\t9999  Test dGPU\n")
        ]),
        expected: "A  Z",
        raw: String.fromCharCode(0xd800)
    });

    for (const item of formatCases) {
        writeFileSync(join(root, "pci.ids"), item.ids);
        const formatOut = detect();

        check(`format fixture (${item.label}) run succeeds`, formatOut.status === 0);
        let formatData = null;

        try {
            formatData = JSON.parse(formatOut.stdout);
        } catch (error) {
            formatData = null;
        }

        check(
            `format fixture (${item.label}) characters become spaces`,
            formatData !== null && formatData.cards[0].name === item.expected
        );
        check(
            `format fixture (${item.label}) output has no raw format or invalid bytes`,
            !formatOut.stdout.includes("\uFFFD")
                && formatData !== null
                && !Array.from(item.raw).some((character) => formatData.cards[0].name.includes(character))
        );
    }

    // Truncation to 64 bytes never splits a UTF-8 character, whatever LANG.
    const longName = "a" + "é".repeat(40);
    const expectedLongName = "a" + "é".repeat(31);

    write(
        join(root, "pci.ids"),
        "1002  Advanced Micro Devices, Inc. [AMD/ATI]\n\t164e  " + longName + "\n\t9999  Test dGPU\n"
    );

    for (const [label, env] of [
        ["C", { LC_ALL: "C", LANG: "C" }],
        ["en_US.UTF-8", { LC_ALL: "en_US.UTF-8", LANG: "en_US.UTF-8" }]
    ]) {
        const raw = detectBytes(env);

        check(`truncation under ${label} exits 0`, raw.status === 0);
        let decoded = null;

        try {
            decoded = new TextDecoder("utf-8", { fatal: true }).decode(raw.stdout);
        } catch (error) {
            decoded = null;
        }

        check(`truncation under ${label} emits valid UTF-8`, decoded !== null);

        let data = null;

        try {
            data = JSON.parse(decoded === null ? "" : decoded);
        } catch (error) {
            data = null;
        }

        check(
            `truncation under ${label} keeps a whole UTF-8 character at 64 bytes`,
            data !== null
                && data.cards[0].name === expectedLongName
                && Buffer.byteLength(data.cards[0].name, "utf8") <= 64
                && !data.cards[0].name.includes("\uFFFD")
        );
    }
} finally {
    rmSync(root, { recursive: true, force: true });
}

if (failures > 0) {
    process.exit(1);
}

console.log("gpu detect fixture tests pass");
