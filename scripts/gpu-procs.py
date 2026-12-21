#!/usr/bin/python3
"""Per-process GPU usage from DRM fdinfo and nvidia-smi pmon.

DRM drivers publish each client's engine busy counters and resident memory in
/proc/<pid>/fdinfo/<fd> for the user's own processes. nvidia-smi pmon covers
NVIDIA's proprietary driver. Engine counters are differenced against the
previous run, stored privately under XDG_STATE_HOME/yassm.

Which card may be touched is decided by the caller (SystemMetrics.gpuGate()
in the widget): the optional third argument is a JSON object keyed by the
sysfs device path of a card, {"a": 1, "at": <epoch ms>} when the gate allows
it now, {"s": 1} when it reports it asleep. The collector only obeys it and
fails closed: without a gate nothing is read.

Outputs one JSON object:
    {"slots": {"0000:03:00.0": [{"name", "pid", "uid", "pids", "count",
                                 "util", "memKb", "starttimes"}]},
     "held": {"0000:04:00.0": "cooldown"|"asleep"}}
`held` lists the cards that were not readable this run.
"""

import json
import math
import os
import pwd
import shutil
import stat
import subprocess
import sys
import time

PROCESS_LIMIT = 16384
FD_LIMIT = 4096
FD_BUDGET = 131072
FDINFO_LIMIT = 64 * 1024
DEFAULT_LIMIT = 10
MAX_LIMIT = 30
GATE_MAX_AGE_MS = 1500
# Engine counters are ns or cycles read from sysfs: anything outside the range
# of a signed 64-bit kernel counter is a corrupted state file, not a reading.
MAX_COUNTER = 2**63 - 1
# Resident memory is clamped to 1 TiB: a malformed fdinfo integer must not
# overflow the floating-point conversion done for memKb.
MAX_MEMORY_BYTES = 1 << 40
STAT_LIMIT = 4096

VENDORS = {"0x1002": "amd", "0x10de": "nvidia", "0x8086": "intel"}
GPU_HWMON = {"amdgpu", "nouveau", "i915", "xe", "radeon"}
STATE_NAME = "gpu-procs-state.json"


def sysfs_root():
    return os.environ.get("YASSM_SYSFS_ROOT", "") or "/"


def proc_root():
    return os.environ.get("YASSM_PROC_ROOT", "") or "/proc"


def state_dir():
    home = os.environ.get("HOME", "")
    if not home:
        try:
            home = pwd.getpwuid(os.getuid()).pw_dir
        except KeyError:
            home = "/tmp"
    base = os.environ.get("XDG_STATE_HOME") or os.path.join(home, ".local", "state")
    return os.path.join(base, "yassm")


def read_small(path, limit=FDINFO_LIMIT):
    try:
        with open(path, "rb") as handle:
            data = handle.read(limit + 1)
    except OSError:
        return None
    if len(data) > limit:
        return None
    return data.decode("utf-8", "replace")


def read_text(path, limit=512):
    text = read_small(path, limit)
    return text.strip() if text is not None else ""


def pci_slot(device):
    uevent = read_text(os.path.join(device, "uevent"), 4096)
    for line in uevent.splitlines():
        if line.startswith("PCI_SLOT_NAME="):
            return line.split("=", 1)[1].strip().lower()
    return os.path.basename(os.path.realpath(device)).lower()


def is_integrated(device, vendor):
    if vendor == "0x8086":
        return True
    if vendor != "0x1002":
        return False
    try:
        names = os.listdir(os.path.join(device, "hwmon"))
    except OSError:
        return False
    for hwmon in names:
        base = os.path.join(device, "hwmon", hwmon)
        try:
            entries = os.listdir(base)
        except OSError:
            continue
        for entry in entries:
            if entry.startswith("in") and entry.endswith("_label"):
                if read_text(os.path.join(base, entry), 128) == "vddnb":
                    return True
    return False


def discover_cards():
    cards = {}
    drm = os.path.join(sysfs_root(), "sys", "class", "drm")
    try:
        entries = os.listdir(drm)
    except OSError:
        return cards
    for entry in entries:
        if not entry.startswith("card") or not entry[4:].isdigit():
            continue
        device = os.path.join(drm, entry, "device")
        vendor = read_text(os.path.join(device, "vendor"), 32).lower()
        if vendor not in VENDORS:
            continue
        slot = pci_slot(device)
        if not slot or slot in cards:
            continue
        cards[slot] = {
            "vendor": VENDORS[vendor],
            "integrated": is_integrated(device, vendor),
            "device": device,
        }
    return cards


