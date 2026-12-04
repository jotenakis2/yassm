.pragma library

// Geometry and trends of the braille graphs, as pure functions: the tooltip
// imports them, and tests/graph.test.mjs runs the same code under node.
//
// The colour markers are not needed here: the caller wraps the result.

// Direction of the last third of the window against the third before it:
// 1 rising, -1 falling, 0 steady. Rates are compared relatively, so a quiet
// disk and a busy one use the same threshold.
function historyTrend(values) {
    const list = values || [];
    const count = list.length;

    if (count < 6) {
        return 0;
    }

    const third = Math.max(1, Math.floor(count / 3));
    let older = 0;
    let recent = 0;

    for (let i = count - 2 * third; i < count - third; i++) {
        older += Number(list[i]) || 0;
    }

    for (let i = count - third; i < count; i++) {
        recent += Number(list[i]) || 0;
    }

    const before = older / third;
    const after = recent / third;
    const reference = Math.max(0.5, Math.abs(before), Math.abs(after));

    if (Math.abs(after - before) < 0.08 * reference) {
        return 0;
    }

    return after > before ? 1 : -1;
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
