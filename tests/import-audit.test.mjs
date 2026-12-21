// Import path guards: legacy keys expand before any setting is written, a
// clickApps key replaces the stored bindings (even when empty), a file without
// it keeps them and says so, and the import validation refuses invisible
// characters, booleans/strings for numbers and non-boolean module maps.
import { readFileSync } from "node:fs";
import vm from "node:vm";

const panel = readFileSync(new URL("../SettingsPanel.qml", import.meta.url), "utf8");
let failures = 0;

function check(label, condition) {
    if (!condition) {
        failures += 1;
        console.error(`FAIL ${label}`);
    }
}

function extractFunction(source, name) {
    const marker = `    function ${name}(`;
    const start = source.indexOf(marker);

    if (start < 0) {
        throw new Error(`cannot find ${name}`);
    }

    const open = source.indexOf("{", start);
    let depth = 0;
    let mode = "code";
    let regexAllowed = true;

    for (let i = open; i < source.length; i += 1) {
        const c = source[i];
        const next = source[i + 1];

        if (mode === "line") {
            if (c === "\n") {
                mode = "code";
            }

            continue;
        }

        if (mode === "block") {
            if (c === "*" && next === "/") {
                mode = "code";
                i += 1;
            }

            continue;
        }

        if (mode === "single" || mode === "double") {
            if (c === "\\") {
                i += 1;
            } else if ((mode === "single" && c === "'") || (mode === "double" && c === "\"")) {
                mode = "code";
            }

            continue;
        }

        if (mode === "template") {
            if (c === "\\") {
                i += 1;
            } else if (c === "`") {
                mode = "code";
            }

            continue;
        }

        if (mode === "regex") {
            if (c === "\\") {
                i += 1;
            } else if (c === "[") {
                mode = "regexClass";
            } else if (c === "/") {
                mode = "code";
            }

            continue;
        }

        if (mode === "regexClass") {
            if (c === "\\") {
                i += 1;
            } else if (c === "]") {
                mode = "regex";
            }

            continue;
        }

        if (c === "/" && next === "/") {
            mode = "line";
            i += 1;
            continue;
        }

        if (c === "/" && next === "*") {
            mode = "block";
            i += 1;
            continue;
        }

        if (c === "'") {
            mode = "single";
            regexAllowed = false;
            continue;
        }

        if (c === "\"") {
            mode = "double";
            regexAllowed = false;
            continue;
        }

        if (c === "`") {
            mode = "template";
            regexAllowed = false;
            continue;
        }

        if (c === "/" && regexAllowed) {
            mode = "regex";
            continue;
        }

        if (c === "{") {
            depth += 1;
        } else if (c === "}") {
            depth -= 1;

            if (depth === 0) {
                return source.slice(start, i + 1);
            }
        }

        if (!/\s/.test(c)) {
            regexAllowed = !/[A-Za-z0-9_$\)\]]/.test(c);
        }
    }

    throw new Error(`cannot close ${name}`);
}

function extractProperty(source, name) {
    const marker = `readonly property var ${name}: `;
    const start = source.indexOf(marker);

    if (start < 0) {
        throw new Error(`cannot find property ${name}`);
    }

    let i = start + marker.length;

    while (/\s/.test(source[i])) {
        i += 1;
    }

    const begin = i;
    let depth = 0;
    let quote = "";

    for (; i < source.length; i += 1) {
        const c = source[i];

        if (quote !== "") {
            if (c === "\\") {
                i += 1;
            } else if (c === quote) {
                quote = "";
            }

            continue;
        }

        if (c === "\"" || c === "'") {
            quote = c;
        } else if (c === "(" || c === "[" || c === "{") {
            depth += 1;
        } else if (c === ")" || c === "]" || c === "}") {
            depth -= 1;

            if (depth === 0) {
                i += 1;
                break;
            }
        }
    }

    return source.slice(begin, i);
}

const importRanges = vm.runInNewContext(extractProperty(panel, "importRanges"));
const importEnums = vm.runInNewContext(extractProperty(panel, "importEnums"));
const importMaps = vm.runInNewContext(extractProperty(panel, "importMaps"));
const importLists = vm.runInNewContext(extractProperty(panel, "importLists"));
const importSensitiveKeys = vm.runInNewContext(extractProperty(panel, "importSensitiveKeys"));

const functionNames = [
    "importSafeKey", "importCommandAllowed", "clickModuleKey", "clickModuleLabel",
    "commandListText", "commandQuestionText", "importGuardText", "sanitizeImportList",
    "sanitizeImportMap", "sanitizeImportValue", "settingValueAllowed", "parseImport",
    "applyImport", "runImportApply"
];
const clickModules = [
    "load", "cpu", "memory", "swap", "gpu", "disk", "net", "power", "temp",
    "alerts", "uptime", "packages", "settings"
].map(function (key) {
    return { key: key, label: key.toUpperCase() };
});
const functionCode = functionNames.map(function (name) {
    return extractFunction(panel, name);
}).join("\n\n");

