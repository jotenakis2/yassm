// Small structural guards for fixes that are easy to lose in a refactor.
import { readFileSync } from "node:fs";

const bar = readFileSync(new URL("../BarWidget.qml", import.meta.url), "utf8");
const panel = readFileSync(new URL("../SettingsPanel.qml", import.meta.url), "utf8");
const tooltip = readFileSync(new URL("../TooltipContent.qml", import.meta.url), "utf8");
const metrics = readFileSync(new URL("../lib/SystemMetrics.qml", import.meta.url), "utf8");
const desktop = readFileSync(new URL("../DesktopWindow.qml", import.meta.url), "utf8");
const view = readFileSync(new URL("../TooltipView.qml", import.meta.url), "utf8");
const sensors = readFileSync(new URL("../lib/Sensors.js", import.meta.url), "utf8");
const check = readFileSync(new URL("../check.sh", import.meta.url), "utf8");
const rails = readFileSync(new URL("../power-rails.sh", import.meta.url), "utf8");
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
checkFor("The desktop machine block pairs its rails", tooltip, "rows[index].label.padEnd(labelWidth)");
checkFor("The desktop power title prefers the machine draw", bar, "metrics.systemPowerW.toFixed(1)");
checkFor("The desktop hides the machine plot while the pack is active", tooltip, "ctx.desktop === true && metrics.hasBattery && !packIdle");
checkNotFor("The battery block does not repeat the instant power", tooltip, 'Yassm.I18n.t("battery.power")');
checkFor("The battery block shows its full energy", tooltip, 'Yassm.I18n.t("battery.energy_max")');
const batteryRemainingAt = tooltip.indexOf('Yassm.I18n.t("battery.remaining_time")');
const batteryExtendedAt = tooltip.indexOf("if (ctx.showExtended) {", batteryRemainingAt);
checkFor("The desktop battery line carries the runtime", tooltip, 'Yassm.I18n.t("battery.runtime")');
checkFor("The uptime date is not behind extended", tooltip, "installRows(bootLabel, ctx.showExtended)");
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
checkFor("The core grid centres in a shared column", tooltip, "const gridIndent = Math.max(0, Math.floor((Number(blockWidthChars) - gridWidth) / 2))");
checkFor("The desktop address mask waits for a NET bubble", panel, "visible: root.desktopNetBubble");
checkFor("The desktop uptime line pairs boot and date", tooltip, 'dateLabel + "  " + dateText');
checkFor("The desktop battery line spans both edges", tooltip, "spreadCells(left, right)");
checkTrue("The smoothed rate and runtime are extended data",
    batteryExtendedAt > batteryRemainingAt
    && tooltip.indexOf('Yassm.I18n.t("battery.average")', batteryExtendedAt) > batteryExtendedAt
    && tooltip.indexOf('Yassm.I18n.t("battery.estimate")', batteryExtendedAt) > batteryExtendedAt);
checkFor("A no-battery machine still gets a segment", bar, "metrics.hasBattery || metrics.hasPowerRail");
checkFor("Section rules take the shared width", tooltip, "Number(model.blockWidthChars) || 0");
checkFor("Desktop dims the CPU core number", tooltip, "ctx.desktop === true ? dimMark + name + dimEndMark : name");
checkFor("CPU cores read number → value", tooltip, 'nameText + " →" + String(percent).padStart(3, " ") + "%"');
checkFor("Desktop GPU keeps objects and driver on one line", tooltip, "spreadCells(cell(memoryRows[0]), cell(memoryRows[1]))");
checkNotFor("GPU driver row is not gated on extended data", tooltip, "ctx.showExtended || ctx.desktop === true");
checkFor("Cache is part of the default RAM rows", tooltip, 'Yassm.I18n.t("row.available"), Yassm.I18n.t("row.cache")]');
checkFor("Desktop RAM lays its rows out in two columns", tooltip, "spreadCells(left, gridCell(i + 1))");
checkFor("Desktop load values are paired at the edges", tooltip, "spreadCells(left, cell(i + 1))");
checkFor("Desktop load keeps the 15-minute value extended", tooltip, "const count = ctx.showExtended ? loads.length : 2;");
checkFor("Desktop swap reports an active compression pool", tooltip, 'cells.length > 0 ? spreadCells(usage, dimMark + cells.join("  ") + dimEndMark) : usage');
checkFor("Swap column belongs to the default view", tooltip, "ctx.desktop === true && !ctx.showExtended");
checkFor("Desktop network pairs the two directions", tooltip, 'ioCell("↓", metrics.networkRxKib');
checkFor("WAN IP is in the default interface rows", tooltip, "// The WAN address belongs to the default view on both surfaces");
checkFor("Desktop interface pairs LAN and WAN", tooltip, "i + 1 < ifaceRows.length ? spreadCells(left, cell(i + 1), gridFloor)");
checkFor("Desktop network cells keep a fixed width", tooltip, 'Yassm.Format.formatRate(rate) + "/s ("');
checkFor("Desktop latency is justified", tooltip, 'spreadCells("omarchy.org", latency, linesFloor(lines))');
checkFor("Desktop mounts pair two per line", tooltip, 'i + 1 < mounts.length ? spreadCells(left, cell(i + 1)) : left');
checkFor("Mount cells pick a unit from the mount size", tooltip, "totalBytes < 10 * 1073741824");
checkFor("Desktop sensors pair two per line", tooltip, "i + 1 < rows.length ? spreadCells(left, cell(i + 1), floor) : left");
checkFor("Desktop sensor names are elided", tooltip, 'slice(0, nameCap - 1) + "…"');
checkFor("Latency needs no extended data", tooltip, "if (ctx.hasPing) {");
checkFor("Frequency follows the SSID in the default rows", tooltip, "// The frequency follows the SSID");
checkFor("Desktop grid cells share a width", tooltip, 'String(row.value).padStart(gridValueWidth)');
checkFor("Desktop grid drops the flag glyph", tooltip, 'const wanPlain = ctx.desktop === true && !ctx.showExtended ? "" : wanFlag;');
checkFor("Network details need no extended toggle", metrics, "function refreshNetworkDetails()");
checkFor("Desktop keeps the Wi-Fi details fresh", metrics, "// A desktop NET bubble stays open");
checkFor("Desktop NET registers the ping sampler", bar, 'const netReads = root.collects("net")');
checkFor("The htop column stays bar-only", tooltip, "ctx.showExtended && ctx.desktop !== true");
checkFor("Runs follow the text binding", view, "readonly property var runs: split ? root.splitRuns(lineText) : []");
checkFor("Run model follows the runs binding", view, "onRunsChanged: syncRuns()");

if (failures > 0) {
    process.exit(1);
}

console.log("regression guards pass");
