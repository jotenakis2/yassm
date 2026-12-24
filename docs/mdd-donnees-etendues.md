# YASSM — Extended data model (MDD)

**English** | [Français](mdd-donnees-etendues-fr.md)

**Purpose:** reference inventory of all information added or changed by
**Extended data** (`showExtended`), for the **12 `dataModules` sources**.

**Verified on:** `2.5`, 17 December 2026.
**Reference files:** `TooltipContent.qml`, `lib/SystemMetrics.qml`,
`BarWidget.qml`, `SettingsPanel.qml`, `DesktopWindow.qml`, `lib/Format.qml`,
`lib/I18n.qml`, `scripts/*.sh`.

> This document describes what the code actually displays today, including
> where the README summary is older than the code (§ 5).

---

## 1. Scope, vocabulary and conventions

### 1.1 What "Extended data" is

A set of lines, sections, columns and extra table columns displayed in a
module's content (bar tooltip or desktop widget bubble) when the module's
extended flag is active. The content is built by
`TooltipContent.content(segment, withProcesses)`:

- **bar**: `withProcesses = true` — process tables are included;
- **desktop**: `withProcesses = true` (`DesktopWindow.qml`) — process tables
  are included on both surfaces (the other extended rows remain).

Graphs, thresholds, colours, ticks and a source's base sampling are not
extended data: they have their own settings.

### 1.2 Resolving the extended flag

Each surface has a historical global flag and a per-module choice map:

| Surface | Historical global flag | Default | Per-module map |
| --- | --- | --- | --- |
| Bar tooltips | `extendedTooltips` (`root.showExtended`) | `true` | `extendedModules` |
| Desktop widgets | `desktopExtended` | `false` | `desktopExtendedModules` |

Resolution in `BarWidget.qml`:

```text
extendedFor(module) =
    map[module] present ? map[module] === true : showExtended
desktopExtendedFor(module) =
    map[module] present ? map[module] === true : desktopExtended
```

Then `TooltipContent.content()` replaces `showExtended` with that effective
choice for the rendered module; the segment keys `netDown`, `netUp` and
`netOffline` are mapped to the `net` module, and `diskRead` / `diskWrite` to
`disk` (DISK Single off splits the bar I/O segments like NET; each split
tooltip is titled `DISK R` or `DISK W`, keeps only its direction's live rate,
graph, extended disk column and process column, and ignores the mirror plot).

**Absolute rule:** a source must be checked in `dataModules` to be sampled and
displayed. Extended choices never bypass this master switch.

**Modules offered in Settings → Extended data submenu:**
`cpu`, `load`, `memory`, `swap`, `gpu`, `disk`, `net`, `power`, `packages`
(order of `extendedModuleKeys`). `uptime`, `temp` and `alerts` are not listed
there and have no extended fields (§ 3.1, § 3.10 and § 3.12).

### 1.3 Scope of extended sampling

The extended flag mainly drives **rendering**. A few expensive samples are only
armed when a module is extended and hovered/exposed:

- `wants(module, hovered)` = `collects(module) && ((extendedFor(module) && hovered) || (desktopExtendedFor(module) && desktop(module)))`.
  It arms: CPU frequencies, PSI pressure (if any of `load`, `cpu`, `memory`,
  `disk` is extended and active) and Swap details (`swapDetailEnabled`).
- `setDiskIoUser` is armed by `wants("disk", hovered)`: a hovered extended bar
  DISK tooltip or an exposed desktop DISK bubble (per-process I/O).
- Other values exist as soon as the source is collected, or as soon as a
  dedicated option is active, even if their **display** is reserved for extended
  mode.