function importFile(settings) {
    return JSON.stringify({
        plugin: "io.github.jotenakis2.yassm",
        format: 1,
        settings: settings
    });
}

function freshStats() {
    return {
        adjusted: 0,
        ignored: 0,
        dropped: 0,
        unknown: 0,
        commandsDropped: 0
    };
}

function makeEnv(options = {}) {
    const calls = { update: [], reloads: [], order: [] };
    const host = {
        settings: Object.assign({ clickApps: {}, refreshInterval: 2, alertCpu: 95 }, options.stored || {}),
        globalCpuAccounting: options.globalCpuAccounting || "machine",
        settingsEntry: function () {
            const entry = Object.assign({}, this.settings);

            if (!Object.prototype.hasOwnProperty.call(entry, "clickApps")) {
                entry.clickApps = {};
            }

            return entry;
        },
        updateSetting: function (name, value) {
            calls.update.push([name, value]);
            calls.order.push("update:" + name);
            this.settings = Object.assign({}, this.settings);
            this.settings[name] = value;
        },
        reloadSettingsPanel: function (notice) {
            calls.reloads.push(notice);
            calls.order.push("reload");
        }
    };

    if (options.expandLegacyImport) {
        host.expandLegacyImport = options.expandLegacyImport;
    }

    if (options.batch) {
        calls.batch = [];
        host.applySettingsBatch = function (map) {
            calls.batch.push(Object.assign({}, map));
            calls.order.push("batch");
            const entry = this.settingsEntry();

            for (const key in map) {
                if (Object.prototype.hasOwnProperty.call(map, key)) {
                    entry[key] = map[key];
                }
            }

            this.settings = entry;
        };
    }

    const root = {
        importRanges: importRanges,
        importEnums: importEnums,
        importMaps: importMaps,
        importLists: importLists,
        importSensitiveKeys: importSensitiveKeys,
        clickModules: clickModules,
        hostWidget: host,
        pendingImport: null,
        pendingImportApply: null,
        importPath: "/tmp/yassm-settings.json",
        confirmText: "",
        commandText: "",
        dialogOpen: false,
        dialogKind: "",
        dialogTitle: "",
        dialogMessage: "",
        dialogConfirmAction: null,
        dialogCancelAction: null,
        notifications: [],
        failures: [],
        questions: []
    };
    const Yassm = {
        I18n: {
            t: function (key) {
                return key;
            },
            tf: function (key, args) {
                return key + ":" + (args || []).join(",");
            }
        },
        Format: {
            commandPrefix: function (text) {
                return text.startsWith("cmd2:") ? "cmd2:" : "cmd:";
            },
            isCommandTarget: function (text) {
                return text.startsWith("cmd:") || text.startsWith("cmd2:");
            }
        },
        Roles: {
            names: options.roleNames || [],
            tokens: options.roleTokens || []
        },
        SystemMetrics: {
            nproc: options.nproc === undefined ? 8 : options.nproc
        }
    };
    const context = vm.createContext({
        root: root,
        importApplyTimer: { restart: function () {} },
        Yassm: Yassm,
        console: console,
        Number: Number,
        Math: Math,
        String: String,
        Object: Object,
        Array: Array,
        JSON: JSON,
        RegExp: RegExp
    });

    vm.runInContext(functionCode + `\nthis.api = { ${functionNames.join(", ")} };`, context);

    for (const name of functionNames) {
        root[name] = context.api[name];
    }

    root.fail = function (text) {
        root.failures.push(text);
    };
    root.notify = function (text) {
        root.notifications.push(text);
    };
    root.askQuestion = function (title, message, onConfirm, onCancel) {
        root.questions.push({
            title: title,
            message: message,
            onConfirm: onConfirm,
            onCancel: onCancel
        });
    };
    root.showDialog = function (kind, title, message, onConfirm, onCancel) {
        root.dialogKind = kind;
        root.dialogTitle = title;
        root.dialogMessage = message;
        root.dialogConfirmAction = typeof onConfirm === "function" ? onConfirm : null;
        root.dialogCancelAction = typeof onCancel === "function" ? onCancel : null;
        root.dialogOpen = true;
    };

    return { root: root, host: host, calls: calls };
}

function applyPending(env, withCommands) {
    env.root.pendingImportApply = {
        pending: env.root.pendingImport,
        withCommands: withCommands === true
    };
    env.root.runImportApply();
}