def parse_size(raw):
    parts = raw.split()
    if not parts:
        return None
    try:
        value = int(parts[0])
    except ValueError:
        return None
    scale = 1
    if len(parts) >= 2:
        scale = {"KiB": 1 << 10, "MiB": 1 << 20, "GiB": 1 << 30}.get(parts[1])
        if scale is None:
            return None
    if value <= 0:
        return 0
    if value > MAX_MEMORY_BYTES // scale:
        return MAX_MEMORY_BYTES
    return value * scale


def parse_fdinfo(text):
    client = {
        "pdev": "",
        "id": "",
        "engines": {},
        "regions": {},
    }
    legacy = {}
    for line in text.splitlines():
        if ":" not in line:
            continue
        key, value = line.split(":", 1)
        key = key.strip()
        value = value.strip()
        if key == "drm-pdev":
            client["pdev"] = value.lower()
        elif key == "drm-client-id":
            client["id"] = value
        elif key.startswith("drm-engine-capacity-"):
            engine = key[len("drm-engine-capacity-") :]
            try:
                capacity = max(1, min(4096, int(value)))
            except ValueError:
                capacity = 1
            client["engines"].setdefault(engine, {"busy": 0, "total": None, "capacity": 1})["capacity"] = capacity
        elif key.startswith("drm-engine-"):
            engine = key[len("drm-engine-") :]
            token = value.split()[0] if value else "0"
            if token.endswith("ns"):
                token = token[:-2]
            try:
                busy = int(token)
            except ValueError:
                busy = 0
            busy = max(0, min(MAX_COUNTER, busy))
            client["engines"].setdefault(engine, {"busy": 0, "total": None, "capacity": 1})["busy"] = busy
        elif key.startswith("drm-total-cycles-"):
            engine = key[len("drm-total-cycles-") :]
            try:
                total = int(value)
            except ValueError:
                total = None
            if total is not None:
                total = max(0, min(MAX_COUNTER, total))
            client["engines"].setdefault(engine, {"busy": 0, "total": None, "capacity": 1})["total"] = total
        elif key.startswith("drm-cycles-"):
            engine = key[len("drm-cycles-") :]
            try:
                busy = int(value)
            except ValueError:
                busy = 0
            busy = max(0, min(MAX_COUNTER, busy))
            client["engines"].setdefault(engine, {"busy": 0, "total": None, "capacity": 1})["busy"] = busy
        elif key.startswith("drm-resident-"):
            region = key[len("drm-resident-") :]
            size = parse_size(value)
            if size is not None:
                client["regions"][region] = size
        elif key.startswith("drm-memory-"):
            region = key[len("drm-memory-") :]
            size = parse_size(value)
            if size is not None:
                legacy[region] = size
    if not client["pdev"] or not client["id"]:
        return None
    if not client["regions"]:
        client["regions"] = legacy
    return client


def client_memory(client, integrated):
    total = 0
    for region, size in client["regions"].items():
        if region.startswith("vram") or region.startswith("local"):
            total += size
        elif integrated and (
            region.startswith("gtt")
            or region.startswith("system")
            or region.startswith("stolen")
        ):
            total += size
    return total


def as_int(value, fallback=0):
    if isinstance(value, bool):
        return fallback
    if isinstance(value, int):
        return value
    if isinstance(value, float) and value.is_integer():
        return int(value)
    return fallback


def client_busy(now_engines, before_engines, elapsed):
    if not before_engines or elapsed <= 0.0:
        return 0.0
    busiest = 0.0
    for engine, counter in now_engines.items():
        before = before_engines.get(engine)
        if not isinstance(before, dict):
            continue
        busy_delta = max(0, as_int(counter.get("busy")) - as_int(before.get("busy")))
        total = counter.get("total")
        before_total = before.get("total")
        if total is not None and before_total is not None and as_int(total) > as_int(before_total):
            share = busy_delta / (as_int(total) - as_int(before_total))
        else:
            share = busy_delta / (elapsed * 1e9)
        capacity = max(1, as_int(counter.get("capacity"), 1))
        busiest = max(busiest, share / capacity * 100.0)
    return min(100.0, max(0.0, busiest))


