// The PID helper must refuse a reused PID via its start time and signal the
// matching process through pidfd_send_signal.
import { spawn, spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const script = fileURLToPath(new URL("../scripts/pid-action.py", import.meta.url));
const python = "/usr/bin/python3";
let failures = 0;

function check(label, condition) {
    if (!condition) {
        failures += 1;
        console.error(`FAIL ${label}`);
    }
}

function run(args) {
    return spawnSync(python, ["-I", script, ...args], { encoding: "utf8" });
}

const sleeper = spawn("sleep", ["30"], { stdio: "ignore" });
const groupSleepers = [spawn("sleep", ["30"], { stdio: "ignore" }), spawn("sleep", ["30"], { stdio: "ignore" })];
let emptyNameHelper = null;

function sleepSync(ms) {
    Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);
}

function waitForInspect(pid, predicate) {
    const deadline = Date.now() + 2000;

    while (Date.now() < deadline) {
        const result = run(["inspect", String(pid)]);

        if (result.status === 0) {
            try {
                const data = JSON.parse(result.stdout);

                if (predicate(data)) {
                    return data;
                }
            } catch (error) {
                // Not ready yet.
            }
        }
        sleepSync(20);
    }

    return null;
}

function waitExit(child) {
    return new Promise((resolve) => {
        const timer = setTimeout(() => resolve("timeout"), 2000);

        child.once("exit", (code, signal) => {
            clearTimeout(timer);
            resolve({ code, signal });
        });
    });
}

function isAlive(pid) {
    try {
        process.kill(pid, 0);
        return true;
    } catch (error) {
        return false;
    }
}

// Field 22 of the live stat line, counted after the last ")" like the helper.
// split(/\s+/) after trim(): the helper prints the token as read, no rounding.
function liveStart(pid) {
    const stat = readFileSync(`/proc/${pid}/stat`, "utf8");

    return stat.slice(stat.lastIndexOf(")") + 1).trim().split(/\s+/)[19];
}

