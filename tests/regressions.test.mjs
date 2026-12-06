// Small structural guards for fixes that are easy to lose in a refactor.
import { readFileSync } from "node:fs";

const bar = readFileSync(new URL("../BarWidget.qml", import.meta.url), "utf8");
const panel = readFileSync(new URL("../SettingsPanel.qml", import.meta.url), "utf8");
const tooltip = readFileSync(new URL("../TooltipContent.qml", import.meta.url), "utf8");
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
checkFor("Sensor hide is reversible by name", panel, "sensorKeyKnown");
checkFor("Desktop DISK never writes the bar width", tooltip, "ctx.desktop !== true");
checkFor("Stacked trends merge both series", tooltip, "Number(secondHistory[i]) || 0");
checkFor("Gate lints the tooltip builder", check, "TooltipContent.qml");
checkFor("Gate lints the formatting singleton", check, "lib/Format.qml");

if (failures > 0) {
    process.exit(1);
}

console.log("regression guards pass");
