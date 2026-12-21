pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Qt.labs.folderlistmodel
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib" as Yassm
import "lib/Sensors.js" as Sensors

PanelWindow {
    id: root

    property var hostWidget: null
    // Per-widget numeric thresholds only appear while at least one colour is
    // enabled globally; the switches themselves stay reachable.
    readonly property bool anyThresholdColorEnabled: !root.hostWidget
        || root.hostWidget.thresholdGreenEnabled === true
        || root.hostWidget.thresholdOrangeEnabled === true
        || root.hostWidget.thresholdRedEnabled === true
    property real panelX: 0
    // Session-only drag offset for the settings card.
    property real panelOffsetX: 0
    property real panelOffsetY: 0

    // The manifest is the source of truth for the version: the gear tooltip
    // shows it without a second place to bump.
    property string pluginVersion: ""

    FileView {
        id: manifestFile

        path: decodeURIComponent(Qt.resolvedUrl("manifest.json").toString().replace("file://", ""))
        printErrors: false
        onLoaded: {
            try {
                root.pluginVersion = String(JSON.parse(text()).version || "");
            } catch (error) {
                root.pluginVersion = "";
            }
        }
    }

    // Export / import of the plugin entry, through a file the user picks.
    // The import never runs a click command: command entries are only written
    // after a second, explicit confirmation.
    readonly property string exportScriptPath: decodeURIComponent(Qt.resolvedUrl("scripts/settings-export.sh").toString().replace("file://", ""))
    readonly property string importScriptPath: decodeURIComponent(Qt.resolvedUrl("scripts/settings-import.sh").toString().replace("file://", ""))
    readonly property string defaultExportPath: (Quickshell.env("HOME") || "") + "/yassm-settings.json"
    property string exportPath: ""
    property string importPath: ""
    property var pendingImport: null
    property var pendingImportApply: null
    property int themeRevision: 0
    property string confirmText: ""
    property string commandText: ""

    // In-panel themed confirmation / information dialog. Long messages wrap
    // inside the settings card and follow the active Omarchy theme colours.
    property bool dialogOpen: false
    property string dialogKind: "info"
    property string dialogTitle: ""
    property string dialogMessage: ""
    property var dialogConfirmAction: null
    property var dialogCancelAction: null

    // In-panel file picker for settings export/import.
    property bool fileDialogOpen: false
    property string fileDialogMode: "export"
    property string fileDialogDir: ""
    property string fileDialogSelectedPath: ""
    property string fileDialogName: ""
    property var fileDialogEntries: []
    property bool fileDialogRefreshQueued: false

    function refreshFileDialogEntries() {
        const rows = [];
        const count = Math.max(0, Number(fileFolderModel.count) || 0);

        for (let i = 0; i < count; i++) {
            rows.push({
                fileName: String(fileFolderModel.get(i, "fileName") || ""),
                filePath: String(fileFolderModel.get(i, "filePath") || ""),
                isDir: fileFolderModel.isFolder(i) === true
            });
        }

        // JSON files first, then directories; each group alphabetical.
        rows.sort(function (left, right) {
            if (left.isDir !== right.isDir) {
                return left.isDir ? 1 : -1;
            }

            const a = left.fileName.toLowerCase();
            const b = right.fileName.toLowerCase();

            if (a < b) {
                return -1;
            }

            if (a > b) {
                return 1;
            }

            return left.fileName < right.fileName ? -1 : (left.fileName > right.fileName ? 1 : 0);
        });

        root.fileDialogEntries = rows;
    }

    function scheduleFileDialogRefresh() {
        if (root.fileDialogRefreshQueued) {
            return;
        }

        root.fileDialogRefreshQueued = true;
        Qt.callLater(function () {
            root.fileDialogRefreshQueued = false;
            root.refreshFileDialogEntries();
        });
    }

    function openFilePicker(mode) {
        const home = Quickshell.env("HOME") || "/";

        root.fileDialogMode = String(mode) === "import" ? "import" : "export";
        root.fileDialogSelectedPath = "";
        root.setFileDialogDir(home);
        root.fileDialogName = root.fileDialogMode === "export" ? "yassm-settings.json" : "";
        nameInput.text = root.fileDialogName;
        root.fileDialogOpen = true;
    }

    function normalizeDirPath(path) {
        const parts = String(path || "").split("/");
        const out = [];

        for (let i = 0; i < parts.length; i++) {
            const part = parts[i];

            if (part === "" || part === ".") {
                continue;
            }

            if (part === "..") {
                if (out.length > 0) {
                    out.pop();
                }
                continue;
            }

            out.push(part);
        }

        return "/" + out.join("/");
    }

    function fileDialogUrl(path) {
        const value = String(path || "");

        if (value === "") {
            return "";
        }

        const encoded = value.split("/").map(function (part) {
            return encodeURIComponent(part);
        }).join("/");

        return "file://" + encoded + (value === "/" ? "" : "/");
    }

    function setFileDialogDir(path) {
        const home = Quickshell.env("HOME") || "/";
        let value = String(path || "").trim();

        if (value === "~") {
            value = home;
        } else if (value.indexOf("~/") === 0) {
            value = home + value.slice(1);
        }

        if (value === "" || value.length > 4096 || /[\u0000-\u001F\u007F]/.test(value)) {
            return;
        }

        if (value.charAt(0) !== "/") {
            value = (root.fileDialogDir === "/" ? "" : root.fileDialogDir) + "/" + value;
        }

        value = root.normalizeDirPath(value);
        const changed = root.fileDialogDir !== value;

        root.fileDialogDir = value;
        root.fileDialogEntries = [];
        pathInput.text = value;

        // FolderListModel does not emit a reload when the folder string is
        // unchanged (for example reopening the picker in the same directory),
        // so rebuild the sorted entries from its existing rows.
        if (!changed) {
            root.scheduleFileDialogRefresh();
        }
    }

    function fileDialogUp() {
        const dir = root.fileDialogDir;

        if (dir === "" || dir === "/") {
            return;
        }

        const index = dir.lastIndexOf("/");

        root.setFileDialogDir(index <= 0 ? "/" : dir.slice(0, index));
    }

    function fileDialogGoHome() {
        root.setFileDialogDir(Quickshell.env("HOME") || "/");
    }

    function fileDialogConfirm() {
        const home = Quickshell.env("HOME") || "/";
        let path = String(nameInput.text || "").trim();

        if (path === "") {
            return;
        }

        if (path === "~") {
            path = home;
        } else if (path.indexOf("~/") === 0) {
            path = home + path.slice(1);
        }

        if (path.charAt(0) !== "/") {
            path = (root.fileDialogDir === "/" ? "" : root.fileDialogDir) + "/" + path;
        }

        root.fileDialogOpen = false;

        if (root.fileDialogMode === "export") {
            root.startExport(path);
        } else {
            root.startImport(path);
        }
    }

    function showDialog(kind, title, message, onConfirm, onCancel) {
        root.dialogKind = String(kind || "info");
        root.dialogTitle = String(title || "");
        root.dialogMessage = String(message || "");
        root.dialogConfirmAction = typeof onConfirm === "function" ? onConfirm : null;
        root.dialogCancelAction = typeof onCancel === "function" ? onCancel : null;
        root.dialogOpen = true;
    }

    function askQuestion(title, message, onConfirm, onCancel) {
        root.showDialog("question", title, message, onConfirm, onCancel);
    }

    function dismissDialog(confirmed) {
        if (!root.dialogOpen || root.dialogKind === "wait") {
            return;
        }

        const confirmAction = root.dialogConfirmAction;
        const cancelAction = root.dialogCancelAction;

        root.dialogOpen = false;
        root.dialogConfirmAction = null;
        root.dialogCancelAction = null;

        if (confirmed === true) {
            if (typeof confirmAction === "function") {
                confirmAction();
            }
        } else if (typeof cancelAction === "function") {
            cancelAction();
        }
    }

    function notify(text) {
        root.showDialog("info", "YASSM", text);
    }

    function fail(text) {
        root.showDialog("error", "YASSM", text);
    }

    function startExport(path, force) {
        if (path === "" || !root.hostWidget) {
            return;
        }

        const settings = root.hostWidget.settingsEntry();
        const payload = JSON.stringify({
            plugin: "io.github.jotenakis2.yassm",
            format: 1,
            settings: settings
        }, null, 2);

        root.exportPath = path;
        exportWriter.force = force === true;
        exportWriter.payload = payload;
        exportWriter.running = true;
    }

    function startImport(path) {
        if (path === "" || !root.hostWidget) {
            return;
        }

        root.importPath = path;
        importReader.running = true;
    }

    function settingValueAllowed(value) {
        if (Array.isArray(value)) {
            return value.every(function (entry) {
                return typeof entry === "string" || typeof entry === "number" || typeof entry === "boolean";
            });
        }

        if (value !== null && typeof value === "object") {
            return true;
        }

        if (typeof value === "boolean" || typeof value === "string") {
            return true;
        }

        return typeof value === "number" && Number.isFinite(value);
    }

    // ---- import guardrails ------------------------------------------------
    // The export is the whole entry and the import accepts every key, so a
    // downloaded file can carry values the UI would never produce. Known
    // numbers are clamped to their setting's bounds, choices are checked
    // against their list, and nested maps/lists are rebuilt entry by entry
    // (prototype keys never reach the settings object). A key the running
    // version does not know is still imported as-is, so an export from a
    // newer build keeps its settings for a later upgrade; the dialog says how
    // many were kept that way.
    readonly property var importRanges: ({
        refreshInterval: [1, 5],
        slowInterval: [5, 30],
        historyWindow: [5, 15],
        maxProcesses: [1, 30],
        desktopMaxProcesses: [1, 30],
        sensorCount: [0, 10],
        recordingDays: [1, 30],
        recordingMaxMb: [16, 2048],
        graphRows: [2, 10],
        desktopGraphRows: [2, 10],
        desktopSensorCount: [0, 10],
        desktopInset: [0, 64],
        desktopGap: [0, 64],
        boxBorder: [1, 4],
        boxRadius: [0, 12],
        spacing: [0, 5],
        iconGap: [0, 3],
        tempWarm: [0, 120],
        tempHot: [0, 130],
        tempCritical: [0, 140],
        percentGreen: [0, 100],
        percentOrange: [0, 100],
        percentRed: [0, 100],
        cpuGreen: [0, 100],
        cpuOrange: [0, 100],
        cpuRed: [0, 100],
        memoryGreen: [0, 100],
        memoryOrange: [0, 100],
        memoryRed: [0, 100],
        swapGreen: [0, 100],
        swapOrange: [0, 100],
        swapRed: [0, 100],
        gpuGreen: [0, 100],
        gpuOrange: [0, 100],
        gpuRed: [0, 100],
        diskGreen: [0, 100],
        diskOrange: [0, 100],
        diskRed: [0, 100],
        diskIoGreen: [0, 10000],
        diskIoOrange: [0, 10000],
        diskIoRed: [0, 10000],
        loadGreen: [0, 200],
        loadOrange: [0, 200],
        loadRed: [0, 200],
        netGreen: [0, 10000],
        netOrange: [0, 10000],
        netRed: [0, 10000],
        batteryGreen: [0, 100],
        batteryOrange: [0, 100],
        batteryRed: [0, 100],
        alertAge: [0, 600],
        alertDisk: [1, 100],
        alertMemory: [1, 100],
        alertBattery: [1, 100],
        alertCpu: [1, 100],
        alertLoad: [0, 200],
        showColorsDelay: [0, 3600]
    })
    readonly property var importEnums: ({
        graphScale: ["absolute", "auto"],
        desktopGraphScale: ["absolute", "auto"],
        rateScale: ["log", "linear"],
        desktopRateScale: ["log", "linear"],
        netRateScale: ["log", "linear"],
        diskRateScale: ["log", "linear"],
        desktopNetRateScale: ["log", "linear"],
        desktopDiskRateScale: ["log", "linear"],
        coreDisplay: ["text", "pulse"],
        desktopCoreDisplay: ["text", "pulse"],
        globalCpuAccounting: ["machine", "core"],
        processCpuAccounting: ["machine", "core"],
        processMode: ["process", "app"],
        desktopProcessMode: ["process", "app"],
        sectionRuleStyle: ["none", "solid", "dashed", "dots"],
        desktopSectionRuleStyle: ["none", "solid", "dashed", "dots"],
        netPlot: ["stacked", "mirror"],
        desktopNetPlot: ["stacked", "mirror"],
        diskPlot: ["stacked", "mirror"],
        desktopDiskPlot: ["stacked", "mirror"],
        loadStatsDisplay: ["graph", "table"],
        desktopLoadStatsDisplay: ["graph", "table"],
        packagesDisplay: ["total", "updates"],
        desktopPackagesDisplay: ["total", "updates"],
        diskDisplay: ["usage", "io"],
        loadDisplay: ["relative", "absolute"],
        desktopDirection: ["vertical", "horizontal"],
        desktopCorner: ["top-left", "top-center", "top-right", "middle-left", "middle-right", "bottom-left", "bottom-center", "bottom-right"],
        pinButton: ["middle", "right", "left", "double"],
        settingsButton: ["right", "left", "double"],
        showColors: ["off", "value", "icon", "text", "border", "all"]
    })
    readonly property var importMaps: ({
        extendedModules: "bool",
        desktopExtendedModules: "bool",
        tooltipModules: "bool",
        dataModules: "bool",
        recordingModules: "bool",
        barTextModules: "bool",
        barIconModules: "bool",
        barValueModules: "bool",
        barBoxModules: "bool",
        sensorNames: "string",
        mounts: "bool",
        barConditionalModules: "conditional",
        desktopWidgets: "widget",
        themeRoles: "role",
        tooltipThemeRoles: "role",
        desktopThemeRoles: "role",
        clickApps: "click"
    })
    readonly property var importLists: ({
        moduleOrder: "string",
        hiddenSensors: "string",
        desktopOrder: "string",
        desktopWorkspaces: "workspace"
    })
    readonly property var importSensitiveKeys: [
        "wanLookup", "externalPing", "recordingEnabled", "recordingModules", "recordingDays",
        "recordingMaxMb", "maskAddresses", "desktopMaskAddresses"
    ]

    function importSafeKey(key) {
        return String(key) !== "__proto__" && String(key) !== "constructor" && String(key) !== "prototype";
    }

    // A command the consent dialog can show in full: one line, at most 160
    // characters and no control characters. Anything else is refused at
    // import instead of being stored behind a summary the user cannot read.
    function importCommandAllowed(command) {
        const text = String(command || "");

        if (text.length === 0 || text.length > 160) {
            return false;
        }

        // Reject C0/C1 controls, every invisible format character (Cf), line
        // and paragraph separators, the private-use markers and the variation
        // selectors: the same set lib/Sanitize.js cleans. The consent dialog
        // must show the exact command the user is about to allow.
        if (/[\u0000-\u001F\u007F-\u009F\u00AD\u0600-\u0605\u061C\u06DD\u070F\u0890\u0891\u08E2\u180E\u200B-\u200F\u202A-\u202E\u2028\u2029\u2060-\u2064\u2066-\u206F\uFEFF\uFFF9-\uFFFB\uFE00-\uFE0F\uE000-\uE00F\u{110BD}\u{110CD}\u{13430}-\u{1343F}\u{1BCA0}-\u{1BCA3}\u{1D173}-\u{1D17A}\u{E0000}-\u{E007F}]/u.test(text)) {
            return false;
        }

        // Lone surrogates never form a valid character; refuse them too.
        for (let i = 0; i < text.length; i += 1) {
            const code = text.charCodeAt(i);

            if (code >= 0xD800 && code <= 0xDBFF) {
                const next = i + 1 < text.length ? text.charCodeAt(i + 1) : 0;

                if (next < 0xDC00 || next > 0xDFFF) {
                    return false;
                }

                i += 1;
            } else if (code >= 0xDC00 && code <= 0xDFFF) {
                return false;
            }
        }

        return true;
    }

    // The click map only carries real click modules: the key from an imported
    // file is never rendered as free text. The label comes from the module
    // list, so the consent dialog always names a known module, never anything
    // the file chose to write. The legacy "battery" key maps to "power", like
    // the widget's own click map does.
    function clickModuleKey(key) {
        const wanted = String(key || "") === "battery" ? "power" : String(key || "");

        for (let i = 0; i < root.clickModules.length; i += 1) {
            if (root.clickModules[i].key === wanted) {
                return wanted;
            }
        }

        return "";
    }

    function clickModuleLabel(key) {
        const wanted = root.clickModuleKey(key);

        for (let i = 0; i < root.clickModules.length; i += 1) {
            if (root.clickModules[i].key === wanted) {
                return root.clickModules[i].label;
            }
        }

        return "";
    }

    // The command consent dialog names every command it would store, in full.
    // The import bounds the set to what this list can show (twelve commands,
    // one line, 160 characters), so no line is abbreviated and no target is
    // hidden behind "and N more". The module label is the fixed, translated
    // one, not the key from the file. The dialogs pass --no-markup, so a
    // command cannot inject Pango markup either.
    function commandListText(commands) {
        const ids = Object.keys(commands || {});
        const shown = [];

        for (let i = 0; i < ids.length; i += 1) {
            const id = ids[i];
            const target = String(commands[id] || "");

            shown.push("• " + root.clickModuleLabel(id) + " : " + target.slice(Yassm.Format.commandPrefix(target).length));
        }

        return shown.join("\n");
    }

    // The consent question, with every command it would store under it.
    function commandQuestionText(commands) {
        return Yassm.I18n.tf("settings.import_commands_question", [Object.keys(commands || {}).length])
            + "\n\n" + root.commandListText(commands);
    }

    function importGuardText(stats) {
        if (!stats) {
            return "";
        }

        const lines = [];
        const plural = function (key, count) {
            return Yassm.I18n.tf("settings." + key + "." + (count === 1 ? "one" : "other"), [count]);
        };

        if (stats.adjusted > 0) {
            lines.push(plural("import_adjusted", stats.adjusted));
        }

        if (stats.ignored > 0) {
            lines.push(Yassm.I18n.tf("settings.import_skipped", [stats.ignored]));
        }

        if (stats.dropped > 0) {
            lines.push(plural("import_dropped", stats.dropped));
        }

        if (stats.commandsDropped > 0) {
            lines.push(Yassm.I18n.tf("settings.import_commands_dropped", [stats.commandsDropped]));
        }

        if (stats.unknown > 0) {
            lines.push(plural("import_unknown", stats.unknown));
        }

        return lines.join("\n");
    }

    function sanitizeImportList(key, value, stats) {
        if (!Array.isArray(value)) {
            stats.ignored += 1;
            return undefined;
        }

        const kind = root.importLists[key] || "string";
        const limit = key === "hiddenSensors" ? 512 : (key === "moduleOrder" || key === "desktopOrder" ? 64 : 10);
        const out = [];

        for (let i = 0; i < value.length; i++) {
            if (out.length >= limit) {
                stats.dropped += value.length - i;
                break;
            }

            const entry = value[i];

            if (kind === "workspace") {
                const slot = String(entry === undefined || entry === null ? "" : entry).trim();

                if (slot === "all" || /^([1-9]|10)$/.test(slot)) {
                    out.push(slot);
                } else {
                    stats.dropped += 1;
                }
            } else if (typeof entry === "string") {
                out.push(entry.slice(0, 512));
            } else {
                stats.dropped += 1;
            }
        }

        return out;
    }

    function sanitizeImportMap(key, value, stats) {
        if (value === null || typeof value !== "object" || Array.isArray(value)) {
            stats.ignored += 1;
            return undefined;
        }

        const kind = root.importMaps[key] || "primitive";
        const out = {};
        let count = 0;

        for (const entryKey in value) {
            if (!root.importSafeKey(entryKey)) {
                stats.dropped += 1;
                continue;
            }

            if (count >= 256) {
                stats.dropped += 1;
                continue;
            }

            if (kind === "role" && Yassm.Roles.names.indexOf(entryKey) < 0) {
                stats.dropped += 1;
                continue;
            }

            const entry = value[entryKey];
            let clean;

            if (kind === "bool") {
                if (typeof entry !== "boolean") {
                    stats.dropped += 1;
                    continue;
                }

                clean = entry;
            } else if (kind === "string") {
                if (typeof entry !== "string") {
                    stats.dropped += 1;
                    continue;
                }

                clean = entry.slice(0, 512);
            } else if (kind === "click") {
                if (typeof entry !== "string") {
                    stats.dropped += 1;
                    continue;
                }

                clean = entry.slice(0, 4096);
            } else if (kind === "widget") {
                if (entry === null || typeof entry !== "object" || Array.isArray(entry)) {
                    stats.dropped += 1;
                    continue;
                }

                clean = {};

                for (const field in entry) {
                    if (!root.importSafeKey(field)) {
                        stats.dropped += 1;
                        continue;
                    }

                    const fieldValue = entry[field];

                    if (field === "corner") {
                        if (typeof fieldValue === "string" && root.importEnums.desktopCorner.indexOf(fieldValue) >= 0) {
                            clean.corner = fieldValue;
                        } else {
                            stats.dropped += 1;
                        }
                    } else if (typeof fieldValue === "string" || typeof fieldValue === "boolean" || (typeof fieldValue === "number" && Number.isFinite(fieldValue))) {
                        clean[field] = fieldValue;
                    } else {
                        stats.dropped += 1;
                    }
                }

                if (clean.corner === undefined) {
                    stats.dropped += 1;
                    continue;
                }
            } else if (kind === "conditional") {
                const rawDelay = entry && entry.delay === undefined ? 0 : (entry ? entry.delay : NaN);

                if (entry === null || typeof entry !== "object" || Array.isArray(entry)
                    || typeof entry.enabled !== "boolean"
                    || (entry.compare !== "lt" && entry.compare !== "gt")
                    || typeof entry.threshold !== "number" || !Number.isFinite(entry.threshold)
                    || typeof rawDelay !== "number" || !Number.isFinite(rawDelay)) {
                    stats.dropped += 1;
                    continue;
                }

                const threshold = Math.max(0, Math.min(1000000000, Math.round(entry.threshold)));
                const delay = Math.max(0, Math.min(3600, Math.round(rawDelay)));

                if (threshold !== entry.threshold || delay !== rawDelay) {
                    stats.adjusted += 1;
                }

                clean = {
                    enabled: entry.enabled,
                    compare: entry.compare,
                    threshold: threshold,
                    delay: delay
                };
            } else if (kind === "role") {
                if (entry === null || typeof entry !== "object" || Array.isArray(entry)) {
                    stats.dropped += 1;
                    continue;
                }

                const token = String(entry.token === undefined ? "default" : entry.token);
                const opacity = Number(entry.opacity);

                // "default" is a role choice of its own (it follows the
                // built-in token while keeping the slider opacity), not one
                // of the theme colour tokens: accepting only the latter
                // dropped every opacity-only override on import.
                if ((token !== "default" && Yassm.Roles.tokens.indexOf(token) < 0) || !Number.isFinite(opacity)) {
                    stats.dropped += 1;
                    continue;
                }

                const clamped = Math.max(0, Math.min(100, opacity));

                if (clamped !== opacity) {
                    stats.adjusted += 1;
                }

                clean = {
                    token: token,
                    opacity: clamped
                };
            } else {
                // An unknown map shape: primitives only, one level.
                if (entry !== null && typeof entry === "object") {
                    stats.dropped += 1;
                    continue;
                }

                clean = entry;
            }

            out[entryKey] = clean;
            count += 1;
        }

        // A non-empty map whose every entry was refused must not apply as an
        // empty map: that would erase the stored map. Leaving the key out
        // keeps the stored value; the dropped counter reports the entries.
        if (count === 0 && Object.keys(value).length > 0) {
            return undefined;
        }

        return out;
    }

    function sanitizeImportValue(key, value, expected, stats, cpuAccounting) {
        if (Object.prototype.hasOwnProperty.call(root.importLists, key)) {
            return root.sanitizeImportList(key, value, stats);
        }

        if (Object.prototype.hasOwnProperty.call(root.importMaps, key)) {
            return root.sanitizeImportMap(key, value, stats);
        }

        if (typeof expected === "boolean") {
            if (typeof value !== "boolean") {
                stats.ignored += 1;
                return undefined;
            }

            return value;
        }

        if (typeof expected === "number") {
            // Exports write every numeric setting as a JSON number; a boolean
            // or a numeric string is not a value this build ever produced.
            if (typeof value !== "number" || !Number.isFinite(value)) {
                stats.ignored += 1;
                return undefined;
            }

            let number = value;
            const range = root.importRanges[key];

            if (range) {
                const mode = cpuAccounting === "core" || cpuAccounting === "machine"
                    ? cpuAccounting
                    : (root.hostWidget && root.hostWidget.globalCpuAccounting === "core" ? "core" : "machine");
                const maximum = key === "alertCpu" && mode === "core"
                    ? Math.max(100, (Number(Yassm.SystemMetrics.nproc) || 1) * 100)
                    : range[1];
                const clamped = Math.max(range[0], Math.min(maximum, number));

                if (clamped !== number) {
                    stats.adjusted += 1;
                }

                number = clamped;
            }

            if (key === "graphRows" || key === "desktopGraphRows") {
                const even = number % 2 === 0 ? number : number - 1;

                if (even !== number) {
                    stats.adjusted += 1;
                }

                number = even;
            }

            // The history window is a closed list, not a free interval: the
            // ruler and the trend assume one of the three offered spans.
            if (key === "historyWindow") {
                const window = number === 10 || number === 15 ? number : 5;

                if (window !== number) {
                    stats.adjusted += 1;
                }

                number = window;
            }

            return number;
        }

        if (typeof expected === "string") {
            if (typeof value !== "string") {
                stats.ignored += 1;
                return undefined;
            }

            const allowed = root.importEnums[key];

            if (allowed && allowed.indexOf(value) < 0) {
                stats.ignored += 1;
                return undefined;
            }

            return value.slice(0, 4096);
        }

        if (Array.isArray(expected)) {
            return root.sanitizeImportList(key, value, stats);
        }

        if (expected !== null && typeof expected === "object") {
            return root.sanitizeImportMap(key, value, stats);
        }

        // A key the running build does not know: keep it for forward
        // compatibility, with a one-level sanity check.
        stats.unknown += 1;

        if (value === null || typeof value === "boolean" || typeof value === "number") {
            return typeof value === "number" && !Number.isFinite(value) ? undefined : value;
        }

        if (typeof value === "string") {
            return value.slice(0, 4096);
        }

        if (Array.isArray(value)) {
            const out = [];

            for (let i = 0; i < value.length; i++) {
                if (out.length >= 256) {
                    stats.dropped += value.length - i;
                    break;
                }

                const entry = value[i];

                if (typeof entry === "string" || typeof entry === "boolean" || (typeof entry === "number" && Number.isFinite(entry))) {
                    out.push(entry);
                } else {
                    stats.dropped += 1;
                }
            }

            return out;
        }

        if (typeof value === "object") {
            const out = {};
            let count = 0;

            for (const entryKey in value) {
                if (!root.importSafeKey(entryKey)) {
                    stats.dropped += 1;
                    continue;
                }

                if (count >= 256) {
                    stats.dropped += 1;
                    continue;
                }

                const entry = value[entryKey];

                if (entry === null || typeof entry === "object") {
                    stats.dropped += 1;
                    continue;
                }

                out[entryKey] = entry;
                count += 1;
            }

            return out;
        }

        stats.ignored += 1;
        return undefined;
    }

    function parseImport(content) {
        if (String(content).trim() === "") {
            return;
        }

        let data;

        try {
            data = JSON.parse(content);
        } catch (error) {
            root.fail(Yassm.I18n.t("settings.file_error"));
            return;
        }

        if (data === null || typeof data !== "object" || data.plugin !== "io.github.jotenakis2.yassm" || data.format !== 1 || data.settings === null || typeof data.settings !== "object" || Array.isArray(data.settings)) {
            root.fail(Yassm.I18n.t("settings.import_invalid"));
            return;
        }

        const current = root.hostWidget ? root.hostWidget.settingsEntry() : {};
        const apply = {};
        const commands = {};
        const stats = {
            adjusted: 0,
            ignored: 0,
            dropped: 0,
            unknown: 0,
            commandsDropped: 0
        };
        const fileCpuMode = data.settings.globalCpuAccounting;
        let importCpuMode = root.hostWidget && root.hostWidget.globalCpuAccounting === "core" ? "core" : "machine";

        if (fileCpuMode === "core" || fileCpuMode === "machine") {
            importCpuMode = fileCpuMode;
        }

        let hasClickApps = false;
        let keys = 0;

        for (const key in data.settings) {
            keys += 1;

            if (keys > 512) {
                stats.ignored += 1;
                continue;
            }

            if (key === "id" || key === "settingsEntry") {
                continue;
            }

            if (!root.importSafeKey(key)) {
                stats.dropped += 1;
                continue;
            }

            let value = data.settings[key];

            // Older exports stored showColors as a boolean; keep them working.
            if (key === "showColors" && typeof value === "boolean") {
                value = value ? "all" : "off";
            }

            if (key === "clickApps") {
                if (value === null || typeof value !== "object" || Array.isArray(value)) {
                    stats.ignored += 1;
                    continue;
                }

                const safe = {};
                let clickCount = 0;

                for (const id in value) {
                    const key = root.clickModuleKey(id);

                    // Only the modules the click editor offers, under their
                    // own key: an unknown key would be stored for nothing and,
                    // in the command list, could pass as a free-form label.
                    if (key === "" || !root.importSafeKey(key)) {
                        stats.dropped += 1;
                        continue;
                    }

                    if (clickCount >= 256) {
                        stats.dropped += 1;
                        continue;
                    }

                    if (typeof value[id] !== "string") {
                        stats.dropped += 1;
                    } else if (Yassm.Format.isCommandTarget(value[id])) {
                        const prefix = Yassm.Format.commandPrefix(value[id]);
                        const command = value[id].slice(prefix.length);

                        // Only what the consent dialog shows in full is
                        // stored: twelve commands at most, one line each.
                        if (Object.keys(commands).length >= 12 || !root.importCommandAllowed(command)) {
                            stats.commandsDropped += 1;
                            continue;
                        }

                        commands[key] = value[id];
                        clickCount += 1;
                    } else {
                        safe[key] = value[id].slice(0, 4096);
                        clickCount += 1;
                    }
                }

                // Replacing the stored bindings (even with an empty map) is
                // intended only for an empty map in the file or when at
                // least one entry survived validation. When entries existed
                // but none survived, keep the stored bindings; the dropped
                // counters still report what was left out.
                const hasEntries = Object.keys(value).length > 0;
                const accepted = Object.keys(safe).length > 0 || Object.keys(commands).length > 0;

                if (accepted || !hasEntries) {
                    hasClickApps = true;

                    // A commands-only map is applied after the command
                    // consent: the question comes first, so it is not counted
                    // as a plain setting here. An explicit empty map is still
                    // an applied setting that clears the stored bindings.
                    if (Object.keys(safe).length > 0 || Object.keys(commands).length === 0) {
                        apply.clickApps = safe;
                    }
                }

                continue;
            }

            if (!root.settingValueAllowed(value)) {
                stats.ignored += 1;
                continue;
            }

            const sanitized = root.sanitizeImportValue(key, value, current[key], stats, importCpuMode);

            if (sanitized !== undefined) {
                apply[key] = sanitized;
            }
        }

        const appliedCount = Object.keys(apply).length;
        const commandCount = Object.keys(commands).length;
        const storedClickApps = current && current.clickApps && typeof current.clickApps === "object" && !Array.isArray(current.clickApps)
            ? current.clickApps
            : {};
        const keptClickCount = hasClickApps ? 0 : Object.keys(storedClickApps).length;

        if (appliedCount === 0 && commandCount === 0) {
            let nothing = Yassm.I18n.t("settings.import_nothing");
            const guards = root.importGuardText(stats);

            if (guards !== "") {
                nothing += "\n\n" + guards;
            }

            root.notify(nothing);
            return;
        }

        root.pendingImport = {
            apply: apply,
            commands: commands,
            hasClickApps: hasClickApps,
            stats: stats
        };

        const askCommands = function () {
            root.commandText = root.commandQuestionText(commands);
            root.askQuestion(Yassm.I18n.t("settings.import_title"), root.commandText, function () {
                root.applyImport(true);
            }, function () {
                if (!root.pendingImport || Object.keys(root.pendingImport.apply).length === 0) {
                    root.pendingImport = null;
                    root.dialogOpen = false;
                    root.dialogConfirmAction = null;
                    root.dialogCancelAction = null;
                    return;
                }

                root.applyImport(false);
            });
        };

        if (appliedCount === 0) {
            // Only commands: ask the command question straight away.
            askCommands();
            return;
        }

        let text = Yassm.I18n.tf("settings.import_confirm", [appliedCount, root.importPath]);
        const guards = root.importGuardText(stats);

        if (guards !== "") {
            text += "\n\n" + guards;
        }

        const sensitive = root.importSensitiveKeys.filter(function (key) {
            return Object.prototype.hasOwnProperty.call(apply, key);
        });

        if (sensitive.length > 0) {
            text += "\n\n" + Yassm.I18n.tf("settings.import_sensitive_warning", [sensitive.join(", ")]);
        }

        if (commandCount > 0) {
            text += "\n\n" + Yassm.I18n.tf("settings.import_commands_warning", [commandCount]) + "\n" + root.commandListText(commands);
        }

        if (keptClickCount > 0) {
            text += "\n\n" + Yassm.I18n.tf("settings.import_clickapps_kept." + (keptClickCount === 1 ? "one" : "other"), [keptClickCount]);
        }

        root.confirmText = text;
        root.askQuestion(Yassm.I18n.t("settings.import_title"), text, function () {
            if (root.pendingImport && Object.keys(root.pendingImport.commands).length > 0) {
                askCommands();
            } else {
                root.applyImport(false);
            }
        }, function () {
            root.pendingImport = null;
        });
    }

    function applyImport(withCommands) {
        const pending = root.pendingImport;

        root.pendingImport = null;

        if (!pending || !root.hostWidget) {
            return;
        }

        // Applying a full export writes many settings and can block the event
        // loop for a few seconds. Show the wait dialog first and let one frame
        // paint before the synchronous work starts.
        root.pendingImportApply = {
            pending: pending,
            withCommands: withCommands === true
        };
        root.showDialog("wait", Yassm.I18n.t("settings.import_title"), Yassm.I18n.t("settings.import_wait"));
        importApplyTimer.restart();
    }

    function runImportApply() {
        const task = root.pendingImportApply;

        root.pendingImportApply = null;

        if (!task || !task.pending || !root.hostWidget) {
            return;
        }

        const pending = task.pending;
        const withCommands = task.withCommands === true;
        const host = root.hostWidget;
        const fileKeys = Object.keys(pending.apply);

        // Legacy keys still drive modern keys through getters; updateSetting
        // would otherwise freeze the current modern values before the legacy
        // key lands. Expand first, in one pure call, only when the host has it.
        if (typeof host.expandLegacyImport === "function") {
            pending.apply = host.expandLegacyImport(pending.apply);
        }

        const stored = host.settingsEntry().clickApps;
        const storedClickApps = stored && typeof stored === "object" && !Array.isArray(stored) ? stored : {};
        const hasApplyClick = pending.apply.clickApps !== undefined;
        const hasCommands = Object.keys(pending.commands).length > 0;
        const writesClick = hasApplyClick || (withCommands && hasCommands);
        // A file that only carried commands replaces the stored bindings once
        // those commands are confirmed; refusing them must keep the old map.
        const replaceClick = pending.hasClickApps === true && writesClick;
        const clickApps = replaceClick ? {} : Object.assign({}, storedClickApps);
        let count = 0;

        if (hasApplyClick) {
            Object.assign(clickApps, pending.apply.clickApps);
        }

        if (withCommands && hasCommands) {
            Object.assign(clickApps, pending.commands);
        }

        // Older hosts without applySettingsBatch apply the map key by key, so
        // the CPU accounting mode still goes first: updateSetting
        // materialises the current entry before writing and would otherwise
        // clamp alertCpu with the old bound.
        const keys = Object.keys(pending.apply);

        if (keys.indexOf("globalCpuAccounting") >= 0) {
            keys.splice(keys.indexOf("globalCpuAccounting"), 1);
            keys.unshift("globalCpuAccounting");
        }

        const updates = {};

        for (let i = 0; i < keys.length; i += 1) {
            const key = keys[i];

            if (key === "clickApps") {
                continue;
            }

            if (key === "sectionRuleStyle" && typeof host.setSectionRuleStyle === "function") {
                host.setSectionRuleStyle(pending.apply[key]);
            } else {
                updates[key] = pending.apply[key];
            }

            // Only the settings the file carried count: a modern key derived
            // by expandLegacyImport from a legacy key the user chose is not a
            // separate setting they picked.
            if (fileKeys.indexOf(key) >= 0) {
                count += 1;
            }
        }

        if (writesClick) {
            updates.clickApps = clickApps;

            // Written click bindings count as one imported setting, whether
            // the file carried them as a map or they came from confirmed
            // commands; safe bindings and commands together are still one map.
            count += 1;
        }

        // One batched write when the host offers it: a hundred keys otherwise
        // rebuild and persist the whole settings entry a hundred times.
        if (typeof host.applySettingsBatch === "function") {
            if (Object.keys(updates).length > 0) {
                host.applySettingsBatch(updates);
            }
        } else {
            for (const key in updates) {
                if (Object.prototype.hasOwnProperty.call(updates, key)) {
                    host.updateSetting(key, updates[key]);
                }
            }
        }

        let done = Yassm.I18n.tf("settings.import_done", [count]);
        const guards = root.importGuardText(pending.stats);

        if (guards !== "") {
            done += "\n\n" + guards;
        }

        root.dialogOpen = false;
        root.dialogConfirmAction = null;
        root.dialogCancelAction = null;

        if (typeof host.reloadSettingsPanel === "function") {
            host.reloadSettingsPanel(done);
        } else {
            root.notify(done);
        }
    }

    Timer {
        id: importApplyTimer
        interval: 50
        repeat: false

        onTriggered: root.runImportApply()
    }

    Timer {
        id: recorderCopiedTimer
        interval: 1500
        onTriggered: root.recorderCopied = false
    }

    Process {
        id: exportWriter

        property string payload: ""
        property bool force: false

        command: exportWriter.force
            ? ["timeout", "5", "bash", root.exportScriptPath, "--force", root.exportPath]
            : ["timeout", "5", "bash", root.exportScriptPath, root.exportPath]
        stdinEnabled: true
        running: false

        onStarted: {
            if (exportWriter.payload !== "") {
                exportWriter.write(exportWriter.payload);
                exportWriter.payload = "";
            }

            exportWriter.stdinEnabled = false;
        }

        onExited: function (exitCode) {
            exportWriter.stdinEnabled = true;

            if (exitCode === 0) {
                exportWriter.force = false;
                root.notify(Yassm.I18n.tf("settings.export_done", [root.exportPath]));
            } else if (exitCode === 2 && !exportWriter.force) {
                const path = root.exportPath;

                root.askQuestion(
                    Yassm.I18n.t("settings.export_overwrite_title"),
                    Yassm.I18n.tf("settings.export_overwrite", [path]),
                    function () {
                        root.startExport(path, true);
                    });
            } else {
                exportWriter.force = false;
                root.fail(Yassm.I18n.t("settings.file_error"));
            }
        }
    }

    Process {
        id: importReader

        command: ["timeout", "5", "bash", root.importScriptPath, root.importPath]

        stdout: StdioCollector {
            waitForEnd: true
            onStreamFinished: root.parseImport(text)
        }

        onExited: function (exitCode) {
            if (exitCode !== 0 && exitCode !== 124) {
                root.fail(Yassm.I18n.t("settings.file_error"));
            }
        }
    }

    readonly property var missingDeps: Yassm.SystemMetrics.missingDeps
    readonly property var missingRequired: root.missingDeps.filter(function (dep) {
        return dep.kind === "required";
    })
    readonly property var missingOptional: root.missingDeps.filter(function (dep) {
        return dep.kind === "optional";
    })

    function depsTooltip() {
        const lines = [];

        if (root.missingRequired.length > 0) {
            lines.push(Yassm.I18n.tf("settings.deps_required_head", [root.missingRequired.map(function (dep) {
                    return dep.name;
                }).join(", ")]));
        }

        if (root.missingOptional.length > 0) {
            lines.push(Yassm.I18n.tf("settings.deps_optional_head", [root.missingOptional.map(function (dep) {
                    return dep.name;
                }).join(", ")]));
        }

        lines.push("");

        for (let i = 0; i < root.missingDeps.length; i++) {
            const dep = root.missingDeps[i];
            lines.push(dep.name + " — " + Yassm.I18n.t("dep." + dep.name, dep.purpose));
        }

        return lines.join("\n");
    }

    readonly property int panelWidth: Math.min(Style.space(640), Math.max(Style.space(320), (root.screen ? root.screen.width : Style.space(640)) - root.panelMargin * 2))
    readonly property int panelPadding: Style.space(16)
    // The scrollbar gets its own gutter: 12 px of track plus a one-centimetre
    // gap from the text, so a right-aligned value never runs under it.
    readonly property int scrollGutter: Style.space(50)
    // The banner spans the header, but at half its native ratio: the image is
    // cropped vertically rather than squashed, and the card keeps a compact
    // strip. `panelHeaderHeight` includes the one-pixel rule below it.
    readonly property real bannerWidth: Math.max(1, root.panelWidth - 2)
    readonly property int panelHeaderHeight: Math.max(root.panelPadding * 2, Math.round(root.bannerWidth * 360 / 1600 / 2) + 1)
    // The banner is always dark; keep the header controls readable on it.
    readonly property color headerInk: "#fbf9fd"
    readonly property int toggleRowHeight: Style.space(34)
    readonly property int panelMargin: Style.space(4)
    // Plain properties updated once hostWidget is known: binding the sliders
    // to a not-yet-initialised readonly property logged QML warnings on open.
    property QtObject hostBar: null
    property string barPosition: "top"
    readonly property int barThickness: root.hostBar ? Math.max(0, Number(root.hostBar.barSize) || 0) : 0
    readonly property int panelEdge: (root.barPosition === "left" || root.barPosition === "right") ? root.barThickness + root.panelMargin : Style.space(8)
    // The layer surface already sits inside the bar's exclusive zone: for a
    // top bar its own y is the bar's bottom edge, so the card starts at 0.
    readonly property int panelTopEdge: root.barPosition === "top" ? 0 : Style.space(8)

    function refreshHostBar() {
        const widget = root.hostWidget;
        const bar = widget && widget.bar ? widget.bar : null;

        root.hostBar = bar;
        root.barPosition = bar && bar.position ? String(bar.position) : "top";
    }

    onHostWidgetChanged: {
        root.refreshHostBar();
        root.syncDetectedSensors();
        // Application names are needed by the CLICS labels before that section
        // is opened: a target set to an app would otherwise display its raw
        // "app:<id>" value.
        root.loadClickApps();
    }
    Component.onCompleted: {
        root.refreshHostBar();
        root.syncTemperatureUser();
        root.syncDetectedSensors();
        root.syncMountOptions();
    }
    // The layer surface already excludes the bar, so the usable height is the
    // full window height minus the margins.
    readonly property int maxPanelHeight: Math.max(Style.space(160), root.height - root.panelMargin * 2)
    // The flickable sits below the header strip and keeps the bottom padding:
    // size the card to the content plus both, or even the folded menu list
    // overflows by the header height and opens with a useless scrollbar.
    readonly property int panelHeight: Math.min(settingsColumn.implicitHeight + root.panelHeaderHeight + root.panelPadding, root.maxPanelHeight)
    // A one-pixel tolerance: rounding must not turn an exactly-fitting panel
    // into a scrolling one.
    readonly property bool needsScroll: settingsFlick.contentHeight > settingsFlick.height + 1

    function scrollPanel(deltaY) {
        const max = Math.max(0, settingsFlick.contentHeight - settingsFlick.height);

        if (max <= 0) {
            return;
        }

        settingsFlick.contentY = Math.max(0, Math.min(max, settingsFlick.contentY - deltaY));
    }

    // Focused editors can open below the viewport; bring them into view so
    // typing is not invisible.
    function revealItem(item) {
        if (!item || !settingsFlick) {
            return;
        }

        const point = item.mapToItem(settingsColumn, 0, 0);
        const top = point.y;
        const bottom = top + item.height;
        const viewTop = settingsFlick.contentY;
        const viewBottom = viewTop + settingsFlick.height;
        const max = Math.max(0, settingsFlick.contentHeight - settingsFlick.height);

        if (top < viewTop) {
            settingsFlick.contentY = Math.max(0, top - Style.space(8));
        } else if (bottom > viewBottom) {
            settingsFlick.contentY = Math.min(max, bottom - settingsFlick.height + Style.space(8));
        }
    }

    function clampScroll() {
        const max = Math.max(0, settingsFlick.contentHeight - settingsFlick.height);

        if (settingsFlick.contentY > max) {
            settingsFlick.contentY = max;
        }
    }

    // A submenu grows below its header, often past the bottom of the card:
    // after it opens, bring its first rows into view so the pointer does not
    // have to find the scrollbar to see what was unfolded.
    function revealSubmenu() {
        const bodies = [];
        const visit = function (item) {
            for (let i = 0; i < item.children.length; i++) {
                const child = item.children[i];

                if (child.objectName === "settingsSubmenu" && child.visible === true) {
                    bodies.push(child);
                }

                if (child.children && child.children.length > 0) {
                    visit(child);
                }
            }
        };

        visit(settingsColumn);

        if (bodies.length === 0) {
            return;
        }

        let body = bodies[0];

        for (let i = 1; i < bodies.length; i++) {
            if (bodies[i].mapToItem(settingsColumn, 0, 0).y > body.mapToItem(settingsColumn, 0, 0).y) {
                body = bodies[i];
            }
        }

        const max = Math.max(0, settingsFlick.contentHeight - settingsFlick.height);
        const point = body.mapToItem(settingsColumn, 0, 0);

        if (point.y < settingsFlick.contentY || point.y + 40 > settingsFlick.contentY + settingsFlick.height) {
            settingsFlick.contentY = Math.max(0, Math.min(max, point.y - Style.space(8)));
        }
    }

    readonly property var moduleSettings: [
        {
            key: "showUptime",
            icon: 0xF017,
            label: Yassm.I18n.t("module.uptime"),
            defaultValue: false
        },
        {
            key: "showPackages",
            icon: 0xF187,
            label: Yassm.I18n.t("module.packages"),
            defaultValue: false
        },
        {
            key: "showCpu",
            icon: 0xF4BC,
            label: Yassm.I18n.t("module.cpu")
        },
        {
            key: "showLoad",
            icon: 0xF0F86,
            label: Yassm.I18n.t("module.load")
        },
        {
            key: "showGpu",
            icon: 0xF08AE,
            label: Yassm.I18n.t("module.gpu"),
            defaultValue: false
        },
        {
            key: "showMemory",
            icon: 0xEFC5,
            label: Yassm.I18n.t("module.memory")
        },
        {
            key: "showSwap",
            icon: 0xF04E2,
            label: Yassm.I18n.t("module.swap"),
            defaultValue: false
        },
        {
            key: "showDisk",
            icon: 0xF02CA,
            label: Yassm.I18n.t("module.disk"),
            defaultValue: false
        },
        {
            key: "showNet",
            icon: 0xF01DA,
            label: Yassm.I18n.t("module.net")
        },
        {
            key: "showTemp",
            icon: 0xF050F,
            label: Yassm.I18n.t("module.temp"),
            defaultValue: false
        },
        {
            key: "showPower",
            icon: 0xF0079,
            label: Yassm.I18n.t("module.power"),
            defaultValue: false
        },
        {
            key: "showAlerts",
            icon: 0xF071,
            label: Yassm.I18n.t("module.alerts"),
            defaultValue: false,
            tooltip: Yassm.I18n.t("settings.alerts_tip")
        }
    ]
    // Bar-only widgets: no data source, no desktop bubble. The settings gear
    // is just a glyph whose click opens this panel.
    readonly property var barOnlyModuleSettings: [
        {
            key: "showSettings",
            icon: 0xF0493,
            label: Yassm.I18n.t("module.settings"),
            addLabel: Yassm.I18n.t("settings.bar_add_settings"),
            defaultValue: true
        }
    ]

    property int dragFrom: -1
    property int dragTo: -1
    // Live drag feedback: the row being moved fades, a ghost follows the
    // pointer, and the drop row draws an accent line.
    property bool dragActive: false
    property string dragList: ""
    property string dragLabel: ""
    property int dragIcon: 0
    property real dragX: 0
    property real dragY: 0
    property real dragOffsetX: 0
    property real dragOffsetY: 0
    // Per-widget option panels stay folded under their row by default.
    property var barOptionsOpen: ({})
    property string moduleHint: ""

    function barOptionsShown(module) {
        return root.barOptionsOpen[String(module)] === true;
    }

    function toggleBarOptions(module) {
        const key = String(module);
        const next = {};

        // Accordion: unfolding one bar widget folds the others.
        if (root.barOptionsOpen[key] !== true) {
            next[key] = true;
            root.loadClickApps();
        }

        root.barOptionsOpen = next;
    }

    // Folded per-widget option panels for the desktop widgets and the bar
    // tooltips, following the same interaction as Bar widgets.
    property var desktopOptionsOpen: ({})
    property var tooltipOptionsOpen: ({})

    function desktopOptionsShown(module) {
        return root.desktopOptionsOpen[String(module)] === true;
    }

    function toggleDesktopOptions(module) {
        const key = String(module);
        const next = {};

        // Accordion: unfolding one desktop widget folds the others.
        if (root.desktopOptionsOpen[key] !== true) {
            next[key] = true;
        }

        root.desktopOptionsOpen = next;
    }

    function tooltipOptionsShown(module) {
        return root.tooltipOptionsOpen[String(module)] === true;
    }

    function toggleTooltipOptions(module) {
        const key = String(module);
        const next = {};

        // Accordion: unfolding one module folds the others.
        if (root.tooltipOptionsOpen[key] !== true) {
            next[key] = true;
        }

        root.tooltipOptionsOpen = next;
    }

    function moduleHasOptions(module) {
        switch (String(module)) {
        case "cpu":
        case "load":
        case "memory":
        case "swap":
        case "gpu":
        case "disk":
        case "net":
        case "temp":
        case "power":
        case "packages":
            return true;
        default:
            return false;
        }
    }

    readonly property var tooltipOptionRows: {
        const source = root.barWidgetRows || [];
        const rows = [];

        for (let i = 0; i < source.length; i++) {
            if (String(source[i].module) !== "settings") {
                rows.push(source[i]);
            }
        }

        return rows;
    }

    // Enter (or leaving the field) commits the typed figure and restores the
    // stored value when the text is empty or not a number.
    function commitBarConditionalThreshold(field, module) {
        if (!field || !root.hostWidget) {
            return;
        }

        const text = String(field.contentItem ? field.contentItem.text : "").trim();
        const parsed = Number(text.replace(",", "."));

        if (text !== "" && Number.isFinite(parsed)) {
            root.hostWidget.setBarConditionalThreshold(
                module, Math.max(0, Math.min(1000000000, Math.round(parsed))));
        }

        field.value = Qt.binding(function () {
            return root.hostWidget ? root.hostWidget.barConditionalThreshold(module) : 0;
        });
    }

    function commitBarConditionalDelay(field, module) {
        if (!field || !root.hostWidget) {
            return;
        }

        const text = String(field.contentItem ? field.contentItem.text : "").trim();
        const parsed = Number(text.replace(",", "."));

        if (text !== "" && Number.isFinite(parsed)) {
            root.hostWidget.setBarConditionalDelay(
                module, Math.max(0, Math.min(3600, Math.round(parsed))));
        }

        field.value = Qt.binding(function () {
            return root.hostWidget ? root.hostWidget.barConditionalDelay(module) : 0;
        });
    }

    function commitAdaptiveColorsDelay(field) {
        if (!field || !root.hostWidget) {
            return;
        }

        const text = String(field.contentItem ? field.contentItem.text : "").trim();
        const parsed = Number(text.replace(",", "."));

        if (text !== "" && Number.isFinite(parsed)) {
            root.hostWidget.updateSetting(
                "showColorsDelay", Math.max(0, Math.min(3600, Math.round(parsed))));
        }

        field.value = Qt.binding(function () {
            return root.hostWidget ? root.hostWidget.showColorsDelay : 0;
        });
    }

    function barConditionalUnit(module) {
        switch (String(module)) {
        case "disk":
            return root.hostWidget && root.hostWidget.diskDisplay === "io" ? "KiB/s" : "%";
        case "cpu":
        case "load":
        case "gpu":
        case "memory":
        case "swap":
            return "%";
        case "temp":
            return "°C";
        case "net":
            return "KiB/s";
        case "uptime":
            return "h";
        case "power":
            return Yassm.SystemMetrics.hasBattery ? "%" : "W";
        default:
            return "";
        }
    }
    property bool recorderCopied: false

    Timer {
        id: moduleHintTimer
        interval: 2500
        onTriggered: root.moduleHint = ""
    }

    // Section disclosure state, kept for the session only.
    // Accordion: a single top-level section is expanded at a time (empty =
    // all folded). A submenu is expanded inside its section.
    property string openSection: ""
    property string openSubsection: ""

    function toggleSection(name) {
        root.openSection = root.openSection === name ? "" : name;
        root.openSubsection = "";
    }

    function toggleSubsection(name) {
        root.openSubsection = root.openSubsection === name ? "" : name;

        if (root.openSubsection === name) {
            Qt.callLater(root.revealSubmenu);
        }

    }

    // Restore the three THEME subtrees. Each one owns a switch and a role
    // map; the role map resets to the built-in defaults by becoming empty.
    function resetThemeSurface(surface) {
        if (!root.hostWidget) {
            return;
        }

        if (surface === "bar") {
            root.hostWidget.updateSetting("showColors", "off");
            root.hostWidget.updateSetting("showColorsDelay", 0);
            root.hostWidget.updateSetting("themeRoles", {});
        } else if (surface === "tooltip") {
            root.hostWidget.updateSetting("accentFigures", true);
            root.hostWidget.updateSetting("tooltipThemeRoles", {});
        } else if (surface === "desktop") {
            root.hostWidget.updateSetting("desktopAccentFigures", true);
            root.hostWidget.updateSetting("desktopThemeRoles", {});
        }

        // Rebind the role rows from the stored maps without closing the panel.
        root.themeRevision += 1;
    }

    // The two bubble surfaces share the same roles: let one be tuned and
    // copied onto the other, switch included.
    function copyThemeSurface(source) {
        if (!root.hostWidget) {
            return;
        }

        if (source === "desktop") {
            root.hostWidget.updateSetting("accentFigures", root.hostWidget.desktopAccentFigures);
            root.hostWidget.updateSetting("tooltipThemeRoles", Object.assign({}, root.hostWidget.desktopThemeRoles));
        } else if (source === "tooltip") {
            root.hostWidget.updateSetting("desktopAccentFigures", root.hostWidget.accentFigures);
            root.hostWidget.updateSetting("desktopThemeRoles", Object.assign({}, root.hostWidget.tooltipThemeRoles));
        }

        // Rebind the role rows from the stored maps without closing the panel.
        root.themeRevision += 1;
    }
    // True while a custom-command field holds the keyboard: the panel key
    // catcher then forwards everything to it instead of eating the keys.
    property bool commandEditing: false

    // Sensor toggles list what the Temperature tooltip shows, keyed exactly as
    // BarWidget stores them (sysfs path + label). Fans share the list.
    readonly property var hiddenSensors: root.hostWidget ? root.hostWidget.hiddenSensors : []
    // Built once per hidden list, not once per row: the delegate checkboxes,
    // the master count and the tooltip all ask the same question.
    readonly property var sensorHiddenIndex: Sensors.hiddenIndex(root.hiddenSensors)

    // Custom names, keyed like hiddenSensors: the tooltip and this panel both
    // show them instead of the driver label. Empty entries mean "original".
    readonly property var sensorNames: {
        const stored = root.hostWidget ? root.hostWidget.sensorNames : {};

        return stored && typeof stored === "object" && !Array.isArray(stored) ? stored : {};
    }

    // Modules whose content grows with extended data, in the order the theme
    // submenu lists them. Sensors, uptime and alerts have no extended block of
    // their own.
    readonly property var extendedModuleKeys: ["cpu", "load", "memory", "swap", "gpu", "disk", "net", "power", "packages"]

    function extendedModuleLabel(module) {
        switch (String(module)) {
        case "cpu":
            return Yassm.I18n.t("title.cpu");
        case "load":
            return Yassm.I18n.t("title.load");
        case "memory":
            return Yassm.I18n.t("title.ram");
        case "swap":
            return Yassm.I18n.t("title.swap");
        case "gpu":
            return Yassm.I18n.t("title.gpu");
        case "disk":
            return Yassm.I18n.t("title.disk");
        case "net":
            return Yassm.I18n.t("title.net");
        case "power":
            return Yassm.I18n.t("title.power");
        case "packages":
            return Yassm.I18n.t("title.packages");
        }
        return String(module);
    }

    function extendedMap(surface) {
        const name = surface === "desktop" ? "desktopExtendedModules" : "extendedModules";
        const stored = root.hostWidget ? root.hostWidget.setting(name, {}) : ({});

        return stored && typeof stored === "object" && !Array.isArray(stored) ? stored : {};
    }

    function extendedModuleOn(surface, module) {
        const map = root.extendedMap(surface);

        if (Object.prototype.hasOwnProperty.call(map, module)) {
            return map[module] === true;
        }

        if (!root.hostWidget) {
            return surface !== "desktop";
        }

        return surface === "desktop" ? root.hostWidget.desktopExtended === true : root.hostWidget.showExtended === true;
    }

    function setExtendedModule(surface, module, on) {
        if (!root.hostWidget) {
            return;
        }

        const next = Object.assign({}, root.extendedMap(surface));

        next[String(module)] = on === true;
        root.hostWidget.updateSetting(surface === "desktop" ? "desktopExtendedModules" : "extendedModules", next);
    }

    // Stable model: Yassm.SystemMetrics reassigns temperatures/fans on every
    // slow tick. Rebuilding the Repeater there destroyed an open rename field
    // and reordered rows under the pointer. Only publish a new array when the
    // visible content actually changed.
    property var detectedSensors: []
    property string detectedSensorsKey: ""

    function syncDetectedSensors() {
        const rows = [];
        const temperatures = Yassm.SystemMetrics.temperatures || [];
        const fans = Yassm.SystemMetrics.fans || [];

        for (let i = 0; i < temperatures.length; i++) {
            const key = String(temperatures[i].key);
            const label = Yassm.Format.cleanSensorName(temperatures[i].sensor);

            rows.push({
                key: key,
                sensorName: String(temperatures[i].sensor),
                label: root.sensorName(key, label, String(temperatures[i].sensor)),
                defaultLabel: label,
                kind: "temp"
            });
        }

        for (let i = 0; i < fans.length; i++) {
            const key = String(fans[i].key);
            const label = String(fans[i].name);

            rows.push({
                key: key,
                sensorName: String(fans[i].name),
                label: root.sensorName(key, label, String(fans[i].name)),
                defaultLabel: label,
                kind: "fan"
            });
        }

        // Stable display order: hwmon/temperature enumeration can change
        // between two slow ticks, and reordering rows under the pointer would
        // close an open rename field.
        rows.sort(function (left, right) {
            if (left.kind !== right.kind) {
                return left.kind === "temp" ? -1 : 1;
            }

            return left.key < right.key ? -1 : (left.key > right.key ? 1 : 0);
        });

        const signature = JSON.stringify(rows.map(function (row) {
            return [row.kind, row.key, row.sensorName, row.label, row.defaultLabel];
        }));

        if (signature !== root.detectedSensorsKey) {
            root.detectedSensorsKey = signature;
            root.detectedSensors = rows;
        }
    }

    onHiddenSensorsChanged: root.syncDetectedSensors()
    onSensorNamesChanged: root.syncDetectedSensors()

    Connections {
        target: Yassm.SystemMetrics

        function onTemperaturesChanged() { root.syncDetectedSensors() }
        function onFansChanged() { root.syncDetectedSensors() }
    }

    // The rules live in lib/Sensors.js, shared with the tooltip builder: one
    // copy, one behaviour for hiding, naming and the sanitisation of a driver
    // label.
    function sensorName(key, fallback, rawName) {
        return Sensors.displayName(root.sensorNames, key, fallback, rawName);
    }

    function sensorKeyKnown(key) {
        return Sensors.keyKnown(key, root.detectedSensors);
    }

    function sensorIsHidden(key, name) {
        return Sensors.isHidden(root.sensorHiddenIndex, key, name);
    }

    // Only sensors that still exist count: a key left behind by a sensor that
    // disappeared (a thermal zone that turned out to duplicate an hwmon
    // reading, for instance) must not make the master toggle say Show all.
    readonly property int hiddenDetectedCount: {
        let count = 0;

        for (let i = 0; i < root.detectedSensors.length; i++) {
            if (root.sensorIsHidden(root.detectedSensors[i].key, root.detectedSensors[i].sensorName)) {
                count += 1;
            }
        }

        return count;
    }

    // Key of the sensor whose name field is open, or "".
    property string renamingSensor: ""

    function startSensorRename(key) {
        root.renamingSensor = String(key);
    }

    function setSensorName(key, name, rawName) {
        if (!root.hostWidget) {
            return;
        }

        const next = {};

        for (const saved in root.sensorNames) {
            next[saved] = root.sensorNames[saved];
        }

        const value = String(name || "").trim().replace(/[\u0000-\u001F\u007F]/g, " ").slice(0, 30);
        const wanted = String(rawName === undefined || rawName === null ? "" : rawName);

        // Drop a stale path key that carried the same driver label, so an
        // empty field really restores the default after a hwmon renumber.
        if (wanted !== "") {
            for (const saved in next) {
                const separator = String(saved).indexOf("|");

                if (String(saved) !== String(key) && separator >= 0 && String(saved).slice(separator + 1) === wanted) {
                    delete next[saved];
                }
            }
        }

        if (value === "") {
            delete next[String(key)];
        } else {
            next[String(key)] = value;
        }

        root.renamingSensor = "";
        root.hostWidget.updateSetting("sensorNames", next);
    }

    function setAllSensorsVisible(visible) {
        if (!root.hostWidget) {
            return;
        }

        root.renamingSensor = "";

        if (!visible) {
            root.hostWidget.updateSetting("hiddenSensors", root.detectedSensors.map(function (row) {
                return row.key;
            }));
            return;
        }

        root.hostWidget.updateSetting("hiddenSensors", []);
    }

    function setSensorVisible(key, visible, name) {
        if (!root.hostWidget) {
            return;
        }

        let next = root.hiddenSensors.slice();
        const wantedKey = String(key);
        const wantedName = name === undefined || name === null ? "" : String(name);

        if (visible) {
            // Unhiding works on the label too: every entry carrying it goes,
            // otherwise a sibling path would keep the whole label hidden.
            next = next.filter(function (entry) {
                const saved = String(entry);

                if (saved === wantedKey) {
                    return false;
                }

                const separator = saved.indexOf("|");

                return !(separator >= 0 && saved.slice(separator + 1) === wantedName);
            });
        } else if (next.indexOf(wantedKey) < 0) {
            // Keep the list from growing with dead paths: the label hides
            // them anyway, so drop the entries of the same label whose path
            // no longer exists (an old codec, a renumbered hwmon) and keep the
            // one that is on screen.
            if (wantedName !== "") {
                next = next.filter(function (entry) {
                    const saved = String(entry);

                    if (saved === wantedKey) {
                        return true;
                    }

                    const separator = saved.indexOf("|");

                    return !(separator >= 0 && saved.slice(separator + 1) === wantedName && !root.sensorKeyKnown(saved));
                });
            }

            next.push(wantedKey);

            if (root.renamingSensor === wantedKey) {
                root.renamingSensor = "";
            }
        }

        root.hostWidget.updateSetting("hiddenSensors", next);
    }

    // The panel lists sensors even when the Temperature module is off: while it
    // is open it counts as a temperature user, so the scan keeps running.
    function syncTemperatureUser() {
        Yassm.SystemMetrics.setTemperatureUser(root, root.visible === true);
    }

    // The Mounts checklist must be able to list local and network mounts even
    // when the bar itself is not hovering DISK. The panel is a legitimate
    // consumer while its Mounts subsection is open.
    function syncMountUsers() {
        const on = root.visible === true && root.openSection === "data" && root.openSubsection === "mounts";

        Yassm.SystemMetrics.setDiskUser(root, on);
        Yassm.SystemMetrics.setNetworkMountUser(root, on);
    }

    onVisibleChanged: {
        root.syncTemperatureUser();
        root.syncMountUsers();
    }
    onOpenSectionChanged: root.syncMountUsers()
    onOpenSubsectionChanged: root.syncMountUsers()
    Component.onDestruction: {
        Yassm.SystemMetrics.setTemperatureUser(root, false);
        Yassm.SystemMetrics.setDiskUser(root, false);
        Yassm.SystemMetrics.setNetworkMountUser(root, false);
    }

    // Left-click targets: one row per module.
    readonly property var clickModules: [
        {
            key: "cpu",
            icon: 0xF4BC,
            label: Yassm.I18n.t("module.cpu")
        },
        {
            key: "load",
            icon: 0xF0F86,
            label: Yassm.I18n.t("module.load")
        },
        {
            key: "gpu",
            icon: 0xF08AE,
            label: Yassm.I18n.t("module.gpu")
        },
        {
            key: "memory",
            icon: 0xEFC5,
            label: Yassm.I18n.t("module.memory")
        },
        {
            key: "swap",
            icon: 0xF04E2,
            label: Yassm.I18n.t("module.swap")
        },
        {
            key: "disk",
            icon: 0xF02CA,
            label: Yassm.I18n.t("module.disk")
        },
        {
            key: "net",
            icon: 0xF01DA,
            label: Yassm.I18n.t("module.net")
        },
        {
            key: "temp",
            icon: 0xF050F,
            label: Yassm.I18n.t("module.temp")
        },
        {
            key: "power",
            icon: 0xF0079,
            label: Yassm.I18n.t("module.power")
        },
        {
            key: "uptime",
            icon: 0xF017,
            label: Yassm.I18n.t("module.uptime")
        },
        {
            // The packages segment has a click target of its own ("Nothing" by
            // default), so it belongs in this list; the Clicks rows only keep
            // the modules actually shown on the bar.
            key: "packages",
            icon: 0xF03D3,
            label: Yassm.I18n.t("module.packages")
        },
        {
            key: "alerts",
            icon: 0xF071,
            label: Yassm.I18n.t("module.alerts")
        }
    ]

    readonly property var clickPresets: [
        {
            value: "preset:monitor",
            label: Yassm.I18n.t("click.monitor")
        },
        {
            value: "preset:files",
            label: Yassm.I18n.t("click.files")
        },
        {
            value: "preset:speedtest",
            label: Yassm.I18n.t("click.speedtest")
        },
        {
            value: "preset:power",
            label: Yassm.I18n.t("click.power")
        },
        {
            value: "preset:sensors",
            label: Yassm.I18n.t("click.sensors")
        },
        {
            value: "preset:alerts",
            label: Yassm.I18n.t("click.alerts")
        },
        {
            value: "preset:desktopWidgets",
            label: Yassm.I18n.t("click.desktop_widgets")
        }
    ]

    // "Nothing" first, then the presets, the custom command and the apps.
    readonly property var clickOptions: [
        {
            value: "none",
            label: Yassm.I18n.t("click.none")
        }
    ].concat(root.clickPresets).concat([
        {
            value: "custom",
            label: Yassm.I18n.t("click.custom")
        },
        {
            value: "custom_interactive",
            label: Yassm.I18n.t("click.custom_interactive")
        }
    ]).concat(root.hostWidget ? root.hostWidget.clickAppChoices : [])

    function copyMap(source) {
        const out = {};

        if (source && typeof source === "object") {
            for (const key in source) {
                out[key] = source[key];
            }
        }

        return out;
    }

    function clickTarget(key) {
        return root.hostWidget ? root.hostWidget.clickTarget(key) : "preset:monitor";
    }

    function clickOptionsFor(key) {
        const target = root.clickTarget(key);
        const options = root.clickOptions;

        if (target.startsWith("app:") && !options.some(function (option) { return option.value === target; })) {
            // The app disappeared after the target was selected. Keep the
            // current value selectable instead of silently pressing Enter
            // selects the first item.
            return options.concat([{ value: target, label: target.slice(4) }]);
        }

        return options;
    }

    function setClickTarget(key, value) {
        if (!root.hostWidget) {
            return;
        }

        const next = {};

        for (const key in root.hostWidget.clickApps) {
            next[key] = root.hostWidget.clickApps[key];
        }
        next[key] = value;
        root.hostWidget.updateSetting("clickApps", next);
    }

    function loadClickApps() {
        if (root.hostWidget) {
            root.hostWidget.loadClickApps();
        }
    }

    function orderKey(settingKey) {
        return settingKey.startsWith("show") ? settingKey.charAt(4).toLowerCase() + settingKey.slice(5) : settingKey;
    }

    readonly property var orderedModules: {
        const meta = {};
        const entries = root.moduleSettings.concat(root.barOnlyModuleSettings);

        for (let i = 0; i < entries.length; i++) {
            const entry = entries[i];
            meta[root.orderKey(entry.key)] = entry;
        }

        const order = root.hostWidget ? root.hostWidget.moduleOrder : [];
        const modules = [];

        for (let i = 0; i < order.length; i++) {
            const entry = meta[order[i]];

            if (entry) {
                modules.push(entry);
            }
        }

        return modules;
    }

    // The desktop widgets follow their own order.
    readonly property var desktopOrderedModules: {
        const meta = {};

        for (let i = 0; i < root.moduleSettings.length; i++) {
            const entry = root.moduleSettings[i];
            meta[root.orderKey(entry.key)] = entry;
        }

        const order = root.hostWidget ? root.hostWidget.desktopOrder : [];
        const modules = [];

        for (let i = 0; i < order.length; i++) {
            const entry = meta[order[i]];

            if (entry) {
                modules.push(entry);
            }
        }

        return modules;
    }

    readonly property var desktopWidgetsSettings: root.hostWidget ? (root.hostWidget.desktopWidgets || ({})) : ({})

    readonly property var desktopWidgetRows: {
        const widgets = root.desktopWidgetsSettings;
        const collected = root.hostWidget && root.hostWidget.dataModules ? root.hostWidget.dataModules : ({});
        const rows = [];

        for (let i = 0; i < root.desktopOrderedModules.length; i++) {
            const entry = root.desktopOrderedModules[i];
            const key = root.orderKey(entry.key);

            if (widgets[key] && root.hostWidget) {
                rows.push({
                    module: key,
                    label: entry.label,
                    icon: entry.icon,
                    corner: String(widgets[key].corner || "top-right"),
                    collected: collected[key] !== false
                });
            }
        }

        return rows;
    }

    readonly property var desktopAddOptions: {
        const widgets = root.desktopWidgetsSettings;
        const collected = root.hostWidget && root.hostWidget.dataModules ? root.hostWidget.dataModules : ({});
        const options = [
            {
                value: "",
                label: Yassm.I18n.t("settings.desktop_add")
            }
        ];

        for (let i = 0; i < root.desktopOrderedModules.length; i++) {
            const entry = root.desktopOrderedModules[i];
            const key = root.orderKey(entry.key);

            if (!widgets[key] && root.hostWidget && collected[key] !== false) {
                options.push({
                    value: key,
                    label: entry.label
                });
            }
        }

        return options;
    }

    function setDesktopWidgets(next) {
        if (root.hostWidget) {
            root.hostWidget.updateSetting("desktopWidgets", next);
        }
    }

    function addDesktopWidget(module) {
        if (!root.hostWidget || module === "") {
            return;
        }

        const next = {};

        for (const key in root.desktopWidgetsSettings) {
            next[key] = root.desktopWidgetsSettings[key];
        }

        next[module] = {
            corner: "top-right"
        };
        root.setDesktopWidgets(next);

        // A new widget goes last, not wherever desktopOrder already held it.
        const order = root.hostWidget.desktopOrder.slice();
        const at = order.indexOf(module);

        if (at >= 0) {
            order.splice(at, 1);
        }

        order.push(module);
        root.hostWidget.updateSetting("desktopOrder", order);
    }

    function removeDesktopWidget(module) {
        if (!root.hostWidget) {
            return;
        }

        const next = root.copyMap(root.desktopWidgetsSettings);

        delete next[module];
        root.setDesktopWidgets(next);
    }

    function setDesktopCorner(module, corner) {
        if (!root.hostWidget) {
            return;
        }

        const next = root.copyMap(root.desktopWidgetsSettings);

        const entry = root.copyMap(next[module]);

        entry.corner = corner;
        next[module] = entry;
        root.setDesktopWidgets(next);
    }

    // The bar shows a chosen subset, on the same model as the desktop: drag to
    // order, cross to remove, + to add.
    // Every mount the sampler sees; "/" is always listed and forced. Cached
    // so a slow-tick refresh does not recreate every row while the user is
    // interacting with the checklist.
    property var mountOptions: []
    property string mountOptionsKey: ""

    function syncMountOptions() {
        const local = Yassm.SystemMetrics.mounts || [];
        const network = Yassm.SystemMetrics.networkMounts || [];
        const seen = Object.create(null);
        const rows = [];
        const all = local.concat(network);

        for (let i = 0; i < all.length; i++) {
            const target = String(all[i].target || "");

            if (target === "" || seen[target]) {
                continue;
            }

            seen[target] = true;
            rows.push({ target: target });
        }

        rows.sort(function (left, right) {
            return left.target < right.target ? -1 : (left.target > right.target ? 1 : 0);
        });

        const signature = JSON.stringify(rows.map(function (row) { return row.target; }));

        if (signature !== root.mountOptionsKey) {
            root.mountOptionsKey = signature;
            root.mountOptions = rows;
        }
    }

    Connections {
        target: Yassm.SystemMetrics

        function onMountsChanged() { root.syncMountOptions() }
        function onNetworkMountsChanged() { root.syncMountOptions() }
    }

    readonly property var barWidgetRows: {
        const collected = root.hostWidget && root.hostWidget.dataModules ? root.hostWidget.dataModules : ({});
        const rows = [];

        for (let i = 0; i < root.orderedModules.length; i++) {
            const entry = root.orderedModules[i];
            const key = root.orderKey(entry.key);

            if (root.hostWidget && collected[key] !== false && root.hostWidget.setting(entry.key, entry.defaultValue !== false)) {
                rows.push({
                    module: key,
                    label: entry.label,
                    icon: entry.icon
                });
            }
        }

        return rows;
    }

    // The address mask only matters while the surface has a NET bubble. The
    // stored value stays when the bubble leaves, ready for its return.
    readonly property bool barNetBubble: root.barWidgetRows.some(function (row) {
        return row.module === "net";
    })
    // The icon/value gap only means something while at least one bar widget
    // shows both an icon and a value.
    readonly property bool barIconGapApplicable: {
        if (!root.hostWidget) {
            return false;
        }

        for (let i = 0; i < root.barWidgetRows.length; i++) {
            const module = root.barWidgetRows[i].module;

            if (root.hostWidget.barIconFor(module) && root.hostWidget.barValueFor(module)
                && root.hostWidget.barHasValue(module)) {
                return true;
            }
        }

        return false;
    }
    readonly property bool desktopNetBubble: root.desktopWidgetRows.some(function (row) {
        return row.module === "net" && row.collected !== false;
    })

    readonly property var barAddOptions: {
        const collected = root.hostWidget && root.hostWidget.dataModules ? root.hostWidget.dataModules : ({});
        const options = [
            {
                value: "",
                label: ""
            }
        ];

        for (let i = 0; i < root.orderedModules.length; i++) {
            const entry = root.orderedModules[i];
            const key = root.orderKey(entry.key);

            if (root.hostWidget && collected[key] !== false && !root.hostWidget.setting(entry.key, entry.defaultValue !== false)) {
                options.push({
                    value: key,
                    label: entry.addLabel || entry.label
                });
            }
        }

        return options;
    }

    function barModuleEntry(module) {
        for (let i = 0; i < root.orderedModules.length; i++) {
            if (root.orderKey(root.orderedModules[i].key) === module) {
                return root.orderedModules[i];
            }
        }

        return null;
    }

    function addBarWidget(module) {
        const entry = root.barModuleEntry(module);

        if (!entry) {
            return;
        }

        // Freeze the desktop order before moduleOrder moves, then add the
        // widget at the end of the bar order.
        root.hostWidget.updateSetting("desktopOrder", root.hostWidget.desktopOrder.slice());
        root.hostWidget.updateSetting(entry.key, true);

        const order = root.hostWidget.moduleOrder.slice();
        const at = order.indexOf(module);

        if (at >= 0) {
            order.splice(at, 1);
        }

        order.push(module);
        root.hostWidget.updateSetting("moduleOrder", order);
    }

    function addAllBarWidgets() {
        if (!root.hostWidget) {
            return;
        }

        const missing = root.barAddOptions.slice(1);

        if (missing.length === 0) {
            return;
        }

        // Freeze the desktop order before moduleOrder moves, then append every
        // missing module after the current bar order.
        root.hostWidget.updateSetting("desktopOrder", root.hostWidget.desktopOrder.slice());
        const order = root.hostWidget.moduleOrder.slice();

        for (let i = 0; i < missing.length; i++) {
            const module = missing[i].value;
            const entry = root.barModuleEntry(module);

            if (!entry) {
                continue;
            }

            root.hostWidget.updateSetting(entry.key, true);

            const at = order.indexOf(module);

            if (at >= 0) {
                order.splice(at, 1);
            }

            order.push(module);
        }

        root.hostWidget.updateSetting("moduleOrder", order);
    }

    function removeBarWidget(module) {
        if (!root.hostWidget) {
            return;
        }

        if (root.barWidgetRows.length <= 1) {
            root.moduleHint = Yassm.I18n.t("settings.keep_one_module");
            moduleHintTimer.restart();
            return;
        }

        const entry = root.barModuleEntry(module);

        if (entry) {
            root.hostWidget.updateSetting(entry.key, false);
        }
    }

    function moveBarModule(from, to) {
        if (!root.hostWidget || from === to) {
            return;
        }

        const shown = root.barWidgetRows.map(function (row) {
            return row.module;
        });

        if (from < 0 || from >= shown.length || to < 0 || to >= shown.length) {
            return;
        }

        // Freeze the desktop order before the bar order changes, so the two
        // lists stay independent even for a config that never reordered the
        // desktop widgets.
        root.hostWidget.updateSetting("desktopOrder", root.hostWidget.desktopOrder.slice());

        const moved = shown.splice(from, 1)[0];

        shown.splice(to, 0, moved);

        const order = root.hostWidget.moduleOrder.slice();
        let next = 0;

        for (let i = 0; i < order.length; i++) {
            if (shown.indexOf(order[i]) >= 0) {
                order[i] = shown[next];
                next += 1;
            }
        }

        for (let i = next; i < shown.length; i++) {
            order.push(shown[i]);
        }

        root.hostWidget.updateSetting("moduleOrder", order);
    }

    function desktopScreenOptionsFor(current) {
        const options = root.desktopScreenOptions;
        const value = String(current || "");

        if (value !== "" && !options.some(function (option) { return option.value === value; })) {
            return options.concat([{ value: value, label: value + " (?)" }]);
        }

        return options;
    }

    readonly property var desktopScreenOptions: {
        const options = [
            {
                value: "",
                label: Yassm.I18n.t("settings.desktop_default_screen")
            }
        ];

        for (let i = 0; i < Quickshell.screens.length; i++) {
            const name = String(Quickshell.screens[i].name);

            options.push({
                value: name,
                label: name
            });
        }

        return options;
    }

    readonly property var desktopCornerOptions: [
        {
            value: "top-left",
            label: Yassm.I18n.t("settings.desktop_top_left")
        },
        {
            value: "top-center",
            label: Yassm.I18n.t("settings.desktop_top_center")
        },
        {
            value: "top-right",
            label: Yassm.I18n.t("settings.desktop_top_right")
        },
        {
            value: "bottom-left",
            label: Yassm.I18n.t("settings.desktop_bottom_left")
        },
        {
            value: "bottom-center",
            label: Yassm.I18n.t("settings.desktop_bottom_center")
        },
        {
            value: "bottom-right",
            label: Yassm.I18n.t("settings.desktop_bottom_right")
        }
    ]

    readonly property var desktopMiddleCornerOptions: [
        {
            value: "middle-left",
            label: Yassm.I18n.t("settings.desktop_middle_left")
        },
        {
            value: "middle-right",
            label: Yassm.I18n.t("settings.desktop_middle_right")
        }
    ]

    function desktopCornerOption(value) {
        const all = root.desktopCornerOptions.concat(root.desktopMiddleCornerOptions);

        for (let i = 0; i < all.length; i++) {
            if (all[i].value === value) {
                return all[i];
            }
        }

        return null;
    }

    // A row is offered the left, the right and the two mid-height corners; a
    // column keeps the top, centre and bottom corners. A module already
    // placed on a corner the other mode does not offer keeps its label, so
    // switching direction never empties the dropdown or loses the placement.
    function desktopCornerOptionsFor(horizontal, current) {
        const value = String(current || "");
        const order = horizontal
            ? ["top-left", "middle-left", "bottom-left", "top-right", "middle-right", "bottom-right"]
            : ["top-left", "bottom-left", "top-center", "bottom-center", "top-right", "bottom-right"];
        const options = order.map(function (corner) {
            return root.desktopCornerOption(corner);
        });

        if (value !== "" && order.indexOf(value) < 0) {
            const kept = root.desktopCornerOption(value);

            options.push(kept || { value: value, label: value });
        }

        return options;
    }

    // Every workspace, or a chosen set. The numbers are the slots the bar
    // shows, ten per monitor: Hyprland gives the second workspace of a block
    // starting at 11 the id 12, while the bar and the user read "2". Storing
    // the raw id here hid the stacks on the very workspace the user chose.
    readonly property var desktopWorkspaceOptions: {
        const options = [
            {
                value: "all",
                label: Yassm.I18n.t("settings.desktop_workspace_all")
            }
        ];

        for (let i = 1; i <= 10; i++) {
            options.push({
                // The bar reads the tenth slot as "0", like a keyboard row.
                value: String(i),
                label: i === 10 ? "0" : String(i)
            });
        }

        return options;
    }

    readonly property var desktopDirectionOptions: [
        {
            value: "vertical",
            label: Yassm.I18n.t("settings.desktop_vertical")
        },
        {
            value: "horizontal",
            label: Yassm.I18n.t("settings.desktop_horizontal")
        }
    ]

    function moveDesktopModule(from, to) {
        if (!root.hostWidget || from === to) {
            return;
        }

        const widgets = root.desktopWidgetsSettings;
        const shown = root.desktopWidgetRows.map(function (row) {
            return row.module;
        });

        if (from < 0 || from >= shown.length || to < 0 || to >= shown.length) {
            return;
        }

        const moved = shown.splice(from, 1)[0];

        shown.splice(to, 0, moved);

        // Keep the modules that are not on the desktop where they are, and
        // place the shown ones in their new order.
        const order = root.hostWidget.desktopOrder.slice();
        let next = 0;

        for (let i = 0; i < order.length; i++) {
            // Only move modules that are actually shown: a widget whose Data
            // source is unchecked keeps its slot and must not consume a
            // visible entry (that wrote undefined into desktopOrder).
            if (shown.indexOf(order[i]) >= 0) {
                order[i] = shown[next];
                next += 1;
            }
        }

        for (let i = next; i < shown.length; i++) {
            order.push(shown[i]);
        }

        root.hostWidget.updateSetting("desktopOrder", order);
    }

    visible: false
    color: "transparent"

    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    MouseArea {
        anchors.fill: parent

        onPressed: {
            if (root.hostWidget) {
                root.hostWidget.close();
            }
        }
    }

    BorderSurface {
        id: settingsPanel

        width: root.panelWidth
        height: root.panelHeight
        radius: Style.cornerRadius
        color: Commons.Color.popups.background
        borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.popups.border, Style.normalBorderWidth)
        palette.windowText: Commons.Color.popups.text
        antialiasing: true
        smooth: true

        readonly property real baseY: root.barPosition === "bottom" ? Math.max(root.panelMargin, root.height - root.panelHeight - root.panelMargin) : (root.barPosition === "left" || root.barPosition === "right") ? Math.max(root.panelMargin, Math.round((root.height - root.panelHeight) / 2)) : 0
        x: Math.max(root.panelEdge, Math.min(root.panelX + root.panelOffsetX, root.width - width - root.panelEdge))
        // The top panel sits below the bar: the grip and the top border must
        // stay clickable and visible.
        y: Math.max(root.panelTopEdge, Math.min(settingsPanel.baseY + root.panelOffsetY, root.height - height - Style.space(8)))

        MouseArea {
            anchors.fill: parent

            onPressed: {
                // Consume clicks inside the panel.
            }
        }

        // A focused dropdown/field consumes Escape before the sibling
        // PanelKeyCatcher sees it; keep the close shortcut on the card itself.
        Keys.onEscapePressed: function (event) {
            if (root.fileDialogOpen) {
                root.fileDialogOpen = false;
            } else if (root.dialogOpen) {
                root.dismissDialog(false);
            } else if (root.hostWidget) {
                root.hostWidget.close();
            }

            event.accepted = true;
        }

        Shortcut {
            sequence: "Escape"
            // While a text field is being edited, Escape belongs to the field
            // (it cancels the rename/command edit).
            enabled: !root.commandEditing
            onActivated: {
                if (root.fileDialogOpen) {
                    root.fileDialogOpen = false;
                } else if (root.dialogOpen) {
                    root.dismissDialog(false);
                } else if (root.hostWidget) {
                    root.hostWidget.close();
                }
            }
        }

        // Header strip: the gear and the file buttons live here, on the panel
        // surface, so scrolled content never passes under them.
        Rectangle {
            id: panelHeader

            anchors.top: parent.top
            anchors.topMargin: 1
            anchors.left: parent.left
            anchors.leftMargin: 1
            anchors.right: parent.right
            anchors.rightMargin: 1
            height: root.panelHeaderHeight - 1
            radius: Math.max(0, settingsPanel.radius - 1)
            color: Commons.Color.popups.background
            z: 1

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.05)
                z: 2
            }

            // The repository banner spans the header, cropped to the compact
            // strip. The multi-effect mask follows the card's rounded corners,
            // so the square raster never bleeds outside the top edge.
            Image {
                id: settingsBanner

                anchors.fill: parent
                source: "docs/media/banner.png"
                // Keep the logo, the wordmark and the subtitle; drop the
                // tagline and its gradient rule below them.
                sourceClipRect: Qt.rect(0, 60, 1600, 180)
                fillMode: Image.PreserveAspectCrop
                opacity: 0.5
                smooth: true
                layer.enabled: true
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: headerMask
                }
            }

            Rectangle {
                id: headerMask

                anchors.fill: parent
                radius: Math.max(0, settingsPanel.radius - 1)
                visible: false
                layer.enabled: true
                color: "white"
            }
        }

        // A small grip and a wide invisible handle at the top edge: drag the
        // card anywhere on the screen. Session-only, reset when it reopens.
        Item {
            id: panelDragHandle

            anchors.top: parent.top
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.max(Style.space(120), Math.round(parent.width * 0.5))
            height: Style.space(18)
            z: 5

            property real baseOffsetX: 0
            property real baseOffsetY: 0

            Rectangle {
                width: Style.space(36)
                height: Style.space(3)
                radius: height / 2
                anchors.top: parent.top
                anchors.topMargin: Style.space(3)
                anchors.horizontalCenter: parent.horizontalCenter
                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.28)
            }

            DragHandler {
                id: panelDragHandler

                target: null
                cursorShape: active ? Qt.ClosedHandCursor : Qt.OpenHandCursor

                onActiveChanged: {
                    if (active) {
                        panelDragHandle.baseOffsetX = root.panelOffsetX;
                        panelDragHandle.baseOffsetY = root.panelOffsetY;
                    }
                }

                onTranslationChanged: {
                    if (!active) {
                        return;
                    }

                    const wantedX = Math.max(root.panelEdge, Math.min(root.panelX + panelDragHandle.baseOffsetX + translation.x, root.width - settingsPanel.width - root.panelEdge));
                    const wantedY = Math.max(root.panelTopEdge, Math.min(settingsPanel.baseY + panelDragHandle.baseOffsetY + translation.y, root.height - settingsPanel.height - Style.space(8)));

                    root.panelOffsetX = wantedX - root.panelX;
                    root.panelOffsetY = wantedY - settingsPanel.baseY;
                }
            }
        }

        Text {
            id: gearIcon

            text: String.fromCodePoint(0xF0493)
            color: root.headerInk
            font.family: Style.font.family
            font.pixelSize: Style.font.title
            x: settingsPanel.width - width - root.panelPadding
            y: Math.round((root.panelHeaderHeight - 1 - height) / 2)
            z: 2

            // Keep the MODULES hint from firing under the icon and give the
            // gear its own tooltip, right below it.
            MouseArea {
                id: gearArea

                anchors.fill: parent
                anchors.margins: -Style.space(4)
                hoverEnabled: true
            }

            YassmToolTip {
                parent: settingsPanel
                visible: gearArea.containsMouse
                text: root.pluginVersion !== "" ? Yassm.I18n.t("settings.gear") + " · " + root.pluginVersion : Yassm.I18n.t("settings.gear")
                x: settingsPanel.width - width - root.panelPadding
                y: gearIcon.y + gearIcon.height + Style.space(4)
            }
        }

        Row {
            id: settingsFileButtons

            x: gearIcon.x - implicitWidth - Style.space(6)
            y: gearIcon.y + Math.round((gearIcon.height - implicitHeight) / 2)
            spacing: Style.space(2)
            z: 3

            PanelActionButton {
                iconText: "\uF093"
                tooltipText: Yassm.I18n.t("settings.export")
                foreground: root.headerInk
                hoverColor: Commons.Color.accent
                onClicked: root.openFilePicker("export")
            }

            PanelActionButton {
                iconText: "\uF019"
                tooltipText: Yassm.I18n.t("settings.import")
                foreground: root.headerInk
                hoverColor: Commons.Color.accent
                onClicked: root.openFilePicker("import")
            }

            PanelActionButton {
                iconText: "\uF021"
                tooltipText: Yassm.I18n.t("settings.reset_all")
                foreground: root.headerInk
                hoverColor: Commons.Color.accent
                onClicked: {
                    root.askQuestion(Yassm.I18n.t("settings.reset_all_title"), Yassm.I18n.t("settings.reset_all_confirm"), function () {
                        if (root.hostWidget) {
                            root.hostWidget.resetAllSettings();
                            root.hostWidget.reloadSettingsPanel(Yassm.I18n.t("settings.reset_all_done"));
                        } else {
                            root.notify(Yassm.I18n.t("settings.reset_all_done"));
                        }
                    });
                }
            }
        }

        Flickable {
            id: settingsFlick

            anchors.fill: parent
            anchors.margins: root.panelPadding
            anchors.topMargin: root.panelHeaderHeight
            clip: true
            contentWidth: width
            contentHeight: settingsColumn.implicitHeight
            boundsBehavior: Flickable.StopAtBounds

            onContentHeightChanged: root.clampScroll()
            onHeightChanged: root.clampScroll()

            ColumnLayout {
                id: settingsColumn

                width: settingsFlick.width - root.scrollGutter
                spacing: Style.space(4)

                Rectangle {
                    id: depsWarning

                    readonly property bool hasRequired: root.missingRequired.length > 0

                    Layout.fillWidth: true
                    Layout.preferredHeight: depsWarning.hasRequired ? Style.space(34) : Style.space(22)
                    visible: root.missingDeps.length > 0
                    radius: depsWarning.hasRequired ? Style.space(4) : 0
                    // Only a missing required tool is a warning: an optional
                    // one stays a quiet, unframed note above the list.
                    color: depsWarning.hasRequired ? Qt.rgba(Yassm.ThemePalette.red.r, Yassm.ThemePalette.red.g, Yassm.ThemePalette.red.b, 0.16) : "transparent"
                    border.width: depsWarning.hasRequired ? 1 : 0
                    border.color: depsWarning.hasRequired ? Qt.rgba(Yassm.ThemePalette.red.r, Yassm.ThemePalette.red.g, Yassm.ThemePalette.red.b, 0.55) : "transparent"
                    opacity: depsWarning.hasRequired ? 1 : 0.62

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: depsWarning.hasRequired ? Style.space(8) : Style.space(2)
                        anchors.rightMargin: Style.space(8)
                        spacing: Style.space(6)

                        Text {
                            visible: depsWarning.hasRequired
                            text: "\uF071"
                            color: Yassm.ThemePalette.red
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                        }

                        Label {
                            Layout.fillWidth: true
                            text: depsWarning.hasRequired ? Yassm.I18n.tf("settings.deps_required", [root.missingRequired.map(function (dep) {
                                    return dep.name;
                                }).join(", ")]) : Yassm.I18n.tf("settings.deps_optional", [root.missingOptional.map(function (dep) {
                                    return dep.name;
                                }).join(", ")])
                            elide: Text.ElideRight
                            wrapMode: Text.NoWrap
                            palette.windowText: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.bodySmall
                        }
                    }

                    HoverHandler {
                        id: depsHover
                    }

                    YassmToolTip {
                        visible: depsHover.hovered
                        text: root.depsTooltip()
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Style.space(2)
                    Layout.bottomMargin: Style.space(2)
                    spacing: Style.space(4)

                    Text {
                        id: modulesChevron

                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: Style.space(10)
                        text: String.fromCodePoint(root.openSection === "data" ? 0xF0140 : 0xF0142)
                        color: modulesChevronArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body

                        MouseArea {
                            id: modulesChevronArea

                            anchors.fill: parent
                            anchors.margins: -Style.space(4)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSection("data")
                        }
                    }

                    SettingsSectionHeader {
                        text: Yassm.I18n.t("settings.modules")
                        foreground: Commons.Color.popups.text
                        fontFamily: Style.font.family

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSection("data")
                        }

                        HoverHandler {
                            id: modulesHeaderHover
                        }

                        YassmToolTip {
                            visible: modulesHeaderHover.hovered
                            text: Yassm.I18n.t("settings.data_tip")
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }
                }
                GridLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: Style.space(18)
                    columns: 3
                    columnSpacing: Style.space(6)
                    rowSpacing: Style.space(4)
                    visible: root.openSection === "data" && root.hostWidget !== null

                    Repeater {
                        model: root.moduleSettings

                        BorderSurface {
                            id: dataCell

                            required property var modelData

                            readonly property string key: root.orderKey(dataCell.modelData.key)
                            readonly property bool isOn: root.hostWidget ? root.hostWidget.collects(dataCell.key) : false

                            Layout.fillWidth: true
                            Layout.preferredHeight: Style.space(30)
                            radius: Style.cornerRadius
                            color: dataHover.hovered ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06) : "transparent"

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: Style.space(6)
                                anchors.rightMargin: Style.space(6)
                                spacing: Style.space(6)

                                Rectangle {
                                    Layout.alignment: Qt.AlignVCenter
                                    Layout.preferredWidth: Style.space(13)
                                    Layout.preferredHeight: Style.space(13)
                                    radius: Style.space(3)
                                    color: dataCell.isOn ? Commons.Color.accent : "transparent"
                                    border.width: 1
                                    border.color: dataCell.isOn ? Commons.Color.accent : Qt.darker(Commons.Color.popups.text, 1.6)

                                    Text {
                                        anchors.centerIn: parent
                                        visible: dataCell.isOn
                                        text: "✓"
                                        color: Commons.Color.popups.background
                                        font.family: Style.font.family
                                        font.pixelSize: Style.font.bodySmall
                                    }
                                }

                                Label {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    text: dataCell.modelData.label
                                    elide: Text.ElideRight
                                    palette.windowText: Commons.Color.popups.text
                                    font.family: Style.font.family
                                    font.pixelSize: Style.font.bodySmall
                                }
                            }

                            HoverHandler {
                                id: dataHover
                            }

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor

                                onClicked: {
                                    if (root.hostWidget) {
                                        root.hostWidget.setCollect(dataCell.key, !dataCell.isOn);
                                    }
                                }
                            }
                        }
                    }
                }
                Label {
                    Layout.fillWidth: true
                    Layout.topMargin: Style.space(4)
                    visible: root.moduleHint !== "" && root.openSection === "data"
                    text: root.moduleHint
                    color: Commons.Color.accent
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                    wrapMode: Text.WordWrap
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.toggleRowHeight
                    spacing: Style.space(6)
                    visible: root.openSection === "data"

                    Item {
                        Layout.preferredWidth: Style.space(18)
                    }

                    HoverHandler {
                        id: wanLookupHover
                    }

                    YassmToolTip {
                        visible: wanLookupHover.hovered
                        text: Yassm.I18n.t("settings.wan_lookup_tip")
                    }

                    CompactToggle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.toggleRowHeight
                        label: Yassm.I18n.t("settings.wan_lookup")
                        fontFamily: Style.font.family
                        titleSize: Style.font.body
                        foreground: Commons.Color.popups.text
                        checked: root.hostWidget ? root.hostWidget.wanLookup : false

                        onClicked: {
                            if (root.hostWidget) {
                                root.hostWidget.updateSetting("wanLookup", !checked);
                            }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: root.toggleRowHeight
                    spacing: Style.space(6)
                    visible: root.openSection === "data"

                    Item {
                        Layout.preferredWidth: Style.space(18)
                    }

                    HoverHandler {
                        id: externalPingHover
                    }

                    YassmToolTip {
                        visible: externalPingHover.hovered
                        text: Yassm.I18n.t("settings.external_ping_tip")
                    }

                    CompactToggle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.toggleRowHeight
                        label: Yassm.I18n.t("settings.external_ping")
                        fontFamily: Style.font.family
                        titleSize: Style.font.body
                        foreground: Commons.Color.popups.text
                        checked: root.hostWidget ? root.hostWidget.externalPing : false

                        onClicked: {
                            if (root.hostWidget) {
                                root.hostWidget.updateSetting("externalPing", !checked);
                            }
                        }
                    }
                }
                RowLayout {
                    Layout.leftMargin: Style.space(18)
                    Layout.fillWidth: true
                    visible: root.openSection === "data"
                    Layout.topMargin: Style.space(10)
                    Layout.bottomMargin: Style.space(2)
                    spacing: Style.space(4)

                    Text {
                        id: sensorsChevron

                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: Style.space(10)
                        text: String.fromCodePoint(root.openSubsection === "sensors" ? 0xF0140 : 0xF0142)
                        color: sensorsChevronArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body

                        MouseArea {
                            id: sensorsChevronArea

                            anchors.fill: parent
                            anchors.margins: -Style.space(4)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSubsection("sensors")
                        }
                    }

                    PanelSectionHeader {
                        text: Yassm.I18n.t("settings.sensors")
                        foreground: Commons.Color.popups.text
                        fontFamily: Style.font.family

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSubsection("sensors")
                        }

                        HoverHandler {
                            id: sensorsHeaderHover
                        }

                        YassmToolTip {
                            visible: sensorsHeaderHover.hovered
                            text: Yassm.I18n.t("settings.sensors_tip")
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }
                }
                ColumnLayout {
                    objectName: "settingsSubmenu"
                    Layout.fillWidth: true
                    Layout.leftMargin: Style.space(18)
                    visible: root.openSection === "data" && root.openSubsection === "sensors"
                    spacing: Style.space(2)

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.toggleRowHeight
                        spacing: Style.space(6)

                        CompactToggle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.toggleRowHeight
                            // Master "Show all" toggle: stays labelled Show
                            // all; checked when every sensor is visible, off
                            // when any is hidden, clicking restores or hides
                            // the whole list.
                            label: Yassm.I18n.t("settings.sensors_all")
                            fontFamily: Style.font.family
                            titleSize: Style.font.body
                            foreground: Commons.Color.popups.text
                            checked: root.hiddenDetectedCount === 0

                            onClicked: root.setAllSensorsVisible(!checked)
                        }
                    }

                    Flow {
                        id: sensorsFlow

                        Layout.fillWidth: true
                        spacing: Style.space(8)

                        Repeater {
                            model: root.detectedSensors

                            ColumnLayout {
                                id: sensorRow

                                required property var modelData

                                // Two sensors per line: half the row, less the gap.
                                width: (sensorsFlow.width - sensorsFlow.spacing) / 2
                                spacing: Style.space(2)

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: root.toggleRowHeight
                                    spacing: Style.space(6)

                                    CompactToggle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: root.toggleRowHeight
                                        label: sensorRow.modelData.label
                                        fontFamily: Style.font.family
                                        titleSize: Style.font.body
                                        foreground: Commons.Color.popups.text
                                        checked: !root.sensorIsHidden(sensorRow.modelData.key, sensorRow.modelData.sensorName)

                                        onClicked: {
                                            root.setSensorVisible(sensorRow.modelData.key, !checked, sensorRow.modelData.sensorName);
                                        }
                                    }

                                    // Only a shown sensor can be renamed: a hidden
                                    // row has no tooltip entry to carry the name.
                                    // The pencil keeps its column even then, so every
                                    // sensor box has the same width whether it shows
                                    // the pencil or not.
                                    Text {
                                        id: renameIcon

                                        readonly property bool renamable: !root.sensorIsHidden(sensorRow.modelData.key, sensorRow.modelData.sensorName)

                                        Layout.preferredWidth: Style.space(16)
                                        Layout.alignment: Qt.AlignVCenter
                                        opacity: renamable ? 1 : 0
                                        enabled: renamable
                                        text: String.fromCodePoint(0xF03EB)
                                        color: renameArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                                        font.family: Style.font.family
                                        font.pixelSize: Style.font.body

                                        MouseArea {
                                            id: renameArea

                                            anchors.fill: parent
                                            anchors.margins: -Style.space(4)
                                            enabled: renameIcon.renamable
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor
                                            onClicked: root.startSensorRename(sensorRow.modelData.key)
                                        }

                                        YassmToolTip {
                                            visible: renameArea.containsMouse
                                            text: Yassm.I18n.t("settings.sensors_rename")
                                        }
                                    }
                                }

                                TextField {
                                    id: sensorNameField

                                    Layout.fillWidth: true
                                    Layout.leftMargin: Style.space(24)
                                    Layout.preferredHeight: Style.space(28)
                                    visible: root.renamingSensor === sensorRow.modelData.key
                                    opacity: activeFocus ? 1.0 : 0.45
                                    verticalPadding: Style.space(1)
                                    placeholderText: sensorRow.modelData.defaultLabel
                                    foreground: Commons.Color.popups.text
                                    accent: Commons.Color.accent
                                    font.family: Style.font.family

                                    onVisibleChanged: {
                                        if (!visible) {
                                            return;
                                        }

                                        text = root.sensorName(sensorRow.modelData.key, "", sensorRow.modelData.sensorName);
                                        Qt.callLater(function () {
                                            sensorNameField.forceActiveFocus();
                                        });
                                    }
                                    onActiveFocusChanged: {
                                        root.commandEditing = activeFocus;

                                        if (activeFocus) {
                                            root.revealItem(sensorNameField);
                                        }
                                    }
                                    // Enter and clicking away both commit; Esc
                                    // clears the key first, so editingFinished sees
                                    // no open field and leaves the name alone.
                                    onAccepted: sensorNameField.focus = false
                                    onEditingFinished: {
                                        if (root.renamingSensor === sensorRow.modelData.key) {
                                            root.setSensorName(sensorRow.modelData.key, sensorNameField.text, sensorRow.modelData.sensorName);
                                        }
                                    }
                                    Keys.onEscapePressed: function (event) {
                                        root.renamingSensor = "";
                                        sensorNameField.focus = false;
                                        event.accepted = true;
                                    }
                                }
                            }
                        }
                    }

                    Label {
                        Layout.fillWidth: true
                        Layout.leftMargin: Style.space(24)
                        Layout.preferredHeight: root.toggleRowHeight
                        visible: root.detectedSensors.length === 0
                        text: Yassm.I18n.t("settings.sensors_none")
                        verticalAlignment: Text.AlignVCenter
                        elide: Text.ElideRight
                        palette.windowText: Commons.Color.popups.text
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body
                        opacity: 0.6
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: Style.space(18)
                    Layout.topMargin: Style.space(10)
                    Layout.bottomMargin: Style.space(2)
                    visible: root.openSection === "data"
                    spacing: Style.space(4)

                    Text {
                        id: mountsChevron

                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: Style.space(10)
                        text: String.fromCodePoint(root.openSubsection === "mounts" ? 0xF0140 : 0xF0142)
                        color: mountsChevronArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body

                        MouseArea {
                            id: mountsChevronArea

                            anchors.fill: parent
                            anchors.margins: -Style.space(4)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSubsection("mounts")
                        }
                    }

                    PanelSectionHeader {
                        text: Yassm.I18n.t("settings.mounts")
                        foreground: Commons.Color.popups.text
                        fontFamily: Style.font.family

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSubsection("mounts")
                        }

                        HoverHandler {
                            id: mountsHeaderHover
                        }

                        YassmToolTip {
                            visible: mountsHeaderHover.hovered
                            text: Yassm.I18n.t("settings.mounts_tip")
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }
                }
                ColumnLayout {
                    objectName: "settingsSubmenu"
                    Layout.fillWidth: true
                    Layout.leftMargin: Style.space(18)
                    spacing: Style.space(2)
                    visible: root.openSection === "data" && root.openSubsection === "mounts"

                    Repeater {
                        model: root.mountOptions

                        RowLayout {
                            id: mountRow

                            required property var modelData

                            readonly property bool isOn: root.hostWidget ? root.hostWidget.mountVisible(mountRow.modelData.target) : mountRow.modelData.target === "/"
                            readonly property bool forced: mountRow.modelData.target === "/"

                            Layout.fillWidth: true
                            Layout.preferredHeight: root.toggleRowHeight
                            spacing: Style.space(8)

                            Rectangle {
                                Layout.alignment: Qt.AlignVCenter
                                Layout.preferredWidth: Style.space(13)
                                Layout.preferredHeight: Style.space(13)
                                radius: Style.space(3)
                                color: mountRow.isOn ? Commons.Color.accent : "transparent"
                                border.width: 1
                                border.color: mountRow.isOn ? Commons.Color.accent : Qt.darker(Commons.Color.popups.text, 1.6)

                                Text {
                                    anchors.centerIn: parent
                                    visible: mountRow.isOn
                                    text: "✓"
                                    color: Commons.Color.popups.background
                                    font.family: Style.font.family
                                    font.pixelSize: Style.font.bodySmall
                                }
                            }

                            Label {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                text: mountRow.modelData.target
                                elide: Text.ElideRight
                                palette.windowText: Commons.Color.popups.text
                                font.family: Style.font.family
                                font.pixelSize: Style.font.body
                            }

                            TapHandler {
                                enabled: !mountRow.forced

                                onTapped: {
                                    if (root.hostWidget) {
                                        root.hostWidget.setMount(mountRow.modelData.target, !mountRow.isOn);
                                    }
                                }
                            }

                            HoverHandler {
                                cursorShape: mountRow.forced ? Qt.ArrowCursor : Qt.PointingHandCursor
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.leftMargin: Style.space(18)
                    Layout.fillWidth: true
                    visible: root.openSection === "data"
                    Layout.topMargin: Style.space(10)
                    Layout.bottomMargin: Style.space(2)
                    spacing: Style.space(4)

                    Text {
                        id: timersChevron

                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: Style.space(10)
                        text: String.fromCodePoint(root.openSubsection === "timers" ? 0xF0140 : 0xF0142)
                        color: timersChevronArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body

                        MouseArea {
                            id: timersChevronArea

                            anchors.fill: parent
                            anchors.margins: -Style.space(4)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSubsection("timers")
                        }
                    }

                    PanelSectionHeader {
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSubsection("timers")
                        }
                        text: Yassm.I18n.t("settings.timers")
                        foreground: Commons.Color.popups.text
                        fontFamily: Style.font.family
                    }

                    Item {
                        Layout.fillWidth: true
                    }
                }
                ColumnLayout {
                    objectName: "settingsSubmenu"
                    Layout.fillWidth: true
                    Layout.leftMargin: Style.space(18)
                    spacing: Style.space(4)
                    visible: root.openSection === "data" && root.openSubsection === "timers"

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                            onWheel: function (event) {
                                root.scrollPanel(event.angleDelta.y);
                                event.accepted = true;
                            }
                        }

                        HoverHandler {
                            id: refreshHover
                        }

                        YassmToolTip {
                            visible: refreshHover.hovered
                            text: Yassm.I18n.t("settings.refresh_tip")
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.refresh")
                            palette.windowText: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                        }

                        EditableValue {
                            Layout.preferredWidth: Style.space(30)
                            Layout.alignment: Qt.AlignVCenter
                            slider: fastSlider
                            hostWidget: root.hostWidget
                            settingKey: "refreshInterval"
                            unit: " s"
                            foreground: Commons.Color.popups.text
                            fontFamily: Style.font.family
                            fontSize: Style.font.body
                        }

                        PanelSlider {
                            id: fastSlider

                            Layout.preferredWidth: Style.space(162)
                            Layout.alignment: Qt.AlignVCenter
                            bar: root.hostBar
                            minimum: 1
                            maximum: 5
                            step: 1
                            integer: true
                            value: root.hostWidget ? root.hostWidget.refreshInterval : 2

                            onReleased: function (value) {
                                if (root.hostWidget) {
                                    root.hostWidget.updateSetting("refreshInterval", Math.round(value));
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                            onWheel: function (event) {
                                root.scrollPanel(event.angleDelta.y);
                                event.accepted = true;
                            }
                        }

                        HoverHandler {
                            id: slowHover
                        }

                        YassmToolTip {
                            visible: slowHover.hovered
                            text: Yassm.I18n.t("settings.slow_tip")
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.slow")
                            palette.windowText: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                        }

                        EditableValue {
                            Layout.preferredWidth: Style.space(30)
                            Layout.alignment: Qt.AlignVCenter
                            slider: slowSlider
                            hostWidget: root.hostWidget
                            settingKey: "slowInterval"
                            unit: " s"
                            foreground: Commons.Color.popups.text
                            fontFamily: Style.font.family
                            fontSize: Style.font.body
                        }

                        PanelSlider {
                            id: slowSlider

                            Layout.preferredWidth: Style.space(162)
                            Layout.alignment: Qt.AlignVCenter
                            bar: root.hostBar
                            minimum: 5
                            maximum: 30
                            step: 1
                            integer: true
                            value: root.hostWidget ? root.hostWidget.slowInterval : 10

                            onReleased: function (value) {
                                if (root.hostWidget) {
                                    root.hostWidget.updateSetting("slowInterval", Math.round(value));
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                            onWheel: function (event) {
                                root.scrollPanel(event.angleDelta.y);
                                event.accepted = true;
                            }
                        }

                        HoverHandler {
                            id: historyWindowHover
                        }

                        YassmToolTip {
                            visible: historyWindowHover.hovered
                            text: Yassm.I18n.t("settings.history_window_tip")
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.history_window")
                            elide: Text.ElideRight
                            palette.windowText: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                        }

                        Dropdown {
                            Layout.preferredWidth: Style.space(200)
                            Layout.alignment: Qt.AlignVCenter
                            value: root.hostWidget ? String(root.hostWidget.historyWindow) : "5"
                            options: [
                                { value: "5", label: "5 min" },
                                { value: "10", label: "10 min" },
                                { value: "15", label: "15 min" }
                            ]
                            foreground: Commons.Color.popups.text
                            background: Commons.Color.popups.background
                            fontFamily: Style.font.family

                            onChanged: function (value) {
                                if (root.hostWidget && Number(value) !== root.hostWidget.historyWindow) {
                                    root.hostWidget.updateSetting("historyWindow", Number(value));
                                }
                            }
                        }
                    }
                }
                RowLayout {
                    Layout.leftMargin: Style.space(18)
                    Layout.fillWidth: true
                    visible: root.openSection === "data"
                    Layout.topMargin: Style.space(10)
                    Layout.bottomMargin: Style.space(2)
                    spacing: Style.space(4)

                    Text {
                        id: cpuAccountingChevron

                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: Style.space(10)
                        text: String.fromCodePoint(root.openSubsection === "cpuAccounting" ? 0xF0140 : 0xF0142)
                        color: cpuAccountingChevronArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body

                        MouseArea {
                            id: cpuAccountingChevronArea

                            anchors.fill: parent
                            anchors.margins: -Style.space(4)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSubsection("cpuAccounting")
                        }
                    }

                    PanelSectionHeader {
                        text: Yassm.I18n.t("settings.cpu_accounting")
                        foreground: Commons.Color.popups.text
                        fontFamily: Style.font.family

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSubsection("cpuAccounting")
                        }

                        HoverHandler {
                            id: cpuAccountingHeaderHover
                        }

                        YassmToolTip {
                            visible: cpuAccountingHeaderHover.hovered
                            text: Yassm.I18n.t("settings.cpu_accounting_tip")
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }
                }
                ColumnLayout {
                    objectName: "settingsSubmenu"
                    Layout.fillWidth: true
                    Layout.leftMargin: Style.space(18)
                    spacing: Style.space(4)
                    visible: root.openSection === "data" && root.openSubsection === "cpuAccounting"

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                            onWheel: function (event) {
                                root.scrollPanel(event.angleDelta.y);
                                event.accepted = true;
                            }
                        }

                        HoverHandler {
                            id: globalCpuAccountingHover
                        }

                        YassmToolTip {
                            visible: globalCpuAccountingHover.hovered
                            text: Yassm.I18n.t("settings.cpu_accounting_global_tip")
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.cpu_accounting_global")
                            elide: Text.ElideRight
                            palette.windowText: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                        }

                        Dropdown {
                            Layout.preferredWidth: Style.space(200)
                            Layout.alignment: Qt.AlignVCenter
                            value: root.hostWidget ? root.hostWidget.globalCpuAccounting : "machine"
                            options: [
                                {
                                    value: "machine",
                                    label: Yassm.I18n.t("settings.cpu_accounting_machine")
                                },
                                {
                                    value: "core",
                                    label: Yassm.I18n.t("settings.cpu_accounting_core")
                                }
                            ]
                            foreground: Commons.Color.popups.text
                            background: Commons.Color.popups.background
                            fontFamily: Style.font.family

                            onChanged: function (value) {
                                if (root.hostWidget && value !== root.hostWidget.globalCpuAccounting) {
                                    root.hostWidget.updateSetting("globalCpuAccounting", value);
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                            onWheel: function (event) {
                                root.scrollPanel(event.angleDelta.y);
                                event.accepted = true;
                            }
                        }

                        HoverHandler {
                            id: processCpuAccountingHover
                        }

                        YassmToolTip {
                            visible: processCpuAccountingHover.hovered
                            text: Yassm.I18n.t("settings.cpu_accounting_process_tip")
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.cpu_accounting_process")
                            elide: Text.ElideRight
                            palette.windowText: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                        }

                        Dropdown {
                            Layout.preferredWidth: Style.space(200)
                            Layout.alignment: Qt.AlignVCenter
                            value: root.hostWidget ? root.hostWidget.processCpuAccounting : "core"
                            options: [
                                {
                                    value: "machine",
                                    label: Yassm.I18n.t("settings.cpu_accounting_machine")
                                },
                                {
                                    value: "core",
                                    label: Yassm.I18n.t("settings.cpu_accounting_core")
                                }
                            ]
                            foreground: Commons.Color.popups.text
                            background: Commons.Color.popups.background
                            fontFamily: Style.font.family

                            onChanged: function (value) {
                                if (root.hostWidget && value !== root.hostWidget.processCpuAccounting) {
                                    root.hostWidget.updateSetting("processCpuAccounting", value);
                                }
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.leftMargin: Style.space(18)
                    Layout.fillWidth: true
                    visible: root.openSection === "data"
                    Layout.topMargin: Style.space(10)
                    Layout.bottomMargin: Style.space(2)
                    spacing: Style.space(4)

                    Text {
                        id: recorderChevron

                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: Style.space(10)
                        text: String.fromCodePoint(root.openSubsection === "recorder" ? 0xF0140 : 0xF0142)
                        color: recorderChevronArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body

                        MouseArea {
                            id: recorderChevronArea

                            anchors.fill: parent
                            anchors.margins: -Style.space(4)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSubsection("recorder")
                        }
                    }

                    PanelSectionHeader {
                        text: Yassm.I18n.t("settings.recording")
                        foreground: Commons.Color.popups.text
                        fontFamily: Style.font.family

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSubsection("recorder")
                        }

                        HoverHandler {
                            id: recorderHeaderHover
                        }

                        YassmToolTip {
                            visible: recorderHeaderHover.hovered
                            text: Yassm.I18n.t("settings.recording_tip")
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }
                }
                ColumnLayout {
                    objectName: "settingsSubmenu"
                    Layout.fillWidth: true
                    Layout.leftMargin: Style.space(18)
                    spacing: Style.space(4)
                    visible: root.openSection === "data" && root.openSubsection === "recorder"

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.toggleRowHeight
                        spacing: Style.space(6)

                        HoverHandler {
                            id: recordingEnabledHover
                        }

                        YassmToolTip {
                            visible: recordingEnabledHover.hovered
                            text: Yassm.I18n.t("settings.recording_enabled_tip")
                        }

                        CompactToggle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.toggleRowHeight
                            label: Yassm.I18n.t("settings.recording_enabled")
                            fontFamily: Style.font.family
                            titleSize: Style.font.body
                            foreground: Commons.Color.popups.text
                            checked: root.hostWidget ? root.hostWidget.recordingEnabled : false

                            onClicked: {
                                if (root.hostWidget) {
                                    root.hostWidget.updateSetting("recordingEnabled", !checked);
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                            onWheel: function (event) {
                                root.scrollPanel(event.angleDelta.y);
                                event.accepted = true;
                            }
                        }

                        HoverHandler {
                            id: recordingDaysHover
                        }

                        YassmToolTip {
                            visible: recordingDaysHover.hovered
                            text: Yassm.I18n.t("settings.recording_days_tip")
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.recording_days")
                            elide: Text.ElideRight
                            palette.windowText: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                        }

                        EditableValue {
                            Layout.preferredWidth: Style.space(30)
                            Layout.alignment: Qt.AlignVCenter
                            slider: recordingDaysSlider
                            hostWidget: root.hostWidget
                            settingKey: "recordingDays"
                            foreground: Commons.Color.popups.text
                            fontFamily: Style.font.family
                            fontSize: Style.font.body
                        }

                        PanelSlider {
                            id: recordingDaysSlider
                            Layout.preferredWidth: Style.space(162)
                            Layout.alignment: Qt.AlignVCenter
                            bar: root.hostBar
                            minimum: 1
                            maximum: 30
                            step: 1
                            integer: true
                            value: root.hostWidget ? root.hostWidget.recordingDays : 7

                            onReleased: function (value) {
                                if (root.hostWidget) {
                                    root.hostWidget.updateSetting("recordingDays", Math.round(value));
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                            onWheel: function (event) {
                                root.scrollPanel(event.angleDelta.y);
                                event.accepted = true;
                            }
                        }

                        HoverHandler {
                            id: recordingMaxHover
                        }

                        YassmToolTip {
                            visible: recordingMaxHover.hovered
                            text: Yassm.I18n.t("settings.recording_max_tip")
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.recording_max")
                            elide: Text.ElideRight
                            palette.windowText: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                        }

                        EditableValue {
                            Layout.preferredWidth: Style.space(38)
                            Layout.alignment: Qt.AlignVCenter
                            slider: recordingMaxSlider
                            hostWidget: root.hostWidget
                            settingKey: "recordingMaxMb"
                            unit: " MB"
                            foreground: Commons.Color.popups.text
                            fontFamily: Style.font.family
                            fontSize: Style.font.body
                        }

                        PanelSlider {
                            id: recordingMaxSlider
                            Layout.preferredWidth: Style.space(154)
                            Layout.alignment: Qt.AlignVCenter
                            bar: root.hostBar
                            minimum: 16
                            maximum: 2048
                            step: 16
                            integer: true
                            value: root.hostWidget ? root.hostWidget.recordingMaxMb : 256

                            onReleased: function (value) {
                                if (root.hostWidget) {
                                    root.hostWidget.updateSetting("recordingMaxMb", Math.round(value));
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.toggleRowHeight
                        spacing: Style.space(4)

                        CompactToggle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.toggleRowHeight
                            label: Yassm.I18n.t("title.cpu")
                            fontFamily: Style.font.family
                            titleSize: Style.font.body
                            foreground: Commons.Color.popups.text
                            checked: root.hostWidget ? root.hostWidget.recordingModuleOn("cpu") : true

                            onClicked: {
                                if (root.hostWidget) {
                                    root.hostWidget.setRecordingModule("cpu", !checked);
                                }
                            }
                        }

                        CompactToggle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.toggleRowHeight
                            label: Yassm.I18n.t("title.ram")
                            fontFamily: Style.font.family
                            titleSize: Style.font.body
                            foreground: Commons.Color.popups.text
                            checked: root.hostWidget ? root.hostWidget.recordingModuleOn("memory") : true

                            onClicked: {
                                if (root.hostWidget) {
                                    root.hostWidget.setRecordingModule("memory", !checked);
                                }
                            }
                        }

                        CompactToggle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.toggleRowHeight
                            label: Yassm.I18n.t("title.swap")
                            fontFamily: Style.font.family
                            titleSize: Style.font.body
                            foreground: Commons.Color.popups.text
                            checked: root.hostWidget ? root.hostWidget.recordingModuleOn("swap") : true

                            onClicked: {
                                if (root.hostWidget) {
                                    root.hostWidget.setRecordingModule("swap", !checked);
                                }
                            }
                        }

                        CompactToggle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.toggleRowHeight
                            label: Yassm.I18n.t("settings.recording_metric_temp")
                            fontFamily: Style.font.family
                            titleSize: Style.font.body
                            foreground: Commons.Color.popups.text
                            checked: root.hostWidget ? root.hostWidget.recordingModuleOn("temp") : true

                            onClicked: {
                                if (root.hostWidget) {
                                    root.hostWidget.setRecordingModule("temp", !checked);
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.toggleRowHeight
                        spacing: Style.space(4)

                        CompactToggle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.toggleRowHeight
                            label: Yassm.I18n.t("title.gpu")
                            fontFamily: Style.font.family
                            titleSize: Style.font.body
                            foreground: Commons.Color.popups.text
                            checked: root.hostWidget ? root.hostWidget.recordingModuleOn("gpu") : true

                            onClicked: {
                                if (root.hostWidget) {
                                    root.hostWidget.setRecordingModule("gpu", !checked);
                                }
                            }
                        }

                        CompactToggle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.toggleRowHeight
                            label: Yassm.I18n.t("title.net")
                            fontFamily: Style.font.family
                            titleSize: Style.font.body
                            foreground: Commons.Color.popups.text
                            checked: root.hostWidget ? root.hostWidget.recordingModuleOn("net") : true

                            onClicked: {
                                if (root.hostWidget) {
                                    root.hostWidget.setRecordingModule("net", !checked);
                                }
                            }
                        }

                        CompactToggle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.toggleRowHeight
                            label: Yassm.I18n.t("title.disk")
                            fontFamily: Style.font.family
                            titleSize: Style.font.body
                            foreground: Commons.Color.popups.text
                            checked: root.hostWidget ? root.hostWidget.recordingModuleOn("disk") : true

                            onClicked: {
                                if (root.hostWidget) {
                                    root.hostWidget.setRecordingModule("disk", !checked);
                                }
                            }
                        }

                        CompactToggle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.toggleRowHeight
                            label: Yassm.I18n.t("title.power")
                            fontFamily: Style.font.family
                            titleSize: Style.font.body
                            foreground: Commons.Color.popups.text
                            checked: root.hostWidget ? root.hostWidget.recordingModuleOn("power") : true

                            onClicked: {
                                if (root.hostWidget) {
                                    root.hostWidget.setRecordingModule("power", !checked);
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)

                        PillButton {
                            text: Yassm.I18n.t("settings.recording_open")
                            tip: Yassm.I18n.t("settings.recording_open_tip")
                            foreground: Commons.Color.popups.text
                            accent: Commons.Color.accent
                            fontFamily: Style.font.family
                            fontSize: Style.font.body

                            onClicked: {
                                if (root.hostWidget) {
                                    root.hostWidget.openRecorderFolder();
                                }
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        PillButton {
                            text: root.recorderCopied ? Yassm.I18n.t("settings.recording_copied") : Yassm.I18n.t("settings.recording_copy_prompt")
                            tip: Yassm.I18n.t("settings.recording_copy_prompt_tip")
                            foreground: Commons.Color.popups.text
                            accent: Commons.Color.accent
                            fontFamily: Style.font.family
                            fontSize: Style.font.body

                            onClicked: {
                                Quickshell.clipboardText = Yassm.I18n.t("recording.prompt");
                                root.recorderCopied = true;
                                recorderCopiedTimer.restart();
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.topMargin: Style.space(12)
                    Layout.preferredHeight: 1
                    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Style.space(2)
                    Layout.bottomMargin: Style.space(2)
                    spacing: Style.space(4)

                    Text {
                        id: barChevron

                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: Style.space(10)
                        text: String.fromCodePoint(root.openSection === "bar" ? 0xF0140 : 0xF0142)
                        color: barChevronArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body

                        MouseArea {
                            id: barChevronArea

                            anchors.fill: parent
                            anchors.margins: -Style.space(4)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSection("bar")
                        }
                    }

                    SettingsSectionHeader {
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSection("bar")
                        }
                        text: Yassm.I18n.t("settings.bar")
                        foreground: Commons.Color.popups.text
                        fontFamily: Style.font.family
                    }

                    Item {
                        Layout.fillWidth: true
                    }
                }
                ColumnLayout {
                    id: barWidgetList

                    Layout.fillWidth: true
                    Layout.leftMargin: Style.space(18)
                    spacing: Style.space(2)
                    visible: root.openSection === "bar"

                    ThresholdSwitches {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        hostWidget: root.hostWidget
                    }

                    Repeater {
                        id: barWidgetRepeater
                        model: root.barWidgetRows

                        ColumnLayout {
                            id: barWidgetItem

                            required property var modelData
                            required property int index

                            Layout.fillWidth: true
                            spacing: Style.space(2)

                            RowLayout {
                            opacity: root.dragActive && root.dragList === "bar" && root.dragFrom === barWidgetRow.index ? 0.4 : 1
                            id: barWidgetRow

                            readonly property var modelData: barWidgetItem.modelData
                            readonly property int index: barWidgetItem.index

                            Layout.fillWidth: true
                            Layout.preferredHeight: root.toggleRowHeight
                            spacing: Style.space(8)

                            Rectangle {
                                Layout.preferredWidth: Style.space(3)
                                Layout.fillHeight: true
                                radius: 1.5
                                color: Commons.Color.accent
                                visible: root.dragActive && root.dragList === "bar" && root.dragTo === barWidgetRow.index && root.dragFrom !== barWidgetRow.index
                            }
                            Text {
                                Layout.preferredWidth: Style.space(16)
                                Layout.alignment: Qt.AlignVCenter
                                horizontalAlignment: Text.AlignHCenter
                                text: "✕"
                                color: barRemoveArea.containsMouse ? Commons.Color.accent : Qt.darker(Commons.Color.popups.text, 1.4)
                                font.family: Style.font.family
                                font.pixelSize: Style.font.body

                                MouseArea {
                                    id: barRemoveArea

                                    anchors.fill: parent
                                    anchors.margins: -Style.space(4)
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor

                                    onClicked: root.removeBarWidget(barWidgetRow.modelData.module)
                                }
                            }

                            Rectangle {
                                id: barWidgetHandle

                                HoverHandler {
                                    id: barWidgetHandleHint
                                }

                                YassmToolTip {
                                    visible: barWidgetHandleHint.hovered
                                    text: Yassm.I18n.t("settings.drag_hint")
                                }

                                Layout.preferredWidth: Style.space(18)
                                Layout.fillHeight: true
                                radius: Style.space(4)
                                color: barWidgetDragArea.containsMouse ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08) : "transparent"

                                Text {
                                    anchors.centerIn: parent
                                    text: "⠿"
                                    color: Commons.Color.popups.text
                                    opacity: 0.7
                                    font.family: Style.font.family
                                    font.pixelSize: Style.font.body
                                }

                                MouseArea {
                                    id: barWidgetDragArea

                                    anchors.fill: parent
                                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                    preventStealing: true

                                    property real pressY: 0
                                    property bool moved: false

                                    onPressed: function (mouse) {
                                        const pointer = mapToItem(settingsPanel, mouse.x, mouse.y);
                                        const origin = barWidgetRow.mapToItem(settingsPanel, 0, 0);

                                        root.dragFrom = barWidgetRow.index;
                                        root.dragTo = barWidgetRow.index;
                                        root.dragActive = true;
                                        root.dragList = "bar";
                                        root.dragLabel = barWidgetRow.modelData.label;
                                        root.dragIcon = barWidgetRow.modelData.icon;
                                        root.dragOffsetX = pointer.x - origin.x;
                                        root.dragOffsetY = pointer.y - origin.y;
                                        root.dragX = origin.x;
                                        root.dragY = origin.y;
                                        pressY = mouse.y;
                                        moved = false;
                                    }

                                    onPositionChanged: function (mouse) {
                                        if (!pressed) {
                                            return;
                                        }

                                        const pointer = mapToItem(settingsPanel, mouse.x, mouse.y);

                                        root.dragX = pointer.x - root.dragOffsetX;
                                        root.dragY = pointer.y - root.dragOffsetY;

                                        if (Math.abs(mouse.y - pressY) > 3) {
                                            moved = true;
                                        }

                                        if (!moved) {
                                            return;
                                        }

                                        const point = mapToItem(barWidgetList, mouse.x, mouse.y);
                                        let target = 0;
                                        let best = Number.MAX_VALUE;

                                        for (let i = 0; i < barWidgetRepeater.count; i++) {
                                            const item = barWidgetRepeater.itemAt(i);

                                            if (!item) {
                                                continue;
                                            }

                                            const top = item.mapToItem(barWidgetList, 0, 0).y;
                                            const center = top + root.toggleRowHeight / 2;
                                            const distance = Math.abs(point.y - center);

                                            if (distance < best) {
                                                best = distance;
                                                target = i;
                                            }
                                        }

                                        root.dragTo = Math.max(0, Math.min(root.barWidgetRows.length - 1, target));
                                    }

                                    onReleased: {
                                        if (moved && root.dragFrom >= 0 && root.dragTo !== root.dragFrom) {
                                            root.moveBarModule(root.dragFrom, root.dragTo);
                                        }

                                        root.dragFrom = -1;
                                        root.dragTo = -1;
                                        root.dragActive = false;
                                    }

                                    onCanceled: {
                                        root.dragFrom = -1;
                                        root.dragTo = -1;
                                        root.dragActive = false;
                                    }
                                }
                            }

                            Text {
                                Layout.preferredWidth: Style.space(10)
                                Layout.alignment: Qt.AlignVCenter
                                horizontalAlignment: Text.AlignHCenter
                                text: String.fromCodePoint(root.barOptionsShown(barWidgetRow.modelData.module) ? 0xF0140 : 0xF0142)
                                color: packagesChevronArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                                font.family: Style.font.family
                                font.pixelSize: Style.font.body

                                MouseArea {
                                    id: packagesChevronArea

                                    anchors.fill: parent
                                    anchors.margins: -Style.space(4)
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor

                                    onClicked: root.toggleBarOptions(barWidgetRow.modelData.module)
                                }
                            }

                            Label {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                text: String.fromCodePoint(barWidgetRow.modelData.icon) + "  " + barWidgetRow.modelData.label
                                elide: Text.ElideRight
                                palette.windowText: Commons.Color.popups.text
                                font.family: Style.font.family
                                font.pixelSize: Style.font.body

                                MouseArea {
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.toggleBarOptions(barWidgetRow.modelData.module)
                                }
                            }

                            Row {
                                Layout.alignment: Qt.AlignVCenter
                                spacing: Style.space(4)

                                Repeater {
                                    model: [
                                        {
                                            key: "text",
                                            label: Yassm.I18n.t("settings.bar_text"),
                                            tip: Yassm.I18n.t("settings.bar_text_tip")
                                        },
                                        {
                                            key: "icon",
                                            label: Yassm.I18n.t("settings.bar_icon"),
                                            tip: Yassm.I18n.t("settings.bar_icon_tip")
                                        },
                                        {
                                            key: "value",
                                            label: Yassm.I18n.t("settings.bar_value"),
                                            tip: Yassm.I18n.t("settings.bar_value_tip")
                                        },
                                        {
                                            key: "box",
                                            label: Yassm.I18n.t("settings.bar_box"),
                                            tip: Yassm.I18n.t("settings.bar_box_tip")
                                        }
                                    ]

                                    Rectangle {
                                        id: barStyleToggle

                                        required property var modelData

                                        readonly property string module: barWidgetRow.modelData.module
                                        readonly property bool isText: modelData.key === "text"
                                        readonly property bool isIcon: modelData.key === "icon"
                                        readonly property bool isValue: modelData.key === "value"
                                        readonly property bool isContent: isText || isIcon || isValue
                                        readonly property bool on: root.hostWidget
                                            ? (isText ? root.hostWidget.barTextFor(module)
                                                : (isIcon ? root.hostWidget.barIconFor(module)
                                                    : (isValue ? root.hostWidget.barValueFor(module)
                                                        : root.hostWidget.barBoxFor(module))))
                                            : (isText ? false : (isIcon ? true : (isValue ? true : (module !== "settings" && module !== "alerts"))))
                                        // Keep at least one of Text/Icon/Value on.
                                        readonly property bool lockedOn: on && isContent && root.hostWidget
                                            && root.hostWidget.barContentCount(module) <= 1

                                        enabled: !lockedOn
                                        opacity: lockedOn ? 0.55 : 1
                                        // Fixed columns: the global Green/Orange/Red
                                        // switches align over Text/Icon/Value/Box.
                                        implicitWidth: Style.space(64)
                                        implicitHeight: Style.space(22)
                                        radius: height / 2
                                        color: on ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.16) : "transparent"
                                        border.width: 1
                                        border.color: on
                                            ? Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.55)
                                            : Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.22)

                                        Text {
                                            id: barStyleToggleText

                                            anchors.centerIn: parent
                                            text: barStyleToggle.modelData.label
                                            color: barStyleToggle.on
                                                ? Commons.Color.accent
                                                : Qt.darker(Commons.Color.popups.text, 1.4)
                                            font.family: Style.font.family
                                            font.pixelSize: Style.font.bodySmall
                                            font.bold: barStyleToggle.on
                                        }

                                        MouseArea {
                                            id: barStyleToggleMouse

                                            anchors.fill: parent
                                            enabled: !barStyleToggle.lockedOn
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor

                                            onClicked: {
                                                if (!root.hostWidget) {
                                                    return;
                                                }

                                                if (barStyleToggle.isText) {
                                                    root.hostWidget.setBarText(barStyleToggle.module, !barStyleToggle.on);
                                                } else if (barStyleToggle.isIcon) {
                                                    root.hostWidget.setBarIcon(barStyleToggle.module, !barStyleToggle.on);
                                                } else if (barStyleToggle.isValue) {
                                                    root.hostWidget.setBarValue(barStyleToggle.module, !barStyleToggle.on);
                                                } else {
                                                    root.hostWidget.setBarBox(barStyleToggle.module, !barStyleToggle.on);
                                                }
                                            }
                                        }

                                        YassmToolTip {
                                            visible: barStyleToggleMouse.containsMouse
                                            text: barStyleToggle.modelData.tip
                                        }
                                    }
                                }
                            }
                            }

                            ColumnLayout {
                                visible: barWidgetItem.modelData.module === "packages"
                                    && root.barOptionsShown(barWidgetItem.modelData.module)
                                Layout.fillWidth: true
                                Layout.leftMargin: Style.space(44)
                                Layout.rightMargin: Style.space(4)
                                Layout.bottomMargin: Style.space(4)
                                spacing: Style.space(4)

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: Style.space(32)
                                    spacing: Style.space(8)

                                    Label {
                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignVCenter
                                        text: Yassm.I18n.t("settings.packages_display")
                                        elide: Text.ElideRight
                                        palette.windowText: Commons.Color.popups.text
                                        font.family: Style.font.family
                                        font.pixelSize: Style.font.body

                                        HoverHandler {
                                            id: packagesDisplayHover
                                        }

                                        YassmToolTip {
                                            visible: packagesDisplayHover.hovered
                                            text: Yassm.I18n.t("settings.packages_display_tip")
                                        }
                                    }

                                    Dropdown {
                                        Layout.preferredWidth: Style.space(200)
                                        Layout.alignment: Qt.AlignVCenter
                                        value: root.hostWidget ? root.hostWidget.packagesDisplay : "total"
                                        options: [
                                            {
                                                value: "total",
                                                label: Yassm.I18n.t("settings.packages_total")
                                            },
                                            {
                                                value: "updates",
                                                label: Yassm.I18n.t("settings.packages_updates")
                                            }
                                        ]
                                        foreground: Commons.Color.popups.text
                                        background: Commons.Color.popups.background
                                        fontFamily: Style.font.family

                                        onChanged: function (value) {
                                            if (root.hostWidget && value !== root.hostWidget.packagesDisplay) {
                                                root.hostWidget.updateSetting("packagesDisplay", value);
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: root.toggleRowHeight
                                    spacing: Style.space(6)

                                    HoverHandler {
                                        id: packagesPendingHover
                                    }

                                    YassmToolTip {
                                        visible: packagesPendingHover.hovered
                                        text: Yassm.I18n.t("settings.packages_pending_only_tip")
                                    }

                                    CompactToggle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: root.toggleRowHeight
                                        label: Yassm.I18n.t("settings.packages_pending_only")
                                        fontFamily: Style.font.family
                                        titleSize: Style.font.body
                                        foreground: Commons.Color.popups.text
                                        checked: root.hostWidget ? root.hostWidget.packagesPendingOnly : false

                                        onClicked: {
                                            if (root.hostWidget) {
                                                root.hostWidget.updateSetting("packagesPendingOnly", !checked);
                                            }
                                        }
                                    }
                                }

                                ClickTargetRow {
                                    panel: root
                                    moduleKey: barWidgetItem.modelData.module
                                }
                            }

                            ColumnLayout {
                                visible: barWidgetItem.modelData.module !== "packages"
                                    && barWidgetItem.modelData.module !== "settings"
                                    && barWidgetItem.modelData.module !== "alerts"
                                    && root.barOptionsShown(barWidgetItem.modelData.module)
                                Layout.fillWidth: true
                                Layout.leftMargin: Style.space(44)
                                Layout.rightMargin: Style.space(4)
                                Layout.bottomMargin: Style.space(4)
                                spacing: Style.space(4)

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: Style.space(32)
                                    spacing: Style.space(8)
                                    visible: barWidgetItem.modelData.module === "disk"

                                    Label {
                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignVCenter
                                        text: Yassm.I18n.t("settings.disk_display")
                                        elide: Text.ElideRight
                                        palette.windowText: Commons.Color.popups.text
                                        font.family: Style.font.family
                                        font.pixelSize: Style.font.body

                                        HoverHandler {
                                            id: diskDisplayHover
                                        }

                                        YassmToolTip {
                                            visible: diskDisplayHover.hovered
                                            text: Yassm.I18n.t("settings.disk_display_tip")
                                        }
                                    }

                                    Dropdown {
                                        Layout.preferredWidth: Style.space(200)
                                        Layout.alignment: Qt.AlignVCenter
                                        value: root.hostWidget ? root.hostWidget.diskDisplay : "usage"
                                        options: [
                                            {
                                                value: "usage",
                                                label: Yassm.I18n.t("settings.disk_display_usage")
                                            },
                                            {
                                                value: "io",
                                                label: Yassm.I18n.t("settings.disk_display_io")
                                            }
                                        ]
                                        foreground: Commons.Color.popups.text
                                        background: Commons.Color.popups.background
                                        fontFamily: Style.font.family

                                        onChanged: function (value) {
                                            if (root.hostWidget && value !== root.hostWidget.diskDisplay) {
                                                root.hostWidget.updateSetting("diskDisplay", value);
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: Style.space(32)
                                    spacing: Style.space(8)
                                    visible: barWidgetItem.modelData.module === "load"

                                    Label {
                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignVCenter
                                        text: Yassm.I18n.t("settings.load_display")
                                        elide: Text.ElideRight
                                        palette.windowText: Commons.Color.popups.text
                                        font.family: Style.font.family
                                        font.pixelSize: Style.font.body

                                        HoverHandler {
                                            id: loadDisplayHover
                                        }

                                        YassmToolTip {
                                            visible: loadDisplayHover.hovered
                                            text: Yassm.I18n.t("settings.load_display_tip")
                                        }
                                    }

                                    Dropdown {
                                        Layout.preferredWidth: Style.space(200)
                                        Layout.alignment: Qt.AlignVCenter
                                        value: root.hostWidget ? root.hostWidget.loadDisplay : "relative"
                                        options: [
                                            {
                                                value: "relative",
                                                label: Yassm.I18n.t("settings.load_display_relative")
                                            },
                                            {
                                                value: "absolute",
                                                label: Yassm.I18n.t("settings.load_display_absolute")
                                            }
                                        ]
                                        foreground: Commons.Color.popups.text
                                        background: Commons.Color.popups.background
                                        fontFamily: Style.font.family

                                        onChanged: function (value) {
                                            if (root.hostWidget && value !== root.hostWidget.loadDisplay) {
                                                root.hostWidget.updateSetting("loadDisplay", value);
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: root.toggleRowHeight
                                    spacing: Style.space(6)
                                    visible: barWidgetItem.modelData.module === "net"

                                    HoverHandler {
                                        id: barSingleHover
                                    }

                                    YassmToolTip {
                                        visible: barSingleHover.hovered
                                        text: Yassm.I18n.t("settings.bar_single_tip")
                                    }

                                    CompactToggle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: root.toggleRowHeight
                                        label: Yassm.I18n.t("settings.bar_single")
                                        fontFamily: Style.font.family
                                        titleSize: Style.font.body
                                        foreground: Commons.Color.popups.text
                                        checked: root.hostWidget ? root.hostWidget.netSingle : true

                                        onClicked: {
                                            if (root.hostWidget) {
                                                root.hostWidget.updateSetting("netSingle", !checked);
                                            }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: root.toggleRowHeight
                                    spacing: Style.space(6)

                                    HoverHandler {
                                        id: barConditionalHover
                                    }

                                    YassmToolTip {
                                        visible: barConditionalHover.hovered
                                        text: Yassm.I18n.t("settings.bar_conditional_tip")
                                    }

                                    CompactToggle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: root.toggleRowHeight
                                        label: Yassm.I18n.t("settings.bar_conditional")
                                        fontFamily: Style.font.family
                                        titleSize: Style.font.body
                                        foreground: Commons.Color.popups.text
                                        checked: root.hostWidget
                                            ? root.hostWidget.barConditionalEnabled(barWidgetItem.modelData.module) : false

                                        onClicked: {
                                            if (root.hostWidget) {
                                                root.hostWidget.setBarConditionalEnabled(barWidgetItem.modelData.module, !checked);
                                            }
                                        }
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: Style.space(18)
                                    spacing: Style.space(2)
                                    visible: root.hostWidget
                                        ? root.hostWidget.barConditionalEnabled(barWidgetItem.modelData.module) : false

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: Style.space(34)
                                    spacing: Style.space(8)
                                    visible: root.hostWidget
                                        ? root.hostWidget.barConditionalEnabled(barWidgetItem.modelData.module) : false

                                    Label {
                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignVCenter
                                        text: Yassm.I18n.t("settings.bar_conditional_if_value")
                                        elide: Text.ElideRight
                                        palette.windowText: Commons.Color.popups.text
                                        font.family: Style.font.family
                                        font.pixelSize: Style.font.body

                                        HoverHandler {
                                            id: barConditionalIfValueHover
                                        }

                                        YassmToolTip {
                                            visible: barConditionalIfValueHover.hovered
                                            text: Yassm.I18n.t("settings.bar_conditional_if_value_tip")
                                        }
                                    }

                                    Dropdown {
                                        Layout.preferredWidth: Style.space(72)
                                        Layout.alignment: Qt.AlignVCenter
                                        value: root.hostWidget
                                            ? root.hostWidget.barConditionalCompare(barWidgetItem.modelData.module) : "gt"
                                        options: [
                                            {
                                                value: "lt",
                                                label: "<"
                                            },
                                            {
                                                value: "gt",
                                                label: ">"
                                            }
                                        ]
                                        foreground: Commons.Color.popups.text
                                        background: Commons.Color.popups.background
                                        fontFamily: Style.font.family

                                        onChanged: function (value) {
                                            if (root.hostWidget
                                                && value !== root.hostWidget.barConditionalCompare(barWidgetItem.modelData.module)) {
                                                root.hostWidget.setBarConditionalCompare(barWidgetItem.modelData.module, value);
                                            }
                                        }
                                    }

                                    NumberField {
                                        id: conditionalThresholdField

                                        Layout.preferredWidth: Style.space(96)
                                        Layout.preferredHeight: Style.spacing.controlHeight
                                        Layout.alignment: Qt.AlignVCenter
                                        label: ""
                                        from: 0
                                        to: 1000000000
                                        stepSize: 1
                                        fieldWidth: Style.space(96)
                                        value: root.hostWidget
                                            ? root.hostWidget.barConditionalThreshold(barWidgetItem.modelData.module) : 0
                                        foreground: Commons.Color.popups.text
                                        fontFamily: Style.font.family

                                        Component.onCompleted: field.locale = Qt.locale("C")

                                        onModified: function (value) {
                                            if (!root.hostWidget) {
                                                return;
                                            }

                                            const module = barWidgetItem.modelData.module;

                                            root.hostWidget.setBarConditionalThreshold(module, value);
                                            field.value = Qt.binding(function () {
                                                return root.hostWidget
                                                    ? root.hostWidget.barConditionalThreshold(module) : 0;
                                            });
                                        }
                                    }

                                    Connections {
                                        target: conditionalThresholdField.field.contentItem

                                        function onAccepted() {
                                            root.commitBarConditionalThreshold(
                                                conditionalThresholdField.field,
                                                barWidgetItem.modelData.module);
                                            conditionalThresholdField.field.focus = false;
                                            conditionalThresholdField.field.contentItem.focus = false;
                                        }

                                        function onEditingFinished() {
                                            root.commitBarConditionalThreshold(
                                                conditionalThresholdField.field,
                                                barWidgetItem.modelData.module);
                                        }
                                    }

                                    Label {
                                        Layout.preferredWidth: Style.space(42)
                                        Layout.alignment: Qt.AlignVCenter
                                        visible: text !== ""
                                        text: root.barConditionalUnit(barWidgetItem.modelData.module)
                                        elide: Text.ElideRight
                                        palette.windowText: Qt.darker(Commons.Color.popups.text, 1.4)
                                        font.family: Style.font.family
                                        font.pixelSize: Style.font.bodySmall
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: Style.space(34)
                                    spacing: Style.space(8)
                                    visible: root.hostWidget
                                        ? root.hostWidget.barConditionalEnabled(barWidgetItem.modelData.module) : false

                                    Label {
                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignVCenter
                                        text: Yassm.I18n.t("settings.bar_conditional_delay")
                                        elide: Text.ElideRight
                                        palette.windowText: Commons.Color.popups.text
                                        font.family: Style.font.family
                                        font.pixelSize: Style.font.body

                                        HoverHandler {
                                            id: barConditionalDelayHover
                                        }

                                        YassmToolTip {
                                            visible: barConditionalDelayHover.hovered
                                            text: Yassm.I18n.t("settings.bar_conditional_delay_tip")
                                        }
                                    }

                                    NumberField {
                                        id: conditionalDelayField

                                        Layout.preferredWidth: Style.space(96)
                                        Layout.preferredHeight: Style.spacing.controlHeight
                                        Layout.alignment: Qt.AlignVCenter
                                        label: ""
                                        from: 0
                                        to: 3600
                                        stepSize: 1
                                        fieldWidth: Style.space(96)
                                        value: root.hostWidget
                                            ? root.hostWidget.barConditionalDelay(barWidgetItem.modelData.module) : 0
                                        foreground: Commons.Color.popups.text
                                        fontFamily: Style.font.family

                                        Component.onCompleted: field.locale = Qt.locale("C")

                                        onModified: function (value) {
                                            if (!root.hostWidget) {
                                                return;
                                            }

                                            const module = barWidgetItem.modelData.module;

                                            root.hostWidget.setBarConditionalDelay(module, value);
                                            field.value = Qt.binding(function () {
                                                return root.hostWidget
                                                    ? root.hostWidget.barConditionalDelay(module) : 0;
                                            });
                                        }
                                    }

                                    Connections {
                                        target: conditionalDelayField.field.contentItem

                                        function onAccepted() {
                                            root.commitBarConditionalDelay(
                                                conditionalDelayField.field,
                                                barWidgetItem.modelData.module);
                                            conditionalDelayField.field.focus = false;
                                            conditionalDelayField.field.contentItem.focus = false;
                                        }

                                        function onEditingFinished() {
                                            root.commitBarConditionalDelay(
                                                conditionalDelayField.field,
                                                barWidgetItem.modelData.module);
                                        }
                                    }

                                    Label {
                                        Layout.preferredWidth: Style.space(34)
                                        Layout.alignment: Qt.AlignVCenter
                                        text: "s"
                                        elide: Text.ElideRight
                                        palette.windowText: Qt.darker(Commons.Color.popups.text, 1.4)
                                        font.family: Style.font.family
                                        font.pixelSize: Style.font.bodySmall
                                    }
                                }
                                }

                                ThresholdRow {
                                    visible: root.anyThresholdColorEnabled && barWidgetItem.modelData.module === "cpu"
                                    hostWidget: root.hostWidget
                                    scrollPanel: function (deltaY) {
                                        root.scrollPanel(deltaY);
                                    }
                                    title: Yassm.I18n.t("settings.thresholds_percent")
                                    tooltip: Yassm.I18n.t("settings.thresholds_percent_tip")
                                    prefix: "cpu"
                                    defaultGreen: 10
                                    defaultOrange: 50
                                    defaultRed: 75
                                    fromGreen: 1
                                    toGreen: 100
                                    fromOrange: 0
                                    toOrange: 100
                                    fromRed: 0
                                    toRed: 100
                                }

                                ThresholdRow {
                                    visible: root.anyThresholdColorEnabled && barWidgetItem.modelData.module === "memory"
                                    hostWidget: root.hostWidget
                                    scrollPanel: function (deltaY) {
                                        root.scrollPanel(deltaY);
                                    }
                                    title: Yassm.I18n.t("settings.thresholds_percent")
                                    tooltip: Yassm.I18n.t("settings.thresholds_percent_tip")
                                    prefix: "memory"
                                    defaultGreen: 10
                                    defaultOrange: 50
                                    defaultRed: 75
                                    fromGreen: 1
                                    toGreen: 100
                                    fromOrange: 0
                                    toOrange: 100
                                    fromRed: 0
                                    toRed: 100
                                }

                                ThresholdRow {
                                    visible: root.anyThresholdColorEnabled && barWidgetItem.modelData.module === "swap"
                                    hostWidget: root.hostWidget
                                    scrollPanel: function (deltaY) {
                                        root.scrollPanel(deltaY);
                                    }
                                    title: Yassm.I18n.t("settings.thresholds_percent")
                                    tooltip: Yassm.I18n.t("settings.thresholds_percent_tip")
                                    prefix: "swap"
                                    defaultGreen: 10
                                    defaultOrange: 50
                                    defaultRed: 75
                                    fromGreen: 1
                                    toGreen: 100
                                    fromOrange: 0
                                    toOrange: 100
                                    fromRed: 0
                                    toRed: 100
                                }

                                ThresholdRow {
                                    visible: root.anyThresholdColorEnabled && barWidgetItem.modelData.module === "gpu"
                                    hostWidget: root.hostWidget
                                    scrollPanel: function (deltaY) {
                                        root.scrollPanel(deltaY);
                                    }
                                    title: Yassm.I18n.t("settings.thresholds_percent")
                                    tooltip: Yassm.I18n.t("settings.thresholds_percent_tip")
                                    prefix: "gpu"
                                    defaultGreen: 10
                                    defaultOrange: 50
                                    defaultRed: 75
                                    fromGreen: 1
                                    toGreen: 100
                                    fromOrange: 0
                                    toOrange: 100
                                    fromRed: 0
                                    toRed: 100
                                }

                                ThresholdRow {
                                    visible: root.anyThresholdColorEnabled && barWidgetItem.modelData.module === "disk"
                                        && (!root.hostWidget || root.hostWidget.diskDisplay !== "io")
                                    hostWidget: root.hostWidget
                                    scrollPanel: function (deltaY) {
                                        root.scrollPanel(deltaY);
                                    }
                                    title: Yassm.I18n.t("settings.thresholds_disk")
                                    prefix: "disk"
                                    defaultGreen: 20
                                    defaultOrange: 75
                                    defaultRed: 95
                                    fromGreen: 1
                                    toGreen: 100
                                    fromOrange: 0
                                    toOrange: 100
                                    fromRed: 0
                                    toRed: 100
                                }

                                ThresholdRow {
                                    visible: root.anyThresholdColorEnabled && barWidgetItem.modelData.module === "disk"
                                        && root.hostWidget && root.hostWidget.diskDisplay === "io"
                                    hostWidget: root.hostWidget
                                    scrollPanel: function (deltaY) {
                                        root.scrollPanel(deltaY);
                                    }
                                    title: Yassm.I18n.t("settings.thresholds_disk_io")
                                    prefix: "diskIo"
                                    stepSize: 10
                                    defaultGreen: 10
                                    defaultOrange: 1000
                                    defaultRed: 10000
                                    fromGreen: 1
                                    toGreen: 10000
                                    fromOrange: 0
                                    toOrange: 10000
                                    fromRed: 0
                                    toRed: 10000
                                }

                                ThresholdRow {
                                    visible: root.anyThresholdColorEnabled && barWidgetItem.modelData.module === "load"
                                    hostWidget: root.hostWidget
                                    scrollPanel: function (deltaY) {
                                        root.scrollPanel(deltaY);
                                    }
                                    title: Yassm.I18n.t("settings.thresholds_load")
                                    prefix: "load"
                                    defaultGreen: 10
                                    defaultOrange: 50
                                    defaultRed: 100
                                    fromGreen: 0
                                    toGreen: 200
                                    fromOrange: 0
                                    toOrange: 200
                                    fromRed: 0
                                    toRed: 200
                                }

                                ThresholdRow {
                                    visible: root.anyThresholdColorEnabled && barWidgetItem.modelData.module === "net"
                                    hostWidget: root.hostWidget
                                    scrollPanel: function (deltaY) {
                                        root.scrollPanel(deltaY);
                                    }
                                    title: Yassm.I18n.t("settings.thresholds_network")
                                    prefix: "net"
                                    stepSize: 10
                                    defaultGreen: 10
                                    defaultOrange: 1000
                                    defaultRed: 10000
                                    fromGreen: 1
                                    toGreen: 10000
                                    fromOrange: 0
                                    toOrange: 10000
                                    fromRed: 0
                                    toRed: 10000
                                }

                                ThresholdRow {
                                    visible: root.anyThresholdColorEnabled && barWidgetItem.modelData.module === "power"
                                    hostWidget: root.hostWidget
                                    scrollPanel: function (deltaY) {
                                        root.scrollPanel(deltaY);
                                    }
                                    title: Yassm.I18n.t("settings.thresholds_battery")
                                    tooltip: Yassm.I18n.t("settings.battery_inverted_tip")
                                    prefix: "battery"
                                    inverted: true
                                    defaultGreen: 50
                                    defaultOrange: 25
                                    defaultRed: 10
                                    fromGreen: 2
                                    toGreen: 100
                                    fromOrange: 0
                                    toOrange: 100
                                    fromRed: 0
                                    toRed: 100
                                }

                                ThresholdRow {
                                    visible: root.anyThresholdColorEnabled && barWidgetItem.modelData.module === "temp"
                                    hostWidget: root.hostWidget
                                    scrollPanel: function (deltaY) {
                                        root.scrollPanel(deltaY);
                                    }
                                    title: Yassm.I18n.t("settings.thresholds_temperature")
                                    keyGreen: "tempWarm"
                                    keyOrange: "tempHot"
                                    keyRed: "tempCritical"
                                    propertyGreen: "temperatureWarm"
                                    propertyOrange: "temperatureHot"
                                    propertyRed: "temperatureCritical"
                                    defaultGreen: 40
                                    defaultOrange: 60
                                    defaultRed: 80
                                    fromGreen: 0
                                    toGreen: 120
                                    fromOrange: 0
                                    toOrange: 130
                                    fromRed: 0
                                    toRed: 140
                                }

                                ClickTargetRow {
                                    panel: root
                                    moduleKey: barWidgetItem.modelData.module
                                }
                            }

                            ColumnLayout {
                                visible: barWidgetItem.modelData.module === "alerts"
                                    && root.barOptionsShown(barWidgetItem.modelData.module)
                                Layout.fillWidth: true
                                Layout.leftMargin: Style.space(44)
                                Layout.rightMargin: Style.space(4)
                                Layout.bottomMargin: Style.space(4)
                                spacing: Style.space(4)

                                ClickTargetRow {
                                    panel: root
                                    moduleKey: barWidgetItem.modelData.module
                                }
                            }

                            ColumnLayout {
                                visible: barWidgetItem.modelData.module === "settings"
                                    && root.barOptionsShown(barWidgetItem.modelData.module)
                                Layout.fillWidth: true
                                Layout.leftMargin: Style.space(44)
                                Layout.rightMargin: Style.space(4)
                                Layout.bottomMargin: Style.space(4)
                                spacing: Style.space(4)

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: Style.space(32)
                                    spacing: Style.space(8)

                                    Label {
                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignVCenter
                                        text: Yassm.I18n.t("settings.settings_button")
                                        elide: Text.ElideRight
                                        palette.windowText: Commons.Color.popups.text
                                        font.family: Style.font.family
                                        font.pixelSize: Style.font.body

                                        HoverHandler {
                                            id: barSettingsButtonHover
                                        }

                                        YassmToolTip {
                                            visible: barSettingsButtonHover.hovered
                                            text: Yassm.I18n.t("settings.settings_button_tip")
                                        }
                                    }

                                    Dropdown {
                                        id: settingsButtonDropdown

                                        Layout.preferredWidth: Style.space(240)
                                        Layout.alignment: Qt.AlignVCenter
                                        value: root.hostWidget ? root.hostWidget.settingsButton : "right"
                                        options: [
                                            {
                                                value: "right",
                                                label: Yassm.I18n.t("settings.settings_button_right")
                                            },
                                            {
                                                value: "left",
                                                label: Yassm.I18n.t("settings.settings_button_left")
                                            },
                                            {
                                                value: "double",
                                                label: Yassm.I18n.t("settings.settings_button_double")
                                            }
                                        ]
                                        foreground: Commons.Color.popups.text
                                        background: Commons.Color.popups.background
                                        fontFamily: Style.font.family

                                        onChanged: function (value) {
                                            if (root.hostWidget && value !== root.hostWidget.settingsButton) {
                                                root.hostWidget.updateSetting("settingsButton", value);
                                            }

                                            settingsButtonDropdown.value = Qt.binding(function () {
                                                return root.hostWidget ? root.hostWidget.settingsButton : "right";
                                            });
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: root.toggleRowHeight
                                    spacing: Style.space(6)

                                    HoverHandler {
                                        id: settingsDoubleDesktopHover
                                    }

                                    YassmToolTip {
                                        visible: settingsDoubleDesktopHover.hovered
                                        text: Yassm.I18n.t("settings.settings_double_desktop_widgets_tip")
                                    }

                                    CompactToggle {
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: root.toggleRowHeight
                                        label: Yassm.I18n.t("settings.settings_double_desktop_widgets")
                                        fontFamily: Style.font.family
                                        titleSize: Style.font.body
                                        foreground: Commons.Color.popups.text
                                        checked: root.hostWidget ? root.hostWidget.settingsDoubleClickDesktopWidgets : false

                                        onClicked: {
                                            if (root.hostWidget) {
                                                root.hostWidget.updateSetting("settingsDoubleClickDesktopWidgets", !checked);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)
                        visible: root.barAddOptions.length > 1

                        PanelActionButton {
                            id: barAddButton

                            Layout.alignment: Qt.AlignVCenter
                            iconText: "+"
                            tooltipText: Yassm.I18n.t("settings.bar_add")
                            foreground: Commons.Color.popups.text
                            hoverColor: Commons.Color.accent
                            bordered: true
                            onClicked: barAddMenu.opened ? barAddMenu.close() : barAddMenu.open()

                            Popup {
                                id: barAddMenu

                                parent: barAddButton
                                x: 0
                                y: barAddButton.height + Style.space(4)
                                width: Style.space(220)
                                padding: Style.spacing.hairline
                                closePolicy: Popup.CloseOnPressOutside | Popup.CloseOnEscape

                                background: BorderSurface {
                                    color: Commons.Color.popups.background
                                    borderSpec: Border.localOrSurfaceSpec("popups", "border", Commons.Color.popups.border, Commons.Color.popups.border, Style.normalBorderWidth)
                                    radius: Style.cornerRadius
                                }

                                contentItem: Column {
                                    spacing: Style.spacing.labelGap

                                    PopupMenuRow {
                                        text: Yassm.I18n.t("settings.bar_add_all")

                                        onTriggered: {
                                            root.addAllBarWidgets();
                                            barAddMenu.close();
                                        }
                                    }

                                    Repeater {
                                        model: root.barAddOptions.slice(1)

                                        PopupMenuRow {
                                            required property var modelData

                                            text: modelData.label

                                            onTriggered: {
                                                root.addBarWidget(modelData.value);
                                                barAddMenu.close();
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                        }
                    }

                    Label {
                        Layout.fillWidth: true
                        Layout.topMargin: Style.space(4)
                        visible: root.moduleHint !== "" && root.openSection === "bar"
                        text: root.moduleHint
                        color: Commons.Color.accent
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body
                        wrapMode: Text.WordWrap
                    }
                }

                RowLayout {
                    Layout.leftMargin: Style.space(18)
                    Layout.fillWidth: true
                    visible: root.openSection === "bar"
                    Layout.topMargin: Style.space(10)
                    Layout.bottomMargin: Style.space(2)
                    spacing: Style.space(4)

                    Text {
                        id: layoutChevron

                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: Style.space(10)
                        text: String.fromCodePoint(root.openSubsection === "layout" ? 0xF0140 : 0xF0142)
                        color: layoutChevronArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body

                        MouseArea {
                            id: layoutChevronArea

                            anchors.fill: parent
                            anchors.margins: -Style.space(4)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSubsection("layout")
                        }
                    }

                    PanelSectionHeader {
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSubsection("layout")
                        }
                        text: Yassm.I18n.t("settings.layout")
                        foreground: Commons.Color.popups.text
                        fontFamily: Style.font.family
                    }

                    Item {
                        Layout.fillWidth: true
                    }
                }
                ColumnLayout {
                    objectName: "settingsSubmenu"
                    Layout.fillWidth: true
                    Layout.leftMargin: Style.space(18)
                    spacing: Style.space(4)
                    visible: root.openSection === "bar" && root.openSubsection === "layout"

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                            onWheel: function (event) {
                                root.scrollPanel(event.angleDelta.y);
                                event.accepted = true;
                            }
                        }

                        HoverHandler {
                            id: boxBorderHover
                        }

                        YassmToolTip {
                            visible: boxBorderHover.hovered
                            text: Yassm.I18n.t("settings.box_border_tip")
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.box_border")
                            palette.windowText: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                        }

                        EditableValue {
                            Layout.preferredWidth: Style.space(30)
                            Layout.alignment: Qt.AlignVCenter
                            slider: borderSlider
                            hostWidget: root.hostWidget
                            settingKey: "boxBorder"
                            unit: " px"
                            foreground: Commons.Color.popups.text
                            fontFamily: Style.font.family
                            fontSize: Style.font.body
                        }

                        PanelSlider {
                            id: borderSlider

                            Layout.preferredWidth: Style.space(162)
                            Layout.alignment: Qt.AlignVCenter
                            bar: root.hostBar
                            minimum: 1
                            maximum: 4
                            step: 1
                            integer: true
                            value: root.hostWidget ? root.hostWidget.boxBorder : Style.normalBorderWidth

                            onReleased: function (value) {
                                if (root.hostWidget) {
                                    root.hostWidget.updateSetting("boxBorder", Math.round(value));
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                            onWheel: function (event) {
                                root.scrollPanel(event.angleDelta.y);
                                event.accepted = true;
                            }
                        }

                        HoverHandler {
                            id: boxRadiusHover
                        }

                        YassmToolTip {
                            visible: boxRadiusHover.hovered
                            text: Yassm.I18n.t("settings.box_radius_tip")
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.box_radius")
                            palette.windowText: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                        }

                        EditableValue {
                            Layout.preferredWidth: Style.space(30)
                            Layout.alignment: Qt.AlignVCenter
                            slider: radiusSlider
                            hostWidget: root.hostWidget
                            settingKey: "boxRadius"
                            unit: " px"
                            foreground: Commons.Color.popups.text
                            fontFamily: Style.font.family
                            fontSize: Style.font.body
                        }

                        PanelSlider {
                            id: radiusSlider

                            Layout.preferredWidth: Style.space(162)
                            Layout.alignment: Qt.AlignVCenter
                            bar: root.hostBar
                            minimum: 0
                            maximum: 12
                            step: 1
                            integer: true
                            value: root.hostWidget ? root.hostWidget.boxRadius : 4

                            onReleased: function (value) {
                                if (root.hostWidget) {
                                    root.hostWidget.updateSetting("boxRadius", Math.round(value));
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                            onWheel: function (event) {
                                root.scrollPanel(event.angleDelta.y);
                                event.accepted = true;
                            }
                        }

                        HoverHandler {
                            id: modulesGapHover
                        }

                        YassmToolTip {
                            visible: modulesGapHover.hovered
                            text: Yassm.I18n.t("settings.modules_gap_tip")
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.modules_gap")
                            palette.windowText: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                        }

                        EditableValue {
                            Layout.preferredWidth: Style.space(30)
                            Layout.alignment: Qt.AlignVCenter
                            slider: spacingSlider
                            hostWidget: root.hostWidget
                            settingKey: "spacing"
                            foreground: Commons.Color.popups.text
                            fontFamily: Style.font.family
                            fontSize: Style.font.body
                        }

                        PanelSlider {
                            id: spacingSlider

                            Layout.preferredWidth: Style.space(162)
                            Layout.alignment: Qt.AlignVCenter
                            bar: root.hostBar
                            minimum: 0
                            maximum: 5
                            step: 1
                            integer: true
                            value: root.hostWidget ? root.hostWidget.moduleSpacing : 2

                            onReleased: function (value) {
                                if (root.hostWidget) {
                                    root.hostWidget.updateSetting("spacing", Math.round(value));
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)
                        opacity: root.barIconGapApplicable ? 1 : 0.45

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                            onWheel: function (event) {
                                root.scrollPanel(event.angleDelta.y);
                                event.accepted = true;
                            }
                        }

                        HoverHandler {
                            id: iconGapHover
                        }

                        YassmToolTip {
                            visible: iconGapHover.hovered
                            text: Yassm.I18n.t("settings.icon_gap_tip")
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.icon_gap")
                            palette.windowText: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                        }

                        EditableValue {
                            Layout.preferredWidth: Style.space(30)
                            Layout.alignment: Qt.AlignVCenter
                            slider: iconGapSlider
                            hostWidget: root.hostWidget
                            settingKey: "iconGap"
                            enabled: root.barIconGapApplicable
                            foreground: Commons.Color.popups.text
                            fontFamily: Style.font.family
                            fontSize: Style.font.body
                        }

                        PanelSlider {
                            id: iconGapSlider

                            Layout.preferredWidth: Style.space(162)
                            Layout.alignment: Qt.AlignVCenter
                            bar: root.hostBar
                            enabled: root.barIconGapApplicable
                            minimum: 0
                            maximum: 3
                            step: 1
                            integer: true
                            value: root.hostWidget ? root.hostWidget.iconGap : 1

                            onReleased: function (value) {
                                if (root.hostWidget) {
                                    root.hostWidget.updateSetting("iconGap", Math.round(value));
                                }
                            }
                        }
                    }

                }

                RowLayout {
                    Layout.leftMargin: Style.space(18)
                    Layout.fillWidth: true
                    Layout.topMargin: Style.space(10)
                    Layout.bottomMargin: Style.space(2)
                    visible: root.openSection === "bar"
                    spacing: Style.space(4)

                    Text {
                        id: alertChevron

                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: Style.space(10)
                        text: String.fromCodePoint(root.openSubsection === "alerts" ? 0xF0140 : 0xF0142)
                        color: alertChevronArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body

                        MouseArea {
                            id: alertChevronArea

                            anchors.fill: parent
                            anchors.margins: -Style.space(4)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSubsection("alerts")
                        }
                    }

                    PanelSectionHeader {
                        text: Yassm.I18n.t("module.alerts")
                        foreground: Commons.Color.popups.text
                        fontFamily: Style.font.family

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSubsection("alerts")
                        }

                        HoverHandler {
                            id: alertHeaderHover
                        }

                        YassmToolTip {
                            visible: alertHeaderHover.hovered
                            text: Yassm.I18n.t("settings.alert_tip")
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: Style.space(18)
                    visible: root.openSection === "bar" && root.openSubsection === "alerts"
                    spacing: Style.space(4)

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                            onWheel: function (event) {
                                root.scrollPanel(event.angleDelta.y);
                                event.accepted = true;
                            }
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.alert_age")
                            elide: Text.ElideRight
                            palette.windowText: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                        }

                        EditableValue {
                            Layout.preferredWidth: Style.space(30)
                            Layout.alignment: Qt.AlignVCenter
                            slider: alertAgeSlider
                            hostWidget: root.hostWidget
                            settingKey: "alertAge"
                            unit: " s"
                            foreground: Commons.Color.popups.text
                            fontFamily: Style.font.family
                            fontSize: Style.font.body
                        }

                        PanelSlider {
                            id: alertAgeSlider

                            Layout.preferredWidth: Style.space(162)
                            Layout.alignment: Qt.AlignVCenter
                            bar: root.hostBar
                            minimum: 0
                            maximum: 600
                            step: 5
                            integer: true
                            value: root.hostWidget ? root.hostWidget.alertAge : 60

                            onReleased: function (value) {
                                if (root.hostWidget) {
                                    root.hostWidget.updateSetting("alertAge", Math.round(value));
                                }
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                            onWheel: function (event) {
                                root.scrollPanel(event.angleDelta.y);
                                event.accepted = true;
                            }
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.alert_disk")
                            elide: Text.ElideRight
                            palette.windowText: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                        }

                        EditableValue {
                            Layout.preferredWidth: Style.space(30)
                            Layout.alignment: Qt.AlignVCenter
                            slider: alertDiskSlider
                            hostWidget: root.hostWidget
                            settingKey: "alertDisk"
                            unit: " %"
                            foreground: Commons.Color.popups.text
                            fontFamily: Style.font.family
                            fontSize: Style.font.body
                        }

                        PanelSlider {
                            id: alertDiskSlider

                            Layout.preferredWidth: Style.space(162)
                            Layout.alignment: Qt.AlignVCenter
                            bar: root.hostBar
                            minimum: 1
                            maximum: 100
                            step: 1
                            integer: true
                            value: root.hostWidget ? root.hostWidget.alertDisk : 95

                            onReleased: function (value) {
                                if (root.hostWidget) {
                                    root.hostWidget.updateSetting("alertDisk", Math.round(value));
                                }
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                            onWheel: function (event) {
                                root.scrollPanel(event.angleDelta.y);
                                event.accepted = true;
                            }
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.alert_memory")
                            elide: Text.ElideRight
                            palette.windowText: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                        }

                        EditableValue {
                            Layout.preferredWidth: Style.space(30)
                            Layout.alignment: Qt.AlignVCenter
                            slider: alertMemorySlider
                            hostWidget: root.hostWidget
                            settingKey: "alertMemory"
                            unit: " %"
                            foreground: Commons.Color.popups.text
                            fontFamily: Style.font.family
                            fontSize: Style.font.body
                        }

                        PanelSlider {
                            id: alertMemorySlider

                            Layout.preferredWidth: Style.space(162)
                            Layout.alignment: Qt.AlignVCenter
                            bar: root.hostBar
                            minimum: 1
                            maximum: 100
                            step: 1
                            integer: true
                            value: root.hostWidget ? root.hostWidget.alertMemory : 95

                            onReleased: function (value) {
                                if (root.hostWidget) {
                                    root.hostWidget.updateSetting("alertMemory", Math.round(value));
                                }
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                            onWheel: function (event) {
                                root.scrollPanel(event.angleDelta.y);
                                event.accepted = true;
                            }
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.alert_battery")
                            elide: Text.ElideRight
                            palette.windowText: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                        }

                        EditableValue {
                            Layout.preferredWidth: Style.space(30)
                            Layout.alignment: Qt.AlignVCenter
                            slider: alertBatterySlider
                            hostWidget: root.hostWidget
                            settingKey: "alertBattery"
                            unit: " %"
                            foreground: Commons.Color.popups.text
                            fontFamily: Style.font.family
                            fontSize: Style.font.body
                        }

                        PanelSlider {
                            id: alertBatterySlider

                            Layout.preferredWidth: Style.space(162)
                            Layout.alignment: Qt.AlignVCenter
                            bar: root.hostBar
                            minimum: 1
                            maximum: 100
                            step: 1
                            integer: true
                            value: root.hostWidget ? root.hostWidget.alertBattery : 20

                            onReleased: function (value) {
                                if (root.hostWidget) {
                                    root.hostWidget.updateSetting("alertBattery", Math.round(value));
                                }
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                            onWheel: function (event) {
                                root.scrollPanel(event.angleDelta.y);
                                event.accepted = true;
                            }
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.alert_cpu")
                            elide: Text.ElideRight
                            palette.windowText: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                        }

                        EditableValue {
                            Layout.preferredWidth: Style.space(30)
                            Layout.alignment: Qt.AlignVCenter
                            slider: alertCpuSlider
                            hostWidget: root.hostWidget
                            settingKey: "alertCpu"
                            unit: " %"
                            foreground: Commons.Color.popups.text
                            fontFamily: Style.font.family
                            fontSize: Style.font.body
                        }

                        PanelSlider {
                            id: alertCpuSlider

                            Layout.preferredWidth: Style.space(162)
                            Layout.alignment: Qt.AlignVCenter
                            bar: root.hostBar
                            minimum: 1
                            maximum: root.hostWidget && root.hostWidget.globalCpuAccounting === "core" ? Math.max(100, (Number(Yassm.SystemMetrics.nproc) || 1) * 100) : 100
                            step: 1
                            integer: true
                            value: root.hostWidget ? root.hostWidget.alertCpu : 95

                            onReleased: function (value) {
                                if (root.hostWidget) {
                                    root.hostWidget.updateSetting("alertCpu", Math.round(value));
                                }
                            }
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                            onWheel: function (event) {
                                root.scrollPanel(event.angleDelta.y);
                                event.accepted = true;
                            }
                        }

                        Label {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.alert_load")
                            elide: Text.ElideRight
                            palette.windowText: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                        }

                        EditableValue {
                            Layout.preferredWidth: Style.space(30)
                            Layout.alignment: Qt.AlignVCenter
                            slider: alertLoadSlider
                            hostWidget: root.hostWidget
                            settingKey: "alertLoad"
                            unit: " %"
                            foreground: Commons.Color.popups.text
                            fontFamily: Style.font.family
                            fontSize: Style.font.body
                        }

                        PanelSlider {
                            id: alertLoadSlider

                            Layout.preferredWidth: Style.space(162)
                            Layout.alignment: Qt.AlignVCenter
                            bar: root.hostBar
                            minimum: 0
                            maximum: 200
                            step: 1
                            integer: true
                            value: root.hostWidget ? root.hostWidget.alertLoad : 95

                            onReleased: function (value) {
                                if (root.hostWidget) {
                                    root.hostWidget.updateSetting("alertLoad", Math.round(value));
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.topMargin: Style.space(12)
                    Layout.preferredHeight: 1
                    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Style.space(2)
                    Layout.bottomMargin: Style.space(2)
                    spacing: Style.space(4)

                    Text {
                        id: tooltipChevron

                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: Style.space(10)
                        text: String.fromCodePoint(root.openSection === "tooltip" ? 0xF0140 : 0xF0142)
                        color: tooltipChevronArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body

                        MouseArea {
                            id: tooltipChevronArea

                            anchors.fill: parent
                            anchors.margins: -Style.space(4)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSection("tooltip")
                        }
                    }

                    SettingsSectionHeader {
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSection("tooltip")
                        }
                        text: Yassm.I18n.t("settings.bar_tooltips")
                        foreground: Commons.Color.popups.text
                        fontFamily: Style.font.family
                    }

                    Item {
                        Layout.fillWidth: true
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: Style.space(18)
                    spacing: Style.space(4)
                    visible: root.openSection === "tooltip"


                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.toggleRowHeight
                        spacing: Style.space(6)

                        HoverHandler {
                            id: showTooltipsHover
                        }

                        YassmToolTip {
                            visible: showTooltipsHover.hovered
                            text: Yassm.I18n.t("settings.show_tooltips_tip")
                        }

                        CompactToggle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.toggleRowHeight
                            label: Yassm.I18n.t("settings.show_tooltips")
                            fontFamily: Style.font.family
                            titleSize: Style.font.body
                            foreground: Commons.Color.popups.text
                            checked: root.hostWidget ? root.hostWidget.showTooltips : false

                            onClicked: {
                                if (root.hostWidget) {
                                    root.hostWidget.updateSetting("showTooltips", !checked);
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Style.space(4)
                        visible: root.hostWidget ? root.hostWidget.showTooltips : true

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        Layout.rightMargin: Style.space(4)
                        spacing: Style.space(8)

                        Label {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.pin_button")
                            elide: Text.ElideRight
                            palette.windowText: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body

                            HoverHandler {
                                id: barPinButtonHover
                            }

                            YassmToolTip {
                                visible: barPinButtonHover.hovered
                                text: Yassm.I18n.t("settings.pin_button_tip")
                            }
                        }

                        Dropdown {
                            id: pinButtonDropdown

                            Layout.preferredWidth: Style.space(200)
                            Layout.alignment: Qt.AlignVCenter
                            value: root.hostWidget ? root.hostWidget.pinButton : "middle"
                            options: {
                                const settingsButton = root.hostWidget ? root.hostWidget.settingsButton : "right";
                                const all = [
                                    { value: "middle", label: Yassm.I18n.t("click.button_middle") },
                                    { value: "right", label: Yassm.I18n.t("click.button_right") },
                                    { value: "left", label: Yassm.I18n.t("click.button_left") },
                                    { value: "double", label: Yassm.I18n.t("click.button_double") }
                                ];

                                return all.filter(function (option) {
                                    if (option.value === "left" && (settingsButton === "left" || settingsButton === "double")) {
                                        return false;
                                    }

                                    if (option.value === "right" && settingsButton === "right") {
                                        return false;
                                    }

                                    if (option.value === "double" && (settingsButton === "double" || settingsButton === "left")) {
                                        return false;
                                    }

                                    return true;
                                });
                            }
                            foreground: Commons.Color.popups.text
                            background: Commons.Color.popups.background
                            fontFamily: Style.font.family

                            onChanged: function (value) {
                                if (root.hostWidget && value !== root.hostWidget.pinButton) {
                                    root.hostWidget.updateSetting("pinButton", value);
                                }

                                pinButtonDropdown.value = Qt.binding(function () {
                                    return root.hostWidget ? root.hostWidget.pinButton : "middle";
                                });
                            }
                        }
                    }

                    Repeater {
                        model: root.tooltipOptionRows

                        ColumnLayout {
                            id: tooltipModuleRow

                            required property var modelData
                            required property int index

                            Layout.fillWidth: true
                            spacing: Style.space(2)

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.preferredHeight: Style.space(32)
                                spacing: Style.space(8)

                                Text {
                                    Layout.preferredWidth: Style.space(10)
                                    Layout.alignment: Qt.AlignVCenter
                                    horizontalAlignment: Text.AlignHCenter
                                    text: String.fromCodePoint(root.tooltipOptionsShown(tooltipModuleRow.modelData.module) ? 0xF0140 : 0xF0142)
                                    color: tooltipOptionsToggle.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                                    font.family: Style.font.family
                                    font.pixelSize: Style.font.body

                                    MouseArea {
                                        id: tooltipOptionsToggle
                                        anchors.fill: parent
                                        anchors.margins: -Style.space(4)
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.toggleTooltipOptions(tooltipModuleRow.modelData.module)
                                    }
                                }

                                Label {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    text: String.fromCodePoint(tooltipModuleRow.modelData.icon) + "  " + tooltipModuleRow.modelData.label
                                    elide: Text.ElideRight
                                    palette.windowText: Commons.Color.popups.text
                                    font.family: Style.font.family
                                    font.pixelSize: Style.font.body

                                    MouseArea {
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.toggleTooltipOptions(tooltipModuleRow.modelData.module)
                                    }
                                }
                            }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.tooltipOptionsShown(tooltipModuleRow.modelData.module) && tooltipModuleRow.modelData.module === "cpu"
                            spacing: Style.space(4)

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: tooltipWidgetRowHint1
                                                    }
                                                    YassmToolTip {
                                                        visible: tooltipWidgetRowHint1.hovered
                                                        text: Yassm.I18n.t("settings.show_tooltip_widget_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.show_tooltip_widget")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.hostWidget ? root.hostWidget.tooltipModuleOn(tooltipModuleRow.modelData.module) : true

                                                        onClicked: {
                                                            if (root.hostWidget) {
                                                                root.hostWidget.setTooltipModule(tooltipModuleRow.modelData.module, !checked);
                                                            }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: Style.space(32)
                                                    spacing: Style.space(8)
                                                    HoverHandler {
                                                        id: tooltipCoreDisplayHover
                                                    }
                                                    YassmToolTip {
                                                        visible: tooltipCoreDisplayHover.hovered
                                                        text: Yassm.I18n.t("settings.core_display_tip")
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        Layout.alignment: Qt.AlignVCenter
                                                        text: Yassm.I18n.t("settings.core_display")
                                                        elide: Text.ElideRight
                                                        palette.windowText: Commons.Color.popups.text
                                                        font.family: Style.font.family
                                                        font.pixelSize: Style.font.body
                                                    }

                                                    Dropdown {
                                                        Layout.preferredWidth: Style.space(200)
                                                        Layout.alignment: Qt.AlignVCenter
                                                        value: root.hostWidget ? root.hostWidget.coreDisplay : "text"
                                                        options: [
                                                    { value: "text", label: Yassm.I18n.t("settings.core_text") },
                                                    { value: "pulse", label: Yassm.I18n.t("settings.core_pulse") }
                                                ]
                                                        foreground: Commons.Color.popups.text
                                                        background: Commons.Color.popups.background
                                                        fontFamily: Style.font.family

                                                        onChanged: function (value) {
                                                            if (root.hostWidget && value !== root.hostWidget.coreDisplay) {
                                                                root.hostWidget.updateSetting("coreDisplay", value);
                                                            }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: extendedModuleHint1
                                                    }
                                                    YassmToolTip {
                                                        visible: extendedModuleHint1.hovered
                                                        text: Yassm.I18n.t("settings.extended_modules_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.extended")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.extendedModuleOn("tooltip", "cpu")

                                                        onClicked: {
                                                            if (root.hostWidget) { root.setExtendedModule("tooltip", "cpu", !checked); }
                                                        }
                                                    }
                                                }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.tooltipOptionsShown(tooltipModuleRow.modelData.module) && tooltipModuleRow.modelData.module === "load"
                            spacing: Style.space(4)

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: tooltipWidgetRowHint2
                                                    }
                                                    YassmToolTip {
                                                        visible: tooltipWidgetRowHint2.hovered
                                                        text: Yassm.I18n.t("settings.show_tooltip_widget_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.show_tooltip_widget")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.hostWidget ? root.hostWidget.tooltipModuleOn(tooltipModuleRow.modelData.module) : true

                                                        onClicked: {
                                                            if (root.hostWidget) {
                                                                root.hostWidget.setTooltipModule(tooltipModuleRow.modelData.module, !checked);
                                                            }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: extendedModuleHint2
                                                    }
                                                    YassmToolTip {
                                                        visible: extendedModuleHint2.hovered
                                                        text: Yassm.I18n.t("settings.extended_modules_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.extended")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.extendedModuleOn("tooltip", "load")

                                                        onClicked: {
                                                            if (root.hostWidget) { root.setExtendedModule("tooltip", "load", !checked); }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(4)

                                                    Text {
                                                        Layout.alignment: Qt.AlignVCenter
                                                        Layout.preferredWidth: Style.space(10)
                                                        text: String.fromCodePoint(root.openSubsection === "loadOther" ? 0xF0140 : 0xF0142)
                                                        color: loadOtherHoverArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                                                        font.family: Style.font.family
                                                        font.pixelSize: Style.font.body

                                                        MouseArea {
                                                            id: loadOtherHoverArea
                                                            anchors.fill: parent
                                                            anchors.margins: -Style.space(4)
                                                            hoverEnabled: true
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: root.toggleSubsection("loadOther")
                                                        }
                                                    }

                                                    PanelSectionHeader {
                                                        text: Yassm.I18n.t("settings.load_other")
                                                        fontFamily: Style.font.family

                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: root.toggleSubsection("loadOther")
                                                        }

                                                        HoverHandler {
                                                            id: loadOtherHover
                                                        }

                                                        YassmToolTip {
                                                            visible: loadOtherHover.hovered
                                                            text: Yassm.I18n.t("settings.load_other_tip")
                                                        }
                                                    }

                                                    Item {
                                                        Layout.fillWidth: true
                                                    }
                                                }

                                                ColumnLayout {
                                                    objectName: "settingsSubmenu"
                                                    Layout.fillWidth: true
                                                    Layout.leftMargin: Style.space(18)
                                                    visible: root.openSection === "tooltip" && root.openSubsection === "loadOther"
                                                    spacing: Style.space(2)

                                                                            RowLayout {
                                                                                Layout.fillWidth: true
                                                                                Layout.preferredHeight: root.toggleRowHeight
                                                                                spacing: Style.space(6)
                                                                                CompactToggle {
                                                                                    Layout.fillWidth: true
                                                                                    Layout.preferredHeight: root.toggleRowHeight
                                                                                    label: Yassm.I18n.t("settings.load_systemd")
                                                                                    fontFamily: Style.font.family
                                                                                    titleSize: Style.font.body
                                                                                    foreground: Commons.Color.popups.text
                                                                                    checked: root.hostWidget ? root.hostWidget.loadOtherSystemd : false

                                                                                    onClicked: {
                                                                                        if (root.hostWidget) {
                                                                                            root.hostWidget.updateSetting("loadOtherSystemd", !checked);
                                                                                        }
                                                                                    }
                                                                                }
                                                                            }

                                                                            RowLayout {
                                                                                Layout.fillWidth: true
                                                                                Layout.preferredHeight: root.toggleRowHeight
                                                                                spacing: Style.space(6)
                                                                                CompactToggle {
                                                                                    Layout.fillWidth: true
                                                                                    Layout.preferredHeight: root.toggleRowHeight
                                                                                    label: Yassm.I18n.t("title.cpu")
                                                                                    fontFamily: Style.font.family
                                                                                    titleSize: Style.font.body
                                                                                    foreground: Commons.Color.popups.text
                                                                                    checked: root.hostWidget ? root.hostWidget.loadOtherCpu : false

                                                                                    onClicked: {
                                                                                        if (root.hostWidget) {
                                                                                            root.hostWidget.updateSetting("loadOtherCpu", !checked);
                                                                                        }
                                                                                    }
                                                                                }
                                                                            }

                                                                            RowLayout {
                                                                                Layout.fillWidth: true
                                                                                Layout.preferredHeight: root.toggleRowHeight
                                                                                spacing: Style.space(6)
                                                                                CompactToggle {
                                                                                    Layout.fillWidth: true
                                                                                    Layout.preferredHeight: root.toggleRowHeight
                                                                                    label: Yassm.I18n.t("title.gpu")
                                                                                    fontFamily: Style.font.family
                                                                                    titleSize: Style.font.body
                                                                                    foreground: Commons.Color.popups.text
                                                                                    checked: root.hostWidget ? root.hostWidget.loadOtherGpu : false

                                                                                    onClicked: {
                                                                                        if (root.hostWidget) {
                                                                                            root.hostWidget.updateSetting("loadOtherGpu", !checked);
                                                                                        }
                                                                                    }
                                                                                }
                                                                            }

                                                                            RowLayout {
                                                                                Layout.fillWidth: true
                                                                                Layout.preferredHeight: root.toggleRowHeight
                                                                                spacing: Style.space(6)
                                                                                CompactToggle {
                                                                                    Layout.fillWidth: true
                                                                                    Layout.preferredHeight: root.toggleRowHeight
                                                                                    label: Yassm.I18n.t("title.disk")
                                                                                    fontFamily: Style.font.family
                                                                                    titleSize: Style.font.body
                                                                                    foreground: Commons.Color.popups.text
                                                                                    checked: root.hostWidget ? root.hostWidget.loadOtherDisk : false

                                                                                    onClicked: {
                                                                                        if (root.hostWidget) {
                                                                                            root.hostWidget.updateSetting("loadOtherDisk", !checked);
                                                                                        }
                                                                                    }
                                                                                }
                                                                            }

                                                                            RowLayout {
                                                                                Layout.fillWidth: true
                                                                                Layout.preferredHeight: root.toggleRowHeight
                                                                                spacing: Style.space(6)
                                                                                CompactToggle {
                                                                                    Layout.fillWidth: true
                                                                                    Layout.preferredHeight: root.toggleRowHeight
                                                                                    label: Yassm.I18n.t("title.ram")
                                                                                    fontFamily: Style.font.family
                                                                                    titleSize: Style.font.body
                                                                                    foreground: Commons.Color.popups.text
                                                                                    checked: root.hostWidget ? root.hostWidget.loadOtherRam : false

                                                                                    onClicked: {
                                                                                        if (root.hostWidget) {
                                                                                            root.hostWidget.updateSetting("loadOtherRam", !checked);
                                                                                        }
                                                                                    }
                                                                                }
                                                                            }

                                                                            RowLayout {
                                                                                Layout.fillWidth: true
                                                                                Layout.preferredHeight: root.toggleRowHeight
                                                                                spacing: Style.space(6)
                                                                                CompactToggle {
                                                                                    Layout.fillWidth: true
                                                                                    Layout.preferredHeight: root.toggleRowHeight
                                                                                    label: Yassm.I18n.t("title.swap")
                                                                                    fontFamily: Style.font.family
                                                                                    titleSize: Style.font.body
                                                                                    foreground: Commons.Color.popups.text
                                                                                    checked: root.hostWidget ? root.hostWidget.loadOtherSwap : false

                                                                                    onClicked: {
                                                                                        if (root.hostWidget) {
                                                                                            root.hostWidget.updateSetting("loadOtherSwap", !checked);
                                                                                        }
                                                                                    }
                                                                                }
                                                                            }

                                                                            RowLayout {
                                                                                Layout.fillWidth: true
                                                                                Layout.preferredHeight: root.toggleRowHeight
                                                                                spacing: Style.space(6)
                                                                                CompactToggle {
                                                                                    Layout.fillWidth: true
                                                                                    Layout.preferredHeight: root.toggleRowHeight
                                                                                    label: Yassm.I18n.t("title.net")
                                                                                    fontFamily: Style.font.family
                                                                                    titleSize: Style.font.body
                                                                                    foreground: Commons.Color.popups.text
                                                                                    checked: root.hostWidget ? root.hostWidget.loadOtherNet : false

                                                                                    onClicked: {
                                                                                        if (root.hostWidget) {
                                                                                            root.hostWidget.updateSetting("loadOtherNet", !checked);
                                                                                        }
                                                                                    }
                                                                                }
                                                                            }

                                                                            RowLayout {
                                                                                Layout.fillWidth: true
                                                                                Layout.preferredHeight: root.toggleRowHeight
                                                                                spacing: Style.space(6)
                                                                                CompactToggle {
                                                                                    Layout.fillWidth: true
                                                                                    Layout.preferredHeight: root.toggleRowHeight
                                                                                    label: Yassm.I18n.t("settings.load_tasks")
                                                                                    fontFamily: Style.font.family
                                                                                    titleSize: Style.font.body
                                                                                    foreground: Commons.Color.popups.text
                                                                                    checked: root.hostWidget ? root.hostWidget.loadOtherTasks : false

                                                                                    onClicked: {
                                                                                        if (root.hostWidget) {
                                                                                            root.hostWidget.updateSetting("loadOtherTasks", !checked);
                                                                                        }
                                                                                    }
                                                                                }
                                                                            }

                                                                            RowLayout {
                                                                                Layout.fillWidth: true
                                                                                Layout.preferredHeight: root.toggleRowHeight
                                                                                spacing: Style.space(6)
                                                                                HoverHandler {
                                                                                    id: loadStatsHover
                                                                                }
                                                                                YassmToolTip {
                                                                                    visible: loadStatsHover.hovered
                                                                                    text: Yassm.I18n.t("settings.load_stats_tip")
                                                                                }
                                                                                CompactToggle {
                                                                                    Layout.fillWidth: true
                                                                                    Layout.preferredHeight: root.toggleRowHeight
                                                                                    label: Yassm.I18n.t("settings.load_stats")
                                                                                    fontFamily: Style.font.family
                                                                                    titleSize: Style.font.body
                                                                                    foreground: Commons.Color.popups.text
                                                                                    enabled: root.hostWidget ? root.hostWidget.loadStatsAvailable : false
                                                                                    checked: root.hostWidget ? root.hostWidget.loadStats : false

                                                                                    onClicked: {
                                                                                        if (root.hostWidget && root.hostWidget.loadStatsAvailable) {
                                                                                            root.hostWidget.updateSetting("loadStats", !checked);
                                                                                        }
                                                                                    }
                                                                                }
                                                                            }

                                                                            RowLayout {
                                                                                Layout.fillWidth: true
                                                                                Layout.preferredHeight: Style.space(32)
                                                                                spacing: Style.space(8)
                                                                                visible: root.hostWidget ? (root.hostWidget.loadStatsAvailable === true && root.hostWidget.loadStats === true) : false
                                                                                HoverHandler {
                                                                                    id: loadStatsDisplayHover
                                                                                }
                                                                                YassmToolTip {
                                                                                    visible: loadStatsDisplayHover.hovered
                                                                                    text: Yassm.I18n.t("settings.load_stats_display_tip")
                                                                                }
                                                                                Label {
                                                                                    Layout.fillWidth: true
                                                                                    Layout.alignment: Qt.AlignVCenter
                                                                                    text: Yassm.I18n.t("settings.load_stats_display")
                                                                                    elide: Text.ElideRight
                                                                                    palette.windowText: Commons.Color.popups.text
                                                                                    font.family: Style.font.family
                                                                                    font.pixelSize: Style.font.body
                                                                                }

                                                                                Dropdown {
                                                                                    Layout.preferredWidth: Style.space(200)
                                                                                    Layout.alignment: Qt.AlignVCenter
                                                                                    value: root.hostWidget ? root.hostWidget.loadStatsDisplay : "graph"
                                                                                    options: [
                                                                                { value: "graph", label: Yassm.I18n.t("settings.load_stats_graph") },
                                                                                { value: "table", label: Yassm.I18n.t("settings.load_stats_table") }
                                                                            ]
                                                                                    foreground: Commons.Color.popups.text
                                                                                    background: Commons.Color.popups.background
                                                                                    fontFamily: Style.font.family

                                                                                    onChanged: function (value) {
                                                                                        if (root.hostWidget && value !== root.hostWidget.loadStatsDisplay) {
                                                                                            root.hostWidget.updateSetting("loadStatsDisplay", value);
                                                                                        }
                                                                                    }
                                                                                }
                                                                            }

                                                                            RowLayout {
                                                                                Layout.fillWidth: true
                                                                                Layout.preferredHeight: root.toggleRowHeight
                                                                                spacing: Style.space(6)
                                                                                CompactToggle {
                                                                                    Layout.fillWidth: true
                                                                                    Layout.preferredHeight: root.toggleRowHeight
                                                                                    label: Yassm.I18n.t("settings.load_top_cpu")
                                                                                    fontFamily: Style.font.family
                                                                                    titleSize: Style.font.body
                                                                                    foreground: Commons.Color.popups.text
                                                                                    checked: root.hostWidget ? root.hostWidget.loadTopCpu : false

                                                                                    onClicked: {
                                                                                        if (root.hostWidget) { root.hostWidget.updateSetting("loadTopCpu", !checked); }
                                                                                    }
                                                                                }
                                                                            }

                                                                            RowLayout {
                                                                                Layout.fillWidth: true
                                                                                Layout.preferredHeight: root.toggleRowHeight
                                                                                spacing: Style.space(6)
                                                                                CompactToggle {
                                                                                    Layout.fillWidth: true
                                                                                    Layout.preferredHeight: root.toggleRowHeight
                                                                                    label: Yassm.I18n.t("settings.load_top_ram")
                                                                                    fontFamily: Style.font.family
                                                                                    titleSize: Style.font.body
                                                                                    foreground: Commons.Color.popups.text
                                                                                    checked: root.hostWidget ? root.hostWidget.loadTopRam : false

                                                                                    onClicked: {
                                                                                        if (root.hostWidget) { root.hostWidget.updateSetting("loadTopRam", !checked); }
                                                                                    }
                                                                                }
                                                                            }
                                                }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.tooltipOptionsShown(tooltipModuleRow.modelData.module) && tooltipModuleRow.modelData.module === "memory"
                            spacing: Style.space(4)

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: tooltipWidgetRowHint3
                                                    }
                                                    YassmToolTip {
                                                        visible: tooltipWidgetRowHint3.hovered
                                                        text: Yassm.I18n.t("settings.show_tooltip_widget_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.show_tooltip_widget")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.hostWidget ? root.hostWidget.tooltipModuleOn(tooltipModuleRow.modelData.module) : true

                                                        onClicked: {
                                                            if (root.hostWidget) {
                                                                root.hostWidget.setTooltipModule(tooltipModuleRow.modelData.module, !checked);
                                                            }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: swapInRamHover
                                                    }
                                                    YassmToolTip {
                                                        visible: swapInRamHover.hovered
                                                        text: Yassm.I18n.t("settings.swap_in_ram_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.swap_in_ram")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.hostWidget ? root.hostWidget.swapInRam : false

                                                        onClicked: {
                                                            if (root.hostWidget) { root.hostWidget.updateSetting("swapInRam", !checked); }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: extendedModuleHint3
                                                    }
                                                    YassmToolTip {
                                                        visible: extendedModuleHint3.hovered
                                                        text: Yassm.I18n.t("settings.extended_modules_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.extended")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.extendedModuleOn("tooltip", "memory")

                                                        onClicked: {
                                                            if (root.hostWidget) { root.setExtendedModule("tooltip", "memory", !checked); }
                                                        }
                                                    }
                                                }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.tooltipOptionsShown(tooltipModuleRow.modelData.module) && tooltipModuleRow.modelData.module === "swap"
                            spacing: Style.space(4)

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: tooltipWidgetRowHint4
                                                    }
                                                    YassmToolTip {
                                                        visible: tooltipWidgetRowHint4.hovered
                                                        text: Yassm.I18n.t("settings.show_tooltip_widget_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.show_tooltip_widget")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.hostWidget ? root.hostWidget.tooltipModuleOn(tooltipModuleRow.modelData.module) : true

                                                        onClicked: {
                                                            if (root.hostWidget) {
                                                                root.hostWidget.setTooltipModule(tooltipModuleRow.modelData.module, !checked);
                                                            }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: extendedModuleHint4
                                                    }
                                                    YassmToolTip {
                                                        visible: extendedModuleHint4.hovered
                                                        text: Yassm.I18n.t("settings.extended_modules_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.extended")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.extendedModuleOn("tooltip", "swap")

                                                        onClicked: {
                                                            if (root.hostWidget) { root.setExtendedModule("tooltip", "swap", !checked); }
                                                        }
                                                    }
                                                }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.tooltipOptionsShown(tooltipModuleRow.modelData.module) && tooltipModuleRow.modelData.module === "gpu"
                            spacing: Style.space(4)

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: tooltipWidgetRowHint5
                                                    }
                                                    YassmToolTip {
                                                        visible: tooltipWidgetRowHint5.hovered
                                                        text: Yassm.I18n.t("settings.show_tooltip_widget_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.show_tooltip_widget")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.hostWidget ? root.hostWidget.tooltipModuleOn(tooltipModuleRow.modelData.module) : true

                                                        onClicked: {
                                                            if (root.hostWidget) {
                                                                root.hostWidget.setTooltipModule(tooltipModuleRow.modelData.module, !checked);
                                                            }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: extendedModuleHint5
                                                    }
                                                    YassmToolTip {
                                                        visible: extendedModuleHint5.hovered
                                                        text: Yassm.I18n.t("settings.extended_modules_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.extended")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.extendedModuleOn("tooltip", "gpu")

                                                        onClicked: {
                                                            if (root.hostWidget) { root.setExtendedModule("tooltip", "gpu", !checked); }
                                                        }
                                                    }
                                                }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.tooltipOptionsShown(tooltipModuleRow.modelData.module) && tooltipModuleRow.modelData.module === "disk"
                            spacing: Style.space(4)

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: tooltipWidgetRowHint6
                                                    }
                                                    YassmToolTip {
                                                        visible: tooltipWidgetRowHint6.hovered
                                                        text: Yassm.I18n.t("settings.show_tooltip_widget_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.show_tooltip_widget")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.hostWidget ? root.hostWidget.tooltipModuleOn(tooltipModuleRow.modelData.module) : true

                                                        onClicked: {
                                                            if (root.hostWidget) {
                                                                root.hostWidget.setTooltipModule(tooltipModuleRow.modelData.module, !checked);
                                                            }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: extendedModuleHint6
                                                    }
                                                    YassmToolTip {
                                                        visible: extendedModuleHint6.hovered
                                                        text: Yassm.I18n.t("settings.extended_modules_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.extended")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.extendedModuleOn("tooltip", "disk")

                                                        onClicked: {
                                                            if (root.hostWidget) { root.setExtendedModule("tooltip", "disk", !checked); }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: Style.space(32)
                                                    spacing: Style.space(8)
                                                    visible: root.hostWidget ? root.hostWidget.setting("showGraphs", true) : true
                                                    WheelHandler {
                                                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                        onWheel: function (event) {
                                                            root.scrollPanel(event.angleDelta.y);
                                                            event.accepted = true;
                                                        }
                                                    }
                                                    HoverHandler {
                                                        id: diskPlotHover
                                                    }
                                                    YassmToolTip {
                                                        visible: diskPlotHover.hovered
                                                        text: Yassm.I18n.t("settings.disk_plot_tip")
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        Layout.alignment: Qt.AlignVCenter
                                                        text: Yassm.I18n.t("settings.disk_plot")
                                                        elide: Text.ElideRight
                                                        palette.windowText: Commons.Color.popups.text
                                                        font.family: Style.font.family
                                                        font.pixelSize: Style.font.body
                                                    }

                                                    Dropdown {
                                                        Layout.preferredWidth: Style.space(200)
                                                        Layout.alignment: Qt.AlignVCenter
                                                        value: root.hostWidget ? root.hostWidget.diskPlot : "stacked"
                                                        options: [
                                                    { value: "stacked", label: Yassm.I18n.t("settings.disk_plot_stacked") },
                                                    { value: "mirror", label: Yassm.I18n.t("settings.disk_plot_mirror") }
                                                ]
                                                        foreground: Commons.Color.popups.text
                                                        background: Commons.Color.popups.background
                                                        fontFamily: Style.font.family

                                                        onChanged: function (value) {
                                                            if (root.hostWidget && value !== root.hostWidget.diskPlot) {
                                                                root.hostWidget.updateSetting("diskPlot", value);
                                                            }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: Style.space(32)
                                                    spacing: Style.space(8)
                                                    visible: root.hostWidget ? root.hostWidget.setting("showGraphs", true) : true
                                                    WheelHandler {
                                                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                        onWheel: function (event) {
                                                            root.scrollPanel(event.angleDelta.y);
                                                            event.accepted = true;
                                                        }
                                                    }
                                                    HoverHandler {
                                                        id: diskRateScaleHover
                                                    }
                                                    YassmToolTip {
                                                        visible: diskRateScaleHover.hovered
                                                        text: Yassm.I18n.t("settings.disk_rate_scale_tip")
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        Layout.alignment: Qt.AlignVCenter
                                                        text: Yassm.I18n.t("settings.disk_rate_scale")
                                                        elide: Text.ElideRight
                                                        palette.windowText: Commons.Color.popups.text
                                                        font.family: Style.font.family
                                                        font.pixelSize: Style.font.body
                                                    }

                                                    Dropdown {
                                                        Layout.preferredWidth: Style.space(200)
                                                        Layout.alignment: Qt.AlignVCenter
                                                        value: root.hostWidget ? root.hostWidget.diskRateScale : "log"
                                                        options: [
                                                    { value: "log", label: Yassm.I18n.t("settings.rate_log") },
                                                    { value: "linear", label: Yassm.I18n.t("settings.rate_linear") }
                                                ]
                                                        foreground: Commons.Color.popups.text
                                                        background: Commons.Color.popups.background
                                                        fontFamily: Style.font.family

                                                        onChanged: function (value) {
                                                            if (root.hostWidget && value !== root.hostWidget.diskRateScale) {
                                                                root.hostWidget.updateSetting("diskRateScale", value);
                                                            }
                                                        }
                                                    }
                                                }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.tooltipOptionsShown(tooltipModuleRow.modelData.module) && tooltipModuleRow.modelData.module === "net"
                            spacing: Style.space(4)

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: tooltipWidgetRowHint7
                                                    }
                                                    YassmToolTip {
                                                        visible: tooltipWidgetRowHint7.hovered
                                                        text: Yassm.I18n.t("settings.show_tooltip_widget_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.show_tooltip_widget")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.hostWidget ? root.hostWidget.tooltipModuleOn(tooltipModuleRow.modelData.module) : true

                                                        onClicked: {
                                                            if (root.hostWidget) {
                                                                root.hostWidget.setTooltipModule(tooltipModuleRow.modelData.module, !checked);
                                                            }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: extendedModuleHint7
                                                    }
                                                    YassmToolTip {
                                                        visible: extendedModuleHint7.hovered
                                                        text: Yassm.I18n.t("settings.extended_modules_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.extended")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.extendedModuleOn("tooltip", "net")

                                                        onClicked: {
                                                            if (root.hostWidget) { root.setExtendedModule("tooltip", "net", !checked); }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    visible: root.barNetBubble
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.mask_addresses")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.hostWidget ? root.hostWidget.setting("maskAddresses", true) === true : true

                                                        onClicked: {
                                                            if (root.hostWidget) { root.hostWidget.updateSetting("maskAddresses", !checked); }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: Style.space(32)
                                                    spacing: Style.space(8)
                                                    visible: root.hostWidget ? root.hostWidget.setting("showGraphs", true) : true
                                                    WheelHandler {
                                                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                        onWheel: function (event) {
                                                            root.scrollPanel(event.angleDelta.y);
                                                            event.accepted = true;
                                                        }
                                                    }
                                                    HoverHandler {
                                                        id: netPlotHover
                                                    }
                                                    YassmToolTip {
                                                        visible: netPlotHover.hovered
                                                        text: Yassm.I18n.t("settings.net_plot_tip")
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        Layout.alignment: Qt.AlignVCenter
                                                        text: Yassm.I18n.t("settings.net_plot")
                                                        elide: Text.ElideRight
                                                        palette.windowText: Commons.Color.popups.text
                                                        font.family: Style.font.family
                                                        font.pixelSize: Style.font.body
                                                    }

                                                    Dropdown {
                                                        Layout.preferredWidth: Style.space(200)
                                                        Layout.alignment: Qt.AlignVCenter
                                                        value: root.hostWidget ? root.hostWidget.netPlot : "stacked"
                                                        options: [
                                                    { value: "stacked", label: Yassm.I18n.t("settings.net_plot_stacked") },
                                                    { value: "mirror", label: Yassm.I18n.t("settings.net_plot_mirror") }
                                                ]
                                                        foreground: Commons.Color.popups.text
                                                        background: Commons.Color.popups.background
                                                        fontFamily: Style.font.family

                                                        onChanged: function (value) {
                                                            if (root.hostWidget && value !== root.hostWidget.netPlot) {
                                                                root.hostWidget.updateSetting("netPlot", value);
                                                            }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: Style.space(32)
                                                    spacing: Style.space(8)
                                                    visible: root.hostWidget ? root.hostWidget.setting("showGraphs", true) : true
                                                    WheelHandler {
                                                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                        onWheel: function (event) {
                                                            root.scrollPanel(event.angleDelta.y);
                                                            event.accepted = true;
                                                        }
                                                    }
                                                    HoverHandler {
                                                        id: netRateScaleHover
                                                    }
                                                    YassmToolTip {
                                                        visible: netRateScaleHover.hovered
                                                        text: Yassm.I18n.t("settings.net_rate_scale_tip")
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        Layout.alignment: Qt.AlignVCenter
                                                        text: Yassm.I18n.t("settings.net_rate_scale")
                                                        elide: Text.ElideRight
                                                        palette.windowText: Commons.Color.popups.text
                                                        font.family: Style.font.family
                                                        font.pixelSize: Style.font.body
                                                    }

                                                    Dropdown {
                                                        Layout.preferredWidth: Style.space(200)
                                                        Layout.alignment: Qt.AlignVCenter
                                                        value: root.hostWidget ? root.hostWidget.netRateScale : "log"
                                                        options: [
                                                    { value: "log", label: Yassm.I18n.t("settings.rate_log") },
                                                    { value: "linear", label: Yassm.I18n.t("settings.rate_linear") }
                                                ]
                                                        foreground: Commons.Color.popups.text
                                                        background: Commons.Color.popups.background
                                                        fontFamily: Style.font.family

                                                        onChanged: function (value) {
                                                            if (root.hostWidget && value !== root.hostWidget.netRateScale) {
                                                                root.hostWidget.updateSetting("netRateScale", value);
                                                            }
                                                        }
                                                    }
                                                }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.tooltipOptionsShown(tooltipModuleRow.modelData.module) && tooltipModuleRow.modelData.module === "temp"
                            spacing: Style.space(4)

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: tooltipWidgetRowHint8
                                                    }
                                                    YassmToolTip {
                                                        visible: tooltipWidgetRowHint8.hovered
                                                        text: Yassm.I18n.t("settings.show_tooltip_widget_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.show_tooltip_widget")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.hostWidget ? root.hostWidget.tooltipModuleOn(tooltipModuleRow.modelData.module) : true

                                                        onClicked: {
                                                            if (root.hostWidget) {
                                                                root.hostWidget.setTooltipModule(tooltipModuleRow.modelData.module, !checked);
                                                            }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: Style.space(32)
                                                    spacing: Style.space(8)
                                                    WheelHandler {
                                                        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                        onWheel: function (event) {
                                                            root.scrollPanel(event.angleDelta.y);
                                                            event.accepted = true;
                                                        }
                                                    }
                                                    HoverHandler {
                                                        id: barSensorsHover
                                                    }
                                                    YassmToolTip {
                                                        visible: barSensorsHover.hovered
                                                        text: Yassm.I18n.t("settings.bar_sensors_tip")
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true
                                                        Layout.alignment: Qt.AlignVCenter
                                                        text: Yassm.I18n.t("settings.bar_sensors")
                                                        elide: Text.ElideRight
                                                        palette.windowText: Commons.Color.popups.text
                                                        font.family: Style.font.family
                                                        font.pixelSize: Style.font.body
                                                    }

                                                    EditableValue {
                                                        Layout.preferredWidth: Style.space(30)
                                                        Layout.alignment: Qt.AlignVCenter
                                                        slider: barSensorsSlider
                                                        hostWidget: root.hostWidget
                                                        settingKey: "sensorCount"
                                                        zeroLabel: Yassm.I18n.t("settings.bar_sensors_all")
                                                        foreground: Commons.Color.popups.text
                                                        fontFamily: Style.font.family
                                                        fontSize: Style.font.body
                                                    }

                                                    PanelSlider {
                                                        id: barSensorsSlider

                                                        Layout.preferredWidth: Style.space(162)
                                                        Layout.alignment: Qt.AlignVCenter
                                                        bar: root.hostBar
                                                        minimum: 0
                                                        maximum: 10
                                                        step: 1
                                                        integer: true
                                                        value: root.hostWidget ? root.hostWidget.sensorCount : 0

                                                        onReleased: function (value) {
                                                            if (root.hostWidget && Number.isFinite(Number(value))) {
                                                                root.hostWidget.updateSetting("sensorCount", Math.round(value));
                                                            }
                                                        }
                                                    }
                                                }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.tooltipOptionsShown(tooltipModuleRow.modelData.module) && tooltipModuleRow.modelData.module === "power"
                            spacing: Style.space(4)

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: tooltipWidgetRowHint9
                                                    }
                                                    YassmToolTip {
                                                        visible: tooltipWidgetRowHint9.hovered
                                                        text: Yassm.I18n.t("settings.show_tooltip_widget_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.show_tooltip_widget")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.hostWidget ? root.hostWidget.tooltipModuleOn(tooltipModuleRow.modelData.module) : true

                                                        onClicked: {
                                                            if (root.hostWidget) {
                                                                root.hostWidget.setTooltipModule(tooltipModuleRow.modelData.module, !checked);
                                                            }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: extendedModuleHint8
                                                    }
                                                    YassmToolTip {
                                                        visible: extendedModuleHint8.hovered
                                                        text: Yassm.I18n.t("settings.extended_modules_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.extended")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.extendedModuleOn("tooltip", "power")

                                                        onClicked: {
                                                            if (root.hostWidget) { root.setExtendedModule("tooltip", "power", !checked); }
                                                        }
                                                    }
                                                }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.tooltipOptionsShown(tooltipModuleRow.modelData.module) && tooltipModuleRow.modelData.module === "packages"
                            spacing: Style.space(4)

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: tooltipWidgetRowHint10
                                                    }
                                                    YassmToolTip {
                                                        visible: tooltipWidgetRowHint10.hovered
                                                        text: Yassm.I18n.t("settings.show_tooltip_widget_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.show_tooltip_widget")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.hostWidget ? root.hostWidget.tooltipModuleOn(tooltipModuleRow.modelData.module) : true

                                                        onClicked: {
                                                            if (root.hostWidget) {
                                                                root.hostWidget.setTooltipModule(tooltipModuleRow.modelData.module, !checked);
                                                            }
                                                        }
                                                    }
                                                }

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: extendedModuleHint9
                                                    }
                                                    YassmToolTip {
                                                        visible: extendedModuleHint9.hovered
                                                        text: Yassm.I18n.t("settings.extended_modules_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.extended")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.extendedModuleOn("tooltip", "packages")

                                                        onClicked: {
                                                            if (root.hostWidget) { root.setExtendedModule("tooltip", "packages", !checked); }
                                                        }
                                                    }
                                                }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.tooltipOptionsShown(tooltipModuleRow.modelData.module) && tooltipModuleRow.modelData.module === "uptime"
                            spacing: Style.space(4)

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: tooltipWidgetRowHint11
                                                    }
                                                    YassmToolTip {
                                                        visible: tooltipWidgetRowHint11.hovered
                                                        text: Yassm.I18n.t("settings.show_tooltip_widget_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.show_tooltip_widget")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.hostWidget ? root.hostWidget.tooltipModuleOn(tooltipModuleRow.modelData.module) : true

                                                        onClicked: {
                                                            if (root.hostWidget) {
                                                                root.hostWidget.setTooltipModule(tooltipModuleRow.modelData.module, !checked);
                                                            }
                                                        }
                                                    }
                                                }

                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.tooltipOptionsShown(tooltipModuleRow.modelData.module) && tooltipModuleRow.modelData.module === "alerts"
                            spacing: Style.space(4)

                                                RowLayout {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    spacing: Style.space(6)
                                                    HoverHandler {
                                                        id: tooltipWidgetRowHint12
                                                    }
                                                    YassmToolTip {
                                                        visible: tooltipWidgetRowHint12.hovered
                                                        text: Yassm.I18n.t("settings.show_tooltip_widget_tip")
                                                    }
                                                    CompactToggle {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        label: Yassm.I18n.t("settings.show_tooltip_widget")
                                                        fontFamily: Style.font.family
                                                        titleSize: Style.font.body
                                                        foreground: Commons.Color.popups.text
                                                        checked: root.hostWidget ? root.hostWidget.tooltipModuleOn(tooltipModuleRow.modelData.module) : true

                                                        onClicked: {
                                                            if (root.hostWidget) {
                                                                root.hostWidget.setTooltipModule(tooltipModuleRow.modelData.module, !checked);
                                                            }
                                                        }
                                                    }
                                                }

                        }

                    }

                    }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.toggleRowHeight
                            spacing: Style.space(4)

                            Text {
                                Layout.alignment: Qt.AlignVCenter
                                Layout.preferredWidth: Style.space(10)
                                text: String.fromCodePoint(root.openSubsection === "tooltipProcesses" ? 0xF0140 : 0xF0142)
                                color: tooltipProcessesArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                                font.family: Style.font.family
                                font.pixelSize: Style.font.body

                                MouseArea {
                                    id: tooltipProcessesArea
                                    anchors.fill: parent
                                    anchors.margins: -Style.space(4)
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.toggleSubsection("tooltipProcesses")
                                }
                            }

                            PanelSectionHeader {
                                text: Yassm.I18n.t("settings.tooltip_processes")
                                fontFamily: Style.font.family

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.toggleSubsection("tooltipProcesses")
                                }
                            }

                            Item {
                                Layout.fillWidth: true
                            }
                        }

                        ColumnLayout {
                            objectName: "settingsSubmenu"
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.openSection === "tooltip" && root.openSubsection === "tooltipProcesses"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        WheelHandler {
                                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                            onWheel: function (event) {
                                                                root.scrollPanel(event.angleDelta.y);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                        HoverHandler {
                                                            id: processModeHover
                                                        }
                                                        YassmToolTip {
                                                            visible: processModeHover.hovered
                                                            text: Yassm.I18n.t("settings.process_mode_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.process_mode")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        Dropdown {
                                                            Layout.preferredWidth: Style.space(200)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            value: root.hostWidget ? root.hostWidget.processMode : "process"
                                                            options: [
                                                        { value: "process", label: Yassm.I18n.t("settings.process_mode_process") },
                                                        { value: "app", label: Yassm.I18n.t("settings.process_mode_app") }
                                                    ]
                                                            foreground: Commons.Color.popups.text
                                                            background: Commons.Color.popups.background
                                                            fontFamily: Style.font.family

                                                            onChanged: function (value) {
                                                                if (root.hostWidget && value !== root.hostWidget.processMode) {
                                                                    root.hostWidget.updateSetting("processMode", value);
                                                                }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        WheelHandler {
                                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                            onWheel: function (event) {
                                                                root.scrollPanel(event.angleDelta.y);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                        HoverHandler {
                                                            id: maxProcessesHover
                                                        }
                                                        YassmToolTip {
                                                            visible: maxProcessesHover.hovered
                                                            text: Yassm.I18n.t("settings.processes_shown_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.processes_shown")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        EditableValue {
                                                            Layout.preferredWidth: Style.space(30)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            slider: maxProcessesSlider
                                                            hostWidget: root.hostWidget
                                                            settingKey: "maxProcesses"
                                                            foreground: Commons.Color.popups.text
                                                            fontFamily: Style.font.family
                                                            fontSize: Style.font.body
                                                        }

                                                        PanelSlider {
                                                            id: maxProcessesSlider

                                                            Layout.preferredWidth: Style.space(162)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            bar: root.hostBar
                                                            minimum: 1
                                                            maximum: 30
                                                            step: 1
                                                            integer: true
                                                            value: root.hostWidget ? root.hostWidget.maxProcesses : 10

                                                            onReleased: function (value) {
                                                                if (root.hostWidget) { root.hostWidget.updateSetting("maxProcesses", Math.round(value)); }
                                                            }
                                                        }
                                                    }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.toggleRowHeight
                            spacing: Style.space(4)

                            Text {
                                Layout.alignment: Qt.AlignVCenter
                                Layout.preferredWidth: Style.space(10)
                                text: String.fromCodePoint(root.openSubsection === "tooltipContent" ? 0xF0140 : 0xF0142)
                                color: tooltipContentArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                                font.family: Style.font.family
                                font.pixelSize: Style.font.body

                                MouseArea {
                                    id: tooltipContentArea
                                    anchors.fill: parent
                                    anchors.margins: -Style.space(4)
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.toggleSubsection("tooltipContent")
                                }
                            }

                            PanelSectionHeader {
                                text: Yassm.I18n.t("settings.tooltip_content")
                                fontFamily: Style.font.family

                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.toggleSubsection("tooltipContent")
                                }
                            }

                            Item {
                                Layout.fillWidth: true
                            }
                        }

                        ColumnLayout {
                            objectName: "settingsSubmenu"
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.openSection === "tooltip" && root.openSubsection === "tooltipContent"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: graphsBarHint
                                                        }
                                                        YassmToolTip {
                                                            visible: graphsBarHint.hovered
                                                            text: Yassm.I18n.t("settings.graphs_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.graphs_bar")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.hostWidget ? root.hostWidget.setting("showGraphs", true) : true

                                                            onClicked: {
                                                                if (root.hostWidget) { root.hostWidget.updateSetting("showGraphs", !checked); }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        visible: root.hostWidget ? root.hostWidget.setting("showGraphs", true) : true
                                                        WheelHandler {
                                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                            onWheel: function (event) {
                                                                root.scrollPanel(event.angleDelta.y);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                        HoverHandler {
                                                            id: graphRowsHover
                                                        }
                                                        YassmToolTip {
                                                            visible: graphRowsHover.hovered
                                                            text: Yassm.I18n.t("settings.graph_rows_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.graph_rows")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        Dropdown {
                                                            Layout.preferredWidth: Style.space(200)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            value: root.hostWidget ? String(root.hostWidget.graphRows) : "4"
                                                            options: [
                                                        { value: "2", label: "2" }, { value: "4", label: "4" }, { value: "6", label: "6" },
                                                        { value: "8", label: "8" }, { value: "10", label: "10" }
                                                    ]
                                                            foreground: Commons.Color.popups.text
                                                            background: Commons.Color.popups.background
                                                            fontFamily: Style.font.family

                                                            onChanged: function (value) {
                                                                if (root.hostWidget && Number(value) !== root.hostWidget.graphRows) {
                                                                    root.hostWidget.updateSetting("graphRows", Number(value));
                                                                }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        visible: root.hostWidget ? root.hostWidget.setting("showGraphs", true) : true
                                                        WheelHandler {
                                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                            onWheel: function (event) {
                                                                root.scrollPanel(event.angleDelta.y);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                        HoverHandler {
                                                            id: graphScaleHover
                                                        }
                                                        YassmToolTip {
                                                            visible: graphScaleHover.hovered
                                                            text: Yassm.I18n.t("settings.graph_scale_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.graph_scale")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        Dropdown {
                                                            Layout.preferredWidth: Style.space(200)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            value: root.hostWidget ? root.hostWidget.graphScale : "absolute"
                                                            options: [
                                                        { value: "absolute", label: Yassm.I18n.t("settings.graph_absolute") },
                                                        { value: "auto", label: Yassm.I18n.t("settings.graph_auto") }
                                                    ]
                                                            foreground: Commons.Color.popups.text
                                                            background: Commons.Color.popups.background
                                                            fontFamily: Style.font.family

                                                            onChanged: function (value) {
                                                                if (root.hostWidget && value !== root.hostWidget.graphScale) {
                                                                    root.hostWidget.updateSetting("graphScale", value);
                                                                }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: titleValueHover
                                                        }
                                                        YassmToolTip {
                                                            visible: titleValueHover.hovered
                                                            text: Yassm.I18n.t("settings.title_value_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.title_value")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.hostWidget ? root.hostWidget.tooltipTitleValue : false

                                                            onClicked: {
                                                                if (root.hostWidget) { root.hostWidget.updateSetting("tooltipTitleValue", !checked); }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: titleIconHover
                                                        }
                                                        YassmToolTip {
                                                            visible: titleIconHover.hovered
                                                            text: Yassm.I18n.t("settings.title_icon_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.title_icon")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.hostWidget ? root.hostWidget.tooltipTitleIcon : false

                                                            onClicked: {
                                                                if (root.hostWidget) { root.hostWidget.updateSetting("tooltipTitleIcon", !checked); }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        WheelHandler {
                                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                            onWheel: function (event) {
                                                                root.scrollPanel(event.angleDelta.y);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                        HoverHandler {
                                                            id: sectionRuleHover
                                                        }
                                                        YassmToolTip {
                                                            visible: sectionRuleHover.hovered
                                                            text: Yassm.I18n.t("settings.section_rules_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.section_rules")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        Dropdown {
                                                            Layout.preferredWidth: Style.space(200)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            value: root.hostWidget ? root.hostWidget.sectionRuleStyle : "solid"
                                                            options: [
                                                        { value: "none", label: Yassm.I18n.t("settings.section_rule_none") },
                                                        { value: "solid", label: Yassm.I18n.t("settings.section_rule_solid") },
                                                        { value: "dashed", label: Yassm.I18n.t("settings.section_rule_dashed") },
                                                        { value: "dots", label: Yassm.I18n.t("settings.section_rule_dots") }
                                                    ]
                                                            foreground: Commons.Color.popups.text
                                                            background: Commons.Color.popups.background
                                                            fontFamily: Style.font.family

                                                            onChanged: function (value) {
                                                                if (root.hostWidget && value !== root.hostWidget.sectionRuleStyle) {
                                                                    root.hostWidget.setSectionRuleStyle(value);
                                                                }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: compactHover
                                                        }
                                                        YassmToolTip {
                                                            visible: compactHover.hovered
                                                            text: Yassm.I18n.t("settings.compact_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.compact")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.hostWidget ? root.hostWidget.compact : false

                                                            onClicked: {
                                                                if (root.hostWidget) { root.hostWidget.updateSetting("compact", !checked); }
                                                            }
                                                        }
                                                    }
                        }
                    }


                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.topMargin: Style.space(12)
                    Layout.preferredHeight: 1
                    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Style.space(2)
                    Layout.bottomMargin: Style.space(2)
                    spacing: Style.space(4)

                    Text {
                        id: desktopChevron

                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: Style.space(10)
                        text: String.fromCodePoint(root.openSection === "desktop" ? 0xF0140 : 0xF0142)
                        color: desktopChevronArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body

                        MouseArea {
                            id: desktopChevronArea

                            anchors.fill: parent
                            anchors.margins: -Style.space(4)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSection("desktop")
                        }
                    }

                    SettingsSectionHeader {
                        text: Yassm.I18n.t("settings.desktop")
                        foreground: Commons.Color.popups.text
                        fontFamily: Style.font.family

                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSection("desktop")
                        }

                        HoverHandler {
                            id: desktopHeaderHover
                        }

                        YassmToolTip {
                            visible: desktopHeaderHover.hovered
                            text: Yassm.I18n.t("settings.desktop_tip")
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: Style.space(18)
                    spacing: Style.space(4)
                    visible: root.openSection === "desktop"

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.toggleRowHeight
                        spacing: Style.space(4)

                        Text {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: Style.space(10)
                            text: String.fromCodePoint(root.openSubsection === "desktopPlacement" ? 0xF0140 : 0xF0142)
                            color: desktopPlacementArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body

                            MouseArea {
                                id: desktopPlacementArea
                                anchors.fill: parent
                                anchors.margins: -Style.space(4)
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleSubsection("desktopPlacement")
                            }
                        }

                        PanelSectionHeader {
                            text: Yassm.I18n.t("settings.desktop_placement")
                            fontFamily: Style.font.family

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleSubsection("desktopPlacement")
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                        }
                    }

                    ColumnLayout {
                        objectName: "settingsSubmenu"
                        Layout.fillWidth: true
                        Layout.leftMargin: Style.space(18)
                        visible: root.openSection === "desktop" && root.openSubsection === "desktopPlacement"
                        spacing: Style.space(4)

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: Style.space(32)
                                                spacing: Style.space(8)

                                                Label {
                                                    Layout.fillWidth: true
                                                    Layout.alignment: Qt.AlignVCenter
                                                    text: Yassm.I18n.t("settings.desktop_screen")
                                                    elide: Text.ElideRight
                                                    palette.windowText: Commons.Color.popups.text
                                                    font.family: Style.font.family
                                                    font.pixelSize: Style.font.body
                                                }

                                                Dropdown {
                                                    Layout.preferredWidth: Style.space(200)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    value: root.hostWidget ? root.hostWidget.setting("desktopScreen", "") : ""
                                                    options: root.desktopScreenOptionsFor(root.hostWidget ? root.hostWidget.setting("desktopScreen", "") : "")
                                                    foreground: Commons.Color.popups.text
                                                    background: Commons.Color.popups.background
                                                    fontFamily: Style.font.family

                                                    onChanged: function (value) {
                                                        if (root.hostWidget && value !== root.hostWidget.setting("desktopScreen", "")) {
                                                            root.hostWidget.updateSetting("desktopScreen", value);
                                                        }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: Style.space(32)
                                                spacing: Style.space(8)

                                                Label {
                                                    Layout.fillWidth: true
                                                    Layout.alignment: Qt.AlignVCenter
                                                    text: Yassm.I18n.t("settings.desktop_workspace")
                                                    elide: Text.ElideRight
                                                    palette.windowText: Commons.Color.popups.text
                                                    font.family: Style.font.family
                                                    font.pixelSize: Style.font.body
                                                }

                                                MultiSelect {
                                                    id: workspacePicker

                                                    Layout.preferredWidth: Style.space(200)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    values: root.hostWidget ? root.hostWidget.desktopWorkspaceValues : ["all"]
                                                    options: root.desktopWorkspaceOptions
                                                    triggerLabel: Yassm.I18n.t("settings.desktop_workspace_all")
                                                    foreground: Commons.Color.popups.text
                                                    background: Commons.Color.popups.background
                                                    fontFamily: Style.font.family

                                                    onChanged: function (values) {
                                                        if (!root.hostWidget) {
                                                            return;
                                                        }

                                                        const previous = root.hostWidget.desktopWorkspaceValues.map(function (value) {
                                                            return String(value);
                                                        });
                                                        const previousAll = previous.indexOf("all") >= 0;
                                                        const slots = [];
                                                        let all = false;

                                                        for (let i = 0; i < values.length; i++) {
                                                            const value = String(values[i]);

                                                            if (value === "all") {
                                                                all = true;
                                                            } else if (/^([1-9]|10)$/.test(value) && slots.indexOf(value) < 0) {
                                                                slots.push(value);
                                                            }
                                                        }

                                                        let next;

                                                        if (all && !previousAll) {
                                                            next = "all";
                                                        } else if (slots.length === 0 || slots.length === 10) {
                                                            next = "all";
                                                        } else {
                                                            next = slots;
                                                        }

                                                        root.hostWidget.updateSetting("desktopWorkspaces", next);
                                                        workspacePicker.values = Qt.binding(function () {
                                                            return root.hostWidget ? root.hostWidget.desktopWorkspaceValues : ["all"];
                                                        });
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: Style.space(32)
                                                spacing: Style.space(8)
                                                WheelHandler {
                                                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                    onWheel: function (event) {
                                                        root.scrollPanel(event.angleDelta.y);
                                                        event.accepted = true;
                                                    }
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    Layout.alignment: Qt.AlignVCenter
                                                    text: Yassm.I18n.t("settings.desktop_direction")
                                                    elide: Text.ElideRight
                                                    palette.windowText: Commons.Color.popups.text
                                                    font.family: Style.font.family
                                                    font.pixelSize: Style.font.body
                                                }

                                                Dropdown {
                                                    Layout.preferredWidth: Style.space(200)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    value: root.hostWidget ? root.hostWidget.desktopDirection : "vertical"
                                                    options: [
                                                { value: "vertical", label: Yassm.I18n.t("settings.desktop_vertical") },
                                                { value: "horizontal", label: Yassm.I18n.t("settings.desktop_horizontal") }
                                            ]
                                                    foreground: Commons.Color.popups.text
                                                    background: Commons.Color.popups.background
                                                    fontFamily: Style.font.family

                                                    onChanged: function (value) {
                                                        if (root.hostWidget && value !== root.hostWidget.desktopDirection) {
                                                            root.hostWidget.updateSetting("desktopDirection", value);
                                                        }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: Style.space(32)
                                                spacing: Style.space(8)
                                                WheelHandler {
                                                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                    onWheel: function (event) {
                                                        root.scrollPanel(event.angleDelta.y);
                                                        event.accepted = true;
                                                    }
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    Layout.alignment: Qt.AlignVCenter
                                                    text: Yassm.I18n.t("settings.desktop_inset")
                                                    elide: Text.ElideRight
                                                    palette.windowText: Commons.Color.popups.text
                                                    font.family: Style.font.family
                                                    font.pixelSize: Style.font.body
                                                }

                                                EditableValue {
                                                    Layout.preferredWidth: Style.space(30)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    slider: desktopInsetSlider
                                                    hostWidget: root.hostWidget
                                                    settingKey: "desktopInset"
                                                    foreground: Commons.Color.popups.text
                                                    fontFamily: Style.font.family
                                                    fontSize: Style.font.body
                                                }

                                                PanelSlider {
                                                    id: desktopInsetSlider

                                                    Layout.preferredWidth: Style.space(162)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    bar: root.hostBar
                                                    minimum: 0
                                                    maximum: 64
                                                    step: 2
                                                    integer: true
                                                    value: root.hostWidget ? root.hostWidget.setting("desktopInset", 16) : 16

                                                    onReleased: function (value) {
                                                        if (root.hostWidget && Number.isFinite(Number(value))) {
                                                            root.hostWidget.updateSetting("desktopInset", Math.round(value));
                                                        }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: Style.space(32)
                                                spacing: Style.space(8)
                                                WheelHandler {
                                                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                    onWheel: function (event) {
                                                        root.scrollPanel(event.angleDelta.y);
                                                        event.accepted = true;
                                                    }
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    Layout.alignment: Qt.AlignVCenter
                                                    text: Yassm.I18n.t("settings.desktop_gap")
                                                    elide: Text.ElideRight
                                                    palette.windowText: Commons.Color.popups.text
                                                    font.family: Style.font.family
                                                    font.pixelSize: Style.font.body
                                                }

                                                EditableValue {
                                                    Layout.preferredWidth: Style.space(30)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    slider: desktopGapSlider
                                                    hostWidget: root.hostWidget
                                                    settingKey: "desktopGap"
                                                    foreground: Commons.Color.popups.text
                                                    fontFamily: Style.font.family
                                                    fontSize: Style.font.body
                                                }

                                                PanelSlider {
                                                    id: desktopGapSlider

                                                    Layout.preferredWidth: Style.space(162)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    bar: root.hostBar
                                                    minimum: 0
                                                    maximum: 64
                                                    step: 2
                                                    integer: true
                                                    value: root.hostWidget ? root.hostWidget.setting("desktopGap", 8) : 8

                                                    onReleased: function (value) {
                                                        if (root.hostWidget && Number.isFinite(Number(value))) {
                                                            root.hostWidget.updateSetting("desktopGap", Math.round(value));
                                                        }
                                                    }
                                                }
                                            }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.toggleRowHeight
                        spacing: Style.space(8)

                        PanelSectionHeader {
                            text: Yassm.I18n.t("settings.desktop_widgets")
                            fontFamily: Style.font.family
                        }

                        Item {
                            Layout.fillWidth: true
                        }
                    }

                    Repeater {
                        id: desktopWidgetRepeater
                        model: root.desktopWidgetRows

                        ColumnLayout {
                            id: desktopRow

                            required property var modelData
                            required property int index

                            Layout.fillWidth: true
                            spacing: Style.space(2)
                            opacity: root.dragActive && root.dragList === "desktop" && root.dragFrom === desktopRow.index ? 0.4 : (desktopRow.modelData.collected === false ? 0.55 : 1)

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.preferredHeight: Style.space(32)
                                spacing: Style.space(8)

                                Rectangle {
                                    Layout.preferredWidth: Style.space(3)
                                    Layout.fillHeight: true
                                    radius: 1.5
                                    color: Commons.Color.accent
                                    visible: root.dragActive && root.dragList === "desktop" && root.dragTo === desktopRow.index && root.dragFrom !== desktopRow.index
                                }

                                Text {
                                    Layout.preferredWidth: Style.space(16)
                                    Layout.alignment: Qt.AlignVCenter
                                    horizontalAlignment: Text.AlignHCenter
                                    text: "✕"
                                    color: removeDesktopArea.containsMouse ? Commons.Color.accent : Qt.darker(Commons.Color.popups.text, 1.4)
                                    font.family: Style.font.family
                                    font.pixelSize: Style.font.body

                                    MouseArea {
                                        id: removeDesktopArea
                                        anchors.fill: parent
                                        anchors.margins: -Style.space(4)
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.removeDesktopWidget(desktopRow.modelData.module)
                                    }
                                }

                                Rectangle {
                                    id: desktopDragHandle

                                    HoverHandler {
                                        id: desktopDragHandleHint
                                    }

                                    YassmToolTip {
                                        visible: desktopDragHandleHint.hovered
                                        text: Yassm.I18n.t("settings.drag_hint")
                                    }

                                    Layout.preferredWidth: Style.space(18)
                                    Layout.fillHeight: true
                                    radius: Style.space(4)
                                    color: desktopDragArea.containsMouse ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08) : "transparent"

                                    Text {
                                        anchors.centerIn: parent
                                        text: "⠿"
                                        color: Commons.Color.popups.text
                                        opacity: 0.7
                                        font.family: Style.font.family
                                        font.pixelSize: Style.font.body
                                    }

                                    MouseArea {
                                        id: desktopDragArea

                                        anchors.fill: parent
                                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                        preventStealing: true

                                        property real pressY: 0
                                        property bool moved: false

                                        onPressed: function (mouse) {
                                            const pointer = mapToItem(settingsPanel, mouse.x, mouse.y);
                                            const origin = desktopRow.mapToItem(settingsPanel, 0, 0);

                                            root.desktopOptionsOpen = {};
                                            root.dragFrom = desktopRow.index;
                                            root.dragTo = desktopRow.index;
                                            root.dragActive = true;
                                            root.dragList = "desktop";
                                            root.dragLabel = desktopRow.modelData.label;
                                            root.dragIcon = desktopRow.modelData.icon;
                                            root.dragOffsetX = pointer.x - origin.x;
                                            root.dragOffsetY = pointer.y - origin.y;
                                            root.dragX = origin.x;
                                            root.dragY = origin.y;
                                            pressY = mouse.y;
                                            moved = false;
                                        }

                                        onPositionChanged: function (mouse) {
                                            if (!pressed) {
                                                return;
                                            }

                                            const pointer = mapToItem(settingsPanel, mouse.x, mouse.y);

                                            root.dragX = pointer.x - root.dragOffsetX;
                                            root.dragY = pointer.y - root.dragOffsetY;

                                            if (Math.abs(mouse.y - pressY) > 3) {
                                                moved = true;
                                            }

                                            if (!moved) {
                                                return;
                                            }

                                            const point = mapToItem(settingsColumn, mouse.x, mouse.y);
                                            let target = 0;
                                            let best = Number.MAX_VALUE;
                                            const rowHeight = Style.space(32);

                                            for (let i = 0; i < desktopWidgetRepeater.count; i++) {
                                                const item = desktopWidgetRepeater.itemAt(i);

                                                if (!item) {
                                                    continue;
                                                }

                                                // Collapsed rows are the drop targets; use
                                                // their live positions rather than a fixed
                                                // pitch, since option panels can still be
                                                // closing on this frame.
                                                const top = item.mapToItem(settingsColumn, 0, 0).y;
                                                const center = top + rowHeight / 2;
                                                const distance = Math.abs(point.y - center);

                                                if (distance < best) {
                                                    best = distance;
                                                    target = i;
                                                }
                                            }

                                            root.dragTo = Math.max(0, Math.min(root.desktopWidgetRows.length - 1, target));
                                        }

                                        onReleased: {
                                            if (moved && root.dragFrom >= 0 && root.dragTo !== root.dragFrom) {
                                                root.moveDesktopModule(root.dragFrom, root.dragTo);
                                            }

                                            root.dragFrom = -1;
                                            root.dragTo = -1;
                                            root.dragActive = false;
                                        }

                                        onCanceled: {
                                            root.dragFrom = -1;
                                            root.dragTo = -1;
                                            root.dragActive = false;
                                        }
                                    }
                                }

                                Text {
                                    Layout.preferredWidth: Style.space(10)
                                    Layout.alignment: Qt.AlignVCenter
                                    horizontalAlignment: Text.AlignHCenter
                                    visible: root.moduleHasOptions(desktopRow.modelData.module)
                                    text: String.fromCodePoint(root.desktopOptionsShown(desktopRow.modelData.module) ? 0xF0140 : 0xF0142)
                                    color: desktopOptionsToggle.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                                    font.family: Style.font.family
                                    font.pixelSize: Style.font.body

                                    MouseArea {
                                        id: desktopOptionsToggle
                                        anchors.fill: parent
                                        anchors.margins: -Style.space(4)
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.toggleDesktopOptions(desktopRow.modelData.module)
                                    }
                                }

                                Label {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    text: String.fromCodePoint(desktopRow.modelData.icon) + "  " + desktopRow.modelData.label
                                    elide: Text.ElideRight
                                    palette.windowText: Commons.Color.popups.text
                                    font.family: Style.font.family
                                    font.pixelSize: Style.font.body

                                    MouseArea {
                                        anchors.fill: parent
                                        enabled: root.moduleHasOptions(desktopRow.modelData.module)
                                        hoverEnabled: true
                                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                        onClicked: root.toggleDesktopOptions(desktopRow.modelData.module)
                                    }
                                }

                                Dropdown {
                                    Layout.preferredWidth: Style.space(200)
                                    Layout.alignment: Qt.AlignVCenter
                                    value: desktopRow.modelData.corner
                                    options: {
                                        const horizontal = root.hostWidget ? root.hostWidget.desktopDirection === "horizontal" : false;

                                        return root.desktopCornerOptionsFor(horizontal, desktopRow.modelData.corner);
                                    }
                                    foreground: Commons.Color.popups.text
                                    background: Commons.Color.popups.background
                                    fontFamily: Style.font.family

                                    onChanged: function (value) {
                                        if (value !== desktopRow.modelData.corner) {
                                            root.setDesktopCorner(desktopRow.modelData.module, value);
                                        }
                                    }
                                }

                            }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "cpu"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        HoverHandler {
                                                            id: desktopCoreDisplayHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopCoreDisplayHover.hovered
                                                            text: Yassm.I18n.t("settings.core_display_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.core_display")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        Dropdown {
                                                            Layout.preferredWidth: Style.space(200)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            value: root.hostWidget ? root.hostWidget.desktopCoreDisplay : "text"
                                                            options: [
                                                        { value: "text", label: Yassm.I18n.t("settings.core_text") },
                                                        { value: "pulse", label: Yassm.I18n.t("settings.core_pulse") }
                                                    ]
                                                            foreground: Commons.Color.popups.text
                                                            background: Commons.Color.popups.background
                                                            fontFamily: Style.font.family

                                                            onChanged: function (value) {
                                                                if (root.hostWidget && value !== root.hostWidget.desktopCoreDisplay) {
                                                                    root.hostWidget.updateSetting("desktopCoreDisplay", value);
                                                                }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: extendedModuleHint10
                                                        }
                                                        YassmToolTip {
                                                            visible: extendedModuleHint10.hovered
                                                            text: Yassm.I18n.t("settings.extended_modules_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.extended")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.extendedModuleOn("desktop", "cpu")

                                                            onClicked: {
                                                                if (root.hostWidget) { root.setExtendedModule("desktop", "cpu", !checked); }
                                                            }
                                                        }
                                                    }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "load"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: extendedModuleHint11
                                                        }
                                                        YassmToolTip {
                                                            visible: extendedModuleHint11.hovered
                                                            text: Yassm.I18n.t("settings.extended_modules_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.extended")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.extendedModuleOn("desktop", "load")

                                                            onClicked: {
                                                                if (root.hostWidget) { root.setExtendedModule("desktop", "load", !checked); }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        spacing: Style.space(4)

                                                        Text {
                                                            Layout.alignment: Qt.AlignVCenter
                                                            Layout.preferredWidth: Style.space(10)
                                                            text: String.fromCodePoint(root.openSubsection === "desktopLoadOther" ? 0xF0140 : 0xF0142)
                                                            color: desktopLoadOtherHoverArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body

                                                            MouseArea {
                                                                id: desktopLoadOtherHoverArea
                                                                anchors.fill: parent
                                                                anchors.margins: -Style.space(4)
                                                                hoverEnabled: true
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: root.toggleSubsection("desktopLoadOther")
                                                            }
                                                        }

                                                        PanelSectionHeader {
                                                            text: Yassm.I18n.t("settings.load_other")
                                                            fontFamily: Style.font.family

                                                            MouseArea {
                                                                anchors.fill: parent
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: root.toggleSubsection("desktopLoadOther")
                                                            }

                                                            HoverHandler {
                                                                id: desktopLoadOtherHover
                                                            }

                                                            YassmToolTip {
                                                                visible: desktopLoadOtherHover.hovered
                                                                text: Yassm.I18n.t("settings.load_other_tip")
                                                            }
                                                        }

                                                        Item {
                                                            Layout.fillWidth: true
                                                        }
                                                    }

                                                    ColumnLayout {
                                                        objectName: "settingsSubmenu"
                                                        Layout.fillWidth: true
                                                        Layout.leftMargin: Style.space(18)
                                                        visible: root.openSection === "desktop" && root.openSubsection === "desktopLoadOther"
                                                        spacing: Style.space(2)

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.toggleRowHeight
                                                                                            label: Yassm.I18n.t("settings.load_systemd")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.hostWidget ? root.hostWidget.desktopLoadOtherSystemd : false

                                                                                            onClicked: {
                                                                                                if (root.hostWidget) {
                                                                                                    root.hostWidget.updateSetting("desktopLoadOtherSystemd", !checked);
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.toggleRowHeight
                                                                                            label: Yassm.I18n.t("title.cpu")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.hostWidget ? root.hostWidget.desktopLoadOtherCpu : false

                                                                                            onClicked: {
                                                                                                if (root.hostWidget) {
                                                                                                    root.hostWidget.updateSetting("desktopLoadOtherCpu", !checked);
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.toggleRowHeight
                                                                                            label: Yassm.I18n.t("title.gpu")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.hostWidget ? root.hostWidget.desktopLoadOtherGpu : false

                                                                                            onClicked: {
                                                                                                if (root.hostWidget) {
                                                                                                    root.hostWidget.updateSetting("desktopLoadOtherGpu", !checked);
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.toggleRowHeight
                                                                                            label: Yassm.I18n.t("title.disk")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.hostWidget ? root.hostWidget.desktopLoadOtherDisk : false

                                                                                            onClicked: {
                                                                                                if (root.hostWidget) {
                                                                                                    root.hostWidget.updateSetting("desktopLoadOtherDisk", !checked);
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.toggleRowHeight
                                                                                            label: Yassm.I18n.t("title.ram")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.hostWidget ? root.hostWidget.desktopLoadOtherRam : false

                                                                                            onClicked: {
                                                                                                if (root.hostWidget) {
                                                                                                    root.hostWidget.updateSetting("desktopLoadOtherRam", !checked);
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.toggleRowHeight
                                                                                            label: Yassm.I18n.t("title.swap")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.hostWidget ? root.hostWidget.desktopLoadOtherSwap : false

                                                                                            onClicked: {
                                                                                                if (root.hostWidget) {
                                                                                                    root.hostWidget.updateSetting("desktopLoadOtherSwap", !checked);
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.toggleRowHeight
                                                                                            label: Yassm.I18n.t("title.net")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.hostWidget ? root.hostWidget.desktopLoadOtherNet : false

                                                                                            onClicked: {
                                                                                                if (root.hostWidget) {
                                                                                                    root.hostWidget.updateSetting("desktopLoadOtherNet", !checked);
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.toggleRowHeight
                                                                                            label: Yassm.I18n.t("settings.load_tasks")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.hostWidget ? root.hostWidget.desktopLoadOtherTasks : false

                                                                                            onClicked: {
                                                                                                if (root.hostWidget) { root.hostWidget.updateSetting("desktopLoadOtherTasks", !checked); }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        HoverHandler {
                                                                                            id: desktopLoadStatsHover
                                                                                        }
                                                                                        YassmToolTip {
                                                                                            visible: desktopLoadStatsHover.hovered
                                                                                            text: Yassm.I18n.t("settings.load_stats_tip")
                                                                                        }
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.toggleRowHeight
                                                                                            label: Yassm.I18n.t("settings.load_stats")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            enabled: root.hostWidget ? root.hostWidget.loadStatsAvailable : false
                                                                                            checked: root.hostWidget ? root.hostWidget.desktopLoadStats : false

                                                                                            onClicked: {
                                                                                                if (root.hostWidget && root.hostWidget.loadStatsAvailable) {
                                                                                                    root.hostWidget.updateSetting("desktopLoadStats", !checked);
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: Style.space(32)
                                                                                        spacing: Style.space(8)
                                                                                        visible: root.hostWidget ? (root.hostWidget.loadStatsAvailable === true && root.hostWidget.desktopLoadStats === true) : false
                                                                                        HoverHandler {
                                                                                            id: desktopLoadStatsDisplayHover
                                                                                        }
                                                                                        YassmToolTip {
                                                                                            visible: desktopLoadStatsDisplayHover.hovered
                                                                                            text: Yassm.I18n.t("settings.load_stats_display_tip")
                                                                                        }
                                                                                        Label {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.alignment: Qt.AlignVCenter
                                                                                            text: Yassm.I18n.t("settings.load_stats_display")
                                                                                            elide: Text.ElideRight
                                                                                            palette.windowText: Commons.Color.popups.text
                                                                                            font.family: Style.font.family
                                                                                            font.pixelSize: Style.font.body
                                                                                        }

                                                                                        Dropdown {
                                                                                            Layout.preferredWidth: Style.space(200)
                                                                                            Layout.alignment: Qt.AlignVCenter
                                                                                            value: root.hostWidget ? root.hostWidget.desktopLoadStatsDisplay : "graph"
                                                                                            options: [
                                                                                        { value: "graph", label: Yassm.I18n.t("settings.load_stats_graph") },
                                                                                        { value: "table", label: Yassm.I18n.t("settings.load_stats_table") }
                                                                                    ]
                                                                                            foreground: Commons.Color.popups.text
                                                                                            background: Commons.Color.popups.background
                                                                                            fontFamily: Style.font.family

                                                                                            onChanged: function (value) {
                                                                                                if (root.hostWidget && value !== root.hostWidget.desktopLoadStatsDisplay) {
                                                                                                    root.hostWidget.updateSetting("desktopLoadStatsDisplay", value);
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.toggleRowHeight
                                                                                            label: Yassm.I18n.t("settings.load_top_cpu")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.hostWidget ? root.hostWidget.desktopLoadTopCpu : false

                                                                                            onClicked: {
                                                                                                if (root.hostWidget) { root.hostWidget.updateSetting("desktopLoadTopCpu", !checked); }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.toggleRowHeight
                                                                                            label: Yassm.I18n.t("settings.load_top_ram")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.hostWidget ? root.hostWidget.desktopLoadTopRam : false

                                                                                            onClicked: {
                                                                                                if (root.hostWidget) { root.hostWidget.updateSetting("desktopLoadTopRam", !checked); }
                                                                                            }
                                                                                        }
                                                                                    }
                                                    }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "memory"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: desktopSwapInRamHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopSwapInRamHover.hovered
                                                            text: Yassm.I18n.t("settings.swap_in_ram_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.swap_in_ram")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.hostWidget ? root.hostWidget.desktopSwapInRam : false

                                                            onClicked: {
                                                                if (root.hostWidget) { root.hostWidget.updateSetting("desktopSwapInRam", !checked); }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: extendedModuleHint12
                                                        }
                                                        YassmToolTip {
                                                            visible: extendedModuleHint12.hovered
                                                            text: Yassm.I18n.t("settings.extended_modules_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.extended")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.extendedModuleOn("desktop", "memory")

                                                            onClicked: {
                                                                if (root.hostWidget) { root.setExtendedModule("desktop", "memory", !checked); }
                                                            }
                                                        }
                                                    }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "swap"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: extendedModuleHint13
                                                        }
                                                        YassmToolTip {
                                                            visible: extendedModuleHint13.hovered
                                                            text: Yassm.I18n.t("settings.extended_modules_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.extended")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.extendedModuleOn("desktop", "swap")

                                                            onClicked: {
                                                                if (root.hostWidget) { root.setExtendedModule("desktop", "swap", !checked); }
                                                            }
                                                        }
                                                    }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "gpu"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: extendedModuleHint14
                                                        }
                                                        YassmToolTip {
                                                            visible: extendedModuleHint14.hovered
                                                            text: Yassm.I18n.t("settings.extended_modules_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.extended")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.extendedModuleOn("desktop", "gpu")

                                                            onClicked: {
                                                                if (root.hostWidget) { root.setExtendedModule("desktop", "gpu", !checked); }
                                                            }
                                                        }
                                                    }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "power"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: extendedModuleHint15
                                                        }
                                                        YassmToolTip {
                                                            visible: extendedModuleHint15.hovered
                                                            text: Yassm.I18n.t("settings.extended_modules_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.extended")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.extendedModuleOn("desktop", "power")

                                                            onClicked: {
                                                                if (root.hostWidget) { root.setExtendedModule("desktop", "power", !checked); }
                                                            }
                                                        }
                                                    }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "disk"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: extendedModuleHint16
                                                        }
                                                        YassmToolTip {
                                                            visible: extendedModuleHint16.hovered
                                                            text: Yassm.I18n.t("settings.extended_modules_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.extended")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.extendedModuleOn("desktop", "disk")

                                                            onClicked: {
                                                                if (root.hostWidget) { root.setExtendedModule("desktop", "disk", !checked); }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        visible: root.hostWidget ? root.hostWidget.desktopShowGraphs : true
                                                        WheelHandler {
                                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                            onWheel: function (event) {
                                                                root.scrollPanel(event.angleDelta.y);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                        HoverHandler {
                                                            id: desktopDiskPlotHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopDiskPlotHover.hovered
                                                            text: Yassm.I18n.t("settings.disk_plot_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.disk_plot")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        Dropdown {
                                                            Layout.preferredWidth: Style.space(200)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            value: root.hostWidget ? root.hostWidget.desktopDiskPlot : "stacked"
                                                            options: [
                                                        { value: "stacked", label: Yassm.I18n.t("settings.disk_plot_stacked") },
                                                        { value: "mirror", label: Yassm.I18n.t("settings.disk_plot_mirror") }
                                                    ]
                                                            foreground: Commons.Color.popups.text
                                                            background: Commons.Color.popups.background
                                                            fontFamily: Style.font.family

                                                            onChanged: function (value) {
                                                                if (root.hostWidget && value !== root.hostWidget.desktopDiskPlot) {
                                                                    root.hostWidget.updateSetting("desktopDiskPlot", value);
                                                                }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        visible: root.hostWidget ? root.hostWidget.desktopShowGraphs : true
                                                        WheelHandler {
                                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                            onWheel: function (event) {
                                                                root.scrollPanel(event.angleDelta.y);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                        HoverHandler {
                                                            id: desktopDiskRateScaleHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopDiskRateScaleHover.hovered
                                                            text: Yassm.I18n.t("settings.disk_rate_scale_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.disk_rate_scale")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        Dropdown {
                                                            Layout.preferredWidth: Style.space(200)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            value: root.hostWidget ? root.hostWidget.desktopDiskRateScale : "log"
                                                            options: [
                                                        { value: "log", label: Yassm.I18n.t("settings.rate_log") },
                                                        { value: "linear", label: Yassm.I18n.t("settings.rate_linear") }
                                                    ]
                                                            foreground: Commons.Color.popups.text
                                                            background: Commons.Color.popups.background
                                                            fontFamily: Style.font.family

                                                            onChanged: function (value) {
                                                                if (root.hostWidget && value !== root.hostWidget.desktopDiskRateScale) {
                                                                    root.hostWidget.updateSetting("desktopDiskRateScale", value);
                                                                }
                                                            }
                                                        }
                                                    }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "net"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: extendedModuleHint17
                                                        }
                                                        YassmToolTip {
                                                            visible: extendedModuleHint17.hovered
                                                            text: Yassm.I18n.t("settings.extended_modules_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.extended")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.extendedModuleOn("desktop", "net")

                                                            onClicked: {
                                                                if (root.hostWidget) { root.setExtendedModule("desktop", "net", !checked); }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        visible: root.desktopNetBubble
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.mask_addresses")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.hostWidget ? root.hostWidget.setting("desktopMaskAddresses", true) === true : true

                                                            onClicked: {
                                                                if (root.hostWidget) { root.hostWidget.updateSetting("desktopMaskAddresses", !checked); }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        visible: root.desktopNetBubble && (root.hostWidget ? root.hostWidget.desktopShowGraphs : true)
                                                        WheelHandler {
                                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                            onWheel: function (event) {
                                                                root.scrollPanel(event.angleDelta.y);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                        HoverHandler {
                                                            id: desktopNetPlotHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopNetPlotHover.hovered
                                                            text: Yassm.I18n.t("settings.net_plot_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.net_plot")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        Dropdown {
                                                            Layout.preferredWidth: Style.space(200)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            value: root.hostWidget ? root.hostWidget.desktopNetPlot : "stacked"
                                                            options: [
                                                        { value: "stacked", label: Yassm.I18n.t("settings.net_plot_stacked") },
                                                        { value: "mirror", label: Yassm.I18n.t("settings.net_plot_mirror") }
                                                    ]
                                                            foreground: Commons.Color.popups.text
                                                            background: Commons.Color.popups.background
                                                            fontFamily: Style.font.family

                                                            onChanged: function (value) {
                                                                if (root.hostWidget && value !== root.hostWidget.desktopNetPlot) {
                                                                    root.hostWidget.updateSetting("desktopNetPlot", value);
                                                                }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        visible: root.hostWidget ? root.hostWidget.desktopShowGraphs : true
                                                        WheelHandler {
                                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                            onWheel: function (event) {
                                                                root.scrollPanel(event.angleDelta.y);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                        HoverHandler {
                                                            id: desktopNetRateScaleHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopNetRateScaleHover.hovered
                                                            text: Yassm.I18n.t("settings.net_rate_scale_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.net_rate_scale")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        Dropdown {
                                                            Layout.preferredWidth: Style.space(200)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            value: root.hostWidget ? root.hostWidget.desktopNetRateScale : "log"
                                                            options: [
                                                        { value: "log", label: Yassm.I18n.t("settings.rate_log") },
                                                        { value: "linear", label: Yassm.I18n.t("settings.rate_linear") }
                                                    ]
                                                            foreground: Commons.Color.popups.text
                                                            background: Commons.Color.popups.background
                                                            fontFamily: Style.font.family

                                                            onChanged: function (value) {
                                                                if (root.hostWidget && value !== root.hostWidget.desktopNetRateScale) {
                                                                    root.hostWidget.updateSetting("desktopNetRateScale", value);
                                                                }
                                                            }
                                                        }
                                                    }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "temp"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        WheelHandler {
                                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                            onWheel: function (event) {
                                                                root.scrollPanel(event.angleDelta.y);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                        HoverHandler {
                                                            id: desktopSensorsHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopSensorsHover.hovered
                                                            text: Yassm.I18n.t("settings.desktop_sensors_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.desktop_sensors")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        EditableValue {
                                                            Layout.preferredWidth: Style.space(30)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            slider: desktopSensorsSlider
                                                            hostWidget: root.hostWidget
                                                            settingKey: "desktopSensorCount"
                                                            zeroLabel: Yassm.I18n.t("settings.desktop_sensors_all")
                                                            foreground: Commons.Color.popups.text
                                                            fontFamily: Style.font.family
                                                            fontSize: Style.font.body
                                                        }

                                                        PanelSlider {
                                                            id: desktopSensorsSlider

                                                            Layout.preferredWidth: Style.space(162)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            bar: root.hostBar
                                                            minimum: 0
                                                            maximum: 10
                                                            step: 1
                                                            integer: true
                                                            value: root.hostWidget ? root.hostWidget.desktopSensorCount : 0

                                                            onReleased: function (value) {
                                                                if (root.hostWidget && Number.isFinite(Number(value))) {
                                                                    root.hostWidget.updateSetting("desktopSensorCount", Math.round(value));
                                                                }
                                                            }
                                                        }
                                                    }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "packages"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        visible: root.hostWidget ? root.hostWidget.desktopModules.indexOf("packages") >= 0 : false
                                                        HoverHandler {
                                                            id: desktopPackagesDisplayHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopPackagesDisplayHover.hovered
                                                            text: Yassm.I18n.t("settings.packages_display_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.packages_display")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        Dropdown {
                                                            Layout.preferredWidth: Style.space(200)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            value: root.hostWidget ? root.hostWidget.desktopPackagesDisplay : "total"
                                                            options: [
                                                        { value: "total", label: Yassm.I18n.t("settings.packages_total") },
                                                        { value: "updates", label: Yassm.I18n.t("settings.packages_updates") }
                                                    ]
                                                            foreground: Commons.Color.popups.text
                                                            background: Commons.Color.popups.background
                                                            fontFamily: Style.font.family

                                                            onChanged: function (value) {
                                                                if (root.hostWidget && value !== root.hostWidget.desktopPackagesDisplay) {
                                                                    root.hostWidget.updateSetting("desktopPackagesDisplay", value);
                                                                }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: extendedModuleHint18
                                                        }
                                                        YassmToolTip {
                                                            visible: extendedModuleHint18.hovered
                                                            text: Yassm.I18n.t("settings.extended_modules_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.extended")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.extendedModuleOn("desktop", "packages")

                                                            onClicked: {
                                                                if (root.hostWidget) { root.setExtendedModule("desktop", "packages", !checked); }
                                                            }
                                                        }
                                                    }
                        }

                    }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)
                        visible: root.desktopAddOptions.length > 1

                        PanelActionButton {
                            id: desktopAddButton
                            Layout.alignment: Qt.AlignVCenter
                            iconText: "+"
                            tooltipText: Yassm.I18n.t("settings.desktop_add")
                            foreground: Commons.Color.popups.text
                            hoverColor: Commons.Color.accent
                            bordered: true
                            onClicked: desktopAddMenu.opened ? desktopAddMenu.close() : desktopAddMenu.open()

                            Popup {
                                id: desktopAddMenu
                                parent: desktopAddButton
                                x: 0
                                y: desktopAddButton.height + Style.space(4)
                                width: Style.space(220)
                                padding: Style.spacing.hairline
                                closePolicy: Popup.CloseOnPressOutside | Popup.CloseOnEscape

                                background: BorderSurface {
                                    color: Commons.Color.popups.background
                                    borderSpec: Border.localOrSurfaceSpec("popups", "border", Commons.Color.popups.border, Commons.Color.popups.border, Style.normalBorderWidth)
                                    radius: Style.cornerRadius
                                }

                                contentItem: Column {
                                    spacing: Style.spacing.labelGap

                                    Repeater {
                                        model: root.desktopAddOptions.slice(1)

                                        PopupMenuRow {
                                            required property var modelData
                                            text: modelData.label
                                            onTriggered: {
                                                root.addDesktopWidget(modelData.value);
                                                desktopAddMenu.close();
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.toggleRowHeight
                        spacing: Style.space(4)

                        Text {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: Style.space(10)
                            text: String.fromCodePoint(root.openSubsection === "desktopProcesses" ? 0xF0140 : 0xF0142)
                            color: desktopProcessesArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body

                            MouseArea {
                                id: desktopProcessesArea
                                anchors.fill: parent
                                anchors.margins: -Style.space(4)
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleSubsection("desktopProcesses")
                            }
                        }

                        PanelSectionHeader {
                            text: Yassm.I18n.t("settings.desktop_processes")
                            fontFamily: Style.font.family

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleSubsection("desktopProcesses")
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                        }
                    }

                    ColumnLayout {
                        objectName: "settingsSubmenu"
                        Layout.fillWidth: true
                        Layout.leftMargin: Style.space(18)
                        visible: root.openSection === "desktop" && root.openSubsection === "desktopProcesses"
                        spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        WheelHandler {
                                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                            onWheel: function (event) {
                                                                root.scrollPanel(event.angleDelta.y);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                        HoverHandler {
                                                            id: desktopProcessesModeHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopProcessesModeHover.hovered
                                                            text: Yassm.I18n.t("settings.desktop_process_mode_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.process_mode")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        Dropdown {
                                                            Layout.preferredWidth: Style.space(200)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            value: root.hostWidget ? root.hostWidget.desktopProcessMode : "process"
                                                            options: [
                                                        { value: "process", label: Yassm.I18n.t("settings.process_mode_process") },
                                                        { value: "app", label: Yassm.I18n.t("settings.process_mode_app") }
                                                    ]
                                                            foreground: Commons.Color.popups.text
                                                            background: Commons.Color.popups.background
                                                            fontFamily: Style.font.family

                                                            onChanged: function (value) {
                                                                if (root.hostWidget && value !== root.hostWidget.desktopProcessMode) {
                                                                    root.hostWidget.updateSetting("desktopProcessMode", value);
                                                                }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        WheelHandler {
                                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                            onWheel: function (event) {
                                                                root.scrollPanel(event.angleDelta.y);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                        HoverHandler {
                                                            id: desktopMaxProcessesHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopMaxProcessesHover.hovered
                                                            text: Yassm.I18n.t("settings.desktop_processes_shown_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.processes_shown")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        EditableValue {
                                                            Layout.preferredWidth: Style.space(30)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            slider: desktopMaxProcessesSlider
                                                            hostWidget: root.hostWidget
                                                            settingKey: "desktopMaxProcesses"
                                                            foreground: Commons.Color.popups.text
                                                            fontFamily: Style.font.family
                                                            fontSize: Style.font.body
                                                        }

                                                        PanelSlider {
                                                            id: desktopMaxProcessesSlider

                                                            Layout.preferredWidth: Style.space(162)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            bar: root.hostBar
                                                            minimum: 1
                                                            maximum: 30
                                                            step: 1
                                                            integer: true
                                                            value: root.hostWidget ? root.hostWidget.desktopMaxProcesses : 10

                                                            onReleased: function (value) {
                                                                if (root.hostWidget) { root.hostWidget.updateSetting("desktopMaxProcesses", Math.round(value)); }
                                                            }
                                                        }
                                                    }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.toggleRowHeight
                        spacing: Style.space(4)

                        Text {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: Style.space(10)
                            text: String.fromCodePoint(root.openSubsection === "desktopContent" ? 0xF0140 : 0xF0142)
                            color: desktopContentArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body

                            MouseArea {
                                id: desktopContentArea
                                anchors.fill: parent
                                anchors.margins: -Style.space(4)
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleSubsection("desktopContent")
                            }
                        }

                        PanelSectionHeader {
                            text: Yassm.I18n.t("settings.desktop_content")
                            fontFamily: Style.font.family

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.toggleSubsection("desktopContent")
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                        }
                    }

                    ColumnLayout {
                        objectName: "settingsSubmenu"
                        Layout.fillWidth: true
                        Layout.leftMargin: Style.space(18)
                        visible: root.openSection === "desktop" && root.openSubsection === "desktopContent"
                        spacing: Style.space(4)

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: root.toggleRowHeight
                                                spacing: Style.space(6)
                                                HoverHandler {
                                                    id: graphsDesktopHint
                                                }
                                                YassmToolTip {
                                                    visible: graphsDesktopHint.hovered
                                                    text: Yassm.I18n.t("settings.graphs_desktop_tip")
                                                }
                                                CompactToggle {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    label: Yassm.I18n.t("settings.graphs_desktop")
                                                    fontFamily: Style.font.family
                                                    titleSize: Style.font.body
                                                    foreground: Commons.Color.popups.text
                                                    checked: root.hostWidget ? root.hostWidget.desktopShowGraphs : true

                                                    onClicked: {
                                                        if (root.hostWidget) { root.hostWidget.updateSetting("desktopShowGraphs", !checked); }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: Style.space(32)
                                                spacing: Style.space(8)
                                                visible: root.hostWidget ? root.hostWidget.desktopShowGraphs : true
                                                WheelHandler {
                                                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                    onWheel: function (event) {
                                                        root.scrollPanel(event.angleDelta.y);
                                                        event.accepted = true;
                                                    }
                                                }
                                                HoverHandler {
                                                    id: desktopGraphRowsHover
                                                }
                                                YassmToolTip {
                                                    visible: desktopGraphRowsHover.hovered
                                                    text: Yassm.I18n.t("settings.graph_rows_tip")
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    Layout.alignment: Qt.AlignVCenter
                                                    text: Yassm.I18n.t("settings.graph_rows")
                                                    elide: Text.ElideRight
                                                    palette.windowText: Commons.Color.popups.text
                                                    font.family: Style.font.family
                                                    font.pixelSize: Style.font.body
                                                }

                                                Dropdown {
                                                    Layout.preferredWidth: Style.space(200)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    value: root.hostWidget ? String(root.hostWidget.desktopGraphRows) : "4"
                                                    options: [
                                                { value: "2", label: "2" }, { value: "4", label: "4" }, { value: "6", label: "6" },
                                                { value: "8", label: "8" }, { value: "10", label: "10" }
                                            ]
                                                    foreground: Commons.Color.popups.text
                                                    background: Commons.Color.popups.background
                                                    fontFamily: Style.font.family

                                                    onChanged: function (value) {
                                                        if (root.hostWidget && Number(value) !== root.hostWidget.desktopGraphRows) {
                                                            root.hostWidget.updateSetting("desktopGraphRows", Number(value));
                                                        }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: Style.space(32)
                                                spacing: Style.space(8)
                                                visible: root.hostWidget ? root.hostWidget.desktopShowGraphs : true
                                                WheelHandler {
                                                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                    onWheel: function (event) {
                                                        root.scrollPanel(event.angleDelta.y);
                                                        event.accepted = true;
                                                    }
                                                }
                                                HoverHandler {
                                                    id: desktopGraphScaleHover
                                                }
                                                YassmToolTip {
                                                    visible: desktopGraphScaleHover.hovered
                                                    text: Yassm.I18n.t("settings.graph_scale_tip")
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    Layout.alignment: Qt.AlignVCenter
                                                    text: Yassm.I18n.t("settings.graph_scale")
                                                    elide: Text.ElideRight
                                                    palette.windowText: Commons.Color.popups.text
                                                    font.family: Style.font.family
                                                    font.pixelSize: Style.font.body
                                                }

                                                Dropdown {
                                                    Layout.preferredWidth: Style.space(200)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    value: root.hostWidget ? root.hostWidget.desktopGraphScale : "absolute"
                                                    options: [
                                                { value: "absolute", label: Yassm.I18n.t("settings.graph_absolute") },
                                                { value: "auto", label: Yassm.I18n.t("settings.graph_auto") }
                                            ]
                                                    foreground: Commons.Color.popups.text
                                                    background: Commons.Color.popups.background
                                                    fontFamily: Style.font.family

                                                    onChanged: function (value) {
                                                        if (root.hostWidget && value !== root.hostWidget.desktopGraphScale) {
                                                            root.hostWidget.updateSetting("desktopGraphScale", value);
                                                        }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: root.toggleRowHeight
                                                spacing: Style.space(6)
                                                HoverHandler {
                                                    id: desktopTitleTextHover
                                                }
                                                CompactToggle {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    label: Yassm.I18n.t("settings.desktop_title_text")
                                                    fontFamily: Style.font.family
                                                    titleSize: Style.font.body
                                                    foreground: Commons.Color.popups.text
                                                    checked: root.hostWidget ? root.hostWidget.setting("desktopTitleText", true) === true : true

                                                    onClicked: {
                                                        if (root.hostWidget) { root.hostWidget.updateSetting("desktopTitleText", !checked); }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: root.toggleRowHeight
                                                spacing: Style.space(6)
                                                HoverHandler {
                                                    id: desktopTitleLogoHover
                                                }
                                                CompactToggle {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    label: Yassm.I18n.t("settings.desktop_title_logo")
                                                    fontFamily: Style.font.family
                                                    titleSize: Style.font.body
                                                    foreground: Commons.Color.popups.text
                                                    checked: root.hostWidget ? root.hostWidget.setting("desktopTitleLogo", true) === true : true

                                                    onClicked: {
                                                        if (root.hostWidget) { root.hostWidget.updateSetting("desktopTitleLogo", !checked); }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: Style.space(32)
                                                spacing: Style.space(8)
                                                WheelHandler {
                                                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                    onWheel: function (event) {
                                                        root.scrollPanel(event.angleDelta.y);
                                                        event.accepted = true;
                                                    }
                                                }
                                                HoverHandler {
                                                    id: desktopSectionRuleHover
                                                }
                                                YassmToolTip {
                                                    visible: desktopSectionRuleHover.hovered
                                                    text: Yassm.I18n.t("settings.section_rules_tip")
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    Layout.alignment: Qt.AlignVCenter
                                                    text: Yassm.I18n.t("settings.section_rules")
                                                    elide: Text.ElideRight
                                                    palette.windowText: Commons.Color.popups.text
                                                    font.family: Style.font.family
                                                    font.pixelSize: Style.font.body
                                                }

                                                Dropdown {
                                                    Layout.preferredWidth: Style.space(200)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    value: root.hostWidget ? root.hostWidget.desktopSectionRuleStyle : "solid"
                                                    options: [
                                                { value: "none", label: Yassm.I18n.t("settings.section_rule_none") },
                                                { value: "solid", label: Yassm.I18n.t("settings.section_rule_solid") },
                                                { value: "dashed", label: Yassm.I18n.t("settings.section_rule_dashed") },
                                                { value: "dots", label: Yassm.I18n.t("settings.section_rule_dots") }
                                            ]
                                                    foreground: Commons.Color.popups.text
                                                    background: Commons.Color.popups.background
                                                    fontFamily: Style.font.family

                                                    onChanged: function (value) {
                                                        if (root.hostWidget && value !== root.hostWidget.desktopSectionRuleStyle) {
                                                            root.hostWidget.setDesktopSectionRuleStyle(value);
                                                        }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: root.toggleRowHeight
                                                spacing: Style.space(6)
                                                HoverHandler {
                                                    id: desktopCompactHover
                                                }
                                                YassmToolTip {
                                                    visible: desktopCompactHover.hovered
                                                    text: Yassm.I18n.t("settings.compact_tip")
                                                }
                                                CompactToggle {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.toggleRowHeight
                                                    label: Yassm.I18n.t("settings.compact")
                                                    fontFamily: Style.font.family
                                                    titleSize: Style.font.body
                                                    foreground: Commons.Color.popups.text
                                                    checked: root.hostWidget ? root.hostWidget.desktopCompact : false

                                                    onClicked: {
                                                        if (root.hostWidget) { root.hostWidget.updateSetting("desktopCompact", !checked); }
                                                    }
                                                }
                                            }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.topMargin: Style.space(12)
                    Layout.preferredHeight: 1
                    color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Style.space(2)
                    Layout.bottomMargin: Style.space(2)
                    spacing: Style.space(4)

                    Text {
                        id: themeChevron

                        Layout.alignment: Qt.AlignVCenter
                        Layout.preferredWidth: Style.space(10)
                        text: String.fromCodePoint(root.openSection === "theme" ? 0xF0140 : 0xF0142)
                        color: themeChevronArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body

                        MouseArea {
                            id: themeChevronArea

                            anchors.fill: parent
                            anchors.margins: -Style.space(4)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSection("theme")
                        }
                    }

                    HoverHandler {
                        id: themeHeaderHover
                    }

                    YassmToolTip {
                        visible: themeHeaderHover.hovered
                        text: Yassm.I18n.t("settings.theme_tip")
                    }

                    SettingsSectionHeader {
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor

                            onClicked: root.toggleSection("theme")
                        }
                        text: Yassm.I18n.t("settings.theme")
                        foreground: Commons.Color.popups.text
                        fontFamily: Style.font.family
                    }

                    Item {
                        Layout.fillWidth: true
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Style.space(2)
                    visible: root.openSection === "theme"

                    RowLayout {
                        Layout.leftMargin: Style.space(18)
                        Layout.fillWidth: true
                        Layout.topMargin: Style.space(10)
                        Layout.bottomMargin: Style.space(2)
                        spacing: Style.space(4)

                        Text {
                            id: themeBarChevron

                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: Style.space(10)
                            text: String.fromCodePoint(root.openSubsection === "themeBar" ? 0xF0140 : 0xF0142)
                            color: themeBarChevronArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body

                            MouseArea {
                                id: themeBarChevronArea

                                anchors.fill: parent
                                anchors.margins: -Style.space(4)
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor

                                onClicked: root.toggleSubsection("themeBar")
                            }
                        }

                        Text {
                            text: Yassm.I18n.t("settings.theme_bar")
                            color: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                            font.bold: true

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor

                                onClicked: root.toggleSubsection("themeBar")
                            }

                            HoverHandler {
                                id: themeBarHeaderHover
                            }

                            YassmToolTip {
                                visible: themeBarHeaderHover.hovered
                                text: Yassm.I18n.t("settings.theme_bar_tip")
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        PillButton {
                            id: themeBarReset

                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.reset")
                            tip: Yassm.I18n.t("settings.reset_tip")
                            fontFamily: Style.font.family
                            foreground: Commons.Color.popups.text

                            onClicked: root.resetThemeSurface("bar")
                        }
                    }

                    ColumnLayout {
                        objectName: "settingsSubmenu"
                        Layout.fillWidth: true
                        Layout.leftMargin: Style.space(18)
                        visible: root.openSection === "theme" && root.openSubsection === "themeBar"
                        spacing: Style.space(2)

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.preferredHeight: Style.space(32)
                            spacing: Style.space(8)

                            Label {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                text: Yassm.I18n.t("settings.colors")
                                elide: Text.ElideRight
                                palette.windowText: Commons.Color.popups.text
                                font.family: Style.font.family
                                font.pixelSize: Style.font.body

                                HoverHandler {
                                    id: adaptiveColorsHover
                                }

                                YassmToolTip {
                                    visible: adaptiveColorsHover.hovered
                                    text: Yassm.I18n.t("settings.colors_tip")
                                }
                            }

                            Dropdown {
                                Layout.preferredWidth: Style.space(200)
                                Layout.alignment: Qt.AlignVCenter
                                value: root.hostWidget ? root.hostWidget.adaptiveColors : "off"
                                options: [
                                    {
                                        value: "off",
                                        label: Yassm.I18n.t("settings.colors_off")
                                    },
                                    {
                                        value: "value",
                                        label: Yassm.I18n.t("settings.colors_value")
                                    },
                                    {
                                        value: "icon",
                                        label: Yassm.I18n.t("settings.colors_icon")
                                    },
                                    {
                                        value: "text",
                                        label: Yassm.I18n.t("settings.colors_text")
                                    },
                                    {
                                        value: "border",
                                        label: Yassm.I18n.t("settings.colors_border")
                                    },
                                    {
                                        value: "all",
                                        label: Yassm.I18n.t("settings.colors_all")
                                    }
                                ]
                                foreground: Commons.Color.popups.text
                                background: Commons.Color.popups.background
                                fontFamily: Style.font.family

                                onChanged: function (value) {
                                    if (root.hostWidget && value !== root.hostWidget.adaptiveColors) {
                                        root.hostWidget.updateSetting("showColors", value);
                                    }
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            Layout.preferredHeight: Style.space(34)
                            spacing: Style.space(8)
                            visible: root.hostWidget
                                ? root.hostWidget.adaptiveColors !== "off" : false

                            Label {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                text: Yassm.I18n.t("settings.colors_delay")
                                elide: Text.ElideRight
                                palette.windowText: Commons.Color.popups.text
                                font.family: Style.font.family
                                font.pixelSize: Style.font.body

                                HoverHandler {
                                    id: adaptiveColorsDelayHover
                                }

                                YassmToolTip {
                                    visible: adaptiveColorsDelayHover.hovered
                                    text: Yassm.I18n.t("settings.colors_delay_tip")
                                }
                            }

                            NumberField {
                                id: adaptiveColorsDelayField

                                Layout.preferredWidth: Style.space(96)
                                Layout.preferredHeight: Style.spacing.controlHeight
                                Layout.alignment: Qt.AlignVCenter
                                label: ""
                                from: 0
                                to: 3600
                                stepSize: 1
                                fieldWidth: Style.space(96)
                                value: root.hostWidget ? root.hostWidget.showColorsDelay : 0
                                foreground: Commons.Color.popups.text
                                fontFamily: Style.font.family

                                Component.onCompleted: field.locale = Qt.locale("C")

                                onModified: function (value) {
                                    if (!root.hostWidget) {
                                        return;
                                    }

                                    root.hostWidget.updateSetting("showColorsDelay", value);
                                    field.value = Qt.binding(function () {
                                        return root.hostWidget ? root.hostWidget.showColorsDelay : 0;
                                    });
                                }
                            }

                            Connections {
                                target: adaptiveColorsDelayField.field.contentItem

                                function onAccepted() {
                                    root.commitAdaptiveColorsDelay(adaptiveColorsDelayField.field);
                                    adaptiveColorsDelayField.field.focus = false;
                                    adaptiveColorsDelayField.field.contentItem.focus = false;
                                }

                                function onEditingFinished() {
                                    root.commitAdaptiveColorsDelay(adaptiveColorsDelayField.field);
                                }
                            }

                            Label {
                                Layout.preferredWidth: Style.space(34)
                                Layout.alignment: Qt.AlignVCenter
                                text: "s"
                                elide: Text.ElideRight
                                palette.windowText: Qt.darker(Commons.Color.popups.text, 1.4)
                                font.family: Style.font.family
                                font.pixelSize: Style.font.bodySmall
                            }
                        }

                        ThemeRoleTable {
                            hostWidget: root.hostWidget
                            surface: "bar"
                            revision: root.themeRevision

                            onScrollRequested: function (deltaY) {
                                root.scrollPanel(deltaY);
                            }
                        }
                    }

                    RowLayout {
                        Layout.leftMargin: Style.space(18)
                        Layout.fillWidth: true
                        Layout.topMargin: Style.space(10)
                        Layout.bottomMargin: Style.space(2)
                        spacing: Style.space(4)

                        Text {
                            id: themeTooltipChevron

                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: Style.space(10)
                            text: String.fromCodePoint(root.openSubsection === "themeTooltip" ? 0xF0140 : 0xF0142)
                            color: themeTooltipChevronArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body

                            MouseArea {
                                id: themeTooltipChevronArea

                                anchors.fill: parent
                                anchors.margins: -Style.space(4)
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor

                                onClicked: root.toggleSubsection("themeTooltip")
                            }
                        }

                        Text {
                            text: Yassm.I18n.t("settings.theme_tooltip")
                            color: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                            font.bold: true

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor

                                onClicked: root.toggleSubsection("themeTooltip")
                            }

                            HoverHandler {
                                id: themeTooltipHeaderHover
                            }

                            YassmToolTip {
                                visible: themeTooltipHeaderHover.hovered
                                text: Yassm.I18n.t("settings.theme_tooltip_tip")
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        PillButton {
                            id: themeTooltipCopy

                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.copy_from_desktop")
                            tip: Yassm.I18n.t("settings.copy_from_desktop_tip")
                            fontFamily: Style.font.family
                            foreground: Commons.Color.popups.text

                            onClicked: root.copyThemeSurface("desktop")
                        }

                        PillButton {
                            id: themeTooltipReset

                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.reset")
                            tip: Yassm.I18n.t("settings.reset_tip")
                            fontFamily: Style.font.family
                            foreground: Commons.Color.popups.text

                            onClicked: root.resetThemeSurface("tooltip")
                        }
                    }

                    ColumnLayout {
                        objectName: "settingsSubmenu"
                        Layout.fillWidth: true
                        Layout.leftMargin: Style.space(18)
                        visible: root.openSection === "theme" && root.openSubsection === "themeTooltip"
                        spacing: Style.space(2)

                        CompactToggle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.toggleRowHeight
                            label: Yassm.I18n.t("settings.accent_figures")
                            fontFamily: Style.font.family
                            titleSize: Style.font.body
                            foreground: Commons.Color.popups.text
                            checked: root.hostWidget ? root.hostWidget.accentFigures : true

                            HoverHandler {
                                id: themeTooltipAccentHover
                            }

                            YassmToolTip {
                                visible: themeTooltipAccentHover.hovered
                                text: Yassm.I18n.t("settings.accent_figures_tip")
                            }

                            onClicked: {
                                if (root.hostWidget) {
                                    root.hostWidget.updateSetting("accentFigures", !checked);
                                }
                            }
                        }

                        ThemeRoleTable {
                            hostWidget: root.hostWidget
                            surface: "tooltip"
                            revision: root.themeRevision

                            onScrollRequested: function (deltaY) {
                                root.scrollPanel(deltaY);
                            }
                        }
                    }

                    RowLayout {
                        Layout.leftMargin: Style.space(18)
                        Layout.fillWidth: true
                        Layout.topMargin: Style.space(10)
                        Layout.bottomMargin: Style.space(2)
                        spacing: Style.space(4)

                        Text {
                            id: themeDesktopChevron

                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: Style.space(10)
                            text: String.fromCodePoint(root.openSubsection === "themeDesktop" ? 0xF0140 : 0xF0142)
                            color: themeDesktopChevronArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body

                            MouseArea {
                                id: themeDesktopChevronArea

                                anchors.fill: parent
                                anchors.margins: -Style.space(4)
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor

                                onClicked: root.toggleSubsection("themeDesktop")
                            }
                        }

                        Text {
                            text: Yassm.I18n.t("settings.theme_desktop")
                            color: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                            font.bold: true

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor

                                onClicked: root.toggleSubsection("themeDesktop")
                            }

                            HoverHandler {
                                id: themeDesktopHeaderHover
                            }

                            YassmToolTip {
                                visible: themeDesktopHeaderHover.hovered
                                text: Yassm.I18n.t("settings.theme_desktop_tip")
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                        }

                        PillButton {
                            id: themeDesktopCopy

                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.copy_from_tooltip")
                            tip: Yassm.I18n.t("settings.copy_from_tooltip_tip")
                            fontFamily: Style.font.family
                            foreground: Commons.Color.popups.text

                            onClicked: root.copyThemeSurface("tooltip")
                        }

                        PillButton {
                            id: themeDesktopReset

                            Layout.alignment: Qt.AlignVCenter
                            text: Yassm.I18n.t("settings.reset")
                            tip: Yassm.I18n.t("settings.reset_tip")
                            fontFamily: Style.font.family
                            foreground: Commons.Color.popups.text

                            onClicked: root.resetThemeSurface("desktop")
                        }
                    }

                    ColumnLayout {
                        objectName: "settingsSubmenu"
                        Layout.fillWidth: true
                        Layout.leftMargin: Style.space(18)
                        visible: root.openSection === "theme" && root.openSubsection === "themeDesktop"
                        spacing: Style.space(2)

                        CompactToggle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.toggleRowHeight
                            label: Yassm.I18n.t("settings.accent_figures")
                            fontFamily: Style.font.family
                            titleSize: Style.font.body
                            foreground: Commons.Color.popups.text
                            checked: root.hostWidget ? root.hostWidget.desktopAccentFigures : true

                            HoverHandler {
                                id: themeDesktopAccentHover
                            }

                            YassmToolTip {
                                visible: themeDesktopAccentHover.hovered
                                text: Yassm.I18n.t("settings.accent_figures_tip")
                            }

                            onClicked: {
                                if (root.hostWidget) {
                                    root.hostWidget.updateSetting("desktopAccentFigures", !checked);
                                }
                            }
                        }

                        ThemeRoleTable {
                            hostWidget: root.hostWidget
                            surface: "desktop"
                            revision: root.themeRevision

                            onScrollRequested: function (deltaY) {
                                root.scrollPanel(deltaY);
                            }
                        }
                    }

                }

            }
        }

        Rectangle {
            visible: root.dragActive
            z: 100
            x: Math.min(settingsPanel.width - width - Style.space(8), Math.max(Style.space(8), root.dragX))
            y: Math.min(settingsPanel.height - height - Style.space(8), Math.max(Style.space(8), root.dragY))
            width: Style.space(220)
            height: Style.space(34)
            radius: Style.cornerRadius
            color: Commons.Color.popups.background
            border.width: 1
            border.color: Commons.Color.accent
            opacity: 0.96

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                spacing: Style.space(8)

                Text {
                    Layout.alignment: Qt.AlignVCenter
                    text: String.fromCodePoint(root.dragIcon)
                    color: Commons.Color.accent
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                }

                Label {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    text: root.dragLabel
                    elide: Text.ElideRight
                    palette.windowText: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                }
            }
        }

        // A visible track behind the handle: the bar reads as a scrollbar and
        // the thumb's travel is obvious, not a thin line lost at the edge.
        Rectangle {
            id: scrollTrack

            visible: root.needsScroll
            x: settingsFlick.x + settingsFlick.width - Style.space(12)
            y: settingsFlick.y
            width: Style.space(12)
            height: settingsFlick.height
            radius: width / 2
            color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, trackMouse.containsMouse ? 0.24 : 0.15)

            // The empty track pages the panel up or down, like the scrollbar
            // of a desktop toolkit; the handle keeps its own drag area above.
            // A wider invisible target than the 12 px track makes it easy.
            MouseArea {
                id: trackMouse

                width: Style.space(20)
                height: parent.height
                x: (parent.width - width) / 2
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor

                onPressed: function (mouse) {
                    const maxOffset = Math.max(1, settingsFlick.contentHeight - settingsFlick.height);
                    const handleTop = (settingsFlick.height - scrollIndicator.handleHeight) * (settingsFlick.contentY / maxOffset);
                    const page = settingsFlick.height;

                    root.scrollPanel(mouse.y < handleTop + scrollIndicator.handleHeight / 2 ? page : -page);
                }
            }
        }

        Rectangle {
            id: scrollIndicator

            readonly property real maxOffset: Math.max(1, settingsFlick.contentHeight - settingsFlick.height)
            readonly property real handleHeight: Math.max(Style.space(24), settingsFlick.height * settingsFlick.height / Math.max(1, settingsFlick.contentHeight))

            visible: root.needsScroll
            width: Style.space(12)
            height: handleHeight
            radius: width / 2
            color: Qt.rgba(Commons.Color.accent.r, Commons.Color.accent.g, Commons.Color.accent.b, 0.5)
            x: settingsFlick.x + settingsFlick.width - width
            y: settingsFlick.y + (settingsFlick.height - height) * (settingsFlick.contentY / maxOffset)

            // A wider invisible target than the 12 px handle: easy to grab.
            MouseArea {
                width: Style.space(20)
                height: parent.height
                x: (parent.width - width) / 2
                cursorShape: Qt.PointingHandCursor
                property real dragStartY: 0
                property real dragStartContentY: 0

                onPressed: function (mouse) {
                    dragStartY = mouse.y;
                    dragStartContentY = settingsFlick.contentY;
                }

                onPositionChanged: function (mouse) {
                    if (!pressed) {
                        return;
                    }

                    const range = Math.max(1, settingsFlick.height - scrollIndicator.height);
                    const offset = (mouse.y - dragStartY) * scrollIndicator.maxOffset / range;
                    settingsFlick.contentY = Math.max(0, Math.min(scrollIndicator.maxOffset, dragStartContentY + offset));
                }
            }
        }

        // In-panel themed file picker for export/import: folder browsing,
        // name field and JSON filter, styled with the Omarchy palette instead
        // of opening a stock GTK dialog over the layer surface.
        FocusScope {
            id: fileDialogOverlay

            anchors.fill: parent
            z: 55
            focus: visible
            visible: root.fileDialogOpen
            onVisibleChanged: {
                if (visible) {
                    forceActiveFocus();
                }
            }

            FolderListModel {
                id: fileFolderModel

                folder: root.fileDialogUrl(root.fileDialogDir)
                showDirs: true
                showFiles: true
                showDirsFirst: true
                showHidden: false
                nameFilters: ["*.json"]
                sortField: FolderListModel.Name
            }

            Connections {
                target: fileFolderModel

                function onRowsInserted() {
                    root.scheduleFileDialogRefresh();
                }

                function onRowsRemoved() {
                    root.scheduleFileDialogRefresh();
                }

                function onModelReset() {
                    root.scheduleFileDialogRefresh();
                }

                function onStatusChanged() {
                    root.scheduleFileDialogRefresh();
                }

                function onCountChanged() {
                    root.scheduleFileDialogRefresh();
                }
            }

            Rectangle {
                anchors.fill: parent
                radius: settingsPanel.radius
                color: Qt.rgba(0, 0, 0, 0.55)
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                hoverEnabled: true

                onPressed: function (mouse) {
                    mouse.accepted = true;
                }
                onWheel: function (wheel) {
                    wheel.accepted = true;
                }
            }

            BorderSurface {
                id: fileDialogCard

                anchors.centerIn: parent
                width: Math.min(settingsPanel.width - Style.space(32), Style.space(540))
                height: Math.min(settingsPanel.height - Style.space(28), Style.space(440))
                radius: Style.cornerRadius
                color: Commons.Color.popups.background
                borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.popups.border, Style.normalBorderWidth)
                palette.windowText: Commons.Color.popups.text

                Item {
                    anchors.fill: parent
                    anchors.margins: Style.space(14)

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: Style.space(8)

                        Text {
                            Layout.fillWidth: true
                            textFormat: Text.PlainText
                            text: Yassm.I18n.t(root.fileDialogMode === "export" ? "settings.export_title" : "settings.import_title")
                            color: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.subtitle
                            font.bold: true
                            wrapMode: Text.WordWrap
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 1
                            color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Style.space(6)

                            PillButton {
                                text: "↑"
                                tip: Yassm.I18n.t("settings.file_up")
                                foreground: Commons.Color.popups.text
                                fontFamily: Style.font.family
                                onClicked: root.fileDialogUp()
                            }

                            PillButton {
                                text: Yassm.I18n.t("settings.file_home")
                                foreground: Commons.Color.popups.text
                                fontFamily: Style.font.family
                                onClicked: root.fileDialogGoHome()
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: Style.space(26)
                                radius: Style.cornerRadius
                                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
                                border.width: 1
                                border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

                                TextInput {
                                    id: pathInput

                                    anchors.fill: parent
                                    anchors.leftMargin: Style.space(8)
                                    anchors.rightMargin: Style.space(8)
                                    verticalAlignment: TextInput.AlignVCenter
                                    color: Commons.Color.popups.text
                                    selectionColor: Commons.Color.accent
                                    selectedTextColor: Commons.Color.popups.background
                                    font.family: Style.font.family
                                    font.pixelSize: Style.font.body
                                    clip: true
                                    selectByMouse: true

                                    onAccepted: root.setFileDialogDir(pathInput.text)
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Style.space(6)

                            Text {
                                text: Yassm.I18n.t("settings.file_name")
                                color: Commons.Color.popups.text
                                font.family: Style.font.family
                                font.pixelSize: Style.font.body
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: Style.space(26)
                                radius: Style.cornerRadius
                                color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.06)
                                border.width: 1
                                border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.14)

                                TextInput {
                                    id: nameInput

                                    anchors.fill: parent
                                    anchors.leftMargin: Style.space(8)
                                    anchors.rightMargin: Style.space(8)
                                    verticalAlignment: TextInput.AlignVCenter
                                    color: Commons.Color.popups.text
                                    selectionColor: Commons.Color.accent
                                    selectedTextColor: Commons.Color.popups.background
                                    font.family: Style.font.family
                                    font.pixelSize: Style.font.body
                                    clip: true
                                    selectByMouse: true

                                    onAccepted: root.fileDialogConfirm()
                                }
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            radius: Style.cornerRadius
                            color: Qt.rgba(0, 0, 0, 0.18)
                            border.width: 1
                            border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.10)

                            ListView {
                                id: fileListView

                                anchors.fill: parent
                                anchors.margins: Style.space(4)
                                clip: true
                                spacing: 1

                                ScrollBar.vertical: ScrollBar {
                                    policy: fileListView.contentHeight > fileListView.height
                                        ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                                }

                                model: root.fileDialogEntries

                                delegate: Rectangle {
                                    id: fileDelegate

                                    required property var modelData
                                    required property int index

                                    readonly property string fileName: String(modelData ? modelData.fileName : "")
                                    readonly property string filePath: String(modelData ? modelData.filePath : "")
                                    readonly property bool isDir: modelData ? modelData.isDir === true : false
                                    readonly property bool selected: fileDelegate.isDir
                                        ? (root.fileDialogDir === fileDelegate.filePath)
                                        : (root.fileDialogSelectedPath === fileDelegate.filePath)

                                    width: fileListView.width - Style.space(8)
                                    height: Style.space(26)
                                    radius: Math.max(2, Style.cornerRadius - 2)
                                    color: {
                                        const base = Commons.Color.popups.text;
                                        const active = fileRowMouse.containsMouse || fileDelegate.selected;

                                        return Qt.rgba(base.r, base.g, base.b, active ? 0.10 : 0);
                                    }

                                    Row {
                                        anchors.fill: parent
                                        anchors.leftMargin: Style.space(6)
                                        anchors.rightMargin: Style.space(6)
                                        spacing: Style.space(8)

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: String.fromCodePoint(fileDelegate.isDir ? 0xF07B : 0xF0F6)
                                            color: fileDelegate.isDir ? Commons.Color.accent : Commons.Color.popups.text
                                            font.family: Style.font.family
                                            font.pixelSize: Style.font.body
                                        }

                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: parent.width - Style.space(28)
                                            text: fileDelegate.fileName
                                            color: Commons.Color.popups.text
                                            font.family: Style.font.family
                                            font.pixelSize: Style.font.body
                                            elide: Text.ElideMiddle
                                        }
                                    }

                                    MouseArea {
                                        id: fileRowMouse

                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor

                                        onClicked: {
                                            if (fileDelegate.isDir) {
                                                root.fileDialogSelectedPath = "";
                                                root.setFileDialogDir(fileDelegate.filePath);
                                                return;
                                            }

                                            root.fileDialogSelectedPath = fileDelegate.filePath;
                                            nameInput.text = fileDelegate.fileName;
                                        }

                                        onDoubleClicked: {
                                            if (!fileDelegate.isDir) {
                                                root.fileDialogSelectedPath = fileDelegate.filePath;
                                                nameInput.text = fileDelegate.fileName;
                                                root.fileDialogConfirm();
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: fileDialogOkButton.implicitHeight

                            PillButton {
                                id: fileDialogOkButton

                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                text: Yassm.I18n.t("common.ok")
                                foreground: Commons.Color.popups.text
                                fontFamily: Style.font.family
                                onClicked: root.fileDialogConfirm()
                            }

                            PillButton {
                                anchors.right: fileDialogOkButton.left
                                anchors.rightMargin: Style.space(8)
                                anchors.verticalCenter: parent.verticalCenter
                                text: Yassm.I18n.t("common.cancel")
                                foreground: Commons.Color.popups.text
                                fontFamily: Style.font.family
                                onClicked: root.fileDialogOpen = false
                            }
                        }
                    }
                }
            }
        }

        // Themed modal for confirmations, errors and notices: the panel is a
        // layer surface, so drawing the dialog here keeps the Omarchy theme
        // instead of flashing a stock desktop window over it.
        FocusScope {
            id: themedDialog

            anchors.fill: parent
            z: 50
            focus: visible
            visible: root.dialogOpen
            onVisibleChanged: {
                if (visible) {
                    forceActiveFocus();
                }
            }

            Rectangle {
                anchors.fill: parent
                radius: settingsPanel.radius
                color: Qt.rgba(0, 0, 0, 0.55)
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.AllButtons
                hoverEnabled: true

                onPressed: function (mouse) {
                    mouse.accepted = true;
                }
                onWheel: function (wheel) {
                    wheel.accepted = true;
                }
            }

            BorderSurface {
                id: dialogCard

                // Size the card from the message viewport explicitly: Column's
                // implicitHeight can lag behind a Flickable whose height is
                // clamped, which used to cut the import warning short.
                readonly property real dialogFixedHeight: dialogTitleText.implicitHeight
                    + dialogDivider.height + dialogButtons.height
                    + Style.space(30) + Style.space(28)

                anchors.centerIn: parent
                width: Math.min(settingsPanel.width - Style.space(32), Style.space(560))
                height: Math.min(settingsPanel.height - Style.space(32),
                    Math.max(Style.space(180), dialogFixedHeight + dialogMessageFlick.height))
                radius: Style.cornerRadius
                color: Commons.Color.popups.background
                borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.popups.border, Style.normalBorderWidth)
                palette.windowText: Commons.Color.popups.text

                Column {
                    id: dialogColumn

                    anchors.fill: parent
                    anchors.margins: Style.space(14)
                    spacing: Style.space(10)

                    Text {
                        id: dialogTitleText

                        width: parent.width
                        textFormat: Text.PlainText
                        text: root.dialogTitle
                        color: root.dialogKind === "error" ? Commons.Color.urgent : Commons.Color.popups.text
                        font.family: Style.font.family
                        font.pixelSize: Style.font.subtitle
                        font.bold: true
                        wrapMode: Text.WordWrap
                    }

                    Rectangle {
                        id: dialogDivider

                        width: parent.width
                        height: 1
                        color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.12)
                    }

                    Flickable {
                        id: dialogMessageFlick

                        readonly property real maxHeight: Math.max(Style.space(60),
                            settingsPanel.height - Style.space(32) - dialogCard.dialogFixedHeight)

                        width: parent.width
                        height: Math.min(dialogMessageText.implicitHeight, maxHeight)
                        contentWidth: width
                        contentHeight: dialogMessageText.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        ScrollBar.vertical: ScrollBar {
                            policy: dialogMessageFlick.contentHeight > dialogMessageFlick.height
                                ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                        }

                        Text {
                            id: dialogMessageText

                            width: dialogMessageFlick.width - Style.space(14)
                            textFormat: Text.PlainText
                            text: root.dialogMessage
                            color: Commons.Color.popups.text
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body
                            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                        }
                    }

                    Item {
                        id: dialogButtons

                        width: parent.width
                        height: dialogOkButton.implicitHeight

                        PillButton {
                            id: dialogOkButton

                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            visible: root.dialogKind !== "wait"
                            text: Yassm.I18n.t("common.ok")
                            foreground: Commons.Color.popups.text
                            accent: root.dialogKind === "error" ? Commons.Color.urgent : Commons.Color.accent
                            fontFamily: Style.font.family
                            onClicked: root.dismissDialog(true)
                        }

                        PillButton {
                            anchors.right: dialogOkButton.left
                            anchors.rightMargin: Style.space(8)
                            anchors.verticalCenter: parent.verticalCenter
                            visible: root.dialogKind === "question"
                            text: Yassm.I18n.t("common.cancel")
                            foreground: Commons.Color.popups.text
                            fontFamily: Style.font.family
                            onClicked: root.dismissDialog(false)
                        }
                    }
                }
            }
        }

        PanelKeyCatcher {
            anchors.fill: parent
            blocked: root.commandEditing || root.dialogOpen || root.fileDialogOpen

            onCloseRequested: {
                if (root.hostWidget) {
                    root.hostWidget.close();
                }
            }
        }
    }
}
