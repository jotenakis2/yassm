pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import "lib" as Yassm
import "lib/Graph.js" as Graph

// Line chart of the LOAD Stats section: one smooth coloured stroke per kept
// metric, its own auto-scale, labels on the left, latest minute average on
// the right and the shared time ruler underneath. Strokes are made of plain
// rotated Rectangles: no Canvas/FBO and no QtQuick.Shapes custom node, so the
// Quickshell/Mesa renderer stays stable while the fixed cell grid keeps every
// row aligned between samples.
Item {
    id: root

    property var chart: ({ rows: [], minutes: 5 })
    property string fontFamily: ""
    property string surface: "tooltip"
    property bool accentFigures: true

    readonly property var rows: chart && chart.rows && Array.isArray(chart.rows) ? chart.rows : []
    readonly property int rowCount: rows.length
    readonly property int minutes: {
        const value = chart ? Number(chart.minutes) : 0;

        return value > 0 ? Math.round(value) : 5;
    }

    FontMetrics {
        id: textMetrics

        font.family: root.fontFamily
        font.pixelSize: Style.font.body
    }

    readonly property real tinySize: Math.max(9, Math.round(Style.font.body * 0.78))

    FontMetrics {
        id: tinyMetrics

        font.family: root.fontFamily
        font.pixelSize: root.tinySize
    }

    readonly property real cellWidth: textMetrics.averageCharacterWidth > 0
        ? textMetrics.averageCharacterWidth
        : Style.font.body * 0.62
    readonly property int labelChars: {
        let width = 0;

        for (let i = 0; i < root.rows.length; i++) {
            width = Math.max(width, String(root.rows[i].label || "").length);
        }

        return width;
    }
    readonly property int valueChars: {
        let width = 0;

        for (let i = 0; i < root.rows.length; i++) {
            width = Math.max(width, String(root.rows[i].valueText || "").length);
        }

        // Fixed minimum so a reading crossing 9 -> 10 does not narrow the plot.
        return Math.max(7, width);
    }
    readonly property int rangeChars: {
        let width = 0;

        for (let i = 0; i < root.rows.length; i++) {
            width = Math.max(width, String(root.rows[i].minText || "").length, String(root.rows[i].maxText || "").length);
        }

        // Fixed minimum so 9.0 W -> 10.0 W does not resize the columns.
        return width > 0 ? Math.max(6, width) : 0;
    }
    readonly property real tinyCellWidth: tinyMetrics.averageCharacterWidth > 0
        ? tinyMetrics.averageCharacterWidth
        : root.tinySize * 0.6
    readonly property real columnGap: Math.max(6, Math.round(Style.font.body * 0.7))
    readonly property real labelWidth: Math.ceil(labelChars * cellWidth)
    readonly property real rangeWidth: rangeChars > 0 ? Math.ceil(rangeChars * tinyCellWidth) : 0
    readonly property real labelGap: rangeChars > 0 ? Math.max(4, Math.round(Style.font.body * 0.35)) : 0
    readonly property real valueWidth: Math.ceil(valueChars * cellWidth)
    readonly property real plotLeft: labelWidth + labelGap + rangeWidth + columnGap
    readonly property real rawPlotWidth: Math.max(25, width - plotLeft - valueWidth - columnGap)
    // Five equal grid columns need a width divisible by five: the plot takes
    // the largest such width that fits, so every box and tick is exact.
    readonly property int columnWidth: Math.max(5, Math.floor(rawPlotWidth / 5))
    readonly property real plotWidth: columnWidth * 5
    readonly property real gridBottom: topGap + rowCount * rowHeight
    readonly property real tickHeight: Math.max(4, Math.round(Style.font.body * 0.42))
    // Small column caption above the right-hand readings; the grid starts
    // below it so the first row never shares its line box.
    readonly property real topGap: Math.ceil(tinySize * 1.25) + Math.max(2, Math.round(Style.font.body * 0.25))
    readonly property real rowHeight: Math.max(34, Math.round(Style.font.body * 3.1))
    readonly property real axisHeight: Math.max(18, Math.round(Style.font.body * 1.8))
    readonly property real graphInset: Math.max(5, Math.round(Style.font.body * 0.45))
    readonly property real graphHeight: Math.max(12, rowHeight - graphInset * 2)
    readonly property int segmentCount: Math.max(12, Math.min(80, Math.round(plotWidth / 5)))
    readonly property color gridColor: Yassm.Roles.color("rule", root.surface)
    readonly property color labelColor: Yassm.Roles.color("label", root.surface)
    readonly property color legendColor: Yassm.Roles.color("legend", root.surface)
    readonly property color valueColor: root.accentFigures ? Yassm.Roles.color("value", root.surface) : Yassm.Roles.color("label", root.surface)
    readonly property color unitColor: Yassm.Roles.color("unit", root.surface)
    readonly property color axisColor: Yassm.Roles.color("axis", root.surface)

    implicitWidth: 320
    implicitHeight: topGap + rowCount * rowHeight + axisHeight

    function seriesColor(key) {
        switch (String(key)) {
        case "blue":
            return Yassm.ThemePalette.blue;
        case "green":
            return Yassm.ThemePalette.green;
        case "orange":
            return Yassm.ThemePalette.orange;
        case "red":
            return Yassm.ThemePalette.red;
        case "yellow":
            return Yassm.ThemePalette.yellow;
        case "magenta":
            return Yassm.ThemePalette.magenta;
        case "cyan":
            return Yassm.ThemePalette.cyan;
        default:
            return Yassm.ThemePalette.cyan;
        }
    }

    // Same split the tooltip renderer applies to a reading: the number takes
    // the value role (the accent when figures are tinted), the unit its own
    // muted role. A non-reading placeholder ("--") stays whole.
    function splitValue(text) {
        const source = String(text === undefined || text === null ? "" : text);
        const match = source.match(/^(-?[0-9]+(?:[.,][0-9]+)?)(.*)$/);

        if (match === null) {
            return {
                number: source,
                unit: ""
            };
        }

        const rest = match[2] === undefined ? "" : match[2];

        return {
            number: match[1],
            unit: rest
        };
    }

    function lineSeries(values) {
        return Graph.lineSeries(values || [], root.plotWidth, root.graphHeight, 0.12, root.segmentCount);
    }

    function formatReading(value, row) {
        const number = Number(value);

        if (!Number.isFinite(number)) {
            return "--";
        }

        const decimals = Number.isFinite(Number(row && row.decimals)) ? Math.max(0, Math.round(Number(row.decimals))) : 0;
        const unit = String(row && row.unit !== undefined && row.unit !== null ? row.unit : "");

        if (decimals === 0) {
            return String(Math.round(number)) + unit;
        }

        return number.toFixed(decimals) + unit;
    }

    Text {
        visible: root.rowCount > 0
        anchors.right: parent.right
        y: 0
        text: Yassm.I18n.t("graph.avg_1min")
        color: root.legendColor
        font.family: root.fontFamily
        font.pixelSize: root.tinySize
        renderType: Text.NativeRendering
    }

    // Top border of the grid above the first row: with the vertical minute
    // lines and the per-row baselines it closes the cells like a tiled grid.
    Rectangle {
        visible: root.rowCount > 0
        x: root.plotLeft
        y: root.topGap
        width: root.plotWidth + 1
        height: 1
        color: root.gridColor
    }

    // Vertical minute grid behind every row.
    Repeater {
        model: 6

        Rectangle {
            required property int index

            x: root.plotLeft + index * root.columnWidth
            y: root.topGap
            width: 1
            height: root.rowCount > 0 ? root.rowCount * root.rowHeight + 1 : 0
            color: root.gridColor
        }
    }

    Repeater {
        model: root.rowCount

        Item {
            id: rowItem

            required property int index

            readonly property var rowData: root.rows[index] || ({})
            readonly property color stroke: root.seriesColor(rowData.color)
            readonly property var series: root.lineSeries(rowData.values || [])
            readonly property var segments: series.segments || []
            readonly property var end: series.end || null
            readonly property string minText: series.min === null || series.min === undefined ? "" : root.formatReading(series.min, rowData)
            readonly property string maxText: series.max === null || series.max === undefined ? "" : root.formatReading(series.max, rowData)

            x: 0
            y: root.topGap + index * root.rowHeight
            width: root.width
            height: root.rowHeight

            Rectangle {
                x: root.plotLeft
                y: root.rowHeight
                width: root.plotWidth + 1
                height: 1
                color: root.gridColor
            }

            Repeater {
                model: rowItem.segments.length

                Rectangle {
                    required property int index

                    readonly property var segment: rowItem.segments[index] || ({ x: 0, y: 0, length: 0, angle: 0 })

                    x: root.plotLeft + segment.x
                    y: root.graphInset + segment.y - height / 2
                    width: segment.length + 0.8
                    height: 2
                    radius: 1
                    color: rowItem.stroke
                    rotation: segment.angle
                    transformOrigin: Item.Left
                    antialiasing: true
                }
            }

            Item {
                visible: rowItem.end !== null
                x: root.plotLeft + (rowItem.end === null ? 0 : rowItem.end.x) - 6
                y: root.graphInset + (rowItem.end === null ? 0 : rowItem.end.y) - 6
                width: 12
                height: 12

                Rectangle {
                    anchors.centerIn: parent
                    width: 12
                    height: 12
                    radius: 6
                    color: rowItem.stroke
                    opacity: 0.18
                }

                Rectangle {
                    anchors.centerIn: parent
                    width: 6
                    height: 6
                    radius: 3
                    color: rowItem.stroke
                }
            }

            Text {
                x: 0
                anchors.verticalCenter: parent.verticalCenter
                text: String(rowItem.rowData.label || "")
                color: root.labelColor
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                renderType: Text.NativeRendering
            }

            Text {
                visible: root.rangeChars > 0
                x: root.labelWidth + root.labelGap
                y: 0
                width: root.rangeWidth
                height: root.rowHeight
                horizontalAlignment: Text.AlignRight
                verticalAlignment: Text.AlignTop
                text: rowItem.maxText
                color: root.legendColor
                font.family: root.fontFamily
                font.pixelSize: root.tinySize
                renderType: Text.NativeRendering
            }

            Text {
                visible: root.rangeChars > 0
                x: root.labelWidth + root.labelGap
                y: 0
                width: root.rangeWidth
                height: root.rowHeight
                horizontalAlignment: Text.AlignRight
                verticalAlignment: Text.AlignBottom
                text: rowItem.minText
                color: root.legendColor
                font.family: root.fontFamily
                font.pixelSize: root.tinySize
                renderType: Text.NativeRendering
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0

                readonly property var parts: root.splitValue(rowItem.rowData.valueText || "")

                Text {
                    text: parent.parts.number
                    color: root.valueColor
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    renderType: Text.NativeRendering
                }

                Text {
                    visible: parent.parts.unit !== ""
                    text: parent.parts.unit
                    color: root.unitColor
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    renderType: Text.NativeRendering
                }
            }
        }
    }

    // X axis like the braille graphs: six ticks centered on the grid lines,
    // with only the window start (-Nm) and zero labelled at the ends. Ticks
    // are 1 px rectangles on the same x as the vertical lines: exact pixels.
    Repeater {
        model: 6

        Rectangle {
            required property int index

            x: root.plotLeft + index * root.columnWidth
            y: root.gridBottom + 2
            width: 1
            height: root.tickHeight
            color: root.axisColor
        }
    }

    Text {
        id: leftAxisLabel

        x: Math.round(root.plotLeft - root.cellWidth - implicitWidth)
        y: root.gridBottom + Math.round((root.axisHeight - implicitHeight) / 2)
        text: "-" + String(root.minutes) + "m"
        color: root.axisColor
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        renderType: Text.NativeRendering
    }

    Text {
        id: rightAxisLabel

        x: Math.round(root.plotLeft + root.plotWidth + root.cellWidth)
        y: root.gridBottom + Math.round((root.axisHeight - implicitHeight) / 2)
        text: "0"
        color: root.axisColor
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        renderType: Text.NativeRendering
    }
}
