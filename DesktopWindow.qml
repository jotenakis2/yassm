import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A module's tooltip, kept on the desktop as a permanent surface: below the
// windows (Bottom layer), above the wallpaper, and click-through.
PanelWindow {
    id: root

    // The bar widget whose content model this window shows.
    required property var host
    property string corner: "top-right"
    property string screenName: ""
    property int inset: Style.space(16)
    property int contentOpacity: 100

    // Content is pulled from the host instead of bound to it: the window
    // decides how often it rebuilds, fast while visible and once a minute
    // while a window covers it.
    property var content: ({ title: "", lines: [] })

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

            if (rect.x >= client.at[0] && rect.y >= client.at[1] && rect.x + rect.width <= client.at[0] + client.size[0] && rect.y + rect.height <= client.at[1] + client.size[1]) {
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
    // worked out from the same anchors and margins the surface uses.
    function widgetRect() {
        const ipc = root.monitor ? root.monitor.lastIpcObject : null;
        const screen = root.screen;
        // Hyprland's client geometry and the reserved edges are logical
        // pixels, and so is the Quickshell screen. The monitor's own width and
        // height from the IPC are physical: using them on a scaled output
        // would place the rect off the screen and never see the covering
        // window.
        const mx = Number(screen ? screen.x : (ipc ? ipc.x : 0));
        const my = Number(screen ? screen.y : (ipc ? ipc.y : 0));
        const mw = Number(screen ? screen.width : (ipc ? ipc.width : 0));
        const mh = Number(screen ? screen.height : (ipc ? ipc.height : 0));
        const left = Number(root.reserved[0] || 0);
        const top = Number(root.reserved[1] || 0);
        const right = Number(root.reserved[2] || 0);
        const bottom = Number(root.reserved[3] || 0);
        const width = Math.ceil(root.implicitWidth);
        const height = Math.ceil(root.implicitHeight);
        const availX = mx + left;
        const availY = my + top;
        const availW = mw - left - right;
        const availH = mh - top - bottom;
        const anchoredLeft = root.corner.indexOf("left") >= 0;
        const anchoredTop = root.corner.indexOf("top") === 0;

        return {
            x: anchoredLeft ? availX + root.inset : availX + availW - root.inset - width,
            y: anchoredTop ? availY + root.inset : availY + availH - root.inset - height,
            width: width,
            height: height
        };
    }

    function refresh() {
        root.content = root.host ? root.host.desktopContent() : ({ title: "", lines: [] });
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
    WlrLayershell.namespace: "org.omarchy.yassm-desktop"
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

    implicitWidth: Math.ceil(bubble.implicitWidth)
    implicitHeight: Math.ceil(bubble.implicitHeight)

    Component.onCompleted: root.refresh()
    onExposedChanged: root.refresh()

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

    Connections {
        target: root.host

        function onDesktopModuleChanged() {
            root.refresh();
        }
    }

    BorderSurface {
        id: bubble

        anchors.centerIn: parent
        implicitWidth: Math.ceil(view.implicitWidth + Style.space(20)) + 2
        implicitHeight: Math.ceil(view.implicitHeight + Style.space(14)) + 2
        opacity: root.contentOpacity / 100
        color: Qt.rgba(Commons.Color.tooltip.background.r, Commons.Color.tooltip.background.g, Commons.Color.tooltip.background.b, Commons.Color.tooltip.background.a)
        borderSpec: Border.surfaceSpec("tooltip", "border", Commons.Color.tooltip.border, 1)
        radius: Style.cornerRadius

        TooltipView {
            id: view

            anchors.centerIn: parent
            title: root.content.title
            lines: root.content.lines
            fontFamily: Style.font.family
        }
    }
}
