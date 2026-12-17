// The two translation tables must stay a matched set: a key added to one and
// not the other is a user-visible blank or English fallback in French.
import { readFileSync } from "node:fs";

const source = readFileSync(new URL("../lib/I18n.qml", import.meta.url), "utf8").split("\n");
const starts = {};

for (let i = 0; i < source.length; i += 1) {
    const match = source[i].match(/property var (strings\w+): \(\{/);

    if (match) {
        starts[match[1]] = i;
    }
}

function extract(start) {
    const keys = [];
    let depth = 0;
    let began = false;

    for (const line of source.slice(start)) {
        if (!began) {
            if (line.includes("{")) {
                began = true;
                depth = line.split("{").length - line.split("}").length;
            }

            continue;
        }

        depth += line.split("{").length - line.split("}").length;
        const match = line.match(/^\s*"([^"]+)":/);

        if (match) {
            keys.push(match[1]);
        }

        if (depth <= 0) {
            break;
        }
    }

    return keys;
}

const tables = Object.values(starts).map(extract);

// Section headings read in lowercase on every surface: every head.* label
// (and the pressure table labels) must stay entirely lowercase.
const values = {};

for (const line of source) {
    const match = line.match(/^\s*"([^"]+)":\s*"((?:[^"\\]|\\.)*)",?/);

    if (match && match[1].startsWith("head.")) {
        values[match[1]] = (values[match[1]] || []).concat([match[2]]);
    }
}

let failures = 0;

function check(label, condition) {
    if (!condition) {
        failures += 1;
        console.error(`FAIL ${label}`);
    }
}

check("two translation tables", tables.length === 2);

if (tables.length === 2) {
    const [english, french] = tables.map((keys) => [...keys].sort());

    check("key counts match", english.length === french.length);
    check("key sets match", english.join("\0") === french.join("\0"));
    check("no duplicate English keys", new Set(tables[0]).size === tables[0].length);
    check("no duplicate French keys", new Set(tables[1]).size === tables[1].length);
}

for (const [key, entries] of Object.entries(values)) {
    for (const value of entries) {
        check(`${key} heading is lowercase (${value})`, value === value.toLowerCase());
    }
}

if (failures > 0) {
    process.exit(1);
}

console.log("i18n tables match");