def valid_number(value):
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return False
    try:
        return math.isfinite(value)
    except (OverflowError, ValueError):
        return False


def valid_counter(value):
    return valid_number(value) and 0 <= value <= MAX_COUNTER


def valid_clients(raw):
    if not isinstance(raw, dict):
        return None
    clients = {}
    for key, engines in raw.items():
        if not isinstance(key, str) or not isinstance(engines, dict):
            return None
        clean_engines = {}
        for engine, counter in engines.items():
            if not isinstance(engine, str) or not isinstance(counter, dict):
                return None
            busy = counter.get("busy")
            if not valid_counter(busy):
                return None
            total = counter.get("total")
            if total is not None and not valid_counter(total):
                return None
            capacity = counter.get("capacity", 1)
            if not valid_number(capacity) or capacity < 1 or capacity > 4096:
                return None
            clean_engines[engine] = {
                "busy": int(busy),
                "total": None if total is None else int(total),
                "capacity": int(capacity),
            }
        clients[key] = clean_engines
    return clients


def valid_slots(raw):
    if not isinstance(raw, dict):
        return None
    slots = {}
    for key, value in raw.items():
        if not isinstance(key, str) or not valid_number(value) or value < 0:
            return None
        slots[key] = float(value)
    return slots


def read_state():
    directory = state_dir()
    dir_fd = None
    fd = None
    try:
        dir_fd = os.open(directory, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC)
        dir_info = os.fstat(dir_fd)
        if not stat.S_ISDIR(dir_info.st_mode) or dir_info.st_uid != os.geteuid():
            return None
        fd = os.open(
            STATE_NAME,
            os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC | os.O_NONBLOCK,
            dir_fd=dir_fd,
        )
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.geteuid() or info.st_size > 1024 * 1024:
            return None
        with os.fdopen(fd, "r", encoding="utf-8") as handle:
            fd = None
            data = json.load(handle)
        if not isinstance(data, dict):
            return None
        clients = valid_clients(data.get("clients"))
        if clients is None:
            return None
        if "slots" in data:
            slots = valid_slots(data.get("slots"))
            if slots is None:
                return None
        else:
            slots = {}
        # JSON accepts NaN and Infinity: only a finite, recent-enough
        # monotonic stamp is a baseline. Unknown keys are ignored.
        at = data.get("at", 0.0)
        if not valid_number(at):
            return None
        at = float(at)
        if at < 0.0 or at > time.monotonic():
            return None
        return {"at": at, "clients": clients, "slots": slots}
    except (OSError, ValueError, TypeError, OverflowError, RecursionError):
        return None
    finally:
        if fd is not None:
            os.close(fd)
        if dir_fd is not None:
            os.close(dir_fd)


def write_state(data):
    directory = state_dir()
    dir_fd = None
    fd = None
    tmp = None
    try:
        base = os.path.dirname(directory)
        os.makedirs(base, mode=0o700, exist_ok=True)
        try:
            os.mkdir(directory, 0o700)
        except FileExistsError:
            pass
        dir_fd = os.open(directory, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC)
        info = os.fstat(dir_fd)
        if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.geteuid():
            return
        os.fchmod(dir_fd, 0o700)
        tmp = f".{STATE_NAME}.{os.getpid()}.{os.urandom(4).hex()}"
        fd = os.open(
            tmp,
            os.O_WRONLY | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC,
            0o600,
            dir_fd=dir_fd,
        )
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            fd = None
            json.dump(data, handle, separators=(",", ":"), allow_nan=False)
        try:
            os.replace(tmp, STATE_NAME, src_dir_fd=dir_fd, dst_dir_fd=dir_fd)
        except IsADirectoryError:
            # A directory planted at the state path is not a state file; an
            # empty one is removed so the valid state can take its place.
            os.rmdir(STATE_NAME, dir_fd=dir_fd)
            os.replace(tmp, STATE_NAME, src_dir_fd=dir_fd, dst_dir_fd=dir_fd)
        tmp = None
    except (OSError, TypeError, ValueError):
        pass
    finally:
        if fd is not None:
            os.close(fd)
        if dir_fd is not None:
            os.close(dir_fd)
        if tmp is not None:
            directory = state_dir()
            try:
                os.unlink(os.path.join(directory, tmp))
            except OSError:
                pass


