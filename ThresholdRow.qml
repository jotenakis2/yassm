pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "lib" as Yassm

// One threshold family: title on the left, three number fields on the right.
// The coloured dots are drawn once above the whole section.
RowLayout {
    id: root

    property var hostWidget: null
    property var scrollPanel: null
    property string title: ""
    property string tooltip: ""
    property string prefix: ""
    property string keyGreen: root.prefix + "Green"
    property string keyOrange: root.prefix + "Orange"
    property string keyRed: root.prefix + "Red"
    property string propertyGreen: root.prefix + "Green"
    property string propertyOrange: root.prefix + "Orange"
    property string propertyRed: root.prefix + "Red"
    property int defaultGreen: 10
    property int defaultOrange: 50
    property int defaultRed: 75
    property int fromGreen: 0
    property int toGreen: 100
    property int fromOrange: 0
    property int toOrange: 100
    property int fromRed: 0
    property int toRed: 100
    property int stepSize: 1
    property bool inverted: false

    readonly property int greenValue: root.hostWidget ? root.hostWidget[root.propertyGreen] : root.defaultGreen
    readonly property int orangeValue: root.hostWidget ? root.hostWidget[root.propertyOrange] : root.defaultOrange
    readonly property int redValue: root.hostWidget ? root.hostWidget[root.propertyRed] : root.defaultRed
    readonly property bool greenEnabled: root.hostWidget ? root.hostWidget.thresholdGreenEnabled : false
    readonly property bool orangeEnabled: root.hostWidget ? root.hostWidget.thresholdOrangeEnabled : true
    readonly property bool redEnabled: root.hostWidget ? root.hostWidget.thresholdRedEnabled : true

    function bindField(field, propertyName, fallback) {
        field.value = Qt.binding(function () {
            return root.hostWidget ? root.hostWidget[propertyName] : fallback;
        });
    }

    function fieldNumber(field) {
        const text = String(field && field.contentItem ? field.contentItem.text : "").trim();

        if (text === "") {
            return null;
        }

        const parsed = Number(text.replace(",", "."));

        return Number.isFinite(parsed) ? parsed : null;
    }

    function applyGreen(value) {
        if (!root.hostWidget) {
            return;
        }

        const next = root.inverted ? Math.max(root.fromGreen, Math.min(root.toGreen, Math.round(value)), root.orangeValue + 1) : Math.max(root.fromGreen, Math.min(root.toGreen, Math.round(value), root.orangeValue - 1));

        root.hostWidget.updateSetting(root.keyGreen, next);
        root.bindField(greenField.field, root.propertyGreen, root.defaultGreen);
    }

    function applyOrange(value) {
        if (!root.hostWidget) {
            return;
        }

        const low = root.inverted ? root.redValue + 1 : root.greenValue + 1;
        const high = root.inverted ? root.greenValue - 1 : root.redValue - 1;
        const next = Math.max(root.fromOrange, low, Math.min(root.toOrange, high, Math.round(value)));

        root.hostWidget.updateSetting(root.keyOrange, next);
        root.bindField(orangeField.field, root.propertyOrange, root.defaultOrange);
    }

    function applyRed(value) {
        if (!root.hostWidget) {
            return;
        }

        const next = root.inverted ? Math.max(root.fromRed, Math.min(root.toRed, root.orangeValue - 1, Math.round(value))) : Math.max(root.fromRed, root.orangeValue + 1, Math.min(root.toRed, Math.round(value)));

        root.hostWidget.updateSetting(root.keyRed, next);
        root.bindField(redField.field, root.propertyRed, root.defaultRed);
    }

    function commitThreshold(color) {
        const field = color === "green" ? greenField.field : (color === "orange" ? orangeField.field : redField.field);
        const propertyName = color === "green" ? root.propertyGreen : (color === "orange" ? root.propertyOrange : root.propertyRed);
        const fallback = color === "green" ? root.defaultGreen : (color === "orange" ? root.defaultOrange : root.defaultRed);
        const number = root.fieldNumber(field);

        if (number === null) {
            root.bindField(field, propertyName, fallback);
            return;
        }

        if (color === "green") {
            root.applyGreen(number);
        } else if (color === "orange") {
            root.applyOrange(number);
        } else {
            root.applyRed(number);
        }
    }

    Layout.fillWidth: true
    Layout.preferredHeight: Style.space(34)
    Layout.rightMargin: Style.space(4)
    spacing: Style.space(10)

    // The panel scrolls instead of letting the wheel change a value.
    WheelHandler {
        acceptedDevices: PointerDevice.Mouse

        onWheel: function (event) {
            if (root.scrollPanel) {
                root.scrollPanel(event.angleDelta.y);
            }

            event.accepted = true;
        }
    }

    Label {
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignVCenter
        text: Yassm.I18n.t("settings.thresholds") + " · " + root.title
        elide: Text.ElideRight
        palette.windowText: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body

        HoverHandler {
            id: titleHover
        }

        YassmToolTip {
            visible: titleHover.hovered && root.tooltip !== ""
            text: root.tooltip
        }
    }

    NumberField {
        id: greenField

        Layout.preferredWidth: Style.space(72)
        Layout.preferredHeight: Style.spacing.controlHeight
        Layout.alignment: Qt.AlignVCenter
        label: ""
        from: root.fromGreen
        to: root.toGreen
        stepSize: root.stepSize
        value: root.greenValue
        fieldWidth: Style.space(72)

        // Threshold values are read as raw numbers: the locale group
        // separator (a narrow no-break space in French) breaks the baseline.
        Component.onCompleted: field.locale = Qt.locale("C")
        enabled: root.greenEnabled
        opacity: root.greenEnabled ? 1 : 0.4
        foreground: Commons.Color.popups.text
        fontFamily: Style.font.family

        onModified: function (value) {
            root.applyGreen(value);
        }
    }

    Connections {
        target: greenField.field.contentItem

        function onAccepted() {
            root.commitThreshold("green");
            greenField.field.focus = false;
            greenField.field.contentItem.focus = false;
        }

        function onEditingFinished() {
            root.commitThreshold("green");
        }
    }

    NumberField {
        id: orangeField

        Layout.preferredWidth: Style.space(72)
        Layout.preferredHeight: Style.spacing.controlHeight
        Layout.alignment: Qt.AlignVCenter
        label: ""
        from: root.fromOrange
        to: root.toOrange
        stepSize: root.stepSize
        value: root.orangeValue
        fieldWidth: Style.space(72)

        Component.onCompleted: field.locale = Qt.locale("C")
        enabled: root.orangeEnabled
        opacity: root.orangeEnabled ? 1 : 0.4
        foreground: Commons.Color.popups.text
        fontFamily: Style.font.family

        onModified: function (value) {
            root.applyOrange(value);
        }
    }

    Connections {
        target: orangeField.field.contentItem

        function onAccepted() {
            root.commitThreshold("orange");
            orangeField.field.focus = false;
            orangeField.field.contentItem.focus = false;
        }

        function onEditingFinished() {
            root.commitThreshold("orange");
        }
    }

    NumberField {
        id: redField

        Layout.preferredWidth: Style.space(72)
        Layout.preferredHeight: Style.spacing.controlHeight
        Layout.alignment: Qt.AlignVCenter
        label: ""
        from: root.fromRed
        to: root.toRed
        stepSize: root.stepSize
        value: root.redValue
        fieldWidth: Style.space(72)

        Component.onCompleted: field.locale = Qt.locale("C")
        enabled: root.redEnabled
        opacity: root.redEnabled ? 1 : 0.4
        foreground: Commons.Color.popups.text
        fontFamily: Style.font.family

        onModified: function (value) {
            root.applyRed(value);
        }
    }

    Connections {
        target: redField.field.contentItem

        function onAccepted() {
            root.commitThreshold("red");
            redField.field.focus = false;
            redField.field.contentItem.focus = false;
        }

        function onEditingFinished() {
            root.commitThreshold("red");
        }
    }
}