| Property / sample | Source | Cadence / arming |
| --- | --- | --- |
| `coreFreqMhz[]` | `scripts/cpu-freq.sh` → `/sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq` (kHz ÷ 1000 → MHz) | fast tick (`fastIntervalMs`, 2 s default) while `cpuFreqEnabled` (`wants("cpu", hover)`) |
| `cpuPressure10/60/300`, `memoryPressure*`, `memoryPressureFull*`, `ioPressure*`, `ioPressureFull*` | `/proc/pressure/cpu`, `/proc/pressure/memory`, `/proc/pressure/io` (`some` / `full`, `avg10`, `avg60`, `avg300`) | fast tick while `pressureEnabled` (`wants` of `load`, `cpu`, `memory` or `disk`) |
| `diskReadKib`, `diskWriteKib` (+ histories) | `/proc/diskstats`, whole disks only (nvmeXnY, sdX, vdX, mmcblkX, xvdX, dasdX), 512-byte sectors ÷ elapsed time → KiB/s | fast tick while `diskEnabled` (the `disk` source collected) |
| `diskProcesses[]` | `scripts/disk-io.sh` → `/proc/<pid>/io` (`read_bytes`, `write_bytes`), `/proc/<pid>/comm` and the effective UID from `/proc/<pid>/status`; deltas ÷ elapsed time, one row per PID, sorted by total rate, capped at `maxProcesses` / `desktopMaxProcesses` (10 by default) | Process launched on hovering the bar DISK tooltip or exposing a desktop DISK bubble when disk extended is active; refreshed every `refreshInterval` seconds (Fast sampling setting, 1–5 s, default 2 s), plus a second baseline reading after 250 ms |
| `swapDevices[]` | `/proc/swaps`: name, type, KiB size, KiB used; `zram = name.startsWith("/dev/zram")` | slow tick (`slowIntervalMs`, 10 s default) while `swapDetailEnabled` |
| `zramStats{name}` | `/sys/block/<zram>/mm_stat`: `orig_data_size`, `compr_data_size`, `mem_used_total` (bytes ÷ 1024 → KiB; rendering uses `memKb` as compressed) | slow tick while `swapDetailEnabled` |
| `zswapOriginalKb`, `zswapCompressedKb`, `zswapEnabled` | `/proc/meminfo` (`Zswapped:`, `Zswap:`) and `/sys/module/zswap/parameters/enabled` | `/proc/meminfo` on the fast tick; zswap parameter re-read on the slow tick / on arming |
| `memoryBuffersKb`, `memorySharedKb`, `kernelTotalKb` | `/proc/meminfo`: `Buffers`, `Shmem`, and `max(0, Slab − SReclaimable) + KernelStack + PageTables + VmallocUsed + Percpu` | fast tick while `memoryEnabled` |
| `kernelPercent` | `/proc/stat`: `(system + irq + softirq)` delta ÷ total delta × 100 | fast tick while `cpuEnabled` |
| `gpuPowerMw` | `/sys/class/drm/card*/device/agx_stats`, field `power_mw` (mW) | `gpuSampleInterval` (fast for `agx`), while `gpuEnabled` and `gpuKind === "agx"` |
| `gpuTemperatureC` (AGX) | `/sys/class/drm/card*/device/agx_stats`, fields `temperature_raw` and `temperature_scale`: `raw / (scale × 64)`, accepted in `[0, 150]` °C; hwmon `temp*_input` stays the `/ 1000` path for other cards | `gpuSampleInterval` (fast for `agx`), while `gpuEnabled` and `gpuKind === "agx"` |
| `powerAverageW`, `powerAverageAt` | exponential average of pack flow (out or in depending on charging), 15-minute time constant, recomputed from `batteryPowerNowW` (sysfs `power_now`) or `batteryPowerW` (UPower `changeRate`) | fast tick while `batteryEnabled && hasBattery`; reset on charger/charging state changes |
| `batteryTemperatureC` | `/sys/class/power_supply/<nativePath>/temp` (tenths of °C ÷ 10); fallback to a `temperatures` sensor whose name contains `batt` | FileView + re-read every 60 s while the path exists and `batteryEnabled` |
| `batteryCycles` | `/sys/class/power_supply/<nativePath>/cycle_count` | FileView + hourly re-read (1 h) while the path exists |
| `batteryEnergyCapacityWh`, `batteryHealth`, `batteryEnergyWh` | UPower: `energyCapacity` (`EnergyFull`), `healthPercentage`, `energy` | reactive properties of the battery device |
| `screenBrightness*`, `keyboardBrightness*` | `scripts/brightness-paths.sh` discovers paths and maxima once (`/sys/class/backlight/*`, `/sys/class/leds/*kbd*backlight*`); FileViews re-read them | discovery at startup; re-read every 5 s while `hasBrightness` |
| `updatesPacmanNames[]`, `updatesFlatpakNames[]`, `updatesMiseNames[]` | `scripts/updates.sh` (same listings as the counters) | hourly timer while `packagesEnabled`, refreshed when the PACKAGES bubble opens (60 s throttle), and forced after a pacman transaction / `pacman.log` settles (4 s debounce) |
| `installDate`, `installEpoch`, `updateDate` | `scripts/system-age.sh`: first `pacman.log` transaction / birth of `/` / `base` package `INSTALLDATE` for installation; last `[ALPM] starting full system upgrade` or `[ALPM] upgraded …` line for the update | first use (first Uptime tooltip or exposed desktop bubble) and restarted after a pacman transaction (`pacman.log` changed, 4 s debounce) |
| `gatewayV4`, `networkInterface` | `/proc/net/route` (IPv4 default route, UP flag, lowest metric, excluding `lo`, little-endian hex) and `/proc/net/ipv6_route` (IPv6 fallback) | re-read on NetworkManager link change, on the slow tick if `networkEnabled`, and when the NET tooltip opens |
| `wifiLevel` | `/proc/net/wireless` (active interface level), fallback to `iw` `signal` in `wifi-freq.sh` | fast tick while `wifiDetailEnabled && activeWifi` (armed as soon as NET is hovered/exposed, regardless of extended) |

---

## 2. Overview of the 12 sources

| # | Source (`dataModules`) | UI label | Per-module extended choice | Contribution of Extended data |
| --- | --- | --- | --- | --- |
| 1 | `uptime` | Uptime | **no** | No extended fields: the tooltip always shows `Time since install` / `Install date` / `Last update` identically on both surfaces; time since boot remains the module's value/title |
| 2 | `packages` | Packages | yes | Names of pending updates under each ecosystem (20 max total, + counter of the rest) |
| 3 | `cpu` | CPU | yes | Per-core frequencies (Text mode), CPU PSI `some`, `kernel` row in `proc` |
| 4 | `load` | Load | yes | Two PSI tables: `some` (CPU, RAM, disk) and `full` (RAM, disk) |
| 5 | `gpu` | GPU | yes | GPU power (AGX only) and temperature, single `data` section with all GPU rows visible on desktop when extended |
| 6 | `memory` | RAM | yes | Buffer, Shared, `htop` column (bar), RAM PSI `some`/`full`, `kernel` row in `proc` |
| 7 | `swap` | Swap | yes | Device table, zram and zswap sections with compression lines and ratio |
| 8 | `disk` | Disk | yes | I/O rates, I/O PSI `some`/`full` table, per-process I/O (bar) |
| 9 | `net` | Network | yes | IP Gateway, interface name, Wi-Fi power (dBm); WAN flag on desktop extended; desktop layout one entry per line |
| 10 | `temp` | Sensors | **no** | No extended fields |
| 11 | `power` | Power | yes | Battery: smoothed rate, estimated runtime, temperature, max energy, cycles, health. Machine: screen and keyboard brightness |
| 12 | `alerts` | Alerts | **no** | No extended fields |

---

## 3. Details per source

### 3.1 `uptime` — Uptime

**Extended choice:** **no** (not in `extendedModuleKeys`; no
`ctx.showExtended` in `uptimeTooltip`). The tooltip is identical in the bar and
on the desktop, with no specific compact view.

Normal mode always displays three rows, in this order:

| Displayed item | `SystemMetrics` property/properties | Format / unit | Source / calculation | Conditions and surface |
| --- | --- | --- | --- | --- |
| `Time since install` / `Installé depuis` | `installEpoch` | `N day(s)` / `N jour(s)` (i18n singular/plural) or `unknown` / `inconnu` if the epoch is missing/invalid | `ageDays = max(0, floor((Date.now()/1000 − installEpoch) / 86400))` | Always displayed, bar and desktop. |
| `Install date` / `Date d'installation` | `installDate` | localized short date or `unknown` / `inconnu` | `scripts/system-age.sh`, length ≤ 24 | Always displayed, bar and desktop. |
| `Last update` / `Mise à jour` | `updateDate` | localized short date or `unknown` / `inconnu` | Last `[ALPM] starting full system upgrade` or `[ALPM] upgraded …` line of `pacman.log` (via `system-age.sh`), length ≤ 24 | Always displayed, bar and desktop. |

- Time since boot (`uptimeSeconds`) is **not** a tooltip row: it is already
  displayed as the module's value (bar segment
  `formatUptime(metrics.uptimeSeconds)` and desktop widget title value through
  `moduleValue("uptime")`).
- `installDate`, `installEpoch` and `updateDate` come from
  `scripts/system-age.sh`, run on first use (first Uptime tooltip or exposed
  desktop bubble) and restarted after a pacman transaction; `installDate` is
  also used by the PACKAGES block (`Last pacman update`).
