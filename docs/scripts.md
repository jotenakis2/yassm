# YASSM's scripts

**English** | [Français](scripts-fr.md)

This document describes the role, the input/output contract and the guarantees
of every helper script (shell and Python) in the plugin. It complements `performance.md` (cost) and
the `README` (visible behaviour).

All scripts are launched **through the interpreter** (`bash script.sh`,
`timeout N bash script.sh`, or `/usr/bin/python3 -I script.py` for the Python
helpers) from QML: the executable bit is not required to work, even though it
is kept on most files.

---

## 1. Overview

```
Quickshell (QML)
├── SystemMetrics.qml ── periodic and on-demand collection
│   ├── temperature.sh        sensors and fans
│   ├── cpu-freq.sh           per-core frequencies
│   ├── detect-gpu.sh         GPU detection (every 60 s, cards JSON)
│   ├── disk-devices.sh       whole disks + fake/ignored flag
│   ├── net-procs.py          per-process TCP traffic (extended NET)
│   ├── gpu-procs.py          per-process GPU engine/memory (extended GPU)
│   ├── wifi-freq.sh          SSID / frequency / signal
│   ├── power-rails.sh        Apple power rail paths
│   ├── brightness-paths.sh   screen/keyboard backlight paths
│   ├── alerts.sh             failed units + zombies
│   ├── systemd-stats.sh      systemd service/timer counts (system + user)
│   ├── wan-lookup.sh         public address (opt-in)
│   ├── system-age.sh         install date / last update
│   ├── packages.sh           package counts (pacman, flatpak, mise)
│   ├── updates.sh            pending upgrades per ecosystem
│   ├── deps.sh               missing tools
│   ├── net-session.sh        read/write network totals
│   └── power-state.sh        read/write battery timestamps
├── BarWidget.qml ── interaction and state
│   ├── save-history.sh       write the graphs (every 15 s)
│   ├── load-history.sh       read them back at startup
│   ├── alerts-log.sh         append an alert (lock + rotation)
│   ├── proc-snapshot.sh      process snapshot (CPU/RAM/DISK/LOAD)
│   ├── disk-io.sh            per-process I/O (DISK)
│   ├── pid-action.py         inspect PID/group, pidfd-checked signals
│   ├── record-write.sh       CSV.zst recorder append (opt-in)
│   ├── list-apps.sh          .desktop entries for the picker
│   ├── launch-app.sh         launch an application
│   ├── command-open.sh       custom command in a terminal
│   ├── command-view.sh       run it, then "Press Enter"
│   ├── sensors-open.sh       open the sensors report
│   └── alerts-view.sh        alerts report in a pager
├── SettingsPanel.qml ── settings transfer and themed dialogs
│   ├── settings-export.sh    writes a chosen settings JSON
│   ├── settings-import.sh    reads a chosen settings JSON
│   ├── open-settings.sh      IPC launcher for the settings panel
│   └── install-open-settings.sh  installs CLI/desktop launchers
├── sensors-view.sh           (launched by sensors-open.sh)
└── check.sh                  local quality gate (not used at runtime)
```

Every script except `check.sh` lives in `scripts/`; `check.sh` stays at the
repository root, next to `manifest.json` and `tests/`.

Shared state directory:

```text
${XDG_STATE_HOME:-$HOME/.local/state}/yassm/
├── history.json      graph snapshot of the chosen window
├── net-session       network totals for this session (with boot id)
├── power             battery timestamps
├── alerts.log        short alert history
├── gpu-procs-state.json  last DRM engine counters (private, 600)
├── recorder/         opt-in long-term CSV.zst streams (private)
├── history.XXXXXX    save-history.sh temporary
├── .alerts.log.XXXXXX  rotation temporary
├── .power.XXXXXX     power-state.sh temporary
└── .net-session.XXXXXX  net-session.sh temporary
```

---

## 2. Summary table

