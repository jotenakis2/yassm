# YASSM — Performance

**English** | [Français](performance-fr.md)

YASSM is a bar widget: it must stay invisible in `top` as much as on screen.
This page records how it was measured, what it costs, and why.

All numbers below were produced on the reference machine, idle, with no
tooltip open and the screensaver/locking disabled.

| | |
| --- | --- |
| Machine | Apple M2 Pro, 12 cores (aarch64) |
| OS | Omarchy 4.0.3 |
| Shell | Quickshell 0.3.2 |
| Kernel | 7.1.12 |
| YASSM | 1.21.x |

The figures below were taken on that host with YASSM 1.21.x. Version 2.0.0
requires Omarchy 4.5+ and keeps the same fast/slow cadence; the desktop stacks
add no sampler, only one content rebuild per visible stack per fast tick. The
idle figures assume the default configuration, with every source collected, as
in the original run.

## TL;DR

- **No resident process.** Every helper script is transient.
- **Overhead ≈ 0.8 points of one core** (≈ 0.07 % of the machine's 12-core
  capacity) at the 1 s measurement point, dropping to ≈ 0.4 points at 5 s;
  the default refresh is now 2 s, which lowers the update path roughly
  proportionally.
- **YASSM's absolute cost** when enabled is ≈ 1.4 points of one core
  (≈ 0.12 % of the machine), most of which is the bar update itself.
- **~13 script spawns per minute** when idle with the default 10 s slow
  sampling (temperature and disk), plus one alert check per minute; Wi-Fi
  frequency and CPU frequency only run while their tooltip is open;
  while the CPU tooltip is open it runs on the **Fast** tick.
- **Per-process disk I/O only runs while the DISK tooltip is open**
  (extended data): 13 ms per sample for ≈120 readable processes, at each
  Fast tick, and nothing once the tooltip closes. The CPU and RAM process
  tables follow the same cadence while their tooltip is open.
- **New collectors are on-demand or opt-in.** Per-process NET (`net-procs.py`,
  ≈ 52 ms per run) runs only while extended NET is open; per-process GPU
  (`gpu-procs.py`, ≈ 55 ms per run) only while extended GPU is open; the
  long-term recorder is off by default and runs only when enabled. GPU reads
  and the per-process GPU collector follow runtime PM and skip a suspended
  card, so they do not wake a sleeping GPU; an asleep card has no process
  rows, and a card in cooldown keeps its previous rows.
- **No battery polling**: UPower and NetworkManager are event-driven over
  D-Bus; only the cycle count is re-read once an hour.

## How it was measured

### Shell process

CPU is the sum of the runtime of **every** thread of the `quickshell`
process, read from `/proc/<pid>/task/*/schedstat` (nanoseconds), not from the
main thread alone and not from `top`'s sampling. Wakeups are the sum of
`voluntary_ctxt_switches` and `nonvoluntary_ctxt_switches` in
`/proc/<pid>/status`.

Each state was sampled over two 90–120 s windows, alternating A/B, and
averaged. Alternating matters: the shell also runs other plugins and the
machine has background activity, so single windows drift by a few tenths of
a point.

```bash
pid=$(pgrep -x quickshell | head -1)
sum=0
for f in /proc/$pid/task/*/schedstat; do read -r v _ <"$f"; sum=$((sum + v)); done
echo "$sum"   # repeat after N seconds: CPU% = delta / (N * 1e9) * 100
```

### Scripts

Each script was run 10 times and its **child CPU time** (user + system) was
summed with Python's `os.times()`, which is more precise than wall-clock for
short-lived processes. Wall time was cross-checked with `hyperfine`.

```python
import os, subprocess
u = s = 0.0
for _ in range(10):
    before = os.times()
    subprocess.run(["./scripts/temperature.sh"], stdout=subprocess.DEVNULL)
    after = os.times()
    u += after.children_user - before.children_user
    s += after.children_system - before.children_system
print((u + s) / 10 * 1000, "ms CPU/run")
```

## Shell overhead

| Scenario | `quickshell` CPU (1 core) | Wakeups / min |
| --- | --- | --- |
| Without YASSM | 0.60 % | ~1 120 |
| With YASSM, 1 s refresh | 1.20 % | ~1 950 |
| With YASSM, 5 s refresh | 0.80 % | ~1 680 |
| **Overhead at 1 s** | **+0.60 points** | **+830** |
| **Overhead at 5 s** | **+0.20 points** | **+560** |

