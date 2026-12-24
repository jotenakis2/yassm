# Changelog

The releases after 2.1.0, newest first. `omarchy plugin add` always installs
the current HEAD; pick a tag to stay on a version.

## 2.5.99

- **Extended NET interface shows the VPN tunnel and its kind.** A small
  helper finds the active tunnel by its ARPHRD_NONE link type
  (tun/WireGuard) and route, not by a hardcoded name, then resolves its kind
  from the kernel link type, the active NetworkManager VPN service or the
  daemon: the extended interface table adds a `VPN` row such as
  `proton0 (WG)` or `tun0 (OVPN)`. While a tunnel is active, the NET bar
  segments, tooltip interface heading and desktop title use a shield glyph
  instead of the Wi-Fi/Ethernet link icon.

- **Extended NET processes appear without the extra wait.** The `net-procs.py`
  baseline stays warm with a 15 s background sample while NET is collected,
  so a hover shows the last rows at once and the immediate scan refines
  them; rows and baseline also survive closing the tooltip. When the first
  hover has no baseline yet, the 250 ms warmup retries every 100 ms until
  the baseline scan finishes instead of waiting for the next fast tick.

- **NET tooltip width stops ticking by one cell.** The PID column keeps seven
  cells, matching Linux's maximum `pid_max` (4194304), so no PID digit count
  can widen the extended NET process table and the whole bubble between
  ticks, while the column stays left-aligned.

- **CPU and RAM usage rows spread across the bubble.** The `you`, `root` and
  `others` readings keep each label next to its fixed-width value and share
  the row's full width, so the last value reaches the block edge instead of
  stopping short with uneven gaps. The CPU pressure row follows the same
  layout for `10s`, `60s` and `300s`.

- **The Settings tooltip lists the system stack.** Below the YASSM version
  and recorder state, a System section shows the kernel, Omarchy, Wayland,
  Hyprland and Quickshell versions, queried once on first use.

- **Settings sections load on demand.** Bar tooltip, bar widget, sensor,
  mount and theme tables only instantiate their delegates when their section
  or subsection is opened; the desktop section and theme role tables load
  through `Loader`s, and the export/import picker no longer browses the
  filesystem while closed.

- **Temporary pre-mapped Settings surface flag.** `settingsPreMappedSurface`
  (off by default, no UI) keeps the Settings layer surface mapped, laid out
  and painted while logically closed, with the card at opacity 0, an empty
  input mask and no keyboard focus. Opening only flips the logical state.

- **Settings opens on the first click.** The Settings gear no longer waits
  out the 400 ms double-click timer: a single click opens the panel at once
  and a second click inside the window closes it and shows the desktop
  widgets. The preloaded panel receives its host and screen at startup so
  its Repeater delegates are already built, and the dependency and app-list
  scans wait until they are actually needed.

- **Desktop bubbles no longer feed their forced width back into their
  intrinsic width.** Column bubbles leave `widthChars` at zero so the shared
  width -> block width -> content width -> bubble width cycle that logged a
  `widthChars` binding loop is broken; horizontal rows keep the hint.
- **Bar widgets Layout gains two side spaces.** **Space before first widget**
  and **Space after last widget** add 0–5 cells of empty space on either
  side of the group, both 0 by default.

- **PACKAGES mutes its flatpak rows when flatpak is not installed.** The
  installed entry and the pending-upgrades entry recede like an empty reading
  instead of looking like live counts.

- **VRAM UMA max reads again on recent aurora kernels.** These kernels
  report `limit 0` in `gpu_memory` (no ceiling on reclaimable memory), which
  left the row at `--`. YASSM now falls back to `unreclaimable_limit`, the
  ceiling that refuses an allocation, whenever `limit` is zero.

- **Desktop CPU and RAM tables give process names more room.** On a desktop
  bubble with its plot shown, the process name column grows from 9 cells up
  to the plot's block edge instead of leaving that stretch empty, so names
  like `quickshell` or `wireplumber` are cut later. The bubble does not get
  wider; with the plot off the column keeps 9 cells.

- **The PID column is narrower and left-aligned.** In every process table
  (CPU, RAM, DISK, NET, GPU) the PID cells keep the body size but start at
  the header's left edge instead of the right one, and the column shrinks
  from seven cells to five: it still fits a five-digit PID and the `(x15)`
  group label, and grows only for a longer one.

- **NET tooltips follow the split NET segments.** With **Single** on, the NET
  tooltip keeps both directions and follows **NET plot** (stacked or mirror);
  the plot choice is hidden while Single is off. With Single off, hovering the
  `↓` or `↑` segment shows only that direction's title, rate/cumulative row,
  graph and extended process column.

- **DISK's extended table pushes its Busy column to the right edge.** The
  `disk / R / W / Busy` columns are right-aligned instead of centred, so
  `Busy` ends on the bubble edge like the other justified rows.

- **DISK gains NET's Single/Dual segments.** Bar DISK in I/O mode is one
  merged segment by default (`diskSingle` on): the busier direction's lowercase
  `r`/`w` and rate. With Single off, reads and writes each get their own
  segment (`diskRead`/`diskWrite`), conditional slots and click mapping, and
  hovering one opens a `DISK R` / `DISK W` tooltip with only that direction's
  live rate, graph, extended disk column and process column (the mirror plot
  is ignored while split). The setting is exported, the Single row is hidden
  while **Value** is disk usage, and the DISK plot dropdown hides while split
  in I/O mode.

- **Clickable links stay bar-only.** Desktop bubbles are display-only, so the
  systemd counts and psim rows keep their plain value/label styling there and
  no dead link runs are emitted in the desktop context.

- **CPU, RAM, Tasks and Threads open psim when it is installed.** In other
  metrics of the LOAD bubble, the CPU, RAM (MEM), Tasks and Threads labels and
  values are clickable links only when `psim` is found on PATH: CPU opens
  `psim --0 -c --header --footer`, RAM `psim --0 -m --header --footer`, Tasks
  `psim --0 -p --header --footer`, and Threads adds `-T`
  (`psim --0 -p --header --footer -T`), all in the command terminal. The CPU
  tooltip's extended `kernel` row (label and value) opens
  `psim --0 -c -K --footer --header` (`psim:kernel`). A click only selects one
  of five fixed modes; `psim-open.sh` and `psim-view.sh` map it to fixed
  arguments, resolve the binary with `type -P` (never aliases or shell
  functions), check it is an absolute regular executable owned by the user or
  root and not group/other-writable, and run it with `env -i` and no shell
  string or `bash -lc`. `psim` remains an optional user tool: YASSM never
  installs it and the links stay hidden when it is missing.

- **The systemd counts in Other metrics are labelled and clickable.** A small
  `user` sits over each parenthesised user count, and in a frozen pinned
  tooltip the
  system counts open `systemctl list-units` (system scope) while the user
  counts open it with `--user`; the row's unit type and active/running state
  are kept in the command, shown in the command terminal.

- **DISK I/O readings use R/W instead of up/down arrows.** The bar segment in
  I/O mode (and the bar tooltip title that repeats it) marks the busier
  direction with lowercase `r` (read) or `w` (write); the desktop bubble title
  and the mirrored DISK graph captions keep uppercase `R`/`W`. NET keeps its
  arrows.

- **Other metrics percentages show their window peak.** In the LOAD bubble,
  CPU, GPU, RAM and Swap append the maximum of the kept history window and its
  age in parentheses (`CPU 10% (max 45% 3min ago)`, `now` when the newest
  sample is the peak), with the values, peaks, ages and parentheses aligned
  on one column across the rows. Tasks and Threads do the same from the
  timestamped snapshot history (`134 (max 150 3min ago)`), ignoring entries
  older than the graph window. The percentage age comes from the ring index
  and each series' interval; fewer than two readings or an unavailable
  GPU/swap omit it. The CPU peak follows the Core/global accounting mode.

- **The alerts report shows its colours again.** The report's sanitiser keeps
  SGR colour sequences (`grc` and systemd colour the journal with them) while
  still dropping every other escape and control character, instead of
  stripping their ESC byte and printing raw `[0m`/`[32m` text. Non-SGR CSI
  sequences are dropped whole.

## 2.5.0

- **Recorder streams rotate within their size cap.** The active `CSV.zst`
  stream rotates at half the configured budget and oldest files are pruned
  before each append, so a single long recording session can no longer grow
  past the size limit.

- **Settings opens without a rebuild.** The settings panel is preloaded
  after startup and stays loaded while hidden, so reopening is immediate;
  reset, import and theme copy still rebuild it. The Settings glyph gains a
  **Double-click: show desktop widgets** option, off by default: a
  double-click shows the desktop widgets, a single click still opens
  Settings after the double-click window. Importing settings applies the
  whole file in one settings write instead of rebuilding and persisting the
  entry for every key.

- **Split NET segments keep the link icon.** With **Single NET segment** off,
  each direction now shows the Wi-Fi or Ethernet glyph while its existing
  `↓`/`↑` direction indicator stays before the rate.

- **The GPU process collector follows the runtime-PM gate.** `gpu-procs.py`
  now obeys the same gate as the GPU readings: `nvidia-smi` is queried only
  for the NVIDIA cards the gate allows, inside the 500 ms shared read window,
  a card that can autosuspend is left alone during `autosuspend_delay_ms + 1 s`
  cooldown, and an asleep card has no process rows (a card in cooldown keeps
  its previous rows).

- **RAM and network PID actions carry start times.** Process rows from the RAM
  and network tables now keep the start time of every process from
  `/proc/<pid>/stat`, like the CPU and disk tables; `pid-action.py` accepts
  PID 1's start time of 0 and refuses a missing (empty) start time, so a
  frozen-tooltip TERM or KILL never targets a process that reused the PID (a
  row without a start time offers no action).

- **Unreadable systemd counts show `--`.** `systemd-stats.sh` prints `-1` for
  a scope whose `systemctl list-units` query fails, and emits no line for a
  missing `systemctl` or a scope the outer 5 s timeout killed before it
  printed; the LOAD **Systemd units** rows treat a missing scope like `-1`
  and display `--` instead of `0`.

- **Temperature graphs keep sub-zero and above-100 °C readings.** The
  hottest-sensor history (`tempHistory`) is bounded to -200..300 °C instead of
  0..100 °C, so the SENSORS graph and LOAD trends plot cold sensors and
  above-boiling readings instead of clamping them to 0–100 °C.

- **Choosing Custom keeps the previous click target until a command is
  typed.** Picking Custom or Custom (interactive) opens the command field
  without overwriting the current target while the command is empty, so the
  module keeps its previous click action until a command is filled in.

