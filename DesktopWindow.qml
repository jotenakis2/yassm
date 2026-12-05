pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib/DesktopGeometry.js" as DesktopGeometry

// A stack of module tooltips, kept on the desktop as a permanent surface:
// below the windows (Bottom layer), above the wallpaper, and click-through.
// One window per corner; the modules of that corner are stacked vertically.
PanelWindow {
    id: root

    // The bar widget whose content model each bubble uses.
    required property var host
    // Module keys, in display order, for this stack.
    property var modules: []
    property string corner: "top-right"
    property string screenName: ""
    property int inset: Style.space(16)
    property int contentOpacity: 100
    property int gap: 8

    // Each bubble pulls its content on this tick: fast while visible, once a
    // minute while a window covers the stack.
    property int revision: 0

    readonly property var monitor: root.screen ? Hyprland.monitorFor(root.screen) : null
    // The bar (and any other surface reserving an edge) is not part of the
    // usable area: Hyprland lists that space as left, top, right, bottom.
    readonly property var reserved: root.monitor && root.monitor.lastIpcObject && root.monitor.lastIpcObject.reserved ? root.monitor.lastIpcObject.reserved : [0, 0, 0, 0]
    readonly property var workspace: root.monitor ? root.monitor.activeWorkspace : null
    readonly property int workspaceId: root.workspace ? root.workspace.id : -1
    readonly property string specialWorkspace: {
        const ipc = root.monitor ? root.monitor.lastIpcObject : null;

        return ipc && ipc.specialWorkspace ? String(ipc.specialWorkspace.name || "") : "";
    }

    // No window in front of the widget, the output on, and no lock screen.
    // A partial overlap keeps it visible: only a window that covers the whole
    // rectangle hides it.
    readonly property bool exposed: {
        const ipc = root.monitor ? root.monitor.lastIpcObject : null;

        if (!root.visible || !ipc) {
            return false;
        }

        if (ipc.dpmsStatus === false) {
            return false;
        }

        if (root.host && root.host.bar && root.host.bar.sessionLocked === true) {
            return false;
        }

        const rect = root.widgetRect();
        const clients = Hyprland.toplevels.values;

        for (let i = 0; i < clients.length; i++) {
            const client = clients[i].lastIpcObject;

            if (!client || !client.at || !client.size || client.mapped === false || client.hidden === true) {
                continue;
            }

            if (!root.clientShown(client)) {
                continue;
            }

            if (DesktopGeometry.covers(rect, client.at[0], client.at[1], client.size[0], client.size[1])) {
                return false;
            }
        }

        return true;
    }

    function clientShown(client) {
        if (client.pinned === true) {
            return true;
        }

        const workspace = client.workspace;

        if (!workspace) {
            return false;
        }

        if (root.specialWorkspace !== "") {
            return String(workspace.name) === root.specialWorkspace;
        }

        return workspace.id === root.workspaceId;
    }

    // The window's rectangle in Hyprland's global logical coordinates,
    // worked out from the same anchors and margins the surface uses. The
    // Quickshell screen size is logical; the monitor's own IPC width is
    // physical and would put the rect off a scaled output.
    function widgetRect() {
        const screen = root.screen;
        const ipc = root.monitor ? root.monitor.lastIpcObject : null;

        return DesktopGeometry.rect(
            {
                x: screen ? screen.x : (ipc ? ipc.x : 0),
                y: screen ? screen.y : (ipc ? ipc.y : 0),
                width: screen ? screen.width : (ipc ? ipc.width : 0),
                height: screen ? screen.height : (ipc ? ipc.height : 0)
            },
            root.reserved,
            root.corner,
            root.inset,
            Math.ceil(root.implicitWidth),
            Math.ceil(root.implicitHeight)
        );
    }

    function refresh() {
        root.revision += 1;
    }

    function screenForName(name) {
        const wanted = String(name || "");

        for (let i = 0; i < Quickshell.screens.length; i++) {
            if (String(Quickshell.screens[i].name) === wanted) {
                return Quickshell.screens[i];
            }
        }

        return Quickshell.screens.length > 0 ? Quickshell.screens[0] : null;
    }

    screen: root.screenForName(root.screenName)
    visible: true
    color: "transparent"
    surfaceFormat.opaque: false
    exclusionMode: ExclusionMode.Ignore
    // The plugin's own namespace: a third-party surface must not wear the
    // Omarchy one (omarchy-bar, omarchy-dock are first-party).
    WlrLayershell.namespace: "io.github.jotenakis2.yassm-desktop"
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    // An empty input region: the pointer goes to whatever is underneath.
    mask: Region {}

    anchors {
        top: root.corner.indexOf("top") === 0
        bottom: root.corner.indexOf("bottom") === 0
        left: root.corner.indexOf("left") >= 0
        right: root.corner.indexOf("right") >= 0
    }

    // qmllint disable unresolved-type unqualified
    margins {
        top: root.corner.indexOf("top") === 0 ? root.inset + (root.reserved[1] || 0) : 0
        bottom: root.corner.indexOf("bottom") === 0 ? root.inset + (root.reserved[3] || 0) : 0
        left: root.corner.indexOf("left") >= 0 ? root.inset + (root.reserved[0] || 0) : 0
        right: root.corner.indexOf("right") >= 0 ? root.inset + (root.reserved[2] || 0) : 0
    }
    // qmllint enable unresolved-type unqualified

    implicitWidth: Math.ceil(stack.implicitWidth)
    implicitHeight: Math.ceil(stack.implicitHeight)

    Component.onCompleted: root.refresh()
    onExposedChanged: root.refresh()
    onModulesChanged: root.refresh()

    // Covered: one pull a minute, so a frozen surface costs almost nothing.
    // Visible: follow the bar's fast interval.
    readonly property int pullInterval: root.exposed ? Math.max(250, Number(root.host ? root.host.refreshInterval : 1) * 1000) : 60000

    Timer {
        interval: root.pullInterval
        running: true
        repeat: true
        triggeredOnStart: true

        onTriggered: root.refresh()
    }

    Column {
        id: stack

        spacing: root.gap

        Repeater {
            model: root.modules

            BorderSurface {
                id: bubble

                required property var modelData

                property var content: ({ title: "", lines: [] })

                TooltipContent {
                    id: itemModel

                    ctx: root.host ? root.host.tooltipContext : ({})
                }

                function refresh() {
                    bubble.content = itemModel.content(String(bubble.modelData), false);
                }

                Component.onCompleted: bubble.refresh()

                Connections {
                    target: root

                    function onRevisionChanged() {
                        bubble.refresh();
                    }
                }

                implicitWidth: Math.ceil(view.implicitWidth + Style.space(20)) + 2
                implicitHeight: Math.ceil(view.implicitHeight + Style.space(14)) + 2
                // Right-corner stacks keep their bubbles flush to the edge;
                // the widest one sets the surface width.
                x: root.corner.indexOf("right") >= 0 ? stack.width - width : 0
                opacity: root.contentOpacity / 100
                color: Qt.rgba(Commons.Color.tooltip.background.r, Commons.Color.tooltip.background.g, Commons.Color.tooltip.background.b, Commons.Color.tooltip.background.a)
                borderSpec: Border.surfaceSpec("tooltip", "border", Commons.Color.tooltip.border, 1)
                radius: Style.cornerRadius

                TooltipView {
                    id: view

                    anchors.centerIn: parent
                    title: bubble.content.title
                    lines: bubble.content.lines
                    fontFamily: Style.font.family
                }
            }
        }
    }
}
