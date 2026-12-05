pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib" as Yassm
import "lib/Graph.js" as Graph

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
    readonly property string settingsSnapshotPath: decodeURIComponent(Qt.resolvedUrl("save-settings.sh").toString().replace("file://", ""))
    readonly property string windowSizeScriptPath: decodeURIComponent(Qt.resolvedUrl("apply-window-size.sh").toString().replace("file://", ""))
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

    readonly property string sectionMark: "\u0001"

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

    function sensorIsHidden(key) {
        return root.hiddenSensors.indexOf(String(key)) >= 0;
    }

    // Names the user gave to sensors, keyed like hiddenSensors. An empty entry
    // means "use the driver label".
    readonly property var sensorNames: {
        const stored = root.setting("sensorNames", {});

        return stored && typeof stored === "object" ? stored : {};
    }

    function sensorDisplayName(key, fallback) {
        const stored = root.sensorNames[String(key)];
        const value = stored === undefined || stored === null ? "" : String(stored).trim();

        // Control characters drive the tooltip formatting: a name must never
        // smuggle one in, and 30 characters keep the column reasonable.
        return value === "" ? String(fallback) : value.replace(/[\u0000-\u001F\u007F]/g, " ").slice(0, 30);
    }

    function masked(text, all) {
        const value = String(text);

        return root.maskAddresses ? value.replace(all === true ? /./g : /[0-9]/g, "•") : value;
    }
    readonly property string centeredMark: "\u0002"
    readonly property string boldMark: "\u0003"
    // Runs between these two control characters are drawn dimmer than the
    // rest of their line: the per-core frequency, for example.
    readonly property string dimMark: "\u0004"
    readonly property string dimEndMark: "\u0005"
    // Fainter than dim: the section rules, which must not compete with the
    // text around them.
    readonly property string faintMark: "\u0008"
    readonly property string faintEndMark: "\u0009"
    // Runs between these two are drawn in a smaller font: a column caption.
    readonly property string smallMark: "\u0006"
    readonly property string smallEndMark: "\u0007"

    readonly property var tooltipContent: {
        if (!root.hoveredSegment) {
            return {
                title: "",
                lines: []
            };
        }

        const text = root.moduleTooltip(root.hoveredSegment);
        const index = text.indexOf("\n");
        const title = (index < 0 ? text : text.slice(0, index)).replace(/\u00A0+$/, "");
        const body = index < 0 ? "" : text.slice(index + 1);
        const lines = [];

        if (body !== "") {
            const raw = body.split("\n");

            for (let i = 0; i < raw.length; i++) {
                const line = raw[i];
                const heading = line.startsWith(root.sectionMark) || line.startsWith(root.centeredMark);
                const bold = !heading && line.startsWith(root.boldMark);

                lines.push({
                    text: heading || bold ? line.slice(1).replace(/\u00A0+$/, "") : line,
                    heading: heading,
                    bold: bold
                });
            }
        }

        return {
            title: title,
            lines: lines
        };
    }

    onTooltipContentChanged: root.syncTooltipModel()

    // The shell injects `settings` after this component is created, so the
    // snapshot waits for the first real value and for the derived properties
    // (slowInterval and friends) to catch up with it.
    onSettingsChanged: settingsSnapshotTimer.restart()

    Timer {
        id: settingsSnapshotTimer

        interval: 300
        repeat: false

        onTriggered: root.saveSettingsSnapshot(root.settingsEntry())
    }

    ListModel {
        id: tooltipLineModel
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

    function sectionRuleChar() {
        if (root.sectionRuleStyle === "dots") {
            return "·";
        }

        return root.sectionRuleStyle === "dashed" ? "╌" : "─";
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

    // Size of the floating windows opened on click. Hyprland applies it, so
    // the value is written to a rule fragment by apply-window-size.sh.
    readonly property int windowWidth: Math.max(400, Math.min(4000, Math.round(Number(setting("windowWidth", 1600)) || 1600)))
    readonly property int windowHeight: Math.max(300, Math.min(3000, Math.round(Number(setting("windowHeight", 1000)) || 1000)))

    // A failed run puts the previous size back: apply-window-size.sh restores
    // the Hyprland configuration and reloads it, so the settings follow here
    // and the settings panel says the change did not happen. Only one run at a
    // time: a second change waits for the first to report its outcome, so a
    // new run can never interrupt a write before its rollback.
    property var pendingWindowSize: null
    property var queuedWindowSize: null
    property bool windowSizeBusy: false
    property bool windowSizeError: false

    // A pinned tooltip stays open when the pointer leaves, until the pin is
    // clicked again.
    property bool tooltipPinned: false
    readonly property bool barHovered: root.tooltipTracker ? root.tooltipTracker.containsMouse : false

    // hyprland.lua is never written by the widget: the panel only says whether
    // the one line that loads the fragment is there.
    property bool windowRulesChecked: false
    property bool windowRulesLinked: false

    function checkWindowRules() {
        windowRulesCheck.command = ["bash", root.windowSizeScriptPath, "--check"];
        windowRulesCheck.running = false;
        windowRulesCheck.running = true;
    }

    function applyWindowSize(width, height) {
        const nextWidth = Math.max(400, Math.min(4000, Math.round(width)));
        const nextHeight = Math.max(300, Math.min(3000, Math.round(height)));

        if (root.windowSizeBusy) {
            root.queuedWindowSize = {
                width: nextWidth,
                height: nextHeight
            };
            return;
        }

        root.pendingWindowSize = {
            width: nextWidth,
            height: nextHeight,
            previousWidth: root.windowWidth,
            previousHeight: root.windowHeight
        };
        root.windowSizeBusy = true;
        root.windowSizeError = false;
        root.updateSetting("windowWidth", nextWidth);
        root.updateSetting("windowHeight", nextHeight);

        windowSizeProcess.command = ["bash", root.windowSizeScriptPath, String(nextWidth), String(nextHeight)];
        windowSizeProcess.running = true;
    }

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
    function userSummaryLine(selfValue, rootValue, otherValue, memory) {
        // Both lines read in percent: of the total CPU for the fast sampler,
        // of the total RAM for the RSS sums.
        const valueWidth = 6;
        const labelWidth = 7;
        const totalRamKb = Number(Yassm.SystemMetrics.memoryTotalKb);
        const format = function (value) {
            if (!memory) {
                return value.toFixed(1) + "%";
            }

            return (totalRamKb > 0 ? 100 * value / totalRamKb : 0).toFixed(1) + "%";
        };
        const column = function (label, value) {
            return Yassm.I18n.t(label).padEnd(labelWidth) + format(value).padStart(valueWidth);
        };
        const parts = [column("group.you", selfValue), column("group.root", rootValue), column("group.others", otherValue)];

        return parts.join("  ");
    }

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
    function tooltipWidth(title, lines) {
        const visible = function (text) {
            return String(text).replace(/[\u0001-\u0009]/g, "").replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]/g, "_").length;
        };
        let width = visible(title || "");

        for (let i = 0; i < lines.length; i++) {
            width = Math.max(width, visible(lines[i]));
        }

        return width;
    }

    // Every graph is the same width, in pixels of the tooltip font: the
    // content decides the rest, and the graph is centred in it. The character
    // count is rounded to a multiple of five so the five minutes and the
    // minute ruler divide evenly.
    readonly property int graphWidthPx: 250
    readonly property int graphWidthChars: Math.max(10, Math.round(graphWidthPx / Math.max(1, tooltipMetrics.advanceWidth) / 5) * 5)

    // Direction of the last third of the window against the third before it:
    // 1 rising, -1 falling, 0 steady. Rates are compared relatively, so a
    // quiet disk and a busy one use the same threshold.
    function historyTrend(history) {
        return Graph.historyTrend(history, Math.max(2, Math.round(60000 / Math.max(250, Yassm.SystemMetrics.fastIntervalMs))));
    }

    function graphScaleText(value, unit) {
        const number = Number(value);

        if (!Number.isFinite(number) || number <= 0) {
            return "";
        }

        if (unit === "rate") {
            return String(Yassm.Format.formatRate(number)).replace(/^\s+/, "") + "iB/s";
        }

        return String(Math.round(number)).padStart(3, " ") + " " + unit;
    }

    // Splice the braille graph in at `index`. The five-minute window stays the
    // same everywhere, and so does the width, so a minute looks the same in
    // every tooltip.
    function insertGraph(lines, index, history, title, forcedScale, logScale, secondHistory, baseline, windowSamples, unit) {
        const width = root.graphWidthChars;
        const window = Math.max(2, Math.round(Number(windowSamples) || Yassm.SystemMetrics.historyLength));
        const graph = root.brailleGraph(history, 4, width, forcedScale, logScale, secondHistory, baseline, window);

        if (graph.length === 0) {
            return;
        }

        // Section title like the other blocks: a glyph, a label and the trend
        // of the window.
        const trend = root.historyTrend(history);
        const arrow = trend > 0 ? "↗" : (trend < 0 ? "↘" : "→");

        lines.splice(index, 0, root.centeredMark + root.iconGraph + " " + Yassm.I18n.t("head.trend") + " " + arrow);

        // The top of the scale, at the left of the plot in its margin, dimmed
        // like the ruler: the same width as the graph, so nothing moves.
        const scale = root.graphScaleText(graph.topValue, unit || "");
        let offset = 1;

        if (scale !== "") {
            lines.splice(index + offset, 0, root.centeredMark + root.dimMark + scale.padEnd(width) + root.dimEndMark);
            offset += 1;
        }

        for (let i = 0; i < graph.length; i++) {
            lines.splice(index + offset + i, 0, root.centeredMark + graph[i]);
        }

        // The dim markers are control characters: the ruler takes the visible
        // width, or it would grow and shift as the second series appears.
        const visibleWidth = graph[0].replace(/[\u0001-\u0009]/g, "").length;

        lines.splice(index + offset + graph.length, 0, root.centeredMark + root.dimMark + root.graphRuler(visibleWidth) + root.dimEndMark);
        lines.splice(index + offset + graph.length + 1, 0, "");
    }

    // Time ruler under a graph: one tick per minute across the five-minute
    // window, from -5m to 0m, in both cases. It is exactly as wide as the
    // graph, so it never widens the tooltip.
    function graphRuler(widthChars) {
        return Graph.graphRuler(widthChars);
    }

    function brailleGraph(history, textRows, widthChars, forcedScale, logScale, secondHistory, baseline, windowSamples) {
        const values0 = history || [];
        const second0 = secondHistory || [];
        const split = secondHistory !== undefined;
        const rows = Math.max(1, Math.min(6, Math.round(textRows) || 3));
        const glyphs = Math.max(8, Math.min(120, Math.round(Number(widthChars) || 30)));
        const columns = glyphs * 2;

        if (!root.showGraphs || values0.length < 2) {
            return [];
        }

        const samples = Math.max(2, Math.round(Number(windowSamples) || Yassm.SystemMetrics.historyLength));
        const levels = rows * 4;
        const leftDots = [0x01, 0x02, 0x04, 0x40];
        const rightDots = [0x08, 0x10, 0x20, 0x80];
        const values = [];

        // Oldest on the left, newest on the right; the first seconds of a
        // session leave the left of the graph empty.
        const pad = Math.max(0, samples - values0.length);

        for (let i = 0; i < pad; i++) {
            values.push(0);
        }

        for (let i = Math.max(0, values0.length - samples); i < values0.length; i++) {
            values.push(Number(values0[i]) || 0);
        }

        // Second series (download vs upload): the column is the sum, the run
        // colour says which half dominates in that glyph.
        const other = [];

        for (let i = 0; i < pad; i++) {
            other.push(0);
        }

        for (let i = Math.max(0, second0.length - samples); i < second0.length; i++) {
            other.push(Number(second0[i]) || 0);
        }

        for (let i = 0; i < values.length; i++) {
            if (split) {
                values[i] += other[i];
            }
        }

        // Absolute: one dot row is 100 / (rows * 4) percent, so the graph reads
        // as a level. Auto: the scale follows the peak of the window, rounded
        // up to the next 10 %, so a quiet machine still shows its variations.
        let scale = 100;
        const fixed = Number(forcedScale);
        const floor = Number(baseline) > 0 ? Number(baseline) : 0;
        let peak = 0;

        for (let i = 0; i < values.length; i++) {
            peak = Math.max(peak, values[i]);
        }

        if (logScale !== true && Number.isFinite(fixed) && fixed > 0) {
            scale = fixed;
        } else if (logScale !== true && root.graphScale === "auto") {
            scale = Math.max(10, Math.ceil(peak / 10) * 10);
        }
        // Rates use a logarithmic scale: a fixed 64 KiB/s floor and a ceiling
        // at the next power of two above the peak, so one row is always a
        // constant factor and the background traffic stays visible under a
        // burst. Percentages keep the linear scales above.
        let logFloor = 0;
        let logSpan = 0;

        if (logScale === true) {
            logFloor = 64;

            const top = Math.pow(2, Math.ceil(Math.log2(Math.max(peak, logFloor * 2))));

            logSpan = Math.log2(top / logFloor);
        }

        const levelFor = function (value) {
            if (logFloor > 0) {
                if (!(value > 0)) {
                    return 0;
                }

                return Math.max(0, Math.min(levels, (Math.log2(Math.max(value, logFloor)) - Math.log2(logFloor)) / logSpan * levels));
            }

            // A baseline lifts the bottom of the scale: temperatures never
            // start at 0 °C, so a 20-100 °C window uses the whole height.
            return (Math.max(0, value - floor)) / Math.max(1, scale - floor) * levels;
        };
        // One glyph column covers several samples. Take the peak of the bucket
        // instead of one sample: at five minutes a column is about four
        // seconds, and picking a single sample made spikes appear, vanish and
        // come back as the mapping drifted.
        const bucketPeak = function (index) {
            return Graph.bucketPeak(values, other, index, samples, columns, split);
        };;
        const out = [];

        for (let row = 0; row < rows; row++) {
            let text = "";
            let dimmed = false;

            for (let glyph = 0; glyph < glyphs; glyph++) {
                let mask = 0;
                let downDots = 0;
                let upDots = 0;

                for (let column = 0; column < 2; column++) {
                    const bucket = bucketPeak(glyph * 2 + column);
                    const filled = levelFor(bucket.total);
                    // The first series is the bottom of the stack, the second
                    // one sits on top of it.
                    const downLevel = split ? levelFor(bucket.down) : 0;
                    const dots = column === 0 ? leftDots : rightDots;

                    for (let dot = 0; dot < 4; dot++) {
                        // Level counted from the bottom of the whole graph;
                        // dot 0 is the top row of the glyph.
                        const level = (rows - 1 - row) * 4 + (3 - dot);

                        if (level < filled) {
                            mask |= dots[dot];

                            if (split) {
                                if (level < downLevel) {
                                    downDots++;
                                } else {
                                    upDots++;
                                }
                            }
                        }
                    }
                }

                // A glyph is dimmed when the second series (the top of the
                // stack) provides most of its dots: the graph reads as two
                // bars, the bottom one normal and the top one dimmed.
                const dim = split && upDots > downDots;

                if (dim !== dimmed) {
                    text += dim ? root.dimMark : root.dimEndMark;
                    dimmed = dim;
                }

                text += String.fromCharCode(0x2800 + mask);
            }

            if (dimmed) {
                text += root.dimEndMark;
            }

            out.push(text);
        }

        // The top of the scale rides on the returned rows: a QML property
        // written here would be a binding loop inside tooltipContent.
        out.topValue = logFloor > 0 ? logFloor * Math.pow(2, logSpan) : scale;

        return out;
    }

    TextMetrics {
        id: tooltipMetrics

        font.family: Style.font.family
        font.pixelSize: Style.font.body
        text: " "
    }

    function processTable(entries, memory) {
        let nameWidth = 0;
        let valueWidth = 0;
        const rows = [];

        for (let i = 0; i < entries.length; i++) {
            const name = entries[i].name;
            const value = memory ? Yassm.Format.formatKib(entries[i].value) : entries[i].value.toFixed(1) + "%";

            nameWidth = Math.max(nameWidth, name.length);
            valueWidth = Math.max(valueWidth, value.length);
            rows.push({
                name: name,
                value: value,
                owner: entries[i].uid === undefined ? "" : Yassm.SystemMetrics.userName(entries[i].uid)
            });
        }

        return {
            rows: rows,
            nameWidth: nameWidth,
            valueWidth: valueWidth
        };
    }

    function appendTableRows(lines, table, nameWidth, valueWidth) {
        const nw = nameWidth === undefined ? table.nameWidth : nameWidth;
        const vw = valueWidth === undefined ? table.valueWidth : valueWidth;

        for (let i = 0; i < table.rows.length; i++) {
            const row = table.rows[i];
            // The owner trails the value, dimmed and ragged, so the name and
            // value columns keep the alignment of the block above.
            const owner = row.owner ? root.dimMark + "  " + row.owner + root.dimEndMark : "";

            lines.push(row.name.padEnd(nw) + "  " + row.value.padStart(vw) + owner);
        }
    }

    // Split a line on the dim/small markers so the tooltip can draw each run
    // side by side without losing the monospace column layout. Markers nest:
    // a caption can be both dim and small.
    function splitRuns(text) {
        const source = String(text || "");
        const runs = [];
        let buffer = "";
        let dim = false;
        let small = false;
        let faint = false;

        for (let i = 0; i < source.length; i++) {
            const character = source.charAt(i);

            if (character === root.dimMark || character === root.dimEndMark || character === root.smallMark || character === root.smallEndMark || character === root.faintMark || character === root.faintEndMark) {
                if (buffer !== "") {
                    runs.push({
                        text: buffer,
                        dim: dim,
                        small: small,
                        faint: faint
                    });
                    buffer = "";
                }

                if (character === root.dimMark) {
                    dim = true;
                } else if (character === root.dimEndMark) {
                    dim = false;
                } else if (character === root.smallMark) {
                    small = true;
                } else if (character === root.smallEndMark) {
                    small = false;
                } else if (character === root.faintMark) {
                    faint = true;
                } else {
                    faint = false;
                }

                continue;
            }

            buffer += character;
        }

        if (buffer !== "") {
            runs.push({
                text: buffer,
                dim: dim,
                small: small,
                faint: faint
            });
        }

        return runs;
    }

    // A line carries rich runs when it holds one of the run markers.
    function hasRuns(text) {
        const source = String(text || "");

        return source.indexOf(root.dimMark) >= 0 || source.indexOf(root.smallMark) >= 0 || source.indexOf(root.faintMark) >= 0;
    }

    function coreEntry(label, value, labelWidth, frequency, frequencyWidth) {
        const percent = Math.max(0, Math.min(100, Math.round(Number(value) || 0)));
        let entry = String(label).padStart(labelWidth || 2, " ") + " " + String(percent).padStart(3, " ") + "%";

        if (frequencyWidth > 0) {
            const mhz = Number(frequency);
            const text = Number.isFinite(mhz) && mhz > 0 ? String(Math.round(mhz)).padStart(frequencyWidth) : "--".padStart(frequencyWidth);

            // No parentheses: two spaces then the MHz value, right-aligned in
            // a shared field so the "MHz" column stays put on every core. The
            // clock is secondary information, so it is drawn dimmer.
            entry += root.dimMark + "  " + text + " MHz" + root.dimEndMark;
        }

        return entry;
    }

    // "original -> <zip icon> compressed (ratio)", starting at the left edge
    // of the tooltip. Both sizes keep a 9-character field so the arrow, the
    // icon and the ratio stay in their columns when a value grows.
    // Sensor labels often end with "Temp"/"Temperature", which the value
    // column already says in °C. Drop that word (and a leading one), but keep
    // the raw label when nothing meaningful is left ("temp", "temp1").
    // Under 1 MiB a zram/zswap figure is noise: the tooltip reports 0 instead
    // of "0.4 MiB", and the row is treated as empty.
    function compressionLine(originalKb, compressedKb) {
        const original = Yassm.Format.snapSwapKb(originalKb);
        const compressed = Yassm.Format.snapSwapKb(compressedKb);
        const ratio = compressed > 0 ? original / compressed : 0;

        return Yassm.Format.formatKib(original).padEnd(9, " ") + " →  " + root.iconZip + " " + Yassm.Format.formatKib(compressed).padStart(9, " ") + (ratio > 0 ? " (" + ratio.toFixed(2) + ":1)" : "");
    }

    function batteryStateLabel(status) {
        switch (status) {
        case "Charging":
            return Yassm.I18n.t("battery.charging");
        case "Discharging":
            return Yassm.I18n.t("battery.discharging");
        case "Full":
            return Yassm.I18n.t("battery.full");
        case "Not charging":
            return Yassm.I18n.t("battery.not_charging");
        case "Empty":
            return Yassm.I18n.t("battery.empty");
        case "Pending charge":
            return Yassm.I18n.t("battery.pending_charge");
        case "Pending discharge":
            return Yassm.I18n.t("battery.pending_discharge");
        default:
            return status || Yassm.I18n.t("battery.unknown");
        }
    }

    function batteryPowerArrow() {
        const status = Yassm.SystemMetrics.batteryStatus;

        if (status === "Discharging") {
            return "↓";
        }

        if (status === "Charging") {
            return "↑";
        }

        return "";
    }

    function installAgeDays() {
        const epoch = Yassm.SystemMetrics.installEpoch;

        if (!(epoch > 0)) {
            return -1;
        }

        return Math.max(0, Math.floor((Date.now() / 1000 - epoch) / 86400));
    }

    function formatInstallAge(days) {
        return days + " " + Yassm.I18n.plural("uptime.days", days);
    }

    // Installation age and date belong to the extended data: they are static
    // facts about the machine, not part of the live uptime reading.
    function installRows(bootLabel) {
        const metrics = Yassm.SystemMetrics;
        const ageDays = root.installAgeDays();
        const ageLabel = Yassm.I18n.t("uptime.age");
        const dateLabel = Yassm.I18n.t("uptime.date");
        const updateLabel = Yassm.I18n.t("uptime.update");
        const width = Math.max(bootLabel.length, ageLabel.length, dateLabel.length, updateLabel.length);
        const lines = [];

        if (ageDays >= 0) {
            lines.push(ageLabel.padEnd(width) + " : " + root.formatInstallAge(ageDays));
        }

        // Dates are reference data, not a live reading: dimmed like the other
        // secondary rows.
        lines.push(root.dimWhen(dateLabel.padEnd(width) + " : " + (metrics.installDate !== "" ? metrics.installDate : Yassm.I18n.t("common.unknown")), true));
        lines.push(root.dimWhen(updateLabel.padEnd(width) + " : " + (metrics.updateDate !== "" ? metrics.updateDate : Yassm.I18n.t("common.unknown")), true));

        return {
            width: width,
            lines: lines
        };
    }

    // Wrap a finished tooltip line in the dim markers when it carries no
    // usable reading (zeros, a "--" placeholder): the row should recede
    // instead of looking like a measurement.
    function dimWhen(text, dim) {
        return dim ? root.dimMark + text + root.dimEndMark : text;
    }

    function singlePressureRows(ten, sixty, threeHundred) {
        const labels = ["10s", "60s", "300s"];
        const values = [ten, sixty, threeHundred].map(function (value) {
            return Number(value || 0).toFixed(1) + "%";
        });
        // Fixed columns: PSI values never shift when a digit appears.
        const valueWidth = 6;

        return labels.map(function (label, index) {
            const line = label.padStart(4) + "  " + values[index].padStart(valueWidth);

            return root.dimWhen(line, values[index] === "0.0%");
        });
    }

    function pressureRows(someTen, someSixty, someThreeHundred, fullTen, fullSixty, fullThreeHundred) {
        const labels = ["10s", "60s", "300s"];
        const some = [someTen, someSixty, someThreeHundred].map(function (value) {
            return Number(value || 0).toFixed(1) + "%";
        });
        const full = [fullTen, fullSixty, fullThreeHundred].map(function (value) {
            return Number(value || 0).toFixed(1) + "%";
        });
        const labelWidth = 4;
        // Fixed columns: PSI values never shift when a digit appears.
        const valueWidth = 6;

        const lines = ["".padEnd(labelWidth) + "  " + "some".padStart(valueWidth) + "  " + "full".padStart(valueWidth)];

        for (let i = 0; i < labels.length; i++) {
            const line = labels[i].padStart(labelWidth) + "  " + some[i].padStart(valueWidth) + "  " + full[i].padStart(valueWidth);

            lines.push(root.dimWhen(line, some[i] === "0.0%" && full[i] === "0.0%"));
        }

        return lines;
    }

    // minWidth reserves room for a line that only shows up once its data
    // arrives (the owner split needs two CPU samples), so the bubble opens at
    // its final width instead of growing a second later.
    function tooltipBlock(title, body, minWidth) {
        const lines = body.split("\n");

        // Control markers and surrogate pairs do not occupy cells: measuring the
        // raw string length made a dimmed line count two characters more than
        // it draws, which widened the whole bubble.
        function visibleLength(text) {
            return text.replace(/[\u0001-\u0009]/g, "").replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]/g, "_").length;
        }

        let width = Math.max(visibleLength(title), Number(minWidth) || 0);

        for (let i = 0; i < lines.length; i++) {
            width = Math.max(width, visibleLength(lines[i]));
        }

        function padLine(line) {
            // NBSP padding keeps every line the same width, so the bar's
            // centered Text lines up their left edges in a monospace font.
            const visible = visibleLength(line);

            if (line.startsWith(root.centeredMark)) {
                const body = line.slice(1);

                // Section titles become a dim rule across the bubble, like the
                // alerts report's sections. The graph rows (braille), its
                // dimmed scale and the minute ruler stay centred: they are the
                // plot, not a title.
                const plotted = body.startsWith(root.dimMark) || /^[\u2800-\u28FF]/.test(body);

                if (root.sectionRules && !plotted && width - visible >= 4) {
                    const ruleChar = root.sectionRuleChar();
                    const rule = width - visible - 2;
                    const left = Math.floor(rule / 2);
                    const right = rule - left;
                    const before = left > 0 ? root.faintMark + ruleChar.repeat(left) + root.faintEndMark + " " : "";
                    const after = right > 0 ? " " + root.faintMark + ruleChar.repeat(right) + root.faintEndMark : "";

                    return root.centeredMark + before + body + after;
                }

                const indent = Math.max(0, Math.floor((width - visible) / 2));

                return root.centeredMark + "\u00A0".repeat(indent) + body + "\u00A0".repeat(Math.max(0, width - indent - visible));
            }

            return line + "\u00A0".repeat(Math.max(0, width - visible));
        }

        const padded = [padLine(title.toUpperCase())];

        for (let i = 0; i < lines.length; i++) {
            padded.push(padLine(lines[i]));
        }

        return padded.join("\n");
    }

    // Width of the mounts block the last time it was built with the network
    // rows: a fresh shell has no NAS rows yet, and the bubble should still
    // open at the width it will have once they land.
    property int mountsWidth: 0

    function mountsTooltip() {
        const local = Yassm.SystemMetrics.mounts || [];
        const network = Yassm.SystemMetrics.networkMounts || [];
        const mounts = local.concat(network).sort(function (left, right) {
            return left.target < right.target ? -1 : (left.target > right.target ? 1 : 0);
        });

        if (mounts.length === 0) {
            return tooltipBlock(Yassm.I18n.t("title.disk"), Yassm.I18n.t("common.unavailable"));
        }

        let targetWidth = 0;
        let usedWidth = 0;
        let totalWidth = 0;
        let percentWidth = 0;
        const rows = [];

        for (let i = 0; i < mounts.length; i++) {
            const target = mounts[i].target;
            const used = Yassm.Format.formatBytesAsGib(mounts[i].usedBytes);
            const total = Yassm.Format.formatBytesAsGib(mounts[i].totalBytes);
            const percent = "(" + mounts[i].percent + "%)";

            targetWidth = Math.max(targetWidth, target.length);
            usedWidth = Math.max(usedWidth, used.length);
            totalWidth = Math.max(totalWidth, total.length);
            percentWidth = Math.max(percentWidth, percent.length);
            rows.push({
                target: target,
                used: used,
                total: total,
                percent: percent
            });
        }

        const metrics = Yassm.SystemMetrics;
        const usage = [root.centeredMark + root.iconDisk + " " + Yassm.I18n.t("head.usage")];

        for (let i = 0; i < rows.length; i++) {
            usage.push(rows[i].target.padEnd(targetWidth) + "  " + rows[i].used.padStart(usedWidth) + " / " + rows[i].total.padStart(totalWidth) + " " + rows[i].percent.padStart(percentWidth));
        }

        // Rates first: they are the live reading, the mount table is the slow
        // reference below it.
        const lines = [];

        if (root.showExtended) {
            lines.push(root.centeredMark + root.iconSwap + " " + Yassm.I18n.t("head.io"));
            lines.push("R" + Yassm.Format.formatRateField(metrics.diskReadKib) + "  W" + Yassm.Format.formatRateField(metrics.diskWriteKib));
            lines.push("");
        }

        for (let i = 0; i < usage.length; i++) {
            lines.push(usage[i]);
        }

        if (root.showExtended) {
            lines.push("");
            lines.push(root.centeredMark + root.iconLoadHigh + " " + Yassm.I18n.t("head.pressure"));

            const pressure = pressureRows(metrics.ioPressure10, metrics.ioPressure60, metrics.ioPressure300, metrics.ioPressureFull10, metrics.ioPressureFull60, metrics.ioPressureFull300);

            for (let i = 0; i < pressure.length; i++) {
                lines.push(pressure[i]);
            }

            lines.push("");
            lines.push(root.centeredMark + root.iconProc + " " + Yassm.I18n.t("head.proc_user"));

            const nameWidth = 15;
            // Same fixed 12-character rate field as the NET tooltip, so the
            // unit stays put when a process crosses a unit or gains a digit.
            const rateWidth = 12;
            // name + "  R" + rate + "  W" + rate.
            const processWidth = nameWidth + rateWidth * 2 + 6;

            if (root.diskProcesses.length === 0) {
                // Keep the row width so the bubble does not shrink when the
                // last active process goes idle. Non-breaking spaces are not
                // trimmed from the end of the line. Dimmed like the kernel
                // row: there is nothing to report right now.
                lines.push(root.dimMark + Yassm.I18n.t("common.no_io").padEnd(processWidth + 1, "\u00A0") + root.dimEndMark);
            } else {
                for (let i = 0; i < root.diskProcesses.length; i++) {
                    const entry = root.diskProcesses[i];
                    const name = entry.name.length > nameWidth ? entry.name.slice(0, nameWidth - 1) + "…" : entry.name;

                    // Trailing NBSP: Qt drops trailing spaces when measuring a
                    // line, so without it a short rate narrowed the whole bubble
                    // once real data replaced the "No I/O" placeholder.
                    lines.push(name.padEnd(nameWidth) + "  R" + Yassm.Format.formatRateField(entry.read / 1024) + "  W" + Yassm.Format.formatRateField(entry.write / 1024) + "\u00A0");
                }
            }
        }

        // Throughput graph: a rate has no 0-100 % meaning and is bursty, so it
        // is drawn on a logarithmic scale (see brailleGraph).
        root.insertGraph(lines, 0, Yassm.SystemMetrics.diskReadHistory || [], Yassm.I18n.t("title.disk"), 0, true, Yassm.SystemMetrics.diskWriteHistory || [], undefined, undefined, "rate");

        // Fixed width: reserved from the last full build, so the first frame
        // of a fresh shell is already as wide as the rows that follow.
        const visible = function (text) {
            return text.replace(/[\u0001-\u0009]/g, "").replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]/g, "_").length;
        };
        let width = visible(Yassm.I18n.t("title.disk"));

        for (let i = 0; i < lines.length; i++) {
            width = Math.max(width, visible(lines[i]));
        }

        // Written outside the tooltip evaluation: assigning it here made Qt
        // report a binding loop on tooltipContent (one warning per start).
        if (network.length > 0 && root.mountsWidth !== width) {
            Qt.callLater(function () {
                root.mountsWidth = width;
            });
        }

        return tooltipBlock(Yassm.I18n.t("title.disk"), lines.join("\n"), root.mountsWidth);
    }

    function syncTooltipModel() {
        const lines = root.tooltipContent.lines;

        while (tooltipLineModel.count > lines.length) {
            tooltipLineModel.remove(tooltipLineModel.count - 1);
        }

        for (let i = 0; i < lines.length; i++) {
            if (i >= tooltipLineModel.count) {
                tooltipLineModel.append({
                    lineText: "",
                    lineHeading: false,
                    lineBold: false
                });
            }

            tooltipLineModel.setProperty(i, "lineText", lines[i].text);
            tooltipLineModel.setProperty(i, "lineHeading", lines[i].heading);
            tooltipLineModel.setProperty(i, "lineBold", lines[i].bold);
        }
    }

    // The GPU block holds the power reading only when the GPU exposes one;
    // without it, "usage" describes the single row it has.
    function gpuSectionTitle(rowCount) {
        return Yassm.I18n.t(Number(rowCount) > 1 ? "gpu.consumption" : "gpu.usage");
    }

    function moduleTooltip(key) {
        const metrics = Yassm.SystemMetrics;

        if (key === "load") {
            // Load average on the left, CPU-normalised percentage on the
            // right. Both columns are fixed so the tooltip never jitters.
            const loads = [metrics.load1, metrics.load5, metrics.load15];
            const labels = [" 1 min ", " 5 min ", "15 min "];
            const cores = Math.max(1, Number(metrics.nproc) || 1);
            const lines = [];
            const loadGraphAt = 0;

            lines.push(root.centeredMark + root.iconLoadHigh + " " + Yassm.I18n.t("head.data"));

            for (let i = 0; i < loads.length; i++) {
                const percent = Math.round(100 * Number(loads[i]) / cores);
                const text = labels[i] + Yassm.Format.formatLoad(loads[i]) + " → " + String(percent).padStart(3, " ") + "%";

                // The one-minute value is the live reading; the averages are
                // context and stay in the background.
                lines.push(root.dimWhen(text, i > 0));
            }

            root.insertGraph(lines, loadGraphAt, Yassm.SystemMetrics.loadHistory, Yassm.I18n.t("title.load"), 0, false, undefined, undefined, undefined, "%");

            return tooltipBlock(Yassm.I18n.t("title.load"), lines.join("\n"));
        }

        if (key === "memory") {
            const labels = [Yassm.I18n.t("row.total"), Yassm.I18n.t("row.used"), Yassm.I18n.t("row.available")];
            const values = [Yassm.Format.formatKibAsGib(metrics.memoryTotalKb), Yassm.Format.formatKibAsGib(metrics.memoryUsedKb), Yassm.Format.formatKibAsGib(metrics.memoryAvailableKb)];
            const dims = [false, false, false];

            if (root.showExtended) {
                labels.push(Yassm.I18n.t("row.cache"));
                values.push(Yassm.Format.formatKibAsGib(metrics.memoryCacheKb));
                dims.push(false);
                // Buffer and Shared close the block, dimmed: both are parts of
                // the cache pool, not totals of their own.
                labels.push(Yassm.I18n.t("row.buffer"));
                values.push(Yassm.Format.formatKibAsGib(metrics.memoryBuffersKb));
                dims.push(true);
                labels.push(Yassm.I18n.t("row.shared"));
                values.push(Yassm.Format.formatKibAsGib(metrics.memorySharedKb));
                dims.push(true);
            }
            const showKernel = root.showExtended && metrics.kernelTotalKb > 0;
            const table = processTable(root.processMemory, true);
            const kernelValue = showKernel ? Yassm.Format.formatKib(metrics.kernelTotalKb) : "";
            // Fixed columns: the process list follows the bar refresh and the
            // values must not shift when the longest name or value changes.
            const nameWidth = 15;
            const valueWidth = 10;

            const lines = [];

            if (root.processMemory.length > 0) {
                lines.push(root.centeredMark + root.iconUser + " " + Yassm.I18n.t("head.usage"));
                lines.push(root.userSummaryLine(root.processMemorySelfKb, root.processMemoryRootKb, root.processMemoryOtherKb, true));
                lines.push("");
            }

            // The graph opens the tooltip: the usage split reads under it.
            const memoryGraphAt = 0;

            lines.push(root.centeredMark + root.iconMemory + " " + Yassm.I18n.t("head.data"));

            // htop does not use MemAvailable: it subtracts MemFree, Buffers,
            // Cached and SReclaimable, then adds Shmem back. Shows next to the
            // kernel's "used" figure so the two definitions can be compared.
            const htopUsedKb = Math.max(0, metrics.memoryTotalKb - metrics.memoryFreeKb - metrics.memoryCacheKb - metrics.memoryBuffersKb + metrics.memorySharedKb);

            const htopText = Yassm.Format.formatKibAsGib(htopUsedKb);

            if (root.showExtended) {
                // Tiny caption centred over the extra column's value: the
                // padding stays in the body font, only "htop" is small, so the
                // position is exact.
                const columnStart = nameWidth + 2 + valueWidth + 2;
                const captionPad = columnStart + valueWidth - htopText.length + Math.floor((htopText.length - 4) / 2);

                lines.push("".padEnd(captionPad) + root.dimMark + root.smallMark + "htop" + root.smallEndMark + root.dimEndMark);
            }

            for (let i = 0; i < labels.length; i++) {
                const base = labels[i].padEnd(nameWidth) + "  " + values[i].padStart(valueWidth);

                if (root.showExtended && i === 1) {
                    // Only the htop number is dim on the "used" row.
                    lines.push(base + root.dimMark + "  " + htopText.padStart(valueWidth) + root.dimEndMark);
                } else {
                    lines.push(root.dimWhen(base, dims[i]));
                }
            }

            if (root.showExtended) {
                lines.push("");
                lines.push(root.centeredMark + root.iconLoadHigh + " " + Yassm.I18n.t("head.pressure"));

                const pressure = pressureRows(metrics.memoryPressure10, metrics.memoryPressure60, metrics.memoryPressure300, metrics.memoryPressureFull10, metrics.memoryPressureFull60, metrics.memoryPressureFull300);

                for (let i = 0; i < pressure.length; i++) {
                    lines.push(pressure[i]);
                }
            }

            if (showKernel || root.processMemory.length > 0) {
                lines.push("");
                lines.push(root.centeredMark + root.iconProc + " " + Yassm.I18n.t("head.proc"));
            }

            if (showKernel) {
                lines.push(root.boldMark + root.dimMark + Yassm.I18n.t("row.kernel").padEnd(nameWidth) + "  " + kernelValue.padStart(valueWidth) + root.dimEndMark);
            }

            if (root.processMemory.length > 0) {
                appendTableRows(lines, table, nameWidth, valueWidth);
            }

            root.insertGraph(lines, memoryGraphAt, Yassm.SystemMetrics.memoryHistory, Yassm.I18n.t("title.ram"), 0, false, undefined, undefined, undefined, "%");

            return tooltipBlock(Yassm.I18n.t("title.ram"), lines.join("\n"), root.userSummaryLine(0, 0, 0, true).length);
        }

        if (key === "swap") {
            const devices = metrics.swapDevices || [];
            const totalPercent = metrics.swapTotalKb > 0 ? Math.round(100 * metrics.swapUsedKb / metrics.swapTotalKb) : 0;
            const lines = [];
            const swapGraphAt = 0;

            if (root.showExtended && devices.length > 0) {
                let nameWidth = 0;
                let usedWidth = 0;
                let totalWidth = 0;
                const rows = [];

                for (let i = 0; i < devices.length; i++) {
                    const device = devices[i];
                    const usedText = Yassm.Format.formatKibAsGib(device.usedKb);
                    const totalText = Yassm.Format.formatKibAsGib(device.sizeKb);
                    const percent = device.sizeKb > 0 ? Math.round(100 * device.usedKb / device.sizeKb) : 0;

                    nameWidth = Math.max(nameWidth, device.name.length);
                    usedWidth = Math.max(usedWidth, usedText.length);
                    totalWidth = Math.max(totalWidth, totalText.length);
                    rows.push({
                        name: device.name,
                        used: usedText,
                        total: totalText,
                        percent: String(percent)
                    });
                }

                lines.push(root.centeredMark + root.iconSwap + " " + Yassm.I18n.t("head.devices"));

                for (let i = 0; i < rows.length; i++) {
                    const row = rows[i];

                    // Same "name : value" shape as the other tooltips; the
                    // name field keeps every colon on one column.
                    lines.push(row.name.padEnd(nameWidth) + " : " + row.used.padStart(usedWidth) + " / " + row.total.padStart(totalWidth) + " (" + row.percent + "%)");
                }
            } else {
                lines.push(Yassm.Format.formatKibAsGib(metrics.swapUsedKb) + " / " + Yassm.Format.formatKibAsGib(metrics.swapTotalKb) + " (" + totalPercent + "%)");
            }

            if (!root.showExtended) {
                root.insertGraph(lines, swapGraphAt, metrics.swapTotalKb > 0 ? Yassm.SystemMetrics.swapHistory : [], Yassm.I18n.t("title.swap"), 0, false, undefined, undefined, undefined, "%");

                return tooltipBlock(Yassm.I18n.t("title.swap"), lines.join("\n"));
            }

            const zramEntries = [];
            let zramDevices = 0;

            for (let i = 0; i < devices.length; i++) {
                const device = devices[i];

                if (!device.zram) {
                    continue;
                }

                const base = device.name.split("/").pop();
                const stats = metrics.zramStats ? metrics.zramStats[base] : null;

                if (!stats) {
                    continue;
                }

                zramDevices++;

                // Under 1 MiB means nothing is really stored: the row is not
                // worth a line, and the section says "Empty" instead.
                if (!(Yassm.Format.snapSwapKb(stats.compressedKb) > 0)) {
                    continue;
                }

                // Same shape as zswap. mem_used_total is what the device
                // really costs in RAM and is within a few percent of the
                // compressed size, so it stands in for it.
                zramEntries.push({
                    name: base,
                    text: compressionLine(stats.originalKb, stats.memKb)
                });
            }

            if (zramEntries.length > 0) {
                lines.push("");
                lines.push(root.centeredMark + root.iconMemory + " " + Yassm.I18n.t("head.zram"));

                for (let i = 0; i < zramEntries.length; i++) {
                    // With a single zram the name adds nothing; keep it only
                    // when several devices need to be told apart.
                    const prefix = zramEntries.length > 1 ? zramEntries[i].name + ": " : "";

                    lines.push(prefix + zramEntries[i].text);
                }
            } else if (zramDevices > 0) {
                lines.push("");
                lines.push(root.centeredMark + root.iconMemory + " " + Yassm.I18n.t("head.zram"));
                lines.push(root.dimMark + Yassm.I18n.t("swap.empty") + root.dimEndMark);
            }

            // zswap is enabled: report its data, or a single dimmed "Empty".
            if (metrics.hasZswap) {
                lines.push("");
                lines.push(root.centeredMark + root.iconZip + " " + Yassm.I18n.t("head.zswap"));

                if (Yassm.Format.snapSwapKb(metrics.zswapCompressedKb) > 0) {
                    lines.push(compressionLine(metrics.zswapOriginalKb, metrics.zswapCompressedKb));
                } else {
                    lines.push(root.dimMark + Yassm.I18n.t("swap.empty") + root.dimEndMark);
                }
            }

            root.insertGraph(lines, swapGraphAt, metrics.swapTotalKb > 0 ? Yassm.SystemMetrics.swapHistory : [], Yassm.I18n.t("title.swap"), 0, false, undefined, undefined, undefined, "%");

            return tooltipBlock(Yassm.I18n.t("title.swap"), lines.join("\n"));
        }

        if (key === "disk") {
            return mountsTooltip();
        }

        if (key === "cpu") {
            const cores = metrics.corePercents || [];
            const lines = [];

            // Hidden until the first pair of snapshots lands: before that the
            // split is a meaningless row of zeros.
            if (root.processCpu.length > 0) {
                lines.push(root.centeredMark + root.iconUser + " " + Yassm.I18n.t("head.usage"));
                lines.push(root.userSummaryLine(root.processCpuSelf, root.processCpuRoot, root.processCpuOther, false));
                lines.push("");
            }

            // The graph opens the tooltip: the usage split reads under it.
            const graphAt = 0;

            if (cores.length > 0) {
                lines.push(root.centeredMark + root.iconCpu + " " + Yassm.I18n.t("head.cores"));

                const frequencies = root.showExtended ? (metrics.coreFreqMhz || []) : [];
                let frequencyWidth = 0;

                for (let i = 0; i < frequencies.length; i++) {
                    const mhz = Number(frequencies[i]);

                    if (Number.isFinite(mhz) && mhz > 0) {
                        frequencyWidth = Math.max(frequencyWidth, String(Math.round(mhz)).length);
                    }
                }

                // Two columns fit up to 20 cores; beyond that, add columns so
                // the tooltip never grows past 10 rows.
                const columns = Math.max(2, Math.ceil(cores.length / 10));
                const rows = Math.ceil(cores.length / columns);
                const labelWidth = cores.length >= 100 ? 3 : 2;

                for (let row = 0; row < rows; row++) {
                    const cells = [];

                    for (let column = 0; column < columns; column++) {
                        const index = column * rows + row;

                        if (index < cores.length) {
                            cells.push(coreEntry(String(index + 1), cores[index], labelWidth, frequencies[index], frequencyWidth));
                        }
                    }

                    lines.push(cells.join("     "));
                }
            }

            if (root.showExtended) {
                lines.push("");
                lines.push(root.centeredMark + root.iconLoadHigh + " " + Yassm.I18n.t("head.pressure"));

                const pressure = singlePressureRows(metrics.cpuPressure10, metrics.cpuPressure60, metrics.cpuPressure300);

                for (let i = 0; i < pressure.length; i++) {
                    lines.push(pressure[i]);
                }
            }

            const table = processTable(root.processCpu, false);
            const showKernel = root.showExtended;
            const kernelValue = showKernel ? metrics.kernelPercent.toFixed(1) + "%" : "";
            const nameWidth = 15;
            const valueWidth = 6;

            if (showKernel || root.processCpu.length > 0) {
                if (lines.length > 0) {
                    lines.push("");
                }

                lines.push(root.centeredMark + root.iconProc + " " + Yassm.I18n.t("head.proc"));

                if (showKernel) {
                    lines.push(root.boldMark + root.dimMark + Yassm.I18n.t("row.kernel").padEnd(nameWidth) + "  " + kernelValue.padStart(valueWidth) + root.dimEndMark);
                }

                if (root.processCpu.length > 0) {
                    appendTableRows(lines, table, nameWidth, valueWidth);
                }
            }

            root.insertGraph(lines, graphAt, Yassm.SystemMetrics.cpuHistory, Yassm.I18n.t("title.cpu"), 0, false, undefined, undefined, undefined, "%");

            return tooltipBlock(Yassm.I18n.t("title.cpu"), lines.join("\n"), root.userSummaryLine(0, 0, 0, false).length);
        }

        if (key === "gpu") {
            const headRows = [
                {
                    label: Yassm.I18n.t("gpu.usage"),
                    value: gpu === null ? Yassm.I18n.t("common.unavailable") : Math.round(gpu) + "%",
                    dim: gpu === null
                }
            ];

            if (root.gpuKind === "agx") {
                headRows.push({
                    label: Yassm.I18n.t("gpu.power"),
                    value: root.gpuPowerMw > 0 ? (root.gpuPowerMw / 1000).toFixed(1) + " W" : "--",
                    dim: true
                });
            }

            // Memory is its own block: driver-side allocations and the buffers
            // the applications asked for ("objects").
            const memoryRows = [];

            if (root.gpuMemoryPath !== "") {
                memoryRows.push({
                    label: Yassm.I18n.t("gpu.objects"),
                    value: root.gpuMemUserKb > 0 ? Yassm.Format.formatKib(root.gpuMemUserKb) : "--",
                    dim: !(root.gpuMemUserKb > 0)
                });
                memoryRows.push({
                    label: Yassm.I18n.t("gpu.driver"),
                    value: root.gpuMemKernelKb > 0 ? Yassm.Format.formatKib(root.gpuMemKernelKb) : "--",
                    dim: true
                });
            }

            // One label column for both blocks, so every colon lines up.
            let gpuLabelWidth = 0;

            for (let i = 0; i < headRows.length; i++) {
                gpuLabelWidth = Math.max(gpuLabelWidth, headRows[i].label.length);
            }

            for (let i = 0; i < memoryRows.length; i++) {
                gpuLabelWidth = Math.max(gpuLabelWidth, memoryRows[i].label.length);
            }

            const lines = [];
            const gpuGraphAt = 0;

            lines.push(root.centeredMark + root.iconGpu + " " + root.gpuSectionTitle(headRows.length));

            for (let i = 0; i < headRows.length; i++) {
                lines.push(root.dimWhen(headRows[i].label.padEnd(gpuLabelWidth) + " : " + headRows[i].value, headRows[i].dim === true));
            }

            if (memoryRows.length > 0) {
                lines.push("");
                lines.push(root.centeredMark + root.iconMemory + " " + Yassm.I18n.t("gpu.memory"));

                for (let i = 0; i < memoryRows.length; i++) {
                    lines.push(root.dimWhen(memoryRows[i].label.padEnd(gpuLabelWidth) + " : " + memoryRows[i].value, memoryRows[i].dim === true));
                }
            }

            root.insertGraph(lines, gpuGraphAt, gpu === null ? [] : root.gpuHistory, Yassm.I18n.t("title.gpu"), 0, false, undefined, undefined, root.gpuHistoryLength, "%");

            return tooltipBlock(Yassm.I18n.t("title.gpu"), lines.join("\n"));
        }

        if (key === "net" || key === "netDown" || key === "netUp" || key === "netOffline") {
            const metrics = Yassm.SystemMetrics;

            if (!metrics.hasNetwork) {
                return tooltipBlock(Yassm.I18n.t("title.net"), Yassm.I18n.t("common.unavailable"));
            }

            const ifaceIcon = metrics.activeWifi ? root.iconWifi : root.iconEthernet;
            const lines = [root.centeredMark + root.iconSwap + " " + Yassm.I18n.t("head.io"), "↓ " + Yassm.Format.formatRateField(metrics.networkRxKib) + "  (" + Yassm.I18n.t("common.session") + " " + Yassm.Format.formatSessionField(metrics.networkRxSessionKb) + ")", "↑ " + Yassm.Format.formatRateField(metrics.networkTxKib) + "  (" + Yassm.I18n.t("common.session") + " " + Yassm.Format.formatSessionField(metrics.networkTxSessionKb) + ")"];

            if (root.showExtended && root.hasPing) {
                const latency = metrics.pingMeasured ? (metrics.pingMs > 0 ? Math.round(metrics.pingMs) + " ms" : "KO") : "--";

                lines.push("");
                lines.push(root.centeredMark + root.iconUptime + " " + Yassm.I18n.t("head.latency"));
                lines.push("omarchy.org · " + latency);
            }

            lines.push("");
            lines.push(root.centeredMark + ifaceIcon + " " + Yassm.I18n.t("head.interface"));

            const ifaceRows = [];

            ifaceRows.push({
                label: Yassm.I18n.t("net.lan_ip"),
                value: metrics.ifaceIpv4 !== "" ? root.masked(metrics.ifaceIpv4) : "--",
                dim: true
            });

            if (root.showExtended) {
                ifaceRows.push({
                    label: Yassm.I18n.t("net.gateway"),
                    value: metrics.gatewayV4 !== "" ? root.masked(metrics.gatewayV4) : "--",
                    dim: true
                });
                const wanFlag = Yassm.Format.countryFlag(metrics.wanCountry);

                ifaceRows.push({
                    label: Yassm.I18n.t("net.wan_ip"),
                    value: metrics.wanIp !== "" ? root.masked(metrics.wanIp) + (wanFlag !== "" ? " " + wanFlag : "") : "--"
                });
            }

            // The interface name only earns its row next to the extended data
            // (gateway, WAN, radio details); with IP LAN and SSID alone it just
            // repeats "wlan0" or "eth0".
            if (root.showExtended) {
                ifaceRows.push({
                    label: Yassm.I18n.t("net.iface"),
                    value: metrics.networkInterface,
                    dim: true
                });
            }

            if (metrics.activeWifi) {
                ifaceRows.push({
                    label: Yassm.I18n.t("net.ssid"),
                    value: metrics.wifiSsid !== "" ? root.masked(metrics.wifiSsid, true) : Yassm.I18n.t("common.hidden_ssid")
                });
            }

            if (root.showExtended && metrics.activeWifi) {
                ifaceRows.push({
                    label: Yassm.I18n.t("net.signal"),
                    value: metrics.wifiLevel < 0 ? Math.round(metrics.wifiLevel) + " dBm" : "--"
                });
                ifaceRows.push({
                    label: Yassm.I18n.t("net.frequency"),
                    value: metrics.wifiFreqMhz > 0 ? Math.round(metrics.wifiFreqMhz) + " MHz" : "--"
                });
            }

            // Keep the colon column stable when extended data is toggled.
            const ifaceLabels = [Yassm.I18n.t("net.lan_ip"), Yassm.I18n.t("net.gateway"), Yassm.I18n.t("net.wan_ip"), Yassm.I18n.t("net.iface"), Yassm.I18n.t("net.ssid"), Yassm.I18n.t("net.signal"), Yassm.I18n.t("net.frequency")];
            let ifaceLabelWidth = 0;

            for (let i = 0; i < ifaceLabels.length; i++) {
                ifaceLabelWidth = Math.max(ifaceLabelWidth, ifaceLabels[i].length);
            }

            // Fixed value column: the addresses and the radio details land a
            // moment after the tooltip opens (ip, route files, WAN lookup,
            // `iw`), and a 15-character IPv4 replacing a two-character "--"
            // used to widen the whole bubble a second later.
            const ifaceValueWidth = 18;

            for (let i = 0; i < ifaceRows.length; i++) {
                const text = ifaceRows[i].label.padEnd(ifaceLabelWidth) + " : " + String(ifaceRows[i].value).padEnd(ifaceValueWidth);

                // "--" means the value is not available on this link (no
                // gateway, WAN lookup pending, radio details off): dim the row
                // instead of letting it read like a real address.
                lines.push(root.dimWhen(text, ifaceRows[i].dim === true || ifaceRows[i].value === "--"));
            }

            root.insertGraph(lines, 0, Yassm.SystemMetrics.netRxHistory, Yassm.I18n.t("title.net"), 0, true, Yassm.SystemMetrics.netTxHistory, undefined, undefined, "rate");

            return tooltipBlock(Yassm.I18n.t("title.net"), lines.join("\n"));
        }

        if (key === "battery") {
            if (!metrics.hasBattery) {
                return tooltipBlock(Yassm.I18n.t("title.battery"), Yassm.I18n.t("common.unavailable"));
            }

            const rows = [];
            const state = batteryStateLabel(metrics.batteryStatus) + " (" + Math.round(metrics.batteryPercent) + "%)";

            rows.push({
                label: Yassm.I18n.t("battery.state"),
                value: state
            });

            let remaining = "--";

            if (metrics.batteryStatus === "Charging" && metrics.batteryTimeToFull > 0) {
                remaining = Yassm.Format.formatDuration(metrics.batteryTimeToFull);
            } else if (metrics.batteryTimeToEmpty > 0) {
                remaining = Yassm.Format.formatDuration(metrics.batteryTimeToEmpty);
            }

            rows.push({
                label: Yassm.I18n.t("battery.remaining_time"),
                value: remaining,
                dim: remaining === "--"
            });

            // Smoothed rate and the runtime it implies: UPower's own estimate
            // is a running average too, and the two rarely agree.
            const averageText = metrics.powerAverageW > 0 ? metrics.powerAverageW.toFixed(1) + " W" : "--";

            rows.push({
                label: Yassm.I18n.t("battery.average"),
                value: averageText,
                dim: averageText === "--"
            });

            const estimateText = metrics.batteryEstimateHours > 0 ? Yassm.Format.formatDuration(metrics.batteryEstimateHours * 3600) : "--";

            rows.push({
                label: Yassm.I18n.t("battery.estimate"),
                value: estimateText,
                dim: estimateText === "--"
            });

            // How long the current state has lasted: charging, on mains, or on
            // battery. The sampler stamps each change, UPower exposes none.
            let since = 0;
            let sinceLabel = "";

            if (metrics.batteryCharging && metrics.batteryChargingSince > 0) {
                since = metrics.batteryChargingSince;
                sinceLabel = Yassm.I18n.t("battery.charging_since");
            } else if (metrics.batteryStateSince > 0) {
                since = metrics.batteryStateSince;
                sinceLabel = Yassm.I18n.t(metrics.batteryPlugged ? "battery.on_mains_since" : "battery.on_battery_since");
            }

            if (since > 0) {
                rows.push({
                    label: sinceLabel,
                    value: Yassm.Format.formatDuration((Date.now() - since) / 1000)
                });
            }

            if (root.showExtended) {
                let power = "--";

                if (Number.isFinite(metrics.batteryPowerW) && Math.abs(metrics.batteryPowerW) >= 0.05) {
                    const arrow = batteryPowerArrow();
                    power = Math.abs(metrics.batteryPowerW).toFixed(1) + " W" + (arrow !== "" ? " " + arrow : "");
                }

                rows.push({
                    label: Yassm.I18n.t("battery.power"),
                    value: power,
                    dim: true
                });
                // The SMC rail covers the whole machine, not just the pack.
                rows.push({
                    label: Yassm.I18n.t("battery.system_power"),
                    value: metrics.systemPowerW > 0 ? metrics.systemPowerW.toFixed(1) + " W" : "--",
                    dim: true
                });

                // Asahi exposes the pack temperature as macsmc_battery; other
                // machines may name the sensor BAT0/battery. Use the hottest
                // sensor whose name mentions "batt".
                let batteryTemperature = null;

                for (let i = 0; i < metrics.temperatures.length; i++) {
                    if (metrics.temperatures[i].sensor.toLowerCase().indexOf("batt") >= 0) {
                        batteryTemperature = metrics.temperatures[i];
                        break;
                    }
                }

                if (batteryTemperature !== null) {
                    rows.push({
                        label: Yassm.I18n.t("battery.temperature"),
                        value: Math.round(batteryTemperature.celsius) + "°C"
                    });
                }

                rows.push({
                    label: Yassm.I18n.t("battery.cycles"),
                    value: metrics.batteryCycles > 0 ? String(metrics.batteryCycles) : "--",
                    dim: true
                });
                rows.push({
                    label: Yassm.I18n.t("battery.health"),
                    value: metrics.batteryHealth > 0 ? Math.round(metrics.batteryHealth) + "%" : "--",
                    dim: true
                });
            }

            let labelWidth = 0;

            for (let i = 0; i < rows.length; i++) {
                labelWidth = Math.max(labelWidth, rows[i].label.length);
            }

            const lines = [];

            lines.push(root.centeredMark + root.iconBatteryFull + " " + Yassm.I18n.t("head.data"));

            for (let i = 0; i < rows.length; i++) {
                const text = rows[i].label.padEnd(labelWidth) + " : " + rows[i].value;

                // A "--" placeholder means "not available right now"; dim the
                // whole row instead of letting it read as a real value.
                lines.push(rows[i].dim ? root.dimMark + text + root.dimEndMark : text);
            }

            const outHistory = Yassm.SystemMetrics.powerOutHistory || [];
            const inHistory = Yassm.SystemMetrics.powerInHistory || [];
            let powerPeak = 0;

            for (let i = 0; i < outHistory.length; i++) {
                powerPeak = Math.max(powerPeak, outHistory[i]);
            }

            for (let i = 0; i < inHistory.length; i++) {
                powerPeak = Math.max(powerPeak, inHistory[i]);
            }

            const powerScale = Math.max(5, Math.ceil(powerPeak / 5) * 5);

            root.insertGraph(lines, 0, outHistory, Yassm.I18n.t("title.battery"), powerScale, false, inHistory, undefined, undefined, "W");

            return tooltipBlock(Yassm.I18n.t("title.battery"), lines.join("\n"));
        }

        if (key === "alerts") {
            const systemUnits = metrics.failedSystemUnits || [];
            const userUnits = metrics.failedUserUnits || [];
            const zombies = metrics.zombieAlerts || [];
            const missingDeps = metrics.missingRequiredDeps || [];
            const lines = [];

            if (missingDeps.length > 0) {
                lines.push(root.centeredMark + root.iconAlert + " " + Yassm.I18n.t("head.missing"));

                for (let i = 0; i < missingDeps.length; i++) {
                    const dep = missingDeps[i];
                    lines.push(dep.name + " — " + Yassm.I18n.t("dep." + dep.name, dep.purpose));
                }
            }

            if (systemUnits.length > 0) {
                lines.push(root.centeredMark + root.iconServer + " " + Yassm.I18n.t("head.systemd"));
                for (let i = 0; i < systemUnits.length; i++) {
                    lines.push(systemUnits[i]);
                }
            }

            if (userUnits.length > 0) {
                if (lines.length > 0) {
                    lines.push("");
                }

                lines.push(root.centeredMark + root.iconUser + " " + Yassm.I18n.t("head.systemd_user"));
                for (let i = 0; i < userUnits.length; i++) {
                    lines.push(userUnits[i]);
                }
            }

            if (zombies.length > 0) {
                if (lines.length > 0) {
                    lines.push("");
                }

                lines.push(root.centeredMark + root.iconGhost + " " + Yassm.I18n.t("head.zombie"));

                // Aligned columns: pid, name, age, then the parent that is not
                // reaping the child, which is the actionable bit.
                //
                // The list is capped: a leak can leave hundreds of zombies, and
                // an unbounded table made the bubble taller than the screen
                // (the popup does not scroll). The oldest come first, so the
                // ones that need attention stay visible.
                const zombieRows = 15;
                const sorted = zombies.slice().sort(function (left, right) {
                    return right.age - left.age;
                });
                const shown = sorted.slice(0, zombieRows);
                let zombiePidWidth = 0;
                let zombieNameWidth = 0;
                let zombieAgeWidth = 0;

                for (let i = 0; i < shown.length; i++) {
                    zombiePidWidth = Math.max(zombiePidWidth, String(shown[i].pid).length);
                    zombieNameWidth = Math.max(zombieNameWidth, String(shown[i].name).length);
                    zombieAgeWidth = Math.max(zombieAgeWidth, Yassm.Format.formatDuration(shown[i].age).length);
                }

                for (let i = 0; i < shown.length; i++) {
                    const zombie = shown[i];

                    lines.push(String(zombie.pid).padStart(zombiePidWidth) + "  " + String(zombie.name).padEnd(zombieNameWidth) + "  " + Yassm.Format.formatDuration(zombie.age).padStart(zombieAgeWidth) + "  ← " + zombie.parentPid + " " + zombie.parentName);
                }

                if (sorted.length > shown.length) {
                    lines.push(root.dimMark + "… " + String(sorted.length - shown.length) + " " + Yassm.I18n.t("alert.more_zombies") + root.dimEndMark);
                }
            }

            if (metrics.diskAlert) {
                if (lines.length > 0) {
                    lines.push("");
                }

                lines.push(root.centeredMark + root.iconDisk + " " + Yassm.I18n.t("head.disk"));
                lines.push(Yassm.I18n.tf("alerts.disk_usage", [Math.round(metrics.diskPercent)]));
            }

            if (metrics.memoryAlert) {
                if (lines.length > 0) {
                    lines.push("");
                }

                lines.push(root.centeredMark + root.iconMemory + " " + Yassm.I18n.t("head.ram"));
                lines.push(Yassm.I18n.tf("alerts.ram_usage", [Math.round(metrics.memoryPercent)]));
            }

            if (metrics.batteryHealthAlert) {
                if (lines.length > 0) {
                    lines.push("");
                }

                lines.push(root.centeredMark + root.iconBatteryEmpty + " " + Yassm.I18n.t("head.battery"));
                lines.push(Yassm.I18n.tf("alerts.battery_health", [Math.round(metrics.batteryHealth)]));
            }

            if (lines.length === 0) {
                lines.push(Yassm.I18n.t("common.no_alerts"));
            }

            return tooltipBlock(Yassm.I18n.t("title.alerts"), lines.join("\n"));
        }

        if (key === "uptime") {
            const bootLabel = Yassm.I18n.t("uptime.boot");
            const install = root.showExtended ? root.installRows(bootLabel) : [];

            if (install.length === 0) {
                return tooltipBlock(Yassm.I18n.t("title.uptime"), bootLabel + " : " + Yassm.Format.formatUptimeLong(metrics.uptimeSeconds));
            }

            const lines = [bootLabel.padEnd(install.width) + " : " + Yassm.Format.formatUptimeLong(metrics.uptimeSeconds)].concat(install.lines);

            return tooltipBlock(Yassm.I18n.t("title.uptime"), lines.join("\n"));
        }

        if (key === "temp") {
            const temperatures = metrics.temperatures || [];
            const fans = metrics.fans || [];

            if (temperatures.length === 0 && fans.length === 0) {
                return tooltipBlock(Yassm.I18n.t("title.sensors"), Yassm.I18n.t("common.unavailable"));
            }

            // One "name : value unit" grid shared by both sections: the colon
            // and the numbers line up from the first sensor to the last fan.
            const tempRows = [];
            const fanRows = [];
            let nameWidth = 0;
            let valueWidth = 0;

            for (let i = 0; i < temperatures.length; i++) {
                if (root.sensorIsHidden(temperatures[i].key)) {
                    continue;
                }

                const name = root.sensorDisplayName(temperatures[i].key, Yassm.Format.cleanSensorName(temperatures[i].sensor));
                const value = temperatures[i].celsius.toFixed(1);

                nameWidth = Math.max(nameWidth, name.length);
                valueWidth = Math.max(valueWidth, value.length);
                tempRows.push({
                    name: name,
                    value: value,
                    celsius: temperatures[i].celsius
                });
            }

            for (let i = 0; i < fans.length; i++) {
                if (root.sensorIsHidden(fans[i].key)) {
                    continue;
                }

                const name = root.sensorDisplayName(fans[i].key, String(fans[i].name));
                const value = String(Math.round(fans[i].rpm));

                nameWidth = Math.max(nameWidth, name.length);
                valueWidth = Math.max(valueWidth, value.length);
                fanRows.push({
                    name: name,
                    value: value,
                    // A fan at 0 rpm is stopped: report it, but keep it out of
                    // the way of the sensors that are actually measuring.
                    dim: !(Number(fans[i].rpm) > 0)
                });
            }


            const lines = [];
            // Units are right-aligned in their own field: "rpm" is one
            // character wider than "°C", so the °C pair slides under it and
            // the "C" and the "m" share a column.
            const unitWidth = Math.max("°C".length, "rpm".length);

            // Every row was hidden in the panel: say so instead of an empty
            // grid, and keep the graph (it still covers all sensors).
            if (tempRows.length === 0 && fanRows.length === 0) {
                lines.push(root.dimMark + Yassm.I18n.t("sensors.none_selected") + root.dimEndMark);
            }

            if (tempRows.length > 0) {
                lines.push(root.centeredMark + root.iconTemp + " " + Yassm.I18n.t("head.temperatures"));

                for (let i = 0; i < tempRows.length; i++) {
                    const text = tempRows[i].name.padEnd(nameWidth) + " : " + tempRows[i].value.padStart(valueWidth) + " " + "°C".padStart(unitWidth);

                    // Cool sensors are context: anything at or below 35 C.
                    lines.push(root.dimWhen(text, tempRows[i].celsius <= 35));
                }
            }

            if (fanRows.length > 0) {
                if (lines.length > 0) {
                    lines.push("");
                }

                lines.push(root.centeredMark + root.iconFan + " " + Yassm.I18n.t("head.fans"));

                for (let i = 0; i < fanRows.length; i++) {
                    const text = fanRows[i].name.padEnd(nameWidth) + " : " + fanRows[i].value.padStart(valueWidth) + " " + "rpm".padStart(unitWidth);

                    lines.push(fanRows[i].dim ? root.dimMark + text + root.dimEndMark : text);
                }
            }

            // Absolute mode frames the graph on the thresholds: ten degrees
            // below warm at the bottom, ten above critical at the top, so the
            // height reads against the colours the bar already uses.
            const tempAuto = root.graphScale === "auto";
            const tempFloor = Math.max(0, root.temperatureWarm - 10);
            const tempTop = Math.min(130, Math.max(tempFloor + 20, root.temperatureCritical + 10));

            root.insertGraph(lines, 0, Yassm.SystemMetrics.tempHistory, Yassm.I18n.t("title.sensors"), tempAuto ? 0 : tempTop, false, undefined, tempAuto ? 0 : tempFloor, undefined, "\u00B0C");

            return tooltipBlock(Yassm.I18n.t("title.sensors"), lines.join("\n"));
        }

        return "";
    }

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
        entry.windowWidth = root.windowWidth;
        entry.windowHeight = root.windowHeight;

        return entry;
    }

    function updateSetting(name, value) {
        const entry = root.settingsEntry();

        entry[name] = value;

        root.settings = entry;

        if (root.bar && root.bar.shell && typeof root.bar.shell.updateEntryInline === "function") {
            root.bar.shell.updateEntryInline(root.moduleName, entry);
        }

        root.saveSettingsSnapshot(entry);
    }

    // Keep a copy of the widget entry outside shell.json: removing the widget
    // from the bar takes its 40-odd settings with it, and nothing in the shell
    // remembers them. restore-settings.sh replays this file. The JSON goes over
    // stdin: arguments are world-readable in /proc, and it carries the click
    // commands.
    property string pendingSettingsSnapshot: ""
    property bool settingsSaveQueued: false

    function saveSettingsSnapshot(entry) {
        root.pendingSettingsSnapshot = JSON.stringify(entry);

        if (settingsSaveProcess.running) {
            root.settingsSaveQueued = true;
            return;
        }

        root.settingsSaveQueued = false;
        settingsSaveProcess.stdinEnabled = true;
        settingsSaveProcess.running = true;
    }

    Process {
        id: settingsSaveProcess

        command: ["bash", root.settingsSnapshotPath]
        stdinEnabled: true

        onStarted: {
            if (stdinEnabled) {
                write(root.pendingSettingsSnapshot);
                root.pendingSettingsSnapshot = "";
                stdinEnabled = false;
            }
        }

        // A change made while the previous snapshot was still being written
        // gets its own run with the latest entry.
        onExited: function (exitCode) {
            if (root.settingsSaveQueued) {
                root.settingsSaveQueued = false;
                settingsSaveProcess.stdinEnabled = true;
                settingsSaveProcess.running = true;
            }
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

        // Battery temperature comes from the same sampler as the Temperature
        // module; keep it running when only Battery (extended) is shown.
        metrics.setTemperatureUser(root, root.showTemp || (root.showExtended && root.showBattery));
        metrics.setDiskUser(root, root.showDisk);
        metrics.setSwapUser(root, root.showSwap);
        metrics.setAlertsUser(root, root.showAlerts);
        metrics.setCpuUser(root, root.showCpu);
        metrics.setMemoryUser(root, root.showMemory);
        metrics.setLoadUser(root, root.showLoad);
        metrics.setNetworkUser(root, root.showNet);
        metrics.setUptimeUser(root, root.showUptime);
        metrics.setPressureUser(root, extended && (root.hoveredSegment === "cpu" || root.hoveredSegment === "memory" || root.hoveredSegment === "disk"));
        // cpu-freq.sh also prints the SMC power rail, which the battery
        // tooltip shows, so it runs for either tooltip.
        metrics.setCpuFreqUser(root, extended && ((root.showCpu && root.hoveredSegment === "cpu") || (root.showBattery && root.hoveredSegment === "battery")));
        metrics.setDiskIoUser(root, extended && root.showDisk && root.hoveredSegment === "disk");
        metrics.setNetworkMountUser(root, root.showDisk && root.hoveredSegment === "disk");
        metrics.setSwapDetailUser(root, extended && root.showSwap && root.hoveredSegment === "swap");
        metrics.setWifiDetailUser(root, extended && root.showNet && root.hoveredSegment.indexOf("net") === 0);
        metrics.setPingUser(root, root.hasPing && extended && root.showNet && root.hoveredSegment.indexOf("net") === 0);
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

    // Writing the rule fragment and reloading Hyprland can fail (unwritable
    // configuration, a rejected rule): the script has already rolled the files
    // back, and the size is restored here so the two stay in step.
    Process {
        id: windowRulesCheck

        command: []

        onExited: function (exitCode, exitStatus) {
            root.windowRulesChecked = true;
            root.windowRulesLinked = exitCode === 0;
        }
    }

    Process {
        id: windowSizeProcess

        command: []

        onExited: function (exitCode, exitStatus) {
            const pending = root.pendingWindowSize;
            const queued = root.queuedWindowSize;

            root.pendingWindowSize = null;
            root.queuedWindowSize = null;
            root.windowSizeBusy = false;

            if (pending && exitCode !== 0) {
                root.windowSizeError = true;
                root.updateSetting("windowWidth", pending.previousWidth);
                root.updateSetting("windowHeight", pending.previousHeight);
            }

            root.checkWindowRules();

            // The change asked for while this one was running goes now.
            if (queued) {
                root.applyWindowSize(queued.width, queued.height);
            }
        }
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
        // The GPU memory breakdown is only read while its tooltip is open.
        interval: root.slowInterval * 1000
        running: root.hoveredSegment === "gpu" && root.gpuMemoryPath !== ""
        repeat: true

        onTriggered: gpuMemoryFile.reload()
    }

    Timer {
        interval: root.gpuSampleInterval
        running: root.showGpu && root.gpuKind !== "none"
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
                            text: root.segmentIcon(metricKey)
                            color: root.segmentIconColor(metricKey)
                            scale: root.segmentIconScale(metricKey)
                            font.family: button.fontFamily
                            font.pixelSize: button.fontSize
                            renderType: Text.NativeRendering
                        }

                        Item {
                            width: Math.max(2, root.iconGap * cellMetrics.advanceWidth)
                            height: 1
                            visible: !root.barVertical && root.segmentValue(metricKey) !== ""
                        }

                        Text {
                            text: root.segmentValue(metricKey)
                            color: root.segmentColor(metricKey)
                            // No usable GPU source: keep the "--%" readable
                            // but dimmed so it reads as unavailable.
                            opacity: metricKey === "gpu" && root.gpu === null ? Yassm.ThemePalette.dimOpacity : 1.0
                            font.family: button.fontFamily
                            font.pixelSize: button.fontSize
                            renderType: Text.NativeRendering
                            visible: !root.barVertical && root.segmentValue(metricKey) !== ""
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

        visible: (root.hoveredSegment !== "" || root.tooltipPinned) && root.segmentVisible(root.hoveredSegment)
        color: "transparent"
        implicitWidth: tooltipBubble.implicitWidth
        implicitHeight: tooltipBubble.implicitHeight

        anchor {
            id: widgetTooltipAnchor

            window: root.QsWindow.window
            adjustment: PopupAdjustment.Slide
            edges: Edges.Top | Edges.Left
            gravity: Edges.Bottom | Edges.Right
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
                widgetTooltipAnchor.rect.x = Math.round(point.x);
                widgetTooltipAnchor.rect.y = Math.round(point.y);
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

            Column {
                id: tooltipColumn

                anchors.centerIn: parent
                spacing: 0

                Text {
                    id: tooltipTitle

                    textFormat: Text.PlainText
                    text: root.tooltipContent.title
                    color: Commons.Color.tooltip.text
                    font.family: button.fontFamily
                    font.pixelSize: Style.font.body
                    font.weight: Font.Bold
                    renderType: Text.NativeRendering
                    bottomPadding: Style.space(2)
                }

                Repeater {
                    model: tooltipLineModel

                    Item {
                        id: tooltipLine

                        required property string lineText
                        required property bool lineHeading
                        required property bool lineBold

                        // Lines with a dim run are drawn as several Texts in a
                        // Row; plain lines stay one Text.
                        readonly property bool split: root.hasRuns(lineText)
                        readonly property color textColor: lineHeading ? Commons.Color.tooltip.text : Commons.Color.muted
                        readonly property var runs: split ? root.splitRuns(lineText) : []

                        implicitWidth: split ? runRow.implicitWidth : plainLine.implicitWidth
                        implicitHeight: split ? runRow.implicitHeight : plainLine.implicitHeight

                        Text {
                            id: plainLine

                            visible: !tooltipLine.split
                            textFormat: Text.PlainText
                            text: tooltipLine.lineText
                            color: tooltipLine.textColor
                            font.family: button.fontFamily
                            font.pixelSize: Style.font.body
                            font.weight: tooltipLine.lineHeading || tooltipLine.lineBold ? Font.Bold : Font.Normal
                            renderType: Text.NativeRendering
                        }

                        Row {
                            id: runRow

                            visible: tooltipLine.split

                            Repeater {
                                model: tooltipLine.runs

                                Text {
                                    required property var modelData

                                    textFormat: Text.PlainText
                                    text: modelData.text
                                    color: modelData.faint ? Qt.rgba(tooltipLine.textColor.r, tooltipLine.textColor.g, tooltipLine.textColor.b, Yassm.ThemePalette.dimOpacity * 0.3) : (modelData.dim ? Qt.rgba(tooltipLine.textColor.r, tooltipLine.textColor.g, tooltipLine.textColor.b, Yassm.ThemePalette.dimOpacity) : tooltipLine.textColor)
                                    font.family: button.fontFamily
                                    font.pixelSize: modelData.small ? Style.font.body * 0.78 : Style.font.body
                                    font.weight: tooltipLine.lineHeading || tooltipLine.lineBold ? Font.Bold : Font.Normal
                                    renderType: Text.NativeRendering
                                }
                            }
                        }
                    }
                }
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
            Quickshell.execDetached(["bash", root.historyScriptPath, JSON.stringify(snapshot)]);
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
                Quickshell.execDetached(["bash", root.alertsLogScriptPath, key, messages[key] || key]);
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
        root.checkWindowRules();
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
            if (root.hoveredSegment.indexOf("net") === 0) {
                Yassm.SystemMetrics.refreshNetworkDetails(root.showExtended);
            }
        }

        function onNetworkDetailsInvalidated() {
            if (root.hoveredSegment.indexOf("net") === 0) {
                Yassm.SystemMetrics.refreshNetworkDetails(root.showExtended);
            }
        }
    }

    onHoveredSegmentChanged: root.syncMetricsSubscriptions()
}
