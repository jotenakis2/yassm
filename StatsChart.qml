pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs.Commons
import "lib" as Yassm
import "lib/Graph.js" as Graph

// Line chart of the LOAD Stats section: one smooth coloured stroke per kept
// metric, its own auto-scale, labels on the left, latest minute average on
// the right and the shared time ruler underneath. Drawn with plain items and
// QtQuick.Shapes (no Canvas/FBO), keeping the shell renderer happy while the
// fixed cell geometry keeps every row aligned between samples.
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

    function linePath(values) {
        const points = Graph.linePoints(values || [], root.plotWidth, root.graphHeight, 0.12);
        const path = [];

        for (let i = 0; i < points.length; i++) {
            if (points[i]) {
                path.push(Qt.point(points[i].x, points[i].y));
            }
        }

        return path;
    }

    function endPoint(values) {
        const points = Graph.linePoints(values || [], root.plotWidth, root.graphHeight, 0.12);

        for (let i = points.length - 1; i >= 0; i--) {
            if (points[i]) {
                return Qt.point(points[i].x, points[i].y);
            }
        }

        return null;
    }

    // Vertical minute grid behind every row.
    Repeater {
        model: 6

        Rectangle {
            required property int index

            x: Math.round(root.plotLeft + root.plotWidth * index / 5)
            y: root.graphInset
            width: 1
            height: root.rowCount > 0 ? (root.rowCount - 1) * root.rowHeight + root.graphHeight : 0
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
            readonly property var points: root.linePath(rowData.values || [])
            readonly property var end: root.endPoint(rowData.values || [])

            x: 0
            y: index * root.rowHeight
            width: root.width
            height: root.rowHeight

            Rectangle {
                x: root.plotLeft
                y: root.graphInset + root.graphHeight
                width: root.plotWidth
                height: 1
                color: root.gridColor
            }

            Shape {
                x: root.plotLeft
                y: root.graphInset
                width: root.plotWidth
                height: root.graphHeight
                opacity: 0.12

                ShapePath {
                    strokeColor: rowItem.stroke
                    strokeWidth: 5
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin

                    PathPolyline {
                        path: rowItem.points
                    }
                }
            }

            Shape {
                x: root.plotLeft
                y: root.graphInset
                width: root.plotWidth
                height: root.graphHeight

                ShapePath {
                    strokeColor: rowItem.stroke
                    strokeWidth: 2
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin

                    PathPolyline {
                        path: rowItem.points
                    }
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
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: String(rowItem.rowData.valueText || "")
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