// Fake host reproducing BarWidget's updateSetting(): it materialises
// settingsEntry() first, so a getter-derived value (alertCpu clamped by the
// current CPU mode) is written back before the new setting lands.
function makeModeHost(startMode) {
    const calls = { update: [], notice: "" };
    const host = {
        settings: {
            clickApps: {},
            refreshInterval: 2,
            alertCpu: 95,
            globalCpuAccounting: startMode === "core" ? "core" : "machine"
        },
        get globalCpuAccounting() {
            return this.settings.globalCpuAccounting === "core" ? "core" : "machine";
        },
        settingsEntry: function () {
            const maximum = this.globalCpuAccounting === "core"
                ? Math.max(100, 8 * 100)
                : 100;
            const entry = Object.assign({}, this.settings);

            entry.alertCpu = Math.max(1, Math.min(maximum, Number(entry.alertCpu) || 95));
            entry.clickApps = Object.assign({}, this.settings.clickApps || {});

            return entry;
        },
        updateSetting: function (name, value) {
            const entry = this.settingsEntry();

            entry[name] = value;
            this.settings = entry;
            calls.update.push([name, value]);
        },
        reloadSettingsPanel: function (notice) {
            calls.notice = notice;
        }
    };

    return { host: host, calls: calls };
}

// M5: legacy keys are expanded before any updateSetting; derived modern keys
// are written but do not inflate the imported setting count.
{
    const env = makeEnv();
    let expandInput = null;

    env.host.expandLegacyImport = function (apply) {
        env.calls.order.push("expand");
        expandInput = Object.assign({}, apply);

        const expanded = Object.assign({}, apply);

        if (Object.prototype.hasOwnProperty.call(apply, "percentGreen") && !Object.prototype.hasOwnProperty.call(apply, "cpuGreen")) {
            expanded.cpuGreen = apply.percentGreen;
        }

        if (Object.prototype.hasOwnProperty.call(apply, "percentGreen") && !Object.prototype.hasOwnProperty.call(apply, "memoryGreen")) {
            expanded.memoryGreen = apply.percentGreen;
        }

        return expanded;
    };

    env.root.parseImport(importFile({ percentGreen: 60 }));

    check("legacy import is pending", env.root.pendingImport !== null);
    applyPending(env, false);

    check("legacy expansion runs before any updateSetting", env.calls.order[0] === "expand"
        && env.calls.update.length > 0
        && env.calls.order.indexOf("expand") < env.calls.order.findIndex(function (step) {
            return step.startsWith("update:");
        }));
    check("expansion receives the parsed file map", expandInput !== null && expandInput.percentGreen === 60
        && !Object.prototype.hasOwnProperty.call(expandInput, "cpuGreen"));
    check("legacy key and derived modern keys are applied",
        env.calls.update.some(function (call) { return call[0] === "percentGreen" && call[1] === 60; })
        && env.calls.update.some(function (call) { return call[0] === "cpuGreen" && call[1] === 60; })
        && env.calls.update.some(function (call) { return call[0] === "memoryGreen" && call[1] === 60; }));
    check("derived keys do not inflate the imported count", env.calls.reloads.length === 1
        && env.calls.reloads[0].includes("settings.import_done:1"));
}

// M5 without the host helper: the legacy key still applies.
{
    const env = makeEnv();

    env.root.parseImport(importFile({ percentGreen: 60 }));
    applyPending(env, false);

    check("import works when expandLegacyImport is absent",
        env.calls.update.length === 1
        && env.calls.update[0][0] === "percentGreen"
        && env.calls.update[0][1] === 60);
}

// M6: clickApps: {} clears the stored map explicitly.
{
    const env = makeEnv({
        stored: { clickApps: { cpu: "preset:monitor", memory: "cmd:echo old" } }
    });

    env.root.parseImport(importFile({ clickApps: {} }));

    check("an empty clickApps key is recorded as present", env.root.pendingImport !== null
        && env.root.pendingImport.hasClickApps === true
        && env.root.pendingImport.apply.clickApps !== undefined
        && Object.keys(env.root.pendingImport.apply.clickApps).length === 0);

    applyPending(env, false);

    const clickCall = env.calls.update.find(function (call) { return call[0] === "clickApps"; });

    check("clickApps: {} calls updateSetting with an empty map", clickCall !== undefined
        && clickCall[1] !== null && typeof clickCall[1] === "object"
        && Object.keys(clickCall[1]).length === 0);
    check("clickApps: {} clears the imported setting count", env.calls.reloads.length === 1
        && env.calls.reloads[0].includes("settings.import_done:1"));
}

