pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib" as Yassm

BarWidget {
    id: root

    moduleName: "io.github.jotenakis2.yassm"

    readonly property string detectScriptPath: decodeURIComponent(Qt.resolvedUrl("detect-gpu.sh").toString().replace("file://", ""))
    readonly property string procSnapshotPath: decodeURIComponent(Qt.resolvedUrl("proc-snapshot.sh").toString().replace("file://", ""))
    readonly property string diskIoScriptPath: decodeURIComponent(Qt.resolvedUrl("disk-io.sh").toString().replace("file://", ""))
    readonly property string alertsViewScriptPath: decodeURIComponent(Qt.resolvedUrl("alerts-view.sh").toString().replace("file://", ""))
    readonly property string sensorsOpenScriptPath: decodeURIComponent(Qt.resolvedUrl("sensors-open.sh").toString().replace("file://", ""))
    readonly property string commandOpenScriptPath: decodeURIComponent(Qt.resolvedUrl("command-open.sh").toString().replace("file://", ""))
    readonly property string appLauncherScriptPath: decodeURIComponent(Qt.resolvedUrl("launch-app.sh").toString().replace("file://", ""))
    readonly property string appListScriptPath: decodeURIComponent(Qt.resolvedUrl("list-apps.sh").toString().replace("file://", ""))
    readonly property string historyScriptPath: decodeURIComponent(Qt.resolvedUrl("save-history.sh").toString().replace("file://", ""))
    readonly property string alertsLogScriptPath: decodeURIComponent(Qt.resolvedUrl("alerts-log.sh").toString().replace("file://", ""))
    readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || (Quickshell.env("HOME") + "/.local/state")) + "/yassm"
    // Filled on demand for the click picker in Settings.
    property var clickAppChoices: []

    function loadClickApps() {
        if (!appsListProcess.running) {
            appsListProcess.running = true;
        }
    }

    // Linux USER_HZ is 100 on the supported architectures.
    readonly property int clkTck: 100

    property var gpu: null
    property var gpuHistory: []

    function noteGpuSample(value) {
        const entry = Number(value);

        if (!Number.isFinite(entry)) {
            return;
        }

        const history = root.gpuHistory.slice();

        history.push(Math.max(0, Math.min(100, entry)));

        // Five minutes at the GPU sampling rate, like the other graphs.
        while (history.length > root.gpuHistoryLength) {
            history.shift();
        }

        root.gpuHistory = history;
    }

    property var cpuSnapshot: null
    property real cpuSnapshotTime: 0

    property string hoveredSegment: ""

    // Desktop widget: a module's tooltip kept on the wallpaper, below the
    // windows. Off by default, chosen in Settings → Modules.
    readonly property bool desktopActive: root.setting("desktopWidget", false) === true
    readonly property string desktopModule: String(root.setting("desktopModule", "cpu") || "cpu")
    readonly property string desktopCorner: String(root.setting("desktopCorner", "top-right") || "top-right")
    readonly property string desktopScreenSetting: String(root.setting("desktopScreen", "") || "")
    readonly property int desktopOpacity: Math.max(0, Math.min(100, Math.round(Number(root.setting("desktopOpacity", 100)))))
    readonly property int desktopInset: Math.max(0, Math.min(64, Math.round(Number(root.setting("desktopInset", 16)))))
    readonly property string desktopScreenTarget: {
        if (root.desktopScreenSetting !== "") {
            return root.desktopScreenSetting;
        }

        return Quickshell.screens.length > 0 ? String(Quickshell.screens[0].name) : "";
    }
    // One bar instance per monitor: only the instance on the target screen
    // owns the window, so a multi-monitor bar does not open one per screen.
    readonly property bool desktopOwner: {
        const target = root.desktopScreenTarget;
        const win = root.QsWindow.window;

        return target !== "" && win !== null && win.screen !== null && String(win.screen.name) === target;
    }
    onDesktopModuleChanged: {
        root.syncMetricsSubscriptions();

        if (root.desktopActive && root.desktopModule.indexOf("net") === 0) {
            Yassm.SystemMetrics.reloadNetworkRoute();
            Yassm.SystemMetrics.refreshNetworkDetails(root.showExtended);
        }
    }

    onDesktopActiveChanged: {
        root.syncMetricsSubscriptions();

        if (root.desktopActive && root.desktopModule.indexOf("net") === 0) {
            Yassm.SystemMetrics.reloadNetworkRoute();
            Yassm.SystemMetrics.refreshNetworkDetails(root.showExtended);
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
        const stored = root.setting("hiddenSensors", []);

        if (!Array.isArray(stored)) {
            return [];
        }

        return stored.map(function (key) {
            return String(key);
        });
    }

    // Names the user gave to sensors, keyed like hiddenSensors. An empty entry
    // means "use the driver label".
    readonly property var sensorNames: {
        const stored = root.setting("sensorNames", {});

        return stored && typeof stored === "object" ? stored : {};
    }

    // Everything the content model needs beyond the sampler: the settings it
    // honours, the process tables, the GPU reading and the icons. A binding,
    // so the model follows the widget's state.
    readonly property var tooltipContext: ({
        showExtended: root.showExtended,
        showGraphs: root.showGraphs,
        graphScale: root.graphScale,
        sectionRules: root.sectionRules,
        sectionRuleStyle: root.sectionRuleStyle,
        graphWidthChars: root.graphWidthChars,
        maskAddresses: root.maskAddresses,
        hiddenSensors: root.hiddenSensors,
        sensorNames: root.sensorNames,
        temperatureWarm: root.temperatureWarm,
        temperatureCritical: root.temperatureCritical,
        hasPing: root.hasPing,
        gpu: root.gpu,
        gpuKind: root.gpuKind,
        gpuMemoryPath: root.gpuMemoryPath,
        gpuHistoryLength: root.gpuHistoryLength,
        gpuHistory: root.gpuHistory,
        gpuMemUserKb: root.gpuMemUserKb,
        gpuMemKernelKb: root.gpuMemKernelKb,
        gpuPowerMw: root.gpuPowerMw,
        processCpu: root.processCpu,
        processCpuSelf: root.processCpuSelf,
        processCpuRoot: root.processCpuRoot,
        processCpuOther: root.processCpuOther,
        processMemory: root.processMemory,
        processMemorySelfKb: root.processMemorySelfKb,
        processMemoryRootKb: root.processMemoryRootKb,
        processMemoryOtherKb: root.processMemoryOtherKb,
        diskProcesses: root.diskProcesses,
        mountsWidth: root.mountsWidth,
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
        iconBatteryFull: root.iconBatteryFull,
        iconBatteryEmpty: root.iconBatteryEmpty,
        iconAlert: root.iconAlert,
        iconTemp: root.iconTemp,
        iconServer: root.iconServer,
        iconGhost: root.iconGhost,
        iconUptime: root.iconUptime,
        iconFan: root.iconFan,
        iconGraph: root.iconGraph,
        setMountsWidth: function (width) {
            root.mountsWidth = width;
        }
    })

    TooltipContent {
        id: tooltipModel

        ctx: root.tooltipContext
    }

    readonly property var tooltipContent: {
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

    property string gpuKind: "none"
    property string gpuPath: ""
    property string gpuCommand: ""
    // Asahi and some DRM drivers expose their memory breakdown in sysfs.
    property string gpuMemoryPath: ""
    property real gpuMemUserKb: 0
    property real gpuMemKernelKb: 0
    // agx_stats publishes about once a second and costs 0.01 ms to read, so it
    // follows the Fast cadence. The DRM counter and nvidia-smi stay on Slow:
    // one is a wake-up cost, the other spawns a process.
    readonly property int gpuSampleInterval: root.gpuKind === "agx" ? root.refreshInterval * 1000 : root.slowInterval * 1000
    readonly property int gpuHistoryLength: Math.max(2, Math.round(Yassm.SystemMetrics.historySeconds * 1000 / Math.max(250, root.gpuSampleInterval)))
    // agx_stats: cumulative busy counter, power draw, and the last sample.
    property real gpuBusyNs: -1
    property real gpuBusyAt: 0
    property real gpuPowerMw: 0

    property bool showCpu: setting("showCpu", true)
    property bool showMemory: setting("showMemory", true)
    property bool showSwap: setting("showSwap", true)
    property bool showGpu: setting("showGpu", true)
    property bool showBattery: setting("showBattery", true)
    property bool showAlerts: setting("showAlerts", true)
    property bool showUptime: setting("showUptime", true)
    property bool showExtended: setting("extendedTooltips", true)
    property bool showNet: setting("showNet", true)
    property bool showTemp: setting("showTemp", true)
    property bool showLoad: setting("showLoad", true)
    property bool showDisk: setting("showDisk", true)
    property bool showColors: setting("showColors", true)
    property bool showBoxes: setting("showBoxes", true)
    // Tooltip graphs: the braille history in the CPU, RAM, swap and GPU
    // tooltips, on an absolute 0-100 % scale or one that follows the minute.
    property bool showGraphs: setting("showGraphs", true)
    readonly property string graphScale: setting("graphScale", "absolute") === "auto" ? "auto" : "absolute"

    // Tooltip section separators. Off restores the plain centred titles;
    // on draws a dim rule on both sides, in the chosen stroke.
    readonly property bool sectionRules: setting("sectionRules", true) !== false
    readonly property string sectionRuleStyle: {
        const value = String(setting("sectionRuleStyle", "solid"));

        return value === "dashed" || value === "dots" ? value : "solid";
    }

    // Module frame style. An absent boxBorder means "use the theme's border
    // width"; boxRadius defaults to 4 px. Both are scaled like the rest of
    // the shell geometry.
    readonly property int boxBorder: {
        const value = Math.round(Number(setting("boxBorder", -1)));

        if (!Number.isFinite(value) || value < 1) {
            return Math.max(1, Math.min(4, Style.normalBorderWidth));
        }

        return Math.max(1, Math.min(4, value));
    }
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

    // Percentage applied to the theme's tooltip background alpha, so 100 keeps
    // the theme look and lower values thin the bubble out.
    readonly property int tooltipOpacity: {
        const value = Math.round(Number(setting("tooltipOpacity", 100)));
        return Number.isFinite(value) ? Math.max(20, Math.min(100, value)) : 100;
    }

    // Opacity of the secondary rows (dimmed tooltip runs, unavailable values).
    readonly property int secondaryOpacity: {
        const value = Math.round(Number(setting("secondaryOpacity", 45)));
        return Number.isFinite(value) ? Math.max(10, Math.min(100, value)) : 45;
    }

    // Left-click target per module: preset:<id>, app:<desktop-id> or cmd:<command>.
    readonly property var clickApps: setting("clickApps", {}) || {}
    readonly property var clickDefaultTargets: ({
            alerts: "preset:alerts",
            battery: "preset:power",
            cpu: "preset:monitor",
            disk: "preset:files",
            gpu: "preset:monitor",
            load: "preset:monitor",
            memory: "preset:monitor",
            net: "preset:speedtest",
            swap: "preset:monitor",
            temp: "preset:sensors",
            uptime: "preset:power"
        })

    // Which mouse button opens the settings panel; the other one triggers the
    // module action.
    readonly property string settingsButton: setting("settingsButton", "right") === "left" ? "left" : "right"

    // NET is drawn as two segments (down and up) plus a third one when the
    // link is down; all three share the single "net" row in CLICS.
    function clickKey(key) {
        if (key === "netDown" || key === "netUp" || key === "netOffline") {
            return "net";
        }

        return key;
    }

    function clickTarget(key) {
        const map = root.clickApps || {};
        const id = root.clickKey(key);

        return String(map[id] || root.clickDefaultTargets[id] || "preset:monitor");
    }

    // Fill of the module boxes, in percent of the bar foreground.
    readonly property int boxOpacity: {
        const value = Math.round(Number(setting("boxOpacity", 3)));
        return Number.isFinite(value) ? Math.max(0, Math.min(30, value)) : 3;
    }

    readonly property int refreshInterval: {
        const value = Math.round(Number(setting("refreshInterval", 1)));
        return Number.isFinite(value) ? Math.max(1, Math.min(5, value)) : 1;
    }

    readonly property int slowInterval: {
        const value = Math.round(Number(setting("slowInterval", 10)));
        return Number.isFinite(value) ? Math.max(5, Math.min(30, value)) : 10;
    }

    // Temperature thresholds are user-tunable: machines differ by tens of
    // degrees. Values are normalised so an inconsistent shell.json cannot
    // invert the order.
    readonly property int temperatureWarm: Math.min(120, Math.max(0, Math.round(Number(setting("tempWarm", 40)) || 40)))
    readonly property int temperatureHot: Math.max(temperatureWarm + 1, Math.min(130, Math.round(Number(setting("tempHot", 50)) || 50)))
    readonly property int temperatureCritical: Math.max(temperatureHot + 1, Math.min(140, Math.round(Number(setting("tempCritical", 60)) || 60)))

    // Colour thresholds for the other families. Ascending families need
    // green < orange < red; the battery is inverted (normal high, red low).
    // Everything is applied to the rounded value shown in the bar.
    function thresholdValue(key, fallback, minimum, maximum) {
        const raw = Number(setting(key, fallback));
        const value = Number.isFinite(raw) ? Math.round(raw) : fallback;

        return Math.max(minimum, Math.min(maximum, value));
    }

    readonly property int percentGreen: thresholdValue("percentGreen", 10, 1, 98)
    readonly property int percentOrange: thresholdValue("percentOrange", 33, percentGreen + 1, 99)
    readonly property int percentRed: thresholdValue("percentRed", 66, percentOrange + 1, 100)
    readonly property int diskGreen: thresholdValue("diskGreen", 20, 1, 98)
    readonly property int diskOrange: thresholdValue("diskOrange", 33, diskGreen + 1, 99)
    readonly property int diskRed: thresholdValue("diskRed", 90, diskOrange + 1, 100)
    readonly property int loadGreen: thresholdValue("loadGreen", 10, 0, 198)
    readonly property int loadOrange: thresholdValue("loadOrange", 50, loadGreen + 1, 199)
    readonly property int loadRed: thresholdValue("loadRed", 90, loadOrange + 1, 200)
    readonly property int netGreen: thresholdValue("netGreen", 10, 1, 9998)
    readonly property int netOrange: thresholdValue("netOrange", 500, netGreen + 1, 9999)
    readonly property int netRed: thresholdValue("netRed", 1000, netOrange + 1, 10000)
    readonly property int batteryGreen: thresholdValue("batteryGreen", 50, 2, 100)
    readonly property int batteryOrange: thresholdValue("batteryOrange", 20, 1, batteryGreen - 1)
    readonly property int batteryRed: thresholdValue("batteryRed", 10, 0, batteryOrange - 1)

    // A pinned tooltip stays open when the pointer leaves, until the pin is
    // clicked again.
    property bool tooltipPinned: false
    readonly property bool barHovered: tooltipTracker ? tooltipTracker.containsMouse : false

    readonly property int maxProcesses: {
        const value = Math.round(Number(setting("maxProcesses", 10)));
        return Number.isFinite(value) ? Math.max(1, Math.min(20, value)) : 10;
    }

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
    readonly property string iconBatteryEmpty: String.fromCodePoint(0xF008E)
    readonly property string iconBatteryPlug: String.fromCodePoint(0xF06A5)
    readonly property string iconNetDown: String.fromCodePoint(0xF01DA)
    readonly property string iconNetUp: String.fromCodePoint(0xF0552)
    readonly property string iconNetOff: String.fromCodePoint(0xF0C9B)
    readonly property string iconWifi: String.fromCodePoint(0xF05A9)
    readonly property string iconEthernet: String.fromCodePoint(0xF0200)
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
    readonly property string iconUptime: String.fromCodePoint(0xF017)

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

    function makeSegment(key, icon, value, suffix, kind) {
        const valueText = Yassm.Format.pad(value) + suffix;
        return {
            key: key,
            icon: icon,
            valueText: valueText,
            text: icon + " " + valueText,
            value: value,
            kind: kind
        };
    }

    readonly property var segmentCache: {
        if (root.paletteMissing) {
            return [
                {
                    key: "palette",
                    icon: "",
                    valueText: "",
                    text: Yassm.I18n.t("bar.omarchy_too_old"),
                    value: null,
                    kind: "palette"
                }
            ];
        }

        const metrics = Yassm.SystemMetrics;
        const segments = [];

        if (showUptime) {
            const uptimeText = Yassm.Format.formatUptime(metrics.uptimeSeconds);

            segments.push({
                key: "uptime",
                icon: iconUptime,
                valueText: uptimeText,
                text: iconUptime + " " + uptimeText,
                value: metrics.uptimeSeconds,
                kind: "uptime"
            });
        }

        if (showCpu) {
            segments.push(makeSegment("cpu", iconCpu, Math.round(metrics.cpuPercent), "%", "percent"));
        }

        if (showLoad) {
            segments.push(makeSegment("load", loadIcon(metrics.loadPercent), Math.round(metrics.loadPercent), "%", "load"));
        }

        if (showGpu) {
            segments.push(makeSegment("gpu", iconGpu, gpu === null ? null : Math.round(gpu), "%", "percent"));
        }

        if (showMemory) {
            segments.push(makeSegment("memory", iconMemory, Math.round(metrics.memoryPercent), "%", "percent"));
        }

        if (showSwap && metrics.hasSwap) {
            segments.push(makeSegment("swap", iconSwap, Math.round(metrics.swapPercent), "%", "percent"));
        }

        if (showDisk) {
            segments.push(makeSegment("disk", iconDisk, Math.round(metrics.diskPercent), "%", "disk"));
        }

        if (showNet) {
            if (metrics.hasNetwork) {
                const down = metrics.networkRxKib;
                const up = metrics.networkTxKib;
                const downText = Yassm.Format.formatRate(down);
                const upText = Yassm.Format.formatRate(up);

                segments.push({
                    key: "netDown",
                    icon: iconNetDown,
                    valueText: downText,
                    text: iconNetDown + " " + downText,
                    value: Math.round(down),
                    kind: "net"
                });

                segments.push({
                    key: "netUp",
                    icon: iconNetUp,
                    valueText: upText,
                    text: iconNetUp + " " + upText,
                    value: Math.round(up),
                    kind: "net"
                });
            } else {
                segments.push({
                    key: "netOffline",
                    icon: iconNetOff,
                    valueText: " --",
                    text: iconNetOff + " --",
                    value: null,
                    kind: "netOffline"
                });
            }
        }

        if (showBattery && metrics.hasBattery) {
            segments.push(makeSegment("battery", root.batteryIcon(metrics.batteryPercent, metrics.batteryStatus, metrics.batteryPlugged), Math.round(metrics.batteryPercent), "%", "battery"));
        }

        // A missing required tool is a real alert: surface it even when the
        // Alerts module is switched off.
        if ((showAlerts && metrics.hasAlerts) || metrics.missingRequiredDeps.length > 0) {
            segments.push({
                key: "alerts",
                icon: iconAlert,
                valueText: "",
                text: iconAlert,
                value: null,
                kind: "alerts"
            });
        }

        if (showTemp) {
            segments.push(makeSegment("temp", iconTemp, metrics.hasTemperature ? Math.round(metrics.temperatureC) : null, "°C", "temp"));
        }

        return segments;
    }

    // User-visible module order (Settings, drag & drop). "net" expands to the
    // three network segment keys; unknown or missing keys are repaired here so
    // an old config, a removed module or a future addition never breaks the bar.
    readonly property var defaultModuleOrder: ["uptime", "cpu", "load", "gpu", "memory", "swap", "disk", "net", "temp", "battery", "alerts"]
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
            const key = saved[i];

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
                keys.push("netDown", "netUp", "netOffline");
            } else {
                keys.push(key);
            }
        }

        return keys;
    }

    readonly property var segmentMap: {
        const map = Object.create(null);
        const segments = segmentCache;

        for (let i = 0; i < segments.length; i++) {
            map[segments[i].key] = segments[i];
        }

        return map;
    }

    function segmentIcon(key) {
        return segmentMap[key] ? segmentMap[key].icon : "";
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
        default:
            return 1.0;
        }
    }

    function segmentValue(key) {
        return segmentMap[key] ? segmentMap[key].valueText : "";
    }

    function segmentVisible(key) {
        return segmentMap[key] !== undefined;
    }

    function segmentIconColor(key) {
        if (root.paletteMissing || !root.showColors) {
            return button.foreground;
        }

        const metrics = Yassm.SystemMetrics;

        if (key === "alerts") {
            return metrics.missingRequiredDeps.length > 0 || metrics.hasSystemFailure || metrics.diskAlert || metrics.memoryAlert || metrics.batteryHealthAlert ? Yassm.ThemePalette.red : Yassm.ThemePalette.orange;
        }

        if (key === "netOffline") {
            return Yassm.ThemePalette.red;
        }

        if (key !== "battery") {
            return button.foreground;
        }

        // On mains power, charging or held at a charge threshold, the battery
        // icon uses the theme green. The value stays in the normal bar color.
        if (metrics.batteryPlugged) {
            return Yassm.ThemePalette.green;
        }

        return button.foreground;
    }

    function segmentColor(key) {
        if (root.paletteMissing || !root.showColors) {
            return button.foreground;
        }
        const segment = segmentMap[key];

        if (!segment) {
            return button.foreground;
        }

        if (segment.kind === "netOffline") {
            return Yassm.ThemePalette.red;
        }

        if (segment.kind === "uptime") {
            return button.foreground;
        }

        if (segment.value === null || !Number.isFinite(segment.value)) {
            return button.foreground;
        }

        if (segment.kind === "battery") {
            return batteryColor(segment.value);
        }

        if (segment.kind === "disk") {
            return diskColor(segment.value);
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

        return percentColor(segment.value);
    }

    function percentColor(value) {
        if (!Number.isFinite(value) || value < root.percentGreen) {
            return button.foreground;
        }

        if (value < root.percentOrange) {
            return Yassm.ThemePalette.green;
        }

        if (value < root.percentRed) {
            return Yassm.ThemePalette.orange;
        }

        return Yassm.ThemePalette.red;
    }

    function diskColor(value) {
        // Disks fill slowly: the green boundary is higher than for RAM/CPU.
        if (!Number.isFinite(value) || value < root.diskGreen) {
            return button.foreground;
        }

        if (value < root.diskOrange) {
            return Yassm.ThemePalette.green;
        }

        if (value < root.diskRed) {
            return Yassm.ThemePalette.orange;
        }

        return Yassm.ThemePalette.red;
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

    function loadColor(value) {
        // Load is not a utilization ratio: it is the run-queue length, so it
        // may legitimately exceed 100 % on an oversubscribed machine.
        if (!Number.isFinite(value) || value < root.loadGreen) {
            return button.foreground;
        }

        if (value < root.loadOrange) {
            return Yassm.ThemePalette.green;
        }

        if (value < root.loadRed) {
            return Yassm.ThemePalette.orange;
        }

        return Yassm.ThemePalette.red;
    }

    function networkColor(value) {
        const kib = Number(value);

        if (!Number.isFinite(kib) || kib < root.netGreen) {
            return button.foreground;
        }

        if (kib < root.netOrange) {
            return Yassm.ThemePalette.green;
        }

        if (kib < root.netRed) {
            return Yassm.ThemePalette.orange;
        }

        return Yassm.ThemePalette.red;
    }

    function batteryColor(value) {
        if (Yassm.SystemMetrics.batteryPlugged) {
            return button.foreground;
        }

        if (!Number.isFinite(value)) {
            return button.foreground;
        }

        if (value <= root.batteryRed) {
            return Yassm.ThemePalette.red;
        }

        if (value < root.batteryOrange) {
            return Yassm.ThemePalette.orange;
        }

        if (value < root.batteryGreen) {
            return Yassm.ThemePalette.green;
        }

        return button.foreground;
    }

    function temperatureColor(value) {
        if (!Number.isFinite(value) || value < root.temperatureWarm) {
            return button.foreground;
        }

        if (value < root.temperatureHot) {
            return Yassm.ThemePalette.green;
        }

        if (value < root.temperatureCritical) {
            return Yassm.ThemePalette.orange;
        }

        return Yassm.ThemePalette.red;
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
    function aggregateProcesses(content, limit) {
        const byName = Object.create(null);
        const byUid = Object.create(null);
        const lines = content.split("\n");

        for (let i = 0; i < lines.length; i++) {
            const parts = lines[i].trim().split(/\s+/);

            if (parts.length < 5) {
                continue;
            }

            const uid = Number(parts[0]);
            const pid = Number(parts[1]);
            const ppid = Number(parts[2]);
            const value = Number(parts[parts.length - 1]);

            if (!Number.isFinite(pid) || !Number.isFinite(ppid)) {
                continue;
            }

            // Kernel threads are children of kthreadd (PID 2); skip them so
            // only userland processes appear in the tooltip.
            if (pid === 2 || ppid === 2) {
                continue;
            }

            if (!Number.isFinite(value) || value <= 0) {
                continue;
            }

            const name = parts.slice(3, -1).join(" ") || "?";
            const owner = Number.isFinite(uid) ? uid : -1;
            const id = owner + "\u0000" + name;

            if (name === "ps") {
                continue;
            }

            const bucket = byName[id] || {
                name: name,
                uid: owner,
                value: 0
            };

            bucket.value += value;
            byName[id] = bucket;
            byUid[owner] = (byUid[owner] || 0) + value;
        }

        const entries = Object.keys(byName).map(function (id) {
            return byName[id];
        });

        entries.sort(function (left, right) {
            return right.value - left.value;
        });

        return {
            rows: entries.slice(0, limit || 10),
            byUid: byUid
        };
    }

    function applyProcessMemory(content) {
        const aggregate = aggregateProcesses(content, root.maxProcesses);

        root.processMemory = aggregate.rows;
        root.applyUserTotals(aggregate.byUid, true);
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
        const now = Date.now();
        const previous = root.diskIoSnapshot;
        const current = Object.create(null);
        const byName = Object.create(null);
        const lines = String(content || "").split("\n");

        for (let i = 0; i < lines.length; i++) {
            if (lines[i] === "") {
                continue;
            }

            const parts = lines[i].split("\t");

            if (parts.length < 4) {
                continue;
            }

            const key = parts[0];
            const name = parts[1];
            const read = Number(parts[2]);
            const write = Number(parts[3]);

            if (!Number.isFinite(read) || !Number.isFinite(write)) {
                continue;
            }

            current[key] = {
                read: read,
                write: write
            };

            if (!previous || !previous.entries[key]) {
                continue;
            }

            const elapsed = Math.max(0.5, (now - previous.time) / 1000);
            const readDelta = Math.max(0, read - previous.entries[key].read);
            const writeDelta = Math.max(0, write - previous.entries[key].write);

            if (readDelta + writeDelta <= 0) {
                continue;
            }

            const entry = byName[name] || {
                name: name,
                read: 0,
                write: 0
            };

            entry.read += readDelta / elapsed;
            entry.write += writeDelta / elapsed;
            byName[name] = entry;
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

        const entries = Object.keys(byName).map(function (name) {
            return byName[name];
        });

        entries.sort(function (left, right) {
            return (right.read + right.write) - (left.read + left.write);
        });

        root.diskProcesses = entries.slice(0, root.maxProcesses);
    }

    function startCpuSnapshot() {
        if (!procSnapshotProcess.running) {
            procSnapshotProcess.running = true;
        }
    }

    function applyProcSnapshot(content) {
        if (root.hoveredSegment !== "cpu") {
            root.cpuSnapshot = null;
            return;
        }

        // proc-snapshot.sh ends with the pid → uid table used by the owner
        // summary; the per-process stat lines come first.
        const marker = "--uids--";
        const separator = content.indexOf(marker);
        const statText = separator < 0 ? content : content.slice(0, separator);
        const ownerText = separator < 0 ? "" : content.slice(separator + marker.length);
        const owners = Object.create(null);
        const ownerLines = ownerText.split("\n");

        for (let i = 0; i < ownerLines.length; i++) {
            const fields = ownerLines[i].trim().split(/\s+/);
            const pid = Number(fields[0]);
            const uid = Number(fields[1]);

            if (Number.isFinite(pid) && Number.isFinite(uid)) {
                owners[pid] = uid;
            }
        }

        const now = Date.now();
        const current = Object.create(null);
        const lines = statText.split("\n");

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i];

            if (line === "") {
                continue;
            }

            const open = line.indexOf("(");
            const close = line.lastIndexOf(")");

            if (open < 0 || close <= open) {
                continue;
            }

            const pid = Number(line.slice(0, open).trim());
            const comm = line.slice(open + 1, close);
            const fields = line.slice(close + 2).trim().split(/\s+/);

            if (!Number.isFinite(pid) || fields.length < 13) {
                continue;
            }

            const ppid = Number(fields[1]);
            const ticks = Number(fields[11]) + Number(fields[12]);

            if (!Number.isFinite(ppid) || !Number.isFinite(ticks)) {
                continue;
            }

            // The pid → uid table and the stat lines are two reads: a process
            // started in between is missing from the first. Reuse the owner of
            // the previous sample when there is one.
            const known = owners[pid];
            const before = root.cpuSnapshot ? root.cpuSnapshot[pid] : null;

            current[pid] = {
                comm: comm,
                ppid: ppid,
                ticks: ticks,
                uid: Number.isFinite(known) ? known : (before ? before.uid : -1)
            };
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

        const byName = Object.create(null);
        const byUid = Object.create(null);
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
                percent = 100 * seconds / elapsed / cores;
            }

            // Keep zero-delta processes too: the list is capped by the
            // "Processes shown" setting, so 20 always means 20 userland rows
            // when that many processes exist (idle ones display 0.0%).
            const owner = entry.uid;
            const id = owner + "\u0000" + entry.comm;
            const bucket = byName[id] || {
                name: entry.comm,
                uid: owner,
                value: 0
            };

            bucket.value += percent;
            byName[id] = bucket;
            byUid[owner] = (byUid[owner] || 0) + percent;
        }

        root.applyUserTotals(byUid, false);

        const entries = Object.keys(byName).map(function (id) {
            return byName[id];
        });

        entries.sort(function (left, right) {
            if (right.value !== left.value) {
                return right.value - left.value;
            }

            return left.name < right.name ? -1 : (left.name > right.name ? 1 : 0);
        });

        root.processCpu = entries.slice(0, root.maxProcesses);
    }

    // Braille graph of the CPU history: one glyph is two samples wide and four
    // levels tall, so three text rows give twelve levels over the window.
    // Dots fill from the bottom: the left column is dots 1,2,3,7 and the right
    // column 4,5,6,8 of the Unicode block.
    // Width a tooltip block will occupy, in visible characters.

    // Every graph is the same width, in pixels of the tooltip font: the
    // content decides the rest, and the graph is centred in it. The character
    // count is rounded to a multiple of five so the five minutes and the
    // minute ruler divide evenly.
    readonly property int graphWidthPx: 250
    readonly property int graphWidthChars: Math.max(10, Math.round(graphWidthPx / Math.max(1, tooltipMetrics.advanceWidth) / 5) * 5)

    // Direction of the last third of the window against the third before it:
    // 1 rising, -1 falling, 0 steady. Rates are compared relatively, so a
    // quiet disk and a busy one use the same threshold.

    // Splice the braille graph in at `index`. The five-minute window stays the
    // same everywhere, and so does the width, so a minute looks the same in
    // every tooltip.

    // Time ruler under a graph: one tick per minute across the five-minute
    // window, from -5m to 0m, in both cases. It is exactly as wide as the
    // graph, so it never widens the tooltip.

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

    // The GPU block holds the power reading only when the GPU exposes one;
    // without it, "usage" describes the single row it has.

    function segmentHitAt(x, y) {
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

        if (nearest && nearestDistance <= root.moduleGap) {
            return {
                key: nearest.metricKey,
                center: nearestCenter
            };
        }

        return null;
    }

    function refreshProcesses() {
        if (root.hoveredSegment === "cpu") {
            root.startCpuSnapshot();
        } else if (root.hoveredSegment === "memory") {
            if (!memoryTopProcess.running) {
                memoryTopProcess.running = true;
            }
        } else if (root.hoveredSegment === "disk" && root.showExtended) {
            root.startDiskIo();
        }
    }

    function updateTooltip() {
        if (root.opened) {
            root.hideSegmentTooltip();
            return;
        }

        if (!root.bar || !tooltipTracker.containsMouse) {
            root.hideSegmentTooltip();
            return;
        }

        const hit = root.segmentHitAt(tooltipTracker.mouseX, tooltipTracker.mouseY);

        if (!hit) {
            root.hideSegmentTooltip();
            return;
        }

        if (root.hoveredSegment === hit.key) {
            return;
        }

        root.hoveredSegment = hit.key;

        if (hit.key === "cpu") {
            root.processCpu = [];
            root.cpuSnapshot = null;
            root.cpuSnapshotTime = 0;
        } else if (hit.key === "memory") {
            root.processMemory = [];
        } else if (hit.key === "disk" && root.showExtended) {
            root.diskProcesses = [];
            root.diskIoSnapshot = null;
        }

        root.refreshProcesses();

        if (hit.key.indexOf("net") === 0) {
            // The routes are no longer polled every second: take a fresh copy
            // before showing the gateway and the WAN address.
            Yassm.SystemMetrics.reloadNetworkRoute();
            Yassm.SystemMetrics.refreshNetworkDetails(root.showExtended);
        }

        if (hit.key === "gpu" && root.gpuMemoryPath !== "") {
            gpuMemoryFile.reload();
        }

        // The anchor sits at the module's centre along the bar's axis.
        if (root.barVertical) {
            tooltipAnchor.y = hit.center - tooltipAnchor.height / 2;
        } else {
            tooltipAnchor.x = hit.center - tooltipAnchor.width / 2;
        }
    }

    function refreshTooltip() {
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
        if (root.tooltipPinned) {
            return;
        }

        if (root.hoveredSegment === "cpu") {
            root.cpuSnapshot = null;
            root.cpuSnapshotTime = 0;
        }

        root.hoveredSegment = "";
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
        entry.showBattery = root.showBattery;
        entry.showAlerts = root.showAlerts;
        entry.showUptime = root.showUptime;
        entry.extendedTooltips = root.showExtended;
        entry.showNet = root.showNet;
        entry.showTemp = root.showTemp;
        entry.showLoad = root.showLoad;
        entry.showDisk = root.showDisk;
        entry.showColors = root.showColors;
        entry.showBoxes = root.showBoxes;
        entry.iconGap = root.iconGap;
        entry.spacing = root.moduleSpacing;
        entry.refreshInterval = root.refreshInterval;
        entry.slowInterval = root.slowInterval;
        // Older configs still carry the removed Processes interval.
        delete entry.processInterval;
        entry.maxProcesses = root.maxProcesses;
        entry.moduleOrder = root.moduleOrder;
        entry.tempWarm = root.temperatureWarm;
        entry.tempHot = root.temperatureHot;
        entry.tempCritical = root.temperatureCritical;
        entry.percentGreen = root.percentGreen;
        entry.percentOrange = root.percentOrange;
        entry.percentRed = root.percentRed;
        entry.diskGreen = root.diskGreen;
        entry.diskOrange = root.diskOrange;
        entry.diskRed = root.diskRed;
        entry.loadGreen = root.loadGreen;
        entry.loadOrange = root.loadOrange;
        entry.loadRed = root.loadRed;
        entry.netGreen = root.netGreen;
        entry.netOrange = root.netOrange;
        entry.netRed = root.netRed;
        entry.batteryGreen = root.batteryGreen;
        entry.batteryOrange = root.batteryOrange;
        entry.batteryRed = root.batteryRed;
        entry.showGraphs = root.showGraphs;
        entry.graphScale = root.graphScale;
        entry.sectionRules = root.sectionRules;
        entry.sectionRuleStyle = root.sectionRuleStyle;
        entry.hiddenSensors = root.hiddenSensors.slice();
        entry.sensorNames = Object.assign({}, root.sensorNames);

        return entry;
    }

    function updateSetting(name, value) {
        const entry = root.settingsEntry();

        entry[name] = value;

        root.settings = entry;

        if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function") {
            root.bar.shell.updateEntryInline(root.moduleName, entry);
        }
    }

    // gpu_memory is "key value" lines in bytes:
    // user_committed, user_resident, kernel_resident, limit, client_limit.
    function applyGpuMemory(content) {
        const lines = String(content || "").split("\n");
        let user = 0;
        let kernel = 0;

        for (let i = 0; i < lines.length; i++) {
            const fields = lines[i].trim().split(/\s+/);

            if (fields.length < 2) {
                continue;
            }

            if (fields[0] === "user_resident") {
                user = Number(fields[1]) || 0;
            } else if (fields[0] === "kernel_resident") {
                kernel = Number(fields[1]) || 0;
            }
        }

        root.gpuMemUserKb = user / 1024;
        root.gpuMemKernelKb = kernel / 1024;
    }

    function updateGpuFromSysfs() {
        gpuBusyFile.path = root.gpuPath;
        gpuBusyFile.reload();
    }

    // agx_stats publishes a cumulative busy counter roughly once per second,
    // so a raw delta alternates between zero and a spike. A time-based EMA
    // (tau = 2 s) smooths that whatever the Fast interval is.
    function applyAgxStats(content) {
        const lines = String(content || "").split("\n");
        let busy = -1;
        let power = 0;

        for (let i = 0; i < lines.length; i++) {
            const fields = lines[i].trim().split(/\s+/);

            if (fields.length < 2) {
                continue;
            }

            if (fields[0] === "busy_ns") {
                busy = Number(fields[1]);
            } else if (fields[0] === "power_mw") {
                power = Number(fields[1]) || 0;
            }
        }

        if (!Number.isFinite(busy) || busy < 0) {
            return;
        }

        const now = Date.now();

        root.gpuPowerMw = power;

        if (root.gpuBusyNs < 0 || busy < root.gpuBusyNs) {
            root.gpuBusyNs = busy;
            root.gpuBusyAt = now;
            return;
        }

        // The counter is published about once per second. Require a full
        // window so two reloads a few milliseconds apart cannot divide by a
        // window of nearly zero and pin the reading at 100 %.
        const elapsed = now - root.gpuBusyAt;

        if (elapsed < 900) {
            return;
        }

        const instant = Math.max(0, Math.min(100, 100 * (busy - root.gpuBusyNs) / (elapsed * 1e6)));
        const alpha = 1 - Math.exp(-elapsed / 2000);

        root.gpu = root.gpu === null ? instant : root.gpu + alpha * (instant - root.gpu);
        root.noteGpuSample(root.gpu);
        root.gpuBusyNs = busy;
        root.gpuBusyAt = now;
    }

    function updateGpuFromAgx() {
        gpuAgxFile.path = root.gpuPath;
        gpuAgxFile.reload();
    }

    function updateGpuFromCommand() {
        gpuProcess.command = ["timeout", "5", "bash", "-c", root.gpuCommand];
        gpuProcess.running = true;
    }

    function detectGpuIfNeeded() {
        if (root.showGpu && root.gpuKind === "none" && !gpuDetector.running) {
            gpuDetector.running = true;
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

    // Left click follows the module under the cursor; the gaps and the empty
    // area keep the generic monitor target.
    function activateSegment(key) {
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
            Quickshell.execDetached(["omarchy-launch-or-focus-tui", "--app-id=org.omarchy.yassm-alerts", "bash", root.alertsViewScriptPath]);
            return;
        }

        root.launchMonitor();
    }

    function syncMetricsSubscriptions() {
        const metrics = Yassm.SystemMetrics;
        const extended = root.showExtended;
        // The desktop widget is a second consumer of the pinned module: it
        // must keep that module's sampler alive even when the module is
        // hidden from the bar.
        const desktop = function (key) {
            return root.desktopActive && root.desktopModule === key;
        };
        const desktopNet = root.desktopActive && root.desktopModule.indexOf("net") === 0;

        // Battery temperature comes from the same sampler as the Temperature
        // module; keep it running when only Battery (extended) is shown.
        metrics.setTemperatureUser(root, root.showTemp || (root.showExtended && root.showBattery) || desktop("temp") || (root.showExtended && desktop("battery")));
        metrics.setDiskUser(root, root.showDisk || desktop("disk"));
        metrics.setSwapUser(root, root.showSwap || desktop("swap"));
        metrics.setAlertsUser(root, root.showAlerts || desktop("alerts"));
        metrics.setCpuUser(root, root.showCpu || desktop("cpu"));
        metrics.setMemoryUser(root, root.showMemory || desktop("memory"));
        metrics.setLoadUser(root, root.showLoad || desktop("load"));
        metrics.setNetworkUser(root, root.showNet || desktop("net"));
        metrics.setUptimeUser(root, root.showUptime || desktop("uptime"));
        metrics.setPressureUser(root, extended && (root.hoveredSegment === "cpu" || root.hoveredSegment === "memory" || root.hoveredSegment === "disk" || desktop("cpu") || desktop("memory") || desktop("disk")));
        // cpu-freq.sh also prints the SMC power rail, which the battery
        // tooltip shows, so it runs for either tooltip.
        metrics.setCpuFreqUser(root, extended && ((root.showCpu && (root.hoveredSegment === "cpu" || desktop("cpu"))) || (root.showBattery && (root.hoveredSegment === "battery" || desktop("battery")))));
        // Per-process I/O stays tooltip-only: the desktop widget shows the
        // module content without the process tables.
        metrics.setDiskIoUser(root, extended && root.showDisk && root.hoveredSegment === "disk");
        metrics.setNetworkMountUser(root, (root.showDisk || desktop("disk")) && (root.hoveredSegment === "disk" || desktop("disk")));
        metrics.setSwapDetailUser(root, extended && (root.showSwap || desktop("swap")) && (root.hoveredSegment === "swap" || desktop("swap")));
        metrics.setWifiDetailUser(root, extended && (root.showNet || desktop("net")) && (root.hoveredSegment.indexOf("net") === 0 || desktopNet));
        metrics.setPingUser(root, root.hasPing && extended && (root.showNet || desktop("net")) && (root.hoveredSegment.indexOf("net") === 0 || desktopNet));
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
        metrics.setUptimeUser(root, false);
        metrics.setPressureUser(root, false);
        metrics.setCpuFreqUser(root, false);
        metrics.setDiskIoUser(root, false);
        metrics.setNetworkMountUser(root, false);
        metrics.setSwapDetailUser(root, false);
        metrics.setWifiDetailUser(root, false);
        metrics.setPingUser(root, false);
    }

    readonly property bool opened: settingsLoader.item !== null && settingsLoader.item.visible === true

    function open() {
        if (root.opened) {
            return;
        }

        root.hideSegmentTooltip();
        settingsLoader.active = true;

        const panel = settingsLoader.item;

        if (!panel) {
            Qt.callLater(root.open);
            return;
        }

        // qmllint disable missing-property
        // Quickshell hands the loaded panel back as a QObject: its members
        // are the SettingsPanel ones, which qmllint cannot see through the
        // LazyLoader.
        panel.hostWidget = root;

        const barWindow = root.QsWindow.window;
        if (barWindow && barWindow.screen) {
            panel.screen = barWindow.screen;
        }

        const window = root.Window.window;
        if (!window) {
            return;
        }

        const pos = root.mapToItem(null, 0, 0);

        panel.panelX = Math.max(8, Math.min(pos.x + (root.width / 2) - (panel.panelWidth / 2), window.width - panel.panelWidth - 8));

        if (root.bar && typeof root.bar.requestPopout === "function") {
            root.bar.requestPopout(root);
        }

        panel.visible = true;
        // qmllint enable missing-property
    }

    function close() {
        const panel = settingsLoader.item;

        if (!panel || !panel.visible) {
            return;
        }

        panel.visible = false;

        if (root.bar && typeof root.bar.releasePopout === "function") {
            root.bar.releasePopout(root);
        }

        // Drop the panel so the next open reads the current file. A plugin
        // edit reloads the bar widget, but an already loaded panel would keep
        // the code it was built from; unloading it costs one lazy load.
        Qt.callLater(function () {
            if (settingsLoader.item === panel && !panel.visible) {
                settingsLoader.active = false;
            }
        });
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

    implicitWidth: root.barVertical ? Math.ceil(labelRow.width) : (emptyLabel.visible ? Math.ceil(emptyLabel.implicitWidth) : Math.ceil(labelRow.width))
    implicitHeight: root.barVertical ? Math.ceil(labelRow.height) : button.implicitHeight

    FileView {
        id: gpuBusyFile

        printErrors: false
        onLoaded: {
            const raw = text().trim();
            const value = raw === "" ? NaN : Number(raw);

            root.gpu = Number.isFinite(value) ? value : null;
            root.noteGpuSample(root.gpu);
        }
        onLoadFailed: root.gpu = null
    }

    Process {
        id: btopCheck

        command: ["bash", "-c", "command -v btop >/dev/null 2>&1"]

        onExited: function (exitCode, exitStatus) {
            root.hasBtop = exitCode === 0;
        }
    }

    Process {
        id: htopCheck

        command: ["bash", "-c", "command -v htop >/dev/null 2>&1"]

        onExited: function (exitCode, exitStatus) {
            root.hasHtop = exitCode === 0;
        }
    }

    Process {
        id: pingCheck

        command: ["bash", "-c", "command -v ping >/dev/null 2>&1"]

        onExited: function (exitCode, exitStatus) {
            root.hasPing = exitCode === 0;
        }
    }

    Process {
        id: gpuDetector

        command: ["bash", root.detectScriptPath]

        stdout: SplitParser {
            onRead: data => {
                try {
                    const detected = JSON.parse(data);

                    root.gpuKind = detected.kind;
                    root.gpuPath = detected.path;
                    root.gpu = null;
                    root.gpuBusyNs = -1;
                    root.gpuBusyAt = 0;
                    root.gpuCommand = detected.command;
                    root.gpuMemoryPath = detected.memory || "";

                    if (root.gpuMemoryPath !== "") {
                        gpuMemoryFile.reload();
                    }
                } catch (error) {
                    console.warn("yassm: GPU detection failed:", data, error);
                }
            }
        }
    }

    FileView {
        id: gpuAgxFile

        path: root.gpuKind === "agx" ? root.gpuPath : ""
        printErrors: false
        onLoaded: root.applyAgxStats(text())
    }

    FileView {
        id: gpuMemoryFile

        path: root.gpuMemoryPath
        printErrors: false
        onLoaded: root.applyGpuMemory(text())
        // Drop the readings rather than showing the previous values as if
        // they were current when the file goes away.
        onLoadFailed: {
            root.gpuMemUserKb = 0;
            root.gpuMemKernelKb = 0;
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
        id: gpuProcess

        stdout: StdioCollector {
            id: gpuOutput
            waitForEnd: true

            onStreamFinished: {
                // nvidia-smi prints one line per GPU; use the first one.
                const first = gpuOutput.text.trim().split("\n")[0];
                const value = first === "" ? NaN : Number(first);

                root.gpu = Number.isFinite(value) ? value : null;
                root.noteGpuSample(root.gpu);
            }
        }

        onExited: function (exitCode, exitStatus) {
            if (exitCode !== 0) {
                root.gpu = null;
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
            }
        }
    }

    Process {
        id: memoryTopProcess

        command: ["timeout", "5", "ps", "-eo", "uid=,pid=,ppid=,comm=,rss=", "--sort=-rss"]

        stdout: StdioCollector {
            id: memoryTopOutput
            waitForEnd: true

            onStreamFinished: {
                root.applyProcessMemory(memoryTopOutput.text);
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

    // First CPU sample only gives a baseline; take a second one quickly so the
    // tooltip does not stay empty for the whole slow interval.
    Timer {
        id: cpuWarmupTimer
        interval: 1000
        repeat: false

        onTriggered: root.startCpuSnapshot()
    }

    Timer {
        id: diskWarmupTimer
        interval: 1000
        repeat: false

        onTriggered: root.startDiskIo()
    }

    // Keep the process list live while the CPU, RAM or DISK tooltip is open,
    // at the same cadence as the bar value.
    Timer {
        interval: root.refreshInterval * 1000
        repeat: true
        running: root.hoveredSegment === "cpu" || root.hoveredSegment === "memory" || (root.hoveredSegment === "disk" && root.showExtended)

        onTriggered: root.refreshProcesses()
    }

    // Last-resort watchdog: a bar park/move may not deliver onExited, and a
    // segment can disappear while the tooltip is open.
    Timer {
        interval: 250
        repeat: true
        running: root.hoveredSegment !== ""

        onTriggered: {
            if (!tooltipTracker.containsMouse || !root.segmentVisible(root.hoveredSegment)) {
                root.hideSegmentTooltip();
            }
        }
    }

    // All bar instances share one sampler; the value is identical for each.
    Binding {
        target: Yassm.ThemePalette
        property: "dimOpacity"
        value: root.secondaryOpacity / 100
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

    Timer {
        // The GPU memory breakdown is only read while its tooltip is open, or
        // while the GPU module is the desktop widget.
        interval: root.slowInterval * 1000
        running: (root.hoveredSegment === "gpu" || (root.desktopActive && root.desktopModule === "gpu")) && root.gpuMemoryPath !== ""
        repeat: true

        onTriggered: gpuMemoryFile.reload()
    }

    Timer {
        interval: root.gpuSampleInterval
        running: (root.showGpu || (root.desktopActive && root.desktopModule === "gpu")) && root.gpuKind !== "none"
        repeat: true
        triggeredOnStart: true

        onTriggered: {
            if (root.gpuKind === "sysfs") {
                root.updateGpuFromSysfs();
            } else if (root.gpuKind === "agx") {
                root.updateGpuFromAgx();
            } else if (root.gpuKind === "nvidia") {
                root.updateGpuFromCommand();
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
            if (buttonCode === Qt.MiddleButton) {
                // Middle click keeps the tooltip open; a second one releases
                // it and the next tick closes it.
                root.tooltipPinned = !root.tooltipPinned;

                if (!root.tooltipPinned && !root.barHovered) {
                    root.clearTooltip();
                }

                return;
            }

            const isRight = buttonCode === Qt.RightButton;

            if (buttonCode !== Qt.LeftButton && !isRight) {
                return;
            }

            if (isRight === (root.settingsButton === "right")) {
                root.togglePanel();
            } else {
                // The hovered segment is cleared while the settings panel is
                // open (hovering the bar must not reopen a tooltip), so resolve
                // the module under the pointer from the click position. With no
                // module there, do nothing: an empty key used to fall back to
                // the monitor preset.
                const hit = root.segmentHitAt(tooltipTracker.mouseX, tooltipTracker.mouseY);
                const key = hit ? hit.key : root.hoveredSegment;

                if (key !== "") {
                    root.activateSegment(key);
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

        Grid {
            id: labelRow

            anchors.centerIn: parent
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
                    readonly property int paddingX: metricKey === "alerts" ? (root.showBoxes ? Style.space(8) : Style.space(4)) : (root.showBoxes ? Style.space(4) : 0)
                    readonly property int paddingY: root.showBoxes ? Style.space(2) : 0

                    visible: root.segmentVisible(metricKey)
                    implicitWidth: segmentContent.implicitWidth + paddingX * 2
                    implicitHeight: segmentContent.implicitHeight + paddingY * 2
                    radius: root.showBoxes ? Style.space(root.boxRadius) : 0
                    color: root.showBoxes ? Qt.rgba(button.foreground.r, button.foreground.g, button.foreground.b, root.boxOpacity / 100) : "transparent"
                    border.width: root.showBoxes ? root.boxBorder : 0
                    border.color: root.showBoxes ? Qt.rgba(button.foreground.r, button.foreground.g, button.foreground.b, 0.20) : "transparent"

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
                        }

                        Item {
                            width: Math.max(2, root.iconGap * cellMetrics.advanceWidth)
                            height: 1
                            visible: !root.barVertical && root.segmentValue(segmentBox.metricKey) !== ""
                        }

                        Text {
                            text: root.segmentValue(segmentBox.metricKey)
                            color: root.segmentColor(segmentBox.metricKey)
                            // No usable GPU source: keep the "--%" readable
                            // but dimmed so it reads as unavailable.
                            opacity: segmentBox.metricKey === "gpu" && root.gpu === null ? Yassm.ThemePalette.dimOpacity : 1.0
                            font.family: button.fontFamily
                            font.pixelSize: button.fontSize
                            renderType: Text.NativeRendering
                            visible: !root.barVertical && root.segmentValue(segmentBox.metricKey) !== ""
                        }
                    }
                }
            }
        }

        Text {
            id: emptyLabel

            anchors.centerIn: parent
            visible: root.segmentCache.length === 0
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
            color: Qt.rgba(Commons.Color.tooltip.background.r, Commons.Color.tooltip.background.g, Commons.Color.tooltip.background.b, Commons.Color.tooltip.background.a * root.tooltipOpacity / 100)
            borderSpec: Border.surfaceSpec("tooltip", "border", Commons.Color.tooltip.border, 1)
            radius: Style.cornerRadius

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
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.tooltipPinned = !root.tooltipPinned
                }
            }

            TooltipView {
                id: tooltipColumn

                anchors.centerIn: parent
                title: root.tooltipContent.title
                lines: root.tooltipContent.lines
                fontFamily: button.fontFamily
            }
        }
    }

    // The desktop widget only exists while it is enabled and on the screen
    // chosen in Settings; a disabled plugin keeps no extra surface.
    LazyLoader {
        id: desktopLoader

        active: root.desktopActive && root.desktopOwner

        Component {
            DesktopWindow {
                host: root
                corner: root.desktopCorner
                screenName: root.desktopScreenTarget
                inset: root.desktopInset
                contentOpacity: root.desktopOpacity
            }
        }
    }

    LazyLoader {
        id: settingsLoader

        active: false
        source: Qt.resolvedUrl("SettingsPanel.qml").toString()
    }

    // The graph histories survive a shell restart: a timer stores them, and
    // the file is read back at startup (restoreHistories shifts the samples by
    // the time the shell was down).
    FileView {
        id: historyFile

        path: root.stateDir + "/history.json"
        printErrors: false
        onLoaded: {
            try {
                const data = JSON.parse(text());

                Yassm.SystemMetrics.restoreHistories(data);

                if (Array.isArray(data.gpu)) {
                    root.gpuHistory = data.gpu.map(Number).filter(Number.isFinite);
                }
            } catch (error) {
                // A truncated or outdated file is simply ignored.
            }
        }
    }

    Timer {
        interval: 15000
        running: true
        repeat: true

        onTriggered: {
            const snapshot = Yassm.SystemMetrics.historySnapshot();

            snapshot.gpu = root.gpuHistory;
            Quickshell.execDetached(["timeout", "5", "bash", root.historyScriptPath, JSON.stringify(snapshot)]);
        }
    }

    // One line per alert with what it is about, and at most one line per kind
    // every ten minutes: a flag that flaps used to fill the log with the same
    // word over and over.
    property var alertLoggedAt: ({})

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
            battery: "battery health " + String(Math.round(metrics.batteryHealth)) + "%"
        };
    }

    Timer {
        interval: 5000
        running: true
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
                battery: metrics.batteryHealthAlert
            };
            const logged = root.alertLoggedAt || {};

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

            root.alertLoggedAt = logged;
        }
    }

    IpcHandler {
        target: root.moduleName

        function open(): void {
            root.open();
        }
        function close(): void {
            root.close();
        }
        function toggle(): void {
            root.togglePanel();
        }
        function show(): void {
            root.open();
        }
        function hide(): void {
            root.close();
        }
    }

    Component.onCompleted: {
        root.detectGpuIfNeeded();
        root.syncMetricsSubscriptions();
        btopCheck.running = true;
        htopCheck.running = true;
        pingCheck.running = true;
    }
    Component.onDestruction: root.releaseMetricsSubscriptions()
    onShowGpuChanged: root.detectGpuIfNeeded()
    onShowCpuChanged: root.syncMetricsSubscriptions()
    onShowMemoryChanged: root.syncMetricsSubscriptions()
    onShowSwapChanged: root.syncMetricsSubscriptions()
    onShowLoadChanged: root.syncMetricsSubscriptions()
    onShowNetChanged: root.syncMetricsSubscriptions()
    onShowTempChanged: root.syncMetricsSubscriptions()
    onShowDiskChanged: root.syncMetricsSubscriptions()
    onShowAlertsChanged: root.syncMetricsSubscriptions()
    onShowUptimeChanged: root.syncMetricsSubscriptions()
    onShowExtendedChanged: root.syncMetricsSubscriptions()
    Connections {
        target: Yassm.SystemMetrics

        function onNetworkInterfaceChanged() {
            // A tooltip left open across a link change must fetch the new
            // LAN/WAN addresses instead of keeping the previous link's.
            if (root.hoveredSegment.indexOf("net") === 0 || (root.desktopActive && root.desktopModule.indexOf("net") === 0)) {
                Yassm.SystemMetrics.refreshNetworkDetails(root.showExtended);
            }
        }

        function onNetworkDetailsInvalidated() {
            if (root.hoveredSegment.indexOf("net") === 0 || (root.desktopActive && root.desktopModule.indexOf("net") === 0)) {
                Yassm.SystemMetrics.refreshNetworkDetails(root.showExtended);
            }
        }
    }

    onHoveredSegmentChanged: root.syncMetricsSubscriptions()
}
