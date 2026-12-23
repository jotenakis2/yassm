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
    property int gap: 8
    // "vertical": a column of bubbles; "horizontal": a row of them.
    property string direction: "vertical"
    // "all", or the numeric id of the only workspace that shows this stack.
    // "all", one slot string (the old setting), or a list of slots.
    property var workspaceFilter: "all"

    // Each bubble pulls its content on this tick: fast while visible, once a
    // minute while a window covers the stack.
    property int revision: 0

    // Bubble sizes drive the layout rules: in a column every bubble of the
    // stack uses its widest bubble, in a row its tallest one; a stack that
    // does not fit is scaled down as one block, so no widget is pushed out of
    // view.
    property var bubbleSizes: ({})
    readonly property bool horizontal: String(root.direction || "") === "horizontal"
    // Bubbles of this stack.
    readonly property var bubbleWidths: {
        const widths = [];

        // Derive the extent from the live modules, not from every key ever
        // stored in bubbleSizes: a delegate that is reused or destroyed late
        // must not leave a stale size in the layout.
        for (let i = 0; i < root.modules.length; i++) {
            const size = root.bubbleSizes[root.modules[i]];

            widths.push(Number(size && size.w) || 0);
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

        for (let i = 0; i < root.modules.length; i++) {
            const size = root.bubbleSizes[root.modules[i]];

            heights.push(Number(size && size.h) || 0);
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
    // A column is even when every bubble of this stack uses its widest width,
    // capped. A row keeps the natural widths: it is the height that aligns.
    readonly property int sharedWidth: Math.min(root.maxWidth, root.bubbleWidth)
    // A row is even when every bubble of this stack uses its tallest height.
    readonly property int sharedHeight: root.bubbleHeight
    // A column also shares the bubble width with its content: the section
    // rules are drawn in characters, so the shared width has to be converted.
    // The two view margins and the 1 px border on each side are what the
    // bubble's implicit width adds around the view. Below 120 px the bubble is
    // still measuring (its rows are not laid out yet), and its width would only
    // be replaced a pass later: the same floor availableWidth already uses.
    readonly property int blockWidthChars: {
        if (root.horizontal || !root.host || root.sharedWidth < 120) {
            return 0;
        }

        const advance = Number(root.host.tooltipAdvanceWidth) || 0;

        if (!(advance > 0)) {
            return 0;
        }

        const inner = root.sharedWidth - 2 * Style.space(10) - 2;

        return Math.max(0, Math.floor(inner / advance));
    }
    readonly property bool centered: root.corner.indexOf("center") >= 0
    // A middle stack is centred vertically, on the left or right edge.
    readonly property bool middle: root.corner.indexOf("middle") >= 0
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
        const width = screen ? screen.width : (ipc ? ipc.width / Math.max(1, Number(ipc.scale) || 1) : 0);
        const left = Number(root.reserved[0] || 0);
        const right = Number(root.reserved[2] || 0);
        // A left/right anchored stack uses one margin, not two; a centre stack
        // ignores it entirely.
        const margins = root.centered ? 0 : root.inset;

        return Math.max(120, Number(width) - left - right - margins);
    }
    readonly property int availableHeight: {
        const screen = root.screen;
        const ipc = root.monitor ? root.monitor.lastIpcObject : null;
        const height = screen ? screen.height : (ipc ? ipc.height / Math.max(1, Number(ipc.scale) || 1) : 0);
        const top = Number(root.reserved[1] || 0);
        const bottom = Number(root.reserved[3] || 0);
        // A top/bottom anchored stack uses one margin, not two; a middle stack
        // ignores it entirely.
        const margins = root.middle ? 0 : root.inset;

        return Math.max(120, Number(height) - top - bottom - margins);
    }
    // A stack that fits keeps its size; a taller or wider one is scaled down
    // as one block, independently of the other stacks.
    readonly property real localScale: DesktopGeometry.fitScale(root.availableWidth, root.availableHeight, root.localWidth, root.localHeight)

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
    // The bar numbers workspaces in slots of ten per monitor (the second
    // monitor's first workspace has id 11 but reads "1"), so the filter is a
    // slot number, not the raw id. A layer surface cannot be bound to a
    // workspace by Hyprland: the stack follows the monitor's active workspace
    // and unmaps itself elsewhere.
    readonly property int workspaceSlot: root.workspaceId > 0 ? ((root.workspaceId - 1) % 10) + 1 : -1
    readonly property bool workspaceVisible: DesktopGeometry.workspaceVisible(root.workspaceFilter, root.workspaceSlot)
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
    visible: root.workspaceVisible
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
        top: root.middle || root.corner.indexOf("top") === 0
        bottom: !root.middle && root.corner.indexOf("bottom") === 0
        left: root.centered || root.corner.indexOf("left") >= 0
        right: !root.centered && root.corner.indexOf("right") >= 0
    }

    // qmllint disable unresolved-type unqualified
    margins {
        // A middle stack is laid out from the top edge with the available
        // height centred by hand; the bottom margin stays zero.
        top: root.middle ? Math.round((root.reserved[1] || 0) + (Number(root.screen ? root.screen.height : 0) - (root.reserved[1] || 0) - (root.reserved[3] || 0) - root.implicitHeight) / 2) : (root.corner.indexOf("top") === 0 ? root.inset + (root.reserved[1] || 0) : 0)
        bottom: root.middle ? 0 : (root.corner.indexOf("bottom") === 0 ? root.inset + (root.reserved[3] || 0) : 0)
        // A centre corner is laid out from the left edge with the available
        // width centred by hand; the right margin stays zero.
        left: root.centered ? Math.round((root.reserved[0] || 0) + (Number(root.screen ? root.screen.width : 0) - (root.reserved[0] || 0) - (root.reserved[2] || 0) - root.implicitWidth) / 2) : (root.corner.indexOf("left") >= 0 ? root.inset + (root.reserved[0] || 0) : 0)
        right: root.centered ? 0 : (root.corner.indexOf("right") >= 0 ? root.inset + (root.reserved[2] || 0) : 0)
    }
    // qmllint enable unresolved-type unqualified

    implicitWidth: Math.ceil(root.localWidth * root.localScale)
    implicitHeight: Math.ceil(root.localHeight * root.localScale)

    Component.onCompleted: root.refresh()
    onExposedChanged: root.refresh()
    onModulesChanged: {
        const next = {};
        let changed = false;

        for (let i = 0; i < root.modules.length; i++) {
            const module = root.modules[i];

            if (root.bubbleSizes[module]) {
                next[module] = root.bubbleSizes[module];
            }
        }

        for (const module in root.bubbleSizes) {
            if (!(module in next)) {
                changed = true;
                break;
            }
        }

        if (changed) {
            root.bubbleSizes = next;
        }

        root.refresh();
    }

    // A bubble measures its content before the rows exist, so the shared width
    // goes through a few values while a stack settles (and again when the
    // modules change). Rebuilding every bubble for each of those values is the
    // churn the audit removed elsewhere: wait for the value to hold, then
    // rebuild once. The write is deferred for the same reason as the mounts
    // width — refreshing inside a width evaluation reports a binding loop on
    // the view's title.
    Timer {
        id: widthSettle

        interval: 120
        repeat: false

        onTriggered: root.refresh()
    }

    onBlockWidthCharsChanged: widthSettle.restart()
    onWorkspaceVisibleChanged: {
        if (root.workspaceVisible) {
            root.refresh();
        }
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

    // A settings change is an explicit action: rebuild the content at once,
    // even while the stack is covered, so the surface shrinks or grows with
    // it instead of waiting for the next pull.
    Connections {
        target: root.host

        function onDesktopTooltipContextChanged() {
            root.refresh();
        }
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
        y: root.middle ? Math.round((root.height - root.localHeight) / 2) : (root.corner.indexOf("bottom") === 0 ? root.height - root.localHeight : 0)
        spacing: root.gap
        scale: root.localScale
        transformOrigin: root.corner === "top-left" ? Item.TopLeft : root.corner === "top-center" ? Item.Top : root.corner === "top-right" ? Item.TopRight : root.corner === "middle-left" ? Item.Left : root.corner === "middle-right" ? Item.Right : root.corner === "bottom-left" ? Item.BottomLeft : root.corner === "bottom-center" ? Item.Bottom : Item.BottomRight

        Repeater {
            model: root.modules

            BorderSurface {
                id: bubble

                required property var modelData

                property var content: ({ title: "", lines: [] })

                TooltipContent {
                    id: itemModel

                    // A column draws every bubble at the shared width; a row
                    // keeps the natural widths, so the block stays its own size.
                    blockWidthChars: root.blockWidthChars
                    smallRatio: root.host ? root.host.smallRatio : 0.78
                }

                function refresh() {
                    // Pull the live process tables and task counts here instead
                    // of binding them: bar tooltip hovers mutate those shared
                    // arrays, and a binding would rebuild every desktop bubble
                    // on each hover tick. The desktop refreshes on its own timer
                    // and when its settings change.
                    if (root.host) {
                        itemModel.ctx = root.host.desktopContext ? root.host.desktopContext() : (root.host.desktopTooltipContext || root.host.tooltipContext);
                    }

                    bubble.content = itemModel.content(String(bubble.modelData), true);
                }

                Component.onCompleted: {
                    bubble.refresh();
                    root.noteBubbleSize(bubble.modelData, bubble.implicitWidth, bubble.implicitHeight);
                }
                Component.onDestruction: {
                    // A model reset may create the replacement delegate before
                    // destroying this one; only forget a key that really left
                    // the stack.
                    if (root.modules.indexOf(bubble.modelData) < 0) {
                        root.forgetBubbleSize(bubble.modelData);
                    }
                }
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
                clip: true
                color: Yassm.Roles.color("surface", "desktop")
                borderSpec: {
                    const spec = Border.surfaceSpec("tooltip", "border", Commons.Color.tooltip.border, 1);
                    const colour = spec.color;

                    return {
                        color: Qt.rgba(colour.r, colour.g, colour.b, colour.a * Yassm.Roles.opacity("border", "desktop")),
                        widths: spec.widths,
                        gradient: spec.gradient
                    };
                }
                radius: Style.cornerRadius

                TooltipView {
                    id: view

                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.leftMargin: Style.space(10)
                    anchors.rightMargin: Style.space(10)
                    anchors.topMargin: Style.space(7)
                    // A column bubble takes root.sharedWidth; forcing the
                    // content width into its implicit width here would feed
                    // sharedWidth -> blockWidthChars -> content back into the
                    // width measurement (binding loop on widthChars). Only
                    // the horizontal row, where blockWidthChars is 0, needs
                    // the hint to size its natural bubble width.
                    widthChars: root.horizontal ? (bubble.content.widthChars || 0) : 0
                    title: {
                        const text = root.host && !root.host.desktopTitleText ? "" : String(bubble.content.title);
                        const icon = root.host && root.host.desktopTitleLogo ? String(root.host.desktopTitleIcon(bubble.modelData)) : "";

                        if (icon !== "" && text !== "") {
                            return icon + " " + text;
                        }

                        return icon !== "" ? icon : text;
                    }
                    lines: bubble.content.lines
                    titleValue: root.host ? root.host.desktopModuleValue(bubble.modelData) : ""
                    accentFigures: root.host ? root.host.desktopAccentFigures : true
                    surface: "desktop"
                    fontFamily: Style.font.family
                    alignTitleLeft: true
                }
            }
        }
    }
}
