# YASSM — custom widgets

**Status:** design archive, R0 v2 (branch `2.2beta`). Not implemented in 2.5beta; code line references below date from the design and may be stale.
**Audience:** the repository's maintainer and the coding agent implementing it.

v2 integrates the adversarial review of v1 and two rulings of the maintainer: custom
widgets are placed **among** the built-in ones by the same drag and drop as today, and
**how data is collected does not change** — it is already right.

## 1. Goal

Let the user compose widgets out of the data YASSM already collects:

- a **custom bar block**: icon and value, several fields;
- a **custom desktop widget**: icon, text and/or value as a title, graphs and extended
  lines in the body.

Both are placed among the built-in segments and stacks, in the same ordered lists,
with the drag and drop the settings already provide.

**Out of scope:** changing what is sampled or when; a new visual language; replacing
the tooltip text builder; theming.

## 2. Collection is untouched (ruling)

`lib/SystemMetrics.qml`, the `setXUser` calls, `dataModules`, the `withUser`
refcount, the fast and slow ticks, the hover and exposure gating: **none of it
changes**.

- Data (`dataModules`) stays the master switch: a checked source samples; unchecked,
  nothing of it is measured or shown anywhere.
- Expensive details keep following hover (tooltip) and exposure (desktop stack on this
  workspace, not occluded, not behind DPMS or the lock screen).
- Graph histories keep following the sources, so a graph is full when it appears.

So the feature adds **no sampler, no timer and no sampling rule**. It reads values
already collected — which is also what makes "no regression" provable: the collecting
code is not modified at all.

## 3. Current state (verified, `fichier:ligne`)

| Fact | Where |
| --- | --- |
| One sampler singleton, flat properties, histories | `lib/SystemMetrics.qml` |
| Per-instance refcount `withUser(users, widget, enabled)` | `lib/SystemMetrics.qml:211` |
| `dataModules`, the master switch ("Collection is the master switch") | `BarWidget.qml:488`, `:2305` |
| Detail gated by hover and `desktopExposure` | `BarWidget.qml:2292`, `:2299` |
| Bar built from `segmentCache` + `segmentOrder`, gated by `show*` | `BarWidget.qml:917-1044`, `:1104-1122` |
| Empty bar shows `emptyLabel` | `BarWidget.qml:2820` |
| Desktop: one window per corner, one widget per module, each with its own title | `BarWidget.qml:139-165`, `DesktopWindow.qml:21-31`, `:511-522` |
| Tooltip content is a text-line builder | `TooltipContent.qml:34` |
| Bar and desktop lists are edited by drag and drop | `SettingsPanel.qml:1104-1127`, `:1161-1200`, `:1259-1365` |
| Settings: `setting(key, default)` read, `updateSetting` → `shell.updateEntryInline` | `BarWidget.qml:2164` |
| Glyphs are Nerd Font, chosen per segment (`desktopTitleIcon`, segment rows) | `BarWidget.qml` |
| Tests mix static QML assertions and node evaluation of `lib/*.js` | `tests/*.test.mjs`, `graph.test.mjs:10-20` |
| CI runs every `tests/*.test.mjs` with node only — no QML runtime | `.github/workflows/check.yml:49` |
| Alert on a missing required tool is shown even when Alerts is off — deliberate | `BarWidget.qml:1026-1028` |

## 4. Vocabulary

- **source** — what Data switches: `cpu`, `memory`, `load`, `gpu`, `disk`, `net`,
  `temp`, `power`, `uptime`, `packages`, `alerts`, `swap`.
- **field** — one value already displayed somewhere: `cpu.percent`, `disk.read`,
  `packages.pending`.
- **the YASSM bar** — the container the shell places once. It is *not* a widget
  itself: it holds an ordered set of bar widgets, each either **built-in** (a segment)
  or **custom**, and **at least one must be present**. "The bar" never means the
  contents of one widget here.
