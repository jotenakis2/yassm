pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons as Commons

// Green / orange / red from the active Omarchy theme palette. Color only
// exposes foreground/background/accent/urgent, so the ANSI palette is read
// from the same colors.toml file and kept in sync with theme changes.
Singleton {
    id: root

    property color green: "#76946a"
    property color orange: "#c17158"
    property color red: "#a55555"
    property color blue: "#7aa2f7"
    property color cyan: "#5fb3b3"
    property color magenta: "#bb9af7"
    property color yellow: "#e0af68"
    property int retryCount: 0

    function apply(raw) {
        const source = String(raw || "");

        if (source.trim() === "") {
            return;
        }

        const values = {};
        const lines = source.split("\n");

        for (let i = 0; i < lines.length; i++) {
            const match = lines[i].match(/^\s*([A-Za-z0-9_-]+)\s*=\s*["']?(#[0-9A-Fa-f]{6})/);

            if (match) {
                values[match[1]] = match[2];
            }
        }

        root.green = values.green || values.bright_green || values.color2 || "#76946a";
        root.orange = values.orange || values.bright_orange || values.color3 || "#c17158";
        root.red = values.red || values.bright_red || values.color1 || Commons.Color.urgent;
        root.blue = values.blue || values.bright_blue || values.color4 || "#7aa2f7";
        root.cyan = values.cyan || values.bright_cyan || values.color6 || "#5fb3b3";
        root.magenta = values.magenta || values.bright_magenta || values.color5 || Commons.Color.accent;
        root.yellow = values.yellow || values.bright_yellow || values.color7 || "#e0af68";
    }

    FileView {
        id: colorsFile

        path: Commons.Color.currentThemePath + "/colors.toml"
        watchChanges: true
        printErrors: false

        onLoaded: {
            root.retryCount = 0;
            root.apply(text());
        }
        onLoadFailed: {
            if (root.retryCount < 5) {
                root.retryCount += 1;
                retryTimer.restart();
            }
        }
        onFileChanged: reload()
    }

    // omarchy-theme-set replaces the whole theme directory, which can make
    // inotify lose the watched inode. Reload from the palette signals as well.
    Connections {
        target: Commons.Color

        function onForegroundChanged() {
            root.retryCount = 0;
            colorsFile.reload();
        }
        function onBackgroundChanged() {
            root.retryCount = 0;
            colorsFile.reload();
        }
        function onAccentChanged() {
            root.retryCount = 0;
            colorsFile.reload();
        }
    }

    Timer {
        id: retryTimer
        interval: 500
        repeat: false

        onTriggered: colorsFile.reload()
    }
}
