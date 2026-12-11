.pragma library

// Geometry of the desktop widget, as pure functions: the window imports
// them, and tests/desktop-geometry.test.mjs runs the same code under node.
//
// Everything is in Hyprland's logical pixels. A monitor's own width and
// height from the IPC are physical, so callers pass the Quickshell screen
// size instead.

// screen: { x, y, width, height } in logical, global coordinates.
// reserved: [left, top, right, bottom] the bar (and any other surface) takes.
function rect(screen, reserved, corner, inset, width, height) {
    const area = screen || {};
    const edges = reserved || [];
    const left = Number(edges[0] || 0);
    const top = Number(edges[1] || 0);
    const right = Number(edges[2] || 0);
    const bottom = Number(edges[3] || 0);
    const margin = Number(inset || 0);
    const w = Math.max(0, Number(width) || 0);
    const h = Math.max(0, Number(height) || 0);
    const availX = Number(area.x || 0) + left;
    const availY = Number(area.y || 0) + top;
    const availW = Math.max(0, Number(area.width || 0) - left - right);
    const availH = Math.max(0, Number(area.height || 0) - top - bottom);
    const cornerName = String(corner || "");
    const centered = cornerName.indexOf("center") >= 0;
    const middle = cornerName.indexOf("middle") >= 0;
    const anchoredLeft = cornerName.indexOf("left") >= 0;
    const anchoredTop = cornerName.indexOf("top") === 0;

    return {
        x: centered
            ? Math.round(availX + (availW - w) / 2)
            : (anchoredLeft ? availX + margin : availX + availW - margin - w),
        y: middle
            ? Math.round(availY + (availH - h) / 2)
            : (anchoredTop ? availY + margin : availY + availH - margin - h),
        width: w,
        height: h
    };
}

// Natural size of a stack of bubbles, before its shared scale is applied.
// direction is "vertical" (a column) or "horizontal" (a row); widths and
// heights are the bubbles' sizes in display order. A column sums the heights,
// a row sums the widths, and both add the gaps between the bubbles.
function stackExtent(direction, widths, heights, gap) {
    const columns = widths || [];
    const rows = heights || [];
    const count = Math.max(columns.length, rows.length);
    const spacing = Math.max(0, Number(gap) || 0);
    const gaps = count > 1 ? spacing * (count - 1) : 0;
    let widest = 0;
    let tallest = 0;
    let totalWidth = 0;
    let totalHeight = 0;

    for (let i = 0; i < count; i++) {
        const w = Math.max(0, Number(columns[i]) || 0);
        const h = Math.max(0, Number(rows[i]) || 0);

        widest = Math.max(widest, w);
        tallest = Math.max(tallest, h);
        totalWidth += w;
        totalHeight += h;
    }

    if (String(direction || "").indexOf("horizontal") === 0) {
        return { width: totalWidth + gaps, height: tallest };
    }

    return { width: widest, height: totalHeight + gaps };
}

// One scale for a whole stack: it shrinks only when the natural size does not
// fit the usable area, never grows past its designed size.
function fitScale(availableWidth, availableHeight, width, height) {
    const aw = Math.max(1, Number(availableWidth) || 0);
    const ah = Math.max(1, Number(availableHeight) || 0);
    const w = Math.max(1, Number(width) || 0);
    const h = Math.max(1, Number(height) || 0);

    return Math.min(1, aw / w, ah / h);
}

// Whether the window rectangle at (x, y, width, height) fully contains the
// widget rectangle. A partial overlap leaves the widget visible.
function covers(widget, x, y, width, height) {
    const r = widget || {};
    const wx = Number(r.x || 0);
    const wy = Number(r.y || 0);
    const ww = Number(r.width || 0);
    const wh = Number(r.height || 0);
    const cx = Number(x || 0);
    const cy = Number(y || 0);
    const cw = Number(width || 0);
    const ch = Number(height || 0);

    return cx <= wx && cy <= wy && cx + cw >= wx + ww && cy + ch >= wy + wh;
}

// Whether a stack belongs on the active workspace slot. The filter is "all",
// one slot string (the old setting), or a list of slots; an empty or invalid
// filter falls back to all. The slot is the bar's ten-per-monitor number, not
// Hyprland's raw workspace id.
function workspaceVisible(filter, slot) {
    if (filter === undefined || filter === null || filter === "") {
        return true;
    }

    const wanted = String(slot);
    const normalised = function (value) {
        return String(value === undefined || value === null ? "" : value).trim();
    };
    const valid = /^([1-9]|10)$/;

    if (typeof filter === "string") {
        const value = normalised(filter);

        // A corrupt or unknown value falls back to every workspace rather
        // than making the stacks vanish.
        return value === "all" || !valid.test(value) || value === wanted;
    }

    if (typeof filter.length !== "number") {
        return true;
    }

    let chosen = false;

    for (let i = 0; i < filter.length; i++) {
        const value = normalised(filter[i]);

        if (value === "all") {
            return true;
        }

        if (valid.test(value)) {
            chosen = true;

            if (value === wanted) {
                return true;
            }
        }
    }

    return !chosen;
}

