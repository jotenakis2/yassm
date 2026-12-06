pragma ComponentBehavior: Bound

import QtQuick
import "lib" as Yassm
import "lib/Graph.js" as Graph

// The content of a module's tooltip: a title and the styled lines the view
// renders. The bar popup and the desktop widget each own an instance and pass
// the settings and data they want through `ctx`, so one builder serves both.
QtObject {
    id: model

    // Everything the builder reads that is not a SystemMetrics sample: the
    // settings it honours, the process tables, the GPU reading and the icons.
    property var ctx: ({})

    // The desktop columns give every bubble of a stack the same width. The
    // block is measured on its own lines, so a narrow module (GPU, swap) kept
    // a short section rule while its bubble was widened to the stack: set the
    // shared width here, in characters, and the rules fill the bubble.
    property int blockWidthChars: 0

    readonly property string sectionMark: "\u0001"
    readonly property string centeredMark: "\u0002"
    readonly property string boldMark: "\u0003"
    readonly property string dimMark: "\u0004"
    readonly property string dimEndMark: "\u0005"
    readonly property string faintMark: "\u0008"
    readonly property string faintEndMark: "\u0009"
    readonly property string smallMark: "\u0006"
    readonly property string smallEndMark: "\u0007"

    function content(segment, withProcesses) {
        if (!segment) {
            return {
                title: "",
                lines: []
            };
        }

        return parseContent(moduleTooltip(segment, withProcesses));
    }

    // The label is the unit of hiding, not the sysfs path: the panel lists
    // sensors by label, and a driver can expose the same label at several
    // paths (the tas2764 codec comes and goes with the audio stack, an hwmon
    // renumbers on resume). Hiding one path only let the next one appear as a
    // new, visible row, which read as "excluded sensors coming back".
    function sensorIsHidden(key, name) {
        const exact = String(key);
        const wanted = name === undefined || name === null ? "" : String(name);

        for (let i = 0; i < ctx.hiddenSensors.length; i++) {
            const saved = String(ctx.hiddenSensors[i]);

            if (saved === exact) {
                return true;
            }

            if (wanted !== "") {
                const separator = saved.indexOf("|");

                if (separator >= 0 && saved.slice(separator + 1) === wanted) {
                    return true;
                }
            }
        }

        return false;
    }
    function sensorDisplayName(key, fallback, rawName) {
        const exact = String(key);
        let stored = ctx.sensorNames[exact];
        const wanted = String(rawName === undefined || rawName === null ? (fallback === undefined || fallback === null ? "" : fallback) : rawName);

        // A custom name keyed on an old hwmon path still applies when the
        // sensor keeps its driver label.
        if (stored === undefined || stored === null) {
            for (const saved in ctx.sensorNames) {
                const separator = String(saved).indexOf("|");

                if (separator >= 0 && String(saved).slice(separator + 1) === wanted) {
                    stored = ctx.sensorNames[saved];
                    break;
                }
            }
        }

        const value = stored === undefined || stored === null ? "" : String(stored).trim();

        // Control characters drive the tooltip formatting: a name must never
        // smuggle one in, and 30 characters keep the column reasonable.
        return value === "" ? safeText(fallback).replace(/[\u0000-\u001F\u007F]/g, " ").slice(0, 30) : value.replace(/[\u0000-\u001F\u007F]/g, " ").slice(0, 30);
    }
    function safeText(value) {
        return String(value === undefined || value === null ? "" : value).replace(/[\u0000-\u001F\u007F]/g, " ");
    }

    function masked(text, all) {
        const value = String(text);

        return ctx.maskAddresses ? value.replace(all === true ? /./g : /[0-9]/g, "•") : value;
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
                const heading = line.startsWith(sectionMark) || line.startsWith(centeredMark);
                const bold = !heading && line.startsWith(boldMark);

                lines.push({
                    text: heading || bold ? line.slice(1).replace(/\u00A0+$/, "") : line,
                    heading: heading,
                    bold: bold
                });
            }
        }

        return {
            title: title,
            lines: lines
        };
    }
    function sectionRuleChar() {
        if (ctx.sectionRuleStyle === "dots") {
            return "·";
        }

        return ctx.sectionRuleStyle === "dashed" ? "╌" : "─";
    }
    function userSummaryLine(selfValue, rootValue, otherValue, memory) {
        // Both lines read in percent: of the total CPU for the fast sampler,
        // of the total RAM for the RSS sums.
        const valueWidth = 6;
        const labelWidth = 7;
        const totalRamKb = Number(Yassm.SystemMetrics.memoryTotalKb);
        const format = function (value) {
            if (!memory) {
                return value.toFixed(1) + "%";
            }

            return (totalRamKb > 0 ? 100 * value / totalRamKb : 0).toFixed(1) + "%";
        };
        const column = function (label, value) {
            return Yassm.I18n.t(label).padEnd(labelWidth) + format(value).padStart(valueWidth);
        };
        const parts = [column("group.you", selfValue), column("group.root", rootValue), column("group.others", otherValue)];

        return parts.join("  ");
    }

    function historyTrend(history, minuteSamples, secondHistory) {
        const values = (history || []).slice();

        if (secondHistory !== undefined) {
            for (let i = 0; i < values.length; i++) {
                values[i] = (Number(values[i]) || 0) + (Number(secondHistory[i]) || 0);
            }
        }

        return Graph.historyTrend(values, minuteSamples);
    }

    function graphScaleText(value, unit) {
        const number = Number(value);

        if (!Number.isFinite(number) || number <= 0) {
            return "";
        }

        if (unit === "rate") {
            return String(Yassm.Format.formatRate(number)).replace(/^\s+/, "") + "iB/s";
        }

        return String(Math.round(number)).padStart(3, " ") + " " + unit;
    }

    // Splice the braille graph in at `index`. The five-minute window stays the
    // same everywhere, and so does the width, so a minute looks the same in
    // every tooltip.
    function insertGraph(lines, index, history, title, forcedScale, logScale, secondHistory, baseline, windowSamples, unit, trendLabel) {
        const width = ctx.graphWidthChars;
        const window = Math.max(2, Math.round(Number(windowSamples) || Yassm.SystemMetrics.historyLength));
        const graph = brailleGraph(history, 4, width, forcedScale, logScale, secondHistory, baseline, window);

        if (graph.length === 0) {
            return;
        }

        // Section title like the other blocks: a glyph, a label and the trend
        // of the window.
        // One minute is a fifth of the graph window; deriving the sample count
        // from the window keeps GPU (Slow) and Fast histories on the same
        // time basis, and the merged series makes a stacked graph's arrow
        // agree with the plot.
        const trend = historyTrend(history, Math.max(2, Math.round(window / 5)), secondHistory);
        const arrow = trend > 0 ? "↗" : (trend < 0 ? "↘" : "→");

        lines.splice(index, 0, centeredMark + ctx.iconGraph + " " + (trendLabel || Yassm.I18n.t("head.trend")) + " " + arrow);

        // The top of the scale, at the left of the plot in its margin, dimmed
        // like the ruler: the same width as the graph, so nothing moves.
        const scale = graphScaleText(graph.topValue, unit || "");
        let offset = 1;

        if (scale !== "") {
            lines.splice(index + offset, 0, centeredMark + dimMark + scale.padEnd(width) + dimEndMark);
            offset += 1;
        }

        for (let i = 0; i < graph.length; i++) {
            lines.splice(index + offset + i, 0, centeredMark + graph[i]);
        }

        // The dim markers are control characters: the ruler takes the visible
        // width, or it would grow and shift as the second series appears.
        const visibleWidth = graph[0].replace(/[\u0001-\u0009]/g, "").length;

        lines.splice(index + offset + graph.length, 0, centeredMark + dimMark + graphRuler(visibleWidth) + dimEndMark);
        lines.splice(index + offset + graph.length + 1, 0, "");
    }

    // Time ruler under a graph: one tick per minute across the five-minute
    // window, from -5m to 0m, in both cases. It is exactly as wide as the
    // graph, so it never widens the tooltip.
    function graphRuler(widthChars) {
        return Graph.graphRuler(widthChars);
    }

    function brailleGraph(history, textRows, widthChars, forcedScale, logScale, secondHistory, baseline, windowSamples) {
        const values0 = history || [];
        const second0 = secondHistory || [];
        const split = secondHistory !== undefined;
        const rows = Math.max(1, Math.min(6, Math.round(textRows) || 3));
        const glyphs = Math.max(8, Math.min(120, Math.round(Number(widthChars) || 30)));
        const columns = glyphs * 2;

        if (!ctx.showGraphs || values0.length < 2) {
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
            if (split) {
                values[i] += Number(other[i]) || 0;
            }
        }

        // Absolute: one dot row is 100 / (rows * 4) percent, so the graph reads
        // as a level. Auto: the scale follows the peak of the window, rounded
        // up to the next 10 %, so a quiet machine still shows its variations.
        let scale = 100;
        const fixed = Number(forcedScale);
        const floor = Number(baseline) > 0 ? Number(baseline) : 0;
        let peak = 0;

        for (let i = 0; i < values.length; i++) {
            peak = Math.max(peak, values[i]);
        }

        if (logScale !== true && Number.isFinite(fixed) && fixed > 0) {
            scale = fixed;
        } else if (logScale !== true && ctx.graphScale === "auto") {
            scale = Math.max(10, Math.ceil(peak / 10) * 10);
        }
        // Rates use a logarithmic scale: a fixed 64 KiB/s floor and a ceiling
        // at the next power of two above the peak, so one row is always a
        // constant factor and the background traffic stays visible under a
        // burst. Percentages keep the linear scales above.
        let logFloor = 0;
        let logSpan = 0;

        if (logScale === true) {
            logFloor = 64;

            const top = Math.pow(2, Math.ceil(Math.log2(Math.max(peak, logFloor * 2))));

            logSpan = Math.log2(top / logFloor);
        }

        const levelFor = function (value) {
            if (logFloor > 0) {
                if (!(value > 0)) {
                    return 0;
                }

                return Math.max(0, Math.min(levels, (Math.log2(Math.max(value, logFloor)) - Math.log2(logFloor)) / logSpan * levels));
            }

            // A baseline lifts the bottom of the scale: temperatures never
            // start at 0 °C, so a 20-100 °C window uses the whole height.
            return (Math.max(0, value - floor)) / Math.max(1, scale - floor) * levels;
        };
        // One glyph column covers several samples. Take the peak of the bucket
        // instead of one sample: at five minutes a column is about four
        // seconds, and picking a single sample made spikes appear, vanish and
        // come back as the mapping drifted.
        const bucketPeak = function (index) {
            return Graph.bucketPeak(values, other, index, samples, columns, split);
        };;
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
                    const filled = levelFor(bucket.total);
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

        // The top of the scale rides on the returned rows: a QML property
        // written here would be a binding loop inside tooltipContent.
        out.topValue = logFloor > 0 ? logFloor * Math.pow(2, logSpan) : scale;

        return out;
    }

    function processTable(entries, memory) {
        let nameWidth = 0;
        let valueWidth = 0;
        let ownerWidth = 0;
        const rows = [];

        for (let i = 0; i < entries.length; i++) {
            const name = safeText(entries[i].name);
            const value = memory ? Yassm.Format.formatKib(entries[i].value) : entries[i].value.toFixed(1) + "%";
            const owner = entries[i].uid === undefined ? "" : safeText(Yassm.SystemMetrics.userName(entries[i].uid));

            nameWidth = Math.max(nameWidth, name.length);
            valueWidth = Math.max(valueWidth, value.length);
            ownerWidth = Math.max(ownerWidth, owner.length);
            rows.push({
                name: name,
                value: value,
                owner: owner
            });
        }

        return {
            rows: rows,
            nameWidth: nameWidth,
            valueWidth: valueWidth,
            ownerWidth: ownerWidth,
            // Name + gap + value + optional gap and owner, exactly as
            // appendTableRows renders it.
            rowWidth: nameWidth + 2 + valueWidth + (ownerWidth > 0 ? 2 + ownerWidth : 0)
        };
    }

    function appendTableRows(lines, table, nameWidth, valueWidth) {
        const nw = nameWidth === undefined ? table.nameWidth : nameWidth;
        const vw = valueWidth === undefined ? table.valueWidth : valueWidth;

        for (let i = 0; i < table.rows.length; i++) {
            const row = table.rows[i];
            // The owner trails the value, dimmed and ragged, so the name and
            // value columns keep the alignment of the block above.
            const owner = row.owner ? dimMark + "  " + row.owner + dimEndMark : "";

            lines.push(row.name.padEnd(nw) + "  " + row.value.padStart(vw) + owner);
        }
    }

    function coreEntry(label, value, labelWidth, frequency, frequencyWidth) {
        const percent = Math.max(0, Math.min(100, Math.round(Number(value) || 0)));
        let entry = String(label).padStart(labelWidth || 2, "0") + " " + String(percent).padStart(3, " ") + "%";

        if (frequencyWidth > 0) {
            const mhz = Number(frequency);
            const text = Number.isFinite(mhz) && mhz > 0 ? String(Math.round(mhz)).padStart(frequencyWidth) : "--".padStart(frequencyWidth);

            // No parentheses: two spaces then the MHz value, right-aligned in
            // a shared field so the "MHz" column stays put on every core. The
            // clock is secondary information, so it is drawn dimmer.
            entry += dimMark + "  " + text + " MHz" + dimEndMark;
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
    function compressionLine(originalKb, compressedKb) {
        const original = Yassm.Format.snapSwapKb(originalKb);
        const compressed = Yassm.Format.snapSwapKb(compressedKb);
        const ratio = compressed > 0 ? original / compressed : 0;

        return Yassm.Format.formatKib(original).padEnd(9, " ") + " →  " + ctx.iconZip + " " + Yassm.Format.formatKib(compressed).padStart(9, " ") + (ratio > 0 ? " (" + ratio.toFixed(2) + ":1)" : "");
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
            return status || Yassm.I18n.t("battery.unknown");
        }
    }

    function batteryPowerArrow() {
        const status = Yassm.SystemMetrics.batteryStatus;

        if (status === "Discharging") {
            return "↓";
        }

        if (status === "Charging") {
            return "↑";
        }

        return "";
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

    // Installation age and date belong to the extended data: they are static
    // facts about the machine, not part of the live uptime reading.
    function installRows(bootLabel) {
        const metrics = Yassm.SystemMetrics;
        const ageDays = installAgeDays();
        const ageLabel = Yassm.I18n.t("uptime.age");
        const dateLabel = Yassm.I18n.t("uptime.date");
        const updateLabel = Yassm.I18n.t("uptime.update");
        const width = Math.max(bootLabel.length, ageLabel.length, dateLabel.length, updateLabel.length);
        const lines = [];

        if (ageDays >= 0) {
            lines.push(ageLabel.padEnd(width) + " : " + formatInstallAge(ageDays));
        }

        // Dates are reference data, not a live reading: dimmed like the other
        // secondary rows.
        lines.push(dimWhen(dateLabel.padEnd(width) + " : " + (metrics.installDate !== "" ? metrics.installDate : Yassm.I18n.t("common.unknown")), true));
        lines.push(dimWhen(updateLabel.padEnd(width) + " : " + (metrics.updateDate !== "" ? metrics.updateDate : Yassm.I18n.t("common.unknown")), true));

        return {
            width: width,
            lines: lines
        };
    }

    // Wrap a finished tooltip line in the dim markers when it carries no
    // usable reading (zeros, a "--" placeholder): the row should recede
    // instead of looking like a measurement.
    function dimWhen(text, dim) {
        return dim ? dimMark + text + dimEndMark : text;
    }

    function singlePressureRows(ten, sixty, threeHundred) {
        const labels = ["10s", "60s", "300s"];
        const values = [ten, sixty, threeHundred].map(function (value) {
            return Number(value || 0).toFixed(1) + "%";
        });
        // Fixed columns: PSI values never shift when a digit appears.
        const valueWidth = 6;

        return labels.map(function (label, index) {
            const line = label.padStart(4) + "  " + values[index].padStart(valueWidth);

            return dimWhen(line, values[index] === "0.0%");
        });
    }

    function pressureRows(someTen, someSixty, someThreeHundred, fullTen, fullSixty, fullThreeHundred) {
        const labels = ["10s", "60s", "300s"];
        const some = [someTen, someSixty, someThreeHundred].map(function (value) {
            return Number(value || 0).toFixed(1) + "%";
        });
        const full = [fullTen, fullSixty, fullThreeHundred].map(function (value) {
            return Number(value || 0).toFixed(1) + "%";
        });
        const labelWidth = 4;
        // Fixed columns: PSI values never shift when a digit appears.
        const valueWidth = 7;

        const lines = ["".padEnd(labelWidth) + "  " + Yassm.I18n.t("psi.some").padStart(valueWidth) + "  " + Yassm.I18n.t("psi.full").padStart(valueWidth)];

        for (let i = 0; i < labels.length; i++) {
            const line = labels[i].padStart(labelWidth) + "  " + some[i].padStart(valueWidth) + "  " + full[i].padStart(valueWidth);

            lines.push(dimWhen(line, some[i] === "0.0%" && full[i] === "0.0%"));
        }

        return lines;
    }

    // minWidth reserves room for a line that only shows up once its data
    // arrives (the owner split needs two CPU samples), so the bubble opens at
    // its final width instead of growing a second later.
    function tooltipBlock(title, body, minWidth) {
        const lines = body.split("\n");

        // Control markers and surrogate pairs do not occupy cells: measuring the
        // raw string length made a dimmed line count two characters more than
        // it draws, which widened the whole bubble.
        function visibleLength(text) {
            return text.replace(/[\u0001-\u0009]/g, "").replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]/g, "_").length;
        }

        let width = Math.max(visibleLength(title), Number(minWidth) || 0, Number(model.blockWidthChars) || 0);

        for (let i = 0; i < lines.length; i++) {
            width = Math.max(width, visibleLength(lines[i]));
        }

        function padLine(line) {
            // NBSP padding keeps every line the same width, so the bar's
            // centered Text lines up their left edges in a monospace font.
            const visible = visibleLength(line);

            if (line.startsWith(centeredMark)) {
                const body = line.slice(1);

                // Section titles become a dim rule across the bubble, like the
                // alerts report's sections. The graph rows (braille), its
                // dimmed scale and the minute ruler stay centred: they are the
                // plot, not a title.
                const plotted = body.startsWith(dimMark) || /^[\u2800-\u28FF]/.test(body);

                if (ctx.sectionRuleStyle !== "none" && !plotted && width - visible >= 4) {
                    const ruleChar = sectionRuleChar();
                    const rule = width - visible - 2;
                    const left = Math.floor(rule / 2);
                    const right = rule - left;
                    const before = left > 0 ? faintMark + ruleChar.repeat(left) + faintEndMark + " " : "";
                    const after = right > 0 ? " " + faintMark + ruleChar.repeat(right) + faintEndMark : "";

                    return centeredMark + before + body + after;
                }

                const indent = Math.max(0, Math.floor((width - visible) / 2));

                return centeredMark + "\u00A0".repeat(indent) + body + "\u00A0".repeat(Math.max(0, width - indent - visible));
            }

            return line + "\u00A0".repeat(Math.max(0, width - visible));
        }

        const padded = [padLine(title.toUpperCase())];

        for (let i = 0; i < lines.length; i++) {
            padded.push(padLine(lines[i]));
        }

        return padded.join("\n");
    }

    function mountsTooltip(withProcesses) {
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
            return tooltipBlock(Yassm.I18n.t("title.disk"), Yassm.I18n.t("common.unavailable"));
        }

        let targetWidth = 0;
        let usedWidth = 0;
        let totalWidth = 0;
        let percentWidth = 0;
        const rows = [];

        for (let i = 0; i < mounts.length; i++) {
            const target = safeText(mounts[i].target);
            const used = Yassm.Format.formatBytesAsGib(mounts[i].usedBytes, 0);
            const total = Yassm.Format.formatBytesAsGib(mounts[i].totalBytes, 0);
            const percent = "(" + mounts[i].percent + "%)";

            targetWidth = Math.max(targetWidth, target.length);
            usedWidth = Math.max(usedWidth, used.length);
            totalWidth = Math.max(totalWidth, total.length);
            percentWidth = Math.max(percentWidth, percent.length);
            rows.push({
                target: target,
                used: used,
                total: total,
                percent: percent
            });
        }

        const metrics = Yassm.SystemMetrics;
        const usage = [centeredMark + ctx.iconDisk + " " + Yassm.I18n.t("head.usage")];

        for (let i = 0; i < rows.length; i++) {
            usage.push(rows[i].target.padEnd(targetWidth) + "  " + rows[i].used.padStart(usedWidth) + " / " + rows[i].total.padStart(totalWidth) + " " + rows[i].percent.padStart(percentWidth));
        }

        // Rates first: they are the live reading, the mount table is the slow
        // reference below it.
        const lines = [];

        if (ctx.showExtended) {
            lines.push(centeredMark + ctx.iconSwap + " " + Yassm.I18n.t("head.io"));
            lines.push("R" + Yassm.Format.formatRateField(metrics.diskReadKib) + "  W" + Yassm.Format.formatRateField(metrics.diskWriteKib));
            lines.push("");
        }

        for (let i = 0; i < usage.length; i++) {
            lines.push(usage[i]);
        }

        if (ctx.showExtended) {
            lines.push("");
            lines.push(centeredMark + ctx.iconLoadHigh + " " + Yassm.I18n.t("head.pressure"));

            const pressure = pressureRows(metrics.ioPressure10, metrics.ioPressure60, metrics.ioPressure300, metrics.ioPressureFull10, metrics.ioPressureFull60, metrics.ioPressureFull300);

            for (let i = 0; i < pressure.length; i++) {
                lines.push(pressure[i]);
            }

            if (withProcesses) {
                lines.push("");
                lines.push(centeredMark + ctx.iconProc + " " + Yassm.I18n.t("head.proc_user"));

                const nameWidth = 15;
                // Same fixed 12-character rate field as the NET tooltip, so the
                // unit stays put when a process crosses a unit or gains a digit.
                const rateWidth = 12;
                // name + "  R" + rate + "  W" + rate.
                const processWidth = nameWidth + rateWidth * 2 + 6;

                if (ctx.diskProcesses.length === 0) {
                    // Keep the row width so the bubble does not shrink when the
                    // last active process goes idle. Non-breaking spaces are not
                    // trimmed from the end of the line. Dimmed like the kernel
                    // row: there is nothing to report right now.
                    lines.push(dimMark + Yassm.I18n.t("common.no_io").padEnd(processWidth + 1, "\u00A0") + dimEndMark);
                } else {
                    for (let i = 0; i < ctx.diskProcesses.length; i++) {
                        const entry = ctx.diskProcesses[i];
                        const safeName = safeText(entry.name);
                        const name = safeName.length > nameWidth ? safeName.slice(0, nameWidth - 1) + "…" : safeName;

                        // Trailing NBSP: Qt drops trailing spaces when measuring a
                        // line, so without it a short rate narrowed the whole bubble
                        // once real data replaced the "No I/O" placeholder.
                        lines.push(name.padEnd(nameWidth) + "  R" + Yassm.Format.formatRateField(entry.read / 1024) + "  W" + Yassm.Format.formatRateField(entry.write / 1024) + "\u00A0");
                    }
                }
            }
        }

        // Throughput graph: a rate has no 0-100 % meaning and is bursty, so it
        // is drawn on a logarithmic scale (see brailleGraph).
        insertGraph(lines, 0, Yassm.SystemMetrics.diskReadHistory || [], Yassm.I18n.t("title.disk"), 0, true, Yassm.SystemMetrics.diskWriteHistory || [], undefined, undefined, "rate", Yassm.I18n.t("head.trend_io"));

        // Fixed width: reserved from the last full build, so the first frame
        // of a fresh shell is already as wide as the rows that follow.
        const visible = function (text) {
            return text.replace(/[\u0001-\u0009]/g, "").replace(/[\uD800-\uDBFF][\uDC00-\uDFFF]/g, "_").length;
        };
        let width = visible(Yassm.I18n.t("title.disk"));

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

        return tooltipBlock(Yassm.I18n.t("title.disk"), lines.join("\n"), ctx.mountsWidth);
    }

    // The GPU block holds the power reading only when the GPU exposes one;
    // without it, "usage" describes the single row it has.
    function gpuSectionTitle(rowCount) {
        return Yassm.I18n.t(Number(rowCount) > 1 ? "gpu.consumption" : "gpu.usage");
    }

    function moduleTooltip(key, withProcesses) {
        // The desktop widget shows the same content without the process
        // tables: they are the expensive, interactive-only part.
        if (withProcesses === undefined) {
            withProcesses = true;
        }

        const metrics = Yassm.SystemMetrics;

        if (key === "load") {
            // Load average on the left, CPU-normalised percentage on the
            // right. Both columns are fixed so the tooltip never jitters.
            const loads = [metrics.load1, metrics.load5, metrics.load15];
            const labels = [" 1 min ", " 5 min ", "15 min "];
            const cores = Math.max(1, Number(metrics.nproc) || 1);
            const lines = [];
            const loadGraphAt = 0;

            lines.push(centeredMark + ctx.iconLoadHigh + " " + Yassm.I18n.t("head.data"));

            const loadCell = function (label, value) {
                const percent = Math.round(100 * Number(value) / cores);

                return label + Yassm.Format.formatLoad(value) + " → " + String(percent).padStart(3, " ") + "%";
            };

            if (ctx.showExtended) {
                for (let i = 0; i < loads.length; i++) {
                    // The one-minute value is the live reading; the averages
                    // are context and stay in the background.
                    lines.push(dimWhen(loadCell(labels[i], loads[i]), i > 0));
                }
            } else {
                // Without the 15-minute row there is room to put the 1 and
                // 5-minute readings side by side.
                lines.push(loadCell(labels[0], loads[0]) + "     " + dimMark + loadCell(labels[1], loads[1]) + dimEndMark);
            }

            insertGraph(lines, loadGraphAt, Yassm.SystemMetrics.loadHistory, Yassm.I18n.t("title.load"), 0, false, undefined, undefined, undefined, "%");

            return tooltipBlock(Yassm.I18n.t("title.load"), lines.join("\n"));
        }

        if (key === "memory") {
            const labels = [Yassm.I18n.t("row.total"), Yassm.I18n.t("row.used"), Yassm.I18n.t("row.available")];
            const values = [Yassm.Format.formatKibAsGib(metrics.memoryTotalKb), Yassm.Format.formatKibAsGib(metrics.memoryUsedKb), Yassm.Format.formatKibAsGib(metrics.memoryAvailableKb)];
            const dims = [false, false, false];

            if (ctx.showExtended) {
                labels.push(Yassm.I18n.t("row.cache"));
                values.push(Yassm.Format.formatKibAsGib(metrics.memoryCacheKb));
                dims.push(false);
                // Buffer and Shared close the block, dimmed: both are parts of
                // the cache pool, not totals of their own.
                labels.push(Yassm.I18n.t("row.buffer"));
                values.push(Yassm.Format.formatKibAsGib(metrics.memoryBuffersKb));
                dims.push(true);
                labels.push(Yassm.I18n.t("row.shared"));
                values.push(Yassm.Format.formatKibAsGib(metrics.memorySharedKb));
                dims.push(true);
            }
            const showKernel = ctx.showExtended && metrics.kernelTotalKb > 0;
            const table = withProcesses ? processTable(ctx.processMemory, true) : [];
            const kernelValue = showKernel ? Yassm.Format.formatKib(metrics.kernelTotalKb) : "";
            // Fixed columns: the process list follows the bar refresh and the
            // values must not shift when the longest name or value changes.
            const nameWidth = 15;
            const valueWidth = 10;

            const lines = [];

            if (withProcesses && ctx.processMemory.length > 0) {
                lines.push(centeredMark + ctx.iconUser + " " + Yassm.I18n.t("head.usage"));
                lines.push(userSummaryLine(ctx.processMemorySelfKb, ctx.processMemoryRootKb, ctx.processMemoryOtherKb, true));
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

            if (ctx.showExtended) {
                // Tiny caption centred over the extra column's value: the
                // padding stays in the body font, only "htop" is small, so the
                // position is exact.
                const columnStart = nameWidth + 2 + valueWidth + 2;
                const captionPad = columnStart + valueWidth - htopText.length + Math.floor((htopText.length - 4) / 2);

                lines.push("".padEnd(captionPad) + dimMark + smallMark + "htop" + smallEndMark + dimEndMark);
            }

            for (let i = 0; i < labels.length; i++) {
                const base = labels[i].padEnd(nameWidth) + "  " + values[i].padStart(valueWidth);

                if (ctx.showExtended && i === 1) {
                    // Only the htop number is dim on the "used" row.
                    lines.push(base + dimMark + "  " + htopText.padStart(valueWidth) + dimEndMark);
                } else {
                    lines.push(dimWhen(base, dims[i]));
                }
            }

            if (ctx.showExtended) {
                lines.push("");
                lines.push(centeredMark + ctx.iconLoadHigh + " " + Yassm.I18n.t("head.pressure"));

                const pressure = pressureRows(metrics.memoryPressure10, metrics.memoryPressure60, metrics.memoryPressure300, metrics.memoryPressureFull10, metrics.memoryPressureFull60, metrics.memoryPressureFull300);

                for (let i = 0; i < pressure.length; i++) {
                    lines.push(pressure[i]);
                }
            }

            // The process section is the process table and the kernel row:
            // the desktop widget hides the whole block, header included.
            if (withProcesses && (showKernel || ctx.processMemory.length > 0)) {
                lines.push("");
                lines.push(centeredMark + ctx.iconProc + " " + Yassm.I18n.t("head.proc"));
            }

            if (withProcesses && showKernel) {
                lines.push(boldMark + dimMark + Yassm.I18n.t("row.kernel").padEnd(nameWidth) + "  " + kernelValue.padStart(valueWidth) + dimEndMark);
            }

            if (withProcesses && ctx.processMemory.length > 0) {
                appendTableRows(lines, table, nameWidth, valueWidth);
            }

            insertGraph(lines, memoryGraphAt, Yassm.SystemMetrics.memoryHistory, Yassm.I18n.t("title.ram"), 0, false, undefined, undefined, undefined, "%");

            const ramMinWidth = Math.max(userSummaryLine(0, 0, 0, true).length, table.rowWidth || 0);

            return tooltipBlock(Yassm.I18n.t("title.ram"), lines.join("\n"), ramMinWidth);
        }

        if (key === "swap") {
            const devices = metrics.swapDevices || [];
            const totalPercent = metrics.swapTotalKb > 0 ? Math.round(100 * metrics.swapUsedKb / metrics.swapTotalKb) : 0;
            const lines = [];
            const swapGraphAt = 0;

            if (ctx.showExtended && devices.length > 0) {
                let nameWidth = 0;
                let usedWidth = 0;
                let totalWidth = 0;
                const rows = [];

                for (let i = 0; i < devices.length; i++) {
                    const device = devices[i];
                    const usedText = Yassm.Format.formatKibAsGib(device.usedKb);
                    const totalText = Yassm.Format.formatKibAsGib(device.sizeKb);
                    const percent = device.sizeKb > 0 ? Math.round(100 * device.usedKb / device.sizeKb) : 0;

                    nameWidth = Math.max(nameWidth, device.name.length);
                    usedWidth = Math.max(usedWidth, usedText.length);
                    totalWidth = Math.max(totalWidth, totalText.length);
                    rows.push({
                        name: device.name,
                        used: usedText,
                        total: totalText,
                        percent: String(percent)
                    });
                }

                lines.push(centeredMark + ctx.iconSwap + " " + Yassm.I18n.t("head.devices"));

                for (let i = 0; i < rows.length; i++) {
                    const row = rows[i];

                    // Same "name : value" shape as the other tooltips; the
                    // name field keeps every colon on one column.
                    lines.push(row.name.padEnd(nameWidth) + " : " + row.used.padStart(usedWidth) + " / " + row.total.padStart(totalWidth) + " (" + row.percent + "%)");
                }
            } else {
                lines.push(Yassm.Format.formatKibAsGib(metrics.swapUsedKb) + " / " + Yassm.Format.formatKibAsGib(metrics.swapTotalKb) + " (" + totalPercent + "%)");
            }

            if (!ctx.showExtended) {
                insertGraph(lines, swapGraphAt, metrics.swapTotalKb > 0 ? Yassm.SystemMetrics.swapHistory : [], Yassm.I18n.t("title.swap"), 0, false, undefined, undefined, undefined, "%");

                return tooltipBlock(Yassm.I18n.t("title.swap"), lines.join("\n"));
            }

            const zramEntries = [];
            let zramDevices = 0;

            for (let i = 0; i < devices.length; i++) {
                const device = devices[i];

                if (!device.zram) {
                    continue;
                }

                const base = device.name.split("/").pop();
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
                    text: compressionLine(stats.originalKb, stats.memKb)
                });
            }

            if (zramEntries.length > 0) {
                lines.push("");
                lines.push(centeredMark + ctx.iconMemory + " " + Yassm.I18n.t("head.zram"));

                for (let i = 0; i < zramEntries.length; i++) {
                    // With a single zram the name adds nothing; keep it only
                    // when several devices need to be told apart.
                    const prefix = zramEntries.length > 1 ? zramEntries[i].name + ": " : "";

                    lines.push(prefix + zramEntries[i].text);
                }
            } else if (zramDevices > 0) {
                lines.push("");
                lines.push(centeredMark + ctx.iconMemory + " " + Yassm.I18n.t("head.zram"));
                lines.push(dimMark + Yassm.I18n.t("swap.empty") + dimEndMark);
            }

            // zswap is enabled: report its data, or a single dimmed "Empty".
            if (metrics.hasZswap) {
                lines.push("");
                lines.push(centeredMark + ctx.iconZip + " " + Yassm.I18n.t("head.zswap"));

                if (Yassm.Format.snapSwapKb(metrics.zswapCompressedKb) > 0) {
                    lines.push(compressionLine(metrics.zswapOriginalKb, metrics.zswapCompressedKb));
                } else {
                    lines.push(dimMark + Yassm.I18n.t("swap.empty") + dimEndMark);
                }
            }

            insertGraph(lines, swapGraphAt, metrics.swapTotalKb > 0 ? Yassm.SystemMetrics.swapHistory : [], Yassm.I18n.t("title.swap"), 0, false, undefined, undefined, undefined, "%");

            return tooltipBlock(Yassm.I18n.t("title.swap"), lines.join("\n"));
        }

        if (key === "disk") {
            return mountsTooltip(withProcesses);
        }

        if (key === "cpu") {
            const cores = metrics.corePercents || [];
            const lines = [];

            // Hidden until the first pair of snapshots lands: before that the
            // split is a meaningless row of zeros.
            if (withProcesses && ctx.processCpu.length > 0) {
                lines.push(centeredMark + ctx.iconUser + " " + Yassm.I18n.t("head.usage"));
                lines.push(userSummaryLine(ctx.processCpuSelf, ctx.processCpuRoot, ctx.processCpuOther, false));
                lines.push("");
            }

            // The graph opens the tooltip: the usage split reads under it.
            const graphAt = 0;

            if (cores.length > 0) {
                lines.push(centeredMark + ctx.iconCpu + " " + Yassm.I18n.t("head.cores"));

                const frequencies = ctx.showExtended ? (metrics.coreFreqMhz || []) : [];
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

                for (let row = 0; row < rows; row++) {
                    const cells = [];

                    for (let column = 0; column < columns; column++) {
                        const index = column * rows + row;

                        if (index < cores.length) {
                            cells.push(coreEntry(String(index + 1), cores[index], labelWidth, frequencies[index], frequencyWidth));
                        }
                    }

                    lines.push(cells.join("     "));
                }
            }

            if (ctx.showExtended) {
                lines.push("");
                lines.push(centeredMark + ctx.iconLoadHigh + " " + Yassm.I18n.t("head.pressure"));

                const pressure = singlePressureRows(metrics.cpuPressure10, metrics.cpuPressure60, metrics.cpuPressure300);

                for (let i = 0; i < pressure.length; i++) {
                    lines.push(pressure[i]);
                }
            }

            const table = withProcesses ? processTable(ctx.processCpu, false) : [];
            const showKernel = ctx.showExtended;
            const kernelValue = showKernel ? metrics.kernelPercent.toFixed(1) + "%" : "";
            const nameWidth = 15;
            const valueWidth = 6;

            // The process section is the process table and the kernel row:
            // the desktop widget hides the whole block, header included.
            if (withProcesses && (showKernel || ctx.processCpu.length > 0)) {
                if (lines.length > 0) {
                    lines.push("");
                }

                lines.push(centeredMark + ctx.iconProc + " " + Yassm.I18n.t("head.proc"));

                if (showKernel) {
                    lines.push(boldMark + dimMark + Yassm.I18n.t("row.kernel").padEnd(nameWidth) + "  " + kernelValue.padStart(valueWidth) + dimEndMark);
                }

                if (ctx.processCpu.length > 0) {
                    appendTableRows(lines, table, nameWidth, valueWidth);
                }
            }

            insertGraph(lines, graphAt, Yassm.SystemMetrics.cpuHistory, Yassm.I18n.t("title.cpu"), 0, false, undefined, undefined, undefined, "%");

            const cpuMinWidth = Math.max(userSummaryLine(0, 0, 0, false).length, table.rowWidth || 0);

            return tooltipBlock(Yassm.I18n.t("title.cpu"), lines.join("\n"), cpuMinWidth);
        }

        if (key === "gpu") {
            const headRows = [
                {
                    label: Yassm.I18n.t("gpu.usage"),
                    value: Yassm.SystemMetrics.gpu === null ? Yassm.I18n.t("common.unavailable") : Math.round(Yassm.SystemMetrics.gpu) + "%",
                    dim: Yassm.SystemMetrics.gpu === null
                }
            ];

            if (ctx.showExtended && Yassm.SystemMetrics.gpuKind === "agx" && Yassm.SystemMetrics.gpuPowerMw > 0) {
                headRows.push({
                    label: Yassm.I18n.t("gpu.power"),
                    value: Yassm.SystemMetrics.gpuPowerMw > 0 ? (Yassm.SystemMetrics.gpuPowerMw / 1000).toFixed(1) + " W" : "--",
                    dim: true
                });
            }

            // Memory is its own block: driver-side allocations and the buffers
            // the applications asked for ("objects").
            const memoryRows = [];

            if (Yassm.SystemMetrics.gpuMemoryPath !== "") {
                memoryRows.push({
                    label: Yassm.I18n.t("gpu.objects"),
                    value: Yassm.SystemMetrics.gpuMemUserKb > 0 ? Yassm.Format.formatKib(Yassm.SystemMetrics.gpuMemUserKb) : "--",
                    dim: !(Yassm.SystemMetrics.gpuMemUserKb > 0)
                });
                if (ctx.showExtended) {
                    memoryRows.push({
                        label: Yassm.I18n.t("gpu.driver"),
                        value: Yassm.SystemMetrics.gpuMemKernelKb > 0 ? Yassm.Format.formatKib(Yassm.SystemMetrics.gpuMemKernelKb) : "--",
                        dim: true
                    });
                }
            }

            // On the desktop bubble, the usage value is already in the title.
            // With extended data off the usage section would repeat it alone,
            // so drop that section there only.
            const skipUsage = ctx.desktop === true && !ctx.showExtended;

            // One label column for both blocks, so every colon lines up.
            let gpuLabelWidth = 0;

            if (!skipUsage) {
                for (let i = 0; i < headRows.length; i++) {
                    gpuLabelWidth = Math.max(gpuLabelWidth, headRows[i].label.length);
                }
            }

            for (let i = 0; i < memoryRows.length; i++) {
                gpuLabelWidth = Math.max(gpuLabelWidth, memoryRows[i].label.length);
            }

            const lines = [];
            const gpuGraphAt = 0;

            if (!skipUsage) {
                lines.push(centeredMark + ctx.iconGpu + " " + gpuSectionTitle(headRows.length));

                for (let i = 0; i < headRows.length; i++) {
                    lines.push(dimWhen(headRows[i].label.padEnd(gpuLabelWidth) + " : " + headRows[i].value, headRows[i].dim === true));
                }
            }

            if (memoryRows.length > 0) {
                // Only separate the blocks when the usage block is there; on
                // the desktop without extended data the memory block follows
                // the graph directly, like the other modules.
                if (lines.length > 0) {
                    lines.push("");
                }

                lines.push(centeredMark + ctx.iconMemory + " " + Yassm.I18n.t("gpu.memory"));

                for (let i = 0; i < memoryRows.length; i++) {
                    lines.push(dimWhen(memoryRows[i].label.padEnd(gpuLabelWidth) + " : " + memoryRows[i].value, memoryRows[i].dim === true));
                }
            }

            insertGraph(lines, gpuGraphAt, Yassm.SystemMetrics.gpu === null ? [] : Yassm.SystemMetrics.gpuHistory, Yassm.I18n.t("title.gpu"), 0, false, undefined, undefined, Yassm.SystemMetrics.gpuHistoryLength, "%");

            return tooltipBlock(Yassm.I18n.t("title.gpu"), lines.join("\n"));
        }

        if (key === "net" || key === "netDown" || key === "netUp" || key === "netOffline") {
            const metrics = Yassm.SystemMetrics;

            if (!metrics.hasNetwork) {
                return tooltipBlock(Yassm.I18n.t("title.net"), Yassm.I18n.t("common.unavailable"));
            }

            const ifaceIcon = metrics.activeWifi ? ctx.iconWifi : ctx.iconEthernet;
            const lines = [centeredMark + ctx.iconSwap + " " + Yassm.I18n.t("head.io"), "↓ " + Yassm.Format.formatRateField(metrics.networkRxKib) + "  (" + Yassm.I18n.t("common.session") + " " + Yassm.Format.formatSessionField(metrics.networkRxSessionKb) + ")", "↑ " + Yassm.Format.formatRateField(metrics.networkTxKib) + "  (" + Yassm.I18n.t("common.session") + " " + Yassm.Format.formatSessionField(metrics.networkTxSessionKb) + ")"];

            if (ctx.showExtended && ctx.hasPing) {
                const latency = metrics.pingMeasured ? (metrics.pingMs > 0 ? Math.round(metrics.pingMs) + " ms" : "KO") : "--";

                lines.push("");
                lines.push(centeredMark + ctx.iconUptime + " " + Yassm.I18n.t("head.latency"));
                lines.push("omarchy.org · " + latency);
            }

            lines.push("");
            lines.push(centeredMark + ifaceIcon + " " + Yassm.I18n.t("head.interface"));

            const ifaceRows = [];

            ifaceRows.push({
                label: Yassm.I18n.t("net.lan_ip"),
                value: metrics.ifaceIpv4 !== "" ? masked(metrics.ifaceIpv4) : "--",
                dim: true
            });

            if (ctx.showExtended) {
                ifaceRows.push({
                    label: Yassm.I18n.t("net.gateway"),
                    value: metrics.gatewayV4 !== "" ? masked(metrics.gatewayV4) : "--",
                    dim: true
                });
                const wanFlag = Yassm.Format.countryFlag(metrics.wanCountry);

                ifaceRows.push({
                    label: Yassm.I18n.t("net.wan_ip"),
                    value: metrics.wanIp !== "" ? masked(metrics.wanIp) + (wanFlag !== "" ? " " + wanFlag : "") : "--"
                });
            }

            // The interface name only earns its row next to the extended data
            // (gateway, WAN, radio details); with IP LAN and SSID alone it just
            // repeats "wlan0" or "eth0".
            if (ctx.showExtended) {
                ifaceRows.push({
                    label: Yassm.I18n.t("net.iface"),
                    value: metrics.networkInterface,
                    dim: true
                });
            }

            if (metrics.activeWifi) {
                ifaceRows.push({
                    label: Yassm.I18n.t("net.ssid"),
                    value: metrics.wifiSsid !== "" ? masked(metrics.wifiSsid, true) : Yassm.I18n.t("common.hidden_ssid")
                });
            }

            if (ctx.showExtended && metrics.activeWifi) {
                ifaceRows.push({
                    label: Yassm.I18n.t("net.signal"),
                    value: metrics.wifiLevel < 0 ? Math.round(metrics.wifiLevel) + " dBm" : "--"
                });
                ifaceRows.push({
                    label: Yassm.I18n.t("net.frequency"),
                    value: metrics.wifiFreqMhz > 0 ? Math.round(metrics.wifiFreqMhz) + " MHz" : "--"
                });
            }

            // Keep the colon column stable when extended data is toggled.
            const ifaceLabels = [Yassm.I18n.t("net.lan_ip"), Yassm.I18n.t("net.gateway"), Yassm.I18n.t("net.wan_ip"), Yassm.I18n.t("net.iface"), Yassm.I18n.t("net.ssid"), Yassm.I18n.t("net.signal"), Yassm.I18n.t("net.frequency")];
            let ifaceLabelWidth = 0;

            for (let i = 0; i < ifaceLabels.length; i++) {
                ifaceLabelWidth = Math.max(ifaceLabelWidth, ifaceLabels[i].length);
            }

            // Fixed value column: the addresses and the radio details land a
            // moment after the tooltip opens (ip, route files, WAN lookup,
            // `iw`), and a 15-character IPv4 replacing a two-character "--"
            // used to widen the whole bubble a second later.
            const ifaceValueWidth = 39;

            for (let i = 0; i < ifaceRows.length; i++) {
                const text = ifaceRows[i].label.padEnd(ifaceLabelWidth) + " : " + String(ifaceRows[i].value).padEnd(ifaceValueWidth);

                // "--" means the value is not available on this link (no
                // gateway, WAN lookup pending, radio details off): dim the row
                // instead of letting it read like a real address.
                lines.push(dimWhen(text, ifaceRows[i].dim === true || ifaceRows[i].value === "--"));
            }

            insertGraph(lines, 0, Yassm.SystemMetrics.netRxHistory, Yassm.I18n.t("title.net"), 0, true, Yassm.SystemMetrics.netTxHistory, undefined, undefined, "rate");

            return tooltipBlock(Yassm.I18n.t("title.net"), lines.join("\n"));
        }

        if (key === "battery") {
            if (!metrics.hasBattery) {
                return tooltipBlock(Yassm.I18n.t("title.battery"), Yassm.I18n.t("common.unavailable"));
            }

            const rows = [];
            const state = batteryStateLabel(metrics.batteryStatus) + " (" + Math.round(metrics.batteryPercent) + "%)";

            rows.push({
                label: Yassm.I18n.t("battery.state"),
                value: state
            });

            let remaining = "--";

            if (metrics.batteryStatus === "Charging" && metrics.batteryTimeToFull > 0) {
                remaining = Yassm.Format.formatDuration(metrics.batteryTimeToFull);
            } else if (metrics.batteryTimeToEmpty > 0) {
                remaining = Yassm.Format.formatDuration(metrics.batteryTimeToEmpty);
            }

            rows.push({
                label: Yassm.I18n.t("battery.remaining_time"),
                value: remaining,
                dim: remaining === "--"
            });

            // Smoothed rate and the runtime it implies: UPower's own estimate
            // is a running average too, and the two rarely agree.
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

            // How long the current state has lasted: charging, on mains, or on
            // battery. The sampler stamps each change, UPower exposes none.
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
                let power = "--";

                if (Number.isFinite(metrics.batteryPowerW) && Math.abs(metrics.batteryPowerW) >= 0.05) {
                    const arrow = batteryPowerArrow();
                    power = Math.abs(metrics.batteryPowerW).toFixed(1) + " W" + (arrow !== "" ? " " + arrow : "");
                }

                rows.push({
                    label: Yassm.I18n.t("battery.power"),
                    value: power,
                    dim: true
                });
                // The SMC rail covers the whole machine, not just the pack.
                rows.push({
                    label: Yassm.I18n.t("battery.system_power"),
                    value: metrics.systemPowerW > 0 ? metrics.systemPowerW.toFixed(1) + " W" : "--",
                    dim: true
                });

                // Asahi exposes the pack temperature as macsmc_battery; other
                // machines may name the sensor BAT0/battery. Use the hottest
                // sensor whose name mentions "batt".
                let batteryTemperature = null;

                for (let i = 0; i < metrics.temperatures.length; i++) {
                    if (metrics.temperatures[i].sensor.toLowerCase().indexOf("batt") >= 0) {
                        batteryTemperature = metrics.temperatures[i];
                        break;
                    }
                }

                if (batteryTemperature !== null) {
                    rows.push({
                        label: Yassm.I18n.t("battery.temperature"),
                        value: Math.round(batteryTemperature.celsius) + "°C"
                    });
                }

                rows.push({
                    label: Yassm.I18n.t("battery.cycles"),
                    value: metrics.batteryCycles > 0 ? String(metrics.batteryCycles) : "--",
                    dim: true
                });
                rows.push({
                    label: Yassm.I18n.t("battery.health"),
                    value: metrics.batteryHealth > 0 ? Math.round(metrics.batteryHealth) + "%" : "--",
                    dim: true
                });
            }

            let labelWidth = 0;

            for (let i = 0; i < rows.length; i++) {
                labelWidth = Math.max(labelWidth, rows[i].label.length);
            }

            const lines = [];

            lines.push(centeredMark + ctx.iconBatteryFull + " " + Yassm.I18n.t("head.data"));

            for (let i = 0; i < rows.length; i++) {
                const text = rows[i].label.padEnd(labelWidth) + " : " + rows[i].value;

                // A "--" placeholder means "not available right now"; dim the
                // whole row instead of letting it read as a real value.
                lines.push(rows[i].dim ? dimMark + text + dimEndMark : text);
            }

            const outHistory = Yassm.SystemMetrics.powerOutHistory || [];
            const inHistory = Yassm.SystemMetrics.powerInHistory || [];
            let powerPeak = 0;

            for (let i = 0; i < outHistory.length; i++) {
                powerPeak = Math.max(powerPeak, outHistory[i]);
            }

            for (let i = 0; i < inHistory.length; i++) {
                powerPeak = Math.max(powerPeak, inHistory[i]);
            }

            const powerScale = Math.max(5, Math.ceil(powerPeak / 5) * 5);

            insertGraph(lines, 0, outHistory, Yassm.I18n.t("title.battery"), powerScale, false, inHistory, undefined, undefined, "W");

            return tooltipBlock(Yassm.I18n.t("title.battery"), lines.join("\n"));
        }

        if (key === "alerts") {
            const systemUnits = metrics.failedSystemUnits || [];
            const userUnits = metrics.failedUserUnits || [];
            const zombies = metrics.zombieAlerts || [];
            const missingDeps = metrics.missingRequiredDeps || [];
            const lines = [];

            if (missingDeps.length > 0) {
                lines.push(centeredMark + ctx.iconAlert + " " + Yassm.I18n.t("head.missing"));

                for (let i = 0; i < missingDeps.length; i++) {
                    const dep = missingDeps[i];
                    lines.push(dep.name + " — " + Yassm.I18n.t("dep." + dep.name, dep.purpose));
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
                    lines.push(unitName(shown[i]));
                }

                if (units.length > shown.length) {
                    const remaining = units.length - shown.length;
                    lines.push(dimMark + "… " + String(remaining) + " " + Yassm.I18n.plural("alert.more_units", remaining) + dimEndMark);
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

                    lines.push(String(zombie.pid).padStart(zombiePidWidth) + "  " + safeText(zombie.name).padEnd(zombieNameWidth) + "  " + Yassm.Format.formatDuration(zombie.age).padStart(zombieAgeWidth) + "  ← " + zombie.parentPid + " " + safeText(zombie.parentName));
                }

                if (sorted.length > shown.length) {
                    const remaining = sorted.length - shown.length;
                    lines.push(dimMark + "… " + String(remaining) + " " + Yassm.I18n.plural("alert.more_zombies", remaining) + dimEndMark);
                }
            }

            if (metrics.diskAlert) {
                if (lines.length > 0) {
                    lines.push("");
                }

                lines.push(centeredMark + ctx.iconDisk + " " + Yassm.I18n.t("head.disk"));
                lines.push(Yassm.I18n.tf("alerts.disk_usage", [Math.round(metrics.diskPercent)]));
            }

            if (metrics.memoryAlert) {
                if (lines.length > 0) {
                    lines.push("");
                }

                lines.push(centeredMark + ctx.iconMemory + " " + Yassm.I18n.t("head.ram"));
                lines.push(Yassm.I18n.tf("alerts.ram_usage", [Math.round(metrics.memoryPercent)]));
            }

            if (metrics.batteryHealthAlert) {
                if (lines.length > 0) {
                    lines.push("");
                }

                lines.push(centeredMark + ctx.iconBatteryEmpty + " " + Yassm.I18n.t("head.battery"));
                lines.push(Yassm.I18n.tf("alerts.battery_health", [Math.round(metrics.batteryHealth)]));
            }

            if (lines.length === 0) {
                lines.push(Yassm.I18n.t("common.no_alerts"));
            }

            return tooltipBlock(Yassm.I18n.t("title.alerts"), lines.join("\n"));
        }

        if (key === "uptime") {
            const bootLabel = Yassm.I18n.t("uptime.boot");
            const install = ctx.showExtended ? installRows(bootLabel) : { width: 0, lines: [] };

            if (install.length === 0) {
                return tooltipBlock(Yassm.I18n.t("title.uptime"), bootLabel + " : " + Yassm.Format.formatUptimeLong(metrics.uptimeSeconds));
            }

            const lines = [bootLabel.padEnd(install.width) + " : " + Yassm.Format.formatUptimeLong(metrics.uptimeSeconds)].concat(install.lines);

            return tooltipBlock(Yassm.I18n.t("title.uptime"), lines.join("\n"));
        }

        if (key === "temp") {
            const temperatures = metrics.temperatures || [];
            const fans = metrics.fans || [];

            if (temperatures.length === 0 && fans.length === 0) {
                return tooltipBlock(Yassm.I18n.t("title.sensors"), Yassm.I18n.t("common.unavailable"));
            }

            // One "name : value unit" grid shared by both sections: the colon
            // and the numbers line up from the first sensor to the last fan.
            const tempRows = [];
            const fanRows = [];
            let nameWidth = 0;
            let valueWidth = 0;

            for (let i = 0; i < temperatures.length; i++) {
                if (sensorIsHidden(temperatures[i].key, temperatures[i].sensor)) {
                    continue;
                }

                const name = sensorDisplayName(temperatures[i].key, Yassm.Format.cleanSensorName(temperatures[i].sensor), temperatures[i].sensor);
                const value = temperatures[i].celsius.toFixed(1);

                tempRows.push({
                    name: name,
                    value: value,
                    celsius: temperatures[i].celsius
                });
            }

            // A desktop bubble can keep only the hottest few. The rows arrive
            // sorted by temperature, and the bar tooltip context carries no
            // limit, so it keeps listing every selected sensor.
            const sensorLimit = ctx.desktop === true ? Math.max(0, Number(ctx.sensorLimit) || 0) : 0;

            if (sensorLimit > 0 && tempRows.length > sensorLimit) {
                tempRows.length = sensorLimit;
            }

            for (let i = 0; i < tempRows.length; i++) {
                nameWidth = Math.max(nameWidth, tempRows[i].name.length);
                valueWidth = Math.max(valueWidth, tempRows[i].value.length);
            }

            for (let i = 0; i < fans.length; i++) {
                if (sensorIsHidden(fans[i].key, fans[i].name)) {
                    continue;
                }

                const name = sensorDisplayName(fans[i].key, String(fans[i].name), fans[i].name);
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
            // Units are right-aligned in their own field: "rpm" is one
            // character wider than "°C", so the °C pair slides under it and
            // the "C" and the "m" share a column.
            const unitWidth = Math.max("°C".length, "rpm".length);

            // Every row was hidden in the panel: say so instead of an empty
            // grid, and keep the graph (it still covers all sensors).
            if (tempRows.length === 0 && fanRows.length === 0) {
                lines.push(dimMark + Yassm.I18n.t("sensors.none_selected") + dimEndMark);
            }

            if (tempRows.length > 0) {
                lines.push(centeredMark + ctx.iconTemp + " " + Yassm.I18n.t("head.temperatures"));

                for (let i = 0; i < tempRows.length; i++) {
                    const text = tempRows[i].name.padEnd(nameWidth) + " : " + tempRows[i].value.padStart(valueWidth) + " " + "°C".padStart(unitWidth);

                    // Cool sensors are context: anything at or below 35 C.
                    lines.push(dimWhen(text, tempRows[i].celsius <= 35));
                }
            }

            if (fanRows.length > 0) {
                if (lines.length > 0) {
                    lines.push("");
                }

                lines.push(centeredMark + ctx.iconFan + " " + Yassm.I18n.t("head.fans"));

                for (let i = 0; i < fanRows.length; i++) {
                    const text = fanRows[i].name.padEnd(nameWidth) + " : " + fanRows[i].value.padStart(valueWidth) + " " + "rpm".padStart(unitWidth);

                    lines.push(fanRows[i].dim ? dimMark + text + dimEndMark : text);
                }
            }

            // Absolute mode frames the graph on the thresholds: ten degrees
            // below warm at the bottom, ten above critical at the top, so the
            // height reads against the colours the bar already uses.
            const tempAuto = ctx.graphScale === "auto";
            const tempFloor = Math.max(0, ctx.temperatureWarm - 10);
            const tempTop = Math.min(130, Math.max(tempFloor + 20, ctx.temperatureCritical + 10));

            insertGraph(lines, 0, Yassm.SystemMetrics.tempHistory, Yassm.I18n.t("title.sensors"), tempAuto ? 0 : tempTop, false, undefined, tempAuto ? 0 : tempFloor, undefined, "\u00B0C");

            return tooltipBlock(Yassm.I18n.t("title.sensors"), lines.join("\n"));
        }

        return "";
    }

}
