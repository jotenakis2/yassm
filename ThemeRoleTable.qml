pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib" as Yassm

// The role table of one surface: one row per type, a swatch, a colour
// droplist over the theme's closed token list and an absolute opacity slider.
// The three surfaces share the defaults; each writes its own overrides,
// keyed in shell.json by `settingKey`, and lists only the types it draws.
ColumnLayout {
    id: root

    property var hostWidget: null
    // "bar", "tooltip" or "desktop".
    property string surface: "bar"

    signal scrollRequested(real deltaY)

    Layout.fillWidth: true
    spacing: Style.space(2)

    readonly property string settingKey: root.surface === "desktop" ? "desktopThemeRoles" : (root.surface === "tooltip" ? "tooltipThemeRoles" : "themeRoles")
    readonly property var storedRoles: root.hostWidget ? root.hostWidget.setting(root.settingKey, {}) : ({})
    // A bar widget has icons and boxes, not a bubble title, a graph or a
    // surface. The bubbles have the reverse: no bar icon and no widget box.
    readonly property var roleNames: root.surface === "bar"
        ? ["icon", "value", "box", "border"]
        : ["title", "titleValue", "heading", "rule", "label", "header", "small", "critical", "value", "unit", "braille", "axis", "coreValue", "coreBar", "surface", "border"]

    function roleOf(name) {
        return Yassm.Roles.role(name, root.surface);
    }

    function opacityOf(name) {
        return Math.round(Yassm.Roles.opacity(name, root.surface) * 100);
    }

    function writeRole(name, token, opacityValue) {
        if (!root.hostWidget) {
            return;
        }

        const next = Object.assign({}, root.storedRoles);

        next[String(name)] = {
            token: String(token),
            opacity: Math.round(opacityValue)
        };
        root.hostWidget.updateSetting(root.settingKey, next);
    }

    Label {
        Layout.fillWidth: true
        Layout.topMargin: Style.space(6)
        text: Yassm.I18n.t("settings.theme_roles")
        palette.windowText: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
    }

    Repeater {
        model: root.roleNames

        RowLayout {
            id: roleRow

            required property string modelData

            // The bar box border takes the segment's own ink and only its
            // opacity from the role: a colour droplist there would lie.
            readonly property bool tokenUsed: !(root.surface === "bar" && roleRow.modelData === "border")

            Layout.fillWidth: true
            Layout.preferredHeight: Style.space(34)
            spacing: Style.space(6)

            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                onWheel: function (event) {
                    root.scrollRequested(event.angleDelta.y);
                    event.accepted = true;
                }
            }

            Label {
                Layout.fillWidth: true
                Layout.minimumWidth: Style.space(80)
                Layout.alignment: Qt.AlignVCenter
                text: roleRow.modelData === "border" && root.surface === "bar" ? Yassm.I18n.t("theme.role.bar_border") : (roleRow.modelData === "value" && root.surface === "bar" ? Yassm.I18n.t("settings.accent_figures") : Yassm.I18n.t("theme.role." + roleRow.modelData))
                elide: Text.ElideRight
                palette.windowText: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
            }

            Rectangle {
                Layout.alignment: Qt.AlignVCenter
                Layout.preferredWidth: Style.space(12)
                Layout.preferredHeight: Style.space(12)
                radius: Style.space(6)
                visible: roleRow.tokenUsed
                color: Yassm.Roles.swatchColor(root.roleOf(roleRow.modelData).token)
                border.width: 1
                border.color: Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.25)
            }

            Dropdown {
                Layout.preferredWidth: Style.space(118)
                Layout.alignment: Qt.AlignVCenter
                visible: roleRow.tokenUsed
                value: root.roleOf(roleRow.modelData).token
                options: {
                    const list = [];

                    for (let i = 0; i < Yassm.Roles.tokens.length; i++) {
                        const token = Yassm.Roles.tokens[i];

                        list.push({
                            value: token,
                            label: Yassm.I18n.t("theme.token." + token)
                        });
                    }

                    return list;
                }
                foreground: Commons.Color.popups.text
                background: Commons.Color.popups.background
                fontFamily: Style.font.family

                onChanged: function (value) {
                    if (value !== root.roleOf(roleRow.modelData).token) {
                        root.writeRole(roleRow.modelData, value, root.opacityOf(roleRow.modelData));
                    }
                }
            }

            PanelSlider {
                Layout.preferredWidth: Style.space(122)
                Layout.alignment: Qt.AlignVCenter
                bar: root.hostWidget ? root.hostWidget.bar : null
                minimum: 0
                maximum: 100
                step: 5
                integer: true
                value: root.opacityOf(roleRow.modelData)

                onReleased: function (value) {
                    root.writeRole(roleRow.modelData, root.roleOf(roleRow.modelData).token, value);
                }
            }

            Text {
                Layout.preferredWidth: Style.space(34)
                Layout.alignment: Qt.AlignVCenter
                horizontalAlignment: Text.AlignRight
                text: root.opacityOf(roleRow.modelData) + "%"
                color: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
            }
        }
    }
}
