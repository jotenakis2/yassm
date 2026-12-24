<p align="center">
  <img src="docs/media/banner.png" alt="YASSM — Yet Another Simple System Monitor" width="820">
</p>

<p align="center">
  <a href="https://github.com/jotenakis2/yassm/actions/workflows/check.yml"><img alt="checks" src="https://img.shields.io/github/actions/workflow/status/jotenakis2/yassm/check.yml?label=checks&amp;style=flat-square"></a>
  <a href="https://github.com/jotenakis2/yassm/releases/latest"><img alt="release" src="https://img.shields.io/github/v/release/jotenakis2/yassm?label=release&amp;style=flat-square&amp;color=ec4df0"></a>
  <a href="LICENSE"><img alt="license" src="https://img.shields.io/github/license/jotenakis2/yassm?label=license&amp;style=flat-square&amp;color=1ce3c0"></a>
  <img alt="Omarchy" src="https://img.shields.io/badge/Omarchy-4.5%2B-fee4b7?style=flat-square">
</p>

Version 2.5.99

**English** | [Français](README-fr.md)

A compact Omarchy bar widget: CPU, RAM, swap, load, GPU, disk, network,
sensors, power (battery and machine rails), uptime, package counts and alerts,
each with a detailed tooltip. With desktop widgets since YASSM 2.0.

## What's new in 2.5

### Settings menu revamped
- **Folded, structured options**: in Bar widgets, Bar tooltips and Desktop widgets, each widget/module now unfolds its own settings (text/icon/value/box, extended data, conditional display, thresholds, click action, module-specific options), with **Content**, **Processes** and **Placement** sections grouped in the same place. Unfolding one item folds the others in the same list.
- **Per-widget thresholds** (CPU, RAM, swap, GPU, disk, disk I/O, network, load, battery, temperature) and **conditional display with delay**: a widget appears only after X seconds of the condition holding; a pinned tooltip keeps it visible.
- **Bar tooltips can be turned off** per widget or globally; pinning survives clicks elsewhere.
- **Faster settings**: the panel is preloaded and kept between opens, **import applies in one write** instead of one per key, hardened imports/exports (sensitive keys, click commands, rejected maps leave existing bindings intact) and help texts aligned with actual behaviour.

### Desktop widgets
- **Process tables on the desktop**: CPU, RAM and DISK bubbles finally list their processes, with a desktop-specific **Processes** submenu (Per process / Per app mode, 1–30 rows, independent of the bar).
- **SWAP in RAM** shows its zram values again on the desktop.

### Display and customisation
- **Adaptive colours per target**: choose what follows thresholds and states — Value, Icon, Text, Border or All — with a **delay** before applying.
- **New readings**: DISK as I/O value, LOAD absolute or relative, NET as a single segment by default, `/s` unit on rates, accent-coloured figures in graphs.

### System monitoring
- **Full multi-GPU support** (up to 4 cards: VRAM, temperature, power, % busy) with a **strict runtime-PM gate**: an NVIDIA or AMD card that can autosuspend is read only inside a shared 500 ms window, then left alone for its cooldown; a sleeping card has no process rows, a card in cooldown keeps its own.
- **New per-process collectors**: per-process TCP throughput (extended NET) and GPU engine/memory use (DRM `fdinfo` + `nvidia-smi pmon`), without root.
- **LOAD trends**: the STATS section of LOAD becomes a real line graph titled **trends** for each kept metric (Load, CPU, RAM, Temp, GPU, Power), in theme colours, with min/max on the smoothed curve, latest per-minute average on the right and time ticks; **Stats display** chooses **Graph** or the legacy **Table** per surface.
- **Systemd in LOAD** (active/running service and timer counts, system and `--user`), **Disks table** (R/W/busy), mount deduplication, **RAPL CPU power**, current date in UPTIME.
- **Off-frame temperatures**: the sensors graph plots negative and above-100 °C readings instead of clamping them.
- **Long-term recorder**: private `CSV.zst` streams (samples + top 5 CPU/RAM every 30 s), age and size retention, ready to analyse (copyable prompt).
- **Minimal default profile**: short bar (Settings, LOAD, CPU, RAM, NET), 2 s refresh, sources and modules enabled on demand; helper scripts run only on first use.

### Security and reliability
- **Complete process identity**: start times now accompany every table (CPU, RAM, DISK, NET, GPU); an action without a valid identity is refused, PID 1 (start time 0) remains targetable, and a reused PID can no longer receive a signal in place of the displayed process.
- **Hardened scripts**: bounded and checked state and snapshots (owner, size, special files), consistent Unicode sanitisation everywhere, safe UTF-8 truncation, respected time budgets (updates 45 s, alerts).

## What's new in 2.4

- **Frozen tooltip actions.** Pin a tooltip and pause it to freeze its display;
  click a PID to send TERM or KILL through a confirmation dialog, or click a
  mountpoint in DISK to open the file manager there.
- **CPU accounting.** Choose Per machine or Per core independently for Global
  CPU and Process CPU in Settings → Data.
- **LOAD evolution.** A sticky 100 → 120 → 150 % graph frame, a per-minute
  sliding-average Stats table, and the bar sensor display limit.
- **A settings widget on the bar.** The Settings glyph is installed by default,
  opens the panel on click, shows the YASSM version on hover and can drop its
  box independently.
- **DISK per-process table.** `proc (user)` now uses the same
  PID / Process / I/O / User grid as CPU and RAM, one row per PID.
- **Graph polish.** Ruler labels hug the first and last ticks, scales sit on
  the bubble edge, and the new Graph legend theme role separates scales and
  peaks from the axis ticks.

*The full list is in the [changelog](CHANGELOG.md).*

## Screenshots

![YASSM in the Omarchy bar](docs/screenshots/bar.png)

![YASSM tooltips opening across the modules](docs/media/yassm-demo.gif)

*Tooltips opening module by module — [full tour, 15 s MP4](docs/media/yassm-demo.mp4).*

*Desktop widgets on a dark theme and on a light theme:*

