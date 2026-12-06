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
let failures = 0;

function checkFor(label, source, needle) {
    if (!source.includes(needle)) {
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
checkFor("Section rules take the shared width", tooltip, "Number(model.blockWidthChars) || 0");
checkFor("Runs follow the text binding", view, "readonly property var runs: split ? root.splitRuns(lineText) : []");
checkFor("Run model follows the runs binding", view, "onRunsChanged: syncRuns()");

if (failures > 0) {
    process.exit(1);
}

console.log("regression guards pass");