- Values are right-aligned, without colons, on both surfaces.

### 3.2 `packages` — Packages

**Extended choice:** yes. **Default:** bar `true`, desktop `false`.

| Displayed item | `SystemMetrics` property/properties | Format / unit | Source / calculation | Conditions and surface |
| --- | --- | --- | --- | --- |
| Names of pending updates, under each ecosystem row (`pacman`, `flatpak`, `mise`) | `updatesPacmanNames[]`, `updatesFlatpakNames[]`, `updatesMiseNames[]` | Text, one line indented by two spaces per package; name truncated to 30 characters (`29 + …`) | `scripts/updates.sh`: first field of `checkupdates --nocolor` (or `pacman -Qu` fallback), `flatpak remote-ls --updates --columns=application` (user + system), top-level keys of `mise outdated --json`. Each list is capped at 200 names in the script and at parsing; control characters stripped, `trim`, length ≤ 120 before display truncation | Shown if `showExtended`, under the corresponding ecosystem counter row. Bar and desktop. |
| `… +N` | `updatesPacman`, `updatesFlatpak`, `updatesMise` and the lists above | Small dim text `… +N` | `nameLimit = 20` names shown in total, in order pacman → flatpak → mise. `N = max(0, pendingCount − shownCount)` where `pendingCount` = sum of pending counters (bounded to ≥ 0) and `shownCount` = names actually shown | Shown if `showExtended` and `N > 0`, after the last name line. Bar and desktop. |

**Details:**

- Package counters (`pacmanExplicit`, `pacmanTotal`, `pacmanForeign`,
  `flatpakUser`, `flatpakSystem`, `miseUser`, `miseSystem`,
  `omarchyPluginsEnabled`, `omarchyPluginsTotal`), update counters
  (`updatesPacman/Flatpak/Mise`) and the last update date (`updateDate`) are
  **already in the default view**, not extended data.
- An ecosystem without a name (check failed, counter `-1`) shows no name line;
  its update counter shows `--`.
- Names are displayed with the `package` theme role, one per line, with no
  shared table width; the total number of names shown does not depend on the
  surface.
- A completed pacman transaction (watching `/var/log/pacman.log`, 4 s debounce)
  forces a fresh check of updates, package counters and `system-age.sh`
  (therefore `updateDate`); the hourly timer remains the fallback for flatpak,
  mise and remote repositories that change without a local transaction.

### 3.3 `cpu` — CPU

**Extended choice:** yes. **Default:** bar `true`, desktop `false`.

| Displayed item | `SystemMetrics` property/properties | Format / unit | Source / calculation | Conditions and surface |
| --- | --- | --- | --- | --- |
| Per-core frequency, next to the core's usage | `coreFreqMhz[]` | `NNN MHz`, rounded value, right-aligned in a fixed-width column, in secondary text; `-- MHz` if MHz ≤ 0/non-finite (offline core) | `scripts/cpu-freq.sh`: `scaling_cur_freq` (kHz) ÷ 1000 → MHz, dense array indexed per core (0 for offline cores) | **Text display mode** (`coreDisplay !== "pulse"`) only, if `showExtended`. In Pulse mode, frequencies are not drawn. Bar and desktop. Display `01 → 4% 2600 MHz` replaces the cell without MHz. |
| Core layout in Text mode | — | Columns: `max(2, ceil(nbCores / 10))` when extended, against `min(4, nbCores)` without extended; gap between columns 3 spaces with extended, 2 without; separator `│ ` with extended, `│` without | Layout choice in `cpuTooltip` | Bar and desktop, Text mode. Makes room for the MHz column. |
| `pressure` section — CPU `some` | `cpuPressure10`, `cpuPressure60`, `cpuPressure300` | Three columns `10s`, `60s`, `300s`; each value `x.x%` (one decimal); spread left/centre/right across the block width | `/proc/pressure/cpu`, line `some avg10=… avg60=… avg300=…` | Shown if `showExtended`. CPU has **no** `full` row (the kernel exposes none). Bar and desktop. |
| `kernel` row of the `proc` table | `kernelPercent` | `0.0%` (one decimal), PID `0`, bold row, in the `PID / Process / CPU / User` table | `/proc/stat`: `kernel = values[2] + values[5] + values[6]` (system + irq + softirq); `kernelPercent = 100 × deltaKernel / deltaTotal`, clamped 0–100 | Shown if `showExtended` **and** `withProcesses`, on bar and desktop. The `proc` table (and its header) is created as soon as `showKernel` or processes are present. |

**Sampling:** `coreFreqMhz` is armed by `setCpuFreqUser` via
`wants("cpu", hover)`; PSI by `setPressureUser` via `wants("cpu", …)` (or
load/memory/disk); `kernelPercent` is computed on the same tick as `cpuPercent`
as soon as `cpuEnabled`.

**Not extended:** CPU graph, per-core usage (`corePercents`), you / root /
others split and userland process table (except the kernel row) are already
present by default (the process table depends on a bar hover or an exposed
desktop bubble).

### 3.4 `load` — Load

**Extended choice:** yes (`extendedModuleKeys`; the tests and code treat it as
extended despite an old comment in `SettingsPanel.qml`).
**Default:** bar `true`, desktop `false`.

| Displayed item | `SystemMetrics` property/properties | Format / unit | Source / calculation | Conditions and surface |
| --- | --- | --- | --- | --- |
| `pressure · some` section | `cpuPressure10/60/300`, `memoryPressure10/60/300`, `ioPressure10/60/300` | Table on the `10s / 60s / 300s` column grid (same columns as the load table); rows CPU, RAM, Disk; each value `x.x%` (one decimal) | `/proc/pressure/cpu`, `/proc/pressure/memory`, `/proc/pressure/io`: `some` lines, `avg10`, `avg60`, `avg300` fields | Shown if `showExtended`. Bar and desktop. |
| `pressure · full` section | `memoryPressureFull10/60/300`, `ioPressureFull10/60/300` | Same `10s / 60s / 300s` grid; rows RAM and Disk only; each value `x.x%` | Same PSI files, `full` lines. CPU has no `full` line | Shown if `showExtended`. Bar and desktop. |

**Sampling:** `setPressureUser` is armed via `wants("load", hover)` (or
cpu/memory/disk); the three pseudo-files are read on the fast tick. Both tables
are empty of CPU `full` rows by construction, not by a display filter.

