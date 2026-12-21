.pragma library

// The one sanitizer for every external string before it reaches a tooltip
// line, a label or a setting: process names, mounts, sensors, SSIDs, packages,
// systemd units. Each offending character becomes one space, so a name keeps
// its column width and no line or column can be shifted. (An astral format
// character or tag, which is a UTF-16 surrogate pair in a JavaScript string,
// becomes one space: it counts as one cell before and after, so the rendered
// width is unchanged even though String.length drops by one.)
//
// What goes, by Unicode category:
//   Cc   controls (C0, DEL, C1)
//   Cf   format characters: soft hyphen, bidi controls and isolates, zero-width
//        and direction marks, word joiners, the tag characters
//   Zl   line separator (U+2028)
//   Zp   paragraph separator (U+2029)
//   Cs   lone surrogates (a valid pair is kept)
// plus the private-use markers E000-E00F that the tooltip protocol reserves
// for its own layout (PID, action key, mount points, legend, graph rows).
//
// The variation selectors FE00-FE0F are dropped too: invisible in every font
// used here, they only make two names look alike.

const formatCharacters = new RegExp(
    "["
    + "\\u{0600}-\\u{0605}\\u{00AD}\\u{061C}\\u{06DD}\\u{070F}\\u{0890}\\u{0891}\\u{08E2}\\u{180E}"
    + "\\u{200B}-\\u{200F}"
    + "\\u{202A}-\\u{202E}"
    + "\\u{2060}-\\u{2064}\\u{2066}-\\u{206F}"
    + "\\u{FEFF}"
    + "\\u{FFF9}-\\u{FFFB}"
    + "\\u{110BD}\\u{110CD}"
    + "\\u{13430}-\\u{1343F}"
    + "\\u{1BCA0}-\\u{1BCA3}"
    + "\\u{1D173}-\\u{1D17A}"
    + "\\u{E0001}"
    + "\\u{E0020}-\\u{E007F}"
    + "]",
    "gu",
);

// Everything but the format characters.
const otherCharacters = /[\u0000-\u001F\u007F-\u009F\u2028\u2029\uE000-\uE00F\uFE00-\uFE0F]/g;

const surrogateRuns = /[\uD800-\uDFFF]+/g;

function replaceLoneSurrogates(text) {
    return text.replace(surrogateRuns, function (run) {
        let kept = "";

        for (let i = 0; i < run.length; i++) {
            const code = run.charCodeAt(i);
            const next = i + 1 < run.length ? run.charCodeAt(i + 1) : 0;

            if (code >= 0xD800 && code <= 0xDBFF && next >= 0xDC00 && next <= 0xDFFF) {
                kept += run.charAt(i) + run.charAt(i + 1);
                i += 1;
            } else {
                kept += " ";
            }
        }

        return kept;
    });
}

function clean(value) {
    const text = replaceLoneSurrogates(String(value === undefined || value === null ? "" : value));

    return text.replace(formatCharacters, " ").replace(otherCharacters, " ");
}