The overhead is **0.05 % of the machine's total capacity** at 1 s
(0.60 points of one core out of 12 cores) and **0.017 %** at 5 s. For
reference, YASSM's absolute footprint when enabled is 1.20 % of one core,
i.e. 0.10 % of the machine. These figures were measured at 1 s; the default
refresh is 2 s now (Fast sampling, 1–5 s), where the update path costs less,
roughly proportionally.

The cost is dominated by the bar update path — four `/proc` reads, binding
updates and text layout for the visible modules — driven by the **Fast
sampling** slider (1–5 s, default 2 s). That is why the slider has such a
visible effect: at 5 s the shell drops by a third against the 1 s
measurement.

Wakeups follow the same curve: +830/min at 1 s (≈ 14/s), +560/min at 5 s.

## Script costs

Idle state (no tooltip), reference machine:

| Script | CPU / run | Frequency | CPU / minute |
| --- | --- | --- | --- |
| `temperature.sh` (temperatures + fans) | 18 ms | 6×/min | 108 ms |
| `alerts.sh` (systemd + zombies) | 21 ms | 1×/min | 21 ms |
| `findmnt` (local filesystems) | 1 ms | 6×/min | 6 ms |
| Battery cycle count (`sysfs`) | < 1 ms | 1×/h | < 0.1 ms |
| **Total** | | | **≈ 135 ms/min** |

≈ 135 ms of CPU per minute is **0.23 % of one core** (0.019 % of the
machine). Packages and updates are not part of this idle total: they only run
while a Packages surface is shown or hovered. None of these processes stays
alive between runs.

On demand only:

| Action | Cost | When |
| --- | --- | --- |
| `proc-snapshot.sh` | ~15 ms | CPU tooltip open, at the bar cadence (stat lines + owner table) |
| `cpu-freq.sh` | 5 ms | CPU or battery tooltip open, Fast (frequencies + system power) |
| `/sys/class/drm/*/device/gpu_memory` | < 1 ms | GPU tooltip open, Slow |
| `/sys/class/drm/*/device/agx_stats` | < 1 ms | GPU source checked, Fast (Apple Silicon) |
| `ps -eo … rss` | ~13 ms | RAM tooltip open, at the bar cadence |
| `disk-io.sh` | 12 ms | DISK tooltip open, at the bar cadence |
| `detect-gpu.sh` | < 5 ms | every 60 s while the GPU source is enabled (re-checks the card topology) |
| `disk-devices.sh` | < 1 ms | once/startup when the DISK source is enabled |
| `net-procs.py` | ~52 ms | extended NET tooltip open, 250 ms warm-up then at the bar cadence |
| `gpu-procs.py` | ~55 ms | extended GPU tooltip open, 250 ms warm-up then at the bar cadence; follows the GPU runtime-PM gate (an asleep card has no rows, a cooling-down card keeps its previous rows) |
| `record-write.sh` | bounded zstd append | only while the opt-in recorder is enabled (fast/30 s streams) |
| `ip -4 -o addr` | 1 ms | each NET tooltip open |
| `wifi-freq.sh` | 9 ms | NET tooltip open, Fast (wireless) |
| `/proc/net/wireless` | < 1 ms | NET tooltip open, Fast (wireless) |
| `curl https://ipinfo.io/json` | one HTTPS request, capped at 4 KiB | only with **Public address lookup (ipinfo.io)** enabled; NET tooltip open, cache 5 min or uplink change |
| `ping` the gateway | one packet | NET tooltip open, at the Slow interval |
| `ping ping.omacom.io` | one packet | only with **External latency probe (ping.omacom.io)** enabled; same cadence |
| `system-age.sh` | 12 ms | on first Uptime content (bar tooltip or desktop bubble; install and last-update dates), restarted after a pacman transaction |
| `packages.sh` | 150 ms | Slow tick, only while the Packages segment, desktop bubble or hover consumes it (mostly `mise`) |
| `updates.sh` | ~1 s (a mirror database download when one changed; up to 30 s with a cold `mise` registry cache, 45 s total wall budget) | hourly, only while a Packages surface is shown or hovered |
| `deps.sh` | 3 ms | on first need (Settings panel or Alerts warning) |
| `getent passwd` | 1 ms | on first tooltip/desktop content (process owners) |
| `systemd-stats.sh` | two `systemctl list-units` queries (system and `--user`) | LOAD tooltip or desktop bubble with **Systemd units** on, at the Slow interval |

## Total