| Script | Purpose | Caller | Cadence | Output |
| --- | --- | --- | --- | --- |
| `temperature.sh` | °C sensors and fans | `SystemMetrics` | fast (sampling loop) | tab-separated lines |
| `cpu-freq.sh` | MHz per core | `SystemMetrics` | fast (CPU tooltip) | `index MHz` |
| `detect-gpu.sh` | GPU detection (all DRM cards) | `SystemMetrics` | every 60 s while GPU source enabled | one-line JSON `{primary,cards[]}` |
| `disk-devices.sh` | whole disks + ignored flag | `SystemMetrics` | once/startup | `name<TAB>0|1` |
| `net-procs.py` | per-process TCP traffic | `SystemMetrics` | NET extended open, 250 ms warm-up + fast tick | JSON socket rows |
| `gpu-procs.py` | per-process GPU use/memory | `SystemMetrics` | GPU extended open, 250 ms + fast tick | JSON `{slots}` |
| `wifi-freq.sh` | SSID / frequency / signal | `SystemMetrics` | fast (NET tooltip) | `key value` |
| `power-rails.sh` | Apple rail paths | `SystemMetrics` | at startup | `total/ac<TAB>path` |
| `brightness-paths.sh` | backlight paths | `SystemMetrics` | once | `screen/keyboard<TAB>brightness<TAB>max` |
| `alerts.sh` | failed units, zombies (age passed by the caller) | `SystemMetrics` | 60 s | tab-separated lines |
| `systemd-stats.sh` | systemd service/timer counts (system + user) | `SystemMetrics` | LOAD bubble with **Systemd units** on, slow interval | tab-separated scope rows |
| `wan-lookup.sh` | public address | `SystemMetrics` | opt-in, 5 min cache | ipinfo JSON |
| `system-age.sh` | install/update dates | `SystemMetrics` | first use (Uptime content) | 4 lines |
| `deps.sh` | missing dependencies | `SystemMetrics` | first need (Settings/Alerts) | `type<TAB>tool<TAB>purpose` |
| `net-session.sh` | persisted network totals | `SystemMetrics` | network collection enabled + 60 s write | `rx tx` |
| `power-state.sh` | battery timestamps | `SystemMetrics` | startup + changes | 4 `key value` lines |
| `save-history.sh` | writes `history.json` | `BarWidget` | 15 s | — |
| `load-history.sh` | reads `history.json` | `BarWidget` | startup | JSON |
| `alerts-log.sh` | appends an alert | `BarWidget` | per alert (10 min/kind) | — |
| `settings-export.sh` | writes the settings file | `SettingsPanel` | on export | — |
| `settings-import.sh` | reads the settings file | `SettingsPanel` | on import | JSON |
| `proc-snapshot.sh` | process table | `BarWidget` | CPU or LOAD tooltip | `--proc-snapshot-v4--` + 8-field TSV |
| `disk-io.sh` | per-process I/O | `BarWidget` | DISK tooltip | `pid<TAB>comm<TAB>read_bytes<TAB>write_bytes<TAB>effective_uid<TAB>starttime` |
| `pid-action.py` | inspect PID/group, signal via pidfds | `BarWidget` | PID dialog open/action | JSON / exit code |
| `record-write.sh` | append one zstd CSV frame | `BarWidget` | opt-in recorder tick | — |
| `open-settings.sh` | open the settings panel via IPC | CLI/desktop/keybinding | click | — |
| `install-open-settings.sh` | install CLI/desktop launchers | manual | once | installed paths |
| `list-apps.sh` | installed applications | `SettingsPanel` | picker opened | `id<TAB>name` |
| `launch-app.sh` | launches an application | `BarWidget` | click | — |
| `command-open.sh` | command terminal | `BarWidget` | click | — |
| `command-view.sh` | run + wait for Enter | `command-open.sh` | click | — |
| `sensors-open.sh` | opens the sensors report | `BarWidget` | click | — |
| `sensors-view.sh` | `sensors` report | `sensors-open.sh` | click | report + Enter |
| `alerts-view.sh` | alerts report | `BarWidget` | click | report + pager |
| `check.sh` | local tests and lint | developer / CI | on demand | log |

---

## 3. System collection (`lib/SystemMetrics.qml`)

### 3.1 `temperature.sh`

**Purpose**: read temperature sensors and fans from `/sys/class/hwmon` and
`/sys/class/thermal`, without depending on `lm_sensors`.

**Input**: none.

**Output** (stdout):

```text
<millidegrees>\t<label>\t<sysfs path relative to /sys/class>
fan\t<rpm>\t<label>\t<sysfs path>
```

Example:

```text
47800	Package id 0	hwmon/hwmon0/temp1_input
fan	2150	CPU Fan	hwmon/hwmon3/fan1_input
```

**Flow**

1. Walk every readable `temp*_input`.
2. Skip a value that is not numeric, is zero (the "no reading" sentinel) or
   falls outside `(-200000, 200000)` millidegrees.
3. Pick the label: `*_label` if it exists and is not `temp`, otherwise the
   hwmon device `name`, otherwise `hwmon`.
4. Remember device names and raw values for deduplication.
5. Then walk the `thermal_zone*/temp` files and drop a zone that:
   - carries a label already listed from hwmon,
   - or reads within ±0.2 °C of a hwmon value (both interfaces are read a few
     milliseconds apart),
   - or, on Apple Silicon, is a `cpu-pXX-thermal` mirror of the macsmc
     `P?-cluster Tp...` clusters.
6. Walk the `fan*_input` files and print the RPM (a stopped fan stays listed).

**Guarantees**: never blocks (bounded sysfs reads), does not fail on a missing
sensor, deduplicates interfaces that expose the same physical sensor.

**Cost**: one sysfs walk, proportional to the number of sensors.

### 3.2 `cpu-freq.sh`

**Purpose**: current frequency per core (CPU tooltip, power line).

**Input**: none.

**Output**: one line per core, `index MHz`:

```text
0 2600
1 2600
```

**Flow**: glob `/sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq` (kHz);
skip an unreadable or non-numeric file; divide by 1000; take the index from
the path.

**Guarantees**: `nullglob`, so no file means no output (machine without
cpufreq) and no error.

### 3.3 `detect-gpu.sh`

**Purpose**: discover every DRM GPU card (up to 4) and the sources to read
usage, memory, temperature, power and runtime-PM state.

**Input**: none.

**Output**: one JSON object on a single line; the legacy top-level fields of
the primary card are kept, and `cards` lists each card:

