// Guards the settings panel against a content panel that lost its visibility
// condition while being moved: an unguarded ColumnLayout stays on screen when
// its top-level section is folded.
//
// Every ColumnLayout directly under settingsColumn is a content panel (module
// list, graph block, sub-section, display block); each one must declare a
// visible condition in its header, before its first child.

import { readFileSync } from "node:fs";

const panelSource = readFileSync(new URL("../SettingsPanel.qml", import.meta.url), "utf8");
const panel = panelSource
    + "\n" + readFileSync(new URL("../SettingsDesktopSection.qml", import.meta.url), "utf8").replaceAll("root.panel.", "root.");
const lines = panelSource.split("\n");
const colorDropdown = readFileSync(new URL("../ThemeColorDropdown.qml", import.meta.url), "utf8");
const roleTable = readFileSync(new URL("../ThemeRoleTable.qml", import.meta.url), "utf8");
const indent = " ".repeat(16);
const childIndent = " ".repeat(20);
const open = `${indent}ColumnLayout {`;
const close = `${indent}}`;

let panels = 0;
let failures = 0;

for (let i = 0; i < lines.length; i++) {
    if (lines[i] !== open) {
        continue;
    }

    const end = lines.indexOf(close, i + 1);

    if (end < 0) {
        failures += 1;
        console.error(`FAIL panel at line ${i + 1}: no closing brace`);
        continue;
    }

    panels += 1;

    let firstChild = end;

    for (let j = i + 1; j < end; j++) {
        if (lines[j].startsWith(childIndent) && !lines[j].startsWith(`${childIndent} `) && lines[j].trim().endsWith("{")) {
            firstChild = j;
            break;
        }
    }

    const header = lines.slice(i + 1, firstChild);
    const visible = header.some((line) => line.trim().startsWith("visible:"));

    if (!visible) {
        failures += 1;
        console.error(`FAIL panel at line ${i + 1}: no visible condition in its header`);
    }
}

if (panels !== 10) {
    failures += 1;
    console.error(`FAIL ${panels} content panels found, expected 10`);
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

function sliceFunction(source, name) {
    const start = source.indexOf(`    function ${name}(`);

    if (start < 0) {
        throw new Error(`cannot find ${name}`);
    }

    const open = source.indexOf("{", start);
    let depth = 0;

    for (let i = open; i < source.length; i++) {
        if (source[i] === "{") {
            depth += 1;
        } else if (source[i] === "}") {
            depth -= 1;

            if (depth === 0) {
                return source.slice(start, i + 1);
            }
        }
    }

    throw new Error(`cannot close ${name}`);
}

// The theme kit must not overwrite a bound property: selecting a token emits
// changed and lets the role table's binding follow the stored token; a theme
// reset or copy bumps the revision that rebuilds the role rows.
checkNotFor("ThemeColorDropdown no longer assigns its bound value", colorDropdown, "root.value = next;");
checkTrue("ThemeColorDropdown emits changed only", colorDropdown.includes("root.changed(next);\n        popup.close();"));
checkTrue("Role rows rebind on the theme revision",
    roleTable.includes("root.tokenChoice(roleRow.modelData, root.revision)")
    && roleTable.includes("root.opacityOf(roleRow.modelData, root.revision)"));
checkTrue("Role rows receive the theme revision", (panel.match(/item\.revision = Qt\.binding/g) || []).length === 3 && (panel.match(/return root\.themeRevision;/g) || []).length === 3);

const resetBody = sliceFunction(panel, "resetThemeSurface");
const copyBody = sliceFunction(panel, "copyThemeSurface");

checkTrue("Reset forces a theme rebind after writing the roles",
    resetBody.includes("root.themeRevision += 1;")
    && resetBody.indexOf('updateSetting("desktopThemeRoles", {})') < resetBody.indexOf("root.themeRevision += 1;"));
checkTrue("Copy forces a theme rebind after writing the roles",
    copyBody.includes("root.themeRevision += 1;")
    && copyBody.indexOf('updateSetting("desktopThemeRoles", Object.assign({}, root.hostWidget.tooltipThemeRoles))') < copyBody.indexOf("root.themeRevision += 1;"));

// The workspace picker and the click dropdowns restore their bindings instead
// of keeping an imperative value.
checkNotFor("Workspace picker no longer assigns its bound values", panel, "workspacePicker.values = typeof next");
checkTrue("Workspace picker restores its binding",
    panel.includes('workspacePicker.values = Qt.binding(function () {\n                                                            return root.hostWidget ? root.hostWidget.desktopWorkspaceValues : ["all"];'));
checkTrue("Settings button dropdown restores its binding", panel.includes("settingsButtonDropdown.value = Qt.binding("));
checkTrue("Pin button dropdown restores its binding", panel.includes("pinButtonDropdown.value = Qt.binding("));

// The restored help texts are wired to the controls they explain: every
// per-widget tooltip toggle, every per-module Extended toggle, both drag
// handles; the plot tip sits on the Show plot toggle and the Scale row has
// its own tip.
function countKey(key) {
    return (panel.match(new RegExp('Yassm\\.I18n\\.t\\("' + key.replace(".", "\\.") + '"\\)', "g")) || []).length;
}

checkTrue("Every per-widget tooltip switch carries its help text", countKey("settings.show_tooltip_widget_tip") === 12);
checkTrue("Every per-module Extended switch carries its help text", countKey("settings.extended_modules_tip") === 18);
checkTrue("Both drag handles carry the drag help text", countKey("settings.drag_hint") === 2);
checkTrue("The plot switch carries the plots help text, not the scale row",
    countKey("settings.graphs_tip") === 1
    && countKey("settings.graphs_desktop_tip") === 1
    && countKey("settings.graph_scale_tip") === 2);
checkTrue("The Settings widget double-click option is wired with its help text",
    countKey("settings.settings_double_desktop_widgets") === 1
    && countKey("settings.settings_double_desktop_widgets_tip") === 1
    && panel.includes('root.hostWidget.updateSetting("settingsDoubleClickDesktopWidgets", !checked);'));

checkTrue("The extracted desktop section follows the desktop accordion",
    readFileSync(new URL("../SettingsDesktopSection.qml", import.meta.url), "utf8")
        .includes('visible: root.panel ? root.panel.openSection === "desktop" : false'));

if (failures > 0) {
    process.exit(1);
}

console.log(`settings panel: ${panels} content panels guarded`);
