.pragma library

// Geometry and trends of the braille graphs, as pure functions: the tooltip
// imports them, and tests/graph.test.mjs runs the same code under node.
//
// The colour markers are not needed here: the caller wraps the result.

// Direction of the last minute against the minute before: 1 rising, -1
// falling, 0 steady. Rates are compared relatively, so a quiet disk and a busy
// one use the same threshold. With less than two minutes of history, the
// available slice is used (and the arrow stays steady before the first minute
// has a predecessor).
function historyTrend(values, minuteSamples) {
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

    const reference = Math.max(0.5, Math.abs(older), Math.abs(recent));

    if (Math.abs(recent - older) < 0.08 * reference) {
        return 0;
    }

    return recent > older ? 1 : -1;
}

function trendArrow(trend) {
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

// Time ruler under a graph: one tick per minute across the window, from -5m to
// 0m, both cases, in both cases. The width is the graph's character width, so
// the line never widens the tooltip.
function graphRuler(widthChars) {
    const width = Math.max(8, Math.round(Number(widthChars) || 30));
    const chars = new Array(width).fill(" ");
    const left = "-5m";
    const right = "0m";

    if (width >= 16) {
        for (let i = 0; i < left.length; i++) {
            chars[i] = left[i];
        }

        for (let i = 0; i < right.length; i++) {
            chars[width - right.length + i] = right[i];
        }
    }

    for (let minute = 1; minute <= 4; minute++) {
        const column = Math.round(minute * width / 5);

        if (chars[column] === " ") {
            chars[column] = "╵";
        }
    }

    return chars.join("");
}
