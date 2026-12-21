.pragma library

// Per-minute averages of the graph histories, as pure functions: the tooltip
// imports them, and tests/stats.test.mjs runs the same code under node.
//
// The rings store one sample per tick without timestamps, so a minute is a
// sliding slice from the end of the ring: each new sample shifts every slice
// by one, which makes these moving averages (rolling 60 s windows ending now),
// not fixed calendar minutes. Different series keep their own cadence (the
// fast tick for most, the GPU interval for gpuHistory).

function samplesPerMinute(intervalMs) {
    const interval = Math.max(250, Number(intervalMs) || 1000);

    return Math.max(1, Math.round(60000 / interval));
}

// Most recent minute first: index 0 averages the last `samplesPerMinute`
// samples, index 1 the minute before, and so on. A bucket with no samples is
// null, so a partly filled ring does not invent zeros. When `secondValues` is
// given, the two series are summed per sample (the two battery directions).
function sampleNumber(raw) {
    // Do not let Number(null) / Number("") turn a hole into a zero sample.
    if (raw === null || raw === undefined || raw === "") {
        return null;
    }

    const value = Number(raw);

    return Number.isFinite(value) ? value : null;
}

function minuteAverages(values, perMinute, minutes, secondValues) {
    const primary = Array.isArray(values) ? values : [];
    const second = Array.isArray(secondValues) ? secondValues : null;
    const step = Math.max(1, Math.round(Number(perMinute) || 1));
    const count = Math.max(1, Math.round(Number(minutes) || 1));
    const length = second !== null ? Math.max(primary.length, second.length) : primary.length;
    // When both rings have different lengths, align both on the newest
    // sample (right edge) like Graph.sumHistories does.
    const primaryOffset = length - primary.length;
    const secondOffset = second !== null ? length - second.length : 0;
    const result = [];

    for (let minute = 0; minute < count; minute++) {
        const end = length - minute * step;
        const start = Math.max(0, end - step);
        let sum = 0;
        let samples = 0;

        if (end > 0) {
            for (let i = start; i < end; i++) {
                const primaryIndex = i - primaryOffset;
                const first = primaryIndex >= 0 && primaryIndex < primary.length
                    ? sampleNumber(primary[primaryIndex])
                    : null;
                const pairedIndex = i - secondOffset;
                const paired = second !== null && pairedIndex >= 0 && pairedIndex < second.length
                    ? sampleNumber(second[pairedIndex])
                    : null;
                const hasFirst = first !== null;
                const hasPaired = paired !== null;

                if (!hasFirst && !hasPaired) {
                    continue;
                }

                sum += (hasFirst ? first : 0) + (hasPaired ? paired : 0);
                samples += 1;
            }
        }

        result.push(samples > 0 ? sum / samples : null);
    }

    return result;
}
