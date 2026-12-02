# YASSM — Yet Another Simple System Monitor

Version 1.4.29

**English** | [Français](README-fr.md)

A compact Omarchy bar widget: CPU, RAM, swap, load, GPU, disk, network,
temperature, battery, uptime and alerts, each with a detailed tooltip.

**Feature complete.** The widget covers what it set out to do: new features
are not planned, only bug fixes and Omarchy compatibility updates.

Repository: <https://github.com/jotenakis2/yassm>

On the Omarchy plugin marketplace:
<https://plugins.omarchy.org/plugin.html?id=io.github.jotenakis2.yassm>.
A star on GitHub and a heart there are what help other people find YASSM.

## Screenshots

![YASSM in the Omarchy bar](docs/screenshots/bar.png)

![YASSM tooltips opening across the modules](docs/media/yassm-demo.gif)

*Tooltips opening across the modules — [full tour, 88 s MP4](https://github.com/jotenakis2/yassm/releases/download/1.4.2/yassm-demo.mp4).*

| Tooltips | |
| --- | --- |
| ![CPU](docs/screenshots/tooltip-cpu.png) | ![RAM](docs/screenshots/tooltip-memory.png) |
| ![Network](docs/screenshots/tooltip-net.png) | ![Battery](docs/screenshots/tooltip-battery.png) |
| ![Disk](docs/screenshots/tooltip-disk.png) | ![Alerts](docs/screenshots/tooltip-alerts.png) |

<img src="docs/screenshots/settings.png" alt="Settings panel" width="380">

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

| Module | Value |
| --- | --- |
| CPU | usage % |
| RAM | used % |
| Swap | used % (hidden without swap) |
| Load | run-queue load, as a CPU-normalised % (can exceed 100) |
| GPU | usage %; `--%` only when no counter exists; power and memory in the tooltip |
| Disk | root filesystem usage % |
| Network | ↓ and ↑ rates, or a crossed icon when offline |
| Temperature | hottest sensor °C |
| Battery | level %, with a state icon |
| Uptime | minutes below one hour, then `hMM` |
| Alerts | icon only, when an alert is active |

The order and visibility of every module are configurable.

## Clicks

| Left-click on | Opens |
| --- | --- |
| CPU, load, GPU, RAM, swap | `btop`, or `htop` if `btop` is missing |
| disk | the default file manager (home folder) |
| temperature | the full `sensors` report in a floating terminal |
| network | the Omarchy **Network Speed Test** |
| battery, uptime | the Omarchy **System** menu (power actions) |
| alerts | the last hour of warnings/errors, the failed systemd units and the zombies with their parent |

The button that opens **Settings** is configurable in **Clicks** (right by
default); the other button triggers the module action. Every target can be
changed per module in **Clicks** (preset, installed app, custom command that
runs in a floating terminal and waits for Enter, interactive command that runs
in the same floating terminal but closes with the program — `syswatch`, `htop`
— or *Nothing* to make the click inert). A click outside the modules keeps the
generic target: `btop`, then `htop`; Settings when neither is installed.

## Tooltips

Hover a module for its details. **Extended data** in Settings adds the extra
rows marked below.

- **CPU**: a one-minute braille graph, per-core usage; top userland processes,
  split between you, root and
  other accounts, each row showing its owner; PSI and per-core
  frequencies (extended);
- **RAM**: a one-minute braille graph, total, used, available; top userland
  processes, split between you,
  root and other accounts, each row showing its owner; buffers, cache,
  the htop-style used figure and PSI (extended);
- **Swap**: a one-minute braille graph, per-device usage, zram and zswap
  details (extended; they read *Empty* until something is compressed);
- **Disk**: a one-minute throughput graph on a logarithmic scale — one row is
  a constant factor — with reads in the normal colour and writes stacked on
  top in dim, so background traffic stays visible under a burst; usage per
  local filesystem
  and NFS/CIFS mounts (queried when the tooltip opens; a mount that does not
  answer within 2 s is omitted); I/O rates, PSI and per-process I/O
  (extended);
- **Network**: a one-minute throughput graph (down + up, logarithmic; the
  upload part is stacked on top and dimmed), rates and session totals (kept
  across shell restarts, reset on reboot), LAN IP and SSID; extended data
  adds
  the gateway IP, WAN IP (with its country flag), the interface name, Wi-Fi
  power and frequency, and a latency ping to omarchy.org (at open then every
  Slow interval while the tooltip stays open);
- **Temperature**: a one-minute graph of the **hottest sensor** — absolute
  scale from warm − 5 to critical + 5 °C (35–65 °C with the defaults), or the
  peak of the minute — then every sensor and fan speed,
  hottest first;
- **Battery**: a one-minute graph of the flow in watts — normal while
  discharging, dimmed while charging, the machine's draw on mains — plus
  state, time remaining, the rate smoothed over 15 minutes and the runtime it
  implies; battery and system power, pack temperature, cycles and health
  (extended);
- **Uptime**: time since boot; installation age and date, date of the last
  package update (extended);
- **GPU**: a one-minute braille graph, utilisation (from `gpu_busy_percent`, or
  derived from the AGX busy counter on Apple Silicon), power draw, and the GPU
  memory breakdown
  (objects and driver) when the kernel exposes `gpu_memory`;
- **Load**: a one-minute braille graph of the live reading; **Alerts**: a short
  summary, or the alert list (failed units,
  zombies with their parent, disk/RAM, battery health under 20 %).

Extended data adds per-core frequencies and PSI, disk and per-process I/O,
swap/zram/zswap details, Wi-Fi power and frequency, the gateway and WAN IPs
(with their country flag), the NET latency ping, the installation and last
update dates, and battery power, temperature, cycles and health.

The small "htop" value in the RAM tooltip applies htop's definition of used
memory (MemTotal - MemFree - Buffers - Cache + Shmem). The first column of
the *Used* row is derived from the kernel's MemAvailable estimate: MemTotal -
MemAvailable (like the `free` CLI tool).

## Colors

When **Colors** is checked (the default), values change colour with the
current theme's green/orange/red; when it is unchecked, everything keeps the
normal bar colour. Thresholds apply to the rounded value shown in the bar:

| Module | Normal | Green | Orange | Red |
| --- | --- | --- | --- | --- |
| CPU, RAM, swap, GPU | < 10 % | 10–32 % | 33–65 % | ≥ 66 % |
| Disk | < 20 % | 20–32 % | 33–89 % | ≥ 90 % |
| Load | < 10 % | 10–49 % | 50–89 % | ≥ 90 % |
| Network | < 10 KiB/s | 10–499 KiB/s | 500–999 KiB/s | ≥ 1000 KiB/s |
| Battery | ≥ 50 % | 20–49 % | 11–19 % | ≤ 10 % |
| Temperature | < 40 °C | 40–49 °C | 50–59 °C | ≥ 60 °C |

Battery uses an inverted scale: the lower the value, the more alarming.
Thresholds are editable per family in Settings. With Colors on, the battery
icon turns green on mains power while the value keeps the normal bar colour.

## Alerts

The module stays hidden until something is wrong: a failed systemd unit, a
zombie older than 60 s, the root filesystem or RAM at 95 % or more, or a
battery health at 20 % or less. Its icon shows the severity; the tooltip lists
the cause. It also appears when a **required tool** is missing, even if Alerts
is disabled.

## Settings backup

The widget keeps a copy of its own entry — the options stored inside
`~/.config/omarchy/shell.json`, one per module and threshold — in
`~/.local/state/yassm/settings.json`, refreshed whenever a setting changes.
If the widget ever disappears from the bar, put it back with its settings:

```bash
bash ~/.config/omarchy/plugins/io.github.jotenakis2.yassm/restore-settings.sh
```

It re-adds the widget after `omarchy.menu` and replays every saved option
through `omarchy bar set`; `--dry-run` prints the commands instead.

## Settings

Right-click the widget. The panel has five sections, one open at a time
(expanding one folds the others):

- **Modules**: toggle a module, drag the handle to reorder;
- **Layout**: boxes, module background, border width, corner radius, colors,
  extended data, tooltip graphs (on or off, and their scale: absolute 0–100 %
  or the peak of the minute; a graph is as wide as its tooltip), spacing,
  tooltip opacity, secondary text
  opacity, floating window size, processes shown;
- **Thresholds**: usage, disk, load, network, battery, temperature. Hidden
  while **Colors** is off;
- **Clicks**: the target of each module (a preset, an installed app — terminal
  apps open in a terminal —, a custom command that waits for Enter, an
  interactive command, or nothing);
- **Timers**: fast sampling (1–5 s) and slow sampling (5–30 s).

Preferences are stored in `~/.config/omarchy/shell.json`.

## Performance

YASSM is optimized to stay light: about **0.07 % of the machine** at the
default 1 s refresh, no resident process, and hidden modules stop sampling.
Measurements: [performance.md](performance.md).

## Requirements

Omarchy 4.5+, `bash`, `awk`, coreutils, `findmnt`, `ps` and `systemd`. Optional:
`btop` or `htop` (left-click target), `curl` and `ip` (network addresses and country flag),
`nmcli` (Wi-Fi frequency), `ping` (NET latency), `nvidia-smi` (NVIDIA GPU),
`less` (alerts and sensors reports), `sensors` (temperature report), UPower and
NetworkManager (battery and SSID). A missing
optional tool simply hides the corresponding field.

The widget needs a horizontal bar; it is hidden on vertical bars.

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
