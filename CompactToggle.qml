import QtQuick
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons

// Compact labelled switch for the settings rows: the label sits at the row's
// left edge and a small switch at its right, with no border box. The whole
// row is the click target, the hover is a faint accent wash, and the keyboard
// focus draws a thin ring. The settings panel is dense, so the row keeps the
// switch at 16 x 30 rather than the kit's larger default.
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

    opacity: root.enabled ? 1 : 0.45
    activeFocusOnTab: root.enabled
    Keys.onReturnPressed: {
        if (root.enabled) {
            root.clicked();
        }
    }
    Keys.onEnterPressed: {
        if (root.enabled) {
            root.clicked();
        }
    }
    Keys.onSpacePressed: {
        if (root.enabled) {
            root.clicked();
        }
    }

    implicitHeight: Style.space(28)
    implicitWidth: Style.space(200)

    // The switch is drawn here rather than assembled from ToggleSwitch so the
    // on state can be a solid accent track; the kit's switch only washes the
    // accent at 18 % and leaves a bright border.
    readonly property int trackWidth: 30
    readonly property int trackHeight: 16
    readonly property int knobInset: 2
    readonly property int knobSize: trackHeight - knobInset * 2
    readonly property real accentLuminance: 0.2126 * accent.r + 0.7152 * accent.g + 0.0722 * accent.b
    // A dark surface knob reads on light accents; a light one keeps a dark
    // accent from swallowing the knob.
    readonly property color knobColor: checked
        ? (accentLuminance > 0.45 ? Commons.Color.popups.background : foreground)
        : Qt.darker(foreground, 1.25)

    readonly property bool hot: root.enabled && (mouse.containsMouse || activeFocus)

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

        Rectangle {
            id: track

            Layout.alignment: Qt.AlignVCenter
            implicitWidth: root.trackWidth
            implicitHeight: root.trackHeight
            radius: Style.cornerRadius > 0 ? height / 2 : 0
            color: root.checked ? root.accent : "transparent"
            border.width: 1
            border.color: root.checked ? root.accent : Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.4)

            Behavior on color {
                ColorAnimation {
                    duration: Style.duration(120)
                }
            }

            Behavior on border.color {
                ColorAnimation {
                    duration: Style.duration(120)
                }
            }

            Rectangle {
                width: root.knobSize
                height: root.knobSize
                radius: Style.cornerRadius > 0 ? height / 2 : 0
                x: root.checked ? track.width - width - root.knobInset : root.knobInset
                y: root.knobInset
                color: root.knobColor

                Behavior on x {
                    NumberAnimation {
                        duration: Style.duration(120)
                        easing.type: Easing.OutCubic
                    }
                }

                Behavior on color {
                    ColorAnimation {
                        duration: Style.duration(120)
                    }
                }
            }
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: root.enabled
        hoverEnabled: true
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: {
            if (!root.enabled) {
                return;
            }

            root.forceActiveFocus();
            root.clicked();
        }
        onContainsMouseChanged: root.hovered(containsMouse)
    }
}