// M6: a file with clickApps replaces the stored bindings instead of merging.
{
    const env = makeEnv({
        stored: { clickApps: { cpu: "preset:monitor", memory: "cmd:echo old", net: "preset:speedtest" } }
    });

    env.root.parseImport(importFile({ clickApps: { cpu: "preset:files", disk: "preset:files" } }));
    applyPending(env, false);

    const clickCall = env.calls.update.find(function (call) { return call[0] === "clickApps"; });

    check("clickApps replaces the stored bindings", clickCall !== undefined
        && clickCall[1].cpu === "preset:files"
        && clickCall[1].disk === "preset:files"
        && !Object.prototype.hasOwnProperty.call(clickCall[1], "memory")
        && !Object.prototype.hasOwnProperty.call(clickCall[1], "net"));
}

// M6: commands-only replacement starts from an empty map and only adds the
// confirmed commands.
{
    const env = makeEnv({
        stored: { clickApps: { cpu: "preset:monitor", memory: "preset:memory" } }
    });

    env.root.parseImport(importFile({ clickApps: { cpu: "cmd:echo new", disk: "preset:files" } }));

    check("safe bindings and commands are split", env.root.pendingImport !== null
        && env.root.pendingImport.apply.clickApps.disk === "preset:files"
        && env.root.pendingImport.commands.cpu === "cmd:echo new");

    applyPending(env, true);

    const clickCall = env.calls.update.find(function (call) { return call[0] === "clickApps"; });

    check("confirmed commands join the file bindings on an empty base", clickCall !== undefined
        && clickCall[1].disk === "preset:files"
        && clickCall[1].cpu === "cmd:echo new"
        && !Object.prototype.hasOwnProperty.call(clickCall[1], "memory"));
}

// M6: without the key, stored bindings are kept and the confirmation reports
// how many survive.
{
    const env = makeEnv({
        stored: { clickApps: { cpu: "preset:monitor", memory: "cmd:echo old" } }
    });

    env.root.parseImport(importFile({ refreshInterval: 2 }));

    check("missing clickApps key is recorded", env.root.pendingImport !== null
        && env.root.pendingImport.hasClickApps === false);
    check("confirmation reports the kept bindings", env.root.questions.length === 1
        && env.root.questions[0].message.includes("settings.import_clickapps_kept.other:2"));

    applyPending(env, false);

    check("missing clickApps key keeps the stored bindings",
        !env.calls.update.some(function (call) { return call[0] === "clickApps"; })
        && env.host.settings.clickApps.cpu === "preset:monitor"
        && env.host.settings.clickApps.memory === "cmd:echo old");
}

{
    const env = makeEnv({ stored: { clickApps: { cpu: "preset:monitor" } } });

    env.root.parseImport(importFile({ refreshInterval: 2 }));

    check("confirmation uses the singular kept-binding string", env.root.questions.length === 1
        && env.root.questions[0].message.includes("settings.import_clickapps_kept.one:1"));
}

// P2: a clickApps map whose entries are all rejected keeps the stored bindings
// instead of clearing them; the dropped counters still report the entries.
{
    const cases = [
        { label: "unknown key only", map: { nosuch: "preset:files" }, dropped: "dropped" },
        { label: "non-string only", map: { cpu: 12 }, dropped: "dropped" },
        { label: "refused command only", map: { cpu: "cmd:echo \u0007" }, dropped: "commandsDropped" }
    ];

    for (const testCase of cases) {
        const env = makeEnv({
            stored: { clickApps: { cpu: "preset:monitor", memory: "cmd:echo old" } }
        });

        env.root.parseImport(importFile({ refreshInterval: 3, clickApps: testCase.map }));

        check(`clickApps ${testCase.label} leaves hasClickApps false`, env.root.pendingImport !== null
            && env.root.pendingImport.hasClickApps === false
            && !Object.prototype.hasOwnProperty.call(env.root.pendingImport.apply, "clickApps"));
        check(`clickApps ${testCase.label} counts the dropped entries`, env.root.pendingImport !== null
            && env.root.pendingImport.stats[testCase.dropped] >= 1);
        check(`clickApps ${testCase.label} reports the kept bindings`, env.root.questions.length === 1
            && env.root.questions[0].message.includes("settings.import_clickapps_kept.other:2"));

        applyPending(env, false);

        check(`clickApps ${testCase.label} leaves the stored bindings intact`,
            !env.calls.update.some(function (call) { return call[0] === "clickApps"; })
            && env.host.settings.clickApps.cpu === "preset:monitor"
            && env.host.settings.clickApps.memory === "cmd:echo old");
    }
}