- **Documentation follows the 2.5 defaults.** README, performance notes and
  the MDD/scripts references now describe the 2 s default refresh and
  150-sample history window, the 60 s GPU rediscovery, the lazy helper
  scripts and network session read, the process cap and GPU table columns,
  the desktop process tables, `systemd-stats.sh`, the GPU power and
  temperature rows (the obsolete driver row is gone), the 45 s updates
  budget, the alerts directory `flock`, and the 36-character graph width.

- **Bar tooltips no longer redraw the desktop widgets.** Desktop bubbles now
  pull their live process tables and task counts on their own refresh tick
  instead of binding the shared arrays that bar LOAD/RAM hovers update, and a
  bar hover preserves any shared CPU/RAM rows a visible desktop bubble is
  reading. Hovering LOAD or RAM therefore no longer collapses or rebuilds the
  desktop stacks on workspace 5.

- **Desktop process tables stay compact and the swap badge reaches the
  edge.** Desktop CPU/RAM/DISK processes use compact name/value columns and
  the desktop user split tighter spacing, so RAM no longer widens the whole
  stack column; the zram/zswap badges use the small type on the desktop too,
  like in the bar tooltip.

- **SWAP in RAM desktop shows the zram value again.** Swap detail sampling
  now follows exposed desktop RAM bubbles with SWAP in RAM (and bar RAM
  tooltips), not only the Swap surface itself, so zram memory/zswap badges
  and compression values are available on the desktop as in the tooltip.

- **Desktop widget drag and drop works again.** The drag target calculation
  now reads the live positions of the desktop widget Repeater rows instead of
  the removed `desktopModuleList` id, so dragging reorders widgets in their
  column/row again even after option panels fold.

- **Desktop bubbles show CPU, RAM and DISK processes, with an independent
  Processes submenu.** The desktop CPU, RAM and DISK bubbles include their
  process tables and user split again, using a new Desktop → Processes
  submenu modelled on Bar tooltips: its own Process list mode
  (`desktopProcessMode`, moved out of LOAD) and Processes shown cap
  (`desktopMaxProcesses`, 1–30, default 10). The cap is independent from the
  bar tooltip value and also drives desktop extended NET/GPU process tables;
  process refresh timers follow exposed desktop CPU/RAM/DISK bubbles.

- **NET and GPU extended process rows follow Processes shown.** Their hardcoded
  8-row and 5-row caps are gone: both extended tables now honor the
  **Processes shown** setting (1–30, default 10), the GPU collector receives
  that limit as an argument, and the bound defaults at 10.

- **Tooltip and Desktop graphs/Bubble merge into Content.** Bar tooltips and
  Desktop widgets each fold their graph controls and bubble controls into one
  **Content** / **Contenu** submenu (graphs first), instead of separate Graphs
  and Bubble subsections.

- **Global Green/Orange/Red switches align with the widget columns.** The
  coloured enable switches use the same fixed four-column grid as the
  Text/Icon/Value/Box toggles below them, sitting over Text, Icon and Value
  while the Box column stays free.

- **Conditional display explains its DISK and other value units.** The
  Conditional display tooltip now follows the current widgets: NET rate in
  KiB/s (busier direction with Single), DISK usage % or I/O KiB/s according
  to its Value, POWER %, W, UPTIME hours, TEMP °C and percentage modules,
  without the obsolete Alerts mention; If Value gains its own value-choice
  tooltip, and the unit column fits KiB/s.

- **Disk adaptive thresholds follow the DISK Value choice.** With DISK set to
  I/O, the bar colour uses new Disk I/O thresholds in KiB/s (default
  10/1000/10000, like network rates), and the Disk threshold row switches
  from Disk (%) to Disk I/O (KiB/s); usage mode keeps the old 20/75/95
  percentage band.

- **Per-widget threshold rows say Thresholds.** Each numeric threshold row in
  a widget's folded options now starts with **Thresholds ·** / **Seuils ·**
  before its reading family, so the three fields are self-explanatory.

- **The Settings click wording is explicit.** The option under the Settings
  widget now reads **Open Settings** with choices such as **Right click (all
  widgets)**, and its tooltip explains that the same click on every bar
  widget opens Settings while a normal left click on the Settings widget also
  opens it.

- **Sensors master toggle keeps its label.** The DATA → Sensors master
  switch is always labelled **Show all** / **Tout afficher**; it is checked
  while every sensor is visible and no longer switches to **Hide all** when
  all rows are shown.

- **Single NET bar icon shows Wi-Fi or Ethernet.** With Single on, the NET
  segment now uses the Wi-Fi or wired network icon instead of the direction
  glyph; the arrow stays in the value beside the rate.

- **Thresholds live under each bar widget, with per-widget usage values.**
  CPU, RAM, swap and GPU no longer share one Usage (%) band: each has its own
  Green/Orange/Red thresholds (new fields keep the old 10/50/75 defaults and
  fall back to the legacy shared values), and all numeric threshold rows sit
  in their widget's folded options alongside the click action. The coloured
  enable switches are a direct global option at the top of Bar widgets; the
  old Thresholds submenu is gone. When none of the three colours is enabled, the
  per-widget threshold rows are hidden while the switches stay visible.

- **Bar widget clicks live under their widget.** The per-widget click target
  moved from the global Clicks list into each widget's folded options under
  its chevron, and the Settings button choice now sits under the Settings
  widget's chevron. Alerts now has the same options chevron so its click
  target is reachable too. The Clicks subsection is gone and **Pin the
  tooltip** is a direct option in **Bar tooltips**.
- **NET tooltip is two cells narrower.** Each rate column drops one leading
  space before the download and upload readings in the NET process table.

- **Optional missing tools are quieter.** Settings shows a missing required tool
  in the red warning box; a missing optional tool is now an unframed, dimmed
  note with no warning icon.
- **NET tooltip process names fit 8 cells.** The NET process table truncates
  process names to 8 cells to keep the bubble narrow; CPU, RAM and DISK keep
  their wider column.
- **Bar tooltips have a per-widget switch.** Each widget's Bar tooltips options
  carry **Show tooltip** (on by default), while the global **Show tooltips**
  switch remains the master off.

- **Adaptive bar colours choose their target.** Settings → THEME → Bar widgets
  theming turns **Adaptive colors** from a switch into a dropdown: **Off**
  (default), **Value**, **Icon**, **Text**, **Border** or **All**. The selected
  parts follow the thresholds and module states, the others keep their role
  colours; **Border** colours the widget frames and **All** covers the four
  parts. A **Delay** in seconds can require the threshold or state to hold
  before the colour switches (`0` applies it immediately). The offline network
  icon stays red in every mode. Existing boolean configurations and exports map
  on/off to All/Off.
- **LOAD trends start empty after startup.** Restored history no longer pads
  the unreported part of the window with zero samples, so the trends chart
  leaves it blank instead of drawing a flat 0 % line before the first real
  reading; trend arrows also ignore those missing samples rather than treating
  them as zero history.
- **DISK bar value can read I/O.** Settings → Bar widgets → DISK gains a
  **Value** choice: **Disk usage** keeps the default usage percentage, while
  **I/O** shows the compact busier-direction throughput rate (with its `↓`/`↑`
  arrow) like the desktop title. The DISK tooltip and conditional-display unit
  follow the selected reading.
- **Conditional bar widgets can wait.** Each widget's **Conditional display**
  gains a **Delay** in seconds: `0` keeps the instant behaviour, while a
  higher value shows the widget only after the criterion has held continuously
  for that long. The delay is stored with the rule, exported/imported with the
  rest of the settings, and respects independent NET direction slots.
- **A pinned tooltip keeps its conditional bar widget.** While a conditional
  widget's tooltip is pinned, its bar segment stays visible even after its
  criterion stops matching; unpinning hides it immediately if the criterion is
  still false, while other NET direction slots keep following their own rules.
- **Pinned tooltips survive clicking another window.** An outside click now
  releases Hyprland's input grab without unpinning or closing the tooltip, so
  a terminal or other window receives the click and keyboard focus while the
  pinned bubble stays visible; pinning again re-arms the grab.
- **Bar NET and DISK I/O values show `/s`.** Both compact rate segments now
  carry the per-second unit (`42M/s`, `↓ 4.1M/s`) while using the disk-usage
  reading stays a plain percentage.
- **Export asks before overwriting a file.** Choosing an existing export
  target now opens a themed confirmation dialog with the path; the export
  script refuses to replace an existing file unless the confirmed `--force`
  run asks it to, so cancelling leaves the original file untouched.
- **Themed dialogs show their full message.** Import and confirmation dialogs
  are wider, size themselves from the message viewport instead of clipping the
  warning list, and keep a visible vertical scrollbar whenever the content
  overflows.
- **Import shows a wait dialog.** A large import no longer feels frozen: a
  modal message appears before the settings are applied, lets the frame paint,
  and then replaces itself with the result notice when the import finishes.
- **Exports stop carrying legacy settings.** `desktopGap` and `desktopInset`
  are now explicitly exported like the other desktop options, while the
  legacy shared keys `rateScale`, `desktopRateScale` and `sectionRules` are
  migrated into their per-surface replacements and omitted from new exports
  (and no longer rewritten when changing the section style).
- **Import confirmation and result counts agree.** Confirming click commands
  no longer adds a phantom `clickApps` entry to the final imported-setting
  total, so the result reports the same number shown in the confirmation.
- **The file picker lists JSON files before folders.** The shared export/import
  picker filters files to `*.json`, sorts matching files ahead of folders and
  refreshes its sorted model when a directory loads; its scrollbar stays
  visible whenever the list overflows.
- **Desktop widgets and bar tooltips settings are reorganized.** Desktop
  widgets now keep placement, each widget's options (including extended data,
  core display, LOAD options, NET/DISK graph options, sensors and packages)
  and shared Bubble/Graphs sections folded in the same style as Bar widgets.
  Bar tooltips gain the same per-module folded option panels plus folded
  Processes, Graphs and Bubble sub-sections instead of one long flat list.
  Clicking a widget or module name now unfolds its options, not just its
  chevron, and unfolding an item in Bar widgets, Desktop widgets or Bar
  tooltips folds the others in its list. Option
  chevrons in Bar widgets, Desktop widgets and Bar tooltips all sit before
  their labels, and the
  per-module switches inside those submenus are labelled
  **Extended data** instead of repeating the module name, so unchecking
  LOAD's switch is not mistaken for disabling the LOAD tooltip itself.
- **Bar tooltips can be turned off.** Bar tooltips gains a **Show tooltips**
  master switch: off hides bar hover and pinned tooltips and stops the
  tooltip-only samplers, while desktop widgets keep their own bubbles and
  required samples; widget clicks and the Settings glyph keep working.
- **Backlight polling is on demand.** Brightness path discovery and the
  five-second sysfs reloads now start only while an extended POWER tooltip is
  hovered or an exposed desktop POWER bubble asks for extended data; without
  that consumer no brightness files are discovered or polled.
