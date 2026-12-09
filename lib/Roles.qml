pragma Singleton

import QtQuick
import Quickshell
import qs.Commons as Commons
import "." as Yassm

// One role per type of element, and one definition for the whole plugin: the
// bar, the tooltip bar and the desktop bar read the same table, so an element
// of a given type looks the same wherever it appears (decision D1/D12 of
// `yassm-appearance.md`).
//
// A role carries a theme token and an absolute opacity. No free colour: the
// token list is closed on purpose, so a theme change keeps everything coherent.
Singleton {
    id: root

    // Storage: role name -> { token, opacity }. Phase 1 ships the defaults of
    // the uniformised look; the settings panel writes here in phase 2.
    property var overrides: ({})

    readonly property var defaults: ({
        title: { token: "tooltip.text", opacity: 100 },
        titleValue: { token: "accent", opacity: 90 },
        heading: { token: "tooltip.text", opacity: 100 },
        rule: { token: "muted", opacity: 30 },
        label: { token: "muted", opacity: 100 },
        header: { token: "muted", opacity: 100 },
        small: { token: "muted", opacity: 50 },
        critical: { token: "urgent", opacity: 100 },
        value: { token: "accent", opacity: 100 },
        unit: { token: "muted", opacity: 100 },
        axisX: { token: "muted", opacity: 45 },
        axisY: { token: "muted", opacity: 45 },
        maxItem: { token: "muted", opacity: 45 },
        plot: { token: "muted", opacity: 100 },
        coreValue: { token: "accent", opacity: 100 },
        coreBar: { token: "muted", opacity: 100 },
        icon: { token: "foreground", opacity: 100 },
        box: { token: "foreground", opacity: 3 },
        surface: { token: "tooltip.background", opacity: 100 },
        border: { token: "tooltip.border", opacity: 100 }
    })

    readonly property var names: Object.keys(root.defaults)

    // The closed token list, in the panel's display order: text tokens first,
    // then the surfaces, then the ANSI palette.
    readonly property var tokens: [
        "foreground",
        "muted",
        "accent",
        "urgent",
        "warning",
        "bar.text",
        "tooltip.text",
        "popups.text",
        "tooltip.background",
        "tooltip.border",
        "popups.background",
        "green",
        "orange",
        "red",
        "blue"
    ]

    // A swatch shows the token itself, at full strength: the role's opacity is
    // the slider's business, and a 10 % swatch would hide its own colour.
    function swatchColor(token) {
        const colour = root.tokenColor(token);

        return Qt.rgba(colour.r, colour.g, colour.b, 1);
    }


    function role(name) {
        const key = String(name);
        const stored = root.overrides[key];

        if (stored && typeof stored === "object") {
            return stored;
        }

        return root.defaults[key] || root.defaults.label;
    }

    // The closed token list. `accent` and the ANSI names are the only colours
    // a role may name; everything else is the theme's own surface colour.
    function tokenColor(token) {
        switch (String(token)) {
        case "foreground":
            return Commons.Color.foreground;
        case "muted":
            return Commons.Color.muted;
        case "accent":
            return Commons.Color.accent;
        case "urgent":
            return Commons.Color.urgent;
        case "warning":
            return Commons.Color.warning;
        case "bar.text":
            return Commons.Color.bar.text;
        case "tooltip.text":
            return Commons.Color.tooltip.text;
        case "tooltip.background":
            return Commons.Color.tooltip.background;
        case "tooltip.border":
            return Commons.Color.tooltip.border;
        case "popups.text":
            return Commons.Color.popups.text;
        case "popups.background":
            return Commons.Color.popups.background;
        case "green":
            return Yassm.ThemePalette.green;
        case "orange":
            return Yassm.ThemePalette.orange;
        case "red":
            return Yassm.ThemePalette.red;
        case "blue":
            return Yassm.ThemePalette.blue;
        default:
            return Commons.Color.muted;
        }
    }

    function opacity(name) {
        return Math.max(0, Math.min(100, Number(root.role(name).opacity))) / 100;
    }

    function color(name, opacityMultiplier) {
        const base = root.tokenColor(root.role(name).token);
        const alpha = base.a * root.opacity(name) * (opacityMultiplier === undefined ? 1 : Number(opacityMultiplier));

        // The token's own alpha is kept: a surface is often semi-transparent
        // in the theme, and the role must thin it, not replace its value.
        return Qt.rgba(base.r, base.g, base.b, alpha);
    }

    function setOverride(name, token, opacityValue) {
        const next = Object.assign({}, root.overrides);

        next[String(name)] = {
            token: String(token),
            opacity: Math.round(opacityValue)
        };
        root.overrides = next;
    }

    function reset(name) {
        const next = Object.assign({}, root.overrides);

        delete next[String(name)];
        root.overrides = next;
    }
}
