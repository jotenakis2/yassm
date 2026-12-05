// Guards the settings panel against a content panel that lost its visibility
// condition while being moved: an unguarded ColumnLayout stays on screen when
// its top-level section is folded.
//
// Every ColumnLayout directly under settingsColumn is a content panel (module
// list, graph block, sub-section, display block); each one must declare a
// visible condition in its header, before its first child.

import { readFileSync } from "node:fs";

const lines = readFileSync(new URL("../SettingsPanel.qml", import.meta.url), "utf8").split("\n");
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

if (panels < 8) {
    failures += 1;
    console.error(`FAIL only ${panels} content panels found, expected at least 8`);
}

if (failures > 0) {
    process.exit(1);
}

console.log(`settings panel: ${panels} content panels guarded`);
