import QtQuick
import QtQuick.Controls
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Drop-in replacement for qs.Ui's PanelToolTip with a readable width cap:
// long help strings wrap onto several lines instead of stretching across the
// whole screen, while short texts keep their natural width.
ToolTip {
    id: root

    property color panelForeground: Commons.Color.tooltip.text
    property color panelBackground: Commons.Color.tooltip.background
    property color panelBorder: Commons.Color.tooltip.border
    property string fontFamily: Style.font.family
    property real fontSize: Style.font.bodySmall
    // Maximum width of the text block itself, padding excluded.
    property real maxTextWidth: 320

    readonly property var panelBorderSpec: Border.localOrSurfaceSpec("tooltip", "border", panelBorder, Commons.Color.tooltip.border, Style.normalBorderWidth)
    readonly property real textHorizontalPadding: Border.left(root.panelBorderSpec) + Style.spacing.controlPaddingX
        + Border.right(root.panelBorderSpec) + Style.spacing.controlPaddingX

    delay: 400
    padding: 0
    implicitWidth: Math.min(contentItem.implicitWidth, root.maxTextWidth + root.textHorizontalPadding)

    background: BorderSurface {
        color: root.panelBackground
        borderSpec: root.panelBorderSpec
        radius: Style.cornerRadius
    }

    contentItem: Text {
        textFormat: Text.PlainText
        text: root.text
        color: root.panelForeground
        font.family: root.fontFamily
        font.pixelSize: root.fontSize
        wrapMode: Text.WordWrap
        leftPadding: Border.left(root.panelBorderSpec) + Style.spacing.controlPaddingX
        rightPadding: Border.right(root.panelBorderSpec) + Style.spacing.controlPaddingX
        topPadding: Border.top(root.panelBorderSpec) + Style.spacing.controlPaddingY
        bottomPadding: Border.bottom(root.panelBorderSpec) + Style.spacing.controlPaddingY
    }
}
