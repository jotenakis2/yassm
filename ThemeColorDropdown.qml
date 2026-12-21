pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Window
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// A themed single-select whose options carry a colour: the trigger and every
// popup row paint the swatch beside the token name, so a theme token is
// chosen by sight, not by remembering its name.
Item {
    id: root

    property var options: []
    property string value: ""
    property color foreground: Commons.Color.popups.text
    property color background: Commons.Color.popups.background
    property color accent: Commons.Color.accent
    property string fontFamily: Style.font.family
    readonly property var popupBorderSpec: Border.localOrSurfaceSpec("popups", "border", Commons.Color.popups.border, Commons.Color.popups.border, Style.normalBorderWidth)
    // The whole token list stays visible: the popup flips above the trigger
    // when it would run off the settings list. The window is full-screen with
    // a transparent margin, so the flip is measured against the scrolling
    // list (the visible card), not the window: a popup below the card would
    // read as detached from the panel even while it is still on screen.
    readonly property real rowHeight: Style.space(28)
    readonly property real rowGap: Style.space(4)
    readonly property real listHeight: root.options.length * root.rowHeight + Math.max(0, root.options.length - 1) * root.rowGap
    readonly property real popupHeight: root.listHeight + Style.space(2)
    readonly property real popupGap: Style.space(2)
    // The popup is placed in window coordinates. Both mapToItem targets
    // returned 0 for a row far down the settings content (the Flickable and
    // the scene root), so the room was measured from the top and a bottom row
    // opened below the screen. Summing the ancestors' y is the layout's own
    // position and stays exact through the scrolling list.
    // Window coordinates of the trigger, measured when the popup opens: the
    // panel can be built hidden, before the trigger sits in a parented
    // layout, so a construction-time parent walk would fail.
    property real triggerTop: 0
    property real triggerLeft: 0
    function measureTrigger() {
        let y = 0;
        let x = 0;
        let item = trigger;

        try {
            while (item) {
                y += Number(item.y) || 0;
                x += Number(item.x) || 0;
                item = item.parent;
            }
        } catch (error) {
            // Keep what was measured up to the ancestor that cannot be read.
        }

        root.triggerTop = y;
        root.triggerLeft = x;
    }
    readonly property real windowHeight: trigger.Window.window ? trigger.Window.window.height : trigger.Window.height
    readonly property real windowWidth: trigger.Window.window ? trigger.Window.window.width : trigger.Window.width
    // Space between the trigger and the edge of the window. The popup is
    // capped to it when the whole list does not fit, and the ListView then
    // scrolls: the last tokens must stay reachable.
    readonly property real spaceBelow: root.windowHeight - (root.triggerTop + trigger.height + root.popupGap)
    readonly property real spaceAbove: root.triggerTop - root.popupGap
    readonly property bool openAbove: !(root.spaceBelow >= root.popupHeight) && (root.spaceAbove >= root.popupHeight || root.spaceAbove > root.spaceBelow)
    readonly property real visibleHeight: {
        const available = root.openAbove ? root.spaceAbove : root.spaceBelow;

        return Math.max(root.rowHeight, Math.min(root.popupHeight, available));
    }
    readonly property real popupX: {
        const width = Math.max(trigger.width, Style.space(190));

        return Math.min(0, root.windowWidth - root.triggerLeft - width);
    }
    readonly property real popupY: {
        const below = trigger.height + root.popupGap;

        return root.openAbove ? -root.visibleHeight - root.popupGap : below;
    }

    signal changed(string value)


    implicitWidth: Style.space(190)
    implicitHeight: Style.space(28)

    function optionValue(option) {
        return (option && typeof option === "object") ? String(option.value) : String(option);
    }

    function optionLabel(option) {
        return (option && typeof option === "object") ? String(option.label) : String(option);
    }

    function optionColor(option) {
        return (option && typeof option === "object" && option.color !== undefined) ? option.color : "transparent";
    }

    function indexOfValue(wanted) {
        for (let i = 0; i < root.options.length; i++) {
            if (root.optionValue(root.options[i]) === wanted) {
                return i;
            }
        }

        return -1;
    }

    function currentOption() {
        const index = root.indexOfValue(root.value);

        return index >= 0 ? root.options[index] : null;
    }

    function currentLabel() {
        const option = root.currentOption();

        return option ? root.optionLabel(option) : String(root.value);
    }

    function openPopup() {
        root.measureTrigger();
        popup.open();
    }

    function select(option) {
        const next = root.optionValue(option);

        // The value is a binding owned by the caller (the role table binds it
        // to the stored token); assigning it here would break that binding and
        // leave the row showing a stale token after a reset or copy.
        root.changed(next);
        popup.close();
    }

    BorderSurface {
        id: trigger

        anchors.fill: parent
        radius: Style.cornerRadius

        readonly property bool focused: trigger.activeFocus
        readonly property bool hot: triggerHover.hovered
        readonly property var controlSpec: Border.controlSpec(trigger.focused ? "focus" : (trigger.hot ? "hover-cursor" : "normal"), root.foreground, root.accent)

        color: Style.controlFill(trigger.focused, trigger.hot, root.foreground, root.accent)
        borderSpec: trigger.controlSpec
        activeFocusOnTab: true

        HoverHandler {
            id: triggerHover
        }

        Keys.onPressed: function (event) {
            if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space || event.key === Qt.Key_Down) {
                popup.opened ? popup.close() : root.openPopup();
                event.accepted = true;
            } else if (event.key === Qt.Key_Escape && popup.opened) {
                popup.close();
                event.accepted = true;
            }
        }

        Rectangle {
            id: triggerSwatch

            anchors.left: parent.left
            anchors.leftMargin: Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(12)
            height: width
            radius: width / 2
            color: root.optionColor(root.currentOption())
            border.width: 1
            border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.35)
        }

        Text {
            anchors.left: triggerSwatch.right
            anchors.leftMargin: Style.space(4)
            anchors.right: chevron.left
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.currentLabel()
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
            elide: Text.ElideRight
        }

        Text {
            id: chevron

            anchors.right: parent.right
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            text: String.fromCodePoint(0xF0140)
            color: Qt.darker(root.foreground, 1.2)
            font.family: root.fontFamily
            font.pixelSize: Style.font.body
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor

            onClicked: {
                trigger.forceActiveFocus();
                popup.opened ? popup.close() : root.openPopup();
            }
        }

        Popup {
            id: popup

            x: root.popupX
            y: root.popupY
            width: Math.max(trigger.width, Style.space(190))
            closePolicy: Popup.CloseOnPressOutsideParent | Popup.CloseOnEscape
            padding: Style.space(1)
            implicitHeight: root.visibleHeight
            focus: true

            background: BorderSurface {
                color: root.background
                borderSpec: root.popupBorderSpec
                radius: Style.cornerRadius
            }

            onOpened: {
                list.currentIndex = Math.max(0, root.indexOfValue(root.value));
                // The selected token can sit beyond a capped popup: bring it
                // into view once the list has its final height.
                Qt.callLater(function () {
                    list.positionViewAtIndex(list.currentIndex, ListView.Contain);
                });
                list.forceActiveFocus();
            }

            contentItem: ListView {
                id: list

                spacing: root.rowGap
                implicitHeight: Math.min(contentHeight, Math.max(root.rowHeight, root.visibleHeight - 2 * Style.space(1)))
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: root.options
                currentIndex: -1

                WheelScroll {
                    flickable: list
                    stepHeight: root.rowHeight
                }

                Keys.onPressed: function (event) {
                    if (event.key === Qt.Key_Escape) {
                        popup.close();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Down || event.text === "j") {
                        list.currentIndex = Math.min(root.options.length - 1, list.currentIndex + 1);
                        list.positionViewAtIndex(list.currentIndex, ListView.Contain);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Up || event.text === "k") {
                        list.currentIndex = Math.max(0, list.currentIndex - 1);
                        list.positionViewAtIndex(list.currentIndex, ListView.Contain);
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (list.currentIndex >= 0 && list.currentIndex < root.options.length) {
                            root.select(root.options[list.currentIndex]);
                        }

                        event.accepted = true;
                    }
                }

                delegate: Rectangle {
                    id: optionRow

                    required property var modelData
                    required property int index

                    width: list.width
                    height: root.rowHeight
                    color: index === list.currentIndex ? Style.hoverFillFor(root.foreground, root.accent) : "transparent"

                    Rectangle {
                        id: optionSwatch

                        anchors.left: parent.left
                        anchors.leftMargin: Style.space(10)
                        anchors.verticalCenter: parent.verticalCenter
                        width: Style.space(12)
                        height: width
                        radius: width / 2
                        color: root.optionColor(optionRow.modelData)
                        border.width: 1
                        border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.35)
                    }

                    Text {
                        anchors.left: optionSwatch.right
                        anchors.leftMargin: Style.space(4)
                        anchors.right: parent.right
                        anchors.rightMargin: Style.space(10)
                        anchors.verticalCenter: parent.verticalCenter
                        textFormat: Text.PlainText
                        text: root.optionLabel(optionRow.modelData)
                        color: optionRow.index === list.currentIndex ? Style.hoverStateColor(root.foreground, root.accent) : root.foreground
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.body
                        elide: Text.ElideRight
                    }

                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor

                        onPositionChanged: function (mouse) {
                            list.currentIndex = optionRow.index;
                            mouse.accepted = true;
                        }

                        onClicked: root.select(optionRow.modelData)
                    }
                }
            }
        }
    }
}