try {
    check("sleeper started", Number.isInteger(sleeper.pid) && sleeper.pid > 0);

    const inspect = run(["inspect", String(sleeper.pid)]);

    check("inspect succeeds", inspect.status === 0);

    let identity = null;

    try {
        identity = JSON.parse(inspect.stdout);
    } catch (error) {
        identity = null;
    }

    check("inspect returns an identity", identity !== null
        && Number.isInteger(identity.uid)
        && identity.uid >= 0
        && /^[0-9]+$/.test(String(identity.starttime))
        && typeof identity.command === "string"
        && identity.command.length > 0);

    check("inspect prints the live start time as a string of digits", identity !== null
        && typeof identity.starttime === "string"
        && identity.starttime === liveStart(sleeper.pid));

    if (identity !== null) {
        const wrongStart = (BigInt(identity.starttime) + 1n).toString();
        const refused = run(["signal", String(sleeper.pid), wrongStart, "TERM"]);

        check("a changed start time is refused", refused.status === 2);

        let alive = true;

        try {
            process.kill(sleeper.pid, 0);
        } catch (error) {
            alive = false;
        }

        check("the reused-PID check leaves the process alive", alive);

        const badSignal = run(["signal", String(sleeper.pid), identity.starttime, "STOP"]);

        check("an unsupported signal is refused", badSignal.status === 3);

        const emptyStart = run(["signal", String(sleeper.pid), "", "TERM"]);

        check("an empty start time is a usage error", emptyStart.status === 3
            && emptyStart.stderr.trim() === "invalid start time");
        check("an empty start time leaves the process alive", isAlive(sleeper.pid));

        // "0" is a legitimate start time (PID 1 and kernel threads): it is
        // compared like any other, so a live sleeper does not match it.
        for (const zeroStart of ["0", "00"]) {
            const refusedStart = run(["signal", String(sleeper.pid), zeroStart, "TERM"]);

            check(`a ${JSON.stringify(zeroStart)} start time is refused as changed`, refusedStart.status === 2
                && refusedStart.stderr.trim() === "process changed");
            check(`a ${JSON.stringify(zeroStart)} start time leaves the process alive`, isAlive(sleeper.pid));
        }

        const noStartArgument = run(["signal", String(sleeper.pid), "TERM"]);

        check("a missing start time is a usage error", noStartArgument.status === 3 && isAlive(sleeper.pid));

        const sent = run(["signal", String(sleeper.pid), identity.starttime, "TERM"]);

        check("the matching start time signals the process", sent.status === 0);

        const exited = await new Promise((resolve) => {
            const timer = setTimeout(() => resolve("timeout"), 2000);

            sleeper.once("exit", (code, signal) => {
                clearTimeout(timer);
                resolve({ code, signal });
            });
        });

        check("the helper terminates the right process", exited !== "timeout"
            && (exited.signal === "SIGTERM" || exited.code === 143));

        const gone = run(["inspect", String(sleeper.pid)]);

        check("inspect reports a finished process as gone", gone.status === 2);
    }

    const pidOne = run(["inspect", "1"]);

    let pidOneIdentity = null;

    try {
        pidOneIdentity = JSON.parse(pidOne.stdout);
    } catch (error) {
        pidOneIdentity = null;
    }

    // PID 1's start time is 0 on a normal boot but not in a container, where
    // the host PID namespace starts later: compare with the live stat value.
    const pidOneStart = (function () {
        try {
            const stat = readFileSync("/proc/1/stat", "utf8");

            return stat.slice(stat.lastIndexOf(")") + 1).trim().split(/\s+/)[19] || "";
        } catch (error) {
            return "";
        }
    })();

    check(
        "inspect reports the live start time of PID 1",
        pidOne.status === 0 && pidOneIdentity !== null
        && /^[0-9]+$/.test(String(pidOneIdentity.starttime))
        && (pidOneStart === "" || pidOneIdentity.starttime === pidOneStart)
    );

    // A helper that clears its own comm with prctl(PR_SET_NAME, "") must be
    // reported as "pid <pid>", not rejected.
    emptyNameHelper = spawn(
        python,
        ["-I", "-c", `import ctypes, time; ctypes.CDLL(None).prctl(15, ctypes.c_char_p(b""), 0, 0, 0); time.sleep(30)`],
        { stdio: "ignore" }
    );
    const emptyIdentity = waitForInspect(emptyNameHelper.pid, (data) => data.name === `pid ${emptyNameHelper.pid}`);

    check(
        "inspect reports an empty comm as pid <pid>",
        emptyIdentity !== null && emptyIdentity.name === `pid ${emptyNameHelper.pid}`
    );

    check("group sleepers started", groupSleepers.every((child) => Number.isInteger(child.pid) && child.pid > 0));

    const groupInspect = run(["inspect-group", String(groupSleepers[0].pid), String(groupSleepers[1].pid)]);

    check("inspect-group succeeds", groupInspect.status === 0);

    let group = null;

    try {
        group = JSON.parse(groupInspect.stdout);
    } catch (error) {
        group = null;
    }

    check("inspect-group returns every member", group !== null
        && Array.isArray(group.members)
        && group.members.length === 2
        && Number.isInteger(group.uid)
        && group.uid >= 0
        && Array.isArray(group.gone)
        && group.gone.length === 0
        && group.members.every((member) => /^[0-9]+$/.test(String(member.starttime)) && typeof member.command === "string"));

    check("inspect-group prints the live start time of every member", group !== null
        && Array.isArray(group.members)
        && group.members.length === 2
        && group.members.every((member) => member.starttime === liveStart(member.pid)));

    if (group !== null && group.members.length === 2) {
        const first = group.members[0];
        const second = group.members[1];
        const firstWrong = (BigInt(first.starttime) + 1n).toString();
        const secondWrong = (BigInt(second.starttime) + 1n).toString();
        const refusedGroup = run(["signal-group", "TERM", String(first.pid), firstWrong, String(second.pid), secondWrong]);

        check("a group with no matching start time is refused", refusedGroup.status === 2);
        check("the refused group leaves every process alive", isAlive(first.pid) && isAlive(second.pid));

        const zeroGroup = run(["signal-group", "TERM", String(first.pid), "0", String(second.pid), second.starttime]);

        check("a zero start time in a group is refused as changed", zeroGroup.status === 2
            && zeroGroup.stderr.trim() === "process changed");
        check("the refused zero group signals nobody", isAlive(first.pid) && isAlive(second.pid));

        const emptyGroup = run(["signal-group", "TERM", String(first.pid), first.starttime, String(second.pid), ""]);

        check("an empty start time in a group is a usage error", emptyGroup.status === 3
            && emptyGroup.stderr.trim() === "invalid start time");
        check("the refused empty group signals nobody", isAlive(first.pid) && isAlive(second.pid));

        const sentGroup = run(["signal-group", "TERM",
            String(first.pid), String(first.starttime),
            String(second.pid), String(second.starttime)]);

        check("signal-group accepts the matching start times", sentGroup.status === 0);

        const exits = await Promise.all(groupSleepers.map((child) => waitExit(child)));

        check("the helper terminates every group member", exits.every((exited) => exited !== "timeout"
            && (exited.signal === "SIGTERM" || exited.code === 143)));
    }
} finally {
    try {
        sleeper.kill("SIGKILL");
    } catch (error) {
        // Already gone.
    }

    for (const child of groupSleepers) {
        try {
            child.kill("SIGKILL");
        } catch (error) {
            // Already gone.
        }
    }

    if (emptyNameHelper !== null) {
        try {
            emptyNameHelper.kill("SIGKILL");
        } catch (error) {
            // Already gone.
        }
    }
}

if (failures > 0) {
    process.exit(1);
}

console.log("pid-action tests pass");
