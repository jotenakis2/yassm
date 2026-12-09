import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Small pill button for the theme headers: a rounded accent wash, a thin
// accent border and a compact bold label. It reads as a button next to the
// section title without taking the room of a full control row.
Item {
    id: root

    property string text: ""
    property string tip: ""
    property color foreground: Commons.Color.popups.text
    property color accent: Commons.Color.accent
    property string fontFamily: Style.font.family
    property real fontSize: Style.font.bodySmall

    signal clicked()

    implicitHeight: Style.space(24)
    implicitWidth: label.implicitWidth + Style.space(20)

    readonly property bool hot: mouse.containsMouse

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, root.hot ? 0.20 : 0.10)
        border.width: 1
        border.color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, root.hot ? 0.65 : 0.35)

        Behavior on color {
            ColorAnimation {
                duration: Style.duration(100)
            }
        }

        Behavior on border.color {
            ColorAnimation {
                duration: Style.duration(100)
            }
        }

        Text {
            id: label

            anchors.centerIn: parent
            text: root.text
            color: root.hot ? root.accent : root.foreground
            font.family: root.fontFamily
            font.pixelSize: root.fontSize
            font.bold: true

            Behavior on color {
                ColorAnimation {
                    duration: Style.duration(100)
                }
            }
        }
    }

    MouseArea {
        id: mouse

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }

    PanelToolTip {
        visible: mouse.containsMouse && root.tip !== ""
        text: root.tip
    }
}
