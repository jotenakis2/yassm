// Tests for lib/Sanitize.js, run by check.sh with node (no dependency).
//
// The library is a QML JavaScript file (.pragma library), which node cannot
// import as a module: its source is evaluated in a VM context.

import { readFileSync } from "node:fs";
import vm from "node:vm";

const source = readFileSync(new URL("../lib/Sanitize.js", import.meta.url), "utf8")
    .replace(/^\.pragma library\s*/, "");

const context = vm.createContext({});

vm.runInContext(`${source}\nthis.api = { clean };`, context);

const { clean } = context.api;
let failures = 0;

function check(label, actual, expected) {
    const ok = actual === expected;

    if (!ok) {
        failures += 1;
    }

    console.log(`  ${ok ? "ok  " : "FAIL"} ${label}${ok ? "" : ` (got ${JSON.stringify(actual)}, want ${JSON.stringify(expected)})`}`);
}

console.log("every control, format, separator and marker character becomes one space");
{
    // Walk the whole Unicode range: the sanitizer must catch every Cc, Cf, Zl
    // and Zp code point, the tooltip markers E000-E00F and the variation
    // selectors FE00-FE0F, and nothing else.
    let missed = 0;
    let overReach = 0;

    for (let point = 0; point <= 0x10FFFF; point++) {
        if (point >= 0xD800 && point <= 0xDFFF) {
            continue;
        }

        const character = String.fromCodePoint(point);
        const expected = /[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u.test(character)
            || (point >= 0xE000 && point <= 0xE00F)
            || (point >= 0xFE00 && point <= 0xFE0F);
        const actual = clean(character) !== character;

        if (expected && !actual) {
            missed += 1;
            console.log(`    missed U+${point.toString(16).toUpperCase()}`);
        } else if (!expected && actual) {
            overReach += 1;
            console.log(`    removed U+${point.toString(16).toUpperCase()}`);
        }
    }

    check("no control or format character survives", missed, 0);
    check("no visible character is touched", overReach, 0);
}

console.log("visible text is kept");
{
    check("plain text", clean("Firefox Web Content"), "Firefox Web Content");
    check("combining accent stays", clean("e\u0301"), "e\u0301");
    check("emoji pair stays", clean("\uD83D\uDE00"), "\uD83D\uDE00");
    check("wide character past the BMP stays", clean("\u{1F600}"), "\u{1F600}");
    check("zero width joiner in an emoji sequence is dropped, the parts stay",
        clean("a\u200Db"), "a b");
    check("tab and newline inside a name", clean("foo\tbar\nbaz"), "foo bar baz");
    check("c1 control", clean("a\u0085b"), "a b");
    check("line and paragraph separators", clean("a\u2028b\u2029c"), "a b c");
    check("bidi override", clean("a\u202Eb"), "a b");
    check("arabic letter mark", clean("a\u061Cb"), "a b");
    check("zero width space, LRM, RLM", clean("a\u200Bb\u200Ec\u200Fd"), "a b c d");
    check("word joiner and invisible times", clean("a\u2060b\u2062c"), "a b c");
    check("soft hyphen", clean("a\u00ADb"), "a b");
    check("byte order mark", clean("\uFEFFab"), " ab");
    check("bidi isolates", clean("x\uFFF9x\uFFFAy\uFFFB"), "x x y ");
    check("tag characters", clean("a\u{E0020}b\u{E0061}c"), "a b c");
    check("variation selector", clean("foo\uFE0F"), "foo ");
    check("tooltip protocol markers E000-E00F", clean("\uE000x\uE00B\uE00F"), " x  ");
    check("the rest of the private use area is kept (icon glyphs)", clean("\uF000\u{F0000}"), "\uF000\u{F0000}");
}

console.log("lone surrogates");
{
    check("lone high surrogate", clean("a\uD800b"), "a b");
    check("lone low surrogate", clean("a\uDC00b"), "a b");
    check("a valid pair next to a lone one", clean("a\uDC00\uD800\uD800\uDC00b"), "a  \uD800\uDC00b");
    check("two lone surrogates give two spaces", clean("\uDC00\uD800"), "  ");
}

console.log("input types");
{
    check("undefined", clean(undefined), "");
    check("null", clean(null), "");
    check("number", clean(12), "12");
    check("empty", clean(""), "");
}

if (failures > 0) {
    console.log(`sanitize: ${failures} check(s) failed`);
    process.exit(1);
}
