#!/usr/bin/python3
"""Per-process TCP traffic from socket diagnostics, without root.

Runs `ss -tineH`, keeps the sockets with byte counters, and maps their inodes
to the first process owning them through /proc/<pid>/fd. Sockets of processes
we cannot inspect (for example system services owned by another user) are
labelled from their cgroup. UDP/QUIC carries no socket byte counters and is
not attributed.

Outputs one JSON array of socket rows:
    inode, pid, uid, name, start, sent, recv, established
`start` is the start time of the owning process (field 22 of
/proc/<pid>/stat, in clock ticks since boot, including "0"). Together with
`pid` it names one process run, so a signal never reaches a process that
reused the PID; it is "" for a row without a process or when it could not
be read.
"""

import json
import os
import re
import selectors
import shutil
import subprocess
import sys
import time

PROCESS_LIMIT = 16384
FD_LIMIT = 4096
FD_BUDGET = 131072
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
        with open(os.path.join(proc_root(), str(pid), "comm"), "r", encoding="utf-8", errors="replace", newline="") as handle:
            # /proc/<pid>/comm ends with the line terminator, not part of the
            # name: drop that one newline, then flatten the name like the
            # other collectors (no trimming of the name itself). newline=""
            # keeps a lone CR as CR; universal newlines would turn it into the
            # terminator and drop it.
            name = handle.read()

            if name.endswith("\n"):
                name = name[:-1]

            name = name.replace("\t", " ").replace("\r", " ").replace("\n", " ")
            return name[:512] if name else f"pid {pid}"
    except OSError:
        return f"pid {pid}"


def read_starttime(pid):
    """Return field 22 of /proc/<pid>/stat, "" when it cannot be read.

    Like pid-action.py, the fields are counted after the last ")": the name
    sits between the first "(" and the last ")" and may hold spaces and ")".
    """
    try:
        with open(os.path.join(proc_root(), str(pid), "stat"), "r", encoding="utf-8", errors="replace") as handle:
            data = handle.read(8192)
    except OSError:
        return ""

    close = data.rfind(")")
    opening = data.find("(")

    if opening < 0 or close <= opening:
        return ""

    fields = data[close + 1:].split()

    if len(fields) <= 19:
        return ""

    start = fields[19]

    # Reported as read, including "0": PID 1 and kernel threads start at
    # tick 0, which is a legitimate identity alongside the PID.
    if not start.isascii() or not start.isdigit():
        return ""

    return start


def parse_ss(text):
    sockets = []
    current = None
    seen = set()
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
        # ino:0 marks kernel/TIME-WAIT sockets with no owning fd; duplicates
        # would collide in the QML baseline keyed by inode.
        if not inode or inode == "0" or not inode.isdigit() or inode in seen:
            continue
        seen.add(inode)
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
    wanted = {inode for inode in inodes if inode and inode != "0"}
    if not wanted:
        return owners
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
    budget = FD_BUDGET
    starts = {}

    for pid in pids:
        if budget <= 0:
            break
        try:
            fds = os.scandir(os.path.join(proc, str(pid), "fd"))
        except OSError:
            continue
        scanned = 0
        with fds:
            for fd in fds:
                scanned += 1
                budget -= 1
                if scanned > FD_LIMIT or budget <= 0:
                    break
                try:
                    target = os.readlink(fd.path)
                except OSError:
                    continue
                if not target.startswith("socket:["):
                    continue
                inode = target[8:-1]
                if inode not in wanted or inode in owners:
                    continue
                try:
                    uid = os.stat(os.path.join(proc, str(pid))).st_uid
                except OSError:
                    uid = -1
                if pid not in starts:
                    # Once per owning process, however many sockets it holds.
                    starts[pid] = read_starttime(pid)
                owners[inode] = (pid, uid, read_comm(pid), starts[pid])
        if len(owners) == len(wanted):
            break
    return owners


def run_bounded(cmd, timeout=2, limit=2 * 1024 * 1024):
    """Run a helper and read at most `limit` bytes before `timeout`."""
    try:
        proc = subprocess.Popen(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
        )
    except OSError:
        return None
    chunks = []
    total = 0
    timed_out = False
    selector = selectors.DefaultSelector()
    if proc.stdout is not None:
        selector.register(proc.stdout, selectors.EVENT_READ)
    deadline = time.monotonic() + timeout
    try:
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                timed_out = True
                break
            if not selector.select(remaining):
                timed_out = True
                break
            try:
                chunk = os.read(proc.stdout.fileno(), 65536)
            except OSError:
                break
            if not chunk:
                break
            chunks.append(chunk)
            total += len(chunk)
            if total > limit:
                break
    finally:
        selector.close()
        if proc.stdout is not None:
            try:
                proc.stdout.close()
            except OSError:
                pass
        if proc.poll() is None:
            try:
                proc.kill()
            except OSError:
                pass
        try:
            proc.wait(timeout=1)
        except subprocess.TimeoutExpired:
            pass
    if timed_out or total > limit:
        return None
    return b"".join(chunks).decode("utf-8", "replace")


def main():
    ss_bin = shutil.which("ss")
    if ss_bin is None:
        print("[]")
        return 0
    output = run_bounded([ss_bin, "-tineH"])
    if output is None:
        print("[]")
        return 0

    sockets = parse_ss(output)[:SOCKET_LIMIT]
    inodes = set()
    unique = []
    for socket in sockets:
        inode = socket.get("inode", "")
        if inode in inodes:
            continue
        inodes.add(inode)
        unique.append(socket)
    sockets = unique
    if not sockets:
        print("[]")
        return 0
    owners = socket_owners(inodes)
    rows = []
    for socket in sockets:
        owner = owners.get(socket["inode"])
        if owner is not None:
            pid, uid, name, start = owner
        else:
            uid = socket["uid"]
            if uid < 0:
                uid = uid_from_cgroup(socket["cgroup"])
            pid, name, start = 0, cgroup_label(socket["cgroup"]), ""
        rows.append(
            {
                "inode": socket["inode"],
                "pid": pid,
                "uid": uid,
                "name": name,
                "start": start,
                "sent": socket["sent"],
                "recv": socket["recv"],
                "established": socket["established"],
            }
        )
    print(json.dumps(rows, ensure_ascii=False, separators=(",", ":")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
