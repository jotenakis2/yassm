// The PID helper must refuse a reused PID via its start time and signal the
// matching process through pidfd_send_signal.
import { spawn, spawnSync } from "node:child_process";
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

    if (group !== null && group.members.length === 2) {
        const first = group.members[0];
        const second = group.members[1];
        const firstWrong = (BigInt(first.starttime) + 1n).toString();
        const secondWrong = (BigInt(second.starttime) + 1n).toString();
        const refusedGroup = run(["signal-group", "TERM", String(first.pid), firstWrong, String(second.pid), secondWrong]);

        check("a group with no matching start time is refused", refusedGroup.status === 2);
        check("the refused group leaves every process alive", isAlive(first.pid) && isAlive(second.pid));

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
}

if (failures > 0) {
    process.exit(1);
}

console.log("pid-action tests pass");
