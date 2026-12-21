pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib" as Yassm

// One bar widget's left-click target, shown inside that widget's folded
// options. The panel owns the click map and the app-choice list; the row only
// edits the module target through it.
ColumnLayout {
    id: clickRow

    property var panel: null
    property string moduleKey: ""

    Layout.fillWidth: true
    spacing: Style.space(2)

    // Retry counter for the custom command field: the dropdown popup keeps
    // the focus for a moment and the field only shows once the setting lands.
    property int focusAttempts: 0
    // Whether this row's target carries a command: the field then shares the
    // dropdown's line.
    readonly property bool commandVisible: {
        const target = clickRow.panel ? clickRow.panel.clickTarget(clickRow.moduleKey) : "preset:monitor";

        return Yassm.Format.isCommandTarget(target);
    }

    function focusCommand() {
        focusAttempts = 0;
        focusRetry.restart();
    }

    Timer {
        id: focusRetry

        interval: 120
        repeat: true

        onTriggered: {
            clickRow.focusAttempts += 1;

            if (commandField.visible) {
                commandField.forceActiveFocus();

                if (clickRow.panel) {
                    clickRow.panel.revealItem(commandField);
                }
            }

            if (commandField.activeFocus || clickRow.focusAttempts >= 12) {
                stop();
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.preferredHeight: Style.space(32)
        spacing: Style.space(8)

        Label {
            // The command field shares the line: the label keeps a short fixed
            // column and elides, instead of pushing it out.
            Layout.fillWidth: !clickRow.commandVisible
            Layout.preferredWidth: Style.space(72)
            Layout.alignment: Qt.AlignVCenter
            text: Yassm.I18n.t("settings.click_action")
            elide: Text.ElideRight
            palette.windowText: Commons.Color.popups.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body

            HoverHandler {
                id: clickActionHover
            }

            YassmToolTip {
                visible: clickActionHover.hovered
                text: Yassm.I18n.t("settings.click_action_tip")
            }
        }

        // The command refines the dropdown on the same line: the field takes
        // what the label leaves. Dimmed until it takes the keyboard.
        TextField {
            id: commandField

            Layout.fillWidth: true
            Layout.preferredHeight: Style.space(28)
            visible: clickRow.commandVisible
            verticalPadding: Style.space(1)
            opacity: activeFocus ? 1.0 : 0.45
            onActiveFocusChanged: {
                if (clickRow.panel) {
                    clickRow.panel.commandEditing = activeFocus;

                    if (activeFocus) {
                        clickRow.panel.revealItem(commandField);
                    }
                }
            }
            // Enter commits and hands the keyboard back: the field loses the
            // cursor and dims again.
            onAccepted: commandField.focus = false
            text: {
                const target = clickRow.panel ? clickRow.panel.clickTarget(clickRow.moduleKey) : "preset:monitor";

                if (target.startsWith("cmd2:")) {
                    return target.slice(5);
                }

                return target.startsWith("cmd:") ? target.slice(4) : "";
            }
            placeholderText: Yassm.I18n.t("click.custom_placeholder")
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            font.family: Style.font.family

            onEditingFinished: {
                if (!clickRow.panel) {
                    return;
                }

                const current = clickRow.panel.clickTarget(clickRow.moduleKey);

                // The dropdown may have moved away from a custom target while
                // the field was losing focus; in that case the stale text
                // must not put the row back into custom mode.
                if (!Yassm.Format.isCommandTarget(current)) {
                    return;
                }

                const prefix = Yassm.Format.commandPrefix(current);
                const command = text.trim();

                if (command !== "" && command !== current.slice(prefix.length)) {
                    clickRow.panel.setClickTarget(clickRow.moduleKey, prefix + command);
                }
            }
        }

        Dropdown {
            Layout.preferredWidth: Style.space(200)
            Layout.alignment: Qt.AlignVCenter
            value: {
                const target = clickRow.panel ? clickRow.panel.clickTarget(clickRow.moduleKey) : "preset:monitor";

                if (target.startsWith("cmd2:")) {
                    return "custom_interactive";
                }

                return target.startsWith("cmd:") ? "custom" : target;
            }
            options: clickRow.panel ? clickRow.panel.clickOptionsFor(clickRow.moduleKey) : []
            foreground: Commons.Color.popups.text
            background: Commons.Color.popups.background
            fontFamily: Style.font.family

            onChanged: function (value) {
                if (!clickRow.panel) {
                    return;
                }

                const current = clickRow.panel.clickTarget(clickRow.moduleKey);

                if (value === "custom" || value === "custom_interactive") {
                    const prefix = value === "custom_interactive" ? "cmd2:" : "cmd:";
                    const text = current.startsWith("cmd2:") ? current.slice(5) : (current.startsWith("cmd:") ? current.slice(4) : "");

                    if (!current.startsWith(prefix)) {
                        clickRow.panel.setClickTarget(clickRow.moduleKey, prefix + text);
                    }

                    // Try immediately as well: Qt.callLater lands after the
                    // popup closes, and the retry loop covers the rest.
                    Qt.callLater(function () {
                        commandField.forceActiveFocus();
                    });
                    clickRow.focusCommand();
                    return;
                }

                if (value !== current) {
                    clickRow.panel.setClickTarget(clickRow.moduleKey, value);
                }
            }
        }
    }
}