![YASSM desktop widgets on a dark theme](docs/screenshots/desktop-dark.png)

![YASSM desktop widgets on a light theme](docs/screenshots/desktop-light.png)

*The settings panel, one section at a time: Data, Bar widgets, Bar tooltips,
Desktop widgets and Theme — [Settings tour, 10 s MP4](docs/media/yassm-settings-demo.mp4).*

<table>
  <tr>
    <td><img src="docs/screenshots/settings-data.png" alt="Settings: Data" width="340"></td>
    <td><img src="docs/screenshots/settings-bar.png" alt="Settings: Bar widgets" width="340"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/settings-tooltip.png" alt="Settings: Bar tooltips" width="340"></td>
    <td><img src="docs/screenshots/settings-desktop.png" alt="Settings: Desktop widgets" width="340"></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><img src="docs/screenshots/settings-theme.png" alt="Settings: Theme" width="340"></td>
  </tr>
</table>

More in [`docs/screenshots`](docs/screenshots).

## Install

```bash
omarchy plugin add https://github.com/jotenakis2/yassm.git --enable
```

The widget is enabled with its default section. To move it:

```bash
omarchy plugin enable io.github.jotenakis2.yassm --section left
```

Use `left`, `center` or `right`.

## What it shows

The widget works in horizontal and vertical bars: in a vertical bar the
modules stack as icons, and the values stay in the tooltips. It also follows a
vertical bar's slot width, and the tooltips open on the side of the bar.

| Module | Value |
| --- | --- |
| CPU | usage % |
| RAM | used % |
| Swap | used % (hidden without swap) |
| Load | run-queue load, as a CPU-normalised % (can exceed 100) |
| GPU | usage %; `--%` only when no counter exists; memory in the tooltip; power and temperature (extended) |
| Disk | root filesystem usage %, or the busier I/O rate in `/s` (Bar widgets → Disk → Value) |
| Network | ↓ and ↑ rates in `/s`, or a crossed icon when offline |
| Sensors | hottest sensor °C |
| Power | the battery level with its state icon; the machine's draw when there is no battery |
| Uptime | minutes below one hour, then `hMM` |
| Packages | every package the machine carries: pacman, flatpak, mise and the local Omarchy plugins |
| Alerts | icon and active alert count, when an alert is active |

Each display (bar widgets, desktop widgets) chooses its own modules and order;
the Data checklist chooses which sources are sampled.

## Clicks

| Left-click on | Opens |
| --- | --- |
| CPU, load, GPU, RAM, swap | `btop`, or `htop` if `btop` is missing |
| disk | the default file manager (home folder) |
| sensors | the full `sensors` report in a floating terminal |
| network | the Omarchy **Network Speed Test** |
| power, uptime | the Omarchy **System** menu (power actions) |
| alerts | the last hour of warnings/errors, the failed systemd units and the zombies with their parent |

The button that opens **Settings** is configurable in **Clicks** (right by
default, left, or a left double-click), and so is the tooltip pin button
(middle by default, or right/left/double-click); the Settings button wins if
both use the same click. The remaining button triggers the module action. **Clicks** lists
only the modules on the bar: hiding one leaves its target in place and the row
returns with the module. Every target can be changed per module in **Clicks**
(preset, installed app, custom command that
runs in a floating terminal and waits for Enter, interactive command that runs
in the same floating terminal but closes with the program — `syswatch`, `htop`
— or *Nothing* to make the click inert). A custom or interactive command
opens its field on the dropdown's line, to its left, so the dropdown and its
list keep the same place whichever target is chosen; the settings card is
50 px wider to give it room. Choosing a custom or interactive target opens its
command field without replacing the current target until a command is typed;
an empty command leaves the previous click action in place. A custom command
runs as your user, from the exact text you typed in Settings: the plugin runs
no other shell command, and
the network click hands off to Omarchy's own Network Speed Test, which is the
external service it names. A click in the gap between modules does nothing;
only a module's own box triggers its action.

## Desktop widgets

Module tooltips can stay on the desktop as permanent, click-through surfaces:
on the wallpaper, below every window, on the screen chosen in **Settings →
Desktop widgets**.

### Placement

- **+** adds a widget. Each one takes one of the six corners offered for the
  current **Stacking** direction: vertical gives left, centre or right at the
  top or bottom; horizontal gives top, middle or bottom on the left or right.
- The modules of a corner share one surface; **Stacking** lays them out in a
  column (vertical) or a row (horizontal).
- Screen, opacity, margin and spacing are shared by all the stacks.
- **Workspaces** keeps the stacks on every workspace (the default) or on a
  chosen set. The numbers are the slots the bar shows, ten per monitor, so
  `2` is the screen's second workspace even when Hyprland gives it the id 12.
  Hyprland binds no layer surface to a workspace: the surface is unmapped
  elsewhere rather than moved, and comes back with fresh content. A config
  from before this picker (one number or `all`) still reads the same.

### Sizing

- In a column, every widget of a stack uses its widest width, capped at
  450 px; in a row, every widget uses its tallest height.
- Each stack is scaled down as one block when it does not fit, independently
  of the other stacks.
- In a column, the section rules fill the shared width: a widget whose own
  lines are narrow (GPU, swap) still draws its rules edge to edge, with the
  plot centred inside, instead of keeping a short rule from its natural
  width.

### Extended data and graphs

- **Extended data** has its own switch in **Bar tooltips** and in **Desktop
  widgets**. The desktop switch adds the extended rows to the stacks, is off
  by default, and resizes them immediately, even while a window covers them.
- **Show plot** in **Bar tooltips** and in **Desktop widgets** each carries
  its own **Scale**; turning one off removes that surface's history only.

### Display

- The desktop widgets have their own address mask (shown only while a NET
  widget is on the desktop; the value is kept when it leaves), section
  separators and secondary-text opacity.
- **Text title** and **Logo title** choose whether a widget's title shows the
  module name, the bar segment's icon (a bolt for Power), or both.
- A slider keeps only the X hottest selected sensors in a **Sensors** tooltip
  or desktop widget (0 = all, capped by how many are selected); the bar
  tooltip and the desktop widget each have their own limit.

