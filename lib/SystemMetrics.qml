pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import Quickshell.Networking
import "Graph.js" as Graph
import "Sanitize.js" as Sanitize

// One sampler for the whole shell. Every bar widget instance reads this
// singleton, so multi-monitor setups don't duplicate /proc reads or findmnt
// processes.
Singleton {
    id: metrics

    property int fastIntervalMs: 2000
    property int slowIntervalMs: 10000

    property int nproc: 1

    property real cpuPercent: 0
    // One minute of whole-machine CPU, one sample per fast tick: the CPU
    // tooltip draws it as a braille graph. Kept here so the graph is already
    // full when the tooltip opens.
    property var cpuHistory: []
    property var memoryHistory: []
    property var loadHistory: []
    // Disk throughput in KiB/s: rates have no 0-100 % meaning, so the graph
    // picks its own scale.
    property var diskReadHistory: []
    property var diskWriteHistory: []
    // Network throughput in KiB/s, one ring per direction: the graph sums them
    // and dims the glyphs where the upload dominates.
    property var netRxHistory: []
    property var netTxHistory: []
    // Hottest sensor, in °C: the SENSORS tooltip draws it from 0 to 100 °C.
    property var tempHistory: []
    // Battery flow in W, split by direction like the network graph: the power
    // leaving the pack and the power going into it while charging. The machine
    // has its own series (systemPowerHistory) and is not mixed in here.
    property var powerOutHistory: []
    property var powerInHistory: []
    // 15-minute smoothed average of that power, and when it was last updated.
    property real powerAverageW: 0
    property real powerAverageAt: 0
    readonly property real batteryEnergyWh: hasBattery ? (Number(batteryDevice.energy) || 0) : 0
    // UPower `EnergyFull`: the most the pack holds at its present health, in Wh
    // (the design figure, energy-full-design, is not exposed by Quickshell).
    readonly property real batteryEnergyCapacityWh: hasBattery ? (Number(batteryDevice.energyCapacity) || 0) : 0
    // Estimated runtime at the smoothed rate; 0 when unknown or plugged.
    readonly property real batteryEstimateHours: !batteryPlugged && batteryEnergyWh > 0 && powerAverageW > 0.5 ? batteryEnergyWh / powerAverageW : 0
    property var swapHistory: []
    // Whole-machine power rails from the SMC: Apple Silicon has no per-CPU
    // power counter. 0 when the platform exposes nothing. The paths come from
    // power-rails.sh and are then read by FileViews, so a rail costs no
    // process per tick.
    property real systemPowerW: 0
    property real systemPowerAt: 0
    property real acInputPowerW: 0
    property var powerRailPaths: ({})
    readonly property bool hasRapl: String(metrics.powerRailPaths.rapl || "") !== ""
        && String(metrics.powerRailPaths.raplMax || "") !== ""
    property real raplPowerW: 0
    property real raplMaxUj: 0
    property real raplEnergyPrevUj: -1
    property real raplEnergyPrevAt: 0
    property bool raplMeasured: false
    readonly property bool hasSystemRail: String(metrics.powerRailPaths.total || "") !== ""
    // The charger input is a machine-wide figure too: when the SMC exposes no
    // total rail, it keeps the segment and the plot alive (never the "Total"
    // row, which stays unavailable).
    readonly property bool hasPowerRail: metrics.hasSystemRail || String(metrics.powerRailPaths.ac || "") !== ""
    property var systemPowerHistory: []
    // Screen and keyboard backlights: brightness-paths.sh finds the sysfs files
    // once, then FileViews read them with no process. A level is a percentage
    // of the device's own maximum; the firmware scale is what the keys step.
    property var brightnessPaths: ({})
    property var brightnessUsers: []
    property bool brightnessDiscovered: false
    readonly property bool brightnessEnabled: brightnessUsers.length > 0
    property real screenBrightnessRaw: 0
    property real screenBrightnessMax: 0
    property real keyboardBrightnessRaw: 0
    property real keyboardBrightnessMax: 0
    readonly property bool hasScreenBrightness: String(metrics.brightnessPaths.screen || "") !== "" && metrics.screenBrightnessMax > 0
    readonly property bool hasKeyboardBrightness: String(metrics.brightnessPaths.keyboard || "") !== "" && metrics.keyboardBrightnessMax > 0
    readonly property bool hasBrightness: metrics.hasScreenBrightness || metrics.hasKeyboardBrightness
    readonly property real screenBrightnessPercent: metrics.hasScreenBrightness ? Math.max(0, Math.min(100, 100 * metrics.screenBrightnessRaw / metrics.screenBrightnessMax)) : 0
    readonly property real keyboardBrightnessPercent: metrics.hasKeyboardBrightness ? Math.max(0, Math.min(100, 100 * metrics.keyboardBrightnessRaw / metrics.keyboardBrightnessMax)) : 0
    // The pack's instantaneous power, read from its own sysfs: upowerd refreshes
    // changeRate on its own cadence, which is too slow for a per-tick graph.
    property real batteryPowerNowW: 0
    readonly property string batteryPowerNowPath: batteryDetailDevice && batteryDetailDevice.nativePath ? "/sys/class/power_supply/" + batteryDetailDevice.nativePath + "/power_now" : ""
    property real kernelPercent: 0
    property var previousCpuTimes: null
    property var corePercents: []
    property var previousCoreTimes: null

    property real memoryPercent: 0
    property real memoryTotalKb: 0
    property real memoryFreeKb: 0
    property real memoryUsedKb: 0
    property real memoryAvailableKb: 0
    property real memoryBuffersKb: 0
    property real memoryCacheKb: 0
    property real memorySharedKb: 0
    property real kernelTotalKb: 0

    property bool hasSwap: false
    property real swapPercent: 0
    property real swapTotalKb: 0
    property real swapUsedKb: 0

    // zswap can be enabled while its pool is empty (after the reclaimed pages
    // were swapped back in); keep the section visible whenever it is active.
    property bool zswapEnabled: false
    property bool hasZswap: zswapEnabled || zswapCompressedKb > 0 || zswapOriginalKb > 0
    property real zswapCompressedKb: 0
    property real zswapOriginalKb: 0

    property var swapDevices: []
    property var zramDevices: []
    property var zramStats: ({})

    property real load1: 0
    property real load5: 0
    property real load15: 0
    readonly property real loadPercent: Math.max(0, 100 * load1 / nproc)
    // Sticky 100 / 120 / 150 % frame of the LOAD graph. It only steps up,
    // once the live load reaches the current ceiling (150 % is the last step).
    property int loadGraphScale: 100

    property real diskPercent: 0
    property var mounts: []
    property var networkMounts: []
    // Selected mount targets from the bar settings: an explicitly checked
    // alias survives deduplication and the sub-1 GiB filter.
    property var mountSelection: ({})
    property var networkMountUsers: []
    readonly property bool networkMountEnabled: networkMountUsers.length > 0

    // One ping at a time, only while a NET tooltip is open.
    property var pingUsers: []
    readonly property bool pingEnabled: pingUsers.length > 0
    property real pingMs: 0
    property bool pingMeasured: false
    // Separate opt-in: the external probe is the only latency request that
    // leaves the machine, and only while a widget that enabled it has NET open.
    property var externalPingUsers: []
    readonly property bool externalPingEnabled: externalPingUsers.length > 0
    property real externalPingMs: 0
    property bool externalPingMeasured: false
    property real diskReadKib: 0
    property real diskWriteKib: 0
    property var diskIoDevices: []
    property var diskDeviceStatus: ({})
    property var diskIoPrevious: null
    property real diskIoPreviousTime: 0

    // GPU: one sampler for the shell. The module and the desktop widget add
    // themselves as users, and the detection is lazy.
    property var gpuUsers: []
    property var gpuActiveUsers: []
    property var gpuMemoryUsers: []
    property var gpuProcUsers: []
    readonly property bool gpuProcEnabled: gpuProcUsers.length > 0
    property var gpuProcessRows: ({})
    // Live runtime-PM gate inputs per card, keyed by the card's sysfs path.
    // A card missing from this map is unknown to the gate (treated as in
    // cooldown by gpu-procs.py).
    property var gpuGateInputs: ({})
    // User-facing cap ("Processes shown"), bound from the bar widget's
    // maxProcesses setting. Both NET and GPU extended process tables follow
    // it instead of fixed row limits.
    property int processLimit: 10
    readonly property bool gpuEnabled: gpuUsers.length > 0
    readonly property bool gpuActive: gpuActiveUsers.length > 0
    readonly property bool gpuMemoryEnabled: gpuMemoryUsers.length > 0
    // Static descriptors from detect-gpu.sh and their live readings. The
    // primary card (largest VRAM, else first usable card) mirrors the legacy
    // single-card properties below for the bar, graph and alerts.
    property var gpuDescriptors: []
    property string gpuDescriptorSignature: ""
    property var gpuState: ({})
    property var gpuCards: []
    property string gpuPrimaryId: "gpu"
    property int gpuDetailNonce: 0
    property real gpuTemperatureC: 0
    property real gpuVramUsedKb: 0
    property real gpuVramTotalKb: 0
    property real gpuPowerW: 0
    property string gpuKind: "none"
    property string gpuPath: ""
    property string gpuCommand: ""
    property string gpuCommandActive: ""
    // Asahi and some DRM drivers expose unified GPU memory in sysfs.
    property string gpuMemoryPath: ""
    property real gpuUmaUsedKb: 0
    property real gpuUmaMaxKb: 0
    property var gpu: null
    property var gpuHistory: []
    // agx_stats: cumulative busy counter, power draw, and the last sample.
    property real gpuBusyNs: -1
    property real gpuBusyAt: 0
    property real gpuPowerMw: 0
    // agx_stats publishes about once a second and costs 0.01 ms to read, so it
    // follows the Fast cadence. The DRM counter and nvidia-smi stay on Slow:
    // one is a wake-up cost, the other spawns a process.
    readonly property int gpuSampleInterval: metrics.gpuKind === "agx" ? fastIntervalMs : slowIntervalMs
    readonly property int gpuHistoryLength: Math.max(2, Math.round(historySeconds * 1000 / Math.max(250, gpuSampleInterval)))
    readonly property string gpuDetectScriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/detect-gpu.sh").toString().replace("file://", ""))
    readonly property string gpuProcScriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/gpu-procs.py").toString().replace("file://", ""))

    property real memoryPressure10: 0
    property real memoryPressure60: 0
    property real memoryPressure300: 0
    property real memoryPressureFull10: 0
    property real memoryPressureFull60: 0
    property real memoryPressureFull300: 0
    property real ioPressure10: 0
    property real ioPressure60: 0
    property real ioPressure300: 0
    property real cpuPressure10: 0
    property real cpuPressure60: 0
    property real cpuPressure300: 0
    property real ioPressureFull10: 0
    property real ioPressureFull60: 0
    property real ioPressureFull300: 0

    // Reference lists: each bar instance registers while a module is enabled.
    // The expensive samplers only run while at least one instance needs them.
    property var temperatureUsers: []
    property var diskUsers: []
    property var swapUsers: []
    property var alertsUsers: []
    property var alertLoggedAt: ({})
    property var cpuUsers: []
    property var memoryUsers: []
    property var loadUsers: []
    property var networkUsers: []
    property var batteryUsers: []
    property var uptimeUsers: []
    property var pressureUsers: []
    property var packagesUsers: []
    property var cpuFreqUsers: []
    property var diskIoUsers: []
    property var swapDetailUsers: []
    property var wifiDetailUsers: []
    property var networkProcUsers: []
    readonly property bool networkProcEnabled: networkProcUsers.length > 0
    property var netSessionUsers: []
    readonly property bool netSessionEnabled: netSessionUsers.length > 0
    property var systemdStatsUsers: []
    readonly property bool systemdStatsEnabled: systemdStatsUsers.length > 0
    property var systemdStats: ({
        system: { serviceActive: -1, serviceRunning: -1, timerActive: -1, timerRunning: -1 },
        user: { serviceActive: -1, serviceRunning: -1, timerActive: -1, timerRunning: -1 }
    })
    property var networkProcRows: []
    property var networkProcPrevious: ({})
    property real networkProcPreviousAt: 0
    readonly property bool temperatureEnabled: temperatureUsers.length > 0
    readonly property bool diskEnabled: diskUsers.length > 0
    readonly property bool swapEnabled: swapUsers.length > 0
    readonly property bool alertsEnabled: alertsUsers.length > 0
    readonly property bool cpuEnabled: cpuUsers.length > 0
    readonly property bool memoryEnabled: memoryUsers.length > 0
    readonly property bool loadEnabled: loadUsers.length > 0
    readonly property bool networkEnabled: networkUsers.length > 0
    readonly property bool batteryEnabled: batteryUsers.length > 0
    readonly property bool uptimeEnabled: uptimeUsers.length > 0
    readonly property bool pressureEnabled: pressureUsers.length > 0
    readonly property bool packagesEnabled: packagesUsers.length > 0
    readonly property bool cpuFreqEnabled: cpuFreqUsers.length > 0
    readonly property bool diskIoEnabled: diskIoUsers.length > 0
    readonly property bool swapDetailEnabled: swapDetailUsers.length > 0
    readonly property bool wifiDetailEnabled: wifiDetailUsers.length > 0
    readonly property bool fastEnabled: cpuEnabled || memoryEnabled || swapEnabled || loadEnabled || networkEnabled

    function withUser(users, widget, enabled) {
        const next = users.filter(function (item) {
            return item !== widget;
        });

        if (enabled) {
            next.push(widget);
        }

        return next;
    }

    function setTemperatureUser(widget, enabled) {
        metrics.temperatureUsers = withUser(metrics.temperatureUsers, widget, enabled);

        if (!metrics.temperatureEnabled) {
            metrics.tempHistory = [];
        }
    }

    function setBrightnessUser(widget, enabled) {
        const wasEnabled = metrics.brightnessEnabled;

        metrics.brightnessUsers = withUser(metrics.brightnessUsers, widget, enabled);

        // Path discovery waits for the first extended POWER consumer; once a
        // profile has been discovered, later hovers just resume the timer.
        if (!wasEnabled && metrics.brightnessEnabled && !metrics.brightnessDiscovered) {
            metrics.refreshBrightnessPaths();
        }
    }

    function setMountSelection(selection) {
        metrics.mountSelection = selection && typeof selection === "object" && !Array.isArray(selection) ? selection : ({});
    }

    function setDiskUser(widget, enabled) {
        metrics.diskUsers = withUser(metrics.diskUsers, widget, enabled);

        if (!metrics.diskEnabled) {
            metrics.diskReadHistory = [];
            metrics.diskWriteHistory = [];
            metrics.diskIoPrevious = null;
            metrics.diskIoPreviousTime = 0;
        }
    }

    function setPingUser(widget, enabled) {
        const wasEnabled = metrics.pingEnabled;

        metrics.pingUsers = withUser(metrics.pingUsers, widget, enabled);

        if (enabled && !wasEnabled) {
            // Show -- until this opening's first reply.
            metrics.pingMeasured = false;
            metrics.pingMs = 0;
        }
    }

    function pingValue(content) {
        // The response line is localised ("time=" / "temps="), but the RTT
        // summary keeps the min/avg/max/mdev layout. Use its average.
        const match = String(content || "").match(/=\s*[0-9]+(?:[.,][0-9]+)?\/([0-9]+(?:[.,][0-9]+)?)\//);

        if (match) {
            const value = Number(match[1].replace(",", "."));

            if (Number.isFinite(value) && value > 0) {
                return value;
            }
        }

        return 0;
    }

    function applyPing(content) {
        metrics.pingMs = metrics.pingValue(content);
        metrics.pingMeasured = true;
    }

    function applyExternalPing(content) {
        metrics.externalPingMs = metrics.pingValue(content);
        metrics.externalPingMeasured = true;
    }

    function setExternalPingUser(widget, enabled) {
        const wasEnabled = metrics.externalPingEnabled;

        metrics.externalPingUsers = withUser(metrics.externalPingUsers, widget, enabled);

        if (enabled && !wasEnabled) {
            metrics.externalPingMeasured = false;
            metrics.externalPingMs = 0;
        } else if (!metrics.externalPingEnabled) {
            metrics.externalPingMeasured = false;
            metrics.externalPingMs = 0;
        }
    }

    function setNetworkMountUser(widget, enabled) {
        const wasEnabled = metrics.networkMountEnabled;

        metrics.networkMountUsers = withUser(metrics.networkMountUsers, widget, enabled);

        if (enabled && !wasEnabled) {
            // Query only when the disk tooltip opens. The previous rows are
            // kept until the scan answers: clearing them made the NAS lines
            // appear a moment after opening, which widened the whole bubble.
            networkMountProcess.running = true;
        } else if (!enabled && !metrics.networkMountEnabled) {
            metrics.networkMounts = [];
        }
    }

    function setSwapUser(widget, enabled) {
        metrics.swapUsers = withUser(metrics.swapUsers, widget, enabled);

        if (!metrics.swapEnabled) {
            metrics.swapHistory = [];
        }
    }

    function setAlertsUser(widget, enabled) {
        metrics.alertsUsers = withUser(metrics.alertsUsers, widget, enabled);
    }

    function setCpuUser(widget, enabled) {
        metrics.cpuUsers = withUser(metrics.cpuUsers, widget, enabled);

        if (!metrics.cpuEnabled) {
            metrics.cpuHistory = [];
        }
    }

    function setMemoryUser(widget, enabled) {
        metrics.memoryUsers = withUser(metrics.memoryUsers, widget, enabled);

        if (!metrics.memoryEnabled) {
            metrics.memoryHistory = [];
        }
    }

    function setLoadUser(widget, enabled) {
        metrics.loadUsers = withUser(metrics.loadUsers, widget, enabled);

        if (!metrics.loadEnabled) {
            metrics.loadHistory = [];
            metrics.loadGraphScale = 100;
        }
    }

    function setNetworkUser(widget, enabled) {
        const wasEnabled = metrics.networkEnabled;

        metrics.networkUsers = withUser(metrics.networkUsers, widget, enabled);

        if (!metrics.networkEnabled) {
            metrics.netRxHistory = [];
            metrics.netTxHistory = [];
        }

        // Do not make the bar wait for the next 5 s tick when NET comes back.
        if (enabled && !wasEnabled) {
            procNetRoute.reload();
            procNetIpv6Route.reload();
        }

        metrics.ensureNetSessionLoaded();
    }

    function setBatteryUser(widget, enabled) {
        const wasEnabled = metrics.batteryEnabled;

        metrics.batteryUsers = withUser(metrics.batteryUsers, widget, enabled);

        // Power rails and RAPL paths are only needed once a POWER consumer
        // exists; in a minimal profile with power unchecked they stay idle.
        if (enabled && !wasEnabled && metrics.batteryEnabled) {
            metrics.refreshPowerRails();
        }

        if (!metrics.batteryEnabled) {
            metrics.powerOutHistory = [];
            metrics.powerInHistory = [];
            metrics.systemPowerHistory = [];
            metrics.raplPowerW = 0;
            metrics.raplMeasured = false;
            metrics.raplEnergyPrevUj = -1;
            metrics.raplEnergyPrevAt = 0;
        }
    }

    function setUptimeUser(widget, enabled) {
        const wasEnabled = metrics.uptimeEnabled;

        metrics.uptimeUsers = withUser(metrics.uptimeUsers, widget, enabled);

        if (enabled && !wasEnabled) {
            procUptime.reload();
        }
    }

    function setGpuUser(widget, enabled) {
        const wasEnabled = metrics.gpuEnabled;

        metrics.gpuUsers = withUser(metrics.gpuUsers, widget, enabled);

        if (!metrics.gpuEnabled) {
            metrics.gpuHistory = [];
        }

        if (enabled && !wasEnabled) {
            metrics.detectGpuIfNeeded();
        }
    }

    // The memory breakdown is only read while a GPU tooltip (or the desktop
    // widget) asks for it, not merely because the GPU module is visible.
    function setGpuActiveUser(widget, enabled) {
        metrics.gpuActiveUsers = withUser(metrics.gpuActiveUsers, widget, enabled);
    }

    function setGpuMemoryUser(widget, enabled) {
        metrics.gpuMemoryUsers = withUser(metrics.gpuMemoryUsers, widget, enabled);
    }

    function setGpuProcUser(widget, enabled) {
        const wasEnabled = metrics.gpuProcEnabled;

        metrics.gpuProcUsers = withUser(metrics.gpuProcUsers, widget, enabled);

        if (enabled && !wasEnabled) {
            metrics.gpuProcessRows = ({});
            metrics.launchGpuProc();
            gpuProcWarmup.restart();
        } else if (!metrics.gpuProcEnabled) {
            metrics.gpuProcessRows = ({});
        }
    }

    function setNetworkProcUser(widget, enabled) {
        const wasEnabled = metrics.networkProcEnabled;

        metrics.networkProcUsers = withUser(metrics.networkProcUsers, widget, enabled);

        if (enabled && !wasEnabled) {
            // Keep the warm rows and baseline: the background sampler fills
            // them before the hover, and the immediate scan refreshes them.
            netProcProcess.running = true;
            netProcWarmup.restart();
        }
    }

    function setPressureUser(widget, enabled) {
        const wasEnabled = metrics.pressureEnabled;

        metrics.pressureUsers = withUser(metrics.pressureUsers, widget, enabled);

        if (enabled && !wasEnabled) {
            memoryPressureFile.reload();
            ioPressureFile.reload();
            cpuPressureFile.reload();
        }
    }

    function setCpuFreqUser(widget, enabled) {
        metrics.cpuFreqUsers = withUser(metrics.cpuFreqUsers, widget, enabled);
    }

    function setDiskIoUser(widget, enabled) {
        const wasEnabled = metrics.diskIoEnabled;

        metrics.diskIoUsers = withUser(metrics.diskIoUsers, widget, enabled);

        // The rate needs two samples: read now, then once more shortly after
        // so the tooltip is not empty during the first detail tick.
        if (enabled && !wasEnabled) {
            // When DISK is collected the fast timer already keeps a recent
            // baseline. Only an otherwise idle disk needs a fresh one.
            if (!metrics.diskEnabled) {
                metrics.diskIoPrevious = null;
                metrics.diskIoPreviousTime = 0;
            }

            procDiskStats.reload();
            diskIoWarmup.restart();
        }
    }

    function setSwapDetailUser(widget, enabled) {
        const wasEnabled = metrics.swapDetailEnabled;

        metrics.swapDetailUsers = withUser(metrics.swapDetailUsers, widget, enabled);

        if (enabled && !wasEnabled) {
            procSwaps.reload();
            zswapEnabledFile.reload();
        }
    }

    function setSystemdStatsUser(widget, enabled) {
        const wasEnabled = metrics.systemdStatsEnabled;

        metrics.systemdStatsUsers = withUser(metrics.systemdStatsUsers, widget, enabled);

        // Load the counts immediately when a LOAD bubble first asks for them;
        // the slow timer refreshes them while it stays open.
        if (enabled && !wasEnabled && !systemdStatsProcess.running) {
            systemdStatsProcess.running = true;
        }
    }

    function applySystemdStats(content) {
        const lines = metrics.boundedLines(content, 65536, 8, 256);
        const unknown = function () {
            return { serviceActive: -1, serviceRunning: -1, timerActive: -1, timerRunning: -1 };
        };
        const next = {
            system: unknown(),
            user: unknown()
        };

        if (!lines) {
            metrics.systemdStats = next;
            return;
        }

        for (let i = 0; i < lines.length; i++) {
            const fields = lines[i].trim().split("\t");

            if (fields.length < 5 || (fields[0] !== "system" && fields[0] !== "user")) {
                continue;
            }

            const values = fields.slice(1, 5).map(function (value) {
                const number = Number(value);

                // A -1 line (or any unreadable count) is unknown, never zero
                // and never carried over from a previous reading.
                return Number.isFinite(number) && number >= 0 ? Math.round(number) : -1;
            });

            next[fields[0]] = {
                serviceActive: values[0],
                serviceRunning: values[1],
                timerActive: values[2],
                timerRunning: values[3]
            };
        }

        metrics.systemdStats = next;
    }

    function ensureNetSessionLoaded() {
        if (metrics.networkEnabled && !metrics.netSessionLoaded && !netSessionProcess.running) {
            netSessionProcess.running = true;
        }
    }

    function setNetSessionUser(widget, enabled) {
        const wasEnabled = metrics.netSessionEnabled;
        const remaining = withUser(metrics.netSessionUsers, widget, false);

        // Flush the session file when the last NET consumer goes away; force
        // the write because network collection may already be disabled. The
        // periodic write timer keeps running while network collection is on.
        if (wasEnabled && !enabled && remaining.length === 0) {
            metrics.saveNetSession(true);
        }

        metrics.netSessionUsers = withUser(metrics.netSessionUsers, widget, enabled);
        metrics.ensureNetSessionLoaded();
    }

    function setWifiDetailUser(widget, enabled) {
        const wasEnabled = metrics.wifiDetailEnabled;

        metrics.wifiDetailUsers = withUser(metrics.wifiDetailUsers, widget, enabled);

        if (enabled && !wasEnabled) {
            procWireless.reload();

            if (metrics.activeWifi) {
                wifiFreqProcess.running = true;
            }
        }
    }

    property string networkInterface: ""
    property string vpnInterface: ""
    property string vpnKind: ""
    readonly property string vpnScriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/vpn-interface.sh").toString().replace("file://", ""))
    property string networkRouteV4: ""
    property string gatewayV4: ""
    property string networkRouteV6: ""
    property real networkRxKib: 0
    property real networkTxKib: 0
    property real networkRxSessionKb: 0
    property real networkTxSessionKb: 0
    // The session totals outlive a shell restart: net-session.sh stores them
    // with the boot id, so a reboot starts the counters from zero again.
    property real netSessionSavedRxKb: 0
    property real netSessionSavedTxKb: 0
    property bool netSessionLoaded: false
    // Set once the persisted baseline has been applied: a repeated load must
    // not add the same totals again.
    property bool netSessionBaselineApplied: false
    readonly property string netSessionScriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/net-session.sh").toString().replace("file://", ""))

    function applyNetSession(content) {
        if (metrics.netSessionBaselineApplied) {
            return;
        }

        const fields = String(content || "").trim().split(/\s+/);

        if (fields.length < 2 || fields[0] === "") {
            return;
        }

        const rx = Number(fields[0]);
        const tx = Number(fields[1]);

        if (Number.isFinite(rx) && Number.isFinite(tx) && rx >= 0 && tx >= 0) {
            // Deltas may already have been credited while the file was being
            // read: add the saved baseline instead of replacing them.
            metrics.networkRxSessionKb += rx;
            metrics.networkTxSessionKb += tx;
            metrics.netSessionSavedRxKb = rx;
            metrics.netSessionSavedTxKb = tx;
            metrics.netSessionBaselineApplied = true;
            metrics.netSessionLoaded = true;
        }
    }

    function saveNetSession(force) {
        if (!metrics.netSessionLoaded || (!metrics.networkEnabled && force !== true)) {
            return;
        }

        if (Math.abs(metrics.networkRxSessionKb - metrics.netSessionSavedRxKb) < 1 && Math.abs(metrics.networkTxSessionKb - metrics.netSessionSavedTxKb) < 1) {
            return;
        }

        metrics.netSessionSavedRxKb = metrics.networkRxSessionKb;
        metrics.netSessionSavedTxKb = metrics.networkTxSessionKb;
        Quickshell.execDetached(["timeout", "3", "bash", metrics.netSessionScriptPath, "write", String(Math.round(metrics.networkRxSessionKb)), String(Math.round(metrics.networkTxSessionKb))]);
    }
    property var networkPrevious: null
    // Owner of the shell process: the process tooltips split their totals
    // between this user, root and everyone else.
    property int selfUid: -1
    property bool selfUidLoaded: false
    property bool userNamesLoaded: false
    // uid → login name, read once from /etc/passwd so the process rows can
    // print their owner. Unknown uids fall back to the number.
    property var userNames: ({})

    function ensureUserNames() {
        if (metrics.userNamesLoaded || passwdProcess.running) {
            return;
        }

        passwdProcess.running = true;
    }

    function applyPasswd(content) {
        metrics.userNamesLoaded = true;
        const lines = metrics.boundedLines(content, 1048576, 65536, 512);

        if (!lines) {
            return;
        }

        const names = {};

        for (let i = 0; i < lines.length; i++) {
            const fields = lines[i].split(":");

            if (fields.length < 4) {
                continue;
            }

            const uid = Number(fields[2]);

            if (Number.isFinite(uid) && fields[0] !== "") {
                names[uid] = fields[0];
            }
        }

        metrics.userNames = names;
    }

    function ensureSelfUid() {
        if (metrics.selfUidLoaded || selfUidProcess.running) {
            return;
        }

        selfUidProcess.running = true;
    }

    function userName(uid) {
        // Unknown owner (the pid table and the stat snapshot are two reads, so
        // a process can be missing from one): print nothing rather than "-1".
        if (!(uid >= 0)) {
            return "";
        }

        const name = metrics.userNames[uid];

        return name ? String(name) : "uid " + String(uid);
    }

    readonly property bool hasNetwork: networkInterface !== ""
    property real wifiLevel: 0

    // Which links are up decides where the default route points. The route
    // files are therefore reloaded when NetworkManager reports a change (a
    // link appearing, disappearing or changing state) instead of every fast
    // tick; the Slow loop re-reads them as a safety net for a route that
    // changed between two links that were already up.
    readonly property string networkLinkKey: {
        const devices = modelValues(Networking.devices);
        const parts = [];

        for (let i = 0; i < devices.length; i++) {
            const device = devices[i];

            if (!device) {
                continue;
            }

            parts.push(String(device.name) + ":" + String(device.state) + ":" + String(device.connected));
        }

        parts.sort();
        return parts.join(",");
    }

    onNetworkLinkKeyChanged: metrics.reloadNetworkRoute()

    function reloadNetworkRoute() {
        if (!metrics.networkEnabled) {
            return;
        }

        procNetRoute.reload();
        procNetIpv6Route.reload();
        if (!vpnInterfaceProcess.running) {
            vpnInterfaceProcess.running = true;
        }
    }

    readonly property var wifiNetwork: {
        const devices = modelValues(Networking.devices);

        for (let i = 0; i < devices.length; i++) {
            const device = devices[i];

            if (!device || device.type !== DeviceType.Wifi) {
                continue;
            }

            const networks = modelValues(device.networks);

            for (let j = 0; j < networks.length; j++) {
                if (networks[j] && networks[j].connected) {
                    return networks[j];
                }
            }
        }

        return null;
    }
    // The link is authoritative while it is up; NetworkManager's network
    // object is only a fallback for the first frame after opening.
    readonly property string wifiSsid: {
        if (metrics.wifiLinkSsid !== "") {
            return metrics.wifiLinkSsid;
        }

        return wifiNetwork && wifiNetwork.name ? String(wifiNetwork.name) : "";
    }

    // The Wi-Fi helpers must follow the interface actually carrying the
    // default route: a laptop can keep a Wi-Fi association while Ethernet is
    // the active link, and then no Wi-Fi value should be read or shown.
    //
    // Only the device list is consulted, not the connected network object:
    // NetworkManager empties and rebuilds that object while roaming, and
    // hanging the whole radio section on it made the SSID and the frequency
    // disappear until the next reload.
    readonly property bool activeWifi: {
        const devices = modelValues(Networking.devices);

        if (metrics.networkInterface === "") {
            return false;
        }

        for (let i = 0; i < devices.length; i++) {
            const device = devices[i];

            if (device && device.type === DeviceType.Wifi && String(device.name) === metrics.networkInterface) {
                return true;
            }
        }

        return false;
    }

    readonly property string wifiFreqScriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/wifi-freq.sh").toString().replace("file://", ""))
    readonly property string wanLookupScriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/wan-lookup.sh").toString().replace("file://", ""))
    property real wifiFreqMhz: 0
    property string wifiLinkSsid: ""
    property real wifiLinkSignal: 0

    // Interface addresses are only fetched while the NET tooltip is open:
    // the LAN address from iproute2, and — only with the opt-in lookup — the
    // public address and country from ipinfo.io.
    property string ifaceIpv4: ""
    // The public address is an opt-in: ipinfo.io is only contacted when a
    // widget registers for it (Settings → Data names the provider).
    // Everything below stays local when the lookup is off.
    property var wanLookupUsers: []
    readonly property bool wanLookupEnabled: wanLookupUsers.length > 0
    property string wanIp: ""
    property string wanCountry: ""
    property real wanIpUpdatedAt: 0

    // Emitted when the cached addresses no longer describe the current link.
    signal networkDetailsInvalidated

    readonly property string diskDevicesScriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/disk-devices.sh").toString().replace("file://", ""))
    readonly property string netProcScriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/net-procs.py").toString().replace("file://", ""))
    readonly property string temperatureScriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/temperature.sh").toString().replace("file://", ""))
    property bool hasTemperature: false
    property real temperatureC: 0
    property var temperatures: []
    property var fans: []

    readonly property string cpuFreqScriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/cpu-freq.sh").toString().replace("file://", ""))
    readonly property string powerRailsScriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/power-rails.sh").toString().replace("file://", ""))
    readonly property string brightnessPathsScriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/brightness-paths.sh").toString().replace("file://", ""))
    property var coreFreqMhz: []
    property real uptimeSeconds: 0
    property string bootId: ""
    // A history file can be read before the boot id is known: keep it aside
    // until the id arrives, then judge the samples against it.
    property var pendingHistory: null

    readonly property string systemdStatsScriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/systemd-stats.sh").toString().replace("file://", ""))
    readonly property string installDateScriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/system-age.sh").toString().replace("file://", ""))
    property string installDate: ""
    property bool installDateLoaded: false
    property string updateDate: ""
    property real installEpoch: 0

    // Package counts: -1 means the tool is not installed, so the tooltip can
    // show a dash instead of a zero that would read as "none".
    readonly property string packagesScriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/packages.sh").toString().replace("file://", ""))
    property int pacmanExplicit: -1
    property int pacmanTotal: -1
    property int pacmanForeign: -1
    property int flatpakUser: -1
    property int flatpakSystem: -1
    property int miseUser: -1
    property int miseSystem: -1
    property int omarchyPluginsEnabled: -1
    property int omarchyPluginsTotal: -1
    // Everything the machine carries, the three package ecosystems and the
    // local Omarchy plugins together; a source that did not answer (-1) is
    // left out rather than counted as zero.
    // Pending upgrades, the three ecosystems together; a source that did not
    // answer (-1) does not count as "up to date".
    readonly property int packagesPending: {
        let total = 0;
        const values = [updatesPacman, updatesFlatpak, updatesMise];

        for (let i = 0; i < values.length; i++) {
            if (values[i] > 0) {
                total += values[i];
            }
        }

        return total;
    }
    readonly property int packagesInstalled: {
        let total = 0;
        let known = false;
        const values = [pacmanTotal, flatpakUser, flatpakSystem, miseUser, miseSystem, omarchyPluginsTotal];

        for (let i = 0; i < values.length; i++) {
            if (values[i] >= 0) {
                total += values[i];
                known = true;
            }
        }

        return known ? total : -1;
    }
    // Pending upgrades per ecosystem: -1 means the check did not answer.
    readonly property string updatesScriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/updates.sh").toString().replace("file://", ""))
    property int updatesPacman: -1
    property int updatesFlatpak: -1
    property int updatesMise: -1
    // The names behind the pending counts, in the order the check reported
    // them (the script bounds each list). They are shown in extended mode.
    property var updatesPacmanNames: []
    property var updatesFlatpakNames: []
    property var updatesMiseNames: []
    // The upgrade check refreshes against the mirrors (`checkupdates`) and
    // asks the mise registries, so it gets a cadence of its own instead of the
    // slow tick: an hour is enough for a count nobody watches second by second,
    // and it keeps the mirrors and the registries out of a 15-minute loop.
    readonly property int updatesIntervalMs: 60 * 60 * 1000
    property real updatesCheckedAt: 0
    property bool updatesRefreshPending: false

    readonly property string depsScriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/deps.sh").toString().replace("file://", ""))
    property var missingDeps: []
    property bool depsChecked: false
    // Settings tooltip system versions, queried once on first use.
    property string kernelVersion: ""
    property string omarchyVersion: ""
    property string waylandVersion: ""
    property string hyprlandVersion: ""
    property string quickshellVersion: ""
    property bool systemVersionsChecked: false
    readonly property var missingRequiredDeps: missingDeps.filter(function (dep) {
        return dep.kind === "required";
    })

    readonly property string alertsScriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/alerts.sh").toString().replace("file://", ""))
    readonly property int alertsIntervalMs: 60000
    property var failedSystemUnits: []
    property var failedUserUnits: []
    property var zombieAlerts: []
    readonly property bool hasSystemFailure: failedSystemUnits.length > 0 || failedUserUnits.length > 0
    readonly property bool hasZombies: zombieAlerts.length > 0
    onBatteryHealthChanged: metrics.updateAlertStates()
    onHasBatteryChanged: metrics.updateAlertStates()
    onDiskEnabledChanged: metrics.updateAlertStates()
    onMemoryEnabledChanged: metrics.updateAlertStates()
    onCpuEnabledChanged: metrics.updateAlertStates()
    onLoadEnabledChanged: metrics.updateAlertStates()
    // The metric alerts share one rule: a threshold from the Bar widgets
    // settings, held for the configured age. `setAlertSettings` pushes them
    // from the bar widget, so a setting change re-evaluates at once. The
    // defaults keep the historical figures (disk/RAM/CPU 95 %, health 20 %).
    property var alertSettings: ({
        disk: 95,
        memory: 95,
        battery: 20,
        cpu: 95,
        load: 95,
        age: 60
    })
    property real diskAlertSince: 0
    property real memoryAlertSince: 0
    property real batteryAlertSince: 0
    property real cpuAlertSince: 0
    property real loadAlertSince: 0
    property bool diskAlert: false
    property bool memoryAlert: false
    // A pack under its health threshold has reached the end of its life:
    // worth an alert even though nothing is failing right now.
    property bool batteryHealthAlert: false
    property bool cpuAlert: false
    property bool loadAlert: false
    readonly property bool hasAlerts: hasSystemFailure || hasZombies || diskAlert || memoryAlert || batteryHealthAlert || cpuAlert || loadAlert

    function setAlertSettings(next) {
        const value = next || {};

        metrics.alertSettings = {
            disk: Number(value.disk) || 95,
            memory: Number(value.memory) || 95,
            battery: Number(value.battery) || 20,
            cpu: Number(value.cpu) || 95,
            cpuMode: value.cpuMode === "core" ? "core" : "machine",
            load: Number.isFinite(Number(value.load)) ? Math.max(0, Math.min(200, Number(value.load))) : 95,
            age: Math.max(0, Number(value.age) || 0)
        };
        metrics.updateAlertStates();
    }

    // One pass over the four metric alerts: start the clock when a condition
    // first holds, clear it when it lets go, and raise the alert once the age
    // is reached. Samples and a one-second timer both call this, so a static
    // reading (battery health) still flips on time.
    function updateAlertStates() {
        const now = Date.now();
        const settings = metrics.alertSettings || {};
        const ageMs = Math.max(0, Number(settings.age) || 0) * 1000;
        const checks = [
            {
                active: metrics.diskEnabled && Number(metrics.diskPercent) >= (Number(settings.disk) || 95),
                since: "diskAlertSince",
                flag: "diskAlert"
            },
            {
                active: metrics.memoryEnabled && Number(metrics.memoryPercent) >= (Number(settings.memory) || 95),
                since: "memoryAlertSince",
                flag: "memoryAlert"
            },
            {
                active: metrics.hasBattery && metrics.batteryHealth > 0 && metrics.batteryHealth <= (Number(settings.battery) || 20),
                since: "batteryAlertSince",
                flag: "batteryHealthAlert"
            },
            {
                active: metrics.cpuEnabled && metrics.accountCpuPercent(metrics.cpuPercent, settings.cpuMode) >= (Number(settings.cpu) || 95),
                since: "cpuAlertSince",
                flag: "cpuAlert"
            },
            {
                active: metrics.loadEnabled && Number(metrics.loadPercent) >= (Number.isFinite(Number(settings.load)) ? Number(settings.load) : 95),
                since: "loadAlertSince",
                flag: "loadAlert"
            }
        ];

        for (let i = 0; i < checks.length; i++) {
            const check = checks[i];
            let since = Number(metrics[check.since]) || 0;

            if (!check.active) {
                since = 0;
            } else if (since <= 0) {
                since = now;
            }

            metrics[check.since] = since;
            metrics[check.flag] = since > 0 && now - since >= ageMs;
        }
    }

    // Quickshell models are untyped from qmllint's point of view; keep the
    // single "values" access here so only one known warning remains.
    function modelValues(model) {
        return model ? model.values : [];
    }

    readonly property var batteryDevice: {
        const display = UPower.displayDevice;

        if (display && display.isPresent && display.isLaptopBattery) {
            return display;
        }

        const devices = modelValues(UPower.devices);

        for (let i = 0; i < devices.length; i++) {
            const device = devices[i];

            if (device && device.isPresent && device.isLaptopBattery) {
                return device;
            }
        }

        return null;
    }
    readonly property bool hasBattery: batteryDevice !== null
    // The battery's own properties are loaded before UPower's aggregate
    // onBattery reading settles; stamping the state before this is true made
    // the stored timestamp restart with the shell.
    readonly property bool batteryReady: batteryDevice !== null && batteryDevice.ready === true
    onBatteryReadyChanged: metrics.readPowerStateIfReady()
    readonly property real batteryPercent: hasBattery ? Math.max(0, Math.min(100, 100 * (Number(batteryDevice.percentage) || 0))) : 0
    readonly property string batteryStatus: hasBattery ? batteryStateName(batteryDevice.state) : ""
    readonly property real batteryTimeToEmpty: hasBattery ? (Number(batteryDevice.timeToEmpty) || 0) : 0
    readonly property real batteryTimeToFull: hasBattery ? (Number(batteryDevice.timeToFull) || 0) : 0
    readonly property real batteryPowerW: hasBattery ? (Number(batteryDevice.changeRate) || 0) : 0
    readonly property bool batteryPlugged: hasBattery && !UPower.onBattery

    // UPower never says when the cable was last (un)plugged, so the change is
    // stamped here and written to the shell state dir; power-state.sh reads it
    // back after a restart.
    readonly property string powerStateScriptPath: decodeURIComponent(Qt.resolvedUrl("../scripts/power-state.sh").toString().replace("file://", ""))
    property real batteryStateSince: 0
    property bool powerStateKnown: false
    property bool powerStatePlugged: false
    property real batteryChargingSince: 0
    property bool chargingStateKnown: false
    property bool chargingStateCharging: false
    property bool bootIdLoaded: false
    property bool powerStateRead: false
    property bool powerStateLoaded: false
    readonly property bool batteryCharging: hasBattery && batteryStatus === "Charging"

    // Read the timestamps once, after the boot id is known and the battery has
    // settled: before that, UPower's default onBattery value looks like a
    // cable change and would stamp "now" over the real time on source.
    function readPowerStateIfReady() {
        if (metrics.powerStateRead || !metrics.bootIdLoaded || !metrics.batteryReady) {
            return;
        }

        metrics.powerStateRead = true;
        powerStateProcess.running = true;
    }

    function persistPowerState() {
        Quickshell.execDetached(["timeout", "3", "bash", metrics.powerStateScriptPath, "write", metrics.powerStatePlugged ? "1" : "0", String(metrics.batteryStateSince), String(metrics.batteryChargingSince)]);
    }

    // The smoothed rate describes the state it was measured in: plugging in,
    // unplugging or starting to charge makes it meaningless, so it restarts
    // from the new state instead of blending a discharge rate into a charge.
    function resetPowerAverage() {
        metrics.powerAverageW = 0;
        metrics.powerAverageAt = 0;
    }

    function notePowerState(plugged) {
        // UPower can emit its first onBattery change before the stored file is
        // read; ignoring it keeps the persisted timestamp.
        if (!metrics.powerStateLoaded) {
            return;
        }

        if (!metrics.powerStateKnown || metrics.powerStatePlugged !== plugged) {
            metrics.batteryStateSince = Date.now();
            metrics.powerStatePlugged = plugged;
            metrics.powerStateKnown = true;
            metrics.resetPowerAverage();
            metrics.persistPowerState();
        }
    }

    function noteChargingState(charging) {
        if (!metrics.powerStateLoaded) {
            return;
        }

        if (!metrics.chargingStateKnown || metrics.chargingStateCharging !== charging) {
            metrics.batteryChargingSince = charging ? Date.now() : 0;
            metrics.chargingStateCharging = charging;
            metrics.chargingStateKnown = true;
            metrics.resetPowerAverage();
            metrics.persistPowerState();
        }
    }

    function applyPowerState(content) {
        const lines = String(content || "").split("\n");
        const values = Object.create(null);

        for (let i = 0; i < lines.length; i++) {
            const fields = lines[i].trim().split(/\s+/);

            if (fields.length === 2) {
                values[fields[0]] = fields[1];
            }
        }

        const storedPlugged = values.plugged === "1";
        const pluggedSince = Number(values.plugged_since) || 0;
        const chargingSince = Number(values.charging_since) || 0;
        const storedBoot = String(values.boot || "");
        const sameBoot = storedBoot !== "" && storedBoot === metrics.bootId;

        // The file is authoritative from here on: the first UPower signals
        // were ignored while it was being read.
        metrics.powerStateLoaded = true;

        // A pack that reports Discharging is on battery even if UPower's
        // aggregate onBattery has not caught up yet.
        const pluggedNow = metrics.batteryStatus === "Discharging" ? false : metrics.batteryPlugged;

        // Only trust the file when it describes the same boot and the state we
        // are in now; a timestamp from before a reboot would span the outage.
        if (!metrics.powerStateKnown && sameBoot && pluggedSince > 0 && storedPlugged === pluggedNow) {
            metrics.batteryStateSince = pluggedSince;
            metrics.powerStatePlugged = storedPlugged;
            metrics.powerStateKnown = true;
        } else {
            metrics.notePowerState(pluggedNow);
        }

        if (!metrics.chargingStateKnown && sameBoot && metrics.batteryCharging && chargingSince > 0) {
            metrics.batteryChargingSince = chargingSince;
            metrics.chargingStateCharging = true;
            metrics.chargingStateKnown = true;
        } else {
            metrics.noteChargingState(metrics.batteryCharging);
        }
    }

    Connections {
        target: UPower

        function onOnBatteryChanged() {
            metrics.notePowerState(!UPower.onBattery);
        }
    }

    Connections {
        target: metrics.batteryDevice

        function onStateChanged() {
            metrics.noteChargingState(metrics.batteryCharging);
        }
    }

    // The aggregate DisplayDevice exposes percentage and power but leaves
    // nativePath and healthPercentage empty; the real battery device carries
    // them, so health and cycle count read from that one.
    readonly property var batteryDetailDevice: {
        const devices = modelValues(UPower.devices);

        for (let i = 0; i < devices.length; i++) {
            const device = devices[i];

            if (device && device.isPresent && device.isLaptopBattery && device.nativePath !== "") {
                return device;
            }
        }

        return batteryDevice;
    }
    readonly property real batteryHealth: batteryDetailDevice ? (Number(batteryDetailDevice.healthPercentage) || 0) : 0
    readonly property string batteryCyclePath: batteryDetailDevice && batteryDetailDevice.nativePath ? "/sys/class/power_supply/" + batteryDetailDevice.nativePath + "/cycle_count" : ""
    property int batteryCycles: 0
    // The pack temperature is the same file upowerd reads for the device's
    // `Temperature`: tenths of a degree Celsius. A FileView gets it for free,
    // where the Quickshell UPower model exposes neither it nor the cycles.
    readonly property string batteryTempPath: batteryDetailDevice && batteryDetailDevice.nativePath ? "/sys/class/power_supply/" + batteryDetailDevice.nativePath + "/temp" : ""
    property real batteryTemperatureC: 0

    function batteryStateName(state) {
        switch (state) {
        case UPowerDeviceState.Charging:
            return "Charging";
        case UPowerDeviceState.Discharging:
            return "Discharging";
        case UPowerDeviceState.FullyCharged:
            return "Full";
        case UPowerDeviceState.Empty:
            return "Empty";
        case UPowerDeviceState.PendingCharge:
            return "Pending charge";
        case UPowerDeviceState.PendingDischarge:
            return "Pending discharge";
        default:
            return "Unknown";
        }
    }

    // The tooltip graphs keep the configured history window (five minutes by
    // default). The number of samples follows the fast tick, so the window
    // stays the chosen duration whatever the interval (1 s, 5 s, ...).
    property int historySeconds: 300
    readonly property int historyLength: Math.max(2, Math.round(historySeconds * 1000 / Math.max(250, fastIntervalMs)))

    // Which module histories a graph surface can use: filled by BarWidget from
    // the visible modules and the bar/desktop graph toggles. Empty means no
    // graph is shown anywhere, so nothing is persisted.
    property var historyModules: ({})

    // One sample per fast tick: the tooltips draw it in braille.
    function setHistoryModules(modules) {
        metrics.historyModules = modules || {};
    }

    // The rings have no timestamps: when the tick or the window changes, old
    // samples cannot be reinterpreted honestly. Start them empty.
    function resetHistoryRanges() {
        metrics.cpuHistory = [];
        metrics.memoryHistory = [];
        metrics.loadHistory = [];
        metrics.diskReadHistory = [];
        metrics.diskWriteHistory = [];
        metrics.netRxHistory = [];
        metrics.netTxHistory = [];
        metrics.tempHistory = [];
        metrics.powerOutHistory = [];
        metrics.powerInHistory = [];
        metrics.systemPowerHistory = [];
        metrics.swapHistory = [];
        metrics.gpuHistory = [];
        metrics.networkPrevious = null;
    }

    onFastIntervalMsChanged: resetHistoryRanges()
    onSlowIntervalMsChanged: resetHistoryRanges()
    onHistorySecondsChanged: resetHistoryRanges()

    // CPU percentages in the two accounting modes: "machine" is a share of
    // every core (0-100 %), "core" counts 100 % per core. The stored metric
    // stays per machine; callers convert only the displayed value.
    function accountCpuPercent(value, mode) {
        const number = Number(value) || 0;
        const cores = Math.max(1, Number(metrics.nproc) || 1);

        return mode === "core" ? number * cores : number;
    }

    function pushHistory(name, value, cap) {
        const entry = Number(value);

        if (!Number.isFinite(entry)) {
            return;
        }

        let minimum = 0;
        let limit = Number.isFinite(Number(cap)) && Number(cap) > 0 ? Number(cap) : 100;

        // The graph restore keeps -200..300 °C, the range applyTemperatures
        // accepts (down to but not including -200 °C).
        if (name === "tempHistory") {
            minimum = -200;
            limit = 300;
        }

        const history = (metrics[name] || []).slice();

        history.push(Math.max(minimum, Math.min(limit, entry)));

        while (history.length > metrics.historyLength) {
            history.shift();
        }

        metrics[name] = history;
    }

    // Same ring as pushHistory, for values that are not percentages.
    function pushRateHistory(name, value) {
        const entry = Number(value);

        if (!Number.isFinite(entry) || entry < 0) {
            return;
        }

        const history = (metrics[name] || []).slice();

        history.push(entry);

        while (history.length > metrics.historyLength) {
            history.shift();
        }

        metrics[name] = history;
    }

    function noteGpuSample(value) {
        if (value === null || value === undefined) {
            return;
        }

        const entry = Number(value);

        if (!Number.isFinite(entry)) {
            return;
        }

        const history = metrics.gpuHistory.slice();

        history.push(Math.max(0, Math.min(100, entry)));

        // The configured window at the GPU sampling rate, like the other
        // graphs.
        while (history.length > metrics.gpuHistoryLength) {
            history.shift();
        }

        metrics.gpuHistory = history;
    }

    // Mirror of OmaStats' runtime-PM gate: an awake amdgpu card or an NVIDIA
    // card that can autosuspend must not be read every tick, or it never
    // sleeps. A 500 ms shared read window opens, then the card is left alone
    // for autosuspend_delay_ms + 1 s. NVIDIA asleep cards are never queried.
    function gpuGate(kind, driver, controlAuto, status, delayMs, openedAt, now) {
        const runtimePm = kind === "nvidia" || (kind === "sysfs" && driver === "amdgpu");

        if (!runtimePm) {
            return { allowed: true, reopen: false, asleep: false };
        }

        // A sleeping card is never read, even with control=on: reading it
        // would wake it. "unsupported" means the card has no runtime PM and
        // must not be gated.
        if (status === "suspended" || status === "suspending") {
            return { allowed: false, reopen: false, asleep: true };
        }

        if (status === "unsupported") {
            return { allowed: true, reopen: false, asleep: false };
        }

        if (!controlAuto) {
            return { allowed: true, reopen: false, asleep: false };
        }

        // A resuming (or unknown) card is not awake yet: wait without
        // clearing its previous readings.
        if (status !== "active") {
            return { allowed: false, reopen: false, asleep: false };
        }

        const delay = Math.max(0, Number(delayMs) || 0);

        if (openedAt > 0) {
            const age = now - openedAt;

            if (age >= 0 && age < 500) {
                return { allowed: true, reopen: false, asleep: false };
            }

            if (age >= 0 && age < delay + 1000) {
                return { allowed: false, reopen: false, asleep: false };
            }
        }

        return { allowed: true, reopen: true, asleep: false };
    }

    // Keep the published gate inputs for one card. Cards with no entry are
    // unknown to the gate and gpu-procs.py fails closed on them.
    function publishGpuGate(path, input) {
        const key = String(path || "");

        if (key === "" || !input || typeof input !== "object") {
            return;
        }

        const delay = Number(input.delayMs);
        const opened = Number(input.openedAt);
        const next = Object.assign({}, metrics.gpuGateInputs || {});

        next[key] = {
            kind: String(input.kind || "none"),
            driver: String(input.driver || ""),
            controlAuto: input.controlAuto === true,
            status: String(input.status || ""),
            delayMs: Number.isFinite(delay) && delay >= 0 ? delay : 5000,
            openedAt: Number.isFinite(opened) && opened > 0 ? opened : 0
        };
        metrics.gpuGateInputs = next;
    }

    // Drop a card whose gate inputs failed or timed out: it then falls back
    // to cooldown in gpuProcGate() until the next complete request.
    function removeGpuGate(path) {
        const key = String(path || "");
        const current = metrics.gpuGateInputs || {};

        if (key === "" || !Object.prototype.hasOwnProperty.call(current, key)) {
            return;
        }

        const next = Object.assign({}, current);

        delete next[key];
        metrics.gpuGateInputs = next;
    }

    // Contract C1: evaluate the gate now, at every launch of the collector.
    // An allowed card carries the timestamp, an asleep card is reported, a
    // card in cooldown is left out of the object.
    function gpuProcGate(now) {
        const inputs = metrics.gpuGateInputs || {};
        const at = Number.isFinite(Number(now)) ? Number(now) : Date.now();
        const gate = {};

        for (const path in inputs) {
            const input = inputs[path];

            if (!input || typeof input !== "object") {
                continue;
            }

            const decision = metrics.gpuGate(input.kind, input.driver, input.controlAuto, input.status, input.delayMs, input.openedAt, at);

            // A cooldown that has elapsed only means the card may open a new
            // window; it must not grant one before finishRead() records it.
            if (decision.allowed && !decision.reopen) {
                gate[path] = { a: 1, at: at };
            } else if (decision.asleep) {
                gate[path] = { s: 1 };
            }
        }

        return gate;
    }

    function launchGpuProc() {
        if (!metrics.gpuProcEnabled || gpuProcProcess.running) {
            return;
        }

        gpuProcProcess.command = ["timeout", "5", "/usr/bin/python3", "-I", metrics.gpuProcScriptPath, String(metrics.fastIntervalMs), String(metrics.processLimit), JSON.stringify(metrics.gpuProcGate(Date.now()))];
        gpuProcProcess.running = true;
    }

    function commitGpuState(id, patch) {
        const next = Object.assign({}, metrics.gpuState || {});
        const current = next[id] || {};

        next[id] = Object.assign({}, current, patch);
        metrics.gpuState = next;
        metrics.syncGpuCards();
    }

    function syncGpuCards() {
        const descriptors = metrics.gpuDescriptors || [];
        const state = metrics.gpuState || {};
        const cards = [];

        for (let i = 0; i < descriptors.length; i++) {
            const descriptor = descriptors[i];
            const entry = state[descriptor.id] || {};
            const storedTotal = Number(entry.vramTotalKb);

            cards.push({
                id: descriptor.id,
                card: descriptor.card,
                driver: descriptor.driver,
                slot: descriptor.slot,
                name: descriptor.name,
                kind: descriptor.kind,
                path: descriptor.path,
                command: descriptor.command,
                memory: descriptor.memory,
                vramUsedPath: descriptor.vramUsed,
                vramTotalPath: descriptor.vramTotal,
                tempPath: descriptor.temperature,
                powerPath: descriptor.power,
                sysfs: descriptor.sysfs,
                busy: entry.busy === undefined ? null : entry.busy,
                umaUsedKb: Number(entry.umaUsedKb) || 0,
                umaMaxKb: Number(entry.umaMaxKb) || 0,
                vramUsedKb: Number(entry.vramUsedKb) || 0,
                vramTotalKb: Number.isFinite(storedTotal) && storedTotal > 0 ? storedTotal : (Number(descriptor.vramTotalKb) || 0),
                tempC: Number(entry.tempC) || 0,
                powerW: Number(entry.powerW) || 0,
                agxBusyNs: entry.agxBusyNs === undefined ? -1 : Number(entry.agxBusyNs),
                agxBusyAt: Number(entry.agxBusyAt) || 0
            });
        }

        metrics.gpuCards = cards;

        let primary = null;

        for (let i = 0; i < cards.length; i++) {
            if (cards[i].id === metrics.gpuPrimaryId) {
                primary = cards[i];
                break;
            }
        }

        if (!primary && cards.length > 0) {
            primary = cards[0];
        }

        if (!primary) {
            metrics.gpuKind = "none";
            metrics.gpuPath = "";
            metrics.gpuCommand = "";
            metrics.gpuMemoryPath = "";
            metrics.gpu = null;
            metrics.gpuUmaUsedKb = 0;
            metrics.gpuUmaMaxKb = 0;
            metrics.gpuVramUsedKb = 0;
            metrics.gpuVramTotalKb = 0;
            metrics.gpuTemperatureC = 0;
            metrics.gpuPowerW = 0;
            metrics.gpuPowerMw = 0;
            metrics.gpuBusyNs = -1;
            metrics.gpuBusyAt = 0;
            return;
        }

        metrics.gpuKind = primary.kind;
        metrics.gpuPath = primary.path;
        metrics.gpuCommand = primary.command;
        metrics.gpuMemoryPath = primary.memory;
        metrics.gpu = primary.busy;
        metrics.gpuUmaUsedKb = primary.umaUsedKb;
        metrics.gpuUmaMaxKb = primary.umaMaxKb;
        metrics.gpuVramUsedKb = primary.vramUsedKb;
        metrics.gpuVramTotalKb = primary.vramTotalKb;
        metrics.gpuTemperatureC = primary.tempC;
        metrics.gpuPowerW = primary.powerW;
        metrics.gpuPowerMw = primary.kind === "agx" ? primary.powerW * 1000 : 0;
        metrics.gpuBusyNs = primary.agxBusyNs;
        metrics.gpuBusyAt = primary.agxBusyAt;
    }

    function applyGpuDetection(detected) {
        if (!detected || typeof detected !== "object") {
            return;
        }

        let raw = Array.isArray(detected.cards) ? detected.cards.slice(0, 4) : [];

        if (raw.length === 0) {
            raw = [{
                id: "gpu",
                kind: detected.kind || "none",
                path: detected.path || "",
                command: detected.command || "",
                memory: detected.memory || ""
            }];
        }

        const previousDescriptors = Array.isArray(metrics.gpuDescriptors) ? metrics.gpuDescriptors : [];
        const previousById = Object.create(null);
        const previousBySlot = Object.create(null);

        for (let i = 0; i < previousDescriptors.length; i++) {
            const before = previousDescriptors[i];

            if (!before || typeof before !== "object") {
                continue;
            }

            previousById[String(before.id || "")] = before;

            if (String(before.slot || "") !== "") {
                previousBySlot[String(before.slot)] = before;
            }
        }

        const descriptors = [];
        const seen = Object.create(null);

        for (let i = 0; i < raw.length; i++) {
            const card = raw[i];

            if (!card || typeof card !== "object") {
                continue;
            }

            let id = String(card.id || "");
            let suffix = i + 1;

            if (!/^gpu[0-9]*$/.test(id) || seen[id]) {
                do {
                    id = suffix === 1 ? "gpu" : "gpu" + String(suffix);
                    suffix += 1;
                } while (seen[id]);
            }

            seen[id] = true;

            const kind = card.kind === "sysfs" || card.kind === "agx" || card.kind === "nvidia" ? card.kind : "none";
            const totalBytes = Number(card.vramTotalBytes);
            const slot = String(card.slot || "");
            let vramTotalKb = Number.isFinite(totalBytes) && totalBytes > 0 ? totalBytes / 1024 : 0;

            if (vramTotalKb <= 0) {
                // A suspended card skips the VRAM read; keep the last known
                // total of the same card so the topology looks unchanged.
                // Match by slot when there is one; a card without a slot is
                // matched by id only against another slotless descriptor, so
                // a removed card's total never lands on a new card.
                let before = null;

                if (slot !== "") {
                    before = previousBySlot[slot] || null;
                } else {
                    const candidate = previousById[id];

                    if (candidate && String(candidate.slot || "") === "") {
                        before = candidate;
                    }
                }

                const kept = before ? Number(before.vramTotalKb) : 0;

                if (Number.isFinite(kept) && kept > 0) {
                    vramTotalKb = kept;
                }
            }

            descriptors.push({
                id: id,
                card: String(card.card || ""),
                driver: String(card.driver || ""),
                slot: slot,
                name: String(card.name || card.driver || id || "GPU").slice(0, 64),
                kind: kind,
                path: String(card.path || ""),
                command: String(card.command || ""),
                memory: String(card.memory || ""),
                vramUsed: String(card.vramUsed || ""),
                vramTotal: String(card.vramTotal || ""),
                vramTotalKb: vramTotalKb,
                temperature: String(card.temperature || ""),
                power: String(card.power || ""),
                sysfs: String(card.sysfs || "")
            });
        }

        if (descriptors.length === 0) {
            return;
        }

        const signature = JSON.stringify(descriptors);

        if (signature === metrics.gpuDescriptorSignature && metrics.gpuKind !== "none") {
            // Periodic re-detection answered with the same topology: keep the
            // live state instead of clearing every card once a minute.
            return;
        }

        metrics.gpuDescriptorSignature = signature;
        // A removed card must never keep a published gate entry that could
        // still allow the collector to touch it.
        metrics.gpuGateInputs = ({});

        let primary = null;

        for (let i = 0; i < descriptors.length; i++) {
            if (descriptors[i].id === String(detected.primary || "")) {
                primary = descriptors[i];
                break;
            }
        }

        if (!primary) {
            let best = 0;

            for (let i = 0; i < descriptors.length; i++) {
                if (descriptors[i].vramTotalKb > best) {
                    best = descriptors[i].vramTotalKb;
                    primary = descriptors[i];
                }
            }
        }

        if (!primary) {
            for (let i = 0; i < descriptors.length; i++) {
                if (descriptors[i].kind !== "none" || descriptors[i].memory !== "") {
                    primary = descriptors[i];
                    break;
                }
            }
        }

        if (!primary) {
            primary = descriptors[0];
        }

        metrics.gpuDescriptors = descriptors;
        metrics.gpuState = ({});
        metrics.gpuPrimaryId = primary.id;
        metrics.gpu = null;
        metrics.gpuBusyNs = -1;
        metrics.gpuBusyAt = 0;
        metrics.gpuPowerMw = 0;
        metrics.gpuUmaUsedKb = 0;
        metrics.gpuUmaMaxKb = 0;
        metrics.gpuVramUsedKb = 0;
        metrics.gpuVramTotalKb = primary.vramTotalKb;
        metrics.gpuTemperatureC = 0;
        metrics.gpuPowerW = 0;
        metrics.gpuMemoryPath = primary.memory;
        metrics.gpuKind = primary.kind;
        metrics.gpuPath = primary.path;
        metrics.gpuCommand = primary.command;
        metrics.syncGpuCards();

        if (metrics.gpuMemoryEnabled) {
            Qt.callLater(function () {
                metrics.refreshGpuMemory();
            });
        }
    }

    function applyGpuBusy(id, content) {
        const raw = String(content || "").trim();
        const value = raw === "" ? NaN : Number(raw);
        const busy = Number.isFinite(value) ? Math.max(0, Math.min(100, value)) : null;

        metrics.commitGpuState(id, { busy: busy });

        if (id === metrics.gpuPrimaryId) {
            metrics.gpu = busy;
            metrics.noteGpuSample(busy);
        }
    }

    // gpu_memory is "key value" lines in bytes:
    // user_committed, user_resident, kernel_resident, limit, client_limit.
    // Unified memory uses the sum of user_resident + kernel_resident; limit is
    // the driver's ceiling for it.
    // Recent aurora kernels report "limit 0": zero means no ceiling on the
    // memory they can reclaim, not a missing reading. The ceiling that then
    // refuses an allocation is unreclaimable_limit, so it stands in for the
    // maximum whenever limit is zero.
    function applyGpuMemory(id, content) {
        const lines = String(content || "").split("\n");
        let user = 0;
        let kernel = 0;
        let limit = 0;
        let unreclaimableLimit = 0;

        for (let i = 0; i < lines.length; i++) {
            const fields = lines[i].trim().split(/\s+/);

            if (fields.length < 2) {
                continue;
            }

            if (fields[0] === "user_resident") {
                user = Number(fields[1]) || 0;
            } else if (fields[0] === "kernel_resident") {
                kernel = Number(fields[1]) || 0;
            } else if (fields[0] === "limit") {
                limit = Number(fields[1]) || 0;
            } else if (fields[0] === "unreclaimable_limit") {
                unreclaimableLimit = Number(fields[1]) || 0;
            }
        }

        const used = Number.isFinite(user) && user >= 0 && Number.isFinite(kernel) && kernel >= 0
            ? user + kernel : 0;
        const ceiling = limit > 0 ? limit : unreclaimableLimit;

        metrics.commitGpuState(id, {
            umaUsedKb: used / 1024,
            umaMaxKb: Number.isFinite(ceiling) && ceiling >= 0 ? ceiling / 1024 : 0
        });
    }

    function applyGpuVram(id, field, content) {
        const value = Number(String(content || "").trim());

        if (!Number.isFinite(value) || value < 0) {
            return;
        }

        const patch = {};

        if (field === "used") {
            patch.vramUsedKb = value / 1024;
        } else if (field === "total") {
            patch.vramTotalKb = value / 1024;
        } else {
            return;
        }

        metrics.commitGpuState(id, patch);
    }

    function applyGpuTemperature(id, content) {
        const value = Number(String(content || "").trim());

        if (!Number.isFinite(value) || value < 0) {
            return;
        }

        metrics.commitGpuState(id, { tempC: value / 1000 });
    }

    function applyGpuPower(id, content) {
        const value = Number(String(content || "").trim());

        if (!Number.isFinite(value) || value < 0) {
            return;
        }

        metrics.commitGpuState(id, { powerW: value / 1000000 });
    }

    function applyGpuNvidia(id, content) {
        const line = String(content || "").trim().split("\n")[0];

        if (line === "") {
            metrics.commitGpuState(id, { busy: null });

            if (id === metrics.gpuPrimaryId) {
                metrics.gpu = null;
                metrics.noteGpuSample(null);
            }

            return;
        }

        const fields = line.split(",").map(function (field) {
            return field.trim();
        });
        const util = Number(fields[0]);
        const used = Number(fields[1]);
        const total = Number(fields[2]);
        const temp = Number(fields[3]);
        const power = Number(fields[4]);
        const busy = Number.isFinite(util) ? Math.max(0, Math.min(100, util)) : null;
        const patch = { busy: busy };

        if (Number.isFinite(used) && used >= 0) {
            patch.vramUsedKb = used * 1024;
        }

        if (Number.isFinite(total) && total >= 0) {
            patch.vramTotalKb = total * 1024;
        }

        if (Number.isFinite(temp) && temp >= 0) {
            patch.tempC = temp;
        }

        if (Number.isFinite(power) && power >= 0) {
            patch.powerW = power;
        }

        metrics.commitGpuState(id, patch);

        if (id === metrics.gpuPrimaryId) {
            metrics.gpu = busy;
            metrics.noteGpuSample(busy);
        }
    }

    // agx_stats publishes a cumulative busy counter roughly once per second,
    // so a raw delta alternates between zero and a spike. A time-based EMA
    // (tau = 1 s) smooths that whatever the Fast interval is.
    function applyGpuAgx(id, content) {
        const current = (metrics.gpuState || {})[id] || {};
        const lines = String(content || "").split("\n");
        let busy = -1;
        let power = 0;
        let tempRaw = 0;
        let tempScale = 0;

        for (let i = 0; i < lines.length; i++) {
            const fields = lines[i].trim().split(/\s+/);

            if (fields.length < 2) {
                continue;
            }

            if (fields[0] === "busy_ns") {
                busy = Number(fields[1]);
            } else if (fields[0] === "power_mw") {
                power = Number(fields[1]) || 0;
            } else if (fields[0] === "temperature_raw") {
                tempRaw = Number(fields[1]);
            } else if (fields[0] === "temperature_scale") {
                tempScale = Number(fields[1]);
            }
        }

        if (!Number.isFinite(busy) || busy < 0) {
            return;
        }

        const now = Date.now();
        const powerW = Number.isFinite(power) && power >= 0 ? power / 1000 : 0;
        // agx_stats packs temperature as raw / (scale * 64) in degrees C.
        const tempValue = Number.isFinite(tempRaw) && tempRaw > 0
            && Number.isFinite(tempScale) && tempScale > 0 ? tempRaw / (tempScale * 64) : 0;
        const tempC = Number.isFinite(tempValue) && tempValue >= 0 && tempValue <= 150 ? tempValue : 0;
        const storedNs = current.agxBusyNs === undefined ? -1 : Number(current.agxBusyNs);
        const storedAt = Number(current.agxBusyAt) || 0;

        if (storedNs < 0 || busy < storedNs) {
            metrics.commitGpuState(id, {
                powerW: powerW,
                tempC: tempC,
                agxBusyNs: busy,
                agxBusyAt: now
            });
            return;
        }

        // The counter is published about once per second. Require a full
        // window so two reloads a few milliseconds apart cannot divide by a
        // window of nearly zero and pin the reading at 100 %.
        const elapsed = now - storedAt;

        if (elapsed < 900) {
            metrics.commitGpuState(id, { powerW: powerW, tempC: tempC });
            return;
        }

        const instant = Math.max(0, Math.min(100, 100 * (busy - storedNs) / (elapsed * 1e6)));
        const alpha = 1 - Math.exp(-elapsed / 1000);
        const previousBusy = current.busy === undefined ? null : current.busy;
        const nextBusy = previousBusy === null ? instant : previousBusy + alpha * (instant - previousBusy);

        metrics.commitGpuState(id, {
            busy: Math.max(0, Math.min(100, nextBusy)),
            powerW: powerW,
            tempC: tempC,
            agxBusyNs: busy,
            agxBusyAt: now
        });

        if (id === metrics.gpuPrimaryId) {
            metrics.gpu = nextBusy;
            metrics.gpuPowerMw = power;
            metrics.noteGpuSample(nextBusy);
        }
    }

    function clearGpuBusy(id) {
        const descriptor = (metrics.gpuDescriptors || []).filter(function (card) {
            return card.id === id;
        })[0];

        // A sleeping or failed card has no fresh telemetry: clear every live
        // reading so an old temperature, power or memory value is not shown
        // as if it were current.
        const patch = {
            busy: null,
            powerW: 0,
            umaUsedKb: 0,
            umaMaxKb: 0,
            vramUsedKb: 0,
            tempC: 0
        };

        if (descriptor && descriptor.kind === "agx") {
            patch.agxBusyNs = -1;
            patch.agxBusyAt = 0;
        }

        metrics.commitGpuState(id, patch);

        if (id === metrics.gpuPrimaryId) {
            metrics.gpu = null;
            metrics.gpuPowerMw = 0;
        }
    }

    function clearGpuMemory(id) {
        metrics.commitGpuState(id, {
            umaUsedKb: 0,
            umaMaxKb: 0
        });
    }

    function detectGpuIfNeeded() {
        if (metrics.gpuEnabled && !gpuDetector.running) {
            gpuDetector.running = true;
        }
    }

    function refreshGpuMemory() {
        if (!metrics.gpuMemoryEnabled) {
            return;
        }

        metrics.gpuDetailNonce += 1;
    }

    // The graph histories, for the file BarWidget writes: a shell restart
    // should not empty the chosen window. Samples are shifted by the time
    // the shell was down, so the axis stays honest. The boot id rides along:
    // samples taken before a reboot cannot describe the running machine.
    function historySnapshot() {
        const scope = metrics.historyModules || {};
        const series = {};
        const take = function (module, key, present, values) {
            if (scope[module] === true && present === true) {
                series[key] = values;
            }
        };

        // Only what a graph surface can use: an unused series would be written
        // every fifteen seconds for nothing.
        take("cpu", "cpu", metrics.cpuEnabled, metrics.cpuHistory);
        take("memory", "memory", metrics.memoryEnabled, metrics.memoryHistory);
        take("swap", "swap", metrics.swapEnabled && metrics.swapTotalKb > 0, metrics.swapHistory);
        take("load", "load", metrics.loadEnabled, metrics.loadHistory);
        take("disk", "diskRead", metrics.diskEnabled, metrics.diskReadHistory);
        take("disk", "diskWrite", metrics.diskEnabled, metrics.diskWriteHistory);
        take("net", "netRx", metrics.networkEnabled, metrics.netRxHistory);
        take("net", "netTx", metrics.networkEnabled, metrics.netTxHistory);
        take("temp", "temp", metrics.temperatureEnabled && metrics.hasTemperature, metrics.tempHistory);
        take("power", "powerOut", metrics.batteryEnabled && metrics.hasBattery, metrics.powerOutHistory);
        take("power", "powerIn", metrics.batteryEnabled && metrics.hasBattery, metrics.powerInHistory);
        take("power", "systemPower", metrics.batteryEnabled && (metrics.hasBattery || metrics.hasPowerRail), metrics.systemPowerHistory);

        const snapshot = {
            savedAt: Date.now(),
            boot: metrics.bootId,
            gpuIntervalMs: gpuSampleInterval,
            series: series
        };

        if (scope.gpu === true && metrics.gpuEnabled && metrics.gpuKind !== "none") {
            snapshot.gpu = metrics.gpuHistory;
        }

        return snapshot;
    }

    // Left-pad a saved series to its ring length with nulls, then move it to
    // the right by the outage gap. The newest sample must stay at the right
    // edge even when the file was written before the window was full; the
    // missing part stays empty instead of drawing a flat zero line.
    function restoreSeries(values, length, gap) {
        const target = Math.max(2, Number(length) || 2);
        const out = new Array(Math.max(0, target - values.length)).fill(null)
            .concat(values.slice(Math.max(0, values.length - target)));

        if (gap > 0) {
            // The outage is a rest, not a drop to zero: repeat the last known
            // sample across it, otherwise every graph dives to the floor for
            // the seconds the shell was restarting.
            const last = out.length > 0 ? out[out.length - 1] : null;

            out.splice(0, Math.min(gap, out.length));

            for (let i = 0; i < gap; i++) {
                out.push(last);
            }
        }

        return out.slice(Math.max(0, out.length - target));
    }

    function restoreHistories(data) {
        if (!data) {
            return;
        }

        // Without the boot id the file cannot be judged yet: hold it until the
        // id is known instead of dropping samples on a startup race.
        if (metrics.bootId === "") {
            metrics.pendingHistory = data;
            return;
        }

        metrics.pendingHistory = null;

        // Histories only describe the boot that took them. A file written
        // before a reboot would draw minutes the machine was not running, and
        // the gap shift would place that data where live samples belong.
        if (String(data.boot || "") !== metrics.bootId) {
            return;
        }

        const savedAt = Number(data.savedAt);

        if (!Number.isFinite(savedAt)) {
            return;
        }

        const age = Date.now() - savedAt;

        // A file older than the graph window is stale: every series starts
        // empty, GPU included. The GPU keeps its own cadence, so its outage
        // gap is measured with the interval saved beside it.
        if (age < 0 || age > historySeconds * 1000) {
            return;
        }

        const readSeries = function (source, length, minimum, maximum) {
            if (!Array.isArray(source)) {
                return null;
            }

            const values = [];

            for (let i = Math.max(0, source.length - length); i < source.length; i++) {
                const raw = source[i];

                if (raw === null || raw === undefined || raw === "") {
                    continue;
                }

                const value = Number(raw);

                if (Number.isFinite(value) && value >= minimum && value <= maximum) {
                    values.push(value);
                }
            }

            return values.length > 0 ? values : null;
        };

        // Slice before mapping: a truncated or tampered file must not cost a
        // full scan of an oversized array.
        const gpuValues = readSeries(data.gpu, metrics.gpuHistoryLength, 0, 100);

        if (gpuValues !== null) {
            const gpuGap = Math.round(age / Math.max(250, Number(data.gpuIntervalMs) || fastIntervalMs));

            metrics.gpuHistory = metrics.restoreSeries(gpuValues, metrics.gpuHistoryLength, gpuGap);
        }

        if (!data.series) {
            return;
        }

        const gap = Math.round(age / Math.max(250, fastIntervalMs));
        const pairs = [
            ["cpu", "cpuHistory", 0, 100], ["memory", "memoryHistory", 0, 100], ["load", "loadHistory", 0, 1000],
            ["diskRead", "diskReadHistory", 0, 1e12], ["diskWrite", "diskWriteHistory", 0, 1e12],
            ["netRx", "netRxHistory", 0, 1e12], ["netTx", "netTxHistory", 0, 1e12], ["temp", "tempHistory", -200, 300],
            ["powerOut", "powerOutHistory", 0, 1e6], ["powerIn", "powerInHistory", 0, 1e6],
            ["systemPower", "systemPowerHistory", 0, 1e6], ["swap", "swapHistory", 0, 100]
        ];

        for (let i = 0; i < pairs.length; i++) {
            const values = readSeries(data.series ? data.series[pairs[i][0]] : null, historyLength, pairs[i][2], pairs[i][3]);

            if (values !== null) {
                metrics[pairs[i][1]] = metrics.restoreSeries(values, historyLength, gap);
            }
        }

        // A kept LOAD history can carry peaks above 100 %: start the sticky
        // frame at the highest one it reaches, not at the default 100 %.
        let loadPeak = 0;

        for (let i = 0; i < metrics.loadHistory.length; i++) {
            const value = Number(metrics.loadHistory[i]);

            if (Number.isFinite(value) && value > loadPeak) {
                loadPeak = value;
            }
        }

        metrics.loadGraphScale = Graph.loadScaleCeiling(loadPeak, metrics.loadGraphScale);
    }

    // Called once the boot id is known, so a history file read during startup
    // is applied then, not ignored.
    function applyPendingHistory() {
        if (!metrics.pendingHistory || metrics.bootId === "") {
            return;
        }

        const data = metrics.pendingHistory;

        metrics.pendingHistory = null;
        metrics.restoreHistories(data);
    }

    // Pseudo-file snapshots are read by FileView directly (no child process);
    // reject oversized or over-long payloads before splitting or indexing them.
    // A rejected read leaves the previous values and baselines untouched.
    function boundedLines(content, maxChars, maxLines, maxLine) {
        const text = String(content === undefined || content === null ? "" : content);

        if (text.length > maxChars) {
            return null;
        }

        const lines = text.split("\n");

        if (lines.length > maxLines) {
            return null;
        }

        if (maxLine !== undefined) {
            for (let i = 0; i < lines.length; i++) {
                if (lines[i].length > maxLine) {
                    return null;
                }
            }
        }

        return lines;
    }

    function applyCpuTimes(content) {
        const lines = metrics.boundedLines(content, 1048576, 8192, 1024);

        if (!lines) {
            return;
        }

        let aggregate = null;
        const cores = [];
        let expectedCore = 0;

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i].trim();

            if (line === "") {
                continue;
            }

            if (!line.startsWith("cpu")) {
                break;
            }

            const fields = line.split(/\s+/);
            const name = fields[0];

            if (name !== "cpu" && !/^cpu[0-9]+$/.test(name)) {
                return;
            }

            if (name !== "cpu") {
                const index = Number(name.slice(3));

                if (!Number.isInteger(index) || index !== expectedCore) {
                    return;
                }

                expectedCore += 1;
            }

            const values = fields.slice(1).map(Number);

            if (values.length < 4 || values.some(function (value) {
                return !Number.isFinite(value) || value < 0;
            })) {
                return;
            }

            const idle = values[3] + (values[4] || 0);
            const kernel = (values[2] || 0) + (values[5] || 0) + (values[6] || 0);

            // guest/guest_nice (fields 8-9) are already included in user/nice:
            // adding them again would inflate the total and understate CPU %.
            const total = values.slice(0, 8).reduce(function (sum, value) {
                return sum + value;
            }, 0);

            if (name === "cpu") {
                if (aggregate) {
                    return;
                }

                aggregate = {
                    idle: idle,
                    kernel: kernel,
                    total: total
                };
            } else {
                cores.push({
                    idle: idle,
                    total: total
                });
            }
        }

        if (!aggregate) {
            return;
        }

        if (cores.length > 0) {
            metrics.nproc = cores.length;
        }

        const previous = metrics.previousCpuTimes;

        if (previous) {
            const totalDelta = aggregate.total - previous.total;
            const idleDelta = aggregate.idle - previous.idle;
            const kernelDelta = aggregate.kernel - previous.kernel;

            if (totalDelta > 0) {
                metrics.cpuPercent = Math.max(0, Math.min(100, 100 * (totalDelta - idleDelta) / totalDelta));
                metrics.kernelPercent = Math.max(0, Math.min(100, 100 * kernelDelta / totalDelta));

                metrics.pushHistory("cpuHistory", metrics.cpuPercent);
                metrics.updateAlertStates();
            }
        }

        metrics.previousCpuTimes = aggregate;

        const previousCores = metrics.previousCoreTimes;
        const percents = [];

        if (previousCores && previousCores.length === cores.length) {
            for (let i = 0; i < cores.length; i++) {
                const totalDelta = cores[i].total - previousCores[i].total;
                const idleDelta = cores[i].idle - previousCores[i].idle;

                if (totalDelta > 0) {
                    percents.push(Math.max(0, Math.min(100, 100 * (totalDelta - idleDelta) / totalDelta)));
                } else {
                    percents.push(0);
                }
            }
        } else {
            for (let i = 0; i < cores.length; i++) {
                percents.push(0);
            }
        }

        metrics.corePercents = percents;
        metrics.previousCoreTimes = cores;
    }

    function applyMemoryInfo(content) {
        const lines = metrics.boundedLines(content, 262144, 1024, 256);

        if (!lines) {
            return;
        }

        let total = 0;
        let available = NaN;
        let memFree = 0;
        let swapTotal = 0;
        let swapFree = 0;
        let zswapCompressed = 0;
        let zswapOriginal = 0;
        let buffers = 0;
        let cached = 0;
        let shmem = 0;
        let slab = 0;
        let sReclaimable = 0;
        let kernelStack = 0;
        let pageTables = 0;
        let vmallocUsed = 0;
        let percpu = 0;

        for (let i = 0; i < lines.length; i++) {
            if (lines[i].startsWith("MemTotal:")) {
                total = Number(lines[i].split(/\s+/)[1]);
            } else if (lines[i].startsWith("MemAvailable:")) {
                available = Number(lines[i].split(/\s+/)[1]);
            } else if (lines[i].startsWith("MemFree:")) {
                memFree = Number(lines[i].split(/\s+/)[1]);
            } else if (lines[i].startsWith("SwapTotal:")) {
                swapTotal = Number(lines[i].split(/\s+/)[1]);
            } else if (lines[i].startsWith("SwapFree:")) {
                swapFree = Number(lines[i].split(/\s+/)[1]);
            } else if (lines[i].startsWith("Zswap:")) {
                zswapCompressed = Number(lines[i].split(/\s+/)[1]);
            } else if (lines[i].startsWith("Zswapped:")) {
                zswapOriginal = Number(lines[i].split(/\s+/)[1]);
            } else if (lines[i].startsWith("Buffers:")) {
                buffers = Number(lines[i].split(/\s+/)[1]);
            } else if (lines[i].startsWith("Cached:")) {
                cached = Number(lines[i].split(/\s+/)[1]);
            } else if (lines[i].startsWith("Shmem:")) {
                shmem = Number(lines[i].split(/\s+/)[1]);
            } else if (lines[i].startsWith("Slab:")) {
                slab = Number(lines[i].split(/\s+/)[1]);
            } else if (lines[i].startsWith("SReclaimable:")) {
                sReclaimable = Number(lines[i].split(/\s+/)[1]);
            } else if (lines[i].startsWith("KernelStack:")) {
                kernelStack = Number(lines[i].split(/\s+/)[1]);
            } else if (lines[i].startsWith("PageTables:")) {
                pageTables = Number(lines[i].split(/\s+/)[1]);
            } else if (lines[i].startsWith("VmallocUsed:")) {
                vmallocUsed = Number(lines[i].split(/\s+/)[1]);
            } else if (lines[i].startsWith("Percpu:")) {
                percpu = Number(lines[i].split(/\s+/)[1]);
            }
        }

        if (!(total > 0)) {
            return;
        }

        function safe(value) {
            return Number.isFinite(value) ? value : 0;
        }

        total = safe(total);
        memFree = safe(memFree);
        swapTotal = safe(swapTotal);
        swapFree = safe(swapFree);
        zswapCompressed = safe(zswapCompressed);
        zswapOriginal = safe(zswapOriginal);
        buffers = safe(buffers);
        cached = safe(cached);
        shmem = safe(shmem);
        slab = safe(slab);
        sReclaimable = safe(sReclaimable);
        kernelStack = safe(kernelStack);
        pageTables = safe(pageTables);
        vmallocUsed = safe(vmallocUsed);
        percpu = safe(percpu);

        // MemAvailable is authoritative; fall back to the classic
        // MemFree + Buffers + Cached + SReclaimable estimate if it is missing
        // or malformed (older kernels, truncated read).
        let availableKb = Number(available);

        if (!Number.isFinite(availableKb) || availableKb < 0 || availableKb > total) {
            availableKb = memFree + buffers + cached + sReclaimable;
        }

        availableKb = Math.max(0, Math.min(total, availableKb));

        metrics.memoryTotalKb = total;
        metrics.memoryFreeKb = memFree;
        metrics.memoryUsedKb = Math.max(0, total - availableKb);
        metrics.memoryAvailableKb = availableKb;
        metrics.memoryPercent = Math.max(0, Math.min(100, 100 * metrics.memoryUsedKb / total));
        metrics.pushHistory("memoryHistory", metrics.memoryPercent);
        metrics.updateAlertStates();
        // Buffer and Cache are shown separately; Cache keeps SReclaimable so
        // Buffer + Cache still matches the classic Buff/cache total.
        metrics.memoryBuffersKb = buffers;
        metrics.memoryCacheKb = cached + sReclaimable;
        metrics.memorySharedKb = shmem;
        // SReclaimable is already counted in Cache: exclude it from the
        // kernel line so the two rows do not show the same memory twice.
        metrics.kernelTotalKb = Math.max(0, slab - sReclaimable) + kernelStack + pageTables + vmallocUsed + percpu;

        if (swapTotal > 0) {
            metrics.hasSwap = true;
            metrics.swapTotalKb = swapTotal;
            metrics.swapUsedKb = Math.max(0, swapTotal - swapFree);
            metrics.swapPercent = Math.max(0, Math.min(100, 100 * metrics.swapUsedKb / swapTotal));
            metrics.pushHistory("swapHistory", metrics.swapPercent);
        } else {
            metrics.hasSwap = false;
            metrics.swapTotalKb = 0;
            metrics.swapUsedKb = 0;
            metrics.swapPercent = 0;
            metrics.pushHistory("swapHistory", 0);
        }

        metrics.zswapCompressedKb = zswapCompressed;
        metrics.zswapOriginalKb = zswapOriginal;
    }

    function applySwapDevices(content) {
        if (String(content || "").length === 0) {
            return;
        }

        const lines = metrics.boundedLines(content, 131072, 2048, 512);

        if (!lines) {
            return;
        }

        const devices = [];

        for (let i = 1; i < lines.length; i++) {
            const line = lines[i].trim();

            if (line === "") {
                continue;
            }

            const fields = line.split(/\s+/);

            if (fields.length < 5) {
                return;
            }

            // Keep the device name on one line and drop every control or
            // tooltip marker it could carry.
            const name = Sanitize.clean(fields[0]
                .replace(/\\(040|011|012|134)/g, function (match, code) {
                    return code === "134" ? "\\" : " ";
                }));
            const sizeKb = Number(fields[2]);
            const usedKb = Number(fields[3]);

            if (!(sizeKb > 0)) {
                continue;
            }

            const zram = name.startsWith("/dev/zram");

            devices.push({
                name: name,
                zram: zram,
                type: zram ? "zram" : fields[1],
                sizeKb: sizeKb,
                usedKb: Number.isFinite(usedKb) ? usedKb : 0
            });
        }

        metrics.swapDevices = devices;

        const zramNames = [];

        for (let i = 0; i < devices.length; i++) {
            if (devices[i].zram) {
                zramNames.push(devices[i].name.split("/").pop());
            }
        }

        if (zramNames.join(",") !== metrics.zramDevices.join(",")) {
            metrics.zramDevices = zramNames;
        }
    }

    function applyZramStat(name, content) {
        if (!metrics.boundedLines(content, 4096, 4, 256)) {
            return;
        }

        const fields = String(content || "").trim().split(/\s+/);

        if (fields.length < 3) {
            return;
        }

        const original = Number(fields[0]);
        const compressed = Number(fields[1]);
        const memory = Number(fields[2]);

        if (!Number.isFinite(original) || !Number.isFinite(compressed) || !Number.isFinite(memory)) {
            return;
        }

        const stats = Object.assign({}, metrics.zramStats);

        stats[name] = {
            originalKb: original / 1024,
            compressedKb: compressed / 1024,
            memKb: memory / 1024
        };

        metrics.zramStats = stats;
    }

    function applyLoad(content) {
        const lines = metrics.boundedLines(content, 4096, 4, 256);

        if (!lines) {
            return;
        }

        const fields = lines[0].trim().split(/\s+/);

        if (fields.length < 3) {
            return;
        }

        const load1 = Number(fields[0]);
        const load5 = Number(fields[1]);
        const load15 = Number(fields[2]);

        if (!Number.isFinite(load1) || load1 < 0 || !Number.isFinite(load5) || load5 < 0 || !Number.isFinite(load15) || load15 < 0) {
            return;
        }

        metrics.load1 = load1;
        metrics.load5 = load5;
        metrics.load15 = load15;
        // The graph plots the live one-minute value on its sticky 100 / 120 /
        // 150 % frame; the sample keeps the extra headroom up to 150 %, and
        // the frame steps up once the load reaches its current ceiling.
        const sample = Math.min(150, metrics.loadPercent);

        metrics.loadGraphScale = Graph.loadScaleCeiling(sample, metrics.loadGraphScale);
        metrics.pushHistory("loadHistory", sample, 150);
        metrics.updateAlertStates();
    }

    // /proc/net/route stores the gateway as little-endian hex.
    function gatewayFromHex(hex) {
        const value = String(hex || "");

        if (!/^[0-9a-fA-F]{8}$/.test(value) || value === "00000000") {
            return "";
        }

        const bytes = [];

        for (let i = 6; i >= 0; i -= 2) {
            bytes.push(parseInt(value.slice(i, i + 2), 16));
        }

        return bytes.join(".");
    }

    // The default route's interface avoids counting VPN/virtual traffic twice.
    function applyNetRoute(content) {
        const bounded = metrics.boundedLines(content, 262144, 4096, 512);

        if (!bounded || bounded.length < 1 || !bounded[0].trim().startsWith("Iface")) {
            return;
        }

        const lines = bounded;
        let iface = "";
        let gateway = "";
        let bestMetric = Infinity;

        for (let i = 1; i < lines.length; i++) {
            const line = lines[i].trim();

            if (line === "") {
                continue;
            }

            const fields = line.split(/\s+/);

            if (fields.length < 8) {
                return;
            }

            if (fields[1] !== "00000000") {
                continue;
            }

            // Flags is hexadecimal; bit 0 is RTF_UP. Metric is decimal and
            // decides between several default routes (Ethernet vs Wi-Fi).
            const flags = parseInt(fields[3], 16);
            const metric = Number(fields[6]);

            // Loopback has no link of its own: a default route parked on it
            // (VPN leftovers, partial teardown) means "offline", not "LAN".
            if (fields[0] === "lo" || !(flags & 1) || !Number.isFinite(metric)) {
                continue;
            }

            if (metric < bestMetric) {
                bestMetric = metric;
                iface = fields[0];
                gateway = fields[2];
            }
        }

        const previousGateway = metrics.gatewayV4;

        metrics.networkRouteV4 = iface;
        metrics.gatewayV4 = iface !== "" ? metrics.gatewayFromHex(gateway) : "";

        // The interface can stay eth0 while the gateway (and therefore the
        // LAN/WAN addresses) changes after a reconnect.
        if (metrics.networkInterface === iface && metrics.gatewayV4 !== previousGateway) {
            metrics.ifaceIpv4 = "";
            metrics.wanIp = "";
            metrics.wanCountry = "";
            metrics.wanIpUpdatedAt = 0;
        }

        applyNetworkRoute();
    }

    function applyNetIpv6Route(content) {
        const lines = metrics.boundedLines(content, 524288, 8192, 512);

        if (!lines) {
            return;
        }

        const zero = "00000000000000000000000000000000";
        let iface = "";
        let bestMetric = Infinity;

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i].trim();

            if (line === "") {
                continue;
            }

            const fields = line.split(/\s+/);

            if (fields.length < 10) {
                return;
            }

            if (fields[0] !== zero || fields[1] !== "00") {
                continue;
            }

            // The kernel keeps an "unreachable default" on lo with all
            // RTF_* flags cleared when there is no IPv6 gateway; only an UP
            // route is usable. Loopback is never a real uplink either.
            if (!/^[0-9a-fA-F]+$/.test(fields[5]) || !/^[0-9a-fA-F]+$/.test(fields[8])) {
                continue;
            }

            const metric = parseInt(fields[5], 16);
            const flags = parseInt(fields[8], 16);

            if (fields[9] === "lo" || !(flags & 1) || !Number.isFinite(metric)) {
                continue;
            }

            if (metric < bestMetric) {
                bestMetric = metric;
                iface = fields[9];
            }
        }

        metrics.networkRouteV6 = iface;
        applyNetworkRoute();
    }

    function applyNetworkRoute() {
        // Prefer the IPv4 default route, then an IPv6 default route. This
        // keeps the module visible on IPv6-only networks.
        const iface = metrics.networkRouteV4 || metrics.networkRouteV6;

        if (iface === metrics.networkInterface) {
            return;
        }

        metrics.networkInterface = iface;
        metrics.networkPrevious = null;
        metrics.networkRxKib = 0;
        metrics.networkTxKib = 0;
        // Addresses belong to the previous link: drop them so the tooltip
        // never shows the old LAN or WAN address on a new connection.
        metrics.ifaceIpv4 = "";
        metrics.wanIp = "";
        metrics.wanCountry = "";
        metrics.wanIpUpdatedAt = 0;
        metrics.wifiLevel = 0;
        metrics.wifiLinkSsid = "";
        metrics.wifiLinkSignal = 0;
        metrics.wifiFreqMhz = 0;
        // Session totals span the whole shell session: keep them across
        // interface changes, as documented.
    }

    function applyNetDev(content) {
        const iface = metrics.networkInterface;

        if (!iface) {
            return;
        }

        const lines = metrics.boundedLines(content, 262144, 4096, 512);

        if (!lines) {
            return;
        }

        let rx = null;
        let tx = null;

        for (let i = 2; i < lines.length; i++) {
            const line = lines[i];
            const colon = line.indexOf(":");

            if (colon < 0 || line.slice(0, colon).trim() !== iface) {
                continue;
            }

            const fields = line.slice(colon + 1).trim().split(/\s+/);

            if (fields.length < 9) {
                return;
            }

            rx = Number(fields[0]);
            tx = Number(fields[8]);
            break;
        }

        if (!Number.isFinite(rx) || !Number.isFinite(tx) || rx < 0 || tx < 0) {
            return;
        }

        const now = Date.now();
        const previous = metrics.networkPrevious;

        // Date.now() can jump after suspend or NTP adjustment, and link
        // resets can rewind counters; both cases restart the baseline.
        if (previous && previous.iface === iface && now > previous.time && now - previous.time <= 30000 && rx >= previous.rx && tx >= previous.tx) {
            const seconds = (now - previous.time) / 1000;

            if (seconds < 0.25) {
                // Two reloads landed in the same instant; keep the new
                // baseline but do not turn a tiny delta into a rate spike.
                metrics.networkPrevious = {
                    iface: iface,
                    time: now,
                    rx: rx,
                    tx: tx
                };
                return;
            }

            const rxDelta = (rx - previous.rx) / 1024;
            const txDelta = (tx - previous.tx) / 1024;
            metrics.networkRxKib = rxDelta / seconds;
            metrics.networkTxKib = txDelta / seconds;

            // Session totals are strictly incremental and start from the
            // persisted file; never compare them with the boot-wide interface
            // counters, which have a different origin.
            metrics.networkRxSessionKb += rxDelta;
            metrics.networkTxSessionKb += txDelta;

            metrics.pushRateHistory("netRxHistory", metrics.networkRxKib);
            metrics.pushRateHistory("netTxHistory", metrics.networkTxKib);
        } else {
            metrics.networkRxKib = 0;
            metrics.networkTxKib = 0;

            // A short outage (>30 s) is not a drop to zero: the interface
            // counters are cumulative, so the traffic since the last sample
            // can still be credited to the session when they did not rewind.
            if (previous && previous.iface === iface && rx >= previous.rx && tx >= previous.tx) {
                metrics.networkRxSessionKb += (rx - previous.rx) / 1024;
                metrics.networkTxSessionKb += (tx - previous.tx) / 1024;
            }
        }

        metrics.networkPrevious = {
            iface: iface,
            time: now,
            rx: rx,
            tx: tx
        };
    }

    function unescapeMount(value) {
        return String(value).replace(/\\x([0-9A-Fa-f]{2})/g, function (match, hex) {
            return String.fromCharCode(parseInt(hex, 16));
        });
    }

    function parseMounts(content) {
        // Pseudo filesystems are never useful in a disk usage tooltip.
        // Everything else (local, removable, NFS, CIFS, overlay…) is kept.
        const excluded = {
            proc: true,
            sysfs: true,
            devtmpfs: true,
            tmpfs: true,
            devpts: true,
            efivarfs: true,
            securityfs: true,
            cgroup: true,
            cgroup2: true,
            pstore: true,
            bpf: true,
            autofs: true,
            tracefs: true,
            debugfs: true,
            hugetlbfs: true,
            mqueue: true,
            configfs: true,
            fusectl: true,
            ramfs: true,
            binfmt_misc: true,
            rpc_pipefs: true,
            nsfs: true,
            devfs: true
        };

        const lines = metrics.boundedLines(content, 524288, 8192, 4096);

        if (!lines) {
            return null;
        }

        const selection = metrics.mountSelection && typeof metrics.mountSelection === "object" ? metrics.mountSelection : {};
        const smallLimit = 1024 * 1024 * 1024;
        const groups = Object.create(null);

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i].trim();

            if (line === "") {
                continue;
            }

            const fields = line.split(/\s+/);

            if (fields.length < 6) {
                continue;
            }

            const target = unescapeMount(fields[0]);
            const source = unescapeMount(fields[1].replace(/\[.*\]$/, ""));
            const fstype = fields[2];
            const totalBytes = Number(fields[3]);
            const usedBytes = Number(fields[4]);
            const availBytes = Number(fields[5]);

            // Per-user runtime mounts are session-scoped; a real filesystem
            // mounted at /tmp is storage and stays listed.
            if (target.startsWith("/run/user/")) {
                continue;
            }

            const percent = usedBytes + availBytes > 0 ? Math.max(0, Math.min(100, Math.round(100 * usedBytes / (usedBytes + availBytes)))) : 0;

            if (!source || excluded[fstype] || !(totalBytes > 0)) {
                continue;
            }

            // Container image layers and Snap packages are not useful storage
            // entries and can flood the tooltip with dozens of duplicates.
            if (fstype === "squashfs" || (fstype === "overlay" && target !== "/")) {
                continue;
            }

            // Tiny pseudo storage entries are noise unless the user chose
            // them explicitly; "/" and the boot filesystems (an EFI partition
            // is often 100-512 MiB) always stay listed so they can be picked
            // in DATA -> Mounts.
            const bootTarget = target === "/boot" || target === "/boot/efi" || target === "/efi";

            if (totalBytes < smallLimit && target !== "/" && !bootTarget && selection[target] !== true) {
                continue;
            }

            const entry = {
                target: target,
                source: source,
                fstype: fstype,
                totalBytes: totalBytes,
                usedBytes: usedBytes,
                availBytes: availBytes,
                percent: percent
            };
            // Btrfs subvolumes, bind mounts and device aliases point to one
            // filesystem and share the same source device; two distinct
            // disks can otherwise have identical size, usage and fstype.
            const key = totalBytes + ":" + usedBytes + ":" + fstype + ":" + source;

            if (!groups[key]) {
                groups[key] = [];
            }

            groups[key].push(entry);
        }

        const list = [];

        for (const key in groups) {
            const group = groups[key];
            let canonical = group[0];

            for (let i = 0; i < group.length; i++) {
                const entry = group[i];

                if (entry.target === "/") {
                    canonical = entry;
                    break;
                }

                if (entry.target.length < canonical.target.length
                    || (entry.target.length === canonical.target.length && entry.target < canonical.target)) {
                    canonical = entry;
                }
            }

            list.push(canonical);

            // A checked alias is an explicit user choice: keep it even when
            // it would otherwise lose the shortest-path deduplication.
            for (let i = 0; i < group.length; i++) {
                const entry = group[i];

                if (entry !== canonical && entry.target !== canonical.target && selection[entry.target] === true) {
                    list.push(entry);
                }
            }
        }

        list.sort(function (left, right) {
            return left.target < right.target ? -1 : (left.target > right.target ? 1 : 0);
        });

        return list;
    }

    function applyMounts(content) {
        const list = metrics.parseMounts(content);

        if (list === null) {
            return;
        }

        if (list.length === 0) {
            // Do not keep rows for a mount table that is now empty.
            metrics.mounts = [];
            metrics.diskPercent = 0;
            metrics.updateAlertStates();
            return;
        }

        metrics.mounts = list;

        for (let i = 0; i < list.length; i++) {
            if (list[i].target !== "/") {
                continue;
            }

            metrics.diskPercent = list[i].percent;
            metrics.updateAlertStates();
            break;
        }
    }

    // NFS/CIFS are queried separately with a hard timeout, so a dead server
    // can never delay the local mounts or the tooltip.
    function applyNetworkMounts(content) {
        const list = metrics.parseMounts(content);

        if (list !== null) {
            metrics.networkMounts = list;
        }
    }

    function applyTemperatures(content) {
        const entries = [];
        const fans = [];
        const lines = metrics.boundedLines(content, 262144, 4096, 1024);

        if (!lines) {
            return;
        }

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i].trim();

            if (line === "") {
                continue;
            }

            if (line.startsWith("fan\t")) {
                const fields = line.split("\t");
                const rpm = Number(fields[1]);
                const name = fields[2] || "fan";

                if (Number.isFinite(rpm) && rpm >= 0) {
                    fans.push({
                        name: name,
                        rpm: rpm,
                        key: (fields[3] || name) + "|" + name
                    });
                }

                continue;
            }

            const fields = line.split("\t");
            const tab = line.indexOf("\t");
            const raw = Number((tab >= 0 ? line.slice(0, tab) : line).trim());

            // Zero is the "no reading" sentinel on several hwmon drivers, but
            // negative millidegrees are valid on external sensors.
            if (!Number.isFinite(raw) || raw === 0 || raw <= -200000 || raw >= 200000) {
                continue;
            }

            const rawName = String(fields[1] || "").trim();
            const sensor = rawName || I18n.t("common.unknown_sensor");
            const sensorPath = String(fields[2] || rawName || "unknown");

            entries.push({
                celsius: raw / 1000,
                sensor: sensor,
                // The settings panel stores this key, not the index: a sensor
                // that disappears overnight keeps its toggle when it returns.
                // Use the driver name, not the translated fallback, so the key
                // does not change with the UI language.
                key: sensorPath + "|" + (rawName || "unknown")
            });
        }

        entries.sort(function (left, right) {
            return right.celsius - left.celsius;
        });

        // Several channels can share one label inside a device; keep the
        // hottest reading per label and device, but do not merge two distinct
        // devices that happen to use the same label.
        const seen = Object.create(null);
        const unique = [];

        for (let i = 0; i < entries.length; i++) {
            const sensor = entries[i].sensor;
            const device = String(entries[i].key).split("|")[0].split("/").slice(0, 2).join("/");
            const dedupKey = device + "\u0000" + sensor;

            if (seen[dedupKey]) {
                continue;
            }

            seen[dedupKey] = true;
            unique.push(entries[i]);
        }

        metrics.temperatures = unique;
        metrics.fans = fans;
        metrics.hasTemperature = unique.length > 0;
        metrics.temperatureC = unique.length > 0 ? unique[0].celsius : 0;
    }

    function applyAlerts(content) {
        const systemUnits = [];
        const userUnits = [];
        const zombies = [];
        const lines = metrics.boundedLines(content, 1048576, 16384, 1024);

        if (!lines) {
            return;
        }

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i];

            if (line === "") {
                continue;
            }

            const fields = line.split("\t");
            const kind = fields[0];
            const value = fields[1] || "";

            if (kind === "system" && value !== "") {
                systemUnits.push(value);
            } else if (kind === "user" && value !== "") {
                userUnits.push(value);
            } else if (kind === "zombie") {
                const pid = Number(value);
                const age = Number(fields[3]);
                const parentPid = Number(fields[4]);

                if (Number.isFinite(pid) && Number.isFinite(age)) {
                    zombies.push({
                        pid: pid,
                        name: fields[2] || "?",
                        age: age,
                        parentPid: Number.isFinite(parentPid) ? parentPid : 0,
                        parentName: fields[5] || "?"
                    });
                }
            }
        }

        systemUnits.sort();
        userUnits.sort();
        zombies.sort(function (left, right) {
            return right.age - left.age;
        });

        metrics.failedSystemUnits = systemUnits;
        metrics.failedUserUnits = userUnits;
        metrics.zombieAlerts = zombies;
    }

    function applyDiskDeviceStatus(content) {
        const lines = metrics.boundedLines(content, 65536, 1024, 128);

        if (!lines) {
            return;
        }

        const status = {};

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i].trim();

            if (line === "") {
                continue;
            }

            const fields = line.split("\t");

            if (fields.length !== 2 || !/^(nvme[0-9]+n[0-9]+|sd[a-z]+|vd[a-z]+|mmcblk[0-9]+|xvd[a-z]+|dasd[a-z]+)$/.test(fields[0])) {
                continue;
            }

            if (fields[1] === "0") {
                status[fields[0]] = "real";
            } else if (fields[1] === "1") {
                status[fields[0]] = "fake";
            }
        }

        metrics.diskDeviceStatus = status;

        if (metrics.diskEnabled || metrics.diskIoEnabled) {
            procDiskStats.reload();
        }
    }

    function requestDiskProbe() {
        if (!diskDeviceFilter.running) {
            diskDeviceFilter.running = true;
        }
    }

    function applyDiskIo(content) {
        if (String(content || "").length === 0) {
            return;
        }

        const lines = metrics.boundedLines(content, 1048576, 16384, 512);

        if (!lines) {
            return;
        }

        const now = Date.now();
        const current = Object.create(null);
        const wholeDisk = /^(nvme\d+n\d+|sd[a-z]+|vd[a-z]+|mmcblk\d+|xvd[a-z]+|dasd[a-z]+)$/;

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i].trim();

            if (line === "") {
                continue;
            }

            const fields = line.split(/\s+/);

            if (fields.length < 14) {
                return;
            }

            if (!wholeDisk.test(fields[2])) {
                continue;
            }

            if (metrics.diskDeviceStatus[fields[2]] === "fake") {
                continue;
            }

            if (metrics.diskDeviceStatus[fields[2]] === undefined) {
                metrics.requestDiskProbe();
            }

            const read = Number(fields[5]);
            const write = Number(fields[9]);
            const ioMs = Number(fields[12]);

            if (Number.isFinite(read) && read >= 0 && Number.isFinite(write) && write >= 0
                && Number.isFinite(ioMs) && ioMs >= 0) {
                current[fields[2]] = {
                    read: read,
                    write: write,
                    ioMs: ioMs
                };
            }
        }

        // A truncated diskstats read that matches no whole disk is a failed
        // sample, not an idle machine: keep the previous baseline.
        if (Object.keys(current).length === 0) {
            return;
        }

        const previous = metrics.diskIoPrevious;
        const previousTime = metrics.diskIoPreviousTime;

        if (previous && previousTime > 0 && now > previousTime) {
            const elapsed = (now - previousTime) / 1000;

            // A stale baseline (source disabled/reactivated, long suspend)
            // or a tooltip-open reload a few ms after the fast tick must not
            // create a rate over an irrelevant interval: restart the baseline
            // and wait for the next real sample.
            if (elapsed < 0.25 || elapsed > 30) {
                metrics.diskIoPrevious = current;
                metrics.diskIoPreviousTime = now;
                return;
            }

            let readSectors = 0;
            let writeSectors = 0;
            const devices = [];
            const elapsedMs = now - previousTime;

            for (const name in current) {
                const before = previous[name];
                let readDelta = 0;
                let writeDelta = 0;
                let busyPercent = 0;

                if (before) {
                    if (current[name].read >= before.read) {
                        readDelta = current[name].read - before.read;
                    }

                    if (current[name].write >= before.write) {
                        writeDelta = current[name].write - before.write;
                    }

                    if (current[name].ioMs >= before.ioMs && elapsedMs > 0) {
                        busyPercent = Math.max(0, Math.min(100, 100 * (current[name].ioMs - before.ioMs) / elapsedMs));
                    }
                }

                readSectors += readDelta;
                writeSectors += writeDelta;
                devices.push({
                    name: name,
                    readKib: readDelta * 512 / 1024 / elapsed,
                    writeKib: writeDelta * 512 / 1024 / elapsed,
                    busyPercent: busyPercent
                });
            }

            devices.sort(function (left, right) {
                return left.name < right.name ? -1 : (left.name > right.name ? 1 : 0);
            });

            metrics.diskReadKib = readSectors * 512 / 1024 / elapsed;
            metrics.diskWriteKib = writeSectors * 512 / 1024 / elapsed;
            metrics.diskIoDevices = devices;
            metrics.pushRateHistory("diskReadHistory", metrics.diskReadKib);
            metrics.pushRateHistory("diskWriteHistory", metrics.diskWriteKib);
        } else {
            metrics.diskReadKib = 0;
            metrics.diskWriteKib = 0;
            metrics.diskIoDevices = [];
        }

        metrics.diskIoPrevious = current;
        metrics.diskIoPreviousTime = now;
    }

    function validStarttime(value) {
        return typeof value === "string" && /^(0|[1-9][0-9]*)$/.test(value) ? value : "";
    }

    function validStarttimes(value) {
        const starts = {};

        if (!value || typeof value !== "object" || Array.isArray(value)) {
            return starts;
        }

        for (const key in value) {
            if (!Object.prototype.hasOwnProperty.call(value, key) || !/^[1-9][0-9]*$/.test(String(key))) {
                continue;
            }

            starts[String(key)] = validStarttime(value[key]);
        }

        return starts;
    }

    function applyNetworkProcs(content) {
        const text = String(content || "");

        if (text.length === 0 || text.length > 1024 * 1024) {
            metrics.networkProcRows = [];
            return;
        }

        let rows = null;

        try {
            rows = JSON.parse(text);
        } catch (error) {
            metrics.networkProcRows = [];
            return;
        }

        if (!Array.isArray(rows)) {
            metrics.networkProcRows = [];
            return;
        }

        const now = Date.now();
        const previous = metrics.networkProcPrevious || {};
        const previousAt = metrics.networkProcPreviousAt;
        const elapsed = previousAt > 0 ? (now - previousAt) / 1000 : 0;
        const usable = elapsed > 0 && elapsed <= Math.max(60, 5 * metrics.fastIntervalMs / 1000);
        const current = Object.create(null);
        const groups = Object.create(null);

        for (let i = 0; i < rows.length; i++) {
            const row = rows[i];

            if (!row || typeof row !== "object") {
                continue;
            }

            const inode = String(row.inode || "");
            const name = String(row.name || "").trim();
            const sent = Number(row.sent);
            const recv = Number(row.recv);

            if (inode === "" || inode === "0" || inode.length > 64 || name === "" || name.length > 512
                || !Number.isFinite(sent) || sent < 0 || !Number.isFinite(recv) || recv < 0
                || Object.prototype.hasOwnProperty.call(current, inode)) {
                continue;
            }

            const uidValue = Number(row.uid);
            const uid = Number.isInteger(uidValue) && uidValue >= 0 ? uidValue : -1;
            const pidValue = Number(row.pid);
            const pid = Number.isInteger(pidValue) && pidValue > 0 ? pidValue : 0;
            const starttime = pid > 0 ? validStarttime(row.start) : "";

            current[inode] = { sent: sent, recv: recv };
            // Same process name under another user stays a separate row so
            // the User column cannot mix two accounts.
            const key = name + "\u0000" + String(uid);
            const group = groups[key] || {
                name: name,
                pid: pid,
                uid: uid,
                count: 0,
                connections: 0,
                rx: 0,
                tx: 0,
                pids: [],
                starttimes: {}
            };

            if (group.pid <= 0 && pid > 0) {
                group.pid = pid;
            }

            if (pid > 0 && group.pids.indexOf(pid) < 0) {
                group.pids.push(pid);
            }

            if (pid > 0) {
                const pidKey = String(pid);

                if (group.starttimes[pidKey] === undefined || (group.starttimes[pidKey] === "" && starttime !== "")) {
                    group.starttimes[pidKey] = starttime;
                }
            }

            group.count += 1;

            if (row.established === true) {
                group.connections += 1;
            }

            if (usable) {
                const before = previous[inode];

                if (before && sent >= before.sent && recv >= before.recv) {
                    group.rx += (recv - before.recv) / elapsed / 1024;
                    group.tx += (sent - before.sent) / elapsed / 1024;
                }
            }

            groups[key] = group;
        }

        metrics.networkProcPrevious = current;
        metrics.networkProcPreviousAt = now;

        if (!usable) {
            metrics.networkProcRows = [];
            return;
        }

        const list = Object.keys(groups).map(function (key) {
            return groups[key];
        }).filter(function (group) {
            return group.rx + group.tx > 0;
        });

        list.sort(function (left, right) {
            const leftTotal = left.rx + left.tx;
            const rightTotal = right.rx + right.tx;

            if (rightTotal !== leftTotal) {
                return rightTotal - leftTotal;
            }

            if (left.name !== right.name) {
                return left.name < right.name ? -1 : 1;
            }

            return left.uid - right.uid;
        });

        const limit = Math.max(1, Math.min(30, Math.round(Number(metrics.processLimit) || 10)));

        metrics.networkProcRows = list.slice(0, limit).map(function (group) {
            const multi = group.pids.length > 1;
            const pids = group.pids.slice(0, 64);
            const starts = {};

            for (let i = 0; i < pids.length; i++) {
                const pidKey = String(pids[i]);

                starts[pidKey] = group.starttimes[pidKey] || "";
            }

            return {
                name: group.name,
                pid: group.pid,
                uid: group.uid,
                multi: multi,
                multiCount: group.pids.length,
                pids: pids,
                starttime: group.pid > 0 ? (starts[String(group.pid)] || "") : "",
                starttimes: starts,
                count: group.count,
                connections: group.connections,
                rxKib: group.rx,
                txKib: group.tx
            };
        });
    }

    function applyGpuProcesses(content) {
        const text = String(content || "");

        if (text.length === 0 || text.length > 512 * 1024) {
            metrics.gpuProcessRows = ({});
            return;
        }

        let data = null;

        try {
            data = JSON.parse(text);
        } catch (error) {
            metrics.gpuProcessRows = ({});
            return;
        }

        if (!data || typeof data !== "object" || !data.slots || typeof data.slots !== "object" || Array.isArray(data.slots)) {
            metrics.gpuProcessRows = ({});
            return;
        }

        if (data.held !== undefined && (!data.held || typeof data.held !== "object" || Array.isArray(data.held))) {
            metrics.gpuProcessRows = ({});
            return;
        }

        const slots = Object.create(null);

        for (const slot in data.slots) {
            const rows = data.slots[slot];

            if (!Array.isArray(rows)) {
                continue;
            }

            const clean = [];

            for (let i = 0; i < rows.length; i++) {
                const row = rows[i];

                if (!row || typeof row !== "object") {
                    continue;
                }

                const name = String(row.name || "").trim();
                const util = Number(row.util);
                const memKb = Number(row.memKb);

                if (name === "" || name.length > 512 || !Number.isFinite(util) || util < 0 || util > 100
                    || !Number.isFinite(memKb) || memKb < 0) {
                    continue;
                }

                const uidValue = Number(row.uid);
                const pids = [];

                if (Array.isArray(row.pids)) {
                    for (let j = 0; j < row.pids.length && pids.length < 16; j++) {
                        const pid = Number(row.pids[j]);

                        if (Number.isInteger(pid) && pid > 0 && pids.indexOf(pid) < 0) {
                            pids.push(pid);
                        }
                    }
                }

                const pidValue = Number(row.pid);
                const pid = Number.isInteger(pidValue) && pidValue > 0 ? pidValue : 0;

                if (pid > 0 && pids.indexOf(pid) < 0 && pids.length < 16) {
                    pids.push(pid);
                }

                const sourceStarts = validStarttimes(row.starttimes);
                const starts = {};

                for (let j = 0; j < pids.length; j++) {
                    const pidKey = String(pids[j]);

                    starts[pidKey] = sourceStarts[pidKey] || "";
                }

                const rowPid = pid > 0 ? pid : (pids.length === 1 ? pids[0] : 0);

                clean.push({
                    name: name,
                    pid: pid,
                    uid: Number.isInteger(uidValue) && uidValue >= 0 ? uidValue : -1,
                    count: Number.isInteger(Number(row.count)) ? Number(row.count) : 1,
                    util: util,
                    memKb: memKb,
                    pids: pids,
                    starttime: rowPid > 0 ? (sourceStarts[String(rowPid)] || "") : "",
                    starttimes: starts
                });
            }

            const limit = Math.max(1, Math.min(30, Math.round(Number(metrics.processLimit) || 10)));

            slots[String(slot)] = clean.slice(0, limit);
        }

        // Contract C1: a fresh slot replaces its rows, an asleep card clears
        // them, a cooled-down card keeps its previous rows and a slot in
        // neither list is dropped.
        const previous = metrics.gpuProcessRows && typeof metrics.gpuProcessRows === "object" && !Array.isArray(metrics.gpuProcessRows)
            ? metrics.gpuProcessRows : {};
        const held = data.held || {};
        const next = Object.create(null);

        for (const slot in slots) {
            next[slot] = slots[slot];
        }

        for (const slot in previous) {
            if (Object.prototype.hasOwnProperty.call(slots, slot)) {
                continue;
            }

            if (held[slot] === "cooldown") {
                next[slot] = previous[slot];
            } else if (held[slot] === "asleep") {
                next[slot] = [];
            }
        }

        for (const slot in held) {
            if (Object.prototype.hasOwnProperty.call(slots, slot)
                || Object.prototype.hasOwnProperty.call(previous, slot)) {
                continue;
            }

            if (held[slot] === "asleep") {
                next[slot] = [];
            }
        }

        metrics.gpuProcessRows = next;
    }

    function applyPressure(content) {
        const bounded = metrics.boundedLines(content, 32768, 64, 256);

        if (!bounded) {
            return null;
        }

        const values = {
            some: {
                avg10: 0,
                avg60: 0,
                avg300: 0
            },
            full: {
                avg10: 0,
                avg60: 0,
                avg300: 0
            }
        };
        for (let l = 0; l < bounded.length; l++) {
            const fields = bounded[l].trim().split(/\s+/);
            const kind = fields[0];

            // CPU pressure only exposes a "some" line; memory and I/O have
            // both. Missing lines simply stay at zero.
            if (kind !== "some" && kind !== "full") {
                continue;
            }

            for (let i = 1; i < fields.length; i++) {
                const match = fields[i].match(/^(avg10|avg60|avg300)=([0-9]+(?:\.[0-9]+)?)$/);

                if (match) {
                    const value = Number(match[2]);

                    if (Number.isFinite(value)) {
                        values[kind][match[1]] = value;
                    }
                }
            }
        }

        return values;
    }

    function applyMemoryPressure(content) {
        const values = applyPressure(content);

        if (!values) {
            return;
        }

        metrics.memoryPressure10 = values.some.avg10;
        metrics.memoryPressure60 = values.some.avg60;
        metrics.memoryPressure300 = values.some.avg300;
        metrics.memoryPressureFull10 = values.full.avg10;
        metrics.memoryPressureFull60 = values.full.avg60;
        metrics.memoryPressureFull300 = values.full.avg300;
    }

    function applyCpuPressure(content) {
        const values = applyPressure(content);

        if (!values) {
            return;
        }

        // CPU pressure only has a "some" line: "full" would mean no task at
        // all is running, which the kernel does not define.
        metrics.cpuPressure10 = values.some.avg10;
        metrics.cpuPressure60 = values.some.avg60;
        metrics.cpuPressure300 = values.some.avg300;
    }

    function applyIoPressure(content) {
        const values = applyPressure(content);

        if (!values) {
            return;
        }

        metrics.ioPressure10 = values.some.avg10;
        metrics.ioPressure60 = values.some.avg60;
        metrics.ioPressure300 = values.some.avg300;
        metrics.ioPressureFull10 = values.full.avg10;
        metrics.ioPressureFull60 = values.full.avg60;
        metrics.ioPressureFull300 = values.full.avg300;
    }

    function applyWireless(content) {
        const iface = metrics.networkInterface;
        const lines = metrics.boundedLines(content, 262144, 2048, 512);

        if (!lines || String(content || "").trim() === "") {
            return;
        }

        let level = 0;

        if (iface !== "") {
            for (let i = 2; i < lines.length; i++) {
                const colon = lines[i].indexOf(":");

                if (colon < 0 || lines[i].slice(0, colon).trim() !== iface) {
                    continue;
                }

                const fields = lines[i].slice(colon + 1).trim().split(/\s+/);

                if (fields.length < 4) {
                    return;
                }

                const parsed = Number.parseFloat(fields[2]);

                if (!Number.isFinite(parsed)) {
                    return;
                }

                level = parsed;
                break;
            }
        }

        metrics.wifiLevel = level;
    }

    function applyIfaceIp(content) {
        const fields = String(content || "").trim().split(/\s+/);

        for (let i = 0; i < fields.length - 1; i++) {
            if (fields[i] === "inet") {
                metrics.ifaceIpv4 = fields[i + 1].split("/")[0];
                return;
            }
        }

        metrics.ifaceIpv4 = "";
    }

    function setWanLookupUser(widget, enabled) {
        const wasEnabled = metrics.wanLookupEnabled;

        metrics.wanLookupUsers = withUser(metrics.wanLookupUsers, widget, enabled);

        if (wasEnabled === metrics.wanLookupEnabled) {
            return;
        }

        if (!metrics.wanLookupEnabled) {
            metrics.wanIp = "";
            metrics.wanCountry = "";
            metrics.wanIpUpdatedAt = 0;
        }

        metrics.networkDetailsInvalidated();
    }

    function applyWanIp(content) {
        if (!metrics.wanLookupEnabled) {
            return;
        }

        const text = String(content || "").trim();
        let valid = false;
        let ip = text;
        let country = "";

        // ipinfo.io/json returns {"ip": "...", "country": "FR", ...}; keep a
        // plain-text fallback in case the provider changes.
        if (text.startsWith("{")) {
            try {
                const data = JSON.parse(text);
                ip = String(data.ip || "");
                country = String(data.country || "");
            } catch (error) {
                ip = "";
            }
        }

        // Keep the previous address on a failed lookup, drop anything that is
        // not shaped like an IP (error pages, empty output).
        if (/^[0-9a-fA-F:.]{3,45}$/.test(ip)) {
            metrics.wanIp = ip;
            metrics.wanCountry = country;
            valid = true;
        }

        // Only a successful lookup arms the 5-minute cache; a failed request
        // must retry when the tooltip reopens.
        if (valid) {
            metrics.wanIpUpdatedAt = Date.now();
        }
    }

    function applyVpnInterface(content) {
        const lines = metrics.boundedLines(content, 4096, 8, 64);
        const fields = lines && lines.length > 0 ? String(lines[0]).split("\t") : [];
        const name = String(fields[0] || "").trim();
        const kind = String(fields[1] || "").trim();

        metrics.vpnInterface = /^[A-Za-z0-9_.:-]{1,15}$/.test(name) ? name : "";
        metrics.vpnKind = /^[A-Za-z0-9+./_-]{1,24}$/.test(kind) ? kind : "";
    }

    function refreshNetworkDetails(allowWan) {
        if (!vpnInterfaceProcess.running) {
            vpnInterfaceProcess.running = true;
        }

        if (metrics.networkInterface === "") {
            return;
        }

        // The LAN address, the WAN address, the SSID and the frequency are
        // default rows, so they are refreshed whatever the extended toggle
        // says. Opening the tooltip should not show a level up to 5 s old or a
        // frequency up to 30 s old: read both at once, then let the periodic
        // timers keep them current while the tooltip stays open.
        ifaceIpProcess.running = true;

        if (metrics.activeWifi) {
            procWireless.reload();
            wifiFreqProcess.running = true;
        }

        const now = Date.now();

        // The request belongs to the widget that opened the tooltip, not to
        // whichever instance happened to enable the lookup elsewhere.
        if (allowWan === true && metrics.wanLookupEnabled && now - metrics.wanIpUpdatedAt > 300000) {
            wanIpProcess.running = true;
        }
    }

    function applyWifiFreq(content) {
        const lines = metrics.boundedLines(content, 16384, 128, 512);

        if (!lines) {
            return;
        }

        let freq = 0;
        let ssid = "";
        let signal = 0;

        for (let i = 0; i < lines.length; i++) {
            const line = lines[i];

            if (line.startsWith("freq ")) {
                const value = Number(line.slice(5).trim());

                if (Number.isFinite(value)) {
                    freq = value;
                }
            } else if (line.startsWith("ssid ")) {
                ssid = Sanitize.clean(line.slice(5).trim()).slice(0, 128);
            } else if (line.startsWith("signal ")) {
                const value = Number(line.slice(7).trim());

                if (Number.isFinite(value)) {
                    signal = value;
                }
            }
        }

        metrics.wifiFreqMhz = freq > 0 ? freq : 0;
        metrics.wifiLinkSsid = ssid;
        metrics.wifiLinkSignal = signal;

        // /proc/net/wireless is read by the same tick and carries the level
        // too; keep it, and fall back to the link when it has nothing.
        if (metrics.wifiLevel === 0 && signal !== 0) {
            metrics.wifiLevel = signal;
        }
    }

    function applyPowerRails(content) {
        const lines = metrics.boundedLines(content, 65536, 512, 512);

        if (!lines) {
            return;
        }

        const next = {};

        for (let i = 0; i < lines.length; i++) {
            const fields = lines[i].trim().split("\t");

            if (fields.length === 2 && (fields[0] === "total" || fields[0] === "ac") && fields[1] !== "") {
                next[fields[0]] = fields[1];
            } else if (fields.length === 3 && fields[0] === "rapl" && fields[1] !== "" && fields[2] !== "") {
                next.rapl = fields[1];
                next.raplMax = fields[2];
            }
        }

        // Only publish when the paths change: the FileViews bind to this map.
        if (JSON.stringify(next) !== JSON.stringify(metrics.powerRailPaths)) {
            metrics.powerRailPaths = next;
        }
    }

    function refreshPowerRails() {
        if (!metrics.batteryEnabled) {
            return;
        }

        if (!powerRailProcess.running) {
            powerRailProcess.running = true;
        }
    }

    function applyBrightnessPaths(content) {
        const lines = metrics.boundedLines(content, 65536, 512, 512);

        if (!lines) {
            return;
        }

        const next = {};

        for (let i = 0; i < lines.length; i++) {
            const fields = lines[i].trim().split("\t");

            if (fields.length === 3 && (fields[0] === "screen" || fields[0] === "keyboard") && fields[1] !== "" && fields[2] !== "") {
                next[fields[0]] = fields[1];
                next[fields[0] + "_max"] = fields[2];
            }
        }

        metrics.brightnessDiscovered = true;

        // Only publish when the paths change: the FileViews bind to this map.
        if (JSON.stringify(next) !== JSON.stringify(metrics.brightnessPaths)) {
            metrics.brightnessPaths = next;
        }
    }

    function refreshBrightnessPaths() {
        if (!metrics.brightnessEnabled) {
            return;
        }

        if (!brightnessPathProcess.running) {
            brightnessPathProcess.running = true;
        }
    }

    function applyBrightnessValue(key, content) {
        const value = Number(String(content || "").trim());

        if (!Number.isFinite(value) || value < 0) {
            return;
        }

        if (key === "screen") {
            metrics.screenBrightnessRaw = value;
        } else if (key === "keyboard") {
            metrics.keyboardBrightnessRaw = value;
        }
    }

    function applyBrightnessMaximum(key, content) {
        const value = Number(String(content || "").trim());

        if (!Number.isFinite(value) || value <= 0) {
            return;
        }

        if (key === "screen") {
            metrics.screenBrightnessMax = value;
        } else if (key === "keyboard") {
            metrics.keyboardBrightnessMax = value;
        }
    }

    function applyRaplMax(content) {
        const value = Number(String(content || "").trim());

        if (Number.isFinite(value) && value > 0) {
            metrics.raplMaxUj = value;
        }
    }

    function applyRaplEnergy(content) {
        const raw = Number(String(content || "").trim());

        if (!Number.isFinite(raw) || raw < 0) {
            return;
        }

        const max = metrics.raplMaxUj;
        const now = Date.now();
        const previous = metrics.raplEnergyPrevUj;
        const previousAt = metrics.raplEnergyPrevAt;

        if (previous >= 0 && previousAt > 0 && now > previousAt) {
            const elapsedMs = now - previousAt;

            // The first sample is a baseline; a tiny interval or a long
            // suspend/close gap is not a usable window either.
            if (elapsedMs >= 250 && elapsedMs <= 60000) {
                let delta = NaN;

                if (raw >= previous) {
                    delta = raw - previous;
                } else if (max > 0 && previous <= max && raw <= max) {
                    delta = max - previous + raw;
                }

                if (Number.isFinite(delta) && delta >= 0) {
                    const watts = delta / 1000000 / (elapsedMs / 1000);

                    if (Number.isFinite(watts) && watts >= 0) {
                        metrics.raplPowerW = watts;
                        metrics.raplMeasured = true;
                    }
                }
            } else if (elapsedMs > 60000) {
                metrics.raplPowerW = 0;
                metrics.raplMeasured = false;
            }
        }

        metrics.raplEnergyPrevUj = raw;
        metrics.raplEnergyPrevAt = now;
    }

    function applySystemPower(content) {
        const value = Number(String(content || "").trim());

        metrics.systemPowerW = Number.isFinite(value) && value > 0 ? value / 1000000 : 0;
        metrics.systemPowerAt = metrics.systemPowerW > 0 ? Date.now() : 0;
    }

    function applyAcInputPower(content) {
        const value = Number(String(content || "").trim());

        metrics.acInputPowerW = Number.isFinite(value) && value > 0 ? value / 1000000 : 0;

        if (!metrics.hasSystemRail) {
            metrics.systemPowerW = metrics.acInputPowerW;
            metrics.systemPowerAt = metrics.systemPowerW > 0 ? Date.now() : 0;
        }
    }

    function applyBatteryPowerNow(content) {
        const value = Number(String(content || "").trim());

        metrics.batteryPowerNowW = Number.isFinite(value) ? value / 1000000 : 0;
    }

    function applyCpuFreq(content) {
        const lines = metrics.boundedLines(content, 65536, 2048, 256);

        if (!lines) {
            return;
        }

        const byIndex = Object.create(null);

        for (let i = 0; i < lines.length; i++) {
            const fields = lines[i].trim().split(/\s+/);

            if (fields.length < 2) {
                continue;
            }

            const index = Number(fields[0]);
            const mhz = Number(fields[1]);

            if (Number.isInteger(index) && index >= 0 && index < 1024 && Number.isFinite(mhz) && mhz > 0) {
                byIndex[index] = mhz;
            }
        }

        // Dense array, keeping the CPU index: offline cores read as 0 and
        // render as "--" instead of shifting the labels.
        const frequencies = [];
        const indexes = Object.keys(byIndex).map(Number).sort(function (a, b) { return a - b; });
        const lastIndex = indexes.length > 0 ? indexes[indexes.length - 1] : -1;

        for (let i = 0; i <= lastIndex; i++) {
            frequencies.push(Number(byIndex[i]) || 0);
        }

        metrics.coreFreqMhz = frequencies;
    }

    function applyUptime(content) {
        const lines = metrics.boundedLines(content, 4096, 2, 128);

        if (!lines) {
            return;
        }

        const value = Number(lines[0].trim().split(/\s+/)[0]);

        if (!Number.isFinite(value) || value < 0) {
            return;
        }

        metrics.uptimeSeconds = value;
    }

    function ensureDeps() {
        if (metrics.depsChecked || depsProcess.running) {
            return;
        }

        depsProcess.running = true;
    }

    function applyDeps(content) {
        metrics.depsChecked = true;
        const missing = [];
        const lines = metrics.boundedLines(content, 262144, 1024, 1024);

        if (!lines) {
            return;
        }

        for (let i = 0; i < lines.length; i++) {
            const fields = lines[i].split("\t");

            if (fields.length < 2) {
                continue;
            }

            const kind = fields[0];
            const name = fields[1] || "";

            if ((kind === "required" || kind === "optional") && name !== "") {
                missing.push({
                    kind: kind,
                    name: name,
                    purpose: fields[2] || ""
                });
            }
        }

        metrics.missingDeps = missing;
    }

    function ensureSystemVersions() {
        if (metrics.systemVersionsChecked || systemVersionsProcess.running) {
            return;
        }

        systemVersionsProcess.running = true;
    }

    function applySystemVersions(content) {
        metrics.systemVersionsChecked = true;
        const lines = metrics.boundedLines(content, 16384, 16, 512);

        if (!lines) {
            return;
        }

        for (let i = 0; i < lines.length; i++) {
            const fields = lines[i].split("\t");
            const key = fields[0] || "";
            const value = String(fields[1] || "").trim();

            if (key === "kernel") {
                metrics.kernelVersion = value;
            } else if (key === "omarchy") {
                metrics.omarchyVersion = value;
            } else if (key === "wayland") {
                metrics.waylandVersion = value;
            } else if (key === "hyprland") {
                metrics.hyprlandVersion = value;
            } else if (key === "quickshell") {
                metrics.quickshellVersion = value;
            }
        }
    }

    function ensureInstallDate(force) {
        if (installDateProcess.running) {
            return;
        }

        if (metrics.installDateLoaded && force !== true) {
            return;
        }

        installDateProcess.running = true;
    }

    function applyInstallDate(content) {
        metrics.installDateLoaded = true;
        // system-age.sh prints four lines: installation date, its timestamp,
        // last upgrade date, its timestamp (e.g. "9 sept. 2026", 1788904800).
        const parts = metrics.boundedLines(content, 16384, 16, 512);

        if (!parts) {
            return;
        }

        const value = (parts[0] || "").trim();
        const stamp = Number((parts[1] || "").trim());
        const update = (parts[2] || "").trim();

        metrics.installDate = value !== "" && value.length <= 24 ? value : "";
        metrics.installEpoch = Number.isFinite(stamp) && stamp > 0 ? stamp : 0;
        metrics.updateDate = update !== "" && update.length <= 24 ? update : "";
    }

    function applyPackages(content) {
        // packages.sh prints "<key>\t<count>", one line per reading, with -1
        // for a missing tool.
        const lines = metrics.boundedLines(content, 131072, 1024, 512);

        if (!lines) {
            return;
        }

        const next = {
            pacman_explicit: -1,
            pacman_total: -1,
            pacman_foreign: -1,
            flatpak_user: -1,
            flatpak_system: -1,
            mise_user: -1,
            mise_system: -1,
            omarchy_plugins_enabled: -1,
            omarchy_plugins_total: -1
        };

        for (let i = 0; i < lines.length; i++) {
            const fields = lines[i].trim().split("\t");

            if (fields.length !== 2 || !Object.prototype.hasOwnProperty.call(next, fields[0])) {
                continue;
            }

            const value = Number(fields[1]);

            // Guard against a garbled line: the tooltip prints the number.
            next[fields[0]] = Number.isFinite(value) && value >= -1 && value <= 99999 ? Math.round(value) : -1;
        }

        metrics.pacmanExplicit = next.pacman_explicit;
        metrics.pacmanTotal = next.pacman_total;
        metrics.pacmanForeign = next.pacman_foreign;
        metrics.flatpakUser = next.flatpak_user;
        metrics.flatpakSystem = next.flatpak_system;
        metrics.miseUser = next.mise_user;
        metrics.miseSystem = next.mise_system;
        metrics.omarchyPluginsEnabled = next.omarchy_plugins_enabled;
        metrics.omarchyPluginsTotal = next.omarchy_plugins_total;
    }

    function applyUpdates(content) {
        // updates.sh prints "<key>\t<count>", one line per ecosystem, with -1
        // when the check could not be made, then "<key>_name\t<name>" lines
        // for the packages behind those counts.
        const lines = metrics.boundedLines(content, 262144, 4096, 512);

        if (!lines) {
            return;
        }

        const next = {
            pacman: -1,
            flatpak: -1,
            mise: -1
        };
        const names = {
            pacman: [],
            flatpak: [],
            mise: []
        };
        const nameKeys = {
            pacman_name: "pacman",
            flatpak_name: "flatpak",
            mise_name: "mise"
        };

        for (let i = 0; i < lines.length; i++) {
            const fields = lines[i].trim().split("\t");

            if (fields.length !== 2) {
                continue;
            }

            if (Object.prototype.hasOwnProperty.call(nameKeys, fields[0])) {
                // A package name is shown as text: drop the control characters
                // that would otherwise be read as tooltip type markers.
                const clean = Sanitize.clean(String(fields[1] || ""))
                    .trim()
                    .slice(0, 120);
                const list = names[nameKeys[fields[0]]];

                if (clean !== "" && list.length < 200) {
                    list.push(clean);
                }

                continue;
            }

            if (!Object.prototype.hasOwnProperty.call(next, fields[0])) {
                continue;
            }

            const value = Number(fields[1]);

            next[fields[0]] = Number.isFinite(value) && value >= -1 && value <= 99999 ? Math.round(value) : -1;
        }

        metrics.updatesPacman = next.pacman;
        metrics.updatesFlatpak = next.flatpak;
        metrics.updatesMise = next.mise;
        metrics.updatesPacmanNames = names.pacman;
        metrics.updatesFlatpakNames = names.flatpak;
        metrics.updatesMiseNames = names.mise;
        metrics.updatesCheckedAt = Date.now();
    }

    // Ask for a fresh upgrade picture. `throttleMs` keeps a repeated request
    // (every hover of the packages segment) away from the mirrors. A forced
    // request (throttle 0) queues behind a check that is already running.
    function refreshUpdates(throttleMs) {
        const wait = Math.max(0, Number(throttleMs) || 0);

        if (updatesProcess.running) {
            if (wait === 0) {
                metrics.updatesRefreshPending = true;
            }

            return;
        }

        if (wait > 0 && Date.now() - metrics.updatesCheckedAt < wait) {
            return;
        }

        metrics.updatesRefreshPending = false;
        updatesProcess.running = true;
    }

    // pacman writes its transaction to pacman.log: once the writes settle,
    // refresh the pending counts, the installed package counts and the
    // installation/update dates instead of waiting for the hourly check.
    function refreshAfterPackageTransaction() {
        if (metrics.packagesEnabled) {
            if (!packagesProcess.running) {
                packagesProcess.running = true;
            }

            metrics.refreshUpdates(0);
        }

        metrics.ensureInstallDate(true);
    }

    function setPackagesUser(widget, enabled) {
        const wasEnabled = metrics.packagesEnabled;

        metrics.packagesUsers = withUser(metrics.packagesUsers, widget, enabled);

        if (enabled && !wasEnabled && !packagesProcess.running) {
            packagesProcess.running = true;
        }
    }

    function applyBatteryTemperature(content) {
        const value = Number(String(content || "").trim());

        metrics.batteryTemperatureC = Number.isFinite(value) && value > 0 ? value / 10 : 0;
    }

    function applyBatteryCycles(content) {
        const value = Number(String(content).trim());
        metrics.batteryCycles = Number.isFinite(value) ? Math.max(0, Math.round(value)) : 0;
    }

    FileView {
        id: procStat
        path: metrics.cpuEnabled || metrics.loadEnabled ? "/proc/stat" : ""
        onLoaded: metrics.applyCpuTimes(text())
    }

    FileView {
        id: procMemInfo
        path: metrics.memoryEnabled || metrics.swapEnabled ? "/proc/meminfo" : ""
        onLoaded: metrics.applyMemoryInfo(text())
    }

    FileView {
        id: zswapEnabledFile
        path: metrics.swapEnabled ? "/sys/module/zswap/parameters/enabled" : ""
        printErrors: false
        onLoaded: metrics.zswapEnabled = String(text()).trim() === "Y"
        onLoadFailed: metrics.zswapEnabled = false
    }

    FileView {
        id: procLoadAvg
        path: metrics.loadEnabled ? "/proc/loadavg" : ""
        onLoaded: metrics.applyLoad(text())
    }

    FileView {
        id: memoryPressureFile
        path: metrics.pressureEnabled ? "/proc/pressure/memory" : ""
        printErrors: false
        onLoaded: metrics.applyMemoryPressure(text())
    }

    FileView {
        id: ioPressureFile
        path: metrics.pressureEnabled ? "/proc/pressure/io" : ""
        printErrors: false
        onLoaded: metrics.applyIoPressure(text())
    }

    FileView {
        id: cpuPressureFile
        path: metrics.pressureEnabled ? "/proc/pressure/cpu" : ""
        printErrors: false
        onLoaded: metrics.applyCpuPressure(text())
    }

    FileView {
        id: procDiskStats
        path: metrics.diskEnabled ? "/proc/diskstats" : ""
        onLoaded: metrics.applyDiskIo(text())
    }

    FileView {
        id: procWireless
        path: metrics.wifiDetailEnabled ? "/proc/net/wireless" : ""
        printErrors: false
        onLoaded: metrics.applyWireless(text())
    }

    FileView {
        id: bootIdFile

        path: "/proc/sys/kernel/random/boot_id"
        printErrors: false
        onLoaded: {
            metrics.bootId = String(text()).trim();
            metrics.bootIdLoaded = true;
            metrics.readPowerStateIfReady();
            metrics.applyPendingHistory();
        }
        onLoadFailed: {
            metrics.bootId = "";
            metrics.pendingHistory = null;
            metrics.bootIdLoaded = true;
            metrics.readPowerStateIfReady();
        }
    }

    FileView {
        id: procUptime
        path: metrics.uptimeEnabled ? "/proc/uptime" : ""
        onLoaded: metrics.applyUptime(text())
    }

    FileView {
        id: batteryTempFile
        path: metrics.batteryEnabled ? metrics.batteryTempPath : ""
        printErrors: false
        onLoaded: metrics.applyBatteryTemperature(text())
    }

    Timer {
        // The pack temperature moves slowly; a minute is plenty and costs one
        // sysfs read, no process.
        interval: 60000
        running: metrics.batteryTempPath !== "" && metrics.batteryEnabled
        repeat: true

        onTriggered: batteryTempFile.reload()
    }

    FileView {
        id: batteryCyclesFile
        path: metrics.batteryEnabled ? metrics.batteryCyclePath : ""
        printErrors: false
        onLoaded: metrics.applyBatteryCycles(text())
        onLoadFailed: metrics.batteryCycles = 0
    }

    FileView {
        id: procNetRoute
        path: metrics.networkEnabled ? "/proc/net/route" : ""
        onLoaded: metrics.applyNetRoute(text())
    }

    FileView {
        id: procNetIpv6Route
        path: metrics.networkEnabled ? "/proc/net/ipv6_route" : ""
        printErrors: false
        onLoaded: metrics.applyNetIpv6Route(text())
        onLoadFailed: metrics.networkRouteV6 = ""
    }

    FileView {
        id: procNetDev
        path: metrics.networkEnabled ? "/proc/net/dev" : ""
        onLoaded: metrics.applyNetDev(text())
    }

    // getent rather than /etc/passwd: systemd's dynamic users (62454 and
    // friends) only exist through NSS.
    Process {
        id: passwdProcess

        command: ["timeout", "3", "getent", "passwd"]

        stdout: StdioCollector {
            id: passwdOutput
            waitForEnd: true
            onStreamFinished: metrics.applyPasswd(passwdOutput.text)
        }

        onExited: function (exitCode, exitStatus) {
            metrics.userNamesLoaded = true;
        }
    }

    FileView {
        id: procSwaps
        path: metrics.swapEnabled ? "/proc/swaps" : ""
        onLoaded: metrics.applySwapDevices(text())
    }

    FileView {
        id: procCpuInfo
        path: metrics.cpuEnabled || metrics.loadEnabled ? "/proc/cpuinfo" : ""

        onLoaded: {
            const lines = metrics.boundedLines(text(), 2097152, 32768, 512);

            if (!lines) {
                return;
            }

            let count = 0;

            for (let i = 0; i < lines.length; i++) {
                if (lines[i].startsWith("processor")) {
                    count++;
                }
            }

            if (count > 0) {
                metrics.nproc = Math.max(1, count);
            }
        }
    }

    Instantiator {
        model: metrics.zramDevices

        delegate: Item {
            id: zramDelegate

            required property string modelData

            FileView {
                id: zramStat

                path: metrics.swapDetailEnabled ? "/sys/block/" + zramDelegate.modelData + "/mm_stat" : ""
                printErrors: false
                onLoaded: metrics.applyZramStat(zramDelegate.modelData, text())
            }

            Timer {
                interval: metrics.slowIntervalMs
                running: metrics.swapDetailEnabled
                repeat: true
                triggeredOnStart: true

                onTriggered: zramStat.reload()
            }
        }
    }

    // Slow loop: the bar values beyond the fast ones (disk usage, temperature,
    // uptime) plus the tooltip details that do not need Fast (swap devices,
    // zram/zswap, package counts). Alerts keep their own 60 s timer and
    // battery cycles their hourly one.
    Timer {
        interval: metrics.slowIntervalMs
        running: metrics.diskEnabled || metrics.temperatureEnabled || metrics.uptimeEnabled || metrics.swapDetailEnabled || metrics.networkEnabled || metrics.packagesEnabled
        repeat: true
        triggeredOnStart: true

        onTriggered: {
            if (metrics.diskEnabled) {
                mountProcess.running = true;
            }

            if (metrics.packagesEnabled && !packagesProcess.running) {
                packagesProcess.running = true;
            }

            if (metrics.swapDetailEnabled) {
                procSwaps.reload();
                zswapEnabledFile.reload();
            }

            if (metrics.temperatureEnabled) {
                temperatureProcess.running = true;
            }

            if (metrics.networkEnabled) {
                procNetRoute.reload();
                procNetIpv6Route.reload();
                if (!vpnInterfaceProcess.running) {
                    vpnInterfaceProcess.running = true;
                }
            }

            // A desktop NET bubble stays open: keep the frequency and the
            // SSID as fresh as the signal, on the slow cadence.
            if (metrics.wifiDetailEnabled && metrics.activeWifi) {
                wifiFreqProcess.running = true;
            }

            if (metrics.uptimeEnabled) {
                procUptime.reload();
            }
        }
    }

    // Disk I/O rates feed the graph, so they are read while the DISK module is
    // visible; the Wi-Fi signal stays tooltip-only.
    Timer {
        interval: metrics.fastIntervalMs
        running: metrics.diskEnabled || metrics.wifiDetailEnabled
        repeat: true
        triggeredOnStart: true

        onTriggered: {
            if (metrics.diskEnabled) {
                procDiskStats.reload();
            }

            if (metrics.wifiDetailEnabled && metrics.activeWifi) {
                procWireless.reload();
            }
        }
    }

    Timer {
        // The sensors are read at the slow cadence; the graph samples the last
        // reading every second so its window stays one minute.
        interval: metrics.fastIntervalMs
        running: metrics.temperatureEnabled
        repeat: true
        triggeredOnStart: true

        onTriggered: {
            if (metrics.hasTemperature) {
                metrics.pushHistory("tempHistory", metrics.temperatureC);
            }
        }
    }

    Timer {
        // Battery flow: the pack rate while it supplies the machine, the charge
        // rate while it charges. Pack only: the machine's draw has its own
        // series (systemPowerHistory), so a pack at rest on mains plots a flat
        // line rather than borrowing the machine's watts. It follows the
        // Battery data source, not merely the presence of a battery.
        interval: metrics.fastIntervalMs
        running: metrics.batteryEnabled && metrics.hasBattery
        repeat: true
        triggeredOnStart: true

        onTriggered: {
            if (!metrics.hasBattery) {
                return;
            }

            const now = Date.now();
            // The pack only. The machine's draw is its own series now
            // (systemPowerHistory), read from the SMC rail.
            const packW = metrics.batteryPowerNowW !== 0 ? Math.abs(metrics.batteryPowerNowW) : Math.abs(metrics.batteryPowerW);
            const outW = metrics.batteryCharging ? 0 : packW;
            const inW = metrics.batteryCharging ? packW : 0;

            metrics.pushRateHistory("powerOutHistory", outW);
            metrics.pushRateHistory("powerInHistory", inW);
            const elapsed = metrics.powerAverageAt > 0 ? Math.min(60000, now - metrics.powerAverageAt) : 0;
            const total = outW + inW;

            if (elapsed > 0) {
                // Exponential average with a 15-minute time constant: no ring
                // of 900 samples, and it follows a change of use in minutes.
                const alpha = 1 - Math.exp(-elapsed / (15 * 60 * 1000));

                metrics.powerAverageW = metrics.powerAverageW > 0 ? metrics.powerAverageW + alpha * (total - metrics.powerAverageW) : total;
            } else {
                metrics.powerAverageW = total;
            }

            metrics.powerAverageAt = now;
        }
    }

    Timer {
        id: diskIoWarmup

        interval: 250
        repeat: false
        running: metrics.diskEnabled

        onTriggered: procDiskStats.reload()
    }

    Timer {
        // Cycle count only changes when a full cycle completes, so an hourly
        // refresh is plenty; the FileView already loads once the path exists.
        interval: 3600000
        running: metrics.batteryEnabled && metrics.batteryCyclePath !== ""
        repeat: true

        onTriggered: batteryCyclesFile.reload()
    }

    Process {
        id: brightnessPathProcess

        command: ["timeout", "5", "bash", metrics.brightnessPathsScriptPath]

        stdout: StdioCollector {
            id: brightnessPathOutput
            waitForEnd: true
            onStreamFinished: metrics.applyBrightnessPaths(brightnessPathOutput.text)
        }
    }

    FileView {
        id: screenBrightnessFile
        path: metrics.brightnessPaths.screen || ""
        printErrors: false
        onLoaded: metrics.applyBrightnessValue("screen", text())
        // A renumbered device leaves a dead path behind: discover again.
        onLoadFailed: {
            if (String(metrics.brightnessPaths.screen || "") !== "") {
                metrics.refreshBrightnessPaths();
            }
        }
    }

    FileView {
        id: screenBrightnessMaxFile
        path: metrics.brightnessPaths.screen_max || ""
        printErrors: false
        onLoaded: metrics.applyBrightnessMaximum("screen", text())
    }

    FileView {
        id: keyboardBrightnessFile
        path: metrics.brightnessPaths.keyboard || ""
        printErrors: false
        onLoaded: metrics.applyBrightnessValue("keyboard", text())
        onLoadFailed: {
            if (String(metrics.brightnessPaths.keyboard || "") !== "") {
                metrics.refreshBrightnessPaths();
            }
        }
    }

    FileView {
        id: keyboardBrightnessMaxFile
        path: metrics.brightnessPaths.keyboard_max || ""
        printErrors: false
        onLoaded: metrics.applyBrightnessMaximum("keyboard", text())
    }

    Timer {
        // Backlight levels change when the user presses a brightness key, but
        // they only belong to the extended POWER tooltip or desktop bubble.
        interval: 5000
        running: metrics.brightnessEnabled && metrics.hasBrightness
        repeat: true
        triggeredOnStart: true

        onTriggered: {
            if (metrics.hasScreenBrightness) {
                screenBrightnessFile.reload();
            }

            if (metrics.hasKeyboardBrightness) {
                keyboardBrightnessFile.reload();
            }
        }
    }

    Process {
        id: powerRailProcess

        command: ["timeout", "5", "bash", metrics.powerRailsScriptPath]

        stdout: StdioCollector {
            id: powerRailOutput
            waitForEnd: true
            onStreamFinished: metrics.applyPowerRails(powerRailOutput.text)
        }
    }

    FileView {
        id: systemPowerFile
        path: metrics.powerRailPaths.total || ""
        printErrors: false
        onLoaded: metrics.applySystemPower(text())
        // A renumbered hwmon leaves a dead path behind: discover again.
        onLoadFailed: {
            if (metrics.hasSystemRail) {
                metrics.refreshPowerRails();
            }
        }
    }

    FileView {
        id: acPowerFile
        path: metrics.powerRailPaths.ac || ""
        printErrors: false
        onLoaded: metrics.applyAcInputPower(text())
        onLoadFailed: {
            if (String(metrics.powerRailPaths.ac || "") !== "") {
                metrics.refreshPowerRails();
            }
        }
    }

    FileView {
        id: raplEnergyFile
        path: metrics.powerRailPaths.rapl || ""
        printErrors: false
        onLoaded: metrics.applyRaplEnergy(text())
        onLoadFailed: {
            metrics.raplPowerW = 0;
            metrics.raplMeasured = false;
            metrics.raplEnergyPrevUj = -1;
            metrics.raplEnergyPrevAt = 0;
        }
    }

    FileView {
        id: raplMaxFile
        path: metrics.powerRailPaths.raplMax || ""
        printErrors: false
        onLoaded: metrics.applyRaplMax(text())
    }

    Timer {
        // Permission rules can be added while the shell stays running; retry
        // the RAPL files once a minute until the first sample is readable.
        interval: 60000
        running: metrics.batteryEnabled && metrics.hasRapl && !metrics.raplMeasured
        repeat: true

        onTriggered: {
            raplEnergyFile.reload();
            raplMaxFile.reload();
        }
    }

    FileView {
        id: batteryPowerNowFile
        path: metrics.batteryPowerNowPath
        printErrors: false
        onPathChanged: metrics.batteryPowerNowW = 0
        onLoaded: metrics.applyBatteryPowerNow(text())
        onLoadFailed: metrics.batteryPowerNowW = 0
    }

    Timer {
        // Rails and pack power at the fast cadence while the Power data source
        // is collected: the graphs need one sample per tick, and a sysfs read
        // costs nothing (no process).
        interval: metrics.fastIntervalMs
        running: metrics.batteryEnabled
        repeat: true

        onTriggered: {
            if (metrics.hasPowerRail) {
                if (metrics.hasSystemRail) {
                    systemPowerFile.reload();
                }

                acPowerFile.reload();
                metrics.pushRateHistory("systemPowerHistory", metrics.systemPowerW);
            }

            if (metrics.hasRapl) {
                raplEnergyFile.reload();
                raplMaxFile.reload();
            }

            batteryPowerNowFile.reload();
        }
    }

    Timer {
        interval: metrics.fastIntervalMs
        running: metrics.fastEnabled || metrics.pressureEnabled
        repeat: true
        triggeredOnStart: true

        onTriggered: {
            // Parsing happens in onLoaded, never by reading text() right
            // after reload() (that would return stale data). Each file is
            // only read while a collected source consumes it.
            if (metrics.cpuEnabled || metrics.loadEnabled) {
                procStat.reload();
            }

            if (metrics.memoryEnabled || metrics.swapEnabled) {
                procMemInfo.reload();
            }

            if (metrics.loadEnabled) {
                procLoadAvg.reload();
            }

            if (metrics.networkEnabled) {
                procNetDev.reload();
            }

            // PSI rides this tick rather than a timer of its own: the three
            // averages are what a bubble shows, and an existing tick makes
            // them live for the cost of three pseudo-file reads. A desktop
            // stack keeps the readers alive, so the sampling follows
            // `pressureEnabled` and nothing else.
            if (metrics.pressureEnabled) {
                memoryPressureFile.reload();
                ioPressureFile.reload();
                cpuPressureFile.reload();
            }
        }
    }

    Process {
        id: netSessionProcess

        command: ["timeout", "5", "bash", metrics.netSessionScriptPath, "read"]

        stdout: StdioCollector {
            id: netSessionOutput
            waitForEnd: true
            onStreamFinished: metrics.applyNetSession(netSessionOutput.text)
        }

        onExited: function (exitCode, exitStatus) {
            // A missing file is a valid fresh session, not a failed load. A
            // timeout or read error still unlocks the incremental counters so
            // the session does not stay frozen forever.
            metrics.netSessionLoaded = true;
        }
    }

    Timer {
        // The timer runs whenever network collection is enabled and the saved
        // baseline has loaded, even with no NET tooltip open: deltas keep
        // accumulating from that moment. The write is skipped while the
        // totals did not move; at most a minute of traffic is lost when the
        // shell restarts.
        interval: 60000
        running: metrics.networkEnabled && metrics.netSessionLoaded
        repeat: true
        onTriggered: metrics.saveNetSession()
    }

    Process {
        id: diskDeviceFilter

        command: ["timeout", "5", "bash", metrics.diskDevicesScriptPath]

        stdout: StdioCollector {
            id: diskDeviceStatusOutput
            waitForEnd: true
            onStreamFinished: metrics.applyDiskDeviceStatus(diskDeviceStatusOutput.text)
        }
    }

    Process {
        id: mountProcess

        command: ["timeout", "5", "findmnt", "-rn", "-b", "-o", "TARGET,SOURCE,FSTYPE,SIZE,USED,AVAIL", "-t", "ext2,ext3,ext4,btrfs,xfs,f2fs,vfat,exfat,ntfs,ntfs3,iso9660,udf,zfs,bcachefs,overlay,fuseblk,jfs,reiserfs,nilfs2,hfs,hfsplus,ufs"]

        stdout: StdioCollector {
            id: mountOutput
            waitForEnd: true
            onStreamFinished: metrics.applyMounts(mountOutput.text)
        }

        onExited: function (exitCode, exitStatus) {
            // Do not keep rows for a filesystem that findmnt could not
            // confirm (timeout or hard failure); exit 1 simply means no match.
            if (exitCode !== 0 && exitCode !== 1) {
                metrics.mounts = [];
                metrics.diskPercent = 0;
            }

            if (exitCode !== 0 && exitCode !== 1 && exitCode !== 124) {
                console.warn("yassm: findmnt exited with", exitCode);
            }
        }
    }

    Timer {
        // Follow the Slow sampling setting (5–30 s, default 10 s).
        interval: metrics.slowIntervalMs
        running: metrics.pingEnabled
        repeat: true
        triggeredOnStart: true

        onTriggered: {
            // The latency row measures the local gateway; it never needs the
            // public address lookup or an external host.
            if (metrics.gatewayV4 !== "") {
                pingProcess.running = true;
            } else {
                metrics.pingMs = 0;
                metrics.pingMeasured = true;
            }
        }
    }

    Process {
        id: pingProcess

        command: ["timeout", "3", "ping", "-c", "1", "-W", "1", metrics.gatewayV4]

        stdout: StdioCollector {
            id: pingOutput
            waitForEnd: true
            onStreamFinished: metrics.applyPing(pingOutput.text)
        }

        onExited: function (exitCode, exitStatus) {
            if (exitCode !== 0) {
                metrics.pingMs = 0;
                metrics.pingMeasured = true;
            }
        }
    }

    Timer {
        // The external probe is a named opt-in; it only runs while a NET
        // consumer that enabled it is open.
        interval: metrics.slowIntervalMs
        running: metrics.externalPingEnabled
        repeat: true
        triggeredOnStart: true

        onTriggered: externalPingProcess.running = true
    }

    Process {
        id: externalPingProcess

        command: ["timeout", "3", "ping", "-c", "1", "-W", "1", "ping.omacom.io"]

        stdout: StdioCollector {
            id: externalPingOutput
            waitForEnd: true
            onStreamFinished: metrics.applyExternalPing(externalPingOutput.text)
        }

        onExited: function (exitCode, exitStatus) {
            if (exitCode !== 0) {
                metrics.externalPingMs = 0;
                metrics.externalPingMeasured = true;
            }
        }
    }

    Timer {
        // A long-lived disk surface keeps the network-mount user active:
        // refresh slowly instead of freezing the first answer forever.
        interval: Math.max(30000, metrics.slowIntervalMs)
        running: metrics.networkMountEnabled
        repeat: true

        onTriggered: {
            if (metrics.networkMountEnabled && !networkMountProcess.running) {
                networkMountProcess.running = true;
            }
        }
    }

    Process {
        id: networkMountProcess

        // Two seconds is already generous for a healthy server; a dead mount
        // is killed before it can affect the disk tooltip.
        command: ["timeout", "2", "findmnt", "-rn", "-b", "-o", "TARGET,SOURCE,FSTYPE,SIZE,USED,AVAIL", "-t", "nfs,nfs4,cifs,smb3"]

        stdout: StdioCollector {
            id: networkMountOutput
            waitForEnd: true
            onStreamFinished: metrics.applyNetworkMounts(networkMountOutput.text)
        }

        onExited: function (exitCode, exitStatus) {
            if (exitCode !== 0) {
                // Timeout, no match or error: never keep a stale network row.
                metrics.networkMounts = [];
            }

            if (exitCode !== 0 && exitCode !== 1 && exitCode !== 124) {
                console.warn("yassm: network findmnt exited with", exitCode);
            }
        }
    }

    Process {
        id: temperatureProcess

        command: ["timeout", "5", "bash", metrics.temperatureScriptPath]

        stdout: StdioCollector {
            id: temperatureOutput
            waitForEnd: true
            onStreamFinished: metrics.applyTemperatures(temperatureOutput.text)
        }

        onExited: function (exitCode, exitStatus) {
            if (exitCode !== 0 && exitCode !== 124) {
                console.warn("yassm: temperature scan exited with", exitCode);
            }
        }
    }

    Process {
        id: systemdStatsProcess

        command: ["timeout", "5", "bash", metrics.systemdStatsScriptPath]

        stdout: StdioCollector {
            id: systemdStatsOutput
            waitForEnd: true
            onStreamFinished: metrics.applySystemdStats(systemdStatsOutput.text)
        }
    }

    Timer {
        interval: metrics.slowIntervalMs
        running: metrics.systemdStatsEnabled
        repeat: true

        onTriggered: {
            if (!systemdStatsProcess.running) {
                systemdStatsProcess.running = true;
            }
        }
    }

    Process {
        id: depsProcess

        command: ["timeout", "5", "bash", metrics.depsScriptPath]

        stdout: StdioCollector {
            id: depsOutput
            waitForEnd: true
            onStreamFinished: metrics.applyDeps(depsOutput.text)
        }

        onExited: function (exitCode, exitStatus) {
            metrics.depsChecked = true;
        }
    }

    Process {
        id: systemVersionsProcess

        command: ["timeout", "3", "bash", "-c", "printf 'kernel\\t%s\\n' \"$(cat /proc/sys/kernel/osrelease 2>/dev/null || uname -r)\"; printf 'omarchy\\t%s\\n' \"$(omarchy version 2>/dev/null | head -n 1)\"; printf 'wayland\\t%s\\n' \"$(pkg-config --modversion wayland-client 2>/dev/null || pacman -Q wayland 2>/dev/null | awk '{print $2}' || dpkg-query -W -f='${Version}' libwayland-client0 2>/dev/null)\"; printf 'hyprland\\t%s\\n' \"$(hyprctl version 2>/dev/null | head -n 1 | cut -d' ' -f2)\"; printf 'quickshell\\t%s\\n' \"$(quickshell --version 2>/dev/null | head -n 1 | cut -d' ' -f2)\""]

        stdout: StdioCollector {
            id: systemVersionsOutput
            waitForEnd: true
            onStreamFinished: metrics.applySystemVersions(systemVersionsOutput.text)
        }

        onExited: function (exitCode, exitStatus) {
            metrics.systemVersionsChecked = true;
        }
    }

    Process {
        id: installDateProcess

        command: ["timeout", "5", "bash", metrics.installDateScriptPath]

        stdout: StdioCollector {
            id: installDateOutput
            waitForEnd: true
            onStreamFinished: metrics.applyInstallDate(installDateOutput.text)
        }

        onExited: function (exitCode, exitStatus) {
            metrics.installDateLoaded = true;
        }
    }

    Process {
        id: packagesProcess

        command: ["timeout", "10", "bash", metrics.packagesScriptPath]

        stdout: StdioCollector {
            id: packagesOutput
            waitForEnd: true
            onStreamFinished: metrics.applyPackages(packagesOutput.text)
        }
    }

    Process {
        id: updatesProcess

        // The script bounds its own registry call (30 s); the outer timeout
        // only protects the tick from a wedged flatpak or pacman.
        command: ["timeout", "60", "bash", metrics.updatesScriptPath]

        stdout: StdioCollector {
            id: updatesOutput
            waitForEnd: true
            onStreamFinished: metrics.applyUpdates(updatesOutput.text)
        }

        onExited: function (exitCode, exitStatus) {
            if (metrics.updatesRefreshPending) {
                metrics.updatesRefreshPending = false;
                Qt.callLater(function () {
                    updatesProcess.running = true;
                });
            }
        }
    }

    Timer {
        interval: metrics.updatesIntervalMs
        running: metrics.packagesEnabled
        repeat: true
        triggeredOnStart: true

        onTriggered: {
            if (!updatesProcess.running) {
                updatesProcess.running = true;
            }
        }
    }

    // A pacman transaction rewrites pacman.log. Debounce the burst of writes
    // from the transaction and refresh once it settles; the hourly timer
    // remains the fallback for flatpak and mise and for mirrors that change
    // without a local pacman transaction.
    FileView {
        id: pacmanLogFile

        path: metrics.packagesEnabled ? "/var/log/pacman.log" : ""
        watchChanges: true
        printErrors: false
        onFileChanged: pacmanLogDebounce.restart()
    }

    Timer {
        id: pacmanLogDebounce

        interval: 4000
        repeat: false

        onTriggered: {
            pacmanLogFile.reload();
            metrics.refreshAfterPackageTransaction();
        }
    }

    Process {
        id: ifaceIpProcess

        command: ["timeout", "3", "ip", "-4", "-o", "addr", "show", "dev", metrics.networkInterface]

        stdout: StdioCollector {
            id: ifaceIpOutput
            waitForEnd: true
            onStreamFinished: metrics.applyIfaceIp(ifaceIpOutput.text)
        }
    }

    Process {
        id: selfUidProcess

        command: ["timeout", "3", "id", "-u"]

        stdout: StdioCollector {
            id: selfUidOutput
            waitForEnd: true

            onStreamFinished: {
                const value = Number(selfUidOutput.text.trim());

                if (Number.isFinite(value)) {
                    metrics.selfUid = Math.round(value);
                }
            }
        }

        onExited: function (exitCode, exitStatus) {
            metrics.selfUidLoaded = true;
        }
    }

    Process {
        id: powerStateProcess

        command: ["timeout", "3", "bash", metrics.powerStateScriptPath, "read"]

        stdout: StdioCollector {
            id: powerStateOutput
            waitForEnd: true
            onStreamFinished: metrics.applyPowerState(powerStateOutput.text)
        }
    }

    Process {
        id: wanIpProcess

        // The script caps the response before it reaches the collector: the
        // timeout only limits duration, not size.
        command: ["timeout", "8", "bash", metrics.wanLookupScriptPath]

        stdout: StdioCollector {
            id: wanIpOutput
            waitForEnd: true
            onStreamFinished: metrics.applyWanIp(wanIpOutput.text)
        }
    }

    Process {
        id: wifiFreqProcess

        command: ["timeout", "5", "bash", metrics.wifiFreqScriptPath, metrics.networkInterface]

        stdout: StdioCollector {
            id: wifiFreqOutput
            waitForEnd: true
            onStreamFinished: metrics.applyWifiFreq(wifiFreqOutput.text)
        }
    }

    Timer {
        // Only shown in the NET tooltip: sample it while that tooltip is
        // open (roaming is the only thing that changes the frequency).
        interval: metrics.fastIntervalMs
        running: metrics.wifiDetailEnabled && metrics.activeWifi
        repeat: true
        triggeredOnStart: true

        onTriggered: wifiFreqProcess.running = true
    }

    Process {
        id: cpuFreqProcess

        command: ["timeout", "5", "bash", metrics.cpuFreqScriptPath]

        stdout: StdioCollector {
            id: cpuFreqOutput
            waitForEnd: true
            onStreamFinished: metrics.applyCpuFreq(cpuFreqOutput.text)
        }
    }

    Timer {
        // Per-core frequencies follow the fast loop while the CPU tooltip is
        // open; the script is only a few milliseconds.
        interval: metrics.fastIntervalMs
        running: metrics.cpuFreqEnabled
        repeat: true
        triggeredOnStart: true

        onTriggered: cpuFreqProcess.running = true
    }

    Timer {
        // While a condition is over its threshold, the age has to flip the
        // alert even when no sample is due (battery health is static, disk
        // follows the slow cadence).
        interval: 1000
        running: metrics.diskAlertSince > 0 || metrics.memoryAlertSince > 0 || metrics.batteryAlertSince > 0 || metrics.cpuAlertSince > 0 || metrics.loadAlertSince > 0
        repeat: true

        onTriggered: metrics.updateAlertStates()
    }

    Process {
        id: alertsProcess

        command: ["timeout", "10", "bash", metrics.alertsScriptPath, "all", String(Math.round(Number(metrics.alertSettings.age) || 0))]

        stdout: StdioCollector {
            id: alertsOutput
            waitForEnd: true
            onStreamFinished: metrics.applyAlerts(alertsOutput.text)
        }
    }

    Timer {
        interval: metrics.alertsIntervalMs
        running: metrics.alertsEnabled
        repeat: true
        triggeredOnStart: true

        onTriggered: alertsProcess.running = true
    }

    // Same uplink, different network: the cached LAN and public addresses
    // belong to the previous Wi-Fi network, so drop them without waiting for
    // the five-minute TTL.
    onWifiSsidChanged: {
        if (!metrics.activeWifi) {
            return;
        }

        metrics.ifaceIpv4 = "";
        metrics.wanIp = "";
        metrics.wanCountry = "";
        metrics.wanIpUpdatedAt = 0;
        metrics.networkDetailsInvalidated();
    }

    Process {
        id: vpnInterfaceProcess

        command: ["timeout", "1", "bash", metrics.vpnScriptPath]

        stdout: StdioCollector {
            id: vpnInterfaceOutput
            waitForEnd: true
            onStreamFinished: metrics.applyVpnInterface(vpnInterfaceOutput.text)
        }
    }

    Process {
        id: netProcProcess

        command: ["timeout", "3", "/usr/bin/python3", "-I", metrics.netProcScriptPath]
        stdout: StdioCollector {
            id: netProcOutput
            waitForEnd: true
            onStreamFinished: metrics.applyNetworkProcs(netProcOutput.text)
        }
    }

    // Keep the NET process baseline warm while NET is collected: a hover
    // then shows the last rows at once and the immediate scan refines them,
    // instead of starting from an empty baseline and waiting a warmup tick.
    Timer {
        id: netProcWarm
        interval: 15000
        repeat: true
        running: metrics.networkEnabled && !metrics.networkProcEnabled
        triggeredOnStart: true
        onTriggered: {
            if (!netProcProcess.running) {
                netProcProcess.running = true;
            }
        }
    }

    Timer {
        id: netProcWarmup
        interval: 250
        repeat: false
        onTriggered: {
            if (!metrics.networkProcEnabled) {
                return;
            }

            // The second sample gives the first one a baseline to diff the
            // socket counters against. If the first scan is still running,
            // retry shortly instead of skipping it and waiting for the fast
            // tick (the table would stay empty for a second or two).
            if (netProcProcess.running) {
                netProcWarmup.interval = 100;
                netProcWarmup.restart();
                return;
            }

            netProcWarmup.interval = 250;
            netProcProcess.running = true;
        }
    }

    Timer {
        interval: metrics.fastIntervalMs
        running: metrics.networkProcEnabled
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!netProcProcess.running) {
                netProcProcess.running = true;
            }
        }
    }

    Process {
        id: gpuProcProcess

        command: ["timeout", "5", "/usr/bin/python3", "-I", metrics.gpuProcScriptPath, String(metrics.fastIntervalMs), String(metrics.processLimit)]
        stdout: StdioCollector {
            id: gpuProcOutput
            waitForEnd: true
            onStreamFinished: metrics.applyGpuProcesses(gpuProcOutput.text)
        }
    }

    Timer {
        id: gpuProcWarmup
        interval: 250
        repeat: false
        onTriggered: {
            if (metrics.gpuProcEnabled && !gpuProcProcess.running) {
                metrics.launchGpuProc();
            }
        }
    }

    Timer {
        interval: metrics.fastIntervalMs
        running: metrics.gpuProcEnabled
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            if (!gpuProcProcess.running) {
                metrics.launchGpuProc();
            }
        }
    }

    Process {
        id: gpuDetector

        command: ["timeout", "5", "bash", metrics.gpuDetectScriptPath]

        stdout: SplitParser {
            onRead: data => {
                try {
                    metrics.applyGpuDetection(JSON.parse(data));
                } catch (error) {
                    console.warn("yassm: GPU detection failed:", data, error);
                }
            }
        }
    }

    // One reader set per detected card. The descriptors are static between
    // detections, so changing a live reading never recreates a FileView.
    Instantiator {
        id: gpuCardInstantiator

        model: metrics.gpuDescriptors

        delegate: Item {
            id: gpuCardDelegate

            required property var modelData

            readonly property string cardId: String(modelData.id || "gpu")
            readonly property string cardKind: String(modelData.kind || "none")
            readonly property string memoryPath: String(modelData.memory || "")
            readonly property string vramUsedPath: String(modelData.vramUsed || "")
            readonly property string vramTotalPath: String(modelData.vramTotal || "")
            readonly property string temperaturePath: String(modelData.temperature || "")
            readonly property string powerPath: String(modelData.power || "")
            readonly property string sysfsPath: String(modelData.sysfs || "")
            readonly property string cardDriver: String(modelData.driver || "")
            readonly property bool hasDetails: memoryPath !== "" || vramUsedPath !== "" || vramTotalPath !== ""
                || temperaturePath !== "" || powerPath !== ""
            property bool gateAuto: false
            property string gateStatus: ""
            property real gateDelayMs: 5000
            property real readOpenedAt: 0
            // Answers for the current gate request: 1 control, 2
            // runtime_status, 4 autosuspend_delay_ms.
            property int gateAnswered: 0
            property bool gateFailed: false
            property bool pendingMain: false
            property bool pendingDetails: false
            property int gatePending: 0

            function requestRead(mainPart, detailPart) {
                if (mainPart) {
                    pendingMain = true;
                }

                if (detailPart) {
                    pendingDetails = true;
                }

                // Coalesce a request that arrives while a gate load is in
                // flight: restarting it would leave the old FileView answers
                // racing the new request's handlers.
                if (gatePending > 0) {
                    return;
                }

                if ((cardKind === "sysfs" || cardKind === "nvidia") && sysfsPath !== "") {
                    gateAnswered = 0;
                    gateFailed = false;
                    gatePending = 3;
                    gateDecision.restart();
                    gateControlFile.reload();
                    gateStatusFile.reload();
                    gateDelayFile.reload();
                    return;
                }

                finishRead();
            }

            function publishGate() {
                if (gateAnswered !== 7 || gateFailed) {
                    metrics.removeGpuGate(sysfsPath);
                    return;
                }

                metrics.publishGpuGate(sysfsPath, {
                    kind: cardKind,
                    driver: cardDriver,
                    controlAuto: gateAuto,
                    status: gateStatus,
                    delayMs: gateDelayMs,
                    openedAt: readOpenedAt
                });
            }

            function gateSettled(bit, ok) {
                if ((gateAnswered & bit) !== 0) {
                    // A duplicate failed answer must still fail the request:
                    // an overlapping load can deliver a stale success first.
                    if (!ok) {
                        gateFailed = true;
                    }

                    return;
                }

                gateAnswered = gateAnswered | bit;

                if (!ok) {
                    gateFailed = true;
                }

                if (gatePending > 0) {
                    gatePending -= 1;

                    if (gatePending === 0) {
                        gateDecision.stop();
                        finishRead();
                    }

                    return;
                }

                // Initial preload before any request: refresh the published
                // gate inputs, no request to finish yet.
                publishGate();
            }

            function finishRead() {
                gatePending = 0;
                const now = Date.now();
                let allowed = true;
                let reopen = false;
                let asleep = false;

                if ((cardKind === "sysfs" || cardKind === "nvidia") && sysfsPath !== "") {
                    if (gateAnswered !== 7 || gateFailed) {
                        // The gate inputs are incomplete or failed to load:
                        // fail closed and keep the previous readings instead
                        // of trusting default properties.
                        metrics.removeGpuGate(sysfsPath);
                        pendingMain = false;
                        pendingDetails = false;
                        return;
                    }

                    publishGate();

                    const decision = metrics.gpuGate(cardKind, cardDriver, gateAuto, gateStatus, gateDelayMs, readOpenedAt, now);

                    allowed = decision.allowed;
                    reopen = decision.reopen;
                    asleep = decision.asleep;
                }

                if (!allowed) {
                    pendingMain = false;
                    pendingDetails = false;

                    if (asleep) {
                        metrics.clearGpuBusy(cardId);
                    }

                    return;
                }

                if (reopen) {
                    readOpenedAt = now;
                    publishGate();

                    if (metrics.gpuProcEnabled && !gpuProcProcess.running) {
                        metrics.launchGpuProc();
                    }
                }

                if (pendingMain) {
                    reloadMain();
                    pendingMain = false;
                }

                if (pendingDetails) {
                    reloadDetails();
                    pendingDetails = false;
                }
            }

            // With preload: false, reload() alone schedules nothing until the
            // FileView is touched: calling text() starts the read and lets the
            // existing onLoaded handler publish the value.
            function kick(file) {
                file.reload();
                file.text();
            }

            function reloadMain() {
                if (cardKind === "sysfs") {
                    kick(cardBusyFile);
                } else if (cardKind === "agx") {
                    kick(cardAgxFile);
                } else if (cardKind === "nvidia" && metrics.gpuActive) {
                    cardNvidiaProcess.running = true;
                }
            }

            function reloadDetails() {
                if (memoryPath !== "") {
                    kick(cardMemoryFile);
                }

                if (vramUsedPath !== "") {
                    kick(cardVramUsedFile);
                }

                if (vramTotalPath !== "") {
                    kick(cardVramTotalFile);
                }

                if (temperaturePath !== "") {
                    kick(cardTemperatureFile);
                }

                if (powerPath !== "") {
                    kick(cardPowerFile);
                }
            }

            Connections {
                target: metrics

                function onGpuDetailNonceChanged() {
                    if (gpuCardDelegate.hasDetails) {
                        gpuCardDelegate.requestRead(false, true);
                    }
                }
            }

            FileView {
                id: gateControlFile
                path: gpuCardDelegate.sysfsPath !== "" ? gpuCardDelegate.sysfsPath + "/power/control" : ""
                printErrors: false
                onLoaded: {
                    gpuCardDelegate.gateAuto = String(text()).trim() === "auto";
                    gpuCardDelegate.gateSettled(1, true);
                }
                onLoadFailed: {
                    gpuCardDelegate.gateSettled(1, false);
                }
            }

            FileView {
                id: gateStatusFile
                path: gpuCardDelegate.sysfsPath !== "" ? gpuCardDelegate.sysfsPath + "/power/runtime_status" : ""
                printErrors: false
                onLoaded: {
                    gpuCardDelegate.gateStatus = String(text()).trim();
                    gpuCardDelegate.gateSettled(2, true);
                }
                onLoadFailed: {
                    gpuCardDelegate.gateSettled(2, false);
                }
            }

            FileView {
                id: gateDelayFile
                path: gpuCardDelegate.sysfsPath !== "" ? gpuCardDelegate.sysfsPath + "/power/autosuspend_delay_ms" : ""
                printErrors: false
                onLoaded: {
                    const value = Number(String(text()).trim());
                    gpuCardDelegate.gateDelayMs = Number.isFinite(value) && value >= 0 ? value : 5000;
                    gpuCardDelegate.gateSettled(4, true);
                }
                onLoadFailed: {
                    gpuCardDelegate.gateSettled(4, false);
                }
            }

            // Fallback only: normally the three load handlers above call
            // finishRead() as soon as all gate files have answered. On timeout
            // drop the pending request and fail closed without evaluating the
            // gate on stale or default inputs.
            Timer {
                id: gateDecision
                interval: 500
                repeat: false
                onTriggered: {
                    if (gpuCardDelegate.gatePending > 0) {
                        gpuCardDelegate.gatePending = 0;
                        // Late answers for the dropped request must not
                        // complete it and publish a card after the timeout.
                        gpuCardDelegate.gateFailed = true;
                        gpuCardDelegate.pendingMain = false;
                        gpuCardDelegate.pendingDetails = false;
                        gpuCardDelegate.publishGate();
                    }
                }
            }

            // preload: false keeps the runtime-PM gate authoritative: no GPU
            // data file is read until requestRead() has allowed it.
            FileView {
                id: cardBusyFile

                path: gpuCardDelegate.cardKind === "sysfs" ? String(gpuCardDelegate.modelData.path || "") : ""
                preload: false
                printErrors: false
                onLoaded: metrics.applyGpuBusy(gpuCardDelegate.cardId, text())
                onLoadFailed: metrics.clearGpuBusy(gpuCardDelegate.cardId)
            }

            FileView {
                id: cardAgxFile

                path: gpuCardDelegate.cardKind === "agx" ? String(gpuCardDelegate.modelData.path || "") : ""
                preload: false
                printErrors: false
                onLoaded: metrics.applyGpuAgx(gpuCardDelegate.cardId, text())
                onLoadFailed: metrics.clearGpuBusy(gpuCardDelegate.cardId)
            }

            FileView {
                id: cardMemoryFile

                path: gpuCardDelegate.memoryPath
                preload: false
                printErrors: false
                onLoaded: metrics.applyGpuMemory(gpuCardDelegate.cardId, text())
                onLoadFailed: metrics.clearGpuMemory(gpuCardDelegate.cardId)
            }

            FileView {
                id: cardVramUsedFile

                path: gpuCardDelegate.vramUsedPath
                preload: false
                printErrors: false
                onLoaded: metrics.applyGpuVram(gpuCardDelegate.cardId, "used", text())
            }

            FileView {
                id: cardVramTotalFile

                path: gpuCardDelegate.vramTotalPath
                preload: false
                printErrors: false
                onLoaded: metrics.applyGpuVram(gpuCardDelegate.cardId, "total", text())
            }

            FileView {
                id: cardTemperatureFile

                path: gpuCardDelegate.temperaturePath
                preload: false
                printErrors: false
                onLoaded: metrics.applyGpuTemperature(gpuCardDelegate.cardId, text())
            }

            FileView {
                id: cardPowerFile

                path: gpuCardDelegate.powerPath
                preload: false
                printErrors: false
                onLoaded: metrics.applyGpuPower(gpuCardDelegate.cardId, text())
            }

            Process {
                id: cardNvidiaProcess

                command: ["timeout", "5", "bash", "-c", String(gpuCardDelegate.modelData.command || "")]
                stdout: StdioCollector {
                    id: cardNvidiaOutput
                    waitForEnd: true
                    onStreamFinished: metrics.applyGpuNvidia(gpuCardDelegate.cardId, cardNvidiaOutput.text)
                }
                onExited: function (exitCode, exitStatus) {
                    if (exitCode !== 0) {
                        metrics.clearGpuBusy(gpuCardDelegate.cardId);
                    }
                }
            }

            Timer {
                interval: gpuCardDelegate.cardKind === "agx" ? metrics.fastIntervalMs : metrics.slowIntervalMs
                running: metrics.gpuEnabled && gpuCardDelegate.cardKind !== "none"
                    && (gpuCardDelegate.cardKind !== "nvidia" || metrics.gpuActive)
                repeat: true
                triggeredOnStart: true

                onTriggered: gpuCardDelegate.requestRead(true, false)
            }

            Timer {
                interval: metrics.slowIntervalMs
                running: metrics.gpuMemoryEnabled && gpuCardDelegate.hasDetails
                repeat: true
                triggeredOnStart: true

                onTriggered: gpuCardDelegate.requestRead(false, true)
            }
        }
    }

    Timer {
        // A GPU can appear or disappear (eGPU, driver load/unload) after the
        // first detection: re-detect occasionally, but applyGpuDetection()
        // ignores an unchanged topology so live readings stay untouched.
        interval: 60000
        running: metrics.gpuEnabled
        repeat: true

        onTriggered: metrics.detectGpuIfNeeded()
    }

    Component.onCompleted: {
        metrics.updateAlertStates();
    }
}