- **Graph history timers stop when unused.** With no bar or desktop graph
  consuming a series, the startup history read and the 15 s save timer no
  longer run, and the graph scope resumes them when a surface needs a series.
- **NET session writes wait for NET.** The minute `net-session.sh write`
  timer now runs only while a bar NET tooltip is hovered or an exposed desktop
  NET bubble consumes the session totals, flushing once when the last
  consumer leaves; idle minimal profiles spawn no script.
- **Startup helper scripts move to first use.** `deps.sh` runs on the first
  Settings open or Alerts need, `getent passwd` and `id -u` on the first
  process-table/dialog content, `net-session.sh read` on the first NET
  consumer, `system-age.sh` on the first Uptime bubble, and the power-rail
  discovery on the first POWER consumer. A minimal profile now spawns no
  helper script at launch.
- **Optional FileViews wait for their source or consumer.** Pressure, disk,
  wireless, swap, uptime, battery, zram and pacman-log files now keep an
  empty path until their data source or consumer needs them, avoiding initial
  async preloads and the idle pacman-log watcher. The two route files stay
  bound to the NET source because the bar needs them to find the active
  interface (otherwise NET would look offline until a tooltip opens).
- **Bar segments update per module.** Each bar segment now has its own
  reactive entry: a CPU change no longer rebuilds the LOAD, RAM, NET or
  Settings bindings, and the shared `segmentCache`/`segmentMap` objects are
  gone. This cuts the display-side cost of the minimal bar.
- **Minimal bar by default.** Fresh installs and **Reset all settings** start
  with tooltips off and a short bar: **Settings** (no box or label), then
  **LOAD**, **CPU**, **RAM** and **NET** with icon, label and value. Every
  other module and data source is off by default, so only those four sources
  are sampled until enabled in Data or Bar widgets.
- **Fast sampling defaults to 2 s.** Fresh installs and reset settings use a
  two-second Fast tick instead of one second, halving the periodic `/proc`
  reads and bar display updates; the Fast slider still offers 1–5 s.
- **LOAD bar absolute or relative value.** Bar widgets → LOAD → **Value**
  chooses **Relative (%)** (load1 divided by cores, the default) or the
  **Absolute** 1-minute load average; the same choice drives the value shown
  in the tooltip title and desktop widget title.
- **Desktop widgets click preset.** Clicks can target **Show desktop
  widgets**: the click closes the bar tooltip and always shows the stacks
  (a second click never hides them). When the stacks are restricted to
  workspaces and the current one cannot show them, the click also switches
  the desktop screen to the first allowed workspace, while a filter covering
  every workspace leaves the current one alone. It does nothing when no
  desktop widget is configured.
- **Systemd unit stats in LOAD.** Other metrics in LOAD can show active and
  running service/timer counts for both the system manager and
  `systemctl --user` on two rows (`systemd services` and `systemd timers`)
  formatted as `active 61 (33) running 24 (31)`, where each parenthesised
  number is the user manager count and both rows share fixed numeric column
  widths so the columns line up; the counts are sampled only while a LOAD
  bubble with the option enabled is open or exposed.
- **NET is a single segment by default.** Fresh installs and reset settings
  show NET as one merged rate segment (`Single` on); the two-direction split
  remains available by unchecking **Single** in the NET widget options.