**Not extended — "Other metrics":** the readings in `loadTooltip` under the
`Other metrics` / `Autres mesures` section come from independent settings
(`loadOtherCpu`, `loadOtherGpu`, `loadOtherRam`, `loadOtherSwap`,
`loadOtherDisk`, `loadOtherNet`, `loadOtherTasks`, `loadOtherSystemd`,
`loadTopCpu`, `loadTopRam`, and their `desktopLoad*` counterparts). They are not
part of Extended data and are disabled by default. The four percentages (CPU,
GPU, RAM, Swap) carry the peak of the kept history window and its age in
parentheses (`(max 45% 3min ago)`), computed from the ring index against the
series interval, with the value, peak and age columns padded so the
parentheses line up across the rows; fewer than two finite samples or an
unavailable GPU/swap keep the row without a suffix. Tasks and Threads carry the
same suffix from their timestamped count history (`134 (max 150 3min ago)`),
recorded while the process snapshots run and pruned to the configured graph
window by BarWidget. When `psim` is found on PATH, the CPU, RAM (MEM), Tasks
and Threads labels and values are clickable links that run in the command
terminal: CPU `psim --0 -c --header --footer` (`psim:cpu`), RAM
`psim --0 -m --header --footer` (`psim:mem`), Tasks
`psim --0 -p --header --footer` (`psim:open`), and Threads
`psim --0 -p --header --footer -T` (`psim:threads`). In the CPU tooltip's
extended table, the `kernel` label and value are links (`psim:kernel`) that run
`psim --0 -c -K --footer --header`. Clicks go through `scripts/psim-open.sh`
and `scripts/psim-view.sh`: five fixed modes only, fixed argument arrays, no
shell command string or `bash -lc`, executable resolved with `type -P`
(aliases/functions ignored), absolute regular file owned by the user or root
and not group/other-writable, run under `env -i` with a fixed `PATH`.
`psim` is optional and never installed by YASSM.
The systemd services/timers rows carry a small `user` label over each
parenthesised user count; in a frozen
pinned tooltip each system count is a link action `systemd:system:<unit>:<state>`
and each user count `systemd:user:<unit>:<state>`, opening
`systemctl [--user] list-units --type=<unit> --state=<state> --all --plain
--no-pager` in the command terminal (`openSystemdUnits`). `loadOtherSystemd` runs
`scripts/systemd-stats.sh` at the slow interval while a LOAD tooltip or
exposed desktop bubble shows the counts; a scope that could not be read (a
failed query, a missing `systemctl`, or a scope killed by the 5 s timeout
before it printed) is displayed as `--` instead of `0`.

### 3.5 `gpu` — GPU

**Extended choice:** yes. **Default:** bar `true`, desktop `false`.

| Displayed item | `SystemMetrics` property/properties | Format / unit | Source / calculation | Conditions and surface |
| --- | --- | --- | --- | --- |
| `Power` / `Puissance` row in the `data` section | `gpuPowerMw` | `x.x W` (one decimal), `gpuPowerMw / 1000` | `agx_stats`: `power_mw` field (milliwatts) read by `applyAgxStats` on `/sys/class/drm/card*/device/agx_stats` | Added only if `showExtended` **and** `gpuKind === "agx"` **and** `gpuPowerMw > 0`. No power row for `sysfs`/`nvidia` GPUs without that reading. Bar and desktop. |
| `Température` / `Temperature` row | `gpuTemperatureC` for the primary card, `card.tempC` in multi-GPU | `x °C` rounded | AGX: `agx_stats` fields `temperature_raw` / (`temperature_scale` × 64), valid only in `[0, 150]` °C, read by `applyGpuAgx`; other cards keep the hwmon `temp*_input / 1000` path | Added only if `showExtended` **and** the reading is > 0. AGX has no hwmon temperature path; bar and desktop. |
| Section title | — | `data` / `données` | `Yassm.I18n.t("head.data")` | One section holds the GPU readings other than usage (power, temperature, VRAM, VRAM UMA, VRAM UMA max) in a two-column table: consecutive rows are paired with `spreadCells()` and an odd last row stays alone; no separate consumption or memory headings. |
| Usage row | `gpu` | `x.x %` or `--` | Usage is already shown by the braille graph and the bar/title value | Single-GPU tooltip omits the usage row from the `data` section when the graph is drawn; when the graph is off or has fewer than two samples, a usage row appears there as a fallback so the tooltip is never empty. |
| `proc` section — per-process GPU use and memory | `gpuProcessRows` (`{slot: [{name,pid,uid,pids,count,util,memKb,starttimes}]}`, capped at `processLimit`: 1–30, 10 by default) | `Proc` heading; columns `Process / GPU / memory`, plus `User` only when at least one row has an owner; no PID column and no click action. Process name clipped to 15 cells, percentage one decimal, memory `formatKib(memKb)` | `scripts/gpu-procs.py`: DRM `/proc/<pid>/fdinfo/<fd>` (`drm-engine-*`, `drm-total-cycles-*`, `drm-resident-*`, `drm-client-id`, `drm-pdev`), engine cycle deltas against `~/.local/state/yassm/gpu-procs-state.json`, plus `nvidia-smi pmon` for NVIDIA mapped by PCI slot; the collector follows the GPU runtime-PM gate, so an asleep card has no rows, a cooling-down card keeps its previous rows, and `nvidia-smi pmon` runs only for gate-allowed cards, inside the shared read window | Shown if `showExtended` and rows exist, after each card's rows; one table per card. Collectors run only while extended GPU is hovered/exposed (250 ms warm-up then fast tick). Bar and desktop. |

**Not extended:**

- The GPU graph (`gpuHistory`) carries the usage value (`gpu`); the
  unified-memory rows (`VRAM UMA` = `gpuUmaUsedKb`, `VRAM UMA max` =
  `gpuUmaMaxKb`, read via `gpu_memory`: `user_resident + kernel_resident`
  bytes ÷ 1024 → KiB and `limit` bytes ÷ 1024 → KiB, formatted with
  `formatKib`) sit in the single `data` section **without** extended mode on
  the bar. Neither row is gated by Extended data.
- `gpuPowerMw` sampling follows `gpuEnabled`/`gpuKind` (AGX is read on the fast
  tick); the extended flag only hides/shows the row.

### 3.6 `memory` — RAM

**Extended choice:** yes. **Default:** bar `true`, desktop `false`.

