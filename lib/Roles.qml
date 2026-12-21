pragma Singleton

import QtQuick
import Quickshell
import qs.Commons as Commons
import "." as Yassm

// One role per type of element. The bar widgets, the bar tooltips and the
// desktop widgets share the role names and the defaults, but each surface
// keeps its own token/opacity overrides, so tuning one never moves another.
//
// A role carries a theme token and an absolute opacity. No free colour: the
// token list is closed on purpose, so a theme change keeps everything coherent.
Singleton {
    id: root

    // Storage: one map per surface, role name -> { token, opacity }. Every
    // surface starts from the same defaults and then keeps its own overrides.
    property var overrides: ({})
    property var tooltipOverrides: ({})
    property var desktopOverrides: ({})

    readonly property var defaults: ({
        title: { token: "tooltip.text", opacity: 100 },
        titleValue: { token: "accent", opacity: 90 },
        heading: { token: "tooltip.text", opacity: 100 },
        rule: { token: "muted", opacity: 30 },
        label: { token: "muted", opacity: 100 },
        package: { token: "muted", opacity: 100 },
        header: { token: "muted", opacity: 100 },
        small: { token: "muted", opacity: 50 },
        critical: { token: "urgent", opacity: 100 },
        value: { token: "accent", opacity: 100 },
        unit: { token: "muted", opacity: 100 },
        braille: { token: "accent", opacity: 100 },
        axis: { token: "muted", opacity: 45 },
        legend: { token: "muted", opacity: 45 },
        coreValue: { token: "accent", opacity: 100 },
        coreBar: { token: "muted", opacity: 100 },
        icon: { token: "foreground", opacity: 100 },
        text: { token: "foreground", opacity: 100 },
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
    // `barInk` is the host bar's foreground, which the bar surface resolves
    // "foreground" to; the bubbles pass nothing and keep the theme colour.
    function swatchColor(token, surface, barInk) {
        const colour = root.tokenColor(token, surface, barInk);

        return Qt.rgba(colour.r, colour.g, colour.b, 1);
    }


    // The override map of one surface. An unknown surface reads the bar's
    // map, so the bar widget keeps working without naming itself everywhere.
    function overridesFor(surface) {
        switch (String(surface)) {
        case "tooltip":
            return root.tooltipOverrides;
        case "desktop":
            return root.desktopOverrides;
        default:
            return root.overrides;
        }
    }

    function role(name, surface) {
        const key = String(name);
        const stored = root.overridesFor(surface)[key];

        if (stored && typeof stored === "object") {
            // A stored "default" token follows the built-in token but keeps the
            // chosen opacity: the selector can offer a Default colour without
            // throwing away the slider.
            if (String(stored.token) === "default") {
                const fallback = root.defaults[key] || root.defaults.label;

                return {
                    token: fallback.token,
                    opacity: stored.opacity === undefined ? fallback.opacity : stored.opacity
                };
            }

            return stored;
        }

        return root.defaults[key] || root.defaults.label;
    }

    // True when this surface has no colour choice of its own for the role: no
    // stored override, or a stored literal "default". The bar reads this to
    // give a Default icon or value the wallpaper-adaptive ink.
    function isDefault(name, surface) {
        const stored = root.overridesFor(surface)[String(name)];

        return !(stored && typeof stored === "object") || String(stored.token) === "default";
    }

    // The closed token list. `accent` and the ANSI names are the only colours
    // a role may name; everything else is the theme's own surface colour.
    // On the bar surface, "foreground" is the bar's own ink (`barInk`): it is
    // the theme foreground on an opaque or glassy bar, and the black or white
    // the shell picks against the wallpaper on a clear one. The bubbles pass
    // no ink and keep the plain theme foreground.
    function tokenColor(token, surface, barInk) {
        switch (String(token)) {
        case "foreground":
            if (String(surface) === "bar" && barInk !== undefined && barInk !== null) {
                return barInk;
            }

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

    function opacity(name, surface) {
        return Math.max(0, Math.min(100, Number(root.role(name, surface).opacity))) / 100;
    }

    function color(name, surface, opacityMultiplier, barInk) {
        const base = root.tokenColor(root.role(name, surface).token, surface, barInk);
        const alpha = base.a * root.opacity(name, surface) * (opacityMultiplier === undefined ? 1 : Number(opacityMultiplier));

        // The token's own alpha is kept: a surface is often semi-transparent
        // in the theme, and the role must thin it, not replace its value.
        return Qt.rgba(base.r, base.g, base.b, alpha);
    }

    function setOverride(surface, name, token, opacityValue) {
        const next = Object.assign({}, root.overridesFor(surface));

        next[String(name)] = {
            token: String(token),
            opacity: Math.round(opacityValue)
        };

        switch (String(surface)) {
        case "tooltip":
            root.tooltipOverrides = next;
            break;
        case "desktop":
            root.desktopOverrides = next;
            break;
        default:
            root.overrides = next;
            break;
        }
    }

    function reset(surface, name) {
        const next = Object.assign({}, root.overridesFor(surface));

        delete next[String(name)];

        switch (String(surface)) {
        case "tooltip":
            root.tooltipOverrides = next;
            break;
        case "desktop":
            root.desktopOverrides = next;
            break;
        default:
            root.overrides = next;
            break;
        }
    }
}
