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
    const anchoredLeft = cornerName.indexOf("left") >= 0;
    const anchoredTop = cornerName.indexOf("top") === 0;

    return {
        x: anchoredLeft ? availX + margin : availX + availW - margin - w,
        y: anchoredTop ? availY + margin : availY + availH - margin - h,
        width: w,
        height: h
    };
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
