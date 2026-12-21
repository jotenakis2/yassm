.pragma library

// Geometry and trends of the braille graphs, as pure functions: the tooltip
// imports them, and tests/graph.test.mjs runs the same code under node.
//
// The colour markers are not needed here: the caller wraps the result.

// Direction of the last minute against the minute before: 2 fast rising, 1
// rising, 0 steady, -1 falling, -2 fast falling. Rates are compared
// relatively, so a quiet disk and a busy one use the same thresholds. With
// less than two minutes of history, the available slice is used (and the
// arrow stays steady before the first minute has a predecessor).
function historyTrend(values, minuteSamples, stableBelow) {
    const list = values || [];
    const count = list.length;
    const minute = Math.max(2, Math.round(Number(minuteSamples) || 60));
    const sampleAt = function (index) {
        const raw = list[index];

        if (raw === null || raw === undefined || raw === "") {
            return null;
        }

        const value = Number(raw);

        return Number.isFinite(value) ? value : null;
    };

    if (count < 2) {
        return 0;
    }

    // A restored ring is padded on the left with nulls: holes are missing
    // history, not zero readings, and must not fake a rise from nothing.
    const recentStart = Math.max(0, count - minute);
    const olderStart = Math.max(0, recentStart - minute);
    let older = 0;
    let recent = 0;
    let olderCount = 0;
    let recentCount = 0;

    for (let i = olderStart; i < recentStart; i++) {
        const value = sampleAt(i);

        if (value !== null) {
            older += value;
            olderCount += 1;
        }
    }

    for (let i = recentStart; i < count; i++) {
        const value = sampleAt(i);

        if (value !== null) {
            recent += value;
            recentCount += 1;
        }
    }

    if (olderCount < 2 || recentCount < 2) {
        return 0;
    }

    older /= olderCount;
    recent /= recentCount;

    // A caller can set a dead band: the rate graphs pass 100 KiB/s and read
    // steady below it, where the link is idle and the percentages are noise.
    const minimum = Number(stableBelow);

    if (Number.isFinite(minimum) && minimum > 0 && Math.max(Math.abs(older), Math.abs(recent)) < minimum) {
        return 0;
    }

    const reference = Math.max(0.5, Math.abs(older), Math.abs(recent));
    const change = recent - older;
    const magnitude = Math.abs(change);

    // A move under 10 % is noise; from 50 % it is fast.
    if (magnitude < 0.10 * reference) {
        return 0;
    }

    const direction = change > 0 ? 1 : -1;

    return magnitude >= 0.50 * reference ? 2 * direction : direction;
}

// Top of a rate axis: the next power of two above the peak, with a 128 KiB/s
// floor. The log scale reads it as doublings; the linear one keeps the same
// ladder so the axis only moves when the traffic doubles.
function rateCeiling(peak) {
    const value = Number(peak);

    return Math.pow(2, Math.ceil(Math.log2(Math.max(Number.isFinite(value) && value > 0 ? value : 0, 128))));
}

// Ceiling of the LOAD graph: the frame starts at the machine capacity (100 %),
// steps to 120 % once the load reaches 100 %, then to 150 % once it reaches
// 120 %. The step is sticky: the ceiling never falls back and never passes
// 150 %.
function loadScaleCeiling(peak, current) {
    let scale = Number(current);

    if (scale !== 120 && scale !== 150) {
        scale = 100;
    }

    const value = Number(peak);

    if (!Number.isFinite(value)) {
        return scale;
    }

    if (value >= 120) {
        return 150;
    }

    if (value >= 100 && scale < 120) {
        return 120;
    }

    return scale;
}

function trendArrow(trend) {
    if (trend >= 2) {
        return "↑";
    }

    if (trend <= -2) {
        return "↓";
    }

    return trend > 0 ? "↗" : (trend < 0 ? "↘" : "→");
}

// One graph column covers several samples: take the peak of the bucket, so a
// one-second spike is never skipped between two columns. Returns the peak of
// the total and of the first series of a stacked graph.
function bucketPeak(values, other, index, samples, columns, split) {
    const start = Math.floor(index * samples / columns);
    const end = Math.max(start + 1, Math.floor((index + 1) * samples / columns));
    let peak = 0;
    let down = 0;

    for (let i = start; i < end && i < samples; i++) {
        const total = Number(values[i]) || 0;

        if (total > peak) {
            peak = total;
        }

        if (split) {
            const first = total - (Number(other[i]) || 0);

            if (first > down) {
                down = first;
            }
        }
    }

    return {
        total: peak,
        down: down
    };
}

