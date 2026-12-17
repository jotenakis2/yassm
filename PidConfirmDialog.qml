pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib" as Yassm

// Modal card for a PID clicked in a frozen tooltip: shows the PID and the
// process's full command line, then lets the user send SIGTERM, SIGKILL or
// cancel. Mouse-only on purpose: the tooltip already has the pointer, and a
// modal layer surface does not need to steal keyboard focus from the session.
PanelWindow {
    id: root

    property var hostWidget: null
    property bool multi: false
    property string pid: ""
    property string processName: ""
    property var pids: []
    property string command: ""
    property string errorText: ""
    property bool otherUser: false
    property bool canSignal: true
    property string copied: ""

    function copyText(kind, value) {
        const text = String(value || "");

        if (text === "") {
            return;
        }

        Quickshell.clipboardText = text;
        root.copied = kind;
        copiedReset.restart();
    }

    function pidList() {
        if (root.multi) {
            const values = [];

            for (let i = 0; i < root.pids.length; i++) {
                const pid = String(root.pids[i] || "").trim();

                if (/^[0-9]+$/.test(pid) && Number(pid) > 0) {
                    values.push(pid);
                }
            }

            return values.join(" ");
        }

        return String(root.pid || "").trim();
    }

    function copyPid() {
        const value = root.pidList();

        if (!/^[0-9]+( [0-9]+)*$/.test(value)) {
            return;
        }

        copyText("pid", value);
    }

    function copyKill(signalName) {
        const value = root.pidList();

        if (!/^[0-9]+( [0-9]+)*$/.test(value) || (signalName !== "TERM" && signalName !== "KILL")) {
            return;
        }

        copyText(signalName === "TERM" ? "term" : "kill", "kill -" + signalName + " " + value);
    }

    onPidChanged: {
        root.copied = "";
        copiedReset.stop();
    }

    Timer {
        id: copiedReset

        interval: 1500
        onTriggered: root.copied = ""
    }

    visible: false
    color: "transparent"
    WlrLayershell.namespace: "io.github.jotenakis2.yassm-pid-dialog"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    exclusionMode: ExclusionMode.Ignore

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    Rectangle {
        anchors.fill: parent
        color: Qt.rgba(0, 0, 0, 0.45)

        MouseArea {
            anchors.fill: parent
            onClicked: {
                if (root.hostWidget) {
                    root.hostWidget.closePidDialog();
                }
            }
        }
    }

    BorderSurface {
        id: card

        anchors.centerIn: parent
        width: Math.min(parent.width - Style.space(48), Style.space(580))
        height: content.implicitHeight + Style.space(32)
        color: Commons.Color.popups.background
        borderSpec: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, 1)
        radius: Style.cornerRadius

        // Keep clicks on the card from reaching the dismiss backdrop.
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
        }

        Column {
            id: content

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Style.space(16)
            spacing: Style.space(10)

            Item {
                width: parent.width
                height: Math.max(dialogTitleText.implicitHeight, processNameText.implicitHeight)

                Text {
                    id: dialogTitleText

                    anchors.left: parent.left
                    anchors.right: processNameText.left
                    anchors.rightMargin: Style.space(12)
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: root.multi ? Yassm.I18n.t("pid_dialog.group_title") : Yassm.I18n.t("pid_dialog.title")
                    color: Commons.Color.popups.text
                    font.family: Style.font.family
                    font.pixelSize: Style.font.subtitle
                    font.bold: true
                    elide: Text.ElideRight
                }

                Text {
                    id: processNameText

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: text !== ""
                    textFormat: Text.PlainText
                    text: root.processName
                    color: Commons.Color.accent
                    font.family: Style.font.family
                    font.pixelSize: Style.font.body
                    font.bold: true
                }
            }

            Text {
                width: parent.width
                textFormat: Text.PlainText
                text: root.multi
                    ? Yassm.I18n.t("pid_dialog.pid") + "  " + (root.pidList() !== "" ? root.pidList() : "--")
                    : Yassm.I18n.t("pid_dialog.pid") + "  " + root.pid
                color: Commons.Color.accent
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                font.bold: true
                wrapMode: Text.Wrap
            }

            Text {
                width: parent.width
                textFormat: Text.PlainText
                text: Yassm.I18n.t("pid_dialog.command")
                color: Commons.Color.muted
                font.family: Style.font.family
                font.pixelSize: Style.font.body
            }

            Rectangle {
                width: parent.width
                height: Math.min(commandText.implicitHeight + Style.space(14), Style.space(180))
                color: Commons.Color.popups.background
                border.width: 1
                border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.18)
                radius: Math.max(0, Style.cornerRadius - Style.space(2))

                Flickable {
                    anchors.fill: parent
                    anchors.margins: Style.space(7)
                    contentWidth: width
                    contentHeight: commandText.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Text {
                        id: commandText

                        width: parent.width
                        textFormat: Text.PlainText
                        text: root.command
                        color: Commons.Color.popups.text
                        font.family: Style.font.family
                        font.pixelSize: Style.font.body
                        wrapMode: Text.WrapAnywhere
                    }
                }
            }

            Text {
                width: parent.width
                visible: root.otherUser
                textFormat: Text.PlainText
                text: Yassm.I18n.t("pid_dialog.other_user")
                color: Commons.Color.warning
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                wrapMode: Text.WordWrap
            }

            Text {
                width: parent.width
                visible: root.errorText !== ""
                textFormat: Text.PlainText
                text: root.errorText
                color: Commons.Color.urgent
                font.family: Style.font.family
                font.pixelSize: Style.font.body
                wrapMode: Text.WordWrap
            }

            Item {
                width: parent.width
                height: buttons.implicitHeight

                Row {
                    id: buttons

                    anchors.right: parent.right
                    spacing: Style.space(8)

                    PillButton {
                        visible: root.otherUser
                        text: root.copied === "pid" ? Yassm.I18n.t("pid_dialog.copied") : (root.multi ? Yassm.I18n.t("pid_dialog.copy_pids") : Yassm.I18n.t("pid_dialog.copy_pid"))
                        accent: Commons.Color.accent
                        foreground: Commons.Color.popups.text
                        fontSize: Style.font.body
                        implicitHeight: Style.space(28)
                        onClicked: root.copyPid()
                    }

                    PillButton {
                        visible: root.otherUser
                        text: root.copied === "term" ? Yassm.I18n.t("pid_dialog.copied") : Yassm.I18n.t("pid_dialog.copy_term")
                        accent: Commons.Color.warning
                        foreground: Commons.Color.popups.text
                        fontSize: Style.font.body
                        implicitHeight: Style.space(28)
                        onClicked: root.copyKill("TERM")
                    }

                    PillButton {
                        visible: root.otherUser
                        text: root.copied === "kill" ? Yassm.I18n.t("pid_dialog.copied") : Yassm.I18n.t("pid_dialog.copy_kill")
                        accent: Commons.Color.urgent
                        foreground: Commons.Color.popups.text
                        fontSize: Style.font.body
                        implicitHeight: Style.space(28)
                        onClicked: root.copyKill("KILL")
                    }

                    PillButton {
                        visible: root.canSignal
                        text: Yassm.I18n.t("pid_dialog.term")
                        accent: Commons.Color.warning
                        foreground: Commons.Color.popups.text
                        fontSize: Style.font.body
                        implicitHeight: Style.space(28)
                        onClicked: {
                            if (root.hostWidget) {
                                if (root.multi) {
                                    root.hostWidget.sendPidGroupSignal("TERM");
                                } else {
                                    root.hostWidget.sendPidSignal(root.pid, "TERM");
                                }
                            }
                        }
                    }

                    PillButton {
                        visible: root.canSignal
                        text: Yassm.I18n.t("pid_dialog.kill")
                        accent: Commons.Color.urgent
                        foreground: Commons.Color.popups.text
                        fontSize: Style.font.body
                        implicitHeight: Style.space(28)
                        onClicked: {
                            if (root.hostWidget) {
                                if (root.multi) {
                                    root.hostWidget.sendPidGroupSignal("KILL");
                                } else {
                                    root.hostWidget.sendPidSignal(root.pid, "KILL");
                                }
                            }
                        }
                    }

                    PillButton {
                        text: Yassm.I18n.t("pid_dialog.cancel")
                        accent: Commons.Color.muted
                        foreground: Commons.Color.popups.text
                        fontSize: Style.font.body
                        implicitHeight: Style.space(28)
                        onClicked: {
                            if (root.hostWidget) {
                                root.hostWidget.closePidDialog();
                            }
                        }
                    }
                }
            }
        }
    }
}
