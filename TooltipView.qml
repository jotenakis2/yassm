pragma ComponentBehavior: Bound

import QtQuick
import qs.Commons
import "lib" as Yassm

// The title and the styled lines of a tooltip. Both the bar popup and the
// desktop widget render the same content model through this item, so the two
// surfaces cannot drift apart.
Item {
    id: root

    property string title: ""
    // The module glyph drawn before the title, empty for none. It shares the
    // title's font and colour, like the desktop bubble's logo.
    property string titleIcon: ""
    // [{ text, heading, bold }], as produced by BarWidget.parseContent().
    property var lines: []
    // Structured chart objects indexed like `lines`, passed directly from the
    // content builder (no JSON round-trip).
    property var chartObjects: []
    readonly property var emptyChart: ({ rows: [], minutes: 5 })
    property string fontFamily: Style.font.family
    // The desktop stacks have a common bubble width: the title stays flush
    // with the bubble's left edge, while the content block stays centred in
    // the extra space. The bar tooltips keep their natural width.
    property bool alignTitleLeft: false
    // The bar value repeated at the right end of the title row, in the
    // desktop stacks only.
    property string titleValue: ""
    // Room kept at the right of the title value for the bar tooltip's pin.
    property real titleValueMargin: 0
    // Numbers in the theme accent; the caller turns it off from its settings.
    property bool accentFigures: true
    // Which role table this view draws with: "tooltip" (the bar popup) or
    // "desktop" (a desktop bubble). The bar widget itself uses the default
    // "bar" table.
    property string surface: "tooltip"
    // Block width of the content, in cells. The padded lines share it, so the
    // bubble can take its final size before the run delegates exist: sizing
    // from the delegates alone opened the popup narrow and clipped the right
    // edge on the first frame.
    property int widthChars: 0
    // Clicking a PID run opens the PID dialog; only a frozen pinned bubble
    // turns this on.
    property bool pidClickEnabled: false
    signal pidClicked(string pid)
    // Clicking a mountpoint in a frozen DISK tooltip opens the file manager.
    property bool mountClickEnabled: false
    signal mountClicked(string mount)
    // Clicking a WAN address in a frozen NET tooltip opens its whois page.
    property bool linkClickEnabled: false
    signal linkClicked(string link)

    FontMetrics {
        id: bodyMetrics

        font.family: root.fontFamily
        font.pixelSize: Style.font.body
    }

    FontMetrics {
        id: smallMetrics

        font.family: root.fontFamily
        font.pixelSize: Style.font.body * 0.78
    }

    // Runs in the row are top-aligned, so a small run's baseline sits higher
    // than the body text around it. Drop it by the ascent difference to put
    // both on one baseline (the PID column, the SSID and the dates).
    readonly property real smallBaselineOffset: bodyMetrics.ascent - smallMetrics.ascent

    // The plot rows are one text line each. A normal line box keeps the font's
    // leading and the descender space empty, so consecutive braille rows leave
    // a light stripe between them and the graph reads as scattered sparkles.
    // A row only needs the braille cell's ink height: one ink height apart,
    // the rows touch without overlapping.
    readonly property real brailleInkHeight: Math.ceil(Number(bodyMetrics.tightBoundingRect("⣿").height) || Style.font.body * 0.8)
    readonly property real plotRowHeight: root.brailleInkHeight
    // The time ruler that becomes the zero axis of a mirrored NET plot: the
    // axis is the ruler's top edge, not its line box. Give the row no height
    // and draw the labels/ticks below that edge, so the upload half above and
    // the download half below both start on the axis and the labels sit in
    // the download half like a chart's x-axis labels.
    readonly property real rulerRowHeight: 1
    readonly property real rulerInkOffset: 0

    // The braille ink does not start at the top of the text line: the baseline
    // sits at the font ascent and the tight rectangle says how far above it the
    // dots reach. Shift the row by that offset so the ink fills its ink-height
    // box exactly: the rows touch, and the last one stops on the axis instead
    // of spilling over it.
    readonly property real plotInkOffset: -(Number(bodyMetrics.ascent) + Number(bodyMetrics.tightBoundingRect("⣿").top))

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
    readonly property string headerMark: "\u0011"
    readonly property string headerEndMark: "\u0012"
    readonly property string normalMark: "\u0013"
    readonly property string normalEndMark: "\u0014"
    readonly property string labelMark: "\u0017"
    readonly property string labelEndMark: "\u0018"
    // A pending package name: one run, its own theme role.
    readonly property string packageMark: "\u0019"
    readonly property string packageEndMark: "\u001A"
    readonly property string axisMark: "\u0015"
    readonly property string axisEndMark: "\u0016"
    readonly property string coreValueMark: "\u001C"
    readonly property string coreValueEndMark: "\u001D"
    readonly property string coreBarMark: "\u001E"
    readonly property string coreBarEndMark: "\u001F"
    readonly property string pidMark: "\uE000"
    readonly property string pidEndMark: "\uE001"
    // Hidden action key carried inside an App-mode PID cell.
    readonly property string pidActionMark: "\uE006"
    readonly property string pidActionEndMark: "\uE007"
    readonly property string linkMark: "\uE008"
    readonly property string linkEndMark: "\uE009"
    readonly property string mountMark: "\uE002"
    readonly property string mountEndMark: "\uE003"
    readonly property string legendMark: "\uE004"
    readonly property string legendEndMark: "\uE005"

    readonly property string titleText: {
        const text = String(root.title);

        if (root.titleIcon === "") {
            return text;
        }

        return text !== "" ? root.titleIcon + " " + text : root.titleIcon;
    }
    // The right-aligned value shares the title row: reserve both, or a short
    // title and a longer value overlap.
    readonly property real titleRowWidth: tooltipTitle.implicitWidth + (tooltipValue.visible ? tooltipValue.implicitWidth + Style.space(8) + root.titleValueMargin : 0)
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

    // Split a line on the type markers so the tooltip can draw each run side
    // by side without losing the monospace column layout. Markers nest: the
    // scale of a graph can sit inside a dim caption, a peak inside that.
    function splitRuns(text) {
        const source = String(text || "");
        const runs = [];
        // Units are the one type the content does not mark: after a number,
        // a closed list of unit words is typed as `unit`.
        const unitPattern = /^([\s\u00A0]*(?:TiB\/s|TiB|GiB\/s|MiB\/s|KiB\/s|B\/s|TB\/s|GB\/s|MB\/s|KB\/s|T\/s|G\/s|M\/s|K\/s|GiB|MiB|KiB|TB|GB|MB|KB|°C|GHz|MHz|kHz|Hz|rpm|mAh|Wh|kW|dBm|min|days?|ms|h|m|s|x|W|V|A|B|%))(?=$|[\s)\/,;])/;
        const state = {
            dim: false,
            small: false,
            faint: false,
            critical: false,
            header: false,
            normal: false,
            labelText: false,
            axis: false,
            coreValue: false,
            coreBar: false,
            valueText: false,
            packageText: false,
            pid: false,
            pidAction: false,
            link: false,
            mount: false,
            legend: false
        };
        let buffer = "";
        let pidAction = "";
        let actionBuffer = "";

        const push = function (chunk, isValue, isUnit) {
            runs.push({
                text: chunk,
                dim: state.dim,
                small: state.small,
                faint: state.faint,
                critical: state.critical,
                header: state.header,
                normal: state.normal,
                label: state.labelText,
                axis: state.axis,
                coreValue: state.coreValue,
                coreBar: state.coreBar,
                package: state.packageText,
                pid: state.pid,
                action: (state.pid || state.link) ? pidAction : "",
                link: state.link,
                mount: state.mount,
                legend: state.legend,
                value: isValue === true,
                unit: isUnit === true
            });
        };

        // A number becomes its own run so the renderer can tint it: the text
        // is untouched, so the monospace columns never move. A value-marked
        // text (an SSID) stays one run: its digits are not separate readings.
        const emit = function (chunk) {
            if (chunk === "") {
                return;
            }

            // A PID cell stays one run (padding included) so the whole column
            // is a comfortable click target when the tooltip is frozen.
            if (state.pid) {
                push(chunk, true, false);
                return;
            }

            // A linked value (the WAN address) stays one run too: its digits
            // must not be split into separate value runs or lose the action.
            if (state.link) {
                push(chunk, true, false);
                return;
            }

            // A mountpoint stays one label run, clickable when frozen.
            if (state.mount) {
                push(chunk, false, false);
                return;
            }

            if (state.valueText) {
                push(chunk, true, false);
                return;
            }

            // The axis is one string: its numbers are part of the scale, not
            // readings to tint, so it is never split into value and unit runs.
            if (state.axis) {
                push(chunk, false, false);
                return;
            }

            // The graph legend (scale and peak captions) is one run too.
            if (state.legend) {
                push(chunk, false, false);
                return;
            }

            // A label run (10s, 60s, 300s) keeps its digits in the label
            // colour instead of splitting them into value and unit runs.
            if (state.labelText) {
                push(chunk, false, false);
                return;
            }

            // A package name is one run too: "python3.12" is a name, not a
            // number followed by a version.
            if (state.packageText) {
                push(chunk, false, false);
                return;
            }

            const parts = chunk.split(/([0-9]+(?:[.,][0-9]+)?)/);
            let afterNumber = false;

            for (let i = 0; i < parts.length; i++) {
                if (parts[i] === "") {
                    continue;
                }

                const isNumber = i % 2 === 1;

                if (!isNumber && afterNumber) {
                    const unit = parts[i].match(unitPattern);

                    if (unit !== null) {
                        push(unit[0], false, true);

                        const rest = parts[i].slice(unit[0].length);

                        if (rest !== "") {
                            push(rest, false, false);
                        }

                        afterNumber = false;
                        continue;
                    }
                }

                push(parts[i], isNumber, false);
                afterNumber = isNumber;
            }
        };

        const toggle = {};
        toggle[root.dimMark] = ["dim", true];
        toggle[root.dimEndMark] = ["dim", false];
        toggle[root.smallMark] = ["small", true];
        toggle[root.smallEndMark] = ["small", false];
        toggle[root.faintMark] = ["faint", true];
        toggle[root.faintEndMark] = ["faint", false];
        toggle[root.criticalMark] = ["critical", true];
        toggle[root.criticalEndMark] = ["critical", false];
        toggle[root.headerMark] = ["header", true];
        toggle[root.headerEndMark] = ["header", false];
        toggle[root.normalMark] = ["normal", true];
        toggle[root.normalEndMark] = ["normal", false];
        toggle[root.labelMark] = ["labelText", true];
        toggle[root.labelEndMark] = ["labelText", false];
        toggle[root.packageMark] = ["packageText", true];
        toggle[root.packageEndMark] = ["packageText", false];
        toggle[root.pidMark] = ["pid", true];
        toggle[root.pidEndMark] = ["pid", false];
        toggle[root.linkMark] = ["link", true];
        toggle[root.linkEndMark] = ["link", false];
        toggle[root.mountMark] = ["mount", true];
        toggle[root.mountEndMark] = ["mount", false];
        toggle[root.axisMark] = ["axis", true];
        toggle[root.axisEndMark] = ["axis", false];
        toggle[root.legendMark] = ["legend", true];
        toggle[root.legendEndMark] = ["legend", false];
        toggle[root.coreValueMark] = ["coreValue", true];
        toggle[root.coreValueEndMark] = ["coreValue", false];
        toggle[root.coreBarMark] = ["coreBar", true];
        toggle[root.coreBarEndMark] = ["coreBar", false];
        toggle[root.valueMark] = ["valueText", true];
        toggle[root.valueEndMark] = ["valueText", false];

        for (let i = 0; i < source.length; i++) {
            const character = source.charAt(i);

            if (character === root.pidActionMark) {
                emit(buffer);
                buffer = "";
                state.pidAction = true;
                actionBuffer = "";
                continue;
            }

            if (character === root.pidActionEndMark) {
                state.pidAction = false;
                pidAction = actionBuffer;
                actionBuffer = "";
                continue;
            }

            if (state.pidAction) {
                actionBuffer += character;
                continue;
            }

            const entry = toggle[character];

            if (entry !== undefined) {
                emit(buffer);
                buffer = "";
                state[entry[0]] = entry[1];

                if (character === root.pidEndMark || character === root.linkEndMark) {
                    pidAction = "";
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

        if (/[0-9]/.test(source)) {
            return true;
        }

        const markers = [root.dimMark, root.smallMark, root.faintMark, root.criticalMark, root.valueMark, root.headerMark, root.normalMark, root.labelMark, root.packageMark, root.axisMark, root.legendMark, root.coreValueMark, root.coreBarMark, root.pidMark, root.pidActionMark, root.linkMark, root.mountMark];

        for (let i = 0; i < markers.length; i++) {
            if (source.indexOf(markers[i]) >= 0) {
                return true;
            }
        }

        return false;
    }

    // A ListModel keeps the delegates stable: the content changes every tick,
    // and rebuilding the Repeater would make the bubble flicker.
    ListModel {
        id: lineModel
    }

    function sync() {
        const next = root.lines || [];
        const charts = [];

        while (lineModel.count > next.length) {
            lineModel.remove(lineModel.count - 1);
        }

        for (let i = 0; i < next.length; i++) {
            charts.push(next[i].chartData || null);
        }

        root.chartObjects = charts;

        for (let i = 0; i < next.length; i++) {
            if (i >= lineModel.count) {
                lineModel.append({
                    lineText: "",
                    lineHeading: false,
                    lineBold: false,
                    lineItalic: false,
                    linePlot: false,
                    lineRuler: false,
                    lineChart: ""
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

            if (row.lineItalic !== (next[i].italic === true)) {
                lineModel.setProperty(i, "lineItalic", next[i].italic === true);
            }

            if (row.linePlot !== (next[i].plot === true)) {
                lineModel.setProperty(i, "linePlot", next[i].plot === true);
            }

            if (row.lineRuler !== (next[i].ruler === true)) {
                lineModel.setProperty(i, "lineRuler", next[i].ruler === true);
            }

            if (row.lineChart !== (next[i].chart || "")) {
                lineModel.setProperty(i, "lineChart", next[i].chart || "");
            }
        }
    }

    onLinesChanged: root.sync()
    Component.onCompleted: root.sync()

    Text {
        id: tooltipValue

        anchors.top: parent.top
        anchors.right: parent.right
        anchors.rightMargin: root.titleValueMargin
        visible: root.alignTitleLeft && root.titleValue !== ""
        textFormat: Text.PlainText
        text: root.titleValue
        color: root.accentFigures ? Yassm.Roles.color("titleValue", root.surface) : Yassm.Roles.color("title", root.surface)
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
        text: root.titleText
        color: Yassm.Roles.color("title", root.surface)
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

                required property int index
                required property string lineText
                required property bool lineHeading
                required property bool lineBold
                required property bool lineItalic
                required property bool linePlot
                required property bool lineRuler
                required property string lineChart
                readonly property bool isChart: lineChart !== ""
                readonly property var chartData: isChart ? (root.chartObjects[tooltipLine.index] || root.emptyChart) : root.emptyChart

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
                readonly property color textColor: lineHeading ? Yassm.Roles.color("heading", root.surface) : (linePlot ? Yassm.Roles.color("braille", root.surface) : Yassm.Roles.color("label", root.surface))

                implicitWidth: isChart ? Math.max(1, root.contentWidth > 0 ? root.contentWidth : 320) : (split ? runRow.implicitWidth : plainLine.implicitWidth)
                // A plot row advances by the glyphs' ink height only: the
                // empty leading of the line box is not drawn, so the graph's
                // rows meet. Other rows keep their full line box.
                implicitHeight: isChart ? chartItem.implicitHeight : (lineRuler ? root.rulerRowHeight : (linePlot ? root.plotRowHeight : (split ? runRow.implicitHeight : plainLine.implicitHeight)))
                // Never size the line from the Column: a right-aligned line
                // that feeds column.width back into its own width makes the
                // Column grow-only, so its footer keeps the width of the
                // previous tooltip while the padded rows shrink.
                // A Column drops an item whose width is zero: an empty section
                // gap would sit at the top and stay out of the height, so the
                // Compact switch changed nothing. One pixel keeps the row.
                width: Math.max(1, implicitWidth)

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
                                runValue: false,
                                runHeader: false,
                                runNormal: false,
                                runAxis: false,
                                runCoreValue: false,
                                runCoreBar: false,
                                runUnit: false,
                                runPackage: false,
                                runPid: false,
                                runAction: "",
                                runLink: false,
                                runMount: false,
                                runLegend: false
                            });
                        }

                        const current = runModel.get(i);
                        const values = {
                            runText: next[i].text,
                            runDim: next[i].dim === true,
                            runSmall: next[i].small === true,
                            runFaint: next[i].faint === true,
                            runValue: next[i].value === true,
                            runCritical: next[i].critical === true,
                            runHeader: next[i].header === true,
                            runNormal: next[i].normal === true,
                            runAxis: next[i].axis === true,
                            runCoreValue: next[i].coreValue === true,
                            runCoreBar: next[i].coreBar === true,
                            runUnit: next[i].unit === true,
                            runPackage: next[i].package === true,
                            runPid: next[i].pid === true,
                            runAction: next[i].action || "",
                            runLink: next[i].link === true,
                            runMount: next[i].mount === true,
                            runLegend: next[i].legend === true
                        };

                        for (const key in values) {
                            if (current[key] !== values[key]) {
                                runModel.setProperty(i, key, values[key]);
                            }
                        }
                    }
                }

                onRunsChanged: syncRuns()
                Component.onCompleted: syncRuns()

                // Instantiate the chart only for structured chart rows: the
                // Repeater also renders every plain text, rule and plot row.
                Loader {
                    id: chartItem

                    active: tooltipLine.isChart
                    width: tooltipLine.width
                    height: item ? item.implicitHeight : 0
                    sourceComponent: statsChartComponent

                    Component {
                        id: statsChartComponent

                        StatsChart {
                            width: tooltipLine.width
                            height: implicitHeight
                            chart: tooltipLine.chartData
                            fontFamily: root.fontFamily
                            surface: root.surface
                            accentFigures: root.accentFigures
                        }
                    }
                }

                Text {
                    id: plainLine

                    visible: !tooltipLine.isChart && !tooltipLine.split
                    y: tooltipLine.lineRuler ? root.rulerInkOffset : (tooltipLine.linePlot ? root.plotInkOffset : 0)
                    textFormat: Text.PlainText
                    text: tooltipLine.body
                    color: tooltipLine.textColor
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    font.weight: (tooltipLine.lineHeading || tooltipLine.lineBold) && !tooltipLine.linePlot ? Font.Bold : Font.Normal
                    font.italic: tooltipLine.lineItalic
                    renderType: Text.NativeRendering
                }

                Row {
                    id: runRow

                    visible: !tooltipLine.isChart && tooltipLine.split
                    x: tooltipLine.alignRight ? column.width - runRow.implicitWidth : 0
                    y: tooltipLine.lineRuler ? root.rulerInkOffset : (tooltipLine.linePlot ? root.plotInkOffset : 0)

                    Repeater {
                        model: runModel

                        Text {
                            required property string runText
                            required property bool runDim
                            required property bool runSmall
                            required property bool runFaint
                            required property bool runValue
                            required property bool runCritical
                            required property bool runHeader
                            required property bool runNormal
                            required property bool runAxis
                            required property bool runCoreValue
                            required property bool runCoreBar
                            required property bool runUnit
                            required property bool runPackage
                            required property bool runPid
                            required property string runAction
                            required property bool runLink
                            required property bool runMount
                            required property bool runLegend

                            textFormat: Text.PlainText
                            text: runText
                            // A PID cell is drawn in whole body-size cells even
                            // when it carries the small flag, so the PID column
                            // stays on the integer grid; only true small runs
                            // use the smaller size and baseline.
                            y: runSmall && !runPid ? root.smallBaselineOffset : 0
                            // Each run carries its own type; the most specific
                            // one wins (an alert over a number, a core bar over
                            // a value). The axis is one run by construction.
                            color: runCritical ? Yassm.Roles.color("critical", root.surface)
                                : runHeader ? Yassm.Roles.color("header", root.surface)
                                : runSmall ? Yassm.Roles.color("small", root.surface)
                                : runPid ? Yassm.Roles.color("small", root.surface)
                                : runLegend ? Yassm.Roles.color("legend", root.surface)
                                : runAxis ? Yassm.Roles.color("axis", root.surface)
                                : runCoreBar ? Yassm.Roles.color("coreBar", root.surface)
                                : runCoreValue ? Yassm.Roles.color("coreValue", root.surface)
                                : runPackage ? Yassm.Roles.color("package", root.surface)
                                : runUnit ? Yassm.Roles.color("unit", root.surface)
                                : runFaint ? Yassm.Roles.color("rule", root.surface)
                                // A dim run is the second braille series or a
                                // cool sensor row: the type's colour, thinned.
                                : runDim ? Yassm.Roles.color(tooltipLine.linePlot ? "braille" : "label", root.surface, 0.45)
                                : (runValue && root.accentFigures ? Yassm.Roles.color("value", root.surface) : tooltipLine.textColor)
                            font.family: root.fontFamily
                            font.pixelSize: runSmall && !runPid ? Style.font.body * 0.78 : Style.font.body
                            font.weight: (tooltipLine.lineHeading || tooltipLine.lineBold) && !tooltipLine.linePlot && !runNormal ? Font.Bold : Font.Normal
                            font.italic: tooltipLine.lineItalic
                            font.underline: pidClickArea.enabled && pidClickArea.containsMouse
                            renderType: Text.NativeRendering

                            MouseArea {
                                id: pidClickArea

                                anchors.fill: parent
                                anchors.topMargin: -Style.space(2)
                                anchors.bottomMargin: -Style.space(2)
                                // A plain PID without a complete identity is not
                                // actionable: clicking it would only report a
                                // live process as gone.
                                enabled: ((root.pidClickEnabled && runPid && runAction !== "") || (root.linkClickEnabled && runLink) || (root.mountClickEnabled && runMount)) && (runText.trim() !== "" || runAction !== "")
                                hoverEnabled: enabled
                                acceptedButtons: Qt.LeftButton
                                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor

                                onClicked: function (mouse) {
                                    if (runPid) {
                                        if (runAction !== "") {
                                            root.pidClicked(runAction);
                                        }
                                    } else if (runLink) {
                                        root.linkClicked(runAction !== "" ? runAction : runText.trim());
                                    } else if (runMount) {
                                        root.mountClicked(runText.trim());
                                    }

                                    mouse.accepted = true;
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
