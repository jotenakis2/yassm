pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import qs.Commons as Commons
import "lib" as Yassm

// The title and the styled lines of a tooltip. Both the bar popup and the
// desktop widget render the same content model through this item, so the two
// surfaces cannot drift apart.
Item {
    id: root

    property string title: ""
    // [{ text, heading, bold }], as produced by BarWidget.parseContent().
    property var lines: []
    property string fontFamily: Style.font.family
    // The desktop stacks have a common bubble width: the title stays flush
    // with the bubble's left edge, while the content block stays centred in
    // the extra space. The bar tooltips keep their natural width.
    property bool alignTitleLeft: false
    // The bar value repeated at the right end of the title row, in the
    // desktop stacks only.
    property string titleValue: ""
    // Numbers in the theme accent; the caller turns it off from its settings.
    property bool accentFigures: true
    // Block width of the content, in cells. The padded lines share it, so the
    // bubble can take its final size before the run delegates exist: sizing
    // from the delegates alone opened the popup narrow and clipped the right
    // edge on the first frame.
    property int widthChars: 0

    FontMetrics {
        id: bodyMetrics

        font.family: root.fontFamily
        font.pixelSize: Style.font.body
    }

    readonly property string boldMark: "\u0003"
    readonly property string dimMark: "\u0004"
    readonly property string dimEndMark: "\u0005"
    readonly property string smallMark: "\u0006"
    readonly property string smallEndMark: "\u0007"
    readonly property string faintMark: "\u0008"
    readonly property string faintEndMark: "\u0009"
    readonly property string criticalMark: "\u000B"
    readonly property string criticalEndMark: "\u000C"
    readonly property string rightMark: "\u000E"
    readonly property string valueMark: "\u000F"
    readonly property string valueEndMark: "\u0010"

    // The right-aligned value shares the title row: reserve both, or a short
    // title and a longer value overlap.
    readonly property real titleRowWidth: tooltipTitle.implicitWidth + (tooltipValue.visible ? tooltipValue.implicitWidth + Style.space(8) : 0)
    // The block width wins even before the runs are built; the measured
    // column takes over once the delegates exist, so a hinting difference
    // cannot clip the last glyph.
    readonly property real contentWidth: {
        const cells = Number(root.widthChars);
        const cell = Number(bodyMetrics.averageCharacterWidth);

        return cells > 0 && cell > 0 ? Math.ceil(cells * cell) + 2 : 0;
    }
    implicitWidth: Math.max(titleRowWidth, contentWidth, column.implicitWidth)
    implicitHeight: tooltipTitle.height + column.implicitHeight

    // Split a line on the dim/small markers so the tooltip can draw each run
    // side by side without losing the monospace column layout. Markers nest:
    // a caption can be both dim and small.
    function splitRuns(text) {
        const source = String(text || "");
        const runs = [];
        let buffer = "";
        let dim = false;
        let small = false;
        let faint = false;
        let critical = false;
        let valueText = false;

        // A number becomes its own run so the renderer can tint it: the text
        // is untouched, so the monospace columns never move. A value-marked
        // text (an SSID) stays one run: its digits are not separate readings.
        const emit = function (chunk) {
            if (chunk === "") {
                return;
            }

            if (valueText) {
                runs.push({
                    text: chunk,
                    dim: dim,
                    small: small,
                    faint: faint,
                    critical: critical,
                    value: true
                });
                return;
            }

            const parts = chunk.split(/([0-9]+(?:[.,][0-9]+)?)/);

            for (let i = 0; i < parts.length; i++) {
                if (parts[i] === "") {
                    continue;
                }

                runs.push({
                    text: parts[i],
                    dim: dim,
                    small: small,
                    faint: faint,
                    critical: critical,
                    value: i % 2 === 1
                });
            }
        };

        for (let i = 0; i < source.length; i++) {
            const character = source.charAt(i);

            if (character === root.dimMark || character === root.dimEndMark || character === root.smallMark || character === root.smallEndMark || character === root.faintMark || character === root.faintEndMark || character === root.criticalMark || character === root.criticalEndMark || character === root.valueMark || character === root.valueEndMark) {
                emit(buffer);
                buffer = "";

                if (character === root.dimMark) {
                    dim = true;
                } else if (character === root.dimEndMark) {
                    dim = false;
                } else if (character === root.smallMark) {
                    small = true;
                } else if (character === root.smallEndMark) {
                    small = false;
                } else if (character === root.faintMark) {
                    faint = true;
                } else if (character === root.criticalMark) {
                    critical = true;
                } else if (character === root.criticalEndMark) {
                    critical = false;
                } else if (character === root.valueMark) {
                    valueText = true;
                } else if (character === root.valueEndMark) {
                    valueText = false;
                } else {
                    faint = false;
                }

                continue;
            }

            buffer += character;
        }

        emit(buffer);

        return runs;
    }

    // A line carries rich runs when it holds one of the run markers.
    function hasRuns(text) {
        const source = String(text || "");

        return /[0-9]/.test(source) || source.indexOf(root.dimMark) >= 0 || source.indexOf(root.smallMark) >= 0 || source.indexOf(root.faintMark) >= 0 || source.indexOf(root.criticalMark) >= 0 || source.indexOf(root.valueMark) >= 0;
    }

    // A ListModel keeps the delegates stable: the content changes every tick,
    // and rebuilding the Repeater would make the bubble flicker.
    ListModel {
        id: lineModel
    }

    function sync() {
        const next = root.lines || [];

        while (lineModel.count > next.length) {
            lineModel.remove(lineModel.count - 1);
        }

        for (let i = 0; i < next.length; i++) {
            if (i >= lineModel.count) {
                lineModel.append({
                    lineText: "",
                    lineHeading: false,
                    lineBold: false
                });
            }

            const row = lineModel.get(i);

            // Do not churn the run Repeater when the text is identical: most
            // rows are stable between two samples.
            if (row.lineText !== next[i].text) {
                lineModel.setProperty(i, "lineText", next[i].text);
            }

            if (row.lineHeading !== next[i].heading) {
                lineModel.setProperty(i, "lineHeading", next[i].heading);
            }

            if (row.lineBold !== next[i].bold) {
                lineModel.setProperty(i, "lineBold", next[i].bold);
            }
        }
    }

    onLinesChanged: root.sync()
    Component.onCompleted: root.sync()

    Text {
        id: tooltipValue

        anchors.top: parent.top
        anchors.right: parent.right
        visible: root.alignTitleLeft && root.titleValue !== ""
        textFormat: Text.PlainText
        text: root.titleValue
        color: root.accentFigures ? Yassm.Roles.color("titleValue") : Yassm.Roles.color("title")
        opacity: 1
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        font.weight: Font.Bold
        renderType: Text.NativeRendering
        bottomPadding: Style.space(2)
    }

    Text {
        id: tooltipTitle

        anchors.top: parent.top
        anchors.left: parent.left
        width: root.alignTitleLeft ? root.width : implicitWidth
        textFormat: Text.PlainText
        text: root.title
        color: Yassm.Roles.color("title")
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        font.weight: Font.Bold
        renderType: Text.NativeRendering
        bottomPadding: Style.space(2)
    }

    Column {
        id: column

        x: Math.round((root.width - width) / 2)
        y: tooltipTitle.height
        spacing: 0

        Repeater {
            model: lineModel

            Item {
                id: tooltipLine

                required property string lineText
                required property bool lineHeading
                required property bool lineBold

                // Lines with a dim run are drawn as several Texts in a Row;
                // plain lines stay one Text. The run model is updated in place
                // so a changing percentage does not recreate every Text
                // delegate on each tick.
                // A right-aligned line is placed against the bubble's right
                // edge by the renderer: padding it in characters never lands
                // exactly, since a small run draws narrower cells.
                readonly property bool alignRight: lineText.startsWith(root.rightMark)
                readonly property string body: alignRight ? lineText.slice(1) : lineText
                readonly property bool split: root.hasRuns(body)
                // The runs follow the text through a binding, never through a
                // handler of `lineText`: such a handler runs before `split` is
                // re-evaluated, so reading it there returned false, the run
                // model stayed empty, and the row drew at height 0. A line
                // whose text never changed again never came back, which hid
                // every static rule, scale and section title.
                readonly property var runs: split ? root.splitRuns(body) : []
                readonly property color textColor: lineHeading ? Yassm.Roles.color("heading") : Yassm.Roles.color("label")

                implicitWidth: split ? runRow.implicitWidth : plainLine.implicitWidth
                implicitHeight: split ? runRow.implicitHeight : plainLine.implicitHeight
                width: alignRight ? column.width : implicitWidth

                ListModel {
                    id: runModel
                }

                function syncRuns() {
                    const next = runs;

                    while (runModel.count > next.length) {
                        runModel.remove(runModel.count - 1);
                    }

                    for (let i = 0; i < next.length; i++) {
                        if (i >= runModel.count) {
                            runModel.append({
                                runText: "",
                                runDim: false,
                                runSmall: false,
                                runFaint: false,
                                runCritical: false,
                                runValue: false
                            });
                        }

                        runModel.setProperty(i, "runText", next[i].text);
                        runModel.setProperty(i, "runDim", next[i].dim);
                        runModel.setProperty(i, "runSmall", next[i].small);
                        runModel.setProperty(i, "runFaint", next[i].faint);
                        runModel.setProperty(i, "runValue", next[i].value === true);
                        runModel.setProperty(i, "runCritical", next[i].critical === true);
                    }
                }

                onRunsChanged: syncRuns()
                Component.onCompleted: syncRuns()

                Text {
                    id: plainLine

                    visible: !tooltipLine.split
                    textFormat: Text.PlainText
                    text: tooltipLine.body
                    color: tooltipLine.textColor
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    font.weight: tooltipLine.lineHeading || tooltipLine.lineBold ? Font.Bold : Font.Normal
                    renderType: Text.NativeRendering
                }

                Row {
                    id: runRow

                    visible: tooltipLine.split
                    x: tooltipLine.alignRight ? tooltipLine.width - runRow.implicitWidth : 0

                    Repeater {
                        model: runModel

                        Text {
                            required property string runText
                            required property bool runDim
                            required property bool runSmall
                            required property bool runFaint
                            required property bool runValue
                            required property bool runCritical

                            textFormat: Text.PlainText
                            text: runText
                            // A number keeps the theme accent unless its line
                            // is deliberately receded (dim or faint): the
                            // hierarchy stays the author's, the values stand
                            // out on their own.
                            // The small type wins over dim/faint: it is a type of
                            // its own, with its own tone, whatever line carries it.
                            color: runCritical ? Yassm.Roles.color("critical") : (runSmall ? Yassm.Roles.color("small") : (runFaint ? Yassm.Roles.color("rule") : (runDim ? Yassm.Roles.color("axisY") : (runValue && root.accentFigures ? Yassm.Roles.color("value") : tooltipLine.textColor))))
                            font.family: root.fontFamily
                            font.pixelSize: runSmall ? Style.font.body * 0.78 : Style.font.body
                            font.weight: tooltipLine.lineHeading || tooltipLine.lineBold ? Font.Bold : Font.Normal
                            renderType: Text.NativeRendering
                        }
                    }
                }
            }
        }
    }
}