def process_name(pid, proc):
    raw = read_small(os.path.join(proc, str(pid), "comm"), 128)
    name = raw if raw is not None else ""

    # /proc/<pid>/comm ends with the line terminator, not part of the name:
    # drop that one newline, then flatten the name like the other collectors
    # (no trimming of the name itself).
    if name.endswith("\n"):
        name = name[:-1]

    name = name.replace("\t", " ").replace("\r", " ").replace("\n", " ")
    if not name:
        return f"pid {pid}"
    return name[:512]


def process_uid(pid, proc):
    try:
        return os.stat(os.path.join(proc, str(pid))).st_uid
    except OSError:
        return -1


def process_starttime(pid, proc):
    text = read_text(os.path.join(proc, str(pid), "stat"), STAT_LIMIT)
    if not text:
        return ""
    closing = text.rfind(")")
    if closing < 0:
        return ""
    fields = text[closing + 1 :].split()
    if len(fields) < 20:
        return ""
    starttime = fields[19]
    return starttime if starttime.isascii() and starttime.isdigit() else ""


def load_gate(raw):
    if raw is None:
        return {}
    try:
        gate = json.loads(raw)
    except (ValueError, TypeError, RecursionError):
        return {}
    if not isinstance(gate, dict):
        return {}
    resolved = {}
    for key, entry in gate.items():
        if not isinstance(key, str):
            return {}
        try:
            resolved[os.path.realpath(key)] = entry
        except (OSError, ValueError):
            # A malformed key invalidates the whole gate, not just that entry.
            return {}
    return resolved


def flag_one(value):
    return valid_number(value) and value == 1


def gate_state(gate, device, now_ms):
    entry = gate.get(os.path.realpath(device))
    if not isinstance(entry, dict):
        return "cooldown"
    at = entry.get("at")
    if flag_one(entry.get("a")) and valid_number(at) and 0 <= now_ms - at <= GATE_MAX_AGE_MS:
        return "allowed"
    if flag_one(entry.get("s")):
        return "asleep"
    return "cooldown"


def compute_drm(cards, proc, interval_ms, previous, queryable):
    now = time.monotonic()
    previous_clients = {}
    previous_slots = {}
    previous_at = 0.0
    # Accept the normal cadence plus startup jitter, and keep a baseline across
    # the runtime-PM gate's cooldown window (its delay is several seconds).
    ttl = max(60.0, (max(1.0, interval_ms) / 1000.0) * 2.0 + 1.0)
    if previous is not None:
        clients = previous.get("clients")
        if isinstance(clients, dict):
            previous_clients = clients
        slots = previous.get("slots")
        if isinstance(slots, dict):
            previous_slots = slots
        last_at = previous.get("at", 0.0)
        if valid_number(last_at):
            previous_at = float(last_at)

    if not queryable:
        # Nothing may be scanned: leave the baselines untouched and report that
        # the state did not change so a held tick never rewrites it.
        return {}, {"at": now, "clients": previous_clients, "slots": previous_slots}, False

    counters = {}
    seen = set()
    usage = {}
    next_clients = {
        key: value
        for key, value in previous_clients.items()
        if key.rsplit(":", 1)[0] not in queryable
    }
    next_slots = {
        slot: value for slot, value in previous_slots.items() if slot not in queryable
    }
    elapsed_by_slot = {}
    for slot in queryable:
        base = previous_slots.get(slot, previous_at)
        elapsed = now - base if previous is not None and valid_number(base) else 0.0
        if not (0.0 < elapsed < ttl):
            elapsed = 0.0
        elapsed_by_slot[slot] = elapsed
        next_slots[slot] = now
    try:
        entries = os.scandir(proc)
    except OSError:
        entries = None
    if entries is not None:
        pids = []
        with entries:
            for entry in entries:
                if len(pids) >= PROCESS_LIMIT:
                    break
                if entry.name.isdigit():
                    pids.append(int(entry.name))
        pids.sort()
        scanned_pids = 0
        budget = FD_BUDGET
        for pid in pids:
            scanned_pids += 1
            if scanned_pids > PROCESS_LIMIT or budget <= 0:
                break
            try:
                fds = os.scandir(os.path.join(proc, str(pid), "fd"))
            except OSError:
                continue
            scanned_fds = 0
            with fds:
                for fd in fds:
                    scanned_fds += 1
                    budget -= 1
                    if scanned_fds > FD_LIMIT or budget <= 0:
                        break
                    try:
                        target = os.readlink(fd.path)
                    except OSError:
                        continue
                    if not target.startswith("/dev/dri/"):
                        continue
                    fdinfo = read_small(
                        os.path.join(proc, str(pid), "fdinfo", os.path.basename(fd.name))
                    )
                    if fdinfo is None:
                        continue
                    client = parse_fdinfo(fdinfo)
                    if client is None or client["pdev"] not in queryable:
                        continue
                    key = f"{client['pdev']}:{client['id']}"
                    if key in seen:
                        continue
                    seen.add(key)
                    busy = client_busy(
                        client["engines"],
                        previous_clients.get(key),
                        elapsed_by_slot.get(client["pdev"], 0.0),
                    )
                    memory = client_memory(client, cards[client["pdev"]]["integrated"])
                    counters[key] = {
                        engine: {
                            "busy": max(0, min(MAX_COUNTER, as_int(counter.get("busy")))),
                            "total": None
                            if counter.get("total") is None
                            else max(0, min(MAX_COUNTER, as_int(counter.get("total")))),
                            "capacity": max(1, min(4096, as_int(counter.get("capacity"), 1))),
                        }
                        for engine, counter in client["engines"].items()
                    }
                    slot_usage = usage.setdefault(client["pdev"], {})
                    name = process_name(pid, proc)
                    uid = process_uid(pid, proc)
                    group = slot_usage.setdefault(
                        (name, uid),
                        {"name": name, "pid": pid, "uid": uid, "count": 0, "util": 0.0, "mem": 0, "pids": []},
                    )
                    group["count"] += 1
                    group["util"] = min(100.0, group["util"] + busy)
                    group["mem"] += memory
                    if pid > 0 and pid not in group["pids"]:
                        group["pids"].append(pid)

    next_clients.update(counters)
    changed = (
        previous is None
        or next_clients != previous_clients
        or next_slots != previous_slots
    )
    return usage, {"at": now, "clients": next_clients, "slots": next_slots}, changed