// Peak of each series in one column, for the mirrored NET plot (upload above
// zero, download below). The stacked graph uses bucketPeak, whose second
// series is the remainder of the total; here the two series are independent.
function bucketPeaks(values, other, index, samples, columns) {
    const start = Math.floor(index * samples / columns);
    const end = Math.max(start + 1, Math.floor((index + 1) * samples / columns));
    let down = 0;
    let up = 0;

    for (let i = start; i < end && i < samples; i++) {
        const first = Number(values[i]) || 0;
        const second = other ? Number(other[i]) || 0 : 0;

        if (first > down) {
            down = first;
        }

        if (second > up) {
            up = second;
        }
    }

    return {
        down: down,
        up: up
    };
}

// Time ruler under a graph: five equal intervals across the window, from -Nm
// to 0m, both ends included. Five is what a 35-cell plot can space evenly: ten
// minute ticks land on 3.4-cell steps and visibly jitter, while five steps
// keep the same rhythm at 5, 10 and 15 minutes — the labels carry the window,
// the ticks only mark its fifths. The width is the graph's character width, so
// the line never widens the tooltip. Every tick is the centred ╵, ends
// included, so the intervals are identical from first to last.
// The tick row alone: the labels (-Nm, 0) are added by the tooltip renderer,
// in the block's margins.
function graphTicks(widthChars) {
    const width = Math.max(8, Math.round(Number(widthChars) || 30));
    const chars = new Array(width).fill(" ");

    for (let step = 0; step <= 5; step++) {
        const column = Math.round(step * (width - 1) / 5);

        if (chars[column] !== " ") {
            continue;
        }

        // Every tick is centred in its cell, ends included: the edge glyphs
        // (▏/▕) sat on the plot's ink edges, which made the two end
        // intervals half a cell wider than the three middle ones.
        chars[column] = "╵";
    }

    return chars.join("");
}

function graphRuler(widthChars, minutes) {
    const width = Math.max(8, Math.round(Number(widthChars) || 30));
    const span = Math.max(1, Math.round(Number(minutes) || 5));
    const chars = new Array(width).fill(" ");
    const left = "-" + span + "m";
    const right = "0m";

    if (width >= 16) {
        for (let i = 0; i < left.length; i++) {
            chars[i] = left[i];
        }

        for (let i = 0; i < right.length; i++) {
            chars[width - right.length + i] = right[i];
        }
    }

    for (let step = 1; step < 5; step++) {
        const column = Math.round(step * (width - 1) / 5);

        // Keep one blank cell after the label: a longer "-10m" would
        // otherwise touch the first tick that falls just past it.
        if (chars[column] === " " && column > left.length) {
            chars[column] = "╵";
        }
    }

    return chars.join("");
}


// Points of a line chart inside width x height, auto-scaled to the finite
// span with a small padding. Values keep their array order (oldest on the
// left); null/undefined gaps return null entries so the painter leaves the
// line open. Used by the LOAD Stats chart, one series per metric.
function linePoints(values, width, height, padRatio) {
    const list = Array.isArray(values) ? values : [];
    const plotWidth = Math.max(0, Number(width) || 0);
    const plotHeight = Math.max(0, Number(height) || 0);
    const pad = Number.isFinite(Number(padRatio)) ? Math.max(0, Number(padRatio)) : 0.1;
    const valueAt = function (index) {
        if (index < 0 || index >= list.length) {
            return NaN;
        }

        const raw = list[index];

        if (raw === null || raw === undefined || raw === "") {
            return NaN;
        }

        return Number(raw);
    };
    let min = Infinity;
    let max = -Infinity;
    let hasValue = false;

    for (let i = 0; i < list.length; i++) {
        const value = valueAt(i);

        if (!Number.isFinite(value)) {
            continue;
        }

        hasValue = true;
        min = Math.min(min, value);
        max = Math.max(max, value);
    }

    if (!hasValue) {
        return [];
    }

    let lower = min;
    let upper = max;

    if (!(upper > lower)) {
        const delta = Math.max(Math.abs(lower) * 0.1, 1);

        lower -= delta;
        upper += delta;
    } else {
        const span = upper - lower;

        lower -= span * pad;
        upper += span * pad;
    }

    const count = list.length;
    const out = [];

    for (let i = 0; i < count; i++) {
        const value = valueAt(i);

        if (!Number.isFinite(value)) {
            out.push(null);
            continue;
        }

        out.push({
            x: count > 1 ? i * plotWidth / (count - 1) : 0,
            y: plotHeight - (value - lower) / (upper - lower) * plotHeight
        });
    }

    return out;
}