// P2: a mixed map still replaces the stored bindings with the kept entries.
{
    const env = makeEnv({
        stored: { clickApps: { cpu: "preset:monitor", memory: "cmd:echo old", net: "preset:speedtest" } }
    });

    env.root.parseImport(importFile({
        clickApps: { cpu: "cmd:echo \u0007", disk: "preset:files", nosuch: "x", memory: 3 }
    }));
    applyPending(env, false);

    const clickCall = env.calls.update.find(function (call) { return call[0] === "clickApps"; });

    check("clickApps mixed map applies and replaces with the kept entries", clickCall !== undefined
        && JSON.stringify(clickCall[1]) === JSON.stringify({ disk: "preset:files" })
        && env.host.settings.clickApps.disk === "preset:files"
        && !Object.prototype.hasOwnProperty.call(env.host.settings.clickApps, "memory")
        && !Object.prototype.hasOwnProperty.call(env.host.settings.clickApps, "net"));
}

// P2: a commands-only map is accepted by the command question and replaces
// the stored bindings only once the commands are confirmed.
{
    const env = makeEnv({
        stored: { clickApps: { cpu: "preset:monitor", memory: "preset:memory" } }
    });

    env.root.parseImport(importFile({ clickApps: { cpu: "cmd:echo hi" } }));

    check("commands-only accepted map records hasClickApps", env.root.pendingImport !== null
        && env.root.pendingImport.hasClickApps === true
        && !Object.prototype.hasOwnProperty.call(env.root.pendingImport.apply, "clickApps"));
    check("commands-only accepted map asks the command question", env.root.questions.length === 1
        && env.root.questions[0].message.includes("settings.import_commands_question:1"));

    applyPending(env, true);

    const clickCall = env.calls.update.find(function (call) { return call[0] === "clickApps"; });

    check("accepted commands replace the stored bindings", clickCall !== undefined
        && JSON.stringify(clickCall[1]) === JSON.stringify({ cpu: "cmd:echo hi" })
        && !Object.prototype.hasOwnProperty.call(env.host.settings.clickApps, "memory"));
    check("accepted commands count as one imported setting", env.calls.reloads.length === 1
        && env.calls.reloads[0].includes("settings.import_done:1"));
}

// C: a file that changes the per-module recording switches is reported as a
// privacy/recording change in the import confirmation.
{
    const env = makeEnv();

    env.root.parseImport(importFile({ recordingModules: { cpu: true, memory: false } }));

    check("recordingModules is a sensitive import key", importSensitiveKeys.indexOf("recordingModules") >= 0);
    check("changing recorded modules warns in the confirmation", env.root.questions.length === 1
        && env.root.questions[0].message.includes("settings.import_sensitive_warning:recordingModules"));
}

// B8: every invisible character from the Sanitize.js reference set is refused
// in a command.
{
    const env = makeEnv();
    const refused = [];

    refused.push(0x061C, 0x180E);
    refused.push(0x00AD, 0x06DD, 0x070F, 0x0890, 0x0891, 0x08E2, 0xFEFF);
    refused.push(0x110BD, 0x110CD, 0xE0001);

    for (let cp = 0x0000; cp <= 0x001F; cp += 1) {
        refused.push(cp);
    }

    for (let cp = 0x007F; cp <= 0x009F; cp += 1) {
        refused.push(cp);
    }

    for (let cp = 0x0600; cp <= 0x0605; cp += 1) {
        refused.push(cp);
    }

    for (let cp = 0x200B; cp <= 0x200F; cp += 1) {
        refused.push(cp);
    }

    for (let cp = 0x202A; cp <= 0x202E; cp += 1) {
        refused.push(cp);
    }

    refused.push(0x2028, 0x2029);

    for (let cp = 0x2060; cp <= 0x2064; cp += 1) {
        refused.push(cp);
    }

    for (let cp = 0x2066; cp <= 0x206F; cp += 1) {
        refused.push(cp);
    }

    for (let cp = 0xFFF9; cp <= 0xFFFB; cp += 1) {
        refused.push(cp);
    }

    for (let cp = 0xFE00; cp <= 0xFE0F; cp += 1) {
        refused.push(cp);
    }

    for (let cp = 0xE000; cp <= 0xE00F; cp += 1) {
        refused.push(cp);
    }

    for (let cp = 0x13430; cp <= 0x1343F; cp += 1) {
        refused.push(cp);
    }

    for (let cp = 0x1BCA0; cp <= 0x1BCA3; cp += 1) {
        refused.push(cp);
    }

    for (let cp = 0x1D173; cp <= 0x1D17A; cp += 1) {
        refused.push(cp);
    }

    for (let cp = 0xE0020; cp <= 0xE007F; cp += 1) {
        refused.push(cp);
    }

    for (const cp of refused) {
        const command = "echo " + String.fromCodePoint(cp) + " ok";

        check(`command refuses U+${cp.toString(16).toUpperCase()}`, env.root.importCommandAllowed(command) === false);
    }

    // B8 explicitly names the tag range and variation selectors.
    for (let cp = 0xE0000; cp <= 0xE007F; cp += 1) {
        check(`command refuses tag U+${cp.toString(16).toUpperCase()}`,
            env.root.importCommandAllowed("echo " + String.fromCodePoint(cp)) === false);
    }

    check("a plain command is accepted", env.root.importCommandAllowed("echo hello") === true);
    check("an astral emoji command is accepted", env.root.importCommandAllowed("echo \u{1F600}") === true);
    check("a lone surrogate is refused", env.root.importCommandAllowed("echo \uD800") === false);
}