### Behaviour

- The stacks leave the space the bar reserves: a top-right stack starts under
  a top bar, and a vertical bar pushes it sideways.
- Each widget shows the module tooltip content, including CPU/RAM/DISK
  process tables and extended NET/GPU process rows, and repeats the current
  value at the right end of its title (`21%`, `7.3 GiB`, `61 °C`). It follows
  the collected sample whether or not the module is shown in the bar.
- For Network and Disk the title carries an oriented rate instead: Network
  shows the busier direction (`↓ 32M/s`, `↑ 4.1M/s`), Disk the instantaneous
  I/O rate with its direction (`R 16M/s` read, `W 8M/s` write). In the bar
  segment the direction is lowercase (`r`/`w`), and the bar tooltip repeats it.
- A visible stack follows the fast interval. Once a mapped window covers it
  entirely, it pulls its content once a minute; the sampler keeps running, so
  the graphs stay complete and the stack is current as soon as it
  is revealed. A partial overlap keeps the fast interval.
- A source is sampled while it is checked in Data, even if the bar hides it;
  unchecking it hides its desktop widget too.
- YASSM stays in the bar (the Bar widgets list keeps at least one consumer),
  so an instance always exists and the stacks have content to draw from.
- The stacks take no clicks; remove a module, or all of them, in the same
  place.

## Tooltips

The pin button (middle by default, configurable in **Clicks**) pins a
module's tooltip open — the pin at the top right of the widget shows the
state, and a second press releases it. Clicking another window (for example a
terminal) releases the input grab so that window receives the click and
keyboard focus, but leaves the pinned tooltip open. On a pinned tooltip, a pause button
centred on the title row freezes its display; the same button resumes live
updates. While frozen, clicking a PID in a process table opens a confirmation
dialog showing the PID and the process's full command line, with **TERM**
(SIGTERM), **KILL** (SIGKILL) and **CANCEL**; for an App-mode row, the
dialog lists every PID of the group on its PID line and shows the app/process
name at the right of its title. While frozen, clicking a mountpoint in the DISK
tooltip checks that it can be entered and opens the default file manager there,
or reports that permission is denied. Each process dialog records the PID,
command line and start time from `/proc/<pid>/stat`; the RAM and network
process rows now carry that start time too, like the CPU and disk rows, so
TERM or KILL opens a pidfd, verifies the start time and signals through
`pidfd_send_signal`: a process whose PID was reused is never
signalled by mistake. Only processes owned by the current user can be
signalled: another user's process, including root, shows a notice, hides TERM
and KILL and offers **COPY PID**, **COPY TERM** (`kill -TERM <pid>`) and
**COPY KILL** (`kill -KILL <pid>`) so it can be acted on manually. No
administrative elevation is requested. The helper needs Python 3.

Hover a module for its details. **Extended data** in Settings adds the extra
rows marked below; it is on for the bar tooltip and off for the desktop
stacks by default.

- **CPU**: a braille graph, per-core usage in four columns (two
  wide columns with frequencies when extended, more only past 20 cores), the
  columns spread across the widget width, cores read `01 → 4%`, the number
  dimmed on the desktop widgets; the top userland processes, one row per PID
  with a narrow, left-aligned PID column and a PID / Process / CPU / User header, above the
  you / root / others split; PSI — 10s/60s/300s on one line, at the left,
  centre and right — and per-core frequencies (extended);
- **RAM**: a braille graph, total, used, available and cache — two
  columns, label at the left edge and size at the right, in the bar's default
  view and on the desktop widgets; the top userland processes, one row per
  PID with a narrow, left-aligned PID column and a PID / Process / RAM / User header, above
  the you / root / others split; buffers, shared, the
  htop-style used figure and PSI (extended). **SWAP in RAM** in Settings →
  Bar tooltips (and → Desktop widgets) repeats the Swap readings under the RAM
  widget — usage, devices, zram and zswap, with no graph and no
  devices/zram/zswap titles — before the process table; the rows follow the
  Swap module's Extended choice;
- **Swap**: a braille graph, per-device usage, zram and zswap
  details (extended; they read *Empty* until something is compressed). In the
  bar tooltip's extended device list the device name stays at the left edge and
  `used / total (%)` is right-aligned on one table width, without a colon; the
  desktop extended view keeps its colon rows. A zero size prints `0`, not
  `0 GiB`. The default view names the pools in use — `zram`, `zswap` or both —
  in a second column at the right edge, on both surfaces, while the extended
  view lists them the same way the bar tooltip does;
