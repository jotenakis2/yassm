// Small structural guards for fixes that are easy to lose in a refactor.
import { existsSync, readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const bar = readFileSync(new URL("../BarWidget.qml", import.meta.url), "utf8");
const panel = readFileSync(new URL("../SettingsPanel.qml", import.meta.url), "utf8");
const tooltip = readFileSync(new URL("../TooltipContent.qml", import.meta.url), "utf8");
const metrics = readFileSync(new URL("../lib/SystemMetrics.qml", import.meta.url), "utf8");
const desktop = readFileSync(new URL("../DesktopWindow.qml", import.meta.url), "utf8");
const view = readFileSync(new URL("../TooltipView.qml", import.meta.url), "utf8");
const sensors = readFileSync(new URL("../lib/Sensors.js", import.meta.url), "utf8");
const check = readFileSync(new URL("../check.sh", import.meta.url), "utf8");
const rails = readFileSync(new URL("../scripts/power-rails.sh", import.meta.url), "utf8");
const updatesScript = readFileSync(new URL("../scripts/updates.sh", import.meta.url), "utf8");
const packagesScript = readFileSync(new URL("../scripts/packages.sh", import.meta.url), "utf8");
const loadHistory = readFileSync(new URL("../scripts/load-history.sh", import.meta.url), "utf8");
const powerState = readFileSync(new URL("../scripts/power-state.sh", import.meta.url), "utf8");
const netSession = readFileSync(new URL("../scripts/net-session.sh", import.meta.url), "utf8");
const saveHistory = readFileSync(new URL("../scripts/save-history.sh", import.meta.url), "utf8");
const alertsLog = readFileSync(new URL("../scripts/alerts-log.sh", import.meta.url), "utf8");
const alertsView = readFileSync(new URL("../scripts/alerts-view.sh", import.meta.url), "utf8");
const systemAge = readFileSync(new URL("../scripts/system-age.sh", import.meta.url), "utf8");
const launchApp = readFileSync(new URL("../scripts/launch-app.sh", import.meta.url), "utf8");
const wanLookup = readFileSync(new URL("../scripts/wan-lookup.sh", import.meta.url), "utf8");
const format = readFileSync(new URL("../lib/Format.qml", import.meta.url), "utf8");
const i18n = readFileSync(new URL("../lib/I18n.qml", import.meta.url), "utf8");
let failures = 0;

function checkFor(label, source, needle) {
    if (!source.includes(needle)) {
        failures += 1;
        console.error(`FAIL ${label}`);
    }
}

function checkTrue(label, condition) {
    if (!condition) {
        failures += 1;
        console.error(`FAIL ${label}`);
    }
}

function checkNotFor(label, source, needle) {
    if (source.includes(needle)) {
        failures += 1;
        console.error(`FAIL ${label}`);
    }
}

// Every script path a QML file resolves must exist: a missed "../scripts/"
// edit would otherwise fail silently at runtime.
const rootDir = fileURLToPath(new URL("..", import.meta.url));

for (const qml of ["BarWidget.qml", "lib/SystemMetrics.qml"]) {
    const source = readFileSync(new URL(`../${qml}`, import.meta.url), "utf8");

    for (const match of source.matchAll(/resolvedUrl\("([^"]+\.sh)"\)/g)) {
        const target = resolve(rootDir, dirname(qml), match[1]);

        checkTrue(`${qml}: resolved script ${match[1]} does not exist`, existsSync(target));
    }
}

checkFor("Data changes resubscribe samplers", bar, "onDataModulesChanged:");
checkFor("Desktop context has its own mount width", bar, "mountsWidth: 0");
checkFor("Desktop context does not inherit process tables", bar, "desktop: true");
checkFor("Panel freezes desktop order before bar reorder", panel, 'root.hostWidget.updateSetting("desktopOrder"');
checkFor("Missing app choices stay selectable", panel, "clickOptionsFor");
checkFor("Desktop rows include unchecked sources", panel, "collected: collected[key] !== false");
checkFor("Sensor list prunes dead paths", panel, "Sensors.keyKnown(");
checkFor("Sensor hiding follows the label", sensors, "index.labels[label] === true");
checkFor("Tooltip hides sensors through the shared rules", tooltip, "Sensors.isHidden(");
checkFor("Unhiding clears the label", panel, 'saved.slice(separator + 1) === wantedName');
checkFor("Desktop DISK never writes the bar width", tooltip, "ctx.desktop !== true");
checkFor("Stacked trends merge both series", tooltip, "Number(secondHistory[i]) || 0");
checkFor("Gate lints the tooltip builder", check, "TooltipContent.qml");
checkFor("Gate lints the formatting singleton", check, "lib/Format.qml");
checkFor("History snapshot records the boot id", metrics, "boot: metrics.bootId,");
checkFor("History restore is bound to the boot id", metrics, 'String(data.boot || "") !== metrics.bootId');
checkFor("History waits for the boot id", metrics, "metrics.applyPendingHistory();");
checkFor("Bar exposes the tooltip character advance", bar, "tooltipAdvanceWidth");
checkFor("Desktop passes the shared width to the content", desktop, "blockWidthChars: root.blockWidthChars");
checkFor("Desktop waits for the width to settle", desktop, "onBlockWidthCharsChanged: widthSettle.restart()");
checkFor("Desktop ignores a bubble still measuring", desktop, "root.sharedWidth < 120");
checkFor("Desktop title uses the desktop value", desktop, "root.host.desktopModuleValue(bubble.modelData)");
checkFor("Desktop network title keeps its direction", bar, '? "↓" : "↑"');
checkFor("Desktop sensor count reaches the bubble", bar, "sensorLimit: root.desktopSensorCount");
checkFor("Desktop trims its sensor rows", tooltip, "Number(ctx.sensorLimit) || 0");
checkFor("Desktop sensor slider writes its setting", panel, 'updateSetting("desktopSensorCount"');
checkFor("Desktop network title keeps its unit", bar, 'arrow + " " + value + "/s"');
checkFor("Desktop disk title reads as an oriented I/O rate", bar, 'arrow + " " + Yassm.Format.formatRate(Math.max(read, write)).trim() + "/s"');
checkFor("Battery temperature comes from the pack sysfs", metrics, '"/sys/class/power_supply/" + batteryDetailDevice.nativePath + "/temp"');
checkFor("Battery does not keep the sensor scan alive", bar, 'setTemperatureUser(root, root.collects("temp"))');
checkFor("Power rails are read without a process", metrics, "powerRailPaths");
checkFor("Machine power has its own series", metrics, "systemPowerHistory");
checkFor("The power module reads the legacy battery id", bar, 'key === "battery" ? "power"');
checkFor("The power tooltip has two blocks", tooltip, "metrics.hasPowerRail");
checkFor("Rail labels are matched loosely", rails, "label=${label,,}");
checkFor("A missing total rail keeps the charger input", metrics, "metrics.systemPowerW = metrics.acInputPowerW");
checkFor("The AC-backed plot says so", tooltip, "head.machine_ac");
checkFor("An idle pack on mains drops the flow rows", tooltip, "const packIdle = metrics.hasBattery && metrics.batteryPlugged && !metrics.batteryCharging;");
checkFor("The desktop machine block pairs its rails", tooltip, "machineRows[index].label.padEnd(labelWidth)");
checkFor("The desktop power title prefers the machine draw", bar, "metrics.systemPowerW.toFixed(1)");
checkFor("The desktop hides the machine plot while the pack is active", tooltip, "ctx.desktop === true && metrics.hasBattery && !packIdle");
checkNotFor("The battery block does not repeat the instant power", tooltip, 'Yassm.I18n.t("battery.power")');
checkFor("The battery block shows its full energy", tooltip, 'Yassm.I18n.t("battery.energy_max")');
const batteryRemainingAt = tooltip.indexOf('Yassm.I18n.t("battery.remaining_time")');
const batteryExtendedAt = tooltip.indexOf("if (ctx.showExtended) {", batteryRemainingAt);
checkFor("The desktop battery line carries the runtime", tooltip, 'Yassm.I18n.t("battery.runtime")');
checkFor("The uptime date is not behind extended", tooltip, "label: dateLabel,");
checkFor("The bar uptime rows right-align their values", tooltip, "spreadCells(rows[i].label, rows[i].value, width)");
checkFor("The desktop stacks can be limited to a workspace", desktop, "workspaceFilter");
checkFor("The workspace filter follows the bar's slot numbers", desktop, "workspaceSlot");
checkFor("All workspaces is the desktop default", bar, 'setting("desktopWorkspace", "all")');
checkFor("The workspace selector is in the desktop settings", panel, 'settings.desktop_workspace"');
checkFor("Clicks lists only the bar modules", panel, "root.clickModulesVisible");
checkFor("Clicks keeps the target of a hidden module", panel, "byKey[root.barWidgetRows[i].module]");
checkFor("The Clicks command field shares the dropdown line", panel, "Layout.fillWidth: !clickRow.commandVisible");
checkFor("The sensor pencil keeps its column", panel, "readonly property bool renamable");
checkFor("The address mask waits for a NET bubble", panel, "visible: root.barNetBubble");
checkFor("The desktop title can show the module logo", bar, "desktopTitleLogo");
checkFor("The desktop power title uses the bolt", bar, "iconElectric");
checkFor("The desktop title composes text and logo", desktop, "desktopTitleIcon");
checkFor("The CPU core columns fill the width", tooltip, "const coreTarget = Math.max(Number(blockWidthChars) || 0, linesFloor(lines), cpuMinWidth)");
checkNotFor("Re-entering CPU keeps its rows", bar, "root.processCpu = [];");
checkFor("A failed scrape keeps the CPU rows", bar, "if (entries.length === 0) {");
checkFor("The bar NET flag precedes the address", tooltip, '(wanPlain !== "" ? wanPlain + " " : "") + masked(metrics.wanIp)');
checkFor("The bar NET widths count displayed cells", tooltip, "const padStartCells = function (text, width) {");
checkFor("Bar sensor rows are two columns", tooltip, "const text = spreadCells(tempRows[i].name, right, floor);");
checkFor("Bar fan rows are two columns", tooltip, "const text = spreadCells(fanRows[i].name, right, floor);");
checkFor("Bar sensor values end on the graph edge", tooltip, "return Math.max(linesFloor(lines), Number(ctx.graphWidthChars) || 0);");
checkFor("Bar load rows are two columns", tooltip, "spreadCells(labels[i], loadReading(loads[i]), floor)");
checkFor("Bar NET reserves its widest row", tooltip, "ctx.desktop !== true ? barLabelWidth + 2 + barValueWidth : 0");
checkFor("Bar NET rows share the reserved floor", tooltip, "const ioFloor = netFloor();");
checkFor("Bar RAM default rows are two columns", tooltip, "spreadCells(labels[i], values[i].padStart(valueWidth), floor)");
checkFor("Bar SWAP default names its pools", tooltip, "const swapFloor = Math.max(linesFloor(lines), Number(ctx.graphWidthChars) || 0);");
checkFor("Bar power rows reach the reserved width", tooltip, "Math.max(valueWidth, linesFloor(lines), machinePairWidth, powerReserve())");
checkFor("Bar machine pair reaches the reserved width", tooltip, "Math.max(linesFloor(lines), powerReserve())");
checkNotFor("Sensor temperatures take one space", tooltip, '" " + "°C".padStart');
checkNotFor("Sensor fan speeds take one space", tooltip, '" " + "rpm".padStart');
checkFor("Graph titles use the five-level trend", tooltip, "const arrow = Graph.trendArrow(trend);");
checkFor("Rate graphs read steady below 1000 KiB/s", tooltip, 'unit === "rate" ? 1000 : 0');
checkFor("Public address lookup is opt-in", bar, 'setting("wanLookup", false)');
checkFor("The WAN refresh belongs to the requesting widget", bar, "refreshNetworkDetails(root.wanLookup)");
checkFor("The WAN row follows the widget opt-in", tooltip, "ctx.wanLookup === true");
checkFor("Latency pings the local gateway", metrics, '"ping", "-c", "1", "-W", "1", metrics.gatewayV4');
checkFor("The latency host is the gateway", tooltip, 'const latencyHost = Yassm.I18n.t(externalPing ? "net.latency_host_external" : "net.latency_host");');
checkFor("The external probe is opt-in", bar, 'setting("externalPing", false)');
checkFor("The external probe has its own gate", metrics, "running: metrics.externalPingEnabled");
checkFor("The gateway ping is the default", metrics, '"ping", "-c", "1", "-W", "1", metrics.gatewayV4');
checkFor("The history read refuses links and special files", loadHistory, "[[ -z ${path} || -L ${path} || ! -f ${path} ]]");
checkFor("The history read caps bytes", loadHistory, "iflag=nofollow bs=65536 count=4");
checkFor("The WAN response is capped", wanLookup, 'head -c "${limit}"');
checkFor("The power state read is capped", powerState, "iflag=nofollow bs=4096 count=1");
checkNotFor("The power state is not copied whole", powerState, 'cat "${state_file}"');
checkFor("The net session read is capped", netSession, "iflag=nofollow bs=1024 count=1");
checkFor("The history scope is computed by the bar", bar, "readonly property var historyScope");
checkFor("The bar publishes the history scope", bar, "Yassm.SystemMetrics.setHistoryModules(root.historyScope)");
checkFor("Core display is a setting", bar, 'setting("coreDisplay", "text")');
checkFor("Desktop core display is a setting", bar, 'setting("desktopCoreDisplay", "text")');
checkFor("The tooltip context carries the core display", bar, "coreDisplay: root.coreDisplay,");
checkFor("The desktop context carries its own core display", bar, "coreDisplay: root.desktopCoreDisplay,");
checkFor("Cores can draw as a pulse", tooltip, 'ctx.coreDisplay === "pulse"');
checkFor("The pulse uses two rows of blocks per core", tooltip, "const blocks = \" \u2581\u2582\u2583\u2584\u2585\u2586\u2587\u2588\";");
checkFor("The pulse is centred in the bubble", tooltip, "const indent = Math.max(0, Math.floor((groupTarget - count * cellWidth) / 2));");
checkFor("The pulse labels sit under their bars", tooltip, "lines.push(offset + labels);");
checkFor("Twelve cores keep one line", tooltip, "const fitAll = cores.length <= 12 ? cores.length : maxPerLine;");
checkNotFor("Pulse does not draw the frequency", tooltip, "freqs += smallMark");
checkFor("LOAD pressure is a per-surface setting", bar, 'setting("loadPressure", false)');
checkFor("Desktop LOAD pressure is a setting", bar, 'setting("desktopLoadPressure", false)');
checkFor("The LOAD table follows the widget opt-in", tooltip, "if (ctx.loadPressure === true) {");
checkFor("LOAD pressure registers its sampler", bar, "const loadPressureReads = (root.loadPressure && root.hoveredSegment === \"load\")");
checkFor("The pressure table has one row per resource", tooltip, 'label: Yassm.I18n.t("title.ram"),');
checkFor("The pressure table says some", tooltip, 'lines.push(centeredMark + pressureTitle + Yassm.I18n.t("psi.some"));');
checkFor("The LOAD bubble also shows the full table", tooltip, 'lines.push(centeredMark + pressureTitle + Yassm.I18n.t("psi.full"));');
checkFor("The full table has no CPU row", tooltip, "const fullResources = [");
checkFor("Both LOAD tables keep one geometry", tooltip, "const someTable = table(resources);");
checkFor("The pressure labels sit at the left edge", tooltip, "const columnStart = Math.max(labelWidth + 1, Math.floor((tableTarget - blockWidth) / 2));");
checkFor("The pressure columns stay one centred group", tooltip, "rows[i].label.padEnd(columnStart) + values.join(\" \".repeat(gap))");
checkFor("Pulse core numbers use subscripts", tooltip, "const subscripts = \"₀₁₂₃₄₅₆₇₈₉\";");
checkFor("Settings exposes the core display", panel, "settings.core_display");
checkFor("The snapshot filters on the history scope", metrics, "const scope = metrics.historyModules || {};");
checkFor("The snapshot skips an unused GPU", metrics, 'metrics.gpuKind !== "none"');
checkFor("A disabled source clears its history", metrics, "if (!metrics.cpuEnabled) {");
checkFor("An empty snapshot is not written", bar, "Object.keys(snapshot.series).length === 0");
checkFor("Settings export uses the guarded script", panel, 'resolvedUrl("scripts/settings-export.sh")');
checkFor("Settings import uses the guarded script", panel, 'resolvedUrl("scripts/settings-import.sh")');
checkFor("Imported click commands are separated", panel, 'value[id].indexOf("cmd:") === 0');
checkFor("Imported commands need a second confirmation", panel, "root.commandText = Yassm.I18n.tf(\"settings.import_commands_question\"");
checkNotFor("Import never executes the file", panel, "execDetached");
checkFor("Desktop GPU consumption pairs usage and power", tooltip, "if (headRows.length === 2) {");
checkFor("Desktop NET values reach the right edge", tooltip, "spreadCells(ifaceRows[i].label, String(ifaceRows[i].value), ifaceFloor)");
checkFor("Desktop disk rows share one width", tooltip, "spreadCells(rows[i].target, mountValueGroup(rows[i]), diskFloor)");
checkFor("The desktop keeps the paired mount rows when extended", tooltip, "if (ctx.desktop === true) {\n            // Two columns on the desktop bubble");
checkFor("Desktop sensors keep the four-column grid", tooltip, "const desktopGrid = ctx.desktop === true;");
checkFor("Desktop power rows reach the right edge", tooltip, "const text = spreadCells(rows[i].label, rows[i].value, barFloor);");
checkNotFor("The snapshot no longer serialises every series", metrics, "gpu: gpuHistory,");
checkFor("Net session totals are length-bounded", netSession, "^[0-9]{1,18}$");
checkFor("The power state writer validates its numbers", powerState, 'for value in "${plugged_since}" "${charging_since}"');
checkFor("The net session writer validates its totals", netSession, 'if [[ ! ${rx} =~ ^[0-9]{1,18}$ || ! ${tx} =~ ^[0-9]{1,18}$ ]]; then');
checkFor("The history snapshot is capped", saveHistory, "max_payload=$((1024 * 1024))");
checkFor("The alert label cannot forge a row", alertsLog, "label=${label//$'\\t'/ }");
checkFor("The alert log rotates from a capped read", alertsLog, "tail -c 262144");
checkFor("The alert report reads a capped tail", alertsView, "tail -c 262144");
checkFor("The pacman log reads are capped", systemAge, "tail -c 2097152");
checkFor("The install date falls back to the filesystem", systemAge, "YASSM_FS_BIRTH");
checkFor("The install date reads base INSTALLDATE", systemAge, "%INSTALLDATE%");
checkFor("The install date drops a foreign log", systemAge, "2592000");
checkFor("The install date is the oldest candidate", systemAge, 'for candidate in "${log_stamp}" "${fs_stamp}" "${base_stamp}"');
checkFor("The desktop entry line is capped", launchApp, "cut -c -4096");
checkFor("The tooltip context carries the WAN opt-in", bar, "wanLookup: root.wanLookup,");
checkFor("WAN lookup is gated", metrics, "if (!metrics.wanLookupEnabled)");
checkFor("WAN lookup users are released", metrics, "setWanLookupUser(widget, enabled)");
checkFor("The lookup setting names ipinfo.io", i18n, "Public address lookup (ipinfo.io)");
checkFor("Bar tooltip carries its rate scale", bar, "rateScale: root.rateScale,");
checkFor("Desktop tooltip carries its rate scale", bar, "rateScale: root.desktopRateScale,");
checkFor("NET graph honours the rate scale", tooltip, 'Yassm.I18n.t("title.net"), 0, ctx.rateScale !== "linear"');
checkFor("DISK graph honours the rate scale", tooltip, 'Yassm.I18n.t("title.disk"), 0, ctx.rateScale !== "linear"');
checkFor("Linear rate graphs snap to the rate ceiling", tooltip, "scale = Graph.rateCeiling(peak);");
checkFor("Rate graphs pass the linear flag", tooltip, 'baseline, window, unit === "rate")');
checkFor("Graphs carry the window peak", tooltip, "out.peakValue = peak;");
checkFor("Graph captions right-align the peak", tooltip, "width - peakText.length");
checkFor("Graph peaks are labelled max", tooltip, 'Yassm.I18n.t("graph.max") + " " + peakValueText');
checkFor("Power state waits for the battery", metrics, "!metrics.bootIdLoaded || !metrics.batteryReady");
checkFor("Power state ignores early signals", metrics, "if (!metrics.powerStateLoaded) {");
checkFor("Discharging wins over UPower's first reading", metrics, 'const pluggedNow = metrics.batteryStatus === "Discharging" ? false : metrics.batteryPlugged;');
checkFor("The desktop address mask waits for a NET bubble", panel, "visible: root.desktopNetBubble");
checkFor("The desktop uptime line pairs boot and date", tooltip, 'dateLabel + "  " + dateText');
checkFor("The desktop battery line spans both edges", tooltip, "spreadCells(left, right)");
checkTrue("The smoothed rate and runtime are extended data",
    batteryExtendedAt > batteryRemainingAt
    && tooltip.indexOf('Yassm.I18n.t("battery.average")', batteryExtendedAt) > batteryExtendedAt
    && tooltip.indexOf('Yassm.I18n.t("battery.estimate")', batteryExtendedAt) > batteryExtendedAt);
checkFor("A no-battery machine still gets a segment", bar, "metrics.hasBattery || metrics.hasPowerRail");
checkFor("Section rules take the shared width", tooltip, "Number(model.blockWidthChars) || 0");
checkFor("The core number is a label, same on both surfaces", tooltip, "const nameText = name;");
checkFor("CPU cores read number → value", tooltip, 'nameText + " →" + String(percent).padStart(3, " ") + "%"');
checkFor("Desktop GPU keeps objects and driver on one line", tooltip, "spreadCells(gpuCell(memoryRows[0]), gpuCell(memoryRows[1]), gpuFloor)");
checkFor("GPU consumption pairs on both surfaces", tooltip, "if (headRows.length === 2) {");
checkFor("GPU memory pairs on both surfaces", tooltip, "memoryRows.length === 2");
checkFor("Swap rows use two columns", tooltip, "spreadCells(rows[i].name, valueGroup(rows[i]), swapTable)");
checkFor("Swap zeros have no unit", tooltip, "const swapSize = function (kib) {");
checkFor("A sub-GiB swap reading is a bare zero", tooltip, 'Number(String(text).replace(" GiB", "")) === 0 ? "0" : text');
checkNotFor("Swap rows have no colon", tooltip, 'rows[i].name.padEnd(nameWidth) + " :"');
checkNotFor("GPU driver row is not gated on extended data", tooltip, "ctx.showExtended || ctx.desktop === true");
checkFor("Cache is part of the default RAM rows", tooltip, 'Yassm.I18n.t("row.available"), Yassm.I18n.t("row.cache")]');
checkFor("Desktop RAM lays its rows out in two columns", tooltip, "spreadCells(left, gridCell(i + 1))");
checkFor("Desktop load values are paired at the edges", tooltip, "spreadCells(left, cell(i + 1), 0, 2)");
checkFor("Desktop load keeps the 15-minute value extended", tooltip, "const count = ctx.showExtended ? loads.length : 2;");
checkFor("The load labels share one width", tooltip, "return label.padEnd(loadLabelWidth) + \" \" + loadReading(value);");
checkFor("Swap default reports an active compression pool", tooltip, "lines.push(spreadCells(usage, badges, swapFloor));");
checkFor("Compression badges wear the small type", tooltip, 'const badges = smallMark + cells.join("  ") + smallEndMark;');
checkFor("Swap column belongs to the default view", tooltip, "Only the default view takes the column: with extended data");
checkFor("Desktop network pairs the two directions", tooltip, 'ioCell("↓", metrics.networkRxKib');
checkFor("The desktop keeps the NET IO pair when extended", tooltip, "// Two columns on the desktop bubble, extended or not: download");
checkFor("WAN IP is in the default interface rows", tooltip, "// The WAN address belongs to the default view on both surfaces");
checkFor("Desktop interface pairs LAN and WAN", tooltip, "i + 1 < ifaceRows.length ? spreadCells(left, cell(i + 1), gridFloor)");
checkFor("Desktop network cells keep a fixed width", tooltip, 'Yassm.Format.formatRate(rate) + "/s "');
checkFor("The bar interface keeps a right value column", tooltip, "barValueWidth");
checkFor("The latency row keeps the host left", tooltip, 'spreadCells(latencyHost, latency, netFloor())');
checkFor("Disk usage rounds to the nearest ten", tooltip, "roundToTen(mounts[i].percent)");
checkFor("Disk sizes follow the unit", tooltip, "roundSize(usedBytes / divisor, unit)");
checkFor("The pressure line spreads three columns", tooltip, "spreadThree(cells[0], cells[1], cells[2], width)");
checkFor("The power value field is reserved", tooltip, "machineValueWidth = 6");
checkFor("The power tooltip reserves its width", tooltip, "reservedPowerWidth");
checkFor("The power reserve is wired to the bar", bar, "setPowerWidth");
checkFor("Cum totals follow the unit", format, "return roundSize(amount, unit) + \" \" + unit;");
checkFor("Sizes keep a decimal below ten", format, "Math.round(number * 10) / 10");
checkFor("RAM and swap follow the GiB rule", format, "roundSize(value, \"GiB\") + \" GiB\"");
checkFor("CPU pressure reads left, centre, right", tooltip, "pressureLine(metrics.cpuPressure10");
checkFor("DISK pressure reads three columns", tooltip, "metrics.ioPressureFull300, true, diskFloor)");
checkFor("RAM pressure reads the same table", tooltip, "metrics.memoryPressureFull300, true, ramPressureWidth)");
checkFor("PSI is sampled on the fast tick", metrics, "running: metrics.fastEnabled || metrics.pressureEnabled");
checkFor("Package counts come from their script", metrics, "packages.sh");
checkFor("The package counts are parsed", metrics, "function applyPackages(content)");
checkFor("Packages run on the slow tick", metrics, "if (metrics.packagesEnabled && !packagesProcess.running)");
checkFor("The packages tooltip has its block", tooltip, 'if (key === "packages") {');
checkFor("The packages block is titled", tooltip, 'Yassm.I18n.t("title.packages")');
checkFor("The packages segment is opt-in", bar, 'setting("showPackages", false)');
checkFor("Packages are a Settings data source", panel, 'key: "showPackages"');
checkFor("Packages have a Clicks row", panel, 'key: "packages",');
checkFor("A package count is not a ratio", bar, 'if (segment.kind === "packages") {');
checkFor("The package count reserves five cells", bar, 'makeSegment("packages", root.packageIcon(), metrics.packagesInstalled, "", "packages", 5)');
checkFor("The packages icon follows the upgrade state", bar, "function packageIcon() {");
checkFor("The resting package icon carries no arrow", bar, "iconPackage: String.fromCodePoint(0xF03D3)");
checkFor("Opening the packages bubble refreshes the check", bar, "Yassm.SystemMetrics.refreshUpdates(60000)");
checkFor("The upgrade check throttles itself", metrics, "function refreshUpdates(throttleMs) {");
checkFor("The bar total spans the three ecosystems", metrics, "readonly property int packagesInstalled: {");
checkFor("The repository-less packages are counted", packagesScript, "pacman -Qm");
checkFor("The foreign count reaches the tooltip", metrics, "property int pacmanForeign: -1");
checkFor("A pending upgrade turns the count red", bar, "Yassm.SystemMetrics.packagesPending > 0 ? Yassm.ThemePalette.red");
checkFor("Bar values wear the theme accent", bar, "const accent = Commons.Color.accent;");
checkFor("Bubble numbers split into their own run", view, "value: i % 2 === 1");
checkFor("Accent figures is a bar setting", bar, 'setting("accentFigures", true)');
checkFor("Desktop accent figures is a setting", bar, 'setting("desktopAccentFigures", true)');
checkFor("The bubble honours the accent switch", view, "runValue && root.accentFigures ? Yassm.Roles.color(\"value\")");
checkFor("Both surfaces expose the accent switch", panel, 'updateSetting("desktopAccentFigures", !checked)');
checkFor("The pending total sums the three ecosystems", metrics, "readonly property int packagesPending: {");
checkFor("Pending upgrades come from their script", metrics, "updates.sh");
checkFor("The upgrade counts are parsed", metrics, "function applyUpdates(content)");
checkFor("Upgrades have their own timer", metrics, "interval: metrics.updatesIntervalMs");
checkFor("The upgrade timer waits an hour", metrics, "readonly property int updatesIntervalMs: 60 * 60 * 1000");
checkFor("The pacman count refreshes against the mirrors", updatesScript, "checkupdates --nocolor");
checkFor("A failed check is unknown, not zero", updatesScript, "printf 'pacman\\t-1\\n'");
checkFor("Flatpak counts both installations", updatesScript, "for scope in --user --system; do");
checkFor("The mise check is bounded", updatesScript, "timeout 30 mise outdated --json");
checkFor("The counts script answers -1 for a missing tool", packagesScript, "printf 'mise_user\\t-1\\n'");
checkFor("The tooltip shows the pending upgrades", tooltip, 'Yassm.I18n.t("packages.updates")');
checkFor("Desktop exposure comes from the stacks", bar, "readonly property var desktopExposure: {");
checkFor("Desktop samplers follow what is on screen", bar, "return root.desktopExposure[String(key)] === true;");
checkFor("Exposure changes resubscribe the samplers", bar, "onDesktopExposureChanged: root.syncMetricsSubscriptions()");
checkFor("The desktop stacks are addressable", bar, "id: desktopStacks");
checkNotFor("The slow loop does not carry PSI", metrics, "metrics.uptimeEnabled || metrics.pressureEnabled");
checkFor("The RAM and DISK labels sit at the left edge", tooltip, "const columnStart = Math.max(labelWidth + 1, Math.floor((target - blockWidth) / 2));");
checkFor("The RAM and DISK columns stay one centred group", tooltip, "return label.padEnd(columnStart) + values.map(function (value) {");
checkFor("Process owners are right-aligned", tooltip, "row.owner.padStart(ow)");
checkFor("Process owners sit on the block edge", tooltip, "spreadCells(left, owner, floor)");
checkFor("The bar disk rows right-align their values", tooltip, "spreadCells(rows[i].target, mountValueGroup(rows[i]), diskFloor)");
checkFor("The disk segment rounds its usage", bar, "roundToTen(metrics.diskPercent)");
checkFor("The disk colour keeps the raw usage", bar, "diskColor(metrics.diskPercent)");
checkFor("The bar cum cell is right-aligned", tooltip, "formatSessionCell");
checkFor("Cum cells keep no spare cell", format, 'padStart(name.length + 11, " ")');
checkFor("Wi-Fi band reads in GHz", format, 'return "2 GHz";');
checkFor("Desktop uptime uses the short boot label", tooltip, 'Yassm.I18n.t("uptime.boot_short")');
checkFor("Large mounts read in TiB", tooltip, "1099511627776");
checkFor("A tiny TiB share stays in GiB", tooltip, "usedBytes >= 0.05 * 1099511627776");
checkFor("Desktop mount names cap at nine cells", tooltip, "const nameCap = 9;");
checkFor("Desktop mounts keep their last component", tooltip, '"/…/" + parts[parts.length - 1]');
checkFor("Desktop NET I/O drops the cum parentheses", tooltip, "formatSessionCompact(total, Yassm.I18n.t(\"common.cum\"))");
checkFor("NET labels drop the IP prefix", tooltip, 'Yassm.I18n.t("net.lan")');
checkFor("Desktop NET I/O tightens its gap", tooltip, "ioCell(\"↑\", metrics.networkTxKib, metrics.networkTxSessionKb), 0, 1)");
checkFor("NET uses the band formatter", tooltip, "Yassm.Format.formatBand(metrics.wifiFreqMhz)");
checkFor("Desktop latency is justified", tooltip, 'spreadCells(latencyHost, latency, netFloor())');
checkFor("Desktop mounts pair two per line", tooltip, 'i + 1 < mounts.length ? spreadCells(left, cell(i + 1), 0, 1) : left');
checkFor("Mount cells pick a unit from the mount size", tooltip, "totalBytes < 10 * 1073741824");
checkFor("Desktop sensors pair two per line", tooltip, "i + 1 < rows.length ? spreadCells(left, cell(i + 1), floor) : left");
checkFor("Desktop sensor names are elided", tooltip, 'slice(0, nameCap - 1) + "…"');
checkFor("Latency needs no extended data", tooltip, "if (ctx.hasPing) {");
checkFor("Band follows the SSID in the default rows", tooltip, "// The band follows the SSID");
checkFor("Desktop grid cells share a width", tooltip, 'String(row.value).padStart(gridValueWidth)');
checkFor("Desktop grid drops the flag glyph", tooltip, 'const wanPlain = wanEnabled && !(ctx.desktop === true && !ctx.showExtended) ? wanFlag : "";');
checkFor("Network details need no extended toggle", metrics, "function refreshNetworkDetails(allowWan)");
checkFor("Desktop keeps the Wi-Fi details fresh", metrics, "// A desktop NET bubble stays open");
checkFor("Desktop NET registers the ping sampler", bar, 'const netReads = root.collects("net")');
checkFor("The htop column stays bar-only", tooltip, "ctx.showExtended && ctx.desktop !== true");
checkFor("Runs follow the text binding", view, "readonly property var runs: split ? root.splitRuns(body) : []");
checkFor("Run model follows the runs binding", view, "onRunsChanged: syncRuns()");
checkFor("Right-aligned lines use the drawn row width", view, "x: tooltipLine.alignRight ? tooltipLine.width - runRow.implicitWidth : 0");
checkFor("The bubble sizes from the block width", view, "implicitWidth: Math.max(titleRowWidth, contentWidth, column.implicitWidth)");
checkFor("The content carries its block width", tooltip, "widthChars: widthChars");
checkFor("The PACKAGES second unit closes the table", tooltip, "rows[i].secondUnit.padStart(rightUnitWidth)");

if (failures > 0) {
    process.exit(1);
}

console.log("regression guards pass");
