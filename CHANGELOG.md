# Changelog

The releases after 1.5.1, newest first. `omarchy plugin add` always installs
the current HEAD; pick a tag to stay on a version.

## 2.0.0

- **Sensor rules live in one place.** Hiding, display names and path
  bookkeeping moved to `lib/Sensors.js`, shared by the tooltip builder and the
  settings panel: the panel copy did not neutralise control characters in a
  driver label, and the two copies had drifted. The hidden list is indexed once
  per build instead of being scanned for every sensor.
- **Second audit pass on widths and runtime.** A desktop bubble no longer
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
- **Desktop bubbles keep their static rows.** The run model that draws the
  dim rules, scales and section titles was filled from a handler of the line
  text that read a binding QML had not re-evaluated yet: the model stayed
  empty, the row drew at height 0, and every line whose text never changed
  again stayed invisible on the bar tooltips and desktop widgets (graph
  scales, `-5m … 0m` rules, `données`/`cœurs`/`mémoire`/`utilisation`/
  `températures` titles, GPU `mémoire`, swap `périphériques`). The runs now
  follow a binding, so the row is filled on the first pass.
- **Desktop stacks share the section rules.** In a column the bubbles already
  used the widest width; the section separators kept the width of each
  module's own lines, so GPU and swap showed a short rule floating in a wide
  bubble. The block now takes the shared width, with the plot still centred.
- **A desktop Capteurs bubble can keep only the hottest sensors.** A slider in
  the desktop widgets settings (0 = all, capped at ten) trims the temperature
  rows to the X hottest selected ones. The bar tooltip and the graph are
  unchanged.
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
  Network bubble showed the busier direction as a bare number (`32M`); it now
  reads as an oriented rate (`↓ 32M/s`, `↑ 4.1M/s`), like the tooltip rows. The
  bar segment is unchanged.
- **Modules can stay on the desktop.** Settings gains a Desktop widgets
  section: add modules and give each a corner (top, centre or bottom in a
  column; left, right or mid-height left/right in a row), and the modules of
  a corner share one click-through surface below the windows; six corners are
  offered for the current stacking direction. **Stacking** lays them out in a
  column or a row. Screen, opacity, margin and spacing are shared. In a column
  every bubble of a stack uses its widest width, capped at 450 px; in a row
  every bubble of a stack uses its tallest height. Each stack is scaled down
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
  cannot drift apart. Each desktop bubble repeats its module's current value at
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
  the GPU usage section is omitted on desktop bubbles without extended data;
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
  was also the source of the tiny pin-only bubble).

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

- Tooltip section titles are separators now: a dim rule fills the bubble on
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
