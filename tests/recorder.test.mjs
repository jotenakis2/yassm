// Recorder writer and parsers: zstd frames concatenate cleanly, the header is
// written once per file, private permissions/link refusal hold, retention
// pruning works, and process loops are parsed and ranked.
import { spawnSync } from "node:child_process";
import { chmodSync, existsSync, lstatSync, mkdirSync, mkdtempSync, readFileSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import vm from "node:vm";

const script = fileURLToPath(new URL("../scripts/record-write.sh", import.meta.url));
const source = readFileSync(new URL("../BarWidget.qml", import.meta.url), "utf8");
let failures = 0;

function check(label, condition) {
    if (!condition) {
        failures += 1;
        console.error(`FAIL ${label}`);
    }
}

function run(mode, input, extra) {
    return spawnSync("bash", [script, ...mode, ...(extra || [])], {
        encoding: "utf8",
        input: input,
        env: Object.assign({}, process.env, { XDG_STATE_HOME: root })
    });
}

const root = mkdtempSync(join(tmpdir(), "yassm-recorder-"));

try {
    const first = run(["samples", "12345", "t_ms,cpu", "1048576", "7"], "1,2\n3,4");
    const second = run(["samples", "12345", "t_ms,cpu", "1048576", "7"], "5,6");

    check("first recorder flush succeeds", first.status === 0);
    check("second recorder flush succeeds", second.status === 0);

    const file = join(root, "yassm/recorder/samples-12345.csv.zst");
    const mode = lstatSync(file).mode & 0o777;
    const dirMode = lstatSync(join(root, "yassm/recorder")).mode & 0o777;
    const decoded = spawnSync("zstd", ["-dc", file], { encoding: "utf8" });

    check("recorder file is private", mode === 0o600);
    check("recorder directory is private", dirMode === 0o700);
    check("recorder writes one header per file", decoded.stdout === "t_ms,cpu\n1,2\n3,4\n5,6\n");
    check("recorder stream decompresses as concatenated zstd frames", decoded.status === 0);

    const proc = run(["processes", "12345", "t_ms,window_s,kind,rank,pid,uid,name,cpu_s,rss_kb", "1048576", "7"], "1,30,cpu,1,10,1000,worker,1.5,");

    check("process recorder stream succeeds", proc.status === 0 && existsSync(join(root, "yassm/recorder/processes-12345.csv.zst")));

    // A symlink at the target is refused instead of followed.
    const outside = join(root, "outside.txt");
    writeFileSync(outside, "keep");
    const link = join(root, "yassm/recorder/samples-999.csv.zst");
    symlinkSync(outside, link);
    const linked = run(["samples", "999", "h", "1048576", "7"], "x");

    check("linked recorder target is refused", linked.status !== 0 && readFileSync(outside, "utf8") === "keep");

    // Size pruning removes the oldest completed file, never the active one.
    const big = "x".repeat(200);
    run(["samples", "111", "h", "16", "7"], big);
    run(["samples", "222", "h", "16", "7"], big);

    check("size pruning drops the oldest stream", !existsSync(join(root, "yassm/recorder/samples-111.csv.zst")));
    check("size pruning keeps the active stream", existsSync(join(root, "yassm/recorder/samples-222.csv.zst")));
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

const context = vm.createContext({ Number: Number, String: String, Math: Math, Object: Object });

vm.runInContext(
    ["recordingNumber", "recordingCsvField", "parseRecordingProcSnapshot", "parseRecordingPs"].map(extractFunction).join("\n")
        + "\nthis.api = { recordingNumber, recordingCsvField, parseRecordingProcSnapshot, parseRecordingPs };",
    context
);
const api = context.api;

check("recorder numbers stay finite", api.recordingNumber("12.345", 2) === "12.35" && api.recordingNumber(NaN) === "");
check("recorder CSV field quotes commas and quotes", api.recordingCsvField('a,b"c') === '"a,b""c"');

const proc = api.parseRecordingProcSnapshot([
    "--proc-snapshot-v3--",
    "1\t0\t0\t1\t100\t10\tinit",
    "2\t0\t0\t1\t5\t10\tkthreadd",
    "10\t1000\t1\t2\t40\t20\tworker name"
].join("\n"));

check("process snapshot parses real rows", proc !== null && proc[1].uid === 0 && proc[10].ticks === 40 && proc[10].name === "worker name");
check("process snapshot keeps the start time", proc !== null && proc[10].starttime === "20");
check("process snapshot drops kernel threads", proc !== null && !(2 in proc));
check("malformed process snapshot is refused", api.parseRecordingProcSnapshot("--proc-snapshot-v3--\n1\tbad") === null);

const ps = api.parseRecordingPs([
    "1000 100 1 worker 1024",
    "0 1 0 systemd 2048",
    "0 2 0 kthreadd 10",
    "1000 101 1 ps 4096",
    "1000 102 100 ps 50",
    "1000 103 100 second 1024"
].join("\n"));

check("RAM top list is sorted and capped", ps !== null && ps.length === 3 && ps[0].pid === 1 && ps[1].name === "worker" && ps[2].name === "second");
check("RAM top list filters kernel threads and ps", ps !== null && ps.every((row) => row.pid !== 2 && row.name !== "ps" && row.pid !== 101));

if (failures > 0) {
    process.exit(1);
}

console.log("recorder tests pass");