| Displayed item | `SystemMetrics` property/properties | Format / unit | Source / calculation | Conditions and surface |
| --- | --- | --- | --- | --- |
| `Buffer` / `Tampon` row | `memoryBuffersKb` | `formatKibAsGib`: whole GiB, one decimal below 10 GiB (`roundSize`), suffix ` GiB` | `/proc/meminfo`: `Buffers:` (kB) | Shown if `showExtended`. Bar: additional row after Cache, in normal text. Desktop: added to the two-column grid after Cache (6 rows: Total, Used, Available, Cache, Buffer, Shared). |
| `Shared` / `Partagée` row | `memorySharedKb` | Same `formatKibAsGib` format | `/proc/meminfo`: `Shmem:` (kB) | Shown if `showExtended`, same placement as Buffer. |
| `htop` column on the `Used` row | `memoryTotalKb`, `memoryFreeKb`, `memoryCacheKb`, `memoryBuffersKb`, `memorySharedKb` | Second GiB value to the right of the `Used` row, with a small `htop` caption centred above the column | `htopUsedKb = max(0, total − free − cache − buffers + shared)`; `memoryCacheKb = Cached + SReclaimable`; `formatKibAsGib` | **Bar only**: condition `showExtended && desktop !== true`. The extended desktop keeps its two-column grid **without** an htop column. |
| `pressure` section — RAM | `memoryPressure10/60/300`, `memoryPressureFull10/60/300` | Wide table: `10s / 60s / 300s` columns, `some` / `full` rows, values `x.x%` (one decimal), each row spread across the block width | `/proc/pressure/memory` `some` and `full` lines, `avg10`, `avg60`, `avg300` fields | Shown if `showExtended`. Bar and desktop. |
| `kernel` row of the `proc` table | `kernelTotalKb` | `formatKib` (adaptive KiB/MiB/GiB/TiB unit according to size, `roundSize` rounding), PID `0`, bold row, in the `PID / Process / RAM / User` table | `/proc/meminfo`: `max(0, Slab − SReclaimable) + KernelStack + PageTables + VmallocUsed + Percpu` (kB); `SReclaimable` is already in Cache so it is excluded | Shown if `showExtended && kernelTotalKb > 0 && withProcesses`, on bar and desktop. |

**Note on `SWAP in RAM` (`swapInRam` / `desktopSwapInRam`):** this independent
setting adds the Swap rows (`usage`, devices, zram, zswap) under the RAM widget
with no graph and no dedicated section titles. Those rows follow the **Swap
module's extended choice** (`extendedModules.swap`, falling back to the
surface's `showExtended`), not RAM's. Each pool row keeps its name as a prefix;
see § 3.7 for field details.

**Not extended:** Total, Used (`MemTotal − MemAvailable`), Available,
Cache (`Cached + SReclaimable`), the memory graph, user processes and the
you/root/others split are already present by default.

### 3.7 `swap` — Swap

**Extended choice:** yes. **Default:** bar `true`, desktop `false`.