// B8: numeric settings require a JSON number (not a boolean or numeric string).
{
    const env = makeEnv();

    for (const value of [true, false, "2", null]) {
        const stats = freshStats();
        const result = env.root.sanitizeImportValue("refreshInterval", value, 2, stats);

        check(`numeric setting rejects ${JSON.stringify(value)}`, result === undefined && stats.ignored === 1);
    }

    const accepted = freshStats();
    const number = env.root.sanitizeImportValue("refreshInterval", 2, 2, accepted);

    check("numeric setting accepts a JSON number", number === 2 && accepted.ignored === 0);

    env.root.parseImport(importFile({ refreshInterval: true }));

    check("a boolean refreshInterval is not imported", env.root.pendingImport === null
        && env.root.notifications.length === 1
        && env.root.notifications[0].includes("settings.import_nothing"));
}

// B8: the four bar-module maps only accept boolean values.
{
    const env = makeEnv();

    for (const key of ["barTextModules", "barIconModules", "barValueModules", "barBoxModules"]) {
        const stats = freshStats();
        const result = env.root.sanitizeImportValue(key, {
            cpu: "yes",
            load: true,
            disk: 1,
            net: false
        }, {}, stats);

        check(`${key} keeps only boolean entries`, result !== undefined
            && result.load === true
            && result.net === false
            && !Object.prototype.hasOwnProperty.call(result, "cpu")
            && !Object.prototype.hasOwnProperty.call(result, "disk")
            && stats.dropped === 2);
    }
}

// B8: alertCpu clamps with the mode the file carries, whatever the key order.
{
    const env = makeEnv({ globalCpuAccounting: "machine", nproc: 8 });

    env.root.parseImport(importFile({ alertCpu: 500, globalCpuAccounting: "core" }));

    check("core mode in the file keeps alertCpu 500", env.root.pendingImport !== null
        && env.root.pendingImport.apply.alertCpu === 500
        && env.root.pendingImport.apply.globalCpuAccounting === "core"
        && env.root.pendingImport.stats.adjusted === 0);
}

{
    const env = makeEnv({ globalCpuAccounting: "core", nproc: 8 });

    env.root.parseImport(importFile({ alertCpu: 500, globalCpuAccounting: "machine" }));

    check("machine mode in the file clamps alertCpu to 100", env.root.pendingImport !== null
        && env.root.pendingImport.apply.alertCpu === 100
        && env.root.pendingImport.stats.adjusted === 1);
}

{
    const env = makeEnv({ globalCpuAccounting: "machine", nproc: 8 });

    env.root.parseImport(importFile({ alertCpu: 500 }));

    check("a file without the mode falls back to the current machine mode", env.root.pendingImport !== null
        && env.root.pendingImport.apply.alertCpu === 100
        && env.root.pendingImport.stats.adjusted === 1);
}

// P1: the export writes alertCpu before globalCpuAccounting; applying the
// mode first keeps alertCpu from being clamped by the old machine bound.
{
    const env = makeEnv({ nproc: 8 });
    const modeHost = makeModeHost("machine");

    env.root.hostWidget = modeHost.host;
    env.root.parseImport(importFile({ alertCpu: 500, globalCpuAccounting: "core" }));

    check("file order alertCpu then mode is pending", env.root.pendingImport !== null
        && env.root.pendingImport.apply.alertCpu === 500
        && env.root.pendingImport.apply.globalCpuAccounting === "core");

    applyPending(env, false);

    check("mode is applied before alertCpu", modeHost.calls.update.length === 2
        && modeHost.calls.update[0][0] === "globalCpuAccounting"
        && modeHost.calls.update[1][0] === "alertCpu");
    check("alertCpu stays 500 after switching to core mode",
        modeHost.host.settings.globalCpuAccounting === "core"
        && modeHost.host.settings.alertCpu === 500
        && modeHost.calls.notice.includes("settings.import_done:2"));
}

// P1: the reverse file order behaves the same.
{
    const env = makeEnv({ nproc: 8 });
    const modeHost = makeModeHost("machine");

    env.root.hostWidget = modeHost.host;
    env.root.parseImport(importFile({ globalCpuAccounting: "core", alertCpu: 500 }));
    applyPending(env, false);

    check("reverse order keeps mode core and alertCpu 500",
        modeHost.host.settings.globalCpuAccounting === "core"
        && modeHost.host.settings.alertCpu === 500);
}