// Bucket averages of a series, one bucket per output point: each point
// averages every sample in its time slice of the window, so a one-second
// spike is smoothed instead of flashing in and out as the history shifts.
function lineBuckets(values, maxSegments) {
    const list = Array.isArray(values) ? values : [];

    if (list.length === 0) {
        return [];
    }

    const requested = Number(maxSegments);
    const limit = Number.isFinite(requested) && requested >= 2 ? Math.round(requested) : list.length;
    const count = Math.max(2, Math.min(limit, Math.max(2, list.length)));
    const valueAt = function (index) {
        if (index < 0 || index >= list.length) {
            return NaN;
        }

        const raw = list[index];

        if (raw === null || raw === undefined || raw === "") {
            return NaN;
        }

        return Number(raw);
    };
    const total = list.length;
    const averages = [];

    for (let bucket = 0; bucket < count; bucket++) {
        const start = Math.floor(bucket * total / count);
        const end = bucket === count - 1
            ? total
            : Math.max(start + 1, Math.floor((bucket + 1) * total / count));
        let sum = 0;
        let samples = 0;

        for (let i = start; i < end; i++) {
            const value = valueAt(i);

            if (Number.isFinite(value)) {
                sum += value;
                samples += 1;
            }
        }

        averages.push(samples === 0 ? null : sum / samples);
    }

    return averages;
}

// Full line series for the LOAD Stats chart, ready to be painted as simple
// rotated rectangles (QML items, no Canvas/Shape/FBO): segments, last point
// and the actual min/max of the bucket-averaged curve the scale is drawn on.
// The range therefore matches the drawn line: a hidden single-sample peak is
// smoothed into its bucket and cannot stretch the axis on its own.
function lineSeries(values, width, height, padRatio, maxSegments) {
    const averages = lineBuckets(values, maxSegments);
    const plotWidth = Math.max(0, Number(width) || 0);
    const plotHeight = Math.max(0, Number(height) || 0);
    const pad = Number.isFinite(Number(padRatio)) ? Math.max(0, Number(padRatio)) : 0.1;
    let min = Infinity;
    let max = -Infinity;
    let hasValue = false;

    for (let i = 0; i < averages.length; i++) {
        const value = averages[i];

        if (!Number.isFinite(value)) {
            continue;
        }

        hasValue = true;
        min = Math.min(min, value);
        max = Math.max(max, value);
    }

    if (!hasValue) {
        return {
            segments: [],
            end: null,
            min: null,
            max: null
        };
    }

    let lower = min;
    let upper = max;

    if (!(upper > lower)) {
        const delta = Math.max(Math.abs(lower) * 0.1, 1);

        lower -= delta;
        upper += delta;
    } else {
        const span = upper - lower;

        lower -= span * pad;
        upper += span * pad;
    }

    const count = averages.length;
    const points = [];

    for (let i = 0; i < count; i++) {
        const value = averages[i];

        if (!Number.isFinite(value)) {
            points.push(null);
            continue;
        }

        points.push({
            x: count > 1 ? i * plotWidth / (count - 1) : 0,
            y: plotHeight - (value - lower) / (upper - lower) * plotHeight
        });
    }

    const segments = [];
    let end = null;

    for (let i = 0; i < points.length; i++) {
        if (points[i]) {
            end = points[i];
        }

        if (i === 0) {
            continue;
        }

        const from = points[i - 1];
        const to = points[i];

        if (!from || !to) {
            continue;
        }

        const dx = to.x - from.x;
        const dy = to.y - from.y;
        const length = Math.sqrt(dx * dx + dy * dy);

        if (length < 0.01) {
            continue;
        }

        segments.push({
            x: from.x,
            y: from.y,
            length: length,
            angle: Math.atan2(dy, dx) * 180 / Math.PI
        });
    }

    return {
        segments: segments,
        end: end,
        min: min,
        max: max
    };
}

// Downsampled line segments of a series, kept for the pure tests: the same
// bucket-averaged curve as lineSeries().segments.
function lineSegments(values, width, height, padRatio, maxSegments) {
    return lineSeries(values, width, height, padRatio, maxSegments).segments;
}
