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

    readonly property var content: root.host ? root.host.desktopContent : ({ title: "", lines: [] })
    // The bar (and any other surface reserving an edge) is not part of the
    // usable area: Hyprland lists that space as left, top, right, bottom.
    readonly property var monitor: root.screen ? Hyprland.monitorFor(root.screen) : null
    readonly property var reserved: root.monitor && root.monitor.lastIpcObject && root.monitor.lastIpcObject.reserved ? root.monitor.lastIpcObject.reserved : [0, 0, 0, 0]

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
