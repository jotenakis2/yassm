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
    // Opacity of the dimmed runs. The bar popup follows the global theme
    // value; the desktop stacks pass their own setting.
    property real dimOpacity: Yassm.ThemePalette.dimOpacity

    readonly property string boldMark: "\u0003"
    readonly property string dimMark: "\u0004"
    readonly property string dimEndMark: "\u0005"
    readonly property string smallMark: "\u0006"
    readonly property string smallEndMark: "\u0007"
    readonly property string faintMark: "\u0008"
    readonly property string faintEndMark: "\u0009"
    readonly property string hotMark: "\u000E"
    readonly property string hotEndMark: "\u000F"
    readonly property string runMark: "\u000C"
    readonly property string runEndMark: "\u000D"

    // The right-aligned value shares the title row: reserve both, or a short
    // title and a longer value overlap.
    readonly property real titleRowWidth: tooltipTitle.implicitWidth + (tooltipValue.visible ? tooltipValue.implicitWidth + Style.space(8) : 0)
    implicitWidth: Math.max(titleRowWidth, column.implicitWidth)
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
        let hot = false;

        for (let i = 0; i < source.length; i++) {
            const character = source.charAt(i);

            if (character === root.dimMark || character === root.dimEndMark || character === root.smallMark || character === root.smallEndMark || character === root.faintMark || character === root.faintEndMark || character === root.hotMark || character === root.hotEndMark || character === root.runMark || character === root.runEndMark) {
                if (buffer !== "") {
                    runs.push({
                        text: buffer,
                        dim: dim,
                        small: small,
                        faint: faint,
                        hot: hot
                    });
                    buffer = "";
                }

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
                } else if (character === root.faintEndMark) {
                    faint = false;
                } else if (character === root.hotMark) {
                    hot = true;
                } else if (character === root.hotEndMark) {
                    hot = false;
                }

                continue;
            }

            buffer += character;
        }

        if (buffer !== "") {
            runs.push({
                text: buffer,
                dim: dim,
                small: small,
                faint: faint,
                hot: hot
            });
        }

        return runs;
    }

    // A line carries rich runs when it holds one of the run markers.
    function hasRuns(text) {
        const source = String(text || "");

        return source.indexOf(root.dimMark) >= 0 || source.indexOf(root.smallMark) >= 0 || source.indexOf(root.faintMark) >= 0 || source.indexOf(root.hotMark) >= 0 || source.indexOf(root.runMark) >= 0;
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
        color: Commons.Color.tooltip.text
        opacity: 0.9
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
        color: Commons.Color.tooltip.text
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
                readonly property bool split: root.hasRuns(lineText)
                // The runs follow the text through a binding, never through a
                // handler of `lineText`: such a handler runs before `split` is
                // re-evaluated, so reading it there returned false, the run
                // model stayed empty, and the row drew at height 0. A line
                // whose text never changed again never came back, which hid
                // every static rule, scale and section title.
                readonly property var runs: split ? root.splitRuns(lineText) : []
                readonly property color textColor: lineHeading ? Commons.Color.tooltip.text : Commons.Color.muted

                implicitWidth: split ? runRow.implicitWidth : plainLine.implicitWidth
                implicitHeight: split ? runRow.implicitHeight : plainLine.implicitHeight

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
                                runHot: false
                            });
                        }

                        runModel.setProperty(i, "runText", next[i].text);
                        runModel.setProperty(i, "runDim", next[i].dim);
                        runModel.setProperty(i, "runSmall", next[i].small);
                        runModel.setProperty(i, "runFaint", next[i].faint);
                        runModel.setProperty(i, "runHot", next[i].hot);
                    }
                }

                onRunsChanged: syncRuns()
                Component.onCompleted: syncRuns()

                Text {
                    id: plainLine

                    visible: !tooltipLine.split
                    textFormat: Text.PlainText
                    text: tooltipLine.lineText
                    color: tooltipLine.textColor
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    font.weight: tooltipLine.lineHeading || tooltipLine.lineBold ? Font.Bold : Font.Normal
                    renderType: Text.NativeRendering
                }

                Row {
                    id: runRow

                    visible: tooltipLine.split

                    Repeater {
                        model: runModel

                        Text {
                            required property string runText
                            required property bool runDim
                            required property bool runSmall
                            required property bool runFaint
                            required property bool runHot

                            textFormat: Text.PlainText
                            text: runText
                            color: runHot ? Yassm.ThemePalette.red : (runFaint ? Qt.rgba(tooltipLine.textColor.r, tooltipLine.textColor.g, tooltipLine.textColor.b, root.dimOpacity * 0.3) : (runDim ? Qt.rgba(tooltipLine.textColor.r, tooltipLine.textColor.g, tooltipLine.textColor.b, root.dimOpacity) : tooltipLine.textColor))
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
