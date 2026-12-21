// Per-process GPU collection: DRM fdinfo engine/resident counters with state
// differencing, nvidia-smi pmon mapping by normalized PCI slot, and the shared
// runtime-PM gate handed down by the QML side.
import { spawnSync } from "node:child_process";
import {
    chmodSync,
    chownSync,
    existsSync,
    lstatSync,
    mkdirSync,
    mkdtempSync,
    readFileSync,
    rmSync,
    statSync,
    symlinkSync,
    writeFileSync
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const script = fileURLToPath(new URL("../scripts/gpu-procs.py", import.meta.url));
const base = mkdtempSync(join(tmpdir(), "yassm-gpuprocs-"));
let failures = 0;
let seq = 0;

function check(label, condition) {
    if (!condition) {
        failures += 1;
        console.error(`FAIL ${label}`);
    }
}

function write(path, text) {
    mkdirSync(dirname(path), { recursive: true });
    writeFileSync(path, text);
}

function writeStat(root, pid, starttime, comm = "worker") {
    // 20 fields after the closing comm parenthesis: field 22 (starttime) is
    // index 19 there.
    const fields = ["S", "1", "1", "1", "0", "-1", "0", "0", "0", "0", "0", "10", "20", "0", "0", "20", "0", "1", "0", String(starttime)];
    write(join(root, `proc/${pid}/stat`), `${pid} (${comm}) ${fields.join(" ")}\n`);
}

function makeRoot(options = {}) {
    const root = join(base, `case-${++seq}`);
    mkdirSync(root, { recursive: true });

    const cards = options.cards || [
        { n: 0, slot: "0000:03:00.0", vendor: "0x1002" },
        { n: 1, slot: "0000:04:00.0", vendor: "0x10de" }
    ];

    for (const card of cards) {
        const device = join(root, `sys/class/drm/card${card.n}/device`);
        write(join(device, "uevent"), `PCI_SLOT_NAME=${card.slot}\n`);
        write(join(device, "vendor"), `${card.vendor}\n`);
        if (card.runtimeStatus) {
            write(join(device, "power/runtime_status"), `${card.runtimeStatus}\n`);
        }
    }

    const marker = join(root, "nvidia-marker");
    const queryFile = join(root, "nvidia-query");
    const pmonFile = join(root, "nvidia-pmon");
    write(queryFile, options.query ?? "0, 00000000:04:00.0\n");
    write(pmonFile, options.pmon ?? "# gpu pid sm fb command\n0 4321 24.5 128 chrome\n");

    const bin = join(root, "bin");
    write(
        join(bin, "nvidia-smi"),
        `#!/bin/sh
printf '%s\\n' "$*" >> "${marker}"
if [ -n "\${FAKE_NVIDIA_UNLINK:-}" ]; then
    rm -f -- "\${FAKE_NVIDIA_UNLINK}"
fi
is_query=0
for arg do
    if [ "$arg" = "--query-gpu=index,pci.bus_id" ]; then
        is_query=1
    fi
done
if [ "$is_query" = 1 ]; then
    cat "${queryFile}"
else
    cat "${pmonFile}"
fi
`
    );
    chmodSync(join(bin, "nvidia-smi"), 0o755);

    if (options.amdClient !== false) {
        const slot = options.amdSlot || "0000:03:00.0";
        write(join(root, "proc/1234/comm"), "firefox\n");
        mkdirSync(join(root, "proc/1234/fd"), { recursive: true });
        symlinkSync("/dev/dri/renderD128", join(root, "proc/1234/fd/5"));
        write(
            join(root, "proc/1234/fdinfo/5"),
            `drm-client-id: 7
drm-pdev: ${slot}
drm-resident-vram: 12 KiB
drm-cycles-gfx: 500
drm-total-cycles-gfx: 1000
`
        );
        writeStat(root, 1234, "11111", "firefox");
    }

    return root;
}

function run(root, gate, extraEnv = {}) {
    const args = ["-I", script, "1000", "10"];

    if (gate !== undefined) {
        args.push(typeof gate === "string" ? gate : JSON.stringify(gate));
    }

    return spawnSync("/usr/bin/python3", args, {
        encoding: "utf8",
        timeout: 10000,
        env: Object.assign(
            {},
            process.env,
            {
                YASSM_SYSFS_ROOT: root,
                YASSM_PROC_ROOT: join(root, "proc"),
                XDG_STATE_HOME: join(root, "state"),
                PATH: join(root, "bin") + ":" + process.env.PATH
            },
            extraEnv
        )
    });
}

function gatePath(root, n) {
    return join(root, `sys/class/drm/card${n}/device`);
}

function allowed(root, cards, at = Date.now()) {
    const gate = {};

    for (const n of cards) {
        gate[gatePath(root, n)] = { a: 1, at: at };
    }

    return gate;
}

function markerLines(root) {
    const path = join(root, "nvidia-marker");

    if (!existsSync(path)) {
        return [];
    }

    return readFileSync(path, "utf8").trim().split("\n").filter(Boolean);
}

function isEmptyResult(data) {
    const slots = data.slots || {};

    return Object.values(slots).every((rows) => !Array.isArray(rows) || rows.length === 0);
}

function statePath(root) {
    return join(root, "state/yassm/gpu-procs-state.json");
}

function monotonicNow() {
    return Number(
        spawnSync("/usr/bin/python3", ["-I", "-c", "import time; print(time.monotonic())"], {
            encoding: "utf8"
        }).stdout.trim()
    );
}

function backdateState(root, seconds) {
    const state = JSON.parse(readFileSync(statePath(root), "utf8"));
    const stamp = monotonicNow() - seconds;

    state.at = stamp;
    for (const slot of Object.keys(state.slots || {})) {
        state.slots[slot] = stamp;
    }
    write(statePath(root), JSON.stringify(state));
}

function makeStateRoot(badState) {
    const root = makeRoot();

    write(statePath(root), badState);

    return root;
}

try {
    // The default sysfs root is "/", never the process cwd: a fake tree in the
    // working directory must not be discovered when YASSM_SYSFS_ROOT is unset.
    {
        const cwd = join(base, `cwd-${++seq}`);
        write(join(cwd, "sys/class/drm/card7/device/uevent"), "PCI_SLOT_NAME=0000:aa:00.0\n");
        write(join(cwd, "sys/class/drm/card7/device/vendor"), "0x1002\n");
        const env = Object.assign({}, process.env, { XDG_STATE_HOME: join(cwd, "state") });
        delete env.YASSM_SYSFS_ROOT;
        delete env.YASSM_PROC_ROOT;
        const result = spawnSync("/usr/bin/python3", ["-I", script, "1000", "10"], {
            cwd,
            encoding: "utf8",
            timeout: 10000,
            env
        });
        check("production sysfs root run exits 0", result.status === 0);
        let data = null;

        try {
            data = JSON.parse(result.stdout);
        } catch {
            data = null;
        }

        check("production sysfs root run prints valid JSON", data !== null);
        check(
            "default sysfs root does not read a fake tree relative to cwd",
            data !== null
                && !("0000:aa:00.0" in (data.slots || {}))
                && !("0000:aa:00.0" in (data.held || {}))
        );
    }

    // A missing, non-object or malformed gate fails closed: nothing is read and
    // no card is reported asleep.
    for (const gate of [undefined, "[]", "\"text\"", "null", "{not json", "123"]) {
        const root = makeRoot();
        const result = run(root, gate);

        check(`no-valid-gate (${String(gate)}) exits 0`, result.status === 0);
        let data = null;

        try {
            data = JSON.parse(result.stdout);
        } catch {
            data = null;
        }

        check(`no-valid-gate (${String(gate)}) prints JSON`, data !== null);
        check(`no-valid-gate (${String(gate)}) does not call nvidia-smi`, markerLines(root).length === 0);
        check(`no-valid-gate (${String(gate)}) has no rows`, data !== null && isEmptyResult(data));
        check(
            `no-valid-gate (${String(gate)}) holds every card as cooldown`,
            data !== null
                && data.held
                && data.held["0000:03:00.0"] === "cooldown"
                && data.held["0000:04:00.0"] === "cooldown"
        );
    }

    // A gate key with NUL or a lone surrogate makes os.path.realpath raise:
    // the gate is treated as invalid and every card held as cooldown.
    for (const [label, suffix] of [["NUL", "\u0000"], ["lone surrogate", "\ud800"]]) {
        const root = makeRoot();
        const gate = JSON.stringify({ [gatePath(root, 0) + suffix]: { a: 1, at: Date.now() } });
        const result = run(root, gate);

        check(`gate key with ${label} exits 0`, result.status === 0);
        let data = null;

        try {
            data = JSON.parse(result.stdout);
        } catch {
            data = null;
        }

        check(`gate key with ${label} prints valid JSON`, data !== null);
        check(`gate key with ${label} does not call nvidia-smi`, markerLines(root).length === 0);
        check(
            `gate key with ${label} holds every card as cooldown`,
            data !== null
                && data.held
                && data.held["0000:03:00.0"] === "cooldown"
                && data.held["0000:04:00.0"] === "cooldown"
        );
    }

    // An allowed gate reads both the DRM client and the NVIDIA card, calls
    // nvidia-smi once per subcommand, and keeps both cards out of held.
    {
        const root = makeRoot();
        const result = run(root, allowed(root, [0, 1]));

        check("allowed gate exits 0", result.status === 0);
        const data = JSON.parse(result.stdout);
        const drmRows = data.slots["0000:03:00.0"] || [];
        const nvidiaRows = data.slots["0000:04:00.0"] || [];
        const calls = markerLines(root);

        check("allowed gate returns the DRM client row", drmRows.some((row) => row.name === "firefox" && row.memKb === 12));
        check(
            "allowed gate returns the NVIDIA pmon row",
            nvidiaRows.some((row) => row.name === "chrome" && row.util === 24.5 && row.memKb === 128 * 1024)
        );
        check(
            "allowed gate calls nvidia-smi once for the query and once for pmon",
            calls.filter((line) => line === "-i 0000:04:00.0 --query-gpu=index,pci.bus_id --format=csv,noheader,nounits").length === 1
                && calls.filter((line) => line === "pmon -i 0 -c 1 -s um").length === 1
                && calls.length === 2
        );
        check(
            "allowed cards never appear in held",
            !("0000:03:00.0" in (data.held || {})) && !("0000:04:00.0" in (data.held || {}))
        );

        const state = JSON.parse(readFileSync(statePath(root), "utf8"));
        check(
            "state written with a gate has only at, clients and slots",
            JSON.stringify(Object.keys(state).sort()) === '["at","clients","slots"]'
        );
        check("state written with a gate never carries nvidia_at", !("nvidia_at" in state));

        // An old state file carrying nvidia_at is read without trusting it and
        // rewritten without the legacy key.
        write(
            statePath(root),
            JSON.stringify({ at: state.at, clients: state.clients, nvidia_at: { old: 1 }, junk: true })
        );
        const second = run(root, allowed(root, [0, 1]));
        check("rewriting a legacy state exits 0", second.status === 0);
        const rewritten = JSON.parse(readFileSync(statePath(root), "utf8"));
        check(
            "legacy nvidia_at is stripped on rewrite",
            JSON.stringify(Object.keys(rewritten).sort()) === '["at","clients","slots"]'
                && !("nvidia_at" in rewritten)
        );
    }

    // nvidia-smi must run before the DRM scan: the fake removes the DRM
    // fdinfo symlink so a DRM scan afterwards cannot see the client.
    {
        const root = makeRoot();
        const link = join(root, "proc/1234/fd/5");
        const result = run(root, allowed(root, [0, 1]), { FAKE_NVIDIA_UNLINK: link });

        check("order fixture exits 0", result.status === 0);
        const data = JSON.parse(result.stdout);
        check("nvidia-smi ran before the DRM scan", markerLines(root).length === 2 && !(data.slots["0000:03:00.0"] || []).length);
        check(
            "NVIDIA row still arrives after the early nvidia-smi call",
            (data.slots["0000:04:00.0"] || []).some((row) => row.name === "chrome")
        );
    }

    // Stale, future or non-numeric gate stamps are not queryable.
    const staleCases = [
        ["too old", Date.now() - 2000],
        ["in the future", Date.now() + 2000],
        ["a string", "1234567890"],
        ["null", null],
        ["a boolean", true]
    ];

    for (const [label, at] of staleCases) {
        const root = makeRoot();
        const gate = { [gatePath(root, 0)]: { a: 1, at: at } };
        const result = run(root, gate);

        check(`gate at ${label} exits 0`, result.status === 0);
        const data = JSON.parse(result.stdout);
        check(`gate at ${label} does not call nvidia-smi`, markerLines(root).length === 0);
        check(`gate at ${label} has no rows`, isEmptyResult(data));
        check(
            `gate at ${label} holds the card as cooldown`,
            data.held && data.held["0000:03:00.0"] === "cooldown"
        );
    }

    // An asleep gate: no rows, no scan at all (a FIFO in fdinfo would block a
    // scan), and the card is held as asleep.
    {
        const root = makeRoot();
        mkdirSync(join(root, "proc/9999/fd"), { recursive: true });
        symlinkSync("/dev/dri/renderD128", join(root, "proc/9999/fd/5"));
        mkdirSync(join(root, "proc/9999/fdinfo"), { recursive: true });
        spawnSync("mkfifo", [join(root, "proc/9999/fdinfo/5")]);
        const gate = {
            [gatePath(root, 0)]: { s: 1 },
            [gatePath(root, 1)]: { s: 1 }
        };
        const result = run(root, gate);

        check("asleep gate exits 0 without scanning", result.status === 0);
        const data = JSON.parse(result.stdout);
        check("asleep gate has no rows", isEmptyResult(data));
        check("asleep gate does not call nvidia-smi", markerLines(root).length === 0);
        check(
            "asleep cards are held as asleep",
            data.held
                && data.held["0000:03:00.0"] === "asleep"
                && data.held["0000:04:00.0"] === "asleep"
        );
    }

    // Two NVIDIA cards: pmon rows for the cooldown card are dropped.
    {
        const root = makeRoot({
            cards: [
                { n: 0, slot: "0000:04:00.0", vendor: "0x10de" },
                { n: 1, slot: "0000:05:00.0", vendor: "0x10de" }
            ],
            query: "0, 00000000:04:00.0\n1, 00000000:05:00.0\n",
            pmon: "# gpu pid sm fb command\n0 4321 24.5 128 chrome\n1 4322 50.0 256 game\n",
            amdClient: false
        });
        const result = run(root, allowed(root, [0]));

        check("two-NVIDIA fixture exits 0", result.status === 0);
        const data = JSON.parse(result.stdout);
        check(
            "allowed NVIDIA card keeps its pmon row",
            (data.slots["0000:04:00.0"] || []).some((row) => row.name === "chrome")
        );
        check(
            "cooldown NVIDIA card pmon rows are dropped",
            !(data.slots["0000:05:00.0"] || []).length
                && !Object.values(data.slots || {}).flat().some((row) => row.name === "game")
        );
        check("cooldown NVIDIA card is held as cooldown", data.held && data.held["0000:05:00.0"] === "cooldown");
        check("allowed NVIDIA card is not held", data.held && !("0000:04:00.0" in data.held));

        const calls = markerLines(root);
        const queryArgs = calls.find((line) => line.includes("--query-gpu=index,pci.bus_id"));
        const pmonArgs = calls.find((line) => line.startsWith("pmon "));
        check(
            "two-NVIDIA run makes exactly the two expected nvidia-smi invocations",
            calls.length === 2
                && queryArgs === "-i 0000:04:00.0 --query-gpu=index,pci.bus_id --format=csv,noheader,nounits"
                && pmonArgs === "pmon -i 0 -c 1 -s um"
        );
        check(
            "the disallowed NVIDIA card is never queried",
            queryArgs !== undefined
                && pmonArgs !== undefined
                && !calls.some((line) => line.includes("0000:05:00.0"))
                && pmonArgs.split(" ")[2] === "0"
        );
    }

    // A gate key spelled through a symlinked sysfs root still matches the card.
    {
        const root = makeRoot();
        const alias = join(base, `alias-${++seq}`);
        symlinkSync(root, alias, "dir");
        const gate = {
            [gatePath(root, 0)]: { a: 1, at: Date.now() },
            [gatePath(root, 1)]: { a: 1, at: Date.now() }
        };
        const result = run(root, gate, { YASSM_SYSFS_ROOT: alias });

        check("symlinked sysfs root gate exits 0", result.status === 0);
        const data = JSON.parse(result.stdout);
        check(
            "symlinked sysfs root gate matches the card",
            (data.slots["0000:03:00.0"] || []).some((row) => row.name === "firefox")
                && (data.slots["0000:04:00.0"] || []).some((row) => row.name === "chrome")
        );
        check("symlinked sysfs root gate returns no held cards", Object.keys(data.held || {}).length === 0);
    }

    // Corrupt state files are rejected, never crash the collector, and are
    // rewritten with valid state.
    const badStates = [
        ["NaN", '{"at":1,"clients":{"x":{"gfx":{"busy":NaN,"total":null,"capacity":1}}}}'],
        ["Infinity", '{"at":1,"clients":{"x":{"gfx":{"busy":Infinity,"total":null,"capacity":1}}}}'],
        ["NaN at", '{"at":NaN,"clients":{}}'],
        ["a huge capacity", '{"at":1,"clients":{"x":{"gfx":{"busy":1,"total":null,"capacity":' + "1" + "0".repeat(400) + "}}}}"],
        ["deep nesting", '{"clients":' + "[".repeat(100000) + "]".repeat(100000) + "}"]
    ];

    for (const [label, bad] of badStates) {
        const root = makeStateRoot(bad);
        const result = run(root, allowed(root, [0]));

        check(`state with ${label} exits 0`, result.status === 0);
        let stdout = null;
        let rewritten = null;

        try {
            stdout = JSON.parse(result.stdout);
        } catch {
            stdout = null;
        }

        try {
            rewritten = JSON.parse(readFileSync(statePath(root), "utf8"));
        } catch {
            rewritten = null;
        }

        check(`state with ${label} returns valid JSON`, stdout !== null && stdout.held !== undefined);
        check(`state with ${label} is rewritten`, rewritten !== null && statSync(statePath(root)).isFile());
        check(
            `state with ${label} has only at, clients and slots`,
            rewritten !== null && JSON.stringify(Object.keys(rewritten).sort()) === '["at","clients","slots"]'
        );
        check(
            `state with ${label} is repaired with the DRM baseline`,
            rewritten !== null
                && rewritten.clients
                && rewritten.clients["0000:03:00.0:7"]
                && rewritten.clients["0000:03:00.0:7"].gfx.busy === 500
        );
    }

    // A state file owned by someone else is refused and replaced.
    {
        const root = makeStateRoot('{"at":1,"clients":{}}');
        let foreign = false;

        try {
            chownSync(statePath(root), 65534, -1);
            foreign = true;
        } catch {
            foreign = false;
        }

        if (foreign) {
            const result = run(root, allowed(root, [0]));

            check("foreign-owned state exits 0", result.status === 0);
            check(
                "foreign-owned state is replaced by a file owned by the user",
                statSync(statePath(root)).uid === process.getuid()
            );
            const rewritten = JSON.parse(readFileSync(statePath(root), "utf8"));
            check(
                "foreign-owned state is rewritten valid",
                JSON.stringify(Object.keys(rewritten).sort()) === '["at","clients","slots"]'
            );
        }
    }

    // A non-regular state path (directory, FIFO, symlink) is refused and
    // replaced by a regular state file.
    {
        const root = makeRoot();
        mkdirSync(statePath(root), { recursive: true });
        const result = run(root, allowed(root, [0]));

        check("directory state path exits 0", result.status === 0);
        check("directory state path is replaced by a regular file", lstatSync(statePath(root)).isFile());
        const rewritten = JSON.parse(readFileSync(statePath(root), "utf8"));
        check(
            "directory state path is rewritten valid",
            JSON.stringify(Object.keys(rewritten).sort()) === '["at","clients","slots"]'
        );
    }

    {
        const root = makeRoot();
        mkdirSync(dirname(statePath(root)), { recursive: true });
        spawnSync("mkfifo", [statePath(root)]);
        const result = run(root, allowed(root, [0]));

        check("FIFO state path exits 0 without blocking", result.status === 0);
        check("FIFO state path is replaced by a regular file", lstatSync(statePath(root)).isFile());
    }

    {
        const root = makeRoot();
        const outside = join(root, "outside.json");
        write(outside, "outside");
        mkdirSync(dirname(statePath(root)), { recursive: true });
        symlinkSync(outside, statePath(root));
        const result = run(root, allowed(root, [0]));

        check("symlink state path exits 0", result.status === 0);
        check("symlink state path is replaced by a regular file", lstatSync(statePath(root)).isFile());
        check("symlink target is left untouched", readFileSync(outside, "utf8") === "outside");
    }

    // A held tick leaves the state file byte-for-byte unchanged.
    {
        const root = makeRoot();
        const first = run(root, allowed(root, [0]));

        check("held-tick baseline exits 0", first.status === 0);
        const before = readFileSync(statePath(root), "utf8");
        const stateBefore = JSON.parse(before);
        const held = run(root, {
            [gatePath(root, 0)]: { s: 1 },
            [gatePath(root, 1)]: { s: 1 }
        });

        check("held tick exits 0", held.status === 0);
        const heldData = JSON.parse(held.stdout);

        check(
            "held tick reports cards asleep",
            heldData.held
                && heldData.held["0000:03:00.0"] === "asleep"
                && heldData.held["0000:04:00.0"] === "asleep"
        );
        const after = readFileSync(statePath(root), "utf8");
        const stateAfter = JSON.parse(after);

        check("held tick leaves the state file unchanged", after === before);
        check(
            "held tick keeps the same clients and slots",
            JSON.stringify(stateAfter.clients) === JSON.stringify(stateBefore.clients)
                && JSON.stringify(stateAfter.slots) === JSON.stringify(stateBefore.slots)
        );
    }

    // The baseline survives the gate cooldown: after a held tick, an allowed
    // tick 8 s later still differences the advanced counters.
    {
        const root = makeRoot();
        const first = run(root, allowed(root, [0]));

        check("cooldown baseline first tick exits 0", first.status === 0);
        check(
            "cooldown baseline held tick exits 0",
            run(root, {
                [gatePath(root, 0)]: { s: 1 },
                [gatePath(root, 1)]: { s: 1 }
            }).status === 0
        );
        backdateState(root, 8);
        write(
            join(root, "proc/1234/fdinfo/5"),
            "drm-client-id: 7\ndrm-pdev: 0000:03:00.0\ndrm-resident-vram: 12 KiB\n"
                + "drm-cycles-gfx: 600\ndrm-total-cycles-gfx: 2000\n"
        );
        const result = run(root, allowed(root, [0]));

        check("post-cooldown allowed tick exits 0", result.status === 0);
        const data = JSON.parse(result.stdout);
        const row = (data.slots["0000:03:00.0"] || []).find((entry) => entry.name === "firefox");

        check(
            "baseline across the cooldown yields non-zero utilization",
            row !== undefined && row.util > 0
        );
    }

    // A legacy state without slots still loads and uses its "at" timestamp.
    {
        const root = makeRoot();
        const stamp = monotonicNow() - 8;

        write(
            statePath(root),
            JSON.stringify({
                at: stamp,
                clients: { "0000:03:00.0:7": { gfx: { busy: 500, total: 1000, capacity: 1 } } }
            })
        );
        write(
            join(root, "proc/1234/fdinfo/5"),
            "drm-client-id: 7\ndrm-pdev: 0000:03:00.0\ndrm-resident-vram: 12 KiB\n"
                + "drm-cycles-gfx: 600\ndrm-total-cycles-gfx: 2000\n"
        );
        const result = run(root, allowed(root, [0]));

        check("legacy state without slots exits 0", result.status === 0);
        const data = JSON.parse(result.stdout);
        const row = (data.slots["0000:03:00.0"] || []).find((entry) => entry.name === "firefox");

        check(
            "legacy state without slots still provides a baseline",
            row !== undefined && row.util > 0
        );
        const rewritten = JSON.parse(readFileSync(statePath(root), "utf8"));

        check(
            "legacy state is rewritten with slots",
            rewritten.slots && typeof rewritten.slots["0000:03:00.0"] === "number"
        );
    }

    // An empty comm is reported as "pid <pid>", never crashing the collector.
    {
        const root = makeRoot();

        write(join(root, "proc/1234/comm"), "");
        const result = run(root, allowed(root, [0]));

        check("empty comm fixture exits 0", result.status === 0);
        const data = JSON.parse(result.stdout);
        const rows = data.slots["0000:03:00.0"] || [];

        check(
            "an empty comm becomes pid <pid>",
            rows.some((row) => row.name === "pid 1234") && !rows.some((row) => row.name === "")
        );
    }

    // Every row carries starttimes for every pid in its pids list; a missing
    // stat yields an empty string.
    {
        const root = makeRoot();
        write(join(root, "proc/5555/comm"), "firefox\n");
        mkdirSync(join(root, "proc/5555/fd"), { recursive: true });
        symlinkSync("/dev/dri/renderD128", join(root, "proc/5555/fd/6"));
        write(
            join(root, "proc/5555/fdinfo/6"),
            `drm-client-id: 8
drm-pdev: 0000:03:00.0
drm-resident-vram: 12 KiB
drm-cycles-gfx: 100
drm-total-cycles-gfx: 1000
`
        );
        const result = run(root, allowed(root, [0, 1]));

        check("starttimes fixture exits 0", result.status === 0);
        const data = JSON.parse(result.stdout);
        const drmRow = (data.slots["0000:03:00.0"] || []).find((row) => row.name === "firefox");
        const nvidiaRow = (data.slots["0000:04:00.0"] || []).find((row) => row.name === "chrome");

        check(
            "DRM row lists every pid of the group",
            drmRow !== undefined
                && JSON.stringify(drmRow.pids) === "[1234,5555]"
        );
        check(
            "DRM row carries the start time of each pid and empty for a missing stat",
            drmRow !== undefined
                && drmRow.starttimes
                && drmRow.starttimes["1234"] === "11111"
                && drmRow.starttimes["5555"] === ""
        );
        check(
            "NVIDIA row carries an empty start time when its stat is missing",
            nvidiaRow !== undefined
                && nvidiaRow.starttimes
                && nvidiaRow.starttimes["4321"] === ""
        );

        const rows = Object.values(data.slots || {}).flat();

        check(
            "every row has starttimes matching its pids",
            rows.length > 0
                && rows.every(
                    (row) =>
                        row.starttimes
                        && typeof row.starttimes === "object"
                        && JSON.stringify(Object.keys(row.starttimes).sort()) === JSON.stringify(row.pids.map(String).sort())
                        && Object.values(row.starttimes).every((value) => typeof value === "string" && /^[0-9]*$/.test(value))
                )
        );
    }

    // A malformed gate key fails the whole gate closed, even alongside valid
    // entries: no card is queryable and nvidia-smi is never called.
    for (const [label, suffix] of [["NUL", "\u0000"], ["lone surrogate", "\ud800"]]) {
        const root = makeRoot();
        const now = Date.now();
        const gate = {
            [gatePath(root, 0) + suffix]: { a: 1, at: now },
            [gatePath(root, 0)]: { a: 1, at: now },
            [gatePath(root, 1)]: { a: 1, at: now }
        };
        const result = run(root, gate);

        check(`mixed gate key with ${label} exits 0`, result.status === 0);
        let data = null;

        try {
            data = JSON.parse(result.stdout);
        } catch {
            data = null;
        }

        check(`mixed gate key with ${label} prints valid JSON`, data !== null);
        check(`mixed gate key with ${label} does not call nvidia-smi`, markerLines(root).length === 0);
        check(`mixed gate key with ${label} has no rows`, data !== null && isEmptyResult(data));
        check(
            `mixed gate key with ${label} holds every card as cooldown`,
            data !== null
                && data.held
                && data.held["0000:03:00.0"] === "cooldown"
                && data.held["0000:04:00.0"] === "cooldown"
        );
    }

    // Raw non-UTF-8 bytes from nvidia-smi must not crash either subprocess.
    for (const [label, file] of [["query", "nvidia-query"], ["pmon", "nvidia-pmon"]]) {
        const root = makeRoot();

        writeFileSync(join(root, file), Buffer.from([0xff, 0xfe, 0x0a]));
        const result = run(root, allowed(root, [0, 1]));

        check(`non-UTF-8 nvidia-smi ${label} exits 0`, result.status === 0);
        let data = null;

        try {
            data = JSON.parse(result.stdout);
        } catch {
            data = null;
        }

        check(`non-UTF-8 nvidia-smi ${label} prints valid JSON`, data !== null);
        check(`non-UTF-8 nvidia-smi ${label} has no traceback`, !result.stderr.includes("Traceback"));
        check(
            `non-UTF-8 nvidia-smi ${label} has no NVIDIA rows`,
            data !== null && !(data.slots["0000:04:00.0"] || []).length
        );
        check(
            `non-UTF-8 nvidia-smi ${label} still collects the DRM card`,
            data !== null && (data.slots["0000:03:00.0"] || []).some((row) => row.name === "firefox")
        );
    }

    // NaN and Infinity in pmon numbers become zero, and finite out-of-range
    // values are clamped, so the output stays valid JSON with sane numbers.
    const pmonCases = [
        ["fb=NaN", "# gpu pid sm fb command\n0 4321 24.5 NaN chrome\n", 24.5, 0],
        ["fb=inf", "# gpu pid sm fb command\n0 4321 24.5 inf chrome\n", 24.5, 0],
        ["sm=-inf", "# gpu pid sm fb command\n0 4321 -inf 128 chrome\n", 0, 128 * 1024],
        [
            "out-of-range",
            "# gpu pid sm fb command\n0 4321 250 99999999999999999999 chrome\n",
            100,
            1024 * 1024 * 1024
        ]
    ];

    for (const [label, pmon, expectedUtil, expectedMemKb] of pmonCases) {
        const root = makeRoot({ pmon, amdClient: false });
        const result = run(root, allowed(root, [1]));

        check(`pmon with ${label} exits 0`, result.status === 0);
        let data = null;

        try {
            data = JSON.parse(result.stdout);
        } catch {
            data = null;
        }

        const rows = data !== null ? data.slots["0000:04:00.0"] || [] : [];
        const row = rows.find((entry) => entry.name === "chrome");

        check(`pmon with ${label} prints valid JSON`, data !== null);
        check(`pmon with ${label} has no traceback`, !result.stderr.includes("Traceback"));
        check(
            `pmon with ${label} yields finite clamped numbers`,
            row !== undefined
                && row.util === expectedUtil
                && row.memKb === expectedMemKb
                && Number.isFinite(row.util)
                && Number.isFinite(row.memKb)
        );
    }

    // Huge integers in live fdinfo are clamped instead of overflowing memKb.
    {
        const root = makeRoot();
        const huge = "9".repeat(400);

        write(
            join(root, "proc/1234/fdinfo/5"),
            `drm-client-id: 7
drm-pdev: 0000:03:00.0
drm-resident-vram: ${huge} KiB
drm-cycles-gfx: ${huge}
drm-total-cycles-gfx: ${huge}
`
        );
        const result = run(root, allowed(root, [0]));

        check("huge fdinfo integers exit 0", result.status === 0);
        let data = null;

        try {
            data = JSON.parse(result.stdout);
        } catch {
            data = null;
        }

        const rows = data !== null ? data.slots["0000:03:00.0"] || [] : [];
        const row = rows.find((entry) => entry.name === "firefox");

        check("huge fdinfo integers print valid JSON", data !== null);
        check("huge fdinfo integers have no traceback", !result.stderr.includes("Traceback"));
        check(
            "huge fdinfo integers are clamped to sane numbers",
            row !== undefined
                && Number.isFinite(row.memKb)
                && row.memKb >= 0
                && row.memKb <= 1024 * 1024 * 1024
                && row.util >= 0
                && row.util <= 100
        );
        const state = JSON.parse(readFileSync(statePath(root), "utf8"));
        const baseline = state.clients["0000:03:00.0:7"];

        check(
            "huge fdinfo integers are clamped in the state baseline",
            baseline !== undefined
                && baseline.gfx.busy <= 2 ** 63 - 1
                && baseline.gfx.total <= 2 ** 63 - 1
        );
    }

    // A comm with a leading newline and trailing CR is flattened, not trimmed.
    {
        const root = makeRoot();

        write(join(root, "proc/1234/comm"), "\nweird\r");
        const result = run(root, allowed(root, [0]));

        check("untrimmed comm fixture exits 0", result.status === 0);
        const data = JSON.parse(result.stdout);
        const rows = data.slots["0000:03:00.0"] || [];

        check(
            "a comm is flattened without trimming",
            rows.some((row) => row.name === " weird ")
        );
    }
} finally {
    rmSync(base, { recursive: true, force: true });
}

if (failures > 0) {
    process.exit(1);
}

console.log("gpu process tests pass");