- **Per-disk I/O and busy.** Extended DISK tooltips replace the bare I/O
  line with a Disks table (Disk / R / W / Busy header, one row per whole disk,
  and a Total row, hidden when only one disk is listed). `% busy` comes from
  `/proc/diskstats` `io_ticks`. The aggregate graph is unchanged. The proc
  (user) table likewise uses R/W column headers instead of inline R/W
  prefixes. Fake/ignored block devices (udev
  `UDISKS_IGNORE=1`, `SYSTEMD_READY=0`, or sysfs `hidden=1`; for example
  Apple's auxiliary NVMe namespaces) are probed once and left out.
- **Mount deduplication.** Mounts pointing to the same filesystem
  (`size:used:fstype:source`, covering btrfs subvolumes and bind mounts)
  collapse to one row: `/` wins, otherwise the shortest mountpoint. Explicitly
  checked aliases survive, and tiny unselected mounts are hidden; two distinct
  devices with identical usage stay separate.
- **GPU runtime-PM gate and per-process collectors.** GPU readers now follow
  the kernel autosuspend state (500 ms shared read window, cooldown based on
  `autosuspend_delay_ms`, NVIDIA rest when suspended). NET extended shows
  per-process TCP throughput without root via `ss` + socket inodes/cgroup
  fallback, and GPU extended lists per-process engine use and GPU memory from
  DRM `fdinfo` + `nvidia-smi pmon`. CPU and disk warm-up samples now arrive
  after 250 ms instead of 1 s.
- **LOAD trends.** The optional STATS section of LOAD is now a real line
  graph named **trends** per kept metric — Load first, then CPU, RAM, Temp,
  GPU, Power — with theme palette colours, tiny min/max labels on the left
  (computed from the smoothed bucket-averaged curve so the scale matches the
  drawn line), the latest per-minute average on the right, fixed label/plot/
  value widths, six braille-style ticks under the grid and only `-Nm` / `0`
  on the time axis. **Stats display** chooses **Graph** or the legacy
  per-minute **Table** per surface.
- **Long-term recorder.** Settings → Data → Recorder (opt-in) writes private
  `CSV.zst` streams under `~/.local/state/yassm/recorder/`: one fast sample
  stream and one 30 s top-5 CPU/RAM process stream with UID and summable
  `cpu_s`. Metrics are independent of what the bar/desktop displays, zstd runs
  single-threaded at level 1 (`-1 -T1`) with frame checksums and a failed
  append is rolled back to the previous frame boundary; frames are appended
  with fsync, and retention is bounded by age and size. Settings offer Open
  folder and Copy analysis prompt actions.
- **CPU power via RAPL.** POWER gains an extended-independent CPU power row
  read from `/sys/class/powercap/intel-rapl:0/energy_uj`
  (`max_energy_range_uj` wrap-around handled, first sample baseline, periodic
  retry while permission is unavailable, no elevation). It is shown only in
  POWER when the platform exposes RAPL.
- **UPTIME current date.** The Uptime tooltip and desktop bubble start with a
  `Current date` / `Date actuelle` row, formatted with the session locale.
- **Multi-GPU discovery and readings.** `detect-gpu.sh` reports every DRM
  card (up to 4) with its driver, PCI slot, `pci.ids` name, matching hwmon
  found by `PCI_SLOT_NAME`, VRAM used/total, temperature, board power and busy
  source (sysfs, AGX or `nvidia-smi`). The primary card is chosen by largest
  VRAM; the GPU tooltip lists each card independently while the bar, graph and
  alerts keep the primary. Fixture tests cover the discovery and per-card state
  without requiring multi-GPU hardware.
- **Hardened collectors.** `/proc` and pseudo-file snapshots are bounded in
  memory (bytes, lines and field lengths) and rejected whole when truncated or
  malformed, keeping the previous values and baselines. The process sweep now
  emits compact rows from `proc-snapshot.sh`, rejects oversized sweeps, detects
  duplicate/sparse rows and never feeds a partial scan into CPU percentages.
- **Clickable WAN address.** In a frozen pinned NET tooltip, clicking the WAN
  address opens its `https://bash.ws/whois/<ip>` page. The real address rides
  in a hidden action even while the address mask is on.
- **Per app process mode.** Settings → Tooltips → Process list gains Per process
  and App. App groups every PID of the same process name and owner across all
  processes before applying Processes shown to the CPU, RAM and DISK tables.
  In Per app mode the PID column reads `(xN)` when several PIDs share the
  name (a lone PID keeps its number); clicking it in a frozen tooltip opens
  the confirmation dialog for every PID of the group, with pidfd-checked
  TERM / KILL and copy commands for another user. Desktop widgets have their
  own Process list choice for the LOAD top CPU and RAM lists; those rows stay
  display-only. The bar LOAD top CPU/RAM rows follow the bar's Process list
  mode too, and their grouped `(xN)` rows are clickable like the other
  process tables.

- **Settings and theme polish.** Adaptive bar colours are **off by default**
  (fresh installs and Reset all settings); the braille plot role defaults to
  the **Accent** token. Network and Disk log/linear scales are now separate
  settings per surface; **No box for alerts widget** mirrors the settings
  option. A **Reset all settings** button sits beside export/import in the
  settings header and reduces the plugin entry to its id after confirmation.
  Confirmations, errors, notices and the export/import file picker are drawn
  inside the settings panel with the active Omarchy theme; the external zenity
  dependency is gone. The settings glyph tooltip shows **Recording ON/OFF**.
- **Collector and interaction fixes.** NET per-process traffic uses the `proc`
  heading and the DISK `proc (user)` grid (PID / Process / down / up / User),
  shows `< 1 KiB/s` with a fixed space and `--` for none, and recovers the
  owner uid from `user-<uid>.slice` / `user@<uid>.service` cgroup paths. The
  multi-PID TERM/KILL dialog lists every PID and shows the app/process name at
  the right of its title. LOAD trends and table/fixes include the 250 ms
  per-disk warm-up, `/boot/efi` (and `/boot`, `/efi`) kept in DATA → Mounts
  even under 1 GiB, the sensors report calling `grc --colour=on sensors`, and
  the desktop workspace picker switching away from "all workspaces" when a
  number is ticked.

## 2.4.4

- **Copy actions for another user's PID.** The PID dialog for a process owned
  by another user now offers COPY PID, COPY TERM (`kill -TERM <pid>`) and
  COPY KILL (`kill -KILL <pid>`), with brief copied feedback, so the command
  can be acted on manually. No elevation path is added.

## 2.4.3

- **Elevated signalling removed.** The process dialog no longer runs a helper
  from the user-writable plugin checkout with administrative privileges. Only
  processes owned by the current user are signalled (through the pidfd
  start-time check); another user's process shows a notice and hides TERM and
  KILL. No elevation is requested.

## 2.4.2

- **PID signals are guarded against PID reuse.** The confirmation now reads
  the process owner, command line and start time from `/proc/<pid>/stat` in
  one inspect step. TERM and KILL open a pidfd, verify that the start time
  still matches and signal through `pidfd_send_signal`. If the original
  process exited or its PID was reused, nothing is signalled and the dialog
  reports that the process is gone. The bundled helper requires Python 3.

## 2.4.1

- **DISK mountpoints check access before opening.** Clicking a mountpoint in a
  frozen DISK tooltip now runs `test -x` first; an inaccessible mountpoint
  reports a YASSM notification instead of launching the default file manager.

## 2.4.0

- **Pinned tooltips freeze and act.** A pause button on a pinned tooltip
  freezes its content; the same button resumes live updates. While frozen,
  clicking a PID in a process table opens a confirmation dialog with the full
  command line and TERM / KILL / CANCEL, signalling the user's own processes
  directly (the elevated path for other users was removed in 2.4.3). The
  tooltip hides while the
  dialog is open so no part of the modal can be masked, and clicking a
  mountpoint in the frozen DISK tooltip opens the default file manager there.
  A pinned tooltip follows bar hover after a short dwell, a frozen one never
  switches, and the pin button can be assigned a double-click.

- **CPU accounting.** Data → CPU accounting lets Global CPU choose Per machine
  (default) or Per core, and Process CPU choose Per core (default) or Per
  machine. Threshold colours stay on the per-machine figure; the bar CPU field
  reserves a fourth digit past nine cores in per-core mode.

- **The LOAD graph has a sticky frame.** Its scale starts at 0–100 %, steps to
  120 % once the load reaches 100 %, then to 150 % once it reaches 120 %, and
  never steps down or past 150 %. **Stats in LOAD** adds a per-minute sliding
  average table for the kept history modules, and the LOAD data table pairs
  each load average with its CPU-normalised percentage on one row.

- **Bar settings widget.** A bar-only Settings glyph is installed by default
  and opens the panel on click; hovering it shows the YASSM version from the
  manifest. **No box for settings widget** hides its box while Boxes stays on,
  keeping the glyph aligned and dropping the extra horizontal box padding.
  The bar Capteurs bubble gains a shown-sensors limit, and **Add all** is
  available in Bar widgets.

- **DISK process I/O uses the CPU/RAM grid.** `proc (user)` now shows the same
  PID / Process / value / User table, one row per PID with its effective UID
  from `disk-io.sh` and a fixed `R … W …` value field. A width feedback loop
  that counted internal PID/mount markers as cells was fixed, with regression
  guards covering every private-use run marker.

- **Graph legends and ruler labels.** The `-10m` / `0` ruler labels sit one
  space from the first and last tick instead of at the block margins, ticks
  stay aligned with the plot, and the scale label is flush with the bubble
  edge. A new **Graph legend** theme role covers scales, peaks and mirror
  captions, leaving ticks and `-Nm` / `0` on **Graph axis**.

## 2.3.1

- **Settings import keeps opacity-only theme roles.** A role whose colour
  stays on Default is exported as `{ "token": "default", "opacity": N }`.
  The import accepted only the theme colour tokens and dropped `default`, so
  importing an exported role opacity (for example bar tooltip Column headers
  at 50 %) left it at 100 %. `default` is now accepted as a role choice.

## 2.3.0

- **The graph history window is configurable.** The graphs were hard-coded to
  five minutes in the history ring, the minute ruler and the trend arrow. One
  setting in Data → Intervals now selects 5, 10 or 15 minutes, and the bar
  tooltips and desktop widgets draw the same span; the ruler labels, ticks and
  stored history follow it, and the trend still compares one minute with the
  one before at any window.

- **The process tables list one row per PID.** The CPU and RAM tooltips now
  open with a PID / Process / CPU (or RAM) / User header, with the PID in the
  small font to keep the column narrow and the owner name capped at eight
  cells. The two Top 5 lists in LOAD reuse the same table, with a seven-cell
  CPU value column so a process using every core still fits.

- **The LOAD bubble counts tasks and threads.** Other metrics gains the global
  task and thread counts, behind their own switch on each surface (off by
  default). One task is one userland process, kernel threads are left out like
  htop's default view, and the switch wakes the process snapshot on the slow
  interval while the bubble is open; with it off, hovering LOAD costs nothing.

- **LOAD's Other metrics adds the swap reading.** The used swap percentage now
  follows RAM in that section, with a dash on a machine without swap, using
  the same switch pattern as the other readings.

- **Packages includes the local Omarchy plugins.** The packages segment counts
  the third-party Omarchy plugins alongside pacman, flatpak and mise, and the
  tooltip gains an enabled / installed row for them. The plugins shipped with
  Omarchy do not count, and pending upgrades still cover the three package
  ecosystems only.

- **The graph ruler uses five even steps.** Every graph draws five evenly
  spaced ticks with the ends included, in margins every block reserves so the
  ruler stays the same width; a 10- or 15-minute label widens the block by one
  cell per side instead of shortening the plot.

- **Thresholds stay visible with Adaptive colors off.** The Thresholds
  sub-section in Bar widgets no longer disappears when Adaptive colors is
  unchecked, so the values can be edited before turning the colours on.

- **The absolute temperature graph is fixed at 0–100 °C.** The Sensors graph
  in Absolute mode no longer frames itself on the warm and critical
  thresholds; it always covers 0 to 100 °C. Auto still follows the peak of the
  window.

- **The process snapshot survives races in `/proc`.** A process that exited
  while `find` walked `/proc` made the snapshot script abort before the
  process list, leaving the widget with no process reading; the error is now
  absorbed, and an empty snapshot no longer replaces the previous baseline (a
  failed read could make every process read 0.0 %).

## 2.2.5

- **The click map import only keeps real click modules.** The command consent
  dialog printed the key from the imported file verbatim, so an unknown key
  with line breaks or a long label could distort the list and push a real
  command out of view. The import now accepts `clickApps` entries only for the
  twelve modules the click editor offers (and maps the legacy `battery` key to
  `power`), refuses the rest, and the dialog names each command with the fixed,
  translated module label instead of the file's key.

## 2.2.4

- **Only click commands the dialog can show in full are imported.** The import
  kept up to 256 commands and stored each one up to 4096 characters, while the
  consent dialog printed eight abbreviated lines: a payload could sit past the
  cut or in a command the user never saw. The import now keeps at most twelve
  single-line commands of 160 characters, refuses the rest (and reports them in
  the guard summary), and both the import summary and the consent dialog print
  every kept command in full, with no abbreviation and no "and N more".

## 2.2.3

- **The settings import gates every click command.** Execution knows two
  command flavours: `cmd:` (the terminal waits for Enter) and `cmd2:` (it
  closes when the command exits). The import only recognised `cmd:`, so an
  imported `cmd2:` target could be stored without the command-specific
  consent. Both now go through the same shared predicate
  (`Format.isCommandTarget`), at import and in the click-target editor.

- **The command consent dialog names the commands.** It listed only their
  count, so a file could hide a target behind "three commands". The import
  summary and the consent dialog now list `module : command`, flattened and
  capped, and zenity runs with `--no-markup` so a command cannot inject Pango
  markup into the dialog.

## 2.2.2

- **The process CPU percentages read per core.** The CPU tooltip's process
  table and the LOAD top list now show each process the way `top` does: one
  saturated thread reads 100 %, not 100 divided by the core count, and a
  multithreaded process can climb above 100 %. The machine totals — the bar
  segment, the LOAD CPU row and the you / root / others split — stay shares of
  the whole machine.

- **A process never reads more than its threads.** The sampling window is
  measured between two read completions, and a read that took a few
  milliseconds longer than the previous one could push a single-threaded
  process just past 100 % of a core. The thread count from
  `/proc/<pid>/stat` now caps it, so `yes` reads at most 100 % while a process
  with eight threads can still reach 800 %.

## 2.2.1

- **The LOAD top CPU list samples a fresh window.** Its percentages came from
  the tick delta between two snapshots, and the first sample after a gap was
  divided by the whole gap: a burst at 100 % then read as a fraction of a
  percent until the next sample. A snapshot older than three refreshes is now
  only a baseline (with a one-second warm-up), and opening the LOAD tooltip
  starts from a clean baseline instead of reusing the stale average.

- **The desktop LOAD top lists follow the bubble's exposure.** They sampled
  every five seconds whether or not the stack could be seen. They now run at
  the bar's fast interval and stop while a window covers the stack, while
  another workspace is shown, and while the output is off or the session is
  locked — the same exposure signal the other desktop readers follow. The rows
  keep up with the live CPU figure, and a covered desktop costs nothing.

## 2.2.0

- **Every graph scale reads from the block's margins.** The scale starts at
  the block's left edge and the window's peak, marked `max`, ends at its right
  edge — either can run over the plot when the label is long. The text is laid
  out at the width the widget already has, so no table moves.

- **The graph axis carries a tick at both ends.** The ruler now has one tick
  per minute, ends included; the end ticks use the cell-edge bars (`▏`/`▕`),
  so the braille plot no longer overhangs the 5-minute tick by a pixel. When the widget leaves at least six cells around
  the plot, the `-5m` and `0` labels move to the block's edges, in that margin;
  a graph with fewer than six spare cells keeps the labels at the ends. The NET
  widget reserves those six cells for itself (it has no centred table), so its
  labels always sit in the margin. No width is added anywhere else, so centred
  tables keep their old geometry.

- **The settings import is guarded.** Every value is checked against its
  setting before it is applied: known numbers are clamped to the bounds the
  UI uses, choices are checked against their list, nested maps and lists are
  rebuilt entry by entry (prototype keys never reach the settings), and
  invalid values are ignored instead of the whole file. A key the running
  build does not know is still imported as-is for forward compatibility. The
  confirmation and the final dialog report how many values were adjusted,
  ignored, filtered or kept as unknown; a file that only contains invalid
  values says so instead of failing silently.

- **Paired rows share one grid.** The GPU consumption and memory pairs put
  Power above Driver with their values on one column, and the POWER machine
  block puts Screen under Total and Keyboard under Charger instead of
  right-aligning the second pair as a whole.

- **The metric alerts are configurable, and the CPU and load join them.**
  Settings → Bar widgets → Alerts sets the disk, RAM, CPU, load and
  battery-health thresholds and how long a condition must last before it
  raises an alert (0 s raises at once). The five clocks start when the condition first holds and reset when
  it lets go, so a spike does not alert and a static reading (battery health)
  still flips on time. Defaults keep the old thresholds — 95 % for disk, RAM,
  CPU and load, 20 % health — and an existing install starts with a 60 s
  persistence. The same delay is the minimum zombie age, so one setting covers
  them all;
  the Alerts widget repeats it (`Raise after 60 s`) whenever a delayed alert
  is up, and systemd units stay immediate.

- **LOAD can close with other metrics.** Settings → Bar tooltips and → Desktop
  widgets gain an *Other metrics* group of independent switches: CPU and GPU
  utilisation, the RAM used percentage, DISK read/write and NET
  download/upload throughput in fixed-width fields (the process-row fields),
  so the rows do not move while the rates change. Each adds its row to a section at the end of the LOAD
  widget headed **Other metrics**, aligned like the rest; with none on, the
  widget is unchanged, and a missing GPU prints a dimmed `--`. Two more
  switches add the top five processes by CPU and by RAM under that section,
  one row per PID with the PID in a fixed column (fixed name and value
  columns too, so the table never shifts), fed by the same snapshots
  the CPU and RAM tooltips use (the desktop refresh runs every five seconds).
  The two lists wake independently, so enabling both never leaves the RAM one
  empty.

- **The DISK plot can mirror too.** Settings → Bar tooltips and → Desktop
  widgets gain *DISK plot*, with the two choices the NET plot already has:
  **Stacked** (the default, reads normal and writes dimmed on top) and
  **Mirror** (writes above the zero line, reads below, one ink, W/R marks and
  a ±max scale on each half). The choice is per surface, and an existing
  setup keeps the stacked graph.

- **Justified lines land on the right edge.** The floor that aligns a
  value with the widget edge counted a Nerd Font icon as two cells (it is one
  astral character, but one column), so a row in a block holding an icon could
  end one column past — or short of — the others. The floor now counts an icon
  once, like the renderer; swap, machine and sensor values share one edge.

- **The RAM widget can carry the swap readings.** *SWAP in RAM* in Settings →
  Bar tooltips and → Desktop widgets repeats the Swap rows under the RAM
  widget: usage, devices, zram and zswap, without the graph or the
  devices/zram/zswap titles (each pool row keeps its name), and before the
  process table. The rows follow the Swap module's Extended choice, so the
  section matches that tooltip. Off by default, per surface.

- **The extended Power block reads the backlights.** The machine section gains
  the display and keyboard brightness on one line, as percentages of each
  device's own maximum, in the bar tooltip and the desktop widget. The sysfs paths are
  discovered once by `brightness-paths.sh`, then four FileViews read them every
  five seconds with no process; a device that is absent simply leaves its row
  out, and a machine with neither a pack nor an SMC rail keeps the machine
  block for the lights alone. Extended mode only.

- **Compact tooltips actually compact.** The switch removes the empty line
  above each section, but a Qt Column drops an item whose width is zero, and an
  empty gap row is exactly that: the row sat at the top and stayed out of the
  height, so the bar tooltip and the desktop widgets never changed. A gap row
  now keeps one pixel of width, and the widget shrinks or grows by one line per
  section as the switch says.

- **The NET widget can be one segment, and its plot can mirror.** Settings →
  Bar widgets gains *Single NET segment*: one reading, the icon of the busier
  direction and its rate. Settings → Bar tooltips and → Desktop widgets gain
  *NET plot*: **Stacked** (the default) keeps the total with the upload dimmed
  on top; **Mirror** puts upload above the zero line (dimmed like the stacked
  plot) and download below in the normal ink, with an ↑/↓ arrow at the right,
  a zero axis in the middle and its own ±max scale on each half.

- **The colour picker stays reachable.** The token list opens above the trigger
  when the space below is too short, or on the larger side when neither fits,
  and the popup caps to that space and scrolls. The last tokens (Green, Orange,
  Red, Blue) are no longer cut off at the bottom of the settings card.

- **The slider values accept typing.** Double-click the value next to a slider
  (including the THEME opacity values) to type a number: Enter or leaving the
  field commits, Escape cancels, the value is clamped to the slider's range,
  and a step other than 1 rounds it to the nearest step. Dragging and the
  wheel are unchanged.

- **The settings scrollbar pages.** Clicking the empty track above or below the
  handle scrolls one page, and the track lights on hover; dragging the handle
  still works as before.

- **Desktop widgets can live on several workspaces.** Settings → Desktop
  widgets → Workspaces is now a multi-select: every workspace (the default),
  one, or any set of the ten slots the bar shows. The old single-value setting
  is still read, so an existing configuration keeps its filter. A layer
  surface cannot be bound to a workspace, so a stack still hides its surface
  elsewhere.

- **The bar tooltips can wear the module icon.** Settings → Bar tooltips gains
  *Icon in the title*: the module's glyph sits before the title, like a desktop
  widget, with the NET segments sharing the wifi or ethernet glyph. Off by
  default, so the title is unchanged until it is turned on.

- **The bar keeps the bar's ink.** A THEME role left at Default — and the Text
  token — is the bar's own foreground: the theme colour on an opaque or glassy
  bar, and the black or white the shell picks against the wallpaper while the
  bar is clear. With Adaptive colors off, the icons, the values and the widget
  boxes all take that ink, so the bar stays legible on a light wallpaper as
  well as a dark one; an explicit token still wins, and with Adaptive colors on
  the thresholds keep the values. The bar tooltips and desktop widgets are
  unchanged.

- **One appearance model for the bar and its widgets.** The bar widget, the
  bar tooltips and the desktop widgets share one set of role names and defaults:
  titles, headings, labels, small notes, alerts, numbers, units, table headers,
  the graph braille plot and its axis, the core readings and bars, icons, boxes,
  and the widget surface and border. Each surface keeps its own overrides, so
  tuning one never moves another. Settings → THEME has three subtrees — bar
  widgets, desktop widgets and bar tooltips — each listing its roles with a
  colour droplist over the theme's closed token list, every token shown with
  its swatch, and an absolute opacity slider; the accent-figures switches live
  there too. Per-line dimming and the
  old surface opacity keys (`tooltipOpacity`, `boxOpacity`, `secondaryOpacity`,
  `desktopOpacity`, `desktopSecondaryOpacity`) are gone. The graph block has two
  roles only: `braille` for the plot and `axis` for the scale, the peak and the
  minute ruler, drawn as one run. SSIDs and dates are single value runs,
  the right-aligned small notes meet the table edge, and the settings panel
  opens with every section folded, wider, with the scrollbar clear of the text.

- **The package counts are a data source.** Settings → Data → Packages counts
  pacman (explicit, total and repository-less `-Qm`, starred), flatpak packages
  (user and system, runtimes included) and mise tools (user and system
  configs); the bar segment shows the grand total of the three ecosystems, its
  carton switches to a carton with an up arrow while an upgrade is waiting, and
  the tooltip repeats the last update date the Uptime widget already knows. The same block also counts the **pending
  upgrades** of the three ecosystems — `checkupdates` (which syncs into a
  throwaway database and leaves the real one alone), `flatpak remote-ls
  --updates`, `mise outdated` — on an hourly timer of their own, since that
  check talks to mirrors and registries; a row with nothing to do stays dim,
  and a check that cannot answer shows a dash. The bar segment can wait for
  the first pending upgrade (**Only when updates are pending** in Settings →
  Bar widgets), so it stays hidden while every ecosystem is up to date. A
  missing tool shows a dash, the bar segment is off by default, and the click
  is inert.

- **The LOAD widget can show pressure tables.** Settings → Bar tooltips and
  Settings → Desktop widgets each get a **LOAD pressure table** toggle: the
  CPU, RAM and disk PSI **some** averages (10 s, 60 s, 300 s) under the load
  graph, then the RAM and disk **full** averages — the kernel exposes no
  `full` line for the CPU. The labels sit at the widget's left edge and the
  three windows stay one column block centred over it. The
  LOAD tooltip registers for the pressure samplers while the tables are on, and
  PSI is read on the fast tick — the tick already exists, so live averages cost
  three pseudo-file reads and no extra timer. A desktop stack that the screen
  cannot show (another workspace, a window over it, output off, lock screen)
  stops its detail samplers until it is back; graph histories keep running.
- **Settings can be exported and imported.** Two icons at the top right of the
  panel write the plugin entry to a JSON file you choose, or read one back.
  The file is a regular 256 KiB maximum; the import validates it, asks before
  applying and never runs its click commands unless you confirm them
  separately. The panel hides while a file dialog is open, so the dialog is
  above it and keeps the focus; the export icon sends out, the import icon
  brings in.
- **The CPU cores can draw as a pulse.** **Core display** in Settings → Bar
  tooltips and in Settings → Desktop widgets switches the core section
  between the text grid and one vertical bar per core (two characters tall,
  sixteen levels); a wider core set spreads over balanced rows, still one bar
  per core. Pulse hides the per-core frequency; the text grid keeps it when
  extended data is on, and the setting tooltip says so.
  Up to twelve cores stay on one line, the chart is centred in the widget, and
  the core numbers sit in the normal grid so they stay directly under their bar.
  The two surfaces choose independently.

## 2.1.0

- **The runtime scripts now live in `scripts/`.** The QML paths, tests,
  `check.sh`, CI globs and docs follow; `check.sh` stays at the root, and a
  regression guard fails when any QML `resolvedUrl("*.sh")` no longer exists.
- **The installation date survives a purged pacman log.** It is the oldest
  plausible of the log's first line, the root filesystem birth time and the
  `base` package `INSTALLDATE`; an empty, zero, out-of-range or foreign value
  is ignored.
- **The POWER tooltip title reads `battery` / `batterie`** instead of `batt.`;
  the `On batt. for` / `Batt. depuis` rows are unchanged.
- **The rate-scale setting is named `Network & Disk scale`** (French: « Échelle
  réseau et disque ») instead of `NET & DISK scale`.
- **The graph history only persists what a graph surface can show.** The
  snapshot keeps the collected series of modules displayed on the bar with
  graphs on, or in a desktop widget with graphs on; an empty snapshot is not
  written. Disabling a source clears its histories, so a restored graph never
  shows stale samples.
- **Desktop extended widgets line up on the right edge.** GPU usage and power
  share one line, the SWAP device groups, NET interface values, DISK
  I/O/pressure rows, POWER and UPTIME values reach the widget edge, and the
  sensor and fan sections keep their two-column (four-field) grid. The DISK
  usage table keeps the paired mounts of the default desktop view, extended
  or not, and the NET IO row keeps its download/upload pair there too. A swap
  reading that rounds to zero GiB is written as a bare `0` (the zram row no
  longer says `0 GiB`).
- `docs/scripts.md` and `docs/scripts-fr.md` document every script.

## 2.0.6

- **The state readers open with O_NOFOLLOW.** `load-history.sh`,
  `power-state.sh`, `net-session.sh` and the alert report read through `dd
  iflag=nofollow` with a byte count, so a path swapped to a link between the
  check and the read fails instead of following it.
- **The remaining writers validate and bound their input.** `save-history.sh`
  rejects a snapshot over 1 MiB (and reads at most one byte past the cap);
  `power-state.sh` and `net-session.sh` accept only 1–18 digit numbers, so a
  state file keeps the shape the reader expects.
- **The alert history stays short.** `alerts-log.sh` strips tabs and newlines
  from the label, caps both fields, and rotates from the last 256 KiB of the
  log; `alerts-view.sh` caps the same read and ignores a row whose timestamp is
  not a short epoch.
- **Desktop entries and the pacman log are read in bounded pieces.**
  `launch-app.sh` caps the `Exec=`/`Terminal=` lines, `list-apps.sh` caps the
  displayed name, and `system-age.sh` reads the last 2 MiB and the first 64 KiB
  of `/var/log/pacman.log`.

## 2.0.5

- **The last two state readers are capped.** `power-state.sh` refuses a file
  over 4 KiB and reads through `head -c`; `net-session.sh` refuses a file over
  1 KiB, caps the read, and accepts only 1–18 digit totals, so neither the
  parse nor the echoed line can be made arbitrarily long before the shared
  shell collects it.

## 2.0.4

- **The stored history is read defensively.** `load-history.sh` only accepts a
  regular file, refuses a link or a special file, and caps the read at 256 KiB
  before anything reaches the QML parser at startup.
- **The ipinfo response is capped.** `wan-lookup.sh` stops the response at
  4 KiB before the collector, so the timeout is no longer the only bound.
- **The external latency probe is a named opt-in.** The latency row pings the
  local gateway by default; **Settings → Data → External latency probe
  (ping.omacom.io)**, off by default, swaps it for the external ping, per widget.

## 2.0.3

- **The latency row measures the local gateway.** It no longer pings
  `ping.omacom.io`; the only external request left is the opt-in WAN lookup.
  The README's local-metrics claim is now true with the lookup off.

## 2.0.2

- **The WAN lookup belongs to the requesting widget.** A second bar or desktop
  instance with the lookup off no longer triggers the shared refresh or shows
  another instance's WAN address; the request and the WAN row both follow the
  requesting widget's opt-in.

## 2.0.1

- **The public-address lookup is opt-in.** Nothing is sent to `ipinfo.io`
  until **Settings → Data → Public address lookup (ipinfo.io)** is enabled;
  the WAN row reads `--` otherwise, while the LAN, gateway, SSID, band and
  latency stay local. This answers the marketplace review's privacy finding.

## 2.0.0

- **Readings lead, labels follow.** CPU cores read `01 → 4%`, with the number
  dimmed on the desktop widgets. The GPU driver share no longer needs extended
  data, on either surface, and the desktop widget puts objects and driver on
  one line at the widget edges (the bar tooltip stacks them). RAM keeps the
  cache in the default view and lays its figures out in two columns, flush
  left and flush right, on the desktop widgets; the load readings pair the
  same way, and the swap widget's default view names the compression pools in
  use (`zram`, `zswap`, or both) in a second column, while its extended view
  lists them like the bar tooltip. The network's default view now carries the
  WAN IP, the latency and the Wi-Fi band on both surfaces. The desktop
  widget pairs the two directions on one line (`↓ … cum …` / `↑ … cum …`),
  as it does LAN / WAN and SSID / band; a wired link drops the
  SSID/band line. The two-direction cells use fixed-width fields: a rate
  crossing K/M/G or a cumulative gaining a digit no longer resizes the whole
  desktop stack every tick. The grid uses fixed-width cells with the values
  right-aligned, like the RAM figures, so the right column starts on one line
  and every value ends on the widget edge; it also drops the country-flag
  glyph, which is narrower than two monospace cells. The latency line is
  justified the same way (`ping.omacom.io` left, the reading right). The latency and the Wi-Fi details now sample while a
  NET desktop widget exists, not only while the bar tooltip is hovered.
  Extended views stay identical on the bar and on the desktop. The htop comparison stays in
  the bar tooltip, where its column fits.
- **Sensor rules live in one place.** Hiding, display names and path
  bookkeeping moved to `lib/Sensors.js`, shared by the tooltip builder and the
  settings panel: the panel copy did not neutralise control characters in a
  driver label, and the two copies had drifted. The hidden list is indexed once
  per build instead of being scanned for every sensor.
- **Second audit pass on widths and runtime.** A desktop widget no longer
  reserves the width of the process table it hides (the left stack is ~28 %
  narrower), the history snapshot travels on stdin instead of a ~32 KB command
  line, and a corrupt history file is sliced before it is parsed.
- **Stability and audit pass.** Data checkboxes now resynchronise every
  sampler immediately; sensor hiding survives a restart and can be undone
  after a hwmon path change; desktop stacks no longer share the bar's mount
  width; middle-corner stacks stay aligned when scaled; the settings card
  sits below the bar and its grip is reachable; alert lists, long network
  values and process owners are bounded; graph trends follow the GPU cadence
  and stacked series; the battery estimate no longer uses a stale power rail.
- **Graphs no longer inherit a previous boot.** `history.json` now records the
  boot id: a file saved before a reboot is ignored, so the five-minute window
  starts empty instead of drawing minutes the machine was not running. A shell
  restart within the same boot still restores it, as before.
- **Desktop widgets keep their static rows.** The run model that draws the
  dim rules, scales and section titles was filled from a handler of the line
  text that read a binding QML had not re-evaluated yet: the model stayed
  empty, the row drew at height 0, and every line whose text never changed
  again stayed invisible on the bar tooltips and desktop widgets (graph
  scales, `-5m … 0m` rules, `données`/`cœurs`/`mémoire`/`utilisation`/
  `températures` titles, GPU `mémoire`, swap `périphériques`). The runs now
  follow a binding, so the row is filled on the first pass.
- **Desktop stacks share the section rules.** In a column the widgets already
  used the widest width; the section separators kept the width of each
  module's own lines, so GPU and swap showed a short rule floating in a wide
  widget. The block now takes the shared width, with the plot still centred.
- **A desktop Capteurs widget can keep only the hottest sensors.** A slider in
  the desktop widgets settings (0 = all, capped at ten) trims the temperature
  rows to the X hottest selected ones. The bar tooltip and the graph are
  unchanged.
- **The Battery module is now Power.** Its id is `power` (the old `battery`
  settings, order, desktop corner and click are read as aliases, so nothing is
  lost), and the tooltip has two independent blocks: **battery** (pack flow,
  state, remaining, smoothed rate, pack power, temperature, cycles, health)
  and **machine** (the SMC rails: total draw and charger input), each with its
  own five-minute graph. A machine with no battery now gets a Power segment
  showing its draw; a laptop without SMC rails keeps the battery block. The
  rails are read through FileViews on paths discovered once, so a one-second
  graph costs no process, and the pack's power now comes from its own
  `power_now` instead of upowerd's slow `changeRate`. Rail labels are matched
  loosely, and a machine that exposes only `AC Input Power` keeps its machine
  block (titled `machine (AC)`, total `--`) and its power segment instead of
  losing them. When the pack rests on mains (plugged but not charging), the
  flow rows — time remaining, smoothed rate, estimated runtime and
  instantaneous power — and the battery graph are omitted: they would only
  print `--` and a flat line. State, time on AC, temperature, cycles and
  health still show. On the desktop widget the machine block pairs its total
  and charger figures on one line, flush left and flush right. Its title value
  now reads the machine's draw in watts (one decimal), falling back to the
  battery level when no rail measures it. While the pack discharges or charges,
  the desktop widget drops the machine plot (its heading and paired rows stay)
  so only one graph shows at a time; the plot returns when the pack rests on
  mains, and a machine with no battery always keeps it. The extended battery block no longer
  repeats the instantaneous power: that is the graph's newest sample, and
  UPower's slower `changeRate` disagreed with the plot at every transition.
  The extended view adds the pack's max energy (UPower `EnergyFull`, one
  decimal in Wh), next to the health it explains, and now also carries the
  smoothed 15-minute rate and the runtime it implies: the default battery view
  keeps state, time remaining and the time on battery or AC. On the desktop
  widget's default view the battery collapses to one line — `Sur batterie
  depuis 8m (77%)` at the left, `Autonomie  9h` at the right (`Pleine dans …`
  while charging, nothing on mains).
- **Desktop titles can carry the module logo.** A widget's title shows the
  module text, the bar segment's icon, or both, through the **Text title** and
  **Logo title** toggles in Settings → Desktop widgets. Power is the exception:
  its title uses a bolt, not the pack's battery/plug glyph.
- **Sizes follow the unit.** At or above ten, MiB and KiB drop to tens
  (`510 MiB`, `330 MiB`) while GiB and TiB stay whole (`15 GiB`, not `15.02` or
  `20`); below ten one decimal is kept (`9.3 GiB`, `5.7 GiB`).
- **Cum totals follow the unit.** The network session totals read `330 MiB`,
  not `326.17 MiB`, on both surfaces: tens in MiB, whole GiB, one decimal below
  ten.
- **The POWER discharge row shortens its label.** `On batt. for` / `Batt.
  depuis` instead of `On battery for` / `Sur batterie depuis`, saving two cells
  on the desktop; POWER falls from 45 to 43.
- **The desktop LOAD pair tightens.** The 1/5 min labels lose their leading
  pad and the pair keeps a two-space gap, so LOAD falls from 43 to 40 cells and
  the left column follows.
- **The desktop NET I/O pair tightens.** One space between the two
  directions instead of three, so NET falls from 45 to 43 cells.
- **The NET labels drop the IP prefix.** `LAN` / `WAN` instead of `LAN IP` /
  `IP LAN` and `WAN IP` / `IP WAN`, so the desktop interface pair falls from
  47 to 43 cells and NET from 47 to 45.
- **The desktop NET I/O line drops its parentheses.** `↓ 4K/s cum 470 MiB`
  instead of `(cum 470 MiB)`, so NET falls from 49 to 47 cells. The POWER
  battery heading shortens to `batt.`.
- **A TiB mount keeps a readable used share.** When the used part would round
  to zero in TiB, the mount stays in GiB (`1/1024 GiB`, not `0/1 TiB`).
- **The desktop mount pair tightens.** Large mounts read in TiB
  (`1889/3666 GiB` → `1.8/3.6 TiB`) and a nested path keeps its last component
  with the ellipsis glyph (`/…/efi`, `/…/NAS`), and the two mounts sit one
  space apart, so the NAS pair drops from 53 to 41 cells.
- **The desktop UPTIME line uses the short boot label.** `Boot` / `Démarré`
  instead of `Time since boot` / `Démarré depuis` on the default desktop view,
  so the shared column drops from 50 to 49 cells.
- **Wi-Fi frequency reads as its band.** The NET row is labelled `Band` /
  `Bande` and prints `2 GHz`, `5 GHz` or `6 GHz` instead of the exact channel
  frequency (`2447 MHz`, `5180 MHz`).
- **The NET column is narrower.** The cum cell drops its spare cell, and the
  desktop interface grid labels the frequency `Freq` / `Fréq.` instead of
  `Frequency` / `Fréquence`, so the address pairs lose four cells.
- **Every graph labels its window peak.** The top-right corner of the plot now
  carries `max` and the highest value of the five-minute window, facing the
  scale's top on the left.
- **NET and DISK can draw linear.** Settings → Data gains a NET & DISK scale
  for each surface: logarithmic by default, as before, and linear on request.
  Both snap the ceiling to a power of two, so the axis only moves when the
  traffic doubles.
- **The graph trend has five levels.** The arrow in a graph title compares the
  last minute with the previous one: `→` steady, `↗`/`↘` from a 10 % change,
  and `↑`/`↓` from 50 %, the straight arrows marking a fast move. NET and DISK
  read steady below 1000 KiB/s, so idle rates do not flicker.
- **Sensor units take one space.** `°C` no longer pads a cell to share a
  column with `rpm`, so a temperature reads `51.1 °C`.
- **Power timestamps survive a shell restart.** The state file is read only
  after UPower's battery is ready, and the first onBattery signals are ignored
  until then: a restart used to stamp "now" over the real time on source. A pack
  that reports Discharging is also trusted over UPower's not-yet-settled
  aggregate reading.
- **The bar POWER rows reach the reserved edge.** With graphs or extended data
  turned off, the block kept the width it had reserved and the rows stopped
  short of it; they now stretch to that width, so every value stays flush with
  the widget's right edge.
- **The bar SWAP default view names its pools.** Like the desktop widget, it
  ends the usage line with `zram`, `zswap` or both on the right edge, and shows
  no badge when neither pool is in use.
- **The bar RAM default rows are two columns.** Total, used, available and
  cache keep the label at the left edge and the size on the right edge; the
  extended view keeps its htop column, and the desktop widgets are unchanged.
- **The bar NET sections share one right edge.** A long SSID or interface name
  widens the address table past the graph, and the I/O and latency rows used to
  stop at the graph. The block now measures its widest row first and lays every
  row out on that width.
- **The bar LOAD rows are two columns.** Each average keeps its label at the
  left edge and puts `load → %` on the graph's right edge. The 15-minute row
  is still extended-only, and the desktop widgets still pair two per line.
- **The bar sensor rows are two columns.** Temperatures and fans keep the
  label at the left edge and put the reading on the graph's right edge, with
  full names. The desktop default view still pairs two per line (labels
  elided), and its extended view lists one row per line.
- **The WAN flag no longer breaks the NET column.** The bar NET table counts
  displayed cells (a flag is two cells, not four UTF-16 units) and prints the
  flag before the address, so the LAN and WAN addresses end on the same right
  edge.
- **The CPU owner split stops blinking.** Re-entering the CPU tooltip keeps the
  last process sample on screen instead of blanking it until the next baseline,
  and a `/proc` scrape that parses no process no longer clears the rows.
- **The CPU core columns fill the widget.** The pipes sit on gaps shared out
  across the available width, so the grid starts at the left edge and the last
  core ends on the right one.
- **Process owners are right-aligned on the widget edge.** In the CPU and RAM
  process tables the owner column ends on the block's right edge (`root` and
  `mbanjieu` both land there), not merely on the widest owner; the name and
  value columns are unchanged.
- **The DISK pressure table is transposed.** The extended I/O pressure reads
  its 10s/60s/300s values as three columns, with `some` and `full` as rows.
- **The SWAP device list is two columns in the bar tooltip.** The extended rows
  keep the device at the left edge and right-align `used / total (%)` on one
  table width, without a colon; the desktop extended view keeps its colon rows.
  A zero size prints `0`, not `0 GiB`.
- **The bar GPU tooltip pairs its rows.** Usage and power (extended) share one
  line, and so do objects and driver; both span the graph width. The desktop
  widget keeps its edge-to-edge memory pair.
- **The Power tooltip reserves its width.** The machine value field keeps room
  for `14.6 W` (and the bar tooltip keeps its widest measured block), so the
  machine draw crossing a digit no longer resizes the widget. The reserve only
  grows.
- **CPU pressure reads as three columns.** The extended section puts the 10s,
  60s and 300s PSI readings on one line: the first at the left edge, the second
  centred, the third at the right edge of the block.
- **Disk usage follows the unit.** The used/total figures read `263/773 GiB
  (30%)` instead of `263.4/773.2 GiB (34%)`; MiB mounts still round to the
  nearest ten and the usage percentages to the nearest ten. The bar segment's
  threshold colour still uses the raw figure. In the bar tooltip the I/O rates
  and the usage values right-align on one column.
- **The bar NET tooltip's interface is a two-column table.** One entry per row
  in both the default and extended views: the label at the left edge, the value
  right-aligned at the right edge. The cum total is right-aligned at the right
  edge of its fixed field, and the latency row keeps `ping.omacom.io` at the left
  with the reading on the right edge in the bar tooltip too.
- **The machine pair reaches the bar tooltip.** Total and charger share one
  line there too, spanning the graph width; the desktop widget keeps its
  edge-to-edge pair.
- **The address mask follows the NET widget.** Both the bar tooltip's and the
  desktop's "Mask network addresses" toggle appear only while that surface has
  a NET widget; the stored value is kept when the widget leaves, ready for its
  return.
- **Clicks only lists the modules on the bar.** Hiding a module from the bar
  takes its row out of the Clicks list; its target stays in `clickApps`, so
  showing the module again brings the row and its setting back. A command
  target's field now sits on the dropdown's line, to its left so the dropdown
  and its list keep their place, with the settings card 50 px wider to make
  room. The Sensors list reserves the rename pencil's column on every row, so
  hidden and shown sensors get the same box width.
- **The desktop stacks can follow one workspace.** A new Workspace selector in
  Settings → Desktop widgets keeps them on all workspaces (the default) or only
  on the chosen one, per monitor. The choices are the slot numbers the bar
  shows, ten per monitor: Hyprland numbers each monitor's ten in a block, so
  the second workspace of a monitor has the id 12 while the bar reads `2`, and
  comparing raw ids hid the stacks on the workspace the user had just chosen.
  Hyprland binds no layer surface to a workspace, so the surface is unmapped
  elsewhere; it refreshes at once when it comes back.
- **Uptime shows the installation date by default.** The bar tooltip adds it
  under the boot time, and the desktop widget's default view pairs the boot
  time at the left with the installation date at the right, without a colon so
  the line stays inside the shared width. Installation age and the last
  package update remain extended. In the bar tooltip every row is now a plain
  `label  value` with the value right-aligned, and the age reads
  `Time since install`.
- **No colons in the Sensors, Network, GPU and Battery rows.** They read
  `SoC Die  63.9 °C`, `IP LAN  192.0.2.148`, `Objets  903.2 MiB`,
  `État  En attente de charge`: the name field already separates the columns.
  RAM, swap and the alerts report keep their `label : value` shape; uptime
  keeps it on the bar tooltip and drops the colon on the paired desktop line.
- **The desktop CAPTEURS block is two columns.** Sensor and fan rows pair two
  per line like the mounts; a name longer than twelve characters is elided with
  an ellipsis (the panel lets the reader rename it), so one long driver label
  cannot stretch the widget. The bar tooltip keeps its one-row-per-sensor
  table with the full names.
- **The desktop DISK usage block is two columns.** The mounts pair two per
  line, as many rows as they need, without the percentage and with the unit
  once per cell (`277/830 GiB`), which is what keeps two mounts under the
  450 px cap. The unit follows the mount's size, so `/boot` reads
  `201/1024 MiB` instead of the useless `0/1 GiB`; the bar rows get the same
  unit choice and keep their percentage.
- **The disk graph section is just "trend".** The title now carries the I/O
  rate, so the section label no longer needs the `IO` qualifier.
- **The desktop DISK title reads the I/O rate.** Like Network, it carries an
  instantaneous rate with a direction arrow instead of the root usage: `↓` for
  writes, `↑` for reads, the busier of the two. The bar segment keeps its
  percentage.
- **The mirrored thermal zones stay out of the list.** On Apple Silicon the
  thermal framework exposes the macsmc die sensors a second time as
  `cpu-pXX-thermal`; the duplicate check compared readings within 0.2 °C, so a
  busy machine listed them as extra sensors for a scan and they vanished
  again. The family is now recognised by name whenever the hwmon clusters are
  present.
- **Hidden sensors stay hidden across re-enumeration.** The hide rule matched
  a sysfs path, so a device that reappeared under another hwmon (the tas2764
  audio codec, a renumbered chip) came back as a visible, unchecked row. The
  label is now the unit: hiding it hides every path that carries it, in the
  tooltips and in the settings list.
- **The desktop network title carries its direction and unit.** The stacks'
  Network widget showed the busier direction as a bare number (`32M`); it now
  reads as an oriented rate (`↓ 32M/s`, `↑ 4.1M/s`), like the tooltip rows. The
  bar segment is unchanged.
- **Modules can stay on the desktop.** Settings gains a Desktop widgets
  section: add modules and give each a corner (top, centre or bottom in a
  column; left, right or mid-height left/right in a row), and the modules of
  a corner share one click-through surface below the windows; six corners are
  offered for the current stacking direction. **Stacking** lays them out in a
  column or a row. Screen, opacity, margin and spacing are shared. In a column
  every widget of a stack uses its widest width, capped at 450 px; in a row
  every widget of a stack uses its tallest height. Each stack is scaled down
  as one block when it does not fit, independently of the others. The stacks
  show the tooltip content without the process tables, and their sources keep
  sampling while checked in Data, even when the bar hides them.
- **Extended data and graphs are per-surface choices.** Both extended-data
  toggles and both Graphs/Scale pairs live in Data, one of each for the bar
  tooltips and the desktop stacks; the bar tooltip starts with extended data
  on, the desktop stacks with it off. Address masks, section separators and the
  secondary-text opacity are independent between the two surfaces too, and
  each separator choice is one dropdown: none, solid, dashed or dots. A
  change rebuilds the desktop content at once, even while a window covers the
  stack, so the surfaces resize with it.
- **Settings are grouped by surface.** Data (modules, extended data, graphs,
  sensors, mounts, intervals), Bar widgets (clicks, display, thresholds), Bar
  tooltips (display) and Desktop widgets (placement and display). Sensors,
  intervals, clicks and thresholds are collapsible sub-sections; the display
  rows sit directly under their surface group.
- **Data chooses what, each display chooses how.** Data is a three-column
  checklist of the sources to sample, plus Mounts (which mount rows the DISK
  tooltip lists; `/` is forced and the only mount on by default); checking one
  starts its sampler whether or not a widget consumes it, and unchecking one
  hides its bar segment and desktop widget until it is checked again, keeping
  their order and corner.
  Bar widgets and desktop widgets each list only their real consumers, with
  their own drag order, cross to remove and + to add, independent from the
  other surface. The settings card can be dragged by the grip at its top; the
  position resets when it reopens.
- The tooltip body and its content model are shared by the bar popup and the
  desktop window (`TooltipView.qml`, `TooltipContent.qml`), so the two surfaces
  cannot drift apart. Each desktop widget repeats its module's current value at
  the right end of the title (from the sample, whether or not the bar shows
  it), and the GPU driver/power rows join the extended data.
- Each desktop stack pulls its content at the bar's fast interval while it is
  visible, and once a minute when a window covers it. The sampler keeps
  running, so the graphs stay full, and the stack refreshes as soon as it is
  revealed.
- The Bar widgets list keeps at least one consumer enabled: the bar widget
  never becomes an empty chip, and the desktop window always has a bar
  instance to draw its content from.
- The Settings button (right, left or left double-click) and the tooltip pin
  button (middle by default, or right/left) are configurable in Clicks.
- Smaller refinements: CPU cores use four columns without extended data; the
  1- and 5-minute loads share a line and the 15-minute average is extended;
  the GPU usage section is omitted on desktop widgets without extended data;
  mount rows show whole GiB; the disk graph trend reads “IO trend”/“tendance
  e/s”.

## 1.8.23

- **Every state writer is hardened as a class.** `alerts-log.sh`,
  `save-history.sh`, `net-session.sh` and `power-state.sh` now refuse a linked
  state directory before any `chmod` or write, keep it at 0700, refuse
  non-regular state files, and publish through an exclusively created file
  (0600) renamed into place. A stale link can no longer change another
  directory's permissions or move the state elsewhere.
- Alert logging and the detached state writers are bounded by `timeout`, so a
  FIFO or a stuck filesystem cannot leave a writer stalled.
- `alerts-view.sh` only reads a regular, non-linked history.

## 1.8.22

- **Alert history writes are symlink-safe.** The append uses
  `O_APPEND|O_NOFOLLOW` (`dd`) and the rotation goes through an exclusively
  created file instead of a fixed `.tmp` path; the state directory is 0700.
  A stale link can no longer redirect the log into another file.
- **Removed the settings snapshot and `restore-settings.sh`.** The widget still
  writes its options through the shell's own API; the extra copy of
  `settings.json`, and the restore commands that carried them in argv, are
  gone. `~/.local/state/yassm/settings.json` can be deleted.

## 1.8.21

- Restored `tooltipPinned` and `barHovered`, removed by accident with the
  floating-window block in 1.8.19: middle-click pins the tooltip again, and the
  missing property no longer feeds `undefined` into the popup visibility (which
  was also the source of the tiny pin-only widget).

## 1.8.20

- Fixed the tiny empty tooltip (pin only) that could appear when hovering a
  module: the popup only becomes visible once it has a non-empty title, and the
  pin is hidden when there is no content to show.

## 1.8.19

- **Removed the floating-window size feature.** YASSM no longer writes to
  `~/.config/hypr` at all: the size sliders and `apply-window-size.sh` are gone,
  and window rules are left to the user. An existing
  `hypr/yassm-windows.lua` is not touched; delete it if you no longer use it.
- `save-settings.sh` refuses a state directory it cannot make 0700 and checks
  the staging file is 0600 before writing.

## 1.8.18

- **Window-size changes no longer rewrite the rule fragment.**
  `hypr/yassm-windows.lua` is written once and reads the size from
  `~/.local/state/yassm/window-size.lua`, which is what the slider updates. A
  concurrent editor save in the fragment can no longer be lost. An old
  generated fragment is migrated once, only while it matches the old template
  byte for byte; an edited fragment is left untouched.
- Creating or migrating a fragment preserves its mode and ACLs, and the change
  stops if they cannot be preserved.
- The settings snapshot is passed on stdin (no command line in `/proc`) and
  written through a private staging file (directory 0700, file 0600).

## 1.8.17

- The section separators are a setting: **Layout → Section separators** turns
  them on or off, and **Separator style** chooses solid (`─`), dashed (`╌`) or
  dots (`·`). With them off, tooltip titles are centred again.

## 1.8.16

- Tooltip section titles are separators now: a dim rule fills the widget on
  both sides of the icon and label (`──── utilisation ────`), the same
  treatment as the alerts report. The graph rows, its scale and the minute
  ruler keep their centring.

## 1.8.15

- Thermal zones that mirror an hwmon reading are no longer listed: on Apple
  Silicon `cpu-pXX-thermal` repeats the `macsmc` die sensors (`P0-cluster
  TpXX`) that `sensors` already shows. A zone is skipped when its label belongs
  to an hwmon device or its value is within 0.2 °C of an hwmon reading.
- The Sensors master toggle only counts sensors that still exist, so a stale
  `hiddenSensors` key cannot make it read "Show all" forever.

## 1.8.14

- The zombie alert line is grammatical and names the process: `1 zombie:
  Brave` instead of `1 zombies`. Up to three of the oldest names are listed,
  then `+N`; the tooltip still carries pid, age and parent.

## 1.8.13

- Clicking a bar module while the settings panel is open runs the module's
  configured target again. The panel clears the hovered module on purpose (no
  tooltip reopens behind it), so the click resolves the module under the
  pointer instead of falling back to the monitor preset (btop/htop).
- A click between modules does nothing instead of opening that fallback.

## 1.8.12

- **Rename a sensor in the Temperature tooltip.** Each shown sensor and fan has
  a pencil in the Sensors section; the name typed there replaces the driver
  label in the tooltip and in the panel. Clearing the field restores the
  original name.
- Names are stored in `sensorNames`, keyed like `hiddenSensors`; control
  characters are stripped and the length is capped at 30 characters.

## 1.8.11

- The Sensors master toggle alternates: **Hide all** while every sensor is
  shown, **Show all** as soon as one is hidden. One click hides or restores the
  whole list, fans included.

## 1.8.10

- **Choose the sensors in the Temperature tooltip.** The settings panel lists
  every detected temperature sensor and fan with a toggle, plus **Show all**.
  A hidden row leaves the tooltip; the graph keeps using the hottest sensor, so
  its scale never shifts.
- The toggle key is the sensor's sysfs path and label, not its position in the
  scan: the setting survives a shell restart and reordering.

## 1.8.9

- Passes the gate on Qt 6.12: the singleton declarations are in `lib/qmldir`
  (the warning emitted when the files are linted one by one is the known
  exception), Quickshell's `PanelWindow` is expected to be uncreatable, and
  `ThemePalette` no longer imports `qs.Commons` twice.
- The GPU block title is lowercase (`consommation`), like the other sections.

## 1.8.8

- The alerts report shows the failed units' journal for the current boot
  (`journalctl -b`), and bat prints it plain (`-p`): no line numbers, so the
  section rule reaches the edge of the window exactly.

## 1.8.5

- The alerts report ends with the last ten events from `alerts.log`, with their
  date and time.

## 1.8.6

- Documented the middle-click pin.

## 1.8.3

- The trend arrow compares the last minute with the minute before, instead of
  two thirds of the window: the same rule at any sampling rate, and easy to
  explain.

## 1.8.0

- **Graphs survive a shell restart.** The histories are written to
  `~/.local/state/yassm/history.json` every 15 s and read back at startup, with
  the outage left empty on the right of the plot.
- **Pinned tooltip.** A pin at the top right of a tooltip keeps it open when
  the pointer leaves; click it again to release.
- **Alert history.** Every alert that appears is appended to
  `~/.local/state/yassm/alerts.log` (last 200 events), so a failure that
  cleared before you looked is still visible.
- **Masked addresses.** The network tooltip masks the LAN, gateway, WAN and SSID
  values by default; the Layout section can reveal them again.
- **Tests for the graph logic.** `lib/Graph.js` holds the trend, the bucket
  peak and the minute ruler; `tests/graph.test.mjs` runs them under node and
  `check.sh` fails if they regress.
- A `CHANGELOG.md`.

## 1.7.15

- Screenshots and demo regenerated for the current build.

## 1.7.14

- CPU and RAM: the `vous / root / autres` split moved under the graph, as an
  **utilisation** section.

## 1.7.13

- The minute tick uses `╵`, a bare half-line, instead of `┴`.

## 1.7.12

- The GPU block is titled "Consumption" only when it has a power reading,
  "Usage" otherwise.

## 1.7.11

- The GPU block is titled "Consumption" instead of "Usage", which duplicated
  the row label.

## 1.7.10

- Load, GPU and battery got their section titles (`données`, `usage`,
  `données`).

## 1.7.9

- Graph section title: chart glyph, "trend" and an arrow from the last third of
  the window.

## 1.7.8

- The graph scale label sits at the left of the plot, in its margin.

## 1.7.7

- The top of the scale is shown above each graph (percent, °C, W, KiB/s).

## 1.7.6

- The settings gear tooltip shows the plugin version.

## 1.7.5

- Graph columns take the peak of their bucket: no more spikes that vanish and
  come back.

## 1.7.4

- The minute ruler measures the visible glyphs, so it stops moving on DISK and
  NET.

## 1.7.3

- Every graph has the same width (250 px, 35 characters); the ruler is dimmed.

## 1.7.2

- The graphs draw the whole five-minute window, with a minute ruler.

## 1.7.1

- The smoothed battery rate restarts when UPower reports a power or charging
  change.

## 1.7.0

- The tooltip graphs keep five minutes of history.

## 1.6.13

- The rollback identity is taken from the staged file before the rename;
  publishing keeps the fragment mode; each failed recovery keeps its backup.

## 1.6.12

- Rollback bound to the published file (device, inode, size, mtime); failed
  recovery keeps the backup.

## 1.6.11

- Rollback armed on the published file only.

## 1.6.10

- The fragment write is bounded to its own file: destination checks, staging
  beside it, no cross-filesystem copy.

## 1.6.9

- The plugin never writes `hyprland.lua`: it writes only its fragment, and the
  loading line is added once by hand (documented, with a panel reminder).

## 1.6.8

- The include is appended only when the configuration still matches the
  snapshot.

## 1.6.7

- A backed-up fragment is restored unconditionally; a fragment edited since the
  backup is never replaced.

## 1.6.6

- Ownership is re-checked before the rename; every spelling of the include is
  recognised.

## 1.6.5

- Rollback decides from the bytes (prefix of the expected content), not from a
  flag.

## 1.6.4

- Rollback scoped to the files this run wrote, and only while they still hold
  what it wrote.

## 1.6.3

- The Hyprland error baseline is read before writing; a failed post-reload
  query rolls back.

## 1.6.2

- Rollback is an EXIT trap armed before the first write; window-size runs are
  serialized.

## 1.6.1

- The Hyprland configuration link is preserved; a failed change is rolled back.

## 1.6.0

- Omarchy 4.6 readiness (Qt 6.12 `Commons.Color`), vertical bars.

## 1.5.0 / 1.5.1

- Identity (logo, banner, badges), graphs on every tooltip, refreshed docs; the
  temperature graph widens to warm − 10 … critical + 10 °C.