- **item** — an entry of that ordered set (bar) or of a corner's ordered set
  (desktop): a **built-in** (segment, module block) or a **custom widget**.
- **custom widget** — bar: ordered fields drawn as icon + value. Desktop: a title
  (icon, text, value) and a body (fields, graphs, blocks).
- **block** — a module's existing widget: title, value and the extended lines
  `TooltipContent.content()` already produces.

## 5. Catalog — `lib/Catalog.js`

One table, the only place that knows what can be shown. Pure JS, testable in node.
Every entry maps to a value the plugin **already** reads and displays: no invented
field, no new sampler.

```js
{ id: "cpu.percent", source: "cpu", tooltipKey: "cpu",
  labelKey: "catalog.cpu.percent",
  format: "percent",                 // an existing formatter, not a generic one
  forms: ["icon", "value", "iconValue"],
  glyph: "\uF4BC",
  history: "cpuHistory", graph: true }
```

Rules enforced by `tests/catalog.test.mjs`:

1. every `source` is one of the twelve of `dataModules`;
2. `format` names an existing formatter — the bar's text today is fixed-width and
   unit-aware (`disk.read` prints `1M`, not `1024`), so a generic `{unit, precision}`
   would change the output;
3. every `history` names an existing `SystemMetrics` property;
4. `tooltipKey` is the segment key `TooltipContent.content()` accepts, so hovering a
   custom element opens the right widget;
5. `labelKey` exists in **both** tables of `lib/I18n.qml`, covered by the i18n test;
6. ids are unique, stable, persisted.

First release, at the granularity already displayed: `cpu.percent`, `cpu.kernel`,
`memory.percent`, `memory.used`, `swap.used`, `load.1m|5m|15m`, `gpu.util` (the bare
`gpu` value), `gpu.memUser`, `gpu.memKernel` (Kio, as the tooltip prints them),
`disk.read`, `disk.write`, `disk.percent`, `net.rx`, `net.tx`, `net.rxSession`,
`net.txSession`, `temp.max`, `power.watts`, `power.batteryPercent`, `uptime.days`,
`packages.pending`, `packages.installed`, `updates.pacman|flatpak|mise`,
`alerts.failedUnits`.

No `gpu.temp` (the GPU sampler has no temperature), no `gpu.memPercent` (no total is
read), no `alerts.count` (the property is a boolean).