def normalize_slot(bus):
    lowered = bus.strip().lower()
    parts = lowered.split(":")
    if len(parts) == 3 and len(parts[0]) > 4:
        return f"{parts[0][-4:]}:{parts[1]}:{parts[2]}"
    return lowered


def parse_pmon(text, slots):
    columns = []
    rows = []
    for line in text.splitlines():
        if line.startswith("#"):
            if line.startswith("# "):
                header = line[1:].strip().split()
                # The second header line is the one with gpu/pid/sm/mem/command.
                if "gpu" in header and "pid" in header:
                    columns = header
            continue
        if not columns:
            continue
        parts = line.split()
        if len(parts) < len(columns):
            continue
        row = dict(zip(columns, parts))
        try:
            index = row.get("gpu", "")
            pid = int(row.get("pid", "0"))
        except ValueError:
            continue
        slot = slots.get(index)
        if slot is None:
            continue
        def number(name, maximum):
            try:
                value = row.get(name, "-")
                parsed = float(value) if value != "-" else 0.0
            except ValueError:
                return 0.0
            if not math.isfinite(parsed):
                return 0.0
            return max(0.0, min(maximum, parsed))
        rows.append(
            {
                "slot": slot,
                "pid": pid,
                "name": row.get("command", "?"),
                "util": number("sm", 100.0),
                "mem": number("fb", float(MAX_MEMORY_BYTES // (1024 * 1024))) * 1024.0 * 1024.0,
            }
        )
    return rows


def nvidia_usage(cards, proc, queryable):
    # Only the cards the caller's runtime-PM gate allowed are queried:
    # nvidia-smi itself wakes a runtime-PM dGPU.
    query_slots = {
        slot
        for slot, info in cards.items()
        if slot in queryable and info["vendor"] == "nvidia"
    }
    if not query_slots:
        return {}
    binary = shutil.which("nvidia-smi")
    if binary is None:
        return {}
    try:
        query = subprocess.run(
            [
                binary,
                "-i",
                ",".join(sorted(query_slots)),
                "--query-gpu=index,pci.bus_id",
                "--format=csv,noheader,nounits",
            ],
            capture_output=True,
            text=True,
            errors="replace",
            timeout=2,
            check=False,
        )
        slots = {}
        for line in query.stdout.splitlines():
            if "," not in line:
                continue
            index, bus = line.split(",", 1)
            slot = normalize_slot(bus)
            if slot in query_slots:
                slots[index.strip()] = slot
        if not slots:
            return {}
        indexes = sorted(
            slots,
            key=lambda value: (not value.isdigit(), int(value) if value.isdigit() else value),
        )
        pmon = subprocess.run(
            [binary, "pmon", "-i", ",".join(indexes), "-c", "1", "-s", "um"],
            capture_output=True,
            text=True,
            errors="replace",
            timeout=2,
            check=False,
        )
        rows = parse_pmon(pmon.stdout, slots)
    except (OSError, subprocess.TimeoutExpired):
        return {}
    usage = {}
    for row in rows:
        if os.path.exists(os.path.join(proc, str(row["pid"]))):
            name = process_name(row["pid"], proc)
            uid = process_uid(row["pid"], proc)
        else:
            name = row["name"] or f"pid {row['pid']}"
            uid = -1
        slot_usage = usage.setdefault(row["slot"], {})
        key = (name, uid)
        group = slot_usage.get(key)
        if group is None:
            group = {"name": name, "pid": row["pid"], "uid": uid, "count": 0, "util": 0.0, "mem": 0, "pids": []}
            slot_usage[key] = group
        group["count"] += 1
        group["util"] = min(100.0, group["util"] + row["util"])
        group["mem"] += row["mem"]
        if isinstance(row["pid"], int) and row["pid"] > 0 and row["pid"] not in group["pids"]:
            group["pids"].append(row["pid"])
    return usage


def main():
    interval_ms = 1000.0
    if len(sys.argv) > 1:
        try:
            interval_ms = float(sys.argv[1])
        except ValueError:
            interval_ms = 1000.0
    limit = DEFAULT_LIMIT
    if len(sys.argv) > 2:
        try:
            limit = max(1, min(MAX_LIMIT, int(sys.argv[2])))
        except ValueError:
            limit = DEFAULT_LIMIT
    gate = load_gate(sys.argv[3] if len(sys.argv) > 3 else None)
    cards = discover_cards()
    proc = proc_root()
    previous = read_state()
    now_ms = time.time() * 1000.0
    decisions = {}
    queryable = set()
    for slot, info in cards.items():
        decision = gate_state(gate, str(info.get("device", "")), now_ms)
        decisions[slot] = decision
        if decision == "allowed":
            queryable.add(slot)
    # nvidia-smi runs before the DRM scan so it lands inside the gate window.
    usage = nvidia_usage(cards, proc, queryable)
    drm_usage, drm_state, drm_changed = compute_drm(cards, proc, interval_ms, previous, queryable)
    for slot, groups in drm_usage.items():
        target = usage.setdefault(slot, {})
        for key, group in groups.items():
            existing = target.get(key)
            if existing is None:
                target[key] = group
            else:
                existing["count"] += group["count"]
                existing["util"] = min(100.0, existing["util"] + group["util"])
                existing["mem"] += group["mem"]
                for pid in group.get("pids", []):
                    if pid not in existing["pids"]:
                        existing["pids"].append(pid)

    slots = {}
    for slot, groups in usage.items():
        rows = [
            group
            for group in groups.values()
            if group["util"] > 0.0 or group["mem"] > 0
        ]
        rows.sort(
            key=lambda g: (
                -round(g["util"], 1),
                -int(g["mem"]),
                g["name"],
                g.get("uid", -1),
            )
        )
        formatted = []
        for row in rows[:limit]:
            pids = sorted(set(row.get("pids", [])))[:16]
            starttimes = {}
            for pid in pids:
                starttimes[str(pid)] = process_starttime(pid, proc)
            formatted.append(
                {
                    "name": row["name"],
                    "pid": row["pid"],
                    "uid": row.get("uid", -1),
                    "pids": pids,
                    "count": row["count"],
                    "util": round(row["util"], 1),
                    "memKb": row["mem"] / 1024.0,
                    "starttimes": starttimes,
                }
            )
        slots[slot] = formatted
    held = {
        slot: "asleep" if decisions[slot] == "asleep" else "cooldown"
        for slot in cards
        if decisions[slot] != "allowed"
    }
    if previous is None or drm_changed:
        write_state(drm_state)
    print(json.dumps({"slots": slots, "held": held}, ensure_ascii=False, separators=(",", ":"), allow_nan=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
