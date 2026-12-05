pragma Singleton

import QtQuick

// Size coordination for the desktop stacks of a screen.
//
// A stack reports the natural size of the whole stack (before scaling) and the
// usable area of its screen. Every stack then reads back the smallest scale
// that fits all of them: all stacks of a column keep one width, all stacks of
// a row keep one height, and the text keeps one size. Values are grouped by
// screen, so one monitor's tall stack cannot shrink another monitor's widgets.
//
// The scale is derived from reported natural sizes, never from another
// reported scale: writing a scale from inside a scale binding made a cycle.
//
// Every entry remembers the token of the stack that wrote it. A stack that is
// destroyed therefore only forgets its own entry: when a setting change
// recreates the stacks, the old instance is destroyed after the new one has
// already reported, and a blind delete would drop the fresh value.
QtObject {
    id: layout

    // screen name -> { corner: { value, token } }
    property var widths: ({})
    property var heights: ({})

    // screen name -> { corner: { width, height, availableWidth, availableHeight, token } }
    property var sizes: ({})

    function groupKey(screen) {
        return String(screen || "");
    }

    function entryValue(entry) {
        if (entry && typeof entry === "object" && "value" in entry) {
            return Number(entry.value) || 0;
        }

        return Number(entry) || 0;
    }

    function withValue(map, screen, corner, value, token) {
        const group = map[layout.groupKey(screen)] || ({});
        const current = group[String(corner)];

        if (current && layout.entryValue(current) === value && String(current.token) === String(token)) {
            return map;
        }

        const nextGroup = Object.assign({}, group);

        nextGroup[String(corner)] = {
            value: value,
            token: String(token)
        };

        const next = Object.assign({}, map);

        next[layout.groupKey(screen)] = nextGroup;

        return next;
    }

    function withoutValue(map, screen, corner, token) {
        const group = map[layout.groupKey(screen)];
        const current = group ? group[String(corner)] : null;

        // Only the stack that wrote the entry may remove it.
        if (!current || String(current.token) !== String(token)) {
            return map;
        }

        const nextGroup = Object.assign({}, group);

        delete nextGroup[String(corner)];

        const next = Object.assign({}, map);

        if (Object.keys(nextGroup).length > 0) {
            next[layout.groupKey(screen)] = nextGroup;
        } else {
            delete next[layout.groupKey(screen)];
        }

        return next;
    }

    function noteWidth(screen, corner, width, token) {
        const value = Math.round(Number(width) || 0);

        if (value > 0) {
            layout.widths = layout.withValue(layout.widths, screen, corner, value, token);
        }
    }

    function forgetWidth(screen, corner, token) {
        layout.widths = layout.withoutValue(layout.widths, screen, corner, token);
    }

    function noteHeight(screen, corner, height, token) {
        const value = Math.round(Number(height) || 0);

        if (value > 0) {
            layout.heights = layout.withValue(layout.heights, screen, corner, value, token);
        }
    }

    function forgetHeight(screen, corner, token) {
        layout.heights = layout.withoutValue(layout.heights, screen, corner, token);
    }

    function sameSize(current, width, height, availableWidth, availableHeight, token) {
        return current !== undefined
            && current !== null
            && Number(current.width) === width
            && Number(current.height) === height
            && Number(current.availableWidth) === availableWidth
            && Number(current.availableHeight) === availableHeight
            && String(current.token) === String(token);
    }

    function noteSize(screen, corner, width, height, availableWidth, availableHeight, token) {
        const group = layout.sizes[layout.groupKey(screen)] || ({});
        const current = group[String(corner)];
        const w = Math.max(0, Math.round(Number(width) || 0));
        const h = Math.max(0, Math.round(Number(height) || 0));
        const aw = Math.max(1, Math.round(Number(availableWidth) || 0));
        const ah = Math.max(1, Math.round(Number(availableHeight) || 0));

        if (!(w > 0) || !(h > 0) || layout.sameSize(current, w, h, aw, ah, token)) {
            return;
        }

        const nextGroup = Object.assign({}, group);

        nextGroup[String(corner)] = {
            width: w,
            height: h,
            availableWidth: aw,
            availableHeight: ah,
            token: String(token)
        };

        const next = Object.assign({}, layout.sizes);

        next[layout.groupKey(screen)] = nextGroup;
        layout.sizes = next;
    }

    function forgetSize(screen, corner, token) {
        const group = layout.sizes[layout.groupKey(screen)];
        const current = group ? group[String(corner)] : null;

        if (!current || String(current.token) !== String(token)) {
            return;
        }

        const nextGroup = Object.assign({}, group);

        delete nextGroup[String(corner)];

        const next = Object.assign({}, layout.sizes);

        if (Object.keys(nextGroup).length > 0) {
            next[layout.groupKey(screen)] = nextGroup;
        } else {
            delete next[layout.groupKey(screen)];
        }

        layout.sizes = next;
    }
}
