import QtQuick
import qs.Commons
import qs.Commons as Commons

// The numeric value beside a slider: a plain right-aligned figure until it is
// double-clicked, then an inline number field. Enter (or leaving the field)
// commits, Escape cancels. The slider keeps the wheel and drag behaviour; this
// only covers the value the user reads.
Item {
    id: root

    // The PanelSlider whose liveValue is shown. Optional: a caller without a
    // slider can set `value` instead.
    property var slider: null
    property real value: 0
    // The setting to write on commit, and the widget that owns it.
    property var hostWidget: null
    property string settingKey: ""
    // Text after the figure, e.g. " s" or " px"; empty for a bare number.
    property string unit: ""
    // Displayed instead of 0 when set (a sensor count reads "all").
    property string zeroLabel: ""

    property color foreground: Commons.Color.popups.text
    property string fontFamily: Style.font.family
    property real fontSize: Style.font.body

    signal committed(real value)

    readonly property real minimum: root.slider ? Number(root.slider.minimum) : 0
    readonly property real maximum: root.slider ? Number(root.slider.maximum) : 100
    readonly property bool integer: root.slider ? root.slider.integer === true : true
    readonly property real sliderStep: root.slider ? Number(root.slider.step) : 1
    readonly property real currentValue: root.slider ? Number(root.slider.liveValue) : Number(root.value)
    readonly property string valueText: {
        const rounded = root.integer ? Math.round(root.currentValue) : Number(root.currentValue.toFixed(1));

        if (root.zeroLabel !== "" && rounded === 0) {
            return root.zeroLabel;
        }

        return String(rounded) + root.unit;
    }

    property bool editing: false

    implicitWidth: Style.space(30)
    implicitHeight: Style.space(20)

    Text {
        anchors.fill: parent
        visible: !root.editing
        text: root.valueText
        horizontalAlignment: Text.AlignRight
        verticalAlignment: Text.AlignVCenter
        color: root.foreground
        font.family: root.fontFamily
        font.pixelSize: root.fontSize
    }

    MouseArea {
        anchors.fill: parent
        enabled: !root.editing
        // A double-click opens the field; a single click does nothing, so the
        // row still reads like a value and not like a button.
        cursorShape: Qt.IBeamCursor
        onDoubleClicked: root.beginEdit()
    }

    TextInput {
        id: editor

        anchors.fill: parent
        visible: root.editing
        horizontalAlignment: Text.AlignRight
        verticalAlignment: Text.AlignVCenter
        color: root.foreground
        selectionColor: Style.selectionFillFor(root.foreground, Commons.Color.accent)
        selectedTextColor: root.foreground
        font.family: root.fontFamily
        font.pixelSize: root.fontSize
        clip: true
        selectByMouse: true
        inputMethodHints: Qt.ImhFormattedNumbersOnly
        validator: IntValidator {
            bottom: Math.ceil(root.minimum)
            top: Math.floor(root.maximum)
        }

        onAccepted: root.commit()
        onActiveFocusChanged: {
            if (!activeFocus && root.editing) {
                root.commit();
            }
        }
        Keys.onEscapePressed: function (event) {
            root.editing = false;
            event.accepted = true;
        }
    }

    function beginEdit() {
        if (root.editing) {
            return;
        }

        root.editing = true;
        editor.text = String(root.integer ? Math.round(root.currentValue) : roundToTenth(root.currentValue));
        // The editor becomes visible with `editing`; focus it on the next
        // turn, or forceActiveFocus lands on an item that is not shown yet.
        Qt.callLater(function () {
            editor.forceActiveFocus();
            editor.selectAll();
        });
    }

    function roundToTenth(number) {
        return Math.round(Number(number) * 10) / 10;
    }

    function snapToStep(number) {
        const step = Number(root.sliderStep);

        if (!(step > 0) || Math.abs(step - 1) < 0.0001) {
            return number;
        }

        return root.minimum + Math.round((Number(number) - root.minimum) / step) * step;
    }

    function commit() {
        if (!root.editing) {
            return;
        }

        const text = String(editor.text).trim();
        root.editing = false;

        // An empty field means "no answer", not zero.
        if (text === "") {
            return;
        }

        const parsed = Number(text.replace(",", "."));

        if (!Number.isFinite(parsed)) {
            return;
        }

        let next = Math.max(root.minimum, Math.min(root.maximum, parsed));
        next = root.integer ? Math.round(next) : root.roundToTenth(next);
        // A non-unit step is a real granularity: a typed 63 on the 5 % opacity
        // slider becomes 65, a typed 17 on a 2 px slider becomes 18.
        next = root.snapToStep(next);
        next = Math.max(root.minimum, Math.min(root.maximum, next));

        if (root.integer) {
            next = Math.round(next);
        }

        if (root.slider) {
            root.slider.liveValue = next;
        }

        if (root.hostWidget && root.settingKey !== "") {
            root.hostWidget.updateSetting(root.settingKey, next);
        }

        root.committed(next);
    }
}
