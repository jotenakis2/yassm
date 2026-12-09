import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Compact labelled switch for the settings rows: the label sits at the row's
// left edge and a small ToggleSwitch at its right, with no border box. The
// whole row is the click target, the hover is a faint accent wash, and the
// keyboard focus draws a thin ring. The settings panel is dense, so the row
// keeps the switch at 16 x 30 rather than the kit's larger default.
Item {
    id: root

    property string label: ""
    property bool checked: false

    property color foreground: Commons.Color.popups.text
    property color accent: Commons.Color.accent
    property string fontFamily: Style.font.family
    property real titleSize: Style.font.body

    signal clicked()
    signal hovered(bool isHovered)

    activeFocusOnTab: true
    Keys.onReturnPressed: root.clicked()
    Keys.onEnterPressed: root.clicked()
    Keys.onSpacePressed: root.clicked()

    implicitHeight: Style.space(28)
    implicitWidth: Style.space(200)

    readonly property bool hot: mouse.containsMouse || activeFocus

    // The wash reaches a little past the label so the row reads as one
    // control, without moving the label off the column the other rows use.
    Rectangle {
        anchors.fill: parent
        anchors.leftMargin: -Style.space(6)
        anchors.rightMargin: -Style.space(6)
        radius: Style.cornerRadius
        color: root.hot ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, root.activeFocus ? 0.10 : 0.06) : "transparent"
        border.width: root.activeFocus ? 1 : 0
        border.color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.45)
        z: -1

        Behavior on color {
            ColorAnimation {
                duration: Style.duration(100)
            }
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: Style.space(8)

        Text {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            text: root.label
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: root.titleSize
            elide: Text.ElideRight
        }

        ToggleSwitch {
            Layout.alignment: Qt.AlignVCenter
            checked: root.checked
            interactive: false
            cursorRing: false
            trackHeight: 16
            trackWidth: 30
            rounded: Style.cornerRadius > 0
            foreground: root.foreground
            accent: root.accent
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: {
            root.forceActiveFocus();
            root.clicked();
        }
        onContainsMouseChanged: root.hovered(containsMouse)
    }
}