| Displayed item | `SystemMetrics` property/properties | Format / unit | Source / calculation | Conditions and surface |
| --- | --- | --- | --- | --- |
| `devices` / `périphériques` section: one row per swap device | `swapDevices[]` (`name`, `sizeKb`, `usedKb`, `zram`, `type`) | Device name on the left; `used / total (NN%)` group right-aligned on a shared table width; sizes in `formatKibAsGib` but a zero displayed as `0` (not `0 GiB`); integer percentage `Math.round(100 × used / size)` | `/proc/swaps` via `applySwapDevices`: device rows with `sizeKb > 0`; decoded name (`\040`, `\011`, `\134`, `\012`) | Shown if `extended` **and** `devices.length > 0`. If no device is listed, the block falls back to the summary line `used / total (percent%)` alone (without the default view's pool badges). Bar and desktop: same two-column rendering without colons. |
| `zram` section: one compression line per non-empty zram device | `swapDevices[]`, `zramStats[name]` (`originalKb`, `memKb`; `compressedKb` used for the threshold) | `original → <zip icon> compressed (ratio)`; original and compressed in `formatKib` (9-character field), ratio `original / compressed` with `toFixed(2)` + `:1`; if a single zram in its section, the name is not repeated; otherwise prefix `name  ` | `/sys/block/<zram>/mm_stat`: `orig_data_size` ÷ 1024 → `originalKb`, `mem_used_total` ÷ 1024 → `memKb` (used as compressed), `compr_data_size` ÷ 1024 → `compressedKb` (threshold). Threshold: `snapSwapKb(compressedKb) > 0`, i.e. ≥ 1024 KiB (1 MiB) | Shown if `extended` and at least one zram with non-empty stats. If at least one zram device has loaded stats (`zramDevices > 0`) but none reaches the threshold (compressed < 1 MiB), the `zram` section displays `Empty` / `Vide` (small dim text) in with-title mode; a device without loaded stats does not open the section. In folded RAM mode (`withHeadings=false`), an empty zram row is not added and each line keeps its device name as a prefix. |
| `zswap` section: compression line or `Empty` | `hasZswap` (`zswapEnabled` or `compressed > 0` or `original > 0`), `zswapOriginalKb`, `zswapCompressedKb` | `original → <zip icon> compressed (ratio)`; same format as zram; prefix `zswap  ` in folded mode; otherwise word `Empty` / `Vide` if the pool is active but empty | `/proc/meminfo`: `Zswapped:` → original (kB), `Zswap:` → compressed (kB); `/sys/module/zswap/parameters/enabled` (`Y`) → pool active even when empty | Shown if `extended` and `hasZswap`. With titles (Swap bubble): `zswap` title, then compression line if `snapSwapKb(compressed) > 0`, otherwise `Empty`. Without titles (RAM): line only if non-empty. Bar and desktop. |

**Default view (not extended):** a single `used / total (percent%)` line
(integer percentages, sizes formatted as above) and, in a second column, small
text badges naming active pools: `zram` if a zram device is present, `zswap` if
`hasZswap`. No device detail, no compression.

**Sampling:** `swapDevices` and `zramStats` follow `swapDetailEnabled` (slow
tick, armed by `wants("swap", hover)` or exposed `desktopExtendedFor("swap")`).
`zswapEnabled` is re-read with the details, `zswapOriginalKb`/`zswapCompressedKb`
are extracted from `/proc/meminfo` already read for RAM/Swap.

### 3.8 `disk` — Disk

**Extended choice:** yes. **Default:** bar `true`, desktop `false`.

| Displayed item | `SystemMetrics` property/properties | Format / unit | Source / calculation | Conditions and surface |
| --- | --- | --- | --- | --- |
| `disks` section — per-disk I/O table | `diskDeviceRows` (`name,read,write,busy`), `diskReadKib`, `diskWriteKib` | `disk` heading; columns `disk / R / W / Busy` (right-aligned so `Busy` ends on the bubble right edge); one row per whole disk (`R`/`W` rate fields, `busy` integer %, `Total` row hidden when only one disk is listed) | `/proc/diskstats` per whole disk + `scripts/disk-devices.sh` mark fake devices (udev `UDISKS_IGNORE=1`/`SYSTEMD_READY=0`, sysfs `hidden=1`) which are omitted | Shown if `showExtended`, before the pressure table and mounts. Bar and desktop. |
| `io` / `e/s` section — aggregate rates (kept when the table collapses) | `diskReadKib`, `diskWriteKib` | `R` + `formatRateField(diskReadKib)` and dim `W` + `formatRateField(diskWriteKib)`; fixed 12-character field, `KiB/s`, `MiB/s`, `GiB/s` units (one decimal above 1 MiB/s) | `/proc/diskstats`: sectors read (`field 5`) and written (`field 9`), whole disks filtered by regular expression, delta × 512 / 1024 / elapsed seconds → KiB/s | Feeds the per-disk table and the DISK graph; the reserved-width rate fields remain available for the aggregate row. Bar and desktop. |
| `pressure` section — I/O PSI table | `ioPressure10/60/300`, `ioPressureFull10/60/300` | Wide table: `10s / 60s / 300s` columns, `some` / `full` rows, values `x.x%` (one decimal) | `/proc/pressure/io`: `some` and `full` lines, `avg10`, `avg60`, `avg300` | Shown if `showExtended`, after the mounts. Bar and desktop. |
| `proc (user)` / `processus (user)` section — per-process I/O | `diskProcesses[]` (`pid`, `name`, `read`, `write`, `uid`) | The table reuses the PID / Process / value / User grid of the CPU and RAM tables: one row per PID, name truncated to 15 cells (`14 + …`), value `R` + `formatRateField(read / 1024)` + `W` + `formatRateField(write / 1024)` in a fixed 28-cell field, then the owner; if the list is empty: `No I/O` / `Aucune E/S` in small dim text with reserved width | `scripts/disk-io.sh` reads `/proc/[0-9]*/io` (`read_bytes`, `write_bytes`), `/proc/[0-9]*/comm` and the effective UID from `/proc/[0-9]*/status` for processes readable by the current user; `BarWidget.applyDiskIo` computes deltas between two readings divided by time (`elapsed >= 0.5 s`), keeps one row per PID with its effective UID, sorts by descending `read + write`, keeps the first `maxProcesses` / `desktopMaxProcesses` (10 by default). The first reading is a baseline, a second reading is triggered after 250 ms | Shown if `showExtended` **and** `withProcesses`, on bar and desktop. The process is launched on hovering the bar DISK tooltip or exposing a desktop DISK bubble when disk extended is active, then refreshed every `refreshInterval` seconds (Fast sampling setting, 1–5 s, default 2 s). |

**Not extended:** the throughput graph (`diskReadHistory`, `diskWriteHistory`,
log/linear scale and mirror/stacked choices), per-mount usage
(`mounts`/`networkMounts` filtered by `mounts`), rounding to the nearest ten
and adaptive mount units are present by default. The rates also feed the DISK
graph without extended mode; only the display of the I/O, PSI and process rows
is gated.

### 3.9 `net` — Network

**Extended choice:** yes. **Default:** bar `true`, desktop `false`.

| Displayed item | `SystemMetrics` property/properties | Format / unit | Source / calculation | Conditions and surface |
| --- | --- | --- | --- | --- |
| `IP Gateway` / `Passerelle IP` row | `gatewayV4` | IPv4 masked by `masked()` (digits replaced by `•` if `maskAddresses`), or `--` if empty | `/proc/net/route`: default route (`00000000`, `RTF_UP` flag, lowest metric, excluding `lo`), little-endian hex converted to IPv4 | Shown if `showExtended` in the interface table (after LAN and WAN). Bar and desktop. |
| `iface` row | `networkInterface` | Raw interface name (not masked) | Default route interface: IPv4 preferred, fallback to `/proc/net/ipv6_route` when no IPv4; updated on NetworkManager link change, slow tick and tooltip opening | Shown if `showExtended` in the interface table. Bar and desktop. |
| `Power` / `Puissance` (Wi-Fi) row | `wifiLevel` | `NN dBm` (rounded integer) if `wifiLevel < 0`, otherwise `--` | `/proc/net/wireless`: active interface level (3rd field after `:`), with fallback to `iw dev <iface> link` `signal` field in `wifi-freq.sh` | Shown if `showExtended && metrics.activeWifi` (Wi-Fi link carried by the default interface). Bar and desktop. |
| WAN row country flag on desktop | `wanCountry` via WAN / `wanIp` | Flag emoji before the WAN address; on desktop only, it appears only in the extended view (`wanPlain = wanEnabled && !(desktop && !showExtended) ? wanFlag : ""`) | `scripts/wan-lookup.sh` (ipinfo.io) only if `wanLookup` enabled and the widget requested it; 5 min cache | The WAN row itself is default on both surfaces; only the flag is added by extended mode on desktop. |
| Desktop interface table layout | — | Extended view: one entry per line, label at the left edge, value at the right edge (table spread to the block width); default view: two-column grid (LAN/WAN paired, SSID/Band paired) | `netTooltip` branch `desktop && !showExtended` vs extended `desktop` | Bar: one entry per line in both views. |
| `proc` section — per-process TCP traffic | `networkProcRows` (`name,pid,uid,count,connections,rxKib,txKib`, capped at `processLimit`: 1–30, 10 by default) | `Proc` heading; same PID / Process / down / up / User grid as DISK's `proc (user)` table; `< 1 KiB/s` (fixed space for non-zero under 1 KiB/s), `--` for zero; name clipped to 15 cells | `scripts/net-procs.py`: `ss -tineH` socket byte counters (`bytes_sent`/`bytes_received`) + socket inodes in `/proc/<pid>/fd`; unreadable sockets fall back to cgroup label and uid from `user-<uid>.slice` / `user@<uid>.service`; QML differences samples into KiB/s; UDP/QUIC not attributed | Shown if `showExtended` and rows exist, after the interface rows; collector runs only while extended NET is hovered/exposed (250 ms warm-up then fast tick). Bar and desktop. |

**Not extended (and differences from older summaries):**

- `LAN` (`ifaceIpv4`), `WAN` (`wanIp`/`wanCountry`) and `SSID` (`wifiSsid`)
  are default rows.
- `Band` / `Bande` (`wifiFreqMhz` formatted `2 GHz` / `5 GHz` / `6 GHz` by
  `formatBand`) is a **default** row as soon as the link is Wi-Fi; it is not
  reserved for extended mode despite some summaries.
- The `latency` / `latence` row (`pingMs` to `gatewayV4`, or `externalPingMs` to
  `ping.omacom.io` if `externalPing` is enabled) is displayed as soon as the
  `hasPing` capability is true, **without** depending on Extended data. The
  external probe is a separate option; ping sampling follows `hasPing &&
  netReads` and `externalPing`.
- Rates (`networkRxKib`, `networkTxKib`), session totals
  (`networkRxSessionKb`, `networkTxSessionKb`, persisted by `net-session.sh`
  with `boot_id`), NET graph, address masking (`maskAddresses`) and scale,
  mirror and plot settings are independent.
- `wifiDetailEnabled` is armed by `netReads` (NET hover or exposed desktop NET)
  even without extended mode, because SSID and band are default.

### 3.10 `temp` — Sensors

**Extended choice:** **no** (not in `extendedModuleKeys`; no `ctx.showExtended`
in `tempTooltip`). No line, column or section is added by Extended data on
either surface.

**Reminder of what the source displays by default (not extended):**

- Hottest sensor graph (`tempHistory`, absolute or window-peak scale
  according to `graphScale`; the history keeps sub-zero and above-100 °C
  readings, bounded to -200..300 °C, and plots them rather than clamping them
  to the scale). The signed frame starts at 0–100 °C: the floor drops to the
  decade below the coldest reading when it is negative
  (`min(0, floor(min / 10) * 10)`), the absolute top extends to the next
  10 °C when a reading passes 100 °C (`max(100, ceil(peak / 10) * 10)`), and
  the auto top is `max(10, ceil(peak / 10) * 10)`, or 0 for a non-positive
  peak then raised to floor + 10.
- `temperatures[]` list (`celsius`, `sensor`, `key`), sorted hottest to coldest,
  after filtering by hidden sensors (`hiddenSensors`) and renaming
  (`sensorNames`), from `scripts/temperature.sh` (`/sys/class/hwmon` and
  `/sys/class/thermal`).
- `fans[]` list (`name`, `rpm`, `key`), same source; a fan at 0 rpm stays listed
  (dimmed).
- On desktop: two rows per line pairing, names truncated to 12 characters, and
  `desktopSensorCount` limit on the hottest sensors; on bar: one row per sensor,
  full name.
- These settings (selection, renaming, desktop count) are Sensors-specific
  options, not Extended data.

### 3.11 `power` — Power

**Extended choice:** yes. **Default:** bar `true`, desktop `false`.

**Battery** block (only if `hasBattery`):

| Displayed item | `SystemMetrics` property/properties | Format / unit | Source / calculation | Conditions and surface |
| --- | --- | --- | --- | --- |
| `Smoothed rate (15 min)` / `Débit lissé (15 min)` | `powerAverageW` | `x.x W` (one decimal); dim `--` if the value is zero | Exponential average with a 15-minute time constant of pack flow (`outW + inW`; `packW = abs(batteryPowerNowW)` if non-zero, otherwise `abs(batteryPowerW)`), recomputed on the fast tick; reset on charger/charging state change | Shown if `showExtended` **and** `!packIdle`, where `packIdle = batteryPlugged && !batteryCharging` (plugged and not charging). Omitted when the pack rests on mains. Bar and desktop. |
| `Estimated runtime` / `Autonomie estimée` | `batteryEstimateHours`, `batteryEnergyWh`, `powerAverageW` | `formatDuration(hours × 3600)` → `Xh YYm` or `Ym`; dim `--` if ≤ 0 | `batteryEnergyWh` = UPower `energy` (Wh); `batteryEstimateHours = (!batteryPlugged && batteryEnergyWh > 0 && powerAverageW > 0.5) ? batteryEnergyWh / powerAverageW : 0` | Shown if `showExtended` and `!packIdle` (so also while charging, where it reads dim `--` because `!batteryPlugged` is false). Omitted when resting on mains. Bar and desktop. |
| `Temperature` / `Température` | `batteryTemperatureC`, fallback `temperatures[]` | `N°C` (rounded integer) | `/sys/class/power_supply/<nativePath>/temp` (tenths of °C ÷ 10) read every 60 s; if ≤ 0, first `temperatures` sensor whose `sensor` contains `batt` (case-insensitive) | Shown if `showExtended` and value > 0; otherwise row omitted. Remains displayed even when resting on mains. Bar and desktop. |
| `Max energy` / `Énergie max` | `batteryEnergyCapacityWh` | `x.x Wh` (one decimal); `--` if ≤ 0 | UPower `energyCapacity` (`EnergyFull`) of the detail battery device, in Wh | Shown if `showExtended` and `hasBattery`. Remains displayed when resting on mains. Bar and desktop. |
| `Cycles` | `batteryCycles` | Integer; `--` if ≤ 0 | `/sys/class/power_supply/<nativePath>/cycle_count`, read when the path appears then refreshed hourly | Shown if `showExtended` and `hasBattery`. Remains displayed when resting on mains. Bar and desktop. |
| `Health` / `Santé` | `batteryHealth` | `N%` (rounded integer); `--` if ≤ 0 | UPower `healthPercentage` of the detail battery device | Shown if `showExtended` and `hasBattery`. Remains displayed when resting on mains. Bar and desktop (also used for the battery alert threshold, outside extended mode). |

**Machine** block (`hasPowerRail` or at least one available brightness):

| Displayed item | `SystemMetrics` property/properties | Format / unit | Source / calculation | Conditions and surface |
| --- | --- | --- | --- | --- |
| `Screen` / `Écran` | `screenBrightnessPercent` (`screenBrightnessRaw`, `screenBrightnessMax`) | `N%` rounded integer, clamped 0–100 | `100 × raw / max`, paths discovered by `brightness-paths.sh`: first `/sys/class/backlight/*/brightness` and its `max_brightness` | Shown if `showExtended` and `hasScreenBrightness` (path present and max > 0). Bar and desktop. |
| `Keyboard` / `Clavier` | `keyboardBrightnessPercent` (`keyboardBrightnessRaw`, `keyboardBrightnessMax`) | `N%` rounded integer, clamped 0–100 | Same calculation; first `/sys/class/leds/*kbd*backlight*/brightness` and its `max_brightness` | Shown if `showExtended` and `hasKeyboardBrightness`. Bar and desktop. |

**Machine block layout and conditions:**

- Screen and keyboard rows share one line if both are present (common grid
  with Total/Charger: Screen under Total, Keyboard under Charger, values
  aligned on the same column); a single line otherwise.
- The machine block exists for brightness alone on a machine without an SMC
  rail; the Power tooltip is available only if `hasBattery || hasPowerRail ||
  hasBrightness`.
- Brightness values are re-read every 5 s by FileView as soon as
  `hasBrightness` is true (discovery at startup, retry if a path disappears).
- On desktop, the default battery view folds the battery rows into one line
  (`On batt. for … (N%)` / `Runtime …` or `Full in …`), whereas the extended
  view displays the full rows described above.

**Not extended — CPU power:** where `/sys/class/powercap/intel-rapl:0/energy_uj` is readable, POWER shows a **CPU power** / **Puissance CPU** row (`raplPowerW`, one decimal W, `--` before the first baseline) in the machine block, independently of Extended data; wrap-around is handled via `max_energy_range_uj`.

**Not extended:** battery state, time remaining, duration since the last
charger/charging change, pack flow graph, machine rails `Total`
(`systemPowerW`) and `Charger` (`acInputPowerW`, read by FileView in
`/sys/class/hwmon/hwmon*/power*_input` with loose label matching), the machine
graph and the widget title are independent of Extended data. Instant pack power
has no dedicated row: it is the graph's latest sample.

### 3.12 `alerts` — Alerts

**Extended choice:** **no** (not in `extendedModuleKeys`; no `ctx.showExtended`
in `alertsTooltip`). No extended fields on any surface.

**Reminder of what the source displays by default (not extended):**

- Missing required dependencies (`missingRequiredDeps`, `scripts/deps.sh`).
- Failed systemd units, system then user (`failedSystemUnits`,
  `failedUserUnits`, `scripts/alerts.sh`, `systemctl --failed`), 15 names max
  per section and a `… N more failed unit(s)` line beyond that.
- Zombies (`zombieAlerts`: `pid`, `name`, `age`, `parentPid`, `parentName`,
  sorted oldest to newest, 15 max, remainder line beyond that).
- Metric alerts triggered on thresholds and duration (`alertSettings` /
  `alertAge`): disk (`diskAlert`), RAM (`memoryAlert`), battery health
  (`batteryHealthAlert`), CPU (`cpuAlert`), load (`loadAlert`), each with its
  `%` value and the `Raise after N s` / `Déclencher après N s` line when a
  metric alert or zombies are displayed.
- The trigger age (`alertAge`) and thresholds (`alertDisk`, `alertMemory`,
  `alertBattery`, `alertCpu`, `alertLoad`) are settings independent of
  Extended data.

---

## 4. Summary table of extended properties

| Source | `SystemMetrics` properties read by the extended rendering |
| --- | --- |
| `uptime` | — (common normal mode: `installEpoch`, `installDate`, `updateDate`) |
| `packages` | `updatesPacmanNames`, `updatesFlatpakNames`, `updatesMiseNames`, `updates*` counters for `… +N` |
| `cpu` | `coreFreqMhz`, `cpuPressure10/60/300`, `kernelPercent` |
| `load` | `cpuPressure10/60/300`, `memoryPressure10/60/300`, `ioPressure10/60/300`, `memoryPressureFull10/60/300`, `ioPressureFull10/60/300` |
| `gpu` | `gpuKind`, `gpuPowerMw` |
| `memory` | `memoryBuffersKb`, `memorySharedKb`, `memoryTotalKb`, `memoryFreeKb`, `memoryCacheKb`, `memoryPressure*`, `memoryPressureFull*`, `kernelTotalKb` |
| `swap` | `swapDevices`, `zramStats`, `hasZswap`, `zswapOriginalKb`, `zswapCompressedKb`, `swapUsedKb`, `swapTotalKb` |
| `disk` | `diskReadKib`, `diskWriteKib`, `diskDeviceRows`, `ioPressure*`, `ioPressureFull*`, `diskProcesses` |
| `net` | `gatewayV4`, `networkInterface`, `wifiLevel`, `activeWifi`, `wanCountry`/`wanIp` (flag only) |
| `temp` | — |
| `power` | `powerAverageW`, `batteryEnergyWh`, `batteryEstimateHours`, `batteryTemperatureC`, `temperatures`, `batteryEnergyCapacityWh`, `batteryCycles`, `batteryHealth`, `screenBrightnessRaw/Max/Percent`, `keyboardBrightnessRaw/Max/Percent`, `hasScreenBrightness`, `hasKeyboardBrightness`, `hasBattery`, `hasPowerRail`, `batteryPlugged`, `batteryCharging` |
| `alerts` | — |

---

## 5. Verified differences between code and older summaries

Points to keep in mind when reviewing `README*` or comments:

1. **`load` does have an extended block** (PSI `some`/`full`) and is listed in
   `extendedModuleKeys`; the old comment in `SettingsPanel.qml` saying otherwise
   is obsolete.
2. **`uptime`, `temp` and `alerts` have no extended fields** and do not appear
   in the Extended data submenu. The `uptime` tooltip is the same on both
   surfaces: `Current date`, `Time since install`, `Install date`, `Last
   update`; time since boot is already in the module's value/title.
3. **NET:** the Wi-Fi band (`Band`) and the latency row (`gateway` /
   `ping.omacom.io`) are **default** in the current code; extended adds
   `IP Gateway`, `iface` and `Power` (Wi-Fi dBm), the per-process `proc`
   table (TCP only), plus the WAN country flag on extended desktop and the
   desktop one-entry-per-line layout. WAN and its address remain default
   (separate `wanLookup` option).
4. **GPU:** all GPU readings (power, temperature, VRAM, VRAM UMA, VRAM UMA
   max) live in a single `data` section; extended adds `Power` and
   `Temperature` (when exposed) and the per-card per-process `proc` table
   (DRM `fdinfo`/`nvidia-smi pmon`).
5. **RAM:** the `htop` column is **bar-only**; extended desktop shows
   Buffer/Shared and PSI but no htop column. The CPU/RAM kernel rows and the
   per-process disk I/O table are shown on both surfaces (`withProcesses` is
   true on bar and desktop).
6. **CPU:** per-core frequencies are drawn only in **Text** display mode;
   **Pulse** mode draws the per-core bars without the MHz, even with extended
   on.
7. **SWAP in RAM:** the section repeated under RAM follows the **Swap** module's
   extended flag, not RAM's; without titles, each pool row carries its name as
   a prefix.
