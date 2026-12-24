// Real-script checks from the 2.5 audit: v4 process snapshot with rssKb,
// systemd unknown counts, bounded alert-log rotation and stream sanitizers.
import { spawn, spawnSync } from "node:child_process";
import {
    chmodSync,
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

const base = mkdtempSync(join(tmpdir(), "yassm-scripts-audit-"));
const procSnapshot = fileURLToPath(new URL("../scripts/proc-snapshot.sh", import.meta.url));
const systemdStats = fileURLToPath(new URL("../scripts/systemd-stats.sh", import.meta.url));
const alertsLog = fileURLToPath(new URL("../scripts/alerts-log.sh", import.meta.url));
const alertsView = fileURLToPath(new URL("../scripts/alerts-view.sh", import.meta.url));
const diskIo = fileURLToPath(new URL("../scripts/disk-io.sh", import.meta.url));
const checkSh = fileURLToPath(new URL("../check.sh", import.meta.url));
const workflow = fileURLToPath(new URL("../.github/workflows/check.yml", import.meta.url));
const diskIoSource = readFileSync(diskIo, "utf8");
let failures = 0;
let seq = 0;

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

function octalEscapes(bytes) {
    return Array.from(bytes)
        .map((byte) => `\\${byte.toString(8).padStart(3, "0")}`)
        .join("");
}

function newRoot(name) {
    const root = join(base, `${name}-${++seq}`);
    mkdirSync(root, { recursive: true });
    return root;
}

function fakeGetconf(root, output, status) {
    const script = join(root, "bin/getconf");

    write(script, `#!/bin/sh\nprintf '%s\\n' '${output}'\nexit ${status}\n`);
    chmodSync(script, 0o755);
    return join(root, "bin");
}

function snapshotWithPageSize(pageSizeText, status) {
    const root = newRoot("snapshot");
    const procRoot = join(root, "proc");

    mkdirSync(join(procRoot, "4242"), { recursive: true });
    write(
        join(procRoot, "4242/stat"),
        "4242 (my\tname\nwith (parens) spaces) S 1 1 1 0 -1 0 0 0 0 0 10 20 0 0 20 0 3 0 123456 4096 17\n"
    );

    const bin = fakeGetconf(root, pageSizeText, status);
    const result = spawnSync("/usr/bin/bash", [procSnapshot], {
        encoding: "utf8",
        env: Object.assign({}, process.env, {
            YASSM_PROC_ROOT: procRoot,
            PATH: bin + ":" + process.env.PATH
        })
    });

    return { result, root };
}

try {
    // v4 process snapshot: marker, 8 fields, rssKb from the page size and a
    // comm with tab, newline, spaces and parentheses flattened.
    {
        const { result } = snapshotWithPageSize("16384", 0);
        check("v4 snapshot exits 0", result.status === 0);
        const lines = result.stdout.trimEnd().split("\n");
        check("v4 snapshot starts with the v4 marker", lines[0] === "--proc-snapshot-v4--");
        check("v4 snapshot prints one row", lines.length === 2);
        const row = (lines[1] || "").split("\t");
        check("v4 row has 8 fields", row.length === 8);
        check(
            "v4 row fields are pid, uid, ppid, threads, ticks, starttime, rssKb, comm",
            row[0] === "4242"
                && /^[0-9]+$/.test(row[1] || "")
                && row[2] === "1"
                && row[3] === "3"
                && row[4] === "30"
                && row[5] === "123456"
                && row[6] === "272"
        );
        check("comm is flattened with spaces, parentheses kept", row[7] === "my name with (parens) spaces");
    }

    {
        const { result } = snapshotWithPageSize("", 1);
        check("v4 snapshot fallback page size exits 0", result.status === 0);
        const row = (result.stdout.trimEnd().split("\n")[1] || "").split("\t");
        check("missing getconf falls back to 4096-byte pages", row[6] === "68");
    }

    // An empty comm (prctl(PR_SET_NAME, "")) is valid and reported as pid <pid>.
    {
        const root = newRoot("snapshot-empty-comm");
        const procRoot = join(root, "proc");

        mkdirSync(join(procRoot, "200"), { recursive: true });
        write(
            join(procRoot, "200/stat"),
            "200 () S 1 1 1 0 -1 0 0 0 0 0 10 20 0 0 20 0 3 0 123456 4096 17\n"
        );
        const bin = fakeGetconf(root, "4096", 0);
        const result = spawnSync("/usr/bin/bash", [procSnapshot], {
            encoding: "utf8",
            env: Object.assign({}, process.env, {
                YASSM_PROC_ROOT: procRoot,
                PATH: bin + ":" + process.env.PATH
            })
        });

        check("v4 snapshot accepts an empty comm", result.status === 0);
        const lines = result.stdout.trimEnd().split("\n");
        const row = (lines[1] || "").split("\t");

        check(
            "v4 snapshot reports an empty comm as pid <pid>",
            lines.length === 2 && row.length === 8 && row[0] === "200" && row[7] === "pid 200"
        );
    }

    // More stat rows than max_processes (8192) must fail the whole snapshot,
    // even when the owner list stayed empty (numeric entries appearing after
    // find, modelled here as symlinks that find does not follow).
    {
        const root = newRoot("snapshot-row-cap");
        const procRoot = join(root, "proc");
        const targets = join(root, "targets");
        const limit = 8192;

        mkdirSync(procRoot, { recursive: true });
        for (let pid = 1; pid <= limit + 1; pid += 1) {
            const target = join(targets, String(pid));

            mkdirSync(target, { recursive: true });
            write(
                join(target, "stat"),
                `${pid} (w${pid}) S 1 1 1 0 -1 0 0 0 0 0 10 20 0 0 20 0 3 0 123456 4096 17\n`
            );
            symlinkSync(target, join(procRoot, String(pid)), "dir");
        }

        const result = spawnSync("/usr/bin/bash", [procSnapshot], {
            encoding: "utf8",
            timeout: 20000,
            env: Object.assign({}, process.env, { YASSM_PROC_ROOT: procRoot })
        });

        check("v4 snapshot over the row cap exits non-zero", result.status !== 0);
        check("v4 snapshot over the row cap prints nothing", result.stdout === "");
    }

    // A comm with an embedded newline is read in full and flattened, not cut
    // at the first newline.
    {
        const root = newRoot("disk-io-comm");
        const helper = `import ctypes, time
libc = ctypes.CDLL("libc.so.6")
libc.prctl(15, ctypes.c_char_p(b"a\\nb"), 0, 0, 0)
time.sleep(30)
`;
        const child = spawn("/usr/bin/python3", ["-I", "-c", helper], { stdio: "ignore" });
        const waitCell = new Int32Array(new SharedArrayBuffer(4));
        let comm = "";
        const deadline = Date.now() + 5000;

        try {
            while (Date.now() < deadline) {
                try {
                    comm = readFileSync(`/proc/${child.pid}/comm`, "utf8");
                } catch {
                    comm = "";
                }
                if (comm === "a\nb\n") {
                    break;
                }
                Atomics.wait(waitCell, 0, 0, 10);
            }
            check("disk-io child has an embedded-newline comm", comm === "a\nb\n");
            const result = spawnSync("/usr/bin/bash", [diskIo], {
                encoding: "utf8",
                timeout: 10000,
                env: Object.assign({}, process.env, { PATH: "/usr/bin:/bin" })
            });
            check("disk-io embedded-newline comm exits 0", result.status === 0);
            const line = result.stdout.split("\n").find((item) => item.startsWith(`${child.pid}\t`)) || "";
            const fields = line.split("\t");

            check(
                "disk-io reads the whole comm and flattens its newline",
                fields.length === 6 && fields[0] === String(child.pid) && fields[1] === "a b"
            );
        } finally {
            child.kill("SIGKILL");
        }
    }

    // A missing or malformed disk-io stat line yields an empty start time,
    // never the zero sentinel.
    check(
        "disk-io falls back to an empty start time, never 0",
        diskIoSource.includes('starttime=""') && !diskIoSource.includes("starttime=0")
    );

    // Both ShellCheck version guards accept the real output and refuse a
    // spoofed header with a degraded engine or an older version.
    function guardBlock(path) {
        const source = readFileSync(path, "utf8");
        const begin = source.indexOf("# BEGIN shellcheck version guard");
        const endMarker = "# END shellcheck version guard";
        const end = source.indexOf(endMarker);

        if (begin < 0 || end < 0 || end <= begin) {
            return null;
        }

        return source
            .slice(begin, end + endMarker.length)
            .split("\n")
            .map((line) => line.replace(/^ {10}/, ""))
            .join("\n");
    }

    function runGuard(block, output) {
        const root = newRoot("guard");
        const bin = join(root, "bin");

        mkdirSync(bin, { recursive: true });
        write(join(bin, "shellcheck"), `#!/bin/sh\ncat <<'OUT'\n${output}OUT\n`);
        chmodSync(join(bin, "shellcheck"), 0o755);
        const script = join(root, "guard.sh");

        write(
            script,
            `#!/usr/bin/env bash\nset -euo pipefail\n${block}\n`
                + `shellcheck_problem=""\nshellcheck_version_problem\nprintf '%s' "\${shellcheck_problem}"\n`
        );

        return spawnSync("/usr/bin/bash", [script], {
            encoding: "utf8",
            env: Object.assign({}, process.env, { PATH: bin + ":" + process.env.PATH })
        });
    }

    const guardCases = [
        [
            "real output",
            "ShellCheck - shell script analysis tool\nversion: 0.11.0\nlicense: GNU General Public License, version 3\nwebsite: https://www.shellcheck.net\n",
            false
        ],
        [
            "header + engine: shuck",
            "ShellCheck - shell script analysis tool\nversion: 0.11.0\nengine: shuck\n",
            true
        ],
        [
            "header + another engine line",
            "ShellCheck - shell script analysis tool\nversion: 0.11.0\nengine: other\n",
            true
        ],
        [
            "header + compatibility mode",
            "ShellCheck - shell script analysis tool\nversion: 0.11.0\nShellCheck compatibility mode\n",
            true
        ],
        [
            "ShellCheck compatibility mode",
            "ShellCheck compatibility mode\nversion: 0.11.0\n",
            true
        ],
        [
            "version 0.10",
            "ShellCheck - shell script analysis tool\nversion: 0.10.0\nlicense: GNU General Public License, version 3\nwebsite: https://www.shellcheck.net\n",
            true
        ]
    ];

    for (const [label, path] of [["check.sh", checkSh], ["workflow", workflow]]) {
        const block = guardBlock(path);

        check(`shellcheck version guard block found in ${label}`, block !== null);

        if (block === null) {
            continue;
        }

        for (const [caseLabel, output, rejected] of guardCases) {
            const result = runGuard(block, output);

            check(
                `${label} guard ${rejected ? "refuses" : "accepts"} ${caseLabel}`,
                result.status === 0 && (result.stdout !== "") === rejected
            );
        }
    }

    // systemd-stats: a failing systemctl is -1 (unknown), a successful empty
    // listing is real zeroes, and no systemctl means no line at all.
    {
        const root = newRoot("systemd");
        const bin = join(root, "bin");
        const modeFile = join(root, "mode");
        const systemOut = join(root, "system.out");
        const userOut = join(root, "user.out");

        write(
            systemOut,
            "alpha.service loaded active running Alpha\n"
                + "beta.service loaded active exited Beta\n"
                + "gamma.service loaded inactive dead Gamma\n"
                + "one.timer loaded active running One\n"
                + "two.timer loaded active waiting Two\n"
        );
        write(userOut, "user.service loaded active running User\nidle.timer loaded inactive dead Idle\n");
        write(
            join(bin, "systemctl"),
            `#!/bin/sh
mode=$(cat "${modeFile}")
case "$mode" in
  fail) exit 1 ;;
  empty) exit 0 ;;
esac
case " $* " in
  *" --user "*) cat "${userOut}" ;;
  *) cat "${systemOut}" ;;
esac
`
        );
        chmodSync(join(bin, "systemctl"), 0o755);

        function runSystemd(mode) {
            write(modeFile, mode);

            return spawnSync("/usr/bin/bash", [systemdStats], {
                encoding: "utf8",
                env: Object.assign({}, process.env, { PATH: bin + ":" + process.env.PATH })
            });
        }

        write(modeFile, "success");
        let result = runSystemd("success");
        check("systemd-stats success exits 0", result.status === 0);
        let lines = result.stdout.trimEnd().split("\n");
        check(
            "systemd-stats counts active/running services and timers",
            lines.length === 2
                && lines[0] === "system\t2\t1\t2\t1"
                && lines[1] === "user\t1\t1\t0\t0"
        );

        result = runSystemd("empty");
        check("systemd-stats empty success exits 0", result.status === 0);
        lines = result.stdout.trimEnd().split("\n");
        check(
            "an empty successful listing is zero, not unknown",
            lines.length === 2
                && lines[0] === "system\t0\t0\t0\t0"
                && lines[1] === "user\t0\t0\t0\t0"
        );

        result = runSystemd("fail");
        check("systemd-stats failure exits 0", result.status === 0);
        lines = result.stdout.trimEnd().split("\n");
        check(
            "a failing systemctl prints -1 for both scopes",
            lines.length === 2
                && lines[0] === "system\t-1\t-1\t-1\t-1"
                && lines[1] === "user\t-1\t-1\t-1\t-1"
        );

        const emptyBin = join(root, "empty-bin");
        mkdirSync(emptyBin, { recursive: true });
        result = spawnSync("/usr/bin/bash", [systemdStats], {
            encoding: "utf8",
            env: Object.assign({}, process.env, { PATH: emptyBin })
        });
        check("systemd-stats without systemctl exits 0 silently", result.status === 0 && result.stdout === "");
    }

    // updates.sh bounds its whole run under the external timeout and still
    // prints every ecosystem as -1 (unknown) when the budget runs out.
    {
        const root = newRoot("updates");
        const bin = join(root, "bin");
        const updates = fileURLToPath(new URL("../scripts/updates.sh", import.meta.url));
        write(join(bin, "checkupdates"), "#!/bin/sh\ntrap '' TERM\nexec sleep 30\n");
        write(join(bin, "flatpak"), "#!/bin/sh\nexit 0\n");
        write(join(bin, "mise"), "#!/bin/sh\nexit 0\n");
        for (const name of ["checkupdates", "flatpak", "mise"]) {
            chmodSync(join(bin, name), 0o755);
        }
        const started = Date.now();
        const result = spawnSync("/usr/bin/bash", [updates], {
            encoding: "utf8",
            timeout: 10000,
            env: Object.assign({}, process.env, {
                PATH: bin + ":" + process.env.PATH,
                YASSM_UPDATES_BUDGET: "1"
            })
        });
        const elapsed = Date.now() - started;
        check("updates budget run exits 0", result.status === 0);
        check("updates budget run finishes under 10 seconds", elapsed < 10000);
        const lines = result.stdout.trimEnd().split("\n");
        check(
            "updates budget run prints every ecosystem as unknown",
            lines.includes("pacman\t-1") && lines.includes("flatpak\t-1") && lines.includes("mise\t-1")
        );
    }

    // Alert log rotation keeps only the tail of an oversized log and sanitizes
    // the label with real UTF-8 bytes.
    {
        const root = newRoot("alerts-log");
        const state = join(root, "state");
        const logPath = join(state, "yassm/alerts.log");
        const label = "A\u0085B\u202eC\uE000D\u001bE";
        const result = spawnSync("/usr/bin/bash", [alertsLog, "unit", label], {
            encoding: "utf8",
            env: Object.assign({}, process.env, { XDG_STATE_HOME: state })
        });
        check("alerts-log sanitize run exits 0", result.status === 0);
        const content = readFileSync(logPath, "utf8").trimEnd();
        const fields = content.split("\n").pop().split("\t");
        check("alerts-log keeps key and sanitized label", fields.length === 3 && fields[1] === "unit" && fields[2] === "A B C D E");
        check(
            "alerts-log label contains no raw C1/bidi/private-use bytes",
            !content.includes("\u0085") && !content.includes("\u202e") && !content.includes("\uE000") && !content.includes("\u001b")
        );

        const bigRoot = newRoot("alerts-tail");
        const bigState = join(bigRoot, "state");
        const bigLog = join(bigState, "yassm/alerts.log");
        const filler = ("1000\tfill\t" + "x".repeat(900) + "\n").repeat(320);
        write(
            bigLog,
            "1000\told\tHEAD-MARKER\n"
                + filler
                + "1700000000\told\tTAIL-ONE\n1700000001\told\tTAIL-TWO\n"
        );
        check("tail fixture log is larger than the cap", statSync(bigLog).size > 262144);

        const rotated = spawnSync("/usr/bin/bash", [alertsLog, "unit", "fresh"], {
            encoding: "utf8",
            env: Object.assign({}, process.env, { XDG_STATE_HOME: bigState })
        });
        check("alerts-log rotation exits 0", rotated.status === 0);
        const after = readFileSync(bigLog, "utf8");
        const afterLines = after.trimEnd().split("\n");
        check("rotated log drops the head beyond the cap", !after.includes("HEAD-MARKER"));
        check("rotated log keeps the tail rows", after.includes("TAIL-ONE") && after.includes("TAIL-TWO"));
        check("rotated log keeps the newly appended row", afterLines[afterLines.length - 1].endsWith("\tunit\tfresh"));
        check("rotated log stays bounded", afterLines.length <= 200 && statSync(bigLog).size <= 262144);
    }

    // alerts-log applies every Sanitize.js format character, lone-surrogate
    // bytes and UTF-8 safe truncation regardless of the caller's locale.
    {
        const root = newRoot("alerts-log-format");
        const state = join(root, "state");
        const logPath = join(state, "yassm/alerts.log");
        const label = "A" + extraChars + "Z";
        const result = spawnSync("/usr/bin/bash", [alertsLog, "unit", label], {
            encoding: "utf8",
            env: Object.assign({}, process.env, { XDG_STATE_HOME: state })
        });

        check("alerts-log format fixture exits 0", result.status === 0);
        const content = readFileSync(logPath, "utf8").trimEnd();
        const fields = content.split("\n").pop().split("\t");
        const expected = "A" + " ".repeat(Array.from(extraChars).length) + "Z";

        check(
            "alerts-log sanitizes every format character from Sanitize.js",
            fields.length === 3 && fields[2] === expected
        );
        check(
            "alerts-log leaves no raw format character",
            !Array.from(extraChars).some((character) => content.includes(character))
        );
    }

    {
        const root = newRoot("alerts-log-surrogate");
        const state = join(root, "state");
        const logPath = join(state, "yassm/alerts.log");
        const result = spawnSync(
            "/usr/bin/bash",
            ["-c", `"$0" unit $'A\\355\\240\\200\\355\\277\\277Z'`, alertsLog],
            {
                encoding: "utf8",
                env: Object.assign({}, process.env, { XDG_STATE_HOME: state })
            }
        );

        check("alerts-log lone-surrogate fixture exits 0", result.status === 0);
        const raw = readFileSync(logPath);
        let decoded = null;

        try {
            decoded = new TextDecoder("utf-8", { fatal: true }).decode(raw);
        } catch (error) {
            decoded = null;
        }

        const fields = (decoded || "").trimEnd().split("\n").pop().split("\t");

        check(
            "alerts-log replaces lone-surrogate bytes and writes valid UTF-8",
            decoded !== null && fields.length === 3 && fields[2] === "A  Z"
        );
    }

    for (const locale of ["C", "en_US.UTF-8"]) {
        const root = newRoot("alerts-log-truncate");
        const state = join(root, "state");
        const logPath = join(state, "yassm/alerts.log");
        const result = spawnSync("/usr/bin/bash", [alertsLog, "unit", "a" + "é".repeat(400)], {
            encoding: "utf8",
            env: Object.assign({}, process.env, {
                XDG_STATE_HOME: state,
                LC_ALL: locale,
                LANG: locale
            })
        });

        check(`alerts-log truncation under ${locale} exits 0`, result.status === 0);
        const raw = readFileSync(logPath);
        let decoded = null;

        try {
            decoded = new TextDecoder("utf-8", { fatal: true }).decode(raw);
        } catch (error) {
            decoded = null;
        }

        const fields = (decoded || "").trimEnd().split("\n").pop().split("\t");
        const expected = "a" + "é".repeat(255);

        check(
            `alerts-log truncation under ${locale} stays within 512 bytes on a UTF-8 boundary`,
            decoded !== null
                && fields.length === 3
                && fields[2] === expected
                && Buffer.byteLength(fields[2], "utf8") <= 512
        );
    }

    {
        const root = newRoot("alerts-log-rotation-boundary");
        const state = join(root, "state");
        const logPath = join(state, "yassm/alerts.log");
        const line = "1700000000\tunit\t" + "a" + "é".repeat(1023) + "\n";

        check("rotation boundary fixture lines are 2064 bytes", Buffer.byteLength(line, "utf8") === 2064);
        write(logPath, line.repeat(130));
        check("rotation boundary fixture is larger than the cap", statSync(logPath).size > 262144);

        const result = spawnSync("/usr/bin/bash", [alertsLog, "unit", "fresh"], {
            encoding: "utf8",
            env: Object.assign({}, process.env, { XDG_STATE_HOME: state })
        });

        check("alerts-log rotation across a mid-line boundary exits 0", result.status === 0);
        const raw = readFileSync(logPath);
        let decoded = null;

        try {
            decoded = new TextDecoder("utf-8", { fatal: true }).decode(raw);
        } catch (error) {
            decoded = null;
        }

        const lines = (decoded || "").trimEnd().split("\n").filter(Boolean);

        check(
            "rotated log starts every line on a digit epoch and decodes as UTF-8",
            decoded !== null && lines.length > 1 && lines.every((item) => /^[0-9]+\t/.test(item))
        );
        check(
            "rotated boundary log keeps the new row and stays bounded",
            lines.length > 0
                && lines[lines.length - 1].endsWith("\tunit\tfresh")
                && lines.length <= 200
                && raw.length <= 262144
        );
    }

    // alerts-view sanitize_stream neutralises C1, bidi and E000 markers on the
    // real stream, with real UTF-8 bytes from a fake journalctl.
    {
        const root = newRoot("alerts-view");
        const bin = join(root, "bin");
        const tmp = join(root, "tmp");
        mkdirSync(bin, { recursive: true });
        mkdirSync(tmp, { recursive: true });

        for (const [name, target] of [
            ["bash", "/usr/bin/bash"],
            ["dirname", "/usr/bin/dirname"],
            ["cat", "/usr/bin/cat"],
            ["rm", "/usr/bin/rm"],
            ["mktemp", "/usr/bin/mktemp"],
            ["sed", "/usr/bin/sed"],
            ["awk", "/usr/bin/awk"],
            ["ps", "/usr/bin/ps"],
            ["stat", "/usr/bin/stat"],
            ["date", "/usr/bin/date"],
            ["timeout", "/usr/bin/timeout"],
            ["dd", "/usr/bin/dd"],
            ["tail", "/usr/bin/tail"]
        ]) {
            symlinkSync(target, join(bin, name));
        }

        const extraBytes = Buffer.concat([
            Buffer.from(extraChars, "utf8"),
            Buffer.from([0xed, 0xa0, 0x80, 0xed, 0xbf, 0xbf])
        ]);
        const extraEscapes = octalEscapes(extraBytes);
        const expectedExtraLine = "X" + " ".repeat(Array.from(extraChars).length + 2) + "Y";
        const longMessage = "a" + "é".repeat(400);
        const expectedMessage = "a" + "é".repeat(255);

        write(
            join(bin, "journalctl"),
            "#!/bin/sh\nprintf 'A\\302\\205B\\342\\200\\256C\\356\\200\\200D\\033E\\n'\n"
                + `printf 'X${extraEscapes}Y\\n'\n`
                + "printf '\\033[32mGREEN\\033[0m\\n'\n"
                + "printf 'K\\033[2JL\\n'\n"
        );
        write(join(bin, "systemctl"), "#!/bin/sh\nexit 0\n");
        write(join(root, "state/yassm/alerts.log"), `1700000000\tunit\t${longMessage}\n`);
        write(
            join(bin, "less"),
            `#!/bin/sh
for arg do
  file=$arg
done
cat "$file"
`
        );
        for (const script of ["journalctl", "systemctl", "less"]) {
            chmodSync(join(bin, script), 0o755);
        }

        const baseEnv = {
            PATH: bin,
            LANG: "C",
            COLUMNS: "80",
            TMPDIR: tmp,
            HOME: root,
            XDG_STATE_HOME: join(root, "state")
        };
        const runView = (extraEnv) => spawnSync("/usr/bin/bash", [alertsView], {
            encoding: "utf8",
            timeout: 10000,
            env: Object.assign({}, baseEnv, extraEnv)
        });
        const result = runView({});
        check("alerts-view fixture exits 0", result.status === 0);
        const reportLines = result.stdout.split("\n");
        check("sanitize_stream replaces C1, bidi, E000 and ESC with spaces", reportLines.includes("A B C D E"));
        check(
            "sanitize_stream output contains no raw C1/bidi/private-use bytes",
            !result.stdout.includes("\u0085") && !result.stdout.includes("\u202e") && !result.stdout.includes("\uE000")
        );
        check(
            "sanitize_stream replaces extra format characters and lone-surrogate bytes with spaces",
            reportLines.includes(expectedExtraLine) && !result.stdout.includes("\uFFFD")
        );
        check(
            "sanitize_stream output has no raw extra format character",
            !Array.from(extraChars).some((character) => result.stdout.includes(character))
        );
        check(
            "sanitize_stream keeps SGR colours but drops other CSI sequences",
            reportLines.includes("\u001b[32mGREEN\u001b[0m") && reportLines.includes("KL")
        );

        for (const locale of ["C", "en_US.UTF-8"]) {
            const truncated = runView({ LC_ALL: locale, LANG: locale });

            check(`alerts-view history truncation under ${locale} exits 0`, truncated.status === 0);
            check(
                `alerts-view history truncation under ${locale} keeps valid UTF-8 and 512 bytes`,
                !truncated.stdout.includes("\uFFFD")
                    && truncated.stdout.includes(expectedMessage)
                    && Buffer.byteLength(expectedMessage, "utf8") <= 512
            );
        }
    }
} finally {
    rmSync(base, { recursive: true, force: true });
}

if (failures > 0) {
    process.exit(1);
}

console.log("script audit tests pass");