// P1: switching back to machine clamps alertCpu once, with the new bound.
{
    const env = makeEnv({ nproc: 8 });
    const modeHost = makeModeHost("core");

    env.root.hostWidget = modeHost.host;
    env.root.parseImport(importFile({ alertCpu: 500, globalCpuAccounting: "machine" }));
    applyPending(env, false);

    check("switching to machine clamps alertCpu to 100",
        modeHost.host.settings.globalCpuAccounting === "machine"
        && modeHost.host.settings.alertCpu === 100);
}

// P3: a non-empty map whose every entry is rejected is not applied, so the
// stored map survives; a partial map applies only its kept entries; an empty
// map clears explicitly.
{
    const mapCases = [
        {
            key: "barTextModules",
            stored: { cpu: true, load: true },
            invalid: { cpu: "yes", load: 1 },
            partial: { cpu: "yes", load: false, disk: true },
            kept: { load: false, disk: true },
            roles: null
        },
        {
            key: "sensorNames",
            stored: { cpu: "CPU", load: "Load" },
            invalid: { cpu: 4, load: false },
            partial: { cpu: "Processor", load: 4 },
            kept: { cpu: "Processor" },
            roles: null
        },
        {
            key: "barConditionalModules",
            stored: { cpu: { enabled: true, compare: "gt", threshold: 80, delay: 0 } },
            invalid: { cpu: { enabled: "yes", compare: "gt", threshold: 80 } },
            partial: {
                cpu: { enabled: "yes", compare: "gt", threshold: 80 },
                load: { enabled: true, compare: "lt", threshold: 10 }
            },
            kept: { load: { enabled: true, compare: "lt", threshold: 10, delay: 0 } },
            roles: null
        },
        {
            key: "desktopWidgets",
            stored: { cpu: { corner: "top-left" } },
            invalid: { cpu: { corner: "nowhere" }, disk: "top-left" },
            partial: { cpu: { corner: "top-right", custom: 1 }, disk: { corner: "nowhere" } },
            kept: { cpu: { corner: "top-right", custom: 1 } },
            roles: null
        },
        {
            key: "themeRoles",
            stored: { cpu: { token: "accent", opacity: 80 } },
            invalid: { cpu: { token: "bogus", opacity: 80 }, memory: "accent" },
            partial: { cpu: { token: "accent", opacity: 60 }, memory: { token: "bogus", opacity: 50 } },
            kept: { cpu: { token: "accent", opacity: 60 } },
            roles: { names: ["cpu", "memory"], tokens: ["accent"] }
        }
    ];

    for (const testCase of mapCases) {
        const clone = function (value) {
            return JSON.parse(JSON.stringify(value));
        };
        const roleNames = testCase.roles ? testCase.roles.names : [];
        const roleTokens = testCase.roles ? testCase.roles.tokens : [];
        const env = makeEnv({
            stored: { [testCase.key]: clone(testCase.stored) },
            roleNames: roleNames,
            roleTokens: roleTokens
        });

        env.root.parseImport(importFile({
            refreshInterval: 4,
            [testCase.key]: clone(testCase.invalid)
        }));

        check(`${testCase.key} all-invalid map is not pending`, env.root.pendingImport !== null
            && !Object.prototype.hasOwnProperty.call(env.root.pendingImport.apply, testCase.key)
            && env.root.pendingImport.stats.dropped > 0);

        applyPending(env, false);

        check(`${testCase.key} all-invalid map leaves the stored map intact`,
            !env.calls.update.some(function (call) { return call[0] === testCase.key; })
            && JSON.stringify(env.host.settings[testCase.key]) === JSON.stringify(testCase.stored));

        const partialEnv = makeEnv({
            stored: { [testCase.key]: clone(testCase.stored) },
            roleNames: roleNames,
            roleTokens: roleTokens
        });

        partialEnv.root.parseImport(importFile({ [testCase.key]: clone(testCase.partial) }));
        applyPending(partialEnv, false);

        const partialCall = partialEnv.calls.update.find(function (call) { return call[0] === testCase.key; });

        check(`${testCase.key} partial map applies only the kept entries`, partialCall !== undefined
            && JSON.stringify(partialCall[1]) === JSON.stringify(testCase.kept)
            && JSON.stringify(partialEnv.host.settings[testCase.key]) === JSON.stringify(testCase.kept));

        const emptyEnv = makeEnv({
            stored: { [testCase.key]: clone(testCase.stored) },
            roleNames: roleNames,
            roleTokens: roleTokens
        });

        emptyEnv.root.parseImport(importFile({ [testCase.key]: {} }));
        applyPending(emptyEnv, false);

        const emptyCall = emptyEnv.calls.update.find(function (call) { return call[0] === testCase.key; });

        check(`${testCase.key} empty map clears the stored map`, emptyCall !== undefined
            && JSON.stringify(emptyCall[1]) === "{}"
            && JSON.stringify(emptyEnv.host.settings[testCase.key]) === "{}");
    }
}

