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
    // Bumped by the panel after a surface reset or copy: it is part of the
    // row bindings so they re-read the new stored token and opacity.
    property int revision: 0

    signal scrollRequested(real deltaY)

    Layout.fillWidth: true
    spacing: Style.space(2)

    readonly property string settingKey: root.surface === "desktop" ? "desktopThemeRoles" : (root.surface === "tooltip" ? "tooltipThemeRoles" : "themeRoles")
    readonly property var storedRoles: root.hostWidget ? root.hostWidget.setting(root.settingKey, {}) : ({})
    // A bar widget has icons and boxes, not a bubble title, a graph or a
    // surface. The bubbles have the reverse: no bar icon and no widget box.
    // The border row is gone from both bubble surfaces: its colour never
    // reached the bubble frame (the surface spec supplies the colour and the
    // role only thinned the alpha).
    readonly property var roleNames: {
        if (root.surface === "bar") {
            return ["icon", "text", "value", "box", "border"];
        }

        if (root.surface === "tooltip") {
            return ["title", "titleValue", "heading", "rule", "label", "package", "header", "small", "critical", "value", "unit", "braille", "axis", "legend", "coreValue", "coreBar", "surface"];
        }

        return ["title", "titleValue", "heading", "rule", "label", "package", "header", "small", "critical", "value", "unit", "braille", "axis", "legend", "coreValue", "coreBar", "surface"];
    }

    // The bar table names its own types; the two bubble surfaces share the
    // content roles and each names title/surface after itself.
    function roleLabel(name) {
        if (root.surface === "bar") {
            if (name === "border") {
                return Yassm.I18n.t("theme.role.bar_border");
            }

            if (name === "value") {
                return Yassm.I18n.t("theme.role.bar_value");
            }
        }

        if (root.surface === "tooltip") {
            switch (String(name)) {
            case "title":
                return Yassm.I18n.t("theme.role.tooltip_title");
            case "heading":
                return Yassm.I18n.t("theme.role.tooltip_heading");
            case "rule":
                return Yassm.I18n.t("theme.role.tooltip_rule");
            case "surface":
                return Yassm.I18n.t("theme.role.tooltip_surface");
            }
        }

        if (root.surface === "desktop") {
            switch (String(name)) {
            case "title":
                return Yassm.I18n.t("theme.role.desktop_title");
            case "heading":
                return Yassm.I18n.t("theme.role.tooltip_heading");
            case "rule":
                return Yassm.I18n.t("theme.role.tooltip_rule");
            case "surface":
                return Yassm.I18n.t("theme.role.desktop_surface");
            }
        }

        return Yassm.I18n.t("theme.role." + name);
    }

    function roleOf(name) {
        return Yassm.Roles.role(name, root.surface);
    }

    function opacityOf(name, revision) {
        return Math.round(Yassm.Roles.opacity(name, root.surface) * 100);
    }

    // The host bar's ink, for the Default swatch and the Text token on the bar
    // surface: it is black or white against the wallpaper while the bar is
    // clear, and the theme foreground otherwise. The panel is not the bar, so
    // it reads the bar rather than its own colour.
    readonly property color barInk: root.hostWidget && root.hostWidget.bar ? root.hostWidget.bar.barForeground : Commons.Color.foreground

    // The stored token, or "default" when this surface has no override for the
    // role. A stored literal "default" keeps its slider opacity.
    function tokenChoice(name, revision) {
        const stored = root.storedRoles[String(name)];

        if (stored && typeof stored === "object" && String(stored.token) !== "default") {
            return String(stored.token);
        }

        return "default";
    }

    function defaultColor(name) {
        const fallback = Yassm.Roles.defaults[String(name)];

        // Every bar Default follows the bar ink (black/white on a clear bar),
        // whatever its built-in token and whether Adaptive colors is on.
        if (root.surface === "bar") {
            return Yassm.Roles.swatchColor("foreground", "bar", root.barInk);
        }

        return Yassm.Roles.swatchColor(fallback ? fallback.token : "muted", root.surface, root.barInk);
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

    Repeater {
        model: root.roleNames

        RowLayout {
            id: roleRow

            required property string modelData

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
                Layout.minimumWidth: Style.space(70)
                Layout.alignment: Qt.AlignVCenter
                text: root.roleLabel(roleRow.modelData)
                elide: Text.ElideRight
                palette.windowText: Commons.Color.popups.text
                font.family: Style.font.family
                font.pixelSize: Style.font.body
            }

            ThemeColorDropdown {
                Layout.preferredWidth: Style.space(190)
                Layout.minimumWidth: Style.space(120)
                Layout.maximumWidth: Style.space(200)
                Layout.alignment: Qt.AlignVCenter
                value: root.tokenChoice(roleRow.modelData, root.revision)
                options: {
                    const list = [{
                        value: "default",
                        label: Yassm.I18n.t("theme.token.default"),
                        color: root.defaultColor(roleRow.modelData)
                    }];

                    for (let i = 0; i < Yassm.Roles.tokens.length; i++) {
                        const token = Yassm.Roles.tokens[i];

                        list.push({
                            value: token,
                            label: Yassm.I18n.t("theme.token." + token),
                            color: Yassm.Roles.swatchColor(token, root.surface, root.barInk)
                        });
                    }

                    return list;
                }
                foreground: Commons.Color.popups.text
                background: Commons.Color.popups.background
                fontFamily: Style.font.family

                onChanged: function (value) {
                    if (value !== root.tokenChoice(roleRow.modelData)) {
                        root.writeRole(roleRow.modelData, value, root.opacityOf(roleRow.modelData));
                    }
                }
            }

            PanelSlider {
                id: opacitySlider

                Layout.preferredWidth: Style.space(100)
                Layout.minimumWidth: 0
                Layout.alignment: Qt.AlignVCenter
                bar: root.hostWidget ? root.hostWidget.bar : null
                minimum: 0
                maximum: 100
                step: 5
                integer: true
                value: root.opacityOf(roleRow.modelData, root.revision)

                onReleased: function (value) {
                    root.writeRole(roleRow.modelData, root.tokenChoice(roleRow.modelData), value);
                }
            }

            EditableValue {
                Layout.preferredWidth: Style.space(40)
                Layout.minimumWidth: Style.space(36)
                Layout.maximumWidth: Style.space(44)
                Layout.alignment: Qt.AlignVCenter
                slider: opacitySlider
                unit: "%"
                foreground: Commons.Color.popups.text
                fontFamily: Style.font.family
                fontSize: Style.font.body

                onCommitted: function (value) {
                    root.writeRole(roleRow.modelData, root.tokenChoice(roleRow.modelData), value);
                }
            }
        }
    }
}
