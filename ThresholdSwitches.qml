pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib" as Yassm

// The three coloured enable switches shared by every threshold row. They
// live inside the widget's folded options, just above its numeric thresholds.
RowLayout {
    id: root

    property var hostWidget: null

    Layout.fillWidth: true
    spacing: Style.space(4)

    Label {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        text: Yassm.I18n.t("settings.thresholds")
        elide: Text.ElideRight
        palette.windowText: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
    }

    Repeater {
        model: [
            {
                key: "thresholdGreenEnabled",
                label: Yassm.I18n.t("settings.threshold_green"),
                color: Yassm.ThemePalette.green
            },
            {
                key: "thresholdOrangeEnabled",
                label: Yassm.I18n.t("settings.threshold_orange"),
                color: Yassm.ThemePalette.orange
            },
            {
                key: "thresholdRedEnabled",
                label: Yassm.I18n.t("settings.threshold_red"),
                color: Yassm.ThemePalette.red
            }
        ]

        Item {
            id: thresholdColorToggle

            required property var modelData

            readonly property bool on: root.hostWidget
                ? root.hostWidget[modelData.key] === true
                : modelData.key !== "thresholdGreenEnabled"

            Layout.preferredWidth: Style.space(64)
            Layout.preferredHeight: Style.space(24)

            HoverHandler {
                id: thresholdColorHover
            }

            YassmToolTip {
                visible: thresholdColorHover.hovered
                text: Yassm.I18n.t("settings.threshold_toggle_tip")
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor

                onClicked: {
                    if (root.hostWidget) {
                        root.hostWidget.updateSetting(
                            thresholdColorToggle.modelData.key,
                            !thresholdColorToggle.on);
                    }
                }
            }

            Row {
                anchors.centerIn: parent
                spacing: Style.space(4)

                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(13)
                    height: width
                    radius: Style.space(3)
                    color: thresholdColorToggle.on
                        ? thresholdColorToggle.modelData.color : "transparent"
                    border.width: 1
                    border.color: thresholdColorToggle.on
                        ? thresholdColorToggle.modelData.color
                        : Qt.darker(Commons.Color.popups.text, 1.4)

                    Text {
                        anchors.centerIn: parent
                        visible: thresholdColorToggle.on
                        text: "✓"
                        color: Commons.Color.popups.background
                        font.family: Style.font.family
                        font.pixelSize: Style.font.bodySmall
                        font.bold: true
                    }
                }

                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: thresholdColorToggle.modelData.label
                    palette.windowText: thresholdColorToggle.on
                        ? Commons.Color.popups.text
                        : Qt.darker(Commons.Color.popups.text, 1.4)
                    opacity: thresholdColorToggle.on ? 1 : 0.55
                    font.family: Style.font.family
                    font.pixelSize: Style.font.bodySmall
                }
            }
        }
    }

    Item {
        Layout.preferredWidth: Style.space(64)
        Layout.preferredHeight: 1
    }
}