```json
{"kind":"agx","path":"/sys/class/drm/card1/device/agx_stats","command":"","memory":"/sys/class/drm/card1/device/gpu_memory","primary":"gpu","cards":[{"id":"gpu","card":"card1","driver":"aurora","slot":"","name":"aurora","kind":"agx","path":"...","command":"","memory":"...","vramUsed":"","vramTotal":"","vramTotalBytes":"0","temperature":"","power":"","sysfs":"/sys/class/drm/card1/device"}]}
```

Each card carries `id`, `card`, `driver`, `slot`, `name`, `kind`, `path`,
`command`, `memory`, `vramUsed`, `vramTotal`, `vramTotalBytes`, `temperature`,
`power` and `sysfs`; `kind` is `sysfs`, `nvidia`, `agx` or `none`. `primary`
is the card id with the largest VRAM (or the first usable one).

**Preference order per card**

1. `gpu_busy_percent` in sysfs (free read, does not wake a suspended NVIDIA
   GPU);
2. `nvidia-smi` when installed (the JSON carries the full command, run later
   by QML);
3. `agx_stats` (Apple Silicon);
4. `none`: the tooltip shows `--`, but `gpu_memory` stays available when
   present.

**Guarantees**: the JSON is escaped (`\` and `"`), one line only, and the
sysfs symlink graph is never traversed with `find -L` (which can block).
Runtime-PM gating of the live readings happens in QML (`gpuGate`). The
discovery script itself reads `power/runtime_status`: while a card is
`suspended` or `suspending`, it still reports the `vramTotal` path but does
not read `mem_info_vram_total`, and reports `vramTotalBytes: "0"` instead of
waking the card. The script is re-run every 60 s while the GPU source is
enabled to notice a card appearing or disappearing; an unchanged topology
keeps the live readings.

### 3.4 `wifi-freq.sh`

**Purpose**: Wi-Fi link details without privileges.

**Input**: interface name (first argument).

**Output**: `key value` lines, in this possible order:

```text
ssid Home
freq 2447
signal -47
```

**Flow**: `iw dev <iface> link`, then extract `freq`, `SSID`, `signal`; when
`iw` returns nothing (permissions or driver), fall back to `nmcli -t -f
IN-USE,FREQ device wifi list` for the frequency alone.

**Guarantees**: a missing interface exits 0 immediately; every value is
validated before printing (numbers, SSID kept to one line).

### 3.5 `power-rails.sh`

**Purpose**: locate the macsmc "system power" and "AC input" rails (Apple
Silicon) so QML can read them through a `FileView` with no process.

**Output**:

```text
total\t/sys/class/hwmon/hwmon2/power1_input
ac\t/sys/class/hwmon/hwmon2/power3_input
```

**Flow**: walk `power*_input`, read `*_label`, lower-case it, and match broad
patterns (`system power`, `total power`, `ac power`, `charger power`…). Nothing
is printed on a machine without these rails, which is a normal answer.

### 3.6 `alerts.sh`

**Purpose**: single source for alerts (tooltip and report).

**Input**: `all` (default), `units` or `zombie`; a second argument is the
minimum zombie age, which the bar passes from its **Raise after** setting.

**Environment**: `YASSM_ZOMBIE_MIN_AGE` (seconds, default 60) for a manual
run that does not pass the second argument.

**Output**:

```text
system\t<unit>
user\t<unit>
zombie\t<pid>\t<name>\t<age_s>\t<ppid>\t<parent name>
```

**Flow**

1. `systemctl --failed --no-legend --plain --no-pager` (system, then
   `--user`), keeping the first column.
2. `ps -eo pid=,ppid=,stat=,etimes=,comm=` into an `awk` that:
   - stores pid, ppid, state, age and name (the remaining fields are joined
     back for names containing spaces);
   - keeps only `Z` states older than the threshold;
   - resolves the parent name from the same table (`?` when unknown).

**Guarantees**: a single `ps` (no bash `/proc` loop), configurable threshold,
no writes.

### 3.7 `wan-lookup.sh`

**Purpose**: **opt-in** public address and country lookup through
`ipinfo.io`.

**Input**: none.

**Output**: the `ipinfo.io/json` response, **capped at 4 KiB**.

**Flow**:

```bash
timeout 5 curl -fsS --max-time 5 --max-filesize 4096 https://ipinfo.io/json | head -c 4096
```

`--max-filesize` rejects a response announced as too large; `head -c` closes
the pipe after 4 KiB even when the server ignores `Content-Length` (chunked
response). QML parses only when the text starts with `{`, then validates the
IP shape.

**Trigger**: only when a widget enabled **Settings → Data → Public address
lookup (ipinfo.io)**; 5-minute cache or an uplink change.

### 3.8 `system-age.sh`

**Purpose**: installation date and last update.

**Output**: four lines:

```text
9 Sept 2026
1788904800
7 Dec 2026
1796598000
```

(human date, timestamp, update date, timestamp).

**Flow**

The installation date is the **oldest plausible** of three candidates, so a
truncated or rotated log cannot move it forward:

1. the first line of `/var/log/pacman.log` (the first transaction is the
   install, but only while the log still starts there);
2. `/proc`-free: the birth time of `/` (`stat -c %W`, survives a purged log);
3. `%INSTALLDATE%` of the `base` package, for filesystems where `%W` is 0
   (overlayfs, old ext4).

A candidate that is empty, zero, before 2000 or in the future is ignored, and
a log more than 30 days older than the filesystem is treated as foreign and
dropped. The last `[ALPM] starting full system upgrade` or `[ALPM] upgraded`
line within the last 5000 lines of the **last 2 MiB** gives the update date.

**Guarantees**: bounded reads (2 MiB / 64 KiB), and QML never depends on a
locale date format (timestamps travel with the dates). Test hooks
(`YASSM_PACMAN_LOG`, `YASSM_BASE_DESC`, `YASSM_FS_BIRTH`) are only read when
set.

**Cadence**: run on first use (the first Uptime tooltip or exposed desktop
bubble), and restarted after a pacman transaction (`pacman.log` changed, 4 s
debounce).

### 3.9 `deps.sh`

**Purpose**: list the tools whose absence removes a feature.

**Output**: `<type><TAB><tool><TAB><purpose>`, with `type` ∈
`required|optional`, only for missing tools.

**Flow**: an internal dependency table, `command -v` for each. `btop` and
`nvidia-smi` are not listed: they are conveniences, not defects.

**Cadence**: run on first need (the Settings panel, a missing-tool warning or
the Alerts bubble), not at startup.

### 3.10 `net-session.sh`

**Purpose**: keep the cumulative network totals for one boot (not across a
reboot). The totals track the interface counters the Omarchy network panel
reads, so both surfaces show the same number; the file only carries them across
shell restarts and keeps them from dropping when a link resets.

**Input**:

```text
net-session.sh read
net-session.sh write <rx_kb> <tx_kb>
```

**`read` output**: `rx tx` when the file belongs to the current boot,
otherwise nothing.

**State file**: `<boot_id> <rx> <tx>` (one line, mode 600).

**`write` flow**

1. Refuse an empty boot id or non-numeric totals (1–18 digits).
2. Refuse a linked state directory, create it, make it 700.
3. Write to a `mktemp`, `chmod 600`, then `mv -f` (atomic rename).

**`read` flow**

1. Refuse a linked or non-regular file; refuse anything over 1 KiB.
2. Read with `dd iflag=nofollow bs=1024 count=1`.
3. Check the boot id, then `rx`/`tx` against 1–18 digits.
4. Print the normalised line.

**Guarantees**: O_NOFOLLOW, bounded size, bounded fields, atomic write.

**Cadence**: read as soon as network collection is enabled (the NET source is
collected), so traffic before the first NET tooltip is not lost; write every
60 s while a NET tooltip or exposed desktop NET bubble consumes the totals,
and only when the totals have moved.

### 3.11 `power-state.sh`

**Purpose**: "cable plugged" and "charging" timestamps, so durations stay
correct after a shell restart.

**Input**:

```text
power-state.sh read
power-state.sh write <0|1> <plugged_ms> <charging_ms>
```

**`read` output**:

```text
boot <uuid>
plugged 0|1
plugged_since <epoch_ms>
charging_since <epoch_ms>
```

**Flow**: the same checks as `net-session.sh` (700 directory, regular
non-linked file, read capped at 4 KiB with `dd iflag=nofollow`, `mktemp` +
`mv` write). `write` validates `0|1` and two 1–18 digit integers.

**Guarantees**: a file with an unexpected shape is ignored, never interpreted
as a duration.

### 3.12 `proc-snapshot.sh`

**Purpose**: compact process snapshot for the CPU/RAM/DISK tables and the
LOAD top lists (ticks, RSS read separately, owner, per PID).

**Output**: the `--proc-snapshot-v4--` marker followed by one compact
tab-separated table with 8 fields per row:

```text
--proc-snapshot-v4--
<pid>\t<uid>\t<ppid>\t<threads>\t<ticks>\t<starttime>\t<rssKb>\t<comm>
```

`ticks` is utime + stime, `starttime` is field 22 of `/proc/<pid>/stat`, and
`rssKb` is field 24 (resident pages) multiplied by the page size and divided
by 1024. Tabs, CR and LF in `comm` are flattened to spaces; an empty `comm`
becomes `pid <pid>`.

**Flow**: one `find` for owners, a read of every `/proc/[0-9]*/stat` (control
characters flattened) and one `awk` pass that validates every row and emits
the v4 format; `YASSM_PROC_ROOT` overrides `/proc` for tests. The script
enforces caps of `8192` processes, `1 MiB` total, `4096` byte lines and `64`
byte names, and QML re-checks those plus its `8194`-line ceiling: duplicate
PIDs, malformed rows or an exceeded cap make the whole snapshot fail so QML
keeps its previous baseline.

**Guarantees**: one pass, bounded work, no partial snapshot reaches the CPU
percentage calculation; QML re-checks the marker, row count, fields and
bounds.

### 3.13 `disk-io.sh`

**Purpose**: per-process I/O counters, turned into rates by QML.

**Output**: 6 tab-separated columns:
`pid<TAB>comm<TAB>read_bytes<TAB>write_bytes<TAB>effective_uid<TAB>starttime`.
`starttime` is field 22 of `/proc/<pid>/stat` and is empty when unreadable;
tabs, CR and LF in `comm` are flattened to spaces, and an empty `comm`
becomes `pid <pid>`.

**Flow**: for every readable `/proc/<pid>`, read `/proc/<pid>/io` (only the
`read_bytes`/`write_bytes` keys), `/proc/<pid>/comm`, the effective UID from
the `Uid:` line of `/proc/<pid>/status` and the start time from
`/proc/<pid>/stat`. Processes whose `io`, `comm` or `status` is unreadable
(other users) or lacks a UID are skipped.

### 3.14 `packages.sh`

**Purpose**: count the packages the machine carries.

**Output**: `<key><TAB><count>`, one line per reading, `-1` when the tool is
not installed:

```text
pacman_explicit 277
pacman_total    1056
pacman_foreign  8
flatpak_user    0
flatpak_system  7
mise_user       55
mise_system     0
```

**Flow**: `pacman -Qe`, `pacman -Q` and `pacman -Qm` for the explicit,
complete and repository-less counts (`-Qm` lists what no repository provides:
AUR builds and packages installed from a file);
`flatpak list --user|--system` without a filter, so runtimes count too — they
are packages the machine carries, and the bar's total is about what is
installed, not about what the user picked; `mise ls --global` for the tools,
which ignores the project in the current directory and counts each tool once,
as `system` when any of its entries comes from a file under `/etc/mise`.

**Guarantees**: a missing binary prints `-1` rather than zero, so the tooltip
shows a dash instead of a count that reads as "none". The process runs on the
slow tick (10 s by default, 30 s at most) and only while the Packages source is
checked; the three tools together cost about 150 ms, mostly `mise`.

### 3.15 `updates.sh`

**Purpose**: count the pending upgrades of the three ecosystems.

**Output**: `<key><TAB><count>`, one line per ecosystem, `-1` when the check
could not be made:

```text
pacman  0
flatpak 0
mise    1
```

**Flow**: `checkupdates --nocolor` syncs into a throwaway database, so the
real `/var/lib/pacman/sync` is left untouched — a plain `pacman -Qu` would only
know what the last real sync brought, which can be days old. Exit code 2 means
"nothing to upgrade"; any other failure answers `-1`. Without pacman-contrib
the script falls back to `pacman -Qu` rather than dropping the reading.
`flatpak remote-ls --updates` answers from the cached summary, user and system
installations added together, applications only. `mise outdated --json` asks
the registries, so that call is capped at 30 s and by the remaining wall
budget, and a failure answers `-1` rather than a wrong zero; the tool names sit
at the top level of the JSON, counted by their two-space indentation.

The whole script has a **45 s wall budget** (it runs under an outer
`timeout 60` from QML): `checkupdates` (or its `pacman -Qu` fallback) gets up
to 20 s, each flatpak scope up to 10 s, `mise outdated` up to 30 s, and every
cap is reduced to the time left. A step that runs out of budget prints `-1`
rather than losing its line, so all three ecosystems still answer.
`YASSM_UPDATES_BUDGET` overrides the budget for the tests (1–45 s; other
values are ignored).

**Guarantees**: one mirror sync (the database download happens only when the
mirror published a new one) and one bounded registry call for mise, about a
second on a warm cache, all within the 45 s budget on a slow mirror or cold
cache. The process runs on its own **hourly** timer, only while the Packages
source is checked: an upgrade check belongs neither on a 10-second tick nor
on a 15-minute loop that would hammer the mirrors.

### 3.16 `brightness-paths.sh`

**Purpose**: locate the display and keyboard backlight sysfs files so QML can
read them through `FileView`s with no process.

**Output**:

```text
screen	/sys/class/backlight/apple-panel-bl/brightness	/sys/class/backlight/apple-panel-bl/max_brightness
keyboard	/sys/class/leds/kbd_backlight/brightness	/sys/class/leds/kbd_backlight/max_brightness
```

**Flow**: take the first readable backlight and the first LED whose name holds
`kbd` and `backlight`, check that the maximum is a positive integer, and print
the three paths. A missing device prints nothing, which is a normal answer.

---

### 3.17 `disk-devices.sh`

**Purpose**: list whole disks for the per-disk I/O table and flag fake or
ignored devices (`name<TAB>0` real, `name<TAB>1` ignored).

**Flow**: read `/proc/diskstats`, keep whole-disk names (`nvmeXnY`, `sdX`,
`vdX`, `mmcblkX`, `xvdX`, `dasdX`), check sysfs `hidden=1` and the udev data
file `/run/udev/data/b<major>:<minor>` for `UDISKS_IGNORE=1` or
`SYSTEMD_READY=0`. Test hooks `YASSM_SYSFS_ROOT`, `YASSM_UDEV_ROOT` and
`YASSM_DISKSTATS` let the fixture tests run without touching the host.

### 3.18 `net-procs.py`

**Purpose**: extend NET with per-process TCP throughput without root.

**Output**: one JSON array of socket rows `{inode, pid, uid, name, start,
sent, recv, established}` (bounded to 16 384 sockets, 16 384 processes, 4096
fds per process). `start` is the start time of the owning process (field 22 of
`/proc/<pid>/stat`, in clock ticks since boot); together with `pid` it names
one process run for a PID action, and it is `""` when there is no readable
owner. Uses `ss -tineH` byte counters and `bytes_sent`/`bytes_received`
continuation lines; maps socket inodes through `/proc/<pid>/fd`; unreadable
sockets fall back to the cgroup label and the owner uid is recovered from
`user-<uid>.slice` / `user@<uid>.service` when `ss` omits it. QML differences
successive samples into rates and displays the `proc` table; UDP/QUIC is not
attributed. Test hooks `YASSM_PROC_ROOT` and a fake `ss` on `PATH`.

### 3.19 `gpu-procs.py`

**Purpose**: per-process GPU engine usage and memory for extended GPU.

**Output**: one JSON object `{"slots":{"<pci-slot>":[{"name","pid","uid",
"pids","count","util","memKb","starttimes"}]},"held":{"<pci-slot>":
"asleep"|"cooldown"}}`, capped at `processLimit` (1–30, 10 by default, passed
as the second argument; `DEFAULT_LIMIT` / `MAX_LIMIT` in the script).
`starttimes` maps each PID of the row to its start time (field 22 of
`/proc/<pid>/stat`, in clock ticks since boot). Reads DRM client counters and
`drm-resident-*` memory from `/proc/<pid>/fdinfo/<fd>` and differences engine
cycles against the previous run stored privately in
`~/.local/state/yassm/gpu-procs-state.json` (0600, atomic replace);
`nvidia-smi pmon` covers NVIDIA. The collector follows the same runtime-PM
gate as the GPU readings: the widget passes the gate decision as a JSON
object keyed by the card's sysfs path (third argument), the collector fails
closed without it, and `nvidia-smi pmon` only runs inside the shared read
window, for the cards the gate allows. A card listed in `held` as `asleep` is
not queried and has no process rows; a `cooldown` card is not queried either
and the widget keeps its previous rows.
Test hooks `YASSM_SYSFS_ROOT`, `YASSM_PROC_ROOT`, `XDG_STATE_HOME` and a
fake `nvidia-smi`.

### 3.20 `systemd-stats.sh`

**Purpose**: count active and running systemd services and timers for the
system and user managers, for the LOAD **Systemd units** row.

**Output**: one tab-separated line per scope:
`scope<TAB>active_services<TAB>running_services<TAB>active_timers<TAB>running_timers`;
`scope` is `system` or `user`.

**Flow**: runs `systemctl list-units --type=service,timer --all --plain
--no-legend --no-pager` for the system scope and with `--user` for the user
scope, and counts active/running `.service` and `.timer` units with `awk`.
A non-zero `systemctl` exit prints `-1` for that scope's four counts. A
missing `systemctl`, or the outer `timeout 5` killing the script before a
scope printed, yields **no line** for that scope; QML treats a missing scope
the same as `-1`, and a negative or unreadable count as unknown, so the LOAD
rows show `--` instead of `0`. Wrapped in `timeout 5` on the QML side.

## 4. Persistent state

### 4.1 `save-history.sh`

**Purpose**: write the graph snapshot every 15 s.

**Input**: JSON on **stdin** (the older argument form is still accepted). The
snapshot only carries the series a graph surface can use: the data source is
collected, its module is on the bar with `showGraphs` or in a desktop widget
with `desktopShowGraphs`, and the data exists (swap, sensors, battery, GPU).
When no series qualifies, `BarWidget` skips the write entirely.

**Limit**: 1 MiB. Beyond that the script refuses and reads at most one byte
past the limit (no full load).

**Flow**

1. Refuse an empty or oversized payload.
2. `umask 077`; refuse a linked state directory; create it and make it 700.
3. Write to a `mktemp` inside the directory, `chmod 600`, then `mv -f` onto
   `history.json`.

**Guarantees**: a reader never sees a half-written file; an existing link at
the destination is replaced, not followed; the content stays private.

### 4.2 `load-history.sh`

**Purpose**: read the snapshot back when the shell starts.

**Input**: path to `history.json`.

**Output**: the JSON on stdout, or nothing.

**Flow**

1. Refuse an empty path, a link (`-L`) or a non-regular file.
2. Refuse a size above 256 KiB (`stat`).
3. Read with `timeout 5 dd iflag=nofollow bs=65536 count=4`: O_NOFOLLOW closes
   the race between the check and the read, and the byte count bounds the
   stream.

**QML side**: `restoreHistories` ignores invalid JSON, a file from another
boot, or a file older than the chosen window; otherwise it shifts the
series by the downtime and keeps the newest sample on the right.

### 4.3 `alerts-log.sh`

**Purpose**: append an alert to the short history (200 lines max).

**Input**: `<key> <label>`.

**Flow**

1. Clean and bound: lower-case key (≤ 32), label without tabs or newlines
   (≤ 512).
2. Refuse a linked state directory, create it as 700.
3. Exclusive `flock` on the state **directory** itself (`exec
   9<"${state_dir}"; flock -x -w 5 9`, 5 s max wait; skipped when `flock` is
   not installed): two bars cannot lose a line during rotation. There is no
   lock file.
4. Append `<epoch><TAB><key><TAB><label>` with `dd oflag=append,nofollow
   notrunc`.
5. Rotation: read the **last 256 KiB** with `dd iflag=nofollow`, keep the last
   200 lines, write to `mktemp`, `chmod 600`, `mv -f`.

**Limits**: `flock` is advisory (only cooperating writers are serialised); it
is taken on the already-validated 700 state directory's file descriptor, so
there is no extra lock path to race with a symlink.

### 4.4 `settings-export.sh`

**Purpose**: write the exported settings JSON to the file the user chose.

**Input**: `<path>`, payload on stdin.

**Flow**: refuse an empty or trailing-slash path, a link, a directory or an
existing special file; require the parent directory; cap the payload at
256 KiB; write through an exclusively created file in the target directory,
`chmod 600`, then `mv -f` (atomic rename).

**Guarantees**: a user-selected path, no unbounded payload, no link followed,
private file, atomic replacement.

### 4.5 `settings-import.sh`

**Purpose**: read the settings file the user chose.

**Input**: `<path>`.

**Output**: the JSON on stdout.

**Flow**: refuse empty, linked or non-regular paths; refuse a file over
256 KiB; read with `timeout 5 dd iflag=nofollow bs=65536 count=4`.

**Guarantees**: O_NOFOLLOW, regular file, bounded size. QML checks the envelope
and every value (types, numeric bounds, choices, nested map/list shapes,
prototype keys), applies only after confirmation, reports in the dialog what a
guardrail changed, and never executes imported commands.

---

### 4.6 `record-write.sh`

**Purpose**: opt-in long-term recorder. Called by `BarWidget` as
`record-write.sh <samples|processes> <session> <header> <max_bytes>
<retention_days>`; stdin carries CSV lines (≤ 1 MiB). Requires `zstd`, runs it
single-threaded at level 1 (`-q -1 -T1 --no-check -c`), appends an independent
compressed frame to a private file under
`~/.local/state/yassm/recorder/` with `O_APPEND|O_NOFOLLOW` + fsync. The active
stream rotates when it reaches half the size budget, so a single long session
also splits into prunable segments; files are removed by age and oldest-first
by size before each append, keeping the directory total within `max_bytes`.
Refuses linked state paths and invalid arguments.

## 5. Reports and actions

### 5.1 `alerts-view.sh`

**Purpose**: full report opened by the Alerts click.

**Output**: a temporary file handed to the pager (`bat` when present,
otherwise `less -R +G`, otherwise `cat`).

**Content**

1. Last hour of the journal (`journalctl -b -p 3 --since=-1h`).
2. Failed systemd units (system), with 20 journal lines per unit.
3. Same for the user manager.
4. Zombies from `alerts.sh zombie`, reformatted.
5. Last ten alerts from the history, with the epoch validated (1–12 digits)
   and the message truncated.

**Guarantees**: the history is read with `dd iflag=nofollow` over its last
256 KiB before `tail`; a malformed row is ignored, not interpreted.

### 5.2 `sensors-view.sh`

**Purpose**: `sensors` report in a floating terminal.

**Flow**: take focus (`hyprctl`), run `grc --colour=on sensors` when `grc` is
present (falling back to raw `sensors` if grc fails), wait for Enter. When
`sensors` is missing, print the installation hint.

### 5.3 `sensors-open.sh`

**Purpose**: launch `sensors-view.sh` in a terminal tagged
`org.omarchy.yassm-sensors`, then give it the keyboard (two attempts one
second apart, since the window can map late).

### 5.4 `launch-app.sh`

**Purpose**: launch a `.desktop` entry chosen in the click picker.

**Input**: application id (file name without `.desktop`).

**Validation**: `^[A-Za-z0-9_+][A-Za-z0-9._+-]*$` — never a path.

**Flow**

1. Look for `<id>.desktop` in `XDG_DATA_HOME/applications`, then in each
   `XDG_DATA_DIRS/applications`.
2. Read `Exec=` (≤ 4096 characters) and `Terminal=` (≤ 16).
3. Strip field codes (`%f`, `%U`…) from the command.
4. Terminal entry → `omarchy-launch-tui` with already-split words (no shell);
   otherwise `uwsm-app -- gtk-launch <id>.desktop`.

### 5.5 `list-apps.sh`

**Purpose**: feed the Settings application picker.

**Output**: `id<TAB>name`, sorted by name.

**Flow**: walk the `applications` directories user-first then system, skip
duplicate ids, `NoDisplay=true` or `Hidden=true` entries, and empty names. The
name is truncated to 256 characters.

### 5.6 `command-open.sh`

**Purpose**: run the custom command of a click inside a terminal.

**Input**: `[--no-wait] <command…>`.

**Flow**

- With the wait: `omarchy-launch-or-focus-tui --app-id=org.omarchy.yassm-command
  bash command-view.sh "$@"`; `command-view.sh` runs it and waits for Enter.
- Without the wait: `omarchy-launch-tui --app-id=… bash -lc "$*"` (the launcher
  rebuilds its command line without quoting, so pass straight to the
  terminal).
- Take focus twice (the window maps late).

**Note**: this is the only place where a user-typed string is executed by a
shell. The text comes from Settings, never from an external source.

### 5.7 `command-view.sh`

**Purpose**: run the command and keep the output readable.

**Flow**: `bash -lc "$*"` (failure tolerated), then "Press Enter" /
"Appuyez sur Entrée" according to `LANG`, then `read`.

---

### 5.8 `pid-action.py`

**Purpose**: inspect a process or an App-mode PID group and signal it safely.

**Commands**: `inspect <pid>` returns JSON `{uid,name,command,starttime}`;
`inspect-group <pid>...` returns `{uid,members:[...],gone:[...]}`;
`signal <pid> <starttime> <TERM|KILL>` opens a pidfd, verifies the start time
and current-user ownership and calls `pidfd_send_signal`;
`signal-group <TERM|KILL> <pid> <starttime>...` verifies every member before
signalling any. A missing (empty) start time names no process run and is
refused as invalid arguments; zero is valid (PID 1 starts at tick 0).
`inspect` and `inspect-group` return the live start time. Exit codes: 0
success, 2 gone or reused PID, 3 invalid arguments, 1 other failure. No
elevation path.

### 5.9 `open-settings.sh`

**Purpose**: open the YASSM settings panel through the running shell's IPC
(`omarchy-shell io.github.jotenakis2.yassm open`). Installed as
`~/.local/bin/yassm-settings`.

### 5.10 `install-open-settings.sh`

**Purpose**: install the CLI launcher (`~/.local/bin/yassm-settings`), the
desktop entry `yassm-settings.desktop` and the YASSM icon. It never edits the
Hyprland configuration; it prints the keybinding example instead.

## 6. Quality: `check.sh`

`check.sh` is the local (and CI) gate. It runs, in order:

1. `omarchy plugin validate .`;
2. `bash -n` on every script;
3. the **real** ShellCheck (`--enable=all`, `-x`, `-P SCRIPTDIR`), with an
   explicit refusal of a compatibility-mode ShellCheck;
4. the Node tests: graphs, history restore, stats, process mode, hardening,
   GPU detection/multi-card, mounts, disk devices/filter, power RAPL, recorder,
   net/gpu per-process fixtures, block widths, sensors, desktop geometry,
   settings panel, i18n tables, PID actions and regression guards;
5. version consistency (`manifest.json`, `README.md`, `README-fr.md`) and the
   id matching the directory name;
6. script contracts: `detect-gpu.sh` JSON, `temperature.sh` format, no sensor
   mirrors, `history.json` write/read round trip;
7. `qmllint` on `lib/` (zero warnings) and on the widgets (only the expected
   Quickshell warnings are tolerated);
8. refusal of unqualified `Color.` (Qt 6.12 shadowing).

---

## 7. Shared invariants

| Invariant | Implementation |
| --- | --- |
| Short-lived process, never a daemon | each script exits; QML wraps it in `timeout` |
| Bounded input | `dd iflag=nofollow` + `bs`/`count`, `head -c`, `tail -c`, `stat` |
| Atomic writes | `mktemp` in the target directory, `chmod 600`, `mv -f` |
| Private state directory | `umask 077`, refuse a linked directory, `chmod 700` |
| No implicit shell | direct argv; only `command-*-.sh` runs user text |
| Stable output | tab-separated or one-line JSON, fields validated on the QML side |
| No network unless opt-in | `wan-lookup.sh` (ipinfo.io) and the `ping.omacom.io` ping, both off by default |

---

## 8. Running a script by hand

```bash
cd ~/.config/omarchy/plugins/io.github.jotenakis2.yassm

bash scripts/temperature.sh
bash scripts/alerts.sh all
bash scripts/system-age.sh
bash scripts/deps.sh
bash scripts/systemd-stats.sh
bash scripts/wifi-freq.sh wlan0
bash scripts/net-session.sh read
bash scripts/power-state.sh read
bash scripts/load-history.sh "${XDG_STATE_HOME:-$HOME/.local/state}/yassm/history.json"

# Writes (temporary state directory, so the real one is untouched):
XDG_STATE_HOME=$(mktemp -d) bash scripts/save-history.sh <<< '{"savedAt":1,"series":{}}'
XDG_STATE_HOME=$(mktemp -d) bash scripts/alerts-log.sh service "test"
```

The executable bit is not uniform, so prefixing with `bash` avoids surprises.

---

## 9. Adding a script: checklist

1. Header `#!/usr/bin/env bash`, `# shellcheck enable=all`,
   `set -euo pipefail`.
2. Validate the input (regex, length, file type) before any use.
3. Bounded read: `dd iflag=nofollow` or `head -c` / `tail -c`.
4. Atomic write: `mktemp` in the target directory, `chmod 600`, `mv -f`.
5. Document the output (tabs or one-line JSON), never free multi-line text
   into QML.
6. `timeout` on the QML side, as short as possible.
7. Add it to `bash -n` and ShellCheck in `check.sh`, plus a guard in
   `tests/regressions.test.mjs`.
8. `chmod 755` to stay consistent with the rest of the repository.
