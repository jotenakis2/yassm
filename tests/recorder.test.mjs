// Recorder writer and parsers: zstd frames concatenate cleanly, the header is
// written once per file, private permissions/link refusal hold, retention
// pruning works, and process loops are parsed and ranked.
import { spawnSync } from "node:child_process";
import { chmodSync, existsSync, lstatSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, statSync, symlinkSync, writeFileSync } from "node:fs";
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

function zstdSize(text) {
    const result = spawnSync("zstd", ["-q", "-1", "-T1", "-c"], { input: text });

    if (result.status !== 0) {
        throw new Error("zstd size probe failed");
    }

    return result.stdout.length;
}

function directorySize(dir) {
    return readdirSync(dir).reduce((total, name) => total + statSync(join(dir, name)).size, 0);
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
    rmSync(join(root, "yassm/recorder"), { recursive: true, force: true });
    const big = "x".repeat(200);
    const singleSize = zstdSize(`h\n${big}\n`);
    const budget = String(Math.floor(singleSize * 3 / 2));
    const oldest = run(["samples", "111", "h", budget, "7"], big);
    const newest = run(["samples", "222", "h", budget, "7"], big);

    check("size pruning writes both streams", oldest.status === 0 && newest.status === 0);
    check("size pruning drops the oldest stream", !existsSync(join(root, "yassm/recorder/samples-111.csv.zst")));
    check("size pruning keeps the active stream", existsSync(join(root, "yassm/recorder/samples-222.csv.zst")));
    check("size pruning stays within the cap", directorySize(join(root, "yassm/recorder")) <= Number(budget));

    // A single long session rotates within the shared size budget instead of
    // growing the active file forever.
    rmSync(join(root, "yassm/recorder"), { recursive: true, force: true });
    const longPayload = "y".repeat(200);
    const longHeader = "t_ms,cpu";
    const longBudget = String(zstdSize(`${longHeader}\n${longPayload}\n`) * 6);
    const recorderDir = join(root, "yassm/recorder");

    for (let i = 0; i < 14; i += 1) {
        const write = run(["samples", "333", longHeader, longBudget, "7"], longPayload);

        if (write.status !== 0) {
            check(`rotation write ${i} succeeds`, false);
        }
        if (directorySize(recorderDir) > Number(longBudget)) {
            check(`rotation write ${i} stays within the cap`, false);
        }
    }

    const rotatedFiles = readdirSync(recorderDir).filter((name) => name.endsWith(".csv.zst"));
    check("a long session splits into rotated segments", rotatedFiles.length >= 2);
    check("rotation keeps an active file", existsSync(join(recorderDir, "samples-333.csv.zst")));
    check("rotated segments stay within the cap", directorySize(recorderDir) <= Number(longBudget));
    check("every rotated segment starts with the header once", rotatedFiles.every((name) => {
        const segment = spawnSync("zstd", ["-dc", join(recorderDir, name)], { encoding: "utf8" });

        return segment.status === 0
            && segment.stdout.split("\n")[0] === longHeader
            && segment.stdout.split(longHeader).length === 2;
    }));

    // A single compressed frame larger than the cap is refused without
    // creating the stream.
    const refused = run(["samples", "444", "h", "16", "7"], big);
    check("a frame larger than the cap is refused", refused.status !== 0 && !existsSync(join(recorderDir, "samples-444.csv.zst")));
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

const context = vm.createContext({
    Number: Number,
    String: String,
    Math: Math,
    Object: Object,
    root: {
        procSnapshotMaxChars: 1048576,
        procSnapshotMaxLines: 8194,
        procSnapshotMaxProcesses: 8192,
        procSnapshotMaxLine: 4096,
        procSnapshotMaxName: 64
    }
});

vm.runInContext(
    ["recordingNumber", "recordingCsvField", "parseRecordingProcSnapshot", "parseRecordingPs"].map(extractFunction).join("\n")
        + "\nthis.api = { recordingNumber, recordingCsvField, parseRecordingProcSnapshot, parseRecordingPs };",
    context
);
const api = context.api;

check("recorder numbers stay finite", api.recordingNumber("12.345", 2) === "12.35" && api.recordingNumber(NaN) === "");
check("recorder CSV field quotes commas and quotes", api.recordingCsvField('a,b"c') === '"a,b""c"');

const proc = api.parseRecordingProcSnapshot([
    "--proc-snapshot-v4--",
    "1\t0\t0\t1\t100\t10\t2048\tinit",
    "2\t0\t0\t1\t5\t10\t16\tkthreadd",
    "10\t1000\t1\t2\t40\t20\t1024\tworker name"
].join("\n"));

check("process snapshot parses real rows", proc !== null && proc[1].uid === 0 && proc[10].ticks === 40 && proc[10].name === "worker name");
check("process snapshot keeps the start time and RSS", proc !== null && proc[10].starttime === "20" && proc[10].rssKb === 1024);
check("process snapshot drops kernel threads", proc !== null && !(2 in proc));
check("malformed process snapshot is refused", api.parseRecordingProcSnapshot("--proc-snapshot-v4--\n1\tbad") === null);
check("old process snapshot marker is refused", api.parseRecordingProcSnapshot("--proc-snapshot-v3--\n1\t0\t0\t1\t100\t10\tinit") === null);
check("truncated process snapshot row is refused", api.parseRecordingProcSnapshot("--proc-snapshot-v4--\n10\t1000\t1\t2\t40\t20\t1024") === null);

// The snapshot script flattens control characters in comm before printing
// the tab-separated row: a name with a space, a tab and a newline arrives
// with all three as spaces and keeps its RSS and start time.
const rawComm = "foo bar\tbaz\nqux";
const flattenedComm = rawComm.replace(/[\t\r\n]/g, " ");
const nasty = api.parseRecordingProcSnapshot([
    "--proc-snapshot-v4--",
    `10\t1000\t1\t2\t40\t20\t2048\t${flattenedComm}`
].join("\n"));

check("process snapshot accepts a flattened comm with spaces", nasty !== null
    && nasty[10].name === flattenedComm && nasty[10].rssKb === 2048 && nasty[10].starttime === "20");
check("process snapshot flattens a tab inside comm", (() => {
    const row = api.parseRecordingProcSnapshot("--proc-snapshot-v4--\n10\t1000\t1\t2\t40\t20\t2048\tfoo bar\tbaz");

    return row !== null && row[10].name === "foo bar baz";
})());

const ps = api.parseRecordingPs([
    "--proc-snapshot-v4--",
    "100\t1000\t1\t1\t5\t30\t1024\tworker",
    "1\t0\t0\t1\t5\t10\t2048\tsystemd",
    "2\t0\t0\t1\t5\t10\t10\tkthreadd",
    "103\t1000\t100\t1\t5\t10\t1024\tsecond"
].join("\n"));

check("RAM top list is sorted and capped", ps !== null && ps.length === 3 && ps[0].pid === 1 && ps[1].name === "worker" && ps[2].name === "second");
check("RAM top list filters kernel threads", ps !== null && ps.every((row) => row.pid !== 2));
check("RAM top list keeps the start time", ps !== null && ps[1].starttime === "30");
check("RAM top list refuses a truncated row", api.parseRecordingPs("--proc-snapshot-v4--\n1000\t100\t1\t1\t5\t30\t1024") === null);
check("RAM top list refuses the old marker", api.parseRecordingPs("1000 100 1 worker 1024") === null);
const psNamed = api.parseRecordingPs("--proc-snapshot-v4--\n101\t1000\t1\t1\t5\t10\t4096\tps");

check("RAM top list keeps a process named ps", psNamed !== null && psNamed.length === 1 && psNamed[0].name === "ps");
check("a leading-zero start time is refused by both snapshot parsers",
    api.parseRecordingProcSnapshot("--proc-snapshot-v4--\n10\t1000\t1\t2\t40\t020\t2048\tworker") === null
    && api.parseRecordingPs("--proc-snapshot-v4--\n10\t1000\t1\t2\t40\t020\t2048\tworker") === null);

const name65 = "n".repeat(65);
const line65 = `--proc-snapshot-v4--\n10\t1000\t1\t2\t40\t20\t2048\t${name65}`;
const oversized = "--proc-snapshot-v4--\n" + "x".repeat(1048576);
const tooManyLines = "--proc-snapshot-v4--" + "\n".repeat(8194);
const longLine = "--proc-snapshot-v4--\n10\t1000\t1\t2\t40\t20\t2048\t" + "x".repeat(4100);
const manyRows = "--proc-snapshot-v4--\n" + Array.from({ length: 8193 }, function (_, index) {
    return (1000 + index) + "\t1000\t1\t1\t1\t1\t1\tw";
}).join("\n");

check("a 65-character name is refused by both snapshot parsers",
    api.parseRecordingProcSnapshot(line65) === null && api.parseRecordingPs(line65) === null);
check("a snapshot over 1 MiB is refused by both snapshot parsers",
    api.parseRecordingProcSnapshot(oversized) === null && api.parseRecordingPs(oversized) === null);
check("a snapshot over 8194 lines is refused by both snapshot parsers",
    api.parseRecordingProcSnapshot(tooManyLines) === null && api.parseRecordingPs(tooManyLines) === null);
check("a snapshot line over 4096 characters is refused by both snapshot parsers",
    api.parseRecordingProcSnapshot(longLine) === null && api.parseRecordingPs(longLine) === null);
check("a snapshot with 8193 rows is refused by both snapshot parsers",
    api.parseRecordingProcSnapshot(manyRows) === null && api.parseRecordingPs(manyRows) === null);

if (failures > 0) {
    process.exit(1);
}

console.log("recorder tests pass");
