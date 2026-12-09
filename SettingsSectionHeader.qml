import QtQuick
import qs.Commons
import qs.Commons as Commons

// The five top-level section titles of the settings card. Same typography as
// the shared PanelSectionHeader, but at full colour: the shared header dims
// its text on purpose for nested panels, and the card's main menus are the
// map of the settings, not a subordinate label.
Text {
    id: root

    property color foreground: Commons.Color.popups.text
    property string fontFamily: Style.font.family
    property real fontSize: Style.font.caption

    textFormat: Text.PlainText
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: root.fontSize
    font.bold: true

    // Same overshoot reservation as the shared header: Nerd Font outlines run
    // past the em box and a clipped header loses their tops.
    topPadding: Math.ceil(root.fontSize * 0.15)
}
