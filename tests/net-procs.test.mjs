// Per-process network collection: socket diagnostics parsing, inode ownership
// mapping through /proc/<pid>/fd, cgroup fallback, and JSON output.
import { spawnSync } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const script = fileURLToPath(new URL("../scripts/net-procs.py", import.meta.url));
const root = mkdtempSync(join(tmpdir(), "yassm-netprocs-"));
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
    // Fake /proc fixture: PID 1234 owns socket inode 999.
    write(join(root, "proc/1234/comm"), "firefox\n");
    mkdirSync(join(root, "proc/1234/fd"), { recursive: true });
    symlinkSync("socket:[999]", join(root, "proc/1234/fd/7"));

    // Fake ss: one owned socket, one cgroup-only socket whose user comes from
    // its user slice, and a root-owned system socket.
    const ss = `#!/bin/sh
cat <<'OUT'
ESTAB 0 0 127.0.0.1:4000 127.0.0.1:5000 uid:1000 ino:999 sk:1 cgroup:/user.slice/user-1000.slice/session.slice/app.slice/firefox.scope <-->
\t ts sack bytes_sent:2048 bytes_received:4096
ESTAB 0 0 127.0.0.1:6000 127.0.0.1:7000 ino:888 sk:2 cgroup:/user.slice/system.slice/kitty-123-0.scope <-->
\t ts sack bytes_sent:100 bytes_received:50
ESTAB 0 0 127.0.0.1:8000 127.0.0.1:9000 ino:777 sk:3 cgroup:/user.slice/user-1001.slice/user@1001.service/app.slice/chat.scope <-->
\t ts sack bytes_sent:300 bytes_received:150
ESTAB 0 0 127.0.0.1:8100 127.0.0.1:9100 uid:0 ino:666 sk:4 cgroup:/system.slice/systemd-resolved.service <-->
\t ts sack bytes_sent:400 bytes_received:200
TIME-WAIT 0 0 127.0.0.1:8200 127.0.0.1:9200 ino:0 sk:5 <-->
OUT
`;
    const bin = join(root, "bin");
    write(join(bin, "ss"), ss);
    chmodSync(join(bin, "ss"), 0o755);

    const out = spawnSync("/usr/bin/python3", ["-I", script], {
        encoding: "utf8",
        env: Object.assign({}, process.env, {
            PATH: bin + ":" + process.env.PATH,
            YASSM_PROC_ROOT: join(root, "proc")
        })
    });

    check("net-procs fixture succeeds", out.status === 0);

    const rows = JSON.parse(out.stdout);

    check("all sockets are reported", rows.length === 4);
    const owned = rows.find((row) => row.inode === "999");
    const unowned = rows.find((row) => row.inode === "888");
    const sliceUser = rows.find((row) => row.inode === "777");
    const rootUser = rows.find((row) => row.inode === "666");
    check("socket counters are parsed", owned && owned.sent === 2048 && owned.recv === 4096 && owned.established === true);
    check("socket inode maps to its process", owned && owned.pid === 1234 && owned.name === "firefox");
    check("unowned socket uses its cgroup label", unowned && unowned.pid === 0 && unowned.name === "kitty-123-0");
    check("cgroup label is used as fallback owner", unowned && unowned.sent === 100 && unowned.recv === 50);
    check("user slice names the account", sliceUser && sliceUser.uid === 1001 && sliceUser.name === "chat");
    check("ss uid is kept for system sockets", rootUser && rootUser.uid === 0 && rootUser.name === "systemd-resolved");
} finally {
    rmSync(root, { recursive: true, force: true });
}

if (failures > 0) {
    process.exit(1);
}

console.log("net process tests pass");
