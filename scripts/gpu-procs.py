#!/usr/bin/python3
"""Per-process GPU usage from DRM fdinfo and nvidia-smi pmon.

DRM drivers publish each client's engine busy counters and resident memory in
/proc/<pid>/fdinfo/<fd> for the user's own processes. nvidia-smi pmon covers
NVIDIA's proprietary driver. Engine counters are differenced against the
previous run, stored privately under XDG_STATE_HOME/yassm.

Outputs one JSON object:
    {"slots": {"0000:03:00.0": [{"name", "pid", "count", "util", "memKb"}]}}
"""

import json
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

VENDORS = {"0x1002": "amd", "0x10de": "nvidia", "0x8086": "intel"}
GPU_HWMON = {"amdgpu", "nouveau", "i915", "xe", "radeon"}
STATE_NAME = "gpu-procs-state.json"


def sysfs_root():
    return os.environ.get("YASSM_SYSFS_ROOT", "")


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
                capacity = max(1, int(value))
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
            client["engines"].setdefault(engine, {"busy": 0, "total": None, "capacity": 1})["busy"] = busy
        elif key.startswith("drm-total-cycles-"):
            engine = key[len("drm-total-cycles-") :]
            try:
                total = int(value)
            except ValueError:
                total = None
            client["engines"].setdefault(engine, {"busy": 0, "total": None, "capacity": 1})["total"] = total
        elif key.startswith("drm-cycles-"):
            engine = key[len("drm-cycles-") :]
            try:
                busy = int(value)
            except ValueError:
                busy = 0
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
            if isinstance(busy, bool) or not isinstance(busy, (int, float)):
                return None
            total = counter.get("total")
            if total is not None and (isinstance(total, bool) or not isinstance(total, (int, float))):
                return None
            capacity = counter.get("capacity", 1)
            if isinstance(capacity, bool) or not isinstance(capacity, (int, float)) or capacity < 1:
                return None
            clean_engines[engine] = {
                "busy": int(busy),
                "total": None if total is None else int(total),
                "capacity": int(capacity),
            }
        clients[key] = clean_engines
    return clients


def read_state():
    directory = state_dir()
    dir_fd = None
    fd = None
    try:
        dir_fd = os.open(directory, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC)
        fd = os.open(STATE_NAME, os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC, dir_fd=dir_fd)
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_size > 1024 * 1024:
            return None
        with os.fdopen(fd, "r", encoding="utf-8") as handle:
            fd = None
            data = json.load(handle)
    except (OSError, ValueError):
        return None
    finally:
        if fd is not None:
            os.close(fd)
        if dir_fd is not None:
            os.close(dir_fd)
    if not isinstance(data, dict):
        return None
    clients = valid_clients(data.get("clients"))
    if clients is None:
        return None
    try:
        at = float(data.get("at", 0.0))
    except (TypeError, ValueError):
        return None
    return {"at": at, "clients": clients}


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
            json.dump(data, handle, separators=(",", ":"))
        os.replace(tmp, STATE_NAME, src_dir_fd=dir_fd, dst_dir_fd=dir_fd)
        tmp = None
    except OSError:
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
    name = read_text(os.path.join(proc, str(pid), "comm"), 128)
    return name[:512] if name else f"pid {pid}"


def process_uid(pid, proc):
    try:
        return os.stat(os.path.join(proc, str(pid))).st_uid
    except OSError:
        return -1


def card_asleep(device):
    status = read_text(os.path.join(device, "power", "runtime_status"), 64).lower()
    return status in ("suspended", "suspending")


def compute_drm(cards, proc, interval_ms):
    previous = read_state()
    now = time.monotonic()
    previous_clients = {}
    elapsed = 0.0
    # Accept the normal cadence plus process startup and scheduler jitter so
    # Fast = 5 s does not throw away every baseline.
    ttl = max(5.0, (max(1.0, interval_ms) / 1000.0) * 2.0 + 1.0)
    if previous is not None:
        try:
            last_at = float(previous.get("at", 0.0))
            elapsed = now - last_at
        except (TypeError, ValueError):
            elapsed = 0.0
        if 0.0 < elapsed < ttl:
            previous_clients = previous.get("clients", {})
        else:
            elapsed = 0.0

    counters = {}
    seen = set()
    usage = {}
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
                    if client is None or client["pdev"] not in cards:
                        continue
                    key = f"{client['pdev']}:{client['id']}"
                    if key in seen:
                        continue
                    seen.add(key)
                    busy = client_busy(
                        client["engines"],
                        previous_clients.get(key),
                        elapsed,
                    )
                    memory = client_memory(client, cards[client["pdev"]]["integrated"])
                    counters[key] = {
                        engine: {
                            "busy": int(counter.get("busy", 0)),
                            "total": counter.get("total"),
                            "capacity": max(1, int(counter.get("capacity", 1))),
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

    # Skip the per-tick state rewrite once the previous baseline is already
    # empty and there is nothing to compare next run (the common idle case).
    if counters or previous_clients:
        write_state({"at": now, "clients": counters})
    return usage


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
        def number(name):
            try:
                value = row.get(name, "-")
                return float(value) if value != "-" else 0.0
            except ValueError:
                return 0.0
        rows.append(
            {
                "slot": slot,
                "pid": pid,
                "name": row.get("command", "?"),
                "util": number("sm"),
                "mem": number("fb") * 1024.0 * 1024.0,
            }
        )
    return rows


def nvidia_usage(cards, proc):
    # Never query a suspended NVIDIA card: nvidia-smi can wake a runtime-PM
    # dGPU and defeat the widget's power saving gate.
    nvidia_slots = [
        slot
        for slot, info in cards.items()
        if info["vendor"] == "nvidia"
        and not card_asleep(str(info.get("device", "")))
    ]
    if not nvidia_slots:
        return {}
    binary = shutil.which("nvidia-smi")
    if binary is None:
        return {}
    try:
        query = subprocess.run(
            [binary, "--query-gpu=index,pci.bus_id", "--format=csv,noheader,nounits"],
            capture_output=True,
            text=True,
            timeout=2,
            check=False,
        )
        slots = {}
        for line in query.stdout.splitlines():
            if "," not in line:
                continue
            index, bus = line.split(",", 1)
            slot = normalize_slot(bus)
            if slot in cards:
                slots[index.strip()] = slot
        if not slots:
            return {}
        pmon = subprocess.run(
            [binary, "pmon", "-c", "1", "-s", "um"],
            capture_output=True,
            text=True,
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
        group = slot_usage.setdefault(
            (name, uid),
            {"name": name, "pid": row["pid"], "uid": uid, "count": 0, "util": 0.0, "mem": 0, "pids": []},
        )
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
    cards = discover_cards()
    proc = proc_root()
    usage = compute_drm(cards, proc, interval_ms)
    for slot, groups in nvidia_usage(cards, proc).items():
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
        slots[slot] = [
            {
                "name": row["name"],
                "pid": row["pid"],
                "uid": row.get("uid", -1),
                "pids": sorted(set(row.get("pids", [])))[:16],
                "count": row["count"],
                "util": round(row["util"], 1),
                "memKb": row["mem"] / 1024.0,
            }
            for row in rows[:limit]
        ]
    print(json.dumps({"slots": slots}, ensure_ascii=False, separators=(",", ":")))
    return 0


if __name__ == "__main__":
    sys.exit(main())
