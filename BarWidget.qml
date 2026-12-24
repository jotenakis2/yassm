pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib" as Yassm
import "lib/DesktopGeometry.js" as DesktopGeometry

BarWidget {
    id: root

    moduleName: "io.github.jotenakis2.yassm"

    // The manifest stays the single source of truth for the version shown on
    // the settings widget hover.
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

    readonly property string procSnapshotPath: decodeURIComponent(Qt.resolvedUrl("scripts/proc-snapshot.sh").toString().replace("file://", ""))
    readonly property string diskIoScriptPath: decodeURIComponent(Qt.resolvedUrl("scripts/disk-io.sh").toString().replace("file://", ""))
    readonly property string alertsViewScriptPath: decodeURIComponent(Qt.resolvedUrl("scripts/alerts-view.sh").toString().replace("file://", ""))
    readonly property string sensorsOpenScriptPath: decodeURIComponent(Qt.resolvedUrl("scripts/sensors-open.sh").toString().replace("file://", ""))
    readonly property string commandOpenScriptPath: decodeURIComponent(Qt.resolvedUrl("scripts/command-open.sh").toString().replace("file://", ""))
    readonly property string appLauncherScriptPath: decodeURIComponent(Qt.resolvedUrl("scripts/launch-app.sh").toString().replace("file://", ""))
    readonly property string appListScriptPath: decodeURIComponent(Qt.resolvedUrl("scripts/list-apps.sh").toString().replace("file://", ""))
    readonly property string historyScriptPath: decodeURIComponent(Qt.resolvedUrl("scripts/save-history.sh").toString().replace("file://", ""))
    readonly property string historyLoadScriptPath: decodeURIComponent(Qt.resolvedUrl("scripts/load-history.sh").toString().replace("file://", ""))
    readonly property string recordScriptPath: decodeURIComponent(Qt.resolvedUrl("scripts/record-write.sh").toString().replace("file://", ""))
    readonly property string alertsLogScriptPath: decodeURIComponent(Qt.resolvedUrl("scripts/alerts-log.sh").toString().replace("file://", ""))
    readonly property string pidActionScriptPath: decodeURIComponent(Qt.resolvedUrl("scripts/pid-action.py").toString().replace("file://", ""))
    readonly property string pidPythonPath: "/usr/bin/python3"
    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/yassm"
    readonly property string recorderDirPath: root.stateDir + "/recorder"
    // Filled on demand for the click picker in Settings.
    property var clickAppChoices: []

    function loadClickApps() {
        if (!appsListProcess.running) {
            appsListProcess.running = true;
        }
    }

    // Linux USER_HZ is 100 on the supported architectures.
    readonly property int clkTck: 100
    // Bounds for the compact proc-snapshot output, matching
    // scripts/proc-snapshot.sh: a truncated or oversized sweep is rejected
    // whole so the previous baseline stays untouched.
    readonly property int procSnapshotMaxChars: 1048576
    readonly property int procSnapshotMaxLines: 8194
    readonly property int procSnapshotMaxProcesses: 8192
    readonly property int procSnapshotMaxLine: 4096
    readonly property int procSnapshotMaxName: 64

    property var cpuSnapshot: null
    property real cpuSnapshotTime: 0
    // Global counts from the process snapshot: userland processes and the
    // sum of their thread counts (kernel threads excluded, like htop). Zero
    // until a snapshot lands; the LOAD bubble reads them only while its
    // switch is on.
    property int taskCount: 0
    property int threadCount: 0
    // Timestamped rings of the counts for the LOAD bubble's peak suffix.
    // They are only sampled while a process snapshot runs and drop entries
    // older than the configured graph window.
    property var taskHistory: []
    property var threadHistory: []

    property string hoveredSegment: ""
    // Segment waiting behind the short pinned-hover delay.
    property string pinnedHoverKey: ""

    // Desktop widget: a module's tooltip kept on the wallpaper, below the
    // windows. Off by default, chosen in Settings → Modules.
    // Desktop widgets: one stack per corner, each stack a list of modules.
    // A module is enabled by its presence in `desktopWidgets`; the old
    // single-widget keys are migrated on read.
    readonly property var desktopWidgets: {
        const stored = root.setting("desktopWidgets", null);

        if (stored && typeof stored === "object" && !Array.isArray(stored)) {
            const result = {};

            for (const key in stored) {
                result[key === "battery" ? "power" : key] = stored[key];
            }

            return result;
        }

        if (root.setting("desktopWidget", false) === true) {
            const module = String(root.setting("desktopModule", "cpu") || "cpu") === "battery" ? "power" : String(root.setting("desktopModule", "cpu") || "cpu");
            const corner = String(root.setting("desktopCorner", "top-right") || "top-right");
            const migrated = {};

            migrated[module] = { corner: corner };

            return migrated;
        }

        return {};
    }
    readonly property var desktopModules: Object.keys(root.desktopWidgets || ({}))
    // Persistent visibility switch for the desktop stacks. The desktop-widgets
    // click preset only ever shows them; a stored hidden state still keeps
    // the surfaces off until restored. No widget configured leaves it a no-op.
    readonly property bool desktopWidgetsVisible: setting("desktopWidgetsVisible", true) === true
    readonly property bool desktopActive: root.desktopModules.length > 0 && root.desktopWidgetsVisible
    readonly property string desktopScreenSetting: String(root.setting("desktopScreen", "") || "")
    function desktopNumber(name, fallback, minimum, maximum) {
        const raw = Number(root.setting(name, fallback));
        const value = Number.isFinite(raw) ? Math.round(raw) : fallback;

        return Math.max(minimum, Math.min(maximum, value));
    }
    readonly property int desktopInset: root.desktopNumber("desktopInset", 16, 0, 64)
    readonly property int desktopGap: root.desktopNumber("desktopGap", 8, 0, 64)
    // "vertical" stacks the modules in a column; "horizontal" lines them up
    // in a row. A column shares one width, a row one height.
    readonly property string desktopDirection: String(root.setting("desktopDirection", "vertical")) === "horizontal" ? "horizontal" : "vertical"
    // What a desktop bubble's title shows: the module text, its logo, or both.
    readonly property bool desktopTitleText: root.setting("desktopTitleText", true) === true
    readonly property bool desktopTitleLogo: root.setting("desktopTitleLogo", true) === true
    // "all" keeps the stacks on every workspace; a slot number or a list of
    // slots (the numbers the bar shows, 1-10) limits them to the workspaces
    // the user picked. Hyprland numbers each monitor's ten in a block (the
    // second workspace of a block starting at 11 has id 12 but reads "2"), so
    // the raw id is never what the setting stores. A layer surface cannot be
    // bound to a workspace, so the stack hides its surface instead.
    //
    // The plural key is new: the single `desktopWorkspace` key is still read
    // when it is absent, so an existing configuration keeps its exact filter.
    readonly property var desktopWorkspaces: {
        const valid = /^([1-9]|10)$/;
        const clean = function (value) {
            const slot = String(value === undefined || value === null ? "" : value).trim();

            return valid.test(slot) ? slot : "";
        };
        const raw = root.setting("desktopWorkspaces", null);

        if (raw !== undefined && raw !== null) {
            if (typeof raw === "string" || typeof raw === "number") {
                const value = String(raw).trim();

                return value === "all" ? "all" : (clean(value) !== "" ? clean(value) : "all");
            }

            if (typeof raw.length === "number") {
                const slots = [];

                for (let i = 0; i < raw.length; i++) {
                    const value = String(raw[i] === undefined || raw[i] === null ? "" : raw[i]).trim();

                    if (value === "all") {
                        return "all";
                    }

                    if (clean(value) !== "" && slots.indexOf(clean(value)) < 0) {
                        slots.push(clean(value));
                    }
                }

                // Ten checked slots are every workspace: keep one canonical
                // "all" instead of a list that behaves the same.
                return slots.length > 0 && slots.length < 10 ? slots : "all";
            }

            return "all";
        }

        const legacy = String(root.setting("desktopWorkspace", "all") || "all");

        return legacy === "all" || clean(legacy) !== "" ? (legacy === "all" ? "all" : legacy) : "all";
    }
    // The setting as the settings panel's multi-select reads it: always an
    // array, with the special "all" value standing in for every workspace.
    readonly property var desktopWorkspaceValues: {
        const filter = root.desktopWorkspaces;

        if (typeof filter === "string") {
            return [filter];
        }

        const values = [];

        for (let i = 0; i < filter.length; i++) {
            values.push(String(filter[i]));
        }

        return values.length > 0 ? values : ["all"];
    }
    // The desktop stacks live on one screen, but their workspace filter is
    // expressed in that monitor's slots. Clicking the desktop-widgets preset
    // focuses that monitor's first allowed slot when the current workspace
    // does not show the stacks; "all" leaves the current workspace alone.
    readonly property string desktopMonitorName: {
        const target = root.desktopScreenTarget;
        const screens = Quickshell.screens;

        for (let i = 0; i < screens.length; i++) {
            const screen = screens[i];

            if (screen && String(screen.name) === target) {
                const monitor = Hyprland.monitorFor(screen);

                return monitor && monitor.name ? String(monitor.name) : target;
            }
        }

        return target;
    }
    readonly property int desktopFocusSlot: {
        const filter = root.desktopWorkspaces;

        if (typeof filter === "string") {
            return filter === "all" ? 0 : (Number(filter) || 0);
        }

        if (!filter || typeof filter.length !== "number") {
            return 0;
        }

        let chosen = 12;

        for (let i = 0; i < filter.length; i++) {
            const value = String(filter[i] === undefined || filter[i] === null ? "" : filter[i]).trim();

            if (value === "all") {
                return 0;
            }

            const slot = Number(value);

            if (/^([1-9]|10)$/.test(value) && slot < chosen) {
                chosen = slot;
            }
        }

        return chosen <= 10 ? chosen : 0;
    }
    readonly property bool desktopShownHere: {
        const monitor = Hyprland.focusedMonitor;

        if (!monitor || String(monitor.name) !== root.desktopMonitorName) {
            return false;
        }

        const ipc = monitor.lastIpcObject;

        if (ipc && ipc.specialWorkspace && String(ipc.specialWorkspace.name || "") !== "") {
            return false;
        }

        const workspace = monitor.activeWorkspace;
        const id = workspace ? Number(workspace.id) : -1;

        if (!(id > 0)) {
            return false;
        }

        return DesktopGeometry.workspaceVisible(root.desktopWorkspaces, ((id - 1) % 10) + 1);
    }

    function focusDesktopWorkspace(slot) {
        const target = Math.round(Number(slot) || 0);

        if (!(target >= 1 && target <= 10)) {
            return;
        }

        if (root.desktopMonitorName !== "") {
            Hyprland.dispatch("o.workspaces.focus(" + target + ", " + JSON.stringify(root.desktopMonitorName) + ")");

            return;
        }

        Hyprland.dispatch("hl.dsp.focus({ workspace = \"" + target + "\" })");
    }

    // Cap for a bubble's width; a very long mount path must not push a
    // column off the screen. Each stack computes its own shared width or
    // height, per screen.
    readonly property int desktopMaxWidth: 450
    readonly property string desktopScreenTarget: {
        const screens = Quickshell.screens;
        const saved = root.desktopScreenSetting;

        if (saved !== "" && screens.some(function (screen) { return String(screen.name) === saved; })) {
            return saved;
        }

        return screens.length > 0 ? String(screens[0].name) : "";
    }
    // One bar instance per monitor: each hosts the stacks that belong to its
    // own screen, so a multi-monitor setup does not duplicate them.
    readonly property string barScreenName: {
        const win = root.QsWindow.window;

        return win !== null && win.screen !== null ? String(win.screen.name) : "";
    }
    // One bar is enough to persist the shared history file.
    readonly property bool primaryBar: Quickshell.screens.length > 0 && root.barScreenName === String(Quickshell.screens[0].name)
    // The stacks for this screen, in corner order; modules inside a stack
    // follow the bar's module order. The stack model is cached by signature:
    // every settings write re-evaluates desktopOrder/desktopWidgets, and
    // handing Variants fresh objects would destroy and rebuild every surface.
    property var desktopStacksHere: []
    property string desktopStacksKey: ""

    function syncDesktopStacks() {
        const target = root.desktopScreenTarget;
        const stacks = [];

        if (!root.paletteMissing && root.desktopActive && target !== "" && root.barScreenName === target) {
            const corners = ["top-left", "top-center", "top-right", "middle-left", "middle-right", "bottom-left", "bottom-center", "bottom-right"];
            const order = root.desktopOrder || [];
            const widgets = root.desktopWidgets || ({});
            const collected = root.dataModules || {};

            for (let i = 0; i < corners.length; i++) {
                const corner = corners[i];
                const modules = (root.desktopModules || []).filter(function (module) {
                    if (order.indexOf(module) < 0 || collected[module] === false) {
                        return false;
                    }

                    const entry = widgets[module] || ({});
                    const configured = String(entry.corner || "top-right");

                    return configured === corner;
                }).sort(function (left, right) {
                    return order.indexOf(left) - order.indexOf(right);
                });

                if (modules.length > 0) {
                    stacks.push({
                        corner: corner,
                        modules: modules
                    });
                }
            }
        }

        const key = JSON.stringify(stacks);

        if (key !== root.desktopStacksKey) {
            root.desktopStacksKey = key;
            root.desktopStacksHere = stacks;
        }
    }

    // What the screen can actually show of the desktop stacks: a stack is in
    // `exposed` only while it is mapped for the current workspace, the output
    // is on, the session is not locked and no window covers it. Detail
    // samplers follow this map, so a masked bubble stops its readers; graph
    // histories keep running on the Data sources instead.
    readonly property var desktopExposure: {
        const shown = {};
        const stacks = desktopStacks.instances || [];

        for (let i = 0; i < stacks.length; i++) {
            const stack = stacks[i];

            if (!stack || stack.exposed !== true) {
                continue;
            }

            const modules = stack.modules || [];

            for (let j = 0; j < modules.length; j++) {
                shown[String(modules[j])] = true;
            }
        }

        return shown;
    }

    onDesktopExposureChanged: root.syncMetricsSubscriptions()

    onDesktopWidgetsChanged: {
        root.syncDesktopStacks();
        root.syncMetricsSubscriptions();

        if ((root.desktopModules || []).indexOf("net") >= 0) {
            Yassm.SystemMetrics.reloadNetworkRoute();
            Yassm.SystemMetrics.refreshNetworkDetails(root.wanLookup);
        }

        if ((root.desktopModules || []).indexOf("gpu") >= 0) {
            Yassm.SystemMetrics.refreshGpuMemory();
        }
    }

    // The widget is built as a horizontal row of modules. A vertical bar only
    // offers a barSize-wide slot, so hide gracefully instead of overflowing.
    readonly property bool barVertical: root.bar ? root.bar.vertical === true : false

    // Omarchy 4.5 renamed the ShellColor singleton to Color. When it is
    // missing every surface falls back to white, so the widget says so once
    // instead of drawing a broken bar.
    readonly property bool paletteMissing: {
        try {
            return typeof Commons.Color === "undefined" || Commons.Color === null;
        } catch (error) {
            return true;
        }
    }

    // Addresses and SSIDs are private: digits become dots (letters for the
    // SSID), so the column keeps its shape and the value keeps its secret.
    readonly property bool maskAddresses: root.setting("maskAddresses", true) === true

    // Sensors hidden from the TEMP tooltip. The key is the sensor's sysfs path
    // plus its label: the panel writes the same keys, so the setting survives
    // a restart without depending on the order sensors are enumerated in.
    readonly property var hiddenSensors: {
        // shell.json values arrive as QVariantList: Array.isArray() is false
        // even though the value behaves like an array. Normalise it like
        // moduleOrder, or every restart loses the hidden sensor set and the
        // next settings write persists the empty list.
        const raw = root.setting("hiddenSensors", []);
        const stored = raw && typeof raw.length === "number" && typeof raw !== "string"
            ? Array.prototype.slice.call(raw) : [];

        return stored.map(function (key) {
            return String(key);
        });
    }

    // Names the user gave to sensors, keyed like hiddenSensors. An empty entry
    // means "use the driver label".
    readonly property var sensorNames: {
        const stored = root.setting("sensorNames", {});

        return stored && typeof stored === "object" && !Array.isArray(stored) ? stored : {};
    }

    // Everything the content model needs beyond the sampler: the settings it
    // honours, the process tables, the GPU reading and the icons. A binding,
    // so the model follows the widget's state.
    readonly property var tooltipContext: ({
        showExtended: root.showExtended,
        extendedModules: root.extendedModules,
        compact: root.compact,
        swapInRam: root.swapInRam,
        showGraphs: root.showGraphs,
        graphScale: root.graphScale,
        graphRows: root.graphRows,
        netRateScale: root.netRateScale,
        diskRateScale: root.diskRateScale,
        netPlot: root.netPlot,
        diskPlot: root.diskPlot,
        loadOtherCpu: root.loadOtherCpu,
        loadOtherGpu: root.loadOtherGpu,
        loadOtherDisk: root.loadOtherDisk,
        loadOtherRam: root.loadOtherRam,
        loadOtherSwap: root.loadOtherSwap,
        loadOtherNet: root.loadOtherNet,
        loadOtherTasks: root.loadOtherTasks,
        loadOtherSystemd: root.loadOtherSystemd,
        loadStats: root.loadStats === true && root.loadStatsAvailable,
        loadStatsModules: root.loadStatsModules,
        loadStatsDisplay: root.loadStatsDisplay,
        taskCount: root.taskCount,
        threadCount: root.threadCount,
        taskHistory: root.taskHistory,
        threadHistory: root.threadHistory,
        loadTopCpu: root.loadTopCpu,
        loadTopRam: root.loadTopRam,
        topCpuPids: root.processMode === "app" ? root.processCpuApps : root.processCpuPids,
        topRamPids: root.processMode === "app" ? root.processMemoryApps : root.processMemoryPids,
        wanLookup: root.wanLookup,
        externalPing: root.externalPing,
        coreDisplay: root.coreDisplay,
        globalCpuAccounting: root.globalCpuAccounting,
        processCpuAccounting: root.processCpuAccounting,
        processMode: root.processMode,
        processLimit: root.maxProcesses,
        pluginVersion: root.pluginVersion,
        recordingEnabled: root.recordingEnabled,
        accentFigures: root.accentFigures,
        sectionRuleStyle: root.sectionRuleStyle,
        graphWidthChars: root.graphWidthChars,
        mounts: root.mounts,
        maskAddresses: root.maskAddresses,
        hiddenSensors: root.hiddenSensors,
        sensorNames: root.sensorNames,
        sensorLimit: root.sensorCount,
        temperatureWarm: root.temperatureWarm,
        temperatureCritical: root.temperatureCritical,
        hasPing: root.hasPing,
        hasPsim: root.hasPsim,
        processCpu: root.processCpu,
        processCpuSelf: root.processCpuSelf,
        processCpuRoot: root.processCpuRoot,
        processCpuOther: root.processCpuOther,
        processMemory: root.processMemory,
        processCpuPids: root.processCpuPids,
        processCpuApps: root.processCpuApps,
        processMemoryPids: root.processMemoryPids,
        processMemoryApps: root.processMemoryApps,
        processMemorySelfKb: root.processMemorySelfKb,
        processMemoryRootKb: root.processMemoryRootKb,
        processMemoryOtherKb: root.processMemoryOtherKb,
        diskProcesses: root.diskProcesses,
        diskApps: root.diskApps,
        mountsWidth: root.mountsWidth,
        powerWidth: root.powerWidth,
        iconUser: root.iconUser,
        iconMemory: root.iconMemory,
        iconCpu: root.iconCpu,
        iconLoadHigh: root.iconLoadHigh,
        iconSwap: root.iconSwap,
        iconZip: root.iconZip,
        iconDisk: root.iconDisk,
        iconProc: root.iconProc,
        iconGpu: root.iconGpu,
        iconWifi: root.iconWifi,
        iconEthernet: root.iconEthernet,
        iconVpn: root.iconVpn,
        iconBatteryFull: root.iconBatteryFull,
        iconBatteryEmpty: root.iconBatteryEmpty,
        iconAlert: root.iconAlert,
        iconTemp: root.iconTemp,
        iconServer: root.iconServer,
        iconGhost: root.iconGhost,
        iconUptime: root.iconUptime,
        iconPackage: root.iconPackage,
        iconPackageUpdate: root.iconPackageUpdate,
        iconFan: root.iconFan,
        iconGraph: root.iconGraph,
        setMountsWidth: function (width) {
            root.mountsWidth = width;
        },
        setPowerWidth: function (width) {
            root.powerWidth = width;
        }
    })

    // Extended data for the desktop widgets, independent from the bar popup.
    // The content model and the extra samplers read this, not `showExtended`.
    readonly property bool desktopExtended: root.setting("desktopExtended", false) === true
    // Per-module extended flags for the desktop bubbles: a module present in
    // the map overrides the global switch above.
    readonly property var desktopExtendedModules: {
        const stored = root.setting("desktopExtendedModules", {});

        return stored && typeof stored === "object" && !Array.isArray(stored) ? stored : {};
    }

    // The effective extended flag of one module on each surface: a stored
    // per-module choice wins, otherwise the old global switch still decides.
    function extendedFor(module) {
        const key = String(module);

        return Object.prototype.hasOwnProperty.call(root.extendedModules, key) ? root.extendedModules[key] === true : root.showExtended === true;
    }

    function desktopExtendedFor(module) {
        const key = String(module);

        return Object.prototype.hasOwnProperty.call(root.desktopExtendedModules, key) ? root.desktopExtendedModules[key] === true : root.desktopExtended === true;
    }
    readonly property bool desktopCompact: root.setting("desktopCompact", false) === true
    // The stacks have their own privacy mask: what is on the wallpaper need
    // not match what the bar tooltip shows.
    readonly property bool desktopMaskAddresses: root.setting("desktopMaskAddresses", true) === true
    // Graphs are a per-surface choice too: the stacks can show them, and use
    // their own scale, without touching the bar tooltip.
    readonly property bool desktopShowGraphs: root.setting("desktopShowGraphs", true) === true
    // How many of the hottest selected sensors a desktop Capteurs bubble
    // lists: 0 keeps them all.
    readonly property int desktopSensorCount: {
        const stored = Number(root.setting("desktopSensorCount", 0));

        return Number.isFinite(stored) ? Math.max(0, Math.min(10, Math.round(stored))) : 0;
    }
    // Desktop process lists (LOAD top CPU/RAM) choose their own grouping;
    // desktop bubbles never carry click actions, only the grouped labels.
    readonly property string desktopProcessMode: setting("desktopProcessMode", "process") === "app" ? "app" : "process"
    // The bar tooltip has its own cap, same 0-10 range and 0 for all.
    readonly property int sensorCount: {
        const stored = Number(root.setting("sensorCount", 0));

        return Number.isFinite(stored) ? Math.max(0, Math.min(10, Math.round(stored))) : 0;
    }
    readonly property string desktopGraphScale: root.setting("desktopGraphScale", "absolute") === "auto" ? "auto" : "absolute"
    readonly property int desktopGraphRows: {
        const value = Math.round(Number(root.setting("desktopGraphRows", 4)) || 4);

        return Math.max(2, Math.min(10, value % 2 === 0 ? value : value - 1));
    }
    readonly property string desktopNetRateScale: root.setting("desktopNetRateScale", root.setting("desktopRateScale", "log")) === "linear" ? "linear" : "log"
    readonly property string desktopDiskRateScale: root.setting("desktopDiskRateScale", root.setting("desktopRateScale", "log")) === "linear" ? "linear" : "log"
    // Accent figures are a per-surface choice: a desktop bubble can keep its
    // numbers in the normal tone while the bar tooltip accents them.
    readonly property bool desktopAccentFigures: root.setting("desktopAccentFigures", true) === true

    // Same content settings, but deliberately without the bar-only process
    // tables or the shared mounts width. Keeping those here made every CPU
    // tooltip tick rebuild all desktop bubbles, and let the desktop DISK
    // bubble write the bar width back (a refresh loop).
    //
    // This reactive context carries settings and static host values only.
    // Live samples (task counts, process tables) are pulled by the desktop's
    // own refresh tick through desktopContext(), so a bar tooltip hover or
    // sample landing cannot notify and rebuild every desktop stack.
    readonly property var desktopTooltipContext: ({
        desktop: true,
        showExtended: root.desktopExtended,
        extendedModules: root.desktopExtendedModules,
        compact: root.desktopCompact,
        swapInRam: root.desktopSwapInRam,
        showGraphs: root.desktopShowGraphs,
        graphScale: root.desktopGraphScale,
        graphRows: root.desktopGraphRows,
        netRateScale: root.desktopNetRateScale,
        diskRateScale: root.desktopDiskRateScale,
        netPlot: root.desktopNetPlot,
        diskPlot: root.desktopDiskPlot,
        loadOtherCpu: root.desktopLoadOtherCpu,
        loadOtherGpu: root.desktopLoadOtherGpu,
        loadOtherDisk: root.desktopLoadOtherDisk,
        loadOtherRam: root.desktopLoadOtherRam,
        loadOtherSwap: root.desktopLoadOtherSwap,
        loadOtherNet: root.desktopLoadOtherNet,
        loadOtherTasks: root.desktopLoadOtherTasks,
        loadOtherSystemd: root.desktopLoadOtherSystemd,
        loadStats: root.desktopLoadStats === true && root.loadStatsAvailable,
        loadStatsModules: root.loadStatsModules,
        loadStatsDisplay: root.desktopLoadStatsDisplay,
        loadTopCpu: root.desktopLoadTopCpu,
        loadTopRam: root.desktopLoadTopRam,
        wanLookup: root.wanLookup,
        externalPing: root.externalPing,
        coreDisplay: root.desktopCoreDisplay,
        globalCpuAccounting: root.globalCpuAccounting,
        processCpuAccounting: root.processCpuAccounting,
        processMode: root.desktopProcessMode,
        processLimit: root.desktopMaxProcesses,
        pluginVersion: root.pluginVersion,
        recordingEnabled: root.recordingEnabled,
        accentFigures: root.desktopAccentFigures,
        sectionRuleStyle: root.desktopSectionRuleStyle,
        graphWidthChars: root.graphWidthChars,
        mounts: root.mounts,
        maskAddresses: root.desktopMaskAddresses,
        hiddenSensors: root.hiddenSensors,
        sensorNames: root.sensorNames,
        temperatureWarm: root.temperatureWarm,
        temperatureCritical: root.temperatureCritical,
        sensorLimit: root.desktopSensorCount,
        hasPing: root.hasPing,
        hasPsim: root.hasPsim,
        mountsWidth: 0,
        setMountsWidth: function () {},
        powerWidth: 0,
        setPowerWidth: function () {},
        iconUser: root.iconUser,
        iconMemory: root.iconMemory,
        iconCpu: root.iconCpu,
        iconLoadHigh: root.iconLoadHigh,
        iconSwap: root.iconSwap,
        iconZip: root.iconZip,
        iconDisk: root.iconDisk,
        iconProc: root.iconProc,
        iconGpu: root.iconGpu,
        iconWifi: root.iconWifi,
        iconEthernet: root.iconEthernet,
        iconVpn: root.iconVpn,
        iconBatteryFull: root.iconBatteryFull,
        iconBatteryEmpty: root.iconBatteryEmpty,
        iconAlert: root.iconAlert,
        iconTemp: root.iconTemp,
        iconServer: root.iconServer,
        iconGhost: root.iconGhost,
        iconUptime: root.iconUptime,
        iconPackage: root.iconPackage,
        iconPackageUpdate: root.iconPackageUpdate,
        iconFan: root.iconFan,
        iconGraph: root.iconGraph
    })

    // Live data merged at the desktop refresh tick. Deliberately a function,
    // not a binding: process tables and task counts update while the bar
    // tooltip is hovered, and those writes must not invalidate the desktop
    // bubbles between their own ticks.
    function desktopDataContext() {
        return {
            taskCount: root.desktopLoadOtherTasks ? root.taskCount : 0,
            threadCount: root.desktopLoadOtherTasks ? root.threadCount : 0,
            taskHistory: root.desktopLoadOtherTasks ? root.taskHistory : [],
            threadHistory: root.desktopLoadOtherTasks ? root.threadHistory : [],
            topCpuPids: root.desktopLoadTopCpu ? (root.desktopProcessMode === "app" ? root.processCpuApps : root.processCpuPids) : [],
            topRamPids: root.desktopLoadTopRam ? (root.desktopProcessMode === "app" ? root.processMemoryApps : root.processMemoryPids) : [],
            processCpu: root.processCpu,
            processCpuSelf: root.processCpuSelf,
            processCpuRoot: root.processCpuRoot,
            processCpuOther: root.processCpuOther,
            processMemory: root.processMemory,
            processCpuPids: root.processCpuPids,
            processCpuApps: root.processCpuApps,
            processMemoryPids: root.processMemoryPids,
            processMemoryApps: root.processMemoryApps,
            processMemorySelfKb: root.processMemorySelfKb,
            processMemoryRootKb: root.processMemoryRootKb,
            processMemoryOtherKb: root.processMemoryOtherKb,
            diskProcesses: root.diskProcesses,
            diskApps: root.diskApps
        };
    }

    function desktopContext() {
        return Object.assign({}, root.desktopTooltipContext, root.desktopDataContext());
    }

    // The small run is drawn at 0.78 of the body size, but the advance does
    // not scale exactly with it: measure both cells instead of assuming, or a
    // right-aligned small line stops short of the bubble edge.
    // Measured on the tooltip font (Style.font.body), not on the bar font: this
    // is the size the bubble actually draws with.
    FontMetrics {
        id: bodyMetrics

        font.family: Style.font.family
        font.pixelSize: Style.font.body
    }

    FontMetrics {
        id: smallMetrics

        font.family: Style.font.family
        font.pixelSize: Style.font.body * 0.78
    }

    readonly property real smallRatio: bodyMetrics.averageCharacterWidth > 0
        ? smallMetrics.averageCharacterWidth / bodyMetrics.averageCharacterWidth
        : 0.78


    TooltipContent {
        id: tooltipModel

        smallRatio: root.smallRatio

        ctx: root.tooltipContext
    }

    readonly property var tooltipContent: {
        // A paused pinned tooltip keeps the exact content it froze, even while
        // the sampler and the settings context keep moving underneath.
        if (root.tooltipPaused && root.tooltipFrozen !== null) {
            return root.tooltipFrozen;
        }

        // Read the context so a pinned tooltip follows a settings change
        // (Compact, extended data, graph choices) instead of keeping the
        // content it built when it opened.
        const context = tooltipModel.ctx;

        if (!root.hoveredSegment) {
            return {
                title: "",
                lines: []
            };
        }

        return tooltipModel.content(root.hoveredSegment, true);
    }

    property var processCpu: []
    property var processMemory: []
    // The LOAD top lists are per process, not per name: one row per PID, so
    // each line can carry its own pid.
    property var processCpuPids: []
    property var processMemoryPids: []
    // App mode: the same readings grouped by process name and owner, from all
    // processes before the "Processes shown" limit is applied.
    property var processCpuApps: []
    property var processMemoryApps: []
    property var diskApps: []
    // Same totals split between the current user, root and the rest.
    property real processCpuSelf: 0
    property real processCpuRoot: 0
    property real processCpuOther: 0
    property real processMemorySelfKb: 0
    property real processMemoryRootKb: 0
    property real processMemoryOtherKb: 0
    property var diskProcesses: []
    property var diskIoSnapshot: null

    property bool hasBtop: false
    property bool hasHtop: false
    property bool hasPing: false
    property bool hasPsim: false

    property bool showCpu: setting("showCpu", true)
    property bool showMemory: setting("showMemory", true)
    property bool showSwap: setting("showSwap", false)
    property bool showGpu: setting("showGpu", false)
    property bool showPower: setting("showPower", setting("showBattery", false))
    property bool showAlerts: setting("showAlerts", false)
    // A bar-only settings glyph: no tooltip, no sampled data, clicking it
    // opens the settings panel. Installed by default.
    property bool showSettings: setting("showSettings", true)
    // Master bar-tooltip switch: off hides bar hover/pinned tooltips while
    // desktop widgets keep their own bubbles and the samples they need.
    readonly property bool showTooltips: setting("showTooltips", false) === true
    onShowTooltipsChanged: {
        if (!root.showTooltips) {
            root.tooltipPinned = false;
            root.resetTooltipPause();
            root.clearTooltip();
        } else if (root.barHovered) {
            root.updateTooltip();
        }
    }
    // Per-widget bar tooltip switches: absent means shown; the master
    // showTooltips still turns every bar tooltip off.
    readonly property var tooltipModules: {
        const stored = root.setting("tooltipModules", {});

        return stored && typeof stored === "object" && !Array.isArray(stored) ? stored : {};
    }
    function tooltipModuleOn(module) {
        const key = root.segmentModuleKey(String(module));
        const map = root.tooltipModules;

        return Object.prototype.hasOwnProperty.call(map, key) ? map[key] === true : true;
    }
    function tooltipEnabledFor(module) {
        return root.showTooltips && root.tooltipModuleOn(module);
    }
    function setTooltipModule(module, on) {
        const key = root.segmentModuleKey(String(module));
        const next = root.copyMap(root.tooltipModules);

        next[key] = on === true;
        root.updateSetting("tooltipModules", next);
    }
    onTooltipModulesChanged: {
        if (root.hoveredSegment !== "" && !root.tooltipEnabledFor(root.hoveredSegment)) {
            root.tooltipPinned = false;
            root.resetTooltipPause();
            root.clearTooltip();
        }
    }
    // Metric alert thresholds (percent) and the persistence they share, in
    // seconds. The sampler owns the clocks and the flags; these only push its
    // configuration, so the tooltip and the bar read one evaluation.
    readonly property int alertAge: Math.max(0, Math.min(600, Number(setting("alertAge", 60)) || 0))
    readonly property int alertDisk: Math.max(1, Math.min(100, Number(setting("alertDisk", 95)) || 95))
    readonly property int alertMemory: Math.max(1, Math.min(100, Number(setting("alertMemory", 95)) || 95))
    readonly property int alertBattery: Math.max(1, Math.min(100, Number(setting("alertBattery", 20)) || 20))
    readonly property int alertCpu: {
        const maximum = root.globalCpuAccounting === "core" ? Math.max(100, (Number(Yassm.SystemMetrics.nproc) || 1) * 100) : 100;

        return Math.max(1, Math.min(maximum, Number(setting("alertCpu", 95)) || 95));
    }
    // The normalised load can pass 100 % on an overloaded machine, so this
    // one runs to 200 %; 0 is a real choice (raise as soon as anything runs).
    readonly property int alertLoad: {
        const value = Number(setting("alertLoad", 95));

        return Number.isFinite(value) ? Math.max(0, Math.min(200, Math.round(value))) : 95;
    }
    onAlertAgeChanged: root.applyAlertSettings()
    onAlertDiskChanged: root.applyAlertSettings()
    onAlertMemoryChanged: root.applyAlertSettings()
    onAlertBatteryChanged: root.applyAlertSettings()
    onAlertCpuChanged: root.applyAlertSettings()
    onAlertLoadChanged: root.applyAlertSettings()
    onGlobalCpuAccountingChanged: root.applyAlertSettings()
    property bool showUptime: setting("showUptime", false)
    property bool showPackages: setting("showPackages", false)
    // Which number the bar Packages segment shows: the installed total or the
    // pending upgrades. The tooltip always carries both.
    readonly property string packagesDisplay: setting("packagesDisplay", "total") === "updates" ? "updates" : "total"
    // Which reading the bar DISK segment shows: root filesystem usage (the
    // default) or the busier I/O direction, like the desktop title.
    readonly property string diskDisplay: setting("diskDisplay", "usage") === "io" ? "io" : "usage"
    // DISK I/O is one merged segment by default, like NET: the busier
    // direction's lowercase mark and rate. With Single off, reads and writes
    // get their own segments and tooltips.
    readonly property bool diskSingle: setting("diskSingle", true) === true
    // LOAD bar reading: relative percentage (load1 / cores) or the absolute
    // 1-minute load average.
    readonly property string loadDisplay: setting("loadDisplay", "relative") === "absolute" ? "absolute" : "relative"
    readonly property string desktopPackagesDisplay: setting("desktopPackagesDisplay", "total") === "updates" ? "updates" : "total"
    // The bar Packages segment can wait for the first pending upgrade: hidden
    // at zero or while the check has not answered, so it only appears when
    // there is something to act on.
    readonly property bool packagesPendingOnly: setting("packagesPendingOnly", false) === true
    property bool showExtended: setting("extendedTooltips", true)
    // Per-module extended flags for the bar tooltips: a module present in the
    // map overrides the global switch above.
    readonly property var extendedModules: {
        const stored = root.setting("extendedModules", {});

        return stored && typeof stored === "object" && !Array.isArray(stored) ? stored : {};
    }
    // Compact tooltips drop the empty line above each section.
    readonly property bool compact: setting("compact", false) === true
    // The RAM bubble can repeat the Swap rows: usage, devices, zram and zswap,
    // with no graph and no section titles of their own. Per surface, like the
    // other content choices.
    readonly property bool swapInRam: setting("swapInRam", false) === true
    readonly property bool desktopSwapInRam: setting("desktopSwapInRam", false) === true
    // Bar tooltips can repeat the module's bar reading at the right of their
    // title, the way a desktop bubble already does.
    readonly property bool tooltipTitleValue: setting("tooltipTitleValue", false) === true
    // And they can wear the module's icon before the title, like a desktop
    // bubble. Off by default: an existing tooltip keeps its exact title.
    readonly property bool tooltipTitleIcon: setting("tooltipTitleIcon", false) === true
    property bool showNet: setting("showNet", true)
    // NET as one segment: the icon shows Wi-Fi or Ethernet and the value
    // carries the busier direction's arrow and rate. The two-segment layout
    // stays available when Single is off.
    readonly property bool netSingle: setting("netSingle", true) === true
    // Public-address lookup is a separate opt-in; the provider is named in
    // Settings → Data. Off means the WAN row stays local and reads `--`.
    readonly property bool wanLookup: setting("wanLookup", false) === true
    // External latency probe: a second, separate opt-in. Off means the latency
    // row pings the local gateway and nothing leaves the machine.
    readonly property bool externalPing: setting("externalPing", false) === true
    // Long-term recorder: opt-in, private CSV.zst streams, independent from
    // what the bar or desktop shows.
    readonly property bool recordingEnabled: setting("recordingEnabled", false) === true
    readonly property int recordingDays: {
        const value = Math.round(Number(setting("recordingDays", 7)));
        return Number.isFinite(value) ? Math.max(1, Math.min(30, value)) : 7;
    }
    readonly property int recordingMaxMb: {
        const value = Math.round(Number(setting("recordingMaxMb", 256)));
        return Number.isFinite(value) ? Math.max(16, Math.min(2048, value)) : 256;
    }
    readonly property var recordingModules: {
        const next = {
            cpu: true,
            memory: true,
            swap: true,
            temp: true,
            gpu: true,
            net: true,
            disk: true,
            power: true
        };
        const stored = root.setting("recordingModules", null);

        if (stored && typeof stored === "object" && !Array.isArray(stored)) {
            for (const key in next) {
                if (Object.prototype.hasOwnProperty.call(stored, key)) {
                    next[key] = stored[key] === true;
                }
            }
        }

        return next;
    }
    readonly property string recordingSampleHeader: "t_ms,uptime_s,cpu_avg_pct,cpu_max_pct,ram_used_kb,ram_total_kb,ram_pct,swap_used_kb,swap_total_kb,swap_pct,temp_c,gpu_pct,gpu_vram_used_kb,gpu_vram_total_kb,gpu_temp_c,gpu_power_w,net_rx_kib_s,net_tx_kib_s,disk_read_kib_s,disk_write_kib_s,disk_busy_pct,root_used_kb,root_total_kb,root_pct,system_power_w,cpu_power_w,battery_pct"
    readonly property string recordingProcessHeader: "t_ms,window_s,kind,rank,pid,uid,name,cpu_s,rss_kb"
    // Cores as text (01 -> 18%) or as one vertical bar per core, per surface.
    // Numbers in the theme accent. The bar keeps the thresholds on top of it:
    // with Colors on, the state palette owns the colour.
    // One switch for the bar and both bubble surfaces: a number is a `value`
    // wherever it appears.
    property bool accentFigures: setting("accentFigures", true)
    readonly property string coreDisplay: setting("coreDisplay", "text") === "pulse" ? "pulse" : "text"
    readonly property string desktopCoreDisplay: setting("desktopCoreDisplay", "text") === "pulse" ? "pulse" : "text"
    property bool showTemp: setting("showTemp", false)
    property bool showLoad: setting("showLoad", true)
    property bool showDisk: setting("showDisk", false)
    // Adaptive bar colours: off by default, or applied to the value, the
    // icon, the text label, the box border, or all four. The legacy boolean
    // showColors value maps to off/all so existing configurations keep working.
    readonly property string adaptiveColors: {
        const stored = setting("showColors", "off");

        if (stored === true) {
            return "all";
        }

        const mode = typeof stored === "string" ? stored : "off";

        return mode === "value" || mode === "icon" || mode === "text" || mode === "border" || mode === "all"
            ? mode : "off";
    }
    readonly property bool showColors: root.adaptiveColors !== "off"
    // Adaptive colours can wait for a threshold or state to hold before they
    // switch; 0 applies them immediately, like conditional display's delay.
    readonly property int showColorsDelay: {
        const raw = Number(setting("showColorsDelay", 0));

        return Number.isFinite(raw) ? Math.max(0, Math.min(3600, Math.round(raw))) : 0;
    }
    // Waiting adaptive-colour states keyed by part and segment. The map is
    // mutated in place; barAdaptiveLastTick invalidates the bindings when the
    // shared timer marks a state ready.
    property var barAdaptivePending: ({})
    property double barAdaptiveLastTick: 0
    property bool barAdaptiveDelayActive: false

    function adaptiveColorFor(part) {
        return root.adaptiveColors === "all" || root.adaptiveColors === String(part);
    }

    onAdaptiveColorsChanged: root.clearBarAdaptivePending()
    onShowColorsDelayChanged: root.clearBarAdaptivePending()
    // Per-widget bar content: barTextModules enables the short-name label
    // (default off), barIconModules controls the icon (default on),
    // barValueModules controls the value (default on) and barBoxModules
    // controls the frame (default on except Settings/Alerts).
    readonly property var barTextModules: {
        const stored = root.setting("barTextModules", {});

        return stored && typeof stored === "object" && !Array.isArray(stored) ? stored : {};
    }
    readonly property var barIconModules: {
        const stored = root.setting("barIconModules", {});

        return stored && typeof stored === "object" && !Array.isArray(stored) ? stored : {};
    }
    readonly property var barValueModules: {
        const stored = root.setting("barValueModules", {});

        return stored && typeof stored === "object" && !Array.isArray(stored) ? stored : {};
    }
    readonly property var barBoxModules: {
        const stored = root.setting("barBoxModules", {});

        return stored && typeof stored === "object" && !Array.isArray(stored) ? stored : {};
    }
    // Per-widget conditional display:
    // { module: { enabled, compare, threshold, delay } }. A module with an
    // enabled rule is kept on the bar only while its numeric value satisfies
    // the comparison (< or >) for `delay` seconds (0 shows it at once).
    readonly property var barConditionalModules: {
        const stored = root.setting("barConditionalModules", {});

        return stored && typeof stored === "object" && !Array.isArray(stored) ? stored : {};
    }
    // Waiting rules keyed by module/slot: { since, sig, delay, ready }. This
    // map is mutated in place; barConditionalLastTick invalidates segmentCache
    // when the shared timer wakes a pending rule.
    property var barConditionalPending: ({})
    property double barConditionalLastTick: 0
    property bool barConditionalDelayActive: false
    // CPU accounting: global readings are per machine by default (a share of
    // every core, 0-100 %); process readings are per core by default (the top
    // convention, 100 % per core, so a process can exceed 100 %).
    readonly property string globalCpuAccounting: setting("globalCpuAccounting", "machine") === "core" ? "core" : "machine"
    readonly property string processCpuAccounting: setting("processCpuAccounting", "core") === "machine" ? "machine" : "core"
    // Per process lists one row per PID; App merges every PID of the same
    // process name and owner before capping the table.
    readonly property string processMode: setting("processMode", "process") === "app" ? "app" : "process"
    // In per-core mode the global CPU can reach cores * 100 %: a machine with
    // more than nine cores can show 1000 %, so the bar field needs four digits
    // there instead of the usual three.
    readonly property int cpuValueWidth: root.globalCpuAccounting === "core" && Math.max(1, Number(Yassm.SystemMetrics.nproc) || 1) > 9 ? 4 : 3
    // Tooltip graphs: the braille history in the CPU, RAM, swap and GPU
    // tooltips, on an absolute 0-100 % scale or one that follows the minute.
    property bool showGraphs: setting("showGraphs", true)
    readonly property string graphScale: setting("graphScale", "absolute") === "auto" ? "auto" : "absolute"
    // Braille rows per graph: even values only, 2 to 10. An odd stored value
    // is rounded down, and a missing one keeps the four-row default.
    readonly property int graphRows: {
        const value = Math.round(Number(root.setting("graphRows", 4)) || 4);

        return Math.max(2, Math.min(10, value % 2 === 0 ? value : value - 1));
    }
    // History window shared by every graph surface, in minutes: 5, 10 or 15.
    // The samples live in the one SystemMetrics ring, so the bar tooltip and
    // the desktop widgets always draw the same span.
    readonly property int historyWindow: {
        const value = Math.round(Number(root.setting("historyWindow", 5)));

        return value === 10 || value === 15 ? value : 5;
    }
    // NET and DISK are rates: logarithmic by default, linear on request,
    // each with its own choice; the legacy shared rateScale is the fallback.
    readonly property string netRateScale: setting("netRateScale", setting("rateScale", "log")) === "linear" ? "linear" : "log"
    readonly property string diskRateScale: setting("diskRateScale", setting("rateScale", "log")) === "linear" ? "linear" : "log"
    // NET alone can mirror its plot: upload above the zero line, download
    // below. The stacked plot (total, second series dimmed) stays the default.
    readonly property string netPlot: setting("netPlot", "stacked") === "mirror" ? "mirror" : "stacked"
    // The DISK graph mirrors the same way NET does: writes above the zero
    // line (dimmed, as they are stacked on top), reads below in the normal ink.
    readonly property string diskPlot: setting("diskPlot", "stacked") === "mirror" ? "mirror" : "stacked"
    readonly property string desktopDiskPlot: setting("desktopDiskPlot", "stacked") === "mirror" ? "mirror" : "stacked"
    // The LOAD bubble can close with an "Other metrics" section: five
    // independent instantaneous readings plus the global task and thread
    // counts, off by default so the bubble keeps its shape.
    readonly property bool loadOtherCpu: setting("loadOtherCpu", false) === true
    readonly property bool loadOtherGpu: setting("loadOtherGpu", false) === true
    readonly property bool loadOtherDisk: setting("loadOtherDisk", false) === true
    readonly property bool loadOtherRam: setting("loadOtherRam", false) === true
    readonly property bool loadOtherSwap: setting("loadOtherSwap", false) === true
    readonly property bool loadOtherNet: setting("loadOtherNet", false) === true
    // The global task and thread counts read the process snapshot; the switch
    // is what makes the LOAD bubble ask for it.
    readonly property bool loadOtherTasks: setting("loadOtherTasks", false) === true
    readonly property bool loadOtherSystemd: setting("loadOtherSystemd", false) === true
    // Per-minute averages of the kept histories in the LOAD bubble. The
    // switch only activates when at least one of the six modules exists with
    // its history kept, and the table only lists those modules.
    readonly property bool loadStats: setting("loadStats", false) === true
    readonly property bool desktopLoadStats: setting("desktopLoadStats", false) === true
    readonly property string loadStatsDisplay: setting("loadStatsDisplay", "graph") === "table" ? "table" : "graph"
    readonly property string desktopLoadStatsDisplay: setting("desktopLoadStatsDisplay", "graph") === "table" ? "table" : "graph"
    readonly property var loadStatsModules: ({
        cpu: root.historyScope.cpu === true && root.collects("cpu"),
        memory: root.historyScope.memory === true && root.collects("memory"),
        temp: root.historyScope.temp === true && root.collects("temp") && Yassm.SystemMetrics.hasTemperature,
        gpu: root.historyScope.gpu === true && root.collects("gpu") && Yassm.SystemMetrics.gpuKind !== "none",
        load: root.historyScope.load === true && root.collects("load"),
        power: root.historyScope.power === true && root.collects("power") && (Yassm.SystemMetrics.hasBattery || Yassm.SystemMetrics.hasPowerRail)
    })
    readonly property bool loadStatsAvailable: root.loadStatsModules.cpu === true || root.loadStatsModules.memory === true || root.loadStatsModules.temp === true || root.loadStatsModules.gpu === true || root.loadStatsModules.load === true || root.loadStatsModules.power === true
    // A bubble that only shows the counts needs no fast snapshot: the numbers
    // follow the slow tick, and the fast one comes back with a top list.
    readonly property bool barLoadCountsOnly: root.hoveredSegment === "load" && root.loadOtherTasks && !root.loadTopCpu && !root.loadTopRam
    readonly property bool desktopLoadCountsOnly: root.desktopLoadOtherTasks && !root.desktopLoadTopCpu && !root.desktopLoadTopRam
    // The Other metrics section can close with the busiest processes, by CPU
    // and by memory, five each. Independent switches, per surface.
    readonly property bool loadTopCpu: setting("loadTopCpu", false) === true
    readonly property bool loadTopRam: setting("loadTopRam", false) === true
    readonly property bool desktopLoadOtherCpu: setting("desktopLoadOtherCpu", false) === true
    readonly property bool desktopLoadOtherGpu: setting("desktopLoadOtherGpu", false) === true
    readonly property bool desktopLoadOtherDisk: setting("desktopLoadOtherDisk", false) === true
    readonly property bool desktopLoadOtherRam: setting("desktopLoadOtherRam", false) === true
    readonly property bool desktopLoadOtherSwap: setting("desktopLoadOtherSwap", false) === true
    readonly property bool desktopLoadOtherNet: setting("desktopLoadOtherNet", false) === true
    readonly property bool desktopLoadOtherTasks: setting("desktopLoadOtherTasks", false) === true
    readonly property bool desktopLoadOtherSystemd: setting("desktopLoadOtherSystemd", false) === true
    readonly property bool desktopLoadTopCpu: setting("desktopLoadTopCpu", false) === true
    readonly property bool desktopLoadTopRam: setting("desktopLoadTopRam", false) === true
    readonly property string desktopNetPlot: setting("desktopNetPlot", "stacked") === "mirror" ? "mirror" : "stacked"

    // Which histories a graph surface can use: a module on the bar with its
    // tooltip graphs on, or in a desktop bubble with its graphs on. The
    // snapshot only persists these, so unused series never reach the disk.
    readonly property var historyScope: ({
        cpu: (root.tooltipEnabledFor("cpu") && root.showGraphs && root.showCpu) || (root.desktopShowGraphs && root.desktopModules.indexOf("cpu") >= 0),
        memory: (root.tooltipEnabledFor("memory") && root.showGraphs && root.showMemory) || (root.desktopShowGraphs && root.desktopModules.indexOf("memory") >= 0),
        swap: (root.tooltipEnabledFor("swap") && root.showGraphs && root.showSwap) || (root.desktopShowGraphs && root.desktopModules.indexOf("swap") >= 0),
        load: (root.tooltipEnabledFor("load") && root.showGraphs && root.showLoad) || (root.desktopShowGraphs && root.desktopModules.indexOf("load") >= 0),
        gpu: (root.tooltipEnabledFor("gpu") && root.showGraphs && root.showGpu) || (root.desktopShowGraphs && root.desktopModules.indexOf("gpu") >= 0),
        disk: (root.tooltipEnabledFor("disk") && root.showGraphs && root.showDisk) || (root.desktopShowGraphs && root.desktopModules.indexOf("disk") >= 0),
        net: (root.tooltipEnabledFor("net") && root.showGraphs && root.showNet) || (root.desktopShowGraphs && root.desktopModules.indexOf("net") >= 0),
        temp: (root.tooltipEnabledFor("temp") && root.showGraphs && root.showTemp) || (root.desktopShowGraphs && root.desktopModules.indexOf("temp") >= 0),
        power: (root.tooltipEnabledFor("power") && root.showGraphs && root.showPower) || (root.desktopShowGraphs && root.desktopModules.indexOf("power") >= 0)
    })
    readonly property bool hasHistoryScope: root.historyScope.cpu === true || root.historyScope.memory === true
        || root.historyScope.swap === true || root.historyScope.load === true
        || root.historyScope.gpu === true || root.historyScope.disk === true
        || root.historyScope.net === true || root.historyScope.temp === true
        || root.historyScope.power === true

    // Which data sources are collected. This is independent from what the bar
    // or the desktop widgets display: Data turns sampling on, each widget list
    // picks its consumers. A fresh profile samples only the four minimal bar
    // modules (CPU, LOAD, RAM, NET); every other source waits until checked.
    readonly property var dataModules: {
        const stored = setting("dataModules", null);

        if (stored && typeof stored === "object" && !Array.isArray(stored)) {
            const result = {};

            for (const key in stored) {
                result[key === "battery" ? "power" : key] = stored[key];
            }

            return result;
        }

        const all = ["uptime", "packages", "cpu", "load", "gpu", "memory", "swap", "disk", "net", "temp", "power", "alerts"];
        const minimal = ["cpu", "load", "memory", "net"];
        const migrated = {};

        for (let i = 0; i < all.length; i++) {
            migrated[all[i]] = minimal.indexOf(all[i]) >= 0;
        }

        return migrated;
    }

    // Which mounts the DISK tooltip lists; "/" is always shown.
    readonly property var mounts: {
        const stored = setting("mounts", null);
        const map = {};

        if (stored && typeof stored === "object" && !Array.isArray(stored)) {
            for (const key in stored) {
                map[key] = stored[key];
            }
        }

        map["/"] = true;

        return map;
    }

    onMountsChanged: Yassm.SystemMetrics.setMountSelection(root.mounts)

    function mountVisible(target) {
        return String(target) === "/" || root.mounts[String(target)] === true;
    }

    function setMount(target, on) {
        const next = root.copyMap(root.mounts);

        next[String(target)] = on === true;
        next["/"] = true;
        root.updateSetting("mounts", next);
    }

    function copyMap(source) {
        const out = {};

        if (source && typeof source === "object") {
            for (const key in source) {
                out[key] = source[key];
            }
        }

        return out;
    }

    function collects(module) {
        const modules = root.dataModules || {};

        return modules[String(module)] !== false;
    }

    function setCollect(module, on) {
        const next = root.copyMap(root.dataModules);

        next[String(module)] = on === true;
        root.updateSetting("dataModules", next);
    }

    // Tooltip section separators: one choice, including "none" for the plain
    // centred titles. A legacy sectionRules=false still wins on read.
    readonly property string sectionRuleStyle: {
        const value = String(setting("sectionRuleStyle", "solid"));
        const valid = value === "none" || value === "dashed" || value === "dots" || value === "solid";

        if (setting("sectionRules", true) === false) {
            return "none";
        }

        return valid ? value : "solid";
    }

    // The desktop bubbles keep their own section rule: the bar tooltip and the
    // desktop can differ.
    readonly property string desktopSectionRuleStyle: {
        const value = String(setting("desktopSectionRuleStyle", "solid"));
        const valid = value === "none" || value === "dashed" || value === "dots" || value === "solid";

        return valid ? value : "solid";
    }

    // Module frame style. An absent boxBorder means "use the theme's border
    // width"; boxBorder is a physical-pixel width, so scale it down by the
    // screen DPR for Qt's logical geometry. boxRadius defaults to 4 px.
    readonly property int boxBorder: {
        const value = Math.round(Number(setting("boxBorder", -1)));

        if (!Number.isFinite(value) || value < 1) {
            return Math.max(1, Math.min(4, Style.normalBorderWidth));
        }

        return Math.max(1, Math.min(4, value));
    }
    readonly property real screenDevicePixelRatio: Number(Screen.devicePixelRatio) > 0
        ? Number(Screen.devicePixelRatio) : 1
    readonly property real boxBorderWidth: root.boxBorder / root.screenDevicePixelRatio
    readonly property int boxRadius: {
        const value = Math.round(Number(setting("boxRadius", 4)));

        return Number.isFinite(value) ? Math.max(0, Math.min(12, value)) : 4;
    }

    readonly property int moduleSpacing: {
        const value = Math.round(Number(setting("spacing", 2)));
        return Number.isFinite(value) ? Math.max(0, Math.min(5, value)) : 2;
    }

    readonly property int iconGap: {
        const value = Math.round(Number(setting("iconGap", 1)));
        return Number.isFinite(value) ? Math.max(0, Math.min(3, value)) : 1;
    }

    // Layout padding before the first segment and after the last one, in
    // character cells (0–5), both 0 by default.
    readonly property int spaceBeforeFirst: {
        const value = Math.round(Number(setting("spaceBeforeFirst", 0)));
        return Number.isFinite(value) ? Math.max(0, Math.min(5, value)) : 0;
    }

    readonly property int spaceAfterLast: {
        const value = Math.round(Number(setting("spaceAfterLast", 0)));
        return Number.isFinite(value) ? Math.max(0, Math.min(5, value)) : 0;
    }

    // Left-click target per module: preset:<id>, app:<desktop-id>, cmd:<command>
    // or cmd2:<command> (interactive terminal).
    readonly property var clickApps: {
        const stored = setting("clickApps", {});
        const source = stored && typeof stored === "object" && !Array.isArray(stored) ? stored : {};
        const result = {};

        for (const key in source) {
            result[key === "battery" ? "power" : key] = source[key];
        }

        return result;
    }
    readonly property var clickDefaultTargets: ({
            alerts: "preset:alerts",
            power: "preset:power",
            cpu: "preset:monitor",
            disk: "preset:files",
            gpu: "preset:monitor",
            load: "preset:monitor",
            memory: "preset:monitor",
            net: "preset:speedtest",
            swap: "preset:monitor",
            temp: "preset:sensors",
            uptime: "preset:power",
            packages: "none"
        })

    // Which mouse button opens the settings panel; the other one triggers the
    // module action.
    readonly property string settingsButton: {
        const value = String(setting("settingsButton", "right"));

        return value === "left" || value === "double" ? value : "right";
    }
    // Which mouse button pins the tooltip. The settings button wins when both
    // are assigned the same click.
    readonly property string pinButton: {
        const value = String(setting("pinButton", "middle"));
        const selected = value === "left" || value === "right" || value === "double" ? value : "middle";

        // A pin on the click that opens Settings (or on the left click in
        // double-click mode) could never fire; keep it reachable by treating
        // that stored combination as the default middle click.
        if (selected === "left" && (root.settingsButton === "left" || root.settingsButton === "double")) {
            return "middle";
        }

        if (selected === "right" && root.settingsButton === "right") {
            return "middle";
        }

        if (selected === "double" && (root.settingsButton === "double" || root.settingsButton === "left")) {
            return "middle";
        }

        return selected;
    }
    // Per-widget option on the Settings gear: a double-click shows the
    // desktop widgets instead of opening Settings; a single click still opens
    // Settings after the double-click window.
    readonly property bool settingsDoubleClickDesktopWidgets: setting("settingsDoubleClickDesktopWidgets", false) === true

    function resetTooltipPause() {
        root.tooltipPaused = false;
        root.tooltipFrozen = null;
        root.tooltipFrozenTitleValue = "";
        root.tooltipFrozenTitleIcon = "";
        // A pending PID inspection belongs to the frozen tooltip: cancel it
        // when the user closes, unpins or leaves the tooltip before the
        // helper answers, otherwise the modal would pop up on its own.
        root.pidInspectPending = false;
        root.pidGroupInspectPending = false;
    }

    function toggleTooltipPause() {
        if (!root.tooltipPinned || root.hoveredSegment === "") {
            return;
        }

        if (root.tooltipPaused) {
            root.resetTooltipPause();
            return;
        }

        root.tooltipFrozen = root.tooltipContent;
        root.tooltipFrozenTitleValue = root.titleValueFor(root.hoveredSegment);
        root.tooltipFrozenTitleIcon = root.titleIconFor(root.hoveredSegment);
        root.tooltipPaused = true;
    }

    function openSystemdUnits(action) {
        const match = /^systemd:(system|user):(service|timer):(active|running)$/.exec(String(action || ""));

        if (!match) {
            return;
        }

        const command = ["systemctl"];

        if (match[1] === "user") {
            command.push("--user");
        }

        command.push("list-units", "--type=" + match[2], "--state=" + match[3], "--all", "--plain", "--no-pager");
        Quickshell.execDetached(["bash", root.commandOpenScriptPath, command.join(" ")]);
    }

    function openWanLink(link) {
        const value = String(link === undefined || link === null ? "" : link).trim();

        if (value === "psim:open") {
            Quickshell.execDetached(["bash", root.commandOpenScriptPath, "psim --0 -p --header --footer"]);
            return;
        }

        if (value === "psim:threads") {
            Quickshell.execDetached(["bash", root.commandOpenScriptPath, "psim --0 -p --header --footer -T"]);
            return;
        }

        if (value === "psim:cpu") {
            Quickshell.execDetached(["bash", root.commandOpenScriptPath, "psim --0 -c --header --footer"]);
            return;
        }

        if (value === "psim:mem") {
            Quickshell.execDetached(["bash", root.commandOpenScriptPath, "psim --0 -m --header --footer"]);
            return;
        }

        if (value === "psim:kernel") {
            Quickshell.execDetached(["bash", root.commandOpenScriptPath, "psim --0 -c -K --footer --header"]);
            return;
        }

        if (value.indexOf("systemd:") === 0) {
            root.openSystemdUnits(value);
            return;
        }

        if (value.indexOf("wan:") !== 0) {
            return;
        }

        let ip = "";

        try {
            ip = decodeURIComponent(value.slice(4));
        } catch (error) {
            return;
        }

        // The action travels with the frozen tooltip, so it may hold the
        // address from before the last lookup; only the syntax is checked.
        if (ip.length === 0 || ip.length > 64 || !/^[0-9A-Fa-f:.]+$/.test(ip)
            || (ip.indexOf(".") < 0 && ip.indexOf(":") < 0)) {
            return;
        }

        Quickshell.execDetached(["xdg-open", "https://bash.ws/whois/" + ip]);
    }

    function openMount(path) {
        const value = String(path === undefined || path === null ? "" : path).trim();
        const known = (Yassm.SystemMetrics.mounts || []).concat(Yassm.SystemMetrics.networkMounts || []);
        let valid = false;

        if (value !== "" && value.length <= 4096 && value.charAt(0) === "/" && !/[\u0000-\u001F\u007F]/.test(value)) {
            for (let i = 0; i < known.length; i++) {
                if (String(known[i].target) === value) {
                    valid = true;
                    break;
                }
            }
        }

        if (!valid || mountAccessProcess.running) {
            return;
        }

        // Check that the directory can actually be entered before opening the
        // file manager; an inaccessible mountpoint reports the refusal.
        mountAccessProcess.targetPath = value;
        mountAccessProcess.command = ["timeout", "2", "test", "-x", value];
        mountAccessProcess.running = true;
    }

    function openPidDialog(pid) {
        const value = String(pid === undefined || pid === null ? "" : pid).trim();

        if (value.indexOf("app:") === 0) {
            root.openPidGroupDialog(value);
            return;
        }

        let valuePid = value;
        let expectedUid = -1;
        let expectedName = "";
        let expectedStart = "";

        if (value.indexOf("pid:") === 0) {
            const match = /^pid:([0-9]+):(-?[0-9]+):([^:]*):(.*)$/.exec(value);

            if (!match) {
                return;
            }

            valuePid = match[1];
            expectedUid = Number(match[2]);
            expectedStart = String(match[3]);
            expectedName = String(match[4]);

            try {
                expectedStart = decodeURIComponent(expectedStart);
                expectedName = decodeURIComponent(expectedName);
            } catch (error) {
                return;
            }

            if (!Number.isInteger(expectedUid) || expectedUid < -1
                || (expectedStart !== "" && !/^(0|[1-9][0-9]*)$/.test(expectedStart))
                || expectedName.length > 512) {
                return;
            }
        }

        if (!/^[0-9]+$/.test(valuePid) || Number(valuePid) <= 0 || pidInspectProcess.running || pidGroupInspectProcess.running) {
            return;
        }

        root.pidDialogMulti = false;
        root.pidDialogPid = valuePid;
        root.pidDialogUid = -1;
        root.pidDialogExpectedUid = expectedUid;
        root.pidDialogExpectedName = expectedName;
        root.pidDialogExpectedStartTime = expectedStart;
        root.pidDialogExpectedStarts = ({});
        root.pidDialogName = "";
        root.pidDialogStartTime = "";
        root.pidDialogCommand = "";
        root.pidDialogError = "";
        root.pidDialogMembers = [];
        root.pidDialogPids = [valuePid];
        root.pidInspectPending = true;
        root.pidGroupInspectPending = false;
        pidInspectProcess.targetPid = valuePid;
        pidInspectProcess.command = ["timeout", "2", root.pidPythonPath, "-I", root.pidActionScriptPath, "inspect", valuePid];
        pidInspectProcess.running = true;
    }

    function appRowsForSource(source) {
        if (source === "cpu") {
            return root.processCpuApps || [];
        }

        if (source === "memory") {
            return root.processMemoryApps || [];
        }

        if (source === "disk") {
            return root.diskApps || [];
        }

        if (source === "net") {
            return Yassm.SystemMetrics.networkProcRows || [];
        }

        return [];
    }

    function findAppGroup(source, uid, name) {
        const rows = root.appRowsForSource(source);

        for (let i = 0; i < rows.length; i++) {
            if (rows[i].multi === true && Number(rows[i].uid) === uid && String(rows[i].name) === name) {
                return rows[i];
            }
        }

        return null;
    }

    function openPidGroupDialog(action) {
        if (pidInspectProcess.running || pidGroupInspectProcess.running) {
            return;
        }

        const match = /^app:(cpu|memory|disk|net):(-?[0-9]+):([^:]*)(?::(.*))?$/.exec(action);

        if (!match) {
            return;
        }

        let name = "";

        try {
            name = decodeURIComponent(match[3]);
        } catch (error) {
            return;
        }

        const uid = Number(match[2]);

        if (!Number.isInteger(uid) || uid < -1 || name.length > 512) {
            return;
        }

        const pids = [];
        const seen = Object.create(null);
        const expectedStarts = {};

        if (match[4] !== undefined && match[4] !== "") {
            let specs = "";

            try {
                specs = decodeURIComponent(match[4]);
            } catch (error) {
                return;
            }

            const items = specs === "" ? [] : specs.split(",");

            for (let i = 0; i < items.length; i++) {
                const pair = items[i].split(".");
                const pid = Number(pair[0]);
                const started = pair.length === 2 ? String(pair[1]) : "";

                // Every member needs its canonical start time: a partial spec
                // cannot identify the group, so refuse the action whole.
                if (!/^(0|[1-9][0-9]*)$/.test(started)) {
                    return;
                }

                if (!Number.isInteger(pid) || pid <= 0 || seen[pid]) {
                    continue;
                }

                seen[pid] = true;
                pids.push(pid);
                expectedStarts[String(pid)] = started;
            }
        } else {
            const group = root.findAppGroup(match[1], uid, name);

            if (group && Array.isArray(group.pids)) {
                for (let i = 0; i < group.pids.length; i++) {
                    const pid = Number(group.pids[i]);

                    if (Number.isInteger(pid) && pid > 0 && !seen[pid]) {
                        seen[pid] = true;
                        pids.push(pid);
                    }
                }
            }
        }

        root.pidDialogMulti = true;
        root.pidDialogPid = "multi";
        root.pidDialogUid = uid;
        root.pidDialogExpectedUid = uid;
        root.pidDialogExpectedName = name;
        root.pidDialogExpectedStartTime = "";
        root.pidDialogExpectedStarts = expectedStarts;
        root.pidDialogName = name;
        root.pidDialogStartTime = "";
        root.pidDialogCommand = "";
        root.pidDialogError = "";
        root.pidDialogMembers = [];
        root.pidDialogPids = pids.map(function (pid) {
            return String(pid);
        });

        if (pids.length === 0) {
            root.pidInspectPending = false;
            root.pidGroupInspectPending = false;
            root.pidDialogCommand = Yassm.I18n.t("pid_dialog.unavailable");
            root.pidDialogError = Yassm.I18n.t("pid_dialog.gone");
            root.showPidDialog();
            return;
        }

        root.pidInspectPending = false;
        root.pidGroupInspectPending = true;
        const command = ["timeout", "5", root.pidPythonPath, "-I", root.pidActionScriptPath, "inspect-group"];

        for (let i = 0; i < pids.length; i++) {
            command.push(String(pids[i]));
        }

        pidGroupInspectProcess.targetAction = action;
        pidGroupInspectProcess.command = command;
        pidGroupInspectProcess.running = true;
    }

    function applyPidGroupInspect(action, raw) {
        if (!root.pidGroupInspectPending || action !== pidGroupInspectProcess.targetAction) {
            return;
        }

        root.pidGroupInspectPending = false;
        let data = null;

        try {
            data = JSON.parse(String(raw || ""));
        } catch (error) {
            data = null;
        }

        const members = [];
        const expectedUid = root.pidDialogExpectedUid;
        const expectedStarts = root.pidDialogExpectedStarts || {};
        const requestedPids = root.pidDialogPids || [];
        let incomplete = false;

        // Every requested PID must carry a canonical expected start time: an
        // unverified member means the group identity is incomplete, so refuse
        // the action whole instead of acting on the remaining members.
        for (let i = 0; i < requestedPids.length; i++) {
            const expectedStart = String(expectedStarts[String(requestedPids[i])] || "");

            if (!/^(0|[1-9][0-9]*)$/.test(expectedStart)) {
                incomplete = true;
                break;
            }
        }

        if (!incomplete && data && Array.isArray(data.members) && (expectedUid < 0 || data.uid === expectedUid)) {
            for (let i = 0; i < data.members.length; i++) {
                const member = data.members[i];
                const pid = Number(member && member.pid);
                const uid = Number(member && member.uid);
                const name = String(member && member.name !== undefined ? member.name : "");
                const startTime = String(member && member.starttime !== undefined ? member.starttime : "");
                const expectedStart = String(expectedStarts[String(pid)] || "");

                // A member without a canonical expected start time means the
                // frozen action was partial: refuse the whole group.
                if (!/^(0|[1-9][0-9]*)$/.test(expectedStart)) {
                    incomplete = true;
                    break;
                }

                // The frozen action remembered the owner and start time: a
                // PID reused by another process is not part of the group. The
                // name is display only: tables flatten and sanitize it while
                // the helper reports the raw stat name.
                if (expectedUid >= 0 && uid !== expectedUid) {
                    continue;
                }

                // A reused PID or an unreadable live start time is not part of
                // the group.
                if (!/^(0|[1-9][0-9]*)$/.test(startTime)
                    || startTime !== expectedStart) {
                    continue;
                }

                if (Number.isInteger(pid) && pid > 0 && Number.isInteger(uid) && uid >= 0) {
                    members.push({
                        pid: pid,
                        uid: uid,
                        starttime: startTime,
                        name: name,
                        command: String(member.command || "")
                    });
                }
            }
        }

        if (incomplete) {
            members.length = 0;
        }

        if (members.length === 0) {
            root.pidDialogMembers = [];
            root.pidDialogPids = [];
            root.pidDialogUid = -1;
            root.pidDialogStartTime = "";
            root.pidDialogCommand = Yassm.I18n.t("pid_dialog.unavailable");
            root.pidDialogError = Yassm.I18n.t("pid_dialog.gone");
            root.showPidDialog();
            return;
        }

        root.pidDialogMembers = members;
        root.pidDialogPids = members.map(function (member) {
            return String(member.pid);
        });
        root.pidDialogUid = Number.isInteger(data.uid) ? data.uid : -1;

        if (root.pidDialogName === "" && members[0].name !== "") {
            root.pidDialogName = members[0].name;
        }

        const lines = [];

        for (let i = 0; i < members.length; i++) {
            const text = members[i].command !== "" ? members[i].command : (members[i].name !== "" ? members[i].name : Yassm.I18n.t("pid_dialog.unavailable"));

            lines.push(String(members[i].pid) + "  " + text);
        }

        root.pidDialogStartTime = members[0].starttime;
        root.pidDialogCommand = lines.join("\n").slice(0, 8192);
        root.pidDialogError = "";
        root.showPidDialog();
    }

    function applyPidInspect(pid, raw) {
        if (!root.pidInspectPending || pid !== root.pidDialogPid) {
            return;
        }

        root.pidInspectPending = false;
        let data = null;

        try {
            data = JSON.parse(String(raw || ""));
        } catch (error) {
            data = null;
        }

        const expectedStart = String(root.pidDialogExpectedStartTime || "");
        const actualStart = String(data && data.starttime || "");

        if (!data || !Number.isInteger(data.uid) || data.uid < 0
            || !/^(0|[1-9][0-9]*)$/.test(actualStart)
            || (root.pidDialogExpectedUid >= 0 && data.uid !== root.pidDialogExpectedUid)
            || !/^(0|[1-9][0-9]*)$/.test(expectedStart)
            || actualStart !== expectedStart) {
            root.pidDialogUid = -1;
            root.pidDialogName = "";
            root.pidDialogStartTime = "";
            root.pidDialogCommand = Yassm.I18n.t("pid_dialog.unavailable");
            root.pidDialogError = Yassm.I18n.t("pid_dialog.gone");
            root.showPidDialog();
            return;
        }

        root.pidDialogUid = data.uid;
        root.pidDialogName = String(data.name || "");
        root.pidDialogStartTime = String(data.starttime);

        let text = String(data.command || "").trim();

        if (text === "" && root.pidDialogName !== "") {
            text = root.pidDialogName;
        }

        if (text === "") {
            text = Yassm.I18n.t("pid_dialog.unavailable");
        }

        root.pidDialogCommand = text.slice(0, 8192);
        root.pidDialogError = "";
        root.showPidDialog();
    }

    function presentPidDialog() {
        Yassm.SystemMetrics.ensureSelfUid();
        const dialog = pidDialogLoader.item;

        if (!dialog || !root.pidDialogOpen) {
            return;
        }

        dialog.hostWidget = root;
        const win = root.QsWindow.window;

        if (win && win.screen) {
            dialog.screen = win.screen;
        }

        const selfUid = Yassm.SystemMetrics.selfUid;
        let otherUser = false;
        let canSignal = false;

        if (root.pidDialogMulti) {
            const members = root.pidDialogMembers || [];
            const allOwn = members.length > 0 && selfUid >= 0 && members.every(function (member) {
                return Number(member.uid) === selfUid;
            });
            const allStarts = members.length > 0 && members.every(function (member) {
                return /^(0|[1-9][0-9]*)$/.test(String(member.starttime || ""));
            });

            otherUser = members.length > 0 && !allOwn;
            canSignal = !otherUser && allStarts;
        } else {
            otherUser = root.pidDialogUid >= 0 && selfUid >= 0 && root.pidDialogUid !== selfUid;
            canSignal = !otherUser && /^(0|[1-9][0-9]*)$/.test(root.pidDialogStartTime);
        }

        dialog.multi = root.pidDialogMulti;
        dialog.pid = root.pidDialogPid;
        dialog.processName = root.pidDialogName;
        dialog.pids = root.pidDialogPids || [];
        dialog.command = root.pidDialogCommand;
        dialog.errorText = root.pidDialogError;
        dialog.otherUser = otherUser;
        dialog.canSignal = canSignal;
        dialog.copied = "";
        dialog.visible = true;
    }

    function showPidDialog() {
        root.pidDialogOpen = true;
        root.syncTooltipFocusGrab();

        if (pidDialogLoader.item) {
            root.presentPidDialog();
            return;
        }

        pidDialogLoader.active = true;
        pidDialogOpenTimer.restart();
    }

    function closePidDialog() {
        pidDialogOpenTimer.stop();
        const dialog = pidDialogLoader.item;

        if (dialog) {
            dialog.visible = false;
        }

        // Return to the pinned tooltip live (unfrozen) after closing the PID
        // dialog, whether the user cancelled or the signal was sent.
        root.resetTooltipPause();
        root.pidDialogOpen = false;
        root.syncTooltipFocusGrab();

        Qt.callLater(function () {
            if (!root.pidDialogOpen && pidDialogLoader.item && !pidDialogLoader.item.visible) {
                pidDialogLoader.active = false;
            }

            root.syncTooltipFocusGrab();
        });
    }

    function setPidDialogError(message) {
        root.pidDialogError = message;

        if (pidDialogLoader.item) {
            pidDialogLoader.item.errorText = message;
        }
    }

    function sendPidSignal(pid, signalName) {
        if (signalName !== "TERM" && signalName !== "KILL") {
            return;
        }

        const value = String(pid === undefined || pid === null ? "" : pid).trim();

        if (!/^[0-9]+$/.test(value) || Number(value) <= 0 || pidSignalProcess.running) {
            return;
        }

        const startTime = String(root.pidDialogStartTime || "");

        if (!/^(0|[1-9][0-9]*)$/.test(startTime)) {
            root.setPidDialogError(Yassm.I18n.t("pid_dialog.gone"));
            return;
        }

        if (root.pidDialogUid >= 0 && Yassm.SystemMetrics.selfUid >= 0 && root.pidDialogUid !== Yassm.SystemMetrics.selfUid) {
            root.setPidDialogError(Yassm.I18n.t("pid_dialog.other_user"));
            return;
        }

        root.setPidDialogError("");
        pidSignalProcess.targetPid = value;
        pidSignalProcess.signalName = signalName;
        pidSignalProcess.command = ["timeout", "5", root.pidPythonPath, "-I", root.pidActionScriptPath, "signal", value, startTime, signalName];
        pidSignalProcess.running = true;
    }

    function sendPidGroupSignal(signalName) {
        if (signalName !== "TERM" && signalName !== "KILL") {
            return;
        }

        if (pidSignalProcess.running) {
            return;
        }

        const members = root.pidDialogMembers || [];

        if (members.length === 0 || !members.every(function (member) {
            return /^(0|[1-9][0-9]*)$/.test(String(member.starttime || ""));
        })) {
            root.setPidDialogError(Yassm.I18n.t("pid_dialog.gone"));
            return;
        }

        const selfUid = Yassm.SystemMetrics.selfUid;

        if (selfUid < 0 || !members.every(function (member) {
            return Number(member.uid) === selfUid;
        })) {
            root.setPidDialogError(Yassm.I18n.t("pid_dialog.other_user"));
            return;
        }

        const command = ["timeout", "5", root.pidPythonPath, "-I", root.pidActionScriptPath, "signal-group", signalName];

        for (let i = 0; i < members.length; i++) {
            command.push(String(members[i].pid));
            command.push(String(members[i].starttime));
        }

        root.setPidDialogError("");
        pidSignalProcess.targetPid = "multi";
        pidSignalProcess.signalName = signalName;
        pidSignalProcess.command = command;
        pidSignalProcess.running = true;
    }

    function togglePin() {
        if (!root.showTooltips) {
            return;
        }

        const next = !root.tooltipPinned;

        if (next) {
            root.tooltipGrabReleased = false;
        }

        root.tooltipPinned = next;
        pinnedHoverTimer.stop();
        root.pinnedHoverKey = "";

        if (!root.tooltipPinned) {
            root.resetTooltipPause();

            if (!root.barHovered) {
                root.clearTooltip();
            } else {
                // The pointer may be on another bar module when the pin is
                // released: refresh at once instead of waiting for a move.
                root.updateTooltip();
            }
        }
    }
    // Left press held while the double-click window runs.
    property string pendingClickKey: ""
    property real lastPressHandledAt: 0
    // A click on the Settings gear opens Settings at once; a second click
    // inside the double-click window closes it and shows the desktop widgets.
    property bool settingsDesktopClickPending: false
    property real settingsDesktopClickAt: 0

    // One press handler for both the overlay and the bar's click dispatch, so
    // the two paths cannot run the action twice.
    function handlePress(buttonCode) {
        const now = Date.now();

        if (now - root.lastPressHandledAt < 50) {
            return;
        }

        root.lastPressHandledAt = now;

        const isLeft = buttonCode === Qt.LeftButton;
        const isRight = buttonCode === Qt.RightButton;
        const isMiddle = buttonCode === Qt.MiddleButton;

        // Double-click on the Settings gear can show the desktop widgets. The
        // first click opens Settings at once instead of waiting out a
        // double-click window; a second click inside that window closes the
        // panel and shows the desktop widgets.
        if (isLeft && root.settingsDoubleClickDesktopWidgets) {
            const gearHit = root.segmentHitAt(tooltipTracker.mouseX, tooltipTracker.mouseY, true);

            if (gearHit && gearHit.key === "settings") {
                const clickAt = Date.now();

                if (root.settingsDesktopClickPending && clickAt - root.settingsDesktopClickAt <= 400) {
                    root.settingsDesktopClickPending = false;
                    root.settingsDesktopClickAt = 0;
                    settingsDesktopClickTimer.stop();

                    if (root.opened) {
                        root.close();
                    }

                    root.showDesktopWidgets();
                    return;
                }

                root.settingsDesktopClickPending = true;
                root.settingsDesktopClickAt = clickAt;
                settingsDesktopClickTimer.restart();
                root.togglePanel();
                return;
            }
        }

        // The settings button has priority over the pin button.
        if (root.settingsButton === "double") {
            if (isLeft) {
                if (settingsClickTimer.running) {
                    settingsClickTimer.stop();
                    root.pendingClickKey = "";
                    root.togglePanel();
                    return;
                }

                const hit = root.segmentHitAt(tooltipTracker.mouseX, tooltipTracker.mouseY, true);

                root.pendingClickKey = hit ? hit.key : "";
                settingsClickTimer.restart();
                return;
            }
        } else if ((root.settingsButton === "right" && isRight) || (root.settingsButton === "left" && isLeft)) {
            root.togglePanel();
            return;
        }

        if (isLeft) {
            const settingsHit = root.segmentHitAt(tooltipTracker.mouseX, tooltipTracker.mouseY, true);

            if (settingsHit && settingsHit.key === "settings") {
                root.togglePanel();
                return;
            }
        }

        if (root.pinButton === "double" && isLeft) {
            if (settingsClickTimer.running) {
                settingsClickTimer.stop();
                root.pendingClickKey = "";
                root.togglePin();
                return;
            }

            const hit = root.segmentHitAt(tooltipTracker.mouseX, tooltipTracker.mouseY, true);

            root.pendingClickKey = hit ? hit.key : "";
            settingsClickTimer.restart();
            return;
        }

        if ((root.pinButton === "middle" && isMiddle) || (root.pinButton === "right" && isRight) || (root.pinButton === "left" && isLeft)) {
            root.togglePin();
            return;
        }

        if (!isLeft && !isRight && !(isMiddle && root.pinButton !== "middle")) {
            return;
        }

        const hit = root.segmentHitAt(tooltipTracker.mouseX, tooltipTracker.mouseY, true);
        const key = hit ? hit.key : "";

        if (key !== "") {
            root.activateSegment(key);
        }
    }

    // NET and DISK are drawn as two directions (down and up, or read and
    // write) plus NET's offline segment; all of them share their module row in
    // CLICS and their module settings.
    function clickKey(key) {
        if (key === "netDown" || key === "netUp" || key === "netOffline") {
            return "net";
        }

        if (key === "diskRead" || key === "diskWrite") {
            return "disk";
        }

        return key;
    }

    function clickTarget(key) {
        const map = root.clickApps || {};
        const id = root.clickKey(key);

        return String(map[id] || root.clickDefaultTargets[id] || "preset:monitor");
    }

    readonly property int refreshInterval: {
        const value = Math.round(Number(setting("refreshInterval", 2)));
        return Number.isFinite(value) ? Math.max(1, Math.min(5, value)) : 2;
    }

    readonly property int slowInterval: {
        const value = Math.round(Number(setting("slowInterval", 10)));
        return Number.isFinite(value) ? Math.max(5, Math.min(30, value)) : 10;
    }

    // Temperature thresholds are user-tunable: machines differ by tens of
    // degrees. Values are normalised so an inconsistent shell.json cannot
    // invert the order.
    function temperatureThreshold(key, fallback, minimum, maximum) {
        const raw = Number(setting(key, fallback));
        const value = Number.isFinite(raw) ? Math.round(raw) : fallback;

        return Math.max(minimum, Math.min(maximum, value));
    }

    readonly property int temperatureWarm: temperatureThreshold("tempWarm", 40, 0, 120)
    readonly property int temperatureHot: Math.max(temperatureWarm + 1, temperatureThreshold("tempHot", 60, 0, 130))
    readonly property int temperatureCritical: Math.max(temperatureHot + 1, temperatureThreshold("tempCritical", 80, 0, 140))

    // Colour thresholds for the other families. Ascending families need
    // green < orange < red; the battery is inverted (normal high, red low).
    // Everything is applied to the rounded value shown in the bar.
    function thresholdValue(key, fallback, minimum, maximum) {
        const raw = Number(setting(key, fallback));
        const value = Number.isFinite(raw) ? Math.round(raw) : fallback;

        return Math.max(minimum, Math.min(maximum, value));
    }

    // Legacy shared percentage thresholds: still read as the fallback for the
    // per-widget fields below, so existing configurations keep their bands.
    readonly property int percentGreen: thresholdValue("percentGreen", 10, 1, 98)
    readonly property int percentOrange: thresholdValue("percentOrange", 50, percentGreen + 1, 99)
    readonly property int percentRed: thresholdValue("percentRed", 75, percentOrange + 1, 100)
    readonly property int cpuGreen: thresholdValue("cpuGreen", root.percentGreen, 1, 98)
    readonly property int cpuOrange: thresholdValue("cpuOrange", root.percentOrange, cpuGreen + 1, 99)
    readonly property int cpuRed: thresholdValue("cpuRed", root.percentRed, cpuOrange + 1, 100)
    readonly property int memoryGreen: thresholdValue("memoryGreen", root.percentGreen, 1, 98)
    readonly property int memoryOrange: thresholdValue("memoryOrange", root.percentOrange, memoryGreen + 1, 99)
    readonly property int memoryRed: thresholdValue("memoryRed", root.percentRed, memoryOrange + 1, 100)
    readonly property int swapGreen: thresholdValue("swapGreen", root.percentGreen, 1, 98)
    readonly property int swapOrange: thresholdValue("swapOrange", root.percentOrange, swapGreen + 1, 99)
    readonly property int swapRed: thresholdValue("swapRed", root.percentRed, swapOrange + 1, 100)
    readonly property int gpuGreen: thresholdValue("gpuGreen", root.percentGreen, 1, 98)
    readonly property int gpuOrange: thresholdValue("gpuOrange", root.percentOrange, gpuGreen + 1, 99)
    readonly property int gpuRed: thresholdValue("gpuRed", root.percentRed, gpuOrange + 1, 100)
    readonly property int diskGreen: thresholdValue("diskGreen", 20, 1, 98)
    readonly property int diskOrange: thresholdValue("diskOrange", 75, diskGreen + 1, 99)
    readonly property int diskRed: thresholdValue("diskRed", 95, diskOrange + 1, 100)
    // Disk read/write throughput thresholds (KiB/s), used while the DISK bar
    // value is set to I/O; same 10/1000/10000 scale as network rates.
    readonly property int diskIoGreen: thresholdValue("diskIoGreen", 10, 1, 9998)
    readonly property int diskIoOrange: thresholdValue("diskIoOrange", 1000, diskIoGreen + 1, 9999)
    readonly property int diskIoRed: thresholdValue("diskIoRed", 10000, diskIoOrange + 1, 10000)
    readonly property int loadGreen: thresholdValue("loadGreen", 10, 0, 198)
    readonly property int loadOrange: thresholdValue("loadOrange", 50, loadGreen + 1, 199)
    readonly property int loadRed: thresholdValue("loadRed", 100, loadOrange + 1, 200)
    readonly property int netGreen: thresholdValue("netGreen", 10, 1, 9998)
    readonly property int netOrange: thresholdValue("netOrange", 1000, netGreen + 1, 9999)
    readonly property int netRed: thresholdValue("netRed", 10000, netOrange + 1, 10000)
    readonly property int batteryGreen: thresholdValue("batteryGreen", 50, 2, 100)
    readonly property int batteryOrange: thresholdValue("batteryOrange", 25, 1, batteryGreen - 1)
    readonly property int batteryRed: thresholdValue("batteryRed", 10, 0, batteryOrange - 1)
    readonly property bool thresholdGreenEnabled: setting("thresholdGreenEnabled", false) === true
    readonly property bool thresholdOrangeEnabled: setting("thresholdOrangeEnabled", true) === true
    readonly property bool thresholdRedEnabled: setting("thresholdRedEnabled", true) === true

    // Returns a copy of an imported settings map in which every legacy key
    // that still drives modern keys through a getter fallback is converted:
    // for each modern key the legacy value derives, absent from the map, the
    // result carries the value the getter above derives from it. Keys already
    // in the map are never overwritten; legacy keys stay in place.
    function expandLegacyImport(apply) {
        const source = apply && typeof apply === "object" && !Array.isArray(apply) ? apply : {};
        const out = {};

        for (const key in source) {
            if (Object.prototype.hasOwnProperty.call(source, key)) {
                out[key] = source[key];
            }
        }

        const has = function (key) {
            return Object.prototype.hasOwnProperty.call(source, key);
        };
        const read = function (key, fallback) {
            const value = has(key) ? source[key] : undefined;

            return value === undefined || value === null ? fallback : value;
        };
        const threshold = function (key, fallback, minimum, maximum) {
            const raw = Number(read(key, fallback));
            const value = Number.isFinite(raw) ? Math.round(raw) : fallback;

            return Math.max(minimum, Math.min(maximum, value));
        };

        if (has("percentGreen") || has("percentOrange") || has("percentRed")) {
            const percentGreen = threshold("percentGreen", 10, 1, 98);
            const percentOrange = threshold("percentOrange", 50, percentGreen + 1, 99);
            const percentRed = threshold("percentRed", 75, percentOrange + 1, 100);
            const families = ["cpu", "memory", "swap", "gpu"];

            for (let i = 0; i < families.length; i++) {
                const family = families[i];
                const greenKey = family + "Green";
                const orangeKey = family + "Orange";
                const redKey = family + "Red";
                const green = threshold(greenKey, percentGreen, 1, 98);
                const orange = threshold(orangeKey, percentOrange, green + 1, 99);
                const red = threshold(redKey, percentRed, orange + 1, 100);

                if (!has(greenKey)) {
                    out[greenKey] = green;
                }

                if (!has(orangeKey)) {
                    out[orangeKey] = orange;
                }

                if (!has(redKey)) {
                    out[redKey] = red;
                }
            }
        }

        if (has("rateScale")) {
            const scale = read("rateScale", "log") === "linear" ? "linear" : "log";

            if (!has("netRateScale")) {
                out.netRateScale = scale;
            }

            if (!has("diskRateScale")) {
                out.diskRateScale = scale;
            }
        }

        if (has("desktopRateScale")) {
            const scale = read("desktopRateScale", "log") === "linear" ? "linear" : "log";

            if (!has("desktopNetRateScale")) {
                out.desktopNetRateScale = scale;
            }

            if (!has("desktopDiskRateScale")) {
                out.desktopDiskRateScale = scale;
            }
        }

        if (has("showBattery") && !has("showPower")) {
            out.showPower = Boolean(read("showBattery", false));
        }

        if (has("sectionRules") && !has("sectionRuleStyle")) {
            out.sectionRuleStyle = read("sectionRules", true) === false ? "none" : "solid";
        }

        if (has("desktopWorkspace") && !has("desktopWorkspaces")) {
            const valid = /^([1-9]|10)$/;
            const clean = function (value) {
                const slot = String(value === undefined || value === null ? "" : value).trim();

                return valid.test(slot) ? slot : "";
            };
            const legacy = String(read("desktopWorkspace", "all") || "all");
            const slot = legacy === "all" ? "all" : clean(legacy);

            out.desktopWorkspaces = [slot === "" ? "all" : slot];
        }

        if (has("desktopWidget") && !has("desktopWidgets")) {
            const widgets = {};

            if (read("desktopWidget", false) === true) {
                const rawModule = String(read("desktopModule", "cpu") || "cpu");
                const module = rawModule === "battery" ? "power" : rawModule;
                const corner = String(read("desktopCorner", "top-right") || "top-right");

                widgets[module] = {
                    corner: corner
                };
            }

            out.desktopWidgets = widgets;
        }

        return out;
    }

    // A pinned tooltip stays open when the pointer leaves, until the pin is
    // clicked again. Its pause button freezes the displayed content.
    property string recordingSession: ""
    property var recordingSampleLines: []
    property var recordingProcessLines: []
    property var recordingProcPrevious: null
    property real recordingProcPreviousAt: 0
    property var recordingCpuRows: []
    property var recordingRamRows: []
    property real recordingProcWindow: 0
    property bool recordingCpuReady: false
    property bool recordingRamReady: false
    property bool tooltipPinned: false
    property bool tooltipPaused: false
    // An outside click clears Hyprland's focus grab so that window receives
    // input again; keep the pinned tooltip visible and leave the grab released
    // until the user pins again.
    property bool tooltipGrabReleased: false
    property var tooltipFrozen: null
    property string tooltipFrozenTitleValue: ""
    property string tooltipFrozenTitleIcon: ""
    // Last bar value shown per segment: conditional hiding can drop a segment
    // for a few milliseconds before the tooltip closes, and the title must not
    // flash the desktop reading. Mutated in place, never reassigned, so the
    // tooltip binding does not loop.
    readonly property var titleValueCache: ({})
    property bool pidDialogOpen: false
    property bool pidInspectPending: false
    property bool pidGroupInspectPending: false
    property bool pidDialogMulti: false
    property string pidDialogPid: ""
    property string pidDialogName: ""
    property int pidDialogUid: -1
    property int pidDialogExpectedUid: -1
    property string pidDialogExpectedName: ""
    property string pidDialogExpectedStartTime: ""
    property var pidDialogExpectedStarts: ({})
    property string pidDialogStartTime: ""
    property string pidDialogCommand: ""
    property string pidDialogError: ""
    property var pidDialogMembers: []
    property var pidDialogPids: []
    property int panelLoadAttempts: 0
    readonly property bool barHovered: tooltipTracker ? tooltipTracker.containsMouse : false

    readonly property int maxProcesses: {
        const value = Math.round(Number(setting("maxProcesses", 10)));
        return Number.isFinite(value) ? Math.max(1, Math.min(30, value)) : 10;
    }
    // Desktop process tables have their own row cap, independent from the
    // bar tooltips' Processes shown value.
    readonly property int desktopMaxProcesses: {
        const value = Math.round(Number(setting("desktopMaxProcesses", 10)));
        return Number.isFinite(value) ? Math.max(1, Math.min(30, value)) : 10;
    }
    readonly property int processStoreLimit: Math.max(root.maxProcesses, root.desktopMaxProcesses)

    // Two pixels is the floor: at zero spaces the glyphs can touch or overlap.
    readonly property real moduleGap: Math.max(2, separatorMetrics.advanceWidth)

    // Octicons "cpu" (U+F4BC).
    readonly property string iconCpu: String.fromCodePoint(0xF4BC)
    // Font Awesome "memory" chip (U+EFC5).
    readonly property string iconMemory: String.fromCodePoint(0xEFC5)
    // Material "swap-vertical" (U+F04E2).
    readonly property string iconSwap: String.fromCodePoint(0xF04E2)
    readonly property string iconGpu: String.fromCodePoint(0xF08AE)
    readonly property string iconBatteryFull: String.fromCodePoint(0xF0079)
    readonly property string iconPower: String.fromCodePoint(0xF06A5)
    // Font Awesome "bolt": the desktop Power title's logo, where the bar segment
    // carries the pack's battery/plug glyph instead.
    readonly property string iconElectric: String.fromCodePoint(0xF0E7)
    readonly property string iconBatteryEmpty: String.fromCodePoint(0xF008E)
    readonly property string iconBatteryPlug: String.fromCodePoint(0xF06A5)
    readonly property string iconNetOff: String.fromCodePoint(0xF0C9B)
    readonly property string iconWifi: String.fromCodePoint(0xF05A9)
    readonly property string iconEthernet: String.fromCodePoint(0xF0200)
    // Font Awesome shield: the NET glyph while a VPN tunnel is detected.
    readonly property string iconVpn: String.fromCodePoint(0xF132)
    readonly property string iconTemp: String.fromCodePoint(0xF050F)
    readonly property string iconFan: String.fromCodePoint(0xF0210)
    readonly property string iconProc: String.fromCodePoint(0xF018D)
    readonly property string iconGraph: String.fromCodePoint(0xF0128)
    // Material "zip-box": a box with a zipper, used to mark the compressed
    // size in the swap tooltip.
    readonly property string iconZip: String.fromCodePoint(0xF05C4)
    readonly property string iconServer: String.fromCodePoint(0xF233)
    readonly property string iconUser: String.fromCodePoint(0xF007)
    readonly property string iconGhost: String.fromCodePoint(0xEEFE)
    readonly property string iconLoadLow: String.fromCodePoint(0xF0F86)
    readonly property string iconLoadMedium: String.fromCodePoint(0xF0F85)
    readonly property string iconLoadHigh: String.fromCodePoint(0xF04C5)
    readonly property string iconDisk: String.fromCodePoint(0xF02CA)
    readonly property string iconAlert: String.fromCodePoint(0xF071)
    readonly property string iconSettings: String.fromCodePoint(0xF0493)
    readonly property string iconUptime: String.fromCodePoint(0xF017)
    // Material "package": a closed carton with its label. Its "package-up"
    // variant draws the same carton with an up arrow, so the two states share
    // their ink box and the segment does not move when an upgrade appears.
    readonly property string iconPackage: String.fromCodePoint(0xF03D3)
    readonly property string iconPackageUpdate: String.fromCodePoint(0xF03D5)

    // Battery with the bolt inside the outline: one compact glyph, unlike the
    // per-level charging icons whose bolt sticks out past the cell.
    readonly property string iconBatteryCharging: String.fromCodePoint(0xF0084)

    // Plain battery icons run from 0xF007A (battery-10) to 0xF0082
    // (battery-90); 0xF0079 is the complete battery.
    function batteryLevel(percent) {
        const value = Number(percent);

        if (!Number.isFinite(value) || value <= 0) {
            return 0;
        }

        return Math.min(10, Math.max(1, Math.ceil(value / 10)));
    }

    function batteryLevelIcon(percent) {
        const level = batteryLevel(percent);

        if (level === 0) {
            return iconBatteryEmpty;
        }

        if (level === 10) {
            return iconBatteryFull;
        }

        return String.fromCodePoint(0xF0079 + level);
    }

    function batteryIcon(percent, status, plugged) {
        if (status === "Charging") {
            return iconBatteryCharging;
        }

        // On mains but not charging (full or charge threshold reached), a
        // single plug glyph says it, macOS style. Appending a plug to the
        // battery icon made the segment one cell wider and shifted the bar.
        return plugged ? iconBatteryPlug : batteryLevelIcon(percent);
    }

    function makeSegment(key, icon, value, suffix, kind, width) {
        const valueText = Yassm.Format.pad(value, width) + suffix;
        return {
            key: key,
            icon: icon,
            valueText: valueText,
            text: icon + " " + valueText,
            value: value,
            kind: kind
        };
    }

    readonly property var segmentPalette: root.paletteMissing ? ({
        key: "palette",
        icon: "",
        valueText: "",
        text: Yassm.I18n.t("bar.omarchy_too_old"),
        value: null,
        kind: "palette"
    }) : null

    readonly property var segmentUptime: {
        if (root.paletteMissing) {
            return null;
        }

        const metrics = Yassm.SystemMetrics;
        const collected = root.dataModules || {};

        if (!(root.showUptime && collected["uptime"] !== false
            && root.barConditionalAllows("uptime", metrics.uptimeSeconds / 3600))) {
            return null;
        }

        const uptimeText = Yassm.Format.formatUptime(metrics.uptimeSeconds);

        return {
            key: "uptime",
            icon: root.iconUptime,
            valueText: uptimeText,
            text: root.iconUptime + " " + uptimeText,
            value: metrics.uptimeSeconds,
            kind: "uptime"
        };
    }

    readonly property var segmentPackages: {
        if (root.paletteMissing) {
            return null;
        }

        const metrics = Yassm.SystemMetrics;
        const collected = root.dataModules || {};

        if (!(root.showPackages && collected["packages"] !== false
            && (!root.packagesPendingOnly || metrics.packagesPending > 0))) {
            return null;
        }

        // The field follows the number shown: the pending-upgrade count keeps
        // four cells, the installed total reads four digits and keeps five.
        const packageValue = root.packagesDisplay === "updates" ? metrics.packagesPending : metrics.packagesInstalled;
        const packageWidth = root.packagesDisplay === "updates" ? 4 : 5;

        return packageValue >= 0
            ? root.makeSegment("packages", root.packageIcon(), packageValue, "", "packages", packageWidth)
            : null;
    }

    readonly property var segmentCpu: {
        if (root.paletteMissing) {
            return null;
        }

        const metrics = Yassm.SystemMetrics;
        const collected = root.dataModules || {};

        if (!(root.showCpu && collected["cpu"] !== false)) {
            return null;
        }

        const cpuValue = Math.round(Yassm.SystemMetrics.accountCpuPercent(metrics.cpuPercent, root.globalCpuAccounting));

        return root.barConditionalAllows("cpu", cpuValue)
            ? root.makeSegment("cpu", root.iconCpu, cpuValue, "%", "percent", root.cpuValueWidth)
            : null;
    }

    readonly property var segmentLoad: {
        if (root.paletteMissing) {
            return null;
        }

        const metrics = Yassm.SystemMetrics;
        const collected = root.dataModules || {};

        if (!(root.showLoad && collected["load"] !== false)) {
            return null;
        }

        const loadValue = Math.round(metrics.loadPercent);

        if (!root.barConditionalAllows("load", loadValue)) {
            return null;
        }

        if (root.loadDisplay === "absolute") {
            const absolute = Yassm.Format.formatLoad(metrics.load1).trim();
            const valueText = absolute.padStart(4, " ");

            return {
                key: "load",
                icon: root.loadIcon(metrics.loadPercent),
                valueText: valueText,
                text: root.loadIcon(metrics.loadPercent) + " " + valueText,
                value: loadValue,
                kind: "load"
            };
        }

        return root.makeSegment("load", root.loadIcon(metrics.loadPercent), loadValue, "%", "load");
    }

    readonly property var segmentGpu: {
        if (root.paletteMissing) {
            return null;
        }

        const collected = root.dataModules || {};

        if (!(root.showGpu && collected["gpu"] !== false)) {
            return null;
        }

        const gpuValue = Yassm.SystemMetrics.gpu === null ? null : Math.round(Yassm.SystemMetrics.gpu);

        return root.barConditionalAllows("gpu", gpuValue)
            ? root.makeSegment("gpu", root.iconGpu, gpuValue, "%", "percent")
            : null;
    }

    readonly property var segmentMemory: {
        if (root.paletteMissing) {
            return null;
        }

        const metrics = Yassm.SystemMetrics;
        const collected = root.dataModules || {};

        if (!(root.showMemory && collected["memory"] !== false)) {
            return null;
        }

        const memoryValue = Math.round(metrics.memoryPercent);

        return root.barConditionalAllows("memory", memoryValue)
            ? root.makeSegment("memory", root.iconMemory, memoryValue, "%", "percent")
            : null;
    }

    readonly property var segmentSwap: {
        if (root.paletteMissing) {
            return null;
        }

        const metrics = Yassm.SystemMetrics;
        const collected = root.dataModules || {};

        if (!(root.showSwap && collected["swap"] !== false && metrics.hasSwap)) {
            return null;
        }

        const swapValue = Math.round(metrics.swapPercent);

        return root.barConditionalAllows("swap", swapValue)
            ? root.makeSegment("swap", root.iconSwap, swapValue, "%", "percent")
            : null;
    }

    readonly property var segmentDiskEntries: {
        if (root.paletteMissing) {
            return {};
        }

        const metrics = Yassm.SystemMetrics;
        const collected = root.dataModules || {};
        const entries = {};

        if (!(root.showDisk && collected["disk"] !== false)) {
            return entries;
        }

        if (root.diskDisplay === "io") {
            const read = Number(metrics.diskReadKib) || 0;
            const write = Number(metrics.diskWriteKib) || 0;

            if (root.diskSingle) {
                const rate = Math.max(read, write);
                const mark = write >= read ? "w" : "r";
                const diskValue = Math.round(rate);

                if (root.barConditionalAllows("disk", diskValue)) {
                    const valueText = mark + Yassm.Format.formatRate(rate) + "/s";

                    entries["disk"] = {
                        key: "disk",
                        icon: root.iconDisk,
                        valueText: valueText,
                        text: root.iconDisk + " " + valueText,
                        value: diskValue,
                        kind: "diskIo"
                    };
                }
            } else {
                const readValue = Math.round(read);
                const writeValue = Math.round(write);

                if (root.barConditionalAllows("disk", readValue, "diskRead")) {
                    const readText = "r" + Yassm.Format.formatRate(read) + "/s";

                    entries["diskRead"] = {
                        key: "diskRead",
                        icon: root.iconDisk,
                        valueText: readText,
                        text: root.iconDisk + " " + readText,
                        value: readValue,
                        kind: "diskIo"
                    };
                }

                if (root.barConditionalAllows("disk", writeValue, "diskWrite")) {
                    const writeText = "w" + Yassm.Format.formatRate(write) + "/s";

                    entries["diskWrite"] = {
                        key: "diskWrite",
                        icon: root.iconDisk,
                        valueText: writeText,
                        text: root.iconDisk + " " + writeText,
                        value: writeValue,
                        kind: "diskIo"
                    };
                }
            }
        } else {
            const diskValue = Yassm.Format.roundToTen(metrics.diskPercent);

            if (root.barConditionalAllows("disk", diskValue)) {
                entries["disk"] = root.makeSegment("disk", root.iconDisk, diskValue, "%", "disk");
            }
        }

        return entries;
    }

    readonly property var segmentNetEntries: {
        if (root.paletteMissing) {
            return {};
        }

        const metrics = Yassm.SystemMetrics;
        const collected = root.dataModules || {};
        const entries = {};

        if (!(root.showNet && collected["net"] !== false)) {
            return entries;
        }

        if (metrics.hasNetwork) {
            const down = metrics.networkRxKib;
            const up = metrics.networkTxKib;

            if (root.netSingle) {
                const busier = down >= up ? down : up;
                const rateValue = Math.round(busier);
                const icon = metrics.vpnInterface ? root.iconVpn : (metrics.activeWifi ? root.iconWifi : root.iconEthernet);
                const arrow = down >= up ? "↓" : "↑";
                const valueText = arrow + Yassm.Format.formatRate(busier) + "/s";

                if (root.barConditionalAllows("net", rateValue)) {
                    entries["net"] = {
                        key: "net",
                        icon: icon,
                        valueText: valueText,
                        text: icon + " " + valueText,
                        value: rateValue,
                        kind: "net"
                    };
                }
            } else {
                const downValue = Math.round(down);
                const upValue = Math.round(up);
                // Both directions keep the link icon (Wi-Fi or Ethernet, or
                // the VPN shield); the segment label already carries the
                // direction arrow.
                const icon = metrics.vpnInterface ? root.iconVpn : (metrics.activeWifi ? root.iconWifi : root.iconEthernet);

                if (root.barConditionalAllows("net", downValue, "netDown")) {
                    const downText = Yassm.Format.formatRate(down) + "/s";

                    entries["netDown"] = {
                        key: "netDown",
                        icon: icon,
                        valueText: downText,
                        text: icon + " " + downText,
                        value: downValue,
                        kind: "net"
                    };
                }

                if (root.barConditionalAllows("net", upValue, "netUp")) {
                    const upText = Yassm.Format.formatRate(up) + "/s";

                    entries["netUp"] = {
                        key: "netUp",
                        icon: icon,
                        valueText: upText,
                        text: icon + " " + upText,
                        value: upValue,
                        kind: "net"
                    };
                }
            }
        } else if (root.barConditionalAllows("net", 0, "netOffline")) {
            entries["netOffline"] = {
                key: "netOffline",
                icon: root.iconNetOff,
                valueText: " --",
                text: root.iconNetOff + " --",
                value: null,
                kind: "netOffline"
            };
        }

        return entries;
    }

    readonly property var segmentPower: {
        if (root.paletteMissing) {
            return null;
        }

        const metrics = Yassm.SystemMetrics;
        const collected = root.dataModules || {};

        if (!(root.showPower && collected["power"] !== false && (metrics.hasBattery || metrics.hasPowerRail))) {
            return null;
        }

        if (metrics.hasBattery) {
            const batteryValue = Math.round(metrics.batteryPercent);

            return root.barConditionalAllows("power", batteryValue)
                ? root.makeSegment("power", root.batteryIcon(metrics.batteryPercent, metrics.batteryStatus, metrics.batteryPlugged), batteryValue, "%", "power")
                : null;
        }

        const powerValue = Math.round(metrics.systemPowerW);

        return root.barConditionalAllows("power", powerValue)
            ? root.makeSegment("power", root.iconPower, powerValue, "W", "power")
            : null;
    }

    readonly property var segmentAlerts: {
        if (root.paletteMissing) {
            return null;
        }

        const metrics = Yassm.SystemMetrics;
        const collected = root.dataModules || {};

        // A missing required tool is a real alert: surface it even when the
        // Alerts module is switched off.
        if (!((root.showAlerts && collected["alerts"] !== false && metrics.hasAlerts)
            || metrics.missingRequiredDeps.length > 0)) {
            return null;
        }

        const alertValue = root.alertCount();

        return {
            key: "alerts",
            icon: root.iconAlert,
            valueText: String(alertValue),
            text: root.iconAlert + " " + alertValue,
            value: alertValue,
            kind: "alerts"
        };
    }

    readonly property var segmentTemp: {
        if (root.paletteMissing) {
            return null;
        }

        const metrics = Yassm.SystemMetrics;
        const collected = root.dataModules || {};

        if (!(root.showTemp && collected["temp"] !== false)) {
            return null;
        }

        const tempValue = metrics.hasTemperature ? Math.round(metrics.temperatureC) : null;

        return root.barConditionalAllows("temp", tempValue)
            ? root.makeSegment("temp", root.iconTemp, tempValue, "°C", "temp")
            : null;
    }

    readonly property var segmentSettings: root.paletteMissing || !root.showSettings ? null : ({
        key: "settings",
        icon: root.iconSettings,
        valueText: "",
        text: root.iconSettings,
        value: null,
        kind: "settings"
    })

    function segmentEntry(key) {
        switch (String(key)) {
        case "palette":
            return root.segmentPalette;
        case "uptime":
            return root.segmentUptime;
        case "packages":
            return root.segmentPackages;
        case "cpu":
            return root.segmentCpu;
        case "load":
            return root.segmentLoad;
        case "gpu":
            return root.segmentGpu;
        case "memory":
            return root.segmentMemory;
        case "swap":
            return root.segmentSwap;
        case "disk":
        case "diskRead":
        case "diskWrite":
            return root.segmentDiskEntries[String(key)] || null;
        case "net":
        case "netDown":
        case "netUp":
        case "netOffline":
            return root.segmentNetEntries[String(key)] || null;
        case "power":
            return root.segmentPower;
        case "alerts":
            return root.segmentAlerts;
        case "temp":
            return root.segmentTemp;
        case "settings":
            return root.segmentSettings;
        default:
            return null;
        }
    }

    // User-visible module order (Settings, drag & drop). "net" expands to the
    // three network segment keys; unknown or missing keys are repaired here so
    // an old config, a removed module or a future addition never breaks the bar.
    readonly property var defaultModuleOrder: ["settings", "load", "cpu", "memory", "net", "uptime", "packages", "gpu", "swap", "disk", "temp", "power", "alerts"]
    readonly property var moduleOrder: {
        // Values loaded from shell.json arrive as a QVariantList, for which
        // Array.isArray() is false even though it behaves like an array;
        // normalise it first, otherwise the saved order is ignored on every
        // shell restart and the bar falls back to the default order.
        const raw = setting("moduleOrder", []);
        const saved = raw && typeof raw.length === "number" ? Array.prototype.slice.call(raw) : [];
        const defaults = root.defaultModuleOrder;
        const order = [];
        const seen = Object.create(null);

        for (let i = 0; i < saved.length; i++) {
            const key = saved[i] === "battery" ? "power" : saved[i];

            if (typeof key === "string" && defaults.indexOf(key) >= 0 && !seen[key]) {
                seen[key] = true;
                order.push(key);
            }
        }

        for (let i = 0; i < defaults.length; i++) {
            if (!seen[defaults[i]]) {
                order.push(defaults[i]);
            }
        }

        return order;
    }
    // Desktop widgets keep their own order. Until it is set, it follows the bar
    // order so an upgrade keeps the current placement.
    readonly property var desktopOrder: {
        const raw = setting("desktopOrder", []);
        const saved = raw && typeof raw.length === "number" ? Array.prototype.slice.call(raw) : [];
        const defaults = root.moduleOrder;
        const order = [];
        const seen = Object.create(null);

        for (let i = 0; i < saved.length; i++) {
            const key = saved[i] === "battery" ? "power" : saved[i];

            if (typeof key === "string" && defaults.indexOf(key) >= 0 && !seen[key]) {
                seen[key] = true;
                order.push(key);
            }
        }

        for (let i = 0; i < defaults.length; i++) {
            if (!seen[defaults[i]]) {
                order.push(defaults[i]);
            }
        }

        return order;
    }
    readonly property var segmentOrder: {
        if (root.paletteMissing) {
            return ["palette"];
        }

        const keys = [];

        for (let i = 0; i < root.moduleOrder.length; i++) {
            const key = root.moduleOrder[i];

            if (key === "net") {
                if (root.netSingle) {
                    keys.push("net", "netOffline");
                } else {
                    keys.push("netDown", "netUp", "netOffline");
                }
            } else if (key === "disk") {
                if (root.diskDisplay === "io" && !root.diskSingle) {
                    keys.push("diskRead", "diskWrite");
                } else {
                    keys.push("disk");
                }
            } else {
                keys.push(key);
            }
        }

        return keys;
    }

    function packageIcon() {
        return Yassm.SystemMetrics.packagesPending > 0 ? root.iconPackageUpdate : root.iconPackage;
    }

    function segmentIcon(key) {
        const entry = root.segmentEntry(key);

        return entry ? entry.icon : "";
    }

    // Nerd Font glyphs do not share one ink height: the clock fills 92 % of
    // the em box where most icons sit near 83 %, and the Octicon CPU fills
    // 100 %. Shrinking those optically keeps every segment icon the same
    // visual weight; `scale` leaves the layout slot untouched.
    function segmentIconScale(key) {
        switch (key) {
        case "cpu":
            return 0.86;
        case "uptime":
            return 0.92;
        case "netOffline":
            return 0.97;
        case "memory":
            return 0.92;
        case "packages":
            // The Material carton is drawn smaller than the Font Awesome set:
            // 1.1 brings its ink in line with its neighbours.
            return 1.1;
        default:
            return 1.0;
        }
    }

    function segmentValue(key) {
        const entry = root.segmentEntry(key);

        return entry ? entry.valueText : "";
    }

    function segmentModuleKey(key) {
        if (key === "net" || key === "netDown" || key === "netUp" || key === "netOffline") {
            return "net";
        }

        if (key === "disk" || key === "diskRead" || key === "diskWrite") {
            return "disk";
        }

        return key;
    }

    readonly property var barTextDefaultModules: ["load", "cpu", "memory", "net"]

    function barTextFor(module) {
        const key = String(module);

        return Object.prototype.hasOwnProperty.call(root.barTextModules, key)
            ? root.barTextModules[key] === true : root.barTextDefaultModules.indexOf(key) >= 0;
    }

    function barIconFor(module) {
        const key = String(module);

        return Object.prototype.hasOwnProperty.call(root.barIconModules, key)
            ? root.barIconModules[key] === true : true;
    }

    function barValueFor(module) {
        const key = String(module);

        return Object.prototype.hasOwnProperty.call(root.barValueModules, key)
            ? root.barValueModules[key] === true : true;
    }

    function barBoxFor(module) {
        const key = String(module);

        if (Object.prototype.hasOwnProperty.call(root.barBoxModules, key)) {
            return root.barBoxModules[key] === true;
        }

        return key !== "settings" && key !== "alerts";
    }

    // Settings is the only glyph/text bar widget without a numeric value.
    function barHasValue(module) {
        const key = String(module);

        return key !== "settings";
    }

    // A bar widget must keep at least one of Text, Icon and Value visible.
    function barContentCount(module) {
        return (root.barTextFor(module) ? 1 : 0)
            + (root.barIconFor(module) ? 1 : 0)
            + (root.barValueFor(module) && root.barHasValue(module) ? 1 : 0);
    }

    function setBarText(module, on) {
        if (on === false && root.barContentCount(module) <= 1 && root.barTextFor(module)) {
            return;
        }

        const next = root.copyMap(root.barTextModules);

        next[String(module)] = on === true;
        root.updateSetting("barTextModules", next);
    }

    function setBarIcon(module, on) {
        if (on === false && root.barContentCount(module) <= 1 && root.barIconFor(module)) {
            return;
        }

        const next = root.copyMap(root.barIconModules);

        next[String(module)] = on === true;
        root.updateSetting("barIconModules", next);
    }

    function setBarValue(module, on) {
        if (on === false && root.barContentCount(module) <= 1 && root.barValueFor(module)) {
            return;
        }

        const next = root.copyMap(root.barValueModules);

        next[String(module)] = on === true;
        root.updateSetting("barValueModules", next);
    }

    function setBarBox(module, on) {
        const next = root.copyMap(root.barBoxModules);

        next[String(module)] = on === true;
        root.updateSetting("barBoxModules", next);
    }

    function barConditional(module) {
        const key = String(module);
        const raw = root.barConditionalModules[key];
        const entry = raw && typeof raw === "object" && !Array.isArray(raw) ? raw : null;
        const rawThreshold = entry ? Number(entry.threshold) : 0;
        const threshold = Number.isFinite(rawThreshold)
            ? Math.max(0, Math.min(1000000000, Math.round(rawThreshold))) : 0;
        const rawDelay = entry ? Number(entry.delay) : 0;
        const delay = Number.isFinite(rawDelay)
            ? Math.max(0, Math.min(3600, Math.round(rawDelay))) : 0;

        return {
            enabled: entry ? entry.enabled === true : false,
            compare: entry && entry.compare === "lt" ? "lt" : "gt",
            threshold: threshold,
            delay: delay
        };
    }

    function barConditionalEnabled(module) {
        return root.barConditional(module).enabled;
    }

    function barConditionalCompare(module) {
        return root.barConditional(module).compare;
    }

    function barConditionalThreshold(module) {
        return root.barConditional(module).threshold;
    }

    function barConditionalDelay(module) {
        return root.barConditional(module).delay;
    }

    function setBarConditional(module, enabled, compare, threshold, delay) {
        const key = String(module);
        const next = root.copyMap(root.barConditionalModules);
        const raw = Number(threshold);
        const value = Number.isFinite(raw)
            ? Math.max(0, Math.min(1000000000, Math.round(raw))) : 0;
        const rawDelay = Number(delay);
        const delayValue = Number.isFinite(rawDelay)
            ? Math.max(0, Math.min(3600, Math.round(rawDelay))) : 0;

        next[key] = {
            enabled: enabled === true,
            compare: compare === "lt" ? "lt" : "gt",
            threshold: value,
            delay: delayValue
        };
        root.updateSetting("barConditionalModules", next);
    }

    function setBarConditionalEnabled(module, on) {
        const rule = root.barConditional(module);

        root.setBarConditional(module, on === true, rule.compare, rule.threshold, rule.delay);
    }

    function setBarConditionalCompare(module, compare) {
        const rule = root.barConditional(module);

        root.setBarConditional(module, rule.enabled, compare === "lt" ? "lt" : "gt", rule.threshold, rule.delay);
    }

    function setBarConditionalThreshold(module, threshold) {
        const rule = root.barConditional(module);

        root.setBarConditional(module, rule.enabled, rule.compare, threshold, rule.delay);
    }

    function setBarConditionalDelay(module, delay) {
        const rule = root.barConditional(module);

        root.setBarConditional(module, rule.enabled, rule.compare, rule.threshold, delay);
    }

    function barConditionalHasWaiting() {
        const pending = root.barConditionalPending;

        for (const key in pending) {
            const entry = pending[key];

            if (entry && entry.ready !== true) {
                return true;
            }
        }

        return false;
    }

    function clearBarConditionalPending(key) {
        const pending = root.barConditionalPending;

        if (key === undefined || key === null) {
            for (const name in pending) {
                delete pending[name];
            }

            root.barConditionalDelayActive = false;
            return;
        }

        const stateKey = String(key);

        if (!Object.prototype.hasOwnProperty.call(pending, stateKey)) {
            return;
        }

        delete pending[stateKey];
        root.barConditionalDelayActive = root.barConditionalHasWaiting();
    }

    function tickBarConditionalDelays() {
        const now = Date.now();
        const pending = root.barConditionalPending;
        let waiting = false;

        for (const key in pending) {
            const entry = pending[key];

            if (!entry || entry.ready === true) {
                continue;
            }

            if (now >= entry.since + entry.delay * 1000) {
                entry.ready = true;
            } else {
                waiting = true;
            }
        }

        root.barConditionalDelayActive = waiting;
        root.barConditionalLastTick = now;
    }

    function barConditionalPinned(slot) {
        return root.tooltipPinned && root.hoveredSegment !== ""
            && root.hoveredSegment === String(slot);
    }

    function barConditionalAllows(module, value, slot) {
        const key = String(module);

        // Settings and Packages keep their own rules (Packages has its
        // pending-only option), and Alerts is conditional by design (only
        // surfaced while an alert is active); none belong to this map.
        if (key === "settings" || key === "packages" || key === "alerts") {
            return true;
        }

        const rule = root.barConditional(key);
        const stateKey = slot === undefined || slot === null ? key : String(slot);

        if (!rule.enabled) {
            root.clearBarConditionalPending(stateKey);
            return true;
        }

        // A pinned tooltip keeps its own bar segment visible even while the
        // criterion no longer matches; the rule state still tracks the
        // criterion so unpinning hides it at once when it is still false.
        const pinned = root.barConditionalPinned(stateKey);

        // Reading the tick keeps the binding fresh when the shared timer wakes
        // a rule, even though wall-clock changes are otherwise invisible.
        const now = Math.max(Date.now(), root.barConditionalLastTick);

        if (value === null || value === undefined || typeof value === "boolean") {
            root.clearBarConditionalPending(stateKey);
            return pinned;
        }

        const numeric = Number(value);

        if (!Number.isFinite(numeric)) {
            root.clearBarConditionalPending(stateKey);
            return pinned;
        }

        const met = rule.compare === "lt" ? numeric < rule.threshold : numeric > rule.threshold;

        if (!met) {
            root.clearBarConditionalPending(stateKey);
            return pinned;
        }

        if (rule.delay <= 0) {
            root.clearBarConditionalPending(stateKey);
            return true;
        }

        const pending = root.barConditionalPending;
        const signature = rule.compare + ":" + rule.threshold + ":" + rule.delay;
        let entry = pending[stateKey];

        if (!entry || entry.sig !== signature) {
            pending[stateKey] = {
                since: now,
                sig: signature,
                delay: rule.delay,
                ready: false
            };
            root.barConditionalDelayActive = true;
            return pinned;
        }

        if (entry.ready === true) {
            return true;
        }

        if (now >= entry.since + entry.delay * 1000) {
            entry.ready = true;
            root.barConditionalDelayActive = root.barConditionalHasWaiting();
            return true;
        }

        return pinned;
    }

    function copyConditionalMap() {
        const source = root.barConditionalModules;
        const out = {};

        for (const key in source) {
            if (key === "settings" || key === "packages" || key === "alerts") {
                continue;
            }

            const rule = root.barConditional(key);

            out[String(key)] = {
                enabled: rule.enabled,
                compare: rule.compare,
                threshold: rule.threshold,
                delay: rule.delay
            };
        }

        return out;
    }

    // Short module name shown in a bar segment when the Text option is on.
    function segmentLabel(key) {
        switch (key) {
        case "cpu":
            return Yassm.I18n.t("title.cpu");
        case "load":
            return Yassm.I18n.t("title.load");
        case "gpu":
            return Yassm.I18n.t("title.gpu");
        case "memory":
            return Yassm.I18n.t("title.ram");
        case "swap":
            return Yassm.I18n.t("title.swap");
        case "disk":
        case "diskRead":
        case "diskWrite":
            return Yassm.I18n.t("title.disk");
        case "net":
            return Yassm.I18n.t("title.net");
        case "netDown":
            return Yassm.I18n.t("title.net") + " ↓";
        case "netUp":
            return Yassm.I18n.t("title.net") + " ↑";
        case "netOffline":
            return Yassm.I18n.t("title.net");
        case "power":
            return Yassm.I18n.t("title.power");
        case "alerts":
            return Yassm.I18n.t("title.alerts");
        case "temp":
            return Yassm.I18n.t("title.temp");
        case "uptime":
            return Yassm.I18n.t("title.uptime");
        case "packages":
            return Yassm.I18n.t("title.packages");
        case "settings":
            return Yassm.I18n.t("module.settings");
        default:
            return "";
        }
    }

    // The value a desktop widget repeats from the collected sample, whether
    // or not the bar shows the module.
    // Number of active alert entries the Alerts bubble would list: failed
    // system and user units, zombies, the disk/RAM/battery conditions, and the
    // missing required tools that also turn the bar icon red.
    function alertCount() {
        const metrics = Yassm.SystemMetrics;

        return (metrics.failedSystemUnits || []).length
            + (metrics.failedUserUnits || []).length
            + (metrics.zombieAlerts || []).length
            + (metrics.diskAlert ? 1 : 0)
            + (metrics.memoryAlert ? 1 : 0)
            + (metrics.batteryHealthAlert ? 1 : 0)
            + (metrics.cpuAlert ? 1 : 0)
            + (metrics.loadAlert ? 1 : 0)
            + (metrics.missingRequiredDeps || []).length;
    }

    function moduleValue(key) {
        if (!root.collects(key)) {
            return "";
        }

        const metrics = Yassm.SystemMetrics;
        const pad = function (value, suffix, width) {
            return String(Yassm.Format.pad(value, width) + suffix).trim();
        };

        switch (key) {
        case "uptime":
            return Yassm.Format.formatUptime(metrics.uptimeSeconds);
        case "alerts":
            return String(root.alertCount());
        case "packages": {
            const packageValue = root.desktopPackagesDisplay === "updates" ? metrics.packagesPending : metrics.packagesInstalled;

            return packageValue >= 0 ? String(packageValue) : "--";
        }
        case "cpu":
            return pad(Math.round(Yassm.SystemMetrics.accountCpuPercent(metrics.cpuPercent, root.globalCpuAccounting)), "%", root.cpuValueWidth);
        case "load":
            return root.loadDisplay === "absolute"
                ? Yassm.Format.formatLoad(metrics.load1).trim()
                : pad(Math.round(metrics.loadPercent), "%");
        case "gpu":
            return pad(metrics.gpu === null ? null : Math.round(metrics.gpu), "%");
        case "memory":
            return pad(Math.round(metrics.memoryPercent), "%");
        case "swap":
            return metrics.hasSwap ? pad(Math.round(metrics.swapPercent), "%") : "";
        case "disk":
            return pad(Math.round(metrics.diskPercent), "%");
        case "net":
            // The desktop title has one value for the two directions: show the
            // busier one rather than always the download rate.
            return metrics.hasNetwork ? Yassm.Format.formatRate(Math.max(metrics.networkRxKib, metrics.networkTxKib)).trim() : "--";
        case "power":
            // The level already reads in the battery block; the title's value
            // is the machine's draw when a rail measures it. With a battery, a
            // zero reading means the rail is not answering yet, so fall back to
            // the level instead of titling the bubble "0.0 W".
            if (metrics.hasPowerRail && (metrics.systemPowerW > 0 || !metrics.hasBattery)) {
                return pad(metrics.systemPowerW.toFixed(1), "W");
            }

            return metrics.hasBattery ? pad(Math.round(metrics.batteryPercent), "%") : "";
        case "temp":
            return metrics.hasTemperature ? pad(Math.round(metrics.temperatureC), "°C") : "--°C";
        default:
            return "";
        }
    }

    // The bar tooltip repeats the reading its hovered bar segment shows
    // (diskDisplay, netSingle and the hovered NET direction included), not
    // the desktop-oriented desktopModuleValue() below.
    function titleValueFor(segment) {
        const key = String(segment);
        const entry = typeof root.segmentEntry === "function" ? root.segmentEntry(key) : null;
        const cache = root.titleValueCache;

        if (entry && typeof entry.valueText === "string") {
            const value = String(entry.valueText).trim();

            if (cache) {
                cache[key] = value;
            }

            return value;
        }

        if (cache && typeof cache[key] === "string") {
            return cache[key];
        }

        const module = key === "netDown" || key === "netUp" || key === "netOffline" ? "net"
            : (key === "diskRead" || key === "diskWrite" ? "disk" : key);

        return root.desktopModuleValue(module);
    }

    // The title icon follows the same module mapping as the title value: the
    // NET and DISK segments all wear their module glyph, and every other key
    // is its own module.
    function titleIconFor(segment) {
        const key = String(segment);
        const module = key === "netDown" || key === "netUp" || key === "netOffline" ? "net"
            : (key === "diskRead" || key === "diskWrite" ? "disk" : key);

        return root.desktopTitleIcon(module);
    }

    // The desktop bubbles have room for the unit and the direction the bar
    // segment drops: the network title reads as an oriented rate ("↓ 32M/s",
    // ↓ download, ↑ upload) and the disk title as an oriented I/O rate
    // (W write, R read). A placeholder ("--") stays a placeholder.
    function desktopModuleValue(key) {
        const value = root.moduleValue(key);
        const metrics = Yassm.SystemMetrics;

        if (String(key) === "net") {
            if (value === "" || value === "--") {
                return value;
            }

            const arrow = metrics.networkRxKib >= metrics.networkTxKib ? "↓" : "↑";

            return arrow + " " + value + "/s";
        }

        if (String(key) === "disk") {
            if (value === "") {
                return "";
            }

            const read = Number(metrics.diskReadKib) || 0;
            const write = Number(metrics.diskWriteKib) || 0;
            const mark = write >= read ? "W" : "R";

            return mark + " " + Yassm.Format.formatRate(Math.max(read, write)).trim() + "/s";
        }

        return value;
    }

    function segmentVisible(key) {
        return root.segmentEntry(key) !== null;
    }

    function segmentBoxVisible(key) {
        return root.barBoxFor(root.segmentModuleKey(key));
    }

    // The host bar's ink. On an opaque or glassy bar it is the theme
    // foreground; on a clear one the shell picks black or white against the
    // wallpaper underneath. Reading it back keeps YASSM as legible as the
    // built-in widgets, which all draw with bar.barForeground.
    readonly property color barInk: root.bar ? root.bar.barForeground : Commons.Color.foreground

    // One bar role, resolved on the bar surface. Default means the bar's own
    // ink: on a clear bar the shell picks black or white against the
    // wallpaper, on an opaque/glassy one it uses the theme foreground. A
    // chosen token always wins; on the bar, Text is the ink too (see
    // Roles.tokenColor). Threshold colours still override the value when
    // Adaptive colors includes Value.
    function barRoleColor(name) {
        if (Yassm.Roles.isDefault(name, "bar")) {
            const ink = root.barInk;

            return Qt.rgba(ink.r, ink.g, ink.b, ink.a * Yassm.Roles.opacity(name, "bar"));
        }

        return Yassm.Roles.color(name, "bar", 1, root.barInk);
    }

    function adaptiveColorSignature(color) {
        if (color === null || color === undefined) {
            return "";
        }

        const channels = [color.r, color.g, color.b, color.a];

        return channels.map(function (channel) {
            return Math.round(Math.max(0, Math.min(1, Number(channel) || 0)) * 255);
        }).join(",");
    }

    function barAdaptiveHasWaiting() {
        const pending = root.barAdaptivePending;

        for (const key in pending) {
            const entry = pending[key];

            if (entry && entry.ready !== true) {
                return true;
            }
        }

        return false;
    }

    function clearBarAdaptivePending(key) {
        const pending = root.barAdaptivePending;

        if (key === undefined || key === null) {
            for (const name in pending) {
                delete pending[name];
            }

            root.barAdaptiveDelayActive = false;
            return;
        }

        const stateKey = String(key);

        if (!Object.prototype.hasOwnProperty.call(pending, stateKey)) {
            return;
        }

        delete pending[stateKey];
        root.barAdaptiveDelayActive = root.barAdaptiveHasWaiting();
    }

    function tickBarAdaptiveDelays() {
        const now = Date.now();
        const pending = root.barAdaptivePending;
        let waiting = false;

        for (const key in pending) {
            const entry = pending[key];

            if (!entry || entry.ready === true) {
                continue;
            }

            if (now >= entry.since + entry.delay * 1000) {
                entry.ready = true;
            } else {
                waiting = true;
            }
        }

        root.barAdaptiveDelayActive = waiting;
        root.barAdaptiveLastTick = now;
    }

    // Returns the adaptive colour once its state has held for the configured
    // delay, or null while it is still waiting or there is no adaptive state.
    function adaptiveDelayedColor(key, raw) {
        const stateKey = String(key);

        if (root.showColorsDelay <= 0) {
            root.clearBarAdaptivePending(stateKey);
            return raw;
        }

        if (raw === null || raw === undefined) {
            root.clearBarAdaptivePending(stateKey);
            return null;
        }

        const now = Math.max(Date.now(), root.barAdaptiveLastTick);
        const signature = root.adaptiveColorSignature(raw) + ":" + String(root.showColorsDelay);
        const pending = root.barAdaptivePending;
        let entry = pending[stateKey];

        if (!entry || entry.sig !== signature) {
            pending[stateKey] = {
                since: now,
                sig: signature,
                delay: root.showColorsDelay,
                ready: false
            };
            root.barAdaptiveDelayActive = true;
            return null;
        }

        if (entry.ready === true) {
            return raw;
        }

        if (now >= entry.since + entry.delay * 1000) {
            entry.ready = true;
            root.barAdaptiveDelayActive = root.barAdaptiveHasWaiting();
            return raw;
        }

        return null;
    }

    // Adaptive colours can target the values, the icons, the labels, the box
    // border, or all four. A value that matches no threshold keeps the accent
    // when Accent figures is on; the other parts fall back to their own roles.
    function normalValueColor() {
        return root.accentFigures ? root.barRoleColor("value") : button.foreground;
    }

    // Default border keeps the subtle 20 % bar-ink rule; an explicit colour
    // token selected in THEME → Bar widgets uses the role colour directly.
    // Border adaptive mode paints the frame with the segment's state colour.
    function barBorderColor(key) {
        if (!root.paletteMissing && root.adaptiveColorFor("border")) {
            const adaptive = root.adaptiveDelayedColor("border:" + String(key), root.segmentStateColor(key));

            if (adaptive !== null) {
                return adaptive;
            }
        }

        if (Yassm.Roles.isDefault("border", "bar")) {
            return Qt.rgba(button.foreground.r, button.foreground.g, button.foreground.b,
                0.20 * Yassm.Roles.opacity("border"));
        }

        return root.barRoleColor("border");
    }

    function alertSeverityColor() {
        const metrics = Yassm.SystemMetrics;

        return metrics.missingRequiredDeps.length > 0 || metrics.hasSystemFailure
            || metrics.diskAlert || metrics.memoryAlert || metrics.batteryHealthAlert
            || metrics.cpuAlert || metrics.loadAlert
            ? Yassm.ThemePalette.red : Yassm.ThemePalette.orange;
    }

    // The threshold or state colour of one segment, or null when it sits in
    // its normal band and must keep the role colour of the part being drawn.
    function segmentStateColor(key) {
        const metrics = Yassm.SystemMetrics;
        const segment = root.segmentEntry(key);

        if (!segment) {
            return null;
        }

        if (segment.kind === "netOffline") {
            return Yassm.ThemePalette.red;
        }

        if (key === "alerts") {
            return root.alertSeverityColor();
        }

        if (segment.kind === "uptime") {
            return null;
        }

        if (segment.kind === "diskIo") {
            return diskIoColor(segment.value);
        }

        // A package count is not a ratio, so the thresholds do not apply to
        // it; the one colour it takes is the red of a pending upgrade.
        if (segment.kind === "packages") {
            return metrics.packagesPending > 0 ? Yassm.ThemePalette.red : null;
        }

        if (segment.value === null || !Number.isFinite(segment.value)) {
            return null;
        }

        if (segment.kind === "power") {
            return metrics.hasBattery ? batteryColor(segment.value) : null;
        }

        if (segment.kind === "disk") {
            // The segment shows the nearest ten, but the threshold colour is a
            // warning: judge it on the real figure, not the rounded display.
            return diskColor(metrics.diskPercent);
        }

        if (segment.kind === "load") {
            return loadColor(segment.value);
        }

        if (segment.kind === "net") {
            return networkColor(segment.value);
        }

        if (segment.kind === "temp") {
            return temperatureColor(segment.value);
        }

        if (key === "cpu") {
            // Thresholds stay on the per-machine figure (0-100 %): the
            // displayed value can be per core when CPU accounting asks for it.
            return percentColor("cpu", metrics.cpuPercent);
        }

        return percentColor(String(key), segment.value);
    }

    function segmentIconColor(key) {
        // Offline is a state, not a threshold: always red, whatever the mode.
        if (key === "netOffline") {
            return Yassm.ThemePalette.red;
        }

        if (root.paletteMissing || !root.adaptiveColorFor("icon")) {
            return root.barRoleColor("icon");
        }

        const metrics = Yassm.SystemMetrics;

        let raw = root.segmentStateColor(key);

        // On mains power, charging or held at a charge threshold, the battery
        // icon uses the theme green. The value keeps its own colour rule.
        if (key === "power" && metrics.hasBattery && metrics.batteryPlugged) {
            raw = Yassm.ThemePalette.green;
        }

        const adaptive = root.adaptiveDelayedColor("icon:" + String(key), raw);

        return adaptive !== null ? adaptive : root.barRoleColor("icon");
    }

    // A threshold colour wins for matched values; otherwise the value takes
    // the accent when Accent figures is on. Icons and labels only take the
    // state colour when their own adaptive mode includes them.
    function segmentColor(key) {
        if (root.paletteMissing) {
            return button.foreground;
        }

        if (root.adaptiveColorFor("value")) {
            const adaptive = root.adaptiveDelayedColor("value:" + String(key), root.segmentStateColor(key));

            if (adaptive !== null) {
                return adaptive;
            }
        }

        return root.normalValueColor();
    }

    function segmentTextColor(key) {
        if (!root.paletteMissing && root.adaptiveColorFor("text")) {
            const adaptive = root.adaptiveDelayedColor("text:" + String(key), root.segmentStateColor(key));

            if (adaptive !== null) {
                return adaptive;
            }
        }

        return root.barRoleColor("text");
    }

    // Ascending scales share one rule: a disabled colour is skipped and the
    // previous enabled colour holds until the next enabled threshold.
    function thresholdColor(value, greenThreshold, orangeThreshold, redThreshold) {
        if (!Number.isFinite(value) || value < greenThreshold) {
            return null;
        }

        let color = root.thresholdGreenEnabled ? Yassm.ThemePalette.green : null;

        if (root.thresholdOrangeEnabled && value >= orangeThreshold) {
            color = Yassm.ThemePalette.orange;
        }

        if (root.thresholdRedEnabled && value >= redThreshold) {
            color = Yassm.ThemePalette.red;
        }

        return color;
    }

    function percentColor(module, value) {
        switch (String(module)) {
        case "cpu":
            return root.thresholdColor(value, root.cpuGreen, root.cpuOrange, root.cpuRed);
        case "memory":
            return root.thresholdColor(value, root.memoryGreen, root.memoryOrange, root.memoryRed);
        case "swap":
            return root.thresholdColor(value, root.swapGreen, root.swapOrange, root.swapRed);
        case "gpu":
            return root.thresholdColor(value, root.gpuGreen, root.gpuOrange, root.gpuRed);
        default:
            return null;
        }
    }

    function diskColor(value) {
        // Disks fill slowly: the green boundary is higher than for RAM/CPU.
        return root.thresholdColor(value, root.diskGreen, root.diskOrange, root.diskRed);
    }

    function diskIoColor(value) {
        return root.thresholdColor(Number(value), root.diskIoGreen, root.diskIoOrange, root.diskIoRed);
    }

    function loadIcon(percent) {
        const value = Math.round(Number(percent));

        if (!Number.isFinite(value) || value <= 50) {
            return iconLoadLow;
        }

        if (value <= 90) {
            return iconLoadMedium;
        }

        return iconLoadHigh;
    }

    // The logo a desktop bubble can show instead of, or beside, its title.
    // The bar segment icons, except Power: its battery/plug glyphs describe the
    // pack, while the title stands for the machine's power.
    function desktopTitleIcon(key) {
        const metrics = Yassm.SystemMetrics;

        switch (String(key)) {
        case "uptime":
            return root.iconUptime;
        case "packages":
            return root.packageIcon();
        case "cpu":
            return root.iconCpu;
        case "load":
            return root.loadIcon(metrics.loadPercent);
        case "gpu":
            return root.iconGpu;
        case "memory":
            return root.iconMemory;
        case "swap":
            return root.iconSwap;
        case "disk":
            return root.iconDisk;
        case "net":
            return metrics.hasNetwork
                ? (metrics.vpnInterface ? root.iconVpn : (metrics.activeWifi ? root.iconWifi : root.iconEthernet))
                : root.iconNetOff;
        case "temp":
            return root.iconTemp;
        case "power":
            return root.iconElectric;
        case "alerts":
            return root.iconAlert;
        default:
            return "";
        }
    }

    function loadColor(value) {
        // Load is not a utilization ratio: it is the run-queue length, so it
        // may legitimately exceed 100 % on an oversubscribed machine.
        return root.thresholdColor(value, root.loadGreen, root.loadOrange, root.loadRed);
    }

    function networkColor(value) {
        return root.thresholdColor(Number(value), root.netGreen, root.netOrange, root.netRed);
    }

    function batteryColor(value) {
        if (Yassm.SystemMetrics.batteryPlugged || !Number.isFinite(value)
            || value >= root.batteryGreen) {
            return null;
        }

        let color = root.thresholdGreenEnabled ? Yassm.ThemePalette.green : null;

        if (root.thresholdOrangeEnabled && value < root.batteryOrange) {
            color = Yassm.ThemePalette.orange;
        }

        if (root.thresholdRedEnabled && value <= root.batteryRed) {
            color = Yassm.ThemePalette.red;
        }

        return color;
    }

    function temperatureColor(value) {
        return root.thresholdColor(value, root.temperatureWarm, root.temperatureHot, root.temperatureCritical);
    }

    // A rate is split into a 6-character number and a 5-character unit, so
    // the decimal point and the unit stay in the same columns. The widest
    // number is "1023.9" (MiB/s and GiB/s keep one decimal).
    // Same idea for the session totals: 2 decimals, a 7-character number and
    // a 3-character unit.
    // Session totals keep 2 decimals and a 3-character unit at every size,
    // KiB included: the number never leaves its 7-character field and the
    // closing parenthesis never moves.
    // Compact 4-character rate for the bar (KiB/s): "  0K" … "999K", "1.0M",
    // " 10M", "1.0G". Keeping the value field at 3 characters makes a network
    // half as wide as a percentage module.
    function memoryProcessRows(content) {
        const text = String(content || "");

        if (text.length === 0 || text.length > root.procSnapshotMaxChars) {
            return null;
        }

        const lines = text.split("\n");

        if (lines[0] !== "--proc-snapshot-v4--" || lines.length > root.procSnapshotMaxLines) {
            return null;
        }

        const rows = [];
        const seen = Object.create(null);
        let rowCount = 0;

        for (let i = 1; i < lines.length; i++) {
            const line = lines[i];

            if (line === "") {
                continue;
            }

            rowCount += 1;

            if (line.length > root.procSnapshotMaxLine || rowCount > root.procSnapshotMaxProcesses) {
                return null;
            }

            const parts = line.split("\t");

            if (parts.length < 8) {
                return null;
            }

            const pid = Number(parts[0]);
            const uid = Number(parts[1]);
            const ppid = Number(parts[2]);
            const threads = Number(parts[3]);
            const ticks = Number(parts[4]);
            const starttime = parts[5];
            const rssKb = Number(parts[6]);
            const name = parts.slice(7).join(" ");

            if (!/^[0-9]+$/.test(parts[0])
                || !/^(-1|[0-9]+)$/.test(parts[1])
                || !/^[0-9]+$/.test(parts[2])
                || !/^[0-9]+$/.test(parts[3])
                || !/^[0-9]+$/.test(parts[4])
                || !/^(0|[1-9][0-9]*)$/.test(starttime)
                || !/^[0-9]+$/.test(parts[6])
                || !Number.isInteger(pid) || pid <= 0
                || !Number.isInteger(uid) || uid < -1
                || !Number.isInteger(ppid) || ppid < 0
                || !Number.isInteger(threads) || threads < 1
                || !Number.isInteger(ticks) || ticks < 0
                || !Number.isInteger(rssKb) || rssKb < 0
                || name.length === 0 || name.length > root.procSnapshotMaxName
                || seen[pid]) {
                return null;
            }

            seen[pid] = true;

            // Kernel threads stay out, like the tables.
            if (pid === 2 || ppid === 2 || !(rssKb > 0)) {
                continue;
            }

            rows.push({
                name: name,
                pid: pid,
                value: rssKb,
                rssKb: rssKb,
                uid: uid,
                starttime: starttime
            });
        }

        rows.sort(function (left, right) {
            if (right.rssKb !== left.rssKb) {
                return right.rssKb - left.rssKb;
            }

            return left.pid - right.pid;
        });

        return rows;
    }

    function sortedPids(pids) {
        return pids.slice().sort(function (left, right) {
            return left - right;
        });
    }

    function applyProcessMemory(content) {
        const perPid = memoryProcessRows(content);

        if (!perPid || perPid.length === 0) {
            return;
        }

        const byName = Object.create(null);
        const byUid = Object.create(null);

        for (let i = 0; i < perPid.length; i++) {
            const entry = perPid[i];
            const id = entry.uid + "\u0000" + entry.name;
            const bucket = byName[id] || {
                name: entry.name,
                uid: entry.uid,
                value: 0,
                pids: [],
                starttimes: {}
            };

            bucket.value += entry.value;
            bucket.pids.push(entry.pid);
            bucket.starttimes[String(entry.pid)] = entry.starttime;
            byName[id] = bucket;
            byUid[entry.uid] = (byUid[entry.uid] || 0) + entry.value;
        }

        perPid.sort(function (left, right) {
            return right.value - left.value;
        });

        const apps = Object.keys(byName).map(function (id) {
            const entry = byName[id];

            entry.pids = sortedPids(entry.pids);
            return entry;
        });

        apps.sort(function (left, right) {
            if (right.value !== left.value) {
                return right.value - left.value;
            }

            return left.name < right.name ? -1 : (left.name > right.name ? 1 : 0);
        });

        const limitedApps = apps.slice(0, root.processStoreLimit);

        root.processMemory = limitedApps;
        root.processMemoryPids = perPid.slice(0, root.processStoreLimit);
        root.processMemoryApps = limitedApps.map(function (entry) {
            const pids = entry.pids.slice();
            const starttimes = entry.starttimes || {};

            return {
                name: entry.name,
                pid: pids.length === 1 ? pids[0] : 0,
                uid: entry.uid,
                value: entry.value,
                pids: pids,
                starttime: pids.length === 1 ? String(starttimes[String(pids[0])] || "") : "",
                starttimes: starttimes,
                multi: pids.length > 1
            };
        });
        root.applyUserTotals(byUid, true);
    }

    // "you / root / others": the last group absorbs anything that is neither
    // the current user nor root, so the three always add up to the total.
    function applyUserTotals(byUid, memory) {
        let total = 0;

        for (const uid in byUid) {
            total += byUid[uid];
        }

        const selfUid = Yassm.SystemMetrics.selfUid;
        const selfValue = selfUid >= 0 ? (byUid[selfUid] || 0) : 0;
        const rootValue = selfUid === 0 ? 0 : (byUid[0] || 0);
        const otherValue = Math.max(0, total - selfValue - rootValue);

        if (memory) {
            root.processMemorySelfKb = selfValue;
            root.processMemoryRootKb = rootValue;
            root.processMemoryOtherKb = otherValue;
        } else {
            root.processCpuSelf = selfValue;
            root.processCpuRoot = rootValue;
            root.processCpuOther = otherValue;
        }
    }

    // One dim line above a process table: the same totals split by owner.
    // Fixed widths keep the tooltip from resizing as the values change.

    function startDiskIo() {
        if (!diskIoProcess.running) {
            diskIoProcess.running = true;
        }
    }

    function applyDiskIo(content) {
        const text = String(content || "");

        if (text.length === 0 || text.length > 2 * 1024 * 1024) {
            return;
        }

        const lines = text.split("\n");

        if (lines.length > 9000) {
            return;
        }

        const now = Date.now();
        const previous = root.diskIoSnapshot;
        const current = Object.create(null);
        const byPid = Object.create(null);
        const byName = Object.create(null);
        const groupPids = Object.create(null);
        const groupStarttimes = Object.create(null);
        let rejected = false;

        for (let i = 0; i < lines.length; i++) {
            if (lines[i] === "") {
                continue;
            }

            const parts = lines[i].split("\t");

            if (parts.length !== 6) {
                rejected = true;
                break;
            }

            const key = parts[0];
            const pid = Number(key);
            const name = parts[1];
            const read = Number(parts[2]);
            const write = Number(parts[3]);
            const uid = Number(parts[4]);
            // A missing or malformed start time leaves the row visible with no
            // usable identity: it must never reject the whole table.
            const starttime = /^(0|[1-9][0-9]*)$/.test(parts[5]) ? parts[5] : "";

            if (!Number.isInteger(pid) || pid <= 0
                || name.length === 0 || name.length > 64
                || !Number.isFinite(read) || read < 0
                || !Number.isFinite(write) || write < 0
                || !Number.isInteger(uid) || uid < -1) {
                rejected = true;
                break;
            }

            current[key] = {
                read: read,
                write: write
            };

            // App mode keeps every readable PID of the name, even when its
            // current I/O delta is zero, so "kill all" covers the whole app.
            const groupKey = uid + "\u0000" + name;
            const group = groupPids[groupKey] || [];
            const groupStarts = groupStarttimes[groupKey] || {};

            group.push(pid);
            groupPids[groupKey] = group;
            groupStarts[String(pid)] = starttime;
            groupStarttimes[groupKey] = groupStarts;

            if (!previous || !previous.entries[key]) {
                continue;
            }

            const elapsed = Math.max(0.5, (now - previous.time) / 1000);
            const readDelta = Math.max(0, read - previous.entries[key].read);
            const writeDelta = Math.max(0, write - previous.entries[key].write);

            if (readDelta + writeDelta <= 0) {
                continue;
            }

            const entry = byPid[key] || {
                pid: pid,
                name: name,
                read: 0,
                write: 0,
                uid: uid,
                starttime: starttime
            };

            entry.read += readDelta / elapsed;
            entry.write += writeDelta / elapsed;
            entry.starttime = starttime;
            byPid[key] = entry;

            const app = byName[groupKey] || {
                name: name,
                uid: uid,
                read: 0,
                write: 0
            };

            app.read += readDelta / elapsed;
            app.write += writeDelta / elapsed;
            byName[groupKey] = app;
        }

        if (rejected) {
            return;
        }

        root.diskIoSnapshot = {
            time: now,
            entries: current
        };

        if (!previous) {
            // First sample is only a baseline; take a second one quickly so
            // the section does not stay empty for a whole refresh interval.
            diskWarmupTimer.restart();
            return;
        }

        const entries = Object.keys(byPid).map(function (pid) {
            return byPid[pid];
        });

        entries.sort(function (left, right) {
            return (right.read + right.write) - (left.read + left.write);
        });

        root.diskProcesses = entries.slice(0, root.processStoreLimit);

        const appEntries = Object.keys(byName).map(function (key) {
            const entry = byName[key];
            const pids = sortedPids(groupPids[key] || []);
            const starttimes = groupStarttimes[key] || {};

            return {
                name: entry.name,
                pid: pids.length === 1 ? pids[0] : 0,
                uid: entry.uid,
                read: entry.read,
                write: entry.write,
                pids: pids,
                starttime: pids.length === 1 ? String(starttimes[String(pids[0])] || "") : "",
                starttimes: starttimes,
                multi: pids.length > 1
            };
        });

        appEntries.sort(function (left, right) {
            const leftTotal = left.read + left.write;
            const rightTotal = right.read + right.write;

            if (rightTotal !== leftTotal) {
                return rightTotal - leftTotal;
            }

            return left.name < right.name ? -1 : (left.name > right.name ? 1 : 0);
        });

        root.diskApps = appEntries.slice(0, root.processStoreLimit);
    }

    function startCpuSnapshot() {
        if (!procSnapshotProcess.running) {
            procSnapshotProcess.running = true;
        }
    }

    function applyProcSnapshot(content) {
        const wanted = root.hoveredSegment === "cpu"
            || (root.hoveredSegment === "load" && (root.loadTopCpu || root.loadOtherTasks))
            || root.desktopExposure.cpu === true
            || root.desktopLoadTopCpu
            || root.desktopLoadOtherTasks;

        if (!wanted) {
            root.cpuSnapshot = null;
            root.taskCount = 0;
            root.threadCount = 0;
            return;
        }

        // proc-snapshot.sh reduces /proc to compact tab-separated rows:
        // pid uid ppid threads ticks starttime rssKb comm. Reject an empty,
        // oversized or malformed snapshot whole; the previous baseline and
        // rows stay.
        const text = String(content || "");

        if (text.length === 0 || text.length > root.procSnapshotMaxChars) {
            return;
        }

        const lines = text.split("\n");

        if (lines[0] !== "--proc-snapshot-v4--" || lines.length > root.procSnapshotMaxLines) {
            return;
        }

        const now = Date.now();
        const current = Object.create(null);
        let rejected = false;
        let rowCount = 0;

        for (let i = 1; i < lines.length; i++) {
            const line = lines[i];

            if (line === "") {
                continue;
            }

            rowCount += 1;

            if (line.length > root.procSnapshotMaxLine || rowCount > root.procSnapshotMaxProcesses) {
                rejected = true;
                break;
            }

            const parts = line.split("\t");

            if (parts.length < 8) {
                rejected = true;
                break;
            }

            const pid = Number(parts[0]);
            const knownUid = Number(parts[1]);
            const ppid = Number(parts[2]);
            const threads = Number(parts[3]);
            const ticks = Number(parts[4]);
            const starttime = parts[5];
            const rssKb = Number(parts[6]);
            const comm = parts.slice(7).join(" ");

            if (!/^[0-9]+$/.test(parts[0])
                || !/^(-1|[0-9]+)$/.test(parts[1])
                || !/^[0-9]+$/.test(parts[2])
                || !/^[0-9]+$/.test(parts[3])
                || !/^[0-9]+$/.test(parts[4])
                || !/^(0|[1-9][0-9]*)$/.test(starttime)
                || !/^[0-9]+$/.test(parts[6])
                || !Number.isInteger(pid) || pid <= 0
                || !Number.isInteger(knownUid) || knownUid < -1
                || !Number.isInteger(ppid) || ppid < 0
                || !Number.isInteger(threads) || threads < 1
                || !Number.isInteger(ticks) || ticks < 0
                || !Number.isInteger(rssKb) || rssKb < 0
                || comm.length === 0 || comm.length > root.procSnapshotMaxName
                || current[pid]) {
                rejected = true;
                break;
            }

            const before = root.cpuSnapshot ? root.cpuSnapshot[pid] : null;
            const uid = Number.isInteger(knownUid) && knownUid >= 0 ? knownUid : (before ? before.uid : -1);

            current[pid] = {
                comm: comm,
                ppid: ppid,
                rssKb: rssKb,
                ticks: ticks,
                threads: Math.max(1, threads),
                starttime: starttime,
                uid: uid
            };
        }

        if (rejected) {
            return;
        }

        // The global counters follow htop's default view: userland tasks only,
        // kernel threads (kthreadd's children) left out. One task per process,
        // one thread per /proc thread count.
        let tasks = 0;
        let threads = 0;

        for (const key in current) {
            const entry = current[key];

            if (Number(key) === 2 || entry.ppid === 2) {
                continue;
            }

            tasks += 1;
            threads += entry.threads;
        }

        // A scrape that parsed no process is a failed read, not an empty
        // machine: keep the previous baseline so the next valid sample is
        // still compared against real counters instead of an empty map (which
        // made every process read 0.0 %). The task counts stay as they were
        // for the same reason.
        if (Object.keys(current).length === 0) {
            return;
        }

        root.taskCount = tasks;
        root.threadCount = threads;

        // Keep the counts in timestamped rings over the configured graph
        // window so the LOAD bubble can show their peak and when it happened.
        // Only when a Tasks display is enabled: otherwise no consumer exists.
        if (root.loadOtherTasks || root.desktopLoadOtherTasks) {
            const historySeconds = Number(Yassm.SystemMetrics && Yassm.SystemMetrics.historySeconds);
            const windowMs = Math.max(1, Number.isFinite(historySeconds) ? historySeconds : 300) * 1000;
            const keepRecent = function (entries) {
                const source = Array.isArray(entries) ? entries : [];
                const kept = [];

                for (let i = 0; i < source.length; i++) {
                    const entry = source[i];
                    const entryAt = Number(entry && entry.at);

                    if (Number.isFinite(entryAt) && now - entryAt >= 0 && now - entryAt <= windowMs) {
                        kept.push(entry);
                    }
                }

                while (kept.length > 1000) {
                    kept.shift();
                }

                return kept;
            };
            const taskEntries = keepRecent(root.taskHistory);
            taskEntries.push({ value: tasks, at: now });
            root.taskHistory = taskEntries;
            const threadEntries = keepRecent(root.threadHistory);
            threadEntries.push({ value: threads, at: now });
            root.threadHistory = threadEntries;
        }

        const previous = root.cpuSnapshot;
        const previousTime = root.cpuSnapshotTime;

        root.cpuSnapshot = current;
        root.cpuSnapshotTime = now;

        if (!previous) {
            // First snapshot is only a baseline; take a second one quickly so
            // the tooltip does not stay empty for a whole refresh interval.
            cpuWarmupTimer.restart();
            return;
        }

        const elapsed = (now - previousTime) / 1000;

        if (!(elapsed > 0)) {
            return;
        }

        // A snapshot older than three refreshes is not a sampling window: the
        // timer only runs while a surface reads the list, so a long delay means
        // it was closed. Averaging the whole gap would dilute the percentages
        // against the current CPU reading (a busy second in an idle minute
        // rounds to nothing), so take this read as a fresh baseline instead.
        if (elapsed > 3 * Math.max(5, root.refreshInterval)) {
            cpuWarmupTimer.restart();
            return;
        }

        const byName = Object.create(null);
        const byUid = Object.create(null);
        const perPid = [];
        const cores = Math.max(1, Number(Yassm.SystemMetrics.nproc) || 1);

        for (const key in current) {
            const entry = current[key];

            // Kernel threads are children of kthreadd (PID 2).
            if (Number(key) === 2 || entry.ppid === 2) {
                continue;
            }

            const before = previous[key];
            let percent = 0;

            if (before && entry.ticks > before.ticks) {
                const seconds = (entry.ticks - before.ticks) / root.clkTck;
                percent = Math.min(100 * (Number(entry.threads) || 1) / cores, 100 * seconds / elapsed / cores);
            }

            perPid.push({
                name: entry.comm,
                pid: Number(key),
                value: percent,
                starttime: entry.starttime,
                uid: entry.uid
            });

            // Keep zero-delta processes too: the list is capped by the
            // "Processes shown" setting, so 30 always means 30 userland rows
            // when that many processes exist (idle ones display 0.0%).
            const owner = entry.uid;
            const id = owner + "\u0000" + entry.comm;
            const bucket = byName[id] || {
                name: entry.comm,
                uid: owner,
                value: 0,
                pids: [],
                starttimes: {}
            };

            bucket.value += percent;
            bucket.pids.push(Number(key));
            bucket.starttimes[String(key)] = entry.starttime;
            byName[id] = bucket;
            byUid[owner] = (byUid[owner] || 0) + percent;
        }

        const entries = Object.keys(byName).map(function (id) {
            return byName[id];
        });

        // Only kernel threads in the snapshot: keep the previous rows so the
        // tooltip does not blank for a second and then fill back in.
        if (entries.length === 0) {
            return;
        }

        entries.sort(function (left, right) {
            if (right.value !== left.value) {
                return right.value - left.value;
            }

            return left.name < right.name ? -1 : (left.name > right.name ? 1 : 0);
        });

        root.applyUserTotals(byUid, false);
        const limitedApps = entries.slice(0, root.processStoreLimit).map(function (entry) {
            const pids = sortedPids(entry.pids);
            const starttimes = entry.starttimes || {};

            return {
                name: entry.name,
                pid: pids.length === 1 ? pids[0] : 0,
                uid: entry.uid,
                value: entry.value,
                pids: pids,
                starttime: pids.length === 1 ? String(starttimes[String(pids[0])] || "") : "",
                starttimes: starttimes,
                multi: pids.length > 1
            };
        });

        root.processCpu = limitedApps;
        root.processCpuApps = limitedApps;
        perPid.sort(function (left, right) {
            return right.value - left.value;
        });
        root.processCpuPids = perPid.slice(0, root.processStoreLimit);
    }

    // Braille graph of the CPU history: one glyph is two samples wide and four
    // levels tall, so three text rows give twelve levels over the window.
    // Dots fill from the bottom: the left column is dots 1,2,3,7 and the right
    // column 4,5,6,8 of the Unicode block.
    // Width a tooltip block will occupy, in visible characters.

    // Every graph is the same width, in pixels of the tooltip font: the
    // content decides the rest, and the graph is centred in it. The character
    // count is chosen so the span between the two end cells is a multiple of
    // five: the five ruler intervals are then the same number of cells, and a
    // 35-cell plot (34 cells between the ends) cannot do it.
    readonly property int graphWidthPx: 250
    readonly property int graphWidthChars: Math.min(116, Math.max(11, Math.round(graphWidthPx / Math.max(1, tooltipMetrics.advanceWidth) / 5) * 5 + 1))
    // One character of the tooltip font, in logical pixels. The desktop
    // columns pass the bubble width in characters to the content model; this
    // is the conversion, so a section rule can span the shared bubble width.
    readonly property real tooltipAdvanceWidth: Math.max(1, Number(tooltipMetrics.advanceWidth) || 0)

    // Direction of the last third of the window against the third before it:
    // 1 rising, -1 falling, 0 steady. Rates are compared relatively, so a
    // quiet disk and a busy one use the same threshold.

    // Splice the braille graph in at `index`. The graph window stays the same
    // everywhere, and so does the width, so a minute looks the same in every
    // tooltip.

    // Time ruler under a graph: five even steps across the chosen window, from
    // -Nm to 0m, in both cases. It is exactly as wide as the graph.

    TextMetrics {
        id: tooltipMetrics

        font.family: Style.font.family
        font.pixelSize: Style.font.body
        text: " "
    }

    // "original -> <zip icon> compressed (ratio)", starting at the left edge
    // of the tooltip. Both sizes keep a 9-character field so the arrow, the
    // icon and the ratio stay in their columns when a value grows.
    // Sensor labels often end with "Temp"/"Temperature", which the value
    // column already says in °C. Drop that word (and a leading one), but keep
    // the raw label when nothing meaningful is left ("temp", "temp1").
    // Under 1 MiB a zram/zswap figure is noise: the tooltip reports 0 instead
    // of "0.4 MiB", and the row is treated as empty.

    // Installation age and date belong to the extended data: they are static
    // facts about the machine, not part of the live uptime reading.

    // Wrap a finished tooltip line in the dim markers when it carries no
    // usable reading (zeros, a "--" placeholder): the row should recede
    // instead of looking like a measurement.

    // minWidth reserves room for a line that only shows up once its data
    // arrives (the owner split needs two CPU samples), so the bubble opens at
    // its final width instead of growing a second later.

    // Width of the mounts block the last time it was built with the network
    // rows: a fresh shell has no NAS rows yet, and the bubble should still
    // open at the width it will have once they land.
    property int mountsWidth: 0
    property int powerWidth: 0

    // The GPU block holds the power reading only when the GPU exposes one;
    // without it, "usage" describes the single row it has.

    function segmentHitAt(x, y, strict) {
        if (!labelRow || labelRow.width <= 0) {
            return null;
        }

        // Modules stack horizontally on a horizontal bar and vertically on a
        // vertical one: follow the bar's axis, not just X.
        const vertical = root.barVertical;
        const origin = labelRow.mapToItem(button, 0, 0);
        const local = (vertical ? y : x) - (vertical ? origin.y : origin.x);
        const children = labelRow.children;
        let nearest = null;
        let nearestCenter = 0;
        let nearestDistance = Infinity;

        for (let i = 0; i < children.length; i++) {
            const child = children[i];
            const start = vertical ? child.y : child.x;
            const extent = vertical ? child.height : child.width;
            const center = vertical ? origin.y + child.y + child.height / 2 : origin.x + child.x + child.width / 2;

            if (!child.visible || extent <= 0) {
                continue;
            }

            if (local >= start && local <= start + extent) {
                return {
                    key: child.metricKey,
                    center: center
                };
            }

            // The gap between two modules belongs to the nearest one: without
            // this, crossing the gap hides the tooltip and restarts ps.
            const distance = local < start ? start - local : local - (start + extent);

            if (distance < nearestDistance) {
                nearestDistance = distance;
                nearest = child;
                nearestCenter = center;
            }
        }

        if (strict !== true && nearest && nearestDistance <= root.moduleGap) {
            return {
                key: nearest.metricKey,
                center: nearestCenter
            };
        }

        return null;
    }

    function memoryProcessWanted() {
        return root.hoveredSegment === "memory"
            || (root.hoveredSegment === "load" && root.loadTopRam)
            || root.desktopExposure.memory === true
            || root.desktopLoadTopRam;
    }

    function refreshProcesses() {
        // Independent checks: the LOAD bubble can want both top lists at once,
        // and the old else-if chain let the CPU snapshot hide the RAM one.
        // Both tables share the one snapshot run.
        if (root.hoveredSegment === "cpu"
            || (root.hoveredSegment === "load" && (root.loadTopCpu || root.loadOtherTasks))
            || root.desktopExposure.cpu === true
            || root.memoryProcessWanted()) {
            root.startCpuSnapshot();
        }

        if ((root.hoveredSegment.indexOf("disk") === 0 && root.extendedFor("disk"))
            || (root.desktopExposure.disk === true && root.desktopExtendedFor("disk"))) {
            root.startDiskIo();
        }
    }

    function applyTooltipHit(hit) {
        if (!hit || !root.tooltipEnabledFor(hit.key) || root.hoveredSegment === hit.key) {
            return;
        }

        root.resetTooltipPause();
        root.hoveredSegment = hit.key;

        if (hit.key === "cpu") {
            // Keep the last sample on screen: the first new snapshot is only a
            // baseline, and blanking the rows made the "you / root / others"
            // line vanish for a second every time the tooltip came back.
            root.cpuSnapshot = null;
            root.cpuSnapshotTime = 0;
        } else if (hit.key === "load" && (root.loadTopCpu || root.loadOtherTasks)) {
            // The top list is the point of the LOAD tooltip, and the last
            // sample may be minutes old: its average would read as a fraction
            // of the current CPU. Start from a clean baseline and fill the
            // rows from the fresh sample instead of showing the old average.
            root.cpuSnapshot = null;
            root.cpuSnapshotTime = 0;

            // A bar hover must not blank the shared CPU rows a desktop bubble
            // is showing; it keeps its own tick and refreshes from the new
            // sample once the baseline is ready.
            const desktopCpuUsesRows = root.desktopExposure.cpu === true
                || (root.desktopExposure.load === true && root.desktopLoadTopCpu);

            if (!desktopCpuUsesRows) {
                root.processCpuPids = [];
                root.processCpuApps = [];
            }
        } else if (hit.key === "memory") {
            // Same for the RAM rows: clearing them on hover collapsed the
            // desktop RAM bubble's process table and summary until the next
            // sample landed.
            const desktopMemoryUsesRows = root.desktopExposure.memory === true
                || (root.desktopExposure.load === true && root.desktopLoadTopRam);

            if (!desktopMemoryUsesRows) {
                root.processMemory = [];
                root.processMemoryPids = [];
                root.processMemoryApps = [];
            }
        } else if (hit.key.indexOf("disk") === 0 && root.extendedFor("disk")) {
            const desktopDiskUsesRows = root.desktopExposure.disk === true && root.desktopExtendedFor("disk");

            if (!desktopDiskUsesRows) {
                root.diskProcesses = [];
                root.diskApps = [];
                root.diskIoSnapshot = null;
            }
        }

        root.refreshProcesses();

        if (hit.key.indexOf("net") === 0) {
            // The routes are no longer polled every second: take a fresh copy
            // before showing the gateway and the WAN address.
            Yassm.SystemMetrics.reloadNetworkRoute();
            Yassm.SystemMetrics.refreshNetworkDetails(root.wanLookup);
        }

        if (hit.key === "gpu") {
            Yassm.SystemMetrics.refreshGpuMemory();
        }

        // The anchor sits at the module's centre along the bar's axis.
        if (root.barVertical) {
            tooltipAnchor.y = hit.center - tooltipAnchor.height / 2;
        } else {
            tooltipAnchor.x = hit.center - tooltipAnchor.width / 2;
        }
    }

    function updateTooltip() {
        if (root.opened || !root.showTooltips) {
            root.hideSegmentTooltip();
            return;
        }

        if (!root.bar || !tooltipTracker.containsMouse) {
            root.hideSegmentTooltip();
            return;
        }

        const hit = root.segmentHitAt(tooltipTracker.mouseX, tooltipTracker.mouseY);

        if (!hit || !root.tooltipEnabledFor(hit.key)) {
            root.hideSegmentTooltip();
            return;
        }

        if (root.tooltipPinned) {
            // A pinned bubble stays on its module while the pointer crosses
            // the bar (e.g. on the way to the pause button), but holding on
            // another module still switches after a short delay. A frozen
            // tooltip never switches.
            if (root.tooltipPaused || hit.key === root.hoveredSegment) {
                pinnedHoverTimer.stop();
                root.pinnedHoverKey = "";
                return;
            }

            if (root.pinnedHoverKey !== hit.key) {
                root.pinnedHoverKey = hit.key;
                pinnedHoverTimer.restart();
            }

            return;
        }

        pinnedHoverTimer.stop();
        root.pinnedHoverKey = "";
        root.applyTooltipHit(hit);
    }

    function refreshTooltip() {
        // A pinned bubble belongs to its module until it is unpinned: entering
        // the bar again must not hide it through the empty-gap path.
        if (root.tooltipPinned) {
            return;
        }

        root.hoveredSegment = "";
        root.updateTooltip();
    }

    // Moving into the tooltip is not reliable enough to hang the close on it
    // (layer surfaces do not always deliver a leave event), so the tooltip
    // closes at once; the pin is armed from the bar with the middle button.
    function hideSegmentTooltip() {
        root.clearTooltip();
    }

    function clearTooltip() {
        pinnedHoverTimer.stop();
        root.pinnedHoverKey = "";

        if (root.tooltipPinned && root.segmentVisible(root.hoveredSegment)) {
            return;
        }

        if (root.tooltipPinned) {
            root.tooltipPinned = false;
        }

        root.resetTooltipPause();

        if (root.hoveredSegment === "cpu") {
            root.cpuSnapshot = null;
            root.cpuSnapshotTime = 0;
        }

        root.hoveredSegment = "";
    }

    // A click that acts on the bar closes the bubble at once, pinned or not:
    // clearTooltip alone keeps a pinned bubble mapped while its segment is
    // still visible, and the pointer is still over the bar after the click.
    function dismissTooltip() {
        root.tooltipPinned = false;
        root.tooltipGrabReleased = false;
        root.resetTooltipPause();
        root.clearTooltip();
    }

    function recenterTooltip() {
        if (!root.hoveredSegment) {
            return;
        }

        const children = labelRow.children;

        for (let i = 0; i < children.length; i++) {
            const child = children[i];

            if (child.metricKey === root.hoveredSegment) {
                const origin = labelRow.mapToItem(button, 0, 0);

                if (root.barVertical) {
                    tooltipAnchor.y = origin.y + child.y + child.height / 2 - tooltipAnchor.height / 2;
                } else {
                    tooltipAnchor.x = origin.x + child.x + child.width / 2 - tooltipAnchor.width / 2;
                }

                return;
            }
        }
    }

    // The complete module state as shell.json stores it: the current settings
    // object plus the values this widget computes (thresholds are clamped, for
    // instance). `root.settings` alone can lag behind while the shell writes
    // shell.json, so it would drop keys that were just changed.
    function settingsEntry() {
        const current = root.settings || {};
        const entry = {
            id: root.moduleName
        };

        for (const key in current) {
            if (key !== "id" && key !== "settingsEntry") {
                entry[key] = current[key];
            }
        }

        entry.showCpu = root.showCpu;
        entry.showMemory = root.showMemory;
        entry.showSwap = root.showSwap;
        entry.showGpu = root.showGpu;
        entry.showPower = root.showPower;
        // Normalised values for settings whose getters clamp or migrate a
        // legacy key. Keeping them in the exported entry gives the import
        // path a concrete type/default even on a fresh profile.
        entry.boxBorder = root.boxBorder;
        entry.boxRadius = root.boxRadius;
        entry.clickApps = root.copyMap(root.clickApps);
        entry.coreDisplay = root.coreDisplay;
        entry.desktopCoreDisplay = root.desktopCoreDisplay;
        entry.dataModules = root.copyMap(root.dataModules);
        entry.desktopCorner = String(setting("desktopCorner", "top-right"));
        entry.desktopDirection = root.desktopDirection;
        entry.desktopGap = root.desktopGap;
        entry.desktopGraphScale = root.desktopGraphScale;
        entry.desktopInset = root.desktopInset;
        entry.desktopMaskAddresses = root.desktopMaskAddresses;
        entry.desktopOrder = root.desktopOrder.slice();
        entry.desktopScreen = root.desktopScreenSetting;
        entry.desktopSensorCount = root.desktopSensorCount;
        entry.desktopShowGraphs = root.desktopShowGraphs;
        entry.desktopTitleLogo = root.desktopTitleLogo;
        entry.desktopTitleText = root.desktopTitleText;
        entry.desktopWidgets = root.copyMap(root.desktopWidgets);
        entry.desktopWidgetsVisible = root.desktopWidgetsVisible;
        entry.desktopWorkspaces = root.desktopWorkspaceValues.slice();
        entry.externalPing = root.externalPing;
        entry.maskAddresses = root.maskAddresses;
        entry.mounts = root.copyMap(root.mounts);
        entry.pinButton = root.pinButton;
        entry.settingsButton = root.settingsButton;
        entry.settingsDoubleClickDesktopWidgets = root.settingsDoubleClickDesktopWidgets;
        entry.settingsPreMappedSurface = root.settingsPreMappedSurface;
        entry.wanLookup = root.wanLookup;
        // The module used to be called Battery: read once, then stop writing it.
        delete entry.showBattery;
        entry.showAlerts = root.showAlerts;
        entry.showSettings = root.showSettings;
        entry.showTooltips = root.showTooltips;
        entry.tooltipModules = root.copyMap(root.tooltipModules);
        entry.alertAge = root.alertAge;
        entry.alertDisk = root.alertDisk;
        entry.alertMemory = root.alertMemory;
        entry.alertBattery = root.alertBattery;
        entry.alertCpu = root.alertCpu;
        entry.alertLoad = root.alertLoad;
        entry.showUptime = root.showUptime;
        entry.showPackages = root.showPackages;
        entry.packagesDisplay = root.packagesDisplay;
        entry.packagesPendingOnly = root.packagesPendingOnly;
        entry.desktopPackagesDisplay = root.desktopPackagesDisplay;
        entry.extendedTooltips = root.showExtended;
        entry.extendedModules = root.extendedModules;
        entry.desktopExtended = root.desktopExtended;
        entry.desktopExtendedModules = root.desktopExtendedModules;
        entry.compact = root.compact;
        entry.desktopCompact = root.desktopCompact;
        entry.swapInRam = root.swapInRam;
        entry.desktopSwapInRam = root.desktopSwapInRam;
        entry.tooltipTitleValue = root.tooltipTitleValue;
        entry.tooltipTitleIcon = root.tooltipTitleIcon;
        entry.showNet = root.showNet;
        entry.netSingle = root.netSingle;
        entry.diskSingle = root.diskSingle;
        entry.showTemp = root.showTemp;
        entry.showLoad = root.showLoad;
        entry.showDisk = root.showDisk;
        entry.diskDisplay = root.diskDisplay;
        entry.loadDisplay = root.loadDisplay;
        entry.showColors = root.adaptiveColors;
        entry.showColorsDelay = root.showColorsDelay;
        entry.barTextModules = root.copyMap(root.barTextModules);
        entry.barIconModules = root.copyMap(root.barIconModules);
        entry.barValueModules = root.copyMap(root.barValueModules);
        entry.barBoxModules = root.copyMap(root.barBoxModules);
        entry.barConditionalModules = root.copyConditionalMap();
        entry.iconGap = root.iconGap;
        entry.spacing = root.moduleSpacing;
        entry.spaceBeforeFirst = root.spaceBeforeFirst;
        entry.spaceAfterLast = root.spaceAfterLast;
        entry.refreshInterval = root.refreshInterval;
        entry.slowInterval = root.slowInterval;
        entry.historyWindow = root.historyWindow;
        // Older configs still carry the removed Processes interval.
        delete entry.processInterval;
        entry.maxProcesses = root.maxProcesses;
        entry.desktopMaxProcesses = root.desktopMaxProcesses;
        entry.sensorCount = root.sensorCount;
        entry.recordingEnabled = root.recordingEnabled;
        entry.recordingDays = root.recordingDays;
        entry.recordingMaxMb = root.recordingMaxMb;
        entry.recordingModules = root.copyMap(root.recordingModules);
        entry.moduleOrder = root.moduleOrder;
        entry.tempWarm = root.temperatureWarm;
        entry.tempHot = root.temperatureHot;
        entry.tempCritical = root.temperatureCritical;
        entry.percentGreen = root.percentGreen;
        entry.percentOrange = root.percentOrange;
        entry.percentRed = root.percentRed;
        entry.cpuGreen = root.cpuGreen;
        entry.cpuOrange = root.cpuOrange;
        entry.cpuRed = root.cpuRed;
        entry.memoryGreen = root.memoryGreen;
        entry.memoryOrange = root.memoryOrange;
        entry.memoryRed = root.memoryRed;
        entry.swapGreen = root.swapGreen;
        entry.swapOrange = root.swapOrange;
        entry.swapRed = root.swapRed;
        entry.gpuGreen = root.gpuGreen;
        entry.gpuOrange = root.gpuOrange;
        entry.gpuRed = root.gpuRed;
        entry.diskGreen = root.diskGreen;
        entry.diskOrange = root.diskOrange;
        entry.diskRed = root.diskRed;
        entry.diskIoGreen = root.diskIoGreen;
        entry.diskIoOrange = root.diskIoOrange;
        entry.diskIoRed = root.diskIoRed;
        entry.loadGreen = root.loadGreen;
        entry.loadOrange = root.loadOrange;
        entry.loadRed = root.loadRed;
        entry.netGreen = root.netGreen;
        entry.netOrange = root.netOrange;
        entry.netRed = root.netRed;
        entry.batteryGreen = root.batteryGreen;
        entry.batteryOrange = root.batteryOrange;
        entry.batteryRed = root.batteryRed;
        entry.thresholdGreenEnabled = root.thresholdGreenEnabled;
        entry.thresholdOrangeEnabled = root.thresholdOrangeEnabled;
        entry.thresholdRedEnabled = root.thresholdRedEnabled;
        entry.showGraphs = root.showGraphs;
        entry.graphScale = root.graphScale;
        entry.graphRows = root.graphRows;
        entry.globalCpuAccounting = root.globalCpuAccounting;
        entry.processCpuAccounting = root.processCpuAccounting;
        entry.processMode = root.processMode;
        entry.desktopProcessMode = root.desktopProcessMode;
        entry.netPlot = root.netPlot;
        entry.desktopNetPlot = root.desktopNetPlot;
        entry.diskPlot = root.diskPlot;
        entry.desktopDiskPlot = root.desktopDiskPlot;
        entry.netRateScale = root.netRateScale;
        entry.diskRateScale = root.diskRateScale;
        entry.desktopNetRateScale = root.desktopNetRateScale;
        entry.desktopDiskRateScale = root.desktopDiskRateScale;
        entry.loadOtherCpu = root.loadOtherCpu;
        entry.loadOtherGpu = root.loadOtherGpu;
        entry.loadOtherDisk = root.loadOtherDisk;
        entry.loadOtherRam = root.loadOtherRam;
        entry.loadOtherSwap = root.loadOtherSwap;
        entry.loadOtherNet = root.loadOtherNet;
        entry.loadOtherTasks = root.loadOtherTasks;
        entry.loadOtherSystemd = root.loadOtherSystemd;
        entry.loadStats = root.loadStats;
        entry.desktopLoadStats = root.desktopLoadStats;
        entry.loadStatsDisplay = root.loadStatsDisplay;
        entry.desktopLoadStatsDisplay = root.desktopLoadStatsDisplay;
        entry.loadTopCpu = root.loadTopCpu;
        entry.loadTopRam = root.loadTopRam;
        entry.desktopLoadOtherCpu = root.desktopLoadOtherCpu;
        entry.desktopLoadOtherGpu = root.desktopLoadOtherGpu;
        entry.desktopLoadOtherDisk = root.desktopLoadOtherDisk;
        entry.desktopLoadOtherRam = root.desktopLoadOtherRam;
        entry.desktopLoadOtherSwap = root.desktopLoadOtherSwap;
        entry.desktopLoadOtherNet = root.desktopLoadOtherNet;
        entry.desktopLoadOtherTasks = root.desktopLoadOtherTasks;
        entry.desktopLoadOtherSystemd = root.desktopLoadOtherSystemd;
        entry.desktopLoadTopCpu = root.desktopLoadTopCpu;
        entry.desktopLoadTopRam = root.desktopLoadTopRam;
        entry.desktopGraphRows = root.desktopGraphRows;
        entry.sectionRuleStyle = root.sectionRuleStyle;
        entry.desktopSectionRuleStyle = root.desktopSectionRuleStyle;
        // THEME: the three accent switches and the three per-surface role
        // maps. They are copied above too, but naming them keeps an export
        // complete even if the shell settings object is one write behind.
        entry.accentFigures = root.accentFigures;
        entry.desktopAccentFigures = root.desktopAccentFigures;
        entry.themeRoles = root.copyMap(root.themeRoles);
        entry.tooltipThemeRoles = root.copyMap(root.tooltipThemeRoles);
        entry.desktopThemeRoles = root.copyMap(root.desktopThemeRoles);
        entry.hiddenSensors = root.hiddenSensors.slice();
        entry.sensorNames = root.copyMap(root.sensorNames);
        // The per-surface rate scales and sectionRuleStyle above already carry
        // the values of these legacy shared keys; never re-export them.
        delete entry.rateScale;
        delete entry.desktopRateScale;
        delete entry.sectionRules;

        return entry;
    }

    function applyAlertSettings() {
        Yassm.SystemMetrics.setAlertSettings({
            age: root.alertAge,
            disk: root.alertDisk,
            memory: root.alertMemory,
            battery: root.alertBattery,
            cpu: root.alertCpu,
            cpuMode: root.globalCpuAccounting,
            load: root.alertLoad
        });
    }

    function updateSetting(name, value) {
        const entry = root.settingsEntry();

        entry[name] = value;

        root.settings = entry;

        if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function") {
            root.bar.shell.updateEntryInline(root.moduleName, entry);
        }
    }

    // Apply many settings with one entry rebuild and one shell write: a
    // settings import touches a hundred keys, and one updateSetting per key
    // rewrote and re-serialised the whole entry each time.
    function applySettingsBatch(updates) {
        if (!updates || typeof updates !== "object") {
            return;
        }

        const entry = root.settingsEntry();
        let changed = false;

        for (const name in updates) {
            if (Object.prototype.hasOwnProperty.call(updates, name)) {
                entry[name] = updates[name];
                changed = true;
            }
        }

        if (!changed) {
            return;
        }

        root.settings = entry;

        if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function") {
            root.bar.shell.updateEntryInline(root.moduleName, entry);
        }
    }

    // Reset every plugin setting to its built-in default: the shell entry keeps
    // only its id, so all bindings fall back and any stored/legacy key goes.
    function resetAllSettings() {
        const entry = { id: root.moduleName };

        root.clearBarConditionalPending();
        root.clearBarAdaptivePending();
        root.settings = entry;

        if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function") {
            root.bar.shell.updateEntryInline(root.moduleName, entry);
        }
    }

    function setSectionRuleStyle(value) {
        const entry = root.settingsEntry();

        entry.sectionRuleStyle = value;
        root.settings = entry;

        if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function") {
            root.bar.shell.updateEntryInline(root.moduleName, entry);
        }
    }

    function setDesktopSectionRuleStyle(value) {
        const entry = root.settingsEntry();

        entry.desktopSectionRuleStyle = value;
        root.settings = entry;

        if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function") {
            root.bar.shell.updateEntryInline(root.moduleName, entry);
        }
    }

    function launchMonitor() {
        if (root.hasBtop) {
            Quickshell.execDetached(["omarchy-launch-or-focus-tui", "btop"]);
            return;
        }

        if (root.hasHtop) {
            Quickshell.execDetached(["omarchy-launch-or-focus-tui", "htop"]);
            return;
        }

        // Neither monitor is installed: keep the left click useful.
        root.togglePanel();
    }

    // Shared by the "Show desktop widgets" click preset and the Settings
    // widget's double-click option.
    function showDesktopWidgets() {
        if (root.desktopModules.length === 0) {
            return;
        }

        // Showing the widgets closes the bar bubble that was in the way.
        root.dismissTooltip();

        // Always show, never hide on a second click. Restricted to chosen
        // workspaces: bring the target monitor to its first allowed slot when
        // the current workspace cannot show the stacks; a filter covering
        // every workspace leaves the current workspace alone.
        if (!root.desktopWidgetsVisible) {
            root.updateSetting("desktopWidgetsVisible", true);
        }

        if (root.desktopFocusSlot > 0 && !root.desktopShownHere) {
            root.focusDesktopWorkspace(root.desktopFocusSlot);
        }
    }

    // Left click follows the module under the cursor; a gap resolves to the
    // nearest module in segmentHitAt, and outside the row there is no target.
    function activateSegment(key) {
        if (String(key) === "settings") {
            root.togglePanel();
            return;
        }

        const target = root.clickTarget(key);

        // "Nothing": the module keeps its tooltip but the click is inert.
        if (target === "none") {
            return;
        }

        if (target.startsWith("app:")) {
            const appId = target.slice(4);

            // launch-app.sh reads the desktop entry: a terminal entry goes to
            // omarchy-launch-tui, anything else to gtk-launch.
            if (appId !== "") {
                Quickshell.execDetached(["bash", root.appLauncherScriptPath, appId]);
            }

            return;
        }

        // "cmd2:" is the interactive flavour: the command runs in a floating
        // terminal with no "press Enter" prompt and the window closes when it
        // exits (syswatch, htop), unlike "cmd:" whose output must stay put.
        if (target.startsWith("cmd2:")) {
            const command = target.slice(5);

            if (command !== "") {
                Quickshell.execDetached(["bash", root.commandOpenScriptPath, "--no-wait", command]);
            }

            return;
        }

        if (target.startsWith("cmd:")) {
            const command = target.slice(4);

            // Same treatment as the sensors report: a floating terminal that
            // waits for Enter, so the output does not vanish.
            if (command !== "") {
                Quickshell.execDetached(["bash", root.commandOpenScriptPath, command]);
            }

            return;
        }

        // Presets keep the historical behaviour; "monitor" is the fallback.
        const preset = target.startsWith("preset:") ? target.slice(7) : "monitor";

        if (preset === "files") {
            Quickshell.execDetached(["xdg-open", Quickshell.env("HOME")]);
            return;
        }

        if (preset === "speedtest") {
            Quickshell.execDetached(["omarchy-shell", "shell", "summon", "omarchy.speedtest"]);
            return;
        }

        if (preset === "power") {
            Quickshell.execDetached(["omarchy", "menu", "summon", "system"]);
            return;
        }

        if (preset === "sensors") {
            // sensors-open.sh launches the report and gives it the keyboard;
            // sensors-view.sh waits for Enter before the window closes.
            Quickshell.execDetached(["bash", root.sensorsOpenScriptPath]);
            return;
        }

        if (preset === "alerts") {
            Quickshell.execDetached(["omarchy-launch-or-focus-tui", "--app-id=org.omarchy.yassm-alerts", "bash", root.alertsViewScriptPath, String(root.alertAge)]);
            return;
        }

        if (preset === "desktopWidgets") {
            root.showDesktopWidgets();
            return;
        }

        root.launchMonitor();
    }

    function recordingModuleOn(module) {
        const key = String(module);
        const modules = root.recordingModules || {};

        return Object.prototype.hasOwnProperty.call(modules, key) && modules[key] !== false;
    }

    function setRecordingModule(module, on) {
        const next = root.copyMap(root.recordingModules);

        next[String(module)] = on === true;
        root.updateSetting("recordingModules", next);
    }

    function recordingNumber(value, digits) {
        const number = Number(value);

        if (!Number.isFinite(number)) {
            return "";
        }

        return digits === undefined ? String(number) : number.toFixed(digits);
    }

    function recordingCsvField(value) {
        let text = String(value === undefined || value === null ? "" : value)
            .replace(/\r|\n/g, " ")
            .replace(/\t/g, " ");

        if (text.indexOf(",") >= 0 || text.indexOf("\"") >= 0) {
            text = "\"" + text.replace(/"/g, "\"\"") + "\"";
        }

        return text;
    }

    function recordingMaxCore() {
        const cores = Yassm.SystemMetrics.corePercents || [];
        let maximum = null;

        for (let i = 0; i < cores.length; i++) {
            const value = Number(cores[i]);

            if (Number.isFinite(value) && (maximum === null || value > maximum)) {
                maximum = value;
            }
        }

        return maximum;
    }

    function recordingSampleLine() {
        const metrics = Yassm.SystemMetrics;
        const modules = root.recordingModules;
        const on = function (key) {
            return modules[key] !== false;
        };
        let rootUsedKb = "";
        let rootTotalKb = "";
        let rootPct = "";
        let diskBusy = "";

        if (on("disk")) {
            const mounts = metrics.mounts || [];

            for (let i = 0; i < mounts.length; i++) {
                if (mounts[i].target === "/") {
                    rootUsedKb = root.recordingNumber(Number(mounts[i].usedBytes) / 1024, 0);
                    rootTotalKb = root.recordingNumber(Number(mounts[i].totalBytes) / 1024, 0);
                    rootPct = root.recordingNumber(mounts[i].percent, 0);
                    break;
                }
            }

            const devices = metrics.diskIoDevices || [];
            let maximum = null;

            for (let i = 0; i < devices.length; i++) {
                const busy = Number(devices[i].busyPercent);

                if (Number.isFinite(busy) && (maximum === null || busy > maximum)) {
                    maximum = busy;
                }
            }

            if (maximum !== null) {
                diskBusy = root.recordingNumber(maximum, 0);
            }
        }

        const fields = [
            Date.now(),
            root.recordingNumber(metrics.uptimeSeconds, 2),
            on("cpu") ? root.recordingNumber(metrics.cpuPercent, 2) : "",
            on("cpu") ? root.recordingNumber(root.recordingMaxCore(), 2) : "",
            on("memory") ? root.recordingNumber(metrics.memoryUsedKb, 0) : "",
            on("memory") ? root.recordingNumber(metrics.memoryTotalKb, 0) : "",
            on("memory") ? root.recordingNumber(metrics.memoryPercent, 2) : "",
            on("swap") ? root.recordingNumber(metrics.swapUsedKb, 0) : "",
            on("swap") ? root.recordingNumber(metrics.swapTotalKb, 0) : "",
            on("swap") ? root.recordingNumber(metrics.swapPercent, 2) : "",
            on("temp") && metrics.hasTemperature ? root.recordingNumber(metrics.temperatureC, 2) : "",
            on("gpu") && metrics.gpu !== null && metrics.gpu !== undefined ? root.recordingNumber(metrics.gpu, 2) : "",
            on("gpu") && (metrics.gpuVramUsedKb > 0 || metrics.gpuVramTotalKb > 0) ? root.recordingNumber(metrics.gpuVramUsedKb, 0) : "",
            on("gpu") && metrics.gpuVramTotalKb > 0 ? root.recordingNumber(metrics.gpuVramTotalKb, 0) : "",
            on("gpu") && metrics.gpuTemperatureC > 0 ? root.recordingNumber(metrics.gpuTemperatureC, 1) : "",
            on("gpu") && metrics.gpuPowerW > 0 ? root.recordingNumber(metrics.gpuPowerW, 2) : "",
            on("net") && metrics.hasNetwork ? root.recordingNumber(metrics.networkRxKib, 2) : "",
            on("net") && metrics.hasNetwork ? root.recordingNumber(metrics.networkTxKib, 2) : "",
            on("disk") ? root.recordingNumber(metrics.diskReadKib, 2) : "",
            on("disk") ? root.recordingNumber(metrics.diskWriteKib, 2) : "",
            diskBusy,
            rootUsedKb,
            rootTotalKb,
            rootPct,
            on("power") && metrics.hasSystemRail ? root.recordingNumber(metrics.systemPowerW, 2) : "",
            on("power") && metrics.hasRapl && metrics.raplMeasured ? root.recordingNumber(metrics.raplPowerW, 2) : "",
            on("power") && metrics.hasBattery ? root.recordingNumber(metrics.batteryPercent, 0) : ""
        ];

        return fields.join(",");
    }

    function startRecordingSession() {
        root.recordingSession = String(Date.now());
        root.recordingSampleLines = [];
        root.recordingProcessLines = [];
        root.recordingProcPrevious = null;
        root.recordingProcPreviousAt = 0;
        root.recordingCpuRows = [];
        root.recordingRamRows = [];
        root.recordingProcWindow = 0;
        root.recordingCpuReady = false;
        root.recordingRamReady = false;
    }

    function flushRecorder() {
        if (!root.primaryBar || root.recordingSession === "") {
            return;
        }

        if (root.recordingSampleLines.length > 0 && !recordingSampleWrite.running) {
            recordingSampleWrite.payload = root.recordingSampleLines.join("\n");
            root.recordingSampleLines = [];
            recordingSampleWrite.running = true;
        }

        if (root.recordingProcessLines.length > 0 && !recordingProcessWrite.running) {
            recordingProcessWrite.payload = root.recordingProcessLines.join("\n");
            root.recordingProcessLines = [];
            recordingProcessWrite.running = true;
        }
    }

    function parseRecordingProcSnapshot(content) {
        const text = String(content || "");

        if (text.length === 0 || text.length > root.procSnapshotMaxChars) {
            return null;
        }

        const lines = text.split("\n");

        if (lines[0] !== "--proc-snapshot-v4--" || lines.length > root.procSnapshotMaxLines) {
            return null;
        }

        const current = Object.create(null);
        let rowCount = 0;

        for (let i = 1; i < lines.length; i++) {
            if (lines[i] === "") {
                continue;
            }

            rowCount += 1;

            if (lines[i].length > root.procSnapshotMaxLine || rowCount > root.procSnapshotMaxProcesses) {
                return null;
            }

            const parts = lines[i].split("\t");

            if (parts.length < 8) {
                return null;
            }

            const pid = Number(parts[0]);
            const uid = Number(parts[1]);
            const ppid = Number(parts[2]);
            const threads = Number(parts[3]);
            const ticks = Number(parts[4]);
            const starttime = parts[5];
            const rssKb = Number(parts[6]);
            const name = parts.slice(7).join(" ");

            if (!/^[0-9]+$/.test(parts[0])
                || !/^(-1|[0-9]+)$/.test(parts[1])
                || !/^[0-9]+$/.test(parts[2])
                || !/^[0-9]+$/.test(parts[3])
                || !/^[0-9]+$/.test(parts[4])
                || !/^(0|[1-9][0-9]*)$/.test(starttime)
                || !/^[0-9]+$/.test(parts[6])
                || !Number.isInteger(pid) || pid <= 0
                || !Number.isInteger(uid) || uid < -1
                || !Number.isInteger(ppid) || ppid < 0
                || !Number.isInteger(threads) || threads < 1
                || !Number.isInteger(ticks) || ticks < 0
                || !Number.isInteger(rssKb) || rssKb < 0
                || name.length === 0 || name.length > root.procSnapshotMaxName
                || current[pid]) {
                return null;
            }

            if (pid === 2 || ppid === 2) {
                continue;
            }

            current[pid] = {
                name: name,
                uid: uid,
                ticks: ticks,
                starttime: starttime,
                rssKb: rssKb
            };
        }

        return current;
    }

    function flushRecordingProcessesIfReady() {
        if (!root.recordingEnabled || !root.primaryBar || !root.recordingCpuReady || !root.recordingRamReady) {
            return;
        }

        root.recordingCpuReady = false;
        root.recordingRamReady = false;

        const windowSec = Number(root.recordingProcWindow) || 0;

        if (!(windowSec > 0)) {
            return;
        }

        const now = Date.now();
        const cpuRows = root.recordingCpuRows || [];
        const ramRows = root.recordingRamRows || [];
        const lines = [];

        for (let i = 0; i < cpuRows.length; i++) {
            const row = cpuRows[i];

            lines.push([now, windowSec.toFixed(1), "cpu", i + 1, row.pid, row.uid, root.recordingCsvField(row.name), Number(row.cpuSeconds).toFixed(4), ""].join(","));
        }

        for (let i = 0; i < ramRows.length; i++) {
            const row = ramRows[i];

            lines.push([now, windowSec.toFixed(1), "mem", i + 1, row.pid, row.uid, root.recordingCsvField(row.name), "", row.rssKb].join(","));
        }

        if (lines.length > 0) {
            root.recordingProcessLines = root.recordingProcessLines.concat(lines);
        }
    }

    function applyRecordingProcSnapshot(content) {
        if (!root.recordingEnabled || !root.primaryBar) {
            root.recordingCpuReady = true;
            return;
        }

        const current = root.parseRecordingProcSnapshot(content);
        const now = Date.now();

        if (!current) {
            root.recordingCpuRows = [];
            root.recordingProcWindow = 0;
            root.recordingCpuReady = true;
            root.flushRecordingProcessesIfReady();
            return;
        }

        const previous = root.recordingProcPrevious;
        const previousAt = root.recordingProcPreviousAt;

        if (previous && previousAt > 0 && now > previousAt) {
            const elapsed = (now - previousAt) / 1000;
            const rows = [];

            for (const key in current) {
                const card = current[key];
                const before = previous[key];
                let seconds = 0;

                if (before) {
                    seconds = card.ticks >= before.ticks ? (card.ticks - before.ticks) / root.clkTck : card.ticks / root.clkTck;
                } else {
                    seconds = card.ticks / root.clkTck;
                }

                if (Number.isFinite(seconds) && seconds > 0) {
                    rows.push({
                        pid: Number(key),
                        uid: card.uid,
                        name: card.name,
                        cpuSeconds: seconds
                    });
                }
            }

            rows.sort(function (left, right) {
                if (right.cpuSeconds !== left.cpuSeconds) {
                    return right.cpuSeconds - left.cpuSeconds;
                }

                return left.pid - right.pid;
            });
            root.recordingCpuRows = rows.slice(0, 5);
            root.recordingProcWindow = elapsed;
        } else {
            root.recordingCpuRows = [];
            root.recordingProcWindow = 0;
        }

        root.recordingProcPrevious = current;
        root.recordingProcPreviousAt = now;
        root.recordingCpuReady = true;
        root.flushRecordingProcessesIfReady();
    }

    function parseRecordingPs(content) {
        const text = String(content || "");

        if (text.length === 0 || text.length > root.procSnapshotMaxChars) {
            return null;
        }

        const lines = text.split("\n");

        if (lines[0] !== "--proc-snapshot-v4--" || lines.length > root.procSnapshotMaxLines) {
            return null;
        }

        const rows = [];
        const seen = Object.create(null);
        let rowCount = 0;

        for (let i = 1; i < lines.length; i++) {
            const line = lines[i];

            if (line === "") {
                continue;
            }

            rowCount += 1;

            if (line.length > root.procSnapshotMaxLine || rowCount > root.procSnapshotMaxProcesses) {
                return null;
            }

            const parts = line.split("\t");

            if (parts.length < 8) {
                return null;
            }

            const pid = Number(parts[0]);
            const uid = Number(parts[1]);
            const ppid = Number(parts[2]);
            const threads = Number(parts[3]);
            const ticks = Number(parts[4]);
            const starttime = parts[5];
            const rssKb = Number(parts[6]);
            const name = parts.slice(7).join(" ");

            if (!/^[0-9]+$/.test(parts[0])
                || !/^(-1|[0-9]+)$/.test(parts[1])
                || !/^[0-9]+$/.test(parts[2])
                || !/^[0-9]+$/.test(parts[3])
                || !/^[0-9]+$/.test(parts[4])
                || !/^(0|[1-9][0-9]*)$/.test(starttime)
                || !/^[0-9]+$/.test(parts[6])
                || !Number.isInteger(pid) || pid <= 0
                || !Number.isInteger(uid) || uid < -1
                || !Number.isInteger(ppid) || ppid < 0
                || !Number.isInteger(threads) || threads < 1
                || !Number.isInteger(ticks) || ticks < 0
                || !Number.isInteger(rssKb) || rssKb < 0
                || name.length === 0 || name.length > root.procSnapshotMaxName
                || seen[pid]) {
                return null;
            }

            seen[pid] = true;

            if (pid === 2 || ppid === 2 || !(rssKb > 0)) {
                continue;
            }

            rows.push({
                name: name,
                pid: pid,
                uid: uid,
                starttime: starttime,
                rssKb: rssKb
            });
        }

        rows.sort(function (left, right) {
            if (right.rssKb !== left.rssKb) {
                return right.rssKb - left.rssKb;
            }

            return left.pid - right.pid;
        });

        return rows.slice(0, 5);
    }

    function applyRecordingRamSnapshot(content) {
        if (!root.recordingEnabled || !root.primaryBar) {
            root.recordingRamReady = true;
            return;
        }

        const rows = root.parseRecordingPs(content);

        root.recordingRamRows = rows === null ? [] : rows;
        root.recordingRamReady = true;
        root.flushRecordingProcessesIfReady();
    }

    function openRecorderFolder() {
        if (!recorderDirProcess.running) {
            recorderDirProcess.running = true;
        }
    }

    function syncMetricsSubscriptions() {
        const metrics = Yassm.SystemMetrics;
        // The desktop widget is a second consumer of the pinned module, but
        // only while the screen can show it: a stack unmapped on another
        // workspace, hidden by a window, off (DPMS) or behind the lock screen
        // keeps no detail sampler alive. Graph histories are not concerned —
        // they follow the Data sources, not the surface.
        const desktop = function (key) {
            return root.desktopExposure[String(key)] === true;
        };
        const wants = function (module, hovered) {
            return root.collects(module) && ((root.extendedFor(module) && hovered) || (root.desktopExtendedFor(module) && desktop(module)));
        };

        // Collection is the master switch: a checked data source samples even
        // when no bar or desktop widget consumes it. Extended rows still need
        // the matching surface toggle.
        // The battery reads its own pack temperature from sysfs now: only the
        // Sensors module needs the whole hwmon scan.
        const rec = function (module) {
            return root.recordingEnabled && root.primaryBar && root.recordingModuleOn(module);
        };

        metrics.setTemperatureUser(root, root.collects("temp") || rec("temp"));
        metrics.setMountSelection(root.mounts);
        metrics.setDiskUser(root, root.collects("disk") || rec("disk"));
        metrics.setSwapUser(root, root.collects("swap") || rec("swap"));
        metrics.setAlertsUser(root, root.collects("alerts"));
        metrics.setCpuUser(root, root.collects("cpu") || rec("cpu"));
        metrics.setMemoryUser(root, root.collects("memory") || rec("memory"));
        metrics.setLoadUser(root, root.collects("load"));
        metrics.setNetworkUser(root, root.collects("net") || rec("net"));
        metrics.setWanLookupUser(root, root.wanLookup);
        metrics.setBatteryUser(root, root.collects("power") || rec("power"));
        metrics.setUptimeUser(root, root.collects("uptime") || (root.recordingEnabled && root.primaryBar));
        // Package and update checks are expensive (pacman, flatpak, mise) and
        // stay idle until the bar segment, the desktop bubble or a hover
        // actually needs them.
        metrics.setPackagesUser(root, root.collects("packages") && (root.showPackages || root.hoveredSegment === "packages" || desktop("packages")));
        metrics.setGpuUser(root, root.collects("gpu") || rec("gpu"));
        metrics.setGpuActiveUser(root, (root.collects("gpu") && (root.showGpu || root.hoveredSegment === "gpu" || desktop("gpu"))) || rec("gpu"));
        metrics.setGpuMemoryUser(root, (root.collects("gpu") && (root.hoveredSegment === "gpu" || desktop("gpu"))) || rec("gpu"));
        metrics.setGpuProcUser(root, wants("gpu", root.hoveredSegment === "gpu"));
        metrics.setPressureUser(root, wants("load", root.hoveredSegment === "load") || wants("cpu", root.hoveredSegment === "cpu") || wants("memory", root.hoveredSegment === "memory") || wants("disk", root.hoveredSegment.indexOf("disk") === 0));
        // cpu-freq.sh also prints the SMC power rail, which the battery
        // tooltip shows, so it runs for either tooltip.
        metrics.setCpuFreqUser(root, wants("cpu", root.hoveredSegment === "cpu"));
        metrics.setDiskIoUser(root, wants("disk", root.hoveredSegment.indexOf("disk") === 0));
        metrics.setNetworkMountUser(root, root.collects("disk") && (root.showDisk || desktop("disk")) && (root.hoveredSegment.indexOf("disk") === 0 || desktop("disk")));
        // Swap details feed both the Swap bubble and the SWAP in RAM section
        // (including the zram/zswap badges in the default view), so sample
        // them whenever any Swap or swapInRam surface is visible.
        const swapReads = root.collects("swap") && (root.hoveredSegment === "swap"
            || (root.hoveredSegment === "memory" && root.swapInRam)
            || desktop("swap")
            || (desktop("memory") && root.desktopSwapInRam));
        metrics.setSwapDetailUser(root, swapReads);
        // The SSID, the frequency and the latency are default rows now: the
        // radio and the ping sample while the bar's NET tooltip is hovered
        // (extended or not) and while a NET bubble lives on a desktop stack.
        // `wants()` alone would keep them off in the default view.
        const netReads = root.collects("net") && (root.hoveredSegment.indexOf("net") === 0 || desktop("net"));

        metrics.setNetSessionUser(root, netReads);
        metrics.setNetworkProcUser(root, wants("net", root.hoveredSegment.indexOf("net") === 0));
        metrics.setWifiDetailUser(root, netReads);
        metrics.setPingUser(root, root.hasPing && netReads);
        // The external probe has its own opt-in and only runs for a widget
        // that enabled it: the local gateway row stays the default.
        metrics.setExternalPingUser(root, root.externalPing && root.hasPing && netReads);
        // Backlights appear only in extended POWER data: a hovered POWER
        // tooltip or an exposed desktop POWER bubble with extended data.
        metrics.setBrightnessUser(root, wants("power", root.hoveredSegment === "power"));
        // Systemd unit counts are a LOAD Other-metrics row: sample them only
        // while a LOAD bubble with the option enabled is open or exposed.
        const systemdLoad = root.collects("load") && ((root.hoveredSegment === "load" && root.loadOtherSystemd)
            || (desktop("load") && root.desktopLoadOtherSystemd));
        metrics.setSystemdStatsUser(root, systemdLoad);
        // Dependency checks feed the Settings banner, missing-tool alerts and
        // the Alerts bubble; defer the script until one of them is needed.
        if (root.collects("alerts") || root.showAlerts
            || ((root.desktopModules || []).indexOf("alerts") >= 0 && desktop("alerts"))) {
            Yassm.SystemMetrics.ensureDeps();
        }
    }

    function releaseMetricsSubscriptions() {
        const metrics = Yassm.SystemMetrics;

        metrics.setTemperatureUser(root, false);
        metrics.setDiskUser(root, false);
        metrics.setSwapUser(root, false);
        metrics.setAlertsUser(root, false);
        metrics.setCpuUser(root, false);
        metrics.setMemoryUser(root, false);
        metrics.setLoadUser(root, false);
        metrics.setNetworkUser(root, false);
        metrics.setWanLookupUser(root, false);
        metrics.setBatteryUser(root, false);
        metrics.setUptimeUser(root, false);
        metrics.setPackagesUser(root, false);
        metrics.setGpuUser(root, false);
        metrics.setGpuActiveUser(root, false);
        metrics.setGpuMemoryUser(root, false);
        metrics.setGpuProcUser(root, false);
        metrics.setNetworkProcUser(root, false);
        metrics.setPressureUser(root, false);
        metrics.setCpuFreqUser(root, false);
        metrics.setDiskIoUser(root, false);
        metrics.setNetworkMountUser(root, false);
        metrics.setSwapDetailUser(root, false);
        metrics.setWifiDetailUser(root, false);
        metrics.setPingUser(root, false);
        metrics.setExternalPingUser(root, false);
        metrics.setBrightnessUser(root, false);
        metrics.setNetSessionUser(root, false);
        metrics.setSystemdStatsUser(root, false);
    }

    // Temporary flag: keep the Settings layer surface mapped and painted
    // while hidden so the first open only switches opacity, mask and focus.
    // Off by default until the always-mapped surface has been validated.
    readonly property bool settingsPreMappedSurface: setting("settingsPreMappedSurface", false) === true
    readonly property bool opened: settingsLoader.item !== null && settingsLoader.item.panelOpen === true
    property string pendingSettingsNotice: ""

    // Rebuild the settings panel from the current settings after a reset or
    // an import: controls that had been touched hold imperative values and
    // would otherwise display stale values until the panel is reopened.
    function reloadSettingsPanel(notice) {
        root.pendingSettingsNotice = String(notice || "");

        if (!settingsLoader.item) {
            return;
        }

        root.close();

        // The panel stays loaded between opens for an instant reopen; a
        // reset, an import or a theme copy needs a freshly built panel, so
        // unload it first and open it again on the next turn.
        Qt.callLater(function () {
            settingsLoader.active = false;
            Qt.callLater(root.open);
        });
    }

    // Give the preloaded panel its host and screen while it is still hidden,
    // so its host-bound controls and Repeater delegates are built during
    // startup instead of synchronously on the first click.
    function prepareSettingsPanel() {
        const panel = settingsLoader.item;

        if (!panel) {
            return;
        }

        // qmllint disable missing-property
        if (panel.hostWidget !== root) {
            panel.hostWidget = root;
        }

        if (panel.preMapped !== root.settingsPreMappedSurface) {
            panel.preMapped = root.settingsPreMappedSurface;
        }

        const barWindow = root.QsWindow.window;
        if (barWindow && barWindow.screen && panel.screen !== barWindow.screen) {
            panel.screen = barWindow.screen;
        }
        // qmllint enable missing-property
    }

    function open() {
        if (root.opened || root.paletteMissing) {
            return;
        }

        root.tooltipPinned = false;
        root.resetTooltipPause();
        root.clearTooltip();
        settingsLoader.active = true;

        const panel = settingsLoader.item;

        if (!panel) {
            // A broken SettingsPanel would otherwise keep scheduling open()
            // every event-loop turn. Retry a few times, then give up.
            if (root.panelLoadAttempts >= 20) {
                console.warn("yassm: settings panel failed to load");
                settingsLoader.active = false;
                root.panelLoadAttempts = 0;
                return;
            }

            root.panelLoadAttempts += 1;
            Qt.callLater(root.open);
            return;
        }

        root.panelLoadAttempts = 0;

        // qmllint disable missing-property
        // Quickshell hands the loaded panel back as a QObject: its members
        // are the SettingsPanel ones, which qmllint cannot see through the
        // LazyLoader. Assign only on change: rewriting the same host object
        // would re-notify every host-bound control on each open.
        if (panel.hostWidget !== root) {
            panel.hostWidget = root;
        }

        const barWindow = root.QsWindow.window;
        if (barWindow && barWindow.screen && panel.screen !== barWindow.screen) {
            panel.screen = barWindow.screen;
        }

        const window = root.Window.window;
        if (!window) {
            settingsLoader.active = false;
            return;
        }

        const pos = root.mapToItem(null, 0, 0);
        const barScreen = barWindow && barWindow.screen ? barWindow.screen : null;
        const screenWidth = barScreen ? barScreen.width : window.width;
        const barPosition = root.bar && root.bar.position ? String(root.bar.position) : "top";
        const barSize = root.bar && root.bar.barSize ? Number(root.bar.barSize) : 0;
        let panelX;

        if (barPosition === "left") {
            panelX = barSize + 8;
        } else if (barPosition === "right") {
            panelX = screenWidth - panel.panelWidth - barSize - 8;
        } else {
            panelX = pos.x + (root.width / 2) - (panel.panelWidth / 2);
        }

        panel.panelX = Math.max(8, Math.min(panelX, screenWidth - panel.panelWidth - 8));
        panel.panelOffsetX = 0;
        panel.panelOffsetY = 0;

        if (root.bar && typeof root.bar.requestPopout === "function") {
            root.bar.requestPopout(root);
        }

        panel.panelOpen = true;

        // Context checks can wait for the first frame: the panel is already
        // on screen, and neither script is needed to paint it.
        Qt.callLater(function () {
            Yassm.SystemMetrics.ensureDeps();
        });

        if (root.pendingSettingsNotice !== "") {
            const notice = root.pendingSettingsNotice;
            root.pendingSettingsNotice = "";
            Qt.callLater(function () {
                if (settingsLoader.item === panel) {
                    panel.notify(notice);
                }
            });
        }
        // qmllint enable missing-property
    }

    function close() {
        const panel = settingsLoader.item;

        if (!panel || !panel.panelOpen) {
            return;
        }

        panel.panelOpen = false;

        if (root.bar && typeof root.bar.releasePopout === "function") {
            root.bar.releasePopout(root);
        }

        // Keep the hidden panel loaded: reopening only shows the already
        // built card instead of recompiling the whole panel on every open.
        // A plugin edit reloads the bar widget itself, and reset/import go
        // through reloadSettingsPanel(), which forces a fresh panel.
    }

    function closeForPopoutSwitch() {
        root.close();
    }

    function togglePanel() {
        if (root.paletteMissing) {
            return;
        }

        if (root.opened) {
            root.close();
        } else {
            root.open();
        }
    }

    implicitWidth: root.barVertical ? Math.ceil(barBox.implicitWidth) : (emptyLabel.visible ? Math.ceil(emptyLabel.implicitWidth) : Math.ceil(barBox.implicitWidth))
    implicitHeight: root.barVertical ? Math.ceil(barBox.implicitHeight) : button.implicitHeight

    Process {
        id: toolCheck

        command: ["bash", "-c", "for tool in btop htop ping psim; do if command -v \"$tool\" >/dev/null 2>&1; then printf '%s\\n' \"$tool\"; fi; done"]

        stdout: StdioCollector {
            id: toolCheckOutput
            waitForEnd: true
            onStreamFinished: {
                const found = String(toolCheckOutput.text || "").split("\n");
                root.hasBtop = found.indexOf("btop") >= 0;
                root.hasHtop = found.indexOf("htop") >= 0;
                root.hasPing = found.indexOf("ping") >= 0;
                root.hasPsim = found.indexOf("psim") >= 0;
            }
        }

        onExited: function (exitCode, exitStatus) {
            if (exitCode !== 0) {
                root.hasBtop = false;
                root.hasHtop = false;
                root.hasPing = false;
                root.hasPsim = false;
            }
        }
    }

    Process {
        id: appsListProcess

        command: ["timeout", "5", "bash", root.appListScriptPath]

        stdout: StdioCollector {
            id: appsListOutput
            waitForEnd: true

            onStreamFinished: {
                const lines = appsListOutput.text.split("\n");
                const out = [];

                for (let i = 0; i < lines.length; i++) {
                    const fields = lines[i].split("\t");

                    if (fields.length < 2 || fields[0] === "") {
                        continue;
                    }

                    out.push({
                        value: "app:" + fields[0],
                        label: fields[1]
                    });
                }

                root.clickAppChoices = out;
            }
        }
    }

    Process {
        id: procSnapshotProcess

        command: ["timeout", "5", "bash", root.procSnapshotPath]

        stdout: StdioCollector {
            id: procSnapshotOutput
            waitForEnd: true

            onStreamFinished: {
                root.applyProcSnapshot(procSnapshotOutput.text);

                if (root.memoryProcessWanted()) {
                    root.applyProcessMemory(procSnapshotOutput.text);
                }
            }
        }
    }

    Process {
        id: diskIoProcess

        command: ["timeout", "5", "bash", root.diskIoScriptPath]

        stdout: StdioCollector {
            id: diskIoOutput
            waitForEnd: true

            onStreamFinished: {
                root.applyDiskIo(diskIoOutput.text);
            }
        }
    }

    // Sustained adaptive colours: one shared second timer wakes the waiting
    // colour states and refreshes the segments when their delay expires.
    Timer {
        id: barAdaptiveDelayTimer
        interval: 1000
        repeat: true
        running: root.barAdaptiveDelayActive

        onTriggered: root.tickBarAdaptiveDelays()
    }

    // Sustained conditional display: one shared second timer wakes every
    // waiting rule and refreshes the bar segments when a delay expires.
    Timer {
        id: barConditionalDelayTimer
        interval: 1000
        repeat: true
        running: root.barConditionalDelayActive

        onTriggered: root.tickBarConditionalDelays()
    }

    // First CPU sample only gives a baseline; take a second one quickly so the
    // tooltip does not stay empty for the whole slow interval.
    Timer {
        id: cpuWarmupTimer
        interval: 250
        repeat: false

        onTriggered: root.startCpuSnapshot()
    }

    Timer {
        id: diskWarmupTimer
        interval: 250
        repeat: false

        onTriggered: root.startDiskIo()
    }

    // Keep the process list live while the CPU, RAM or DISK tooltip is open,
    // at the same cadence as the bar value. The LOAD counts alone ride the
    // slow tick: two counters do not need a snapshot every second.
    Timer {
        interval: (root.barLoadCountsOnly ? root.slowInterval : root.refreshInterval) * 1000
        repeat: true
        running: root.hoveredSegment === "cpu"
            || root.hoveredSegment === "memory"
            || (root.hoveredSegment === "load" && (root.loadTopCpu || root.loadTopRam || root.loadOtherTasks))
            || (root.hoveredSegment.indexOf("disk") === 0 && root.extendedFor("disk"))
            || root.desktopExposure.cpu === true
            || root.desktopExposure.memory === true
            || (root.desktopExposure.disk === true && root.desktopExtendedFor("disk"))

        onTriggered: root.refreshProcesses()
    }

    Timer {
        // The desktop LOAD bubble shows its top lists and counts without a
        // hover to wake them: sample them at the bar cadence (the slow one for
        // the counts alone), but only while the bubble is exposed. A window
        // that covers the stack, another workspace, a locked session or a dark
        // output stops the readers; the stack only pulls once a minute then,
        // and nobody can read the rows anyway.
        interval: (root.desktopLoadCountsOnly ? root.slowInterval : root.refreshInterval) * 1000
        repeat: true
        triggeredOnStart: true
        running: (root.desktopLoadTopCpu || root.desktopLoadTopRam || root.desktopLoadOtherTasks)
            && (root.desktopModules || []).indexOf("load") >= 0
            && root.desktopExposure.load === true

        onTriggered: {
            if (root.desktopLoadTopCpu || root.desktopLoadOtherTasks) {
                root.startCpuSnapshot();
            }

            if (root.desktopLoadTopRam) {
                root.startCpuSnapshot();
            }
        }
    }

    // Last-resort watchdog: a bar park/move may not deliver onExited, and a
    // segment can disappear while the tooltip is open.
    Timer {
        interval: 250
        repeat: true
        running: root.hoveredSegment !== ""

        onTriggered: {
            const barHidden = root.bar && root.bar.barHidden === true;

            if (!root.visible || barHidden || !root.segmentVisible(root.hoveredSegment)) {
                root.tooltipPinned = false;
                root.clearTooltip();
                return;
            }

            if (!tooltipTracker.containsMouse) {
                root.hideSegmentTooltip();
            }
        }
    }

    // One role table per surface, each stored in shell.json: tuning the bar
    // widgets never moves the bar tooltip, and the reverse.
    readonly property var themeRoles: setting("themeRoles", {})
    readonly property var tooltipThemeRoles: setting("tooltipThemeRoles", {})
    readonly property var desktopThemeRoles: setting("desktopThemeRoles", {})

    Binding {
        target: Yassm.Roles
        property: "overrides"
        value: root.themeRoles
        restoreMode: Binding.RestoreNone
    }

    Binding {
        target: Yassm.Roles
        property: "tooltipOverrides"
        value: root.tooltipThemeRoles
        restoreMode: Binding.RestoreNone
    }

    Binding {
        target: Yassm.Roles
        property: "desktopOverrides"
        value: root.desktopThemeRoles
        restoreMode: Binding.RestoreNone
    }

    Binding {
        target: Yassm.SystemMetrics
        property: "fastIntervalMs"
        value: root.refreshInterval * 1000
        restoreMode: Binding.RestoreNone
    }

    Binding {
        target: Yassm.SystemMetrics
        property: "slowIntervalMs"
        value: root.slowInterval * 1000
        restoreMode: Binding.RestoreNone
    }

    Binding {
        target: Yassm.SystemMetrics
        property: "historySeconds"
        value: root.historyWindow * 60
        restoreMode: Binding.RestoreNone
    }

    Binding {
        target: Yassm.SystemMetrics
        property: "processLimit"
        value: root.processStoreLimit
        restoreMode: Binding.RestoreNone
    }

    // Short dwell before a pinned tooltip follows the bar pointer to another
    // module: crossing modules quickly on the way to the popup must not switch.
    Timer {
        id: pinnedHoverTimer

        interval: 180
        repeat: false

        onTriggered: {
            root.pinnedHoverKey = "";

            if (!root.tooltipPinned || root.tooltipPaused || !tooltipTracker.containsMouse) {
                return;
            }

            const hit = root.segmentHitAt(tooltipTracker.mouseX, tooltipTracker.mouseY);

            if (!hit || hit.key === root.hoveredSegment) {
                return;
            }

            root.applyTooltipHit(hit);
        }
    }

    // Double-click mode delays the single-click action by one double-click
    // window; a second press opens the settings instead.
    // Clears the double-click window of the Settings gear without delaying
    // the single click, which has already opened Settings.
    Timer {
        id: settingsDesktopClickTimer

        interval: 400
        repeat: false

        onTriggered: {
            root.settingsDesktopClickPending = false;
            root.settingsDesktopClickAt = 0;
        }
    }

    Timer {
        id: settingsClickTimer

        interval: 400
        repeat: false

        onTriggered: {
            const key = root.pendingClickKey;

            root.pendingClickKey = "";

            if (key !== "") {
                root.activateSegment(key);
            }
        }
    }

    WidgetButton {
        id: button

        anchors.fill: parent
        bar: root.bar
        text: "YASSM"
        labelVisible: false
        tooltipText: ""

        // The bar dispatches clicks to WidgetButton itself (its slot owns the
        // press), so the segment under the cursor is taken from the hover
        // tracker rather than from a MouseArea of ours.
        onPressed: function (buttonCode) {
            root.handlePress(buttonCode);
        }

        // The bar's own MouseArea sends the second click of a double-click to
        // onDoubleClicked, not to onClicked. This overlay is the click owner:
        // it accepts presses, forwards single clicks to handlePress() and
        // catches the double-click itself. Its 50 ms debounce keeps the bar's
        // parallel dispatch from running the action twice. Hover stays on the
        // widget's own MouseArea (hoverEnabled is off here).
        MouseArea {
            id: clickOverlay

            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            hoverEnabled: false

            onClicked: function (mouse) {
                root.handlePress(mouse.button);
            }

            onDoubleClicked: function (mouse) {
                if (mouse.button !== Qt.LeftButton) {
                    return;
                }

                if (root.settingsDoubleClickDesktopWidgets && root.settingsDesktopClickPending) {
                    root.settingsDesktopClickPending = false;
                    root.settingsDesktopClickAt = 0;
                    settingsDesktopClickTimer.stop();

                    if (root.opened) {
                        root.close();
                    }

                    root.lastPressHandledAt = Date.now();
                    root.showDesktopWidgets();
                    mouse.accepted = true;
                    return;
                }

                if (root.settingsButton === "double") {
                    settingsClickTimer.stop();
                    root.pendingClickKey = "";
                    root.lastPressHandledAt = Date.now();

                    if (!root.opened) {
                        root.togglePanel();
                    }

                    mouse.accepted = true;
                    return;
                }

                if (root.pinButton === "double") {
                    const handled = Date.now() - root.lastPressHandledAt <= 50;

                    settingsClickTimer.stop();
                    root.pendingClickKey = "";

                    if (!handled) {
                        root.togglePin();
                    }

                    root.lastPressHandledAt = Date.now();
                    mouse.accepted = true;
                }
            }
        }

        TextMetrics {
            id: separatorMetrics

            font.family: button.fontFamily
            font.pixelSize: button.fontSize
            text: " ".repeat(root.moduleSpacing)
        }

        TextMetrics {
            id: cellMetrics

            font.family: button.fontFamily
            font.pixelSize: button.fontSize
            text: " "
        }

        Item {
            id: barBox

            anchors.centerIn: parent
            // Cell-based padding in front of the first segment and/or behind
            // the last one, on the bar's own axis.
            readonly property real leading: root.spaceBeforeFirst > 0
                ? Math.max(2, root.spaceBeforeFirst * cellMetrics.advanceWidth) : 0
            readonly property real trailing: root.spaceAfterLast > 0
                ? Math.max(2, root.spaceAfterLast * cellMetrics.advanceWidth) : 0
            implicitWidth: labelRow.width + (root.barVertical ? 0 : leading + trailing)
            implicitHeight: labelRow.height + (root.barVertical ? leading + trailing : 0)
            width: implicitWidth
            height: implicitHeight

        Grid {
            id: labelRow

            x: root.barVertical ? 0 : barBox.leading
            y: root.barVertical ? barBox.leading : 0
            // Horizontal bar: one row. Vertical bar: one column of icons.
            columns: root.barVertical ? 1 : Math.max(1, root.segmentOrder.length)
            flow: Grid.LeftToRight
            spacing: root.barVertical ? Style.space(2) : root.moduleGap
            onWidthChanged: root.recenterTooltip()

            Repeater {
                model: root.segmentOrder

                Rectangle {
                    id: segmentBox

                    required property string modelData

                    readonly property string metricKey: modelData
                    readonly property string styleModule: root.segmentModuleKey(metricKey)
                    readonly property string labelText: root.segmentLabel(metricKey).toUpperCase()
                    readonly property string valueText: root.segmentValue(metricKey)
                    readonly property bool iconShown: root.barIconFor(styleModule) && root.segmentIcon(metricKey) !== ""
                    readonly property bool labelShown: root.barTextFor(styleModule) && labelText !== "" && !root.barVertical
                    readonly property bool valueShown: root.barValueFor(styleModule) && valueText !== "" && !root.barVertical
                    readonly property bool boxed: root.segmentBoxVisible(metricKey)
                    // Keep the boxed vertical padding when only the frame is
                    // hidden so the glyph stays on the same baseline, but drop
                    // the horizontal box padding: without a box it only adds
                    // empty space between the glyph and its neighbours.
                    readonly property int paddingX: boxed ? ((metricKey === "alerts" || metricKey === "settings") ? Style.space(8) : Style.space(4)) : 0
                    // Keep the boxed baseline padding even without the frame so
                    // hiding Box never lifts the glyph/value above its neighbours.
                    readonly property int paddingY: Style.space(2)

                    visible: root.segmentVisible(metricKey)
                    implicitWidth: segmentContent.implicitWidth + paddingX * 2
                    implicitHeight: segmentContent.implicitHeight + paddingY * 2
                    radius: boxed ? Style.space(root.boxRadius) : 0
                    color: boxed ? root.barRoleColor("box") : "transparent"
                    border.width: boxed ? root.boxBorderWidth : 0
                    border.color: boxed ? root.barBorderColor(metricKey) : "transparent"

                    Row {
                        id: segmentContent

                        anchors.centerIn: parent
                        spacing: 0

                        Text {
                            text: root.segmentIcon(segmentBox.metricKey)
                            color: root.segmentIconColor(segmentBox.metricKey)
                            scale: root.segmentIconScale(segmentBox.metricKey)
                            font.family: button.fontFamily
                            font.pixelSize: button.fontSize
                            renderType: Text.NativeRendering
                            visible: segmentBox.iconShown
                        }

                        Item {
                            // Half a cell separates the icon from its module
                            // label (2 px floor); the icon/value gap never
                            // moves it.
                            width: segmentBox.labelShown
                                ? Math.max(2, Math.round(cellMetrics.advanceWidth * 0.5))
                                : Math.max(2, root.iconGap * cellMetrics.advanceWidth)
                            height: 1
                            visible: segmentBox.iconShown && (segmentBox.labelShown || segmentBox.valueShown)
                        }

                        Text {
                            text: segmentBox.labelText
                            color: root.segmentTextColor(segmentBox.metricKey)
                            font.family: button.fontFamily
                            font.pixelSize: button.fontSize
                            renderType: Text.NativeRendering
                            visible: segmentBox.labelShown
                        }

                        Item {
                            width: Math.max(2, root.iconGap * cellMetrics.advanceWidth)
                            height: 1
                            visible: segmentBox.labelShown && segmentBox.valueShown
                        }

                        Text {
                            text: segmentBox.valueText
                            color: root.segmentColor(segmentBox.metricKey)
                            // No usable GPU source: keep the "--%" readable
                            // but dimmed so it reads as unavailable.
                            opacity: segmentBox.metricKey === "gpu" && Yassm.SystemMetrics.gpu === null ? Yassm.Roles.opacity("small") : 1.0
                            font.family: button.fontFamily
                            font.pixelSize: button.fontSize
                            renderType: Text.NativeRendering
                            visible: segmentBox.valueShown
                        }
                    }
                }
            }
        }
        }

        Text {
            id: emptyLabel

            anchors.centerIn: parent
            visible: !root.segmentOrder.some(function (key) {
                return root.segmentVisible(key);
            })
            text: Yassm.I18n.t("bar.empty")
            color: button.foreground
            font.family: button.fontFamily
            font.pixelSize: button.fontSize
            renderType: Text.NativeRendering
        }

        // HoverHandler.point does not update on every cursor move on this
        // Quickshell version. A passive MouseArea does, and NoButton keeps
        // clicks flowing to WidgetButton.
        MouseArea {
            id: tooltipTracker

            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.NoButton
            cursorShape: Qt.PointingHandCursor

            onEntered: Qt.callLater(root.refreshTooltip)
            onMouseXChanged: root.updateTooltip()
            onMouseYChanged: root.updateTooltip()
            onExited: root.hideSegmentTooltip()
        }

        Item {
            id: tooltipAnchor

            // A point along the bar, the full widget across it: the popup
            // placement reads the other dimension to clear the bar.
            width: root.barVertical ? button.width : 1
            height: root.barVertical ? 1 : button.height
            visible: true
        }
    }

    PopupWindow {
        id: widgetTooltip

        // The popup must never show before it has content: an undefined
        // expression here left it mapped as a tiny bubble holding only the pin.
        // The explicit comparisons keep this a bool from the first evaluation.
        visible: {
            if (!root.showTooltips) {
                return false;
            }

            if (root.hoveredSegment !== "" && !root.tooltipEnabledFor(root.hoveredSegment)) {
                return false;
            }

            if (root.hoveredSegment === "" && root.tooltipPinned !== true) {
                return false;
            }

            if (root.segmentVisible(root.hoveredSegment) !== true) {
                return false;
            }

            return root.tooltipContent.title !== "";
        }
        color: "transparent"
        implicitWidth: tooltipBubble.implicitWidth
        implicitHeight: tooltipBubble.implicitHeight
        // Keep the popup surface mapped while the PID modal is open: hiding
        // it destroys the backing Wayland window, which invalidates the
        // focus grab and leaves the returned tooltip non-interactive. The
        // empty mask and hidden bubble make it click-through and invisible.
        mask: Region { item: root.pidDialogOpen ? null : tooltipBubble }
        onVisibleChanged: root.syncTooltipFocusGrab()
        anchor {
            id: widgetTooltipAnchor

            window: root.QsWindow.window
            // qmllint disable incompatible-type
            adjustment: PopupAdjustment.Slide
            edges: Edges.Top | Edges.Left
            gravity: Edges.Bottom | Edges.Right
            // qmllint enable incompatible-type
            rect.width: 1
            rect.height: 1

            onAnchoring: {
                const target = tooltipAnchor;
                const barWindow = root.QsWindow.window;

                if (!barWindow) {
                    return;
                }

                const position = root.bar ? root.bar.position : "top";
                const popupWidth = widgetTooltip.implicitWidth;
                const popupHeight = widgetTooltip.implicitHeight;
                let localX = target.width / 2 - popupWidth / 2;
                let localY = target.height + Style.space(6);

                if (position === "bottom") {
                    localY = -popupHeight - Style.space(6);
                } else if (position === "left") {
                    localX = target.width + Style.space(6);
                    localY = target.height / 2 - popupHeight / 2;
                } else if (position === "right") {
                    localX = -popupWidth - Style.space(6);
                    localY = target.height / 2 - popupHeight / 2;
                }

                const point = barWindow.contentItem.mapFromItem(target, localX, localY);
                // qmllint disable unqualified
                widgetTooltipAnchor.rect.x = Math.round(point.x);
                widgetTooltipAnchor.rect.y = Math.round(point.y);
                // qmllint enable unqualified
            }
        }

        BorderSurface {
            id: tooltipBubble

            // Round up and keep a pixel of slack: a fractional width made the
            // Wayland surface one pixel narrower than the bubble and clipped
            // the right border (visible on the NET tooltip).
            implicitWidth: Math.ceil(tooltipColumn.implicitWidth + Style.space(20)) + 2
            implicitHeight: Math.ceil(tooltipColumn.implicitHeight + Style.space(14)) + 2
            opacity: root.pidDialogOpen ? 0 : 1
            enabled: !root.pidDialogOpen
            color: Yassm.Roles.color("surface", "tooltip")
            borderSpec: {
                const spec = Border.surfaceSpec("tooltip", "border", Commons.Color.tooltip.border, 1);
                const colour = spec.color;

                return {
                    color: Qt.rgba(colour.r, colour.g, colour.b, colour.a * Yassm.Roles.opacity("border", "tooltip")),
                    widths: spec.widths,
                    gradient: spec.gradient
                };
            }
            radius: Style.cornerRadius

            // Pause toggle, centred on the title row: the button only exists
            // while the tooltip is pinned. Pausing keeps the content frozen.
            Text {
                id: pauseIcon

                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.topMargin: Style.space(4)
                text: root.tooltipPaused ? String.fromCodePoint(0xF040A) : String.fromCodePoint(0xF03E4)
                visible: root.tooltipPinned && root.tooltipContent.title !== ""
                color: root.tooltipPaused ? Commons.Color.accent : Qt.darker(Commons.Color.tooltip.text, 1.7)
                font.family: button.fontFamily
                font.pixelSize: Style.font.title
                z: 2

                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -Style.space(6)
                    acceptedButtons: Qt.LeftButton
                    preventStealing: true
                    cursorShape: Qt.PointingHandCursor
                    // Fire on press: the live tooltip can resize between
                    // press and release, moving this icon away from the
                    // pointer and swallowing a clicked() signal.
                    onPressed: root.toggleTooltipPause()
                }
            }

            // Pin toggle, top right: a dimmed pin while the tooltip follows
            // the pointer, the accent one while it stays.
            Text {
                id: pinIcon

                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: Style.space(4)
                text: String.fromCodePoint(0xF0403)
                visible: root.tooltipContent.title !== ""
                color: root.tooltipPinned ? Commons.Color.accent : Qt.darker(Commons.Color.tooltip.text, 1.7)
                font.family: button.fontFamily
                font.pixelSize: Style.font.title
                z: 2

                // A comfortable target: the glyph is small, the bubble's
                // padding gives room for a larger hit area.
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -Style.space(6)
                    acceptedButtons: Qt.LeftButton
                    preventStealing: true
                    cursorShape: Qt.PointingHandCursor
                    // Fire on press: a live update can resize the bubble
                    // between press and release and move the pin icon.
                    onPressed: root.togglePin()
                }
            }

            TooltipView {
                id: tooltipColumn

                anchors.centerIn: parent
                title: root.tooltipContent.title
                lines: root.tooltipContent.lines
                widthChars: root.tooltipContent.widthChars || 0
                accentFigures: root.accentFigures
                fontFamily: button.fontFamily
                alignTitleLeft: root.tooltipTitleValue
                titleValue: root.tooltipTitleValue ? (root.tooltipPaused ? root.tooltipFrozenTitleValue : root.titleValueFor(root.hoveredSegment)) : ""
                titleValueMargin: root.tooltipTitleValue ? Style.space(10) : 0
                titleIcon: root.tooltipTitleIcon ? (root.tooltipPaused ? root.tooltipFrozenTitleIcon : root.titleIconFor(root.hoveredSegment)) : ""
                pidClickEnabled: root.tooltipPaused && root.tooltipPinned
                mountClickEnabled: root.tooltipPaused && root.tooltipPinned
                linkClickEnabled: root.tooltipPaused && root.tooltipPinned
                onPidClicked: function (pid) {
                    root.openPidDialog(pid);
                }
                onMountClicked: function (mount) {
                    root.openMount(mount);
                }
                onLinkClicked: function (link) {
                    root.openWanLink(link);
                }
            }
        }
    }

    // A pinned tooltip is interactive: HyprlandFocusGrab whitelists the popup
    // and the bar so its pause/pin/PID controls receive pointer input while
    // the pointer leaves the bar. Drive active explicitly because Hyprland
    // clears the grab internally on teardown, which breaks a QML binding.
    function syncTooltipFocusGrab() {
        if (!tooltipFocusGrab) {
            return;
        }

        const want = root.tooltipPinned && widgetTooltip.visible
            && !root.pidDialogOpen && !root.tooltipGrabReleased;

        if (tooltipFocusGrab.active !== want) {
            tooltipFocusGrab.active = want;
        }
    }

    HyprlandFocusGrab {
        id: tooltipFocusGrab

        active: false
        windows: root.QsWindow.window ? [widgetTooltip, root.QsWindow.window] : [widgetTooltip]

        onCleared: {
            if (!root.tooltipPinned || root.pidDialogOpen) {
                return;
            }

            // Clicking another window releases Hyprland's input grab so the click and
            // keyboard go there; the pinned tooltip stays mapped and visible. Leave
            // the grab released until the user pins again.
            root.tooltipGrabReleased = true;
        }
    }

    // The desktop widget only exists while it is enabled and on the screen
    // chosen in Settings; a disabled plugin keeps no extra surface.
    // One surface per non-empty corner on this bar's screen. Each surface
    // stacks its modules in the chosen direction, so several widgets share a
    // corner without overlapping.
    Variants {
        id: desktopStacks

        model: root.desktopStacksHere

        DesktopWindow {
            required property var modelData

            host: root
            modules: modelData.modules
            corner: modelData.corner
            screenName: root.desktopScreenTarget
            inset: root.desktopInset
            gap: root.desktopGap
            direction: root.desktopDirection
            workspaceFilter: root.desktopWorkspaces
        }
    }

    // Load the hidden settings panel with the widget so the first click only
    // has to show an already built card; no timer delays it and the panel
    // stays loaded for every reopen.
    LazyLoader {
        id: settingsLoader

        active: !root.paletteMissing
        source: Qt.resolvedUrl("SettingsPanel.qml").toString()
        onItemChanged: root.prepareSettingsPanel()
    }

    LazyLoader {
        id: pidDialogLoader

        active: false
        source: Qt.resolvedUrl("PidConfirmDialog.qml").toString()
    }

    Timer {
        id: pidDialogOpenTimer

        interval: 20
        repeat: true
        running: false

        onTriggered: {
            if (!root.pidDialogOpen) {
                stop();
                return;
            }

            if (pidDialogLoader.item) {
                stop();
                root.presentPidDialog();
            }
        }
    }

    // The graph histories survive a shell restart: a timer stores them, and
    // the file is read back at startup (restoreHistories shifts the samples by
    // the time the shell was down, and ignores a file from another boot).
    // The read goes through load-history.sh: it refuses a link, a special file
    // or an oversized payload before anything reaches the QML parser, which a
    // FileView cannot promise when the path was planted beforehand.
    Process {
        id: historyLoad

        command: ["timeout", "5", "bash", root.historyLoadScriptPath, root.primaryBar ? root.stateDir + "/history.json" : ""]
        running: root.primaryBar && root.hasHistoryScope

        stdout: StdioCollector {
            id: historyLoadOutput
            waitForEnd: true
            onStreamFinished: {
                try {
                    const data = JSON.parse(historyLoadOutput.text);

                    Yassm.SystemMetrics.restoreHistories(data);
                } catch (error) {
                    // A missing, refused, truncated or outdated file is simply
                    // ignored.
                }
            }
        }
    }

    // A clicked mountpoint is probed with `test -x` before xdg-open: entering
    // a directory needs search permission, and a refusal is reported instead
    // of launching the file manager on a path it cannot open.
    Process {
        id: mountAccessProcess

        property string targetPath: ""

        command: ["timeout", "2", "test", "-x", "/"]

        onExited: function (exitCode) {
            const value = mountAccessProcess.targetPath;

            mountAccessProcess.targetPath = "";

            if (value === "") {
                return;
            }

            if (exitCode === 0) {
                Quickshell.execDetached(["xdg-open", value]);
                return;
            }

            Quickshell.execDetached([
                "omarchy-notification-send", "-u", "normal", "--app-name", "YASSM", "YASSM",
                Yassm.I18n.tf("disk.mount_denied", [value])
            ]);
        }
    }

    // A click on a PID in a frozen tooltip reads its owner, command line and
    // start time in one process, then opens the confirmation dialog. The
    // start time identifies the exact process instance, so a reused PID
    // cannot be signalled later.
    Process {
        id: pidInspectProcess

        property string targetPid: ""

        command: ["timeout", "2", "/usr/bin/python3", "-I", "", "inspect", "0"]
        stdout: StdioCollector {
            id: pidInspectOutput
            waitForEnd: true
            onStreamFinished: root.applyPidInspect(pidInspectProcess.targetPid, pidInspectOutput.text)
        }
    }

    Process {
        id: pidGroupInspectProcess

        property string targetAction: ""

        command: ["timeout", "5", "/usr/bin/python3", "-I", "", "inspect-group", "1"]
        stdout: StdioCollector {
            id: pidGroupInspectOutput
            waitForEnd: true
            onStreamFinished: root.applyPidGroupInspect(pidGroupInspectProcess.targetAction, pidGroupInspectOutput.text)
        }
    }

    Process {
        id: pidSignalProcess

        property string targetPid: ""
        property string signalName: ""

        command: ["timeout", "5", "/usr/bin/python3", "-I", "", "signal", "0", "0", "TERM"]
        stderr: StdioCollector {
            id: pidSignalStderr
            waitForEnd: true
        }

        onExited: function (exitCode) {
            if (exitCode === 0) {
                root.closePidDialog();
                return;
            }

            if (exitCode === 2) {
                root.setPidDialogError(Yassm.I18n.t("pid_dialog.gone"));
                return;
            }

            // The helper's stderr is English diagnostics: keep it in the log
            // and show the localized failure in the dialog.
            const detail = String(pidSignalStderr.text || "").trim();

            if (detail !== "") {
                console.warn("yassm: pid signal failed:", detail);
            }

            root.setPidDialogError(Yassm.I18n.t("pid_dialog.failed"));
        }
    }

    Timer {
        // The recorder keeps the metric samplers alive even when the bar and
        // desktop show nothing, and only the primary bar writes the files.
        interval: root.refreshInterval * 1000
        running: root.primaryBar && root.recordingEnabled
        repeat: true

        onTriggered: {
            if (!root.recordingEnabled) {
                return;
            }

            const lines = root.recordingSampleLines.slice();

            lines.push(root.recordingSampleLine());

            if (lines.length > 4096) {
                lines.splice(0, lines.length - 4096);
            }

            root.recordingSampleLines = lines;
        }
    }

    Timer {
        interval: 30000
        running: root.primaryBar && root.recordingEnabled
        repeat: true
        triggeredOnStart: true

        onTriggered: {
            if (!root.recordingEnabled) {
                return;
            }

            root.recordingCpuReady = false;
            root.recordingRamReady = false;
            root.recordingProcWindow = 0;

            // One snapshot run feeds both recorder process tables.
            if (!recordingProcProcess.running) {
                recordingProcProcess.running = true;
            }
        }
    }

    Timer {
        interval: 30000
        running: root.primaryBar && root.recordingEnabled
        repeat: true

        onTriggered: root.flushRecorder()
    }

    Process {
        id: recordingProcProcess

        command: ["timeout", "5", "bash", root.procSnapshotPath]
        stdout: StdioCollector {
            id: recordingProcOutput
            waitForEnd: true
            onStreamFinished: {
                root.applyRecordingProcSnapshot(recordingProcOutput.text);
                root.applyRecordingRamSnapshot(recordingProcOutput.text);
            }
        }
        onExited: function (exitCode, exitStatus) {
            if (exitCode !== 0 && !root.recordingCpuReady) {
                root.applyRecordingProcSnapshot("");
            }

            if (exitCode !== 0 && !root.recordingRamReady) {
                root.applyRecordingRamSnapshot("");
            }
        }
    }

    Process {
        id: recordingSampleWrite

        property string payload: ""

        command: ["timeout", "5", "bash", root.recordScriptPath, "samples", root.recordingSession, root.recordingSampleHeader, String(root.recordingMaxMb * 1024 * 1024), String(root.recordingDays)]
        stdinEnabled: true
        running: false

        onStarted: {
            if (recordingSampleWrite.payload !== "") {
                recordingSampleWrite.write(recordingSampleWrite.payload);
                recordingSampleWrite.payload = "";
            }

            recordingSampleWrite.stdinEnabled = false;
        }
        onExited: function (exitCode, exitStatus) {
            recordingSampleWrite.stdinEnabled = true;

            if (exitCode !== 0 && exitCode !== 124) {
                console.warn("yassm: recorder samples exited with", exitCode);
            }
        }
    }

    Process {
        id: recordingProcessWrite

        property string payload: ""

        command: ["timeout", "5", "bash", root.recordScriptPath, "processes", root.recordingSession, root.recordingProcessHeader, String(root.recordingMaxMb * 1024 * 1024), String(root.recordingDays)]
        stdinEnabled: true
        running: false

        onStarted: {
            if (recordingProcessWrite.payload !== "") {
                recordingProcessWrite.write(recordingProcessWrite.payload);
                recordingProcessWrite.payload = "";
            }

            recordingProcessWrite.stdinEnabled = false;
        }
        onExited: function (exitCode, exitStatus) {
            recordingProcessWrite.stdinEnabled = true;

            if (exitCode !== 0 && exitCode !== 124) {
                console.warn("yassm: recorder processes exited with", exitCode);
            }
        }
    }

    Process {
        id: recorderDirProcess

        command: ["timeout", "2", "bash", "-c", "umask 077; mkdir -p -- \"$1\" && chmod 700 -- \"$1\"", "bash", root.recorderDirPath]

        onExited: function (exitCode, exitStatus) {
            if (exitCode === 0) {
                Quickshell.execDetached(["xdg-open", root.recorderDirPath]);
            }
        }
    }

    // The snapshot goes through stdin: ~32 KB of JSON every fifteen seconds.
    // A save still running skips the tick — the next one writes a fresh
    // snapshot anyway.
    Process {
        id: historySave

        property string payload: ""

        command: ["timeout", "5", "bash", root.historyScriptPath]
        stdinEnabled: true
        running: false

        onStarted: {
            if (historySave.payload !== "") {
                historySave.write(historySave.payload);
                historySave.payload = "";
            }

            historySave.stdinEnabled = false;
        }
        onExited: historySave.stdinEnabled = true
    }

    Timer {
        interval: 15000
        running: root.primaryBar && root.hasHistoryScope
        repeat: true

        onTriggered: {
            if (historySave.running) {
                return;
            }

            const snapshot = Yassm.SystemMetrics.historySnapshot();

            // No graph surface uses any series: keep the last written file
            // rather than replacing it with an empty snapshot.
            if (Object.keys(snapshot.series).length === 0 && snapshot.gpu === undefined) {
                return;
            }

            historySave.payload = JSON.stringify(snapshot);
            historySave.running = true;
        }
    }

    // One line per alert with what it is about, and at most one line per kind
    // every ten minutes. The timestamp lives in the SystemMetrics singleton
    // so multi-monitor bars cannot log the same alert twice.
    // The log line has to stay readable: the count is singular when there is
    // one, and the oldest zombies are named (the list is already sorted by
    // age), capped at three so one leak cannot fill the line.
    function zombieMessage(zombies) {
        const count = zombies.length;

        if (count === 0) {
            return "";
        }

        const label = count === 1 ? "1 zombie" : String(count) + " zombies";
        const names = [];

        for (let i = 0; i < zombies.length && names.length < 3; i++) {
            const name = String(zombies[i].name || "").trim();

            if (name !== "") {
                names.push(name);
            }
        }

        if (names.length === 0) {
            return label;
        }

        const extra = count - names.length;

        return label + ": " + names.join(", ") + (extra > 0 ? " +" + String(extra) : "");
    }

    function alertMessage(metrics) {
        const units = metrics.failedSystemUnits.length + metrics.failedUserUnits.length;
        const first = (metrics.failedSystemUnits[0] || metrics.failedUserUnits[0] || "").toString();
        const others = units > 1 ? " +" + String(units - 1) : "";

        return {
            service: first !== "" ? first + others : String(units) + " failed",
            zombie: root.zombieMessage(metrics.zombieAlerts || []),
            disk: "disk " + String(Math.round(metrics.diskPercent)) + "%",
            memory: "memory " + String(Math.round(metrics.memoryPercent)) + "%",
            battery: "battery health " + String(Math.round(metrics.batteryHealth)) + "%",
            cpu: "cpu " + String(Math.round(Yassm.SystemMetrics.accountCpuPercent(metrics.cpuPercent, root.globalCpuAccounting))) + "%",
            load: "load " + String(Math.round(metrics.loadPercent)) + "%"
        };
    }

    Timer {
        interval: 5000
        running: root.collects("alerts")
        repeat: true

        onTriggered: {
            const metrics = Yassm.SystemMetrics;
            const now = Date.now();
            const messages = root.alertMessage(metrics);
            const flags = {
                service: metrics.hasSystemFailure,
                zombie: metrics.hasZombies,
                disk: metrics.diskAlert,
                memory: metrics.memoryAlert,
                battery: metrics.batteryHealthAlert,
                cpu: metrics.cpuAlert,
                load: metrics.loadAlert
            };
            const logged = metrics.alertLoggedAt;

            for (const key in flags) {
                if (flags[key] !== true) {
                    continue;
                }

                if (now - (logged[key] || 0) < 600000) {
                    continue;
                }

                logged[key] = now;
                Quickshell.execDetached(["timeout", "5", "bash", root.alertsLogScriptPath, key, messages[key] || key]);
            }

            // The singleton object is shared; the keys are already updated.
        }
    }

    function focusedScreenName() {
        return Hyprland.focusedMonitor ? String(Hyprland.focusedMonitor.name) : "";
    }

    function openOnFocusedScreen() {
        const focused = root.focusedScreenName();

        if (focused === "" || root.barScreenName === focused) {
            root.open();
        }
    }

    function toggleOnFocusedScreen() {
        const focused = root.focusedScreenName();

        if (focused === "" || root.barScreenName === focused) {
            root.togglePanel();
        }
    }

    IpcHandler {
        target: root.moduleName

        function open(): void {
            root.broadcast("openOnFocusedScreen");
        }
        function close(): void {
            root.broadcast("close");
        }
        function toggle(): void {
            root.broadcast("toggleOnFocusedScreen");
        }
        function show(): void {
            root.broadcast("openOnFocusedScreen");
        }
        function hide(): void {
            root.broadcast("close");
        }
    }

    Component.onCompleted: {
        root.applyAlertSettings();
        Yassm.SystemMetrics.setHistoryModules(root.historyScope);
        root.syncDesktopStacks();
        root.syncMetricsSubscriptions();
        root.prepareSettingsPanel();

        if (root.recordingEnabled && root.primaryBar) {
            root.startRecordingSession();
        }

        toolCheck.running = true;
    }
    Component.onDestruction: {
        if (settingsLoader.item) {
            settingsLoader.item.panelOpen = false;
        }

        settingsLoader.active = false;

        if (root.bar && typeof root.bar.releasePopout === "function") {
            root.bar.releasePopout(root);
        }

        root.releaseMetricsSubscriptions();
    }
    onRecordingEnabledChanged: {
        if (root.recordingEnabled && root.primaryBar) {
            root.startRecordingSession();
        } else if (!root.recordingEnabled) {
            root.flushRecorder();
        }

        root.syncMetricsSubscriptions();
    }
    onRecordingModulesChanged: root.syncMetricsSubscriptions()
    onTooltipPinnedChanged: root.syncTooltipFocusGrab()
    onPidDialogOpenChanged: root.syncTooltipFocusGrab()
    onShowGpuChanged: root.syncMetricsSubscriptions()
    onShowCpuChanged: root.syncMetricsSubscriptions()
    onShowMemoryChanged: root.syncMetricsSubscriptions()
    onShowSwapChanged: root.syncMetricsSubscriptions()
    onShowLoadChanged: root.syncMetricsSubscriptions()
    onShowNetChanged: root.syncMetricsSubscriptions()
    onHistoryScopeChanged: Yassm.SystemMetrics.setHistoryModules(root.historyScope)
    onWanLookupChanged: root.syncMetricsSubscriptions()
    onExternalPingChanged: root.syncMetricsSubscriptions()
    onExtendedModulesChanged: root.syncMetricsSubscriptions()
    onDesktopExtendedModulesChanged: root.syncMetricsSubscriptions()
    onShowTempChanged: root.syncMetricsSubscriptions()
    onShowDiskChanged: root.syncMetricsSubscriptions()
    onShowAlertsChanged: root.syncMetricsSubscriptions()
    onShowUptimeChanged: root.syncMetricsSubscriptions()
    onShowExtendedChanged: root.syncMetricsSubscriptions()
    onDataModulesChanged: {
        root.syncMetricsSubscriptions();
        root.syncDesktopStacks();
    }
    onHasPingChanged: root.syncMetricsSubscriptions()
    onDesktopOrderChanged: root.syncDesktopStacks()
    onDesktopModulesChanged: root.syncDesktopStacks()
    onPaletteMissingChanged: root.syncDesktopStacks()
    onBarScreenNameChanged: root.syncDesktopStacks()
    onDesktopScreenTargetChanged: root.syncDesktopStacks()
    onDesktopActiveChanged: root.syncDesktopStacks()
    onDesktopWidgetsVisibleChanged: root.syncDesktopStacks()
    onDesktopExtendedChanged: {
        root.syncMetricsSubscriptions();

        if ((root.desktopModules || []).indexOf("net") >= 0) {
            Yassm.SystemMetrics.reloadNetworkRoute();
            Yassm.SystemMetrics.refreshNetworkDetails(root.wanLookup);
        }
    }
    Connections {
        target: Yassm.SystemMetrics

        function onNetworkInterfaceChanged() {
            // A tooltip left open across a link change must fetch the new
            // LAN/WAN addresses instead of keeping the previous link's.
            if (root.hoveredSegment.indexOf("net") === 0 || root.desktopModules.indexOf("net") >= 0) {
                Yassm.SystemMetrics.refreshNetworkDetails(root.wanLookup);
            }
        }

        function onNetworkDetailsInvalidated() {
            if (root.hoveredSegment.indexOf("net") === 0 || root.desktopModules.indexOf("net") >= 0) {
                Yassm.SystemMetrics.refreshNetworkDetails(root.wanLookup);
            }
        }
    }

    onHoveredSegmentChanged: {
        // Opening the packages bubble is when its numbers are actually read:
        // take a fresh upgrade picture instead of an hour-old one. The check
        // throttles itself, so passing over the segment cannot hammer mirrors.
        if (root.hoveredSegment === "packages") {
            Yassm.SystemMetrics.refreshUpdates(60000);
        }

        root.syncMetricsSubscriptions();
    }
}
