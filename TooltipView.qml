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

    implicitWidth: Math.max(tooltipTitle.implicitWidth, column.implicitWidth)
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

        for (let i = 0; i < source.length; i++) {
            const character = source.charAt(i);

            if (character === root.dimMark || character === root.dimEndMark || character === root.smallMark || character === root.smallEndMark || character === root.faintMark || character === root.faintEndMark) {
                if (buffer !== "") {
                    runs.push({
                        text: buffer,
                        dim: dim,
                        small: small,
                        faint: faint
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
                } else {
                    faint = false;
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
                faint: faint
            });
        }

        return runs;
    }

    // A line carries rich runs when it holds one of the run markers.
    function hasRuns(text) {
        const source = String(text || "");

        return source.indexOf(root.dimMark) >= 0 || source.indexOf(root.smallMark) >= 0 || source.indexOf(root.faintMark) >= 0;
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

            lineModel.setProperty(i, "lineText", next[i].text);
            lineModel.setProperty(i, "lineHeading", next[i].heading);
            lineModel.setProperty(i, "lineBold", next[i].bold);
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
                // plain lines stay one Text.
                readonly property bool split: root.hasRuns(lineText)
                readonly property color textColor: lineHeading ? Commons.Color.tooltip.text : Commons.Color.muted
                readonly property var runs: split ? root.splitRuns(lineText) : []

                implicitWidth: split ? runRow.implicitWidth : plainLine.implicitWidth
                implicitHeight: split ? runRow.implicitHeight : plainLine.implicitHeight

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
                        model: tooltipLine.runs

                        Text {
                            required property var modelData

                            textFormat: Text.PlainText
                            text: modelData.text
                            color: modelData.faint ? Qt.rgba(tooltipLine.textColor.r, tooltipLine.textColor.g, tooltipLine.textColor.b, root.dimOpacity * 0.3) : (modelData.dim ? Qt.rgba(tooltipLine.textColor.r, tooltipLine.textColor.g, tooltipLine.textColor.b, root.dimOpacity) : tooltipLine.textColor)
                            font.family: root.fontFamily
                            font.pixelSize: modelData.small ? Style.font.body * 0.78 : Style.font.body
                            font.weight: tooltipLine.lineHeading || tooltipLine.lineBold ? Font.Bold : Font.Normal
                            renderType: Text.NativeRendering
                        }
                    }
                }
            }
        }
    }
}