| Component | Points of one core | Share of the 12-core machine |
| --- | --- | --- |
| Shell update path (1 s, measured) | +0.60 | 0.05 % |
| Idle scripts | +0.23 | 0.019 % |
| **Total overhead** | **≈ +0.83** | **≈ 0.07 %** |

At the 5 s refresh the total overhead falls to ≈ 0.4 points of one core
(≈ 0.03 % of the machine). The default refresh is 2 s; these totals are the
1 s measurement point, and raising the interval lowers the shell part.

## Why it stays cheap

- **One sampler for the whole shell.** `lib/SystemMetrics.qml` is a singleton:
  multi-monitor setups share the same `/proc` reads and the same timers.
- **Collection-aware sampling.** Every sampler is registered by reference list
  and only runs while its source is checked in Data. Unchecking a source stops
  its file reads and timers entirely. Hiding a bar segment does not stop it;
  a desktop stack that the screen cannot show — another workspace, a window
  over it, the output off, the lock screen — drops its detail samplers until
  it is back. Graph histories keep running either way: they follow the Data
  sources, not the surface.
- **On-demand details.** Process lists, CPU frequency and LAN addresses (WAN
  only with the opt-in lookup) are fetched when the tooltip opens, not in the
  background, and frequency sampling stops as soon as the tooltip closes. PSI
  rides the fast tick, but only while a surface shows it: an open bubble, or a
  desktop stack carrying the pressure tables.
- **No polling where the system can push.** Battery state, health, SSID and
  link state come from UPower and NetworkManager over D-Bus.
- **Graphs are nearly free.** A tooltip graph costs one array push per tick
  (≈10 µs) and a glyph rebuild (≈0.05 ms), and only while the tooltip is open.
  The disk and battery graphs need a filled minute, so `/proc/diskstats` is now
  read at the fast tick while the DISK source is checked in Data (< 1 ms) and
  the battery flow comes from UPower properties already in memory.
- **The desktop stacks add no sampler.** They reuse the collected module data:
  one content rebuild per fast tick for each visible stack, covering all of its
  modules (≈0.05 ms each, no process), and one a minute when a window covers
  it. Occlusion is computed from Hyprland's client geometry, with no polling
  process.
- **Routes re-read on change, not every second.** `/proc/net/route` and
  `/proc/net/ipv6_route` are only read when NetworkManager reports a link
  appearing, disappearing or changing state, when the NET tooltip opens, and
  on the Slow tick as a safety net; the Fast tick reads `/proc/net/dev` alone.
- **Cheap paths for `/proc`.** Anything that can be a plain file read
  (`/proc/stat`, `meminfo`, `loadavg`, `net/dev`, `pressure/*`, `diskstats`,
  `uptime`, zswap state, and the screen/keyboard backlights) is read with a
  `FileView`, with no process spawn; the backlights are refreshed every 5 s.
- **Transient scripts, with timeouts.** `findmnt`, `ps`, `alerts.sh` and
  `temperature.sh` are wrapped in `timeout` so a dead network mount or a
  stuck systemd query cannot freeze the widget.
- **Scripts kept lean.** The temperature scan batches device symlink
  resolution in a single `readlink` call (30 ms → 18 ms), and `alerts.sh`
  scans zombies with `ps` + `awk` instead of a bash loop over `/proc`
  (82 ms → 21 ms).

## Accepted costs

- The refresh interval is the design point: a system monitor that updates
  on the Fast sampling slider (1–5 s, default 2 s). Raising it to 5 s cuts
  the shell overhead roughly proportionally.
- A live tooltip is not free: the CPU and RAM tables (and the disk I/O one)
  sample at the bar cadence while open. Measured on the whole shell process
  (bar, clock and every plugin — not YASSM alone) with the CPU tooltip held
  open at 1 s: 2.95 % of one core against 1.10 % with the pointer away, so the
  open tooltip adds ≈1.85 points, ≈19 ms per second for the process snapshot
  and its owner table. Everything stops when the pointer leaves. The LOAD
  top lists reuse the same snapshots: they wake while the LOAD tooltip is open,
  or every 5 s for a desktop LOAD bubble whose top switch is on. YASSM's own
  share of that 1.10 % baseline is ≈0.6–0.9 point: removing the widget from
  the bar brings the shell back to 0.03–0.18 %.
- RSS is not reported here: the shell process is shared with every other
  plugin and its resident size fluctuates by more than YASSM's own footprint
  (a few MB of QML objects and one 20-line tooltip model), so any isolated
  number would be noise.
