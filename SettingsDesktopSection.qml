pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib" as Yassm

// Desktop widgets section of the settings panel: placement, per-widget
// options, processes and content. It receives the settings panel as `panel`
// and binds every panel property or function through that reference.
                ColumnLayout {
                    id: root

                    property var panel: null
                    property Item panelItem: null
                    property Item columnItem: null

                    Layout.fillWidth: true
                    Layout.leftMargin: Style.space(18)
                    spacing: Style.space(4)
                    visible: root.panel ? root.panel.openSection === "desktop" : false

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.panel.toggleRowHeight
                        spacing: Style.space(4)

                        Text {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: Style.space(10)
                            text: String.fromCodePoint(root.panel.openSubsection === "desktopPlacement" ? 0xF0140 : 0xF0142)
                            color: desktopPlacementArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body

                            MouseArea {
                                id: desktopPlacementArea
                                anchors.fill: parent
                                anchors.margins: -Style.space(4)
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.panel.toggleSubsection("desktopPlacement")
                            }
                        }

                        PanelSectionHeader {
                            text: Yassm.I18n.t("settings.desktop_placement")
                            fontFamily: Style.font.family

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.panel.toggleSubsection("desktopPlacement")
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                        }
                    }

                    ColumnLayout {
                        objectName: "settingsSubmenu"
                        Layout.fillWidth: true
                        Layout.leftMargin: Style.space(18)
                        visible: root.panel.openSection === "desktop" && root.panel.openSubsection === "desktopPlacement"
                        spacing: Style.space(4)

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: Style.space(32)
                                                spacing: Style.space(8)

                                                Label {
                                                    Layout.fillWidth: true
                                                    Layout.alignment: Qt.AlignVCenter
                                                    text: Yassm.I18n.t("settings.desktop_screen")
                                                    elide: Text.ElideRight
                                                    palette.windowText: Commons.Color.popups.text
                                                    font.family: Style.font.family
                                                    font.pixelSize: Style.font.body
                                                }

                                                Dropdown {
                                                    Layout.preferredWidth: Style.space(200)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    value: root.panel.hostWidget ? root.panel.hostWidget.setting("desktopScreen", "") : ""
                                                    options: root.panel.desktopScreenOptionsFor(root.panel.hostWidget ? root.panel.hostWidget.setting("desktopScreen", "") : "")
                                                    foreground: Commons.Color.popups.text
                                                    background: Commons.Color.popups.background
                                                    fontFamily: Style.font.family

                                                    onChanged: function (value) {
                                                        if (root.panel.hostWidget && value !== root.panel.hostWidget.setting("desktopScreen", "")) {
                                                            root.panel.hostWidget.updateSetting("desktopScreen", value);
                                                        }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: Style.space(32)
                                                spacing: Style.space(8)

                                                Label {
                                                    Layout.fillWidth: true
                                                    Layout.alignment: Qt.AlignVCenter
                                                    text: Yassm.I18n.t("settings.desktop_workspace")
                                                    elide: Text.ElideRight
                                                    palette.windowText: Commons.Color.popups.text
                                                    font.family: Style.font.family
                                                    font.pixelSize: Style.font.body
                                                }

                                                MultiSelect {
                                                    id: workspacePicker

                                                    Layout.preferredWidth: Style.space(200)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    values: root.panel.hostWidget ? root.panel.hostWidget.desktopWorkspaceValues : ["all"]
                                                    options: root.panel.desktopWorkspaceOptions
                                                    triggerLabel: Yassm.I18n.t("settings.desktop_workspace_all")
                                                    foreground: Commons.Color.popups.text
                                                    background: Commons.Color.popups.background
                                                    fontFamily: Style.font.family

                                                    onChanged: function (values) {
                                                        if (!root.panel.hostWidget) {
                                                            return;
                                                        }

                                                        const previous = root.panel.hostWidget.desktopWorkspaceValues.map(function (value) {
                                                            return String(value);
                                                        });
                                                        const previousAll = previous.indexOf("all") >= 0;
                                                        const slots = [];
                                                        let all = false;

                                                        for (let i = 0; i < values.length; i++) {
                                                            const value = String(values[i]);

                                                            if (value === "all") {
                                                                all = true;
                                                            } else if (/^([1-9]|10)$/.test(value) && slots.indexOf(value) < 0) {
                                                                slots.push(value);
                                                            }
                                                        }

                                                        let next;

                                                        if (all && !previousAll) {
                                                            next = "all";
                                                        } else if (slots.length === 0 || slots.length === 10) {
                                                            next = "all";
                                                        } else {
                                                            next = slots;
                                                        }

                                                        root.panel.hostWidget.updateSetting("desktopWorkspaces", next);
                                                        workspacePicker.values = Qt.binding(function () {
                                                            return root.panel.hostWidget ? root.panel.hostWidget.desktopWorkspaceValues : ["all"];
                                                        });
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: Style.space(32)
                                                spacing: Style.space(8)
                                                WheelHandler {
                                                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                    onWheel: function (event) {
                                                        root.panel.scrollPanel(event.angleDelta.y);
                                                        event.accepted = true;
                                                    }
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    Layout.alignment: Qt.AlignVCenter
                                                    text: Yassm.I18n.t("settings.desktop_direction")
                                                    elide: Text.ElideRight
                                                    palette.windowText: Commons.Color.popups.text
                                                    font.family: Style.font.family
                                                    font.pixelSize: Style.font.body
                                                }

                                                Dropdown {
                                                    Layout.preferredWidth: Style.space(200)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    value: root.panel.hostWidget ? root.panel.hostWidget.desktopDirection : "vertical"
                                                    options: [
                                                { value: "vertical", label: Yassm.I18n.t("settings.desktop_vertical") },
                                                { value: "horizontal", label: Yassm.I18n.t("settings.desktop_horizontal") }
                                            ]
                                                    foreground: Commons.Color.popups.text
                                                    background: Commons.Color.popups.background
                                                    fontFamily: Style.font.family

                                                    onChanged: function (value) {
                                                        if (root.panel.hostWidget && value !== root.panel.hostWidget.desktopDirection) {
                                                            root.panel.hostWidget.updateSetting("desktopDirection", value);
                                                        }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: Style.space(32)
                                                spacing: Style.space(8)
                                                WheelHandler {
                                                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                    onWheel: function (event) {
                                                        root.panel.scrollPanel(event.angleDelta.y);
                                                        event.accepted = true;
                                                    }
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    Layout.alignment: Qt.AlignVCenter
                                                    text: Yassm.I18n.t("settings.desktop_inset")
                                                    elide: Text.ElideRight
                                                    palette.windowText: Commons.Color.popups.text
                                                    font.family: Style.font.family
                                                    font.pixelSize: Style.font.body
                                                }

                                                EditableValue {
                                                    Layout.preferredWidth: Style.space(30)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    slider: desktopInsetSlider
                                                    hostWidget: root.panel.hostWidget
                                                    settingKey: "desktopInset"
                                                    foreground: Commons.Color.popups.text
                                                    fontFamily: Style.font.family
                                                    fontSize: Style.font.body
                                                }

                                                PanelSlider {
                                                    id: desktopInsetSlider

                                                    Layout.preferredWidth: Style.space(162)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    bar: root.panel.hostBar
                                                    minimum: 0
                                                    maximum: 64
                                                    step: 2
                                                    integer: true
                                                    value: root.panel.hostWidget ? root.panel.hostWidget.setting("desktopInset", 16) : 16

                                                    onReleased: function (value) {
                                                        if (root.panel.hostWidget && Number.isFinite(Number(value))) {
                                                            root.panel.hostWidget.updateSetting("desktopInset", Math.round(value));
                                                        }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: Style.space(32)
                                                spacing: Style.space(8)
                                                WheelHandler {
                                                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                    onWheel: function (event) {
                                                        root.panel.scrollPanel(event.angleDelta.y);
                                                        event.accepted = true;
                                                    }
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    Layout.alignment: Qt.AlignVCenter
                                                    text: Yassm.I18n.t("settings.desktop_gap")
                                                    elide: Text.ElideRight
                                                    palette.windowText: Commons.Color.popups.text
                                                    font.family: Style.font.family
                                                    font.pixelSize: Style.font.body
                                                }

                                                EditableValue {
                                                    Layout.preferredWidth: Style.space(30)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    slider: desktopGapSlider
                                                    hostWidget: root.panel.hostWidget
                                                    settingKey: "desktopGap"
                                                    foreground: Commons.Color.popups.text
                                                    fontFamily: Style.font.family
                                                    fontSize: Style.font.body
                                                }

                                                PanelSlider {
                                                    id: desktopGapSlider

                                                    Layout.preferredWidth: Style.space(162)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    bar: root.panel.hostBar
                                                    minimum: 0
                                                    maximum: 64
                                                    step: 2
                                                    integer: true
                                                    value: root.panel.hostWidget ? root.panel.hostWidget.setting("desktopGap", 8) : 8

                                                    onReleased: function (value) {
                                                        if (root.panel.hostWidget && Number.isFinite(Number(value))) {
                                                            root.panel.hostWidget.updateSetting("desktopGap", Math.round(value));
                                                        }
                                                    }
                                                }
                                            }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.panel.toggleRowHeight
                        spacing: Style.space(8)

                        PanelSectionHeader {
                            text: Yassm.I18n.t("settings.desktop_widgets")
                            fontFamily: Style.font.family
                        }

                        Item {
                            Layout.fillWidth: true
                        }
                    }

                    Repeater {
                        id: desktopWidgetRepeater
                        model: root.panel.openSection === "desktop" ? root.panel.desktopWidgetRows : []

                        ColumnLayout {
                            id: desktopRow

                            required property var modelData
                            required property int index

                            Layout.fillWidth: true
                            spacing: Style.space(2)
                            opacity: root.panel.dragActive && root.panel.dragList === "desktop" && root.panel.dragFrom === desktopRow.index ? 0.4 : (desktopRow.modelData.collected === false ? 0.55 : 1)

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.preferredHeight: Style.space(32)
                                spacing: Style.space(8)

                                Rectangle {
                                    Layout.preferredWidth: Style.space(3)
                                    Layout.fillHeight: true
                                    radius: 1.5
                                    color: Commons.Color.accent
                                    visible: root.panel.dragActive && root.panel.dragList === "desktop" && root.panel.dragTo === desktopRow.index && root.panel.dragFrom !== desktopRow.index
                                }

                                Text {
                                    Layout.preferredWidth: Style.space(16)
                                    Layout.alignment: Qt.AlignVCenter
                                    horizontalAlignment: Text.AlignHCenter
                                    text: "✕"
                                    color: removeDesktopArea.containsMouse ? Commons.Color.accent : Qt.darker(Commons.Color.popups.text, 1.4)
                                    font.family: Style.font.family
                                    font.pixelSize: Style.font.body

                                    MouseArea {
                                        id: removeDesktopArea
                                        anchors.fill: parent
                                        anchors.margins: -Style.space(4)
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.panel.removeDesktopWidget(desktopRow.modelData.module)
                                    }
                                }

                                Rectangle {
                                    id: desktopDragHandle

                                    HoverHandler {
                                        id: desktopDragHandleHint
                                    }

                                    YassmToolTip {
                                        visible: desktopDragHandleHint.hovered
                                        text: Yassm.I18n.t("settings.drag_hint")
                                    }

                                    Layout.preferredWidth: Style.space(18)
                                    Layout.fillHeight: true
                                    radius: Style.space(4)
                                    color: desktopDragArea.containsMouse ? Qt.rgba(Commons.Color.popups.text.r, Commons.Color.popups.text.g, Commons.Color.popups.text.b, 0.08) : "transparent"

                                    Text {
                                        anchors.centerIn: parent
                                        text: "⠿"
                                        color: Commons.Color.popups.text
                                        opacity: 0.7
                                        font.family: Style.font.family
                                        font.pixelSize: Style.font.body
                                    }

                                    MouseArea {
                                        id: desktopDragArea

                                        anchors.fill: parent
                                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                                        preventStealing: true

                                        property real pressY: 0
                                        property bool moved: false

                                        onPressed: function (mouse) {
                                            const pointer = mapToItem(root.panelItem, mouse.x, mouse.y);
                                            const origin = desktopRow.mapToItem(root.panelItem, 0, 0);

                                            root.panel.desktopOptionsOpen = {};
                                            root.panel.dragFrom = desktopRow.index;
                                            root.panel.dragTo = desktopRow.index;
                                            root.panel.dragActive = true;
                                            root.panel.dragList = "desktop";
                                            root.panel.dragLabel = desktopRow.modelData.label;
                                            root.panel.dragIcon = desktopRow.modelData.icon;
                                            root.panel.dragOffsetX = pointer.x - origin.x;
                                            root.panel.dragOffsetY = pointer.y - origin.y;
                                            root.panel.dragX = origin.x;
                                            root.panel.dragY = origin.y;
                                            pressY = mouse.y;
                                            moved = false;
                                        }

                                        onPositionChanged: function (mouse) {
                                            if (!pressed) {
                                                return;
                                            }

                                            const pointer = mapToItem(root.panelItem, mouse.x, mouse.y);

                                            root.panel.dragX = pointer.x - root.panel.dragOffsetX;
                                            root.panel.dragY = pointer.y - root.panel.dragOffsetY;

                                            if (Math.abs(mouse.y - pressY) > 3) {
                                                moved = true;
                                            }

                                            if (!moved) {
                                                return;
                                            }

                                            const point = mapToItem(root.columnItem, mouse.x, mouse.y);
                                            let target = 0;
                                            let best = Number.MAX_VALUE;
                                            const rowHeight = Style.space(32);

                                            for (let i = 0; i < desktopWidgetRepeater.count; i++) {
                                                const item = desktopWidgetRepeater.itemAt(i);

                                                if (!item) {
                                                    continue;
                                                }

                                                // Collapsed rows are the drop targets; use
                                                // their live positions rather than a fixed
                                                // pitch, since option panels can still be
                                                // closing on this frame.
                                                const top = item.mapToItem(root.columnItem, 0, 0).y;
                                                const center = top + rowHeight / 2;
                                                const distance = Math.abs(point.y - center);

                                                if (distance < best) {
                                                    best = distance;
                                                    target = i;
                                                }
                                            }

                                            root.panel.dragTo = Math.max(0, Math.min(root.panel.desktopWidgetRows.length - 1, target));
                                        }

                                        onReleased: {
                                            if (moved && root.panel.dragFrom >= 0 && root.panel.dragTo !== root.panel.dragFrom) {
                                                root.panel.moveDesktopModule(root.panel.dragFrom, root.panel.dragTo);
                                            }

                                            root.panel.dragFrom = -1;
                                            root.panel.dragTo = -1;
                                            root.panel.dragActive = false;
                                        }

                                        onCanceled: {
                                            root.panel.dragFrom = -1;
                                            root.panel.dragTo = -1;
                                            root.panel.dragActive = false;
                                        }
                                    }
                                }

                                Text {
                                    Layout.preferredWidth: Style.space(10)
                                    Layout.alignment: Qt.AlignVCenter
                                    horizontalAlignment: Text.AlignHCenter
                                    // Keep the chevron slot even for rows without
                                    // options (Alerts) so their icons line up.
                                    opacity: root.panel.moduleHasOptions(desktopRow.modelData.module) ? 1 : 0
                                    text: String.fromCodePoint(root.panel.desktopOptionsShown(desktopRow.modelData.module) ? 0xF0140 : 0xF0142)
                                    color: desktopOptionsToggle.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                                    font.family: Style.font.family
                                    font.pixelSize: Style.font.body

                                    MouseArea {
                                        id: desktopOptionsToggle
                                        anchors.fill: parent
                                        anchors.margins: -Style.space(4)
                                        enabled: root.panel.moduleHasOptions(desktopRow.modelData.module)
                                        hoverEnabled: enabled
                                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                        onClicked: root.panel.toggleDesktopOptions(desktopRow.modelData.module)
                                    }
                                }

                                Label {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    text: String.fromCodePoint(desktopRow.modelData.icon) + "  " + desktopRow.modelData.label
                                    elide: Text.ElideRight
                                    palette.windowText: Commons.Color.popups.text
                                    font.family: Style.font.family
                                    font.pixelSize: Style.font.body

                                    MouseArea {
                                        anchors.fill: parent
                                        enabled: root.panel.moduleHasOptions(desktopRow.modelData.module)
                                        hoverEnabled: true
                                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                        onClicked: root.panel.toggleDesktopOptions(desktopRow.modelData.module)
                                    }
                                }

                                Dropdown {
                                    Layout.preferredWidth: Style.space(200)
                                    Layout.alignment: Qt.AlignVCenter
                                    value: desktopRow.modelData.corner
                                    options: {
                                        const horizontal = root.panel.hostWidget ? root.panel.hostWidget.desktopDirection === "horizontal" : false;

                                        return root.panel.desktopCornerOptionsFor(horizontal, desktopRow.modelData.corner);
                                    }
                                    foreground: Commons.Color.popups.text
                                    background: Commons.Color.popups.background
                                    fontFamily: Style.font.family

                                    onChanged: function (value) {
                                        if (value !== desktopRow.modelData.corner) {
                                            root.panel.setDesktopCorner(desktopRow.modelData.module, value);
                                        }
                                    }
                                }

                            }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.panel.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "cpu"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        HoverHandler {
                                                            id: desktopCoreDisplayHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopCoreDisplayHover.hovered
                                                            text: Yassm.I18n.t("settings.core_display_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.core_display")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        Dropdown {
                                                            Layout.preferredWidth: Style.space(200)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            value: root.panel.hostWidget ? root.panel.hostWidget.desktopCoreDisplay : "text"
                                                            options: [
                                                        { value: "text", label: Yassm.I18n.t("settings.core_text") },
                                                        { value: "pulse", label: Yassm.I18n.t("settings.core_pulse") }
                                                    ]
                                                            foreground: Commons.Color.popups.text
                                                            background: Commons.Color.popups.background
                                                            fontFamily: Style.font.family

                                                            onChanged: function (value) {
                                                                if (root.panel.hostWidget && value !== root.panel.hostWidget.desktopCoreDisplay) {
                                                                    root.panel.hostWidget.updateSetting("desktopCoreDisplay", value);
                                                                }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: extendedModuleHint10
                                                        }
                                                        YassmToolTip {
                                                            visible: extendedModuleHint10.hovered
                                                            text: Yassm.I18n.t("settings.extended_modules_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.extended")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.panel.extendedModuleOn("desktop", "cpu")

                                                            onClicked: {
                                                                if (root.panel.hostWidget) { root.panel.setExtendedModule("desktop", "cpu", !checked); }
                                                            }
                                                        }
                                                    }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.panel.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "load"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: extendedModuleHint11
                                                        }
                                                        YassmToolTip {
                                                            visible: extendedModuleHint11.hovered
                                                            text: Yassm.I18n.t("settings.extended_modules_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.extended")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.panel.extendedModuleOn("desktop", "load")

                                                            onClicked: {
                                                                if (root.panel.hostWidget) { root.panel.setExtendedModule("desktop", "load", !checked); }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                        spacing: Style.space(4)

                                                        Text {
                                                            Layout.alignment: Qt.AlignVCenter
                                                            Layout.preferredWidth: Style.space(10)
                                                            text: String.fromCodePoint(root.panel.openSubsection === "desktopLoadOther" ? 0xF0140 : 0xF0142)
                                                            color: desktopLoadOtherHoverArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body

                                                            MouseArea {
                                                                id: desktopLoadOtherHoverArea
                                                                anchors.fill: parent
                                                                anchors.margins: -Style.space(4)
                                                                hoverEnabled: true
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: root.panel.toggleSubsection("desktopLoadOther")
                                                            }
                                                        }

                                                        PanelSectionHeader {
                                                            text: Yassm.I18n.t("settings.load_other")
                                                            fontFamily: Style.font.family

                                                            MouseArea {
                                                                anchors.fill: parent
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: root.panel.toggleSubsection("desktopLoadOther")
                                                            }

                                                            HoverHandler {
                                                                id: desktopLoadOtherHover
                                                            }

                                                            YassmToolTip {
                                                                visible: desktopLoadOtherHover.hovered
                                                                text: Yassm.I18n.t("settings.load_other_tip")
                                                            }
                                                        }

                                                        Item {
                                                            Layout.fillWidth: true
                                                        }
                                                    }

                                                    ColumnLayout {
                                                        objectName: "settingsSubmenu"
                                                        Layout.fillWidth: true
                                                        Layout.leftMargin: Style.space(18)
                                                        visible: root.panel.openSection === "desktop" && root.panel.openSubsection === "desktopLoadOther"
                                                        spacing: Style.space(2)

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                            label: Yassm.I18n.t("settings.load_systemd")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.panel.hostWidget ? root.panel.hostWidget.desktopLoadOtherSystemd : false

                                                                                            onClicked: {
                                                                                                if (root.panel.hostWidget) {
                                                                                                    root.panel.hostWidget.updateSetting("desktopLoadOtherSystemd", !checked);
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                            label: Yassm.I18n.t("title.cpu")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.panel.hostWidget ? root.panel.hostWidget.desktopLoadOtherCpu : false

                                                                                            onClicked: {
                                                                                                if (root.panel.hostWidget) {
                                                                                                    root.panel.hostWidget.updateSetting("desktopLoadOtherCpu", !checked);
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                            label: Yassm.I18n.t("title.gpu")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.panel.hostWidget ? root.panel.hostWidget.desktopLoadOtherGpu : false

                                                                                            onClicked: {
                                                                                                if (root.panel.hostWidget) {
                                                                                                    root.panel.hostWidget.updateSetting("desktopLoadOtherGpu", !checked);
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                            label: Yassm.I18n.t("title.disk")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.panel.hostWidget ? root.panel.hostWidget.desktopLoadOtherDisk : false

                                                                                            onClicked: {
                                                                                                if (root.panel.hostWidget) {
                                                                                                    root.panel.hostWidget.updateSetting("desktopLoadOtherDisk", !checked);
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                            label: Yassm.I18n.t("title.ram")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.panel.hostWidget ? root.panel.hostWidget.desktopLoadOtherRam : false

                                                                                            onClicked: {
                                                                                                if (root.panel.hostWidget) {
                                                                                                    root.panel.hostWidget.updateSetting("desktopLoadOtherRam", !checked);
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                            label: Yassm.I18n.t("title.swap")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.panel.hostWidget ? root.panel.hostWidget.desktopLoadOtherSwap : false

                                                                                            onClicked: {
                                                                                                if (root.panel.hostWidget) {
                                                                                                    root.panel.hostWidget.updateSetting("desktopLoadOtherSwap", !checked);
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                            label: Yassm.I18n.t("title.net")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.panel.hostWidget ? root.panel.hostWidget.desktopLoadOtherNet : false

                                                                                            onClicked: {
                                                                                                if (root.panel.hostWidget) {
                                                                                                    root.panel.hostWidget.updateSetting("desktopLoadOtherNet", !checked);
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                            label: Yassm.I18n.t("settings.load_tasks")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.panel.hostWidget ? root.panel.hostWidget.desktopLoadOtherTasks : false

                                                                                            onClicked: {
                                                                                                if (root.panel.hostWidget) { root.panel.hostWidget.updateSetting("desktopLoadOtherTasks", !checked); }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        HoverHandler {
                                                                                            id: desktopLoadStatsHover
                                                                                        }
                                                                                        YassmToolTip {
                                                                                            visible: desktopLoadStatsHover.hovered
                                                                                            text: Yassm.I18n.t("settings.load_stats_tip")
                                                                                        }
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                            label: Yassm.I18n.t("settings.load_stats")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            enabled: root.panel.hostWidget ? root.panel.hostWidget.loadStatsAvailable : false
                                                                                            checked: root.panel.hostWidget ? root.panel.hostWidget.desktopLoadStats : false

                                                                                            onClicked: {
                                                                                                if (root.panel.hostWidget && root.panel.hostWidget.loadStatsAvailable) {
                                                                                                    root.panel.hostWidget.updateSetting("desktopLoadStats", !checked);
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: Style.space(32)
                                                                                        spacing: Style.space(8)
                                                                                        visible: root.panel.hostWidget ? (root.panel.hostWidget.loadStatsAvailable === true && root.panel.hostWidget.desktopLoadStats === true) : false
                                                                                        HoverHandler {
                                                                                            id: desktopLoadStatsDisplayHover
                                                                                        }
                                                                                        YassmToolTip {
                                                                                            visible: desktopLoadStatsDisplayHover.hovered
                                                                                            text: Yassm.I18n.t("settings.load_stats_display_tip")
                                                                                        }
                                                                                        Label {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.alignment: Qt.AlignVCenter
                                                                                            text: Yassm.I18n.t("settings.load_stats_display")
                                                                                            elide: Text.ElideRight
                                                                                            palette.windowText: Commons.Color.popups.text
                                                                                            font.family: Style.font.family
                                                                                            font.pixelSize: Style.font.body
                                                                                        }

                                                                                        Dropdown {
                                                                                            Layout.preferredWidth: Style.space(200)
                                                                                            Layout.alignment: Qt.AlignVCenter
                                                                                            value: root.panel.hostWidget ? root.panel.hostWidget.desktopLoadStatsDisplay : "graph"
                                                                                            options: [
                                                                                        { value: "graph", label: Yassm.I18n.t("settings.load_stats_graph") },
                                                                                        { value: "table", label: Yassm.I18n.t("settings.load_stats_table") }
                                                                                    ]
                                                                                            foreground: Commons.Color.popups.text
                                                                                            background: Commons.Color.popups.background
                                                                                            fontFamily: Style.font.family

                                                                                            onChanged: function (value) {
                                                                                                if (root.panel.hostWidget && value !== root.panel.hostWidget.desktopLoadStatsDisplay) {
                                                                                                    root.panel.hostWidget.updateSetting("desktopLoadStatsDisplay", value);
                                                                                                }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                            label: Yassm.I18n.t("settings.load_top_cpu")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.panel.hostWidget ? root.panel.hostWidget.desktopLoadTopCpu : false

                                                                                            onClicked: {
                                                                                                if (root.panel.hostWidget) { root.panel.hostWidget.updateSetting("desktopLoadTopCpu", !checked); }
                                                                                            }
                                                                                        }
                                                                                    }

                                                                                    RowLayout {
                                                                                        Layout.fillWidth: true
                                                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                        spacing: Style.space(6)
                                                                                        CompactToggle {
                                                                                            Layout.fillWidth: true
                                                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                                                            label: Yassm.I18n.t("settings.load_top_ram")
                                                                                            fontFamily: Style.font.family
                                                                                            titleSize: Style.font.body
                                                                                            foreground: Commons.Color.popups.text
                                                                                            checked: root.panel.hostWidget ? root.panel.hostWidget.desktopLoadTopRam : false

                                                                                            onClicked: {
                                                                                                if (root.panel.hostWidget) { root.panel.hostWidget.updateSetting("desktopLoadTopRam", !checked); }
                                                                                            }
                                                                                        }
                                                                                    }
                                                    }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.panel.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "memory"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: desktopSwapInRamHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopSwapInRamHover.hovered
                                                            text: Yassm.I18n.t("settings.swap_in_ram_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.swap_in_ram")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.panel.hostWidget ? root.panel.hostWidget.desktopSwapInRam : false

                                                            onClicked: {
                                                                if (root.panel.hostWidget) { root.panel.hostWidget.updateSetting("desktopSwapInRam", !checked); }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: extendedModuleHint12
                                                        }
                                                        YassmToolTip {
                                                            visible: extendedModuleHint12.hovered
                                                            text: Yassm.I18n.t("settings.extended_modules_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.extended")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.panel.extendedModuleOn("desktop", "memory")

                                                            onClicked: {
                                                                if (root.panel.hostWidget) { root.panel.setExtendedModule("desktop", "memory", !checked); }
                                                            }
                                                        }
                                                    }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.panel.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "swap"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: extendedModuleHint13
                                                        }
                                                        YassmToolTip {
                                                            visible: extendedModuleHint13.hovered
                                                            text: Yassm.I18n.t("settings.extended_modules_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.extended")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.panel.extendedModuleOn("desktop", "swap")

                                                            onClicked: {
                                                                if (root.panel.hostWidget) { root.panel.setExtendedModule("desktop", "swap", !checked); }
                                                            }
                                                        }
                                                    }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.panel.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "gpu"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: extendedModuleHint14
                                                        }
                                                        YassmToolTip {
                                                            visible: extendedModuleHint14.hovered
                                                            text: Yassm.I18n.t("settings.extended_modules_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.extended")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.panel.extendedModuleOn("desktop", "gpu")

                                                            onClicked: {
                                                                if (root.panel.hostWidget) { root.panel.setExtendedModule("desktop", "gpu", !checked); }
                                                            }
                                                        }
                                                    }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.panel.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "power"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: extendedModuleHint15
                                                        }
                                                        YassmToolTip {
                                                            visible: extendedModuleHint15.hovered
                                                            text: Yassm.I18n.t("settings.extended_modules_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.extended")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.panel.extendedModuleOn("desktop", "power")

                                                            onClicked: {
                                                                if (root.panel.hostWidget) { root.panel.setExtendedModule("desktop", "power", !checked); }
                                                            }
                                                        }
                                                    }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.panel.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "disk"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: extendedModuleHint16
                                                        }
                                                        YassmToolTip {
                                                            visible: extendedModuleHint16.hovered
                                                            text: Yassm.I18n.t("settings.extended_modules_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.extended")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.panel.extendedModuleOn("desktop", "disk")

                                                            onClicked: {
                                                                if (root.panel.hostWidget) { root.panel.setExtendedModule("desktop", "disk", !checked); }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        visible: root.panel.hostWidget ? root.panel.hostWidget.desktopShowGraphs : true
                                                        WheelHandler {
                                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                            onWheel: function (event) {
                                                                root.panel.scrollPanel(event.angleDelta.y);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                        HoverHandler {
                                                            id: desktopDiskPlotHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopDiskPlotHover.hovered
                                                            text: Yassm.I18n.t("settings.disk_plot_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.disk_plot")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        Dropdown {
                                                            Layout.preferredWidth: Style.space(200)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            value: root.panel.hostWidget ? root.panel.hostWidget.desktopDiskPlot : "stacked"
                                                            options: [
                                                        { value: "stacked", label: Yassm.I18n.t("settings.disk_plot_stacked") },
                                                        { value: "mirror", label: Yassm.I18n.t("settings.disk_plot_mirror") }
                                                    ]
                                                            foreground: Commons.Color.popups.text
                                                            background: Commons.Color.popups.background
                                                            fontFamily: Style.font.family

                                                            onChanged: function (value) {
                                                                if (root.panel.hostWidget && value !== root.panel.hostWidget.desktopDiskPlot) {
                                                                    root.panel.hostWidget.updateSetting("desktopDiskPlot", value);
                                                                }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        visible: root.panel.hostWidget ? root.panel.hostWidget.desktopShowGraphs : true
                                                        WheelHandler {
                                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                            onWheel: function (event) {
                                                                root.panel.scrollPanel(event.angleDelta.y);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                        HoverHandler {
                                                            id: desktopDiskRateScaleHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopDiskRateScaleHover.hovered
                                                            text: Yassm.I18n.t("settings.disk_rate_scale_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.disk_rate_scale")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        Dropdown {
                                                            Layout.preferredWidth: Style.space(200)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            value: root.panel.hostWidget ? root.panel.hostWidget.desktopDiskRateScale : "log"
                                                            options: [
                                                        { value: "log", label: Yassm.I18n.t("settings.rate_log") },
                                                        { value: "linear", label: Yassm.I18n.t("settings.rate_linear") }
                                                    ]
                                                            foreground: Commons.Color.popups.text
                                                            background: Commons.Color.popups.background
                                                            fontFamily: Style.font.family

                                                            onChanged: function (value) {
                                                                if (root.panel.hostWidget && value !== root.panel.hostWidget.desktopDiskRateScale) {
                                                                    root.panel.hostWidget.updateSetting("desktopDiskRateScale", value);
                                                                }
                                                            }
                                                        }
                                                    }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.panel.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "net"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: extendedModuleHint17
                                                        }
                                                        YassmToolTip {
                                                            visible: extendedModuleHint17.hovered
                                                            text: Yassm.I18n.t("settings.extended_modules_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.extended")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.panel.extendedModuleOn("desktop", "net")

                                                            onClicked: {
                                                                if (root.panel.hostWidget) { root.panel.setExtendedModule("desktop", "net", !checked); }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        visible: root.panel.desktopNetBubble
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.mask_addresses")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.panel.hostWidget ? root.panel.hostWidget.setting("desktopMaskAddresses", true) === true : true

                                                            onClicked: {
                                                                if (root.panel.hostWidget) { root.panel.hostWidget.updateSetting("desktopMaskAddresses", !checked); }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        visible: root.panel.desktopNetBubble && (root.panel.hostWidget ? root.panel.hostWidget.desktopShowGraphs : true)
                                                        WheelHandler {
                                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                            onWheel: function (event) {
                                                                root.panel.scrollPanel(event.angleDelta.y);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                        HoverHandler {
                                                            id: desktopNetPlotHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopNetPlotHover.hovered
                                                            text: Yassm.I18n.t("settings.net_plot_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.net_plot")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        Dropdown {
                                                            Layout.preferredWidth: Style.space(200)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            value: root.panel.hostWidget ? root.panel.hostWidget.desktopNetPlot : "stacked"
                                                            options: [
                                                        { value: "stacked", label: Yassm.I18n.t("settings.net_plot_stacked") },
                                                        { value: "mirror", label: Yassm.I18n.t("settings.net_plot_mirror") }
                                                    ]
                                                            foreground: Commons.Color.popups.text
                                                            background: Commons.Color.popups.background
                                                            fontFamily: Style.font.family

                                                            onChanged: function (value) {
                                                                if (root.panel.hostWidget && value !== root.panel.hostWidget.desktopNetPlot) {
                                                                    root.panel.hostWidget.updateSetting("desktopNetPlot", value);
                                                                }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        visible: root.panel.hostWidget ? root.panel.hostWidget.desktopShowGraphs : true
                                                        WheelHandler {
                                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                            onWheel: function (event) {
                                                                root.panel.scrollPanel(event.angleDelta.y);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                        HoverHandler {
                                                            id: desktopNetRateScaleHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopNetRateScaleHover.hovered
                                                            text: Yassm.I18n.t("settings.net_rate_scale_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.net_rate_scale")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        Dropdown {
                                                            Layout.preferredWidth: Style.space(200)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            value: root.panel.hostWidget ? root.panel.hostWidget.desktopNetRateScale : "log"
                                                            options: [
                                                        { value: "log", label: Yassm.I18n.t("settings.rate_log") },
                                                        { value: "linear", label: Yassm.I18n.t("settings.rate_linear") }
                                                    ]
                                                            foreground: Commons.Color.popups.text
                                                            background: Commons.Color.popups.background
                                                            fontFamily: Style.font.family

                                                            onChanged: function (value) {
                                                                if (root.panel.hostWidget && value !== root.panel.hostWidget.desktopNetRateScale) {
                                                                    root.panel.hostWidget.updateSetting("desktopNetRateScale", value);
                                                                }
                                                            }
                                                        }
                                                    }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.panel.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "temp"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        WheelHandler {
                                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                            onWheel: function (event) {
                                                                root.panel.scrollPanel(event.angleDelta.y);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                        HoverHandler {
                                                            id: desktopSensorsHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopSensorsHover.hovered
                                                            text: Yassm.I18n.t("settings.desktop_sensors_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.desktop_sensors")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        EditableValue {
                                                            Layout.preferredWidth: Style.space(30)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            slider: desktopSensorsSlider
                                                            hostWidget: root.panel.hostWidget
                                                            settingKey: "desktopSensorCount"
                                                            zeroLabel: Yassm.I18n.t("settings.desktop_sensors_all")
                                                            foreground: Commons.Color.popups.text
                                                            fontFamily: Style.font.family
                                                            fontSize: Style.font.body
                                                        }

                                                        PanelSlider {
                                                            id: desktopSensorsSlider

                                                            Layout.preferredWidth: Style.space(162)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            bar: root.panel.hostBar
                                                            minimum: 0
                                                            maximum: 10
                                                            step: 1
                                                            integer: true
                                                            value: root.panel.hostWidget ? root.panel.hostWidget.desktopSensorCount : 0

                                                            onReleased: function (value) {
                                                                if (root.panel.hostWidget && Number.isFinite(Number(value))) {
                                                                    root.panel.hostWidget.updateSetting("desktopSensorCount", Math.round(value));
                                                                }
                                                            }
                                                        }
                                                    }
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.leftMargin: Style.space(18)
                            visible: root.panel.desktopOptionsShown(desktopRow.modelData.module) && desktopRow.modelData.module === "packages"
                            spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        visible: root.panel.hostWidget ? root.panel.hostWidget.desktopModules.indexOf("packages") >= 0 : false
                                                        HoverHandler {
                                                            id: desktopPackagesDisplayHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopPackagesDisplayHover.hovered
                                                            text: Yassm.I18n.t("settings.packages_display_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.packages_display")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        Dropdown {
                                                            Layout.preferredWidth: Style.space(200)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            value: root.panel.hostWidget ? root.panel.hostWidget.desktopPackagesDisplay : "total"
                                                            options: [
                                                        { value: "total", label: Yassm.I18n.t("settings.packages_total") },
                                                        { value: "updates", label: Yassm.I18n.t("settings.packages_updates") }
                                                    ]
                                                            foreground: Commons.Color.popups.text
                                                            background: Commons.Color.popups.background
                                                            fontFamily: Style.font.family

                                                            onChanged: function (value) {
                                                                if (root.panel.hostWidget && value !== root.panel.hostWidget.desktopPackagesDisplay) {
                                                                    root.panel.hostWidget.updateSetting("desktopPackagesDisplay", value);
                                                                }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: root.panel.toggleRowHeight
                                                        spacing: Style.space(6)
                                                        HoverHandler {
                                                            id: extendedModuleHint18
                                                        }
                                                        YassmToolTip {
                                                            visible: extendedModuleHint18.hovered
                                                            text: Yassm.I18n.t("settings.extended_modules_tip")
                                                        }
                                                        CompactToggle {
                                                            Layout.fillWidth: true
                                                            Layout.preferredHeight: root.panel.toggleRowHeight
                                                            label: Yassm.I18n.t("settings.extended")
                                                            fontFamily: Style.font.family
                                                            titleSize: Style.font.body
                                                            foreground: Commons.Color.popups.text
                                                            checked: root.panel.extendedModuleOn("desktop", "packages")

                                                            onClicked: {
                                                                if (root.panel.hostWidget) { root.panel.setExtendedModule("desktop", "packages", !checked); }
                                                            }
                                                        }
                                                    }
                        }

                    }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Style.space(32)
                        spacing: Style.space(8)
                        visible: root.panel.desktopAddOptions.length > 1

                        PanelActionButton {
                            id: desktopAddButton
                            Layout.alignment: Qt.AlignVCenter
                            iconText: "+"
                            tooltipText: Yassm.I18n.t("settings.desktop_add")
                            foreground: Commons.Color.popups.text
                            hoverColor: Commons.Color.accent
                            bordered: true
                            onClicked: desktopAddMenu.opened ? desktopAddMenu.close() : desktopAddMenu.open()

                            Popup {
                                id: desktopAddMenu
                                parent: desktopAddButton
                                x: 0
                                y: desktopAddButton.height + Style.space(4)
                                width: Style.space(220)
                                padding: Style.spacing.hairline
                                closePolicy: Popup.CloseOnPressOutside | Popup.CloseOnEscape

                                background: BorderSurface {
                                    color: Commons.Color.popups.background
                                    borderSpec: Border.localOrSurfaceSpec("popups", "border", Commons.Color.popups.border, Commons.Color.popups.border, Style.normalBorderWidth)
                                    radius: Style.cornerRadius
                                }

                                contentItem: Column {
                                    spacing: Style.spacing.labelGap

                                    Repeater {
                                        model: root.panel.openSection === "desktop" ? root.panel.desktopAddOptions.slice(1) : []

                                        PopupMenuRow {
                                            required property var modelData
                                            text: modelData.label
                                            onTriggered: {
                                                root.panel.addDesktopWidget(modelData.value);
                                                desktopAddMenu.close();
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.panel.toggleRowHeight
                        spacing: Style.space(4)

                        Text {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: Style.space(10)
                            text: String.fromCodePoint(root.panel.openSubsection === "desktopProcesses" ? 0xF0140 : 0xF0142)
                            color: desktopProcessesArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body

                            MouseArea {
                                id: desktopProcessesArea
                                anchors.fill: parent
                                anchors.margins: -Style.space(4)
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.panel.toggleSubsection("desktopProcesses")
                            }
                        }

                        PanelSectionHeader {
                            text: Yassm.I18n.t("settings.desktop_processes")
                            fontFamily: Style.font.family

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.panel.toggleSubsection("desktopProcesses")
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                        }
                    }

                    ColumnLayout {
                        objectName: "settingsSubmenu"
                        Layout.fillWidth: true
                        Layout.leftMargin: Style.space(18)
                        visible: root.panel.openSection === "desktop" && root.panel.openSubsection === "desktopProcesses"
                        spacing: Style.space(4)

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        WheelHandler {
                                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                            onWheel: function (event) {
                                                                root.panel.scrollPanel(event.angleDelta.y);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                        HoverHandler {
                                                            id: desktopProcessesModeHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopProcessesModeHover.hovered
                                                            text: Yassm.I18n.t("settings.desktop_process_mode_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.process_mode")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        Dropdown {
                                                            Layout.preferredWidth: Style.space(200)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            value: root.panel.hostWidget ? root.panel.hostWidget.desktopProcessMode : "process"
                                                            options: [
                                                        { value: "process", label: Yassm.I18n.t("settings.process_mode_process") },
                                                        { value: "app", label: Yassm.I18n.t("settings.process_mode_app") }
                                                    ]
                                                            foreground: Commons.Color.popups.text
                                                            background: Commons.Color.popups.background
                                                            fontFamily: Style.font.family

                                                            onChanged: function (value) {
                                                                if (root.panel.hostWidget && value !== root.panel.hostWidget.desktopProcessMode) {
                                                                    root.panel.hostWidget.updateSetting("desktopProcessMode", value);
                                                                }
                                                            }
                                                        }
                                                    }

                                                    RowLayout {
                                                        Layout.fillWidth: true
                                                        Layout.preferredHeight: Style.space(32)
                                                        spacing: Style.space(8)
                                                        WheelHandler {
                                                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                            onWheel: function (event) {
                                                                root.panel.scrollPanel(event.angleDelta.y);
                                                                event.accepted = true;
                                                            }
                                                        }
                                                        HoverHandler {
                                                            id: desktopMaxProcessesHover
                                                        }
                                                        YassmToolTip {
                                                            visible: desktopMaxProcessesHover.hovered
                                                            text: Yassm.I18n.t("settings.desktop_processes_shown_tip")
                                                        }
                                                        Label {
                                                            Layout.fillWidth: true
                                                            Layout.alignment: Qt.AlignVCenter
                                                            text: Yassm.I18n.t("settings.processes_shown")
                                                            elide: Text.ElideRight
                                                            palette.windowText: Commons.Color.popups.text
                                                            font.family: Style.font.family
                                                            font.pixelSize: Style.font.body
                                                        }

                                                        EditableValue {
                                                            Layout.preferredWidth: Style.space(30)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            slider: desktopMaxProcessesSlider
                                                            hostWidget: root.panel.hostWidget
                                                            settingKey: "desktopMaxProcesses"
                                                            foreground: Commons.Color.popups.text
                                                            fontFamily: Style.font.family
                                                            fontSize: Style.font.body
                                                        }

                                                        PanelSlider {
                                                            id: desktopMaxProcessesSlider

                                                            Layout.preferredWidth: Style.space(162)
                                                            Layout.alignment: Qt.AlignVCenter
                                                            bar: root.panel.hostBar
                                                            minimum: 1
                                                            maximum: 30
                                                            step: 1
                                                            integer: true
                                                            value: root.panel.hostWidget ? root.panel.hostWidget.desktopMaxProcesses : 10

                                                            onReleased: function (value) {
                                                                if (root.panel.hostWidget) { root.panel.hostWidget.updateSetting("desktopMaxProcesses", Math.round(value)); }
                                                            }
                                                        }
                                                    }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.panel.toggleRowHeight
                        spacing: Style.space(4)

                        Text {
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: Style.space(10)
                            text: String.fromCodePoint(root.panel.openSubsection === "desktopContent" ? 0xF0140 : 0xF0142)
                            color: desktopContentArea.containsMouse ? Commons.Color.popups.text : Qt.darker(Commons.Color.popups.text, 1.4)
                            font.family: Style.font.family
                            font.pixelSize: Style.font.body

                            MouseArea {
                                id: desktopContentArea
                                anchors.fill: parent
                                anchors.margins: -Style.space(4)
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.panel.toggleSubsection("desktopContent")
                            }
                        }

                        PanelSectionHeader {
                            text: Yassm.I18n.t("settings.desktop_content")
                            fontFamily: Style.font.family

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.panel.toggleSubsection("desktopContent")
                            }
                        }

                        Item {
                            Layout.fillWidth: true
                        }
                    }

                    ColumnLayout {
                        objectName: "settingsSubmenu"
                        Layout.fillWidth: true
                        Layout.leftMargin: Style.space(18)
                        visible: root.panel.openSection === "desktop" && root.panel.openSubsection === "desktopContent"
                        spacing: Style.space(4)

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: root.panel.toggleRowHeight
                                                spacing: Style.space(6)
                                                HoverHandler {
                                                    id: graphsDesktopHint
                                                }
                                                YassmToolTip {
                                                    visible: graphsDesktopHint.hovered
                                                    text: Yassm.I18n.t("settings.graphs_desktop_tip")
                                                }
                                                CompactToggle {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.panel.toggleRowHeight
                                                    label: Yassm.I18n.t("settings.graphs_desktop")
                                                    fontFamily: Style.font.family
                                                    titleSize: Style.font.body
                                                    foreground: Commons.Color.popups.text
                                                    checked: root.panel.hostWidget ? root.panel.hostWidget.desktopShowGraphs : true

                                                    onClicked: {
                                                        if (root.panel.hostWidget) { root.panel.hostWidget.updateSetting("desktopShowGraphs", !checked); }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: Style.space(32)
                                                spacing: Style.space(8)
                                                visible: root.panel.hostWidget ? root.panel.hostWidget.desktopShowGraphs : true
                                                WheelHandler {
                                                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                    onWheel: function (event) {
                                                        root.panel.scrollPanel(event.angleDelta.y);
                                                        event.accepted = true;
                                                    }
                                                }
                                                HoverHandler {
                                                    id: desktopGraphRowsHover
                                                }
                                                YassmToolTip {
                                                    visible: desktopGraphRowsHover.hovered
                                                    text: Yassm.I18n.t("settings.graph_rows_tip")
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    Layout.alignment: Qt.AlignVCenter
                                                    text: Yassm.I18n.t("settings.graph_rows")
                                                    elide: Text.ElideRight
                                                    palette.windowText: Commons.Color.popups.text
                                                    font.family: Style.font.family
                                                    font.pixelSize: Style.font.body
                                                }

                                                Dropdown {
                                                    Layout.preferredWidth: Style.space(200)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    value: root.panel.hostWidget ? String(root.panel.hostWidget.desktopGraphRows) : "4"
                                                    options: [
                                                { value: "2", label: "2" }, { value: "4", label: "4" }, { value: "6", label: "6" },
                                                { value: "8", label: "8" }, { value: "10", label: "10" }
                                            ]
                                                    foreground: Commons.Color.popups.text
                                                    background: Commons.Color.popups.background
                                                    fontFamily: Style.font.family

                                                    onChanged: function (value) {
                                                        if (root.panel.hostWidget && Number(value) !== root.panel.hostWidget.desktopGraphRows) {
                                                            root.panel.hostWidget.updateSetting("desktopGraphRows", Number(value));
                                                        }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: Style.space(32)
                                                spacing: Style.space(8)
                                                visible: root.panel.hostWidget ? root.panel.hostWidget.desktopShowGraphs : true
                                                WheelHandler {
                                                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                    onWheel: function (event) {
                                                        root.panel.scrollPanel(event.angleDelta.y);
                                                        event.accepted = true;
                                                    }
                                                }
                                                HoverHandler {
                                                    id: desktopGraphScaleHover
                                                }
                                                YassmToolTip {
                                                    visible: desktopGraphScaleHover.hovered
                                                    text: Yassm.I18n.t("settings.graph_scale_tip")
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    Layout.alignment: Qt.AlignVCenter
                                                    text: Yassm.I18n.t("settings.graph_scale")
                                                    elide: Text.ElideRight
                                                    palette.windowText: Commons.Color.popups.text
                                                    font.family: Style.font.family
                                                    font.pixelSize: Style.font.body
                                                }

                                                Dropdown {
                                                    Layout.preferredWidth: Style.space(200)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    value: root.panel.hostWidget ? root.panel.hostWidget.desktopGraphScale : "absolute"
                                                    options: [
                                                { value: "absolute", label: Yassm.I18n.t("settings.graph_absolute") },
                                                { value: "auto", label: Yassm.I18n.t("settings.graph_auto") }
                                            ]
                                                    foreground: Commons.Color.popups.text
                                                    background: Commons.Color.popups.background
                                                    fontFamily: Style.font.family

                                                    onChanged: function (value) {
                                                        if (root.panel.hostWidget && value !== root.panel.hostWidget.desktopGraphScale) {
                                                            root.panel.hostWidget.updateSetting("desktopGraphScale", value);
                                                        }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: root.panel.toggleRowHeight
                                                spacing: Style.space(6)
                                                HoverHandler {
                                                    id: desktopTitleTextHover
                                                }
                                                CompactToggle {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.panel.toggleRowHeight
                                                    label: Yassm.I18n.t("settings.desktop_title_text")
                                                    fontFamily: Style.font.family
                                                    titleSize: Style.font.body
                                                    foreground: Commons.Color.popups.text
                                                    checked: root.panel.hostWidget ? root.panel.hostWidget.setting("desktopTitleText", true) === true : true

                                                    onClicked: {
                                                        if (root.panel.hostWidget) { root.panel.hostWidget.updateSetting("desktopTitleText", !checked); }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: root.panel.toggleRowHeight
                                                spacing: Style.space(6)
                                                HoverHandler {
                                                    id: desktopTitleLogoHover
                                                }
                                                CompactToggle {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.panel.toggleRowHeight
                                                    label: Yassm.I18n.t("settings.desktop_title_logo")
                                                    fontFamily: Style.font.family
                                                    titleSize: Style.font.body
                                                    foreground: Commons.Color.popups.text
                                                    checked: root.panel.hostWidget ? root.panel.hostWidget.setting("desktopTitleLogo", true) === true : true

                                                    onClicked: {
                                                        if (root.panel.hostWidget) { root.panel.hostWidget.updateSetting("desktopTitleLogo", !checked); }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: Style.space(32)
                                                spacing: Style.space(8)
                                                WheelHandler {
                                                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

                                                    onWheel: function (event) {
                                                        root.panel.scrollPanel(event.angleDelta.y);
                                                        event.accepted = true;
                                                    }
                                                }
                                                HoverHandler {
                                                    id: desktopSectionRuleHover
                                                }
                                                YassmToolTip {
                                                    visible: desktopSectionRuleHover.hovered
                                                    text: Yassm.I18n.t("settings.section_rules_tip")
                                                }
                                                Label {
                                                    Layout.fillWidth: true
                                                    Layout.alignment: Qt.AlignVCenter
                                                    text: Yassm.I18n.t("settings.section_rules")
                                                    elide: Text.ElideRight
                                                    palette.windowText: Commons.Color.popups.text
                                                    font.family: Style.font.family
                                                    font.pixelSize: Style.font.body
                                                }

                                                Dropdown {
                                                    Layout.preferredWidth: Style.space(200)
                                                    Layout.alignment: Qt.AlignVCenter
                                                    value: root.panel.hostWidget ? root.panel.hostWidget.desktopSectionRuleStyle : "solid"
                                                    options: [
                                                { value: "none", label: Yassm.I18n.t("settings.section_rule_none") },
                                                { value: "solid", label: Yassm.I18n.t("settings.section_rule_solid") },
                                                { value: "dashed", label: Yassm.I18n.t("settings.section_rule_dashed") },
                                                { value: "dots", label: Yassm.I18n.t("settings.section_rule_dots") }
                                            ]
                                                    foreground: Commons.Color.popups.text
                                                    background: Commons.Color.popups.background
                                                    fontFamily: Style.font.family

                                                    onChanged: function (value) {
                                                        if (root.panel.hostWidget && value !== root.panel.hostWidget.desktopSectionRuleStyle) {
                                                            root.panel.hostWidget.setDesktopSectionRuleStyle(value);
                                                        }
                                                    }
                                                }
                                            }

                                            RowLayout {
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: root.panel.toggleRowHeight
                                                spacing: Style.space(6)
                                                HoverHandler {
                                                    id: desktopCompactHover
                                                }
                                                YassmToolTip {
                                                    visible: desktopCompactHover.hovered
                                                    text: Yassm.I18n.t("settings.compact_tip")
                                                }
                                                CompactToggle {
                                                    Layout.fillWidth: true
                                                    Layout.preferredHeight: root.panel.toggleRowHeight
                                                    label: Yassm.I18n.t("settings.compact")
                                                    fontFamily: Style.font.family
                                                    titleSize: Style.font.body
                                                    foreground: Commons.Color.popups.text
                                                    checked: root.panel.hostWidget ? root.panel.hostWidget.desktopCompact : false

                                                    onClicked: {
                                                        if (root.panel.hostWidget) { root.panel.hostWidget.updateSetting("desktopCompact", !checked); }
                                                    }
                                                }
                                            }
                    }
                }
