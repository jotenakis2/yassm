pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import "lib" as Yassm
import "lib/Graph.js" as Graph

// Line chart of the LOAD Stats section: one smooth coloured stroke per kept
// metric, its own auto-scale, labels on the left, latest minute average on
// the right and the shared time ruler underneath. The geometry is fixed by
// the cell grid, so the chart fills the bubble without jittering between
// samples.
Item {
    id: root

    property var chart: ({ rows: [], minutes: 5 })
    property string fontFamily: ""
    property string surface: "tooltip"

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

        return width;
    }
    readonly property real columnGap: Math.max(6, Math.round(Style.font.body * 0.7))
    readonly property real labelWidth: Math.ceil(labelChars * cellWidth)
    readonly property real valueWidth: Math.ceil(valueChars * cellWidth)
    readonly property real plotLeft: labelWidth + columnGap
    readonly property real plotWidth: Math.max(24, width - plotLeft - valueWidth - columnGap)
    readonly property real rowHeight: Math.max(34, Math.round(Style.font.body * 3.1))
    readonly property real axisHeight: Math.max(18, Math.round(Style.font.body * 1.8))
    readonly property real graphInset: Math.max(5, Math.round(Style.font.body * 0.45))
    readonly property real graphHeight: Math.max(12, rowHeight - graphInset * 2)
    readonly property color gridColor: Yassm.Roles.color("rule", root.surface)
    readonly property color labelColor: Yassm.Roles.color("label", root.surface)
    readonly property color valueColor: Yassm.Roles.color("title", root.surface)
    readonly property color axisColor: Yassm.Roles.color("axis", root.surface)
    readonly property var seriesPalette: [
        Yassm.ThemePalette.cyan,
        Yassm.ThemePalette.magenta,
        Yassm.ThemePalette.orange,
        Yassm.ThemePalette.green,
        Yassm.ThemePalette.blue,
        Yassm.ThemePalette.yellow
    ]

    implicitWidth: 320
    implicitHeight: rowCount * rowHeight + axisHeight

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

    function rgba(color, opacity) {
        const alpha = Math.max(0, Math.min(1, (Number(color.a) || 0) * (opacity === undefined ? 1 : Number(opacity))));

        return "rgba(" + Math.round(Number(color.r) * 255) + ","
            + Math.round(Number(color.g) * 255) + ","
            + Math.round(Number(color.b) * 255) + ","
            + alpha.toFixed(3) + ")";
    }

    onChartChanged: plotCanvas.requestPaint()
    onRowsChanged: plotCanvas.requestPaint()
    onWidthChanged: plotCanvas.requestPaint()
    onHeightChanged: plotCanvas.requestPaint()
    onSeriesPaletteChanged: plotCanvas.requestPaint()
    onGridColorChanged: plotCanvas.requestPaint()
    Component.onCompleted: plotCanvas.requestPaint()

    Canvas {
        id: plotCanvas

        anchors.fill: parent
        antialiasing: true
        renderStrategy: Canvas.Cooperative

        onPaint: {
            const ctx = getContext("2d");

            ctx.clearRect(0, 0, width, height);

            const data = root.rows;

            if (!data || data.length === 0) {
                return;
            }

            const left = root.plotLeft;
            const plotWidth = root.plotWidth;
            const topInset = root.graphInset;
            const graphHeight = root.graphHeight;
            const rowHeight = root.rowHeight;
            const grid = root.rgba(root.gridColor, 1);

            ctx.lineWidth = 1;
            ctx.strokeStyle = grid;

            for (let step = 0; step <= 5; step++) {
                const x = Math.round(left + plotWidth * step / 5) + 0.5;

                ctx.beginPath();
                ctx.moveTo(x, topInset);
                ctx.lineTo(x, (data.length - 1) * rowHeight + topInset + graphHeight);
                ctx.stroke();
            }

            for (let i = 0; i < data.length; i++) {
                const row = data[i];
                const top = i * rowHeight + topInset;

                ctx.strokeStyle = grid;
                ctx.beginPath();
                ctx.moveTo(left, top + graphHeight + 0.5);
                ctx.lineTo(left + plotWidth, top + graphHeight + 0.5);
                ctx.stroke();

                const color = root.seriesColor(row.color);
                const points = Graph.linePoints(row.values || [], plotWidth, graphHeight, 0.12);
                const stroke = function (lineWidth, alpha) {
                    ctx.lineWidth = lineWidth;
                    ctx.strokeStyle = root.rgba(color, alpha);
                    ctx.lineJoin = "round";
                    ctx.lineCap = "round";
                    ctx.beginPath();

                    let started = false;

                    for (let j = 0; j < points.length; j++) {
                        const point = points[j];

                        if (!point) {
                            started = false;
                            continue;
                        }

                        const x = left + point.x;
                        const y = top + point.y;

                        if (!started) {
                            ctx.moveTo(x, y);
                            started = true;
                        } else {
                            ctx.lineTo(x, y);
                        }
                    }

                    ctx.stroke();
                };

                stroke(5, 0.12);
                stroke(2, 1);

                let last = null;

                for (let j = points.length - 1; j >= 0; j--) {
                    if (points[j]) {
                        last = points[j];
                        break;
                    }
                }

                if (last) {
                    const x = left + last.x;
                    const y = top + last.y;

                    ctx.fillStyle = root.rgba(color, 0.18);
                    ctx.beginPath();
                    ctx.arc(x, y, 6, 0, Math.PI * 2);
                    ctx.fill();
                    ctx.fillStyle = root.rgba(color, 1);
                    ctx.beginPath();
                    ctx.arc(x, y, 3, 0, Math.PI * 2);
                    ctx.fill();
                }
            }
        }
    }

    Repeater {
        model: root.rowCount

        Item {
            required property int index

            readonly property var rowData: root.rows[index] || ({})

            x: 0
            y: index * root.rowHeight
            width: root.width
            height: root.rowHeight

            Text {
                x: 0
                anchors.verticalCenter: parent.verticalCenter
                text: String(parent.rowData.label || "")
                color: root.labelColor
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                renderType: Text.NativeRendering
            }

            Text {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: String(parent.rowData.valueText || "")
                color: root.valueColor
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
                font.weight: Font.Bold
                renderType: Text.NativeRendering
            }
        }
    }

    Repeater {
        model: 6

        Text {
            required property int index

            readonly property real position: root.plotLeft + root.plotWidth * index / 5

            x: index === 0 ? root.plotLeft : (index === 5 ? root.plotLeft + root.plotWidth - implicitWidth : position - implicitWidth / 2)
            y: root.rowCount * root.rowHeight + Math.round((root.axisHeight - implicitHeight) / 2)
            text: index === 5 ? "0m" : "-" + String(Math.round((5 - index) * root.minutes / 5)) + "m"
            color: root.axisColor
            font.family: root.fontFamily
            font.pixelSize: Math.max(9, Math.round(Style.font.body * 0.78))
            renderType: Text.NativeRendering
        }
    }
}
