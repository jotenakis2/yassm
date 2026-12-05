pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib" as Yassm
import "lib/DesktopGeometry.js" as DesktopGeometry

// A stack of module tooltips, kept on the desktop as a permanent surface:
// below the windows (Bottom layer), above the wallpaper, and click-through.
// One window per corner; the modules of that corner are stacked in a column
// or a row, as chosen in Settings.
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
    // "vertical": a column of bubbles; "horizontal": a row of them.
    property string direction: "vertical"
    // Identifies this surface so a destroyed instance cannot erase the values
    // its replacement has already reported.
    property string layoutToken: "stack-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2)

    // Each bubble pulls its content on this tick: fast while visible, once a
    // minute while a window covers the stack.
    property int revision: 0

    // Bubble sizes drive the layout rules: in a column every bubble uses the
    // widest bubble of the screen, in a row the tallest one; a stack that does
    // not fit is scaled down as one block, so no widget is pushed out of view.
    property var bubbleSizes: ({})
    readonly property bool horizontal: String(root.direction || "") === "horizontal"
    readonly property string layoutScreen: {
        if (String(root.screenName || "") !== "") {
            return String(root.screenName);
        }

        return root.screen ? String(root.screen.name) : "";
    }
    // Bubbles of this stack, before the cross-stack sharing.
    readonly property var bubbleWidths: {
        const widths = [];

        for (const module in root.bubbleSizes) {
            widths.push(Number(root.bubbleSizes[module].w) || 0);
        }

        return widths;
    }
    readonly property int bubbleWidth: {
        let max = 0;

        for (let i = 0; i < root.bubbleWidths.length; i++) {
            max = Math.max(max, Number(root.bubbleWidths[i]) || 0);
        }

        return max;
    }
    readonly property var bubbleHeights: {
        const heights = [];

        for (const module in root.bubbleSizes) {
            heights.push(Number(root.bubbleSizes[module].h) || 0);
        }

        return heights;
    }
    readonly property int bubbleHeight: {
        let max = 0;

        for (let i = 0; i < root.bubbleHeights.length; i++) {
            max = Math.max(max, Number(root.bubbleHeights[i]) || 0);
        }

        return max;
    }
    readonly property int maxWidth: root.host ? Number(root.host.desktopMaxWidth) || 450 : 450
    // A column is even when every bubble uses the widest width of the screen,
    // capped. A row keeps the natural widths: it is the height that aligns.
    // The maps are read here, not through a helper, so the binding really
    // depends on them and updates when another stack reports.
    readonly property int sharedWidth: {
        const group = Yassm.DesktopLayout.widths[root.layoutScreen] || ({});
        let max = root.bubbleWidth;

        for (const corner in group) {
            const entry = group[corner];

            max = Math.max(max, Number(entry && entry.value !== undefined ? entry.value : entry) || 0);
        }

        return Math.min(root.maxWidth, max);
    }
    // A row is even when every bubble uses the tallest height of the screen.
    readonly property int sharedHeight: {
        const group = Yassm.DesktopLayout.heights[root.layoutScreen] || ({});
        let max = root.bubbleHeight;

        for (const corner in group) {
            const entry = group[corner];

            max = Math.max(max, Number(entry && entry.value !== undefined ? entry.value : entry) || 0);
        }

        return max;
    }
    readonly property bool centered: root.corner.indexOf("center") >= 0
    readonly property var cellWidths: {
        if (root.horizontal) {
            return root.bubbleWidths.map(function (width) {
                return Math.min(root.maxWidth, Number(width) || 0);
            });
        }

        return root.bubbleWidths.map(function () {
            return root.sharedWidth;
        });
    }
    readonly property var cellHeights: {
        if (root.horizontal) {
            return root.bubbleHeights.map(function () {
                return root.sharedHeight;
            });
        }

        return root.bubbleHeights;
    }
    readonly property var extent: DesktopGeometry.stackExtent(root.direction, root.cellWidths, root.cellHeights, root.gap)
    readonly property int localWidth: root.extent.width
    readonly property int localHeight: root.extent.height
    readonly property int availableWidth: {
        const screen = root.screen;
        const ipc = root.monitor ? root.monitor.lastIpcObject : null;
        const width = screen ? screen.width : (ipc ? ipc.width : 0);
        const left = Number(root.reserved[0] || 0);
        const right = Number(root.reserved[2] || 0);
        // A centre stack ignores the margin, so it keeps that space.
        const margins = root.centered ? 0 : 2 * root.inset;

        return Math.max(120, Number(width) - left - right - margins);
    }
    readonly property int availableHeight: {
        const screen = root.screen;
        const ipc = root.monitor ? root.monitor.lastIpcObject : null;
        const height = screen ? screen.height : (ipc ? ipc.height : 0);
        const top = Number(root.reserved[1] || 0);
        const bottom = Number(root.reserved[3] || 0);

        return Math.max(120, Number(height) - top - bottom - 2 * root.inset);
    }
    // A stack that fits keeps its size; a taller or wider one is scaled down
    // as one block. Every stack on the screen uses the smallest scale, so the
    // shared width (or height) stays constant and the text keeps one size.
    readonly property real localScale: DesktopGeometry.fitScale(root.availableWidth, root.availableHeight, root.localWidth, root.localHeight)
    readonly property real stackScale: {
        const group = Yassm.DesktopLayout.sizes[root.layoutScreen] || ({});
        let min = root.localScale;

        for (const corner in group) {
            const size = group[corner];

            if (size) {
                min = Math.min(min, DesktopGeometry.fitScale(size.availableWidth, size.availableHeight, size.width, size.height));
            }
        }

        return min;
    }

    // The natural size of the whole stack, before scaling. Never the scale
    // itself: the shared scale is derived from these sizes, so reporting it
    // again would close a binding loop.
    function reportLayout() {
        Yassm.DesktopLayout.noteWidth(root.layoutScreen, root.corner, root.bubbleWidth, root.layoutToken);
        Yassm.DesktopLayout.noteHeight(root.layoutScreen, root.corner, root.bubbleHeight, root.layoutToken);
        Yassm.DesktopLayout.noteSize(root.layoutScreen, root.corner, root.localWidth, root.localHeight, root.availableWidth, root.availableHeight, root.layoutToken);
    }

    function noteBubbleSize(module, width, height) {
        const w = Math.round(Number(width) || 0);
        const h = Math.round(Number(height) || 0);

        if (!(w > 0) || !(h > 0)) {
            return;
        }

        const current = root.bubbleSizes[module];

        if (current && current.w === w && current.h === h) {
            return;
        }

        const next = Object.assign({}, root.bubbleSizes);

        next[module] = {
            w: w,
            h: h
        };
        root.bubbleSizes = next;
    }

    function forgetBubbleSize(module) {
        if (!(module in root.bubbleSizes)) {
            return;
        }

        const next = Object.assign({}, root.bubbleSizes);

        delete next[module];
        root.bubbleSizes = next;
    }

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
        left: root.centered || root.corner.indexOf("left") >= 0
        right: !root.centered && root.corner.indexOf("right") >= 0
    }

    // qmllint disable unresolved-type unqualified
    margins {
        top: root.corner.indexOf("top") === 0 ? root.inset + (root.reserved[1] || 0) : 0
        bottom: root.corner.indexOf("bottom") === 0 ? root.inset + (root.reserved[3] || 0) : 0
        // A centre corner is laid out from the left edge with the available
        // width centred by hand; the right margin stays zero.
        left: root.centered ? Math.round((root.reserved[0] || 0) + (Number(root.screen ? root.screen.width : 0) - (root.reserved[0] || 0) - (root.reserved[2] || 0) - root.implicitWidth) / 2) : (root.corner.indexOf("left") >= 0 ? root.inset + (root.reserved[0] || 0) : 0)
        right: root.centered ? 0 : (root.corner.indexOf("right") >= 0 ? root.inset + (root.reserved[2] || 0) : 0)
    }
    // qmllint enable unresolved-type unqualified

    implicitWidth: Math.ceil(root.localWidth * root.stackScale)
    implicitHeight: Math.ceil(root.localHeight * root.stackScale)

    Component.onCompleted: {
        root.reportLayout();
        root.refresh();
    }
    onExposedChanged: root.refresh()
    onModulesChanged: {
        root.refresh();
    }
    Component.onDestruction: {
        Yassm.DesktopLayout.forgetWidth(root.layoutScreen, root.corner, root.layoutToken);
        Yassm.DesktopLayout.forgetHeight(root.layoutScreen, root.corner, root.layoutToken);
        Yassm.DesktopLayout.forgetSize(root.layoutScreen, root.corner, root.layoutToken);
    }

    // The bubbles grow while their data arrives, and a signal handler on the
    // derived size can miss that first growth. Polling the current values
    // costs two reads a second and always converges; noteSize only writes when
    // something actually changed.
    Timer {
        interval: 500
        running: true
        repeat: true
        triggeredOnStart: true

        onTriggered: root.reportLayout()
    }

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

    Grid {
        id: stack

        // One column, or one row: the same bubbles, laid out either way.
        columns: root.horizontal ? Math.max(1, root.modules.length) : 1
        width: root.localWidth
        // The stack is scaled from the anchored edge: align that unscaled
        // edge with the window edge first, or the scaled frame sits outside
        // the surface and its border is clipped.
        x: root.centered ? Math.round((root.width - root.localWidth) / 2) : (root.corner.indexOf("right") >= 0 ? root.width - root.localWidth : 0)
        y: root.corner.indexOf("bottom") === 0 ? root.height - root.localHeight : 0
        spacing: root.gap
        scale: root.stackScale
        transformOrigin: root.corner === "top-left" ? Item.TopLeft : root.corner === "top-center" ? Item.Top : root.corner === "top-right" ? Item.TopRight : root.corner === "bottom-left" ? Item.BottomLeft : root.corner === "bottom-center" ? Item.Bottom : Item.BottomRight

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

                Component.onCompleted: {
                    bubble.refresh();
                    root.noteBubbleSize(bubble.modelData, bubble.implicitWidth, bubble.implicitHeight);
                }
                Component.onDestruction: root.forgetBubbleSize(bubble.modelData)
                onImplicitWidthChanged: root.noteBubbleSize(bubble.modelData, bubble.implicitWidth, bubble.implicitHeight)
                onImplicitHeightChanged: root.noteBubbleSize(bubble.modelData, bubble.implicitWidth, bubble.implicitHeight)

                Connections {
                    target: root

                    function onRevisionChanged() {
                        bubble.refresh();
                    }
                }

                // Column: one width for all. Row: natural widths, one height
                // for all.
                width: root.horizontal ? Math.min(root.maxWidth, implicitWidth) : root.sharedWidth
                height: root.horizontal ? root.sharedHeight : implicitHeight
                implicitWidth: Math.ceil(view.implicitWidth + Style.space(20)) + 2
                implicitHeight: Math.ceil(view.implicitHeight + Style.space(14)) + 2
                opacity: root.contentOpacity / 100
                color: Qt.rgba(Commons.Color.tooltip.background.r, Commons.Color.tooltip.background.g, Commons.Color.tooltip.background.b, Commons.Color.tooltip.background.a)
                borderSpec: Border.surfaceSpec("tooltip", "border", Commons.Color.tooltip.border, 1)
                radius: Style.cornerRadius

                TooltipView {
                    id: view

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.leftMargin: Style.space(10)
                    anchors.rightMargin: Style.space(10)
                    anchors.topMargin: Style.space(7)
                    title: bubble.content.title
                    lines: bubble.content.lines
                    fontFamily: Style.font.family
                    alignTitleLeft: true
                }
            }
        }
    }
}
