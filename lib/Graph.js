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

    if (count < 2) {
        return 0;
    }

    const recentCount = Math.min(count, minute);
    const olderCount = Math.min(count - recentCount, minute);

    if (olderCount < 2) {
        return 0;
    }

    const recentStart = count - recentCount;
    const olderStart = recentStart - olderCount;
    let older = 0;
    let recent = 0;

    for (let i = olderStart; i < recentStart; i++) {
        older += Number(list[i]) || 0;
    }

    for (let i = recentStart; i < count; i++) {
        recent += Number(list[i]) || 0;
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

// Line-only braille sparkline: each glyph column holds two dot columns and
// each text row four levels. Unlike brailleGraph, which fills under the
// curve, only the stroke is drawn, joining consecutive dot columns so steep
// moves stay continuous. The values keep their array order (oldest on the
// left); null/undefined gaps leave the line open. Auto-scales to the finite
// span with a small padding, since each STATS metric has its own unit.
function lineSparkline(values, widthChars, rows, options) {
    const list = Array.isArray(values) ? values : [];
    const glyphs = Math.max(4, Math.min(120, Math.round(Number(widthChars) || 30)));
    const textRows = Math.max(1, Math.min(10, Math.round(Number(rows) || 1)));
    const columns = glyphs * 2;
    const levels = textRows * 4;
    const opts = options || {};
    const padRatio = Number.isFinite(Number(opts.pad)) ? Math.max(0, Number(opts.pad)) : 0.1;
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

        lower -= span * padRatio;
        upper += span * padRatio;
    }

    const sampled = new Array(columns).fill(null);
    const lastIndex = list.length - 1;

    for (let c = 0; c < columns; c++) {
        const pos = columns > 1 ? c * lastIndex / (columns - 1) : 0;
        const first = Math.floor(pos);
        const second = Math.min(lastIndex, first + 1);
        const t = pos - first;
        const left = valueAt(first);
        const right = valueAt(second);

        if (Number.isFinite(left) && Number.isFinite(right)) {
            sampled[c] = left + (right - left) * t;
        } else if (t === 0 && Number.isFinite(left)) {
            sampled[c] = left;
        }
    }

    const masks = [];

    for (let row = 0; row < textRows; row++) {
        masks.push(new Array(glyphs).fill(0));
    }

    const leftDots = [0x01, 0x02, 0x04, 0x40];
    const rightDots = [0x08, 0x10, 0x20, 0x80];
    const setLevel = function (column, level) {
        const clamped = Math.max(0, Math.min(levels - 1, Math.round(level)));
        const row = textRows - 1 - Math.floor(clamped / 4);
        const dot = 3 - (clamped % 4);
        const glyph = column >> 1;
        const bits = (column & 1) === 0 ? leftDots : rightDots;

        masks[row][glyph] |= bits[dot];
    };
    const levelOf = function (value) {
        return (value - lower) / (upper - lower) * (levels - 1);
    };
    let previous = null;

    for (let c = 0; c < columns; c++) {
        const value = sampled[c];

        if (value === null) {
            previous = null;
            continue;
        }

        const level = levelOf(value);

        if (previous !== null) {
            const from = Math.min(previous, level);
            const to = Math.max(previous, level);

            for (let step = Math.round(from); step <= Math.round(to); step++) {
                setLevel(c, step);
            }
        } else {
            setLevel(c, level);
        }

        previous = level;
    }

    const out = [];

    for (let row = 0; row < textRows; row++) {
        let line = "";

        for (let glyph = 0; glyph < glyphs; glyph++) {
            const mask = masks[row][glyph];

            line += mask === 0 ? " " : String.fromCharCode(0x2800 + mask);
        }

        out.push(line);
    }

    return out;
}
