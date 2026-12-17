#!/usr/bin/python3
"""Per-process TCP traffic from socket diagnostics, without root.

Runs `ss -tineH`, keeps the sockets with byte counters, and maps their inodes
to the first process owning them through /proc/<pid>/fd. Sockets of processes
we cannot inspect (for example system services owned by another user) are
labelled from their cgroup. UDP/QUIC carries no socket byte counters and is
not attributed.

Outputs one JSON array of socket rows:
    inode, pid, uid, name, sent, recv, state, established, cgroup
"""

import json
import os
import re
import shutil
import subprocess
import sys

PROCESS_LIMIT = 16384
FD_LIMIT = 4096
SOCKET_LIMIT = 16384


USER_CGROUP_PATTERNS = (
    re.compile(r"(?:^|/)user-(\d+)\.slice(?:/|$)"),
    re.compile(r"(?:^|/)user@(\d+)\.service(?:/|$)"),
)


def uid_from_cgroup(cgroup):
    """Recover the account from systemd's user cgroup naming.

    Sockets owned by another account often come without uid: in ss output and
    cannot be matched to a PID without root, but the cgroup path still names
    the user slice (user-1000.slice) or manager (user@1000.service).
    """
    text = cgroup.replace("\\x2d", "-")
    for pattern in USER_CGROUP_PATTERNS:
        match = pattern.search(text)
        if match is None:
            continue
        try:
            uid = int(match.group(1))
        except ValueError:
            continue
        if 0 <= uid <= 4294967294:
            return uid
    return -1


def cgroup_label(cgroup):
    last = cgroup.rsplit("/", 1)[-1].replace("\\x2d", "-")
    if not last:
        return "other"
    stem = last
    for suffix in (".scope", ".service", ".mount", ".slice"):
        if stem.endswith(suffix):
            stem = stem[: -len(suffix)]
    if stem.startswith("app-"):
        parts = stem[4:].split("-")
        if len(parts) >= 3:
            return "-".join(parts[1:-1])[:512]
        if len(parts) == 2:
            return parts[1][:512]
    return (stem or "other")[:512]


def proc_root():
    return os.environ.get("YASSM_PROC_ROOT", "") or "/proc"


def read_comm(pid):
    try:
        with open(os.path.join(proc_root(), str(pid), "comm"), "r", encoding="utf-8", errors="replace") as handle:
            name = handle.read().strip()
            return name[:512] if name else f"pid {pid}"
    except OSError:
        return f"pid {pid}"


def parse_ss(text):
    sockets = []
    current = None
    for line in text.splitlines():
        if not line.strip():
            continue
        if line[0].isspace():
            if current is not None:
                for token in line.split():
                    if token.startswith("bytes_sent:"):
                        try:
                            current["sent"] = int(token.split(":", 1)[1])
                        except ValueError:
                            pass
                    elif token.startswith("bytes_received:"):
                        try:
                            current["recv"] = int(token.split(":", 1)[1])
                        except ValueError:
                            pass
            continue

        if current is not None:
            sockets.append(current)
            current = None

        tokens = line.split()
        inode = ""
        cgroup = ""
        uid = -1
        for token in tokens:
            if token.startswith("ino:"):
                inode = token[4:]
            elif token.startswith("cgroup:"):
                cgroup = token[7:]
            elif token.startswith("uid:"):
                try:
                    uid = int(token[4:])
                except ValueError:
                    uid = -1
        if not inode:
            continue
        current = {
            "inode": inode,
            "state": tokens[0] if tokens else "",
            "established": bool(tokens and tokens[0].startswith("ESTAB")),
            "cgroup": cgroup,
            "uid": uid,
            "sent": 0,
            "recv": 0,
        }
        # Some ss versions put the counters on the same line.
        for token in tokens:
            if token.startswith("bytes_sent:"):
                try:
                    current["sent"] = int(token.split(":", 1)[1])
                except ValueError:
                    pass
            elif token.startswith("bytes_received:"):
                try:
                    current["recv"] = int(token.split(":", 1)[1])
                except ValueError:
                    pass

    if current is not None:
        sockets.append(current)

    return sockets


def socket_owners(inodes):
    owners = {}
    proc = proc_root()
    try:
        entries = os.scandir(proc)
    except OSError:
        return owners
    pids = []
    with entries:
        for entry in entries:
            if len(pids) >= PROCESS_LIMIT:
                break
            if entry.name.isdigit():
                pids.append(int(entry.name))
    pids.sort()

    for pid in pids:
        try:
            fds = os.scandir(os.path.join(proc, str(pid), "fd"))
        except OSError:
            continue
        scanned = 0
        with fds:
            for fd in fds:
                scanned += 1
                if scanned > FD_LIMIT:
                    break
                try:
                    target = os.readlink(fd.path)
                except OSError:
                    continue
                if not target.startswith("socket:["):
                    continue
                inode = target[8:-1]
                if inode not in inodes or inode in owners:
                    continue
                try:
                    uid = os.stat(os.path.join(proc, str(pid))).st_uid
                except OSError:
                    uid = -1
                owners[inode] = (pid, uid, read_comm(pid))
        if len(owners) == len(inodes):
            break
    return owners


def main():
    ss_bin = shutil.which("ss")
    if ss_bin is None:
        print("[]")
        return 0
    try:
        result = subprocess.run(
            [ss_bin, "-tineH"],
            capture_output=True,
            text=True,
            timeout=2,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        print("[]")
        return 0

    sockets = parse_ss(result.stdout)[:SOCKET_LIMIT]
    inodes = {socket["inode"] for socket in sockets}
    owners = socket_owners(inodes)
    rows = []
    for socket in sockets:
        owner = owners.get(socket["inode"])
        if owner is not None:
            pid, uid, name = owner
        else:
            uid = socket["uid"]
            if uid < 0:
                uid = uid_from_cgroup(socket["cgroup"])
            pid, name = 0, cgroup_label(socket["cgroup"])
        rows.append(
            {
                "inode": socket["inode"],
                "pid": pid,
                "uid": uid,
                "name": name,
                "sent": socket["sent"],
                "recv": socket["recv"],
                "established": socket["established"],
            }
        )
    print(json.dumps(rows, ensure_ascii=False, separators=(",", ":")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