Formatters named by the catalog and shared with the current rendering: `percent`,
`rate` (Kio/s with the bar's width), `bytes`, `watts`, `count`, `uptime`, `capacity`.
Each already exists in the bar or in `lib/Format.qml`; the catalog calls it instead of
re-deriving text.

## 6. Spec — stored in `shell.json`

Both surfaces are **ordered lists mixing built-ins and custom widgets** — the same
lists the settings already edit by drag and drop.

```json
"customWidgets": {
  "version": 1,
  "barOrder": [
    { "builtin": "cpu" },
    { "custom": "b1" },
    { "builtin": "memory" }
  ],
  "bar": [
    { "id": "b1", "name": "GPU",
      "elements": [ { "field": "gpu.util", "form": "iconValue", "glyph": "\uF2C8" } ] }
  ],
  "desktopOrder": {
    "top-right":  [ { "builtin": "cpu" }, { "custom": "d1" } ],
    "bottom-left": [ { "builtin": "net" } ]
  },
  "desktop": [
    { "id": "d1", "corner": "top-left",
      "title": { "glyph": "\uF108", "text": "Laptop", "value": "cpu.percent" },
      "elements": [ { "field": "net.rx", "form": "graph", "width": 24 },
                    { "field": "cpu", "form": "block" } ] }
  ]
}
```

- **Absent key = today's behaviour.** `barOrder` absent → the current `segmentOrder`,
  unchanged; `desktopOrder` absent → the current `desktopWidgets` and their order.
  That is what the parity test checks.
- **The bar is never empty** (one widget minimum); **the desktop may be**: a corner
  with no item, or no custom desktop widget at all, opens no window. Removing the last
  bar item is refused by the editor (remove disabled, with the reason) and a stored
  empty `barOrder` is repaired at load to a single built-in; removing the last desktop
  widget is allowed and simply closes its window. `emptyLabel` stays as the last-resort
  rendering of the bar, not as a reachable state.
- Values read from `shell.json` arrive as QVariantList, where `Array.isArray` is
  false: every read normalises as `moduleOrder` and `hiddenSensors` already do
  (`typeof x.length === "number" && typeof x !== "string"`). The spec test covers the
  reload case, not only the in-memory one.
- Unknown field or unknown custom id: the item is kept, rendered disabled with a
  reason. Never a crash, never a silent drop.
- Caps: 24 elements per custom widget, 12 custom widgets per surface, field ids
  ≤ 64 characters.

## 7. Rendering

Two renderers, deliberately:

- the **legacy segment renderer** stays as it is for built-ins. Parity is not
  reachable with one generic renderer: conditional text (swap absent, net without a
  link), per-segment icon scales, vertical bar, `emptyLabel`;
- **`ElementRenderer.qml`** draws custom widgets only.

| form | bar block | desktop widget |
| --- | --- | --- |
| `icon` | glyph | title icon |
| `value` | formatted value | title value |
| `iconValue` | glyph then value — the bar's normal form | title icon + value |
| `graph` | never | braille graph, width in cells |
| `block` | never | the module's widget (title, value, extended lines) |

Decided: **no graph and no gauge in the bar**; graphs live in the tooltip and the
desktop widget. **A gauge is out of scope** — it is a new visual language.

**Vertical bar:** today the bar draws the icon only; a custom block follows that rule
and the editor says so.

**Tooltip:** hovering a custom element opens the tooltip of its `tooltipKey` — the
existing `content()` output. Nothing is re-derived, so bar and tooltip cannot drift.

## 8. Settings — extend the existing lists, one ordering per surface

The drag and drop that orders segments and desktop modules today **is** the ordering
of custom widgets. There is no second editor for the same surface.

- The bar list in `SettingsPanel.qml` gains custom blocks as items: a chip with the
  widget's name, draggable, with an edit button; plus an "add a custom block" action.
- The per-corner desktop lists do the same with custom widgets.
- A new **`CustomWidgetEditor.qml`** (own file — `SettingsPanel.qml` is 5 500 lines
  and must not grow) is opened from those chips: name, elements (add, order, remove),
  field picker (only fields whose source is checked in Data), form picker, glyph
  (curated list first, free input second), label key, and for the desktop the title
  (icon, text, value).
- The editor shows each element's live value **at the widget's refresh interval**
  (`refreshInterval`, 1-5 s) — no extra timer, no forced 1 Hz.
- An element whose source is unchecked in Data shows as **waiting**: disabled, a
  pointer to Data, nothing displayed — never a `0` that would read as a measurement.
- Thresholds: `ThresholdRow.qml` gains `readValue`/`writeValue` hooks (defaults keep
  today's behaviour) so per-element thresholds do not touch the global `percentGreen`
  keys.
- Import/export covers `customWidgets` like every other setting.
- "Reset to the built-in layout" removes the custom keys, leaves Data untouched.
- Emptiness: the bar keeps at least one widget (the remove action refuses the last
  one, with the reason); the desktop may go down to zero, which closes the window.

Every string goes through `lib/I18n.qml`, EN and FR.

## 9. Performance

Collection does not change, so the budget is about **rendering** and **settings**:

- the default configuration renders exactly what it renders today;
- a custom block of N elements costs one Repeater and N formatter calls per tick —
  measured with the per-tick method of `performance.md`, within noise for N ≤ 8;
- the editor runs only while open, at the widget's interval, reading already
  collected values;
- no new timer, no new file read, no new process.

Note for the record: `performance.md` does not report process RSS (it says why), so
the budget is stated in per-tick time, not in memory.

## 10. Tests

- `tests/catalog.test.mjs` — the six rules, plus "every `format` and every `history`
  exists".
- `tests/spec.test.mjs` — absent vs empty, built-in/custom interleaving, unknown ids,
  caps, QVariantList reload.
- `tests/order.test.mjs` — "generate from current" reproduces today's bar order and
  desktop corners; a mixed order round-trips.
- `tests/i18n.test.mjs` (extended) — every `catalog.*` key in both tables.
- Rendering is **not** a `tests/*.test.mjs`: the CI has no QML runtime. The probe
  lives in `tools/render-check.mjs`, exits 0 with "skipped: no QML runtime", and
  produces a PNG I inspect before R3 and R4 are called done.
- `check.sh` green at every commit — and its explicit test list updated when a test is
  added, otherwise the test never runs locally.

## 11. Phases

| Phase | Content | Done when |
| --- | --- | --- |
| R1 | `lib/Catalog.js` + tests, no UI, no rendering change | catalog test green; every field backed by an existing property |
| R2 | spec storage, normalisation, `barOrder`/`desktopOrder` read (built-ins only) | absent spec = today; mixed order round-trips; parity green |
| R3 | bar custom block: `ElementRenderer` + insertion in the order | legacy bar unchanged; block rendered; offscreen PNG reviewed |
| R4 | desktop custom widget: window, title, graph, block | built-in stacks untouched; occlusion still stops detail |
| R5 | `CustomWidgetEditor.qml`, chips in both lists, i18n, import/export, docs FR/EN, CHANGELOG | gate green; measured render cost within budget; docs updated |

One commit per item, gate after each, no push while a CI run is in progress.

## 12. Decisions taken with the maintainer

1. **Collection is untouched.** Data switches are never modified or removed, and how
   sources are sampled does not change.
2. **Custom widgets add; they do not replace.** Built-in segments and stacks stay.
3. **Placement is mixed**: a custom widget can sit between two built-ins on both
   surfaces, ordered by the same drag and drop as today.
4. **Several instances**: several custom bar blocks, several custom desktop widgets.
5. **Forms per surface**: bar = icon and value; desktop = title (icon, text, value)
   plus graphs and blocks; graphs also in tooltips. No graph, no gauge in the bar.
6. **`shell.json`**, and import/export covers `customWidgets`.

## 13. Open questions

1. A desktop `block` = the module's whole widget (title, value, extended lines) or its
   lines only? *→ the whole widget: the only shape that keeps parity with today's
   desktop widgets.*
2. In the bar, does a custom block get its own separator and box like a segment, or
   does it sit inside its neighbours' box? *→ its own separator, same rules.*
3. Thresholds: per element, or one set per custom widget? *→ per element.*
4. A new custom block lands at the end of the bar order, then is dragged where wanted?
   *→ yes.*
5. May two fields share the desktop title's value slot (`42 % / 3.1 GHz`)? *→ one
   field for now.*

## 14. Vocabulary fixed for the rest of the project

- **The YASSM bar** is the container. It holds **bar widgets**, built-in or custom,
  **at least one**. A custom bar widget is one of them, never "the bar".
- **A desktop widget** is a window of its own; the built-in module stacks stay
  windows of the same kind. The desktop holds **0 to N** of them — zero is a normal
  state (no window), unlike the bar which needs at least one.
- In code, the words follow: `barWidgets` is the ordered set, `BuiltinSegment` and
  `CustomBarWidget` are its two kinds, and nothing called "the bar" is a widget.

## 15. Risks

- `SettingsPanel.qml` (5 500 lines): the editor is its own file; the lists only gain a
  chip type.
- `TooltipContent.qml` (2 700 lines): custom tooltips reuse `content()`, never a second
  text builder.
- The two-editors trap: ordering lives in the existing lists, so the custom editor
  never reorders the bar itself.
- Parity is bounded by what the catalog can express; the test claims order, glyph and
  form — not pixel identity, and the design says so instead of promising the
  impossible.
