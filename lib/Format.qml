pragma Singleton

import QtQuick

// Pure formatting helpers shared by the bar widget and its tooltip builders:
// sizes, rates, durations and a few string utilities. Nothing here reads the
// widget state, so it can be unit-checked on its own.
QtObject {

    // Wi-Fi band, not the exact channel frequency: 2447 MHz is the 2 GHz
    // band, 5180 the 5 GHz one, 5955 the 6 GHz one.
    function formatBand(mhz) {
        const value = Number(mhz);

        if (!Number.isFinite(value) || value <= 0) {
            return "";
        }

        if (value < 3000) {
            return "2 GHz";
        }

        if (value < 5925) {
            return "5 GHz";
        }

        if (value <= 7125) {
            return "6 GHz";
        }

        return Math.round(value / 1000) + " GHz";
    }

    function formatLoad(value) {
        const number = Number(value);
        return (Number.isFinite(number) ? number : 0).toFixed(1).padStart(6, " ");
    }

    // The rounding step follows the displayed unit: at or above ten, MiB and
    // KiB drop to tens (512 MiB → 510) while GiB and TiB stay whole (15.02 GiB
    // → 15). Below ten, one decimal is kept (9.35 GiB → 9.3), which is the only
    // way to stay readable without rounding the value away.
    function roundSize(value, unit) {
        const number = Number(value);

        if (!Number.isFinite(number) || number <= 0) {
            return 0;
        }

        if (number < 10) {
            return Math.round(number * 10) / 10;
        }

        if (unit === "GiB" || unit === "TiB") {
            return Math.round(number);
        }

        return Math.round(number / 10) * 10;
    }

    // RAM and swap: whole GiB, not tens. At this scale the nearest ten is too
    // coarse (15.02 GiB must not read 20 GiB); the integer keeps the reading.
    function formatKibAsGib(kilobytes) {
        const raw = Number(kilobytes) / 1048576;
        const value = Number.isFinite(raw) && raw > 0 ? raw : 0;

        return roundSize(value, "GiB") + " GiB";
    }

    // Cumulative network totals: the nearest ten, no decimals. Below ten in
    // the chosen unit the integer is kept (rounding 1.2 GiB to ten would read
    // zero); the unit still switches at 1024 of the smaller one.
    function formatKibAsSize(kilobytes) {
        const value = Number(kilobytes);

        if (!Number.isFinite(value) || value <= 0) {
            return "0 KiB";
        }

        let amount = value;
        let unit = "KiB";

        if (value >= 1073741824) {
            amount = value / 1073741824;
            unit = "TiB";
        } else if (value >= 1048576) {
            amount = value / 1048576;
            unit = "GiB";
        } else if (value >= 1024) {
            amount = value / 1024;
            unit = "MiB";
        }

        return roundSize(amount, unit) + " " + unit;
    }

    function formatKib(kilobytes) {
        return formatKibAsSize(kilobytes);
    }

    // Kept for callers that used to ask for decimals: the size rule above now
    // owns the rounding, so the parameter is ignored.
    function formatBytesAsGib(bytes, decimals) {
        return roundSize(Number(bytes) / 1073741824, "GiB") + " GiB";
    }

    function formatRate(kib) {
        const value = Number(kib);

        if (!Number.isFinite(value) || value <= 0) {
            return "  0K";
        }

        // Thresholds use the rounded width so the value never spills over to
        // "1000K" or "1000M" and widens the bar for a single tick. The switch
        // to an integer happens as soon as the one-decimal form would reach
        // 10.0, otherwise "10.0M" is one character wider than "9.9M".
        if (value >= 999.5 * 1024) {
            const gib = value / 1048576;
            return (gib >= 9.95 ? String(Math.round(gib)) : gib.toFixed(1)).padStart(3, " ") + "G";
        }

        if (value >= 999.5) {
            const mib = value / 1024;
            return (mib >= 9.95 ? String(Math.round(mib)) : mib.toFixed(1)).padStart(3, " ") + "M";
        }

        return String(Math.round(value)).padStart(3, " ") + "K";
    }

    function formatRateLong(kib) {
        const value = Number(kib);

        if (!Number.isFinite(value) || value <= 0) {
            return "0 KiB/s";
        }

        if (value >= 1048576) {
            return (value / 1048576).toFixed(1) + " GiB/s";
        }

        if (value >= 1024) {
            return (value / 1024).toFixed(1) + " MiB/s";
        }

        return Math.round(value) + " KiB/s";
    }

    function formatRateField(kib) {
        const text = formatRateLong(kib);
        const space = text.indexOf(" ");

        return (text.slice(0, space).padStart(6, " ") + " " + text.slice(space + 1)).padEnd(12, " ");
    }

    function formatSessionField(kib) {
        const text = formatKibAsSize(kib);
        const space = text.indexOf(" ");

        return text.slice(0, space).padStart(7, " ") + " " + text.slice(space + 1).padEnd(3, " ");
    }

    // A cum cell, right-aligned: the "(cum …)" text ends on the right edge of
    // its fixed field, so the closing parenthesis lines up across rows. The
    // rounded sizes top out at 8 characters ("1000 MiB"), so the text tops out
    // at the label's length plus 11: the field is exactly that wide, with no
    // spare cell to widen the I/O line.
    function formatSessionCell(kib, label) {
        const name = String(label);

        return ("(" + name + " " + formatKibAsSize(kib) + ")").padStart(name.length + 11, " ");
    }

    // The desktop pair has no room for the parentheses: the label alone keeps
    // the line readable and saves two cells per cell.
    function formatSessionCompact(kib, label) {
        const name = String(label);

        return (name + " " + formatKibAsSize(kib)).padStart(name.length + 9, " ");
    }

    function countryFlag(code) {
        const value = String(code || "").toUpperCase();

        if (!/^[A-Z]{2}$/.test(value)) {
            return "";
        }

        return String.fromCodePoint(0x1F1E6 + value.charCodeAt(0) - 65, 0x1F1E6 + value.charCodeAt(1) - 65);
    }

    function cleanSensorName(name) {
        const original = String(name || "").trim();
        const stripped = original.replace(/[\s_\-.]+(temperatures?|temps?)$/i, "").replace(/^(temperatures?|temps?)[\s_\-.]+/i, "").trim();

        return stripped === "" || /^[0-9]+$/.test(stripped) ? original : stripped;
    }

    function snapSwapKb(kilobytes) {
        const value = Number(kilobytes);

        return Number.isFinite(value) && value >= 1024 ? value : 0;
    }

    // Usage percentages are shown to the nearest ten: the disk fills slowly,
    // and a two-digit tenth would only add noise (and width) for no decision.
    function roundToTen(value) {
        const number = Number(value);

        if (!Number.isFinite(number)) {
            return 0;
        }

        return Math.max(0, Math.min(100, Math.round(number / 10) * 10));
    }

    function formatDuration(seconds) {
        const raw = Number(seconds);
        const totalMinutes = Number.isFinite(raw) ? Math.max(0, Math.round(raw / 60)) : 0;
        const hours = Math.floor(totalMinutes / 60);
        const minutes = totalMinutes % 60;

        if (hours > 0) {
            return hours + "h " + String(minutes).padStart(2, "0") + "m";
        }

        return minutes + "m";
    }

    function formatUptime(seconds) {
        const totalMinutes = Math.floor(Math.max(0, Number(seconds) || 0) / 60);
        const hours = Math.floor(totalMinutes / 60);
        const minutes = totalMinutes % 60;

        return hours > 0 ? hours + "h" + String(minutes).padStart(2, "0") : minutes + "m";
    }

    function formatUptimeLong(seconds) {
        const totalMinutes = Math.floor(Math.max(0, Number(seconds) || 0) / 60);
        const hours = Math.floor(totalMinutes / 60);
        const minutes = totalMinutes % 60;

        return hours > 0 ? hours + "h " + String(minutes).padStart(2, "0") + "m" : minutes + "m";
    }

    // Right-align a reading in its cell so a digit appearing never shifts the
    // glyphs around it. Three cells suit the percentages; a count that can
    // reach four digits asks for its own width.
    function pad(value, width) {
        const cells = Math.max(3, Number(width) || 3);

        if (value === null || value === undefined) {
            return " --".padStart(cells, " ");
        }

        return String(value).padStart(cells, " ");
    }

    // Click targets that execute a shell command: "cmd:" keeps the terminal
    // open for the output, "cmd2:" closes it when the command exits. Both run
    // code, so a settings import must treat them the same and ask before it
    // stores either one.
    function isCommandTarget(target) {
        const text = String(target || "");

        return text.startsWith("cmd:") || text.startsWith("cmd2:");
    }

    function commandPrefix(target) {
        const text = String(target || "");

        if (text.startsWith("cmd2:")) {
            return "cmd2:";
        }

        return text.startsWith("cmd:") ? "cmd:" : "";
    }
}