// P3: the click map kind follows the same all-invalid rule at the sanitizer.
{
    const env = makeEnv();
    const stats = freshStats();
    const result = env.root.sanitizeImportValue("clickApps", { cpu: 4 }, {}, stats);

    check("clickApps map sanitizer drops an all-invalid map", result === undefined && stats.dropped === 1);

    const emptyStats = freshStats();
    const empty = env.root.sanitizeImportValue("clickApps", {}, {}, emptyStats);

    check("clickApps map sanitizer keeps an empty map", empty !== undefined
        && Object.keys(empty).length === 0
        && emptyStats.dropped === 0);
}

// B8: refusing the command consent on a commands-only file neither applies nor
// reloads the panel.
{
    const env = makeEnv({
        stored: { clickApps: { cpu: "preset:monitor" } }
    });
    let applyCalls = 0;

    env.root.applyImport = function () {
        applyCalls += 1;
    };

    env.root.parseImport(importFile({ clickApps: { cpu: "cmd:echo hi" } }));

    check("commands-only file asks the command question straight away", env.root.questions.length === 1
        && env.root.questions[0].message.includes("settings.import_commands_question:1"));

    env.root.dialogOpen = true;
    env.root.questions[0].onCancel();

    check("refusing commands applies nothing", applyCalls === 0);
    check("refusing commands does not reload the panel", env.calls.reloads.length === 0);
    check("refusing commands clears the pending import", env.root.pendingImport === null && env.root.dialogOpen === false);
}

// P2/V3-1: refusing the command consent on a file that also carries plain
// settings applies those settings only; the stored bindings must survive.
{
    const env = makeEnv({
        stored: { clickApps: { cpu: "preset:monitor", memory: "cmd:echo old" } }
    });

    env.root.parseImport(importFile({ refreshInterval: 3, clickApps: { cpu: "cmd:echo hi" } }));

    check("mixed commands-only file records hasClickApps", env.root.pendingImport !== null
        && env.root.pendingImport.hasClickApps === true
        && !Object.prototype.hasOwnProperty.call(env.root.pendingImport.apply, "clickApps")
        && env.root.pendingImport.apply.refreshInterval === 3
        && env.root.pendingImport.commands.cpu === "cmd:echo hi");
    check("mixed commands-only file asks the setting confirmation first", env.root.questions.length === 1);

    env.root.questions[0].onConfirm();

    check("confirming the settings asks the command question", env.root.questions.length === 2
        && env.root.questions[1].message.includes("settings.import_commands_question:1"));

    env.root.questions[1].onCancel();
    env.root.runImportApply();

    check("refusing commands still applies the plain setting",
        env.calls.update.length === 1
        && env.calls.update[0][0] === "refreshInterval"
        && env.calls.update[0][1] === 3);
    check("refusing commands does not write clickApps",
        !env.calls.update.some(function (call) { return call[0] === "clickApps"; })
        && env.host.settings.clickApps.cpu === "preset:monitor"
        && env.host.settings.clickApps.memory === "cmd:echo old");
    check("refusing commands counts only the applied setting", env.calls.reloads.length === 1
        && env.calls.reloads[0].includes("settings.import_done:1"));
}

// A host with applySettingsBatch receives the whole import in one write.
{
    const env = makeEnv({ batch: true, stored: { clickApps: { memory: "preset:memory" } } });

    env.root.parseImport(importFile({ refreshInterval: 3, globalCpuAccounting: "core", alertCpu: 500, clickApps: { cpu: "preset:monitor" } }));
    applyPending(env, false);

    check("a batched import writes every setting in one call", env.calls.batch.length === 1
        && env.calls.update.length === 0
        && env.calls.batch[0].refreshInterval === 3
        && env.calls.batch[0].globalCpuAccounting === "core"
        && env.calls.batch[0].alertCpu === 500
        && env.calls.batch[0].clickApps.cpu === "preset:monitor");
    check("a batched import stores the imported values", env.host.settings.refreshInterval === 3
        && env.host.settings.globalCpuAccounting === "core"
        && env.host.settings.alertCpu === 500
        && env.host.settings.clickApps.cpu === "preset:monitor");
    check("a batched import counts every imported setting once", env.calls.reloads.length === 1
        && env.calls.reloads[0].includes("settings.import_done:4"));
}

if (failures > 0) {
    console.error(`\n${failures} failure(s)`);
    process.exit(1);
}

console.log("import audit tests pass");
