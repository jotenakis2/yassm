# What's new in YASSM 2.6

YASSM 2.6 polishes the monitoring widgets, makes more readings actionable from
frozen tooltips, and restores colour in the alerts report.

## LOAD — Other metrics

- **Window peaks and ages.** CPU, GPU, RAM and Swap now show the maximum of the
  kept history window and when it happened in parentheses
  (`CPU 10% (max 45% 3min ago)`, `now` when the newest sample is the peak).
  The values, peaks, ages and parentheses are aligned on one column. Tasks and
  Threads show the same peak from their timestamped snapshot history.
- **Systemd counts are labelled and clickable.** A small `user` label sits over
  each parenthesised user count. In a frozen pinned bar tooltip, clicking a
  system count opens `systemctl list-units` for that row's service/timer and
  active/running state; clicking a user count runs the same command with
  `--user`. Desktop bubbles stay plain.
- **psim shortcuts (bar tooltips).** When `psim` is found on PATH, the CPU,
  RAM (MEM), Tasks and Threads labels and values become clickable links in
  frozen pinned bar tooltips (desktop bubbles stay plain and display-only):
  - CPU → `psim --0 -c --header --footer`
  - RAM → `psim --0 -m --header --footer`
  - Tasks → `psim --0 -p --header --footer`
  - Threads → `psim --0 -p --header --footer -T`

  The clicks go through a dedicated fixed-mode launcher: no shell command
  string, `type -P` executable resolution (not aliases/functions), owner and
  write-permission checks, and a minimal `env -i` environment. `psim` is
  optional and never installed by YASSM.

## CPU tooltip

- **Kernel row links to psim.** In the extended CPU process table, the `kernel`
  label and value open `psim --0 -c -K --footer --header` when `psim` is
  available.

## Bar DISK widget

- **Single by default, Dual on demand.** With **Value → I/O**, the bar DISK
  widget is one merged segment by default (`diskSingle` on): the busier
  direction's lowercase `r`/`w` and its rate. Turning **Single** off splits
  reads and writes into separate `diskRead`/`diskWrite` segments, each with its
  own conditional slot and tooltip (`DISK R` / `DISK W`) showing only that
  direction's live rate, graph, extended disk column and process column. The
  mirror plot is ignored while split, and the Single row is hidden when
  **Value** is disk usage.
- **Lowercase marks in the bar.** The bar segment and its tooltip title use
  lowercase `r`/`w`; the desktop title and mirrored graph captions keep
  uppercase `R`/`W`.
- **Busy column on the right edge.** The extended disk table (`disk / R / W /
  Busy`) is right-aligned so `Busy` ends on the bubble's right edge.

## NET

- **VPN tunnel in the extended interface.** The interface table adds a `VPN`
  row with the active tunnel name and kind (`proton0 (WG)`, `tun0 (OVPN)`),
  and the NET bar segments, tooltip heading and desktop title use a shield icon
  while a tunnel is active.
- **Faster extended NET processes.** The `net-procs.py` baseline stays warm
  between hovers and survives closing the tooltip, so rows appear without an
  extra wait.
- **Stable NET tooltip width.** The PID column reserves the full seven-digit
  Linux PID range and stays left-aligned, so the bubble no longer ticks by a
  cell as PIDs change.

## Alerts

- **Coloured report restored.** The alerts report sanitiser keeps SGR colour
  sequences emitted by `grc` or systemd while still dropping every other escape
  and control character, instead of printing raw `[0m`/`[32m` text. When `grc`
  is absent, `SYSTEMD_COLORS=1` lets `journalctl`/`systemctl` emit their native
  colours, which pass through the sanitiser and `bat` the same way.

## Settings and display polish

- **Settings opens instantly.** The Settings menu now opens on the first click
  with its panel preloaded and kept between opens; sections load on demand and
  the dependency/app-list scans wait until they are actually needed.
- **System versions in the Settings tooltip.** The tooltip lists the kernel,
  Omarchy, Wayland, Hyprland and Quickshell versions.
- **Layout controls.** **Space before first widget** and **Space after last
  widget** add 0–5 cells on either side of the bar group.
- **Cleaner readings.** CPU and RAM usage splits spread across the full bubble
  width like the CPU pressure row; desktop process names can grow to the graph
  edge; PACKAGES mutes flatpak rows when flatpak is absent; VRAM UMA max falls
  back to `unreclaimable_limit` when recent kernels report `limit 0`.
- **Desktop width stability.** Column bubbles no longer feed their forced width
  back into their intrinsic width, removing a `widthChars` binding loop.

*Full details are in the [changelog](CHANGELOG.md).*