- **Disk**: a throughput graph, logarithmic by default (linear on
  request), labelled **trend** — one row is a constant factor on the log
  scale. **Stacked** (the default) keeps the total with reads in the normal
  colour and writes stacked on top in dim, so background traffic stays visible
  under a burst; **Mirror** puts writes above the zero line and reads below,
  writes dimmed and reads in the normal ink, with a W/R mark at the right and a ±max scale of its
  own on each half, like the NET plot (which keeps ↑/↓); usage for only the mounts checked in Settings → Data →
  Mounts (`/` is always on and is the only one checked by default; `/boot`,
  `/boot/efi` and `/efi` always stay listed in DATA → Mounts even when under
  1 GiB; network mounts are queried when the tooltip opens, a mount that does
  not answer within 2 s is omitted). On the desktop widget's default view the mounts sit
  two per line as `used/total`, without the percentage, and the unit follows
  the mount's size: `/boot` reads `200/1020 MiB`, not `0/1 GiB` (MiB sizes round
  to the nearest ten, GiB and TiB sizes stay whole, and anything under ten
  keeps one decimal); a TiB-sized mount whose used share would round to zero
  stays in GiB; a desktop pair shortens a nested mount to its last component,
  like `/…/efi` or `/…/NAS`; I/O rates, PSI
  and per-process I/O (extended), the I/O pressure table putting 10s/60s/300s in
  three columns with `some` and `full` as rows. In the bar tooltip the I/O rates and the
  usage values right-align on one column; the used/total figures (MiB/GiB) and
  the usage percentages are rounded to the nearest ten — the bar segment too,
  while its threshold colour still uses the raw figure. In the bar, **DISK**
  with **Value → I/O** is one merged **Single** segment by default (the busier
  direction's lowercase `r`/`w` and rate). With Single off, reads and writes
  each get their own segment and tooltip (`DISK R` / `DISK W`, only that
  direction's rate, graph, disk column and process column), modelled on NET;
- **Network**: a throughput graph (down + up, logarithmic by
  default, linear on request; the upload part is stacked on top and dimmed, or —
  with **NET plot → Mirror** — upload above the zero line (dimmed like the
  stacked plot) and download below in the normal ink, with an ↑/↓ arrow at the
  right, each half with its own ±max scale), rates and cumulative totals — the interface counters the Omarchy network
  panel also shows, so both read the same number; they never go back when a
  link resets, and are kept across shell restarts, reset on reboot (the cum
  totals follow the unit: tens in MiB, whole GiB, one decimal below ten), LAN
  and WAN addresses and SSID. The WAN address and its country flag are opt-in: until **Public
  address lookup (ipinfo.io)** is enabled in Settings → Data, the WAN row
  reads `--` and everything else stays local. The choice belongs to the
  widget that opened the tooltip: another bar or desktop instance with the
  lookup off neither starts the request nor shows a shared WAN address.
  **Single NET segment** (Settings → Bar widgets) collapses the two bar
  readings into one: the icon shows Wi-Fi or Ethernet and the value carries
  the busier direction's arrow and rate, and the merged tooltip offers the
  **NET plot** choice between stacked and mirror. With Single off, each
  direction keeps the Wi-Fi/Ethernet icon while its existing `↓`/`↑` direction
  indicator stays before the rate; its tooltip then carries only that
  direction's reading, graph and extended process column. On the desktop widget's default view the two directions
  share one line — `↓ 0 KiB/s cum 20 MiB` at the left, the upload at the
  right — and so do LAN and WAN. In the bar tooltip the interface is a
  two-column table in both views: one entry per row, the label at the left edge
  and the value right-aligned at the right edge; the cum total is right-aligned
  at the right edge of its fixed field. Extended
  data adds the gateway IP, the interface name, Wi-Fi power and
  band, and a latency ping to the **local gateway** (at open then every Slow
  interval while the tooltip stays open; no external host). A separate
  **External latency probe (ping.omacom.io)** toggle in Settings → Data, off by
  default, swaps that row for a ping to `ping.omacom.io`; the latency line
  keeps the host at
  the left edge and the reading at the right edge, on both surfaces;
  extended data also shows a **proc** table of per-process TCP traffic (down
  and up rates) from `ss -tineH` socket counters and socket inodes in
  `/proc/<pid>/fd`; a process that cannot be read uses its cgroup label and
  the uid is recovered from `user-<uid>.slice` / `user@<uid>.service` when `ss`
  omits it; `< 1 KiB/s` marks a non-zero rate below 1 KiB/s and `--` a zero
  direction; UDP/QUIC is not attributed;
- **Sensors**: a graph of the **hottest sensor** — absolute frame from 0 to
  100 °C, extended to the next 10 °C above 100 °C and down to the decade below
  the coldest sub-zero reading, or the peak of the window (minimum 10 °C), so
  sub-zero and above-100 °C readings are kept and plotted unclamped — then
  every sensor kept in the settings and fan
  speed, hottest first (in the bar tooltip the label stays at the left edge and
  the reading on the graph's right edge; a desktop widget can keep only the
  hottest X, see Desktop widgets, and pairs the rows two per line with long
  labels elided — rename the sensor in Settings to keep it short); a thermal
  zone that mirrors
  an hwmon reading is the
  same physical sensor and is listed once, under the hwmon name `sensors`
  shows; the Apple Silicon `cpu-pXX-thermal` family is recognised by name, so
  it cannot flicker in when the two interfaces sample a moment apart. The hottest detected sensor still drives the graph when it is
  hidden;
- **Power**: two blocks, each with its own graph in watts. The
  **battery** block (only when a battery is detected) plots the pack's flow —
  normal while discharging, dimmed while charging — then state, time
  remaining and the time on battery or AC; the rate smoothed over 15 minutes,
  the runtime it implies, temperature, max energy (the most the pack holds at
  its present health), cycles and health are extended. When the pack rests on
  mains (plugged and not charging: charge threshold reached, or full), the
  flow rows — time remaining, smoothed rate, estimated runtime — and the graph
  are left out, since they would only print `--` and a flat line; the state,
  the time on AC and the static readings remain. On the desktop widget's
  default view the battery rows collapse to one line: `On batt. for 8m
  (77%)` at the left edge, `Runtime  9h` at the right (or `Full in …`
  while charging, nothing on mains). The
  **machine**
  block (only where the SMC exposes its rails) plots the whole-machine draw
  and lists the total and the charger input. Extended, it also shows the
  display and keyboard backlight levels on one line, as percentages of each
  device's own maximum (found in sysfs once, then read every five seconds with no process);
  a machine with neither a pack nor an SMC rail keeps the machine block for
  those lights alone. Neither block exists alone: a
  desktop with no battery keeps the machine block, a laptop without SMC rails
  keeps the battery block. Rail labels are matched loosely (`System Power`,
  `Total Power`), so an SMC whose wording differs is still read; if only the
  charger input is exposed, the machine block survives — its title says
  `machine (AC)`, the total stays `--`, and the segment shows the charger
  input rather than nothing. The machine block's total and charger share one
  line on both surfaces: the desktop widget spreads them to its edges, the bar
  tooltip spans the graph width; the pair holds in both views, since it gains
  no extended row. The bar tooltip reserves its width, so the machine draw
  crossing a digit (9.9 → 14.6 W) does not resize it. The
  widget's title value is then the machine's draw (one decimal), falling back
  to the battery level only when no rail measures it, since the level already
  reads in the battery block. Where the platform exposes RAPL
  (`intel-rapl:0`), a **CPU power** row is shown in POWER independently of
  Extended data; wrap-around is handled and an unreadable rail reads `--`. While the pack discharges or charges, the desktop
  widget keeps only the battery plot: the machine heading stays, its rows stay
  paired, but its graph yields until the pack rests on mains (a machine with no
  battery always keeps it);
- **Packages**: pacman explicit, total and repository-less counts (`-Qm`, the
  AUR and hand-built packages, starred), flatpak (user and system, runtimes
  included), mise tools (user and system configs) and the local Omarchy
  plugins (enabled / installed; the plugins shipped with Omarchy do not
  count) — the bar segment shows the grand total of the three ecosystems and
  the plugins, and its carton grows an up arrow while an upgrade is waiting —
  then the pending
  upgrades of the three ecosystems — dimmed when there is nothing to do, a dash
  when the check could not answer — and the date of the last package update the
  Uptime widget already knows. The upgrade check has its own hourly cadence,
  and a pacman transaction also triggers a fresh check and update date once
  `pacman.log` settles, instead of waiting for the next hour.
  The bar segment can wait for the first pending upgrade (**Only when updates
  are pending** in Settings → Bar widgets), so it stays hidden while every
  ecosystem is up to date. A missing tool shows a dash. The click is inert:
  nothing to open.
- **Uptime**: the tooltip starts with the **Current date**, then lists the
  time since install, the installation date and the date of the last package
  update, identically in the bar tooltip and on the desktop widget; the time
  since boot is already shown as the module's value. The rows drop the colon
  and right-align their values;
- **GPU**: a braille graph, utilisation (from `gpu_busy_percent`, or
  derived from the AGX busy counter on Apple Silicon), power draw and
  temperature (extended; on Apple Silicon from `agx_stats` `temperature_raw`
  / `temperature_scale`), and the GPU memory breakdown when the kernel
  exposes `gpu_memory`. The usage is already carried by the braille graph and
  the bar/title value; when the graph is not drawn (plot off or fewer than two
  samples), a usage row appears in the single `data` section as a fallback.
  Otherwise that section shows the remaining GPU readings (power, temperature,
  VRAM, VRAM UMA and VRAM UMA max) in a two-column table. Unified memory is
  the sum of `user_resident` and
  `kernel_resident`, with `limit` as its maximum (or `unreclaimable_limit`
  on kernels that report `limit 0`, which means no ceiling). With several GPUs,
  each card gets its own name (from `pci.ids`) and its usage, temperature,
  power and VRAM rows, while the bar, graph and alerts keep the card with the
  largest VRAM. Extended data adds a per-card **proc** table with the top
  processes by engine use and memory (up to the Processes shown cap, 10 by
  default) from DRM `fdinfo` (`drm-engine-*`,
  `drm-resident-*`, cycle deltas kept in private state) and `nvidia-smi pmon`
  for NVIDIA. Readers and the per-process collector respect runtime PM
  (500 ms shared read window, then `autosuspend_delay_ms + 1 s` cooldown; a
  suspended NVIDIA card is not polled and has no process rows, a cooling-down
  card keeps its previous rows, and `nvidia-smi pmon` runs only for the cards
  the gate allows, inside the shared read window);
- **Load**: a braille graph whose frame starts at 0-100 %, steps up to 120 %
  once the load reaches 100 %, then to 150 % once it reaches 120 %, and never
  steps back down or past 150 %; the data block uses the pressure
  table's centred columns: 1 min, 5 min and 15 min are the headers, with each
  load average and its CPU-normalised percentage on the same row
  (`0.2 → 2%`). Extended data
  (**Load** in Settings → Bar tooltips / Desktop widgets → Extended data) adds
  the CPU, RAM and disk PSI `some` averages under the graph, then the RAM and
  disk `full` averages (the CPU has no `full` line); the labels sit at the left
  edge and the three windows stay one block centred over the widget. Settings →
  Bar tooltips / Desktop widgets → **Other metrics in LOAD** adds independent
  readings to an **Other metrics** section at the end of the widget: CPU and
  GPU utilisation, the RAM used percentage, the swap used percentage (a dash
  without swap), each followed in parentheses by the peak of the kept history
  window and when it happened (`max 45% 3min ago`, `now` at the current
  sample), DISK read/write and NET download/upload throughput in
  fixed-width fields, so the rows never move as
  the rates change, the global task and thread counts (from the process
  snapshot, which that switch wakes on the slow interval while the bubble is
  open; kernel threads are left out like htop's default view), the Tasks and
  Threads counts also carry the peak of that snapshot history window and its
  age (`134 (max 150 3min ago)`), then the **top
  five processes** by CPU and by RAM, each list using the same PID / Process /
  CPU (or RAM) / User table as the CPU and RAM tooltips — one row per PID, a
  narrow, left-aligned PID column and a header — each list behind its own switch (all off by
  default). When an optional `psim` executable is on PATH, the CPU, RAM, Tasks
  and Threads labels and values (and the CPU kernel row in extended data) are
  links in frozen pinned bar tooltips that launch fixed `psim` commands through
  a dedicated script; desktop bubbles stay plain. **Stats in LOAD** adds a
  section for the modules whose history is
  kept: LOAD, CPU, RAM, TEMP (labelled `Temp`), GPU and POWER, in that order
  in the graph. **Stats display** chooses **Graph** (default, titled
  **trends**) or **Table** (per-minute sliding-average table; each bucket is a
  rolling 60 s window ending now, so every new sample shifts the slices by
  one). The graph draws one line per metric — with the theme palette colours,
  auto-scaled to its smoothed bucket-averaged curve so the tiny min/max labels
  at the left match the drawn line — with the latest per-minute average at
  the right, a fixed label/plot/value width, six braille-style ticks under
  the grid and only `-Nm` / `0` labelling the time axis. The table rows run
  from `-1m` to `-5m`/`-10m`/`-15m` according to the history window. The switch
  only activates when at least one of those modules exists and only lists
  those (off by default);
  **Alerts**: a short
  summary, or the alert list (failed units, zombies with their parent,
  disk/RAM/CPU/load over their thresholds, battery health under its threshold).

Extended data adds per-core frequencies and PSI,
disk and per-process I/O, swap/zram/zswap details, Wi-Fi power and band,
the gateway and WAN IPs (with their country flag), the NET latency ping, GPU
power and temperature, and the pack power, temperature, cycles and health.

The small "htop" value in the RAM tooltip applies htop's definition of used
memory (MemTotal - MemFree - Buffers - Cache + Shmem). The first column of
the *Used* row is derived from the kernel's MemAvailable estimate: MemTotal -
MemAvailable (like the `free` CLI tool).

## Graphs

Nine tooltips open on a braille history of the window set in Data (five
minutes by default, 10 or 15 in **History window**): one sample per fast tick,
150 of them at the default 2 s interval and 5-minute window (300 at 1 s).
Every graph has the same width (250 px at the default font, 36 characters),
centred in its tooltip, so the
same window looks the same everywhere. The scale sits at the block's left
edge and the window's peak, marked `max`, ends at its right edge; either may
run over the plot when the label is long; a ruler under each graph marks the
window in five even steps, ends included; the `-5m` (or the chosen
`-10m`/`-15m`) and `0` labels sit at the block's edges, in margins every graph
block reserves, with a cell before the first tick so the `m` never touches it.
A 10- or 15-minute label is one cell longer, so the block grows by two cells
(one per margin); the bar tooltips and the desktop bubbles therefore draw the
same ruler, never a shorter one because a bubble is narrower. Both are dimmed
like the secondary text. The histories are stored in
`~/.local/state/yassm/history.json`, so restarting the shell does not empty
them; the file records the boot it belongs to, so a reboot starts with empty
graphs instead of drawing minutes the machine was not running. The arrow in
the graph title compares the last minute with the minute before: `→` steady,
`↗`/`↘` once the change reaches 10 % of the larger average, and `↑`/`↓` once
it reaches 50 %, the straight arrows marking a fast move. The rate graphs
(NET, DISK) read steady below 1000 KiB/s: at idle, the percentages would only
follow the noise.
The graphs can be switched off, and their scale chosen, in
**Settings → Bar tooltips** and **Settings → Desktop widgets** (one pair each;
the NET and DISK throughput graphs each choose logarithmic or linear
separately there, per surface). The LOAD **trends** line chart is a separate
plain-item chart: its own auto-scale per metric, min/max labels on the left,
the latest minute average on the right and braille-style ticks on the time
axis.

| Tooltip | Series | Scale | Colour |
| --- | --- | --- | --- |
| CPU, RAM, swap, GPU | one | absolute 0-100 %, or the peak of the window | normal |
| Load | one | sticky 100 %, then 120 %, then 150 % when the load reaches the current ceiling (never steps down) | normal |
| Sensors | hottest sensor | 0–100 °C frame (extends above 100 °C and below 0 °C when needed), or the peak (minimum 10 °C) | normal |
| Disk | reads + writes | logarithmic from 64 KiB/s to the next power of two (default), or linear | reads normal, writes stacked on top and dimmed |
| Network | download + upload | logarithmic (default) or linear | download normal, upload stacked on top and dimmed |
| Power (battery) | flow in watts | peak of the window | discharge normal, charge dimmed |
| Power (machine) | draw in watts (charger input when there is no total rail) | peak of the window | normal |

The rate graphs default to a logarithmic scale because a rate has no 0-100 %
meaning: with a linear scale, one burst flattens the rest of the window into a
line. The setting keeps linear available per surface: it draws each KiB/s to
the same height, but keeps the logarithmic ceiling ladder (128, 256, 512 KiB/s,
1 MiB/s…), so the axis moves only when the traffic doubles. Percentages keep a
linear scale, where the height reads as the value.

## Design choices

| Choice | Why |
| --- | --- |
| One sampler for the whole shell | multi-monitor setups share the `/proc` reads and the timers |
| Collection-aware sampling | unchecking a source in Data stops its reads and timers; hiding a bar segment does not |
| No resident process | every helper is a short-lived script wrapped in `timeout` |
| Fixed columns in tooltips | values never shift, the widget never jitters |
| One history window (5, 10 or 15 min), one fixed width | the same window everywhere, and no scrolling inside a tooltip |
| Linear scales for percentages, logarithmic for rates | 47 % reads as 47 %, while a 500 KiB/s background stays visible under a burst |
| Colour only where it means something | thresholds colour the bar; in the graphs, dim marks the secondary direction |
| Settings stay in `shell.json` | one file the shell owns |
| Bounded input | every state file is read through an `O_NOFOLLOW` open, a size check and a byte cap (history 256 KiB, power 4 KiB, net session 1 KiB), the alert log is written from short single-line fields and rotated from its last 256 KiB, the history snapshot is rejected above 1 MiB, and the ipinfo response is capped at 4 KiB, before any of it reaches QML |

## Colors

![The tooltip's themeable elements and their role names](docs/media/theme-legend.png)

*Every type in a tooltip takes a theme token and an opacity in Settings →
THEME. The desktop surface has the same roles; the bar surface adds its icons,
text, figures, widget boxes and border.*

Numbers wear the theme accent when **Accent figures** is checked for the
surface — one switch in THEME → Bar tooltips theming, one in THEME → Desktop
widgets theming — and a dim or
faint line keeps its receded tone. The **Braille plot** role defaults to the
**Accent** token (opacity 100); change it in THEME to recolour the braille
graphs. The same switch covers the bar's own values;
there, **Adaptive colors** is a dropdown that defaults to **Off** (including
fresh installs and Reset all settings). It chooses which parts of a bar widget
follow the thresholds and states: **Value** (the figures), **Icon** (the
glyphs), **Text** (the labels), **Border** (the widget frames), or **All**
(the four together). A **Delay** in seconds can require the threshold or state
to hold before the adaptive colour switches (`0` switches immediately).
Thresholds apply to the rounded value shown in the bar (Green is unchecked by
default; check it to enable the green bands):

| Module | Normal | Green | Orange | Red |
| --- | --- | --- | --- | --- |
| CPU, RAM, swap, GPU | < 10 % | 10–49 % | 50–74 % | ≥ 75 % |
| Disk | < 20 % | 20–74 % | 75–94 % | ≥ 95 % |
| Load | < 10 % | 10–49 % | 50–99 % | ≥ 100 % |
| Network | < 10 KiB/s | 10–999 KiB/s | 1000–9999 KiB/s | ≥ 10000 KiB/s |
| Power (battery) | ≥ 50 % | 25–49 % | 11–24 % | ≤ 10 % |
| Sensors | < 40 °C | 40–59 °C | 60–79 °C | ≥ 80 °C |
| Packages | normal | — | — | an upgrade is pending |

The power segment uses an inverted scale: the lower the battery, the more
alarming. The packages segment is a count, not a ratio: it only turns red while
one of the three ecosystems has an upgrade waiting.
Thresholds are editable per family in Settings, and the **Green**, **Orange**
and **Red** checkboxes above the table disable any colour globally; values keep
the normal bar colour (or the previous enabled colour) until the next enabled
threshold. With Adaptive colors enabled for a part, the selected parts take
the threshold or alert colour and the others keep their role colour; icons
also colour the battery green on mains power and alerts by severity, while the
offline network icon stays red in every mode.

The bar also keeps the bar's own ink. A THEME role left at **Default** — and
the **Text** token — is the bar's foreground: the theme colour on an opaque or
glassy bar, and the black or white the shell picks against the wallpaper while
the bar is clear. This applies whatever **Adaptive colors** is set to, so
icons, figures, labels and widget boxes stay legible on any wallpaper; a
chosen token (Accent, Green, …) still wins. With adaptive colours enabled for
a part, thresholds colour matched elements while unmatched figures follow the
**Figures** role (bar ink by default). The bar tooltips and the desktop
widgets are not affected: their Default stays the theme colour.

## Alerts

The module stays hidden until something is wrong: a failed systemd unit, a
zombie older than the alert delay, the root filesystem, RAM, CPU or load over
its threshold, or a battery health under its threshold — once the condition
has lasted that delay. Settings → Bar widgets → **Alerts** sets the five
thresholds and the delay (which is also the minimum zombie age): the defaults
are 95 % (disk, RAM, CPU, load), 20 % health and 60 s, and 0 s raises the
alert at once. The LOAD threshold runs from 0 to 200 %, since the normalised
load passes 100 % on an overloaded machine. Its icon and value show the severity; the tooltip
lists the cause and repeats the alert delay it used. It also appears when a
**required tool** is missing, even if Alerts is disabled.

## Settings

Open Settings (right-click by default; see **Clicks**). The panel has four
groups, one open at a time, with collapsible sub-sections where useful:

- **Data**: check the sources to sample, in three columns; checking one
  turns its sampling on, whether or not a widget consumes it. Unchecking one
  hides its bar segment and desktop widget until it is checked again, while
  keeping their order and corner. Then extended data for the bar tooltips and
  for the desktop widgets; one Graphs / Scale pair per surface, with separate
  **Network scale** and **Disk scale** (logarithmic or linear) choices on
  each; plus a **Public address lookup (ipinfo.io)** toggle,
  off by default, the only path to the WAN query, and an **External latency
  probe (ping.omacom.io)** toggle, also off by default, that swaps the gateway
  latency row for an external ping; plus
  **Sensors** (one toggle per detected temperature sensor and fan, a master
  **Show all**, and a pencil to rename a sensor; the pencil keeps
  its column on every row, so the boxes stay the same width; the label is the
  unit, so hiding it also covers a device that comes back under a new hwmon
  path), **Mounts** (the
  rows listed in the DISK tooltip; `/` is always on and the only one on by
  default; `/boot`, `/boot/efi` and `/efi` always stay listed even under 1 GiB),
  **Intervals** (fast sampling 1–5 s, slow sampling 5–30 s,
  and the **History window** the graphs keep: 5, 10 or 15 min), **CPU
  accounting** (Global CPU and Process CPU each choose **Per machine** or
  **Per core**; Global CPU defaults to Per machine, Process CPU to Per core)
  and **Recorder** (opt-in long-term `CSV.zst` streams under
  `~/.local/state/yassm/recorder/`, independent of displayed modules, with
  retention by days and size; needs `zstd`);
- **Bar widgets**: the bar consumers, with drag order, a cross to remove and
  + to add (fresh installs start minimal: tooltips off; Settings without frame
  or label, then LOAD, CPU, RAM and NET with icon, label and value; only those
  four data sources are checked by default, the other modules and sources are
  off until enabled) (including **Add all** to append every missing module, and a
  bar-only **Settings** glyph, installed by default, whose click opens this panel, whose hover shows the YASSM version and **Recorder ON/OFF**, and whose folded options add **Double-click: show desktop widgets**, off by default, which shows the desktop widgets on a double-click while a single click still opens Settings after the double-click window); LOAD's options choose its bar **Value** (**Relative (%)**, the default, or the **Absolute** 1-minute load average); each module row also carries **Text** (short module name, on by default for the minimal LOAD/CPU/RAM/NET modules, off for others), **Icon** (module glyph, on by default), **Value** (the reading, on by default; at least one of Text/Icon/Value stays on) and **Box** (frame, on by default except Settings and Alerts) toggles; each row except Settings and Alerts opens a folded sub-menu — Packages has its **Value** choice and pending-only switch, DISK has its **Value** choice (disk usage, the default, or I/O) and **Single** for the I/O segments (one merged segment, on by default), NET adds **Single** (one merged rate segment, on by default), and the other widgets have **Conditional display** with **If Value** `<`/`>` and a threshold, plus a **Delay** in seconds (`0` shows it at once; a higher value waits until the criterion has held that long); a pinned tooltip keeps its own conditional widget visible even when the criterion stops matching, until it is unpinned (Alerts is already shown only while an alert is active); then colors (Adaptive colors is a dropdown defaulting to Off; choose Value, Icon, Text, Border or All, with an optional Delay in seconds), widget background,
  and the **Layout** sub-section (box border, corner radius, space between
  widgets and space between label and value), followed by the **Clicks** and
  **Thresholds** sub-sections (Thresholds covers usage, disk, load, network,
  the battery and temperature, and stays visible whatever **Adaptive colors**
  is set to); the **Clicks** preset list also offers **Show desktop widgets**,
  which closes the bar tooltip, keeps the stacks shown on repeated clicks and
  brings the target monitor to its first allowed workspace when they are
  restricted to other workspaces (staying on the current workspace when they
  are allowed everywhere), with no effect when no desktop widget is
  configured; **Other metrics in LOAD** gains **Systemd units** (active and
  running service/timer counts for system and `systemctl --user`; a count that
  could not be read shows `--` rather than `0`; small `user`
  labels sit over the parenthesised user counts, and in a frozen pinned bar
  tooltip clicking a system count or a user count lists the units for that
  scope, type and active/running state (desktop bubbles stay plain);
- **Bar tooltips**: **Show tooltips** is the master switch for bar hover and
  pinned tooltips; off disables those tooltip-only samplers while desktop
  widgets keep their own bubbles and required samples if enabled. The bar
  modules present on the bar can be unfolded individually for their own options — CPU core display, LOAD processes/stats/
  top lists/other metrics, RAM swap rows, NET address mask and plot/scale,
  DISK plot/scale, sensors shown, and per-module extended data. Folded
  **Processes**, **Graphs** (show plot, rows, scale) and **Bubble** (title
  icon/value, section separators, compact) sub-sections hold the shared
  settings;
- **Desktop widgets**: folded **Placement** (screen, workspaces, stacking,
  margin, spacing), the widget list with drag handle, remove, corner and a
  folded options panel per widget, then folded **Bubble** (title text/logo,
  section separators, compact) and **Graphs** (show plot, rows, scale)
  sub-sections; module-specific options such as CPU core display, LOAD
  processes/other metrics/stats/top lists, RAM swap rows, NET mask and
  plot/scale, DISK plot/scale, sensors shown, packages value and per-module
  extended data live under their own widget.

Preferences are stored in `~/.config/omarchy/shell.json`. A grip at the top of
the panel moves it; the position resets when the panel is reopened.
Double-click a value next to a slider to type it: Enter (or leaving the field)
commits, Escape cancels, the value is clamped to the slider's range, and a
slider with a step other than 1 rounds it to the nearest step.

**Export settings**, **Import settings** and **Reset all settings** sit at the
top right of the panel. Export writes the plugin entry to a JSON file chosen in
an in-panel themed file picker (folder list, path field, Name field, JSON
filter) and asks before replacing an existing file; import uses the same
picker and validates the file before asking before replacing anything. The import never runs a click command: the file's
commands are listed and skipped unless you confirm them separately. Every
value is checked against its setting: numbers are brought back within their
bounds, unknown choices and wrong types are ignored, nested maps and lists are
filtered, and prototype keys never reach the settings. A key this build does
not know is still imported as-is, so an export from a newer version keeps its
settings; the confirmation and the final dialog say how many values were
adjusted, ignored or filtered. Both paths are limited to a regular 256 KiB
file, and the importer never executes what it reads. **Reset all settings**
asks for confirmation and reduces the plugin entry in `shell.json` to its id,
so every option returns to its default (including removing unknown/legacy
keys). Confirmations, errors and notices are drawn inside the settings panel
using the active Omarchy theme instead of external zenity windows.

### Opening the settings

The panel opens from a module click (right by default), and from three
launchers:

- **CLI**: run `scripts/install-open-settings.sh` once to install
  `~/.local/bin/yassm-settings`; then `yassm-settings` opens the panel. The raw
  call is `omarchy-shell io.github.jotenakis2.yassm open`.
- **Desktop**: the same installer writes
  `~/.local/share/applications/yassm-settings.desktop` and the YASSM icon, so
  the panel appears in the application launcher.
- **Keybinding**: add the example from
  [`docs/examples/yassm-open-settings.lua`](docs/examples/yassm-open-settings.lua)
  to `~/.config/hypr/bindings.lua`; it binds `SUPER + SHIFT + S` to the panel.
  The installer never edits your Hyprland config.

### Floating windows

YASSM leaves window rules to you. It opens its helper windows (custom command,
sensors report, alerts report, btop, htop) like any other application and does
not write to `~/.config/hypr`; size or float them with your own Hyprland rules.
An example is in [`docs/examples/yassm-windows.lua`](docs/examples/yassm-windows.lua):
copy it to `~/.config/hypr/yassm-windows.lua` and add
`require("hypr.yassm-windows")` to `hyprland.lua` once. The plugin never copies,
reads or replaces that file.

## Performance

YASSM is optimized to stay light: about **0.07 % of the machine** at the
default 2 s refresh, no resident process, and unchecking a Data source stops
its sampling. Measurements: [performance.md](performance.md).

## Requirements

Omarchy 4.5+, `bash`, `python3`, `awk`, coreutils, `findmnt`, `ps` and `systemd`. Optional:
`btop` or `htop` (left-click target), `ip` (network addresses), `curl` only for
the opt-in WAN lookup (public address and country flag),
`iw` or `nmcli` (Wi-Fi detail), `ping` (NET latency), `nvidia-smi` (NVIDIA GPU),
`less` (alerts report), `sensors` (sensors report), `grc` (colours in the
sensors report), `ss` (per-process TCP traffic in extended NET), `zstd`
(long-term recorder), UPower and NetworkManager (battery and SSID). A missing
optional tool simply hides the corresponding field.

## Update

```bash
omarchy plugin update
```

Settings live in `shell.json`; there is no configuration file to migrate.

## Uninstall

```bash
omarchy plugin disable io.github.jotenakis2.yassm
omarchy plugin remove io.github.jotenakis2.yassm
```

`remove` deletes the folder: push the repository or keep an archive first.

## License

MIT — see [`LICENSE`](LICENSE).
