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
    // Fake /proc fixture: PID 1234 owns socket inodes 999 and 997, PID 5678
    // owns inode 996 but has no stat file, PID 5679 owns inode 995 with a
    // stat line too short to hold a start time.
    write(join(root, "proc/1234/comm"), "firefox\n");
    // The name holds ")" and spaces; field 22 (start time) must survive it.
    write(join(root, "proc/1234/stat"), "1234 (a name with ) spaces) S 1 1234 1234 0 -1 4194560 100 0 0 0 12 3 0 0 20 0 1 0 987654 0 1234\n");
    mkdirSync(join(root, "proc/1234/fd"), { recursive: true });
    symlinkSync("socket:[999]", join(root, "proc/1234/fd/7"));
    symlinkSync("socket:[997]", join(root, "proc/1234/fd/8"));
    write(join(root, "proc/5678/comm"), "curl\n");
    mkdirSync(join(root, "proc/5678/fd"), { recursive: true });
    symlinkSync("socket:[996]", join(root, "proc/5678/fd/3"));
    write(join(root, "proc/5679/comm"), "wget\n");
    write(join(root, "proc/5679/stat"), "5679 (wget) S 1 5679\n");
    mkdirSync(join(root, "proc/5679/fd"), { recursive: true });
    symlinkSync("socket:[995]", join(root, "proc/5679/fd/5"));
    // A comm with leading newline and trailing CR is flattened, not trimmed.
    write(join(root, "proc/5680/comm"), "\nweird\r");
    mkdirSync(join(root, "proc/5680/fd"), { recursive: true });
    symlinkSync("socket:[994]", join(root, "proc/5680/fd/9"));

    // Fake ss: owned sockets, one cgroup-only socket whose user comes from
    // its user slice, and a root-owned system socket. The unowned socket comes
    // first so its row is built before any owner set a start time.
    const ss = `#!/bin/sh
cat <<'OUT'
ESTAB 0 0 127.0.0.1:6000 127.0.0.1:7000 ino:888 sk:2 cgroup:/user.slice/system.slice/system.slice/kitty-123-0.scope <-->
\t ts sack bytes_sent:100 bytes_received:50
ESTAB 0 0 127.0.0.1:4000 127.0.0.1:5000 uid:1000 ino:999 sk:1 cgroup:/user.slice/user-1000.slice/session.slice/app.slice/firefox.scope <-->
\t ts sack bytes_sent:2048 bytes_received:4096
ESTAB 0 0 127.0.0.1:4100 127.0.0.1:5100 ino:997 sk:6 cgroup:/user.slice/user-1000.slice/firefox.scope <-->
\t ts sack bytes_sent:10 bytes_received:20
ESTAB 0 0 127.0.0.1:4300 127.0.0.1:5300 ino:996 sk:7 cgroup:/user.slice/user-1000.slice/curl.scope <-->
\t ts sack bytes_sent:11 bytes_received:22
ESTAB 0 0 127.0.0.1:4400 127.0.0.1:5400 ino:995 sk:8 cgroup:/user.slice/user-1000.slice/wget.scope <-->
\t ts sack bytes_sent:12 bytes_received:23
ESTAB 0 0 127.0.0.1:4500 127.0.0.1:5500 ino:994 sk:9 cgroup:/user.slice/user-1000.slice/weird.scope <-->
\t ts sack bytes_sent:13 bytes_received:24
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

    check("all sockets are reported", rows.length === 8);
    check("rows keep the order of ss", rows.map((row) => row.inode).join(",") === "888,999,997,996,995,994,777,666");
    check("the row keys are unchanged apart from start", rows.every((row) => Object.keys(row).join(",") === "inode,pid,uid,name,start,sent,recv,established"));
    const owned = rows.find((row) => row.inode === "999");
    const ownedAgain = rows.find((row) => row.inode === "997");
    const noStat = rows.find((row) => row.inode === "996");
    const shortStat = rows.find((row) => row.inode === "995");
    const weirdComm = rows.find((row) => row.inode === "994");
    const unowned = rows.find((row) => row.inode === "888");
    const sliceUser = rows.find((row) => row.inode === "777");
    const rootUser = rows.find((row) => row.inode === "666");
    check("socket counters are parsed", owned && owned.sent === 2048 && owned.recv === 4096 && owned.established === true);
    check("socket inode maps to its process", owned && owned.pid === 1234 && owned.name === "firefox");
    // Field 22, counted after the last ")" of a name that holds ")" itself.
    check("an owned socket carries the start time of its process", owned && owned.start === "987654");
    check("a process with several sockets has one start time", ownedAgain && ownedAgain.pid === 1234 && ownedAgain.start === "987654");
    check("an owner without a stat file has an empty start time", noStat && noStat.pid === 5678 && noStat.start === "");
    check("an owner with a malformed stat has an empty start time", shortStat && shortStat.pid === 5679 && shortStat.start === "");
    check("a comm is flattened without trimming", weirdComm && weirdComm.pid === 5680 && weirdComm.name === " weird ");
    check("a socket without a process has an empty start time", unowned && unowned.start === ""
        && sliceUser && sliceUser.start === "" && rootUser && rootUser.start === "");
    check("an unreadable start time leaves the other keys alone", noStat && noStat.name === "curl" && noStat.uid === process.getuid() && noStat.sent === 11 && noStat.recv === 22);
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
