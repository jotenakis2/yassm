pragma ComponentBehavior: Bound

import QtQuick
import "lib" as Yassm
import "lib/Graph.js" as Graph
import "lib/Sanitize.js" as Sanitize
import "lib/Sensors.js" as Sensors
import "lib/Stats.js" as Stats

// The content of a module's tooltip: a title and the styled lines the view
// renders. The bar popup and the desktop widget each own an instance and pass
// the settings and data they want through `ctx`, so one builder serves both.
QtObject {
    id: model

    // Everything the builder reads that is not a SystemMetrics sample: the
    // settings it honours, the process tables, the GPU reading and the icons.
    property var ctx: ({})

    // Structured chart payloads stay as JS objects for the current content
    // build: the line carries only a short numeric token, so the trends chart
    // no longer round-trips all histories through JSON on every tick. Only
    // the nested object is mutated: reassigning this property from inside
    // content() made the caller's tooltipContent binding loop.
    readonly property var chartCache: ({ next: 1, entries: {} })

    // The desktop columns give every bubble of a stack the same width. The
    // block is measured on its own lines, so a narrow module (GPU, swap) kept
    // a short section rule while its bubble was widened to the stack: set the
    // shared width here, in characters, and the rules fill the bubble.
    property int blockWidthChars: 0
    // Measured advance of the small run, in cells of the body font (the caller
    // owns the font metrics). 0,78 is only the nominal size ratio.
    property real smallRatio: 0.78

    readonly property string sectionMark: "\u0001"
    readonly property string centeredMark: "\u0002"
    readonly property string boldMark: "\u0003"
    readonly property string dimMark: "\u0004"
    readonly property string dimEndMark: "\u0005"
    readonly property string faintMark: "\u0008"
    readonly property string faintEndMark: "\u0009"
    readonly property string smallMark: "\u0006"
    readonly property string smallEndMark: "\u0007"
    // The critical type (alert lines): a line that must be seen at once.
    readonly property string criticalMark: "\u000B"
    readonly property string criticalEndMark: "\u000C"
    // Prefix of a line the renderer aligns to the bubble's right edge: no
    // character padding can be exact, since a small run draws narrower cells.
    readonly property string rightMark: "\u000E"
    // A text value (an SSID, a name) is one `value` run: the renderer must not
    // split it on its digits, which would colour only the numbers.
    readonly property string valueMark: "\u000F"
    readonly property string valueEndMark: "\u0010"
    // Structural types the content assigns line by line (see `THEME`).
    readonly property string headerMark: "\u0011"
    readonly property string headerEndMark: "\u0012"
    // A section-rule line is measured against the table below it. Bold text
    // can widen the advance in a Nerd Font, so the whole rule line is forced
    // back to the normal weight: the dots then end exactly where the table
    // ends.
    readonly property string normalMark: "\u0013"
    readonly property string normalEndMark: "\u0014"
    // A label run (interval names like 10s) stays one string: its digits must
    // not be split into the number/unit types.
    readonly property string labelMark: "\u0017"
    readonly property string labelEndMark: "\u0018"
    // A pending package name: its own type so the theme can tune it apart
    // from the labels, and one run so its digits are not split.
    readonly property string packageMark: "\u0019"
    readonly property string packageEndMark: "\u001A"
    // Everything in a graph that is not the braille plot: the scale, the peak
    // and the minute ruler. One marker for the whole line, one theme role.
    // Time ruler ticks and their -Nm / 0 labels stay the axis type.
    readonly property string axisMark: "\u0015"
    readonly property string axisEndMark: "\u0016"
    // Scale and peak captions in the graph corners have their own type.
    readonly property string legendMark: "\uE004"
    readonly property string legendEndMark: "\uE005"
    // A graph row: centred like a section title but typed as the plot.
    readonly property string plotMark: "\u001B"
    // Marks the time ruler that stands in for the zero axis in a mirrored
    // NET plot. It is stripped before the renderer sees the line.
    readonly property string rulerMark: "\u000D"
    readonly property string coreValueMark: "\u001C"
    readonly property string coreValueEndMark: "\u001D"
    readonly property string coreBarMark: "\u001E"
    readonly property string coreBarEndMark: "\u001F"
    // A PID cell: one small text run the frozen tooltip can click to copy.
    // Private-use markers keep the control-character space untouched.
    readonly property string pidMark: "\uE000"
    readonly property string pidEndMark: "\uE001"
    // Hidden action key carried inside a clickable PID cell (App mode's
    // "multi"): layout metadata, never drawn or counted as cells.
    readonly property string pidActionMark: "\uE006"
    readonly property string pidActionEndMark: "\uE007"
    // A WAN address run: one clickable run (frozen bar tooltip) that opens
    // the whois page for the hidden, unmasked address.
    readonly property string linkMark: "\uE008"
    readonly property string linkEndMark: "\uE009"
    // A whole row set in italic (App-mode rows merging several PIDs).
    readonly property string italicMark: "\uE00A"
    // A mountpoint run: clickable in a frozen DISK tooltip to open the
    // default file manager at that path.
    readonly property string mountMark: "\uE002"
    readonly property string mountEndMark: "\uE003"
    // A structured chart line: width in cells, a colon, then the JSON payload
    // drawn by TooltipView's StatsChart instead of text.
    readonly property string chartMark: "\uE00B"

    function content(segment, withProcesses) {
        if (!segment) {
            return {
                title: "",
                lines: [],
                widthChars: 0
            };
        }

        // One module can opt into extended data while the rest keep the
        // surface default: the map holds the per-module choices, and the
        // network's and disk's split segment keys share their module.
        let context = model.ctx || {};
        const isNetSegment = segment === "netDown" || segment === "netUp" || segment === "netOffline";
        const isDiskSegment = segment === "diskRead" || segment === "diskWrite";
        const module = isNetSegment ? "net" : (isDiskSegment ? "disk" : segment);
        const modules = context.extendedModules;

        // Startup helper scripts wait for the first tooltip/desktop content
        // that actually needs them: process owners and pid ownership for
        // process tables, missing deps for Alerts, install date for Uptime.
        Yassm.SystemMetrics.ensureUserNames();
        Yassm.SystemMetrics.ensureSelfUid();

        if (module === "alerts" || module === "packages") {
            Yassm.SystemMetrics.ensureDeps();
        }

        if (module === "uptime" || module === "packages") {
            Yassm.SystemMetrics.ensureInstallDate();
        }

        if (modules && Object.prototype.hasOwnProperty.call(modules, module)) {
            context = Object.assign({}, context, { showExtended: modules[module] === true });
        }

        model.chartCache.entries = ({});
        const parsed = parseContent(moduleTooltip(segment, withProcesses, context));
        model.chartCache.entries = ({});

        return parsed;
    }

    function safeText(value) {
        // C0/C1 controls, format characters, line/paragraph separators, tags
        // and the private-use markers used by the tooltip protocol are all
        // neutralised before external strings (process names, mounts, sensors,
        // SSIDs) enter a tooltip line. The shared sanitizer keeps the bar and
        // desktop surfaces on the same rules.
        return Sanitize.clean(value);
    }

    function masked(text, all) {
        const value = String(text);

        return ctx.maskAddresses ? value.replace(all === true ? /[\s\S]/g : /[0-9a-fA-F]/g, "•") : value;
    }
    function parseContent(text) {
        const source = String(text || "");
        const index = source.indexOf("\n");
        const title = (index < 0 ? source : source.slice(0, index)).replace(/\u00A0+$/, "");
        const body = index < 0 ? "" : source.slice(index + 1);
        const lines = [];

        if (body !== "") {
            const raw = body.split("\n");

            for (let i = 0; i < raw.length; i++) {
                const line = raw[i];

                if (line.startsWith(chartMark)) {
                    const payload = line.slice(chartMark.length).replace(/\u00A0+$/, "");
                    const separator = payload.indexOf(":");
                    const chartWidth = separator > 0 ? Number(payload.slice(0, separator)) : 0;
                    const chartToken = separator >= 0 ? payload.slice(separator + 1) : "";
                    const chartData = Object.prototype.hasOwnProperty.call(model.chartCache.entries, chartToken)
                        ? model.chartCache.entries[chartToken]
                        : null;

                    lines.push({
                        text: " ".repeat(Number.isFinite(chartWidth) ? Math.max(0, Math.round(chartWidth)) : 0),
                        heading: false,
                        bold: false,
                        italic: false,
                        plot: false,
                        ruler: false,
                        chart: chartData !== null ? "1" : "",
                        chartData: chartData
                    });
                    continue;
                }

                const ruler = line.indexOf(rulerMark) >= 0;
                const plot = line.startsWith(plotMark);
                const heading = !plot && (line.startsWith(sectionMark) || line.startsWith(centeredMark));
                const bold = !heading && !plot && line.startsWith(boldMark);
                const italic = !heading && !plot && !bold && line.startsWith(italicMark);

                lines.push({
                    text: (heading || bold || italic || plot ? line.slice(1) : line).replace(rulerMark, "").replace(/\u00A0+$/, ""),
                    heading: heading && !ruler,
                    bold: bold,
                    italic: italic,
                    plot: plot,
                    ruler: ruler
                });
            }
        }

        let widthChars = 0;

        for (let i = 0; i < lines.length; i++) {
            widthChars = Math.max(widthChars, visibleCells(lines[i].text));
        }

        return {
            title: title,
            lines: lines,
            widthChars: widthChars
        };
    }
    // Visible cells of one line, small runs at their drawn ratio: the padded
    // lines all land on the same width, which the renderer can size before a
    // single delegate exists.
    function visibleCells(text) {
        const chartText = String(text);

        if (chartText.startsWith(chartMark)) {
            const separator = chartText.indexOf(":", chartMark.length);
            const chartWidth = separator > 0 ? Number(chartText.slice(chartMark.length, separator)) : 0;

            return Number.isFinite(chartWidth) ? Math.max(0, chartWidth) : 0;
        }

        const smallFactor = Number(model.smallRatio) || 0.78;
        let cells = 0;
        let small = false;
        let inPid = false;
        let skipAction = false;

        for (let i = 0; i < text.length; i++) {
            const character = text.charAt(i);

            if (character === pidActionMark) {
                skipAction = true;
                continue;
            }

            if (character === pidActionEndMark) {
                skipAction = false;
                continue;
            }

            if (skipAction) {
                continue;
            }

            if (character === smallMark) {
                small = true;
                continue;
            }

            if (character === smallEndMark) {
                small = false;
                continue;
            }

            if (character === pidMark) {
                inPid = true;
                continue;
            }

            if (character === pidEndMark) {
                inPid = false;
                continue;
            }

            if (character < " " || (character >= "\uE000" && character <= "\uE00A")) {
                continue;
            }

            if (character >= "\uD800" && character <= "\uDBFF") {
                i += 1;
            }

            // The PID span is drawn at the body size: every cell in it is a
            // whole column whatever small marks it carries inside.
            cells += small && !inPid ? smallFactor : 1;
        }

        // The PID column is declared in whole cells: a small run draws at a
        // fractional advance, but the block, the padding and the column grid
        // must land on integer columns or a process row stops before the rule.
        return Math.ceil(cells);
    }
    // The margins a graph block reserves for its ruler labels, shared by
    // tooltipBlock() (which widens the block) and any justified row that has
    // to land on the same bubble edge as the ruler.
    function rulerMarginChars() {
        const sampler = Yassm.SystemMetrics;
        const labelMinutes = Math.max(1, Math.round((sampler && Number(sampler.historySeconds) > 0 ? Number(sampler.historySeconds) : 300) / 60));
        const labelWidth = ("-" + labelMinutes + "m").length;

        return Math.max(8, 2 * (labelWidth + 1));
    }
    // The width a graph block takes in the bubble: the plot plus the ruler
    // margins tooltipBlock() reserves around it. Justified rows in every
    // graph tooltip land on this edge, not on the plot's.
    function graphBlockWidth() {
        const width = Number(ctx.graphWidthChars) || 0;

        return width > 0 && ctx.showGraphs !== false ? width + rulerMarginChars() : width;
    }
    // A text value carries its own type: one `value` run, never split on its
    // digits (an SSID, a date). The width helpers ignore the markers.
    function typedValue(row, text) {
        return row.typed === "value" ? valueMark + text + valueEndMark : text;
    }
    // A label is one string even when it carries digits: only a value field
    // may split its numbers into the value/unit types.
    function labelRun(text) {
        return labelMark + text + labelEndMark;
    }
    function mountRun(text) {
        return mountMark + labelRun(text) + mountEndMark;
    }
    function linkRun(text, action) {
        return linkMark + pidActionMark + action + pidActionEndMark + text + linkEndMark;
    }
    // A plain value run that becomes clickable when an action is present,
    // keeping any leading padding outside the link so the columns stay put.
    function wrapAction(text, action) {
        const source = String(text || "");

        if (!action) {
            return source;
        }

        let pad = 0;

        while (pad < source.length && source.charAt(pad) === " ") {
            pad += 1;
        }

        return source.slice(0, pad) + linkRun(source.slice(pad), action);
    }
    function packageRun(text) {
        return packageMark + text + packageEndMark;
    }
    function sectionRuleChar() {
        if (ctx.sectionRuleStyle === "dots") {
            // An ASCII dot shares the body font's advance. The middle dot is
            // wider in some Nerd Font fallbacks, which made the rule line
            // outgrow the table it was supposed to frame.
            return ".";
        }

        return ctx.sectionRuleStyle === "dashed" ? "╌" : "─";
    }
    function userSummaryLine(selfValue, rootValue, otherValue, memory, compact, targetWidth) {
        // Both lines read in percent: of the total CPU for the fast sampler,
        // of the total RAM for the RSS sums. Each pair stays together, the
        // values keep a fixed field so digits do not shift, and the three
        // pairs spread across the bubble edge like the pressure row instead
        // of leaving the last value short of it.
        const valueWidth = 6;
        const totalRamKb = Number(Yassm.SystemMetrics.memoryTotalKb);
        const format = function (value) {
            if (!memory) {
                return globalCpuPercent(value).toFixed(1) + "%";
            }

            return (totalRamKb > 0 ? 100 * value / totalRamKb : 0).toFixed(1) + "%";
        };
        const cell = function (label, value) {
            return Yassm.I18n.t(label) + " " + format(value).padStart(valueWidth);
        };
        return spreadThree(cell("group.you", selfValue), cell("group.root", rootValue), cell("group.others", otherValue), Number(targetWidth) || 0);
    }

    function historyTrend(history, minuteSamples, secondHistory, stableBelow) {
        const values = (history || []).slice();

        if (secondHistory !== undefined) {
            for (let i = 0; i < values.length; i++) {
                values[i] = (Number(values[i]) || 0) + (Number(secondHistory[i]) || 0);
            }
        }

        return Graph.historyTrend(values, minuteSamples, stableBelow);
    }

    // Peak of a history ring and how long ago it was sampled, for the
    // parenthesised suffix on the Other metrics percentages. The rings carry
    // no timestamps: there is one sample per interval, so the distance from
    // the newest sample gives the age. Nulls from a restored series are
    // skipped, and fewer than two readings have no maximum worth showing.
    function historyPeak(history, intervalMs, transform, unit) {
        const values = Array.isArray(history) ? history : [];
        let peak = -Infinity;
        let peakIndex = -1;
        let count = 0;

        for (let i = 0; i < values.length; i++) {
            const raw = values[i];

            if (raw === null || raw === undefined || raw === "") {
                continue;
            }

            const value = Number(raw);

            if (!Number.isFinite(value)) {
                continue;
            }

            count += 1;

            const shown = transform ? Number(transform(value)) : value;

            if (!Number.isFinite(shown)) {
                continue;
            }

            // Last occurrence: a reading that is still at its maximum is
            // "now", not the first time it reached that level.
            if (shown >= peak) {
                peak = shown;
                peakIndex = i;
            }
        }

        if (count < 2 || peakIndex < 0) {
            return null;
        }

        return {
            text: Math.round(peak) + String(unit || ""),
            elapsed: (values.length - 1 - peakIndex) * Math.max(0, Number(intervalMs) || 0) / 1000
        };
    }

    // Peak of the timestamped task/thread counter history, kept only while
    // the process snapshots run. Entries older than the configured graph
    // window are ignored, and fewer than two in-window readings show no max.
    function countHistoryPeak(history, now) {
        const entries = Array.isArray(history) ? history : [];
        const windowMs = Math.max(1, Number(Yassm.SystemMetrics.historySeconds) || 300) * 1000;
        let peak = -Infinity;
        let peakAt = 0;
        let count = 0;

        for (let i = 0; i < entries.length; i++) {
            const entry = entries[i];

            if (!entry) {
                continue;
            }

            const value = Number(entry.value);
            const at = Number(entry.at);
            const age = now - at;

            if (!Number.isFinite(value) || value < 0 || !Number.isFinite(at)
                || !Number.isFinite(age) || age < 0 || age > windowMs) {
                continue;
            }

            count += 1;

            if (value >= peak) {
                peak = value;
                peakAt = at;
            }
        }

        if (count < 2 || peakAt <= 0) {
            return null;
        }

        return {
            text: String(Math.round(peak)),
            elapsed: Math.max(0, (now - peakAt) / 1000)
        };
    }

    // The age part of the peak suffix, as one phrase so the rows can
    // right-align it inside the parentheses.
    function historyAgeText(elapsed) {
        const totalMinutes = Math.round(Math.max(0, Number(elapsed) || 0) / 60);

        if (totalMinutes < 1) {
            return Yassm.I18n.t("graph.now");
        }

        const hours = Math.floor(totalMinutes / 60);
        const minutes = totalMinutes % 60;
        const duration = hours > 0
            ? hours + "h" + String(minutes).padStart(2, "0") + "min"
            : minutes + "min";

        return Yassm.I18n.tf("graph.ago", [duration]);
    }

    function graphScaleText(value, unit) {
        const number = Number(value);

        // Temperatures are signed: 0 °C and negative readings are real scale
        // and peak labels, while every other unit keeps 0 as "no reading".
        if (!Number.isFinite(number) || (number <= 0 && unit !== "\u00B0C")) {
            return "";
        }

        if (unit === "rate") {
            return String(Yassm.Format.formatRate(number)).replace(/^\s+/, "") + "iB/s";
        }

        return String(Math.round(number)).padStart(3, " ") + " " + unit;
    }

    // Whether insertGraph() draws a plot for this history: brailleGraph()
    // returns nothing when graphs are off or before two samples exist.
    function graphWillDraw(history) {
        const values = history || [];

        return Boolean(ctx.showGraphs) && values.length >= 2;
    }

    // Splice the braille graph in at `index`. The graph window stays the same
    // everywhere, and so does the width, so a minute looks the same in every
    // tooltip.
    function insertGraph(lines, index, history, title, forcedScale, logScale, secondHistory, baseline, windowSamples, unit, trendLabel, mirror, mirrorMarks, blockWidth) {
        const width = ctx.graphWidthChars;
        const window = Math.max(2, Math.round(Number(windowSamples) || Yassm.SystemMetrics.historyLength));
        const graph = brailleGraph(history, Number(ctx.graphRows) || 4, width, forcedScale, logScale, secondHistory, baseline, window, unit === "rate", mirror === true, unit === "\u00B0C");

        if (graph.length === 0) {
            return;
        }

        // Section title like the other blocks: a glyph, a label and the trend
        // of the window.
        // One minute is a fixed slice of time, whatever the window: the sample
        // count follows the collected cadence, so the GPU (Slow) and Fast
        // histories read on the same time basis, and the merged series makes a
        // stacked graph's arrow agree with the plot.
        // The rate graphs store KiB/s: below 1000 KiB/s the link is idle and
        // the arrow stays steady, whatever the percentage noise says.
        const windowMinutes = Math.max(1, Number(Yassm.SystemMetrics.historySeconds) / 60);
        const trend = historyTrend(history, Math.max(2, Math.round(window / windowMinutes)), secondHistory, unit === "rate" ? 1000 : 0);
        const arrow = Graph.trendArrow(trend);

        lines.splice(index, 0, centeredMark + ctx.iconGraph + " " + (trendLabel || Yassm.I18n.t("head.trend")) + " " + arrow);

        // The top of the scale at the left of the plot, and the peak of the
        // window at its right, on the one axis role: the row keeps the graph's
        // width, so nothing moves. A mirrored plot gets a signed caption on
        // each half, each with its own series peak.
        const scaleText = graphScaleText(graph.topValue, unit || "");
        const upScaleText = graphScaleText(graph.upScale === undefined ? graph.topValue : graph.upScale, unit || "");
        const downScaleText = graphScaleText(graph.downScale === undefined ? graph.topValue : graph.downScale, unit || "");
        // The captions are part of the block: a caller that knows the final
        // width (the interface table, a mount table) hands it over, so the
        // scale label and the peak end on the same edge as the other rows
        // instead of widening the bubble by the mark's two cells.
        const captionWidth = Math.max(width, Number(blockWidth) || 0);
        const captionFor = function (sign, peakValue, scaleLabelText, suffix) {
            let peakValueText = graphScaleText(peakValue, unit || "").trim();

            // The two mirror halves have different peaks; a rate rounded to
            // the whole MiB/s hid e.g. 39.6 vs 40.2 behind the same "40".
            // Keep one decimal for the mirror's max labels.
            if (mirror === true && unit === "rate" && Number(peakValue) > 0) {
                peakValueText = String(Yassm.Format.formatRateLong(Number(peakValue))).replace(/\s+/g, "");
            }

            const peakText = peakValueText !== "" ? Yassm.I18n.t("graph.max") + " " + peakValueText : "";
            // The scale sits on the bubble's left edge: drop the column
            // padding graphScaleText keeps for aligned numeric fields.
            const scaleLabel = sign + String(scaleLabelText === undefined ? scaleText : scaleLabelText).replace(/^\s+/, "");
            const mark = suffix === undefined ? "" : suffix;

            return peakText !== ""
                ? scaleLabel.padEnd(Math.max(scaleLabel.length + 1, captionWidth - peakText.length - mark.length)) + peakText + mark
                : scaleLabel.padEnd(captionWidth);
        };
        // The mirrored halves carry a mark after their peak: arrows for NET
        // (upload up, download down), the DISK caller asks for W and R.
        const topMark = mirrorMarks && mirrorMarks[0] ? mirrorMarks[0] : "↑";
        const bottomMark = mirrorMarks && mirrorMarks[1] ? mirrorMarks[1] : "↓";
        let offset = 1;

        if (scaleText !== "") {
            const topCaption = mirror === true
                ? captionFor("+", graph.upPeak === undefined ? graph.peakValue : graph.upPeak, upScaleText, " " + topMark)
                : captionFor("", graph.peakValue);

            lines.splice(index + offset, 0, centeredMark + legendMark + topCaption + legendEndMark);
            offset += 1;
        }

        for (let i = 0; i < graph.length; i++) {
            lines.splice(index + offset + i, 0, plotMark + graph[i]);
        }

        // The dim markers are control characters: the ruler takes the visible
        // width, or it would grow and shift as the second series appears.
        const visibleWidth = graph[0].replace(/[\u0001-\u001F]/g, "").length;

        // Mirrored NET: the time ruler itself is the zero axis, between the
        // upload half and the download half. There is no second ruler at the
        // bottom.
        if (mirror === true && graph.length > 1) {
            // The mirror axis reads -Nm ... 0: the right-hand label is the
            // zero value, not the time "0m". The labels and ticks sit below
            // the axis (TooltipView draws the ruler row below the zero edge).
            const mirrorRuler = graphTicks(visibleWidth);

            lines.splice(index + offset + Math.floor(graph.length / 2), 0, centeredMark + rulerMark + axisMark + mirrorRuler + axisEndMark);
            // The lower half gets its own signed caption and download peak.
            const bottomCaption = captionFor("-", graph.downPeak === undefined ? graph.peakValue : graph.downPeak, downScaleText, " " + bottomMark);

            lines.splice(index + offset + graph.length + 1, 0, centeredMark + legendMark + bottomCaption + legendEndMark);
            lines.splice(index + offset + graph.length + 2, 0, "");
        } else {
            lines.splice(index + offset + graph.length, 0, centeredMark + axisMark + graphTicks(visibleWidth) + axisEndMark);
            lines.splice(index + offset + graph.length + 1, 0, "");
        }
    }

    // Time ruler under a graph: five even steps across the configured window,
    // from -Nm to 0m, in both cases. It is exactly as wide as the graph, so it
    // never widens the tooltip.
    function graphRuler(widthChars) {
        return Graph.graphRuler(widthChars, Math.round(Yassm.SystemMetrics.historySeconds / 60));
    }

    function graphTicks(widthChars) {
        return Graph.graphTicks(widthChars);
    }

    function brailleGraph(history, textRows, widthChars, forcedScale, logScale, secondHistory, baseline, windowSamples, rateLinear, mirror, signed) {
        const values0 = history || [];
        const second0 = secondHistory || [];
        const split = secondHistory !== undefined;
        const rows = Math.max(2, Math.min(10, (Math.round(textRows) || 4) - ((Math.round(textRows) || 4) % 2)));
        const glyphs = Math.max(8, Math.min(120, Math.round(Number(widthChars) || 30)));
        const columns = glyphs * 2;

        if (!graphWillDraw(values0)) {
            return [];
        }

        const samples = Math.max(2, Math.round(Number(windowSamples) || Yassm.SystemMetrics.historyLength));
        const levels = rows * 4;
        const leftDots = [0x01, 0x02, 0x04, 0x40];
        const rightDots = [0x08, 0x10, 0x20, 0x80];
        const values = [];

        // Oldest on the left, newest on the right; the first seconds of a
        // session leave the left of the graph empty.
        const pad = Math.max(0, samples - values0.length);

        for (let i = 0; i < pad; i++) {
            values.push(0);
        }

        for (let i = Math.max(0, values0.length - samples); i < values0.length; i++) {
            values.push(Number(values0[i]) || 0);
        }

        // Second series (download vs upload): the column is the sum, the run
        // colour says which half dominates in that glyph.
        const other = [];

        for (let i = 0; i < pad; i++) {
            other.push(0);
        }

        for (let i = Math.max(0, second0.length - samples); i < second0.length; i++) {
            other.push(Number(second0[i]) || 0);
        }

        for (let i = 0; i < values.length; i++) {
            if (split && mirror !== true) {
                values[i] += Number(other[i]) || 0;
            }
        }

        // Absolute: one dot row is 100 / (rows * 4) percent, so the graph reads
        // as a level. Auto: the scale follows the peak of the window, rounded
        // up to the next 10 %, so a quiet machine still shows its variations.
        const fixed = Number(forcedScale);
        const signedGraph = signed === true;
        let floor = Number(baseline) > 0 ? Number(baseline) : 0;
        let peak = 0;
        let upPeak = 0;
        let downPeak = 0;

        if (signedGraph) {
            // Temperatures may be negative: the floor sits on the decade
            // below the real minimum, and the peak is the real maximum (not
            // floored at 0 by the left padding).
            let minimum = Infinity;

            peak = -Infinity;

            for (let i = pad; i < values.length; i++) {
                minimum = Math.min(minimum, values[i]);
                peak = Math.max(peak, values[i]);
            }

            if (!Number.isFinite(minimum)) {
                minimum = 0;
            }

            if (!Number.isFinite(peak)) {
                peak = 0;
            }

            floor = Math.min(0, Math.floor(minimum / 10) * 10);
        } else {
            for (let i = 0; i < values.length; i++) {
                peak = Math.max(peak, values[i]);

                if (mirror === true) {
                    upPeak = Math.max(upPeak, Number(other[i]) || 0);
                    downPeak = Math.max(downPeak, values[i]);
                    peak = Math.max(peak, upPeak);
                }
            }
        }

        // One state per scale: a mirrored plot gives each half its own, since
        // upload and download (or writes and reads) rarely share a magnitude.
        const scaleState = function (peakValue) {
            let stateScale = 100;
            let stateLogFloor = 0;
            let stateLogSpan = 0;

            if (signedGraph) {
                if (Number.isFinite(fixed) && fixed > 0) {
                    // Absolute temperature scale: the fixed top grows only
                    // when a reading passes it.
                    stateScale = Math.max(fixed, Math.ceil(peakValue / 10) * 10);
                } else {
                    stateScale = peakValue > 0 ? Math.max(10, Math.ceil(peakValue / 10) * 10) : 0;
                }

                if (stateScale <= floor) {
                    stateScale = floor + 10;
                }
            } else if (logScale !== true && Number.isFinite(fixed) && fixed > 0) {
                stateScale = fixed;
            } else if (logScale !== true && rateLinear === true) {
                // A linear rate keeps the log ladder's ceiling: the axis moves
                // only when the traffic doubles, and the label stays round.
                stateScale = Graph.rateCeiling(peakValue);
            } else if (logScale !== true && ctx.graphScale === "auto") {
                stateScale = Math.max(10, Math.ceil(peakValue / 10) * 10);
            }
            // Rates use a logarithmic scale: a fixed 64 KiB/s floor and a
            // ceiling at the next power of two above the peak, so one row is
            // always a constant factor and the background traffic stays
            // visible under a burst. Percentages keep the linear scales above.
            if (logScale === true) {
                stateLogFloor = 64;
                stateLogSpan = Math.log2(Graph.rateCeiling(peakValue) / stateLogFloor);
            }

            return {
                scale: stateScale,
                logFloor: stateLogFloor,
                logSpan: stateLogSpan,
                top: stateLogFloor > 0 ? stateLogFloor * Math.pow(2, stateLogSpan) : stateScale
            };
        };

        const levelAt = function (value, state) {
            if (state.logFloor > 0) {
                if (!(value > 0)) {
                    return 0;
                }

                return Math.max(0, Math.min(levels, (Math.log2(Math.max(value, state.logFloor)) - Math.log2(state.logFloor)) / state.logSpan * levels));
            }

            // A signed scale has its floor below zero (the decade under the
            // coldest reading); other baselines lift the bottom of the scale.
            return (Math.max(0, value - floor)) / Math.max(1, state.scale - floor) * levels;
        };

        const downState = scaleState(mirror === true ? downPeak : peak);
        const upState = scaleState(upPeak);
        const scale = downState.scale;
        const logFloor = downState.logFloor;
        const logSpan = downState.logSpan;
        const levelFor = function (value) {
            return levelAt(value, downState);
        };
        // Mirrored NET: upload is positive above the zero line, download is
        // negative below it. Each half owns its scale, since the directions
        // rarely share a magnitude; both wear the same braille colour.
        if (mirror === true) {
            const half = rows * 2;
            const halfLevel = function (value, state) {
                return levelAt(value, state) * half / levels;
            };
            const mirrorOut = [];

            for (let row = 0; row < rows; row++) {
                let text = "";
                let dimmed = false;

                for (let glyph = 0; glyph < glyphs; glyph++) {
                    let mask = 0;
                    let upDots = 0;
                    let downDots = 0;

                    for (let column = 0; column < 2; column++) {
                        const bucket = Graph.bucketPeaks(values, other, glyph * 2 + column, samples, columns);
                        const up = halfLevel(bucket.up, upState);
                        const down = halfLevel(bucket.down, downState);
                        const dots = column === 0 ? leftDots : rightDots;

                        for (let dot = 0; dot < 4; dot++) {
                            const level = (rows - 1 - row) * 4 + (3 - dot);
                            const inUp = level >= half && level < half + up;
                            const inDown = level < half && level >= half - down;

                            if (inUp) {
                                mask |= dots[dot];
                                upDots++;
                            }

                            if (inDown) {
                                mask |= dots[dot];
                                downDots++;
                            }
                        }
                    }

                    // Two inks like the stacked plot: the download keeps the
                    // normal braille colour, the upload is dimmed; a glyph
                    // takes the colour of the side providing most of its dots.
                    const dim = upDots > downDots;

                    if (dim !== dimmed) {
                        text += dim ? dimMark : dimEndMark;
                        dimmed = dim;
                    }

                    text += String.fromCharCode(0x2800 + mask);
                }

                if (dimmed) {
                    text += dimEndMark;
                }

                mirrorOut.push(text);
            }

            mirrorOut.topValue = downState.top;
            mirrorOut.upScale = upState.top;
            mirrorOut.downScale = downState.top;
            mirrorOut.peakValue = peak;
            mirrorOut.upPeak = upPeak;
            mirrorOut.downPeak = downPeak;

            return mirrorOut;
        }

        // One glyph column covers several samples. Take the peak of the bucket
        // instead of one sample: at five minutes a column covers about four
        // samples, and picking a single one made spikes appear, vanish and
        // come back as the mapping drifted.
        const bucketPeak = function (index) {
            if (!signedGraph) {
                return Graph.bucketPeak(values, other, index, samples, columns, split);
            }

            // Signed graph: take the peak of the real samples of the bucket
            // only. Left padding has no real sample and draws nothing; the
            // padded zeros must not win the bucket.
            const start = Math.floor(index * samples / columns);
            const end = Math.max(start + 1, Math.floor((index + 1) * samples / columns));
            let total = null;

            for (let i = Math.max(start, pad); i < end && i < samples; i++) {
                total = total === null ? values[i] : Math.max(total, values[i]);
            }

            return {
                total: total,
                down: 0
            };
        };
        const out = [];

        for (let row = 0; row < rows; row++) {
            let text = "";
            let dimmed = false;

            for (let glyph = 0; glyph < glyphs; glyph++) {
                let mask = 0;
                let downDots = 0;
                let upDots = 0;

                for (let column = 0; column < 2; column++) {
                    const bucket = bucketPeak(glyph * 2 + column);
                    const filled = signedGraph && bucket.total === null ? 0 : levelFor(bucket.total);
                    // The first series is the bottom of the stack, the second
                    // one sits on top of it.
                    const downLevel = split ? levelFor(bucket.down) : 0;
                    const dots = column === 0 ? leftDots : rightDots;

                    for (let dot = 0; dot < 4; dot++) {
                        // Level counted from the bottom of the whole graph;
                        // dot 0 is the top row of the glyph.
                        const level = (rows - 1 - row) * 4 + (3 - dot);

                        if (level < filled) {
                            mask |= dots[dot];

                            if (split) {
                                if (level < downLevel) {
                                    downDots++;
                                } else {
                                    upDots++;
                                }
                            }
                        }
                    }
                }

                // A glyph is dimmed when the second series (the top of the
                // stack) provides most of its dots: the graph reads as two
                // bars, the bottom one normal and the top one dimmed.
                const dim = split && upDots > downDots;

                if (dim !== dimmed) {
                    text += dim ? dimMark : dimEndMark;
                    dimmed = dim;
                }

                text += String.fromCharCode(0x2800 + mask);
            }

            if (dimmed) {
                text += dimEndMark;
            }

            out.push(text);
        }

        // The top of the scale and the peak of the window ride on the returned
        // rows: a QML property written here would be a binding loop inside
        // tooltipContent.
        out.topValue = logFloor > 0 ? logFloor * Math.pow(2, logSpan) : scale;
        out.peakValue = peak;
        out.floorValue = floor;

        return out;
    }

    // CPU accounting: per machine values are shares of every core (0-100 %);
    // per core values give 100 % to one core, so a busy multi-threaded process
    // or a whole machine at full tilt can pass 100 %. The stored snapshots
    // stay per machine; only the displayed percentages are converted.
    function globalCpuPercent(value) {
        const mode = ctx.globalCpuAccounting === "core" ? "core" : "machine";

        return Yassm.SystemMetrics.accountCpuPercent(value, mode);
    }

    // Each surface carries its own ProcessLimit (bar tooltips maxProcesses,
    // desktop desktopMaxProcesses); the shared arrays hold the larger list.
    function limitedProcessRows(rows, context) {
        const list = Array.isArray(rows) ? rows : [];
        const raw = Number(context && context.processLimit);
        const limit = Number.isFinite(raw) ? Math.max(1, Math.min(30, Math.round(raw))) : 10;

        return list.slice(0, limit);
    }

    function processCpuPercent(value) {
        const mode = ctx.processCpuAccounting === "machine" ? "machine" : "core";

        return Yassm.SystemMetrics.accountCpuPercent(value, mode);
    }

    // The PID cell is seven characters in the small font by default, widened
    // to fit "(xN)" when App mode merges several PIDs: the column is the same
    // in the header, the rows and the kernel line, so they line up.
    function multiPidLabel(count) {
        return "(x" + String(Math.max(1, Math.round(Number(count) || 1))) + ")";
    }

    // The PID column is left-aligned and seven cells wide: Linux caps
    // pid_max at 4194304 (seven digits), so this is the widest PID that can
    // appear and the column never widens the table (and the tooltip) when
    // PIDs roll over to another digit count.
    function pidField(value, width) {
        const column = Math.max(7, Number(width) || 7);
        const text = Number(value) > 0 ? String(Math.round(Number(value))) : "";

        if (text === "") {
            return pidMark + smallMark + " ".repeat(column) + smallEndMark + pidEndMark;
        }

        return pidMark + smallMark + text.padEnd(column) + smallEndMark + pidEndMark;
    }

    // A start time is a canonical digit string: "0" is a real start time
    // (PID 1 and kernel threads start at tick 0), while leading zeros and
    // anything non-numeric mean the identity is not known.
    function canonicalStartTime(value) {
        if (value === undefined || value === null) {
            return "";
        }

        const text = String(value);

        return /^(0|[1-9][0-9]*)$/.test(text) ? text : "";
    }

    function rowPidField(row, pidWidth) {
        const column = Math.max(7, Number(pidWidth) || 7);

        if (row.multi === true && row.multiCount > 1) {
            const source = String(row.actionSource || "");
            const starts = row.starttimes || {};
            const pids = row.pids || [];
            const label = pidMark + smallMark + multiPidLabel(row.multiCount).padEnd(column) + smallEndMark + pidEndMark;
            const specs = [];
            let complete = pids.length > 0;

            for (let i = 0; i < pids.length; i++) {
                const pidNumber = Math.round(Number(pids[i]));
                const pid = String(pidNumber);
                const started = canonicalStartTime(starts[pid]);

                if (!(pidNumber > 0) || started === "") {
                    complete = false;
                    break;
                }

                specs.push(pid + "." + started);
            }

            // A group action must identify every PID it names: if one start
            // time is missing, the group is not actionable across a PID reuse.
            if (!complete) {
                return label;
            }

            const action = "app:" + source + ":" + String(Number(row.uid)) + ":"
                + encodeURIComponent(String(row.actionName || row.name)) + ":"
                + encodeURIComponent(specs.join(","));

            return pidActionMark + action + pidActionEndMark + label;
        }

        // Carry the identity shown in the frozen row (PID, owner, start time,
        // name): the dialog refuses the action if the PID now names another
        // process. A row whose snapshot has no start time stays a plain PID
        // cell, since PID, UID and name cannot distinguish a reused PID.
        if (Number(row.pid) > 0 && row.actionName !== undefined && row.actionName !== null && String(row.actionName) !== "") {
            const pidNumber = Math.round(Number(row.pid));
            const pidKey = String(pidNumber);
            let started = row.starttime === undefined || row.starttime === null ? "" : String(row.starttime);

            // Older row shapes carry the start times in the map only.
            if (started === "" && row.starttimes && typeof row.starttimes === "object") {
                started = row.starttimes[pidKey] === undefined || row.starttimes[pidKey] === null
                    ? ""
                    : String(row.starttimes[pidKey]);
            }

            const canonical = canonicalStartTime(started);

            if (canonical !== "") {
                const action = "pid:" + String(Math.round(Number(row.pid))) + ":" + String(Number(row.uid)) + ":"
                    + encodeURIComponent(canonical) + ":"
                    + encodeURIComponent(String(row.actionName));

                return pidActionMark + action + pidActionEndMark + pidMark + smallMark + pidKey.padEnd(column) + smallEndMark + pidEndMark;
            }
        }

        return pidField(row.pid, column);
    }

    function processTable(entries, memory, valueColumn, valueBuilder, forceOwner, actionSource, nameWidthOverride) {
        const nameColumn = Math.max(1, Math.round(Number(nameWidthOverride) || 15));
        // Eight cells: the accounts people run fit (mbanjieu is exactly
        // eight), and a long system account is clipped with an ellipsis.
        // Sizing this column from the widest user widened every bubble the
        // moment systemd-resolve appeared.
        const ownerColumn = 8;
        // Seven cells: the whole Linux PID range (pid_max caps at 4194304)
        // fits without the column jumping by one cell as rows change.
        let pidWidth = 7;
        let valueWidth = 0;
        let hasOwner = forceOwner === true;
        const rows = [];

        for (let i = 0; i < entries.length; i++) {
            const rawName = String(entries[i].name === undefined || entries[i].name === null ? "" : entries[i].name);
            const name = safeText(rawName);
            const value = valueBuilder ? valueBuilder(entries[i]) : (memory ? Yassm.Format.formatKib(entries[i].value) : processCpuPercent(entries[i].value).toFixed(1) + "%");
            const owner = entries[i].uid === undefined ? "" : safeText(Yassm.SystemMetrics.userName(entries[i].uid));
            const multi = entries[i].multi === true;
            const pids = entries[i].pids && typeof entries[i].pids.length === "number" ? entries[i].pids : [];
            const multiCount = multi ? Math.max(1, pids.length || Number(entries[i].multiCount) || 1) : 0;

            if (multi && multiCount > 1) {
                pidWidth = Math.max(pidWidth, multiPidLabel(multiCount).length);
            } else if (Number(entries[i].pid) > 0) {
                pidWidth = Math.max(pidWidth, String(Math.round(Number(entries[i].pid))).length);
            }

            valueWidth = Math.max(valueWidth, value.length);
            hasOwner = hasOwner || owner !== "";
            rows.push({
                pid: Number(entries[i].pid) || 0,
                uid: entries[i].uid === undefined ? -1 : Number(entries[i].uid),
                starttime: entries[i].starttime === undefined ? "" : String(entries[i].starttime),
                starttimes: entries[i].starttimes && typeof entries[i].starttimes === "object" ? entries[i].starttimes : {},
                pids: pids.slice(),
                multi: multi,
                multiCount: multiCount,
                actionName: rawName,
                actionSource: actionSource || "",
                name: name,
                value: value,
                owner: owner
            });
        }

        const effectiveValue = Math.max(Number(valueColumn) || 10, valueWidth);

        return {
            rows: rows,
            pidWidth: pidWidth,
            nameWidth: nameColumn,
            valueWidth: valueWidth,
            ownerWidth: hasOwner ? ownerColumn : 0,
            // PID + gap + name + gap + value + optional spread gap (3) and
            // owner, exactly as spreadCells() renders the row. The PID column
            // is drawn in whole cells (body size inside pidMark), so its
            // advance is pidWidth itself.
            rowWidth: Math.ceil(pidWidth + 2 + nameColumn + 2 + effectiveValue + (hasOwner ? 3 + ownerColumn : 0))
        };
    }

    // The DISK table uses the same PID / Process / value / User grid as CPU
    // and RAM; its value cell carries the fixed-width read and write rates.
    function diskProcessTable(entries, context, direction) {
        const compact = context && context.desktop === true;
        const readOnly = direction === "read";
        const writeOnly = direction === "write";
        const single = readOnly || writeOnly;
        const valueWidth = single ? (compact ? 11 : 12) : (compact ? 24 : 26);
        const rateField = function (kib) {
            return compact ? netRateField(kib) : Yassm.Format.formatRateField(kib);
        };
        const table = processTable(entries || [], false, valueWidth, function (entry) {
            if (readOnly) {
                return rateField(entry.read / 1024);
            }

            if (writeOnly) {
                return rateField(entry.write / 1024);
            }

            return rateField(entry.read / 1024) + "  " + rateField(entry.write / 1024);
        }, true, "disk", compact ? 9 : undefined);

        table.valueWidth = Math.max(table.valueWidth, valueWidth);
        return table;
    }

    function netRateField(kib) {
        const value = Number(kib);

        if (!Number.isFinite(value) || value <= 0) {
            return "--".padStart(11, " ");
        }

        if (value < 1) {
            return "<\u00A01 KiB/s".padStart(11, " ");
        }

        const source = Yassm.Format.formatRateField(value);

        // Keep the field's right alignment, but drop one leading space before
        // each NET rate column to keep the bubble narrow.
        return source.charAt(0) === " " ? source.slice(1).padEnd(11, " ") : source;
    }

    // The NET table mirrors DISK's PID / Process / value / User grid; the
    // value cell carries the down and up rates, or only the hovered direction
    // when the bar splits NET (Single off).
    function netProcessTable(entries, direction) {
        const downOnly = direction === "down";
        const upOnly = direction === "up";
        const single = downOnly || upOnly;
        const valueWidth = single ? 11 : 24;
        // The NET table already carries two rate columns: keep its process
        // names short (8 cells) so the bubble stays compact.
        const table = processTable(entries || [], false, valueWidth, function (entry) {
            if (downOnly) {
                return netRateField(entry.rxKib);
            }

            if (upOnly) {
                return netRateField(entry.txKib);
            }

            return netRateField(entry.rxKib) + "  " + netRateField(entry.txKib);
        }, true, "net", 8);

        table.valueWidth = Math.max(table.valueWidth, valueWidth);
        return table;
    }

    // A desktop bubble is as wide as its graph block, and the compact
    // process table leaves the stretch between the name and the value empty.
    // The name column takes that room: the table grows up to the graph's
    // block edge (never past it, so the bubble does not widen) and the other
    // columns keep their compact width. `table` is built at `base` cells, so
    // the difference between its row width and `base` is what the other
    // columns cost.
    function roomyNameWidth(table, base) {
        const fixed = (Number(table.rowWidth) || 0) - base;

        if (ctx.showGraphs === false) {
            return base;
        }

        return Math.max(base, Math.floor(graphBlockWidth()) - fixed);
    }

    function appendTableRows(lines, table, nameWidth, valueWidth, floorWidth) {
        const nw = nameWidth === undefined ? table.nameWidth : nameWidth;
        const vw = valueWidth === undefined ? table.valueWidth : valueWidth;
        const ow = table.ownerWidth || 0;
        const clip = function (text, width) {
            const value = String(text);

            return value.length > width ? value.slice(0, Math.max(0, width - 1)) + "…" : value;
        };
        // The owner column ends on the block's right edge, not merely on the
        // widest owner: spreadCells pushes it to the same target as the
        // header, so a small PID column cannot shift the two apart.
        const floor = floorWidth === undefined ? linesFloor(lines) : Number(floorWidth);
        const pw = Number(table.pidWidth) || 7;

        for (let i = 0; i < table.rows.length; i++) {
            const row = table.rows[i];
            const left = rowPidField(row, pw) + "  " + labelRun(clip(row.name, nw).padEnd(nw)) + "  " + row.value.padStart(vw);
            const owner = row.owner ? labelRun(clip(row.owner, ow).padStart(ow)) : "";
            const multiPidRow = row.multi === true && row.multiCount > 1;
            const line = owner !== "" ? spreadCells(left, owner, floor) : left;

            lines.push((multiPidRow ? italicMark : "") + line);
        }
    }

    // A header over the process table: PID (small, like its column), the
    // process name, the module's value and the owner.
    function appendTableHeader(lines, table, nameWidth, valueWidth, valueLabel, floorWidth) {
        const nw = nameWidth === undefined ? table.nameWidth : nameWidth;
        const vw = valueWidth === undefined ? table.valueWidth : valueWidth;
        const ow = table.ownerWidth || 0;
        const pw = Number(table.pidWidth) || 7;
        const left = headerMark + Yassm.I18n.t("row.pid").padEnd(pw) + headerEndMark + "  "
            + headerMark + Yassm.I18n.t("row.process").padEnd(nw) + headerEndMark + "  "
            + headerMark + String(valueLabel).padStart(vw) + headerEndMark;
        const owner = ow > 0 ? headerMark + Yassm.I18n.t("row.user").padStart(ow) + headerEndMark : "";
        const floor = floorWidth === undefined ? linesFloor(lines) : Number(floorWidth);

        lines.push(owner !== "" ? spreadCells(left, owner, floor) : left);
    }

    // Widest line the block already holds, in cells: a justified line has to
    // land on the same edge as the widest of them, which is not always the
    // shared bubble width.
    function linesFloor(lines) {
        const smallFactor = Number(model.smallRatio) || 0.78;
        let floor = 0;

        for (let i = 0; i < lines.length; i++) {
            const rawText = String(lines[i]);

            // A structured chart line carries JSON after its control marker:
            // its visible width is the reserved cell count before the colon,
            // never the payload characters.
            if (rawText.startsWith(chartMark)) {
                const separator = rawText.indexOf(":", chartMark.length);
                const chartWidth = separator > 0 ? Number(rawText.slice(chartMark.length, separator)) : 0;

                floor = Math.max(floor, Number.isFinite(chartWidth) ? Math.max(0, chartWidth) : 0);
                continue;
            }

            const text = rawText;
            let cells = 0;
            let small = false;
            let inPid = false;
            let skipAction = false;

            for (let j = 0; j < text.length; j++) {
                const code = text.charCodeAt(j);

                // The hidden action key sits between E006 and E007 as plain
                // characters; skip the whole payload, not just its markers.
                if (code === 0xE006) {
                    skipAction = true;
                    continue;
                }

                if (code === 0xE007) {
                    skipAction = false;
                    continue;
                }

                if (skipAction) {
                    continue;
                }

                if (code === 0x0006) {
                    small = true;
                    continue;
                }

                if (code === 0x0007) {
                    small = false;
                    continue;
                }

                if (code === 0xE000) {
                    inPid = true;
                    continue;
                }

                if (code === 0xE001) {
                    inPid = false;
                    continue;
                }

                // An icon is an astral character (a surrogate pair) but one
                // cell: a raw .length would count it twice and push every
                // justified line one column past the bubble edge.
                if (code >= 0xD800 && code <= 0xDBFF && j + 1 < text.length) {
                    const next = text.charCodeAt(j + 1);

                    if (next >= 0xDC00 && next <= 0xDFFF) {
                        cells += small && !inPid ? smallFactor : 1;
                        j++;
                        continue;
                    }
                }

                // Skip control markers and the private-use run markers (PID
                // E000/E001, mountpoint E002/E003, graph legend E004/E005,
                // hidden action E006/E007, link E008/E009, italic row E00A):
                // none is a visible cell.
                if (code < 0x0020 || (code >= 0xE000 && code <= 0xE00A)) {
                    continue;
                }

                // Small runs draw at smallRatio of a cell; the PID span is
                // drawn at the body size, so its characters are whole cells.
                cells += small && !inPid ? smallFactor : 1;
            }

            floor = Math.max(floor, Math.ceil(cells));
        }

        return floor;
    }

    // Two cells on one line, the left one flush left and the right one flush
    // right: a desktop bubble shares its width with the stack, so the data
    // columns follow the bubble edges instead of hugging the text. The bar
    // tooltip has no shared width (blockWidthChars 0) and keeps its compact
    // separator.
    function spreadCells(left, right, floorWidth, minGap) {
        // A small run draws narrower than a cell: count it at its drawn ratio,
        // or a right part placed in small starts too far left and stops short
        // of the edge it is meant to meet.
        const plain = function (text) {
            return visibleCells(text);
        };
        // The block is as wide as its widest line, not always as wide as the
        // shared bubble width: another line (the IO row) can be wider, and the
        // grid has to land on the same edge.
        const gapMin = Math.max(1, Math.round(Number(minGap) || 3));
        const target = Math.max(plain(left) + gapMin + plain(right), Number(model.blockWidthChars) || 0, Number(floorWidth) || 0);
        const gap = Math.max(gapMin, Math.round(target - plain(left) - plain(right)));

        return left + " ".repeat(gap) + right;
    }

    // Three cells on one line: the first at the left edge, the second centred,
    // the third at the right edge. The target is the shared desktop width or
    // the widest existing line of the bar tooltip.
    function spreadThree(left, middle, right, targetWidth) {
        const plain = function (text) {
            return text.replace(/[\u0001-\u001F]/g, "").replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]/g, "_").length;
        };
        const l = plain(left);
        const m = plain(middle);
        const r = plain(right);
        const target = Math.max(Number(targetWidth) || 0, l + m + r + 6);
        const rightStart = target - r;
        const middleStart = Math.max(l + 2, Math.min(Math.round((target - m) / 2), rightStart - m - 2));

        return left + " ".repeat(middleStart - l) + middle + " ".repeat(rightStart - middleStart - m) + right;
    }

    function coreEntry(label, value, labelWidth, frequency, frequencyWidth) {
        const percent = Math.max(0, Math.min(100, Math.round(Number(value) || 0)));
        const name = String(label).padStart(labelWidth || 2, "0");
        // The desktop bubble dims the core number: the reading is what matters,
        // the number only marks the column. The bar keeps its plain grid.
        const nameText = labelRun(name);
        let entry = nameText + " →" + coreValueMark + String(percent).padStart(3, " ") + "%" + coreValueEndMark;

        if (frequencyWidth > 0) {
            const mhz = Number(frequency);
            const text = Number.isFinite(mhz) && mhz > 0 ? String(Math.round(mhz)).padStart(frequencyWidth) : "--".padStart(frequencyWidth);

            // No parentheses: two spaces then the MHz value, right-aligned in
            // a shared field so the "MHz" column stays put on every core. The
            // clock is secondary information, so it is drawn dimmer.
            entry += "  " + text + " MHz";
        }

        return entry;
    }

    // "original -> <zip icon> compressed (ratio)", starting at the left edge
    // of the tooltip. Both sizes keep a 9-character field so the arrow, the
    // icon and the ratio stay in their columns when a value grows.
    // Sensor labels often end with "Temp"/"Temperature", which the value
    // column already says in °C. Drop that word (and a leading one), but keep
    // the raw label when nothing meaningful is left ("temp", "temp1").
    // Under 1 MiB a zram/zswap figure is noise: the tooltip reports 0 instead
    // of "0.4 MiB", and the row is treated as empty.
    function compressionLine(originalKb, compressedKb, width) {
        const original = Yassm.Format.snapSwapKb(originalKb);
        const compressed = Yassm.Format.snapSwapKb(compressedKb);
        const ratio = compressed > 0 ? original / compressed : 0;
        const left = Yassm.Format.formatKib(original).padEnd(9, " ") + " →  " + ctx.iconZip + " " + Yassm.Format.formatKib(compressed).padStart(9, " ");
        const right = ratio > 0 ? "(" + ratio.toFixed(2) + ":1)" : "";
        const target = Number(width) || 0;
        // With a target, the ratio ends on the same column as the swap table's
        // percentages; without one, the line keeps its natural one-space gap.
        const gap = right !== "" ? Math.max(1, target > 0 ? target - visibleCells(left) - visibleCells(right) : 1) : 0;

        return left + " ".repeat(gap) + right;
    }

    function batteryStateLabel(status) {
        switch (status) {
        case "Charging":
            return Yassm.I18n.t("battery.charging");
        case "Discharging":
            return Yassm.I18n.t("battery.discharging");
        case "Full":
            return Yassm.I18n.t("battery.full");
        case "Not charging":
            return Yassm.I18n.t("battery.not_charging");
        case "Empty":
            return Yassm.I18n.t("battery.empty");
        case "Pending charge":
            return Yassm.I18n.t("battery.pending_charge");
        case "Pending discharge":
            return Yassm.I18n.t("battery.pending_discharge");
        case "Unknown":
            return Yassm.I18n.t("battery.unknown");
        default:
            return safeText(status || Yassm.I18n.t("battery.unknown"));
        }
    }

    function installAgeDays() {
        const epoch = Yassm.SystemMetrics.installEpoch;

        if (!(epoch > 0)) {
            return -1;
        }

        return Math.max(0, Math.floor((Date.now() / 1000 - epoch) / 86400));
    }

    function formatInstallAge(days) {
        return days + " " + Yassm.I18n.plural("uptime.days", days);
    }

    // A systemd count of -1 means the scope could not be read: draw a dash in
    // the numeric column instead of a false zero.
    function systemdCountText(value) {
        const number = Number(value);

        return Number.isFinite(number) && number >= 0 ? String(Math.round(number)) : "--";
    }

    // Wrap a finished tooltip line in the dim markers when it carries no
    // usable reading (zeros, a "--" placeholder): the row should recede
    // instead of looking like a measurement.
    function pressureLine(ten, sixty, threeHundred, width) {
        const labels = ["10s", "60s", "300s"];
        const values = [ten, sixty, threeHundred].map(function (value) {
            return Number(value || 0).toFixed(1) + "%";
        });
        // Fixed fields: PSI values never shift when a digit appears. Like
        // the usage split, each interval stays next to its value and the
        // three pairs spread across the row.
        const valueWidth = 6;
        const cells = labels.map(function (label, index) {
            return headerMark + label + headerEndMark + " " + values[index].padStart(valueWidth);
        });

        return spreadThree(cells[0], cells[1], cells[2], width);
    }

    function pressureRows(someTen, someSixty, someThreeHundred, fullTen, fullSixty, fullThreeHundred, wide, width) {
        const labels = ["10s", "60s", "300s"];
        const some = [someTen, someSixty, someThreeHundred].map(function (value) {
            return Number(value || 0).toFixed(1) + "%";
        });
        const full = [fullTen, fullSixty, fullThreeHundred].map(function (value) {
            return Number(value || 0).toFixed(1) + "%";
        });
        const labelWidth = 4;
        // Fixed columns: PSI values never shift when a digit appears.
        const valueWidth = 6;

        if (wide === true) {
            // DISK and RAM: the three intervals are the columns, some and full
            // the rows. The labels sit at the left edge like the other rows of
            // the bubble; the columns stay one block centred over its width.
            const gap = 2;
            const blockWidth = labels.length * valueWidth + (labels.length - 1) * gap;
            const target = Math.max(Number(width) || 0, labelWidth + 1 + blockWidth);
            const columnStart = Math.max(labelWidth + 1, Math.floor((target - blockWidth) / 2));
            const row = function (label, values) {
                return label.padEnd(columnStart) + values.map(function (value) {
                    return value.padStart(valueWidth);
                }).join(" ".repeat(gap));
            };
            const head = "".padEnd(columnStart) + labels.map(function (label) {
                return headerMark + label.padStart(valueWidth) + headerEndMark;
            }).join(" ".repeat(gap));
            const someLine = row(Yassm.I18n.t("psi.some"), some);
            const fullLine = row(Yassm.I18n.t("psi.full"), full);
            return [head, someLine, fullLine];
        }

        const lines = ["".padEnd(labelWidth) + "  "
            + headerMark + Yassm.I18n.t("psi.some").padStart(valueWidth) + headerEndMark + "  "
            + headerMark + Yassm.I18n.t("psi.full").padStart(valueWidth) + headerEndMark];

        for (let i = 0; i < labels.length; i++) {
            const line = labelRun(labels[i].padStart(labelWidth)) + "  " + some[i].padStart(valueWidth) + "  " + full[i].padStart(valueWidth);

            lines.push(line);
        }

        return lines;
    }

    // minWidth reserves room for a line that only shows up once its data
    // arrives (the owner split needs two CPU samples), so the bubble opens at
    // its final width instead of growing a second later.
    function tooltipBlock(title, body, minWidth) {
        const raw = body.split("\n");
        // Compact leaves no empty line between a section and the one above it.
        const lines = ctx.compact === true ? raw.filter(function (line) { return line !== ""; }) : raw;

        let width = Math.max(visibleCells(title), Number(minWidth) || 0, Number(model.blockWidthChars) || 0);

        for (let i = 0; i < lines.length; i++) {
            width = Math.max(width, visibleCells(lines[i]));
        }

        // Every graph block reserves the margins the ruler labels need, so
        // the bar tooltips and the desktop bubbles draw the same ruler: five
        // even steps with "-Nm" and "0" at the block's edges, never a
        // different ruler because the bubble happens to be narrower. The plot
        // keeps its own width; only the block grows. A longer 10/15-minute
        // label adds the two cells it needs (one per margin).
        const rulerMargin = rulerMarginChars();

        for (let i = 0; i < lines.length; i++) {
            if (lines[i].indexOf("╵") < 0 && lines[i].indexOf(rulerMark) < 0) {
                continue;
            }

            const axisText = lines[i].replace(rulerMark, "").replace(axisMark, "").replace(axisEndMark, "");
            const graphWidth = visibleCells(axisText);

            width = Math.max(width, graphWidth + rulerMargin);
        }

        // A small run draws narrower than one cell per character, so a line
        // can be 48.46 cells wide. The ruler builds arrays from this width:
        // round up once, or the block would be sized below its own content
        // and the ruler arrays would get a fractional length.
        width = Math.ceil(width);

        function padLine(line) {
            // NBSP padding keeps every line the same width, so the bar's
            // centered Text lines up their left edges in a monospace font.
            const visible = visibleCells(line);

            // A right-aligned line carries its own placement: padding it would
            // push the text away from the edge it must reach.
            if (line.startsWith(rightMark)) {
                return line;
            }

            // A chart line carries JSON after a control marker: any trailing
            // padding would corrupt the payload (the chart fills the width by
            // itself).
            if (line.startsWith(chartMark)) {
                return line;
            }

            if (line.startsWith(centeredMark) || line.startsWith(plotMark)) {
                const body = line.slice(1);
                const prefix = line.startsWith(plotMark) ? plotMark : centeredMark;

                // Section titles become a dim rule across the bubble, like the
                // alerts report's sections. The graph rows (braille) and its
                // axis stay centred: they are the plot, not a title.
                const plotted = line.startsWith(plotMark) || body.indexOf(rulerMark) >= 0 || body.startsWith(axisMark) || body.startsWith(legendMark) || /^[\u2800-\u28FF]/.test(body);

                if (body.indexOf(rulerMark) >= 0 || body.indexOf("╵") >= 0) {
                    const mirror = body.indexOf(rulerMark) >= 0;
                    const axisText = body.replace(rulerMark, "").replace(axisMark, "").replace(axisEndMark, "");
                    const graphWidth = visibleCells(axisText);
                    const head = prefix + (mirror ? rulerMark : "") + axisMark;

                    // The block reserves the margins the labels need (the
                    // pre-pass guarantees it); the ruler keeps one clean
                    // tick per fifth, ends included. The fallback below only
                    // catches a line the pre-pass could not measure.
                    if (width - graphWidth >= 8) {
                        const ruler = new Array(width).fill(" ");
                        const offset = Math.floor((width - graphWidth) / 2);
                        // The test harness has no sampler: fall back to the
                        // default five-minute window there.
                        const sampler = Yassm.SystemMetrics;
                        const historySeconds = sampler && Number(sampler.historySeconds) > 0 ? Number(sampler.historySeconds) : 300;
                        const leftLabel = "-" + Math.round(historySeconds / 60) + "m";

                        // Ticks stay aligned with the plot columns above. The
                        // time labels sit beside the first and last tick with
                        // exactly one space, instead of at the block margins.
                        for (let i = 0; i < axisText.length; i++) {
                            if (axisText[i] !== " " && offset + i < width) {
                                ruler[offset + i] = axisText[i];
                            }
                        }

                        const leftStart = offset - 1 - leftLabel.length;

                        if (leftStart >= 0) {
                            for (let i = 0; i < leftLabel.length; i++) {
                                ruler[leftStart + i] = leftLabel[i];
                            }
                        }

                        const rightStart = offset + graphWidth + 1;

                        if (rightStart < width) {
                            ruler[rightStart] = "0";
                        }

                        return head + ruler.join("") + axisEndMark;
                    }

                    const indent = Math.max(0, Math.floor((width - graphWidth) / 2));
                    const rightPad = Math.max(0, Math.round(width - indent - graphWidth));

                    return head + "\u00A0".repeat(indent) + graphRuler(graphWidth) + "\u00A0".repeat(rightPad) + axisEndMark;
                }

                // The scale and the window peak are anchored to the block's
                // margins, not to the plot: the scale starts at the left edge,
                // `max …` ends at the right one, and either may run over the
                // graph when the labels are long. The block width is unchanged.
                if (body.indexOf(axisMark) >= 0 || body.indexOf(legendMark) >= 0) {
                    const legend = body.indexOf(legendMark) >= 0;
                    const mark = legend ? legendMark : axisMark;
                    const endMark = legend ? legendEndMark : axisEndMark;
                    const axisText = body.replace(axisMark, "").replace(axisEndMark, "").replace(legendMark, "").replace(legendEndMark, "");
                    const at = axisText.lastIndexOf("max");

                    if (at > 0) {
                        const scale = axisText.slice(0, at).replace(/\s+$/, "");
                        const peak = axisText.slice(at);

                        if (scale !== "" && width >= scale.length + 1 + peak.length) {
                            return prefix + mark + scale.padEnd(Math.max(scale.length + 1, width - peak.length)) + peak + endMark;
                        }
                    }

                    if (axisText !== "" && width >= axisText.length) {
                        return prefix + mark + axisText.padEnd(width) + endMark;
                    }
                }

                if (ctx.sectionRuleStyle !== "none" && !plotted && width - visible >= 4) {
                    const ruleChar = sectionRuleChar();
                    const rule = Math.max(0, Math.round(width - visible - 2));
                    const left = Math.floor(rule / 2);
                    const right = rule - left;
                    const before = left > 0 ? faintMark + ruleChar.repeat(left) + faintEndMark + " " : "";
                    const after = right > 0 ? " " + faintMark + ruleChar.repeat(right) + faintEndMark : "";

                    return prefix + normalMark + before + body + after + normalEndMark;
                }

                const indent = Math.max(0, Math.floor((width - visible) / 2));
                const rightPad = Math.max(0, Math.round(width - indent - visible));

                return prefix + "\u00A0".repeat(indent) + body + "\u00A0".repeat(rightPad);
            }

            const padding = Math.max(0, Math.round(width - visible));

            return line + "\u00A0".repeat(padding);
        }

        const padded = [padLine(title.toUpperCase())];

        for (let i = 0; i < lines.length; i++) {
            padded.push(padLine(lines[i]));
        }

        return padded.join("\n");
    }

    function mountsTooltip(withProcesses, context, segment) {
        const ctx = context || model.ctx;
        const direction = segment === "diskRead" ? "read" : segment === "diskWrite" ? "write" : "";
        const diskTitle = direction === "read"
            ? Yassm.I18n.t("title.disk") + " R"
            : direction === "write"
                ? Yassm.I18n.t("title.disk") + " W"
                : Yassm.I18n.t("title.disk");

        if (withProcesses === undefined) {
            withProcesses = true;
        }

        const local = Yassm.SystemMetrics.mounts || [];
        const network = Yassm.SystemMetrics.networkMounts || [];
        const selected = ctx.mounts || ({});
        const mounts = local.concat(network).filter(function (entry) {
            return entry.target === "/" || selected[entry.target] === true;
        }).sort(function (left, right) {
            return left.target < right.target ? -1 : (left.target > right.target ? 1 : 0);
        });

        if (mounts.length === 0) {
            return tooltipBlock(diskTitle, Yassm.I18n.t("common.unavailable"));
        }

        let targetWidth = 0;
        let usedWidth = 0;
        let totalWidth = 0;
        let percentWidth = 0;
        const rows = [];

        for (let i = 0; i < mounts.length; i++) {
            const target = safeText(mounts[i].target);
            const totalBytes = Number(mounts[i].totalBytes) || 0;
            const usedBytes = Number(mounts[i].usedBytes) || 0;
            // The unit follows the mount, not a fixed GiB scale: /boot is one
            // GiB, and "0/1 GiB" said nothing. Small filesystems keep their
            // detail in MiB (or KiB), large ones stay in integers. A TiB-sized
            // mount keeps GiB when its used share would round to zero, so a
            // 1 GiB file on a 1 TiB disk does not read 0/1 TiB.
            const useKib = totalBytes > 0 && totalBytes < 1048576;
            const useMib = totalBytes >= 1048576 && totalBytes < 10 * 1073741824;
            const useTib = totalBytes >= 1099511627776 && (usedBytes === 0 || usedBytes >= 0.05 * 1099511627776);
            const divisor = useKib ? 1024 : (useMib ? 1048576 : (useTib ? 1099511627776 : 1073741824));
            const unit = useKib ? "KiB" : (useMib ? "MiB" : (useTib ? "TiB" : "GiB"));
            const usedValue = String(Yassm.Format.roundSize(usedBytes / divisor, unit));
            const totalValue = String(Yassm.Format.roundSize(totalBytes / divisor, unit));
            const percent = "(" + Yassm.Format.roundToTen(mounts[i].percent) + "%)";

            targetWidth = Math.max(targetWidth, target.length);
            usedWidth = Math.max(usedWidth, usedValue.length + 1 + unit.length);
            totalWidth = Math.max(totalWidth, totalValue.length + 1 + unit.length);
            percentWidth = Math.max(percentWidth, percent.length);
            rows.push({
                target: target,
                usedValue: usedValue,
                totalValue: totalValue,
                unit: unit,
                percent: percent
            });
        }

        const metrics = Yassm.SystemMetrics;
        const usage = [centeredMark + ctx.iconDisk + " " + Yassm.I18n.t("head.usage")];
        // The process rows are the widest part of the extended bar tooltip: the
        // IO and usage values right-align on that width (and on the graph,
        // whichever is wider), so no row stops short of the block edge. DISK
        // uses the same PID / Process / value / User grid as CPU and RAM.
        const diskRows = limitedProcessRows(ctx.processMode === "app" ? (ctx.diskApps || []) : (ctx.diskProcesses || []), ctx);
        const diskTable = withProcesses ? diskProcessTable(diskRows, ctx, direction) : null;
        const processWidth = diskTable ? diskTable.rowWidth : 0;
        const usageNatural = targetWidth + 2 + usedWidth + 3 + totalWidth + 1 + percentWidth;
        const usageFloor = Math.max(usageNatural, graphBlockWidth(), ctx.showExtended && withProcesses ? processWidth : 0, Number(ctx.mountsWidth) || 0);
        const diskDeviceRows = [];
        const diskLabelWidth = Math.max(Yassm.I18n.t("row.disk").length, Yassm.I18n.t("row.total").length);
        const diskBusyWidth = Math.max(4, Yassm.I18n.t("row.busy").length);
        let diskNameWidth = diskLabelWidth;
        let diskDeviceWidth = 0;
        const diskRateWidth = 12;
        const showRead = direction !== "write";
        const showWrite = direction !== "read";
        const diskBlockWidth = (showRead ? diskRateWidth + 2 : 0) + (showWrite ? diskRateWidth + 2 : 0) + diskBusyWidth;

        if (ctx.showExtended) {
            const devices = metrics.diskIoDevices || [];

            for (let i = 0; i < devices.length; i++) {
                const name = safeText(devices[i].name);

                diskNameWidth = Math.max(diskNameWidth, name.length);
                diskDeviceRows.push({
                    name: name,
                    read: Yassm.Format.formatRateField(devices[i].readKib),
                    write: Yassm.Format.formatRateField(devices[i].writeKib),
                    busy: String(Math.max(0, Math.min(100, Math.round(Number(devices[i].busyPercent) || 0)))).padStart(3, " ") + "%"
                });
            }

            diskDeviceWidth = diskNameWidth + 1 + diskBlockWidth;
        }

        // One target for the disk table, the mount rows and the pressure
        // table: the bubble's shared width, or the widest row when it is
        // larger.
        const diskFloor = Math.max(
            usageFloor,
            Number(blockWidthChars) || 0,
            diskDeviceWidth
        );
        const diskTableTarget = Math.max(diskFloor, diskNameWidth + 1 + diskBlockWidth);
        const diskColumnStart = Math.max(diskNameWidth + 1, diskTableTarget - diskBlockWidth);
        const mountValueGroup = function (row) {
            const used = row.usedValue + " " + row.unit;
            const total = row.totalValue + " " + row.unit;

            return used.padStart(usedWidth) + " / " + total.padStart(totalWidth) + " " + row.percent.padStart(percentWidth);
        };

        if (ctx.desktop === true) {
            // Two columns on the desktop bubble, extended or not, as many rows
            // as the mounts need. The percentage and the repeated unit go: the
            // cell carries "used/total GiB", which is what lets two mounts
            // share a line under the 450 px cap.
            const pair = function (index) {
                return rows[index].usedValue + "/" + rows[index].totalValue;
            };
            // The pair is one field, measured on the values alone: the widths
            // above hold the " unit" suffix each cell carries once.
            let pairWidth = 0;

            for (let i = 0; i < rows.length; i++) {
                pairWidth = Math.max(pairWidth, pair(i).length);
            }

            // A desktop pair has no room for a long network path: keep the
            // last component and mark the parents with the ellipsis glyph
            // (so /boot/efi reads /…/efi and /media/NAS reads /…/NAS). Cap the
            // result at nine cells.
            const nameCap = 9;
            const desktopName = function (target) {
                const parts = String(target).split("/").filter(function (part) {
                    return part !== "";
                });
                const short = parts.length > 1 ? "/…/" + parts[parts.length - 1] : String(target);

                return short.length > nameCap ? short.slice(0, nameCap - 1) + "…" : short;
            };
            let desktopTargetWidth = 0;

            for (let i = 0; i < rows.length; i++) {
                desktopTargetWidth = Math.max(desktopTargetWidth, desktopName(rows[i].target).length);
            }

            const cell = function (index) {
                return labelRun(desktopName(rows[index].target).padEnd(desktopTargetWidth)) + "  " + pair(index).padStart(pairWidth) + " " + rows[index].unit;
            };

            for (let i = 0; i < mounts.length; i += 2) {
                const left = cell(i);

                // The mount pair keeps one space between its two cells: the
                // path and unit already separate them, and the column drops
                // from 47 to 45 with that one cell per side.
                usage.push(i + 1 < mounts.length ? spreadCells(left, cell(i + 1), 0, 1) : left);
            }
        } else {
            // Bar tooltip: the mount at the left edge, the group on the same
            // column as the IO rates and the pressure table. The mountpoint
            // is a clickable run in a frozen tooltip.
            for (let i = 0; i < rows.length; i++) {
                usage.push(spreadCells(mountRun(rows[i].target), mountValueGroup(rows[i]), diskFloor));
            }
        }

        // Rates first: they are the live reading, the mount table is the slow
        // reference below it.
        const lines = [];

        // A split direction carries its own live reading like a split NET
        // segment; the merged and desktop views keep the R/W columns below.
        if (direction !== "") {
            const reading = direction === "read" ? metrics.diskReadKib : metrics.diskWriteKib;
            const mark = direction === "read" ? "R" : "W";

            lines.push(mark + " " + Yassm.Format.formatRateField(reading));
        }

        if (ctx.showExtended) {
            const diskLine = function (name, read, write, busy) {
                let line = labelRun(String(name).padEnd(diskColumnStart));

                if (showRead) {
                    line += String(read).padStart(diskRateWidth) + "  ";
                }

                if (showWrite) {
                    line += String(write).padStart(diskRateWidth) + "  ";
                }

                return line + String(busy).padStart(diskBusyWidth);
            };
            let diskHeader = headerMark + Yassm.I18n.t("row.disk").padEnd(diskColumnStart);

            if (showRead) {
                diskHeader += "R".padStart(diskRateWidth) + "  ";
            }

            if (showWrite) {
                diskHeader += "W".padStart(diskRateWidth) + "  ";
            }

            diskHeader += Yassm.I18n.t("row.busy").padStart(diskBusyWidth) + headerEndMark;

            lines.push(centeredMark + ctx.iconDisk + " " + Yassm.I18n.t("head.disks"));
            lines.push(diskHeader);

            for (let i = 0; i < diskDeviceRows.length; i++) {
                lines.push(diskLine(diskDeviceRows[i].name, diskDeviceRows[i].read, diskDeviceRows[i].write, diskDeviceRows[i].busy));
            }

            if (diskDeviceRows.length !== 1) {
                lines.push(diskLine(Yassm.I18n.t("row.total"), Yassm.Format.formatRateField(metrics.diskReadKib), Yassm.Format.formatRateField(metrics.diskWriteKib), ""));
            }

            lines.push("");
        }

        for (let i = 0; i < usage.length; i++) {
            lines.push(usage[i]);
        }

        if (ctx.showExtended) {
            lines.push("");
            lines.push(centeredMark + ctx.iconLoadHigh + " " + Yassm.I18n.t("head.pressure"));

            const pressure = pressureRows(metrics.ioPressure10, metrics.ioPressure60, metrics.ioPressure300, metrics.ioPressureFull10, metrics.ioPressureFull60, metrics.ioPressureFull300, true, diskFloor);

            for (let i = 0; i < pressure.length; i++) {
                lines.push(pressure[i]);
            }

            if (withProcesses) {
                const diskTableFloor = Math.max(diskFloor, diskTable.rowWidth, linesFloor(lines));

                lines.push("");
                lines.push(centeredMark + ctx.iconProc + " " + Yassm.I18n.t("head.proc_user"));
                const diskRateWidth = ctx.desktop === true ? 11 : 12;
                const diskValueHeader = direction === "read"
                    ? "R".padStart(diskRateWidth)
                    : direction === "write"
                        ? "W".padStart(diskRateWidth)
                        : "R".padStart(diskRateWidth) + "  " + "W".padStart(diskRateWidth);

                appendTableHeader(lines, diskTable, diskTable.nameWidth, diskTable.valueWidth, diskValueHeader, diskTableFloor);

                if (diskTable.rows.length === 0) {
                    // Keep the row width so the bubble does not shrink when the
                    // last active process goes idle. Non-breaking spaces are not
                    // trimmed from the end of the line. Dimmed like the kernel
                    // row: there is nothing to report right now.
                    const empty = Yassm.I18n.t("common.no_io");
                    const blank = "\u00A0";

                    lines.push(pidField(0, diskTable.pidWidth) + "  " + smallMark + empty + blank.repeat(Math.max(0, diskTable.nameWidth - empty.length)) + smallEndMark
                        + "  " + blank.repeat(diskTable.valueWidth) + "  " + blank.repeat(diskTable.ownerWidth));
                } else {
                    appendTableRows(lines, diskTable, diskTable.nameWidth, diskTable.valueWidth, diskTableFloor);
                }
            }
        }

        // Throughput graph: a rate has no 0-100 % meaning and is bursty, so
        // it is drawn on a logarithmic scale unless the user asks for linear
        // (see brailleGraph).
        // The plain "trend" label: the title already says this is I/O, and the
        // section arrow sits next to the plot it describes.
        const graphHistory = direction === "write"
            ? (Yassm.SystemMetrics.diskWriteHistory || [])
            : (Yassm.SystemMetrics.diskReadHistory || []);
        const graphOther = direction === "" ? (Yassm.SystemMetrics.diskWriteHistory || []) : undefined;
        const graphMirror = direction === "" && ctx.diskPlot === "mirror";

        insertGraph(lines, 0, graphHistory, Yassm.I18n.t("title.disk"), 0, ctx.diskRateScale !== "linear", graphOther, undefined, undefined, "rate", undefined, graphMirror, ["W", "R"], Math.max(diskFloor, graphBlockWidth()));

        // Fixed width: reserved from the last full build, so the first frame
        // of a fresh shell is already as wide as the rows that follow.
        const visible = function (text) {
            return visibleCells(text);
        };
        let width = visible(diskTitle);

        for (let i = 0; i < lines.length; i++) {
            width = Math.max(width, visible(lines[i]));
        }

        // Reserve a network row before it can be listed: a selected NAS that
        // is currently down must not make the bubble grow when it comes back.
        const selectedMounts = ctx.mounts || ({});

        for (const target in selectedMounts) {
            if (target !== "/" && selectedMounts[target] === true) {
                width = Math.max(width, visible(safeText(target)) + 30);
            }
        }

        // Written outside the tooltip evaluation: assigning it here made Qt
        // report a binding loop on tooltipContent (one warning per start).
        if (ctx.desktop !== true && ctx.mountsWidth !== width) {
            Qt.callLater(function () {
                ctx.setMountsWidth(width);
            });
        }

        return tooltipBlock(diskTitle, lines.join("\n"), ctx.mountsWidth);
    }

    // The rows of the Swap bubble, shared by the Swap tooltip and the optional
    // swap section of the RAM tooltip. Without headings they fold under one
    // "Swap" title: no devices/zram/zswap titles, and every pool row carries
    // its own name so two compression lines stay apart.
    function swapRows(ctx, extended, withHeadings, floorWidth) {
        const metrics = Yassm.SystemMetrics;
        const devices = metrics.swapDevices || [];
        const totalPercent = metrics.swapTotalKb > 0 ? Math.round(100 * metrics.swapUsedKb / metrics.swapTotalKb) : 0;
        const lines = [];
        // A reading that rounds to zero GiB is a bare 0: "0 GiB" reads like a
        // measurement of nothing, and a tiny zram usage is not one.
        const swapSize = function (kib) {
            const text = Yassm.Format.formatKibAsGib(kib);

            return Number(String(text).replace(" GiB", "")) === 0 ? "0" : text;
        };
        // The caller can hand over the width the bubble will take: the RAM
        // bubble also holds the process table, which is wider than the graph,
        // and the swap values have to land on that same right edge. A graph
        // block also reserves its ruler margins, so a justified row targets
        // the whole bubble width, not just the plot.
        const floor = Math.max(Number(floorWidth) || 0, Number(blockWidthChars) || 0, graphBlockWidth());
        let swapTable = 0;

        if (extended && devices.length > 0) {
            let nameWidth = 0;
            let usedWidth = 0;
            let totalWidth = 0;
            let percentWidth = 0;
            const rows = [];

            for (let i = 0; i < devices.length; i++) {
                const device = devices[i];
                const name = safeText(device.name);
                // Zero is written as a bare 0: a unit on nothing adds width
                // without a reading.
                const usedText = swapSize(device.usedKb);
                const totalText = swapSize(device.sizeKb);
                const percent = device.sizeKb > 0 ? Math.round(100 * device.usedKb / device.sizeKb) : 0;

                nameWidth = Math.max(nameWidth, name.length);
                usedWidth = Math.max(usedWidth, usedText.length);
                totalWidth = Math.max(totalWidth, totalText.length);
                percentWidth = Math.max(percentWidth, String(percent).length);
                rows.push({
                    name: name,
                    used: usedText,
                    total: totalText,
                    percent: String(percent)
                });
            }

            if (withHeadings) {
                lines.push(centeredMark + ctx.iconSwap + " " + Yassm.I18n.t("head.devices"));
            }

            // Both surfaces justify the value group on the right edge;
            // the desktop keeps its colon after the name column.
            const valueGroup = function (row) {
                return row.used.padStart(usedWidth) + " / " + row.total.padStart(totalWidth) + " (" + row.percent.padStart(percentWidth) + "%)";
            };
            swapTable = Math.max(floor, linesFloor(lines));

            for (let i = 0; i < rows.length; i++) {
                swapTable = Math.max(swapTable, rows[i].name.length + 3 + valueGroup(rows[i]).length);
            }

            for (let i = 0; i < rows.length; i++) {
                lines.push(spreadCells(rows[i].name, valueGroup(rows[i]), swapTable));
            }
        } else {
            const usedText = swapSize(metrics.swapUsedKb);
            const totalText = swapSize(metrics.swapTotalKb);
            const usage = usedText + " / " + totalText + " (" + totalPercent + "%)";
            const cells = [];

            // The default view has a second column: it reports the
            // compression pools, which otherwise only the extended view
            // shows. A pool is named even while empty, and carries the RAM
            // it currently occupies once it holds more than noise; zram and
            // zswap can both be in use.
            // Only the default view takes the column: with extended data
            // the bubble lists the pools the same way the bar tooltip does.
            if (!extended) {
                const poolBadge = function (label, kib) {
                    const value = Yassm.Format.snapSwapKb(kib);

                    return value > 0 ? label + " (" + Yassm.Format.formatKib(value) + ")" : label;
                };
                let hasZram = false;
                let zramRamKb = 0;

                for (let i = 0; i < devices.length; i++) {
                    if (!devices[i].zram) {
                        continue;
                    }

                    hasZram = true;
                    const base = safeText(devices[i].name.split("/").pop());
                    const stats = metrics.zramStats ? metrics.zramStats[base] : null;

                    if (stats) {
                        zramRamKb += Number(stats.memKb) || 0;
                    }
                }

                if (hasZram) {
                    cells.push(poolBadge(Yassm.I18n.t("head.zram"), zramRamKb));
                }

                if (metrics.hasZswap) {
                    cells.push(poolBadge(Yassm.I18n.t("head.zswap"), metrics.zswapCompressedKb));
                }
            }

            if (cells.length > 0) {
                // The badge ends on the bubble edge, graph ruler margins
                // included. It is context, not a reading: the small type on
                // both surfaces, like the note lines and the bar tooltip.
                const swapFloor = Math.max(linesFloor(lines), floor);
                const badges = smallMark + cells.join("  ") + smallEndMark;

                lines.push(spreadCells(usage, badges, swapFloor));
            } else {
                lines.push(usage);
            }
        }

        if (!extended) {
            return lines;
        }

        const zramEntries = [];
        let zramDevices = 0;

        for (let i = 0; i < devices.length; i++) {
            const device = devices[i];

            if (!device.zram) {
                continue;
            }

            const base = safeText(device.name.split("/").pop());
            const stats = metrics.zramStats ? metrics.zramStats[base] : null;

            if (!stats) {
                continue;
            }

            zramDevices++;

            // Under 1 MiB means nothing is really stored: the row is not
            // worth a line, and the section says "Empty" instead.
            if (!(Yassm.Format.snapSwapKb(stats.compressedKb) > 0)) {
                continue;
            }

            // Same shape as zswap. mem_used_total is what the device
            // really costs in RAM and is within a few percent of the
            // compressed size, so it stands in for it.
            zramEntries.push({
                name: base,
                originalKb: stats.originalKb,
                compressedKb: stats.memKb
            });
        }

        // The compression summaries close on the bubble's right edge: on
        // the desktop the bubble may be shared wider than this table, so
        // the shared block width wins over the table's own column.
        const swapLineWidth = Math.max(swapTable, floor, linesFloor(lines));

        if (zramEntries.length > 0) {
            if (withHeadings) {
                lines.push("");
                lines.push(centeredMark + ctx.iconMemory + " " + Yassm.I18n.t("head.zram"));
            }

            for (let i = 0; i < zramEntries.length; i++) {
                // With a single zram inside its own section the name adds
                // nothing; under the shared section every row needs it.
                const prefix = withHeadings && zramEntries.length === 1 ? "" : zramEntries[i].name + "  ";
                const width = Math.max(1, swapLineWidth - prefix.length);

                lines.push(prefix + compressionLine(zramEntries[i].originalKb, zramEntries[i].compressedKb, width));
            }
        } else if (zramDevices > 0 && withHeadings) {
            lines.push("");
            lines.push(centeredMark + ctx.iconMemory + " " + Yassm.I18n.t("head.zram"));
            lines.push(smallMark + Yassm.I18n.t("swap.empty") + smallEndMark);
        }

        // zswap is enabled: report its data, or a single dimmed "Empty".
        if (metrics.hasZswap) {
            if (withHeadings) {
                lines.push("");
                lines.push(centeredMark + ctx.iconZip + " " + Yassm.I18n.t("head.zswap"));
            }

            if (Yassm.Format.snapSwapKb(metrics.zswapCompressedKb) > 0) {
                const prefix = withHeadings ? "" : Yassm.I18n.t("head.zswap") + "  ";
                const width = Math.max(1, swapLineWidth - prefix.length);

                lines.push(prefix + compressionLine(metrics.zswapOriginalKb, metrics.zswapCompressedKb, width));
            } else if (withHeadings) {
                lines.push(smallMark + Yassm.I18n.t("swap.empty") + smallEndMark);
            }
        }

        return lines;
    }

    // One builder per module, dispatched by key. The shared helpers above
    // (tooltipBlock, insertGraph, processTable, pressureRows, swapRows,
    // mountsTooltip) keep each block itself small and testable.
    function moduleTooltip(key, withProcesses, context) {
        const ctx = context || model.ctx;
        // The desktop widget shows the same content without the process
        // tables: they are the expensive, interactive-only part.
        if (withProcesses === undefined) {
            withProcesses = true;
        }

        if (key === "load") {
            return loadTooltip(withProcesses, ctx);
        }

        if (key === "memory") {
            return memoryTooltip(withProcesses, ctx);
        }

        if (key === "swap") {
            return swapTooltip(withProcesses, ctx);
        }

        if (key === "disk" || key === "diskRead" || key === "diskWrite") {
            return diskTooltip(withProcesses, ctx, key);
        }

        if (key === "cpu") {
            return cpuTooltip(withProcesses, ctx);
        }

        if (key === "gpu") {
            return gpuTooltip(withProcesses, ctx);
        }

        if (key === "net" || key === "netDown" || key === "netUp" || key === "netOffline") {
            return netTooltip(withProcesses, ctx, key);
        }

        if (key === "power") {
            return powerTooltip(withProcesses, ctx);
        }

        if (key === "alerts") {
            return alertsTooltip(withProcesses, ctx);
        }

        if (key === "uptime") {
            return uptimeTooltip(withProcesses, ctx);
        }

        if (key === "packages") {
            return packagesTooltip(withProcesses, ctx);
        }

        if (key === "temp") {
            return tempTooltip(withProcesses, ctx);
        }

        if (key === "settings") {
            const metrics = Yassm.SystemMetrics;
            const version = String(ctx.pluginVersion || "").trim();
            const line = version !== "" ? Yassm.I18n.t("settings.version") + " " + version : Yassm.I18n.t("common.unknown");
            const recording = ctx.recordingEnabled === true ? Yassm.I18n.t("settings.recording_on") : Yassm.I18n.t("settings.recording_off");
            const systemRows = [
                ["kernel", String(metrics.kernelVersion || "").trim()],
                ["omarchy", String(metrics.omarchyVersion || "").trim()],
                ["wayland", String(metrics.waylandVersion || "").trim()],
                ["hyprland", String(metrics.hyprlandVersion || "").trim()],
                ["quickshell", String(metrics.quickshellVersion || "").trim()]
            ];
            let labelWidth = 0;

            metrics.ensureSystemVersions();

            for (let i = 0; i < systemRows.length; i++) {
                labelWidth = Math.max(labelWidth, systemRows[i][0].length);
            }

            const lines = [line, recording, "", centeredMark + Yassm.I18n.t("settings.system")];

            for (let i = 0; i < systemRows.length; i++) {
                lines.push(systemRows[i][0].padEnd(labelWidth) + "  " + (systemRows[i][1] !== "" ? systemRows[i][1] : "--"));
            }

            return tooltipBlock("YASSM", lines.join("\n"));
        }

        return "";
    }

    // Stats section of the LOAD bubble, as a per-metric line graph or the
    // legacy per-minute table (ctx.loadStatsDisplay). In graph mode each
    // selected metric keeps its own auto-scale and colour, with the latest
    // per-minute average at the right; the payload is drawn by TooltipView's
    // StatsChart and its width in cells reserves the final bubble width.
    function loadStatsLines(ctx) {
        if (ctx.loadStats !== true) {
            return [];
        }

        const metrics = Yassm.SystemMetrics;
        const present = ctx.loadStatsModules || {};
        const historySeconds = Number(metrics.historySeconds) > 0 ? Number(metrics.historySeconds) : 300;
        const minutes = Math.max(1, Math.round(historySeconds / 60));
        const fast = Stats.samplesPerMinute(metrics.fastIntervalMs);
        const gpuFast = Stats.samplesPerMinute(metrics.gpuSampleInterval);
        const percent = function (value) {
            return Math.round(value) + "%";
        };
        const temperature = function (value) {
            return Math.round(value) + "°C";
        };
        const power = function (value) {
            return value.toFixed(1) + " W";
        };
        const windowSamples = function (intervalMs) {
            return Math.max(2, Math.round(historySeconds * 1000 / Math.max(250, Number(intervalMs) || 1000)));
        };
        const windowSeries = function (history, samples, transform) {
            const source = Array.isArray(history) ? history : [];
            const length = Math.min(source.length, samples);
            const start = source.length - length;
            const series = [];

            for (let i = 0; i < samples - length; i++) {
                series.push(null);
            }

            for (let i = start; i < source.length; i++) {
                const raw = source[i];
                const value = raw === null || raw === undefined || raw === "" ? NaN : Number(raw);

                if (!Number.isFinite(value)) {
                    series.push(null);
                } else {
                    const scaled = transform ? transform(value) : value;

                    series.push(Math.round(scaled * 100) / 100);
                }
            }

            return series;
        };
        const sumHistories = function (first, second) {
            const left = Array.isArray(first) ? first : [];
            const right = Array.isArray(second) ? second : [];
            const length = Math.max(left.length, right.length);
            const series = [];
            const valueAt = function (values, index) {
                if (index < 0 || index >= values.length) {
                    return NaN;
                }

                const raw = values[index];

                return raw === null || raw === undefined || raw === "" ? NaN : Number(raw);
            };

            for (let i = 0; i < length; i++) {
                const a = valueAt(left, i - (length - left.length));
                const b = valueAt(right, i - (length - right.length));
                const hasA = Number.isFinite(a);
                const hasB = Number.isFinite(b);

                series.push(hasA || hasB ? (hasA ? a : 0) + (hasB ? b : 0) : null);
            }

            return series;
        };
        const fastWindow = windowSamples(metrics.fastIntervalMs);
        const gpuWindow = windowSamples(metrics.gpuSampleInterval);
        const columns = [];

        if (present.load === true) {
            columns.push({
                label: Yassm.I18n.t("title.load"),
                color: "blue",
                format: percent,
                decimals: 0,
                unit: "%",
                values: Stats.minuteAverages(metrics.loadHistory, fast, minutes),
                history: windowSeries(metrics.loadHistory, fastWindow)
            });
        }

        if (present.cpu === true) {
            columns.push({
                label: Yassm.I18n.t("title.cpu"),
                color: "cyan",
                format: percent,
                decimals: 0,
                unit: "%",
                values: Stats.minuteAverages(metrics.cpuHistory, fast, minutes).map(function (value) {
                    return value === null ? null : globalCpuPercent(value);
                }),
                history: windowSeries(metrics.cpuHistory, fastWindow, function (value) {
                    return globalCpuPercent(value);
                })
            });
        }

        if (present.memory === true) {
            columns.push({
                label: Yassm.I18n.t("title.ram"),
                color: "magenta",
                format: percent,
                decimals: 0,
                unit: "%",
                values: Stats.minuteAverages(metrics.memoryHistory, fast, minutes),
                history: windowSeries(metrics.memoryHistory, fastWindow)
            });
        }

        if (present.temp === true) {
            columns.push({
                label: Yassm.I18n.t("graph.temp"),
                color: "orange",
                format: temperature,
                decimals: 0,
                unit: "°C",
                values: Stats.minuteAverages(metrics.tempHistory, fast, minutes),
                history: windowSeries(metrics.tempHistory, fastWindow)
            });
        }

        if (present.gpu === true) {
            columns.push({
                label: Yassm.I18n.t("title.gpu"),
                color: "green",
                format: percent,
                decimals: 0,
                unit: "%",
                values: Stats.minuteAverages(metrics.gpuHistory, gpuFast, minutes),
                history: windowSeries(metrics.gpuHistory, gpuWindow)
            });
        }

        if (present.power === true) {
            const values = metrics.hasPowerRail
                ? Stats.minuteAverages(metrics.systemPowerHistory, fast, minutes)
                : Stats.minuteAverages(metrics.powerOutHistory, fast, minutes, metrics.powerInHistory);
            const history = metrics.hasPowerRail
                ? metrics.systemPowerHistory
                : sumHistories(metrics.powerOutHistory, metrics.powerInHistory);

            columns.push({
                label: Yassm.I18n.t("title.power"),
                color: "yellow",
                format: power,
                decimals: 1,
                unit: " W",
                values: values,
                history: windowSeries(history, fastWindow)
            });
        }

        if (columns.length === 0) {
            return [];
        }

        if (ctx.loadStatsDisplay === "table") {
            const tableRows = [];
            let labelWidth = 0;

            for (let minute = 0; minute < minutes; minute++) {
                const label = "-" + (minute + 1) + "m";
                const cells = [];
                let hasValue = false;

                for (let i = 0; i < columns.length; i++) {
                    const value = columns[i].values[minute];

                    if (value === null || value === undefined) {
                        cells.push(null);
                    } else {
                        cells.push(columns[i].format(value));
                        hasValue = true;
                    }
                }

                if (!hasValue) {
                    break;
                }

                labelWidth = Math.max(labelWidth, label.length);
                tableRows.push({
                    label: label,
                    cells: cells
                });
            }

            if (tableRows.length === 0) {
                return [];
            }

            const widths = [];

            for (let i = 0; i < columns.length; i++) {
                let width = String(columns[i].label).length;

                for (let j = 0; j < tableRows.length; j++) {
                    width = Math.max(width, tableRows[j].cells[i] === null ? 2 : tableRows[j].cells[i].length);
                }

                widths.push(width);
            }

            const gap = "  ";
            const headerCells = [];

            for (let i = 0; i < columns.length; i++) {
                headerCells.push(headerMark + String(columns[i].label).padStart(widths[i]) + headerEndMark);
            }

            const lines = [
                "",
                centeredMark + ctx.iconGraph + " " + Yassm.I18n.t("head.stats"),
                " ".repeat(labelWidth) + gap + headerCells.join(gap)
            ];

            for (let i = 0; i < tableRows.length; i++) {
                const cells = [labelRun(tableRows[i].label.padEnd(labelWidth))];

                for (let j = 0; j < columns.length; j++) {
                    const cell = tableRows[i].cells[j];

                    if (cell === null) {
                        cells.push(" ".repeat(Math.max(0, widths[j] - 2)) + dimMark + "--" + dimEndMark);
                    } else {
                        cells.push(cell.padStart(widths[j]));
                    }
                }

                lines.push(cells.join(gap));
            }

            return lines;
        }

        const rows = [];

        for (let i = 0; i < columns.length; i++) {
            let hasValue = false;
            let minValue = Infinity;
            let maxValue = -Infinity;

            for (let j = 0; j < columns[i].history.length; j++) {
                const sample = columns[i].history[j];

                if (Number.isFinite(sample)) {
                    hasValue = true;
                    minValue = Math.min(minValue, sample);
                    maxValue = Math.max(maxValue, sample);
                }
            }

            if (!hasValue) {
                continue;
            }

            const latest = columns[i].values.length > 0 ? columns[i].values[0] : null;

            rows.push({
                label: String(columns[i].label),
                color: String(columns[i].color),
                values: columns[i].history,
                decimals: columns[i].decimals,
                unit: columns[i].unit,
                minText: columns[i].format(minValue),
                maxText: columns[i].format(maxValue),
                valueText: latest === null || latest === undefined ? "--" : columns[i].format(latest)
            });
        }

        if (rows.length === 0) {
            return [];
        }

        const targetWidth = Math.max(36, graphBlockWidth(), Number(model.blockWidthChars) || 0);
        const chart = { rows: rows, minutes: minutes };

        const cache = model.chartCache;
        const token = String(cache.next);
        cache.next = Number(cache.next) + 1;
        cache.entries[token] = chart;

        return [
            "",
            centeredMark + ctx.iconGraph + " " + Yassm.I18n.t("head.trends"),
            chartMark + String(targetWidth) + ":" + token
        ];
    }

    function loadTooltip(withProcesses, ctx) {
        const metrics = Yassm.SystemMetrics;
        // Load average on the left, CPU-normalised percentage on the
        // right. Both columns are fixed so the tooltip never jitters.
        const loads = [metrics.load1, metrics.load5, metrics.load15];
        // The interval headings are column headers, painted by the header
        // type; the header run also keeps their digits out of the
        // value/unit types.
        const labels = ["1 min", "5 min", "15 min"];
        const cores = Math.max(1, Number(metrics.nproc) || 1);
        const lines = [];
        const loadGraphAt = 0;
        // The ruler labels need six cells in the margin. The data and
        // pressure tables are centred over this same width (below), so the
        // extra cells move the whole grid together; no other bubble's
        // floor changes.
        const loadFloor = graphBlockWidth();

        lines.push(centeredMark + ctx.iconLoadHigh + " " + Yassm.I18n.t("head.data"));

        // The data block and the pressure some/full tables share one
        // column grid: 1 min, 5 min and 15 min are the headers, then each
        // load average and its CPU-normalised percentage on one row. The
        // three columns fit the graph width, so 15 min is never hidden.
        const count = loads.length;
        const loadValues = loads.map(function (value) {
            const absolute = Yassm.Format.formatLoad(value).trim().padStart(5);
            const relative = String(Math.round(100 * Number(value) / cores)).padStart(3, " ") + "%";

            return absolute + " →" + relative;
        });
        // The data table and both pressure tables share one column grid,
        // so their three value columns land on the same cells. The widest
        // row label of the three tables sets the label column.
        const valueWidth = 11;
        const gap = 2;
        const blockWidth = count * valueWidth + (count - 1) * gap;
        const labelWidth = Math.max(
            Yassm.I18n.t("module.load").length,
            Yassm.I18n.t("title.cpu").length,
            Yassm.I18n.t("title.ram").length,
            Yassm.I18n.t("title.disk").length
        );
        const columnTarget = Math.max(
            Number(blockWidthChars) || 0,
            loadFloor,
            linesFloor(lines),
            labelWidth + 1 + blockWidth
        );
        const columnStart = Math.max(labelWidth + 1, Math.floor((columnTarget - blockWidth) / 2));
        const centeredCell = function (text) {
            const value = String(text);
            const left = Math.max(0, Math.floor((valueWidth - value.length) / 2));

            return " ".repeat(left) + value + " ".repeat(Math.max(0, valueWidth - left - value.length));
        };
        const loadRow = function (label, values, isHeader) {
            return label.padEnd(columnStart) + values.map(function (value) {
                const text = centeredCell(value);

                // The interval names are column headers, like the pressure
                // tables' 10s/60s/300s: the header type paints them and
                // keeps their digits out of the value/unit types.
                return isHeader ? headerMark + text + headerEndMark : text;
            }).join(" ".repeat(gap));
        };

        lines.push(loadRow("", labels.slice(0, count), true));
        lines.push(loadRow(Yassm.I18n.t("module.load"), loadValues.slice(0, count)));

        if (ctx.showExtended === true) {
            // Extended data adds the PSI tables to the LOAD bubble: the
            // three average windows are the columns, one row per resource.
            // The kernel exposes no `full` line for the CPU, so that table
            // stops at RAM and disk.
            const resources = [
                {
                    label: Yassm.I18n.t("title.cpu"),
                    values: [metrics.cpuPressure10, metrics.cpuPressure60, metrics.cpuPressure300]
                },
                {
                    label: Yassm.I18n.t("title.ram"),
                    values: [metrics.memoryPressure10, metrics.memoryPressure60, metrics.memoryPressure300]
                },
                {
                    label: Yassm.I18n.t("title.disk"),
                    values: [metrics.ioPressure10, metrics.ioPressure60, metrics.ioPressure300]
                }
            ];
            const fullResources = [
                {
                    label: Yassm.I18n.t("title.ram"),
                    values: [metrics.memoryPressureFull10, metrics.memoryPressureFull60, metrics.memoryPressureFull300]
                },
                {
                    label: Yassm.I18n.t("title.disk"),
                    values: [metrics.ioPressureFull10, metrics.ioPressureFull60, metrics.ioPressureFull300]
                }
            ];
            // Both tables reuse the data table's column grid, so the
            // pressure values sit under the load values.
            const windows = ["10s", "60s", "300s"];
            const header = " ".repeat(columnStart) + windows.map(function (value) {
                return headerMark + value.padStart(valueWidth) + headerEndMark;
            }).join(" ".repeat(gap));
            const table = function (rows) {
                const out = [header];

                for (let i = 0; i < rows.length; i++) {
                    const values = rows[i].values.map(function (value) {
                        return (Number(value || 0).toFixed(1) + "%").padStart(valueWidth);
                    });

                    out.push(rows[i].label.padEnd(columnStart) + values.join(" ".repeat(gap)));
                }

                return out;
            };
            const pressureTitle = ctx.iconLoadHigh + " " + Yassm.I18n.t("head.pressure") + " · ";
            const someTable = table(resources);
            const fullTable = table(fullResources);

            lines.push("");
            lines.push(centeredMark + pressureTitle + Yassm.I18n.t("psi.some"));

            for (let i = 0; i < someTable.length; i++) {
                lines.push(someTable[i]);
            }

            lines.push("");
            lines.push(centeredMark + pressureTitle + Yassm.I18n.t("psi.full"));

            for (let i = 0; i < fullTable.length; i++) {
                lines.push(fullTable[i]);
            }
        }

        const statsLines = loadStatsLines(ctx);

        // Optional instantaneous readings follow the pressure tables; the
        // stats table closes the bubble. The switches are independent, and
        // each section only exists when at least one reading or module is
        // available.
        const otherRows = [];
        const psimLinks = ctx.hasPsim === true && ctx.desktop !== true;

        if (ctx.loadOtherCpu === true) {
            otherRows.push({
                label: Yassm.I18n.t("title.cpu"),
                value: Math.round(Number(globalCpuPercent(metrics.cpuPercent)) || 0) + "%",
                peak: historyPeak(metrics.cpuHistory, metrics.fastIntervalMs, function (value) {
                    return globalCpuPercent(value);
                }, "%"),
                action: psimLinks ? "psim:cpu" : "",
                labelAction: psimLinks ? "psim:cpu" : ""
            });
        }

        if (ctx.loadOtherGpu === true) {
            const gpuAvailable = metrics.gpu !== null && metrics.gpu !== undefined;

            otherRows.push({
                label: Yassm.I18n.t("title.gpu"),
                value: gpuAvailable
                    ? Math.round(Number(metrics.gpu) || 0) + "%"
                    : dimMark + "--" + dimEndMark,
                peak: gpuAvailable ? historyPeak(metrics.gpuHistory, metrics.gpuSampleInterval, undefined, "%") : null
            });
        }

        if (ctx.loadOtherRam === true) {
            otherRows.push({
                label: Yassm.I18n.t("title.ram"),
                value: Math.round(Number(metrics.memoryPercent) || 0) + "%",
                peak: historyPeak(metrics.memoryHistory, metrics.fastIntervalMs, undefined, "%"),
                action: psimLinks ? "psim:mem" : "",
                labelAction: psimLinks ? "psim:mem" : ""
            });
        }

        if (ctx.loadOtherSwap === true) {
            // No swap space reads as unavailable, not as 0 %.
            otherRows.push({
                label: Yassm.I18n.t("title.swap"),
                value: metrics.hasSwap
                    ? Math.round(Number(metrics.swapPercent) || 0) + "%"
                    : dimMark + "--" + dimEndMark,
                peak: metrics.hasSwap ? historyPeak(metrics.swapHistory, metrics.fastIntervalMs, undefined, "%") : null
            });
        }

        if (ctx.loadOtherDisk === true) {
            // Fixed-width rate fields, the same ones the process rows
            // use: the row keeps its length while the rates move, so the
            // value does not jitter and the section never resizes.
            otherRows.push({
                label: Yassm.I18n.t("title.disk"),
                value: "R" + Yassm.Format.formatRateField(metrics.diskReadKib) + "  W" + Yassm.Format.formatRateField(metrics.diskWriteKib)
            });
        }

        if (ctx.loadOtherNet === true) {
            // Same fixed-width fields as DISK: download and upload rates
            // move inside their columns, and the row stays put.
            otherRows.push({
                label: Yassm.I18n.t("title.net"),
                value: "↓" + Yassm.Format.formatRateField(metrics.networkRxKib) + "  ↑" + Yassm.Format.formatRateField(metrics.networkTxKib)
            });
        }

        if (ctx.loadOtherTasks === true) {
            // Global counts from the process snapshot: one task per
            // process, one thread per thread. They stay empty until the
            // first snapshot lands (a machine always has at least one).
            const tasks = Number(ctx.taskCount) || 0;
            const threads = Number(ctx.threadCount) || 0;
            const now = Date.now();

            otherRows.push({
                label: Yassm.I18n.t("row.tasks"),
                value: tasks > 0 ? String(tasks) : dimMark + "--" + dimEndMark,
                peak: tasks > 0 ? countHistoryPeak(ctx.taskHistory, now) : null,
                action: psimLinks ? "psim:open" : "",
                labelAction: psimLinks ? "psim:open" : ""
            });
            otherRows.push({
                label: Yassm.I18n.t("row.threads"),
                value: threads > 0 ? String(threads) : dimMark + "--" + dimEndMark,
                peak: threads > 0 ? countHistoryPeak(ctx.threadHistory, now) : null,
                action: psimLinks ? "psim:threads" : "",
                labelAction: psimLinks ? "psim:threads" : ""
            });
        }

        if (ctx.loadOtherSystemd === true) {
            const systemd = metrics.systemdStats || {};
            const systemCounts = systemd.system || {};
            const userCounts = systemd.user || {};
            const countsFor = function (scope, unit) {
                const counts = scope === "user" ? userCounts : systemCounts;
                const count = function (value) {
                    if (value === null || value === undefined || value === "") {
                        return -1;
                    }

                    const number = Number(value);

                    return Number.isFinite(number) && number >= 0 ? Math.round(number) : -1;
                };

                return {
                    active: count(unit === "service" ? counts.serviceActive : counts.timerActive),
                    running: count(unit === "service" ? counts.serviceRunning : counts.timerRunning)
                };
            };
            // One compact row per unit kind: each system count is followed
            // immediately by the user manager's count in parentheses. Both
            // rows share each numeric field's width so active/running and the
            // parenthesised user counts stay in the same columns.
            const units = ["service", "timer"];
            const rows = [];
            let activeWidth = 1;
            let runningWidth = 1;
            let userActiveWidth = 1;
            let userRunningWidth = 1;

            for (let i = 0; i < units.length; i++) {
                const row = {
                    unit: units[i],
                    system: countsFor("system", units[i]),
                    user: countsFor("user", units[i])
                };

                rows.push(row);
                activeWidth = Math.max(activeWidth, String(row.system.active).length);
                runningWidth = Math.max(runningWidth, String(row.system.running).length);
                userActiveWidth = Math.max(userActiveWidth, String(row.user.active).length);
                userRunningWidth = Math.max(userRunningWidth, String(row.user.running).length);
            }

            const padCount = function (value, width) {
                return systemdCountText(value).padStart(width, " ");
            };
            // Desktop bubbles are display-only: no link runs there, so the
            // counts keep the plain value styling instead of looking clickable.
            const systemdLinks = ctx.desktop !== true;
            const actionFor = function (scope, unit, state) {
                return "systemd:" + scope + ":" + unit + ":" + state;
            };
            const systemCell = function (value, width, action) {
                const text = padCount(value, width);

                if (value < 0 || !systemdLinks) {
                    return text;
                }

                let pad = 0;

                while (pad < text.length && text.charAt(pad) === " ") {
                    pad += 1;
                }

                return text.slice(0, pad) + linkRun(text.slice(pad), action);
            };
            const userCell = function (value, width, action) {
                const text = "(" + padCount(value, width) + ")";

                return value >= 0 && systemdLinks ? linkRun(text, action) : text;
            };
            const activeLabel = Yassm.I18n.t("systemd.active");
            const runningLabel = Yassm.I18n.t("systemd.running");
            const plainRow = function (row) {
                return activeLabel + " " + padCount(row.system.active, activeWidth)
                    + " (" + padCount(row.user.active, userActiveWidth) + ")"
                    + " " + runningLabel + " " + padCount(row.system.running, runningWidth)
                    + " (" + padCount(row.user.running, userRunningWidth) + ")";
            };

            // Small "user" headers over each parenthesised user count, padded
            // to the row width so the labels land over the parentheses.
            const template = plainRow(rows[0]);
            const firstParen = template.indexOf("(");
            const secondParen = template.indexOf("(", firstParen + 1);
            const userLabel = Yassm.I18n.t("systemd.user_short");
            const smallWidth = userLabel.length * (Number(model.smallRatio) || 0.78);
            const buildHeader = function (between) {
                let text = "";

                if (firstParen >= 0) {
                    text += " ".repeat(firstParen) + smallMark + userLabel + smallEndMark;

                    if (secondParen > firstParen) {
                        text += " ".repeat(between) + smallMark + userLabel + smallEndMark;
                    }
                }

                return text;
            };
            let between = secondParen > firstParen
                ? Math.max(1, Math.round(secondParen - firstParen - smallWidth))
                : 0;
            let header = buildHeader(between);
            let headerWidth = visibleCells(header);

            // A narrow user column rounds the small run up one cell: give up
            // a gap cell rather than letting the header outgrow the row.
            if (headerWidth > template.length && between > 1) {
                between = Math.max(1, between - (headerWidth - template.length));
                header = buildHeader(between);
                headerWidth = visibleCells(header);
            }

            if (headerWidth < template.length) {
                header += " ".repeat(template.length - headerWidth);
            }

            otherRows.push({
                label: "",
                value: header
            });

            for (let i = 0; i < rows.length; i++) {
                const row = rows[i];

                otherRows.push({
                    label: Yassm.I18n.t("head.systemd") + " " + Yassm.I18n.t(row.unit === "service" ? "systemd.services" : "systemd.timers"),
                    value: headerMark + activeLabel + headerEndMark + " "
                        + systemCell(row.system.active, activeWidth, actionFor("system", row.unit, "active"))
                        + " " + userCell(row.user.active, userActiveWidth, actionFor("user", row.unit, "active"))
                        + " " + headerMark + runningLabel + headerEndMark + " "
                        + systemCell(row.system.running, runningWidth, actionFor("system", row.unit, "running"))
                        + " " + userCell(row.user.running, userRunningWidth, actionFor("user", row.unit, "running"))
                });
            }
        }

        // The busiest processes close the Other metrics section. They use
        // the same per-PID table as the CPU and RAM tooltips: PID in small,
        // then the process, the value and the owner, under the same header.
        const topCpuRows = ctx.loadTopCpu === true ? (ctx.topCpuPids || []).slice(0, 5) : [];
        const topRamRows = ctx.loadTopRam === true ? (ctx.topRamPids || []).slice(0, 5) : [];
        const topCpuTable = topCpuRows.length > 0 ? processTable(topCpuRows, false, 7, undefined, undefined, "cpu") : null;
        const topRamTable = topRamRows.length > 0 ? processTable(topRamRows, true, 10, undefined, undefined, "memory") : null;

        // The percentage and task/thread rows line up their parentheses: the
        // current value, the peak text and the age share one width across the
        // shown rows, inside a suffix every row closes at the same column.
        let peakValueWidth = 0;
        let peakTextWidth = 0;
        let peakAgeWidth = 0;

        for (let i = 0; i < otherRows.length; i++) {
            const row = otherRows[i];

            if (!row.peak) {
                continue;
            }

            row.peakAge = historyAgeText(row.peak.elapsed);
            peakValueWidth = Math.max(peakValueWidth, visibleCells(row.value));
            peakTextWidth = Math.max(peakTextWidth, visibleCells(String(row.peak.text)));
            peakAgeWidth = Math.max(peakAgeWidth, visibleCells(row.peakAge));
        }

        for (let i = 0; i < otherRows.length; i++) {
            const row = otherRows[i];

            if (!row.peak) {
                if (row.action) {
                    row.value = wrapAction(row.value, row.action);
                }

                continue;
            }

            const inner = Yassm.I18n.t("graph.max") + " "
                + String(row.peak.text).padStart(peakTextWidth, " ") + " "
                + String(row.peakAge).padStart(peakAgeWidth, " ");
            const base = String(row.value).padStart(peakValueWidth, " ");

            row.value = (row.action ? wrapAction(base, row.action) : base) + " (" + inner + ")";
        }

        if (otherRows.length > 0 || topCpuTable !== null || topRamTable !== null) {
            lines.push("");
            lines.push(centeredMark + ctx.iconGraph + " " + Yassm.I18n.t("head.other_metrics"));

            let otherFloor = Math.max(linesFloor(lines), linesFloor(statsLines), Number(blockWidthChars) || 0, loadFloor);

            for (let i = 0; i < otherRows.length; i++) {
                otherFloor = Math.max(otherFloor, visibleCells(otherRows[i].label) + 3 + visibleCells(otherRows[i].value));
            }

            if (topCpuTable !== null) {
                otherFloor = Math.max(otherFloor, topCpuTable.rowWidth);
            }

            if (topRamTable !== null) {
                otherFloor = Math.max(otherFloor, topRamTable.rowWidth);
            }

            for (let i = 0; i < otherRows.length; i++) {
                const label = otherRows[i].labelAction
                    ? wrapAction(otherRows[i].label, otherRows[i].labelAction)
                    : otherRows[i].label;

                lines.push(spreadCells(label, otherRows[i].value, otherFloor));
            }

            if (topCpuTable !== null) {
                lines.push("");
                // A label, not a section: left-aligned, no icon or rule.
                lines.push(boldMark + Yassm.I18n.t("head.top_cpu"));
                appendTableHeader(lines, topCpuTable, 15, 7, Yassm.I18n.t("title.cpu"), otherFloor);
                appendTableRows(lines, topCpuTable, 15, 7, otherFloor);
            }

            if (topRamTable !== null) {
                lines.push("");
                lines.push(boldMark + Yassm.I18n.t("head.top_ram"));
                appendTableHeader(lines, topRamTable, 15, 10, Yassm.I18n.t("title.ram"), otherFloor);
                appendTableRows(lines, topRamTable, 15, 10, otherFloor);
            }
        }

        for (let i = 0; i < statsLines.length; i++) {
            lines.push(statsLines[i]);
        }

        insertGraph(lines, loadGraphAt, Yassm.SystemMetrics.loadHistory, Yassm.I18n.t("title.load"), Yassm.SystemMetrics.loadGraphScale, false, undefined, undefined, undefined, "%", undefined, undefined, Math.max(loadFloor, Number(blockWidthChars) || 0));

        return tooltipBlock(Yassm.I18n.t("title.load"), lines.join("\n"));
    }

    function memoryTooltip(withProcesses, ctx) {
        const metrics = Yassm.SystemMetrics;
        // The cache is part of the reading, not of the extended detail: it
        // is the memory the kernel is holding for reuse.
        const labels = [Yassm.I18n.t("row.total"), Yassm.I18n.t("row.used"), Yassm.I18n.t("row.available"), Yassm.I18n.t("row.cache")];
        const values = [Yassm.Format.formatKibAsGib(metrics.memoryTotalKb), Yassm.Format.formatKibAsGib(metrics.memoryUsedKb), Yassm.Format.formatKibAsGib(metrics.memoryAvailableKb), Yassm.Format.formatKibAsGib(metrics.memoryCacheKb)];


        if (ctx.showExtended) {
            // Buffer and Shared close the block, dimmed: both are parts of
            // the cache pool, not totals of their own.
            labels.push(Yassm.I18n.t("row.buffer"));
            values.push(Yassm.Format.formatKibAsGib(metrics.memoryBuffersKb));

            labels.push(Yassm.I18n.t("row.shared"));
            values.push(Yassm.Format.formatKibAsGib(metrics.memorySharedKb));

        }
        const showKernel = ctx.showExtended && metrics.kernelTotalKb > 0;
        const ramCompact = ctx.desktop === true;
        const ramRows = limitedProcessRows(ctx.processMode === "app" ? (ctx.processMemoryApps || []) : (ctx.processMemoryPids || []), ctx);
        const ramValueWidth = ramCompact ? 8 : 10;
        const ramBase = withProcesses ? processTable(ramRows, true, ramValueWidth, undefined, undefined, "memory", ramCompact ? 9 : undefined) : null;
        const ramNameWidth = ramCompact && ramBase ? roomyNameWidth(ramBase, 9) : 15;
        const table = !withProcesses ? [] : ramCompact && ramNameWidth !== 9 ? processTable(ramRows, true, ramValueWidth, undefined, undefined, "memory", ramNameWidth) : ramBase;
        const ramUsageWidth = Math.max(Number(blockWidthChars) || 0, graphBlockWidth(), table.rowWidth || 0);
        const ramMinWidth = withProcesses ? Math.max(userSummaryLine(0, 0, 0, true, ramCompact, ramUsageWidth).length, table.rowWidth || 0) : 0;
        const kernelValue = showKernel ? Yassm.Format.formatKib(metrics.kernelTotalKb) : "";
        // Fixed columns: the process list follows the bar refresh and the
        // values must not shift when the longest name or value changes.
        const nameWidth = ramNameWidth;
        const valueWidth = ramValueWidth;

        const lines = [];

        if (withProcesses && ctx.processMemory.length > 0) {
            lines.push(centeredMark + ctx.iconUser + " " + Yassm.I18n.t("head.usage"));
            lines.push(userSummaryLine(ctx.processMemorySelfKb, ctx.processMemoryRootKb, ctx.processMemoryOtherKb, true, ramCompact, ramUsageWidth));
            lines.push("");
        }

        // The graph opens the tooltip: the usage split reads under it.
        const memoryGraphAt = 0;

        lines.push(centeredMark + ctx.iconMemory + " " + Yassm.I18n.t("head.data"));

        // htop does not use MemAvailable: it subtracts MemFree, Buffers,
        // Cached and SReclaimable, then adds Shmem back. Shows next to the
        // kernel's "used" figure so the two definitions can be compared.
        const htopUsedKb = Math.max(0, metrics.memoryTotalKb - metrics.memoryFreeKb - metrics.memoryCacheKb - metrics.memoryBuffersKb + metrics.memorySharedKb);

        const htopText = Yassm.Format.formatKibAsGib(htopUsedKb);

        // The htop figure rides in a second value column: it fits the bar
        // tooltip, not the desktop bubble's two-column grid.
        if (ctx.showExtended && ctx.desktop !== true) {
            // Tiny caption centred over the extra column's value: the
            // padding stays in the body font, only "htop" is small, so the
            // position is exact.
            const columnStart = nameWidth + 2 + valueWidth + 2;
            const captionPad = columnStart + valueWidth - htopText.length + Math.floor((htopText.length - 4) / 2);

            lines.push("".padEnd(captionPad) + smallMark + "htop" + smallEndMark);
        }

        if (ctx.desktop === true) {
            // The desktop bubble reads the same four figures in two
            // columns, paired left to right; the extended rows (buffer,
            // shared) follow in the same grid.
            let gridName = 0;
            let gridValue = 0;

            for (let i = 0; i < labels.length; i++) {
                gridName = Math.max(gridName, labels[i].length);
                gridValue = Math.max(gridValue, values[i].length);
            }

            const gridCell = function (index) {
                const text = labels[index].padEnd(gridName) + "  " + values[index].padStart(gridValue);

                return text;
            };
            for (let i = 0; i < labels.length; i += 2) {
                const left = gridCell(i);

                lines.push(i + 1 < labels.length ? spreadCells(left, gridCell(i + 1)) : left);
            }
        } else if (!ctx.showExtended) {
            // Bar tooltip, default view: two columns, the label at the
            // left edge and the size on the graph's right edge, like the
            // other readings.
            const floor = Math.max(linesFloor(lines), graphBlockWidth(), ramMinWidth);

            for (let i = 0; i < labels.length; i++) {
                lines.push(spreadCells(labels[i], values[i].padStart(valueWidth), floor));
            }
        } else {
            for (let i = 0; i < labels.length; i++) {
                const base = labels[i].padEnd(nameWidth) + "  " + values[i].padStart(valueWidth);

                if (i === 1) {
                    lines.push(base + "  " + htopText.padStart(valueWidth));
                } else {
                    lines.push(base);
                }
            }
        }

        if (ctx.showExtended) {
            lines.push("");
            lines.push(centeredMark + ctx.iconLoadHigh + " " + Yassm.I18n.t("head.pressure"));

            const ramPressureWidth = Math.max(Number(blockWidthChars) || 0, linesFloor(lines), ramMinWidth, graphBlockWidth());
            const pressure = pressureRows(metrics.memoryPressure10, metrics.memoryPressure60, metrics.memoryPressure300, metrics.memoryPressureFull10, metrics.memoryPressureFull60, metrics.memoryPressureFull300, true, ramPressureWidth);

            for (let i = 0; i < pressure.length; i++) {
                lines.push(pressure[i]);
            }
        }

        // Optional swap readings under the RAM bubble. They follow the
        // Swap module's own Extended choice, since these are the rows its
        // tooltip would show; the graph and the section titles stay out.
        if (ctx.swapInRam === true) {
            const swapExtended = ctx.extendedModules && Object.prototype.hasOwnProperty.call(ctx.extendedModules, "swap")
                ? ctx.extendedModules.swap === true
                : ctx.showExtended === true;
            // The process table is the widest part of the bubble; its
            // reserve is known before the rows are appended, so the swap
            // values end on the same column. A row with an owner has two
            // gaps of its own, which the min gap of 3 in spreadCells
            // widens past rowWidth: the owner column is the real edge.
            const ownerRowWidth = withProcesses && table.ownerWidth > 0 ? nameWidth + 2 + valueWidth + 3 + table.ownerWidth : 0;
            const swapFloor = Math.max(linesFloor(lines), ramMinWidth, ownerRowWidth);
            const swapLines = swapRows(ctx, swapExtended, false, swapFloor);

            if (swapLines.length > 0) {
                lines.push("");
                lines.push(centeredMark + ctx.iconSwap + " " + String(Yassm.I18n.t("title.swap")).toLowerCase());

                for (let i = 0; i < swapLines.length; i++) {
                    lines.push(swapLines[i]);
                }
            }
        }

        // The process section is the process table and the kernel row:
        // the desktop widget hides the whole block, header included. Header
        // and rows share one target, so the small PID cannot shift them.
        const ramTableFloor = Math.max(Number(table.rowWidth) || 0, linesFloor(lines), graphBlockWidth());

        if (withProcesses && (showKernel || ramRows.length > 0)) {
            lines.push("");
            lines.push(centeredMark + ctx.iconProc + " " + Yassm.I18n.t("head.proc"));
            appendTableHeader(lines, table, nameWidth, valueWidth, Yassm.I18n.t("title.ram"), ramTableFloor);
        }

        if (withProcesses && showKernel) {
            lines.push(boldMark + pidField(0, table.pidWidth) + "  " + Yassm.I18n.t("row.kernel").padEnd(nameWidth) + "  " + kernelValue.padStart(valueWidth));
        }

        if (withProcesses && ramRows.length > 0) {
            appendTableRows(lines, table, nameWidth, valueWidth, ramTableFloor);
        }

        insertGraph(lines, memoryGraphAt, Yassm.SystemMetrics.memoryHistory, Yassm.I18n.t("title.ram"), 0, false, undefined, undefined, undefined, "%");

        // The reserve covers the owner split and the process table, both
        // bar-only: a desktop bubble hides them, so reserving their width
        // there only made the stack wider than its content.
        return tooltipBlock(Yassm.I18n.t("title.ram"), lines.join("\n"), ramMinWidth);
    }

    function swapTooltip(withProcesses, ctx) {
        const metrics = Yassm.SystemMetrics;
        const swapLines = swapRows(ctx, ctx.showExtended === true, true);

        insertGraph(swapLines, 0, metrics.swapTotalKb > 0 ? metrics.swapHistory : [], Yassm.I18n.t("title.swap"), 0, false, undefined, undefined, undefined, "%");

        return tooltipBlock(Yassm.I18n.t("title.swap"), swapLines.join("\n"));
    }

    function diskTooltip(withProcesses, ctx, segment) {
        return mountsTooltip(withProcesses, ctx, segment);
    }

    function cpuTooltip(withProcesses, ctx) {
        const metrics = Yassm.SystemMetrics;
        const cores = metrics.corePercents || [];
        const lines = [];
        const cpuCompact = ctx.desktop === true;

        // Hidden until the first pair of snapshots lands: before that the
        // split is a meaningless row of zeros.
        const cpuUsageWidth = Math.max(Number(blockWidthChars) || 0, graphBlockWidth());

        if (withProcesses && ctx.processCpu.length > 0) {
            lines.push(centeredMark + ctx.iconUser + " " + Yassm.I18n.t("head.usage"));
            lines.push(userSummaryLine(ctx.processCpuSelf, ctx.processCpuRoot, ctx.processCpuOther, false, cpuCompact, cpuUsageWidth));
            lines.push("");
        }

        // The graph opens the tooltip: the usage split reads under it.
        const graphAt = 0;
        const cpuRows = limitedProcessRows(ctx.processMode === "app" ? (ctx.processCpuApps || []) : (ctx.processCpuPids || []), ctx);
        const cpuBase = withProcesses ? processTable(cpuRows, false, 7, undefined, undefined, "cpu", cpuCompact ? 9 : undefined) : null;
        const cpuNameWidth = cpuCompact && cpuBase ? roomyNameWidth(cpuBase, 9) : 15;
        const table = !withProcesses ? [] : cpuCompact && cpuNameWidth !== 9 ? processTable(cpuRows, false, 7, undefined, undefined, "cpu", cpuNameWidth) : cpuBase;
        const cpuMinWidth = withProcesses ? Math.max(userSummaryLine(0, 0, 0, false, cpuCompact, cpuUsageWidth).length, table.rowWidth || 0) : 0;

        if (cores.length > 0) {
            const frequencies = ctx.showExtended ? (metrics.coreFreqMhz || []) : [];

            lines.push(centeredMark + ctx.iconCpu + " " + Yassm.I18n.t("head.cores"));

            if (ctx.coreDisplay === "pulse") {
                // One height-coded bar per core on a sparkline; a wider
                // core set wraps into several lines, still one bar each.
                // When Extended data is on, the frequency (GHz) sits under
                // its core, in the same three-column cell as the bar.
                // Two rows of blocks per core: sixteen levels instead of
                // eight, so a mid-range core is not flattened to one cell.
                const blocks = " ▁▂▃▄▅▆▇█";
                const target = Math.max(Number(blockWidthChars) || 0, linesFloor(lines), cpuMinWidth, graphBlockWidth());
                const labelWidth = cores.length >= 100 ? 3 : 2;
                const subscripts = "₀₁₂₃₄₅₆₇₈₉";
                // One separator column per core: two digits plus a gap in
                // text mode, three GHz characters plus a gap when the
                // frequency is shown.
                const cellWidth = labelWidth + 1;
                // Up to twelve cores stay on one line even when the
                // frequency column makes it a little wider than the graph:
                // the bar tooltip is already wide enough for its process
                // table. More than twelve falls back to balanced rows.
                const maxPerLine = Math.max(1, Math.floor((target + 1) / cellWidth));
                const fitAll = cores.length <= 12 ? cores.length : maxPerLine;
                const rowCount = Math.max(1, Math.ceil(cores.length / fitAll));
                const perLine = Math.max(1, Math.ceil(cores.length / rowCount));

                for (let start = 0; start < cores.length; start += perLine) {
                    const end = Math.min(cores.length, start + perLine);
                    const count = end - start;
                    let topBars = "";
                    let bottomBars = "";
                    let labels = "";

                    for (let i = start; i < end; i++) {
                        const percent = Math.max(0, Math.min(100, Number(cores[i]) || 0));
                        // A non-zero core keeps at least one block; only a
                        // true zero has no bar.
                        const level = percent > 0 ? Math.max(1, Math.round(percent * 16 / 100)) : 0;
                        // Subscript digits are much smaller but share the
                        // monospace advance, so they stay under the bar.
                        const label = String(i + 1).padStart(labelWidth, "0").replace(/[0-9]/g, function (digit) {
                            return subscripts.charAt(Number(digit));
                        });

                        // A bar spans the label width, so a two-digit core
                        // number stays centred over its bar; the cell adds
                        // one separating space.
                        const barWidth = labelWidth;

                        topBars += blocks.charAt(Math.max(0, level - 8)).repeat(barWidth) + " ".repeat(cellWidth - barWidth);
                        bottomBars += blocks.charAt(Math.min(8, level)).repeat(barWidth) + " ".repeat(cellWidth - barWidth);
                        labels += label + " ".repeat(cellWidth - label.length);
                    }

                    if (start > 0) {
                        lines.push("");
                    }

                    // The block is the cell grid; centre it in the bubble
                    // instead of hugging the left edge.
                    // A twelve-core line may be a little wider than the
                    // graph; centre it on the wider of the two. The last
                    // frequency line reserves room for the GHz unit at its
                    // far end.
                    const groupTarget = Math.max(target, count * cellWidth);
                    const indent = Math.max(0, Math.floor((groupTarget - count * cellWidth) / 2));
                    const offset = " ".repeat(indent);

                    lines.push(offset + coreBarMark + topBars + coreBarEndMark);
                    lines.push(offset + coreBarMark + bottomBars + coreBarEndMark);
                    // The core numbers are labels: normal size, so they
                    // stay on the cell grid the bars are drawn on.
                    lines.push(offset + labels);

                }
            } else {
            let frequencyWidth = 0;

            for (let i = 0; i < frequencies.length; i++) {
                const mhz = Number(frequencies[i]);

                if (Number.isFinite(mhz) && mhz > 0) {
                    frequencyWidth = Math.max(frequencyWidth, String(Math.round(mhz)).length);
                }
            }

            // Without the MHz column there is room for four columns. The
            // extended view keeps the wider two-column cells with a
            // frequency per core.
            const columns = ctx.showExtended ? Math.max(2, Math.ceil(cores.length / 10)) : Math.min(4, cores.length);
            const rows = Math.ceil(cores.length / columns);
            const labelWidth = cores.length >= 100 ? 3 : 2;

            // The columns fill the available width: the extra space is
            // shared between the gaps, the first cell staying at the left
            // edge and the last ending at the right one. The pipe stays
            // between the columns.
            const visible = function (text) {
                return text.replace(/[\u0001-\u001F]/g, "").replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]/g, "_").length;
            };
            const coreTarget = Math.max(Number(blockWidthChars) || 0, linesFloor(lines), cpuMinWidth, graphBlockWidth());
            const gapWidth = ctx.showExtended ? 3 : 2;
            const coreRow = function (cells) {
                let base = 0;
                let line = "";

                for (let i = 0; i < cells.length; i++) {
                    base += visible(cells[i]);
                }

                const gaps = Math.max(0, cells.length - 1);
                const target = Math.max(coreTarget, base + gaps * gapWidth);
                const extra = target - base - gaps * gapWidth;
                const per = gaps > 0 ? Math.floor(extra / gaps) : 0;
                let rest = gaps > 0 ? extra - per * gaps : 0;

                if (cells.length > 0) {
                    line = cells[0];
                }

                for (let i = 1; i < cells.length; i++) {
                    const add = per + (rest > 0 ? 1 : 0);

                    if (rest > 0) {
                        rest -= 1;
                    }

                    line += " ".repeat(1 + add) + (ctx.showExtended ? "│ " : "│") + cells[i];
                }

                return line;
            };

            for (let row = 0; row < rows; row++) {
                const cells = [];

                for (let column = 0; column < columns; column++) {
                    const index = column * rows + row;

                    if (index < cores.length) {
                        cells.push(coreEntry(String(index + 1), cores[index], labelWidth, frequencies[index], frequencyWidth));
                    }
                }

                lines.push(coreRow(cells));
            }
            }
        }

        if (ctx.showExtended) {
            lines.push("");
            lines.push(centeredMark + ctx.iconLoadHigh + " " + Yassm.I18n.t("head.pressure"));

            const pressureWidth = Math.max(Number(blockWidthChars) || 0, linesFloor(lines), cpuMinWidth, graphBlockWidth());

            lines.push(pressureLine(metrics.cpuPressure10, metrics.cpuPressure60, metrics.cpuPressure300, pressureWidth));
        }

        const showKernel = ctx.showExtended;
        const kernelValue = showKernel ? globalCpuPercent(metrics.kernelPercent).toFixed(1) + "%" : "";
        const nameWidth = cpuNameWidth;
        // 1200.0% is seven cells on a 12-core machine: the value column must
        // fit the per-core figure of a process using every core.
        const valueWidth = 7;
        // Header and rows share one target, so the small PID cannot shift
        // them apart.
        const cpuTableFloor = Math.max(Number(table.rowWidth) || 0, linesFloor(lines), graphBlockWidth());

        // The process section is the process table and the kernel row:
        // the desktop widget hides the whole block, header included.
        if (withProcesses && (showKernel || cpuRows.length > 0)) {
            if (lines.length > 0) {
                lines.push("");
            }

            lines.push(centeredMark + ctx.iconProc + " " + Yassm.I18n.t("head.proc"));
            appendTableHeader(lines, table, nameWidth, valueWidth, Yassm.I18n.t("title.cpu"), cpuTableFloor);

            if (showKernel) {
                const kernelLabel = Yassm.I18n.t("row.kernel");
                const kernelPad = " ".repeat(Math.max(0, nameWidth - kernelLabel.length));
                const kernelValuePad = " ".repeat(Math.max(0, valueWidth - kernelValue.length));
                const kernelLink = ctx.hasPsim === true && ctx.desktop !== true;
                const kernelText = kernelLink ? linkRun(kernelLabel, "psim:kernel") : kernelLabel;
                const kernelValueText = kernelLink ? linkRun(kernelValue, "psim:kernel") : kernelValue;

                lines.push(boldMark + pidField(0, table.pidWidth) + "  " + kernelText + kernelPad + "  " + kernelValuePad + kernelValueText);
            }

            if (cpuRows.length > 0) {
                appendTableRows(lines, table, nameWidth, valueWidth, cpuTableFloor);
            }
        }

        const cpuHistory = ctx.globalCpuAccounting === "core"
            ? (metrics.cpuHistory || []).map(function (value) {
                return globalCpuPercent(value);
            })
            : metrics.cpuHistory;
        const cpuFixedScale = ctx.globalCpuAccounting === "core" && ctx.graphScale !== "auto"
            ? Math.max(1, Number(metrics.nproc) || 1) * 100
            : 0;

        insertGraph(lines, graphAt, cpuHistory, Yassm.I18n.t("title.cpu"), cpuFixedScale, false, undefined, undefined, undefined, "%");

        return tooltipBlock(Yassm.I18n.t("title.cpu"), lines.join("\n"), cpuMinWidth);
    }

    function gpuCardLabel(card, index) {
        let name = safeText(card.name || card.driver || card.id || ("GPU " + String(index + 1))).trim();

        if (name === "") {
            name = index === 0 ? "GPU" : "GPU " + String(index + 1);
        }

        return name.length > 32 ? name.slice(0, 31) + "…" : name;
    }

    function gpuVramValue(card) {
        return Yassm.Format.formatKib(Number(card.vramUsedKb) || 0) + " / " + Yassm.Format.formatKib(Number(card.vramTotalKb) || 0);
    }

    function gpuProcRowsFor(card) {
        const map = Yassm.SystemMetrics.gpuProcessRows || {};
        const rows = map[String(card && card.slot ? card.slot : "")];

        return Array.isArray(rows) ? rows : [];
    }

    function appendGpuProcs(lines, card, ctx) {
        const rows = limitedProcessRows(gpuProcRowsFor(card), ctx);

        if (rows.length === 0) {
            return;
        }

        const clip = function (text, limit) {
            const value = safeText(text);
            const max = Number(limit) || 15;

            return value.length > max ? value.slice(0, max - 1) + "…" : value;
        };
        const ownerColumn = 8;
        let nameWidth = Yassm.I18n.t("row.process").length;
        let utilWidth = Yassm.I18n.t("title.gpu").length;
        let memWidth = Yassm.I18n.t("gpu.memory").length;
        let hasOwner = false;
        const cells = [];

        for (let i = 0; i < rows.length; i++) {
            const name = clip(rows[i].name, 15);
            const util = (Number.isFinite(Number(rows[i].util)) ? Number(rows[i].util) : 0).toFixed(1) + "%";
            const mem = Yassm.Format.formatKib(Number(rows[i].memKb) || 0);
            const uid = Number(rows[i].uid);
            const owner = Number.isInteger(uid) && uid >= 0 ? clip(Yassm.SystemMetrics.userName(uid), ownerColumn) : "";

            hasOwner = hasOwner || owner !== "";
            nameWidth = Math.max(nameWidth, name.length);
            utilWidth = Math.max(utilWidth, util.length);
            memWidth = Math.max(memWidth, mem.length);
            cells.push({ name: name, util: util, mem: mem, owner: owner });
        }

        lines.push("");
        lines.push(centeredMark + ctx.iconProc + " " + Yassm.I18n.t("head.proc"));
        lines.push(headerMark + Yassm.I18n.t("row.process").padEnd(nameWidth) + "  "
            + Yassm.I18n.t("title.gpu").padStart(utilWidth) + "  "
            + Yassm.I18n.t("gpu.memory").padStart(memWidth)
            + (hasOwner ? "  " + Yassm.I18n.t("row.user").padStart(ownerColumn) : "")
            + headerEndMark);

        for (let i = 0; i < cells.length; i++) {
            lines.push(labelRun(cells[i].name.padEnd(nameWidth)) + "  "
                + cells[i].util.padStart(utilWidth) + "  "
                + cells[i].mem.padStart(memWidth)
                + (hasOwner ? "  " + (cells[i].owner !== "" ? labelRun(cells[i].owner.padStart(ownerColumn)) : " ".repeat(ownerColumn)) : ""));
        }
    }

    function multiGpuTooltip(ctx, cards) {
        const metrics = Yassm.SystemMetrics;
        const sets = [];
        let gpuLabelWidth = 0;
        let gpuValueWidth = 0;

        for (let i = 0; i < cards.length; i++) {
            const card = cards[i];
            const rows = [];
            const add = function (label, value) {
                const row = {
                    label: label,
                    value: value
                };

                gpuLabelWidth = Math.max(gpuLabelWidth, row.label.length);
                gpuValueWidth = Math.max(gpuValueWidth, row.value.length);
                rows.push(row);
            };

            add(Yassm.I18n.t("gpu.usage"), card.busy === null || card.busy === undefined ? Yassm.I18n.t("common.unavailable") : Math.round(Number(card.busy) || 0) + "%");

            if (ctx.showExtended && Number(card.tempC) > 0) {
                add(Yassm.I18n.t("gpu.temperature"), Math.round(Number(card.tempC) || 0) + " °C");
            }

            if (ctx.showExtended && Number(card.powerW) > 0) {
                add(Yassm.I18n.t("gpu.power"), Number(card.powerW).toFixed(1) + " W");
            }

            if (Number(card.vramTotalKb) > 0) {
                add(Yassm.I18n.t("gpu.vram"), gpuVramValue(card));
            }

            if (String(card.memory || "") !== "") {
                add(Yassm.I18n.t("gpu.vramUma"), Number(card.umaUsedKb) > 0 ? Yassm.Format.formatKib(Number(card.umaUsedKb)) : "--");
                add(Yassm.I18n.t("gpu.vramUmaMax"), Number(card.umaMaxKb) > 0 ? Yassm.Format.formatKib(Number(card.umaMaxKb)) : "--");
            }

            sets.push({
                card: card,
                label: gpuCardLabel(card, i),
                rows: rows
            });
        }

        const lines = [];

        for (let i = 0; i < sets.length; i++) {
            if (i > 0) {
                lines.push("");
            }

            lines.push(centeredMark + ctx.iconGpu + " " + String(sets[i].label).toLowerCase());

            for (let j = 0; j < sets[i].rows.length; j++) {
                lines.push(sets[i].rows[j].label.padEnd(gpuLabelWidth) + "  " + sets[i].rows[j].value.padStart(gpuValueWidth));
            }

            if (ctx.showExtended) {
                appendGpuProcs(lines, sets[i].card, ctx);
            }
        }

        insertGraph(lines, 0, metrics.gpu === null ? [] : metrics.gpuHistory, Yassm.I18n.t("title.gpu"), 0, false, undefined, undefined, metrics.gpuHistoryLength, "%");

        return tooltipBlock(Yassm.I18n.t("title.gpu"), lines.join("\n"));
    }

    function gpuTooltip(withProcesses, ctx) {
        const metrics = Yassm.SystemMetrics;
        const cards = metrics.gpuCards || [];

        if (cards.length > 1) {
            return multiGpuTooltip(ctx, cards);
        }

        const gpuHistory = Yassm.SystemMetrics.gpu === null ? [] : Yassm.SystemMetrics.gpuHistory;
        const headRows = [];

        // The graph and the title value carry the usage when the plot is
        // drawn; without a plot (graphs off or fewer than two samples) the
        // data section must still report it, or a card with no VRAM,
        // temperature or power would show only its title. The desktop title
        // already shows the GPU percentage, so the fallback row would only
        // duplicate it there.
        if (!graphWillDraw(gpuHistory) && ctx.desktop !== true) {
            headRows.push({
                label: Yassm.I18n.t("gpu.usage"),
                value: Yassm.SystemMetrics.gpu === null || Yassm.SystemMetrics.gpu === undefined
                    ? Yassm.I18n.t("common.unavailable")
                    : Math.round(Number(Yassm.SystemMetrics.gpu) || 0) + "%"
            });
        }

        if (ctx.showExtended && Number(Yassm.SystemMetrics.gpuPowerW) > 0) {
            headRows.push({
                label: Yassm.I18n.t("gpu.power"),
                value: Number(Yassm.SystemMetrics.gpuPowerW).toFixed(1) + " W"
            });
        } else if (ctx.showExtended && Yassm.SystemMetrics.gpuKind === "agx" && Yassm.SystemMetrics.gpuPowerMw > 0) {
            headRows.push({
                label: Yassm.I18n.t("gpu.power"),
                value: (Yassm.SystemMetrics.gpuPowerMw / 1000).toFixed(1) + " W"
            });
        }

        if (ctx.showExtended && Number(Yassm.SystemMetrics.gpuTemperatureC) > 0) {
            headRows.push({
                label: Yassm.I18n.t("gpu.temperature"),
                value: Math.round(Number(Yassm.SystemMetrics.gpuTemperatureC)) + " °C"
            });
        }

        // Unified-memory readings join the same data section as
        // power/temperature.
        const memoryRows = [];

        if (Number(Yassm.SystemMetrics.gpuVramTotalKb) > 0) {
            memoryRows.push({
                label: Yassm.I18n.t("gpu.vram"),
                value: gpuVramValue({
                    vramUsedKb: Yassm.SystemMetrics.gpuVramUsedKb,
                    vramTotalKb: Yassm.SystemMetrics.gpuVramTotalKb
                })
            });
        }

        if (Yassm.SystemMetrics.gpuMemoryPath !== "") {
            memoryRows.push({
                label: Yassm.I18n.t("gpu.vramUma"),
                value: Yassm.SystemMetrics.gpuUmaUsedKb > 0 ? Yassm.Format.formatKib(Yassm.SystemMetrics.gpuUmaUsedKb) : "--"
            });
            memoryRows.push({
                label: Yassm.I18n.t("gpu.vramUmaMax"),
                value: Yassm.SystemMetrics.gpuUmaMaxKb > 0 ? Yassm.Format.formatKib(Yassm.SystemMetrics.gpuUmaMaxKb) : "--"
            });
        }

        const dataRows = headRows.concat(memoryRows);

        let gpuLabelWidth = 0;
        let gpuValueWidth = 0;

        for (let i = 0; i < dataRows.length; i++) {
            gpuLabelWidth = Math.max(gpuLabelWidth, dataRows[i].label.length);
            gpuValueWidth = Math.max(gpuValueWidth, dataRows[i].value.length);
        }

        const lines = [];
        const gpuGraphAt = 0;
        const gpuCell = function (row) {
            return row.label.padEnd(gpuLabelWidth) + "  " + row.value.padStart(gpuValueWidth);
        };

        if (dataRows.length > 0) {
            lines.push(centeredMark + ctx.iconGpu + " " + Yassm.I18n.t("head.data"));

            // Two-column table: pair consecutive readings on one line,
            // left edge / right edge of the bubble.
            const gpuFloor = Math.max(graphBlockWidth(), linesFloor(lines));

            for (let i = 0; i < dataRows.length; i += 2) {
                const left = gpuCell(dataRows[i]);

                lines.push(i + 1 < dataRows.length
                    ? spreadCells(left, gpuCell(dataRows[i + 1]), gpuFloor)
                    : left);
            }
        }

        if (ctx.showExtended) {
            const cards = Yassm.SystemMetrics.gpuCards || [];
            let primaryCard = null;

            for (let i = 0; i < cards.length; i++) {
                if (cards[i].id === Yassm.SystemMetrics.gpuPrimaryId) {
                    primaryCard = cards[i];
                    break;
                }
            }

            if (!primaryCard && cards.length > 0) {
                primaryCard = cards[0];
            }

            if (primaryCard) {
                appendGpuProcs(lines, primaryCard, ctx);
            }
        }

        insertGraph(lines, gpuGraphAt, gpuHistory, Yassm.I18n.t("title.gpu"), 0, false, undefined, undefined, Yassm.SystemMetrics.gpuHistoryLength, "%");

        return tooltipBlock(Yassm.I18n.t("title.gpu"), lines.join("\n"));
    }

    function netTooltip(withProcesses, ctx, segment) {
        const metrics = Yassm.SystemMetrics;
        // With Single off, the bar has one segment per direction (netDown or
        // netUp): its tooltip carries only that direction's data and plot.
        // The merged bar segment and the desktop bubble keep both directions
        // and choose between stacked and mirrored plots (ctx.netPlot).
        const direction = segment === "netDown" ? "down" : segment === "netUp" ? "up" : "";
        const netTitle = direction === "down"
            ? Yassm.I18n.t("title.net") + " ↓"
            : direction === "up"
                ? Yassm.I18n.t("title.net") + " ↑"
                : Yassm.I18n.t("title.net");

        if (!metrics.hasNetwork) {
            return tooltipBlock(netTitle, Yassm.I18n.t("common.unavailable"));
        }

        const ifaceIcon = metrics.vpnInterface ? (ctx.iconVpn || ctx.iconWifi) : (metrics.activeWifi ? ctx.iconWifi : ctx.iconEthernet);
        const lines = [centeredMark + ctx.iconSwap + " " + Yassm.I18n.t("head.io")];

        // The interface rows are built before the I/O lines so the block
        // width can be reserved once: a long SSID makes the address table
        // wider than the graph, and the earlier lines must still end on the
        // same right edge.
        const ifaceRows = [];

        ifaceRows.push({
            label: Yassm.I18n.t("net.lan"),
            value: metrics.ifaceIpv4 !== "" ? masked(metrics.ifaceIpv4) : "--"
        });

        // The WAN address belongs to the default view on both surfaces:
        // it is the address the machine is seen as from outside, not an
        // extended detail.
        const wanFlag = Yassm.Format.countryFlag(metrics.wanCountry);

        // A flag glyph is narrower than two monospace cells (1.77 measured),
        // which leaves a justified cell a pixel short. The desktop grid
        // drops it; the bar tooltip keeps it. The flag goes before the
        // address: trailing, it pushed the WAN IP a couple of cells off the
        // right-aligned address column.
        // The WAN value is shared in SystemMetrics but belongs to the
        // widget that requested the lookup: an opted-out instance never
        // shows another instance's address.
        const wanEnabled = ctx.wanLookup === true;
        const wanPlain = wanEnabled && !(ctx.desktop === true && !ctx.showExtended) ? wanFlag : "";

        ifaceRows.push({
            label: Yassm.I18n.t("net.wan"),
            value: wanEnabled && metrics.wanIp !== "" ? (wanPlain !== "" ? wanPlain + " " : "") + masked(metrics.wanIp) : "--",
            link: wanEnabled && metrics.wanIp !== "" ? metrics.wanIp : ""
        });

        if (ctx.showExtended) {
            ifaceRows.push({
                label: Yassm.I18n.t("net.gateway"),
                value: metrics.gatewayV4 !== "" ? masked(metrics.gatewayV4) : "--"
            });
        }

        // The interface name only earns its row next to the extended data
        // (gateway, radio details); with LAN, WAN and SSID alone it
        // just repeats "wlan0" or "eth0".
        if (ctx.showExtended) {
            ifaceRows.push({
                label: Yassm.I18n.t("net.iface"),
                value: metrics.networkInterface,
                // The interface name is one text value: its digits (wlan0,
                // eth0) must not be split into a number run.
                typed: "value"
            });
        }

        if (ctx.showExtended && metrics.vpnInterface) {
            const kind = String(metrics.vpnKind || "").trim();

            ifaceRows.push({
                label: Yassm.I18n.t("net.vpn"),
                value: kind !== "" ? metrics.vpnInterface + " (" + kind + ")" : metrics.vpnInterface,
                // An interface name is one text value: its digits must not be
                // split into a number run.
                typed: "value"
            });
        }

        if (metrics.activeWifi) {
            ifaceRows.push({
                label: Yassm.I18n.t("net.ssid"),
                value: metrics.wifiSsid !== "" ? safeText(masked(metrics.wifiSsid, true)) : Yassm.I18n.t("common.hidden_ssid"),
                // The SSID is a text value: one `value` run, never split
                // on its digits.
                typed: "value"
            });
        }

        if (metrics.activeWifi) {
            // The band follows the SSID: on the desktop the two share one
            // line, and on a wired link neither row exists.
            ifaceRows.push({
                label: Yassm.I18n.t("net.band"),
                value: metrics.wifiFreqMhz > 0 ? Yassm.Format.formatBand(metrics.wifiFreqMhz) : "--"
            });
        }

        if (ctx.showExtended && metrics.activeWifi) {
            ifaceRows.push({
                label: Yassm.I18n.t("net.signal"),
                value: metrics.wifiLevel < 0 ? Math.round(metrics.wifiLevel) + " dBm" : "--"
            });
        }

        // Interface names and any other external value in this table are
        // sanitized before they are measured or drawn.
        for (let i = 0; i < ifaceRows.length; i++) {
            ifaceRows[i].value = safeText(ifaceRows[i].value);
        }

        const netWidth = function (text) {
            return String(text).replace(/[\u0001-\u001F]/g, "").replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]/g, "_").length;
        };
        let barLabelWidth = 0;
        let barValueWidth = 0;

        for (let i = 0; i < ifaceRows.length; i++) {
            barLabelWidth = Math.max(barLabelWidth, ifaceRows[i].label.length);
            barValueWidth = Math.max(barValueWidth, netWidth(ifaceRows[i].value));
        }

        // The external probe is a separate opt-in: the row reads the
        // shipped gateway sample unless this widget asked for ping.omacom.io.
        const externalPing = ctx.externalPing === true;
        const latencyText = function () {
            if (externalPing) {
                return metrics.externalPingMeasured ? (metrics.externalPingMs > 0 ? Math.round(metrics.externalPingMs) + " ms" : "KO") : "--";
            }

            return metrics.pingMeasured ? (metrics.pingMs > 0 ? Math.round(metrics.pingMs) + " ms" : "KO") : "--";
        };
        const ioWidth = function (arrow, rate, total) {
            return netWidth(arrow + " " + Yassm.Format.formatRateField(rate)) + 3 + netWidth(Yassm.Format.formatSessionCell(total, Yassm.I18n.t("common.cum")));
        };
        const ioReserve = direction === "down"
            ? ioWidth("↓", metrics.networkRxKib, metrics.networkRxSessionKb)
            : direction === "up"
                ? ioWidth("↑", metrics.networkTxKib, metrics.networkTxSessionKb)
                : Math.max(ioWidth("↓", metrics.networkRxKib, metrics.networkRxSessionKb), ioWidth("↑", metrics.networkTxKib, metrics.networkTxSessionKb));
        const latencyHost = Yassm.I18n.t(externalPing ? "net.latency_host_external" : "net.latency_host");
        const latencyReserve = ctx.hasPing ? netWidth(latencyHost) + 3 + netWidth(latencyText()) : 0;
        const netProcRows = ctx.showExtended ? limitedProcessRows(Yassm.SystemMetrics.networkProcRows || [], ctx) : [];
        // Reserve the table grid even before the first rows land (two samples
        // are needed): the bubble must not widen when processes appear.
        const netProcTable = ctx.showExtended ? netProcessTable(netProcRows, direction) : null;
        const netProcWidth = netProcTable ? netProcTable.rowWidth : 0;
        // The widest line wins the bubble; laying every bar row out on
        // this floor keeps the I/O rows, the latency and the interface
        // table flush with the same right edge.
        const netFloor = function () {
            return Math.max(
                linesFloor(lines),
                graphBlockWidth(),
                ioReserve,
                latencyReserve,
                netProcWidth,
                ctx.desktop !== true ? barLabelWidth + 2 + barValueWidth : 0
            );
        };

        // One target for the I/O rows, the latency, the interface table
        // and the graph captions, ruler margins included.
        const netBlock = Math.max(netFloor(), graphBlockWidth());

        if (direction === "down") {
            lines.push(spreadCells("↓ " + Yassm.Format.formatRateField(metrics.networkRxKib), Yassm.Format.formatSessionCell(metrics.networkRxSessionKb, Yassm.I18n.t("common.cum")), netBlock));
        } else if (direction === "up") {
            // Keep the upload arrow dimmed, like its half of a two-way plot,
            // while the single-direction reading and plot stay legible.
            lines.push(spreadCells(dimMark + "↑" + dimEndMark + " " + Yassm.Format.formatRateField(metrics.networkTxKib), Yassm.Format.formatSessionCell(metrics.networkTxSessionKb, Yassm.I18n.t("common.cum")), netBlock));
        } else if (ctx.desktop === true) {
            // Two columns on the desktop bubble, extended or not: download
            // at the left edge, upload at the right one. "cum" on both
            // surfaces: the line is already the widest thing in the bubble.
            // The bar keeps its two rows.
            // Fixed fields: the rate switches K/M/G every few ticks and a
            // cumulative gains a digit. A varying width would resize the
            // whole desktop stack once a second; formatRate is always
            // three digits plus a unit, and the cum cell keeps a fixed
            // width (the label's length plus 14) and hugs the right edge.
            const ioCell = function (arrow, rate, total) {
                return arrow + " " + Yassm.Format.formatRate(rate) + "/s " + Yassm.Format.formatSessionCompact(total, Yassm.I18n.t("common.cum"));
            };

            // One space between the two directions: the arrows and units
            // already separate them, and the column drops from 45 to 43.
            // Only the upload arrow is dimmed, like the plot's top half.
            lines.push(spreadCells(ioCell("↓", metrics.networkRxKib, metrics.networkRxSessionKb), ioCell(dimMark + "↑" + dimEndMark, metrics.networkTxKib, metrics.networkTxSessionKb), 0, 1));
        } else {
            lines.push(spreadCells("↓ " + Yassm.Format.formatRateField(metrics.networkRxKib), Yassm.Format.formatSessionCell(metrics.networkRxSessionKb, Yassm.I18n.t("common.cum")), netBlock));
            // Only the arrow glyph takes the plot's dim run: the upload
            // half of the graph is dimmed, so the legend maps onto it at a
            // glance while the readings stay fully legible.
            lines.push(spreadCells(dimMark + "↑" + dimEndMark + " " + Yassm.Format.formatRateField(metrics.networkTxKib), Yassm.Format.formatSessionCell(metrics.networkTxSessionKb, Yassm.I18n.t("common.cum")), netBlock));
        }

        // The latency is a default reading, like the addresses: it needs
        // the ping capability, not extended data.
        if (ctx.hasPing) {
            const latency = latencyText();

            lines.push("");
            lines.push(centeredMark + ctx.iconUptime + " " + Yassm.I18n.t("head.latency"));
            // Desktop default view: host at the left edge, reading at the
            // right one, like the other data blocks.
            lines.push(spreadCells(latencyHost, latency, netBlock));
        }

        lines.push("");
        lines.push(centeredMark + ifaceIcon + " " + Yassm.I18n.t("head.interface"));

        // The bubble width is shared and fixed, so a value landing late
        // (ip, route files, WAN lookup, `iw`) cannot resize it.

        if (ctx.desktop === true && !ctx.showExtended) {
            // The desktop default view pairs the addresses: LAN at the left
            // edge, WAN at the right one, then a lone row (SSID) if any.
            // The label field follows the rows shown, not the extended set.
            let gridLabelWidth = 0;
            let gridValueWidth = 0;

            for (let i = 0; i < ifaceRows.length; i++) {
                gridLabelWidth = Math.max(gridLabelWidth, ifaceRows[i].label.length);
                gridValueWidth = Math.max(gridValueWidth, String(ifaceRows[i].value).length);
            }

            // Fixed-width cells with the value right-aligned, like the RAM
            // grid: both pairs share the same left edge for the right
            // column, and every value ends on the bubble edge.
            const cell = function (index) {
                const row = ifaceRows[index];
                const padded = String(row.value).padStart(gridValueWidth);
                const valueText = row.link ? linkRun(padded, "wan:" + encodeURIComponent(String(row.link))) : typedValue(row, padded);
                const text = row.label.padEnd(gridLabelWidth) + "  " + valueText;

                return String(row.value) === "--" ? dimMark + text + dimEndMark : text;
            };

            const gridFloor = netBlock;

            for (let i = 0; i < ifaceRows.length; i += 2) {
                const left = cell(i);

                lines.push(i + 1 < ifaceRows.length ? spreadCells(left, cell(i + 1), netBlock) : left);
            }
        } else if (ctx.desktop !== true) {
            // Bar tooltip: one row per interface entry. The label stays at
            // the left edge and the value is right-aligned in a column
            // anchored to the right edge of the block, like the machine
            // pair's right-hand value.
            //
            // Widths are counted in displayed cells, not UTF-16 units: a
            // flag is one surrogate pair per regional indicator, so its
            // four units render as two cells. Using .length here pushed
            // every address two cells off the shared right edge.
            const padStartCells = function (text, width) {
                return " ".repeat(Math.max(0, width - netWidth(text))) + String(text);
            };
            const valueStart = Math.max(barLabelWidth + 2, netBlock - barValueWidth);

            for (let i = 0; i < ifaceRows.length; i++) {
                const padded = padStartCells(ifaceRows[i].value, barValueWidth);
                const valueText = ifaceRows[i].link
                    ? linkRun(padded, "wan:" + encodeURIComponent(String(ifaceRows[i].link)))
                    : typedValue(ifaceRows[i], padded);

                const text = ifaceRows[i].label.padEnd(valueStart) + valueText;

                lines.push(String(ifaceRows[i].value) === "--" ? dimMark + text + dimEndMark : text);
            }
        } else {
            // Desktop extended: one row per entry, the label at the left
            // edge and the value against the bubble's right edge. The
            // target includes the widest row: a longer WAN address must not
            // leave the LAN and gateway values short of the same edge.
            let ifaceRowWidth = 0;

            for (let i = 0; i < ifaceRows.length; i++) {
                ifaceRowWidth = Math.max(ifaceRowWidth, ifaceRows[i].label.length + 3 + netWidth(String(ifaceRows[i].value)));
            }

            const ifaceFloor = Math.max(netBlock, ifaceRowWidth);

            for (let i = 0; i < ifaceRows.length; i++) {
                const value = String(ifaceRows[i].value);
                const valueText = ifaceRows[i].link
                    ? linkRun(value, "wan:" + encodeURIComponent(String(ifaceRows[i].link)))
                    : typedValue(ifaceRows[i], value);
                const text = spreadCells(ifaceRows[i].label, valueText, ifaceFloor);

                // "--" means the value is not available on this link (no
                // gateway, WAN lookup pending, radio details off): dim the
                // row instead of letting it read like a real address.
                lines.push(value === "--" ? dimMark + text + dimEndMark : text);
            }
        }

        if (netProcTable && netProcRows.length > 0) {
            const netProcFloor = Math.max(netBlock, netProcTable.rowWidth, linesFloor(lines));
            const netProcHeader = direction === "down"
                ? "↓".padStart(11)
                : direction === "up"
                    ? "↑".padStart(11)
                    : "↓".padStart(11) + "  " + "↑".padStart(11);

            lines.push("");
            lines.push(centeredMark + ctx.iconProc + " " + Yassm.I18n.t("head.proc"));
            appendTableHeader(lines, netProcTable, netProcTable.nameWidth, netProcTable.valueWidth, netProcHeader, netProcFloor);
            appendTableRows(lines, netProcTable, netProcTable.nameWidth, netProcTable.valueWidth, netProcFloor);
        }

        const graphHistory = direction === "up" ? Yassm.SystemMetrics.netTxHistory : Yassm.SystemMetrics.netRxHistory;
        const graphOther = direction === "" ? Yassm.SystemMetrics.netTxHistory : undefined;
        const graphMirror = direction === "" && ctx.netPlot === "mirror";

        insertGraph(lines, 0, graphHistory, Yassm.I18n.t("title.net"), 0, ctx.netRateScale !== "linear", graphOther, undefined, undefined, "rate", undefined, graphMirror, undefined, netBlock);

        return tooltipBlock(netTitle, lines.join("\n"));
    }

    function powerTooltip(withProcesses, ctx) {
        const metrics = Yassm.SystemMetrics;

        if (!metrics.hasBattery && !metrics.hasPowerRail && !metrics.hasBrightness && !metrics.hasRapl) {
            return tooltipBlock(Yassm.I18n.t("title.power"), Yassm.I18n.t("common.unavailable"));
        }

        const lines = [];

        // The pack rests on mains (threshold reached, or full) when it is
        // plugged and not charging: no flow in either direction.
        const packIdle = metrics.hasBattery && metrics.batteryPlugged && !metrics.batteryCharging;

        // The machine pair is drawn after the battery block, but its width
        // is needed first: the battery rows right-align on the same column,
        // so a wider pair cannot leave them short of the block's right edge.
        // A rail can read a few microwatts of noise while it is idle: below
        // 0.05 W that is not a reading, so it prints "--" and dims.
        const machineRows = metrics.hasPowerRail ? [
            {
                label: Yassm.I18n.t("power.system"),
                value: metrics.hasSystemRail && metrics.systemPowerW >= 0.05 ? metrics.systemPowerW.toFixed(1) + " W" : "--",
                },
            {
                label: Yassm.I18n.t("power.ac_input"),
                value: metrics.acInputPowerW >= 0.05 ? metrics.acInputPowerW.toFixed(1) + " W" : "--",
            }
        ] : [];
        let machinePairWidth = 0;

        const machineLabel = Yassm.I18n.t(metrics.hasPowerRail && !metrics.hasSystemRail ? "head.machine_ac" : "head.machine");

        // Each block opens with its plot; the heading doubles as the graph
        // title, and is written plainly when no plot can be drawn (graphs
        // off, or fewer than two samples).
        const appendSection = function (icon, label, history, scale, secondHistory) {
            const before = lines.length;

            insertGraph(lines, lines.length, history, label, scale, false, secondHistory, undefined, undefined, "W", label);

            if (lines.length === before) {
                lines.push(centeredMark + icon + " " + label);
            }
        };
        // The reserved block width can be wider than the current rows:
        // it only grows (a state change must not resize the tooltip), so
        // the rows have to reach it rather than stop at their own width.
        const powerReserve = function () {
            return ctx.desktop !== true ? Number(ctx.powerWidth) || 0 : 0;
        };
        const appendRows = function (rows) {
            let valueWidth = 0;

            for (let i = 0; i < rows.length; i++) {
                valueWidth = Math.max(valueWidth, rows[i].label.length + 3 + rows[i].value.length);
            }

            // Every value ends on the block edge, on both surfaces: the
            // labels stay at the left, the readings on the same column.
            const barFloor = Math.max(valueWidth, linesFloor(lines), machinePairWidth, powerReserve(), graphBlockWidth());

            for (let i = 0; i < rows.length; i++) {
                const text = spreadCells(rows[i].label, rows[i].value, barFloor);

                lines.push(rows[i].dim === true ? dimMark + text + dimEndMark : text);
            }
        };

        // Backlight levels are extended data. They belong to the machine
        // block, which can exist for them alone on a laptop with neither a
        // pack nor an SMC rail.
        const brightnessRows = [];

        if (ctx.showExtended) {
            if (metrics.hasScreenBrightness) {
                brightnessRows.push({
                    label: Yassm.I18n.t("power.screen"),
                    value: Math.round(metrics.screenBrightnessPercent) + "%"
                });
            }

            if (metrics.hasKeyboardBrightness) {
                brightnessRows.push({
                    label: Yassm.I18n.t("power.keyboard"),
                    value: Math.round(metrics.keyboardBrightnessPercent) + "%"
                });
            }
        }

        const cpuPowerRows = metrics.hasRapl ? [{
            label: Yassm.I18n.t("power.cpu"),
            value: metrics.raplMeasured ? metrics.raplPowerW.toFixed(1) + " W" : "--"
        }] : [];

        // One grid for the rail pair, the backlight pair and the RAPL CPU
        // row: their values end on the same column. A wider label or value
        // widens the whole grid.
        let machineLabelWidth = 0;
        // Reserve "14.6 W"/"Charger" widths: crossing 9.9 → 10.1 must not
        // resize the tooltip.
        let machineValueWidth = 6;
        const machineGrid = machineRows.concat(brightnessRows).concat(cpuPowerRows);

        for (let i = 0; i < machineGrid.length; i++) {
            machineLabelWidth = Math.max(machineLabelWidth, machineGrid[i].label.length);
            machineValueWidth = Math.max(machineValueWidth, machineGrid[i].value.length);
        }

        if (machineRows.length === 2) {
            machinePairWidth = 2 * (machineLabelWidth + 2 + machineValueWidth) + 3;
        }

        if (metrics.hasBattery) {
            const rows = [];
            // While the pack is idle on mains, anything derived from its
            // flow — a runtime, a smoothed rate — would only print "--",
            // and the graph would be a flat line. Keep the readings that
            // still describe the pack.
            const state = batteryStateLabel(metrics.batteryStatus) + " (" + Math.round(metrics.batteryPercent) + "%)";

            rows.push({
                label: Yassm.I18n.t("battery.state"),
                value: state
            });

            if (!packIdle) {
                let remaining = "--";

                if (metrics.batteryStatus === "Charging" && metrics.batteryTimeToFull > 0) {
                    remaining = Yassm.Format.formatDuration(metrics.batteryTimeToFull);
                } else if (metrics.batteryTimeToEmpty > 0) {
                    remaining = Yassm.Format.formatDuration(metrics.batteryTimeToEmpty);
                }

                rows.push({
                    label: Yassm.I18n.t("battery.remaining_time"),
                    value: remaining
                });
            }

            // How long the current state has lasted: charging, on mains, or
            // on battery. The sampler stamps each change, UPower exposes none.
            let since = 0;
            let sinceLabel = "";

            if (metrics.batteryCharging && metrics.batteryChargingSince > 0) {
                since = metrics.batteryChargingSince;
                sinceLabel = Yassm.I18n.t("battery.charging_since");
            } else if (metrics.batteryStateSince > 0) {
                since = metrics.batteryStateSince;
                sinceLabel = Yassm.I18n.t(metrics.batteryPlugged ? "battery.on_mains_since" : "battery.on_battery_since");
            }

            if (since > 0) {
                rows.push({
                    label: sinceLabel,
                    value: Yassm.Format.formatDuration((Date.now() - since) / 1000)
                });
            }

            if (ctx.showExtended) {
                // The instant power is the graph's newest sample: no row
                // repeats it (and UPower's slower changeRate would disagree
                // with the plot at every transition).
                if (!packIdle) {
                    // Smoothed rate and the runtime it implies: UPower's own
                    // estimate is a running average too, and the two rarely
                    // agree.
                    const averageText = metrics.powerAverageW > 0 ? metrics.powerAverageW.toFixed(1) + " W" : "--";

                    rows.push({
                        label: Yassm.I18n.t("battery.average"),
                        value: averageText,
                        dim: averageText === "--"
                    });

                    const estimateText = metrics.batteryEstimateHours > 0 ? Yassm.Format.formatDuration(metrics.batteryEstimateHours * 3600) : "--";

                    rows.push({
                        label: Yassm.I18n.t("battery.estimate"),
                        value: estimateText,
                        dim: estimateText === "--"
                    });
                }

                // The battery's own sysfs `temp`, the same file upowerd reads
                // for `Temperature`; it needs no sensor scan. A hwmon sensor
                // whose name mentions "batt" is only a fallback for packs
                // that expose no temp file.
                let batteryCelsius = Number(metrics.batteryTemperatureC) || 0;

                if (!(batteryCelsius > 0)) {
                    for (let i = 0; i < metrics.temperatures.length; i++) {
                        if (metrics.temperatures[i].sensor.toLowerCase().indexOf("batt") >= 0) {
                            batteryCelsius = metrics.temperatures[i].celsius;
                            break;
                        }
                    }
                }

                if (batteryCelsius > 0) {
                    rows.push({
                        label: Yassm.I18n.t("battery.temperature"),
                        value: Math.round(batteryCelsius) + "°C"
                    });
                }

                const capacityText = metrics.batteryEnergyCapacityWh > 0 ? metrics.batteryEnergyCapacityWh.toFixed(1) + " Wh" : "--";

                rows.push({
                    label: Yassm.I18n.t("battery.energy_max"),
                    value: capacityText
                });
                rows.push({
                    label: Yassm.I18n.t("battery.cycles"),
                    value: metrics.batteryCycles > 0 ? String(metrics.batteryCycles) : "--"
                });
                rows.push({
                    label: Yassm.I18n.t("battery.health"),
                    value: metrics.batteryHealth > 0 ? Math.round(metrics.batteryHealth) + "%" : "--"
                });
            }

            const outHistory = metrics.powerOutHistory || [];
            const inHistory = metrics.powerInHistory || [];
            let powerPeak = 0;

            for (let i = 0; i < outHistory.length; i++) {
                powerPeak = Math.max(powerPeak, outHistory[i]);
            }

            for (let i = 0; i < inHistory.length; i++) {
                powerPeak = Math.max(powerPeak, inHistory[i]);
            }

            if (packIdle) {
                // Nothing flows: a plain heading keeps the block's name
                // without drawing a dead graph.
                lines.push(centeredMark + ctx.iconBatteryFull + " " + Yassm.I18n.t("head.battery"));
            } else {
                appendSection(ctx.iconBatteryFull, Yassm.I18n.t("head.battery"), outHistory, Math.max(5, Math.ceil(powerPeak / 5) * 5), inHistory);
            }

            if (ctx.desktop === true && !ctx.showExtended) {
                // One line on the desktop bubble: how long the current
                // source has lasted, with the level, then the runtime at
                // the right edge. The extended view keeps the full rows.
                const sinceText = since > 0 ? sinceLabel + " " + Yassm.Format.formatDuration((Date.now() - since) / 1000) : "";
                const left = sinceText !== "" ? sinceText + " (" + Math.round(metrics.batteryPercent) + "%)" : state;
                let right = "";

                if (metrics.batteryStatus === "Charging" && metrics.batteryTimeToFull > 0) {
                    right = Yassm.I18n.t("battery.full_in") + "  " + Yassm.Format.formatDuration(metrics.batteryTimeToFull);
                } else if (!metrics.batteryPlugged && metrics.batteryTimeToEmpty > 0) {
                    right = Yassm.I18n.t("battery.runtime") + "  " + Yassm.Format.formatDuration(metrics.batteryTimeToEmpty);
                }

                lines.push(right !== "" ? spreadCells(left, right) : left);
            } else {
                appendRows(rows);
            }
        }

        if (metrics.hasPowerRail || brightnessRows.length > 0 || cpuPowerRows.length > 0) {
            if (lines.length > 0) {
                lines.push("");
            }

            if (metrics.hasPowerRail) {
                const history = metrics.systemPowerHistory || [];
                let peak = 0;

                for (let i = 0; i < history.length; i++) {
                    peak = Math.max(peak, history[i]);
                }

                // With no total rail the plot is the charger input: say so
                // instead of letting it pass for the machine's own draw
                // (machineLabel is resolved with the pair above).

                // One plot at a time on the desktop bubble: while the pack
                // is active (discharging or charging), its graph is the
                // story, so the machine plot yields and the heading stays
                // plain. The machine plot returns when the pack rests on
                // mains, and it is always there on a machine with no
                // battery. The bar tooltip keeps both plots.
                if (ctx.desktop === true && metrics.hasBattery && !packIdle) {
                    lines.push(centeredMark + ctx.iconServer + " " + machineLabel);
                } else {
                    appendSection(ctx.iconServer, machineLabel, history, Math.max(5, Math.ceil(peak / 5) * 5));
                }

                // The two rails are one reading: one line on both surfaces.
                // The desktop bubble spreads the pair to its edges; the bar
                // tooltip lands on the graph's width, so it reads as a real
                // two-column line instead of a compact run.
                const cell = function (row) {
                    return row.label.padEnd(machineLabelWidth) + "  " + row.value.padStart(machineValueWidth);
                };

                lines.push(spreadCells(cell(machineRows[0]), cell(machineRows[1]), Math.max(linesFloor(lines), powerReserve(), graphBlockWidth())));
            } else {
                // No rail: the heading still names the block that carries
                // the backlights.
                lines.push(centeredMark + ctx.iconServer + " " + machineLabel);
            }

            // Screen and keyboard share one line, like the rail pair
            // above: both surfaces keep the block's two edges, so the
            // backlights read as one more row of the machine table.
            if (brightnessRows.length === 2) {
                const cell = function (row) {
                    return row.label.padEnd(machineLabelWidth) + "  " + row.value.padStart(machineValueWidth);
                };

                lines.push(spreadCells(cell(brightnessRows[0]), cell(brightnessRows[1]), Math.max(linesFloor(lines), powerReserve(), graphBlockWidth())));
            } else if (brightnessRows.length === 1) {
                appendRows(brightnessRows);
            }

            if (cpuPowerRows.length > 0) {
                appendRows(cpuPowerRows);
            }
        }

        // Reserve the width of the whole block: the machine draw crossing a
        // digit must not resize the tooltip, and the battery state can be
        // shorter than the pair. The reserve only grows.
        const visible = function (text) {
            return text.replace(/[\u0001-\u001F]/g, "").replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]/g, "_").length;
        };
        let powerWidth = visible(Yassm.I18n.t("title.power"));

        for (let i = 0; i < lines.length; i++) {
            powerWidth = Math.max(powerWidth, visible(lines[i]));
        }

        const reservedPowerWidth = ctx.desktop !== true ? Math.max(powerWidth, Number(ctx.powerWidth) || 0) : 0;

        if (ctx.desktop !== true && reservedPowerWidth > (Number(ctx.powerWidth) || 0) && typeof ctx.setPowerWidth === "function") {
            const next = reservedPowerWidth;

            Qt.callLater(function () {
                ctx.setPowerWidth(next);
            });
        }

        return tooltipBlock(Yassm.I18n.t("title.power"), lines.join("\n"), reservedPowerWidth);
    }

    function alertsTooltip(withProcesses, ctx) {
        const metrics = Yassm.SystemMetrics;
        const systemUnits = metrics.failedSystemUnits || [];
        const userUnits = metrics.failedUserUnits || [];
        const zombies = metrics.zombieAlerts || [];
        const missingDeps = metrics.missingRequiredDeps || [];
        const lines = [];

        if (missingDeps.length > 0) {
            lines.push(centeredMark + ctx.iconAlert + " " + Yassm.I18n.t("head.missing"));

            for (let i = 0; i < missingDeps.length; i++) {
                const dep = missingDeps[i];
                lines.push(labelRun(dep.name + " — " + Yassm.I18n.t("dep." + dep.name, dep.purpose)));
            }
        }

        const unitRows = 15;
        const unitName = function (value) {
            const text = safeText(value);
            return text.length > 60 ? text.slice(0, 59) + "…" : text;
        };
        const appendUnits = function (units, icon, title) {
            if (units.length === 0) {
                return;
            }

            if (lines.length > 0) {
                lines.push("");
            }

            lines.push(centeredMark + icon + " " + title);

            const shown = units.slice(0, unitRows);

            for (let i = 0; i < shown.length; i++) {
                lines.push(labelRun(unitName(shown[i])));
            }

            if (units.length > shown.length) {
                const remaining = units.length - shown.length;
                lines.push(smallMark + "… " + String(remaining) + " " + Yassm.I18n.plural("alert.more_units", remaining) + smallEndMark);
            }
        };

        appendUnits(systemUnits, ctx.iconServer, Yassm.I18n.t("head.systemd"));
        appendUnits(userUnits, ctx.iconUser, Yassm.I18n.t("head.systemd_user"));

        if (zombies.length > 0) {
            if (lines.length > 0) {
                lines.push("");
            }

            lines.push(centeredMark + ctx.iconGhost + " " + Yassm.I18n.t("head.zombie"));

            // Aligned columns: pid, name, age, then the parent that is not
            // reaping the child, which is the actionable bit.
            //
            // The list is capped: a leak can leave hundreds of zombies, and
            // an unbounded table made the bubble taller than the screen
            // (the popup does not scroll). The oldest come first, so the
            // ones that need attention stay visible.
            const zombieRows = 15;
            const sorted = zombies.slice().sort(function (left, right) {
                return right.age - left.age;
            });
            const shown = sorted.slice(0, zombieRows);
            let zombiePidWidth = 0;
            let zombieNameWidth = 0;
            let zombieAgeWidth = 0;

            for (let i = 0; i < shown.length; i++) {
                zombiePidWidth = Math.max(zombiePidWidth, String(shown[i].pid).length);
                zombieNameWidth = Math.max(zombieNameWidth, safeText(shown[i].name).length);
                zombieAgeWidth = Math.max(zombieAgeWidth, Yassm.Format.formatDuration(shown[i].age).length);
            }

            for (let i = 0; i < shown.length; i++) {
                const zombie = shown[i];

                lines.push(String(zombie.pid).padStart(zombiePidWidth) + "  " + labelRun(safeText(zombie.name).padEnd(zombieNameWidth)) + "  " + Yassm.Format.formatDuration(zombie.age).padStart(zombieAgeWidth) + "  ← " + zombie.parentPid + " " + labelRun(safeText(zombie.parentName)));
            }

            if (sorted.length > shown.length) {
                const remaining = sorted.length - shown.length;
                lines.push(smallMark + "… " + String(remaining) + " " + Yassm.I18n.plural("alert.more_zombies", remaining) + smallEndMark);
            }
        }

        // The four metric alerts are label/value rows, right-aligned on
        // one column like every other reading: the sentence forms
        // ("Usage / : 34%") left every value short of the edge, and a
        // floor computed before the rows only saw the unit list.
        const metricRows = [];

        if (metrics.diskAlert) {
            metricRows.push({
                icon: ctx.iconDisk,
                title: Yassm.I18n.t("head.disk"),
                label: Yassm.I18n.t("alerts.disk_label"),
                value: Math.round(metrics.diskPercent) + "%"
            });
        }

        if (metrics.memoryAlert) {
            metricRows.push({
                icon: ctx.iconMemory,
                title: Yassm.I18n.t("head.ram"),
                label: Yassm.I18n.t("alerts.ram_label"),
                value: Math.round(metrics.memoryPercent) + "%"
            });
        }

        if (metrics.batteryHealthAlert) {
            metricRows.push({
                icon: ctx.iconBatteryEmpty,
                title: Yassm.I18n.t("head.battery"),
                label: Yassm.I18n.t("alerts.battery_label"),
                value: Math.round(metrics.batteryHealth) + "%"
            });
        }

        if (metrics.cpuAlert) {
            metricRows.push({
                icon: ctx.iconCpu,
                title: Yassm.I18n.t("head.cpu"),
                label: Yassm.I18n.t("alerts.cpu_label"),
                value: Math.round(globalCpuPercent(metrics.cpuPercent)) + "%"
            });
        }

        if (metrics.loadAlert) {
            metricRows.push({
                icon: ctx.iconLoadHigh,
                title: Yassm.I18n.t("head.load"),
                label: Yassm.I18n.t("alerts.load_label"),
                value: Math.round(metrics.loadPercent) + "%"
            });
        }

        const raiseLabel = Yassm.I18n.t("alerts.raise_label");
        const raiseValue = Math.round(Number(metrics.alertSettings.age) || 0) + " s";
        let alertFloor = Math.max(Number(blockWidthChars) || 0, linesFloor(lines), raiseLabel.length + 3 + raiseValue.length);

        for (let i = 0; i < metricRows.length; i++) {
            alertFloor = Math.max(alertFloor, metricRows[i].label.length + 3 + metricRows[i].value.length);
        }

        for (let i = 0; i < metricRows.length; i++) {
            const row = metricRows[i];

            if (lines.length > 0) {
                lines.push("");
            }

            lines.push(centeredMark + row.icon + " " + row.title);
            lines.push(criticalMark + spreadCells(row.label, row.value, alertFloor) + criticalEndMark);
        }

        // The delay is the same for the metric alerts and the zombies;
        // systemd units do not wait. Say it once, in the same value column
        // as the readings, so the block keeps one right edge.
        if (metricRows.length > 0 || metrics.hasZombies) {
            lines.push("");
            lines.push(dimMark + spreadCells(raiseLabel, raiseValue, alertFloor) + dimEndMark);
        }

        return tooltipBlock(Yassm.I18n.t("title.alerts"), lines.join("\n"));
    }

    function uptimeTooltip(withProcesses, ctx) {
        const metrics = Yassm.SystemMetrics;
        const dateLabel = Yassm.I18n.t("uptime.date");
        const dateText = metrics.installDate !== "" ? safeText(metrics.installDate) : Yassm.I18n.t("common.unknown");
        const ageDays = installAgeDays();
        const rows = [
            {
                label: Yassm.I18n.t("uptime.today"),
                value: Qt.formatDate(new Date(), "d MMM yyyy"),
                typed: "value"
            },
            {
                label: Yassm.I18n.t("uptime.age"),
                value: ageDays >= 0 ? formatInstallAge(ageDays) : Yassm.I18n.t("common.unknown")
            },
            {
                label: dateLabel,
                value: dateText,
                typed: "value"
            },
            {
                label: Yassm.I18n.t("uptime.update"),
                value: metrics.updateDate !== "" ? safeText(metrics.updateDate) : Yassm.I18n.t("common.unknown"),
                typed: "value"
            }
        ];
        let width = 0;

        for (let i = 0; i < rows.length; i++) {
            width = Math.max(width, rows[i].label.length + 3 + rows[i].value.length);
        }

        const lines = [];

        for (let i = 0; i < rows.length; i++) {
            const text = spreadCells(rows[i].label, typedValue(rows[i], String(rows[i].value)), width);

            lines.push(text);
        }

        return tooltipBlock(Yassm.I18n.t("title.uptime"), lines.join("\n"));
    }

    function packagesTooltip(withProcesses, ctx) {
        const metrics = Yassm.SystemMetrics;
        // Counts, not measurements: one row per ecosystem with its two
        // readings, then the upgrade date the Uptime bubble already
        // carries. A missing tool answers -1, drawn as a dash; a flatpak row
        // also recedes when the flatpak command itself is absent.
        const flatpakMissing = (metrics.missingDeps || []).some(function (dep) {
            return dep && dep.name === "flatpak";
        });
        const rows = [
            {
                label: Yassm.I18n.t("packages.pacman"),
                first: metrics.pacmanExplicit,
                firstUnit: Yassm.I18n.t("packages.explicit"),
                second: metrics.pacmanTotal,
                secondUnit: Yassm.I18n.t("packages.total"),
                // The asterisk ties the explicit count to the
                // repository-less footnote; it sits in the count field's
                // padding cell. ASCII keeps the body font's advance.
                mark: metrics.pacmanForeign > 0 ? "*" : ""
            },
            {
                label: Yassm.I18n.t("packages.flatpak"),
                first: metrics.flatpakUser,
                firstUnit: Yassm.I18n.t("packages.user"),
                second: metrics.flatpakSystem,
                secondUnit: Yassm.I18n.t("packages.system"),
                muted: flatpakMissing
            },
            {
                label: Yassm.I18n.t("packages.mise"),
                first: metrics.miseUser,
                firstUnit: Yassm.I18n.t("packages.user"),
                second: metrics.miseSystem,
                secondUnit: Yassm.I18n.t("packages.system")
            },
            {
                // First-party plugins ship with Omarchy; this row counts the
                // ones the user installed.
                label: Yassm.I18n.t("packages.plugins"),
                first: metrics.omarchyPluginsEnabled,
                firstUnit: Yassm.I18n.t("packages.enabled"),
                second: metrics.omarchyPluginsTotal,
                secondUnit: Yassm.I18n.t("packages.total")
            }
        ];
        let labelWidth = 0;

        for (let i = 0; i < rows.length; i++) {
            labelWidth = Math.max(labelWidth, rows[i].label.length);
        }

        const count = function (value) {
            return value >= 0 ? String(value) : "--";
        };
        // Four fixed fields so the grid holds whatever the numbers and the
        // words do: label, count, first unit, then the second group. A
        // unit is padded to its column, otherwise the right-hand counts
        // drift with the longer word ("explicit" against "user").
        const countWidth = 4;
        let leftUnitWidth = 0;
        let rightUnitWidth = 0;

        for (let i = 0; i < rows.length; i++) {
            const mark = rows[i].mark ? rows[i].mark : "";

            // The mark rides with its unit, so it counts in the column
            // width: otherwise the starred row is one cell wider and the
            // right-hand column shifts for that line only.
            leftUnitWidth = Math.max(leftUnitWidth, rows[i].firstUnit.length + mark.length);
            rightUnitWidth = Math.max(rightUnitWidth, rows[i].secondUnit.length);
        }

        // Build the table rows first: the whole block shares one width,
        // so the section rule, the installed columns and the pending
        // counts meet the same right edge. Spreading each line to its own
        // natural width left the rule short of the table.
        const rightLine = function (text) {
            return rightMark + smallMark + text + smallEndMark;
        };
        const tableRows = [];

        for (let i = 0; i < rows.length; i++) {
            const mark = rows[i].mark ? rows[i].mark : "";
            const left = rows[i].label.padEnd(labelWidth)
                + "  " + count(rows[i].first).padStart(countWidth)
                + " " + (rows[i].firstUnit + mark).padEnd(leftUnitWidth);
            // The second unit closes the table's right edge: pad it on the
            // left, or "total" stops a cell before "system" and the
            // right-aligned note lines look past the table instead of
            // meeting it.
            const right = count(rows[i].second).padStart(countWidth)
                + " " + rows[i].secondUnit.padStart(rightUnitWidth);

            tableRows.push({
                left: left,
                right: right,
                muted: rows[i].muted === true
            });
        }

        // Pending upgrades: the count when the check answered, a dash
        // otherwise, and the whole row recedes when there is nothing to do.
        const pending = [
            {
                label: Yassm.I18n.t("packages.pacman"),
                value: metrics.updatesPacman
            },
            {
                label: Yassm.I18n.t("packages.flatpak"),
                value: metrics.updatesFlatpak,
                muted: flatpakMissing
            },
            {
                label: Yassm.I18n.t("packages.mise"),
                value: metrics.updatesMise
            }
        ];

        // Extended adds the package names behind the counts, in the order
        // the check reported them, capped at twenty across the three
        // ecosystems. Each ecosystem with pending names gets at least one
        // name before the remaining slots are filled in order, and each
        // ecosystem that does not fit keeps its own "… +N" line. A name is
        // a text value, so a label run keeps digits in names such as
        // "python3.12" out of the value type.
        const pendingNameLists = [
            metrics.updatesPacmanNames || [],
            metrics.updatesFlatpakNames || [],
            metrics.updatesMiseNames || []
        ];
        const nameLimit = 20;
        const shownNames = [[], [], []];
        const hiddenNames = [0, 0, 0];
        const clipName = function (name) {
            const text = safeText(name);

            return text.length > 30 ? text.slice(0, 29) + "…" : text;
        };
        let shownCount = 0;

        // First pass: one name for every ecosystem that has any, so a
        // large pacman list cannot hide flatpak and mise entirely.
        for (let i = 0; i < pendingNameLists.length; i++) {
            const list = pendingNameLists[i];

            if (list.length > 0 && shownCount < nameLimit) {
                shownNames[i].push(clipName(list[0]));
                shownCount += 1;
            }
        }

        // Second pass: fill the remaining slots in ecosystem order.
        for (let i = 0; i < pendingNameLists.length; i++) {
            const list = pendingNameLists[i];

            for (let j = shownNames[i].length; j < list.length && shownCount < nameLimit; j++) {
                shownNames[i].push(clipName(list[j]));
                shownCount += 1;
            }
        }

        for (let i = 0; i < pendingNameLists.length; i++) {
            const reported = Math.max(0, Number(pending[i].value) || 0);

            hiddenNames[i] = Math.max(pendingNameLists[i].length, reported) - shownNames[i].length;
        }

        let namesWidth = 0;

        for (let i = 0; i < shownNames.length; i++) {
            for (let j = 0; j < shownNames[i].length; j++) {
                namesWidth = Math.max(namesWidth, 2 + visibleCells(shownNames[i][j]));
            }

            if (hiddenNames[i] > 0) {
                namesWidth = Math.max(namesWidth, 2 + visibleCells("… +" + hiddenNames[i]));
            }
        }

        // `pacman -Qm`: the packages no repository provides. A footnote on
        // its own line under the table, fainter than the rest and carrying
        // the same star as the count it explains.
        const footnote = metrics.pacmanForeign >= 0 ? "*" + count(metrics.pacmanForeign) + " " + Yassm.I18n.t("packages.foreign") : "";
        // The upgrade date closes the block, faint and right-aligned like
        // the repository-less footnote: context, not a reading.
        const update = metrics.updateDate !== "" ? safeText(metrics.updateDate) : Yassm.I18n.t("common.unknown");
        const updateText = Yassm.I18n.t("packages.last_update") + "  " + update;
        let blockWidth = Math.max(Number(model.blockWidthChars) || 0, visibleCells(Yassm.I18n.t("title.packages")));

        for (let i = 0; i < tableRows.length; i++) {
            blockWidth = Math.max(blockWidth, visibleCells(tableRows[i].left) + 3 + visibleCells(tableRows[i].right));
        }

        const pendingLeft = function (label) {
            return label.padEnd(labelWidth) + "  " + "".padStart(countWidth) + " " + "".padEnd(leftUnitWidth);
        };
        const pendingRight = function (value) {
            return count(value).padStart(countWidth) + " " + "".padEnd(rightUnitWidth);
        };

        for (let i = 0; i < pending.length; i++) {
            blockWidth = Math.max(blockWidth, visibleCells(pendingLeft(pending[i].label)) + 3 + visibleCells(pendingRight(pending[i].value)));
        }

        if (footnote !== "") {
            blockWidth = Math.max(blockWidth, visibleCells(rightLine(footnote)));
        }

        blockWidth = Math.max(blockWidth, visibleCells(rightLine(updateText)));

        if (ctx.showExtended) {
            blockWidth = Math.max(blockWidth, namesWidth);
        }

        const lines = [];

        for (let i = 0; i < tableRows.length; i++) {
            const tableLine = spreadCells(tableRows[i].left, tableRows[i].right, blockWidth);

            lines.push(tableRows[i].muted ? dimMark + tableLine + dimEndMark : tableLine);
        }

        if (footnote !== "") {
            lines.push(rightLine(footnote));
        }

        lines.push("");

        const updatesLabel = Yassm.I18n.t("packages.updates");

        lines.push(centeredMark + ctx.iconPackageUpdate + " " + updatesLabel);

        // Same label column as the table above, with the count meeting
        // the block's right edge.
        for (let i = 0; i < pending.length; i++) {
            const pendingLine = spreadCells(pendingLeft(pending[i].label), pendingRight(pending[i].value), blockWidth);

            lines.push(pending[i].muted === true || !(Number(pending[i].value) > 0) ? dimMark + pendingLine + dimEndMark : pendingLine);

            if (ctx.showExtended) {
                for (let j = 0; j < shownNames[i].length; j++) {
                    lines.push("  " + packageRun(shownNames[i][j]));
                }

                if (hiddenNames[i] > 0) {
                    lines.push(smallMark + "  … +" + hiddenNames[i] + smallEndMark);
                }
            }
        }

        lines.push(rightLine(updateText));

        return tooltipBlock(Yassm.I18n.t("title.packages"), lines.join("\n"));
    }

    function tempTooltip(withProcesses, ctx) {
        const metrics = Yassm.SystemMetrics;
        const temperatures = metrics.temperatures || [];
        const fans = metrics.fans || [];

        if (temperatures.length === 0 && fans.length === 0) {
            return tooltipBlock(Yassm.I18n.t("title.sensors"), Yassm.I18n.t("common.unavailable"));
        }

        // One "name value unit" grid shared by both sections: the names
        // and the numbers line up from the first sensor to the last fan.
        const tempRows = [];
        const fanRows = [];
        const hidden = Sensors.hiddenIndex(ctx.hiddenSensors);
        let nameWidth = 0;
        let valueWidth = 0;

        for (let i = 0; i < temperatures.length; i++) {
            if (Sensors.isHidden(hidden, temperatures[i].key, temperatures[i].sensor)) {
                continue;
            }

            const name = safeText(Sensors.displayName(ctx.sensorNames, temperatures[i].key, Yassm.Format.cleanSensorName(temperatures[i].sensor), temperatures[i].sensor));
            const value = temperatures[i].celsius.toFixed(1);

            tempRows.push({
                name: name,
                value: value,
                celsius: temperatures[i].celsius
            });
        }

        // Each surface can keep only the hottest few: the rows arrive sorted
        // by temperature, and 0 means no limit.
        const sensorLimit = Math.max(0, Number(ctx.sensorLimit) || 0);

        if (sensorLimit > 0 && tempRows.length > sensorLimit) {
            tempRows.length = sensorLimit;
        }

        for (let i = 0; i < tempRows.length; i++) {
            nameWidth = Math.max(nameWidth, tempRows[i].name.length);
            valueWidth = Math.max(valueWidth, tempRows[i].value.length);
        }

        for (let i = 0; i < fans.length; i++) {
            if (Sensors.isHidden(hidden, fans[i].key, fans[i].name)) {
                continue;
            }

            const name = safeText(Sensors.displayName(ctx.sensorNames, fans[i].key, String(fans[i].name), fans[i].name));
            const value = String(Math.round(fans[i].rpm));

            nameWidth = Math.max(nameWidth, name.length);
            valueWidth = Math.max(valueWidth, value.length);
            fanRows.push({
                name: name,
                value: value,
                // A fan at 0 rpm is stopped: report it, but keep it out of
                // the way of the sensors that are actually measuring.
                dim: !(Number(fans[i].rpm) > 0)
            });
        }


        const lines = [];
        // The desktop pairs two sensors per line, extended or not, like
        // the mounts: name/value, then the next name/value. A long driver
        // label is truncated with an ellipsis: the panel lets the user
        // rename the sensor, and one label must not stretch the bubble.
        // The bar keeps one row per sensor: the label at the left edge,
        // the reading on the right edge.
        const desktopGrid = ctx.desktop === true;
        const barFloor = function () {
            return Math.max(linesFloor(lines), graphBlockWidth());
        };
        const appendGrid = function (rows, unit, floor, isDim, typedName) {
            const nameCap = 12;
            let field = 0;
            let valueField = 0;

            for (let i = 0; i < rows.length; i++) {
                field = Math.max(field, Math.min(rows[i].name.length, nameCap));
                valueField = Math.max(valueField, rows[i].value.length);
            }

            const cell = function (index) {
                const row = rows[index];
                const name = row.name.length > nameCap ? row.name.slice(0, nameCap - 1) + "…" : row.name;
                const nameText = typedName ? labelRun(name.padEnd(field)) : name.padEnd(field);
                const valueText = row.value.padStart(valueField) + " " + unit;

                // Keep the name as a real label even for a stopped fan: only
                // the reading recedes, not the label typography.
                return nameText + "  " + (isDim(row) ? dimMark + valueText + dimEndMark : valueText);
            };

            for (let i = 0; i < rows.length; i += 2) {
                const left = cell(i);

                lines.push(i + 1 < rows.length ? spreadCells(left, cell(i + 1), floor) : left);
            }
        };

        // Every row was hidden in the panel: say so instead of an empty
        // grid, and keep the graph (it still covers all sensors).
        if (tempRows.length === 0 && fanRows.length === 0) {
            lines.push(smallMark + Yassm.I18n.t("sensors.none_selected") + smallEndMark);
        }

        if (tempRows.length > 0) {
            lines.push(centeredMark + ctx.iconTemp + " " + Yassm.I18n.t("head.temperatures"));

            if (desktopGrid) {
                // Cool sensors are context: anything at or below 35 C.
                appendGrid(tempRows, "°C", linesFloor(lines), function () {
                    return false;
                }, true);
            } else {
                const floor = barFloor();

                for (let i = 0; i < tempRows.length; i++) {
                    const right = tempRows[i].value.padStart(valueWidth) + " " + "°C";
                    const text = spreadCells(labelRun(tempRows[i].name), right, floor);

                    lines.push(text);
                }
            }
        }

        if (fanRows.length > 0) {
            if (lines.length > 0) {
                lines.push("");
            }

            lines.push(centeredMark + ctx.iconFan + " " + Yassm.I18n.t("head.fans"));

            if (desktopGrid) {
                appendGrid(fanRows, "rpm", linesFloor(lines), function (row) {
                    return row.dim === true;
                }, true);
            } else {
                const floor = barFloor();

                for (let i = 0; i < fanRows.length; i++) {
                    const right = fanRows[i].value.padStart(valueWidth) + " " + "rpm";
                    const rightText = fanRows[i].dim === true ? dimMark + right + dimEndMark : right;
                    const text = spreadCells(labelRun(fanRows[i].name), rightText, floor);

                    lines.push(text);
                }
            }
        }

        // Absolute mode uses a fixed 0-100 °C scale: the same frame on every
        // machine, whatever the thresholds. Auto still follows the window peak.
        const tempAuto = ctx.graphScale === "auto";

        insertGraph(lines, 0, Yassm.SystemMetrics.tempHistory, Yassm.I18n.t("title.sensors"), tempAuto ? 0 : 100, false, undefined, undefined, undefined, "\u00B0C");

        return tooltipBlock(Yassm.I18n.t("title.sensors"), lines.join("\n"));
    }

}
